function Get-SetupCmrConfigurationFileEntryList {
    <#
    .SYNOPSIS
        Returns raw configurationFiles entries without losing single-item arrays.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][object]$InputObject
    )

    $value = Get-OptionalObjectPropertyValue -InputObject $InputObject -PropertyName 'configurationFiles'
    $entries = [object[]]@()
    if ($null -ne $value) {
        if ($value -is [System.Array]) {
            $entries = [object[]]$value
        }
        else {
            $entries = [object[]]@($value)
        }
    }
    return [pscustomobject]@{ Items = [object[]]$entries }
}

function Get-SetupCmrPlainDataIssue {
    <#
    .SYNOPSIS
        Finds unsupported executable values in CMR override configuration data.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][string]$Context
    )

    $issues = [System.Collections.Generic.List[string]]::new()
    if ($Value -is [scriptblock]) {
        $issues.Add("$Context cannot contain a scriptblock.")
        return @($issues.ToArray())
    }
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($key in @($Value.Keys)) {
            if ([string]::IsNullOrWhiteSpace([string]$key)) {
                $issues.Add("$Context cannot contain an empty property name.")
                continue
            }
            foreach ($issue in @(Get-SetupCmrPlainDataIssue -Value $Value[$key] -Context "$Context.$([string]$key)")) {
                $issues.Add($issue)
            }
        }
        return @($issues.ToArray())
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        foreach ($item in @($Value)) {
            foreach ($issue in @(Get-SetupCmrPlainDataIssue -Value $item -Context $Context)) {
                $issues.Add($issue)
            }
        }
    }
    return @($issues.ToArray())
}

function Test-SetupCmrRelativePath {
    <#
    .SYNOPSIS
        Returns a validation message when a CMR configuration file path is unsafe.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Path,
        [Parameter(Mandatory)][string]$Context
    )

    $normalized = ([string]$Path).Trim().Replace('\', '/')
    if ([string]::IsNullOrWhiteSpace($normalized) -or
        $normalized.StartsWith('/') -or
        $normalized -match '^[A-Za-z]:' -or
        [System.IO.Path]::IsPathRooted($normalized)) {
        return "$Context must be a non-empty path relative to the CMR app project."
    }
    $segments = @($normalized -split '/')
    if (@($segments | Where-Object { [string]::IsNullOrWhiteSpace($_) -or $_ -eq '.' -or $_ -eq '..' }).Count -gt 0) {
        return "$Context '$Path' must not contain empty, '.' or '..' path segments."
    }
    if ($normalized -ieq 'ms.config.json') {
        return "$Context cannot point at ms.config.json."
    }
    return ''
}

function Get-SetupCmrPlaceholderName {
    <#
    .SYNOPSIS
        Returns unique $(ENV_VAR) placeholder names from nested CMR configuration data.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object]$Value
    )

    $names = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $visit = {
        param([AllowNull()][object]$Item)
        if ($null -eq $Item) { return }
        if ($Item -is [string]) {
            foreach ($match in [regex]::Matches($Item, '\$\(\s*(?<name>[^)|]+?)(?:\s*\|[^)]*)?\)')) {
                $name = $match.Groups['name'].Value.Trim()
                if ($name -match '^[A-Za-z_][A-Za-z0-9_]*$' -and $seen.Add($name)) {
                    $names.Add($name)
                }
            }
            return
        }
        if ($Item -is [System.Collections.IDictionary]) {
            foreach ($key in @($Item.Keys)) { & $visit $Item[$key] }
            return
        }
        if ($Item -is [System.Collections.IEnumerable]) {
            foreach ($entry in @($Item)) { & $visit $entry }
        }
    }
    & $visit $Value
    return @($names.ToArray())
}

function ConvertTo-SetupCmrRule {
    <#
    .SYNOPSIS
        Normalizes one role assignment rule for setup editing.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][string]$Context
    )

    if ($Value -isnot [System.Collections.IDictionary]) {
        throw "$Context must be a hashtable."
    }

    $copy = [ordered]@{}
    foreach ($key in $Value.Keys) {
        $keyName = [string]$key
        if ($keyName -ieq 'principals') {
            $principals = $Value[$key]
            if ($null -eq $principals) {
                $copy[$keyName] = @()
            }
            elseif ($principals -is [string]) {
                $copy[$keyName] = @($principals)
            }
            elseif ($principals -is [System.Collections.IEnumerable] -and $principals -isnot [System.Collections.IDictionary]) {
                $copy[$keyName] = @(foreach ($item in $principals) { Copy-SetupDataValue -Value $item })
            }
            else {
                $copy[$keyName] = Copy-SetupDataValue -Value $principals
            }
        }
        else {
            $copy[$keyName] = Copy-SetupDataValue -Value $Value[$key]
        }
    }
    return $copy
}

function ConvertTo-SetupCmrApp {
    <#
    .SYNOPSIS
        Normalizes one configured CMR app for setup editing while preserving unknown keys.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][int]$Index
    )

    if ($Value -is [string]) {
        return [ordered]@{ key = $Value }
    }
    if ($Value -isnot [System.Collections.IDictionary]) {
        throw "cmrApps entry $Index must be an app key string or a hashtable."
    }

    $copy = [ordered]@{}
    foreach ($key in $Value.Keys) {
        $keyName = [string]$key
        if ($keyName -ieq 'roleAssignments') {
            $rulesValue = $Value[$key]
            if ($null -eq $rulesValue) {
                $copy[$keyName] = @()
            }
            elseif ($rulesValue -is [string] -or
                $rulesValue -is [System.Collections.IDictionary] -or
                $rulesValue -isnot [System.Collections.IEnumerable]) {
                throw "cmrApps entry $Index roleAssignments must be an array of role assignment rules."
            }
            else {
                $rules = [System.Collections.Generic.List[object]]::new()
                $ruleIndex = 0
                foreach ($rule in @($rulesValue)) {
                    $ruleIndex++
                    $rules.Add((ConvertTo-SetupCmrRule -Value $rule -Context "cmrApps entry $Index roleAssignments rule $ruleIndex"))
                }
                $copy[$keyName] = @($rules.ToArray())
            }
        }
        elseif ($keyName -ieq 'connectionReferenceOverrides') {
            $overrideValue = $Value[$key]
            if ($null -ne $overrideValue -and $overrideValue -isnot [System.Collections.IDictionary]) {
                throw "cmrApps entry $Index connectionReferenceOverrides must be a hashtable keyed by connection reference name."
            }
            $copy[$keyName] = Copy-SetupDataValue -Value $overrideValue
        }
        elseif ($keyName -ieq 'appSettings') {
            $settingsValue = $Value[$key]
            if ($null -ne $settingsValue -and $settingsValue -isnot [System.Collections.IDictionary]) {
                throw "cmrApps entry $Index appSettings must be a hashtable of CMR app settings overrides."
            }
            $copy[$keyName] = Copy-SetupDataValue -Value $settingsValue
        }
        elseif ($keyName -ieq 'configurationFiles') {
            $filesValue = $Value[$key]
            if ($null -ne $filesValue -and
                $filesValue -isnot [string] -and
                ($filesValue -is [System.Collections.IDictionary] -or $filesValue -isnot [System.Collections.IEnumerable])) {
                throw "cmrApps entry $Index configurationFiles must be an array of relative paths or path/buildPath hashtables."
            }
            $copy[$keyName] = Copy-SetupDataValue -Value $filesValue
        }
        else {
            $copy[$keyName] = Copy-SetupDataValue -Value $Value[$key]
        }
    }
    return $copy
}

function Get-SetupCmrConfiguration {
    <#
    .SYNOPSIS
        Reads requiresDataverse, CMR apps, role assignment rules and CMR runtime versions for setup.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $requiresDataverse = $true
    if ($null -ne $Config -and $Config.Contains('requiresDataverse') -and $null -ne $Config['requiresDataverse']) {
        if ($Config['requiresDataverse'] -isnot [bool]) {
            throw 'requiresDataverse must be $true or $false.'
        }
        $requiresDataverse = [bool]$Config['requiresDataverse']
    }

    $cmrCliVersion = $null
    if ($null -ne $Config -and $Config.Contains('cmrCliVersion') -and $null -ne $Config['cmrCliVersion']) {
        $cmrCliVersion = [string]$Config['cmrCliVersion']
    }
    $cmrNodeVersion = $null
    if ($null -ne $Config -and $Config.Contains('cmrNodeVersion') -and $null -ne $Config['cmrNodeVersion']) {
        $cmrNodeVersion = [string]$Config['cmrNodeVersion']
    }

    $apps = [System.Collections.Generic.List[object]]::new()
    if ($null -ne $Config -and $Config.Contains('cmrApps') -and $null -ne $Config['cmrApps']) {
        $configuredApps = $Config['cmrApps']
        if ($configuredApps -is [string]) {
            $configuredApps = @($configuredApps)
        }
        elseif ($configuredApps -is [System.Collections.IDictionary] -or
            $configuredApps -isnot [System.Collections.IEnumerable]) {
            throw 'cmrApps must be an array of app keys or app configuration hashtables.'
        }
        $appIndex = 0
        foreach ($app in @($configuredApps)) {
            $appIndex++
            $apps.Add((ConvertTo-SetupCmrApp -Value $app -Index $appIndex))
        }
    }

    return [pscustomobject]@{
        RequiresDataverse = [bool]$requiresDataverse
        CmrCliVersion     = $cmrCliVersion
        CmrNodeVersion    = $cmrNodeVersion
        Apps              = @($apps.ToArray())
    }
}

function Test-SetupCmrConfiguration {
    <#
    .SYNOPSIS
        Validates CMR setup values before preview or apply writes them.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    $requiresDataverseValue = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'RequiresDataverse'
    if ($null -eq $requiresDataverseValue) { $requiresDataverseValue = $true }
    if ($requiresDataverseValue -isnot [bool]) {
        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = 'requiresDataverse must be $true or $false.' })
    }
    $cmrCliVersionValue = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'CmrCliVersion'
    if ($null -ne $cmrCliVersionValue) {
        $value = [string]$cmrCliVersionValue
        $trimmed = $value.Trim()
        if ($trimmed -notin @('', 'latest', 'prerelease') -and
            $trimmed -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z.-]*)?$') {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "cmrCliVersion '$value' is invalid. Use '', 'latest', 'prerelease', or an exact version such as '1.2.0'." })
        }
    }
    $cmrNodeVersionValue = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'CmrNodeVersion'
    if ($null -ne $cmrNodeVersionValue) {
        $value = [string]$cmrNodeVersionValue
        $normalized = $value.Trim() -replace '^[vV]', ''
        if ($normalized -notmatch '^\d+$' -and $normalized -notmatch '^\d+\.\d+\.\d+$') {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "cmrNodeVersion '$value' is invalid. Use a major version such as '24' or an exact version such as '24.11.1'." })
        }
    }

    $seenKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $seenConnectionVariables = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $seenDisplayNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $appIndex = 0
    foreach ($app in @(Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Apps')) {
        $appIndex++
        $keyValue = ([string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'key')).Trim()
        if ([string]::IsNullOrWhiteSpace($keyValue) -or $keyValue -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex must specify a valid key using letters, digits, '.', '_' or '-' and starting with a letter or digit." })
        }
        elseif (-not $seenKeys.Add($keyValue)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app key '$keyValue' is duplicated." })
        }
        else {
            $connectionVariableName = Get-SetupCmrConnectionReferenceVariableName -AppKey $keyValue
            if ($seenConnectionVariables.ContainsKey($connectionVariableName)) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app keys '$($seenConnectionVariables[$connectionVariableName])' and '$keyValue' both use provider variable '$connectionVariableName' after characters outside letters, digits and underscores are replaced with underscores. Use keys that remain distinct." })
            }
            else {
                $seenConnectionVariables[$connectionVariableName] = $keyValue
            }
        }

        $sourceNamePatternValue = Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'sourceNamePattern'
        if ($null -ne $sourceNamePatternValue) {
            if ($sourceNamePatternValue -isnot [string]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex sourceNamePattern must be a string." })
            }
            elseif (-not [string]::IsNullOrWhiteSpace($sourceNamePatternValue)) {
                try {
                    $null = [regex]::new($sourceNamePatternValue.Trim(), [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
                }
                catch {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex sourceNamePattern '$($sourceNamePatternValue.Trim())' is not a valid regular expression." })
                }
            }
        }

        $deploymentMode = ([string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'deploymentMode')).Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($deploymentMode)) { $deploymentMode = 'artifact' }
        if ($deploymentMode -notin @('artifact', 'source')) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex deploymentMode must be 'artifact' or 'source'." })
        }

        $displayNameValue = Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'displayName'
        if ($null -ne $displayNameValue -and $displayNameValue -isnot [string]) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex displayName must be a string." })
        }
        else {
            $displayName = ([string]$displayNameValue).Trim()
            if (-not [string]::IsNullOrWhiteSpace($displayName) -and -not $seenDisplayNames.Add($displayName)) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR displayName '$displayName' is duplicated." })
            }
        }

        $connectionReferenceOverridesValue = Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'connectionReferenceOverrides'
        if ($null -ne $connectionReferenceOverridesValue) {
            if ($connectionReferenceOverridesValue -isnot [System.Collections.IDictionary]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides must be a hashtable keyed by connection reference name." })
            }
            else {
                foreach ($referenceKey in @($connectionReferenceOverridesValue.Keys)) {
                    $referenceName = [string]$referenceKey
                    if ([string]::IsNullOrWhiteSpace($referenceName)) {
                        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides contains an empty connection reference name." })
                        continue
                    }
                    $override = $connectionReferenceOverridesValue[$referenceKey]
                    if ($override -isnot [System.Collections.IDictionary]) {
                        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' must be a hashtable." })
                        continue
                    }
                    foreach ($issue in @(Get-SetupCmrPlainDataIssue -Value $override -Context "CMR app $appIndex connectionReferenceOverrides reference '$referenceName'")) {
                        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = $issue })
                    }
                    foreach ($fieldKey in @($override.Keys)) {
                        $fieldName = [string]$fieldKey
                        $fieldValue = $override[$fieldKey]
                        if ($fieldName -ieq 'authenticationType') {
                            if ($fieldValue -isnot [string] -or [string]::IsNullOrWhiteSpace($fieldValue)) {
                                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' authenticationType must be a non-empty string." })
                            }
                        }
                        elseif ($fieldName -ieq 'allowedActions') {
                            if ($fieldValue -is [string] -or $fieldValue -isnot [System.Collections.IEnumerable] -or @($fieldValue).Count -eq 0 -or
                                @($fieldValue | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
                                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' allowedActions must be a non-empty array of action names." })
                            }
                        }
                        elseif ($fieldName -ieq 'dataSets') {
                            if ($fieldValue -isnot [System.Collections.IDictionary]) {
                                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' dataSets must be a hashtable keyed by source dataset name." })
                                continue
                            }
                            foreach ($datasetKey in @($fieldValue.Keys)) {
                                $datasetName = [string]$datasetKey
                                if ([string]::IsNullOrWhiteSpace($datasetName)) {
                                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' contains an empty dataset name." })
                                    continue
                                }
                                $datasetOverride = $fieldValue[$datasetKey]
                                if ($datasetOverride -isnot [System.Collections.IDictionary]) {
                                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' dataset '$datasetName' must be a hashtable." })
                                    continue
                                }
                                foreach ($datasetFieldKey in @($datasetOverride.Keys)) {
                                    $datasetFieldName = [string]$datasetFieldKey
                                    $datasetFieldValue = $datasetOverride[$datasetFieldKey]
                                    if ($datasetFieldName -ieq 'datasetName') {
                                        if ($datasetFieldValue -isnot [string] -or [string]::IsNullOrWhiteSpace($datasetFieldValue)) {
                                            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' dataset '$datasetName' datasetName must be a non-empty string." })
                                        }
                                    }
                                    elseif ($datasetFieldName -ieq 'dataSources') {
                                        if ($datasetFieldValue -isnot [System.Collections.IDictionary]) {
                                            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' dataset '$datasetName' dataSources must be a hashtable keyed by source data source name." })
                                            continue
                                        }
                                        foreach ($dataSourceKey in @($datasetFieldValue.Keys)) {
                                            $dataSourceName = [string]$dataSourceKey
                                            if ([string]::IsNullOrWhiteSpace($dataSourceName)) {
                                                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' dataset '$datasetName' contains an empty data source name." })
                                                continue
                                            }
                                            $dataSourceOverride = $datasetFieldValue[$dataSourceKey]
                                            if ($dataSourceOverride -isnot [System.Collections.IDictionary]) {
                                                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' data source '$dataSourceName' metadata overrides must be a hashtable." })
                                            }
                                        }
                                    }
                                    else {
                                        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' dataset '$datasetName' cannot override field '$datasetFieldName'. Supported dataset fields: datasetName, dataSources." })
                                    }
                                }
                            }
                        }
                        else {
                            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex connectionReferenceOverrides reference '$referenceName' cannot override field '$fieldName'. Supported fields: dataSets, allowedActions, authenticationType. Connector identity fields (id, displayName, dataSources) and sharedConnectionId are fixed." })
                        }
                    }
                }
            }
        }

        $appSettingsOverridesValue = Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'appSettings'
        if ($null -ne $appSettingsOverridesValue) {
            if ($appSettingsOverridesValue -isnot [System.Collections.IDictionary]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex appSettings must be a hashtable of CMR app settings overrides." })
            }
            else {
                foreach ($issue in @(Get-SetupCmrPlainDataIssue -Value $appSettingsOverridesValue -Context "CMR app $appIndex appSettings")) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = $issue })
                }
            }
        }

        $configurationFileEntries = @((Get-SetupCmrConfigurationFileEntryList -InputObject $app).Items)
        if ($configurationFileEntries.Count -gt 0) {
            $seenConfigurationPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            $seenConfigurationBuildPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            $fileIndex = 0
            foreach ($configurationFileEntry in $configurationFileEntries) {
                $fileIndex++
                if ($configurationFileEntry -is [string]) {
                    $sourcePath = $configurationFileEntry
                    $buildPath = $configurationFileEntry
                }
                elseif ($configurationFileEntry -is [System.Collections.IDictionary]) {
                    $sourcePath = [string]$configurationFileEntry['path']
                    $buildPathRaw = $configurationFileEntry['buildPath']
                    $buildPath = if ($null -eq $buildPathRaw -or [string]::IsNullOrWhiteSpace([string]$buildPathRaw)) { $sourcePath } else { [string]$buildPathRaw }
                }
                else {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex configurationFiles entry $fileIndex must be a relative path string or path/buildPath hashtable." })
                    continue
                }
                $sourcePathError = Test-SetupCmrRelativePath -Path $sourcePath -Context "CMR app $appIndex configurationFiles entry $fileIndex path"
                if (-not [string]::IsNullOrWhiteSpace($sourcePathError)) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = $sourcePathError })
                }
                else {
                    $normalizedSourcePath = ([string]$sourcePath).Trim().Replace('\', '/')
                    if (-not $seenConfigurationPaths.Add($normalizedSourcePath)) {
                        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex configurationFiles lists source path '$normalizedSourcePath' more than once." })
                    }
                }
                $buildPathError = Test-SetupCmrRelativePath -Path $buildPath -Context "CMR app $appIndex configurationFiles entry $fileIndex buildPath"
                if (-not [string]::IsNullOrWhiteSpace($buildPathError)) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = $buildPathError })
                }
                else {
                    $normalizedBuildPath = ([string]$buildPath).Trim().Replace('\', '/')
                    if (-not $seenConfigurationBuildPaths.Add($normalizedBuildPath)) {
                        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex configurationFiles lists build output path '$normalizedBuildPath' more than once." })
                    }
                }
            }
        }

        $rawRules = $null
        if ($app -is [System.Collections.IDictionary]) {
            if ($app.Contains('roleAssignments')) { $rawRules = $app['roleAssignments'] }
        }
        elseif ($null -ne $app -and $app.PSObject -and $null -ne $app.PSObject.Properties['roleAssignments']) {
            $rawRules = $app.roleAssignments
        }
        if ($null -eq $rawRules) {
            $rules = @()
        }
        elseif ($rawRules -is [string] -or $rawRules -is [System.Collections.IDictionary] -or $rawRules -isnot [System.Collections.IEnumerable]) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex roleAssignments must be an array of role assignment rules." })
            continue
        }
        else {
            $rules = $rawRules
        }

        $seenRoles = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $ruleIndex = 0
        foreach ($rule in @($rules)) {
            $ruleIndex++
            if ($rule -isnot [System.Collections.IDictionary]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex role assignment $ruleIndex must be a hashtable." })
                continue
            }
            $unknownKeys = @($rule.Keys | Where-Object { [string]$_ -notin @('role', 'principals') })
            if ($unknownKeys.Count -gt 0) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex role assignment $ruleIndex has unknown properties: $($unknownKeys -join ', '). Supported properties: role, principals." })
            }
            $role = ([string](Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'role')).Trim()
            if ([string]::IsNullOrWhiteSpace($role) -or $role -notmatch '^(?:MicrosoftApp|Repository)[A-Za-z0-9]+$') {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex role assignment $ruleIndex must use an actual platform role name such as MicrosoftAppReader, MicrosoftAppContributor or RepositoryContributor." })
            }
            elseif (-not $seenRoles.Add($role)) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex configures role '$role' more than once." })
            }
            elseif ($deploymentMode -ne 'source' -and $role -like 'Repository*') {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex uses repository role '$role' with artifact deploymentMode; repository roles require source mode." })
            }

            if (-not $rule.Contains('principals')) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex role assignment '$role' must specify principals." })
                continue
            }
            $principalsValue = $rule['principals']
            if ($null -eq $principalsValue) {
                $principals = @()
            }
            elseif ($principalsValue -is [string]) {
                $principals = @($principalsValue)
            }
            elseif ($principalsValue -is [System.Collections.IDictionary] -or
                $principalsValue -isnot [System.Collections.IEnumerable]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex role assignment '$role' principals must be a string or an array of strings." })
                continue
            }
            else {
                $principals = @($principalsValue)
            }
            foreach ($principalValue in $principals) {
                if ($principalValue -isnot [string] -or [string]::IsNullOrWhiteSpace($principalValue)) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex role assignment '$role' contains an empty or invalid principal value." })
                    continue
                }
                foreach ($token in ($principalValue -split '[,;\r\n]+')) {
                    $principal = $token.Trim()
                    if ([string]::IsNullOrWhiteSpace($principal)) { continue }
                    $isObjectId = $principal -match '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
                    $isEmail = (-not $isObjectId) -and $principal -match '^[^@\s,;]+@[^@\s,;]+$' -and $principal -notmatch '[\x00-\x1f\x7f]'
                    $hasPlaceholder = $principal -match '\$\([^)]+\)'
                    if (-not $isObjectId -and -not $isEmail -and -not $hasPlaceholder) {
                        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "CMR app $appIndex role assignment '$role' principal '$principal' must be an email address, Entra object ID or `$(ENV_VAR) placeholder." })
                    }
                }
            }
        }
    }

    return @($issues.ToArray())
}

function Assert-SetupCmrConfiguration {
    <#
    .SYNOPSIS
        Stops preview or apply when configured CMR values are invalid.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    $errors = @(Test-SetupCmrConfiguration -Configuration $Configuration | Where-Object { $_.Severity -eq 'Error' })
    if ($errors.Count -gt 0) {
        throw "CMR configuration is invalid: $($errors[0].Message)"
    }
}

function Get-SetupCmrVersionDisplay {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()]$Value,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Default
    )

    if ($null -ne $Value) {
        if ([string]::IsNullOrWhiteSpace([string]$Value)) { return 'latest stable' }
        return ([string]$Value).Trim()
    }
    if (-not [string]::IsNullOrWhiteSpace($Default)) {
        return "shared default ($Default)"
    }
    return 'not set'
}

function Get-SetupCmrSummary {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][pscustomobject]$Defaults
    )

    $apps = @(Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Apps')
    $appCount = $apps.Count
    $requiresDataverse = [bool](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'RequiresDataverse')
    $requirement = if ($requiresDataverse) { 'Dataverse required' } else { 'Dataverse not required' }
    $cliDisplay = Get-SetupCmrVersionDisplay -Value (Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'CmrCliVersion') -Default $(if ($null -ne $Defaults -and $Defaults.PSObject.Properties['CmrCliVersion']) { [string]$Defaults.CmrCliVersion } else { '' })
    $nodeDisplay = Get-SetupCmrVersionDisplay -Value (Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'CmrNodeVersion') -Default $(if ($null -ne $Defaults -and $Defaults.PSObject.Properties['CmrNodeVersion']) { [string]$Defaults.CmrNodeVersion } else { '' })
    return "$appCount CMR app(s); $requirement; CLI $cliDisplay; Node $nodeDisplay"
}

function ConvertTo-SetupCmrConfigurationData {
    <#
    .SYNOPSIS
        Converts the CMR editor state into alm-config.psd1 root values.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    $cmrCliVersion = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'CmrCliVersion'
    $cmrNodeVersion = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'CmrNodeVersion'
    $apps = @(
        foreach ($app in @(Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Apps')) {
            if ($app -is [System.Collections.IDictionary]) {
                $appCopy = [ordered]@{}
                foreach ($key in $app.Keys) {
                    $keyName = [string]$key
                    if ($keyName -ieq 'roleAssignments') {
                        $rules = @(
                            foreach ($rule in @($app[$key])) {
                                if ($rule -is [System.Collections.IDictionary]) {
                                    $ruleCopy = [ordered]@{}
                                    foreach ($ruleKey in $rule.Keys) {
                                        $ruleKeyName = [string]$ruleKey
                                        if ($ruleKeyName -ieq 'principals') {
                                            $principalsValue = $rule[$ruleKey]
                                            if ($null -eq $principalsValue) {
                                                $ruleCopy[$ruleKeyName] = @()
                                            }
                                            elseif ($principalsValue -is [string]) {
                                                $ruleCopy[$ruleKeyName] = @([string]$principalsValue)
                                            }
                                            else {
                                                $ruleCopy[$ruleKeyName] = @(foreach ($item in @($principalsValue)) { [string]$item })
                                            }
                                        }
                                        else {
                                            $ruleCopy[$ruleKeyName] = Copy-SetupDataValue -Value $rule[$ruleKey]
                                        }
                                    }
                                    $ruleCopy
                                }
                                else {
                                    Copy-SetupDataValue -Value $rule
                                }
                            }
                        )
                        $appCopy[$keyName] = $rules
                    }
                    else {
                        $appCopy[$keyName] = Copy-SetupDataValue -Value $app[$key]
                    }
                }
                $appCopy
            }
            elseif ($app -is [string]) {
                [ordered]@{ key = $app }
            }
            else {
                Copy-SetupDataValue -Value $app
            }
        }
    )
    return [ordered]@{
        requiresDataverse = [bool](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'RequiresDataverse')
        cmrApps           = @($apps)
        cmrCliVersion     = if ($null -eq $cmrCliVersion) { $null } else { [string]$cmrCliVersion }
        cmrNodeVersion    = if ($null -eq $cmrNodeVersion) { $null } else { [string]$cmrNodeVersion }
    }
}

function Set-SetupCmrConfigurationSetting {
    <#
    .SYNOPSIS
        Copies edited CMR root settings into the setup settings map.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates an in-memory setup settings map only; repository writes happen after preview.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    $data = ConvertTo-SetupCmrConfigurationData -Configuration $Configuration
    foreach ($key in @('requiresDataverse', 'cmrApps', 'cmrCliVersion', 'cmrNodeVersion')) {
        foreach ($existing in @($Settings.Keys)) {
            if ([string]$existing -ieq $key) {
                $Settings.Remove($existing)
            }
        }
    }
    foreach ($entry in $data.GetEnumerator()) {
        $Settings[[string]$entry.Key] = $entry.Value
    }
}

function Get-SetupCmrConnectionReferenceVariableName {
    <#
    .SYNOPSIS
        Builds the one provider variable name for an app's CMR connection references.
    .DESCRIPTION
        Mirrors the runtime pattern: the CMR_CONNECTION_REF_ prefix followed by the app
        key, replacing characters outside letters, digits and underscores with
        underscores.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$AppKey
    )

    $keySegment = $AppKey -replace '[^A-Za-z0-9_]', '_'
    return "CMR_CONNECTION_REF_${keySegment}"
}

function Get-SetupCmrRuntimeValueRequirement {
    <#
    .SYNOPSIS
        Lists the per-environment provider values needed by configured CMR apps.
    .DESCRIPTION
        Returns requirement records compatible with the environment runtime-values
        editor. Dataverse-independent repositories with CMR apps need
        POWER_PLATFORM_ENVIRONMENT_ID in every environment. Role-assignment and
        display-name placeholders are required, and each app whose exported source
        metadata uses shared connections needs one CMR_CONNECTION_REF_<app-key>
        variable containing a JSON object keyed by connection reference name.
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
                Kind            = 'CMR'
                RuntimeName     = $RuntimeName
                DisplayName     = $DisplayName
                IsSensitive     = $false
                HasDefaultValue = $false
                PassAsSecret    = $true
                AllowSecret     = $true
            })
    }

    $apps = @(Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Apps')
    if ($apps.Count -eq 0) {
        return [object[]]@()
    }
    if (-not [bool](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'RequiresDataverse')) {
        & $addRequirement 'POWER_PLATFORM_ENVIRONMENT_ID' 'Power Platform environment ID'
    }

    $addPlaceholderRequirement = {
        param([string]$Text, [string]$Description)
        foreach ($match in [regex]::Matches($Text, '\$\(\s*(?<name>[^)|]+?)(?:\s*\|[^)]*)?\)')) {
            $name = $match.Groups['name'].Value.Trim()
            if ($name -match '^[A-Za-z_][A-Za-z0-9_]*$') {
                & $addRequirement $name $Description
            }
        }
    }

    foreach ($app in $apps) {
        $appKey = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'key')
        $appLabel = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'displayName')
        if ([string]::IsNullOrWhiteSpace($appLabel)) { $appLabel = $appKey }
        $displayNameTemplate = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'displayName')
        if (-not [string]::IsNullOrWhiteSpace($displayNameTemplate)) {
            & $addPlaceholderRequirement $displayNameTemplate "Display name placeholder for CMR app '$appLabel'"
        }
        foreach ($rule in @(Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'roleAssignments')) {
            $role = [string](Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'role')
            $principals = @(Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'principals')
            foreach ($principal in $principals) {
                if ($principal -isnot [string]) { continue }
                & $addPlaceholderRequirement $principal "Principal placeholder for CMR role '$role' on '$appLabel'"
            }
        }
        $connectionOverrides = Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'connectionReferenceOverrides'
        foreach ($placeholderName in @(Get-SetupCmrPlaceholderName -Value $connectionOverrides)) {
            & $addRequirement $placeholderName "Connection reference override placeholder for CMR app '$appLabel'"
        }
        $appSettingsOverrides = Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'appSettings'
        foreach ($placeholderName in @(Get-SetupCmrPlaceholderName -Value $appSettingsOverrides)) {
            & $addRequirement $placeholderName "App setting placeholder for CMR app '$appLabel'"
        }
        $configurationFiles = @((Get-SetupCmrConfigurationFileEntryList -InputObject $app).Items)
        if ($configurationFiles.Count -gt 0) {
            $fileEntries = @($configurationFiles)
            foreach ($fileEntry in $fileEntries) {
                $sourcePath = if ($fileEntry -is [string]) {
                    $fileEntry
                }
                elseif ($fileEntry -is [System.Collections.IDictionary] -and -not [string]::IsNullOrWhiteSpace([string]$fileEntry['path'])) {
                    [string]$fileEntry['path']
                }
                else { '' }
                if ([string]::IsNullOrWhiteSpace($sourcePath)) { continue }
                $normalizedSourcePath = $sourcePath.Trim().Replace('\', '/')
                if (-not [string]::IsNullOrWhiteSpace($RepositoryRoot) -and $appKey -match '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
                    $configurationFilePath = Join-Path (Join-Path (Join-Path $RepositoryRoot 'cmr-apps') $appKey) $normalizedSourcePath
                    if (Test-Path -LiteralPath $configurationFilePath -PathType Leaf) {
                        try {
                            $fileContent = Get-Content -LiteralPath $configurationFilePath -Raw -ErrorAction Stop
                            foreach ($placeholderName in @(Get-SetupCmrPlaceholderName -Value $fileContent)) {
                                & $addRequirement $placeholderName "Configuration file placeholder in '$normalizedSourcePath' for CMR app '$appLabel'"
                            }
                        }
                        catch {
                            Write-Verbose "Could not read CMR configuration file '$configurationFilePath': $($_.Exception.Message)"
                        }
                    }
                }
            }
        }

        $hasSharedConnectionRefs = $false
        if (-not [string]::IsNullOrWhiteSpace($RepositoryRoot) -and $appKey -match '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
            $sourceConfigPath = Join-Path (Join-Path (Join-Path $RepositoryRoot 'cmr-apps') $appKey) 'ms.config.json'
            if (Test-Path -LiteralPath $sourceConfigPath -PathType Leaf) {
                try {
                    $sourceConfig = Get-Content -LiteralPath $sourceConfigPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                    $connectionReferences = if ($sourceConfig -is [System.Collections.IDictionary]) { $sourceConfig['connectionReferences'] } else { $null }
                    if ($connectionReferences -is [System.Collections.IDictionary]) {
                        foreach ($reference in $connectionReferences.Values) {
                            if ($reference -is [System.Collections.IDictionary] -and
                                -not [string]::IsNullOrWhiteSpace([string]$reference['sharedConnectionId'])) {
                                $hasSharedConnectionRefs = $true
                                break
                            }
                        }
                    }
                }
                catch {
                    Write-Verbose "Could not read CMR source metadata '$sourceConfigPath': $($_.Exception.Message)"
                }
            }
        }
        if ($hasSharedConnectionRefs) {
            $variableName = Get-SetupCmrConnectionReferenceVariableName -AppKey $appKey
            if ($seen.Add($variableName)) {
                $requirements.Add([pscustomobject]@{
                        Kind            = 'CMR'
                        RuntimeName     = $variableName
                        DisplayName     = "CMR target connection IDs for app '$appLabel' (JSON object keyed by connection reference name)"
                        IsSensitive     = $false
                        HasDefaultValue = $false
                        PassAsSecret    = $true
                        AllowSecret     = $true
                    })
            }
        }
    }

    return [object[]]@($requirements.ToArray())
}

function Get-SetupCombinedRuntimeValueRequirement {
    <#
    .SYNOPSIS
        Combines solution runtime-value requirements with CMR prerequisites.
    .DESCRIPTION
        Keeps the existing solution-derived order and appends CMR environment
        prerequisites whose runtime names are not already present.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object]$SolutionData,
        [Parameter()][AllowNull()][object]$CmrConfiguration,
        [Parameter()][AllowNull()][object]$FabricConfiguration,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$RepositoryRoot = ''
    )

    $combined = [System.Collections.Generic.List[object]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $candidates = @(Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'RuntimeValueRequirements')
    if ($null -ne $CmrConfiguration) {
        $candidates += @(Get-SetupCmrRuntimeValueRequirement -Configuration ([pscustomobject]$CmrConfiguration) -RepositoryRoot $RepositoryRoot)
    }
    if ($null -ne $FabricConfiguration) {
        $candidates += @(Get-SetupFabricRuntimeValueRequirement -Configuration ([pscustomobject]$FabricConfiguration) -RepositoryRoot $RepositoryRoot)
    }
    foreach ($requirement in $candidates) {
        if ($null -eq $requirement) { continue }
        $runtimeName = [string](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'RuntimeName')
        if ([string]::IsNullOrWhiteSpace($runtimeName)) { continue }
        if ($seen.Add($runtimeName)) {
            $combined.Add($requirement)
        }
    }
    return [object[]]@($combined.ToArray())
}

function Get-SetupCmrConfigurationWarning {
    <#
    .SYNOPSIS
        Returns non-fatal setup warnings for CMR source metadata that cannot be checked.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$RepositoryRoot = ''
    )

    if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) { return '' }
    $warnings = [System.Collections.Generic.List[string]]::new()
    foreach ($app in @(Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Apps')) {
        $appKey = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'key')
        if ([string]::IsNullOrWhiteSpace($appKey) -or $appKey -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { continue }
        $appLabel = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'displayName')
        if ([string]::IsNullOrWhiteSpace($appLabel)) { $appLabel = $appKey }
        $sourceConfigPath = Join-Path (Join-Path (Join-Path $RepositoryRoot 'cmr-apps') $appKey) 'ms.config.json'
        if (-not (Test-Path -LiteralPath $sourceConfigPath -PathType Leaf)) {
            $warnings.Add("CMR app '$appLabel' has no exported source metadata at 'cmr-apps/$appKey/ms.config.json' yet, so setup cannot check its CMR connection reference prerequisites. Export the app first.")
            continue
        }
        try {
            $sourceConfig = Get-Content -LiteralPath $sourceConfigPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
            if ($sourceConfig -isnot [System.Collections.IDictionary]) {
                throw 'Expected a JSON object.'
            }
        }
        catch {
            $warnings.Add("CMR app '$appLabel' exported source metadata at 'cmr-apps/$appKey/ms.config.json' could not be read, so setup cannot check its CMR connection reference prerequisites. Export the app again.")
        }
        $configurationFiles = @((Get-SetupCmrConfigurationFileEntryList -InputObject $app).Items)
        if ($configurationFiles.Count -gt 0) {
            $fileEntries = @($configurationFiles)
            foreach ($fileEntry in $fileEntries) {
                $sourcePath = if ($fileEntry -is [string]) {
                    $fileEntry
                }
                elseif ($fileEntry -is [System.Collections.IDictionary] -and -not [string]::IsNullOrWhiteSpace([string]$fileEntry['path'])) {
                    [string]$fileEntry['path']
                }
                else { '' }
                if ([string]::IsNullOrWhiteSpace($sourcePath)) { continue }
                $normalizedSourcePath = $sourcePath.Trim().Replace('\', '/')
                $configurationFilePath = Join-Path (Join-Path (Join-Path $RepositoryRoot 'cmr-apps') $appKey) $normalizedSourcePath
                if (-not (Test-Path -LiteralPath $configurationFilePath -PathType Leaf)) {
                    $warnings.Add("CMR app '$appLabel' configurationFiles source path '$normalizedSourcePath' does not exist at 'cmr-apps/$appKey/$normalizedSourcePath' yet, so setup cannot check its placeholder prerequisites. Export or add the file first.")
                }
            }
        }
    }
    return ($warnings -join ' ')
}

function Show-SetupCmrConfigurationTable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][pscustomobject]$Defaults
    )

    Write-Section -Message 'Copilot Managed Runtime apps'
    Write-Host "Requires Dataverse: $(if ([bool](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'RequiresDataverse')) { 'Yes' } else { 'No' })"
    Write-Host "CMR CLI version: $(Get-SetupCmrVersionDisplay -Value (Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'CmrCliVersion') -Default $(if ($null -ne $Defaults -and $Defaults.PSObject.Properties['CmrCliVersion']) { [string]$Defaults.CmrCliVersion } else { '' }))"
    Write-Host "CMR Node.js version: $(Get-SetupCmrVersionDisplay -Value (Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'CmrNodeVersion') -Default $(if ($null -ne $Defaults -and $Defaults.PSObject.Properties['CmrNodeVersion']) { [string]$Defaults.CmrNodeVersion } else { '' }))"
    foreach ($app in @(Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Apps')) {
        $appKey = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'key')
        $mode = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'deploymentMode')
        if ([string]::IsNullOrWhiteSpace($mode)) { $mode = 'artifact' }
        $displayName = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'displayName')
        $ruleCount = @(Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'roleAssignments').Count
        Write-Host "  App $appKey [$mode]$($(if ([string]::IsNullOrWhiteSpace($displayName)) { '' } else { " -> $displayName" })) with $ruleCount role assignment rule(s)"
    }
}

function Read-SetupCmrDataValue {
    <#
    .SYNOPSIS
        Reads one PowerShell data value for a CMR override without executing it.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][AllowNull()][object]$DefaultValue,
        [Parameter()][string[]]$Guidance = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $defaultText = if ($null -eq $DefaultValue) { '' } else { ConvertTo-SetupPowerShellDataLiteral -Value $DefaultValue }
    $text = Read-TextWithDefault `
        -Prompt "$Prompt (PowerShell data value; strings support `$(ENV_VAR) placeholders)" `
        -DefaultValue $defaultText `
        -AllowEmpty `
        -PromptGuidanceLines (@('Enter a string, number, Boolean, array or hashtable. Enter --remove-- to remove the override.') + @($Guidance)) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $text) { return [pscustomobject]@{ Changed = $false; Remove = $false; Value = $null } }
    $trimmed = $text.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed -ieq '--remove--') {
        return [pscustomobject]@{ Changed = $true; Remove = $true; Value = $null }
    }
    try {
        $value = ConvertFrom-SetupDataPowerShellValue -Text $trimmed
        $plainIssues = @(Get-SetupCmrPlainDataIssue -Value $value -Context $Prompt)
        if ($plainIssues.Count -gt 0) {
            throw $plainIssues[0]
        }
        return [pscustomobject]@{ Changed = $true; Remove = $false; Value = $value }
    }
    catch {
        Write-Host "The value could not be read as PowerShell data: $($_.Exception.Message) The setting was not changed." -ForegroundColor Yellow
        return [pscustomobject]@{ Changed = $false; Remove = $false; Value = $null }
    }
}

function Invoke-SetupCmrAppSettingsEditor {
    <#
    .SYNOPSIS
        Edits per-environment CMR appSettings overrides for one app.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$App,
        [Parameter(Mandatory)][string]$AppKey,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $hadProperty = $App.Contains('appSettings') -and $null -ne $App['appSettings']
    $settings = if ($hadProperty) { $App['appSettings'] } else { [ordered]@{} }
    $dirty = $false
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $startIndex = $items.Count
        $rows = [System.Collections.Generic.List[object]]::new()
        $keys = @($settings.Keys)
        for ($index = 0; $index -lt $keys.Count; $index++) {
            $key = [string]$keys[$index]
            $valueText = Format-SetupDataFieldValue -Value $settings[$keys[$index]]
            $items.Add("App setting: $key")
            $actions.Add([pscustomobject]@{ Kind = 'Entry'; Index = $index })
            $rows.Add([pscustomobject]@{
                    Cells   = @($key, $valueText)
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($rows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'App settings overrides'
                    StartIndex = $startIndex
                    ItemCount  = $rows.Count
                    Columns    = @('Setting', 'Value')
                    Rows       = $rows.ToArray()
                })
        }
        $moreIndex = $items.Count
        $items.Add('Add app setting override'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreIndex
                ItemCount  = 2
                IsAction   = $true
            })
        $selection = Select-FromMenu `
            -Title "CMR app '$AppKey' app settings overrides" `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PreserveExistingContent `
            -SkipPromptGuidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { break }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -ne 'Entry' -or $rowAction.Action -ne 'Remove') {
                throw 'A CMR app settings table action did not target an app setting override.'
            }
            $key = [string]$keys[$action.Index]
            if (Read-YesNo -Prompt "Remove CMR app setting override '$key'?" -DefaultNo) {
                $settings.Remove($key)
                $dirty = $true
            }
            continue
        }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'Add' {
                $newKey = Read-TextWithDefault `
                    -Prompt 'CMR app setting name (for example showHeader)' `
                    -DefaultValue '' `
                    -PromptGuidanceLines @('Use the CMR ms.config.json appSettings property name. Values may use $(ENV_VAR) placeholders.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                $newKey = $newKey.Trim()
                if ([string]::IsNullOrWhiteSpace($newKey) -or $settings.Contains($newKey)) {
                    Write-Host "App setting '$newKey' is empty or already configured." -ForegroundColor Red
                    continue
                }
                $valueResult = Read-SetupCmrDataValue -Prompt "Value for CMR app setting '$newKey'" -DefaultValue $null -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if (-not $valueResult.Changed -or $valueResult.Remove) { continue }
                $settings[$newKey] = $valueResult.Value
                $dirty = $true
            }
            'Entry' {
                $key = [string]$keys[$action.Index]
                $valueResult = Read-SetupCmrDataValue -Prompt "Value for CMR app setting '$key'" -DefaultValue $settings[$keys[$action.Index]] -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($valueResult.Changed) {
                    if ($valueResult.Remove) {
                        $settings.Remove($key)
                    }
                    else {
                        $settings[$key] = $valueResult.Value
                    }
                    $dirty = $true
                }
            }
            'Done' {
                if (-not $dirty) { return }
                if ($settings.Count -eq 0) {
                    $App.Remove('appSettings')
                }
                else {
                    $App['appSettings'] = $settings
                }
                return
            }
        }
    }
}

function Invoke-SetupCmrDataSourcesOverridesEditor {
    <#
    .SYNOPSIS
        Edits table and connector metadata field overrides inside one dataset override.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$DatasetOverride,
        [Parameter(Mandatory)][string]$AppKey,
        [Parameter(Mandatory)][string]$ReferenceName,
        [Parameter(Mandatory)][string]$DatasetName,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $hadDataSources = $DatasetOverride.Contains('dataSources') -and $null -ne $DatasetOverride['dataSources']
    $dataSources = if ($hadDataSources) { $DatasetOverride['dataSources'] } else { [ordered]@{} }
    $dirty = $false
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $startIndex = $items.Count
        $rows = [System.Collections.Generic.List[object]]::new()
        $flattened = [System.Collections.Generic.List[object]]::new()
        foreach ($dataSourceKey in @($dataSources.Keys)) {
            $metadata = $dataSources[$dataSourceKey]
            if ($metadata -isnot [System.Collections.IDictionary]) { continue }
            foreach ($fieldKey in @($metadata.Keys)) {
                $flattened.Add([pscustomobject]@{
                        DataSource   = [string]$dataSourceKey
                        Field        = [string]$fieldKey
                        Value        = $metadata[$fieldKey]
                    })
            }
        }
        for ($index = 0; $index -lt $flattened.Count; $index++) {
            $entry = $flattened[$index]
            $items.Add("Metadata override: $($entry.DataSource).$($entry.Field)")
            $actions.Add([pscustomobject]@{ Kind = 'Field'; Index = $index })
            $rows.Add([pscustomobject]@{
                    Cells   = @($entry.DataSource, $entry.Field, (Format-SetupDataFieldValue -Value $entry.Value))
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($rows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'Data source metadata overrides'
                    StartIndex = $startIndex
                    ItemCount  = $rows.Count
                    Columns    = @('Data source', 'Field', 'Value')
                    Rows       = $rows.ToArray()
                })
        }
        $moreIndex = $items.Count
        $items.Add('Add metadata override'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreIndex
                ItemCount  = 2
                IsAction   = $true
            })
        $selection = Select-FromMenu `
            -Title "CMR app '$AppKey' reference '$ReferenceName' dataset '$DatasetName' data source overrides" `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PreserveExistingContent `
            -SkipPromptGuidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { break }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -ne 'Field' -or $rowAction.Action -ne 'Remove') {
                throw 'A CMR data source metadata override table action did not target a metadata override.'
            }
            $entry = $flattened[$action.Index]
            if (Read-YesNo -Prompt "Remove metadata override '$($entry.Field)' for data source '$($entry.DataSource)'?" -DefaultNo) {
                $sourceKey = @($dataSources.Keys | Where-Object { [string]$_ -ieq $entry.DataSource } | Select-Object -First 1)
                if ($sourceKey.Count -gt 0) {
                    $metadata = $dataSources[$sourceKey[0]]
                    $fieldKey = @($metadata.Keys | Where-Object { [string]$_ -ieq $entry.Field } | Select-Object -First 1)
                    if ($fieldKey.Count -gt 0) {
                        $metadata.Remove($fieldKey[0])
                    }
                    if ($metadata.Count -eq 0) {
                        $dataSources.Remove($sourceKey[0])
                    }
                }
                $dirty = $true
            }
            continue
        }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'Add' {
                $newDataSource = Read-TextWithDefault -Prompt 'Source data source name (for example contact or GetItems)' -DefaultValue '' -PromptGuidanceLines @('Must match a data source name in the exported source ms.config.json.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $newDataSource = $newDataSource.Trim()
                if ([string]::IsNullOrWhiteSpace($newDataSource)) { continue }
                $newField = Read-TextWithDefault -Prompt 'Metadata field name (for example tableName or allowedActions)' -DefaultValue '' -PromptGuidanceLines @('Must match a field already present in the exported source metadata for that data source.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $newField = $newField.Trim()
                if ([string]::IsNullOrWhiteSpace($newField)) { continue }
                $existingDataSourceKey = @($dataSources.Keys | Where-Object { [string]$_ -ieq $newDataSource } | Select-Object -First 1)
                $targetDataSourceKey = if ($existingDataSourceKey.Count -gt 0) { $existingDataSourceKey[0] } else { $newDataSource }
                if ($null -eq $dataSources[$targetDataSourceKey]) { $dataSources[$targetDataSourceKey] = [ordered]@{} }
                $metadata = $dataSources[$targetDataSourceKey]
                if ($metadata -isnot [System.Collections.IDictionary]) {
                    Write-Host "Data source '$newDataSource' override metadata is not a hashtable." -ForegroundColor Red
                    continue
                }
                if ($metadata.Contains($newField)) {
                    Write-Host "Metadata override '$newField' for data source '$newDataSource' is already configured." -ForegroundColor Red
                    continue
                }
                $valueResult = Read-SetupCmrDataValue -Prompt "Value for data source '$newDataSource' field '$newField'" -DefaultValue $null -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if (-not $valueResult.Changed -or $valueResult.Remove) { continue }
                $metadata[$newField] = $valueResult.Value
                $dirty = $true
            }
            'Field' {
                $entry = $flattened[$action.Index]
                $valueResult = Read-SetupCmrDataValue -Prompt "Value for data source '$($entry.DataSource)' field '$($entry.Field)'" -DefaultValue $entry.Value -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($valueResult.Changed) {
                    $sourceKey = @($dataSources.Keys | Where-Object { [string]$_ -ieq $entry.DataSource } | Select-Object -First 1)
                    if ($sourceKey.Count -gt 0) {
                        $metadata = $dataSources[$sourceKey[0]]
                        $fieldKey = @($metadata.Keys | Where-Object { [string]$_ -ieq $entry.Field } | Select-Object -First 1)
                        if ($fieldKey.Count -gt 0) {
                            if ($valueResult.Remove) {
                                $metadata.Remove($fieldKey[0])
                                if ($metadata.Count -eq 0) { $dataSources.Remove($sourceKey[0]) }
                            }
                            else {
                                $metadata[$fieldKey[0]] = $valueResult.Value
                            }
                            $dirty = $true
                        }
                    }
                }
            }
            'Done' {
                if (-not $dirty) { return }
                if ($dataSources.Count -eq 0) {
                    $DatasetOverride.Remove('dataSources')
                }
                else {
                    $DatasetOverride['dataSources'] = $dataSources
                }
                return
            }
        }
    }
}

function Invoke-SetupCmrDataSetOverridesEditor {
    <#
    .SYNOPSIS
        Edits dataset names and data source metadata overrides for one connection reference.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$ReferenceOverride,
        [Parameter(Mandatory)][string]$AppKey,
        [Parameter(Mandatory)][string]$ReferenceName,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $hadDataSets = $ReferenceOverride.Contains('dataSets') -and $null -ne $ReferenceOverride['dataSets']
    $dataSets = if ($hadDataSets) { $ReferenceOverride['dataSets'] } else { [ordered]@{} }
    $dirty = $false
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $startIndex = $items.Count
        $rows = [System.Collections.Generic.List[object]]::new()
        $datasetKeys = @($dataSets.Keys)
        for ($index = 0; $index -lt $datasetKeys.Count; $index++) {
            $datasetKey = [string]$datasetKeys[$index]
            $datasetOverride = $dataSets[$datasetKeys[$index]]
            $targetName = if ($datasetOverride -is [System.Collections.IDictionary] -and $datasetOverride.Contains('datasetName')) { [string]$datasetOverride['datasetName'] } else { '' }
            $fieldCount = 0
            if ($datasetOverride -is [System.Collections.IDictionary] -and $datasetOverride.Contains('dataSources') -and $datasetOverride['dataSources'] -is [System.Collections.IDictionary]) {
                foreach ($dataSourceValue in $datasetOverride['dataSources'].Values) {
                    if ($dataSourceValue -is [System.Collections.IDictionary]) { $fieldCount += $dataSourceValue.Count }
                }
            }
            $items.Add("Dataset override: $datasetKey")
            $actions.Add([pscustomobject]@{ Kind = 'Dataset'; Index = $index })
            $rows.Add([pscustomobject]@{
                    Cells   = @($datasetKey, $(if ([string]::IsNullOrWhiteSpace($targetName)) { '(same)' } else { $targetName }), [string]$fieldCount)
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($rows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'Dataset overrides'
                    StartIndex = $startIndex
                    ItemCount  = $rows.Count
                    Columns    = @('Source dataset', 'Target dataset', 'Table overrides')
                    Rows       = $rows.ToArray()
                })
        }
        $moreIndex = $items.Count
        $items.Add('Add dataset override'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreIndex
                ItemCount  = 2
                IsAction   = $true
            })
        $selection = Select-FromMenu `
            -Title "CMR app '$AppKey' reference '$ReferenceName' dataset overrides" `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PreserveExistingContent `
            -SkipPromptGuidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { break }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -ne 'Dataset' -or $rowAction.Action -ne 'Remove') {
                throw 'A CMR dataset override table action did not target a dataset override.'
            }
            $datasetName = [string]$datasetKeys[$action.Index]
            if (Read-YesNo -Prompt "Remove dataset override '$datasetName'?" -DefaultNo) {
                $dataSets.Remove($datasetKeys[$action.Index])
                $dirty = $true
            }
            continue
        }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'Add' {
                $newDataset = Read-TextWithDefault -Prompt 'Source dataset name (for example current or a SharePoint site URL)' -DefaultValue '' -PromptGuidanceLines @('Must match a dataSets key in the exported source ms.config.json.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $newDataset = $newDataset.Trim()
                if ([string]::IsNullOrWhiteSpace($newDataset) -or $dataSets.Contains($newDataset)) {
                    Write-Host "Dataset '$newDataset' is empty or already configured." -ForegroundColor Red
                    continue
                }
                $dataSets[$newDataset] = [ordered]@{}
                $dirty = $true
            }
            'Dataset' {
                $datasetKey = [string]$datasetKeys[$action.Index]
                $datasetOverride = $dataSets[$datasetKeys[$action.Index]]
                if ($datasetOverride -isnot [System.Collections.IDictionary]) {
                    $datasetOverride = [ordered]@{}
                    $dataSets[$datasetKeys[$action.Index]] = $datasetOverride
                }
                $datasetEditorDone = $false
                while (-not $datasetEditorDone) {
                    $datasetItems = [System.Collections.Generic.List[string]]::new()
                    $datasetActions = [System.Collections.Generic.List[object]]::new()
                    $datasetSections = [System.Collections.Generic.List[object]]::new()
                    $targetDatasetName = [string](Get-OptionalObjectPropertyValue -InputObject $datasetOverride -PropertyName 'datasetName')
                    $dataSourceCount = 0
                    if ($datasetOverride.Contains('dataSources') -and $datasetOverride['dataSources'] -is [System.Collections.IDictionary]) {
                        foreach ($dataSourceValue in $datasetOverride['dataSources'].Values) {
                            if ($dataSourceValue -is [System.Collections.IDictionary]) { $dataSourceCount += $dataSourceValue.Count }
                        }
                    }
                    $datasetItems.Add("Source dataset: $datasetKey"); $datasetActions.Add([pscustomobject]@{ Kind = 'SourceDataset' })
                    $datasetItems.Add("Target dataset name: $targetDatasetName"); $datasetActions.Add([pscustomobject]@{ Kind = 'TargetDataset' })
                    $datasetItems.Add("Data source overrides: $dataSourceCount field(s)"); $datasetActions.Add([pscustomobject]@{ Kind = 'DataSources' })
                    $datasetSections.Add([pscustomobject]@{
                            Title      = 'Dataset override settings'
                            StartIndex = 0
                            ItemCount  = 3
                            Layout     = 'Form'
                            Columns    = @('Field', 'Value')
                            Rows       = @(
                                [pscustomobject]@{ Cells = @('Source dataset', $datasetKey) }
                                [pscustomobject]@{ Cells = @('Target dataset name', $(if ([string]::IsNullOrWhiteSpace($targetDatasetName)) { '(same)' } else { $targetDatasetName })) }
                                [pscustomobject]@{ Cells = @('Data source overrides', "$dataSourceCount field(s)") }
                            )
                        })
                    $datasetMoreIndex = $datasetItems.Count
                    $datasetItems.Add('Done'); $datasetActions.Add([pscustomobject]@{ Kind = 'Done' })
                    $datasetSections.Add([pscustomobject]@{
                            Title      = 'Actions'
                            StartIndex = $datasetMoreIndex
                            ItemCount  = 1
                            IsAction   = $true
                        })
                    $datasetSelection = Select-FromMenu `
                        -Title "CMR app '$AppKey' reference '$ReferenceName' dataset '$datasetKey'" `
                        -Items $datasetItems.ToArray() `
                        -MenuSections $datasetSections.ToArray() `
                        -PreserveExistingContent `
                        -SkipPromptGuidance `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $datasetSelection) { break }
                    $datasetAction = $datasetActions[$datasetSelection]
                    switch ($datasetAction.Kind) {
                        'SourceDataset' {
                            $newDatasetKey = Read-TextWithDefault -Prompt 'Source dataset name' -DefaultValue $datasetKey -PromptGuidanceLines @('Must match a dataSets key in the exported source ms.config.json.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            $newDatasetKey = $newDatasetKey.Trim()
                            if ([string]::IsNullOrWhiteSpace($newDatasetKey) -or ($newDatasetKey -ine $datasetKey -and $dataSets.Contains($newDatasetKey))) {
                                Write-Host "Dataset '$newDatasetKey' is empty or already configured." -ForegroundColor Red
                                continue
                            }
                            if ($newDatasetKey -cne $datasetKey) {
                                $value = $dataSets[$datasetKey]
                                $dataSets.Remove($datasetKey)
                                $dataSets[$newDatasetKey] = $value
                                $datasetKey = $newDatasetKey
                                $dirty = $true
                            }
                        }
                        'TargetDataset' {
                            $newTargetName = Read-TextWithDefault -Prompt 'Target dataset name (leave empty to keep the source dataset name)' -DefaultValue $targetDatasetName -AllowEmpty -PromptGuidanceLines @('Supports $(ENV_VAR) placeholders resolved per target environment at DEPLOY.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            if ([string]::IsNullOrWhiteSpace($newTargetName)) {
                                $datasetOverride.Remove('datasetName')
                            }
                            else {
                                $datasetOverride['datasetName'] = $newTargetName.Trim()
                            }
                            $dirty = $true
                        }
                        'DataSources' {
                            Invoke-SetupCmrDataSourcesOverridesEditor -DatasetOverride $datasetOverride -AppKey $AppKey -ReferenceName $ReferenceName -DatasetName $datasetKey -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                        }
                        'Done' {
                            if ($datasetOverride.Count -eq 0) {
                                $dataSets.Remove($datasetKey)
                                $dirty = $true
                            }
                            $datasetEditorDone = $true
                        }
                    }
                }
            }
            'Done' {
                if (-not $dirty) { return }
                if ($dataSets.Count -eq 0) {
                    $ReferenceOverride.Remove('dataSets')
                }
                else {
                    $ReferenceOverride['dataSets'] = $dataSets
                }
                return
            }
        }
    }
}

function Invoke-SetupCmrConnectionReferenceOverridesEditor {
    <#
    .SYNOPSIS
        Edits per-environment connection reference metadata overrides for one app.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$App,
        [Parameter(Mandatory)][string]$AppKey,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $hadProperty = $App.Contains('connectionReferenceOverrides') -and $null -ne $App['connectionReferenceOverrides']
    $overrides = if ($hadProperty) { $App['connectionReferenceOverrides'] } else { [ordered]@{} }
    $dirty = $false
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $startIndex = $items.Count
        $rows = [System.Collections.Generic.List[object]]::new()
        $referenceKeys = @($overrides.Keys)
        for ($index = 0; $index -lt $referenceKeys.Count; $index++) {
            $referenceName = [string]$referenceKeys[$index]
            $override = $overrides[$referenceKeys[$index]]
            $fieldLabels = [System.Collections.Generic.List[string]]::new()
            if ($override -is [System.Collections.IDictionary]) {
                if ($override.Contains('authenticationType')) { $fieldLabels.Add('authentication') }
                if ($override.Contains('allowedActions')) { $fieldLabels.Add('allowed actions') }
                if ($override.Contains('dataSets') -and $override['dataSets'] -is [System.Collections.IDictionary]) { $fieldLabels.Add("$($override['dataSets'].Count) dataset(s)") }
            }
            $items.Add("Connection reference override: $referenceName")
            $actions.Add([pscustomobject]@{ Kind = 'Reference'; Index = $index })
            $rows.Add([pscustomobject]@{
                    Cells   = @($referenceName, $(if ($fieldLabels.Count -eq 0) { 'none' } else { $fieldLabels -join ', ' }))
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($rows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'Connection reference overrides'
                    StartIndex = $startIndex
                    ItemCount  = $rows.Count
                    Columns    = @('Connection reference', 'Overrides')
                    Rows       = $rows.ToArray()
                })
        }
        $moreIndex = $items.Count
        $items.Add('Add connection reference override'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreIndex
                ItemCount  = 2
                IsAction   = $true
            })
        $selection = Select-FromMenu `
            -Title "CMR app '$AppKey' connection reference overrides" `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PreserveExistingContent `
            -SkipPromptGuidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { break }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -ne 'Reference' -or $rowAction.Action -ne 'Remove') {
                throw 'A CMR connection reference override table action did not target a connection reference override.'
            }
            $referenceName = [string]$referenceKeys[$action.Index]
            if (Read-YesNo -Prompt "Remove connection reference override '$referenceName'?" -DefaultNo) {
                $overrides.Remove($referenceKeys[$action.Index])
                $dirty = $true
            }
            continue
        }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'Add' {
                $newReference = Read-TextWithDefault -Prompt 'Connection reference name (must match a connectionReferences key in the exported source ms.config.json)' -DefaultValue '' -PromptGuidanceLines @('Connector id, displayName, dataSources and sharedConnectionId cannot be overridden. Use CMR_CONNECTION_REF_<app-key> for target sharedConnectionId values.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $newReference = $newReference.Trim()
                if ([string]::IsNullOrWhiteSpace($newReference) -or $overrides.Contains($newReference)) {
                    Write-Host "Connection reference '$newReference' is empty or already configured." -ForegroundColor Red
                    continue
                }
                $overrides[$newReference] = [ordered]@{}
                $dirty = $true
            }
            'Reference' {
                $referenceName = [string]$referenceKeys[$action.Index]
                $override = $overrides[$referenceKeys[$action.Index]]
                if ($override -isnot [System.Collections.IDictionary]) {
                    $override = [ordered]@{}
                    $overrides[$referenceKeys[$action.Index]] = $override
                }
                $overrideEditorDone = $false
                while (-not $overrideEditorDone) {
                    $overrideItems = [System.Collections.Generic.List[string]]::new()
                    $overrideActions = [System.Collections.Generic.List[object]]::new()
                    $overrideSections = [System.Collections.Generic.List[object]]::new()
                    $authType = [string](Get-OptionalObjectPropertyValue -InputObject $override -PropertyName 'authenticationType')
                    $allowedActions = @(Get-OptionalObjectPropertyValue -InputObject $override -PropertyName 'allowedActions')
                    $allowedActionsText = if ($allowedActions.Count -eq 0) { '' } else { $allowedActions -join ', ' }
                    $dataSets = Get-OptionalObjectPropertyValue -InputObject $override -PropertyName 'dataSets'
                    $dataSetCount = if ($dataSets -is [System.Collections.IDictionary]) { $dataSets.Count } else { 0 }
                    $overrideItems.Add("Connection reference: $referenceName"); $overrideActions.Add([pscustomobject]@{ Kind = 'ReferenceName' })
                    $overrideItems.Add("Authentication type override: $authType"); $overrideActions.Add([pscustomobject]@{ Kind = 'AuthenticationType' })
                    $overrideItems.Add("Connector allowed actions: $allowedActionsText"); $overrideActions.Add([pscustomobject]@{ Kind = 'AllowedActions' })
                    $overrideItems.Add("Data set overrides: $dataSetCount dataset(s)"); $overrideActions.Add([pscustomobject]@{ Kind = 'DataSets' })
                    $overrideSections.Add([pscustomobject]@{
                            Title      = 'Connection reference override settings'
                            StartIndex = 0
                            ItemCount  = 4
                            Layout     = 'Form'
                            Columns    = @('Field', 'Value')
                            Rows       = @(
                                [pscustomobject]@{ Cells = @('Connection reference', $referenceName) }
                                [pscustomobject]@{ Cells = @('Authentication type override', $(if ([string]::IsNullOrWhiteSpace($authType)) { '(source default)' } else { $authType })) }
                                [pscustomobject]@{ Cells = @('Connector allowed actions', $(if ([string]::IsNullOrWhiteSpace($allowedActionsText)) { '(source default)' } else { $allowedActionsText })) }
                                [pscustomobject]@{ Cells = @('Data set overrides', "$dataSetCount dataset(s)") }
                            )
                        })
                    $overrideMoreIndex = $overrideItems.Count
                    $overrideItems.Add('Done'); $overrideActions.Add([pscustomobject]@{ Kind = 'Done' })
                    $overrideSections.Add([pscustomobject]@{
                            Title      = 'Actions'
                            StartIndex = $overrideMoreIndex
                            ItemCount  = 1
                            IsAction   = $true
                        })
                    $overrideSelection = Select-FromMenu `
                        -Title "CMR app '$AppKey' connection reference override '$referenceName'" `
                        -Items $overrideItems.ToArray() `
                        -MenuSections $overrideSections.ToArray() `
                        -PreserveExistingContent `
                        -SkipPromptGuidance `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $overrideSelection) { break }
                    $overrideAction = $overrideActions[$overrideSelection]
                    switch ($overrideAction.Kind) {
                        'ReferenceName' {
                            $newReference = Read-TextWithDefault -Prompt 'Connection reference name' -DefaultValue $referenceName -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            $newReference = $newReference.Trim()
                            if ([string]::IsNullOrWhiteSpace($newReference) -or ($newReference -ine $referenceName -and $overrides.Contains($newReference))) {
                                Write-Host "Connection reference '$newReference' is empty or already configured." -ForegroundColor Red
                                continue
                            }
                            if ($newReference -cne $referenceName) {
                                $value = $overrides[$referenceName]
                                $overrides.Remove($referenceName)
                                $overrides[$newReference] = $value
                                $referenceName = $newReference
                                $dirty = $true
                            }
                        }
                        'AuthenticationType' {
                            $newAuthType = Read-TextWithDefault -Prompt 'Authentication type override (leave empty to use the source value)' -DefaultValue $authType -AllowEmpty -PromptGuidanceLines @('May use $(ENV_VAR) placeholders. Connector identity fields cannot be overridden.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            if ([string]::IsNullOrWhiteSpace($newAuthType)) { $override.Remove('authenticationType') } else { $override['authenticationType'] = $newAuthType.Trim() }
                            $dirty = $true
                        }
                        'AllowedActions' {
                            $newActionsText = Read-TextWithDefault -Prompt 'Connector allowed actions (comma-separated; leave empty to use the source value)' -DefaultValue $allowedActionsText -AllowEmpty -PromptGuidanceLines @('Used for connectors with actions instead of tables. Values may use $(ENV_VAR) placeholders.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            $newActions = @($newActionsText -split ',' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                            if ($newActions.Count -eq 0) { $override.Remove('allowedActions') } else { $override['allowedActions'] = @($newActions) }
                            $dirty = $true
                        }
                        'DataSets' {
                            Invoke-SetupCmrDataSetOverridesEditor -ReferenceOverride $override -AppKey $AppKey -ReferenceName $referenceName -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                        }
                        'Done' {
                            if ($override.Count -eq 0) {
                                $overrides.Remove($referenceName)
                                $dirty = $true
                            }
                            $overrideEditorDone = $true
                        }
                    }
                }
            }
            'Done' {
                if (-not $dirty) { return }
                if ($overrides.Count -eq 0) {
                    $App.Remove('connectionReferenceOverrides')
                }
                else {
                    $App['connectionReferenceOverrides'] = $overrides
                }
                return
            }
        }
    }
}

function Invoke-SetupCmrConfigurationFilesEditor {
    <#
    .SYNOPSIS
        Edits CMR configurationFiles declarations for one app.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$App,
        [Parameter(Mandatory)][string]$AppKey,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $hadProperty = $App.Contains('configurationFiles') -and $null -ne $App['configurationFiles']
    $existingFiles = if ($hadProperty) { $App['configurationFiles'] } else { @() }
    $entries = [System.Collections.Generic.List[object]]::new()
    if ($existingFiles -is [string]) {
        $existingFiles = @($existingFiles)
    }
    if ($existingFiles -is [System.Collections.IEnumerable] -and $existingFiles -isnot [System.Collections.IDictionary]) {
        foreach ($entry in @($existingFiles)) {
            if ($entry -is [string]) {
                $entries.Add([ordered]@{ path = $entry; buildPath = $entry })
            }
            elseif ($entry -is [System.Collections.IDictionary]) {
                $path = [string]$entry['path']
                $buildPathRaw = $entry['buildPath']
                $buildPathValue = if ($null -eq $buildPathRaw -or [string]::IsNullOrWhiteSpace([string]$buildPathRaw)) { $path } else { [string]$buildPathRaw }
                $entries.Add([ordered]@{ path = $path; buildPath = $buildPathValue })
            }
        }
    }
    $dirty = $false
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $startIndex = $items.Count
        $rows = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $entries.Count; $index++) {
            $entry = $entries[$index]
            $items.Add("Configuration file: $([string]$entry['path'])")
            $actions.Add([pscustomobject]@{ Kind = 'Entry'; Index = $index })
            $rows.Add([pscustomobject]@{
                    Cells   = @([string]($index + 1), [string]$entry['path'], [string]$entry['buildPath'])
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($rows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'Configuration files'
                    StartIndex = $startIndex
                    ItemCount  = $rows.Count
                    Columns    = @('#', 'Source path', 'Build output path')
                    Rows       = $rows.ToArray()
                })
        }
        $moreIndex = $items.Count
        $items.Add('Add configuration file'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreIndex
                ItemCount  = 2
                IsAction   = $true
            })
        $selection = Select-FromMenu `
            -Title "CMR app '$AppKey' configuration files" `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PreserveExistingContent `
            -SkipPromptGuidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { break }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -ne 'Entry' -or $rowAction.Action -ne 'Remove') {
                throw 'A CMR configuration files table action did not target a configuration file.'
            }
            $filePath = [string]$entries[$action.Index]['path']
            if (Read-YesNo -Prompt "Remove configuration file '$filePath'?" -DefaultNo) {
                $entries.RemoveAt([int]$action.Index)
                $dirty = $true
            }
            continue
        }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'Add' {
                $path = Read-TextWithDefault -Prompt 'Configuration file source path relative to the CMR app project (for example public/appsettings.json)' -DefaultValue '' -PromptGuidanceLines @('The file is read from the CMR app source. Placeholders resolve at DEPLOY using target environment values.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $path = $path.Trim().Replace('\', '/')
                $pathError = Test-SetupCmrRelativePath -Path $path -Context 'Configuration file source path'
                if (-not [string]::IsNullOrWhiteSpace($pathError)) { Write-Host $pathError -ForegroundColor Red; continue }
                if (@($entries | Where-Object { [string]$_['path'] -ieq $path }).Count -gt 0) { Write-Host "Configuration file '$path' is already configured." -ForegroundColor Red; continue }
                $buildPath = Read-TextWithDefault -Prompt 'Build output path relative to the build output folder (leave empty to use the source path)' -DefaultValue $path -AllowEmpty -PromptGuidanceLines @('Used by artifact deployment. Placeholders resolve at DEPLOY using target environment values.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $buildPath = if ([string]::IsNullOrWhiteSpace($buildPath)) { $path } else { $buildPath.Trim().Replace('\', '/') }
                $buildPathError = Test-SetupCmrRelativePath -Path $buildPath -Context 'Configuration file build output path'
                if (-not [string]::IsNullOrWhiteSpace($buildPathError)) { Write-Host $buildPathError -ForegroundColor Red; continue }
                if (@($entries | Where-Object { [string]$_['buildPath'] -ieq $buildPath }).Count -gt 0) { Write-Host "Build output path '$buildPath' is already configured." -ForegroundColor Red; continue }
                $entries.Add([ordered]@{ path = $path; buildPath = $buildPath })
                $dirty = $true
            }
            'Entry' {
                $entryIndex = [int]$action.Index
                $entry = $entries[$entryIndex]
                $entryEditorDone = $false
                while (-not $entryEditorDone) {
                    $entryItems = [System.Collections.Generic.List[string]]::new()
                    $entryActions = [System.Collections.Generic.List[object]]::new()
                    $entrySections = [System.Collections.Generic.List[object]]::new()
                    $sourcePath = [string]$entry['path']
                    $buildOutputPath = [string]$entry['buildPath']
                    $entryItems.Add("Source path: $sourcePath"); $entryActions.Add([pscustomobject]@{ Kind = 'SourcePath' })
                    $entryItems.Add("Build output path: $buildOutputPath"); $entryActions.Add([pscustomobject]@{ Kind = 'BuildPath' })
                    $entrySections.Add([pscustomobject]@{
                            Title      = 'Configuration file settings'
                            StartIndex = 0
                            ItemCount  = 2
                            Layout     = 'Form'
                            Columns    = @('Field', 'Value')
                            Rows       = @(
                                [pscustomobject]@{ Cells = @('Source path', $sourcePath) }
                                [pscustomobject]@{ Cells = @('Build output path', $buildOutputPath) }
                            )
                        })
                    $entryMoreIndex = $entryItems.Count
                    $entryItems.Add('Done'); $entryActions.Add([pscustomobject]@{ Kind = 'Done' })
                    $entrySections.Add([pscustomobject]@{
                            Title      = 'Actions'
                            StartIndex = $entryMoreIndex
                            ItemCount  = 1
                            IsAction   = $true
                        })
                    $entrySelection = Select-FromMenu `
                        -Title "CMR app '$AppKey' configuration file '$sourcePath'" `
                        -Items $entryItems.ToArray() `
                        -MenuSections $entrySections.ToArray() `
                        -PreserveExistingContent `
                        -SkipPromptGuidance `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $entrySelection) { break }
                    $entryAction = $entryActions[$entrySelection]
                    switch ($entryAction.Kind) {
                        'SourcePath' {
                            $newPath = Read-TextWithDefault -Prompt 'Configuration file source path relative to the CMR app project' -DefaultValue $sourcePath -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            $newPath = $newPath.Trim().Replace('\', '/')
                            $pathError = Test-SetupCmrRelativePath -Path $newPath -Context 'Configuration file source path'
                            if (-not [string]::IsNullOrWhiteSpace($pathError)) { Write-Host $pathError -ForegroundColor Red; continue }
                            $duplicatePath = $false
                            for ($candidateIndex = 0; $candidateIndex -lt $entries.Count; $candidateIndex++) {
                                if ($candidateIndex -ne $entryIndex -and [string]$entries[$candidateIndex]['path'] -ieq $newPath) { $duplicatePath = $true; break }
                            }
                            if ($duplicatePath) { Write-Host "Configuration file '$newPath' is already configured." -ForegroundColor Red; continue }
                            $entry['path'] = $newPath
                            $dirty = $true
                        }
                        'BuildPath' {
                            $newBuildPath = Read-TextWithDefault -Prompt 'Build output path relative to the build output folder' -DefaultValue $buildOutputPath -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            $newBuildPath = $newBuildPath.Trim().Replace('\', '/')
                            $pathError = Test-SetupCmrRelativePath -Path $newBuildPath -Context 'Configuration file build output path'
                            if (-not [string]::IsNullOrWhiteSpace($pathError)) { Write-Host $pathError -ForegroundColor Red; continue }
                            $duplicateBuildPath = $false
                            for ($candidateIndex = 0; $candidateIndex -lt $entries.Count; $candidateIndex++) {
                                if ($candidateIndex -ne $entryIndex -and [string]$entries[$candidateIndex]['buildPath'] -ieq $newBuildPath) { $duplicateBuildPath = $true; break }
                            }
                            if ($duplicateBuildPath) { Write-Host "Build output path '$newBuildPath' is already configured." -ForegroundColor Red; continue }
                            $entry['buildPath'] = $newBuildPath
                            $dirty = $true
                        }
                        'Done' { $entryEditorDone = $true }
                    }
                }
            }
            'Done' {
                if (-not $dirty) { return }
                if ($entries.Count -eq 0) {
                    $App.Remove('configurationFiles')
                }
                else {
                    $App['configurationFiles'] = @($entries.ToArray())
                }
                return
            }
        }
    }
}

function Invoke-SetupCmrEditor {
    <#
    .SYNOPSIS
        Edits Dataverse requirement, CMR runtime versions, CMR app entries and role assignment rules.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][object]$InitialEditTarget,
        [Parameter()][AllowNull()][pscustomobject]$Defaults,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $current = [pscustomobject]@{
        RequiresDataverse = [bool](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'RequiresDataverse')
        CmrCliVersion     = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'CmrCliVersion'
        CmrNodeVersion    = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'CmrNodeVersion'
        Apps              = @(foreach ($app in @(Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Apps')) { Copy-SetupDataValue -Value $app })
    }
    $originalJson = ConvertTo-Json -InputObject $current -Depth 50 -Compress
    $pendingTarget = $InitialEditTarget

    while ($true) {
        if ($null -ne $pendingTarget) {
            $targetKind = [string](Get-OptionalObjectPropertyValue -InputObject $pendingTarget -PropertyName 'Kind')
            $pendingTarget = $null
            if ($targetKind -eq 'AddApp') {
                $newKey = Read-TextWithDefault `
                    -Prompt 'CMR app key (stable folder and connection-map key: letters, digits, ., _ or -)' `
                    -PromptGuidanceLines @('The key names the source folder cmr-apps/<key> and the CMR_CONNECTION_REF_<key> variable.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                $newKey = $newKey.Trim()
                if ($newKey -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
                    Write-Host "App key '$newKey' must use letters, digits, '.', '_' or '-' and start with a letter or digit." -ForegroundColor Red
                    continue
                }
                if (@($current.Apps | Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'key') -ieq $newKey }).Count -gt 0) {
                    Write-Host "CMR app key '$newKey' is already configured." -ForegroundColor Red
                    continue
                }
                $sourcePatternDefault = '^' + [regex]::Escape($newKey) + '$'
                $sourcePattern = Read-TextWithDefault `
                    -Prompt 'Source app display name pattern (regular expression matched in the DEV environment)' `
                    -DefaultValue $sourcePatternDefault `
                    -PromptGuidanceLines @('Matching is case-insensitive and must identify exactly one source app in each DEV environment.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                try {
                    $null = [regex]::new($sourcePattern.Trim(), [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
                }
                catch {
                    Write-Host "Source app display name pattern '$sourcePattern' is not a valid regular expression." -ForegroundColor Red
                    continue
                }
                $modeSelection = Select-FromMenu `
                    -Title 'CMR deployment mode' `
                    -Items @('artifact', 'source') `
                    -PromptGuidanceLines @('artifact uploads built output to an externally provided build app; source pushes source into a platform-managed Git app.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $modeSelection) { continue }
                $displayName = Read-TextWithDefault `
                    -Prompt 'Display name template (supports $(ENV_VAR) placeholders; leave empty for the source app name)' `
                    -DefaultValue '' `
                    -AllowEmpty `
                    -PromptGuidanceLines @('Placeholders resolve per target environment at DEPLOY, for example $(ALM_ENVIRONMENT_NAME).') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                $newApp = [ordered]@{
                    key               = $newKey
                    sourceNamePattern = $sourcePattern.Trim()
                    deploymentMode    = @('artifact', 'source')[$modeSelection]
                    roleAssignments   = @()
                }
                if (-not [string]::IsNullOrWhiteSpace($displayName)) {
                    $newApp['displayName'] = $displayName.Trim()
                }
                $current.Apps = @($current.Apps) + @($newApp)
            }
        }

        $issues = @(Test-SetupCmrConfiguration -Configuration $current)
        Write-Section -Message 'Copilot Managed Runtime apps' -GuidanceLines @(
            'Configure the repository Dataverse requirement, CMR runtime versions, apps, target role assignment rules, metadata overrides and configuration files.',
            'Display names, connection reference overrides, app settings and configuration files support $(ENV_VAR) placeholders resolved per target environment.',
            'Source patterns are regular expressions matched against app display names in each DEV environment.'
        ) -GuidanceDocRelativePath $HelpDocRelativePath -GuidanceRef $HelpRef
        foreach ($issue in $issues) {
            Write-Host $issue.Message -ForegroundColor Red
        }

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $cliDefault = if ($null -ne $Defaults -and $Defaults.PSObject.Properties['CmrCliVersion']) { [string]$Defaults.CmrCliVersion } else { '' }
        $nodeDefault = if ($null -ne $Defaults -and $Defaults.PSObject.Properties['CmrNodeVersion']) { [string]$Defaults.CmrNodeVersion } else { '' }
        $requiresDisplay = if ($current.RequiresDataverse) { 'Yes' } else { 'No' }
        $cliDisplay = Get-SetupCmrVersionDisplay -Value $current.CmrCliVersion -Default $cliDefault
        $nodeDisplay = Get-SetupCmrVersionDisplay -Value $current.CmrNodeVersion -Default $nodeDefault

        $items.Add("Requires Dataverse: $requiresDisplay"); $actions.Add([pscustomobject]@{ Kind = 'RequiresDataverse' })
        $items.Add("CMR CLI version: $cliDisplay"); $actions.Add([pscustomobject]@{ Kind = 'CmrCliVersion' })
        $items.Add("CMR Node.js version: $nodeDisplay"); $actions.Add([pscustomobject]@{ Kind = 'CmrNodeVersion' })
        $sections.Add([pscustomobject]@{
                Title      = 'Feature settings'
                StartIndex = 0
                ItemCount  = 3
                Layout     = 'Form'
                Columns    = @('Setting', 'Value')
                Rows       = @(
                    [pscustomobject]@{ Cells = @('Requires Dataverse', $requiresDisplay) }
                    [pscustomobject]@{ Cells = @('CMR CLI version', $cliDisplay) }
                    [pscustomobject]@{ Cells = @('CMR Node.js version', $nodeDisplay) }
                )
            })

        $appStartIndex = $items.Count
        $appRows = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt @($current.Apps).Count; $index++) {
            $app = $current.Apps[$index]
            $appKey = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'key')
            $mode = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'deploymentMode')
            if ([string]::IsNullOrWhiteSpace($mode)) { $mode = 'artifact' }
            $displayName = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'displayName')
            $ruleCount = @(Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'roleAssignments').Count
            $items.Add("CMR app: $appKey ($mode)")
            $actions.Add([pscustomobject]@{ Kind = 'App'; Index = $index })
            $appRows.Add([pscustomobject]@{
                    Cells   = @([string]($index + 1), $appKey, $mode, $displayName, [string]$ruleCount)
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($appRows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'Configured CMR apps'
                    StartIndex = $appStartIndex
                    ItemCount  = $appRows.Count
                    Columns    = @('#', 'Key', 'Mode', 'Display name', 'Role rules')
                    Rows       = $appRows.ToArray()
                })
        }

        $moreStartIndex = $items.Count
        $items.Add('Add CMR app'); $actions.Add([pscustomobject]@{ Kind = 'AddApp' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreStartIndex
                ItemCount  = 2
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title 'Copilot Managed Runtime apps' `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PreserveExistingContent `
            -SkipPromptGuidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { break }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -ne 'App' -or $rowAction.Action -ne 'Remove') {
                throw 'A CMR app table action did not target a configured app.'
            }
            $appLabel = [string](Get-OptionalObjectPropertyValue -InputObject $current.Apps[$action.Index] -PropertyName 'key')
            if (Read-YesNo -Prompt "Remove CMR app '$appLabel'?" -DefaultNo) {
                $current.Apps = @(
                    for ($candidateIndex = 0; $candidateIndex -lt @($current.Apps).Count; $candidateIndex++) {
                        if ($candidateIndex -ne [int]$action.Index) { $current.Apps[$candidateIndex] }
                    }
                )
            }
            continue
        }

        $action = $actions[$selection]
        switch ($action.Kind) {
            'RequiresDataverse' {
                $guidance = @('No keeps Dataverse-dependent features off and allows Dataverse-independent features such as CMR apps. Yes requires Dataverse in every configured environment.')
                if ($current.RequiresDataverse) {
                    $current.RequiresDataverse = Read-YesNo -Prompt 'Must every configured Power Platform environment include Dataverse?' -PromptGuidanceLines $guidance -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                }
                else {
                    $current.RequiresDataverse = Read-YesNo -Prompt 'Must every configured Power Platform environment include Dataverse?' -PromptGuidanceLines $guidance -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef -DefaultNo
                }
            }
            'CmrCliVersion' {
                $promptDefault = if ($null -ne $current.CmrCliVersion) { [string]$current.CmrCliVersion } else { $cliDefault }
                $value = Read-TextWithDefault `
                    -Prompt "CMR CLI version (exact version, '', 'latest', 'prerelease', or --reset-- for shared default)" `
                    -DefaultValue $promptDefault `
                    -AllowEmpty `
                    -PromptGuidanceLines @('CMR CLI 1.2.0 requires Node.js 24.11 or newer. Enter --reset-- to inherit the shared default.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $value) { continue }
                $current.CmrCliVersion = if ($value -eq '--reset--') { $null } else { [string]$value }
            }
            'CmrNodeVersion' {
                $promptDefault = if ($null -ne $current.CmrNodeVersion) { [string]$current.CmrNodeVersion } else { $nodeDefault }
                $value = Read-TextWithDefault `
                    -Prompt 'CMR Node.js version (major version or exact version, or --reset-- for shared default)' `
                    -DefaultValue $promptDefault `
                    -PromptGuidanceLines @('CMR uses its own Node.js runtime, independent of nodeVersion for existing Code Apps. Enter --reset-- to inherit the shared default.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $value) { continue }
                $current.CmrNodeVersion = if ($value -eq '--reset--') { $null } else { [string]$value }
            }
            'AddApp' {
                $pendingTarget = [pscustomobject]@{ Kind = 'AddApp' }
            }
            'App' {
                $appIndex = [int]$action.Index
                $app = $current.Apps[$appIndex]
                if ($app -isnot [System.Collections.IDictionary]) {
                    $app = [ordered]@{ key = [string]$app }
                    $current.Apps[$appIndex] = $app
                }
                if (-not $app.Contains('roleAssignments') -or $null -eq $app['roleAssignments']) {
                    $app['roleAssignments'] = @()
                }
                $appEditorDone = $false
                while (-not $appEditorDone) {
                    $appIssues = @(Test-SetupCmrConfiguration -Configuration $current)
                    $appKey = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'key')
                    $mode = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'deploymentMode')
                    if ([string]::IsNullOrWhiteSpace($mode)) { $mode = 'artifact' }
                    $displayName = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'displayName')
                    $sourcePattern = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'sourceNamePattern')
                    if ([string]::IsNullOrWhiteSpace($sourcePattern)) { $sourcePattern = '^' + [regex]::Escape($appKey) + '$' }
                    $scopeTag = if ($mode -eq 'source') { '[source]' } else { '[artifact]' }
                    Write-Section -Message "Edit CMR app: $appKey $scopeTag"
                    foreach ($issue in $appIssues) { Write-Host $issue.Message -ForegroundColor Red }

                    $connectionOverrideCount = 0
                    $connectionOverridesValue = Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'connectionReferenceOverrides'
                    if ($connectionOverridesValue -is [System.Collections.IDictionary]) { $connectionOverrideCount = $connectionOverridesValue.Count }
                    $appSettingsOverrideCount = 0
                    $appSettingsValue = Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'appSettings'
                    if ($appSettingsValue -is [System.Collections.IDictionary]) { $appSettingsOverrideCount = $appSettingsValue.Count }
                    $configurationFilesValue = @((Get-SetupCmrConfigurationFileEntryList -InputObject $app).Items)
                    $configurationFileCount = $configurationFilesValue.Count
                    $connectionOverrideSummary = if ($connectionOverrideCount -eq 0) { 'none' } else { "$connectionOverrideCount connection reference(s)" }
                    $appSettingsSummary = if ($appSettingsOverrideCount -eq 0) { 'none' } else { "$appSettingsOverrideCount app setting(s)" }
                    $configurationFilesSummary = if ($configurationFileCount -eq 0) { 'none' } else { "$configurationFileCount file(s)" }

                    $appItems = [System.Collections.Generic.List[string]]::new()
                    $appActions = [System.Collections.Generic.List[object]]::new()
                    $appSections = [System.Collections.Generic.List[object]]::new()
                    $appItems.Add("Key: $appKey"); $appActions.Add([pscustomobject]@{ Kind = 'Key' })
                    $appItems.Add("Source name pattern: $sourcePattern"); $appActions.Add([pscustomobject]@{ Kind = 'SourceNamePattern' })
                    $appItems.Add("Deployment mode: $mode"); $appActions.Add([pscustomobject]@{ Kind = 'Mode' })
                    $appItems.Add("Display name: $displayName"); $appActions.Add([pscustomobject]@{ Kind = 'DisplayName' })
                    $appItems.Add("Connection reference overrides: $connectionOverrideSummary"); $appActions.Add([pscustomobject]@{ Kind = 'ConnectionReferenceOverrides' })
                    $appItems.Add("App settings overrides: $appSettingsSummary"); $appActions.Add([pscustomobject]@{ Kind = 'AppSettingsOverrides' })
                    $appItems.Add("Configuration files: $configurationFilesSummary"); $appActions.Add([pscustomobject]@{ Kind = 'ConfigurationFiles' })
                    $appSections.Add([pscustomobject]@{
                            Title      = 'App settings'
                            StartIndex = 0
                            ItemCount  = 7
                            Layout     = 'Form'
                            Columns    = @('Field', 'Value')
                            Rows       = @(
                                [pscustomobject]@{ Cells = @('Key', $appKey) }
                                [pscustomobject]@{ Cells = @('Source name pattern', $sourcePattern) }
                                [pscustomobject]@{ Cells = @('Deployment mode', $mode) }
                                [pscustomobject]@{ Cells = @('Display name', $displayName) }
                                [pscustomobject]@{ Cells = @('Connection reference overrides', $connectionOverrideSummary) }
                                [pscustomobject]@{ Cells = @('App settings overrides', $appSettingsSummary) }
                                [pscustomobject]@{ Cells = @('Configuration files', $configurationFilesSummary) }
                            )
                        })
                    $ruleStartIndex = $appItems.Count
                    $ruleRows = [System.Collections.Generic.List[object]]::new()
                    $rules = @(Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'roleAssignments')
                    for ($ruleIndex = 0; $ruleIndex -lt $rules.Count; $ruleIndex++) {
                        $rule = $rules[$ruleIndex]
                        $role = [string](Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'role')
                        $principalsText = @(Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'principals' | ForEach-Object { [string]$_ }) -join ', '
                        $appItems.Add("Role rule: $role")
                        $appActions.Add([pscustomobject]@{ Kind = 'Rule'; Index = $ruleIndex })
                        $ruleRows.Add([pscustomobject]@{
                                Cells   = @([string]($ruleIndex + 1), $role, $principalsText)
                                Actions = @([pscustomobject]@{ Name = 'Remove' })
                            })
                    }
                    if ($ruleRows.Count -gt 0) {
                        $appSections.Add([pscustomobject]@{
                                Title      = 'Role assignment rules'
                                StartIndex = $ruleStartIndex
                                ItemCount  = $ruleRows.Count
                                Columns    = @('#', 'Role', 'Principals')
                                Rows       = $ruleRows.ToArray()
                            })
                    }
                    $appMoreStartIndex = $appItems.Count
                    $appItems.Add('Add role assignment rule'); $appActions.Add([pscustomobject]@{ Kind = 'AddRule' })
                    $appItems.Add('Done'); $appActions.Add([pscustomobject]@{ Kind = 'Done' })
                    $appSections.Add([pscustomobject]@{
                            Title      = 'More options'
                            StartIndex = $appMoreStartIndex
                            ItemCount  = 2
                            IsAction   = $true
                        })
                    $appSelection = Select-FromMenu `
                        -Title "CMR app '$appKey'" `
                        -Items $appItems.ToArray() `
                        -MenuSections $appSections.ToArray() `
                        -PreserveExistingContent `
                        -SkipPromptGuidance `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $appSelection) { break }

                    $ruleRowAction = Get-SetupMenuRowAction -Selection $appSelection
                    if ($null -ne $ruleRowAction) {
                        $appAction = $appActions[$ruleRowAction.Index]
                        if ($appAction.Kind -ne 'Rule' -or $ruleRowAction.Action -ne 'Remove') {
                            throw 'A CMR role assignment table action did not target a configured rule.'
                        }
                        $ruleName = [string](Get-OptionalObjectPropertyValue -InputObject $rules[$appAction.Index] -PropertyName 'role')
                        if (Read-YesNo -Prompt "Remove role assignment rule for '$ruleName'?" -DefaultNo) {
                            $app['roleAssignments'] = @(
                                for ($candidateIndex = 0; $candidateIndex -lt $rules.Count; $candidateIndex++) {
                                    if ($candidateIndex -ne [int]$appAction.Index) { $rules[$candidateIndex] }
                                }
                            )
                        }
                        continue
                    }

                    $appAction = $appActions[$appSelection]
                    switch ($appAction.Kind) {
                        'Key' {
                            $newKey = Read-TextWithDefault -Prompt 'CMR app key (stable folder and connection-map key)' -DefaultValue $appKey -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            $newKey = $newKey.Trim()
                            if ($newKey -match '^[A-Za-z0-9][A-Za-z0-9._-]*$' -and
                                @($current.Apps | Where-Object { $_ -ne $app -and [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'key') -ieq $newKey }).Count -eq 0) {
                                $app['key'] = $newKey
                            }
                            else {
                                Write-Host "App key '$newKey' is invalid or already configured." -ForegroundColor Red
                            }
                        }
                        'SourceNamePattern' {
                            $newPattern = Read-TextWithDefault -Prompt 'Source app display name pattern (regular expression)' -DefaultValue $sourcePattern -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            try {
                                $null = [regex]::new($newPattern.Trim(), [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
                                $app['sourceNamePattern'] = $newPattern.Trim()
                            }
                            catch {
                                Write-Host "Source app display name pattern '$newPattern' is not a valid regular expression." -ForegroundColor Red
                            }
                        }
                        'Mode' {
                            $modeSelection = Select-FromMenu -Title 'CMR deployment mode' -Items @('artifact', 'source') -PromptGuidanceLines @('artifact uses an externally provided build app; source uses a platform-managed Git repository and supports Repository* role rules.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            if ($null -ne $modeSelection) {
                                $app['deploymentMode'] = @('artifact', 'source')[$modeSelection]
                            }
                        }
                        'DisplayName' {
                            $newDisplayName = Read-TextWithDefault -Prompt 'Display name template (supports $(ENV_VAR) placeholders; leave empty for the source app name)' -DefaultValue $displayName -AllowEmpty -PromptGuidanceLines @('Placeholders resolve per target environment at DEPLOY, for example $(ALM_ENVIRONMENT_NAME).') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            if ([string]::IsNullOrWhiteSpace($newDisplayName)) { $app.Remove('displayName') } else { $app['displayName'] = $newDisplayName.Trim() }
                        }
                        'ConnectionReferenceOverrides' {
                            Invoke-SetupCmrConnectionReferenceOverridesEditor -App $app -AppKey $appKey -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                        }
                        'AppSettingsOverrides' {
                            Invoke-SetupCmrAppSettingsEditor -App $app -AppKey $appKey -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                        }
                        'ConfigurationFiles' {
                            Invoke-SetupCmrConfigurationFilesEditor -App $app -AppKey $appKey -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                        }
                        'AddRule' {
                            $existingRoles = @(Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'roleAssignments' | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'role') })
                            $role = Read-TextWithDefault `
                                -Prompt 'Actual platform role name (for example MicrosoftAppReader, MicrosoftAppContributor or RepositoryContributor)' `
                                -DefaultValue '' `
                                -PromptGuidanceLines @('App roles start with MicrosoftApp. Repository roles start with Repository and require source mode.') `
                                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                                -PromptGuidanceRef $HelpRef
                            $role = $role.Trim()
                            if ($role -notmatch '^(?:MicrosoftApp|Repository)[A-Za-z0-9]+$' -or $role -in $existingRoles) {
                                Write-Host "Role '$role' is invalid or already configured for this app." -ForegroundColor Red
                                continue
                            }
                            $principalsText = Read-TextWithDefault `
                                -Prompt 'Principals (comma-separated emails, Entra object IDs or $(ENV_VAR) placeholders)' `
                                -DefaultValue '' `
                                -AllowEmpty `
                                -PromptGuidanceLines @('Leave empty to remove all assignments for this role. Placeholders resolve from provider variables or secrets at deployment.') `
                                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                                -PromptGuidanceRef $HelpRef
                            $principals = @($principalsText -split ',' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                            $app['roleAssignments'] = @(Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'roleAssignments') + @([ordered]@{
                                    role       = $role
                                    principals = @($principals)
                                })
                        }
                        'Rule' {
                            $ruleIndex = [int]$appAction.Index
                            $rule = $app['roleAssignments'][$ruleIndex]
                            $currentRole = [string](Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'role')
                            $currentPrincipals = @(Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'principals' | ForEach-Object { [string]$_ }) -join ', '
                            $newRole = Read-TextWithDefault -Prompt 'Actual platform role name' -DefaultValue $currentRole -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                            $newRole = $newRole.Trim()
                            $otherRoles = @(
                                for ($candidateIndex = 0; $candidateIndex -lt @($app['roleAssignments']).Count; $candidateIndex++) {
                                    if ($candidateIndex -ne $ruleIndex) { [string](Get-OptionalObjectPropertyValue -InputObject $app['roleAssignments'][$candidateIndex] -PropertyName 'role') }
                                }
                            )
                            if ($newRole -notmatch '^(?:MicrosoftApp|Repository)[A-Za-z0-9]+$' -or $newRole -in $otherRoles) {
                                Write-Host "Role '$newRole' is invalid or already configured for this app." -ForegroundColor Red
                                continue
                            }
                            $newPrincipalsText = Read-TextWithDefault `
                                -Prompt 'Principals (comma-separated emails, Entra object IDs or $(ENV_VAR) placeholders)' `
                                -DefaultValue $currentPrincipals `
                                -AllowEmpty `
                                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                                -PromptGuidanceRef $HelpRef
                            $principals = @($newPrincipalsText -split ',' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                            $rule['role'] = $newRole
                            $rule['principals'] = @($principals)
                        }
                        'Done' {
                            $doneErrors = @(Test-SetupCmrConfiguration -Configuration $current | Where-Object { $_.Severity -eq 'Error' })
                            if ($doneErrors.Count -gt 0) {
                                Write-Host "Fix the CMR configuration error before continuing: $($doneErrors[0].Message)" -ForegroundColor Yellow
                                continue
                            }
                            $appEditorDone = $true
                        }
                    }
                }
            }
            'Done' {
                $doneErrors = @(Test-SetupCmrConfiguration -Configuration $current | Where-Object { $_.Severity -eq 'Error' })
                if ($doneErrors.Count -gt 0) {
                    Write-Host "Fix the CMR configuration error before continuing: $($doneErrors[0].Message)" -ForegroundColor Yellow
                    continue
                }
                return [pscustomobject]@{
                    Configuration = $current
                    Changed       = ([string]$originalJson -ne [string](ConvertTo-Json -InputObject $current -Depth 50 -Compress))
                    Issues        = @(Test-SetupCmrConfiguration -Configuration $current)
                }
            }
        }
    }

    return [pscustomobject]@{
        Configuration = $current
        Changed       = ([string]$originalJson -ne [string](ConvertTo-Json -InputObject $current -Depth 50 -Compress))
        Issues        = @(Test-SetupCmrConfiguration -Configuration $current)
    }
}
