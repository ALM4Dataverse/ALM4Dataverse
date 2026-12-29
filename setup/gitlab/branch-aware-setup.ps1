function Get-GitLabBranchDefinitionsFromConfig {
    <#
    .SYNOPSIS
        Converts committed branch configuration into GitLab pipeline branch definitions.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $definitions = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $Config -or -not $Config.Contains('branches') -or $Config['branches'] -isnot [System.Collections.IDictionary]) {
        return @()
    }
    foreach ($branchName in @($Config['branches'].Keys)) {
        $branch = $Config['branches'][$branchName]
        if ($branch -isnot [System.Collections.IDictionary]) { continue }
        $scheduled = @(Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'scheduledAnalysisEnvironments')
        $deployments = @(Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'deploymentEnvironments')
        $buildValidation = Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'buildValidation'
        $buildEnvironment = [string](Get-OptionalObjectPropertyValue -InputObject $buildValidation -PropertyName 'environmentName')
        $buildBaselineRelease = [string](Get-OptionalObjectPropertyValue -InputObject $buildValidation -PropertyName 'baselineRelease')
        $expectedDevEnvironment = "Dev-$branchName"
        $devEnvironment = [string](Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'developmentEnvironment')
        if ([string]::IsNullOrWhiteSpace($devEnvironment)) {
            $devEnvironment = $expectedDevEnvironment
        }
        elseif ($devEnvironment -ine $expectedDevEnvironment) {
            throw "GitLab development environment for branch '$branchName' must be '$expectedDevEnvironment'. The generated pipeline attaches Dev-<branch> to the current branch."
        }
        $expectedBuildEnvironment = "Build-$branchName"
        if (-not [string]::IsNullOrWhiteSpace($buildEnvironment) -and $buildEnvironment -ine $expectedBuildEnvironment) {
            throw "GitLab BUILD validation environment for branch '$branchName' must be '$expectedBuildEnvironment'. The generated pipeline attaches Build-<branch> to the current branch."
        }
        if (-not [string]::IsNullOrWhiteSpace($buildEnvironment)) { $buildEnvironment = $expectedBuildEnvironment }
        $definitions.Add([pscustomobject]@{
                BranchName                     = [string]$branchName
                DevEnvironmentName             = $devEnvironment
                DeploymentEnvironments         = @($deployments | ForEach-Object {
                        [pscustomobject]@{ ShortName = [string]$_; ScheduledAnalysisEnabled = ($scheduled -contains [string]$_) }
                    })
                BuildValidationEnabled         = -not [string]::IsNullOrWhiteSpace($buildEnvironment)
                BuildValidationEnvironmentName = $buildEnvironment
                BuildValidationBaselineRelease = if (-not [string]::IsNullOrWhiteSpace($buildEnvironment)) { $buildBaselineRelease } else { '' }
            })
    }
    return @($definitions.ToArray())
}

function Get-GitLabBranchStatesFromConfig {
    <#
    .SYNOPSIS
        Converts committed branch configuration into setup branch states.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $states = [System.Collections.Generic.List[object]]::new()
    foreach ($definition in @(Get-GitLabBranchDefinitionsFromConfig -Config $Config)) {
        $states.Add([pscustomobject]@{
                BranchName                     = $definition.BranchName
                DevEnvironmentConfiguration    = if ($definition.DevEnvironmentName) { [pscustomobject]@{ ShortName = $definition.DevEnvironmentName; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' } } else { $null }
                DeploymentEnvironments         = @($definition.DeploymentEnvironments)
                BuildValidationEnabled         = [bool]$definition.BuildValidationEnabled
                BuildValidationEnvironmentName = [string]$definition.BuildValidationEnvironmentName
                BuildValidationEnvironmentConfiguration = if ($definition.BuildValidationEnabled -and $definition.BuildValidationEnvironmentName) { [pscustomobject]@{ ShortName = $definition.BuildValidationEnvironmentName; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' } } else { $null }
                BuildValidationBaselineRelease = [string]$definition.BuildValidationBaselineRelease
            })
    }
    return @($states.ToArray())
}

function Get-GitLabSharedRuntimeDependencyDefaults {
    <#
    .SYNOPSIS
        Reads shared runtime defaults from the selected GitLab shared project and reference.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete shared defaults set as one value.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowEmptyString()][string]$ProjectPath = '',
        [Parameter()][AllowEmptyString()][string]$Ref = ''
    )

    if ([string]::IsNullOrWhiteSpace($ProjectPath) -or [string]::IsNullOrWhiteSpace($Ref)) {
        return Get-SetupSharedRuntimeDependencyDefaults
    }
    return Get-SetupSharedRuntimeDependencyDefaults -Source "'$ProjectPath' at '$Ref'" -CacheKey "gitlab|$ProjectPath|$Ref" -ReadContent {
        Get-GitLabProjectFile -ProjectPath $ProjectPath -Path 'alm-config-defaults.psd1' -Ref $Ref
    }
}

function Get-GitLabSetupState {
    <#
    .SYNOPSIS
        Loads editable setup state from a GitLab application checkout.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $configuration = if ($null -ne $Config) { $Config } else { Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $RepoRoot 'alm-config.psd1') }
    if ($null -eq $configuration) { $configuration = @{} }
    $branchStates = @(Get-GitLabBranchStatesFromConfig -Config $configuration)
    $solutionResult = if ($configuration.Contains('solutions')) { [pscustomobject]@{ Solutions = @($configuration['solutions']) } } else { $null }
    $playwright = Get-SetupPlaywrightTestConfiguration -Config $configuration
    $assetsAndHooks = Get-SetupDeploymentAssetAndHookConfiguration -Config $configuration
    $dataEntries = @(Get-SetupDataEntriesFromConfig -ConfigPath (Join-Path $RepoRoot 'alm-config.psd1'))
    $dataJobSettings = Get-SetupDataJobSettingsFromConfig -ConfigPath (Join-Path $RepoRoot 'alm-config.psd1')
    $classicSites = @(Get-SetupClassicPowerPagesSiteConfiguration -Config $configuration)
    $runtimeDependencies = Get-SetupRuntimeDependencyConfiguration -Config $configuration
    $buildExportTuning = Get-SetupBuildExportTuningSettings -Config $configuration
    $modules = Get-SetupModuleConfiguration -Config $configuration
    $assurance = Get-SetupDeploymentAssuranceConfiguration -Config $configuration
    $dataverseRequirement = Get-SetupDataverseRequirementConfiguration -Config $configuration
    $configurationSettings = Get-SetupConfigurationSettingMaps -Configuration $configuration
    $warningSuppressions = @(Get-SetupWarningSuppressionConfiguration -Config $configuration)
    $warningErrors = @(Get-SetupWarningErrorConfiguration -Config $configuration)
    if ($warningSuppressions.Count -gt 0) { $configurationSettings['warningSuppressions'] = $warningSuppressions }
    if ($warningErrors.Count -gt 0) { $configurationSettings['warningErrors'] = $warningErrors }
    if ($configuration.Contains('staticAnalysis') -and $null -ne $configuration['staticAnalysis']) {
        try { $configurationSettings['staticAnalysis'] = Get-SetupStaticAnalysisConfiguration -Config $configuration }
        catch { $configurationSettings['staticAnalysis'] = $configuration['staticAnalysis'] }
    }
    if ($configuration.Contains('environmentValueSources') -and $null -ne $configuration['environmentValueSources']) {
        $configurationSettings['environmentValueSources'] = $configuration['environmentValueSources']
    }
    $promotionMode = [string](Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'GitLabDeploymentPromotionMode')
    if ($promotionMode -notin @('manual', 'environment-approval')) { $promotionMode = 'manual' }
    $useProtected = Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'GitLabUseProtectedEnvironments'
    if ($null -eq $useProtected) { $useProtected = $true }
    $state = [pscustomobject]@{
        Configuration            = $configuration
        BranchStates             = $branchStates
        SolutionResult           = $solutionResult
        SolutionsChanged         = $false
        DataEntries              = $dataEntries
        DataEntriesChanged       = $false
        DataJobSettings          = $dataJobSettings
        DataJobSettingsChanged   = $false
        AssetsAndHooks           = $assetsAndHooks
        AssetsAndHooksChanged    = $false
        ClassicPowerPagesSites   = $classicSites
        ClassicPowerPagesSitesChanged = $false
        Playwright               = $playwright
        PlaywrightChanged        = $false
        RuntimeDependencies      = $runtimeDependencies
        RuntimeDependenciesChanged = $false
        BuildExportTuning        = $buildExportTuning
        BuildExportTuningChanged = $false
        Modules                  = $modules
        ModulesChanged           = $false
        Assurance                = $assurance
        AssuranceChanged         = $false
        DataverseRequirement     = $dataverseRequirement
        DataverseRequirementChanged = $false
        ConfigurationSettings    = $configurationSettings
        RunnerConfiguration      = Get-SetupRunnerConfiguration -Configuration $configuration
        PromotionMode            = $promotionMode
        UseProtectedEnvironments = [bool]$useProtected
        SharedRepository         = [string](Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'repository')
        SharedRef                = [string](Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'ref')
    }
    $getSharedDefaultsCommand = Get-SetupCommandBinding -Name 'Get-GitLabSharedRuntimeDependencyDefaults'
    Set-SetupRuntimeDependencyDefaultsReader -WizardState $state -Reader {
        & $getSharedDefaultsCommand -ProjectPath ([string]$state.SharedRepository) -Ref ([string]$state.SharedRef)
    }.GetNewClosure()
    return $state
}

function Convert-GitLabBranchStateToDefinition {
    <#
    .SYNOPSIS
        Converts one guided-setup branch state into a generated-pipeline branch definition.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][object]$BranchState)

    $devEnvironment = Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'DevEnvironmentConfiguration'
    return [pscustomobject]@{
        BranchName                     = [string](Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'BranchName')
        DevEnvironmentName             = if ($devEnvironment) { [string](Get-OptionalObjectPropertyValue -InputObject $devEnvironment -PropertyName 'ShortName') } else { '' }
        DeploymentEnvironments         = @(Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'DeploymentEnvironments')
        BuildValidationEnabled         = [bool](Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'BuildValidationEnabled')
        BuildValidationEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'BuildValidationEnvironmentName')
        BuildValidationBaselineRelease = [string](Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'BuildValidationBaselineRelease')
    }
}

function ConvertTo-GitLabSolutionRecord {
    <#
    .SYNOPSIS
        Copies one configured solution into an ordered hashtable for editing.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)][object]$Solution)

    $record = [ordered]@{}
    if ($Solution -is [System.Collections.IDictionary]) {
        foreach ($key in @($Solution.Keys)) { $record[[string]$key] = $Solution[$key] }
    }
    else {
        foreach ($property in @($Solution.PSObject.Properties)) { $record[[string]$property.Name] = $property.Value }
    }
    $name = [string](Get-OptionalObjectPropertyValue -InputObject $Solution -PropertyName 'name')
    if ([string]::IsNullOrWhiteSpace($name)) {
        $name = [string](Get-OptionalObjectPropertyValue -InputObject $Solution -PropertyName 'uniquename')
    }
    $record['name'] = $name
    if (-not $record.Contains('deployUnmanaged')) { $record['deployUnmanaged'] = $false }
    return $record
}

function Read-GitLabSolutionForm {
    <#
    .SYNOPSIS
        Edits one solution record with a form menu.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][System.Collections.Specialized.OrderedDictionary]$Solution,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][string]$HelpRef = ''
    )

    $current = ConvertTo-GitLabSolutionRecord -Solution $Solution
    while ($true) {
        $name = [string]$current['name']
        $deployUnmanaged = [bool]$current['deployUnmanaged']
        $items = @("Solution unique name: $name", "Deploy unmanaged: $(if ($deployUnmanaged) { 'Yes' } else { 'No' })")
        $sections = @(
            [pscustomobject]@{
                Title      = 'Solution'
                StartIndex = 0
                ItemCount  = 2
                Layout     = 'Form'
                Columns    = @('Setting', 'Value')
                Rows       = @(
                    [pscustomobject]@{ Cells = @('Solution unique name', $name) }
                    [pscustomobject]@{ Cells = @('Deploy unmanaged', $(if ($deployUnmanaged) { 'Yes' } else { 'No' })) }
                )
            },
            [pscustomobject]@{
                Title      = 'Actions'
                StartIndex = 2
                ItemCount  = 2
                IsAction   = $true
            }
        )
        $items += @('Save solution', 'Cancel')
        $selection = Select-FromMenu `
            -Title $Title `
            -Items $items `
            -MenuSections $sections `
            -PromptGuidanceLines @('Enter the solution unique name and whether setup deploys its unmanaged layers.') `
            -PromptGuidanceDocRelativePath 'docs/setup/solutions-and-solution-checker.md' `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection -or $selection -eq 3) { return $null }
        switch ($selection) {
            0 {
                $newName = Read-TextWithDefault -Prompt 'Solution unique name' -DefaultValue $name
                if ([string]::IsNullOrWhiteSpace($newName)) { Write-Host 'A solution unique name is required.' -ForegroundColor Yellow; continue }
                $current['name'] = $newName.Trim()
            }
            1 { $current['deployUnmanaged'] = Read-YesNo -Prompt 'Deploy unmanaged layers for this solution?' -DefaultNo:(-not $deployUnmanaged) }
            2 {
                if ([string]::IsNullOrWhiteSpace([string]$current['name'])) {
                    Write-Host 'A solution unique name is required before saving.' -ForegroundColor Yellow
                    continue
                }
                return $current
            }
        }
    }
}

function Invoke-GitLabSolutionEditor {
    <#
    .SYNOPSIS
        Edits the ordered solution list using a table with row actions.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Solutions = @(),
        [Parameter()][string]$HelpRef = ''
    )

    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in @($Solutions)) { if ($null -ne $solution) { $records.Add((ConvertTo-GitLabSolutionRecord -Solution $solution)) } }
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $rows = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $records.Count; $index++) {
            $solution = $records[$index]
            $name = [string]$solution['name']
            $unmanaged = if ([bool]$solution['deployUnmanaged']) { 'Yes' } else { 'No' }
            $items.Add("Edit solution '$name'")
            $actions.Add([pscustomobject]@{ Kind = 'Solution'; Index = $index; Name = $name })
            $rows.Add([pscustomobject]@{
                    Cells   = @([string]($index + 1), $name, $unmanaged)
                    Actions = @(
                        [pscustomobject]@{ Name = 'Remove'; Disabled = $false }
                        [pscustomobject]@{ Name = 'MoveUp'; Disabled = ($index -eq 0) }
                        [pscustomobject]@{ Name = 'MoveDown'; Disabled = ($index -eq ($records.Count - 1)) }
                    )
                })
        }
        if ($rows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'Solutions in deployment order'
                    StartIndex = 0
                    ItemCount  = $rows.Count
                    Columns    = @('Order', 'Solution', 'Deploy unmanaged')
                    Rows       = $rows.ToArray()
                })
        }
        $actionStart = $items.Count
        $items.Add('Add solution'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{ Title = 'Actions'; StartIndex = $actionStart; ItemCount = 2; IsAction = $true })
        $selection = Select-FromMenu `
            -Title 'Solutions' `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PromptGuidanceLines @('Solutions deploy in listed order; place a solution above anything that depends on it.') `
            -PromptGuidanceDocRelativePath 'docs/setup/solutions-and-solution-checker.md' `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { break }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $entry = $actions[$rowAction.Index]
            if ($entry.Kind -ne 'Solution') { throw 'A GitLab solution table action did not target a solution.' }
            $solutionIndex = [int]$entry.Index
            if ($rowAction.Action -eq 'Remove') {
                if (Read-YesNo -Prompt "Remove solution '$($records[$solutionIndex]['name'])'?" -DefaultNo) {
                    $records.RemoveAt($solutionIndex)
                }
            }
            else {
                $targetIndex = if ($rowAction.Action -eq 'MoveUp') { $solutionIndex - 1 } else { $solutionIndex + 1 }
                if ($targetIndex -ge 0 -and $targetIndex -lt $records.Count) {
                    $moving = $records[$solutionIndex]
                    $records[$solutionIndex] = $records[$targetIndex]
                    $records[$targetIndex] = $moving
                }
            }
            continue
        }
        $action = $actions[[int]$selection]
        switch ($action.Kind) {
            'Solution' {
                $updated = Read-GitLabSolutionForm -Solution $records[[int]$action.Index] -Title "Edit solution '$($action.Name)'" -HelpRef $HelpRef
                if ($null -ne $updated) { $records[[int]$action.Index] = $updated }
            }
            'Add' {
                $newRecord = [ordered]@{ name = ''; deployUnmanaged = $false }
                $updated = Read-GitLabSolutionForm -Solution $newRecord -Title 'Add solution' -HelpRef $HelpRef
                if ($null -ne $updated) {
                    if (@($records | Where-Object { [string]$_['name'] -ieq [string]$updated['name'] }).Count -gt 0) {
                        Write-Host "Solution '$($updated['name'])' is already in the list." -ForegroundColor Yellow
                    }
                    else { $records.Add($updated) }
                }
            }
            'Done' { return @($records.ToArray()) }
        }
    }
    return @($records.ToArray())
}

function Read-GitLabDeploymentEnvironmentForm {
    <#
    .SYNOPSIS
        Edits one deployment environment goal with a form menu.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][object]$Environment,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][string]$HelpRef = ''
    )

    $shortName = [string](Get-OptionalObjectPropertyValue -InputObject $Environment -PropertyName 'ShortName')
    $scheduled = [bool](Get-OptionalObjectPropertyValue -InputObject $Environment -PropertyName 'ScheduledAnalysisEnabled')
    while ($true) {
        $items = @("Environment name: $shortName", "Scheduled analysis: $(if ($scheduled) { 'Yes' } else { 'No' })", 'Save environment', 'Cancel')
        $sections = @(
            [pscustomobject]@{
                Title      = 'Deployment environment'
                StartIndex = 0
                ItemCount  = 2
                Layout     = 'Form'
                Columns    = @('Setting', 'Value')
                Rows       = @(
                    [pscustomobject]@{ Cells = @('Environment name', $shortName) }
                    [pscustomobject]@{ Cells = @('Scheduled analysis', $(if ($scheduled) { 'Yes' } else { 'No' })) }
                )
            },
            [pscustomobject]@{ Title = 'Actions'; StartIndex = 2; ItemCount = 2; IsAction = $true }
        )
        $selection = Select-FromMenu `
            -Title $Title `
            -Items $items `
            -MenuSections $sections `
            -PromptGuidanceLines @('Deployment environment names are unrestricted. Scheduled analysis is optional and runs on the branch schedule.') `
            -PromptGuidanceDocRelativePath 'docs/usage/branching-strategies.md' `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection -or $selection -eq 3) { return $null }
        switch ($selection) {
            0 {
                $value = Read-TextWithDefault -Prompt 'Deployment environment name' -DefaultValue $shortName
                if ([string]::IsNullOrWhiteSpace($value)) { Write-Host 'An environment name is required.' -ForegroundColor Yellow; continue }
                $shortName = $value.Trim()
            }
            1 { $scheduled = Read-YesNo -Prompt "Run scheduled environment analysis for '$shortName'?" -DefaultNo:(-not $scheduled) }
            2 {
                if ([string]::IsNullOrWhiteSpace($shortName)) {
                    Write-Host 'An environment name is required before saving.' -ForegroundColor Yellow
                    continue
                }
                return [pscustomobject]@{ ShortName = $shortName; ScheduledAnalysisEnabled = $scheduled }
            }
        }
    }
}

function Invoke-GitLabDeploymentEnvironmentEditor {
    <#
    .SYNOPSIS
        Edits deployment environments in promotion order with a table and row actions.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Environments = @(),
        [Parameter()][string]$HelpRef = ''
    )

    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($environment in @($Environments)) {
        if ($null -eq $environment) { continue }
        $name = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        $records.Add([pscustomobject]@{
                ShortName = $name
                ScheduledAnalysisEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ScheduledAnalysisEnabled')
            })
    }
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $rows = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $records.Count; $index++) {
            $environment = $records[$index]
            $items.Add("Edit environment '$($environment.ShortName)'")
            $actions.Add([pscustomobject]@{ Kind = 'Environment'; Index = $index; Name = $environment.ShortName })
            $rows.Add([pscustomobject]@{
                    Cells   = @([string]($index + 1), [string]$environment.ShortName, $(if ($environment.ScheduledAnalysisEnabled) { 'Yes' } else { 'No' }))
                    Actions = @(
                        [pscustomobject]@{ Name = 'Remove'; Disabled = $false }
                        [pscustomobject]@{ Name = 'MoveUp'; Disabled = ($index -eq 0) }
                        [pscustomobject]@{ Name = 'MoveDown'; Disabled = ($index -eq ($records.Count - 1)) }
                    )
                })
        }
        if ($rows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'Deployment environments in promotion order'
                    StartIndex = 0
                    ItemCount  = $rows.Count
                    Columns    = @('Order', 'Environment', 'Scheduled analysis')
                    Rows       = $rows.ToArray()
                })
        }
        $actionStart = $items.Count
        $items.Add('Add environment'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{ Title = 'Actions'; StartIndex = $actionStart; ItemCount = 2; IsAction = $true })
        $selection = Select-FromMenu `
            -Title 'Deployment environments' `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PromptGuidanceLines @('Deployment environments deploy in listed order.') `
            -PromptGuidanceDocRelativePath 'docs/usage/branching-strategies.md' `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { break }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $entry = $actions[$rowAction.Index]
            if ($entry.Kind -ne 'Environment') { throw 'A GitLab deployment environment table action did not target an environment.' }
            $environmentIndex = [int]$entry.Index
            if ($rowAction.Action -eq 'Remove') {
                if (Read-YesNo -Prompt "Remove deployment environment '$($records[$environmentIndex].ShortName)'?" -DefaultNo) {
                    $records.RemoveAt($environmentIndex)
                }
            }
            else {
                $targetIndex = if ($rowAction.Action -eq 'MoveUp') { $environmentIndex - 1 } else { $environmentIndex + 1 }
                if ($targetIndex -ge 0 -and $targetIndex -lt $records.Count) {
                    $moving = $records[$environmentIndex]
                    $records[$environmentIndex] = $records[$targetIndex]
                    $records[$targetIndex] = $moving
                }
            }
            continue
        }
        $action = $actions[[int]$selection]
        switch ($action.Kind) {
            'Environment' {
                $updated = Read-GitLabDeploymentEnvironmentForm -Environment $records[[int]$action.Index] -Title "Edit environment '$($action.Name)'" -HelpRef $HelpRef
                if ($null -ne $updated) { $records[[int]$action.Index] = $updated }
            }
            'Add' {
                $updated = Read-GitLabDeploymentEnvironmentForm -Environment ([pscustomobject]@{ ShortName = ''; ScheduledAnalysisEnabled = $false }) -Title 'Add deployment environment' -HelpRef $HelpRef
                if ($null -ne $updated) {
                    if (@($records | Where-Object { $_.ShortName -ieq $updated.ShortName }).Count -gt 0) {
                        Write-Host "Deployment environment '$($updated.ShortName)' is already in the list." -ForegroundColor Yellow
                    }
                    else { $records.Add($updated) }
                }
            }
            'Done' { return @($records.ToArray()) }
        }
    }
    return @($records.ToArray())
}

function Select-GitLabPromotionMode {
    <#
    .SYNOPSIS
        Selects the GitLab deployment promotion mode from a table menu.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('manual', 'environment-approval')][string]$CurrentMode,
        [Parameter()][string]$HelpRef = ''
    )

    $modes = @(
        [pscustomobject]@{ Mode = 'manual'; Label = 'Manual jobs (when: manual)'; Behavior = 'Each deployment job is started manually in a web pipeline.' }
        [pscustomobject]@{ Mode = 'environment-approval'; Label = 'Protected environment approval rules'; Behavior = 'Matching deployment jobs start and pause at protected-environment approval rules.' }
    )
    $items = @($modes | ForEach-Object { $_.Label }) + @('Keep current')
    $rows = @($modes | ForEach-Object { [pscustomobject]@{ Cells = @($_.Label, $_.Behavior, $(if ($_.Mode -eq $CurrentMode) { 'Current' } else { '' })) } })
    $sections = @(
        [pscustomobject]@{
            Title      = 'Promotion mode'
            StartIndex = 0
            ItemCount  = $modes.Count
            Columns    = @('Mode', 'Behavior', 'Selected')
            Rows       = $rows
        },
        [pscustomobject]@{ Title = 'Actions'; StartIndex = $modes.Count; ItemCount = 1; IsAction = $true }
    )
    $selection = Select-FromMenu `
        -Title 'GitLab deployment promotion' `
        -Items $items `
        -MenuSections $sections `
        -PromptGuidanceLines @('Manual promotion exposes deployment jobs as manual web jobs. Environment approval relies on protected environment approval rules.') `
        -PromptGuidanceDocRelativePath 'docs/setup/gitlab-manual-setup.md#deployment-configuration' `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection -or $selection -eq $modes.Count) { return $CurrentMode }
    return [string]$modes[[int]$selection].Mode
}

function Invoke-GitLabDeploymentStrategyEditor {
    <#
    .SYNOPSIS
        Edits GitLab promotion mode and protected-environment behavior with a form menu.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][ValidateSet('manual', 'environment-approval')][string]$PromotionMode,
        [Parameter(Mandatory)][bool]$UseProtectedEnvironments,
        [Parameter()][string]$HelpRef = ''
    )

    $promotion = $PromotionMode
    $useProtected = $UseProtectedEnvironments
    while ($true) {
        $promotionLabel = if ($promotion -eq 'environment-approval') { 'environment-approval' } else { 'manual' }
        $protectedLabel = if ($useProtected) { 'Yes' } else { 'No' }
        $items = @("Promotion mode: $promotionLabel", "Protect deployment environments: $protectedLabel", 'Save deployment strategy')
        $sections = @(
            [pscustomobject]@{
                Title      = 'Deployment strategy'
                StartIndex = 0
                ItemCount  = 2
                Layout     = 'Form'
                Columns    = @('Setting', 'Value')
                Rows       = @(
                    [pscustomobject]@{ Cells = @('Promotion mode', $promotionLabel) }
                    [pscustomobject]@{ Cells = @('Protect deployment environments', $protectedLabel) }
                )
            },
            [pscustomobject]@{ Title = 'Actions'; StartIndex = 2; ItemCount = 1; IsAction = $true }
        )
        $selection = Select-FromMenu `
            -Title 'Configure GitLab deployment strategy' `
            -Items $items `
            -MenuSections $sections `
            -PromptGuidanceLines @('Choose how deployments are promoted and whether setup protects GitLab deployment environments.') `
            -PromptGuidanceDocRelativePath 'docs/setup/gitlab-manual-setup.md#deployment-configuration' `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection -or $selection -eq 2) {
            return [pscustomobject]@{ PromotionMode = $promotion; UseProtectedEnvironments = $useProtected }
        }
        if ($selection -eq 0) { $promotion = Select-GitLabPromotionMode -CurrentMode $promotion -HelpRef $HelpRef }
        elseif ($selection -eq 1) { $useProtected = Read-YesNo -Prompt 'Protect GitLab deployment environments?' -DefaultNo:(-not $useProtected) }
    }
}

function Select-GitLabAuthenticationMethod {
    <#
    .SYNOPSIS
        Selects the authentication method for one GitLab environment from a table menu.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('wif', 'secret', 'skip')][string]$CurrentChoice,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter()][string]$HelpRef = ''
    )

    $authOptions = @(
        [pscustomobject]@{ Value = 'wif'; Label = 'Workload identity federation (recommended)'; Behavior = 'Uses a short-lived GitLab OIDC token and a branch-scoped federated credential.' }
        [pscustomobject]@{ Value = 'secret'; Label = 'Client secret'; Behavior = 'Stores a client secret as an environment-scoped project variable.' }
        [pscustomobject]@{ Value = 'skip'; Label = 'Skip credentials'; Behavior = 'Leaves existing environment credentials unchanged.' }
    )
    $authItems = @($authOptions | ForEach-Object { $_.Label }) + @('Keep current')
    $authRows = @($authOptions | ForEach-Object { [pscustomobject]@{ Cells = @($_.Label, $_.Behavior, $(if ($_.Value -eq $CurrentChoice) { 'Current' } else { '' })) } })
    $authSections = @(
        [pscustomobject]@{ Title = 'Authentication method'; StartIndex = 0; ItemCount = $authOptions.Count; Layout = 'Table'; Columns = @('Method', 'Behavior', 'Selected'); Rows = $authRows }
        [pscustomobject]@{ Title = 'Actions'; StartIndex = $authOptions.Count; ItemCount = 1; IsAction = $true }
    )
    $authSelection = Select-FromMenu `
        -Title "Authentication for '$EnvironmentName'" `
        -Items $authItems `
        -MenuSections $authSections `
        -PromptGuidanceLines @('Choose how GitLab jobs sign in to Azure for this environment.') `
        -PromptGuidanceDocRelativePath 'docs/config/gitlab-variables.md#authentication' `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $authSelection -or $authSelection -ge $authOptions.Count) { return $CurrentChoice }
    return [string]$authOptions[[int]$authSelection].Value
}

function Set-GitLabEnvironmentCredentials {
    <#
    .SYNOPSIS
        Configures GitLab environment variables and optional Entra federation for one target.
    .DESCRIPTION
        Prompts for the Dataverse URL, Entra application and tenant IDs, service account
        UPN and authentication method. Writes environment-scoped GitLab project
        variables and, for workload identity federation, adds the branch-scoped Entra
        federated credential for BranchName when the application object ID is available.
    .PARAMETER BranchName
        Application branch that runs jobs in this environment. Required when adding a
        workload identity federation credential because GitLab ID tokens are scoped to
        the branch in their subject claim.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The guided setup caller obtains explicit confirmation before calling this environment credential helper.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Configures the complete set of environment-scoped credential and service-account variables.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'InitialValues', Justification = 'Read by the nested credential field initializer.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter()][AllowEmptyString()][string]$BranchName = '',
        [Parameter()][string]$TenantId = '',
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][switch]$ProtectEnvironment,
        [Parameter()][hashtable]$InitialValues = @{},
        [Parameter()][string]$HelpRef = ''
    )

    function Get-CredentialInitialValue {
        param([string]$Key, [string]$DefaultValue = '')
        if ($InitialValues.ContainsKey($Key) -and $null -ne $InitialValues[$Key]) { return [string]$InitialValues[$Key] }
        return $DefaultValue
    }

    $fields = [ordered]@{}
    if ($RequiresDataverse) {
        $fields['DataverseUrl'] = @{ Label = 'Dataverse URL'; Prompt = "Dataverse URL for '$EnvironmentName'" }
        $fields['ServiceAccountUPN'] = @{ Label = 'Service account UPN'; Prompt = "Service account UPN for '$EnvironmentName'" }
        $fields['ServiceAccountBusinessUnit'] = @{ Label = 'Service account business unit'; Prompt = "Service account business unit for '$EnvironmentName' (optional)" }
    }
    else {
        $fields['PowerPlatformEnvironmentId'] = @{ Label = 'Power Platform environment ID'; Prompt = "Power Platform environment ID for '$EnvironmentName'" }
    }
    $fields['ClientId'] = @{ Label = 'Entra application (client) ID'; Prompt = "Entra application (client) ID for '$EnvironmentName'" }
    $fields['TenantId'] = @{ Label = 'Entra tenant ID'; Prompt = "Entra tenant ID for '$EnvironmentName'" }
    $fields['Authentication'] = @{ Label = 'Authentication'; Prompt = "Authentication for '$EnvironmentName'" }

    $values = @{
        DataverseUrl = Get-CredentialInitialValue -Key 'DataverseUrl'
        PowerPlatformEnvironmentId = Get-CredentialInitialValue -Key 'PowerPlatformEnvironmentId'
        ServiceAccountUPN = Get-CredentialInitialValue -Key 'ServiceAccountUPN'
        ServiceAccountBusinessUnit = Get-CredentialInitialValue -Key 'ServiceAccountBusinessUnit'
        ClientId = Get-CredentialInitialValue -Key 'ClientId' -DefaultValue ([string]$env:AZURE_CLIENT_ID)
        TenantId = Get-CredentialInitialValue -Key 'TenantId' -DefaultValue $(if ($TenantId) { $TenantId } else { [string]$env:AZURE_TENANT_ID })
        Authentication = Get-CredentialInitialValue -Key 'Authentication' -DefaultValue 'wif'
    }
    $authLabels = @{
        wif = 'Workload identity federation (recommended)'
        secret = 'Client secret'
        skip = 'Skip credentials'
    }
    $authChoice = [string]$values.Authentication
    if ($authChoice -notin @('wif', 'secret', 'skip')) { $authChoice = 'wif' }
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $rows = [System.Collections.Generic.List[object]]::new()
        $fieldNames = [System.Collections.Generic.List[string]]::new()
        foreach ($key in $fields.Keys) {
            $display = [string]$values[$key]
            if ($key -eq 'Authentication') {
                $display = [string]$authLabels[$authChoice]
            }
            $items.Add("$($fields[$key].Label): $display")
            $fieldNames.Add($key)
            $rows.Add([pscustomobject]@{ Cells = @([string]$fields[$key].Label, $display) })
        }
        $actionStart = $items.Count
        $items.Add('Apply credentials'); $items.Add('Skip credentials')
        $sections = @(
            [pscustomobject]@{
                Title      = "Environment '$EnvironmentName'"
                StartIndex = 0
                ItemCount  = $rows.Count
                Layout     = 'Form'
                Columns    = @('Setting', 'Value')
                Rows       = $rows.ToArray()
            },
            [pscustomobject]@{ Title = 'Actions'; StartIndex = $actionStart; ItemCount = 2; IsAction = $true }
        )
        $selection = Select-FromMenu `
            -Title "GitLab environment credentials for '$EnvironmentName'" `
            -Items $items.ToArray() `
            -MenuSections $sections `
            -PromptGuidanceLines @('Select a field to edit it, then apply the environment-scoped GitLab variables.') `
            -PromptGuidanceDocRelativePath 'docs/setup/gitlab-variables.md' `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection -or $selection -eq ($actionStart + 1)) { return }
        if ($selection -eq $actionStart) { break }
        $key = [string]$fieldNames[[int]$selection]
        if ($key -eq 'Authentication') {
            $authChoice = Select-GitLabAuthenticationMethod -CurrentChoice $authChoice -EnvironmentName $EnvironmentName -HelpRef $HelpRef
            $values.Authentication = $authChoice
            continue
        }
        $prompt = [string]$fields[$key].Prompt
        $value = Read-TextWithDefault -Prompt $prompt -DefaultValue ([string]$values[$key]) -AllowEmpty
        $values[$key] = [string]$value
    }

    $clientSecret = ''
    if ($authChoice -eq 'secret') {
        $secure = Read-Host "Client secret for '$EnvironmentName'" -AsSecureString
        $credential = [pscredential]::new('secret', $secure)
        $clientSecret = $credential.GetNetworkCredential().Password
    }
    elseif ($authChoice -eq 'skip') { return }
    $dataverseUrl = [string]$values.DataverseUrl
    $powerPlatformEnvironmentId = [string]$values.PowerPlatformEnvironmentId
    $serviceAccount = [string]$values.ServiceAccountUPN
    $businessUnit = [string]$values.ServiceAccountBusinessUnit
    $clientId = [string]$values.ClientId
    $tenant = [string]$values.TenantId
    Initialize-GitLabEnvironment -ProjectPath $ProjectPath -EnvironmentName $EnvironmentName -ExternalUrl $(if ($RequiresDataverse) { $dataverseUrl } else { '' }) -Protect:$ProtectEnvironment
    if ($RequiresDataverse) {
        if ($dataverseUrl) { Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'DATAVERSE_URL' -Value $dataverseUrl }
        if ($serviceAccount) { Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'DATAVERSESERVICEACCOUNTUPN' -Value $serviceAccount }
        if ($businessUnit) { Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' -Value $businessUnit }
    }
    elseif ($powerPlatformEnvironmentId) {
        Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'POWER_PLATFORM_ENVIRONMENT_ID' -Value $powerPlatformEnvironmentId
    }
    if ($clientId) { Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'AZURE_CLIENT_ID' -Value $clientId }
    if ($tenant) { Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'AZURE_TENANT_ID' -Value $tenant }
    if ($clientSecret) {
        Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'AZURE_CLIENT_SECRET' -Value $clientSecret -Secret
    }
    elseif ($authChoice -eq 'wif' -and $clientId -and $tenant) {
        try {
            $app = Resolve-EntraIdApplicationByAppId -ApplicationId $clientId -TenantId $tenant
            if ($app -and $app.ApplicationObjectId) {
                if ([string]::IsNullOrWhiteSpace($BranchName)) {
                    throw "A branch name is required to add the GitLab federated credential for environment '$EnvironmentName'."
                }
                $subject = Get-AlmGitLabFederatedSubject -ProjectPath $ProjectPath -BranchName $BranchName
                $credentialName = "alm4d-$EnvironmentName-$BranchName".Replace('/', '-').Replace(' ', '-')
                $null = Add-EntraIdFederatedCredential -ApplicationObjectId ([string]$app.ApplicationObjectId) -TenantId $tenant -Subject $subject -CredentialName $credentialName -Issuer (Get-GitLabBaseUrl) -Provider GitLab
            }
        }
        catch {
            Write-Warning "Could not add the Entra federated credential automatically: $($_.Exception.Message)"
        }
    }
}

function Read-GitLabBranchForm {
    <#
    .SYNOPSIS
        Edits one GitLab branch mapping with a form menu and nested collection editors.
    .DESCRIPTION
        Returns the saved branch state, or null when the user cancels. Development and
        BUILD validation environment names remain restricted to Dev-<branch> and
        Build-<branch> so generated shared jobs can attach them to the branch.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][object]$BranchState,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter()][string]$TenantId = '',
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][bool]$UseProtectedEnvironments = $true,
        [Parameter()][string]$HelpRef = '',
        [Parameter()][switch]$IsNew
    )

    $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'BranchName')
    if ([string]::IsNullOrWhiteSpace($branchName)) { $branchName = $DefaultBranch }
    $deployments = @(Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'DeploymentEnvironments' | ForEach-Object {
            if ($null -eq $_) { return }
            [pscustomobject]@{
                ShortName = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName')
                ScheduledAnalysisEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ScheduledAnalysisEnabled')
            }
        })
    $buildEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'BuildValidationEnabled')
    $buildBaseline = [string](Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'BuildValidationBaselineRelease')
    while ($true) {
        $devName = "Dev-$branchName"
        $buildLabel = if ($buildEnabled) { "Build-$branchName" } else { 'Disabled' }
        $deploymentLabel = if ($deployments.Count -eq 0) { 'None' } else { @($deployments | ForEach-Object { $_.ShortName }) -join ', ' }
        $items = @(
            "Branch name: $branchName"
            "Development environment: $devName"
            "Deployment environments: $deploymentLabel"
            "BUILD validation: $buildLabel"
            'Edit deployment environments'
            'Configure environment variables and credentials'
            'Save branch'
            'Cancel'
        )
        $sections = @(
            [pscustomobject]@{
                Title      = 'Branch'
                StartIndex = 0
                ItemCount  = 4
                Layout     = 'Form'
                Columns    = @('Setting', 'Value')
                Rows       = @(
                    [pscustomobject]@{ Cells = @('Branch name', $branchName) }
                    [pscustomobject]@{ Cells = @('Development environment', $devName) }
                    [pscustomobject]@{ Cells = @('Deployment environments', $deploymentLabel) }
                    [pscustomobject]@{ Cells = @('BUILD validation', $buildLabel) }
                )
            },
            [pscustomobject]@{ Title = 'Actions'; StartIndex = 4; ItemCount = 4; IsAction = $true }
        )
        $branchTitle = if ($IsNew) { "New branch '$branchName'" } else { "Branch '$branchName'" }
        $selection = Select-FromMenu `
            -Title $branchTitle `
            -Items $items `
            -MenuSections $sections `
            -PromptGuidanceLines @('Development environments use Dev-<branch> and BUILD validation uses Build-<branch>. Deployment environment names are unrestricted.') `
            -PromptGuidanceDocRelativePath 'docs/usage/branching-strategies.md' `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection -or $selection -eq 7) { return $null }
        switch ($selection) {
            0 {
                $value = Read-TextWithDefault -Prompt 'Branch name' -DefaultValue $branchName
                if ([string]::IsNullOrWhiteSpace($value)) { Write-Host 'A branch name is required.' -ForegroundColor Yellow; continue }
                if ($value -notmatch '^[A-Za-z0-9._/-]+$' -or $value.Contains('..') -or $value.StartsWith('/') -or $value.EndsWith('/') -or $value.EndsWith('.')) {
                    Write-Host "Branch name '$value' is not valid." -ForegroundColor Yellow
                    continue
                }
                $branchName = $value.Trim()
            }
            1 {
                Write-Host "The development environment is generated as Dev-$branchName to match the branch." -ForegroundColor DarkGray
            }
            2 { $deployments = @(Invoke-GitLabDeploymentEnvironmentEditor -Environments $deployments -HelpRef $HelpRef) }
            3 {
                $currentBuild = if ($buildEnabled) { "Build-$branchName" } else { '' }
                $value = Read-TextWithDefault -Prompt 'BUILD validation environment name (blank for none)' -DefaultValue $currentBuild -AllowEmpty
                if ([string]::IsNullOrWhiteSpace($value)) {
                    $buildEnabled = $false
                    $buildBaseline = ''
                }
                elseif ($value.Trim() -ine "Build-$branchName") {
                    Write-Host "GitLab BUILD validation environment must be 'Build-$branchName'." -ForegroundColor Yellow
                }
                else { $buildEnabled = $true }
            }
            4 { $deployments = @(Invoke-GitLabDeploymentEnvironmentEditor -Environments $deployments -HelpRef $HelpRef) }
            5 {
                if (Read-YesNo -Prompt "Configure GitLab environment variables and credentials for branch '$branchName' now?" -DefaultNo) {
                    $environmentNames = @("Dev-$branchName") + @($deployments | ForEach-Object { $_.ShortName })
                    if ($buildEnabled) { $environmentNames += "Build-$branchName" }
                    foreach ($environmentName in @($environmentNames | Select-Object -Unique)) {
                        Set-GitLabEnvironmentCredentials -ProjectPath $ProjectPath -EnvironmentName $environmentName -BranchName $branchName -TenantId $TenantId -RequiresDataverse $RequiresDataverse -ProtectEnvironment:$UseProtectedEnvironments -HelpRef $HelpRef
                    }
                }
            }
            6 {
                if ([string]::IsNullOrWhiteSpace($branchName)) { Write-Host 'A branch name is required before saving.' -ForegroundColor Yellow; continue }
                $buildName = if ($buildEnabled) { "Build-$branchName" } else { '' }
                return [pscustomobject]@{
                    BranchName = $branchName
                    DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = "Dev-$branchName"; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' }
                    DeploymentEnvironments = @($deployments | ForEach-Object { [pscustomobject]@{ ShortName = [string]$_.ShortName; ScheduledAnalysisEnabled = [bool]$_.ScheduledAnalysisEnabled } })
                    BuildValidationEnabled = $buildEnabled
                    BuildValidationEnvironmentName = $buildName
                    BuildValidationEnvironmentConfiguration = if ($buildEnabled) { [pscustomobject]@{ ShortName = $buildName; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' } } else { $null }
                    BuildValidationBaselineRelease = if ($buildEnabled) { $buildBaseline } else { '' }
                }
            }
        }
    }
}

function Invoke-GitLabBranchCollectionEditor {
    <#
    .SYNOPSIS
        Edits GitLab branch mappings with a table, row actions and a form editor.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$BranchStates = @(),
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter()][string]$TenantId = '',
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][bool]$UseProtectedEnvironments = $true,
        [Parameter()][string]$HelpRef = ''
    )

    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($branchState in @($BranchStates)) { if ($null -ne $branchState) { $records.Add($branchState) } }
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $rows = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $records.Count; $index++) {
            $branchState = $records[$index]
            $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BranchName')
            $deployments = @(Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'DeploymentEnvironments' | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName') } | Where-Object { $_ })
            $buildEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnabled')
            $items.Add("Edit branch '$branchName'")
            $actions.Add([pscustomobject]@{ Kind = 'Branch'; Index = $index; Name = $branchName })
            $rows.Add([pscustomobject]@{
                    Cells   = @($branchName, "Dev-$branchName", $(if ($deployments.Count -gt 0) { $deployments -join ', ' } else { 'None' }), $(if ($buildEnabled) { "Build-$branchName" } else { 'Disabled' }))
                    Actions = @([pscustomobject]@{ Name = 'Remove'; Disabled = $false })
                })
        }
        if ($rows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'Branches'
                    StartIndex = 0
                    ItemCount  = $rows.Count
                    Columns    = @('Branch', 'Development', 'Deployment environments', 'BUILD validation')
                    Rows       = $rows.ToArray()
                })
        }
        $actionStart = $items.Count
        $items.Add('Add branch'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{ Title = 'Actions'; StartIndex = $actionStart; ItemCount = 2; IsAction = $true })
        $selection = Select-FromMenu `
            -Title 'Branches and environments' `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PromptGuidanceLines @('Configure each application branch and its deployment environments.') `
            -PromptGuidanceDocRelativePath 'docs/usage/branching-strategies.md' `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { break }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $entry = $actions[$rowAction.Index]
            if ($entry.Kind -ne 'Branch' -or $rowAction.Action -ne 'Remove') { throw 'A GitLab branch table action did not target a branch.' }
            $branchIndex = [int]$entry.Index
            if (Read-YesNo -Prompt "Remove branch '$($records[$branchIndex].BranchName)'?" -DefaultNo) { $records.RemoveAt($branchIndex) }
            continue
        }
        $action = $actions[[int]$selection]
        switch ($action.Kind) {
            'Branch' {
                $updated = Read-GitLabBranchForm -BranchState $records[[int]$action.Index] -DefaultBranch $DefaultBranch -ProjectPath $ProjectPath -TenantId $TenantId -RequiresDataverse $RequiresDataverse -UseProtectedEnvironments $UseProtectedEnvironments -HelpRef $HelpRef
                if ($null -ne $updated) {
                    $duplicate = @(for ($index = 0; $index -lt $records.Count; $index++) {
                            if ($index -ne [int]$action.Index -and [string]$records[$index].BranchName -ieq [string]$updated.BranchName) { $records[$index] }
                        }).Count -gt 0
                    if ($duplicate) { Write-Host "Branch '$($updated.BranchName)' is already configured." -ForegroundColor Yellow }
                    else { $records[[int]$action.Index] = $updated }
                }
            }
            'Add' {
                $newState = [pscustomobject]@{
                    BranchName = $DefaultBranch
                    DevEnvironmentConfiguration = $null
                    DeploymentEnvironments = @()
                    BuildValidationEnabled = $false
                    BuildValidationEnvironmentName = ''
                    BuildValidationEnvironmentConfiguration = $null
                    BuildValidationBaselineRelease = ''
                }
                $updated = Read-GitLabBranchForm -BranchState $newState -DefaultBranch $DefaultBranch -ProjectPath $ProjectPath -TenantId $TenantId -RequiresDataverse $RequiresDataverse -UseProtectedEnvironments $UseProtectedEnvironments -HelpRef $HelpRef -IsNew
                if ($null -ne $updated) {
                    if (@($records | Where-Object { [string]$_.BranchName -ieq [string]$updated.BranchName }).Count -gt 0) {
                        Write-Host "Branch '$($updated.BranchName)' is already configured." -ForegroundColor Yellow
                    }
                    else { $records.Add($updated) }
                }
            }
            'Done' { return @($records.ToArray()) }
        }
    }
    return @($records.ToArray())
}

function Get-GitLabSetupArtifactsPreview {
    <#
    .SYNOPSIS
        Generates setup files in a temporary copy and returns changed file paths.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][object]$State,
        [Parameter()][AllowEmptyString()][string]$DefaultBranch = 'main'
    )

    $previewRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4dataverse-gitlab-preview-" + [guid]::NewGuid().ToString('n'))
    $null = New-Item -ItemType Directory -Path $previewRoot -Force
    try {
        foreach ($item in @(Get-ChildItem -LiteralPath $RepoRoot -Force | Where-Object { $_.Name -ne '.git' })) {
            Copy-Item -LiteralPath $item.FullName -Destination (Join-Path $previewRoot $item.Name) -Recurse -Force
        }
        $branchDefinitions = @($State.BranchStates | ForEach-Object { Convert-GitLabBranchStateToDefinition -BranchState $_ })
        Invoke-GitLabSetupArtifactGeneration -RepoRoot $previewRoot -CopyRoot $CopyRoot -SharedRepository $State.SharedRepository -SharedRef $State.SharedRef -BranchDefinitions $branchDefinitions -PromotionMode $State.PromotionMode -UseProtectedEnvironments $State.UseProtectedEnvironments -RequiresDataverse ([bool]$State.DataverseRequirement.RequiresDataverse) -Playwright $State.Playwright -DefaultBranch $DefaultBranch -RunnerConfiguration $State.RunnerConfiguration -Solutions $(if ($State.SolutionsChanged -and $State.SolutionResult) { @($State.SolutionResult.Solutions) } else { $null }) -Data $(if ($State.DataEntriesChanged) { @($State.DataEntries) } else { $null }) -DataJobSettings $(if ($State.DataJobSettingsChanged) { $State.DataJobSettings } else { $null }) -AssetsAndHooks $(if ($State.AssetsAndHooksChanged) { $State.AssetsAndHooks } else { $null }) -ClassicPowerPagesSites $(if ($State.ClassicPowerPagesSitesChanged) { @($State.ClassicPowerPagesSites) } else { $null }) -BuildValidationEnabled (@($State.BranchStates | Where-Object { $_.BuildValidationEnabled }).Count -gt 0) -SolutionCheckerSettings $null -RuntimeDependencies $(if ($State.RuntimeDependenciesChanged) { $State.RuntimeDependencies } else { $null }) -RuntimeDependencyDefaults $State.RuntimeDependencyDefaults -BuildExportTuning $(if ($State.BuildExportTuningChanged) { $State.BuildExportTuning } else { $null }) -Modules $(if ($State.ModulesChanged) { $State.Modules } else { $null }) -ProviderOptions @{ GitLabDeploymentPromotionMode = $State.PromotionMode; GitLabUseProtectedEnvironments = $State.UseProtectedEnvironments } -ConfigurationSettings $State.ConfigurationSettings
        $changes = [System.Collections.Generic.List[object]]::new()
        foreach ($file in @(Get-ChildItem -LiteralPath $previewRoot -Recurse -File -Force)) {
            $relative = [System.IO.Path]::GetRelativePath($previewRoot, $file.FullName).Replace('\', '/')
            $original = Join-Path $RepoRoot ($relative -replace '/', [System.IO.Path]::DirectorySeparatorChar)
            $before = if (Test-Path -LiteralPath $original -PathType Leaf) { [System.IO.File]::ReadAllText($original) } else { '' }
            $after = [System.IO.File]::ReadAllText($file.FullName)
            if ($before -cne $after) {
                $changes.Add([pscustomobject]@{ Path = $relative; Status = if (Test-Path -LiteralPath $original) { 'Modified' } else { 'Added' } })
            }
        }
        return @($changes.ToArray())
    }
    finally {
        Remove-Item -LiteralPath $previewRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Get-GitLabApplyConfigFileChange {
    <#
    .SYNOPSIS
        Builds reviewable before/after file changes from generated working-tree edits.
    .DESCRIPTION
        Reads the generated GitLab setup changes left in CloneRoot by
        Invoke-GitLabSetupArtifactGeneration. Tracked files compare against HEAD and
        newly generated files are reported as Added so the shared review UI can show
        file details and diffs.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][string]$RepositoryPath)

    $statusLines = @(& git -C $RepositoryPath status --porcelain --untracked-files=all 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "Could not inspect generated GitLab setup changes: $($statusLines -join ' ')" }
    $changes = [System.Collections.Generic.List[object]]::new()
    foreach ($line in $statusLines) {
        $text = [string]$line
        if ($text.Length -lt 4) { continue }
        $statusCode = $text.Substring(0, 2)
        $relativePath = $text.Substring(3).Trim()
        if ($relativePath -match '^".*"$') {
            try { $relativePath = [string]($relativePath | ConvertFrom-Json) } catch { $relativePath = $relativePath.Trim('"') }
        }
        if ($relativePath -match ' -> ') { $relativePath = @($relativePath -split ' -> ')[-1] }
        $fullPath = Join-Path $RepositoryPath ($relativePath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        $status = if ($statusCode -eq '??' -or $statusCode -match 'A') {
            'Added'
        }
        elseif ($statusCode -match 'D') {
            'Deleted'
        }
        else {
            'Modified'
        }
        $beforeContent = $null
        if ($status -ne 'Added') {
            $beforeLines = @(& git -C $RepositoryPath show "HEAD:$relativePath" 2>$null)
            if ($LASTEXITCODE -eq 0) { $beforeContent = $beforeLines -join "`n" }
        }
        $afterContent = if ($status -ne 'Deleted' -and (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            [System.IO.File]::ReadAllText($fullPath)
        }
        else {
            $null
        }
        $changes.Add([pscustomobject]@{
                Path          = $relativePath
                Status        = $status
                BeforeContent = $beforeContent
                AfterContent  = $afterContent
            })
    }
    return @($changes.ToArray())
}

function Invoke-GitLabApplyConfig {
    <#
    .SYNOPSIS
        Regenerates GitLab pipeline files from committed alm-config.psd1.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter()][string]$DefaultBranch = 'main',
        [Parameter()][switch]$PreviewOnly,
        [Parameter()][switch]$Commit
    )

    $configPath = Join-Path $CloneRoot 'alm-config.psd1'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "alm-config.psd1 was not found in '$ProjectPath'."
    }
    $config = Get-AlmConfigForSetup -ConfigPath $configPath
    [void](Assert-AlmSetupConfigurationForApply -Configuration $config -Provider GitLab)
    $sharedRepository = [string](Get-OptionalObjectPropertyValue -InputObject $config -PropertyName 'repository')
    $sharedRef = [string](Get-OptionalObjectPropertyValue -InputObject $config -PropertyName 'ref')
    $branchDefinitions = @(Get-GitLabBranchDefinitionsFromConfig -Config $config)
    $promotionMode = [string](Get-OptionalObjectPropertyValue -InputObject $config -PropertyName 'GitLabDeploymentPromotionMode')
    if ($promotionMode -notin @('manual', 'environment-approval')) { $promotionMode = 'manual' }
    $useProtected = Get-OptionalObjectPropertyValue -InputObject $config -PropertyName 'GitLabUseProtectedEnvironments'
    if ($null -eq $useProtected) { $useProtected = $true }
    $runnerConfiguration = Get-SetupRunnerConfiguration -Configuration $config
    $playwright = Get-SetupPlaywrightTestConfiguration -Config $config
    $requiresDataverse = [bool](Get-SetupDataverseRequirementConfiguration -Config $config).RequiresDataverse
    $providerOptions = @{ GitLabDeploymentPromotionMode = $promotionMode; GitLabUseProtectedEnvironments = [bool]$useProtected }
    $configurationSettings = [ordered]@{}
    if ($config.Contains('environmentValueSources') -and $null -ne $config['environmentValueSources']) { $configurationSettings['environmentValueSources'] = $config['environmentValueSources'] }
    if ($config.Contains('staticAnalysis') -and $null -ne $config['staticAnalysis']) { $configurationSettings['staticAnalysis'] = $config['staticAnalysis'] }
    if ($config.Contains('warningSuppressions')) { $configurationSettings['warningSuppressions'] = @(Get-SetupWarningSuppressionConfiguration -Config $config) }
    if ($config.Contains('warningErrors')) { $configurationSettings['warningErrors'] = @(Get-SetupWarningErrorConfiguration -Config $config) }
    if ($config.Contains('deploymentAssurance')) { $configurationSettings['deploymentAssurance'] = $config['deploymentAssurance'] }
    if ($config.Contains('requiresDataverse')) { $configurationSettings['requiresDataverse'] = [bool]$config['requiresDataverse'] }
    if ($config.Contains('playwright')) { $configurationSettings['playwright'] = ConvertTo-SetupPlaywrightConfigurationData -Configuration $playwright }
    if ($config.Contains('sharepointpnp')) { $configurationSettings['sharepointpnp'] = $config['sharepointpnp'] }
    if ($config.Contains('fabric') -or $config.Contains('fabricCliVersion')) {
        $fabric = Get-SetupFabricConfiguration -Config $config
        $configurationSettings['fabric'] = @{ workspaces = @($fabric.Workspaces) }
    }
    $buildValidationEnabled = @($branchDefinitions | Where-Object { $_.BuildValidationEnabled }).Count -gt 0
    if ($config.Contains('runner')) { $configurationSettings['runner'] = $runnerConfiguration }
    Invoke-GitLabSetupArtifactGeneration -RepoRoot $CloneRoot -CopyRoot $CopyRoot -SharedRepository $sharedRepository -SharedRef $sharedRef -BranchDefinitions $branchDefinitions -PromotionMode $promotionMode -UseProtectedEnvironments ([bool]$useProtected) -RequiresDataverse $requiresDataverse -Playwright $playwright -DefaultBranch $DefaultBranch -RunnerConfiguration $runnerConfiguration -BuildValidationEnabled $buildValidationEnabled -ProviderOptions $providerOptions -ConfigurationSettings $configurationSettings -Solutions $null -Data $null -DataJobSettings $null -AssetsAndHooks $null -ClassicPowerPagesSites $null -SolutionCheckerSettings $null -RuntimeDependencies $null -RuntimeDependencyDefaults $null -BuildExportTuning $null -Modules $null -PreserveSolutionCheck
    $fileChanges = @(Get-GitLabApplyConfigFileChange -RepositoryPath $CloneRoot)
    if ($fileChanges.Count -eq 0) {
        $noChangeMessage = 'No generated file changes are needed.'
        if ($PreviewOnly) { Write-Host $noChangeMessage -ForegroundColor Green }
        return [pscustomobject]@{
            Published = $false
            Mode      = if ($PreviewOnly) { 'Preview' } else { 'None' }
            Changes   = @()
            Branch    = $DefaultBranch
            Commit    = ''
            PullRequestUrl = ''
            Message   = $noChangeMessage
        }
    }

    $defaultCommitMessage = 'Apply alm-config.psd1 settings for all configured branches'
    $defaultPullRequestDescription = 'This merge request regenerates the GitLab CI pipeline files from the committed alm-config.psd1 settings for all configured branches.'
    if ($PreviewOnly) {
        Show-SetupFileChangeSummary -FileChanges $fileChanges
        return [pscustomobject]@{
            Published = $false
            Mode      = 'Preview'
            Changes   = @($fileChanges)
            Branch    = $DefaultBranch
            Commit    = ''
            PullRequestUrl = ''
            Message   = 'Generated file changes are shown for review; nothing was published.'
        }
    }

    if ($Commit) {
        $publishPlan = [pscustomobject]@{
            Mode                   = 'PullRequest'
            BranchName             = Get-DefaultSetupBranchName -BaseBranch $DefaultBranch -Context 'apply-config'
            TargetBranch           = $DefaultBranch
            CommitMessage          = $defaultCommitMessage
            PullRequestTitle       = $defaultCommitMessage
            PullRequestDescription = $defaultPullRequestDescription
        }
        return Publish-GitLabRepoChange -RepositoryPath $CloneRoot -ProjectPath $ProjectPath -BranchName $publishPlan.BranchName -TargetBranch $publishPlan.TargetBranch -CommitMessage $publishPlan.CommitMessage -PullRequestTitle ([string]$publishPlan.PullRequestTitle) -PullRequestDescription ([string]$publishPlan.PullRequestDescription) -Mode $publishPlan.Mode
    }

    $summaryAction = {
        Show-KeyValueSummaryTable -Heading 'Apply configuration summary' -Values ([ordered]@{
            'Project'                 = $ProjectPath
            'Default branch'          = $DefaultBranch
            'Generated file changes'  = [string]@($fileChanges).Count
        })
    }
    Show-SetupChangeReview `
        -FileChanges $fileChanges `
        -ResourceChangeNote 'ApplyConfig only modifies repository files; it does not provision GitLab, Entra ID or Dataverse resources.' `
        -SummaryAction $summaryAction
    $publishPlan = Get-SetupSingleBranchPublishPlan `
        -ProviderName 'GitLab' `
        -RepositoryName $ProjectPath `
        -DefaultBranch $DefaultBranch `
        -BranchStates @($branchDefinitions) `
        -DefaultCommitMessage $defaultCommitMessage `
        -DefaultPullRequestDescription $defaultPullRequestDescription `
        -DocRelativePath 'docs/setup/apply-committed-config.md' `
        -Ref $sharedRef
    $publicationTarget = Get-SetupReviewPublicationTarget `
        -RepositoryName $ProjectPath `
        -RepositoryUrl "$(Get-GitLabBaseUrl)/$ProjectPath" `
        -PublishPlan $publishPlan
    $confirmation = Confirm-SetupApplyPlan `
        -ProviderName 'GitLab CI' `
        -TargetName $ProjectPath `
        -FileChanges $fileChanges `
        -ResourceChanges @() `
        -PublicationTarget $publicationTarget
    if (-not $confirmation.Confirmed) {
        return [pscustomobject]@{
            Published = $false
            Mode      = 'Cancelled'
            Changes   = @($fileChanges)
            Branch    = [string]$publishPlan.BranchName
            Commit    = ''
            PullRequestUrl = ''
            Message   = 'No changes were published.'
        }
    }
    return Publish-GitLabRepoChange -RepositoryPath $CloneRoot -ProjectPath $ProjectPath -BranchName $publishPlan.BranchName -TargetBranch $publishPlan.TargetBranch -CommitMessage $publishPlan.CommitMessage -PullRequestTitle ([string]$publishPlan.PullRequestTitle) -PullRequestDescription ([string]$publishPlan.PullRequestDescription) -Mode $publishPlan.Mode
}

function Read-GitLabSetupMainMenu {
    <#
    .SYNOPSIS
        Shows the GitLab setup overview and returns the selected action.
    .DESCRIPTION
        Presents branches and solutions as tables with row actions and setup options
        as a two-column form section. Every selection returns a descriptor consumed
        by the guided setup loop.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][object]$State,
        [Parameter()][string]$HelpRef = ''
    )

    $items = [System.Collections.Generic.List[string]]::new()
    $actions = [System.Collections.Generic.List[object]]::new()
    $sections = [System.Collections.Generic.List[object]]::new()
    $branchStates = @($State.BranchStates)
    if ($branchStates.Count -gt 0) {
        $rows = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $branchStates.Count; $index++) {
            $branchState = $branchStates[$index]
            $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BranchName')
            $deployments = @(Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'DeploymentEnvironments' | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName') } | Where-Object { $_ })
            $buildEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnabled')
            $items.Add("Edit branch '$branchName'")
            $actions.Add([pscustomobject]@{ Kind = 'Branch'; Index = $index; Name = $branchName })
            $rows.Add([pscustomobject]@{
                    Cells   = @($branchName, "Dev-$branchName", $(if ($deployments.Count -gt 0) { $deployments -join ', ' } else { 'None' }), $(if ($buildEnabled) { "Build-$branchName" } else { 'Disabled' }))
                    Actions = @([pscustomobject]@{ Name = 'Remove'; Disabled = $false })
                })
        }
        $sections.Add([pscustomobject]@{
                Title      = 'Configured branches'
                StartIndex = 0
                ItemCount  = $rows.Count
                Layout     = 'Table'
                Columns    = @('Branch', 'Development', 'Deployment environments', 'BUILD validation')
                Rows       = $rows.ToArray()
            })
    }
    $solutions = if ($null -ne $State.SolutionResult) { @($State.SolutionResult.Solutions | Where-Object { $null -ne $_ }) } else { @() }
    if ($solutions.Count -gt 0) {
        $solutionStart = $items.Count
        $solutionRows = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $solutions.Count; $index++) {
            $solution = $solutions[$index]
            $name = [string](Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'name')
            if ([string]::IsNullOrWhiteSpace($name)) { $name = [string](Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'uniquename') }
            $unmanaged = if ([bool](Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'deployUnmanaged')) { 'Yes' } else { 'No' }
            $items.Add("Edit solution '$name'")
            $actions.Add([pscustomobject]@{ Kind = 'Solution'; Index = $index; Name = $name })
            $solutionRows.Add([pscustomobject]@{
                    Cells   = @([string]($index + 1), $name, $unmanaged)
                    Actions = @(
                        [pscustomobject]@{ Name = 'Remove'; Disabled = $false }
                        [pscustomobject]@{ Name = 'MoveUp'; Disabled = ($index -eq 0) }
                        [pscustomobject]@{ Name = 'MoveDown'; Disabled = ($index -eq ($solutions.Count - 1)) }
                    )
                })
        }
        $sections.Add([pscustomobject]@{
                Title      = 'Solutions in deployment order'
                StartIndex = $solutionStart
                ItemCount  = $solutionRows.Count
                Layout     = 'Table'
                Columns    = @('Order', 'Solution', 'Deploy unmanaged')
                Rows       = $solutionRows.ToArray()
            })
    }
    $optionStart = $items.Count
    $promotionMode = if ([string]$State.PromotionMode -eq 'environment-approval') { 'environment-approval' } else { 'manual' }
    $protectedLabel = if ([bool]$State.UseProtectedEnvironments) { 'Yes' } else { 'No' }
    $requiresDataverse = if ([bool]$State.DataverseRequirement.RequiresDataverse) { 'Yes' } else { 'No' }
    $optionRows = @(
        [pscustomobject]@{ Cells = @('Shared repository', [string]$State.SharedRepository) }
        [pscustomobject]@{ Cells = @('Shared ref', [string]$State.SharedRef) }
        [pscustomobject]@{ Cells = @('Promotion mode', $promotionMode) }
        [pscustomobject]@{ Cells = @('Protect deployment environments', $protectedLabel) }
        [pscustomobject]@{ Cells = @('Dataverse requirement', $requiresDataverse) }
        [pscustomobject]@{ Cells = @('Job runners', 'Configured') }
    )
    $optionKeys = @('SharedRepository', 'SharedRef', 'Promotion', 'ProtectedEnvironments', 'DataverseRequirement', 'Runners')
    for ($index = 0; $index -lt $optionKeys.Count; $index++) {
        $items.Add("$(($optionRows[$index]).Cells[0]): $(($optionRows[$index]).Cells[1])")
        $actions.Add([pscustomobject]@{ Kind = 'Option'; Name = $optionKeys[$index] })
    }
    $sections.Add([pscustomobject]@{
            Title      = 'Setup options'
            StartIndex = $optionStart
            ItemCount  = $optionRows.Count
            Layout     = 'Form'
            Columns    = @('Setting', 'Value')
            Rows       = $optionRows
        })
    $actionStart = $items.Count
    $actionDefinitions = @(
        @{ Kind = 'AddBranch'; Label = 'Add branch' }
        @{ Kind = 'AddSolution'; Label = 'Add solution' }
        @{ Kind = 'Advanced'; Label = 'Advanced settings' }
        @{ Kind = 'Preview'; Label = 'Preview changes' }
        @{ Kind = 'Apply'; Label = 'Apply changes' }
        @{ Kind = 'Exit'; Label = 'Exit' }
    )
    foreach ($definition in $actionDefinitions) { $items.Add([string]$definition.Label); $actions.Add([pscustomobject]@{ Kind = [string]$definition.Kind }) }
    $sections.Add([pscustomobject]@{ Title = 'Actions'; StartIndex = $actionStart; ItemCount = $actionDefinitions.Count; IsAction = $true })
    $selection = Select-FromMenu `
        -Title "GitLab setup for $ProjectPath" `
        -Items $items.ToArray() `
        -MenuSections $sections.ToArray() `
        -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md' `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection) { return @{ Kind = 'Exit' } }
    $rowAction = Get-SetupMenuRowAction -Selection $selection
    if ($null -ne $rowAction) {
        $rowEntry = $actions[$rowAction.Index]
        return @{ Kind = ('{0}RowAction' -f $rowEntry.Kind); Index = [int]$rowEntry.Index; Action = [string]$rowAction.Action }
    }
    $selectedAction = $actions[[int]$selection]
    return @{ Kind = [string]$selectedAction.Kind; Index = [int](Get-OptionalObjectPropertyValue -InputObject $selectedAction -PropertyName 'Index' -Default 0); Name = [string](Get-OptionalObjectPropertyValue -InputObject $selectedAction -PropertyName 'Name' -Default '') }
}

function Invoke-GitLabGuidedSetup {
    <#
    .SYNOPSIS
        Runs the interactive GitLab setup wizard for one application project.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][string]$TenantId = '',
        [Parameter()][string]$SharedRepository = '',
        [Parameter()][string]$SharedRef = '',
        [Parameter()][switch]$PreviewOnly,
        [Parameter()][switch]$OverrideSharedSource
    )

    $state = Get-GitLabSetupState -RepoRoot $CloneRoot
    if ($OverrideSharedSource) {
        if (-not [string]::IsNullOrWhiteSpace($SharedRepository)) { $state.SharedRepository = $SharedRepository }
        if (-not [string]::IsNullOrWhiteSpace($SharedRef)) { $state.SharedRef = $SharedRef }
    }
    else {
        if ([string]::IsNullOrWhiteSpace($state.SharedRepository)) { $state.SharedRepository = $SharedRepository }
        if ([string]::IsNullOrWhiteSpace($state.SharedRef)) { $state.SharedRef = $SharedRef }
    }
    if ([string]::IsNullOrWhiteSpace($state.SharedRepository)) { $state.SharedRepository = 'ALM4Dataverse/ALM4Dataverse' }
    if ([string]::IsNullOrWhiteSpace($state.SharedRef)) { $state.SharedRef = 'main' }
    $helpRef = $state.SharedRef

    while ($true) {
        $menuSelection = Read-GitLabSetupMainMenu -ProjectPath $ProjectPath -State $state -HelpRef $helpRef
        switch ($menuSelection.Kind) {
            'Exit' { return }
            'BranchRowAction' {
                if ($menuSelection.Action -eq 'Remove' -and $menuSelection.Index -ge 0 -and $menuSelection.Index -lt @($state.BranchStates).Count) {
                    $branchName = [string]$state.BranchStates[$menuSelection.Index].BranchName
                    if (Read-YesNo -Prompt "Remove branch '$branchName'?" -DefaultNo) {
                        $state.BranchStates = @(for ($index = 0; $index -lt @($state.BranchStates).Count; $index++) { if ($index -ne $menuSelection.Index) { $state.BranchStates[$index] } })
                    }
                }
            }
            'SolutionRowAction' {
                $solutions = @($state.SolutionResult.Solutions)
                $solutionIndex = [int]$menuSelection.Index
                if ($solutionIndex -ge 0 -and $solutionIndex -lt $solutions.Count) {
                    if ($menuSelection.Action -eq 'Remove') {
                        $name = [string](Get-OptionalObjectPropertyValue -InputObject $solutions[$solutionIndex] -PropertyName 'name')
                        if (Read-YesNo -Prompt "Remove solution '$name'?" -DefaultNo) {
                            $state.SolutionResult = [pscustomobject]@{ Solutions = @(for ($index = 0; $index -lt $solutions.Count; $index++) { if ($index -ne $solutionIndex) { $solutions[$index] } }) }
                            $state.SolutionsChanged = $true
                        }
                    }
                    else {
                        $targetIndex = if ($menuSelection.Action -eq 'MoveUp') { $solutionIndex - 1 } else { $solutionIndex + 1 }
                        if ($targetIndex -ge 0 -and $targetIndex -lt $solutions.Count) {
                            $moving = $solutions[$solutionIndex]
                            $solutions[$solutionIndex] = $solutions[$targetIndex]
                            $solutions[$targetIndex] = $moving
                            $state.SolutionResult = [pscustomobject]@{ Solutions = @($solutions) }
                            $state.SolutionsChanged = $true
                        }
                    }
                }
            }
            'Branch' {
                $branchIndex = [int]$menuSelection.Index
                if ($branchIndex -ge 0 -and $branchIndex -lt @($state.BranchStates).Count) {
                    $updated = Read-GitLabBranchForm -BranchState $state.BranchStates[$branchIndex] -DefaultBranch $DefaultBranch -ProjectPath $ProjectPath -TenantId $TenantId -RequiresDataverse ([bool]$state.DataverseRequirement.RequiresDataverse) -UseProtectedEnvironments ([bool]$state.UseProtectedEnvironments) -HelpRef $helpRef
                    if ($null -ne $updated) {
                        $duplicate = @(for ($index = 0; $index -lt @($state.BranchStates).Count; $index++) {
                                if ($index -ne $branchIndex -and [string]$state.BranchStates[$index].BranchName -ieq [string]$updated.BranchName) { $state.BranchStates[$index] }
                            }).Count -gt 0
                        if ($duplicate) { Write-Host "Branch '$($updated.BranchName)' is already configured." -ForegroundColor Yellow }
                        else { $state.BranchStates[$branchIndex] = $updated }
                    }
                }
            }
            'Solution' {
                $solutionIndex = [int]$menuSelection.Index
                $solutions = @($state.SolutionResult.Solutions)
                if ($solutionIndex -ge 0 -and $solutionIndex -lt $solutions.Count) {
                    $updated = Read-GitLabSolutionForm -Solution (ConvertTo-GitLabSolutionRecord -Solution $solutions[$solutionIndex]) -Title "Edit solution '$($menuSelection.Name)'" -HelpRef $helpRef
                    if ($null -ne $updated) {
                        $duplicate = @(for ($index = 0; $index -lt $solutions.Count; $index++) {
                                if ($index -ne $solutionIndex -and [string](Get-OptionalObjectPropertyValue -InputObject $solutions[$index] -PropertyName 'name') -ieq [string]$updated['name']) { $solutions[$index] }
                            }).Count -gt 0
                        if ($duplicate) { Write-Host "Solution '$($updated['name'])' is already configured." -ForegroundColor Yellow }
                        else {
                            $solutions[$solutionIndex] = $updated
                            $state.SolutionResult = [pscustomobject]@{ Solutions = @($solutions) }
                            $state.SolutionsChanged = $true
                        }
                    }
                }
            }
            'AddBranch' {
                $newState = [pscustomobject]@{
                    BranchName = $DefaultBranch
                    DevEnvironmentConfiguration = $null
                    DeploymentEnvironments = @()
                    BuildValidationEnabled = $false
                    BuildValidationEnvironmentName = ''
                    BuildValidationEnvironmentConfiguration = $null
                    BuildValidationBaselineRelease = ''
                }
                $updated = Read-GitLabBranchForm -BranchState $newState -DefaultBranch $DefaultBranch -ProjectPath $ProjectPath -TenantId $TenantId -RequiresDataverse ([bool]$state.DataverseRequirement.RequiresDataverse) -UseProtectedEnvironments ([bool]$state.UseProtectedEnvironments) -HelpRef $helpRef -IsNew
                if ($null -ne $updated) {
                    if (@($state.BranchStates | Where-Object { [string]$_.BranchName -ieq [string]$updated.BranchName }).Count -gt 0) {
                        Write-Host "Branch '$($updated.BranchName)' is already configured." -ForegroundColor Yellow
                    }
                    else { $state.BranchStates = @($state.BranchStates) + @($updated) }
                }
            }
            'AddSolution' {
                $updated = Read-GitLabSolutionForm -Solution ([ordered]@{ name = ''; deployUnmanaged = $false }) -Title 'Add solution' -HelpRef $helpRef
                if ($null -ne $updated) {
                    $existingSolutions = if ($state.SolutionResult) { @($state.SolutionResult.Solutions) } else { @() }
                    if (@($existingSolutions | Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -ieq [string]$updated['name'] }).Count -gt 0) {
                        Write-Host "Solution '$($updated['name'])' is already configured." -ForegroundColor Yellow
                    }
                    else {
                        $state.SolutionResult = [pscustomobject]@{ Solutions = @($existingSolutions) + @($updated) }
                        $state.SolutionsChanged = $true
                    }
                }
            }
            'Option' {
                switch ($menuSelection.Name) {
                    'SharedRepository' {
                        $value = Read-TextWithDefault -Prompt 'Shared GitLab project path (group/project)' -DefaultValue ([string]$state.SharedRepository)
                        if ($value -match '^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$') { $state.SharedRepository = $value.Trim() }
                        else { Write-Host 'SharedRepository must use group/project format, including nested groups.' -ForegroundColor Yellow }
                    }
                    'SharedRef' {
                        $value = Read-TextWithDefault -Prompt 'Shared project branch, tag or commit' -DefaultValue ([string]$state.SharedRef)
                        if (-not [string]::IsNullOrWhiteSpace($value)) { $state.SharedRef = $value.Trim() }
                    }
                    'Promotion' {
                        $state.PromotionMode = Select-GitLabPromotionMode -CurrentMode ([string]$state.PromotionMode) -HelpRef $helpRef
                    }
                    'ProtectedEnvironments' {
                        $state.UseProtectedEnvironments = Read-YesNo -Prompt 'Protect GitLab deployment environments?' -DefaultNo:(-not [bool]$state.UseProtectedEnvironments)
                    }
                    'DataverseRequirement' {
                        $result = Invoke-SetupDataverseRequirementEditor -Configuration $state.DataverseRequirement -HelpDocRelativePath 'docs/setup/dataverse-requirement.md' -HelpRef $helpRef
                        if ($result.Changed) {
                            $state.DataverseRequirement = $result.Configuration
                            $state.DataverseRequirementChanged = $true
                        }
                    }
                    'Runners' {
                        $state.RunnerConfiguration = Invoke-SetupRunnerConfigurationEditor -Provider GitLab -InitialConfiguration $state.RunnerConfiguration -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef $helpRef
                    }
                }
            }
            'Advanced' {
                while ($true) {
                $advancedLabels = @(
                    'Runtime dependencies'
                    'Build and export tuning'
                    'Infrastructure modules'
                    'Static analysis'
                    'Warning suppressions and error-level warnings'
                    'Playwright UI tests'
                    'Deployment assurance'
                    'Environment value sources'
                    'Configuration settings'
                    'Deployment order'
                    'Dataverse requirement'
                    'Data configuration'
                    'Assets and hooks'
                    'Classic Power Pages sites'
                )
                $advancedDescriptions = @(
                    'PAC CLI, Node.js, Azure CLI and module dependency versions'
                    'Version, export, build and import tuning'
                    'Bicep and Terraform infrastructure modules'
                    'Static analysis and checker settings'
                    'Suppress or elevate configuration warning rules'
                    'Playwright UI test workflow settings'
                    'Preflight, verification and backup assurance'
                    'Repository files and Key Vault value sources'
                    'Power Platform environment settings'
                    'Hook stages and dependencies between operations'
                    'Whether every environment includes Dataverse'
                    'Configuration data export entries and jobs'
                    'Deployment asset files and hook scripts'
                    'Classic Power Pages site configurations'
                )
                $advancedItems = @($advancedLabels) + @('Back')
                $advancedRows = @(for ($index = 0; $index -lt $advancedLabels.Count; $index++) {
                        [pscustomobject]@{ Cells = @($advancedLabels[$index], $advancedDescriptions[$index]) }
                    })
                $advancedSections = @(
                    [pscustomobject]@{ Title = 'Advanced settings'; StartIndex = 0; ItemCount = $advancedRows.Count; Columns = @('Setting', 'Purpose'); Rows = $advancedRows }
                    [pscustomobject]@{ Title = 'Actions'; StartIndex = $advancedRows.Count; ItemCount = 1; IsAction = $true }
                )
                $advancedSelection = Select-FromMenu `
                    -Title 'Advanced settings' `
                    -Items $advancedItems `
                    -MenuSections $advancedSections `
                    -PromptGuidanceDocRelativePath 'docs/setup/advanced-settings.md' `
                    -PromptGuidanceRef $helpRef
                if ($null -eq $advancedSelection -or $advancedSelection -eq $advancedLabels.Count) { break }
                switch ($advancedSelection) {
                    0 {
                        $dependencyItems = @('PacCliVersion', 'NodeVersion', 'AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion', 'ScriptDependencies', 'NuGetDependencies')
                        $dependencyDescriptions = @('PAC CLI version', 'Node.js version', 'Azure CLI version', 'Bicep CLI version', 'Terraform CLI version', 'PowerShell module versions', 'NuGet package versions')
                        $dependencyRows = @(for ($index = 0; $index -lt $dependencyItems.Count; $index++) { [pscustomobject]@{ Cells = @($dependencyItems[$index], $dependencyDescriptions[$index]) } })
                        $dependencySections = @(
                            [pscustomobject]@{ Title = 'Runtime dependencies'; StartIndex = 0; ItemCount = $dependencyRows.Count; Columns = @('Dependency', 'Purpose'); Rows = $dependencyRows }
                            [pscustomobject]@{ Title = 'Actions'; StartIndex = $dependencyRows.Count; ItemCount = 1; IsAction = $true }
                        )
                        $dependencyIndex = Select-FromMenu -Title 'Runtime dependency' -Items (@($dependencyItems) + @('Back')) -MenuSections $dependencySections -PromptGuidanceDocRelativePath 'docs/setup/runtime-dependencies.md' -PromptGuidanceRef $helpRef
                        if ($null -ne $dependencyIndex -and $dependencyIndex -lt $dependencyItems.Count) {
                            $state.RuntimeDependencies = Invoke-SetupRuntimeDependencyEditor -Item $dependencyItems[$dependencyIndex] -Configuration $state.RuntimeDependencies -Defaults $state.RuntimeDependencyDefaults -HelpRef $helpRef
                            $state.RuntimeDependenciesChanged = $true
                        }
                    }
                    1 {
                        $scopeItems = @('Version', 'Export', 'Build', 'Import')
                        $scopeDescriptions = @('Build version numbering', 'Export tuning', 'Build tuning', 'Import tuning')
                        $scopeRows = @(for ($index = 0; $index -lt $scopeItems.Count; $index++) { [pscustomobject]@{ Cells = @($scopeItems[$index], $scopeDescriptions[$index]) } })
                        $scopeSections = @(
                            [pscustomobject]@{ Title = 'Build and export tuning scope'; StartIndex = 0; ItemCount = $scopeRows.Count; Columns = @('Scope', 'Purpose'); Rows = $scopeRows }
                            [pscustomobject]@{ Title = 'Actions'; StartIndex = $scopeRows.Count; ItemCount = 1; IsAction = $true }
                        )
                        $scopeIndex = Select-FromMenu -Title 'Build and export tuning scope' -Items (@($scopeItems) + @('Back')) -MenuSections $scopeSections -PromptGuidanceDocRelativePath 'docs/setup/build-export-tuning.md' -PromptGuidanceRef $helpRef
                        if ($null -ne $scopeIndex -and $scopeIndex -lt $scopeItems.Count) {
                            $state.BuildExportTuning = Invoke-SetupBuildExportTuningEditor -Settings $state.BuildExportTuning -Scope $scopeItems[$scopeIndex] -HelpDocRelativePath 'docs/setup/build-export-tuning.md' -HelpRef $helpRef
                            $state.BuildExportTuningChanged = $true
                        }
                    }
                    2 {
                        $null = Invoke-SetupModuleEditor -Configuration $state.Modules -RepositoryRoot $CloneRoot -RepositoryBranch $DefaultBranch -HelpDocRelativePath 'docs/usage/adding-azure-resources.md' -HelpRef $helpRef
                        $state.ModulesChanged = $true
                    }
                    3 {
                        $result = Invoke-SetupStaticAnalysisEditor -InitialConfiguration $state.ConfigurationSettings['staticAnalysis'] -HelpRef $helpRef
                        if ($null -ne $result) {
                            $state.ConfigurationSettings['staticAnalysis'] = $result.Configuration
                        }
                    }
                    4 {
                        $suppressions = @(Get-SetupWarningSuppressionConfiguration -Config $state.Configuration)
                        $errors = @(Get-SetupWarningErrorConfiguration -Config $state.Configuration)
                        $result = Invoke-SetupWarningSuppressionEditor -InitialSuppressions $suppressions -InitialErrors $errors -HelpDocRelativePath 'docs/config/configuration-warnings.md' -HelpRef $helpRef
                        if ($result.Changed) {
                            $state.ConfigurationSettings['warningSuppressions'] = @($result.Suppressions)
                            $state.ConfigurationSettings['warningErrors'] = @($result.Errors)
                        }
                    }
                    5 {
                        $result = Invoke-SetupPlaywrightTestEditor -Configuration (ConvertTo-SetupPlaywrightConfigurationData -Configuration $state.Playwright) -RepositoryRoot $CloneRoot -BranchStates @($state.BranchStates) -HelpRef $helpRef
                        if ($result.Changed) { $state.Playwright = $result.Configuration; $state.PlaywrightChanged = $true }
                    }
                    6 {
                        $result = Invoke-SetupDeploymentAssuranceEditor -Configuration $state.Assurance -KnownEnvironments @(Get-SetupDeploymentAssuranceKnownEnvironmentName -BranchStates @($state.BranchStates)) -HelpDocRelativePath 'docs/usage/deployment-assurance.md' -HelpRef $helpRef
                        if ($null -ne $result -and $result.Changed) { $state.Assurance = $result.Configuration; $state.AssuranceChanged = $true }
                    }
                    7 {
                        $state.ConfigurationSettings['environmentValueSources'] = Invoke-SetupEnvironmentValueSourceEditor -InitialSources $state.ConfigurationSettings['environmentValueSources'] -EnvironmentNames @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($state.BranchStates) | ForEach-Object { $_.ShortName }) -TenantId $TenantId -DefaultBranch $DefaultBranch -HelpRef $helpRef
                    }
                    8 {
                        $state.ConfigurationSettings = Invoke-SetupConfigurationSettingsEditor -InitialSettings $state.ConfigurationSettings -TenantId $TenantId -HelpDocRelativePath 'docs/setup/configuration-settings.md' -HelpRef $helpRef
                    }
                    9 {
                        $wizardState = [pscustomobject]@{
                            DataEntries = @($state.DataEntries); Modules = $state.Modules; SharePointPnp = [pscustomobject]@{ Sets = @() }
                            ClassicPowerPagesSites = @($state.ClassicPowerPagesSites); SolutionResult = $state.SolutionResult; Cmr = [pscustomobject]@{ Apps = @() }
                            AssetsAndHooks = $state.AssetsAndHooks
                        }
                        $result = Invoke-SetupDeploymentOrderEditor -WizardState $wizardState -RepositoryRoot $CloneRoot -HelpDocRelativePath 'docs/setup/deployment-ordering.md' -HelpRef $helpRef
                        if ($null -ne $result -and $result.AssetsAndHooksChanged) { $state.AssetsAndHooks = $result.AssetsAndHooks; $state.AssetsAndHooksChanged = $true }
                    }
                    10 {
                        $result = Invoke-SetupDataverseRequirementEditor -Configuration $state.DataverseRequirement -HelpDocRelativePath 'docs/setup/dataverse-requirement.md' -HelpRef $helpRef
                        if ($result.Changed) { $state.DataverseRequirement = $result.Configuration; $state.DataverseRequirementChanged = $true }
                    }
                    11 {
                        $result = Invoke-SetupDataConfigurationEditor -Entries @($state.DataEntries) -JobSettings $state.DataJobSettings -RepositoryRoot $CloneRoot -RepositoryBranch $DefaultBranch -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' -HelpRef $helpRef
                        if ($null -ne $result) {
                            if ($result.EntriesChanged) { $state.DataEntries = @($result.Entries); $state.DataEntriesChanged = $true }
                            if ($result.JobSettingsChanged) { $state.DataJobSettings = $result.JobSettings; $state.DataJobSettingsChanged = $true }
                        }
                    }
                    12 {
                        $result = Invoke-SetupDeploymentAssetAndHookEditor -RepositoryRoot $CloneRoot -Configuration $state.AssetsAndHooks -DataPath @($state.DataEntries | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'path') }) -RepositoryBranch $DefaultBranch -HelpDocRelativePath 'docs/usage/writing-hooks.md' -HelpRef $helpRef
                        if ($null -ne $result -and $result.Changed) { $state.AssetsAndHooks = $result.Configuration; $state.AssetsAndHooksChanged = $true }
                    }
                    13 {
                        $result = Invoke-SetupClassicPowerPagesSiteEditor -Site @($state.ClassicPowerPagesSites) -RepositoryRoot $CloneRoot -RepositoryBranch $DefaultBranch -HelpDocRelativePath 'docs/setup/classic-power-pages.md' -HelpRef $helpRef
                        if ($null -ne $result -and $result.Changed) { $state.ClassicPowerPagesSites = @($result.Site); $state.ClassicPowerPagesSitesChanged = $true }
                    }
                }
                }
            }
            'Preview' {
                if (@($state.BranchStates).Count -eq 0) { Write-Host 'Configure at least one branch before previewing.' -ForegroundColor Yellow; continue }
                $changes = @(Get-GitLabSetupArtifactsPreview -RepoRoot $CloneRoot -CopyRoot $CopyRoot -State $state -DefaultBranch $DefaultBranch)
                Write-Host "Preview: $($changes.Count) file(s) would change." -ForegroundColor Cyan
                foreach ($change in $changes) { Write-Host "  $($change.Status): $($change.Path)" }
            }
            'Apply' {
                if (@($state.BranchStates).Count -eq 0) { Write-Host 'Configure at least one branch before applying.' -ForegroundColor Yellow; continue }
                $branchDefinitions = @($state.BranchStates | ForEach-Object { Convert-GitLabBranchStateToDefinition -BranchState $_ })
                $providerOptions = @{ GitLabDeploymentPromotionMode = $state.PromotionMode; GitLabUseProtectedEnvironments = $state.UseProtectedEnvironments }
                $configurationSettings = [ordered]@{}
                foreach ($key in $state.ConfigurationSettings.Keys) { $configurationSettings[[string]$key] = $state.ConfigurationSettings[$key] }
                if ($state.DataverseRequirementChanged) { $configurationSettings['requiresDataverse'] = [bool]$state.DataverseRequirement.RequiresDataverse }
                if ($state.PlaywrightChanged) { $configurationSettings['playwright'] = ConvertTo-SetupPlaywrightConfigurationData -Configuration $state.Playwright }
                if ($state.AssuranceChanged) { $configurationSettings['deploymentAssurance'] = @{ preflight = [bool]$state.Assurance.Preflight; verification = [bool]$state.Assurance.Verification; backup = @{ environments = @($state.Assurance.BackupEnvironments) } } }
                Invoke-GitLabSetupArtifactGeneration -RepoRoot $CloneRoot -CopyRoot $CopyRoot -SharedRepository $state.SharedRepository -SharedRef $state.SharedRef -BranchDefinitions $branchDefinitions -PromotionMode $state.PromotionMode -UseProtectedEnvironments $state.UseProtectedEnvironments -RequiresDataverse ([bool]$state.DataverseRequirement.RequiresDataverse) -Playwright $state.Playwright -DefaultBranch $DefaultBranch -RunnerConfiguration $state.RunnerConfiguration -Solutions $(if ($state.SolutionsChanged -and $state.SolutionResult) { @($state.SolutionResult.Solutions) } else { $null }) -Data $(if ($state.DataEntriesChanged) { @($state.DataEntries) } else { $null }) -DataJobSettings $(if ($state.DataJobSettingsChanged) { $state.DataJobSettings } else { $null }) -AssetsAndHooks $(if ($state.AssetsAndHooksChanged) { $state.AssetsAndHooks } else { $null }) -ClassicPowerPagesSites $(if ($state.ClassicPowerPagesSitesChanged) { @($state.ClassicPowerPagesSites) } else { $null }) -BuildValidationEnabled (@($state.BranchStates | Where-Object { $_.BuildValidationEnabled }).Count -gt 0) -RuntimeDependencies $(if ($state.RuntimeDependenciesChanged) { $state.RuntimeDependencies } else { $null }) -RuntimeDependencyDefaults $state.RuntimeDependencyDefaults -BuildExportTuning $(if ($state.BuildExportTuningChanged) { $state.BuildExportTuning } else { $null }) -Modules $(if ($state.ModulesChanged) { $state.Modules } else { $null }) -ProviderOptions $providerOptions -ConfigurationSettings $configurationSettings
                $fileChanges = @(Get-GitLabApplyConfigFileChange -RepositoryPath $CloneRoot)
                $publishPlan = Get-SetupSingleBranchPublishPlan -ProviderName 'GitLab' -RepositoryName $ProjectPath -DefaultBranch $DefaultBranch -BranchStates @($state.BranchStates) -DefaultCommitMessage 'Configure ALM4Dataverse for GitLab CI' -DefaultPullRequestDescription 'Generated by ALM4Dataverse setup.' -DocRelativePath 'docs/setup/automated-setup.md' -Ref $state.SharedRef
                $publicationTarget = Get-SetupReviewPublicationTarget -RepositoryName $ProjectPath -RepositoryUrl "$(Get-GitLabBaseUrl)/$ProjectPath" -PublishPlan $publishPlan
                $confirmation = Confirm-SetupApplyPlan -ProviderName 'GitLab CI' -TargetName $ProjectPath -FileChanges $fileChanges -ResourceChanges @() -PublicationTarget $publicationTarget
                if (-not $confirmation.Confirmed) { continue }
                $result = Publish-GitLabRepoChange -RepositoryPath $CloneRoot -ProjectPath $ProjectPath -BranchName $publishPlan.BranchName -TargetBranch $publishPlan.TargetBranch -CommitMessage $publishPlan.CommitMessage -PullRequestTitle ([string]$publishPlan.PullRequestTitle) -PullRequestDescription ([string]$publishPlan.PullRequestDescription) -Mode $publishPlan.Mode -NoPush:$PreviewOnly
                Write-Host $result.Message -ForegroundColor Green
                if (-not $PreviewOnly) { return }
            }
        }
    }
}
