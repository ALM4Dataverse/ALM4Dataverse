function ConvertTo-SetupFabricWorkspace {
    <#
    .SYNOPSIS
        Normalizes one configured Fabric workspace for setup editing.
    .DESCRIPTION
        Keeps known properties in a stable order and preserves unknown properties so
        editing one workspace cannot silently drop future configuration. A string
        entry becomes a workspace with only a name so setup can report and repair it.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][int]$Index
    )

    if ($Value -is [string]) {
        return [ordered]@{
            name = $Value
            path = ''
            workspaceIdEnvironmentVariable = ''
            itemTypes = @()
            parameterFile = ''
            unpublish = $false
        }
    }
    if ($Value -isnot [System.Collections.IDictionary]) {
        throw "fabric.workspaces entry $Index must be a hashtable."
    }

    $itemTypes = @()
    if ($Value.Contains('itemTypes') -and $null -ne $Value['itemTypes']) {
        $rawTypes = $Value['itemTypes']
        if ($rawTypes -is [string]) {
            $itemTypes = @($rawTypes)
        }
        elseif ($rawTypes -is [System.Collections.IEnumerable] -and $rawTypes -isnot [System.Collections.IDictionary]) {
            $itemTypes = @(foreach ($item in $rawTypes) { [string]$item })
        }
        else {
            $itemTypes = @($rawTypes)
        }
    }
    $unpublish = if ($Value.Contains('unpublish') -and $null -ne $Value['unpublish']) { $Value['unpublish'] } else { $false }
    $workspace = [ordered]@{
        name = [string]$Value['name']
        path = [string]$Value['path']
        workspaceIdEnvironmentVariable = [string]$Value['workspaceIdEnvironmentVariable']
        itemTypes = @($itemTypes)
        parameterFile = if ($Value.Contains('parameterFile') -and $null -ne $Value['parameterFile']) { [string]$Value['parameterFile'] } else { '' }
        unpublish = $unpublish
    }
    foreach ($key in $Value.Keys) {
        if ([string]$key -notin @('name', 'path', 'workspaceIdEnvironmentVariable', 'itemTypes', 'parameterFile', 'unpublish')) {
            $workspace[[string]$key] = Copy-SetupDataValue -Value $Value[$key]
        }
    }
    return $workspace
}

function Get-SetupFabricConfiguration {
    <#
    .SYNOPSIS
        Reads Fabric workspace settings and CLI version for guided setup.
    .DESCRIPTION
        Returns Configuration with Workspaces (ordered hashtables), FabricCliVersion
        (explicit application value or null to inherit the shared default), and
        AdditionalFabricSettings for unknown properties inside the fabric block.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $fabricValue = if ($null -ne $Config -and $Config.Contains('fabric') -and $null -ne $Config['fabric']) { $Config['fabric'] } else { @{} }
    if ($fabricValue -isnot [System.Collections.IDictionary]) {
        throw 'fabric must be a hashtable.'
    }
    $workspaces = [System.Collections.Generic.List[object]]::new()
    if ($fabricValue.Contains('workspaces') -and $null -ne $fabricValue['workspaces']) {
        $configured = $fabricValue['workspaces']
        if ($configured -is [string] -or $configured -is [System.Collections.IDictionary] -or $configured -isnot [System.Collections.IEnumerable]) {
            throw 'fabric.workspaces must be an array of workspace hashtables.'
        }
        $workspaceIndex = 0
        foreach ($workspace in @($configured)) {
            $workspaceIndex++
            $workspaces.Add((ConvertTo-SetupFabricWorkspace -Value $workspace -Index $workspaceIndex))
        }
    }
    $additional = [ordered]@{}
    foreach ($key in $fabricValue.Keys) {
        if ([string]$key -ine 'workspaces') {
            $additional[[string]$key] = Copy-SetupDataValue -Value $fabricValue[$key]
        }
    }
    $cliVersion = $null
    if ($null -ne $Config -and $Config.Contains('fabricCliVersion') -and $null -ne $Config['fabricCliVersion']) {
        $cliVersion = [string]$Config['fabricCliVersion']
    }
    return [pscustomobject]@{
        FabricCliVersion         = $cliVersion
        Workspaces               = @($workspaces.ToArray())
        AdditionalFabricSettings = $additional
    }
}

function Test-SetupFabricConfiguration {
    <#
    .SYNOPSIS
        Validates Fabric setup values before preview or apply writes them.
    .DESCRIPTION
        Applies the same shape, path, environment variable, item type, parameter file
        and unpublish rules as the runtime configuration reader. RepositoryRoot adds
        containment checks that do not require the destination paths to exist yet.
    .OUTPUTS
        Issue objects with Severity and Message.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][string]$RepositoryRoot = ''
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    $addIssue = {
        param([string]$Message, [string]$Severity = 'Error')
        $issues.Add([pscustomobject]@{ Severity = $Severity; Message = $Message })
    }

    $cliVersionValue = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'FabricCliVersion'
    if ($null -ne $cliVersionValue) {
        $trimmed = ([string]$cliVersionValue).Trim()
        if ($trimmed -ne '' -and $trimmed -ne 'prerelease' -and $trimmed -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z.-]*)?$') {
            & $addIssue "Fabric CLI version '$cliVersionValue' is invalid. Use an exact version such as '1.9.0', 'prerelease', or leave empty to inherit the shared default."
        }
    }

    $comparisonRoot = if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        [System.IO.Path]::GetFullPath((Get-Location).Path)
    }
    else {
        [System.IO.Path]::GetFullPath($RepositoryRoot)
    }
    $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $pathComparer = if ($IsWindows) { [StringComparer]::OrdinalIgnoreCase } else { [StringComparer]::Ordinal }
    $pathComparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    $fullPaths = [System.Collections.Generic.HashSet[string]]::new($pathComparer)
    $workspaceIndex = 0
    foreach ($workspace in @(Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Workspaces')) {
        $workspaceIndex++
        $name = [string](Get-OptionalObjectPropertyValue -InputObject $workspace -PropertyName 'name')
        $label = if ([string]::IsNullOrWhiteSpace($name)) { "#$workspaceIndex" } else { $name }
        if ([string]::IsNullOrWhiteSpace($name) -or $name -in @('.', '..') -or $name -match '[\\/:*?"<>|]') {
            & $addIssue "Fabric workspace $workspaceIndex must have a unique, safe label in name."
        }
        elseif (-not $names.Add($name)) {
            & $addIssue "Fabric workspace name '$name' is duplicated."
        }

        $path = ([string](Get-OptionalObjectPropertyValue -InputObject $workspace -PropertyName 'path')) -replace '\\', '/'
        $validatedParameterPath = $null
        if ([string]::IsNullOrWhiteSpace($path) -or [System.IO.Path]::IsPathRooted($path)) {
            & $addIssue "Fabric workspace '$label' must have a non-empty repository-relative path."
        }
        else {
            $fullPath = [System.IO.Path]::GetFullPath((Join-Path $comparisonRoot $path))
            $relativePath = [System.IO.Path]::GetRelativePath($comparisonRoot, $fullPath)
            if ([System.IO.Path]::IsPathRooted($relativePath) -or $relativePath -eq '..' -or
                $relativePath.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)) {
                & $addIssue "Fabric workspace '$label' path must remain inside the repository."
            }
            else {
                $normalized = [System.IO.Path]::TrimEndingDirectorySeparator($fullPath)
                if ($fullPaths.Contains($normalized)) {
                    & $addIssue "Fabric workspace '$label' shares path '$path' with another workspace."
                }
                elseif (@($fullPaths | Where-Object {
                            $normalized.StartsWith("$_$([System.IO.Path]::DirectorySeparatorChar)", $pathComparison) -or
                            $_.StartsWith("$normalized$([System.IO.Path]::DirectorySeparatorChar)", $pathComparison)
                        }).Count -gt 0) {
                    & $addIssue "Fabric workspace '$label' path '$path' overlaps another configured workspace path."
                }
                else {
                    $null = $fullPaths.Add($normalized)
                    $parameterFile = ([string](Get-OptionalObjectPropertyValue -InputObject $workspace -PropertyName 'parameterFile')) -replace '\\', '/'
                    if (-not [string]::IsNullOrWhiteSpace($parameterFile)) {
                        if ([System.IO.Path]::IsPathRooted($parameterFile)) {
                            & $addIssue "Fabric workspace '$label' parameterFile must be relative to the workspace folder."
                        }
                        else {
                            $parameterFull = [System.IO.Path]::GetFullPath((Join-Path $fullPath $parameterFile))
                            $parameterRelative = [System.IO.Path]::GetRelativePath($fullPath, $parameterFull)
                            if ([System.IO.Path]::IsPathRooted($parameterRelative) -or $parameterRelative -eq '..' -or
                                $parameterRelative.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)) {
                                & $addIssue "Fabric workspace '$label' parameterFile must remain inside the workspace folder."
                            }
                            else {
                                $validatedParameterPath = $parameterFull
                            }
                        }
                    }
                }
            }
        }

        $variable = [string](Get-OptionalObjectPropertyValue -InputObject $workspace -PropertyName 'workspaceIdEnvironmentVariable')
        if ($variable -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
            & $addIssue "Fabric workspace '$label' must set workspaceIdEnvironmentVariable to a valid environment variable name."
        }
        elseif (Test-SetupEnvironmentValueNameIsReserved -Name $variable) {
            & $addIssue "Fabric workspace '$label' workspaceIdEnvironmentVariable '$variable' is reserved for pipeline credentials or control variables."
        }
        if ($null -ne $validatedParameterPath -and (Test-Path -LiteralPath $validatedParameterPath -PathType Leaf)) {
            try {
                $parameterContent = Get-Content -LiteralPath $validatedParameterPath -Raw -ErrorAction Stop
                foreach ($match in [regex]::Matches($parameterContent, '\$ENV:(?<name>[A-Za-z_][A-Za-z0-9_]*)')) {
                    $envName = $match.Groups['name'].Value
                    if (Test-SetupEnvironmentValueNameIsReserved -Name $envName) {
                        & $addIssue "Fabric workspace '$label' parameter file references reserved environment variable '$envName'."
                    }
                }
            }
            catch {
                & $addIssue "Fabric workspace '$label' parameter file could not be read: $($_.Exception.Message)"
            }
        }

        $itemTypes = @(Get-OptionalObjectPropertyValue -InputObject $workspace -PropertyName 'itemTypes')
        $seenTypes = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($itemType in $itemTypes) {
            if ($itemType -isnot [string] -or [string]::IsNullOrWhiteSpace($itemType)) {
                & $addIssue "Fabric workspace '$label' itemTypes entries must be non-empty strings."
            }
            elseif ([string]$itemType -notmatch '^[A-Za-z][A-Za-z0-9]*$') {
                & $addIssue "Fabric workspace '$label' item type '$itemType' is invalid. Use Fabric item type names such as SemanticModel or Report."
            }
            elseif (-not $seenTypes.Add([string]$itemType)) {
                & $addIssue "Fabric workspace '$label' item type '$itemType' is duplicated."
            }
        }
        $unpublishValue = Get-OptionalObjectPropertyValue -InputObject $workspace -PropertyName 'unpublish'
        if ($unpublishValue -isnot [bool]) {
            & $addIssue "Fabric workspace '$label' unpublish must be `$true or `$false."
        }
        elseif ($unpublishValue -and $itemTypes.Count -eq 0) {
            & $addIssue "Fabric workspace '$label' must specify item types when unpublish is `$true so deployment cannot remove unrelated workspace items."
        }
    }
    return @($issues.ToArray())
}

function Assert-SetupFabricConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )
    $errors = @(Test-SetupFabricConfiguration -Configuration $Configuration -RepositoryRoot $RepositoryRoot | Where-Object Severity -eq 'Error')
    if ($errors.Count -gt 0) {
        throw "Fabric configuration is invalid: $($errors[0].Message)"
    }
}

function Get-SetupFabricSummary {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][object]$Defaults
    )
    $count = @($Configuration.Workspaces).Count
    $cliDisplay = if ([string]::IsNullOrWhiteSpace([string]$Configuration.FabricCliVersion)) {
        $defaultValue = ''
        if ($Defaults -is [System.Collections.IDictionary]) {
            if ($Defaults.Contains('fabricCliVersion') -and $null -ne $Defaults['fabricCliVersion']) { $defaultValue = [string]$Defaults['fabricCliVersion'] }
        }
        elseif ($null -ne $Defaults) {
            $defaultValue = [string](Get-OptionalObjectPropertyValue -InputObject $Defaults -PropertyName 'FabricCliVersion')
        }
        if ([string]::IsNullOrWhiteSpace($defaultValue)) { $defaultValue = 'shared default' }
        "CLI $defaultValue (inherited)"
    }
    else {
        "CLI $($Configuration.FabricCliVersion)"
    }
    if ($count -eq 0) { return "Not configured; $cliDisplay" }
    return "$count Fabric workspace(s); $cliDisplay"
}

function ConvertTo-SetupFabricConfigurationData {
    <#
    .SYNOPSIS
        Converts the Fabric editor state into alm-config.psd1 root values.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)

    $workspaceCopies = @(
        foreach ($workspace in @($Configuration.Workspaces)) {
            $copy = [ordered]@{}
            foreach ($key in $workspace.Keys) {
                $keyName = [string]$key
                if ($keyName -ieq 'itemTypes') {
                    $itemTypes = @(foreach ($item in @($workspace[$key])) { [string]$item })
                    if ($itemTypes.Count -gt 0) { $copy[$keyName] = $itemTypes }
                }
                elseif ($keyName -ieq 'unpublish') {
                    $copy[$keyName] = [bool]$workspace[$key]
                }
                else {
                    $copy[$keyName] = Copy-SetupDataValue -Value $workspace[$key]
                }
            }
            $copy
        }
    )
    $fabricData = [ordered]@{ workspaces = @($workspaceCopies) }
    $additional = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'AdditionalFabricSettings'
    if ($additional -is [System.Collections.IDictionary]) {
        foreach ($key in $additional.Keys) {
            if ([string]$key -ine 'workspaces') {
                $fabricData[[string]$key] = Copy-SetupDataValue -Value $additional[$key]
            }
        }
    }
    $cliVersion = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'FabricCliVersion'
    return [ordered]@{
        fabric           = $fabricData
        fabricCliVersion = if ([string]::IsNullOrWhiteSpace([string]$cliVersion)) { $null } else { [string]$cliVersion }
    }
}

function Set-SetupFabricConfigurationSetting {
    <#
    .SYNOPSIS
        Copies edited Fabric root settings into the setup settings map.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates an in-memory setup settings map only; repository writes happen after preview.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][switch]$PersistCliVersion
    )
    $data = ConvertTo-SetupFabricConfigurationData -Configuration $Configuration
    $hadCliVersion = @($Settings.Keys | Where-Object { [string]$_ -ieq 'fabricCliVersion' }).Count -gt 0
    foreach ($key in @('fabric', 'fabricCliVersion')) {
        foreach ($existing in @($Settings.Keys)) {
            if ([string]$existing -ieq $key) { $Settings.Remove($existing) }
        }
    }
    $Settings['fabric'] = $data['fabric']
    if ($PersistCliVersion -or $hadCliVersion -or $null -ne $data['fabricCliVersion']) {
        $Settings['fabricCliVersion'] = $data['fabricCliVersion']
    }
}

function Get-SetupFabricRuntimeValueRequirement {
    <#
    .SYNOPSIS
        Lists provider environment values required by configured Fabric workspaces.
    .DESCRIPTION
        Each workspace needs its target workspace GUID variable. parameter.yml
        $ENV:NAME tokens are also required so provider variables or secrets can
        supply connection and parameter values without committing them to the repo.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$RepositoryRoot = ''
    )
    $requirements = [System.Collections.Generic.List[object]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $addRequirement = {
        param([string]$RuntimeName, [string]$DisplayName)
        if (-not $seen.Add($RuntimeName)) { return }
        $requirements.Add([pscustomobject]@{
                Kind            = 'Fabric'
                RuntimeName     = $RuntimeName
                DisplayName     = $DisplayName
                IsSensitive     = $false
                HasDefaultValue = $false
                PassAsSecret    = $true
                AllowSecret     = $true
            })
    }
    $workspaceIndex = 0
    foreach ($workspace in @($Configuration.Workspaces)) {
        $workspaceIndex++
        $name = [string]$workspace['name']
        $label = if ([string]::IsNullOrWhiteSpace($name)) { "#$workspaceIndex" } else { $name }
        $variable = [string]$workspace['workspaceIdEnvironmentVariable']
        if ($variable -match '^[A-Za-z_][A-Za-z0-9_]*$' -and -not (Test-SetupEnvironmentValueNameIsReserved -Name $variable)) {
            & $addRequirement $variable "Fabric target workspace GUID for '$label'"
        }
        if (-not [string]::IsNullOrWhiteSpace($RepositoryRoot)) {
            $path = ([string]$workspace['path']) -replace '\\', '/'
            $parameterFile = ([string]$workspace['parameterFile']) -replace '\\', '/'
            if (-not [string]::IsNullOrWhiteSpace($path) -and
                -not [string]::IsNullOrWhiteSpace($parameterFile) -and
                [System.IO.Path]::IsPathRooted($path) -eq $false -and
                [System.IO.Path]::IsPathRooted($parameterFile) -eq $false) {
                try {
                    $repositoryFull = [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($RepositoryRoot))
                    $workspaceFull = [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath((Join-Path $repositoryFull $path)))
                    $workspaceRelative = [System.IO.Path]::GetRelativePath($repositoryFull, $workspaceFull)
                    $workspaceInsideRepository = -not [System.IO.Path]::IsPathRooted($workspaceRelative) -and
                        $workspaceRelative -ne '..' -and
                        -not $workspaceRelative.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)
                    if ($workspaceInsideRepository) {
                        $parameterPath = [System.IO.Path]::GetFullPath((Join-Path $workspaceFull $parameterFile))
                        $parameterRelativeToWorkspace = [System.IO.Path]::GetRelativePath($workspaceFull, $parameterPath)
                        $parameterRelativeToRepository = [System.IO.Path]::GetRelativePath($repositoryFull, $parameterPath)
                        $parameterInsideWorkspace = -not [System.IO.Path]::IsPathRooted($parameterRelativeToWorkspace) -and
                            $parameterRelativeToWorkspace -ne '..' -and
                            -not $parameterRelativeToWorkspace.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)
                        $parameterInsideRepository = -not [System.IO.Path]::IsPathRooted($parameterRelativeToRepository) -and
                            $parameterRelativeToRepository -ne '..' -and
                            -not $parameterRelativeToRepository.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)
                        if ($parameterInsideWorkspace -and $parameterInsideRepository -and (Test-Path -LiteralPath $parameterPath -PathType Leaf)) {
                            $content = Get-Content -LiteralPath $parameterPath -Raw -ErrorAction Stop
                            foreach ($match in [regex]::Matches($content, '\$ENV:(?<name>[A-Za-z_][A-Za-z0-9_]*)')) {
                                $envName = $match.Groups['name'].Value
                                if (-not (Test-SetupEnvironmentValueNameIsReserved -Name $envName)) {
                                    & $addRequirement $envName "Fabric parameter value '$envName' for workspace '$label'"
                                }
                            }
                        }
                    }
                }
                catch {
                    Write-Verbose "Could not inspect Fabric parameter file for workspace '$label': $($_.Exception.Message)"
                }
            }
        }
    }
    return [object[]]@($requirements.ToArray())
}

function Get-SetupFabricMenuItems {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the selectable menu items for Fabric workspaces.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)
    $items = @(
        [pscustomobject]@{
            Label  = "Fabric CLI version: $(if ([string]::IsNullOrWhiteSpace([string]$Configuration.FabricCliVersion)) { 'inherited' } else { [string]$Configuration.FabricCliVersion })"
            Depth  = 1
            Icon   = 'settings'
            Target = [pscustomobject]@{ Kind = 'CliVersion' }
        }
    )
    $workspaceIndex = 0
    foreach ($workspace in @($Configuration.Workspaces)) {
        $workspaceIndex++
        $name = if ([string]::IsNullOrWhiteSpace([string]$workspace['name'])) { "#$workspaceIndex" } else { [string]$workspace['name'] }
        $items += [pscustomobject]@{
            Label  = "Workspace $workspaceIndex - $name`: $($workspace['path']) [$($workspace['workspaceIdEnvironmentVariable']); unpublish $([bool]$workspace['unpublish'])]"
            Depth  = 1
            Icon   = 'package'
            Target = [pscustomobject]@{ Kind = 'Workspace'; Name = [string]$workspace['name']; Index = $workspaceIndex - 1 }
        }
    }
    $items += [pscustomobject]@{
        Label  = 'Add Fabric workspace'
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{ Kind = 'Add' }
    }
    return @($items)
}

function Invoke-SetupFabricEditor {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][object]$InitialEditTarget,
        [Parameter()][AllowNull()][object]$Defaults,
        [Parameter()][string]$RepositoryRoot = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        $RepositoryRoot = if ($script:SetupRepositoryRoot) { [string]$script:SetupRepositoryRoot } else { (Get-Location).Path }
    }
    $current = [pscustomobject]@{
        FabricCliVersion         = $Configuration.FabricCliVersion
        Workspaces               = @(foreach ($workspace in @($Configuration.Workspaces)) { $copy = [ordered]@{}; foreach ($key in $workspace.Keys) { $copy[[string]$key] = $workspace[$key] }; $copy })
        AdditionalFabricSettings = if ($Configuration.PSObject.Properties['AdditionalFabricSettings']) { $Configuration.AdditionalFabricSettings } else { [ordered]@{} }
    }
    $original = ConvertTo-Json $current -Depth 20 -Compress
    $target = $InitialEditTarget
    $defaultCliVersion = if ($null -ne $Defaults) {
        if ($Defaults -is [System.Collections.IDictionary]) { [string]$Defaults['fabricCliVersion'] } else { [string](Get-OptionalObjectPropertyValue -InputObject $Defaults -PropertyName 'FabricCliVersion') }
    }
    else { '' }

    while ($true) {
        $issues = @(Test-SetupFabricConfiguration -Configuration $current)
        Write-Section -Message 'Configure Power BI and Fabric workspaces' -GuidanceLines @(
            'Each workspace folder is packaged by BUILD and deployed with fab deploy.',
            'Target workspace GUIDs and parameter values stay in provider environment variables; they are never stored here.'
        ) -GuidanceDocRelativePath $HelpDocRelativePath -GuidanceRef $HelpRef
        foreach ($issue in $issues) { Write-Host $issue.Message -ForegroundColor Red }

        if ($null -ne $target) {
            $kind = [string](Get-OptionalObjectPropertyValue -InputObject $target -PropertyName 'Kind')
            $workspaceIndex = Get-OptionalObjectPropertyValue -InputObject $target -PropertyName 'Index'
            $target = $null
            if ($kind -eq 'CliVersion') {
                $currentValue = if ([string]::IsNullOrWhiteSpace([string]$current.FabricCliVersion)) { $defaultCliVersion } else { [string]$current.FabricCliVersion }
                $version = Read-TextWithDefault -Prompt "Fabric CLI version (Enter keeps '$currentValue'; type --reset-- to inherit the shared default)" -DefaultValue $currentValue -AllowEmpty -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $version) {
                    $current.FabricCliVersion = if ($version -eq '--reset--') { $null } else { $version }
                }
                continue
            }
            if ($kind -eq 'Add') {
                $name = Read-TextWithDefault -Prompt 'Fabric workspace name' -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $path = Read-TextWithDefault -Prompt 'Repository-relative workspace folder path' -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $variable = Read-TextWithDefault -Prompt 'Environment variable holding the target workspace GUID' -DefaultValue '' -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $itemTypesText = Read-TextWithDefault -Prompt 'Fabric item types (comma-separated, leave empty for all supported types)' -DefaultValue '' -AllowEmpty -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $parameterFile = Read-TextWithDefault -Prompt 'Parameter file relative to the workspace folder (optional, for example parameter.yml)' -DefaultValue '' -AllowEmpty -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $unpublish = Read-YesNo -Prompt 'Remove orphaned items from this workspace during deployment (unpublish)?' -DefaultNo
                if ([string]::IsNullOrWhiteSpace($name) -or $name -in @('.', '..') -or $name -match '[\\/:*?"<>|]' -or @($current.Workspaces | Where-Object { [string]$_['name'] -ieq $name }).Count -gt 0) {
                    Write-Host "Fabric workspace name '$name' is invalid or already used." -ForegroundColor Red
                    continue
                }
                $types = @($itemTypesText -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                $current.Workspaces += [ordered]@{
                    name = $name
                    path = $path
                    workspaceIdEnvironmentVariable = $variable
                    itemTypes = @($types)
                    parameterFile = $parameterFile
                    unpublish = [bool]$unpublish
                }
                continue
            }
            if ($kind -eq 'Scaffold') {
                $name = Read-TextWithDefault -Prompt 'Fabric workspace name' -DefaultValue 'sales' -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $path = Read-TextWithDefault -Prompt 'Repository-relative workspace folder path to create' -DefaultValue "fabric/$name" -PromptGuidanceLines @('Use a new folder. Existing files are never overwritten.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($name) -or @($current.Workspaces | Where-Object { [string]$_['name'] -ieq $name }).Count -gt 0) {
                    Write-Host "Fabric workspace name '$name' is invalid or already used." -ForegroundColor Red
                    continue
                }
                try {
                    $scaffold = New-SetupFabricWorkspaceScaffold -RepositoryRoot $RepositoryRoot -ProjectPath $path -Name $name
                    $current.Workspaces += $scaffold.FabricWorkspace
                    Write-Host "Created $($scaffold.Created.Count) Fabric workspace starter file(s) under '$($scaffold.ProjectPath)'." -ForegroundColor Green
                }
                catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
                continue
            }
            if ($kind -eq 'Workspace' -and $null -ne $workspaceIndex -and [int]$workspaceIndex -ge 0 -and [int]$workspaceIndex -lt $current.Workspaces.Count) {
                $workspace = $current.Workspaces[[int]$workspaceIndex]
                while ($true) {
                    $fieldLabels = @('Name', 'Repository path', 'Workspace ID variable', 'Item types', 'Parameter file', 'Unpublish orphaned items')
                    $fieldValues = @(
                        [string]$workspace['name']
                        [string]$workspace['path']
                        [string]$workspace['workspaceIdEnvironmentVariable']
                        (@($workspace['itemTypes']) -join ', ')
                        $(if ([string]::IsNullOrWhiteSpace([string]$workspace['parameterFile'])) { '(none)' } else { [string]$workspace['parameterFile'] })
                        [string]$(if ($workspace['unpublish']) { 'Yes' } else { 'No' })
                    )
                    $fieldItems = @(for ($fieldIndex = 0; $fieldIndex -lt $fieldLabels.Count; $fieldIndex++) { "$($fieldLabels[$fieldIndex]): $($fieldValues[$fieldIndex])" }) + @('Remove workspace', 'Done')
                    $fieldSelection = Select-FromMenu `
                        -Title "Edit Fabric workspace '$($workspace['name'])'" `
                        -Items $fieldItems `
                        -MenuSections @(
                            [pscustomobject]@{
                                Title = 'Workspace fields'
                                StartIndex = 0
                                ItemCount = $fieldLabels.Count
                                Layout = 'Form'
                                Columns = @('Field', 'Value')
                                Rows = @(for ($fieldIndex = 0; $fieldIndex -lt $fieldLabels.Count; $fieldIndex++) { [pscustomobject]@{ Cells = @($fieldLabels[$fieldIndex], $fieldValues[$fieldIndex]) } })
                            }
                            [pscustomobject]@{ Title = 'More options'; StartIndex = $fieldLabels.Count; ItemCount = 2; IsAction = $true }
                        ) `
                        -PromptGuidanceLines @(
                            'Item types limit what deployment may publish or remove in this workspace.',
                            'The workspace GUID and parameter.yml $ENV: values are configured in each provider environment.'
                        ) `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $fieldSelection -or $fieldSelection -eq 7) { break }
                    if ($fieldSelection -eq 6) {
                        if (Read-YesNo -Prompt "Remove Fabric workspace '$($workspace['name'])'?" -DefaultNo) {
                            $current.Workspaces = @(for ($candidateIndex = 0; $candidateIndex -lt $current.Workspaces.Count; $candidateIndex++) { if ($candidateIndex -ne [int]$workspaceIndex) { $current.Workspaces[$candidateIndex] } })
                            break
                        }
                        continue
                    }
                    switch ($fieldSelection) {
                        0 {
                            $requestedName = Read-TextWithDefault -Prompt 'Fabric workspace name' -DefaultValue ([string]$workspace['name']) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            if ($null -eq $requestedName) { continue }
                            $invalid = [string]::IsNullOrWhiteSpace($requestedName) -or $requestedName -in @('.', '..') -or $requestedName -match '[\\/:*?"<>|]'
                            if (-not $invalid) {
                                for ($candidateIndex = 0; $candidateIndex -lt $current.Workspaces.Count; $candidateIndex++) {
                                    if ($candidateIndex -ne [int]$workspaceIndex -and [string]$current.Workspaces[$candidateIndex]['name'] -ieq $requestedName) { $invalid = $true; break }
                                }
                            }
                            if ($invalid) { Write-Host "Fabric workspace name '$requestedName' is invalid or already used." -ForegroundColor Red }
                            else { $workspace['name'] = $requestedName }
                        }
                        1 { $value = Read-TextWithDefault -Prompt "Repository path for '$($workspace['name'])'" -DefaultValue ([string]$workspace['path']) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef; if ($null -ne $value) { $workspace['path'] = $value } }
                        2 { $value = Read-TextWithDefault -Prompt "Workspace ID environment variable for '$($workspace['name'])'" -DefaultValue ([string]$workspace['workspaceIdEnvironmentVariable']) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef; if ($null -ne $value) { $workspace['workspaceIdEnvironmentVariable'] = $value } }
                        3 { $value = Read-TextWithDefault -Prompt "Fabric item types for '$($workspace['name'])' (comma-separated, leave empty for all)" -DefaultValue ((@($workspace['itemTypes']) -join ', ')) -AllowEmpty -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef; if ($null -ne $value) { $workspace['itemTypes'] = @($value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) } }
                        4 { $value = Read-TextWithDefault -Prompt "Parameter file for '$($workspace['name'])' (type --clear-- for none)" -DefaultValue ([string]$workspace['parameterFile']) -AllowEmpty -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef; if ($null -ne $value) { $workspace['parameterFile'] = if ($value -eq '--clear--') { '' } else { $value } } }
                        5 { $workspace['unpublish'] = if ($workspace['unpublish']) { Read-YesNo -Prompt "Remove orphaned items from '$($workspace['name'])' during deployment?" } else { Read-YesNo -Prompt "Remove orphaned items from '$($workspace['name'])' during deployment?" -DefaultNo } }
                    }
                }
                continue
            }
        }

        $editorItems = [System.Collections.Generic.List[string]]::new()
        $editorActions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $workspaceRows = [System.Collections.Generic.List[object]]::new()
        $cliDisplay = if ([string]::IsNullOrWhiteSpace([string]$current.FabricCliVersion)) { "$defaultCliVersion (inherited)" } else { [string]$current.FabricCliVersion }
        $editorItems.Add("Fabric CLI version: $cliDisplay")
        $editorActions.Add([pscustomobject]@{ Kind = 'CliVersion' })
        $menuSections.Add([pscustomobject]@{
                Title = 'Fabric settings'
                StartIndex = 0
                ItemCount = 1
                Layout = 'Form'
                Columns = @('Setting', 'Value')
                Rows = @([pscustomobject]@{ Cells = @('Fabric CLI version', $cliDisplay) })
            })
        $workspaceStartIndex = $editorItems.Count
        for ($index = 0; $index -lt $current.Workspaces.Count; $index++) {
            $workspace = $current.Workspaces[$index]
            $editorItems.Add("Workspace: $($workspace['name'])")
            $editorActions.Add([pscustomobject]@{ Kind = 'Workspace'; Index = $index })
            $workspaceRows.Add([pscustomobject]@{
                    Cells = @(
                        [string]($index + 1)
                        [string]$workspace['name']
                        [string]$workspace['path']
                        [string]$workspace['workspaceIdEnvironmentVariable']
                        (@($workspace['itemTypes']) -join ', ')
                        [string]$(if ($workspace['unpublish']) { 'Yes' } else { 'No' })
                    )
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($workspaceRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title = 'Configured Fabric workspaces'
                    StartIndex = $workspaceStartIndex
                    ItemCount = $workspaceRows.Count
                    Columns = @('#', 'Workspace', 'Repository path', 'Workspace ID variable', 'Item types', 'Unpublish')
                    Rows = $workspaceRows.ToArray()
                })
        }
        $moreStartIndex = $editorItems.Count
        $editorItems.Add('Add Fabric workspace')
        $editorActions.Add([pscustomobject]@{ Kind = 'Add' })
        $editorItems.Add('Scaffold Fabric workspace')
        $editorActions.Add([pscustomobject]@{ Kind = 'Scaffold' })
        $editorItems.Add('Done')
        $editorActions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections.Add([pscustomobject]@{ Title = 'More options'; StartIndex = $moreStartIndex; ItemCount = 3; IsAction = $true })

        $selection = Select-FromMenu `
            -Title 'Power BI and Fabric workspaces' `
            -Items $editorItems.ToArray() `
            -MenuSections $menuSections.ToArray() `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) { break }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $selectedAction = $editorActions[$rowAction.Index]
            if ($selectedAction.Kind -ne 'Workspace' -or $rowAction.Action -ne 'Remove') {
                throw 'A Fabric workspace table action did not target a configured workspace.'
            }
            $workspaceName = [string]$current.Workspaces[$selectedAction.Index]['name']
            if (Read-YesNo -Prompt "Remove Fabric workspace '$workspaceName'?" -DefaultNo) {
                $current.Workspaces = @(for ($candidateIndex = 0; $candidateIndex -lt $current.Workspaces.Count; $candidateIndex++) { if ($candidateIndex -ne [int]$selectedAction.Index) { $current.Workspaces[$candidateIndex] } })
            }
            continue
        }
        if ($selection -ge $editorActions.Count) { break }
        $menu = $editorActions[$selection]
        if ($menu.Kind -eq 'Done') { break }
        if ($menu.Kind -eq 'CliVersion') { $target = [pscustomobject]@{ Kind = 'CliVersion' }; continue }
        if ($menu.Kind -eq 'Add') { $target = [pscustomobject]@{ Kind = 'Add' }; continue }
        if ($menu.Kind -eq 'Scaffold') { $target = [pscustomobject]@{ Kind = 'Scaffold' }; continue }
        if ($menu.Kind -eq 'Workspace') { $target = [pscustomobject]@{ Kind = 'Workspace'; Index = $menu.Index }; continue }
    }

    return [pscustomobject]@{
        Configuration = $current
        Changed       = ([string]$original -ne [string](ConvertTo-Json $current -Depth 20 -Compress))
        Issues        = @(Test-SetupFabricConfiguration -Configuration $current)
    }
}
