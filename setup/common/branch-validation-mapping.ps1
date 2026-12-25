function Set-BranchBuildValidationMapping {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates an in-memory branch mapping record only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$BranchMapping,
        [Parameter(Mandatory)][object]$BuildValidationSettings
    )

    $requiredProperties = @(
        'BuildValidationEnabled',
        'BuildValidationEnvironmentName',
        'BuildValidationBaselineRelease',
        'BuildValidationEnvironmentConfiguration',
        'ExistingBuildValidationEnvironment'
    )
    $settingsProperties = @($BuildValidationSettings.PSObject.Properties.Name)
    foreach ($propertyName in $requiredProperties) {
        if ($settingsProperties -notcontains $propertyName) {
            throw "Build validation editor result is missing required property '$propertyName'."
        }
    }

    foreach ($propertyName in $requiredProperties) {
        $BranchMapping.$propertyName = $BuildValidationSettings.$propertyName
    }

    $BranchMapping.BuildValidationEnabled = [bool]$BranchMapping.BuildValidationEnabled
    $BranchMapping.BuildValidationEnvironmentName = [string]$BranchMapping.BuildValidationEnvironmentName
    $BranchMapping.BuildValidationBaselineRelease = [string]$BranchMapping.BuildValidationBaselineRelease
    return $BranchMapping
}

function Write-AlmLegacyConfigurationConversionNotice {
    <#
    .SYNOPSIS
        Explains the one-time conversion of branch settings from existing pipeline or workflow files.
    .PARAMETER Conversion
        LegacyConfigurationConversion from the repository setup state. NotRequired writes nothing.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$Conversion
    )

    $status = [string](Get-OptionalObjectPropertyValue -InputObject $Conversion -PropertyName 'Status')
    if ($status -eq 'Converted') {
        $branchNames = @(Get-OptionalObjectPropertyValue -InputObject $Conversion -PropertyName 'BranchNames')
        Write-Host "Branch settings were read from this repository's existing pipeline or workflow files for: $($branchNames -join ', ')." -ForegroundColor Yellow
        Write-Host 'They are saved to alm-config.psd1 when setup completes; the file-change review shows the exact change.' -ForegroundColor Yellow
        Write-Host ''
    }
    elseif ($status -eq 'Failed') {
        $errorMessage = [string](Get-OptionalObjectPropertyValue -InputObject $Conversion -PropertyName 'ErrorMessage')
        Write-Warning "Sorry, setup could not read the existing branch settings automatically: $errorMessage"
        Write-Host 'Continue and re-enter the branch, DEV, deployment and BUILD-validation values for this repository.' -ForegroundColor Yellow
        Write-Host ''
    }
}

function Get-BranchStrategyWarning {
    <#
    .SYNOPSIS
        Warns when the branch layout cannot work with a default branch that requires pull requests.
    .DESCRIPTION
        Exports and releases commit to the branch they run on, so pull-request-only
        branches block them. Returns one advisory string per problem, and nothing when
        pull requests are not required (or are unknown). Setup never blocks on these.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object[]]$BranchStates,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][AllowNull()][object]$PullRequestsRequired,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    if ($PullRequestsRequired -ne $true) { return @() }

    $states = @(
        foreach ($branchState in @($BranchStates)) {
            if ($null -eq $branchState) { continue }
            [pscustomobject]@{
                BranchName       = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BranchName')
                HasDevEnvironment = ($null -ne (Get-BranchSetupDevEnvironment -BranchState $branchState))
            }
        }
    )
    $configuration = @{ warningSuppressions = @($Suppressions) }
    $facts = @{
        BranchProtectionState = @{
            BranchStates        = $states
            DefaultBranch       = $DefaultBranch
            PullRequestsRequired = $PullRequestsRequired
        }
    }
    return @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot '.' -Facts $facts |
            Where-Object { $_.Code -eq 'ALM-034' } |
            ForEach-Object { "[$($_.Code)] $([string]$_.Message)" })
}

function Select-BranchEnvironmentMapping {
    <#
    .SYNOPSIS
        Edits branch, DEV, deployment and BUILD-validation mappings.
    .PARAMETER BranchOnly
        Hides the built-in environment assignment editor; callback-based editors
        remain available.
    .PARAMETER EditDevEnvironmentScriptBlock
        Receives the complete mapping array as one argument, then the current mapping.
        A focused DEV-environment edit also receives the target name as a third
        argument. A normal edit replaces DevEnvironmentConfiguration, including null;
        a null result from a focused edit leaves the current configuration unchanged.
    .PARAMETER EditDeploymentEnvironmentsScriptBlock
        Receives the complete mapping array and current mapping. Its non-null outputs
        replace Environments; no output clears that list.
    .PARAMETER EditBuildValidationScriptBlock
        Receives the complete mapping array and current mapping, and returns a record
        with BUILD-validation settings for the current branch. A focused edit also
        receives the target environment name as a third argument; a null result from
        that edit leaves the current settings unchanged.
    .PARAMETER EditDataverseRuntimeValuesScriptBlock
        Receives the mapping array, current mapping, environment kind, and environment
        name when a main-menu Dataverse-values subitem is selected.
    .PARAMETER DataverseRuntimeValueRequirements
        Selected-solution values shown in the nested branch and environment menu.
    .PARAMETER InitialEditTarget
        Opens a branch editor or one of its environment editors directly before returning
        the updated mappings.
    .PARAMETER IsNewRepository
        Shows the branch-strategy prompt for a new repository only.
    .PARAMETER PullRequestsRequired
        True when the default branch requires pull requests. The branch-strategy prompt
        then warns that main only will not work and recommends main + develop.
    .PARAMETER DefaultBranch
        Name of the repository default branch, used in pull-request warnings.
    .DESCRIPTION
        Copies mapping records but shares nested environment objects and retains any
        existing PublishPlan so publication choices survive branch edits. A sole empty
        main mapping is initialized with the default branch. The branch strategy is
        prompted only when IsNewRepository is set. Environment callbacks run for
        bootstrap and added branches; existing branches are edited from their menu.
        Each branch editor menu displays that branch's current mapping first.
        Built-in assignment excludes other branches' targets and sorts by ShortName.
        Done checks cross-branch deployment duplicates; a null management selection
        returns current mappings without that check. Callback failures/back navigation
        propagate; no resource changes made by callbacks are rolled back.
        InitialEditTarget skips the outer branch menu and opens the targeted editor.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][array]$EnvironmentConfigurations = @(),
        [Parameter()][array]$InitialBranchMappings,
        [Parameter()][string]$Title = 'Manage deployment branches and environment mappings',
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref,
        [Parameter()][switch]$BranchOnly,
        [Parameter()][switch]$IsNewRepository,
        [Parameter()][AllowNull()][object]$PullRequestsRequired,
        [Parameter()][string]$DefaultBranch = 'main',
        [Parameter()][scriptblock]$EditDevEnvironmentScriptBlock,
        [Parameter()][scriptblock]$EditDeploymentEnvironmentsScriptBlock,
        [Parameter()][scriptblock]$EditBuildValidationScriptBlock,
        [Parameter()][scriptblock]$EditDataverseRuntimeValuesScriptBlock,
        [Parameter()][AllowEmptyCollection()][object[]]$DataverseRuntimeValueRequirements = @(),
        [Parameter()][AllowNull()][object]$InitialEditTarget
    )

    $allEnvironments = @($EnvironmentConfigurations | Where-Object { $null -ne $_ })
    $branchMappings = @()
    foreach ($mapping in @($InitialBranchMappings)) {
        if ($null -eq $mapping -or [string]::IsNullOrWhiteSpace([string]$mapping.BranchName)) {
            continue
        }

        $branchMappings += [pscustomobject]@{
            BranchName                  = [string]$mapping.BranchName
            DevEnvironmentConfiguration = $(if ($mapping.PSObject.Properties.Name -contains 'DevEnvironmentConfiguration') { $mapping.DevEnvironmentConfiguration } else { $null })
            ExistingDevEnvironment      = $(if ($mapping.PSObject.Properties.Name -contains 'ExistingDevEnvironment') { $mapping.ExistingDevEnvironment } else { $null })
            Environments                = @($mapping.Environments | Where-Object { $null -ne $_ })
            BuildValidationEnabled = [bool]$(if ($mapping.PSObject.Properties.Name -contains 'BuildValidationEnabled') { $mapping.BuildValidationEnabled } else { $false })
            BuildValidationEnvironmentName = [string]$(if ($mapping.PSObject.Properties.Name -contains 'BuildValidationEnvironmentName') { $mapping.BuildValidationEnvironmentName } else { '' })
            BuildValidationBaselineRelease = [string]$(if ($mapping.PSObject.Properties.Name -contains 'BuildValidationBaselineRelease') { $mapping.BuildValidationBaselineRelease } else { '' })
            BuildValidationEnvironmentConfiguration = $(if ($mapping.PSObject.Properties.Name -contains 'BuildValidationEnvironmentConfiguration') { $mapping.BuildValidationEnvironmentConfiguration } else { $null })
            ExistingBuildValidationEnvironment = $(if ($mapping.PSObject.Properties.Name -contains 'ExistingBuildValidationEnvironment') { $mapping.ExistingBuildValidationEnvironment } else { $null })
            PublishPlan                 = $(if ($mapping.PSObject.Properties.Name -contains 'PublishPlan') { $mapping.PublishPlan } else { $null })
        }
    }

    $bootstrappedBranchStrategy = $false
    if ($IsNewRepository -and $branchMappings.Count -eq 0) {
        $prsRequired = ($PullRequestsRequired -eq $true)
        $strategyItems = if ($prsRequired) {
            @(
                'main only (not recommended: pull requests are required for main)',
                'main + develop (recommended: pull requests are required for main)'
            )
        }
        else {
            @(
                'main only (recommended simple option)',
                'main + develop (required for environments that enforce PRs)'
            )
        }
        $strategyGuidance = @(
            'main only is the simplest setup and works well when deployments can be committed directly to main.',
            'main + develop is better when environments or branch policies enforce pull requests before updates reach main.'
        )
        if ($prsRequired) {
            $strategyGuidance = @("Warning: pull requests are required for '$DefaultBranch'. Exports and deployments commit directly to a branch, so main only would be blocked. Choose main + develop.") + $strategyGuidance
        }

        $strategySelection = Select-FromMenu `
            -Title 'Choose a branching strategy for this repository' `
            -Items $strategyItems `
            -PromptGuidanceLines $strategyGuidance `
            -PromptGuidanceDocRelativePath $DocRelativePath `
            -PromptGuidanceRef $Ref

        if ($null -eq $strategySelection) {
            return @($branchMappings)
        }
        if ($prsRequired -and $strategySelection -eq 0) {
            Write-Warning "Pull requests are required for '$DefaultBranch', so exports and deployments to it will be blocked. You can add a develop branch later from the branch step."
        }

        $strategyBranchNames = if ($strategySelection -eq 1) { @('main', 'develop') } else { @('main') }
        $branchMappings = @(
            foreach ($strategyBranchName in $strategyBranchNames) {
                [pscustomobject]@{
                    BranchName                  = $strategyBranchName
                    DevEnvironmentConfiguration = $null
                    ExistingDevEnvironment      = $null
                    Environments                = @()
                    BuildValidationEnabled = $false
                    BuildValidationEnvironmentName = ''
                    BuildValidationBaselineRelease = ''
                    BuildValidationEnvironmentConfiguration = $null
                    ExistingBuildValidationEnvironment = $null
                    PublishPlan = $null
                }
            }
        )
        $bootstrappedBranchStrategy = $true

        for ($bootstrapIndex = 0; $bootstrapIndex -lt $branchMappings.Count; $bootstrapIndex++) {
            $bootstrapMapping = $branchMappings[$bootstrapIndex]

            if ($EditDevEnvironmentScriptBlock) {
                $bootstrapMapping.DevEnvironmentConfiguration = & $EditDevEnvironmentScriptBlock @($branchMappings) $bootstrapMapping
                $branchMappings[$bootstrapIndex] = $bootstrapMapping
            }

            if ($EditDeploymentEnvironmentsScriptBlock) {
                $updatedDeploymentEnvironments = @(& $EditDeploymentEnvironmentsScriptBlock @($branchMappings) $bootstrapMapping)
                $bootstrapMapping.Environments = @($updatedDeploymentEnvironments | Where-Object { $null -ne $_ })
                $branchMappings[$bootstrapIndex] = $bootstrapMapping
            }

        }

        if ($EditBuildValidationScriptBlock) {
            for ($bootstrapIndex = 0; $bootstrapIndex -lt $branchMappings.Count; $bootstrapIndex++) {
                $bootstrapMapping = $branchMappings[$bootstrapIndex]
                $buildValidationSettings = & $EditBuildValidationScriptBlock @($branchMappings) $bootstrapMapping
                [void](Set-BranchBuildValidationMapping -BranchMapping $bootstrapMapping -BuildValidationSettings $buildValidationSettings)
                $branchMappings[$bootstrapIndex] = $bootstrapMapping
            }
        }
    }

    if (
        $bootstrappedBranchStrategy -and
        [string](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'Kind') -eq 'AddBranch'
    ) {
        return @($branchMappings)
    }

    $focusedBranchIndex = -1
    $focusedEditAction = ''
    $focusedEnvironmentName = ''
    $focusedEnvironmentKind = ''
    $focusedDeploymentMode = ''
    $targetKind = ''
    if ($null -ne $InitialEditTarget) {
        $targetKind = [string](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'Kind')
        if ($targetKind -ne 'AddBranch') {
            $targetBranchName = [string](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'BranchName')
            $focusedEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'EnvironmentName')
            $focusedEnvironmentKind = [string](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'EnvironmentKind')
            for ($branchIndex = 0; $branchIndex -lt $branchMappings.Count; $branchIndex++) {
                if ([string]$branchMappings[$branchIndex].BranchName -ieq $targetBranchName) {
                    $focusedBranchIndex = $branchIndex
                    break
                }
            }

            if ($focusedBranchIndex -lt 0) {
                throw "Branch '$targetBranchName' is no longer configured."
            }

            $focusedEditAction = switch ($targetKind) {
                'Branch' { '' }
                'DevEnvironment' { 'Edit DEV environment' }
                'DeploymentEnvironment' { 'Edit deployment environments' }
                'AddDeploymentEnvironment' { 'Edit deployment environments' }
                'BuildValidation' { 'Edit BUILD validation' }
                'DataverseRuntimeValues' { 'Edit Dataverse runtime values' }
                default { throw "Unsupported branch configuration target '$targetKind'." }
            }
            if ($targetKind -eq 'AddDeploymentEnvironment') {
                $focusedEnvironmentName = ''
                $focusedDeploymentMode = 'Add'
            }
        }
    }

    while ($true) {
        if ($null -eq $InitialEditTarget) {
            Write-Section `
                -Message 'Configure branches and environments' `
                -GuidanceLines @(
                    'Select a branch or environment to edit its settings, or add a branch or deployment environment.',
                    'Use a branch edit menu for additional settings such as pull-request workflows and environment assignments.',
                    'Each deployment target should belong to only one branch to avoid ambiguous promotion paths.'
                ) `
                -GuidanceDocRelativePath 'docs/usage/branching-strategies.md#choose-a-branch-model' `
                -GuidanceRef $Ref

            $branchSubItems = @(Get-SetupBranchMenuItem `
                    -BranchStates $branchMappings `
                    -DataverseRuntimeValueRequirements $DataverseRuntimeValueRequirements)
            $addBranchItem = @($branchSubItems | Where-Object { $_.Target.Kind -eq 'AddBranch' } | Select-Object -First 1)
            $treeSubItems = [System.Collections.Generic.List[object]]::new()
            $parentEnvironmentCanEdit = $false
            foreach ($subItem in $branchSubItems) {
                $targetKind = [string]$subItem.Target.Kind
                if ($targetKind -eq 'AddBranch') {
                    continue
                }

                $canEditTarget = $false
                switch ($targetKind) {
                    'Branch' {
                        $canEditTarget = $true
                        $parentEnvironmentCanEdit = $false
                    }
                    'DevEnvironment' {
                        $canEditTarget = $null -ne $EditDevEnvironmentScriptBlock
                        $parentEnvironmentCanEdit = $canEditTarget
                    }
                    'BuildValidation' {
                        $canEditTarget = $null -ne $EditBuildValidationScriptBlock
                        $parentEnvironmentCanEdit = $canEditTarget
                    }
                    'DeploymentEnvironment' {
                        $canEditTarget = $null -ne $EditDeploymentEnvironmentsScriptBlock
                        $parentEnvironmentCanEdit = $canEditTarget
                    }
                    'AddDeploymentEnvironment' {
                        $canEditTarget = $null -ne $EditDeploymentEnvironmentsScriptBlock
                        $parentEnvironmentCanEdit = $false
                    }
                    'DataverseRuntimeValues' {
                        $canEditTarget = $null -ne $EditDataverseRuntimeValuesScriptBlock
                        if ($canEditTarget -and -not $parentEnvironmentCanEdit) {
                            $subItem = [pscustomobject]@{
                                Label  = [string]$subItem.Label
                                Depth  = 2
                                Icon   = [string]$subItem.Icon
                                Target = $subItem.Target
                            }
                        }
                    }
                    default {
                        throw "Branch menu target kind '$targetKind' is not supported."
                    }
                }

                if ($canEditTarget) {
                    $treeSubItems.Add($subItem)
                }
            }
            $menuItems = [System.Collections.Generic.List[string]]::new()
            $menuActions = [System.Collections.Generic.List[object]]::new()
            $menuSections = [System.Collections.Generic.List[object]]::new()
            $itemStyles = @{}

            $menuItems.Add([string]$addBranchItem[0].Label)
            $menuActions.Add([pscustomobject]@{ Kind = 'Target'; Target = $addBranchItem[0].Target })
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Add'
                    StartIndex = 0
                    ItemCount  = 1
                    IsAction   = $true
                })

            $branchTreeStartIndex = $menuItems.Count
            $branchTreeRows = [System.Collections.Generic.List[object]]::new()
            foreach ($subItem in $treeSubItems) {
                $target = $subItem.Target
                $menuItems.Add([string]$subItem.Label)
                $menuActions.Add([pscustomobject]@{ Kind = 'Target'; Target = $target })
                $consoleLabel = [string]$subItem.Label
                if ([string]$target.Kind -in @('DevEnvironment', 'BuildValidation', 'DeploymentEnvironment') -and
                    $consoleLabel -match '^(.*?)\s+-\s+.*$') {
                    $consoleLabel = $Matches[1]
                }
                $branchTreeRows.Add([pscustomobject]@{
                        Depth        = [int]$subItem.Depth
                        Icon         = [string](Get-OptionalObjectPropertyValue -InputObject $subItem -PropertyName 'Icon')
                        Marker       = Get-SetupWizardSubItemMarker -SubItem $subItem
                        ConsoleLabel = $consoleLabel
                        Actions = if ([string]$target.Kind -eq 'Branch') {
                            @([pscustomobject]@{ Name = 'Remove' })
                        }
                        else { @() }
                    })
                if ([int]$subItem.Depth -eq 1) {
                    $itemStyles[[string]$subItem.Label] = 'magenta'
                }
            }
            if ($branchTreeRows.Count -gt 0) {
                $menuSections.Add([pscustomobject]@{
                        Title      = 'Branches and environments'
                        StartIndex = $branchTreeStartIndex
                        ItemCount  = $branchTreeRows.Count
                        IsAction   = $false
                        Layout     = 'Tree'
                        Rows       = $branchTreeRows.ToArray()
                    })
            }

            $moreOptionsStartIndex = $menuItems.Count
            $menuItems.Add('Done')
            $menuActions.Add([pscustomobject]@{ Kind = 'Done' })
            $menuSections.Add([pscustomobject]@{
                    Title      = 'More options'
                    StartIndex = $moreOptionsStartIndex
                    ItemCount  = $menuItems.Count - $moreOptionsStartIndex
                    IsAction   = $true
                })

            $selection = Select-FromMenu `
                -Title $Title `
                -Items $menuItems.ToArray() `
                -MenuSections $menuSections.ToArray() `
                -ItemStyles $itemStyles `
                -PreserveExistingContent `
                -SkipPromptGuidance
            if ($null -eq $selection) {
                return @($branchMappings)
            }

            $rowAction = Get-SetupMenuRowAction -Selection $selection
            if ($null -ne $rowAction) {
                $selectedAction = $menuActions[$rowAction.Index]
                if ($selectedAction.Kind -ne 'Target' -or
                    $selectedAction.Target.Kind -ne 'Branch' -or
                    $rowAction.Action -ne 'Remove') {
                    throw 'A branch menu row action did not target a removable branch mapping.'
                }
                $selectedAction = [pscustomobject]@{
                    Kind       = 'RemoveBranch'
                    BranchName = [string]$selectedAction.Target.BranchName
                }
            }
            else {
                $selectedAction = $menuActions[$selection]
            }
            if ($selectedAction.Kind -eq 'Target') {
                $focusedArguments = @{
                    EnvironmentConfigurations          = $allEnvironments
                    InitialBranchMappings              = @($branchMappings)
                    Title                              = $Title
                    DocRelativePath                    = $DocRelativePath
                    Ref                                = $Ref
                    BranchOnly                         = [bool]$BranchOnly
                    IsNewRepository                    = [bool]$IsNewRepository
                    PullRequestsRequired                = $PullRequestsRequired
                    DefaultBranch                       = $DefaultBranch
                    EditDevEnvironmentScriptBlock       = $EditDevEnvironmentScriptBlock
                    EditDeploymentEnvironmentsScriptBlock = $EditDeploymentEnvironmentsScriptBlock
                    EditBuildValidationScriptBlock      = $EditBuildValidationScriptBlock
                    EditDataverseRuntimeValuesScriptBlock = $EditDataverseRuntimeValuesScriptBlock
                    DataverseRuntimeValueRequirements  = $DataverseRuntimeValueRequirements
                    InitialEditTarget                  = $selectedAction.Target
                }
                $branchMappings = @(Select-BranchEnvironmentMapping @focusedArguments)
                continue
            }

            if ($selectedAction.Kind -eq 'RemoveBranch') {
                if (Read-YesNo -Prompt "Remove branch mapping '$($selectedAction.BranchName)'?" -DefaultNo) {
                    $branchMappings = @($branchMappings | Where-Object { [string]$_.BranchName -ine $selectedAction.BranchName })
                }
                continue
            }

            $selectedMenuItem = 'Done'
        }
        else {
            $selectedMenuItem = if ($targetKind -eq 'AddBranch') { 'Add a branch mapping' } else { 'Edit a branch mapping' }
        }

        switch ($selectedMenuItem) {
            'Add a branch mapping' {
                $defaultBranchName = if ($branchMappings.Count -eq 0) { 'main' } else { '' }
                $branchName = Read-TextWithDefault -Prompt 'Branch name' -DefaultValue $defaultBranchName
                $branchName = $branchName.Trim()
                if ([string]::IsNullOrWhiteSpace($branchName)) {
                    Write-Host 'Branch name is required.' -ForegroundColor Red
                    continue
                }

                if ($branchMappings | Where-Object { $_.BranchName -ieq $branchName }) {
                    Write-Host "Branch '$branchName' already exists." -ForegroundColor Red
                    continue
                }

                $newBranchMapping = [pscustomobject]@{
                    BranchName                  = $branchName
                    DevEnvironmentConfiguration = $null
                    ExistingDevEnvironment      = $null
                    Environments                = @()
                    BuildValidationEnabled = $false
                    BuildValidationEnvironmentName = ''
                    BuildValidationBaselineRelease = ''
                    BuildValidationEnvironmentConfiguration = $null
                    ExistingBuildValidationEnvironment = $null
                    PublishPlan = $null
                }

                $branchMappings += $newBranchMapping
                $newBranchIndex = $branchMappings.Count - 1

                if ($EditDevEnvironmentScriptBlock) {
                    $newBranchMapping.DevEnvironmentConfiguration = & $EditDevEnvironmentScriptBlock @($branchMappings) $newBranchMapping
                    $branchMappings[$newBranchIndex] = $newBranchMapping
                }

                if ($EditDeploymentEnvironmentsScriptBlock) {
                    $updatedDeploymentEnvironments = @(& $EditDeploymentEnvironmentsScriptBlock @($branchMappings) $newBranchMapping)
                    $newBranchMapping.Environments = @($updatedDeploymentEnvironments | Where-Object { $null -ne $_ })
                    $branchMappings[$newBranchIndex] = $newBranchMapping
                }

                if ($EditBuildValidationScriptBlock) {
                    $buildValidationSettings = & $EditBuildValidationScriptBlock @($branchMappings) $newBranchMapping
                    [void](Set-BranchBuildValidationMapping -BranchMapping $newBranchMapping -BuildValidationSettings $buildValidationSettings)
                    $branchMappings[$newBranchIndex] = $newBranchMapping
                }

                if ($targetKind -eq 'AddBranch') {
                    return @($branchMappings)
                }
            }
            'Edit a branch mapping' {
                $branchMenu = @($branchMappings | ForEach-Object { [string]$_.BranchName })
                $editIndex = if ($null -ne $InitialEditTarget) {
                    $focusedBranchIndex
                }
                else {
                    Select-FromMenu -Title 'Select branch mapping to edit' -Items $branchMenu
                }
                if ($null -eq $editIndex) {
                    continue
                }

                $currentMapping = $branchMappings[$editIndex]
                $exitEditMenu = $false
                $mappingMenuItems = @('Rename branch')
                if ($EditDevEnvironmentScriptBlock) {
                    $mappingMenuItems += 'Edit DEV environment'
                    if (Get-BranchSetupDevEnvironment -BranchState $currentMapping) {
                        $mappingMenuItems += 'Disable DEV environment'
                    }
                }
                if ($EditDeploymentEnvironmentsScriptBlock) {
                    $mappingMenuItems += 'Edit deployment environments'
                    $mappingMenuItems += 'Clear all deployment environments'
                }
                if ($EditBuildValidationScriptBlock) {
                    $mappingMenuItems += 'Edit BUILD validation'
                    if ([bool]$currentMapping.BuildValidationEnabled) {
                        $mappingMenuItems += 'Disable BUILD validation'
                    }
                }
                if ($EditDataverseRuntimeValuesScriptBlock -and $targetKind -eq 'DataverseRuntimeValues') {
                    $mappingMenuItems += 'Edit Dataverse runtime values'
                }
                if (-not $BranchOnly) {
                    $mappingMenuItems += 'Assign environments'
                    $mappingMenuItems += 'Clear all assigned environments'
                }
                if ($targetKind -eq 'Branch') {
                    $mappingMenuItems += 'Remove branch mapping'
                }
                $mappingMenuItems += 'Done'

                while ($true) {
                    $isFocusedEnvironmentEdit = $null -ne $InitialEditTarget -and $targetKind -notin @('Branch', 'AddBranch')
                    if ($isFocusedEnvironmentEdit) {
                        $mappingAction = [Array]::IndexOf($mappingMenuItems, $focusedEditAction)
                        if ($mappingAction -lt 0) {
                            throw "The '$focusedEditAction' editor is not available for branch '$($currentMapping.BranchName)'."
                        }
                    }
                    else {
                        Write-Section `
                            -Message "Edit branch '$($currentMapping.BranchName)'" `
                            -GuidanceLines @(
                                'Select a setting to change this branch, its DEV environment, deployment targets or BUILD validation.',
                                'The nested branch and environment list remains available in the branch menu.'
                            ) `
                            -GuidanceDocRelativePath $DocRelativePath `
                            -GuidanceRef $Ref
                        $mappingAction = Select-FromMenu `
                            -Title "Edit branch '$($currentMapping.BranchName)'" `
                            -Items $mappingMenuItems `
                            -ActionItems @('Done') `
                            -ActionSectionTitle '---' `
                            -PreserveExistingContent
                    }
                    if ($null -eq $mappingAction) {
                        break
                    }

                    switch ($mappingMenuItems[$mappingAction]) {
                        'Remove branch mapping' {
                            if (Read-YesNo -Prompt "Remove branch mapping '$($currentMapping.BranchName)'?" -DefaultNo) {
                                return @(
                                    for ($branchIndex = 0; $branchIndex -lt $branchMappings.Count; $branchIndex++) {
                                        if ($branchIndex -ne $editIndex) {
                                            $branchMappings[$branchIndex]
                                        }
                                    }
                                )
                            }
                        }
                        'Rename branch' {
                            $newBranchName = Read-TextWithDefault -Prompt 'Branch name' -DefaultValue $currentMapping.BranchName
                            $newBranchName = $newBranchName.Trim()
                            if ([string]::IsNullOrWhiteSpace($newBranchName)) {
                                Write-Host 'Branch name is required.' -ForegroundColor Red
                                continue
                            }

                            $duplicate = $false
                            for ($branchIndex = 0; $branchIndex -lt $branchMappings.Count; $branchIndex++) {
                                if ($branchIndex -eq $editIndex) {
                                    continue
                                }

                                if ($branchMappings[$branchIndex].BranchName -ieq $newBranchName) {
                                    $duplicate = $true
                                    break
                                }
                            }

                            if ($duplicate) {
                                Write-Host "Branch '$newBranchName' already exists." -ForegroundColor Red
                                continue
                            }

                            $currentMapping.BranchName = $newBranchName
                            $branchMappings[$editIndex] = $currentMapping
                        }
                        'Edit DEV environment' {
                            if ($targetKind -eq 'DevEnvironment') {
                                $updatedDevEnvironment = & $EditDevEnvironmentScriptBlock @($branchMappings) $currentMapping $focusedEnvironmentName
                                if ($null -ne $updatedDevEnvironment) {
                                    $currentMapping.DevEnvironmentConfiguration = $updatedDevEnvironment
                                    $branchMappings[$editIndex] = $currentMapping
                                }
                            }
                            else {
                                $currentMapping.DevEnvironmentConfiguration = & $EditDevEnvironmentScriptBlock @($branchMappings) $currentMapping
                                $branchMappings[$editIndex] = $currentMapping
                            }
                        }
                        'Disable DEV environment' {
                            $currentMapping.DevEnvironmentConfiguration = $null
                            $branchMappings[$editIndex] = $currentMapping
                        }
                        'Edit deployment environments' {
                            if ($isFocusedEnvironmentEdit) {
                                $updatedDeploymentEnvironments = @(& $EditDeploymentEnvironmentsScriptBlock @($branchMappings) $currentMapping $focusedEnvironmentName $focusedDeploymentMode)
                            }
                            else {
                                $updatedDeploymentEnvironments = @(& $EditDeploymentEnvironmentsScriptBlock @($branchMappings) $currentMapping)
                            }
                            $currentMapping.Environments = @($updatedDeploymentEnvironments | Where-Object { $null -ne $_ })
                            $branchMappings[$editIndex] = $currentMapping
                        }
                        'Edit BUILD validation' {
                            if ($targetKind -eq 'BuildValidation') {
                                $buildValidationSettings = & $EditBuildValidationScriptBlock @($branchMappings) $currentMapping $focusedEnvironmentName
                                if ($null -ne $buildValidationSettings) {
                                    [void](Set-BranchBuildValidationMapping -BranchMapping $currentMapping -BuildValidationSettings $buildValidationSettings)
                                    $branchMappings[$editIndex] = $currentMapping
                                }
                            }
                            else {
                                $buildValidationSettings = & $EditBuildValidationScriptBlock @($branchMappings) $currentMapping
                                [void](Set-BranchBuildValidationMapping -BranchMapping $currentMapping -BuildValidationSettings $buildValidationSettings)
                                $branchMappings[$editIndex] = $currentMapping
                            }
                        }
                        'Edit Dataverse runtime values' {
                            if (-not $EditDataverseRuntimeValuesScriptBlock) {
                                throw 'Dataverse runtime values were selected but no editor callback is available.'
                            }
                            & $EditDataverseRuntimeValuesScriptBlock `
                                @($branchMappings) `
                                $currentMapping `
                                $focusedEnvironmentKind `
                                $focusedEnvironmentName
                        }
                        'Disable BUILD validation' {
                            [void](Set-BranchBuildValidationMapping -BranchMapping $currentMapping -BuildValidationSettings ([pscustomobject]@{
                                BuildValidationEnabled = $false
                                BuildValidationEnvironmentName = ''
                                BuildValidationBaselineRelease = ''
                                BuildValidationEnvironmentConfiguration = $null
                                ExistingBuildValidationEnvironment = $currentMapping.ExistingBuildValidationEnvironment
                            }))
                            $branchMappings[$editIndex] = $currentMapping
                        }
                        'Clear all deployment environments' {
                            $currentMapping.Environments = @()
                            $branchMappings[$editIndex] = $currentMapping
                        }
                        'Assign environments' {
                            $availableMap = @{}
                            foreach ($environment in $allEnvironments) {
                                $envUrl = ConvertTo-NormalizedEnvironmentUrl -Url $environment.Url
                                if ([string]::IsNullOrWhiteSpace($envUrl)) {
                                    $envUrl = [string]$environment.ShortName
                                }

                                if ([string]::IsNullOrWhiteSpace($envUrl)) {
                                    continue
                                }

                                $availableMap[$envUrl] = [pscustomobject]@{
                                    Environment   = $environment
                                    AssignedTo    = $null
                                    IsSelected    = $false
                                }
                            }

                            foreach ($mapping in $branchMappings) {
                                foreach ($environment in @($mapping.Environments)) {
                                    if ($null -eq $environment) {
                                        continue
                                    }

                                    $envUrl = ConvertTo-NormalizedEnvironmentUrl -Url $environment.Url
                                    if ([string]::IsNullOrWhiteSpace($envUrl)) {
                                        $envUrl = [string]$environment.ShortName
                                    }

                                    if ([string]::IsNullOrWhiteSpace($envUrl) -or -not $availableMap.ContainsKey($envUrl)) {
                                        continue
                                    }

                                    if ($mapping.BranchName -ieq $currentMapping.BranchName) {
                                        $availableMap[$envUrl].IsSelected = $true
                                    }
                                    else {
                                        $availableMap[$envUrl].AssignedTo = [string]$mapping.BranchName
                                    }
                                }
                            }

                            $candidateItems = [System.Collections.Generic.List[string]]::new()
                            $candidateMap = [System.Collections.Generic.List[string]]::new()
                            $selectedItems = [System.Collections.Generic.List[string]]::new()
                            foreach ($entry in $availableMap.GetEnumerator() | Sort-Object { $_.Value.Environment.ShortName }) {
                                $environment = $entry.Value.Environment
                                $shortName = [string]$environment.ShortName
                                $friendlyName = if ($environment.PSObject.Properties.Name -contains 'FriendlyName' -and -not [string]::IsNullOrWhiteSpace($environment.FriendlyName)) { [string]$environment.FriendlyName } else { $shortName }

                                if (-not [string]::IsNullOrWhiteSpace($entry.Value.AssignedTo)) {
                                    continue
                                }

                                $candidateLabel = "$shortName - $friendlyName"
                                $candidateItems.Add($candidateLabel)
                                $candidateMap.Add([string]$entry.Key)
                                if ($entry.Value.IsSelected) {
                                    $selectedItems.Add($candidateLabel)
                                }
                            }

                            if ($candidateItems.Count -eq 0) {
                                Write-Host 'No selectable environments available for this branch.' -ForegroundColor Yellow
                                break
                            }

                            $environmentSelection = Select-MultipleFromMenu `
                                -Title "Assign deployment environments to '$($currentMapping.BranchName)'" `
                                -Items $candidateItems.ToArray() `
                                -SelectedItems $selectedItems.ToArray() `
                                -PromptGuidanceLines @(
                                    'Choose which configured environments should run in this branch-specific deploy pipeline/workflow.',
                                    'Environment assignments are exclusive across branches in this setup flow.'
                                ) `
                                -PreserveExistingContent
                            if (-not $environmentSelection.Cancelled) {
                                for ($candidateIndex = 0; $candidateIndex -lt $candidateMap.Count; $candidateIndex++) {
                                    $availableMap[$candidateMap[$candidateIndex]].IsSelected =
                                        $environmentSelection.Items -ccontains $candidateItems[$candidateIndex]
                                }
                            }

                            $updatedBranchEnvironments = @()
                            foreach ($entry in $availableMap.GetEnumerator()) {
                                if ($entry.Value.IsSelected) {
                                    $updatedBranchEnvironments += $entry.Value.Environment
                                }
                            }

                            $currentMapping.Environments = @($updatedBranchEnvironments | Sort-Object ShortName)
                            $branchMappings[$editIndex] = $currentMapping
                        }
                        'Clear all assigned environments' {
                            $currentMapping.Environments = @()
                            $branchMappings[$editIndex] = $currentMapping
                        }
                        'Done' {
                            $exitEditMenu = $true
                        }
                    }

                    if ($exitEditMenu) {
                        break
                    }

                    if ($isFocusedEnvironmentEdit) {
                        return @($branchMappings)
                    }
                }

                if ($null -ne $InitialEditTarget) {
                    return @($branchMappings)
                }
            }
            'Done' {
                if (Test-BranchEnvironmentMappingDuplicate -BranchMappings $branchMappings) {
                    Write-Host 'Each environment can only be assigned to one branch. Resolve duplicates before continuing.' -ForegroundColor Red
                    continue
                }

                return @($branchMappings)
            }
        }
    }
}
