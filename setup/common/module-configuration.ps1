function Get-SetupModuleConfiguration {
    <#
    .SYNOPSIS
        Reads the manually configured Bicep and Terraform module list.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $modules = @()
    $shapeError = ''
    if ($Config -and $Config.Contains('modules') -and $null -ne $Config.modules) {
        if ($Config.modules -is [System.Collections.IDictionary] -or
            $Config.modules -isnot [System.Collections.IEnumerable] -or
            $Config.modules -is [string]) {
            $shapeError = 'modules must be an array of hashtables.'
        }
        else {
            $modules = @($Config.modules | ForEach-Object {
                    $copy = [ordered]@{}
                    if ($_ -is [System.Collections.IDictionary]) {
                        foreach ($key in $_.Keys) { $copy[[string]$key] = $_[$key] }
                    }
                    else { $copy = $_ }
                    $copy
                })
        }
    }

    return [pscustomobject]@{
        Modules    = $modules
        ShapeError = $shapeError
    }
}

function Get-SetupModuleConfigurationIssue {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)

    $issues = [System.Collections.Generic.List[object]]::new()
    if (-not [string]::IsNullOrWhiteSpace($Configuration.ShapeError)) {
        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = $Configuration.ShapeError })
        return @($issues.ToArray())
    }

    $index = 0
    foreach ($module in @($Configuration.Modules)) {
        $index++
        if ($module -isnot [System.Collections.IDictionary]) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index must be a hashtable." })
            continue
        }
        $type = [string]$module['type']
        if ($type -notin @('bicep', 'terraform')) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index type must be 'bicep' or 'terraform'." })
        }
        $hasPath = $module.Contains('path')
        if ($module.Contains('source')) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index must use a repository path for built-in deployment; source modules are not supported." })
        }
        if ($module.Contains('source') -and $hasPath) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index must define only one of source or path." })
        }
        if (-not $hasPath -or [string]::IsNullOrWhiteSpace([string]$module['path'])) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index must define a non-empty repository path for built-in deployment." })
        }
        if ($module.Contains('parameters') -and $null -ne $module.parameters -and
            $module.parameters -isnot [System.Collections.IDictionary]) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index parameters must be a hashtable." })
        }
        elseif ($module.Contains('parameters') -and $null -ne $module['parameters']) {
            foreach ($parameterName in $module.parameters.Keys) {
                if ([string]$parameterName -in @(
                    'alm_scope_type',
                    'alm_subscription_id',
                    'alm_resource_group',
                    'alm_location',
                    'alm_management_group_id'
                )) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index parameter '$parameterName' is reserved for the deployment scope." })
                }
                $parameter = $module.parameters[$parameterName]
                $environmentVariable = if ($parameter -is [System.Collections.IDictionary]) { [string]$parameter['env'] } else { [string]$parameter }
                if ([string]::IsNullOrWhiteSpace($environmentVariable)) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index parameter '$parameterName' must name an environment variable." })
                }
            }
        }
        $scope = $module['scope']
        if ($scope -isnot [System.Collections.IDictionary] -or
            [string]$scope['type'] -notin @('resourceGroup', 'subscription', 'managementGroup', 'tenant')) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index must define a valid deployment scope." })
        }
        elseif ([string]$scope['type'] -eq 'resourceGroup' -and
            ([string]::IsNullOrWhiteSpace([string]$scope['subscriptionId']) -or [string]::IsNullOrWhiteSpace([string]$scope['resourceGroup']))) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index resourceGroup scope requires subscriptionId and resourceGroup environment variable names." })
        }
        elseif ([string]$scope['type'] -eq 'subscription' -and
            ([string]::IsNullOrWhiteSpace([string]$scope['subscriptionId']) -or [string]::IsNullOrWhiteSpace([string]$scope['location']))) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index subscription scope requires subscriptionId and location." })
        }
        elseif ([string]$scope['type'] -eq 'managementGroup' -and
            ([string]::IsNullOrWhiteSpace([string]$scope['managementGroupId']) -or [string]::IsNullOrWhiteSpace([string]$scope['location']))) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index managementGroup scope requires managementGroupId and location." })
        }
        elseif ([string]$scope['type'] -eq 'tenant' -and [string]::IsNullOrWhiteSpace([string]$scope['location'])) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index tenant scope requires location." })
        }
        if ($scope -is [System.Collections.IDictionary]) {
            foreach ($scopeKey in @('subscriptionId', 'resourceGroup', 'managementGroupId', 'location')) {
                if (-not $scope.Contains($scopeKey)) { continue }
                $value = $scope[$scopeKey]
                if ($scopeKey -in @('subscriptionId', 'resourceGroup') -and $value -is [System.Collections.IDictionary]) {
                    $value = $value['env']
                }
                if ([string]::IsNullOrWhiteSpace([string]$value)) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Module $index scope '$scopeKey' must not be empty." })
                }
            }
        }
    }
    return @($issues.ToArray())
}

function Set-AlmConfigModulesInFile {
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    $issues = @(Get-SetupModuleConfigurationIssue -Configuration $Configuration)
    if ($issues.Count -gt 0) { throw "Module configuration is invalid: $($issues[0].Message)" }
    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update module configuration')) { return $false }

    return Set-AlmConfigSetupSettingsInFile -ConfigPath $ConfigPath -Settings @{
        modules = @($Configuration.Modules)
    } -CreateIfMissing:$CreateIfMissing -TemplatePath $TemplatePath
}

function Invoke-SetupModuleEditor {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The interactive editor reports validation feedback in the console setup.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][string]$RepositoryRoot,
        [Parameter()][string]$RepositoryBranch = 'main',
        [Parameter()][AllowNull()][object]$InitialEditTarget,
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    $currentModules = [System.Collections.Generic.List[object]]::new()
    foreach ($module in @($Configuration.Modules)) {
        if ($module -is [System.Collections.IDictionary]) {
            $copy = [ordered]@{}
            foreach ($key in $module.Keys) { $copy[[string]$key] = Copy-SetupDataValue -Value $module[$key] }
            $currentModules.Add($copy)
        }
        else {
            $currentModules.Add($module)
        }
    }

    while ($true) {
        if ($null -ne $InitialEditTarget) {
            $targetKind = [string](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'Kind')
            $changed = $false
            if ($targetKind -eq 'AddModule') {
                $module = Read-SetupModuleEntry -RepositoryRoot $RepositoryRoot -RepositoryBranch $RepositoryBranch -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $module) { $currentModules.Add($module); $changed = $true }
            }
            elseif ($targetKind -eq 'ModuleEntry') {
                $targetIndex = [int](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'Index')
                if ($targetIndex -ge 0) {
                    $changed = Invoke-SetupModuleItemEditor `
                        -Modules $currentModules `
                        -Index $targetIndex `
                        -RepositoryRoot $RepositoryRoot `
                        -RepositoryBranch $RepositoryBranch `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                }
            }
            if (-not $changed) { return $false }
            $Configuration.Modules = @($currentModules.ToArray())
            $Configuration.ShapeError = ''
            return $true
        }
        Write-Section `
            -Message 'Bicep and Terraform modules' `
            -GuidanceLines @(
                'Add each infrastructure module that BUILD and DEPLOY should validate and deploy.'
                'Choose a module file or folder from the repository browser.'
                'Parameter values are environment-variable names. Setup never reads or stores their values.'
            ) `
            -GuidanceDocRelativePath $HelpDocRelativePath `
            -GuidanceRef $HelpRef
        $labels = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $moduleRows = [System.Collections.Generic.List[object]]::new()
        $labels.Add('Add a module'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $menuSections.Add([pscustomobject]@{
                Title = 'Add'
                StartIndex = 0
                ItemCount = 1
                IsAction = $true
            })
        $moduleStartIndex = $labels.Count
        for ($index = 0; $index -lt $currentModules.Count; $index++) {
            $module = $currentModules[$index]
            $parameters = Get-OptionalObjectPropertyValue -InputObject $module -PropertyName 'parameters'
            $location = [string](Get-OptionalObjectPropertyValue -InputObject $module -PropertyName 'path')
            if ([string]::IsNullOrWhiteSpace($location)) {
                $location = [string](Get-OptionalObjectPropertyValue -InputObject $module -PropertyName 'source')
            }
            $parameterCount = if ($parameters -is [System.Collections.IDictionary]) { @($parameters.Keys).Count } else { 0 }
            $labels.Add((Get-SetupModuleLabel -Module $module))
            $actions.Add([pscustomobject]@{ Kind = 'Edit'; Index = $index })
            $moduleRows.Add([pscustomobject]@{
                    Cells = @(
                        [string]($index + 1)
                        [string](Get-OptionalObjectPropertyValue -InputObject $module -PropertyName 'type')
                        $location
                        [string]$parameterCount
                    )
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($moduleRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title = 'Configured modules'
                    StartIndex = $moduleStartIndex
                    ItemCount = $moduleRows.Count
                    Columns = @('#', 'Type', 'Source or path', 'Parameters')
                    Rows = $moduleRows.ToArray()
                })
        }
        $doneStartIndex = $labels.Count
        $labels.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $labels.Add('Scaffold Bicep module'); $actions.Add([pscustomobject]@{ Kind = 'ScaffoldBicep' })
        $labels.Add('Scaffold Terraform module'); $actions.Add([pscustomobject]@{ Kind = 'ScaffoldTerraform' })
        $menuSections.Add([pscustomobject]@{
                Title = 'More options'
                StartIndex = $doneStartIndex
                ItemCount = 3
                IsAction = $true
            })

        $selection = Select-FromMenu `
            -Title 'Manage Bicep and Terraform modules' `
            -Items $labels.ToArray() `
            -MenuSections $menuSections.ToArray() `
            -PreserveExistingContent `
            -SkipPromptGuidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $false }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -ne 'Edit' -or $rowAction.Action -ne 'Remove') {
                throw 'A module table action did not target a configured module.'
            }
            $moduleLabel = Get-SetupModuleLabel -Module $currentModules[$action.Index]
            if (Read-YesNo -Prompt "Remove module '$moduleLabel'?" -DefaultNo) {
                $currentModules.RemoveAt([int]$action.Index)
            }
            continue
        }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'Add' {
                $module = Read-SetupModuleEntry `
                    -RepositoryRoot $RepositoryRoot `
                    -RepositoryBranch $RepositoryBranch `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if ($null -ne $module) { $currentModules.Add($module) }
            }
            'ScaffoldBicep' {
                $type = 'bicep'
                $path = Read-TextWithDefault -Prompt 'Infrastructure module folder (repository-relative)' -DefaultValue 'infrastructure/main' -PromptGuidanceLines @('Use a new folder such as infrastructure/main. Existing files are not overwritten.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($path)) { continue }
                $scopeSelection = Select-FromMenu -Title 'Deployment scope' -Items @('resourceGroup', 'subscription', 'managementGroup', 'tenant') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -eq $scopeSelection) { continue }
                try {
                    $scaffold = New-SetupModuleSourceScaffold -RepositoryRoot $RepositoryRoot -ProjectPath $path -Type $type -ScopeType @('resourceGroup', 'subscription', 'managementGroup', 'tenant')[$scopeSelection]
                    $scopeType = [string]$scaffold.Module.scopeType
                    $scope = [ordered]@{ type = $scopeType }
                    if ($scopeType -in @('resourceGroup', 'subscription')) { $scope['subscriptionId'] = 'AZURE_SUBSCRIPTION_ID' }
                    if ($scopeType -eq 'resourceGroup') { $scope['resourceGroup'] = 'AZURE_RESOURCE_GROUP' }
                    if ($scopeType -eq 'managementGroup') { $scope['managementGroupId'] = 'AZURE_MANAGEMENT_GROUP_ID' }
                    if ($scopeType -ne 'resourceGroup') { $scope['location'] = 'AZURE_LOCATION' }
                    $currentModules.Add([ordered]@{
                            type       = $type
                            path       = [string]$scaffold.Module.path
                            scope      = $scope
                            parameters = [ordered]@{ location = @{ env = 'AZURE_LOCATION'; optional = $true } }
                        })
                    Write-Host "Created $($scaffold.Created.Count) Bicep module starter file(s) under '$($scaffold.ProjectPath)'." -ForegroundColor Green
                }
                catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
            }
            'ScaffoldTerraform' {
                $type = 'terraform'
                $path = Read-TextWithDefault -Prompt 'Infrastructure module folder (repository-relative)' -DefaultValue 'infrastructure/main' -PromptGuidanceLines @('Use a new folder such as infrastructure/main. Existing files are not overwritten.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($path)) { continue }
                $scopeSelection = Select-FromMenu -Title 'Deployment scope' -Items @('resourceGroup', 'subscription', 'managementGroup', 'tenant') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -eq $scopeSelection) { continue }
                try {
                    $scaffold = New-SetupModuleSourceScaffold -RepositoryRoot $RepositoryRoot -ProjectPath $path -Type $type -ScopeType @('resourceGroup', 'subscription', 'managementGroup', 'tenant')[$scopeSelection]
                    $scopeType = [string]$scaffold.Module.scopeType
                    $scope = [ordered]@{ type = $scopeType }
                    if ($scopeType -in @('resourceGroup', 'subscription')) { $scope['subscriptionId'] = 'AZURE_SUBSCRIPTION_ID' }
                    if ($scopeType -eq 'resourceGroup') { $scope['resourceGroup'] = 'AZURE_RESOURCE_GROUP' }
                    if ($scopeType -eq 'managementGroup') { $scope['managementGroupId'] = 'AZURE_MANAGEMENT_GROUP_ID' }
                    if ($scopeType -ne 'resourceGroup') { $scope['location'] = 'AZURE_LOCATION' }
                    $currentModules.Add([ordered]@{
                            type  = $type
                            path  = [string]$scaffold.Module.path
                            scope = $scope
                        })
                    Write-Host "Created $($scaffold.Created.Count) Terraform module starter file(s) under '$($scaffold.ProjectPath)'." -ForegroundColor Green
                }
                catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
            }
            'Edit' {
                [void](Invoke-SetupModuleItemEditor `
                    -Modules $currentModules `
                    -Index $action.Index `
                    -RepositoryRoot $RepositoryRoot `
                    -RepositoryBranch $RepositoryBranch `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef)
            }
            'Done' {
                $candidate = [pscustomobject]@{
                    Modules = $currentModules.ToArray()
                    ShapeError = ''
                }
                $issues = @(Get-SetupModuleConfigurationIssue -Configuration $candidate)
                if (@($issues | Where-Object Severity -eq 'Error').Count -gt 0) {
                    Write-Host "The module list is not ready: $($issues[0].Message)" -ForegroundColor Yellow
                    continue
                }
                $Configuration.Modules = @($currentModules.ToArray())
                $Configuration.ShapeError = ''
                return $true
            }
        }
    }
}

function Get-SetupModuleMenuItem {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowEmptyCollection()][object[]]$Modules = @())

    $items = [System.Collections.Generic.List[object]]::new()
    for ($index = 0; $index -lt @($Modules).Count; $index++) {
        $module = $Modules[$index]
        $label = Get-SetupModuleLabel -Module $module
        $items.Add([pscustomobject]@{
                Label = $label
                Depth = 1
                Icon = 'package'
                Target = [pscustomobject]@{ Kind = 'ModuleEntry'; Index = $index }
            })
    }
    $items.Add([pscustomobject]@{
            Label = 'Add a module'
            Depth = 1
            Icon = 'plus'
            Target = [pscustomobject]@{ Kind = 'AddModule' }
        })
    return @($items.ToArray())
}

function Invoke-SetupModuleItemEditor {
    # Changes are made to the caller's working copy; a cancelled item must not be committed.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.Generic.List[object]]$Modules,
        [Parameter(Mandatory)][int]$Index,
        [Parameter()][string]$RepositoryRoot,
        [Parameter()][string]$RepositoryBranch = 'main',
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    $changed = $false
    while ($Index -ge 0 -and $Index -lt $Modules.Count) {
        $module = $Modules[$Index]
        $label = Get-SetupModuleLabel -Module $module
        $selection = Select-FromMenu `
            -Title "Edit module: $label" `
            -Items @('Edit module details', 'Configure parameters', 'Remove module', 'Done') `
            -ActionItems @('Done') `
            -ActionSectionTitle '---' `
            -PromptGuidanceLines @('Remove is available inside the module editor.') `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $false }
        if ($selection -eq 3) { return $changed }
        switch ($selection) {
            0 {
                $updated = Read-SetupModuleEntry -ExistingModule $module -SkipParameters `
                    -RepositoryRoot $RepositoryRoot -RepositoryBranch $RepositoryBranch `
                    -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $updated) { $Modules[$Index] = $updated; $changed = $true }
            }
            1 {
                $parameters = [ordered]@{}
                $existingParameters = Get-OptionalObjectPropertyValue -InputObject $module -PropertyName 'parameters'
                if ($existingParameters -is [System.Collections.IDictionary]) {
                    foreach ($key in $existingParameters.Keys) { $parameters[[string]$key] = Copy-SetupDataValue -Value $existingParameters[$key] }
                }
                if (Invoke-SetupModuleParameterEditor -Parameters $parameters -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef) {
                    if ($parameters.Count -gt 0) { $module['parameters'] = $parameters } else { $module.Remove('parameters') }
                    $changed = $true
                }
            }
            2 {
                if (Read-YesNo -Prompt "Remove module '$label'?" -DefaultNo) {
                    $Modules.RemoveAt($Index)
                    return $true
                }
                return $false
            }
        }
    }
}

function Get-SetupModuleLabel {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Module)

    $type = [string](Get-OptionalObjectPropertyValue -InputObject $Module -PropertyName 'type')
    $location = [string](Get-OptionalObjectPropertyValue -InputObject $Module -PropertyName 'path')
    if ([string]::IsNullOrWhiteSpace($location)) {
        $location = [string](Get-OptionalObjectPropertyValue -InputObject $Module -PropertyName 'source')
    }
    return "${type}: $location"
}

function Read-SetupModuleEntry {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()]$ExistingModule,
        [Parameter()][switch]$SkipParameters,
        [Parameter()][string]$RepositoryRoot,
        [Parameter()][string]$RepositoryBranch = 'main',
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    $module = [ordered]@{}
    if ($ExistingModule -is [System.Collections.IDictionary]) {
        foreach ($key in $ExistingModule.Keys) { $module[[string]$key] = Copy-SetupDataValue -Value $ExistingModule[$key] }
    }

    $existingType = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingModule -PropertyName 'type')
    $typeItems = if ($existingType -eq 'terraform') { @('Terraform', 'Bicep') } else { @('Bicep', 'Terraform') }
    $typeSelection = Select-FromMenu `
        -Title 'Module type' `
        -Items $typeItems `
        -PromptGuidanceLines @('Choose the module language used by the deployment pipeline.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $typeSelection) { return $null }
    $module['type'] = $typeItems[$typeSelection].ToLowerInvariant()

    $existingPath = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingModule -PropertyName 'path')
    $locationItems = @('Use a repository path')
    $locationSelection = Select-FromMenu `
        -Title 'Module location' `
        -Items $locationItems `
        -PromptGuidanceLines @(
            'Use a repository path for a module checked into this application repository.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $locationSelection) { return $null }

    $module.Remove('path')
    $module.Remove('source')
    if ($locationItems[$locationSelection] -eq 'Use a repository path') {
        $path = if (-not [string]::IsNullOrWhiteSpace($RepositoryRoot)) {
            Select-SetupRepositoryPath `
                -RepositoryRoot $RepositoryRoot `
                -InitialRelativePath $existingPath `
                -Title 'Choose the module file or folder' `
                -AllowFiles `
                -RepositoryBranch $RepositoryBranch `
                -HelpDocRelativePath $HelpDocRelativePath `
                -HelpRef $HelpRef
        }
        else {
            Read-TextWithDefault `
                -Prompt 'Repository-relative module path' `
                -DefaultValue $existingPath `
                -PromptGuidanceLines @('Enter a path such as infrastructure/main.bicep. The path is checked when BUILD runs.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
        }
        if ([string]::IsNullOrWhiteSpace($path)) { return $null }
        $module['path'] = $path.Trim().Replace('\', '/')
    }

    $existingScope = if ($ExistingModule -is [System.Collections.IDictionary] -and $ExistingModule['scope'] -is [System.Collections.IDictionary]) {
        $ExistingModule['scope']
    } else { @{} }
    $scopeOptions = @('resourceGroup', 'subscription', 'managementGroup', 'tenant')
    $scopeType = [string]$existingScope['type']
    if ($scopeType -notin $scopeOptions) { $scopeType = 'resourceGroup' }
    $scopeTypes = @($scopeType) + @($scopeOptions | Where-Object { $_ -ne $scopeType })
    $scopeChoice = Select-FromMenu -Title 'Deployment scope' -Items $scopeTypes `
        -PromptGuidanceLines @('Choose the Azure deployment scope for this module.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    if ($null -eq $scopeChoice) { return $null }
    $scopeType = $scopeTypes[$scopeChoice]
    $scope = [ordered]@{ type = $scopeType }
    if ($scopeType -eq 'resourceGroup' -or $scopeType -eq 'subscription') {
        $scope['subscriptionId'] = Read-TextWithDefault -Prompt 'Azure subscription ID environment variable name' -DefaultValue ([string]$existingScope['subscriptionId']) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    }
    if ($scopeType -eq 'resourceGroup') {
        $scope['resourceGroup'] = Read-TextWithDefault -Prompt 'Azure resource group environment variable name' -DefaultValue ([string]$existingScope['resourceGroup']) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    }
    if ($scopeType -eq 'managementGroup') {
        $scope['managementGroupId'] = Read-TextWithDefault -Prompt 'Management group ID' -DefaultValue ([string]$existingScope['managementGroupId']) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    }
    if ($scopeType -ne 'resourceGroup') {
        $scope['location'] = Read-TextWithDefault -Prompt 'Deployment location' -DefaultValue ([string]$existingScope['location']) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    }
    $module['scope'] = $scope

    $existingParameters = Get-OptionalObjectPropertyValue -InputObject $ExistingModule -PropertyName 'parameters'
    $parameters = [ordered]@{}
    if ($existingParameters -is [System.Collections.IDictionary]) {
        foreach ($key in $existingParameters.Keys) { $parameters[[string]$key] = Copy-SetupDataValue -Value $existingParameters[$key] }
    }
    if (-not $SkipParameters -and (Invoke-SetupModuleParameterEditor `
            -Parameters $parameters `
            -HelpDocRelativePath $HelpDocRelativePath `
            -HelpRef $HelpRef)) {
        if ($parameters.Count -gt 0) { $module['parameters'] = $parameters } else { $module.Remove('parameters') }
    }
    return $module
}

function Invoke-SetupModuleParameterEditor {
    # The caller supplies a working copy and commits it only when this returns true.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Parameters,
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    $changed = $false
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $actionItems = [System.Collections.Generic.List[string]]::new()
        $items.Add('Add or update a parameter')
        $actions.Add([pscustomobject]@{ Kind = 'Add' })
        foreach ($name in $Parameters.Keys) {
            $parameter = $Parameters[$name]
            $environmentVariable = if ($parameter -is [System.Collections.IDictionary]) { $parameter['env'] } else { $parameter }
            $items.Add("Edit parameter '$name' (environment variable: $environmentVariable)")
            $actions.Add([pscustomobject]@{ Kind = 'Edit'; Name = [string]$name })
        }
        $items.Add('Done')
        $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $actionItems.Add('Done')
        $selection = Select-FromMenu `
            -Title 'Module parameters' `
            -Items $items.ToArray() `
            -ActionItems $actionItems.ToArray() `
            -ActionSectionTitle '---' `
            -PreserveExistingContent `
            -PromptGuidanceLines @(
                'Parameter names must match the module parameters.'
                'Enter the name of an environment variable, not its secret value.'
                'A variable may be present with an empty value; BUILD distinguishes that from a missing variable.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $false }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'Add' {
                $name = Read-TextWithDefault -Prompt 'Module parameter name' -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($name)) { continue }
                $name = $name.Trim()
                $current = if ($Parameters.Contains($name)) { $Parameters[$name] } else { '' }
                $defaultValue = if ($current -is [System.Collections.IDictionary]) { [string]$current['env'] } else { [string]$current }
                $environmentVariable = Read-TextWithDefault `
                    -Prompt "Environment variable for '$name'" `
                    -DefaultValue $defaultValue `
                    -PromptGuidanceLines @('Enter the variable name only. Setup does not read its value.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if (-not [string]::IsNullOrWhiteSpace($environmentVariable)) {
                    $optional = Read-YesNo -Prompt 'May this variable be omitted to use the module default?' -DefaultNo
                    $Parameters[$name] = [ordered]@{ env = $environmentVariable.Trim(); optional = $optional }
                    $changed = $true
                }
            }
            'Edit' {
                $parameterAction = Select-FromMenu `
                    -Title "Edit parameter '$($action.Name)'" `
                    -Items @('Edit environment variable', 'Remove parameter', 'Done') `
                    -ActionItems @('Done') `
                    -ActionSectionTitle '---' `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($parameterAction -eq 0) {
                    $environmentVariable = Read-TextWithDefault `
                        -Prompt "Environment variable for '$($action.Name)'" `
                        -DefaultValue ([string]$(if ($Parameters[$action.Name] -is [System.Collections.IDictionary]) { $Parameters[$action.Name]['env'] } else { $Parameters[$action.Name] })) `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if (-not [string]::IsNullOrWhiteSpace($environmentVariable)) {
                        $optional = $Parameters[$action.Name] -is [System.Collections.IDictionary] -and [bool]$Parameters[$action.Name]['optional']
                        $Parameters[$action.Name] = [ordered]@{ env = $environmentVariable.Trim(); optional = $optional }
                        $changed = $true
                    }
                }
                elseif ($parameterAction -eq 1) {
                    $Parameters.Remove($action.Name)
                    $changed = $true
                }
            }
            'Done' { return $changed }
        }
    }
}

function New-SetupModuleWizardStep {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory wizard step; it changes state only when its Action runs.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'WizardState', Justification = 'Wizard state is captured by the returned step closures.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HelpDocRelativePath', Justification = 'Help values are captured by the returned action closure.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HelpRef', Justification = 'Help values are captured by the returned action closure.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$WizardState,
        [Parameter()][string]$HelpDocRelativePath = 'docs/usage/adding-azure-resources.md',
        [Parameter()][string]$HelpRef
    )

    $issueCommand = Get-SetupCommandBinding -Name Get-SetupModuleConfigurationIssue
    $editorCommand = Get-SetupCommandBinding -Name Invoke-SetupModuleEditor
    $menuCommand = Get-SetupCommandBinding -Name Get-SetupModuleMenuItem
    return [pscustomobject]@{
        Name = 'Bicep and Terraform modules'
        IsComplete = $true
        IsOptional = $true
        SubItems = {
            & $menuCommand -Modules @($WizardState.Modules.Modules)
        }.GetNewClosure()
        Summary = {
            $count = @($WizardState.Modules.Modules).Count
            $issueCount = @(& $issueCommand -Configuration $WizardState.Modules).Count
            if ($count -eq 0 -and $issueCount -eq 0) { 'No modules configured' }
            elseif ($issueCount -gt 0) { "$count module(s) configured; review needed" }
            else { "$count module(s) configured" }
        }.GetNewClosure()
        Action = {
            param($menuTarget)
            if (& $editorCommand `
                    -Configuration $WizardState.Modules `
                    -RepositoryRoot ([string]$WizardState.RepositoryRoot) `
                    -RepositoryBranch ([string]$WizardState.RepositoryBranch) `
                    -InitialEditTarget $menuTarget `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef) {
                $WizardState.ModulesChanged = $true
            }
        }.GetNewClosure()
    }
}
