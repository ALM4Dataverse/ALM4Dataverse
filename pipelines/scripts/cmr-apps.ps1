. (Join-Path $PSScriptRoot 'cloud-configuration.ps1')
. (Join-Path $PSScriptRoot 'cmr-configuration-rules.ps1')
. (Join-Path $PSScriptRoot 'cmr-preflight.ps1')
. (Join-Path $PSScriptRoot 'rest.ps1')

$script:CmrArtifactManifestFileName = 'cmr-app.json'
$script:CmrMinimumNodeVersion = [version]'24.11.0'
$script:CmrResolvedCliVersions = @{}

function Assert-CmrCloud {
    <#
    .SYNOPSIS
        Normalizes and validates one CMR cloud name.
    .DESCRIPTION
        CMR accepts the cloud names that ms.config.json supports. An omitted value
        returns an empty string so the caller can fall back to the source app or the
        public cloud.
    #>
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Cloud,
        [Parameter()][string]$SettingName = 'cloud'
    )

    if ([string]::IsNullOrWhiteSpace($Cloud)) {
        return ''
    }
    $normalized = $Cloud.Trim().ToLowerInvariant()
    $supported = Get-AlmCloudNames
    if ($normalized -notin $supported) {
        throw "$SettingName '$Cloud' is invalid. Use one of: $($supported -join ', ')."
    }
    return $normalized
}

function Resolve-CmrCloud {
    <#
    .SYNOPSIS
        Resolves the configured cloud and validates it against the source app.
    .DESCRIPTION
        cloud overrides the source app's ms.config.json cloud, but a mismatch is
        rejected because the source app and target environment must be in the same
        cloud. When neither value is set, the public cloud is used.
    #>
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$ConfiguredCloud,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$SourceCloud
    )

    $configured = Assert-CmrCloud -Cloud $ConfiguredCloud
    $source = Assert-CmrCloud -Cloud $SourceCloud -SettingName 'ms.config.json cloud'
    if ($configured -and $source -and $configured -ne $source) {
        throw "cloud '$configured' does not match the source app's ms.config.json cloud '$source'. The source app and target environment must use the same cloud."
    }
    if ($configured) {
        return $configured
    }
    if ($source) {
        return $source
    }
    return 'public'
}

function Assert-CmrCliVersionSpecifier {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$VersionSpecifier)

    $trimmedSpecifier = $VersionSpecifier.Trim()
    if ($trimmedSpecifier -in @('', 'latest', 'prerelease') -or
        $trimmedSpecifier -match '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?$') {
        return
    }

    throw "cmrCliVersion '$VersionSpecifier' is invalid. Use '', 'latest', 'prerelease', or an exact npm version such as '1.2.0'."
}

function Resolve-CmrCliVersion {
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$VersionSpecifier,
        [Parameter(Mandatory)][string]$NodeVersion
    )

    Assert-CmrCliVersionSpecifier -VersionSpecifier $VersionSpecifier
    $trimmedSpecifier = $VersionSpecifier.Trim()
    if ($trimmedSpecifier -match '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?$') {
        return $trimmedSpecifier
    }
    if ($script:CmrResolvedCliVersions.ContainsKey($trimmedSpecifier)) {
        return [string]$script:CmrResolvedCliVersions[$trimmedSpecifier]
    }

    $runtime = Get-CmrNodeRuntime -VersionSpecifier $NodeVersion
    if ($trimmedSpecifier -in @('', 'latest')) {
        $output = @(Invoke-CheckedNativeCommand -Command $runtime.NpmPath -Arguments @('view', '@microsoft/cmr-cli', 'version', '--json'))
        $resolvedVersion = ($output -join '').Trim().Trim('"')
    }
    else {
        $output = @(Invoke-CheckedNativeCommand -Command $runtime.NpmPath -Arguments @('view', '@microsoft/cmr-cli', 'versions', '--json'))
        try {
            $versions = @((($output -join "`n") | ConvertFrom-Json -ErrorAction Stop) | ForEach-Object { [string]$_ })
        }
        catch {
            throw "Could not parse versions returned by npm for @microsoft/cmr-cli. $($_.Exception.Message)"
        }
        $prereleaseVersions = @(
            foreach ($version in $versions) {
                if ($version -match '^\d+\.\d+\.\d+-[0-9A-Za-z][0-9A-Za-z\.-]*$') {
                    [pscustomobject]@{ Version = $version; SemanticVersion = [semver]$version }
                }
            }
        )
        $latestPrerelease = $prereleaseVersions | Sort-Object SemanticVersion -Descending | Select-Object -First 1
        $resolvedVersion = if ($latestPrerelease) { [string]$latestPrerelease.Version } else { '' }
    }

    if ($resolvedVersion -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?$') {
        if ($trimmedSpecifier -eq 'prerelease') {
            throw 'No prerelease version of @microsoft/cmr-cli was found on the configured npm registry.'
        }
        throw "npm returned invalid latest @microsoft/cmr-cli version '$resolvedVersion'."
    }

    $script:CmrResolvedCliVersions[$trimmedSpecifier] = $resolvedVersion
    return $resolvedVersion
}

function ConvertTo-CmrRoleAssignmentRule {
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [string]$AppId,

        [Parameter()][AllowNull()]
        [object]$Value
    )

    if ($null -eq $Value) {
        return @()
    }
    if ($Value -is [System.Collections.IDictionary] -or
        $Value -is [string] -or
        $Value -isnot [System.Collections.IList]) {
        throw "cmrApps roleAssignments for app '$AppId' must be an array of role rules."
    }

    $rules = [System.Collections.Generic.List[object]]::new()
    $seenRoles = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($rule in $Value) {
        if ($rule -isnot [System.Collections.IDictionary]) {
            throw "Each cmrApps roleAssignments rule for app '$AppId' must be a hashtable."
        }
        $unknownKeys = @($rule.Keys | Where-Object { [string]$_ -notin @('role', 'principals') })
        if ($unknownKeys.Count -gt 0) {
            throw "cmrApps roleAssignments rule for app '$AppId' has unknown properties: $($unknownKeys -join ', '). Supported properties: role, principals."
        }

        $role = ([string]$rule['role']).Trim()
        if ([string]::IsNullOrWhiteSpace($role) -or $role -notmatch '^(?:MicrosoftApp|Repository)[A-Za-z0-9]+$') {
            throw "cmrApps roleAssignments rule for app '$AppId' must specify an actual platform role name such as MicrosoftAppReader, MicrosoftAppContributor or RepositoryContributor."
        }
        if (-not $seenRoles.Add($role)) {
            throw "cmrApps roleAssignments rule for app '$AppId' configures role '$role' more than once."
        }

        if (-not $rule.Contains('principals')) {
            throw "cmrApps roleAssignments rule for role '$role' on app '$AppId' must specify principals."
        }
        $principalsValue = $rule['principals']
        if ($principalsValue -is [string]) {
            $principals = @($principalsValue)
        }
        elseif ($null -ne $principalsValue -and $principalsValue -isnot [System.Collections.IDictionary] -and $principalsValue -is [System.Collections.IList]) {
            $principals = @($principalsValue)
        }
        else {
            throw "cmrApps roleAssignments rule for role '$role' on app '$AppId' principals must be a string or an array of strings."
        }

        $normalizedPrincipals = [System.Collections.Generic.List[string]]::new()
        foreach ($principal in $principals) {
            if ($principal -isnot [string] -or [string]::IsNullOrWhiteSpace($principal)) {
                throw "cmrApps roleAssignments rule for role '$role' on app '$AppId' contains an empty or invalid principal value."
            }
            $normalizedPrincipals.Add($principal.Trim())
        }

        $rules.Add([pscustomobject]@{
                Role       = $role
                Principals = [string[]]$normalizedPrincipals.ToArray()
            })
    }
    return $rules.ToArray()
}

function Get-CmrAppEntry {
    <#
    .SYNOPSIS
        Resolves configured CMR app keys to their derived repository paths and deployment modes.
    .DESCRIPTION
        Each cmrApps entry is a key string or a hashtable with a stable key and optional
        sourceNamePattern, displayName, deploymentMode, roleAssignments,
        connectionReferenceOverrides, appSettings and configurationFiles. The key is
        the repository path segment and connection-reference map key; app IDs remain
        per-environment platform metadata in ms.config.json and are not configuration keys.
        A missing sourceNamePattern matches the key literally; source matching is
        case-insensitive regular-expression matching against DEV app display names.
    #>
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config,

        [Parameter(Mandatory)]
        [string]$BaseDirectory,

        [switch]$AllowMissingProject
    )

    $configuredApps = $Config['cmrApps']
    if ($null -eq $configuredApps) {
        return
    }
    if ($configuredApps -is [string]) {
        $configuredApps = @($configuredApps)
    }
    if ($configuredApps -isnot [array]) {
        throw 'cmrApps must be an array of app keys or app configuration hashtables.'
    }
    $null = Assert-CmrCloud -Cloud ([string]$Config['cloud'])

    $basePath = [System.IO.Path]::GetFullPath($BaseDirectory)
    if (-not (Test-Path -LiteralPath $basePath -PathType Container)) {
        throw "CMR app base directory was not found: $basePath"
    }

    $seenKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $seenConnectionVariables = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $seenDisplayNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($configuredApp in $configuredApps) {
        if ($configuredApp -is [string]) {
            $appSettings = @{ key = $configuredApp }
        }
        elseif ($configuredApp -is [System.Collections.IDictionary]) {
            $appSettings = $configuredApp
        }
        else {
            throw 'Each cmrApps entry must be an app key string or a hashtable.'
        }

        $key = ([string]$appSettings['key']).Trim()
        if ([string]::IsNullOrWhiteSpace($key) -or $key -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
            throw "Each cmrApps entry must contain a valid key using letters, digits, '.', '_' or '-' and starting with a letter or digit."
        }
        if (-not $seenKeys.Add($key)) {
            throw "Duplicate CMR app key '$key'."
        }
        $connectionVariableName = Get-CmrConnectionReferenceVariableName -AppKey $key
        if ($seenConnectionVariables.ContainsKey($connectionVariableName)) {
            throw "CMR app keys '$($seenConnectionVariables[$connectionVariableName])' and '$key' both use provider variable '$connectionVariableName' after characters outside letters, digits and underscores are replaced with underscores. Use keys that remain distinct."
        }
        $seenConnectionVariables[$connectionVariableName] = $key

        $sourceNamePatternValue = $appSettings['sourceNamePattern']
        if ($null -ne $sourceNamePatternValue -and $sourceNamePatternValue -isnot [string]) {
            throw "cmrApps sourceNamePattern for app '$key' must be a string."
        }
        $sourceNamePattern = ([string]$sourceNamePatternValue).Trim()
        if ([string]::IsNullOrWhiteSpace($sourceNamePattern)) {
            $sourceNamePattern = '^' + [regex]::Escape($key) + '$'
        }
        try {
            $null = [regex]::new($sourceNamePattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        }
        catch {
            throw "cmrApps sourceNamePattern '$sourceNamePattern' for app '$key' is not a valid regular expression: $($_.Exception.Message)"
        }

        $displayName = ([string]$appSettings['displayName']).Trim()
        if (-not [string]::IsNullOrWhiteSpace($displayName) -and -not $seenDisplayNames.Add($displayName)) {
            throw "Duplicate CMR displayName '$displayName'."
        }

        $relativePath = Join-Path 'cmr-apps' $key
        $appPath = [System.IO.Path]::GetFullPath((Join-Path $basePath $relativePath))
        $null = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $basePath -Path $appPath
        if (Test-Path -LiteralPath $appPath -PathType Leaf) {
            throw "CMR app path '$relativePath' is a file; it must be a directory."
        }
        if (-not $AllowMissingProject -and -not (Test-Path -LiteralPath $appPath -PathType Container)) {
            throw "CMR app project '$relativePath' was not found."
        }

        $deploymentMode = [string]$appSettings['deploymentMode']
        if ([string]::IsNullOrWhiteSpace($deploymentMode)) {
            $deploymentMode = 'artifact'
        }
        $deploymentMode = $deploymentMode.Trim().ToLowerInvariant()
        if ($deploymentMode -notin @('artifact', 'source')) {
            throw "cmrApps deploymentMode '$deploymentMode' is invalid; use 'artifact' or 'source'."
        }

        $connectionReferenceOverridesValue = $appSettings['connectionReferenceOverrides']
        $connectionReferenceOverrides = @{}
        if ($null -ne $connectionReferenceOverridesValue) {
            if ($connectionReferenceOverridesValue -isnot [System.Collections.IDictionary]) {
                throw "cmrApps connectionReferenceOverrides for app '$key' must be a hashtable keyed by connection reference name."
            }
            $connectionReferenceOverrides = Copy-CmrPlainDataValue -Value $connectionReferenceOverridesValue -Context "cmrApps connectionReferenceOverrides for app '$key'"
        }

        $appSettingsOverridesValue = $appSettings['appSettings']
        $appSettingsOverrides = @{}
        if ($null -ne $appSettingsOverridesValue) {
            if ($appSettingsOverridesValue -isnot [System.Collections.IDictionary]) {
                throw "cmrApps appSettings for app '$key' must be a hashtable of CMR app settings overrides."
            }
            $appSettingsOverrides = Copy-CmrPlainDataValue -Value $appSettingsOverridesValue -Context "cmrApps appSettings for app '$key'"
        }

        $configurationFiles = @(ConvertTo-CmrConfigurationFilePlan -Value $appSettings['configurationFiles'] -AppKey $key)

        $entries.Add([pscustomobject]@{
                RelativePath                = [System.IO.Path]::GetRelativePath($basePath, $appPath)
                AppPath                     = $appPath
                Key                         = $key
                SourceNamePattern           = $sourceNamePattern
                DisplayName                 = $displayName
                DeploymentMode              = $deploymentMode
                RoleAssignmentRules         = @(ConvertTo-CmrRoleAssignmentRule -AppId $key -Value $appSettings['roleAssignments'])
                ConnectionReferenceOverrides = $connectionReferenceOverrides
                AppSettingsOverrides        = $appSettingsOverrides
                ConfigurationFiles          = $configurationFiles
            })
    }

    if ($entries.Count -eq 0) {
        return
    }

    return $entries.ToArray()
}

function Copy-CmrJsonValue {
    param(
        [Parameter()][AllowNull()][object]$Value
    )

    # Configuration values come from JSON. A JSON round trip produces an
    # independent copy containing only plain objects, arrays and primitive values.
    if ($null -eq $Value) {
        return $null
    }
    $json = ConvertTo-Json -InputObject $Value -Depth 50 -Compress
    return ConvertFrom-Json -InputObject $json -AsHashtable
}

function Assert-CmrPlainDataValue {
    <#
    .SYNOPSIS
        Rejects executable values in CMR deployment override data.
    .DESCRIPTION
        Configuration overrides are deserialized from alm-config.psd1 or JSON. They may
        contain strings, numbers, Booleans, arrays and dictionaries with placeholder
        strings, but never scriptblocks or other values that could execute during setup
        or deployment.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][string]$Context
    )

    if ($Value -is [scriptblock]) {
        throw "$Context cannot contain a scriptblock."
    }
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($key in @($Value.Keys)) {
            if ([string]::IsNullOrWhiteSpace([string]$key)) {
                throw "$Context cannot contain an empty property name."
            }
            Assert-CmrPlainDataValue -Value $Value[$key] -Context "$Context.$([string]$key)"
        }
        return
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        foreach ($item in @($Value)) {
            Assert-CmrPlainDataValue -Value $item -Context $Context
        }
    }
}

function Copy-CmrPlainDataValue {
    <#
    .SYNOPSIS
        Validates and deep-copies configuration override data.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][string]$Context
    )

    Assert-CmrPlainDataValue -Value $Value -Context $Context
    return Copy-CmrJsonValue -Value $Value
}

function Find-CmrDictionaryKey {
    <#
    .SYNOPSIS
        Finds a dictionary key using case-insensitive matching.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Dictionary,
        [Parameter(Mandatory)][string]$Name
    )

    foreach ($key in @($Dictionary.Keys)) {
        if ([string]::Equals([string]$key, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $key
        }
    }
    return $null
}

function Assert-CmrRelativePath {
    <#
    .SYNOPSIS
        Validates and normalizes one app-relative configuration file path.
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
        throw "$Context must be a non-empty path relative to the CMR app project."
    }
    $segments = @($normalized -split '/')
    if (@($segments | Where-Object { [string]::IsNullOrWhiteSpace($_) -or $_ -eq '.' -or $_ -eq '..' }).Count -gt 0) {
        throw "$Context '$Path' must not contain empty, '.' or '..' path segments."
    }
    if ($normalized -ieq 'ms.config.json') {
        throw "$Context cannot point at ms.config.json."
    }
    return $normalized
}

function ConvertTo-CmrConfigurationFilePlan {
    <#
    .SYNOPSIS
        Normalizes cmrApps configurationFiles declarations for BUILD and DEPLOY.
    .DESCRIPTION
        Each declaration is either a relative path string or a hashtable with path
        (the source-relative path used by source deployment) and optional buildPath
        (the build-output-relative path used by artifact deployment; defaults to path).
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][string]$AppKey
    )

    if ($null -eq $Value) {
        return @()
    }
    if ($Value -is [string]) {
        $entries = @($Value)
    }
    elseif ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [System.Collections.IDictionary]) {
        $entries = @($Value)
    }
    else {
        throw "cmrApps configurationFiles for app '$AppKey' must be an array of relative paths or path/buildPath hashtables."
    }

    $plans = [System.Collections.Generic.List[object]]::new()
    $seenPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $seenBuildPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $entries) {
        if ($entry -is [string]) {
            $path = $entry
            $buildPath = $entry
        }
        elseif ($entry -is [System.Collections.IDictionary]) {
            $path = [string]$entry['path']
            $buildPathValue = $entry['buildPath']
            $buildPath = if ($null -eq $buildPathValue -or [string]::IsNullOrWhiteSpace([string]$buildPathValue)) { $path } else { [string]$buildPathValue }
        }
        else {
            throw "cmrApps configurationFiles for app '$AppKey' entries must be relative path strings or path/buildPath hashtables."
        }

        $normalizedPath = Assert-CmrRelativePath -Path $path -Context "cmrApps configurationFiles path for app '$AppKey'"
        $normalizedBuildPath = Assert-CmrRelativePath -Path $buildPath -Context "cmrApps configurationFiles buildPath for app '$AppKey'"
        if (-not $seenPaths.Add($normalizedPath)) {
            throw "cmrApps configurationFiles for app '$AppKey' lists source path '$normalizedPath' more than once."
        }
        if (-not $seenBuildPaths.Add($normalizedBuildPath)) {
            throw "cmrApps configurationFiles for app '$AppKey' lists build output path '$normalizedBuildPath' more than once."
        }
        $plans.Add([ordered]@{
                path      = $normalizedPath
                buildPath = $normalizedBuildPath
            })
    }
    return @($plans.ToArray())
}

function Assert-CmrConnectionReferenceOverride {
    <#
    .SYNOPSIS
        Validates connectionReferenceOverrides against exported CMR source metadata.
    .DESCRIPTION
        Overrides may change only existing connection-reference metadata fields that CMR
        permits to vary per environment: dataSets (with per-dataset datasetName and
        dataSources metadata), connector-level allowedActions and authenticationType.
        Reference names, connector id, displayName, dataSources and sharedConnectionId
        are identity or binding fields and stay controlled by the source metadata or
        CMR_CONNECTION_REF_<app-key>.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$AppKey,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ConnectionReferences,
        [Parameter()][AllowNull()][object]$Overrides
    )

    if ($null -eq $Overrides) {
        return
    }
    if ($Overrides -isnot [System.Collections.IDictionary]) {
        throw "cmrApps connectionReferenceOverrides for app '$AppKey' must be a hashtable keyed by connection reference name."
    }
    foreach ($referenceKey in @($Overrides.Keys)) {
        $referenceName = [string]$referenceKey
        if ([string]::IsNullOrWhiteSpace($referenceName)) {
            throw "cmrApps connectionReferenceOverrides for app '$AppKey' contains an empty connection reference name."
        }
        $sourceReferenceKey = Find-CmrDictionaryKey -Dictionary $ConnectionReferences -Name $referenceName
        if ($null -eq $sourceReferenceKey) {
            throw "cmrApps connectionReferenceOverrides for app '$AppKey' references connection reference '$referenceName', which is not present in the exported source ms.config.json."
        }
        $override = $Overrides[$referenceKey]
        if ($override -isnot [System.Collections.IDictionary]) {
            throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' must be a hashtable."
        }
        $sourceReference = $ConnectionReferences[$sourceReferenceKey]
        if ($sourceReference -isnot [System.Collections.IDictionary]) {
            throw "Exported CMR source metadata for app '$AppKey' connection reference '$referenceName' is invalid."
        }

        foreach ($fieldKey in @($override.Keys)) {
            $fieldName = [string]$fieldKey
            $fieldValue = $override[$fieldKey]
            if ($fieldName -ieq 'authenticationType') {
                if ($fieldValue -isnot [string] -or [string]::IsNullOrWhiteSpace($fieldValue)) {
                    throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' authenticationType must be a non-empty string."
                }
            }
            elseif ($fieldName -ieq 'allowedActions') {
                Assert-CmrAllowedActionList -Value $fieldValue -Context "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' allowedActions"
            }
            elseif ($fieldName -ieq 'dataSets') {
                if ($fieldValue -isnot [System.Collections.IDictionary]) {
                    throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' dataSets must be a hashtable."
                }
                $sourceDataSets = $sourceReference['dataSets']
                if ($sourceDataSets -isnot [System.Collections.IDictionary]) {
                    throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' cannot override dataSets because the exported source metadata has no datasets."
                }
                foreach ($datasetKey in @($fieldValue.Keys)) {
                    $datasetName = [string]$datasetKey
                    if ([string]::IsNullOrWhiteSpace($datasetName)) {
                        throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' contains an empty dataset name."
                    }
                    $sourceDatasetKey = Find-CmrDictionaryKey -Dictionary $sourceDataSets -Name $datasetName
                    if ($null -eq $sourceDatasetKey) {
                        throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' overrides dataset '$datasetName', which is not present in the exported source metadata."
                    }
                    $datasetOverride = $fieldValue[$datasetKey]
                    if ($datasetOverride -isnot [System.Collections.IDictionary]) {
                        throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' dataset '$datasetName' must be a hashtable."
                    }
                    $sourceDataset = $sourceDataSets[$sourceDatasetKey]
                    if ($sourceDataset -isnot [System.Collections.IDictionary]) {
                        throw "Exported CMR source metadata for app '$AppKey' reference '$referenceName' dataset '$datasetName' is invalid."
                    }
                    foreach ($datasetFieldKey in @($datasetOverride.Keys)) {
                        $datasetFieldName = [string]$datasetFieldKey
                        $datasetFieldValue = $datasetOverride[$datasetFieldKey]
                        if ($datasetFieldName -ieq 'datasetName') {
                            if ($datasetFieldValue -isnot [string] -or [string]::IsNullOrWhiteSpace($datasetFieldValue)) {
                                throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' dataset '$datasetName' datasetName must be a non-empty string."
                            }
                        }
                        elseif ($datasetFieldName -ieq 'dataSources') {
                            if ($datasetFieldValue -isnot [System.Collections.IDictionary]) {
                                throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' dataset '$datasetName' dataSources must be a hashtable keyed by source data source name."
                            }
                            $sourceDataSetSources = $sourceDataset['dataSources']
                            if ($sourceDataSetSources -isnot [System.Collections.IDictionary]) {
                                throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' dataset '$datasetName' cannot override dataSources because the exported source metadata has none."
                            }
                            foreach ($dataSourceKey in @($datasetFieldValue.Keys)) {
                                $dataSourceName = [string]$dataSourceKey
                                if ([string]::IsNullOrWhiteSpace($dataSourceName)) {
                                    throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' dataset '$datasetName' contains an empty data source name."
                                }
                                $sourceDataSourceKey = Find-CmrDictionaryKey -Dictionary $sourceDataSetSources -Name $dataSourceName
                                if ($null -eq $sourceDataSourceKey) {
                                    throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' dataset '$datasetName' overrides data source '$dataSourceName', which is not present in the exported source metadata."
                                }
                                $dataSourceOverride = $datasetFieldValue[$dataSourceKey]
                                if ($dataSourceOverride -isnot [System.Collections.IDictionary]) {
                                    throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' data source '$dataSourceName' metadata overrides must be a hashtable."
                                }
                                $sourceDataSourceMetadata = $sourceDataSetSources[$sourceDataSourceKey]
                                if ($sourceDataSourceMetadata -isnot [System.Collections.IDictionary]) {
                                    throw "Exported CMR source metadata for app '$AppKey' reference '$referenceName' data source '$dataSourceName' is invalid."
                                }
                                foreach ($metadataKey in @($dataSourceOverride.Keys)) {
                                    $metadataName = [string]$metadataKey
                                    if ([string]::IsNullOrWhiteSpace($metadataName)) {
                                        throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' data source '$dataSourceName' contains an empty metadata field name."
                                    }
                                    if ($null -eq (Find-CmrDictionaryKey -Dictionary $sourceDataSourceMetadata -Name $metadataName)) {
                                        throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' data source '$dataSourceName' cannot override field '$metadataName' because it is not present in the exported source metadata."
                                    }
                                }
                            }
                        }
                        else {
                            throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' dataset '$datasetName' cannot override field '$datasetFieldName'. Supported dataset fields: datasetName, dataSources."
                        }
                    }
                }
            }
            else {
                throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$referenceName' cannot override field '$fieldName'. Supported fields: dataSets, allowedActions, authenticationType. Connector identity fields (id, displayName, dataSources) and sharedConnectionId are fixed."
            }
        }
    }
}

function Merge-CmrConnectionReferenceOverride {
    <#
    .SYNOPSIS
        Applies resolved per-environment metadata overrides to one connection reference.
    .DESCRIPTION
        Resolves no placeholders itself; callers pass values already rendered from
        $(ENV_VAR) and filter tokens. The override is validated against the source
        reference metadata before applying so identity fields cannot change.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)][string]$AppKey,
        [Parameter(Mandatory)][string]$ReferenceName,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Reference,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Override
    )

    Assert-CmrConnectionReferenceOverride `
        -AppKey $AppKey `
        -ConnectionReferences @{ $ReferenceName = $Reference } `
        -Overrides @{ $ReferenceName = $Override }

    if ($null -ne (Find-CmrDictionaryKey -Dictionary $Override -Name 'authenticationType')) {
        $key = Find-CmrDictionaryKey -Dictionary $Override -Name 'authenticationType'
        $Reference['authenticationType'] = ([string]$Override[$key]).Trim()
    }
    if ($null -ne (Find-CmrDictionaryKey -Dictionary $Override -Name 'allowedActions')) {
        $key = Find-CmrDictionaryKey -Dictionary $Override -Name 'allowedActions'
        $Reference['allowedActions'] = @($Override[$key] | ForEach-Object { [string]$_ })
    }
    $dataSetsKey = Find-CmrDictionaryKey -Dictionary $Override -Name 'dataSets'
    if ($null -ne $dataSetsKey) {
        $sourceDataSets = $Reference['dataSets']
        $overrideDataSets = $Override[$dataSetsKey]
        $mergedDataSets = [ordered]@{}
        $seenTargetDataSets = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($sourceDatasetKey in @($sourceDataSets.Keys)) {
            $sourceDataset = $sourceDataSets[$sourceDatasetKey]
            $targetDatasetKey = [string]$sourceDatasetKey
            $datasetOverride = $null
            $overrideDatasetKey = Find-CmrDictionaryKey -Dictionary $overrideDataSets -Name ([string]$sourceDatasetKey)
            if ($null -ne $overrideDatasetKey) {
                $datasetOverride = $overrideDataSets[$overrideDatasetKey]
                $datasetNameKey = Find-CmrDictionaryKey -Dictionary $datasetOverride -Name 'datasetName'
                if ($null -ne $datasetNameKey) {
                    $targetDatasetKey = ([string]$datasetOverride[$datasetNameKey]).Trim()
                }
            }
            if (-not $seenTargetDataSets.Add($targetDatasetKey)) {
                throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$ReferenceName' resolves multiple datasets to '$targetDatasetKey'."
            }
            $dataset = Copy-CmrJsonValue -Value $sourceDataset
            if ($null -ne $datasetOverride) {
                $dataSourcesKey = Find-CmrDictionaryKey -Dictionary $datasetOverride -Name 'dataSources'
                if ($null -ne $dataSourcesKey) {
                    $overrideDataSources = $datasetOverride[$dataSourcesKey]
                    foreach ($sourceDataSourceKey in @($overrideDataSources.Keys)) {
                        $targetDataSourceKey = Find-CmrDictionaryKey -Dictionary $dataset['dataSources'] -Name ([string]$sourceDataSourceKey)
                        $metadataOverride = $overrideDataSources[$sourceDataSourceKey]
                        $targetMetadata = $dataset['dataSources'][$targetDataSourceKey]
                        foreach ($fieldKey in @($metadataOverride.Keys)) {
                            $targetFieldKey = Find-CmrDictionaryKey -Dictionary $targetMetadata -Name ([string]$fieldKey)
                            $targetMetadata[$targetFieldKey] = Copy-CmrJsonValue -Value $metadataOverride[$fieldKey]
                        }
                    }
                }
            }
            $mergedDataSets[$targetDatasetKey] = $dataset
        }
        $Reference['dataSets'] = $mergedDataSets
    }
    return $Reference
}

function Merge-CmrAppSetting {
    <#
    .SYNOPSIS
        Merges appSettings override data over source appSettings defaults.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][object]$Base,
        [Parameter()][AllowNull()][object]$Override
    )

    $result = [ordered]@{}
    if ($Base -is [System.Collections.IDictionary]) {
        foreach ($key in @($Base.Keys)) {
            $result[[string]$key] = Copy-CmrJsonValue -Value $Base[$key]
        }
    }
    if ($Override -is [System.Collections.IDictionary]) {
        foreach ($key in @($Override.Keys)) {
            $keyName = [string]$key
            $existingKey = Find-CmrDictionaryKey -Dictionary $result -Name $keyName
            $overrideValue = $Override[$key]
            if ($null -ne $existingKey -and
                $result[$existingKey] -is [System.Collections.IDictionary] -and
                $overrideValue -is [System.Collections.IDictionary]) {
                $result[$existingKey] = Merge-CmrAppSetting -Base $result[$existingKey] -Override $overrideValue
            }
            else {
                $targetKey = if ($null -ne $existingKey) { $existingKey } else { $keyName }
                $normalizedValue = $overrideValue
                if ($null -ne $existingKey -and $normalizedValue -is [string]) {
                    $baseValue = $result[$existingKey]
                    if ($baseValue -is [bool]) {
                        $parsedBoolean = $false
                        if (-not [bool]::TryParse($normalizedValue.Trim(), [ref]$parsedBoolean)) {
                            throw "cmrApps appSettings '$keyName' override must resolve to a Boolean to match the source CMR app setting value."
                        }
                        $normalizedValue = $parsedBoolean
                    }
                    elseif ($baseValue -is [int] -or $baseValue -is [long] -or $baseValue -is [double] -or $baseValue -is [decimal]) {
                        $parsedNumber = [decimal]0
                        if (-not [decimal]::TryParse($normalizedValue.Trim(), [System.Globalization.NumberStyles]::Number, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsedNumber)) {
                            throw "cmrApps appSettings '$keyName' override must resolve to a number to match the source CMR app setting value."
                        }
                        if (($baseValue -is [int] -or $baseValue -is [long]) -and [decimal]::Truncate($parsedNumber) -ne $parsedNumber) {
                            throw "cmrApps appSettings '$keyName' override must resolve to an integer to match the source CMR app setting value."
                        }
                        if ($baseValue -is [int]) { $normalizedValue = [int]$parsedNumber }
                        elseif ($baseValue -is [long]) { $normalizedValue = [long]$parsedNumber }
                        elseif ($baseValue -is [double]) { $normalizedValue = [double]$parsedNumber }
                        else { $normalizedValue = $parsedNumber }
                    }
                }
                $result[$targetKey] = Copy-CmrJsonValue -Value $normalizedValue
            }
        }
    }
    return $result
}

function ConvertTo-CmrCanonicalJson {
    <#
    .SYNOPSIS
        Serializes override configuration data with sorted object keys for comparisons.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$Value
    )

    if ($null -eq $Value) {
        return 'null'
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $sorted = [ordered]@{}
        foreach ($key in @($Value.Keys | ForEach-Object { [string]$_ } | Sort-Object -Unique)) {
            $originalKey = Find-CmrDictionaryKey -Dictionary $Value -Name $key
            $sorted[$key] = $Value[$originalKey]
        }
        return '{' + (@($sorted.Keys | ForEach-Object {
                    (ConvertTo-Json -InputObject ([string]$_) -Compress) + ':' + (ConvertTo-CmrCanonicalJson -Value $sorted[$_])
                }) -join ',') + '}'
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        return '[' + (@($Value | ForEach-Object { ConvertTo-CmrCanonicalJson -Value $_ }) -join ',') + ']'
    }
    return ConvertTo-Json -InputObject $Value -Compress
}

function Get-CmrConnectionReferencePlan {
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$AppConfig
    )

    $connectionReferences = $AppConfig['connectionReferences']
    if ($null -eq $connectionReferences) {
        return
    }
    if ($connectionReferences -isnot [System.Collections.IDictionary]) {
        throw 'CMR connectionReferences must be a hashtable.'
    }

    $plans = [System.Collections.Generic.List[object]]::new()
    foreach ($referenceEntry in $connectionReferences.GetEnumerator()) {
        $referenceName = [string]$referenceEntry.Key
        $reference = $referenceEntry.Value
        if ([string]::IsNullOrWhiteSpace($referenceName) -or $reference -isnot [System.Collections.IDictionary]) {
            throw 'A CMR connection reference is invalid.'
        }
        $connectorPath = [string]$reference['id']
        if ($connectorPath -notmatch '^/providers/Microsoft\.PowerApps/apis/(?<Connector>[A-Za-z0-9][A-Za-z0-9_-]*)$') {
            throw "CMR connection reference '$referenceName' has an invalid connector identifier."
        }
        $connectorId = $Matches['Connector']
        $displayName = [string]$reference['displayName']
        if ([string]::IsNullOrWhiteSpace($displayName)) {
            throw "CMR connection reference '$referenceName' has no displayName."
        }
        $dataSources = $reference['dataSources']
        if ($null -ne $dataSources) {
            if ($dataSources -is [string] -or $dataSources -isnot [System.Collections.IList] -or
                @($dataSources | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
                throw "CMR connection reference '$referenceName' has invalid dataSources metadata."
            }
        }
        if ($null -ne $reference['dataSets'] -and $reference['dataSets'] -isnot [System.Collections.IDictionary]) {
            throw "CMR connection reference '$referenceName' has invalid dataSets metadata."
        }
        $authenticationType = $reference['authenticationType']
        if ($null -ne $authenticationType -and $authenticationType -isnot [string]) {
            throw "CMR connection reference '$referenceName' has an invalid authenticationType."
        }
        $sourceSharedConnectionId = $reference['sharedConnectionId']
        if ($null -ne $sourceSharedConnectionId -and $sourceSharedConnectionId -isnot [string]) {
            throw "CMR connection reference '$referenceName' has an invalid sharedConnectionId."
        }

        $connectionReference = Copy-CmrJsonValue -Value $reference
        foreach ($key in @($connectionReference.Keys)) {
            if ([string]$key -ieq 'sharedConnectionId') {
                $connectionReference.Remove($key)
            }
        }
        $plans.Add([pscustomobject]@{
            ConnectionReferenceName = $referenceName
            ConnectorId             = $connectorId
            DisplayName             = $displayName
            UsedSharedConnection    = -not [string]::IsNullOrWhiteSpace($sourceSharedConnectionId)
            ConnectionReference     = $connectionReference
        })
    }

    return $plans.ToArray()
}

function Get-CmrAppDefinition {
    <#
    .SYNOPSIS
        Reads and validates the managed source project configuration for one app.
    .PARAMETER Entry
        Resolved cmrApps entry that identifies the project path and deployment mode.
    .PARAMETER Cloud
        Configured cloud value. When set, it must match the source app's
        ms.config.json cloud; when empty, the source value or public is used.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Entry,

        [Parameter()][AllowNull()][AllowEmptyString()][string]$Cloud
    )

    $configPath = Join-Path $Entry.AppPath 'ms.config.json'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "CMR app project '$($Entry.RelativePath)' must contain ms.config.json."
    }

    try {
        $appConfig = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "CMR app project '$($Entry.RelativePath)' has invalid ms.config.json. $($_.Exception.Message)"
    }
    if ($appConfig -isnot [System.Collections.IDictionary]) {
        throw "CMR app project '$($Entry.RelativePath)' ms.config.json must contain a JSON object."
    }

    $appId = [string]$appConfig['appId']
    $environmentId = [string]$appConfig['environmentId']
    $parsedAppId = [guid]::Empty
    $parsedEnvironmentId = [guid]::Empty
    if (-not [guid]::TryParse($appId, [ref]$parsedAppId) -or $parsedAppId -eq [guid]::Empty) {
        throw "CMR app project '$($Entry.RelativePath)' has no valid appId."
    }
    if (-not [guid]::TryParse($environmentId, [ref]$parsedEnvironmentId) -or $parsedEnvironmentId -eq [guid]::Empty) {
        throw "CMR app project '$($Entry.RelativePath)' has no valid environmentId."
    }
    if ([string]$appConfig['repoType'] -ne 'native') {
        throw "CMR app project '$($Entry.RelativePath)' must use a platform-managed Git repository (repoType 'native')."
    }

    $sourceDisplayName = [string]$appConfig['appDisplayName']
    if ([string]::IsNullOrWhiteSpace($sourceDisplayName)) {
        throw "CMR app project '$($Entry.RelativePath)' has no appDisplayName."
    }
    $buildPath = if ([string]::IsNullOrWhiteSpace([string]$appConfig['buildPath'])) { 'dist' } else { [string]$appConfig['buildPath'] }
    $buildCommand = if ([string]::IsNullOrWhiteSpace([string]$appConfig['buildCommand'])) { 'npm run build' } else { [string]$appConfig['buildCommand'] }
    $buildEntryPoint = if ([string]::IsNullOrWhiteSpace([string]$appConfig['buildEntryPoint'])) { 'index.html' } else { [string]$appConfig['buildEntryPoint'] }
    $buildRoot = Get-CodeAppBuildRoot -CodeAppPath $Entry.AppPath -BuildPath $buildPath -AllowMissing
    $displayName = if ([string]::IsNullOrWhiteSpace($Entry.DisplayName)) {
        "$sourceDisplayName (ALM4Dataverse)"
    }
    else {
        [string]$Entry.DisplayName
    }
    $resolvedCloud = Resolve-CmrCloud -ConfiguredCloud $Cloud -SourceCloud ([string]$appConfig['cloud'])

    $sourceAppSettings = [ordered]@{}
    if ($null -ne $appConfig['appSettings']) {
        if ($appConfig['appSettings'] -isnot [System.Collections.IDictionary]) {
            throw "CMR app project '$($Entry.RelativePath)' appSettings metadata must be a JSON object."
        }
        $sourceAppSettings = Merge-CmrAppSetting -Base $appConfig['appSettings'] -Override @{}
    }
    $iconPath = ''
    if ($null -ne $appConfig['iconPath']) {
        if ($appConfig['iconPath'] -isnot [string]) {
            throw "CMR app project '$($Entry.RelativePath)' iconPath metadata must be a string."
        }
        if (-not [string]::IsNullOrWhiteSpace($appConfig['iconPath'])) {
            $iconPath = Assert-CmrRelativePath -Path $appConfig['iconPath'] -Context "CMR app '$($Entry.RelativePath)' iconPath"
        }
    }

    $connectionReferences = @(Get-CmrConnectionReferencePlan -AppConfig $appConfig)
    $sourceReferenceMap = @{}
    foreach ($plan in $connectionReferences) {
        $sourceReferenceMap[$plan.ConnectionReferenceName] = $plan.ConnectionReference
    }
    Assert-CmrConnectionReferenceOverride `
        -AppKey $Entry.Key `
        -ConnectionReferences $sourceReferenceMap `
        -Overrides $Entry.ConnectionReferenceOverrides

    foreach ($configurationFile in @($Entry.ConfigurationFiles)) {
        if ($Entry.DeploymentMode -eq 'source') {
            $sourcePath = Join-Path $Entry.AppPath ([string]$configurationFile['path'])
            $sourcePath = Assert-CodeAppPathHasNoReparsePoint `
                -BaseDirectory $Entry.AppPath `
                -Path $sourcePath `
                -PathLabel "CMR app '$($Entry.RelativePath)' configuration file"
            $buildRootPrefix = $buildRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
            if ($sourcePath.StartsWith($buildRootPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or
                $sourcePath.Equals($buildRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "CMR app '$($Entry.RelativePath)' configurationFiles source path '$($configurationFile['path'])' is inside the source app's build output '$buildPath'. Source deployment excludes build output; declare a source path outside buildPath."
            }
            if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
                throw "CMR app '$($Entry.RelativePath)' configurationFiles source path '$($configurationFile['path'])' does not exist. Create it in the CMR source repository or correct cmrApps."
            }
        }
    }

    [pscustomobject]@{
        RelativePath                = $Entry.RelativePath
        AppPath                     = $Entry.AppPath
        Key                         = $Entry.Key
        AppId                       = $parsedAppId.ToString()
        EnvironmentId               = $parsedEnvironmentId.ToString()
        DeploymentMode              = $Entry.DeploymentMode
        DisplayName                 = $sourceDisplayName
        TargetDisplayName           = $displayName
        BuildPath                   = $buildPath
        BuildRoot                   = $buildRoot
        BuildCommand                = $buildCommand
        BuildEntryPoint             = $buildEntryPoint
        Cloud                       = $resolvedCloud
        Version                     = [string]$appConfig['version']
        Schema                      = [string]$appConfig['$schema']
        IconPath                    = $iconPath
        AppSettings                 = $sourceAppSettings
        AppSettingsOverrides        = $Entry.AppSettingsOverrides
        ConnectionReferenceOverrides = $Entry.ConnectionReferenceOverrides
        ConfigurationFiles          = @($Entry.ConfigurationFiles)
        ConnectionReferences        = $connectionReferences
    }
}

function Get-CmrNodeRuntime {
    param(
        [Parameter(Mandatory)]
        [string]$VersionSpecifier
    )

    $specifier = $VersionSpecifier.Trim() -replace '^v', ''
    if ($specifier -notmatch '^(\d+|\d+\.\d+\.\d+)$') {
        throw "cmrNodeVersion '$VersionSpecifier' is invalid. Use a major version or an exact three-part version."
    }

    $candidates = [System.Collections.Generic.List[string]]::new()
    foreach ($command in (Get-Command node -All -ErrorAction SilentlyContinue)) {
        if ($command.CommandType -eq 'Application' -and -not [string]::IsNullOrWhiteSpace([string]$command.Source)) {
            $candidates.Add([string]$command.Source)
        }
    }

    $nodeRoot = Join-Path $HOME '.alm4dataverse/tools/node'
    if (Test-Path -LiteralPath $nodeRoot -PathType Container) {
        foreach ($directory in (Get-ChildItem -LiteralPath $nodeRoot -Directory)) {
            $candidate = Join-Path $directory.FullName $(if ($IsWindows) { 'node.exe' } else { 'bin/node' })
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                $candidates.Add($candidate)
            }
        }
    }

    $pathSeparator = [System.IO.Path]::PathSeparator
    foreach ($directory in ($env:PATH -split [regex]::Escape([string]$pathSeparator))) {
        if ([string]::IsNullOrWhiteSpace($directory)) {
            continue
        }
        $candidate = Join-Path $directory $(if ($IsWindows) { 'node.exe' } else { 'node' })
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $candidates.Add($candidate)
        }
    }

    foreach ($nodePath in ($candidates | Select-Object -Unique)) {
        $versionOutput = @(& $nodePath --version 2>&1)
        if ($LASTEXITCODE -ne 0 -or $versionOutput.Count -ne 1 -or $versionOutput[0] -notmatch '^v(\d+\.\d+\.\d+)$') {
            continue
        }
        $version = [version]$Matches[1]
        $versionMatches = if ($specifier -match '^\d+$') {
            $version.Major -eq [int]$specifier
        }
        else {
            $version -eq [version]$specifier
        }
        if (-not $versionMatches -or $version -lt $script:CmrMinimumNodeVersion) {
            continue
        }

        $nodeDirectory = Split-Path -Parent $nodePath
        $npmPath = Join-Path $nodeDirectory $(if ($IsWindows) { 'npm.cmd' } else { 'npm' })
        if (-not (Test-Path -LiteralPath $npmPath -PathType Leaf)) {
            continue
        }
        return [pscustomobject]@{
            NodePath = $nodePath
            NodeDirectory = $nodeDirectory
            NpmPath = $npmPath
            Version = $version
        }
    }

    throw "Node.js satisfying cmrNodeVersion '$VersionSpecifier' and minimum version $($script:CmrMinimumNodeVersion) was not found. Run installdependencies.ps1."
}

function ConvertFrom-CmrCliOutput {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Output,

        [Parameter(Mandatory)]
        [string]$Operation
    )

    if ([string]::IsNullOrWhiteSpace($Output)) {
        throw "CMR CLI operation '$Operation' returned no output."
    }

    $lines = @($Output -split "`r?`n")
    for ($startIndex = $lines.Count - 1; $startIndex -ge 0; $startIndex--) {
        if ($lines[$startIndex].TrimStart() -notlike '{*') {
            continue
        }
        $candidate = $lines[$startIndex..($lines.Count - 1)] -join "`n"
        try {
            $result = ConvertFrom-Json -InputObject $candidate -AsHashtable -ErrorAction Stop
            if ($result -is [System.Collections.IDictionary]) {
                return $result
            }
        }
        catch {
            continue
        }
    }

    throw "CMR CLI operation '$Operation' did not return valid JSON."
}

function ConvertTo-CmrSafeMessage {
    param([string]$Message)

    $safeMessage = [string]$Message
    $safeMessage = $safeMessage -replace '(?i)\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b', '<GUID>'
    $safeMessage = $safeMessage -replace '(?i)\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b', '<EMAIL>'
    $safeMessage = $safeMessage -replace '(?i)(bearer\s+)[^\s,;"]+', '$1<redacted>'
    $safeMessage = $safeMessage -replace 'https?://\S+', '<URL>'
    return $safeMessage
}

function Assert-CmrManagedGitUrl {
    param([Parameter(Mandatory)][string]$Url)

    $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
    $expectedHostSuffix = ".$($cloud.EnvironmentApiHost)"
    $uri = $null
    if (-not [System.Uri]::TryCreate($Url, [System.UriKind]::Absolute, [ref]$uri) -or
        $uri.Scheme -ne 'https' -or
        $uri.UserInfo -or
        $uri.Query -or
        $uri.Fragment -or
        -not $uri.Host.EndsWith($expectedHostSuffix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'CMR app info returned an unsupported platform-managed Git URL.'
    }
}

function Get-CmrEnvironmentApiBaseUrl {
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId
    )

    # The environment-scoped Power Platform API host uses the environment GUID without
    # hyphens, with the final two characters moved into their own DNS label.
    $normalizedId = $EnvironmentId.Trim()
    if ($normalizedId -match '^(?i)Default-(.+)$') {
        $normalizedId = $Matches[1]
    }
    $parsedId = [guid]::Empty
    if (-not [guid]::TryParse($normalizedId, [ref]$parsedId) -or $parsedId -eq [guid]::Empty) {
        throw "CMR environment ID '$EnvironmentId' is invalid."
    }
    $hex = $parsedId.ToString('N').ToLowerInvariant()
    $suffix = $hex.Substring($hex.Length - 2)
    $prefix = $hex.Substring(0, $hex.Length - 2)
    $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
    return "https://$prefix.$suffix.$($cloud.EnvironmentApiHost)"
}

function Invoke-CmrApi {
    <#
    .SYNOPSIS
        Calls a CMR app or tenant Power Platform API endpoint with the pipeline identity.
    .DESCRIPTION
        Uses the Power Platform API token for the configured cloud and a workload or
        default credential chain. Relative paths are resolved against the environment
        host unless PowerPlatformApiHost selects the tenant Power Platform API host.
        Absolute links are accepted only when they stay on the selected host. GET
        requests retry transient transport/HTTP failures up to three total attempts
        with a bounded delay; mutations are not retried. Error messages have GUIDs,
        bearer values and URLs redacted.
    .PARAMETER EnvironmentId
        Power Platform environment ID that selects the environment API host.
    .PARAMETER Method
        HTTP method for the request.
    .PARAMETER Path
        Environment API path beginning with '/', or an absolute next-link URL on the
        same environment host.
    .PARAMETER Body
        JSON request body object or pre-serialized JSON string.
    .PARAMETER ContentType
        Content type for the request body or uploaded file.
    .PARAMETER InFile
        Existing file uploaded as the request body.
    .PARAMETER Operation
        User-facing operation name used in failure messages.
    .PARAMETER PowerPlatformApiHost
        Sends the request to the tenant Power Platform API host instead of the
        environment API host. Use for tenant-scoped preview APIs such as Copilot
        governance settings and environment connection lists.
    #>
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [ValidateSet('GET', 'POST', 'PUT', 'PATCH', 'DELETE')]
        [string]$Method,

        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter()]
        [AllowNull()]
        [object]$Body,

        [Parameter()]
        [string]$ContentType = 'application/json',

        [Parameter()]
        [string]$InFile,

        [Parameter(Mandatory)]
        [string]$Operation,

        [Parameter()]
        [switch]$PowerPlatformApiHost
    )

    $baseUrl = if ($PowerPlatformApiHost) {
        $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
        $cloud.PowerPlatformApiUrl.TrimEnd('/')
    }
    else {
        Get-CmrEnvironmentApiBaseUrl -EnvironmentId $EnvironmentId
    }
    if ($Path -match '^https?://') {
        if (-not $Path.StartsWith("$baseUrl/", [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "CMR API operation '$Operation' returned a pagination or operation link outside the selected Power Platform API host."
        }
        $uri = $Path
    }
    else {
        $uri = "$baseUrl$Path"
    }

    $accessToken = Get-PowerPlatformApiAccessToken
    $request = @{
        Method      = $Method
        Uri         = $uri
        Headers     = @{ Authorization = "Bearer $accessToken" }
        TimeoutSec  = 120
        ErrorAction = 'Stop'
    }
    if (-not [string]::IsNullOrWhiteSpace($InFile)) {
        $request['ContentType'] = $ContentType
        $request['InFile'] = $InFile
    }
    elseif ($null -ne $Body) {
        $request['ContentType'] = $ContentType
        $request['Body'] = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 20 -Compress }
    }

    $maximumAttempts = if ($Method -eq 'GET') { 3 } else { 1 }
    $attempt = 1
    try {
        while ($true) {
            try {
                $response = Invoke-WebRequest @request
                break
            }
            catch {
                if ($attempt -lt $maximumAttempts -and (Test-AlmTransientRestFailure -ErrorRecord $_)) {
                    Start-Sleep -Milliseconds 500
                    $attempt++
                    continue
                }
                throw
            }
        }
    }
    catch {
        $errorRecord = $_
        $statusCode = Get-AlmRestErrorStatusCode -ErrorRecord $errorRecord
        $errorCode = ''
        $errorDetailsProperty = $errorRecord.PSObject.Properties['ErrorDetails']
        $errorDetails = if ($null -ne $errorDetailsProperty) { $errorDetailsProperty.Value } else { $null }
        $detailProperty = if ($null -ne $errorDetails) { $errorDetails.PSObject.Properties['Message'] } else { $null }
        $detailMessage = if ($null -ne $detailProperty) { [string]$detailProperty.Value } else { '' }
        if (-not [string]::IsNullOrWhiteSpace($detailMessage)) {
            try {
                $errorBody = $detailMessage | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                if ($errorBody['error'] -is [System.Collections.IDictionary]) {
                    $errorCode = [string]$errorBody['error']['code']
                    if (-not [string]::IsNullOrWhiteSpace([string]$errorBody['error']['message'])) {
                        $detailMessage = [string]$errorBody['error']['message']
                    }
                }
                elseif (-not [string]::IsNullOrWhiteSpace([string]$errorBody['code'])) {
                    $errorCode = [string]$errorBody['code']
                    if (-not [string]::IsNullOrWhiteSpace([string]$errorBody['message'])) {
                        $detailMessage = [string]$errorBody['message']
                    }
                }
            }
            catch {
                Write-Verbose "CMR API operation '$Operation' returned a non-JSON error body: $($_.Exception.Message)"
            }
        }
        $safeMessage = ConvertTo-CmrSafeMessage -Message $detailMessage
        $failureMessage = "CMR API operation '$Operation' failed"
        if ($null -ne $statusCode) {
            $failureMessage += " with HTTP $statusCode"
        }
        $failureMessage += '.'
        if (-not [string]::IsNullOrWhiteSpace($errorCode)) {
            $failureMessage += " $errorCode"
        }
        if (-not [string]::IsNullOrWhiteSpace($safeMessage)) {
            $failureMessage += ": $safeMessage"
        }
        throw $failureMessage
    }

    $content = $response.Content
    if ($content -is [byte[]]) {
        $content = [System.Text.Encoding]::UTF8.GetString($content)
    }
    if ([string]::IsNullOrWhiteSpace([string]$content)) {
        return $null
    }
    try {
        $parsedContent = ConvertFrom-Json -InputObject ([string]$content) -AsHashtable -ErrorAction Stop
    }
    catch {
        throw "CMR API operation '$Operation' returned invalid JSON. $($_.Exception.Message)"
    }
    return $parsedContent
}

function Get-CmrApiAppInfo {
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [string]$AppId
    )

    $parsedAppId = [guid]::Empty
    if (-not [guid]::TryParse($AppId, [ref]$parsedAppId) -or $parsedAppId -eq [guid]::Empty) {
        throw "CMR app identifier '$AppId' is invalid."
    }
    $appInfo = Invoke-CmrApi `
        -EnvironmentId $EnvironmentId `
        -Method GET `
        -Path "/appframework/apps/$($parsedAppId.ToString())?api-version=1" `
        -Operation 'app info'
    if ($appInfo -isnot [System.Collections.IDictionary]) {
        throw "CMR API operation 'app info' returned no app details for '$AppId'."
    }
    return $appInfo
}

function Get-CmrApiAppList {
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter()]
        [ValidateSet('Repositories.Repositories.Write', 'Repositories.MicrosoftApps.Play.Read')]
        [string]$Permission = 'Repositories.Repositories.Write'
    )

    $items = [System.Collections.Generic.List[object]]::new()
    $seenLinks = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $seenAppIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $path = "/appframework/apps?api-version=1&permission=$Permission"
    while (-not [string]::IsNullOrWhiteSpace($path)) {
        $page = Invoke-CmrApi `
            -EnvironmentId $EnvironmentId `
            -Method GET `
            -Path $path `
            -Operation 'app list'
        if ($page -isnot [System.Collections.IDictionary] -or -not $page.Contains('value')) {
            throw "CMR API operation 'app list' returned no app list."
        }
        foreach ($item in @($page['value'])) {
            if ($item -isnot [System.Collections.IDictionary]) {
                throw "CMR API operation 'app list' returned an invalid app entry."
            }
            # The service can repeat an entry when permission scopes span pages;
            # keep the first copy so display-name matching stays unambiguous.
            $itemId = [string]$item['id']
            if ([string]::IsNullOrWhiteSpace($itemId) -or -not $seenAppIds.Add($itemId)) {
                continue
            }
            $items.Add($item)
        }
        $nextLink = ''
        if ($page.Contains('nextLink') -and -not [string]::IsNullOrWhiteSpace([string]$page['nextLink'])) {
            $nextLink = [string]$page['nextLink']
        }
        elseif ($page.Contains('@odata.nextLink') -and -not [string]::IsNullOrWhiteSpace([string]$page['@odata.nextLink'])) {
            $nextLink = [string]$page['@odata.nextLink']
        }
        if ([string]::IsNullOrWhiteSpace($nextLink)) {
            $path = ''
        }
        elseif (-not $seenLinks.Add($nextLink)) {
            throw 'CMR API operation ''app list'' returned a repeated pagination link.'
        }
        else {
            $path = $nextLink
        }
    }
    return $items.ToArray()
}

function New-CmrNativeApp {
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [string]$DisplayName
    )

    if (-not $PSCmdlet.ShouldProcess($DisplayName, 'Create CMR native app')) {
        return
    }
    $project = Invoke-CmrApi `
        -EnvironmentId $EnvironmentId `
        -Method POST `
        -Path '/managedprojects/projects?api-version=1' `
        -Body ([ordered]@{ displayName = $DisplayName }) `
        -Operation 'project create'
    if ($project -isnot [System.Collections.IDictionary]) {
        throw "CMR API operation 'project create' returned no project details for '$DisplayName'."
    }
    $projectId = [string]$project['projectId']
    $repositoryId = [string]$project['repositoryId']
    $parsedProjectId = [guid]::Empty
    $parsedRepositoryId = [guid]::Empty
    if (-not [guid]::TryParse($projectId, [ref]$parsedProjectId) -or $parsedProjectId -eq [guid]::Empty -or
        -not [guid]::TryParse($repositoryId, [ref]$parsedRepositoryId) -or $parsedRepositoryId -eq [guid]::Empty) {
        throw "CMR API operation 'project create' returned invalid repository details for '$DisplayName'."
    }
    $app = Invoke-CmrApi `
        -EnvironmentId $EnvironmentId `
        -Method POST `
        -Path '/appframework/apps?api-version=1' `
        -Body ([ordered]@{
            displayName   = $DisplayName
            origin        = 'managedapps-cli'
            projectId     = $parsedProjectId.ToString()
            repositoryId  = $parsedRepositoryId.ToString()
        }) `
        -Operation 'app create'
    if ($app -isnot [System.Collections.IDictionary]) {
        throw "CMR API operation 'app create' returned no app details for '$DisplayName'."
    }
    return $app
}

function New-CmrExternalArtifactApp {
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [string]$DisplayName
    )

    # A zero repository ID creates an externally provided build app with no source
    # repository, which is the target model for artifact deployment. The public API
    # currently forwards this request to a project service that rejects service
    # principals with HTTP 502, so explain the supported workaround when that happens.
    if (-not $PSCmdlet.ShouldProcess($DisplayName, 'Create CMR external artifact app')) {
        return
    }
    try {
        $app = Invoke-CmrApi `
            -EnvironmentId $EnvironmentId `
            -Method POST `
            -Path '/appframework/apps?api-version=1' `
            -Body ([ordered]@{
                displayName  = $DisplayName
                origin       = 'managedapps-cli'
                repositoryId = '00000000-0000-0000-0000-000000000000'
            }) `
            -Operation 'app create'
    }
    catch {
        if ($_.Exception.Message -match 'project service is unavailable|BadGateway') {
            throw "CMR could not create externally provided build app '$DisplayName' because the project service rejected the pipeline identity. Create the target app in advance, grant the pipeline identity Contributor access, and set displayName to its display name so DEPLOY reuses it. $($_.Exception.Message)"
        }
        throw
    }
    if ($app -isnot [System.Collections.IDictionary]) {
        throw "CMR API operation 'app create' returned no app details for '$DisplayName'."
    }
    return $app
}

function Copy-CmrManagedRepository {
    param(
        [Parameter(Mandatory)]
        [string]$CloneUrl,

        [Parameter(Mandatory)]
        [string]$DestinationPath
    )

    Assert-CmrManagedGitUrl -Url $CloneUrl
    $accessToken = Get-PowerPlatformApiAccessToken
    $parentDirectory = Split-Path -Parent $DestinationPath
    $null = Invoke-CmrGitCommand `
        -WorkingDirectory $parentDirectory `
        -Arguments @('clone', '--quiet', $CloneUrl, $DestinationPath) `
        -GitAuthorizationUrl $CloneUrl `
        -AccessToken $accessToken
}

function Invoke-CmrApiBuild {
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [string]$AppId,

        [Parameter(Mandatory)]
        [string]$CommitSha,

        [Parameter()]
        [int]$PollIntervalSeconds = 10,

        [Parameter()]
        [int]$TimeoutSeconds = 1800
    )

    $null = Invoke-CmrApi `
        -EnvironmentId $EnvironmentId `
        -Method POST `
        -Path "/appframework/apps/$AppId/build?api-version=1" `
        -Body ([ordered]@{ commitSha = $CommitSha }) `
        -Operation 'build'
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ($true) {
        $status = Invoke-CmrApi `
            -EnvironmentId $EnvironmentId `
            -Method GET `
            -Path "/appframework/apps/$AppId/commitBuildOperations/${CommitSha}?api-version=1" `
            -Operation 'build status'
        $buildStatus = if ($status -is [System.Collections.IDictionary]) { [string]$status['status'] } else { '' }
        if ($buildStatus -ieq 'Succeeded') {
            return
        }
        if ($buildStatus -in @('Failed', 'Cancelled', 'Canceled', 'TimedOut')) {
            $detail = ''
            if ($status -is [System.Collections.IDictionary] -and $status['result'] -is [System.Collections.IDictionary] -and
                $status['result']['error'] -is [System.Collections.IDictionary]) {
                $detail = [string]$status['result']['error']['message']
            }
            $safeDetail = ConvertTo-CmrSafeMessage -Message $detail
            throw "CMR build for app '$AppId' at commit '$CommitSha' $buildStatus. $safeDetail".Trim()
        }
        if ([DateTime]::UtcNow -ge $deadline) {
            throw "CMR build for app '$AppId' at commit '$CommitSha' did not complete within $TimeoutSeconds seconds."
        }
        Start-Sleep -Seconds $PollIntervalSeconds
    }
}

function Invoke-CmrApiDeploy {
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [string]$AppId,

        [Parameter(Mandatory)]
        [string]$CommitSha
    )

    $result = Invoke-CmrApi `
        -EnvironmentId $EnvironmentId `
        -Method POST `
        -Path "/appframework/apps/$AppId/deploy?api-version=1" `
        -Body ([ordered]@{ commitSha = $CommitSha }) `
        -Operation 'deploy'
    return $result
}

function Invoke-CmrCli {
    <#
    .SYNOPSIS
        Runs the pinned CMR CLI for local packing and developer commands.
    .DESCRIPTION
        The CMR API operations used by the pipelines call the Power Platform API
        directly, and DEPLOY writes target Dataverse connection references itself.
        This wrapper remains for local app packing, which needs no cloud credentials,
        and commands run locally by developers. CLI authentication supports
        service-principal client secrets only; it cannot use workload identity
        federation.
    #>
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments,

        [Parameter(Mandatory)]
        [string]$WorkingDirectory,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$CliVersion,

        [Parameter(Mandatory)]
        [string]$NodeVersion,

        [string]$GitAuthorizationUrl
    )

    if (-not (Test-Path -LiteralPath $WorkingDirectory -PathType Container)) {
        throw "CMR CLI working directory was not found: $WorkingDirectory"
    }

    $clientId = [System.Environment]::GetEnvironmentVariable('AZURE_CLIENT_ID')
    $tenantId = [System.Environment]::GetEnvironmentVariable('AZURE_TENANT_ID')
    $clientSecret = [System.Environment]::GetEnvironmentVariable('AZURE_CLIENT_SECRET')
    $isLocalPack = $Arguments.Count -ge 2 -and
        $Arguments[0] -eq 'app' -and
        $Arguments[1] -eq 'pack' -and
        [string]::IsNullOrWhiteSpace($GitAuthorizationUrl)
    $localPackWithoutCredentials = $isLocalPack -and [string]::IsNullOrWhiteSpace($clientSecret)
    if (-not $localPackWithoutCredentials -and
        ([string]::IsNullOrWhiteSpace($clientId) -or [string]::IsNullOrWhiteSpace($tenantId))) {
        throw 'AZURE_CLIENT_ID and AZURE_TENANT_ID are required for CMR pipeline authentication.'
    }
    if (-not $localPackWithoutCredentials -and [string]::IsNullOrWhiteSpace($clientSecret)) {
        throw 'CMR CLI commands that authenticate require AZURE_CLIENT_SECRET for the CLI service-principal mode. App list, info, create, export, deploy and build operations use the Power Platform API directly and support workload identity; local "ms app pack" can run without credentials.'
    }

    $resolvedCliVersion = Resolve-CmrCliVersion -VersionSpecifier $CliVersion -NodeVersion $NodeVersion
    $runtime = Get-CmrNodeRuntime -VersionSpecifier $NodeVersion
    $environmentNames = [System.Collections.Generic.List[string]]::new()
    foreach ($name in @(
        'PATH',
        'MS_CLI_USE_SP_AUTH',
        'MS_CLI_SP_CLIENT_ID',
        'MS_CLI_SP_CLIENT_SECRET',
        'MS_CLI_SP_TENANT_ID',
        'MS_CLI_USE_HTTP_FORWARD',
        'MS_CLI_HTTP_FORWARD_URL',
        'MS_CLI_HTTP_FORWARD_AUTH_TOKEN',
        'MS_CLI_HTTP_FORWARD_TENANT_ID',
        'MS_CLI_REMOTE_TELEMETRY',
        'MS_CLI_CONSOLE_TELEMETRY',
        'CI',
        'GIT_CONFIG_COUNT',
        'GCM_CREDENTIAL_STORE'
    )) {
        $environmentNames.Add($name)
    }
    $previousEnvironment = @{}
    foreach ($name in $environmentNames) {
        $previousEnvironment[$name] = [System.Environment]::GetEnvironmentVariable($name, 'Process')
    }

    $gitConfigKeyName = $null
    $gitConfigValueName = $null
    $oldErrorActionPreference = $ErrorActionPreference
    $output = @()
    $exitCode = 0
    try {
        $pathSeparator = [System.IO.Path]::PathSeparator
        $env:PATH = "$($runtime.NodeDirectory)$pathSeparator$env:PATH"
        $env:MS_CLI_REMOTE_TELEMETRY = 'false'
        $env:MS_CLI_CONSOLE_TELEMETRY = 'false'
        $env:GCM_CREDENTIAL_STORE = 'cache'

        $accessToken = $null
        if ($localPackWithoutCredentials) {
            # The CLI treats CI=true as an implicit service-principal requirement, even for local packing.
            $env:CI = $null
            $env:MS_CLI_USE_SP_AUTH = $null
            $env:MS_CLI_SP_CLIENT_ID = $null
            $env:MS_CLI_SP_CLIENT_SECRET = $null
            $env:MS_CLI_SP_TENANT_ID = $null
        }
        else {
            $env:MS_CLI_USE_SP_AUTH = 'true'
            $env:MS_CLI_SP_CLIENT_ID = $clientId
            $env:MS_CLI_SP_CLIENT_SECRET = $clientSecret
            $env:MS_CLI_SP_TENANT_ID = $tenantId
        }
        $env:MS_CLI_USE_HTTP_FORWARD = $null
        $env:MS_CLI_HTTP_FORWARD_URL = $null
        $env:MS_CLI_HTTP_FORWARD_AUTH_TOKEN = $null
        $env:MS_CLI_HTTP_FORWARD_TENANT_ID = $null

        if (-not [string]::IsNullOrWhiteSpace($GitAuthorizationUrl)) {
            Assert-CmrManagedGitUrl -Url $GitAuthorizationUrl
            if ([string]::IsNullOrWhiteSpace($accessToken)) {
                $accessToken = Get-PowerPlatformApiAccessToken
            }
            $existingCount = 0
            if (-not [string]::IsNullOrWhiteSpace($env:GIT_CONFIG_COUNT) -and
                -not [int]::TryParse($env:GIT_CONFIG_COUNT, [ref]$existingCount)) {
                throw 'GIT_CONFIG_COUNT is invalid; cannot add the CMR managed Git authorization header.'
            }
            $gitConfigKeyName = "GIT_CONFIG_KEY_$existingCount"
            $gitConfigValueName = "GIT_CONFIG_VALUE_$existingCount"
            $environmentNames.Add($gitConfigKeyName)
            $environmentNames.Add($gitConfigValueName)
            $previousEnvironment[$gitConfigKeyName] = [System.Environment]::GetEnvironmentVariable($gitConfigKeyName, 'Process')
            $previousEnvironment[$gitConfigValueName] = [System.Environment]::GetEnvironmentVariable($gitConfigValueName, 'Process')
            $env:GIT_CONFIG_COUNT = [string]($existingCount + 1)
            [System.Environment]::SetEnvironmentVariable($gitConfigKeyName, "http.$GitAuthorizationUrl.extraheader", 'Process')
            [System.Environment]::SetEnvironmentVariable($gitConfigValueName, "AUTHORIZATION: bearer $accessToken", 'Process')
        }

        Push-Location -LiteralPath $WorkingDirectory
        try {
            $npm = Get-Command npm -ErrorAction Stop
            $commandArguments = @('exec', '--yes', '--package', "@microsoft/cmr-cli@$resolvedCliVersion", '--', 'ms') + $Arguments
            $ErrorActionPreference = 'Continue'
            $output = @(& $npm.Source @commandArguments 2>&1)
            $exitCode = $LASTEXITCODE
        }
        finally {
            Pop-Location
        }
    }
    finally {
        $ErrorActionPreference = $oldErrorActionPreference
        foreach ($name in $environmentNames) {
            [System.Environment]::SetEnvironmentVariable($name, $previousEnvironment[$name], 'Process')
        }
    }

    $outputText = ($output | ForEach-Object { [string]$_ }) -join "`n"
    if ($exitCode -ne 0) {
        $safeOutput = ConvertTo-CmrSafeMessage -Message $outputText
        throw "CMR CLI command '$($Arguments[0])' failed with exit code $exitCode. $safeOutput"
    }
    return $outputText
}

function Invoke-CmrGitCommand {
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [string]$WorkingDirectory,

        [Parameter(Mandatory)]
        [string[]]$Arguments,

        [string]$GitAuthorizationUrl,

        [string]$AccessToken
    )

    $git = Get-Command git -ErrorAction Stop
    $gitArguments = @('-C', $WorkingDirectory) + $Arguments
    $authorizationKeyName = $null
    $authorizationValueName = $null
    $previousValues = @{}
    $exitCode = 0
    $output = @()
    $oldErrorActionPreference = $ErrorActionPreference

    if (-not [string]::IsNullOrWhiteSpace($GitAuthorizationUrl)) {
        Assert-CmrManagedGitUrl -Url $GitAuthorizationUrl
        if ([string]::IsNullOrWhiteSpace($AccessToken)) {
            throw 'An access token is required when pushing to a CMR managed Git repository.'
        }
        $existingCount = 0
        if (-not [string]::IsNullOrWhiteSpace($env:GIT_CONFIG_COUNT) -and
            -not [int]::TryParse($env:GIT_CONFIG_COUNT, [ref]$existingCount)) {
            throw 'GIT_CONFIG_COUNT is invalid; cannot add the CMR managed Git authorization header.'
        }
        $authorizationKeyName = "GIT_CONFIG_KEY_$existingCount"
        $authorizationValueName = "GIT_CONFIG_VALUE_$existingCount"
        foreach ($name in @('GIT_CONFIG_COUNT', $authorizationKeyName, $authorizationValueName)) {
            $previousValues[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        [Environment]::SetEnvironmentVariable('GIT_CONFIG_COUNT', [string]($existingCount + 1), 'Process')
        [Environment]::SetEnvironmentVariable($authorizationKeyName, "http.$GitAuthorizationUrl.extraheader", 'Process')
        [Environment]::SetEnvironmentVariable($authorizationValueName, "AUTHORIZATION: bearer $AccessToken", 'Process')
    }

    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& $git.Source @gitArguments 2>&1)
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $oldErrorActionPreference
        foreach ($name in $previousValues.Keys) {
            [Environment]::SetEnvironmentVariable($name, $previousValues[$name], 'Process')
        }
    }

    if ($exitCode -ne 0) {
        $safeOutput = ConvertTo-CmrSafeMessage -Message (($output | ForEach-Object { [string]$_ }) -join "`n")
        throw "CMR Git command '$($Arguments[0])' failed with exit code $exitCode. $safeOutput"
    }
    return @($output | ForEach-Object { [string]$_ })
}

function Resolve-CmrEnvironmentId {
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$EnvironmentContext,

        [switch]$RequireEnvironmentVariable
    )

    if (-not [string]::IsNullOrWhiteSpace([string]$EnvironmentContext['EnvironmentId'])) {
        return [string]$EnvironmentContext['EnvironmentId']
    }
    if ($RequireEnvironmentVariable) {
        if ([string]::IsNullOrWhiteSpace($env:POWER_PLATFORM_ENVIRONMENT_ID)) {
            throw 'POWER_PLATFORM_ENVIRONMENT_ID is required to resolve the CMR environment when DATAVERSE_URL is not set (for example when requiresDataverse is $false).'
        }
        $environmentId = $env:POWER_PLATFORM_ENVIRONMENT_ID.Trim()
        $null = Get-CmrEnvironmentApiBaseUrl -EnvironmentId $environmentId
        $EnvironmentContext['EnvironmentId'] = $environmentId
        return $environmentId
    }
    if ([string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
        throw 'DATAVERSE_URL is required to resolve the CMR environment when requiresDataverse is $true.'
    }

    $whoAmI = Get-DataverseWhoAmI
    $organizationId = [string]$whoAmI.OrganizationId
    if ([string]::IsNullOrWhiteSpace($organizationId)) {
        throw 'Dataverse WhoAmI returned no organization ID; cannot resolve the CMR environment.'
    }
    $accessToken = Get-PowerPlatformApiAccessToken
    $EnvironmentContext['EnvironmentId'] = Resolve-PowerPlatformEnvironmentId -OrganizationId $organizationId -AccessToken $accessToken
    return [string]$EnvironmentContext['EnvironmentId']
}

function Get-CmrPlatformManagedRepoType {
    param([string]$RepoType)

    $normalized = ($RepoType -replace '[^a-z]', '').ToLowerInvariant()
    return $normalized -in @('native', 'platformmanagedgitrepository')
}

function Get-CmrNoRepositoryType {
    param([string]$RepoType)

    $normalized = ($RepoType -replace '[^a-z]', '').ToLowerInvariant()
    return $normalized -in @('none', 'externallyprovidedbuild', 'externallyprovidedbuildnosource')
}

function Get-CmrSourceApp {
    <#
    .SYNOPSIS
        Finds the single source CMR app matching a configured display-name pattern.
    .DESCRIPTION
        Lists apps visible in the connected development environment and matches each
        displayName using the configured case-insensitive regular expression. Zero or
        multiple matches fail rather than guessing which app or environment copy is the
        source. Returns the platform app ID and app info for the matched app.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [string]$AppKey,

        [Parameter(Mandatory)]
        [string]$NamePattern
    )

    $regex = [regex]::new($NamePattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    $sourceMatches = @(Get-CmrApiAppList -EnvironmentId $EnvironmentId | Where-Object {
            $_ -is [System.Collections.IDictionary] -and $regex.IsMatch([string]$_['displayName'])
        })
    if ($sourceMatches.Count -eq 0) {
        throw "No CMR source app for '$AppKey' matches sourceNamePattern '$NamePattern' in environment '$EnvironmentId'."
    }
    if ($sourceMatches.Count -gt 1) {
        $matchLabels = @($sourceMatches | ForEach-Object {
                $matchedName = [string]$_['displayName']
                if ($matchedName) { "'$matchedName' ($([string]$_['id']))" } else { [string]$_['id'] }
            })
        throw "Multiple CMR source apps for '$AppKey' match sourceNamePattern '$NamePattern' in environment '$EnvironmentId': $($matchLabels -join ', ')."
    }

    $sourceAppId = [string]$sourceMatches[0]['id']
    $parsedAppId = [guid]::Empty
    if (-not [guid]::TryParse($sourceAppId, [ref]$parsedAppId) -or $parsedAppId -eq [guid]::Empty) {
        throw "CMR app list returned an invalid source app identifier for '$AppKey'."
    }
    $parsedSourceAppId = $parsedAppId.ToString()
    $appInfo = Get-CmrApiAppInfo -EnvironmentId $EnvironmentId -AppId $parsedSourceAppId
    return [pscustomobject]@{
        AppId = $parsedSourceAppId
        Info  = $appInfo
    }
}

function Export-CmrApp {
    <#
    .SYNOPSIS
        Synchronizes configured platform-managed CMR projects into the source tree.
    .DESCRIPTION
        Resolves each configured source app by matching its sourceNamePattern against
        display names in the connected DEV environment. The stable app key selects the
        repository path, so different DEV environments may contain different source app
        IDs for the same logical app.
    #>
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config,

        [Parameter(Mandatory)]
        [string]$SourceDirectory
    )

    $entries = @(Get-CmrAppEntry -Config $Config -BaseDirectory $SourceDirectory -AllowMissingProject)
    if ($entries.Count -eq 0) {
        return
    }
    $Config['cmrCliVersion'] = Resolve-CmrCliVersion -VersionSpecifier ([string]$Config.cmrCliVersion) -NodeVersion ([string]$Config.cmrNodeVersion)
    $environmentContext = @{}
    $targetNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $requiresDataverse = Test-AlmRequiresDataverse -Config $Config
    $resolvedSources = [System.Collections.Generic.List[object]]::new()

    foreach ($entry in $entries) {
        $localConfigPath = Join-Path $entry.AppPath 'ms.config.json'
        if (
            (Test-Path -LiteralPath $entry.AppPath -PathType Container) -and
            -not (Test-Path -LiteralPath $localConfigPath -PathType Leaf) -and
            @(Get-ChildItem -LiteralPath $entry.AppPath -Force).Count -gt 0
        ) {
            throw "CMR app path '$($entry.RelativePath)' contains files but no ms.config.json."
        }

        $sourceEnvironmentId = Resolve-CmrEnvironmentId -EnvironmentContext $environmentContext -RequireEnvironmentVariable:(-not $requiresDataverse)
        $sourceApp = Get-CmrSourceApp -EnvironmentId $sourceEnvironmentId -AppKey $entry.Key -NamePattern $entry.SourceNamePattern
        $sourceAppId = $sourceApp.AppId
        $appInfo = $sourceApp.Info
        if (-not (Get-CmrPlatformManagedRepoType -RepoType ([string]$appInfo['repoType']))) {
            throw "CMR app '$($entry.RelativePath)' is not bound to a platform-managed Git repository."
        }

        $targetDisplayName = if ([string]::IsNullOrWhiteSpace($entry.DisplayName)) {
            "$([string]$appInfo['displayName']) (ALM4Dataverse)"
        }
        else {
            $entry.DisplayName
        }
        if ([string]::IsNullOrWhiteSpace($targetDisplayName) -or -not $targetNames.Add($targetDisplayName)) {
            throw "CMR apps must have unique non-empty displayName values; '$targetDisplayName' is duplicated or empty."
        }

        $cloneUrl = [string]$appInfo['cloneUrl']
        Assert-CmrManagedGitUrl -Url $cloneUrl
        $resolvedSources.Add([pscustomobject]@{
                Entry            = $entry
                AppId            = $sourceAppId
                Info             = $appInfo
                TargetDisplayName = $targetDisplayName
                CloneUrl         = $cloneUrl
            })
    }

    foreach ($resolved in $resolvedSources) {
        $entry = $resolved.Entry
        $sourceAppId = $resolved.AppId
        $appInfo = $resolved.Info
        $targetDisplayName = $resolved.TargetDisplayName
        $cloneUrl = $resolved.CloneUrl
        $parentDirectory = Split-Path -Parent $entry.AppPath
        New-Item -ItemType Directory -Path $parentDirectory -Force | Out-Null
        $stagingPath = Join-Path $parentDirectory ".cmr-export-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory -Path $stagingPath | Out-Null
        $backupPath = $null
        try {
            Copy-CmrManagedRepository -CloneUrl $cloneUrl -DestinationPath $stagingPath

            $clonedConfigPath = Join-Path $stagingPath 'ms.config.json'
            if (-not (Test-Path -LiteralPath $clonedConfigPath -PathType Leaf)) {
                throw "CMR cloned source for '$($entry.RelativePath)' does not contain ms.config.json."
            }
            $clonedConfig = Get-Content -LiteralPath $clonedConfigPath -Raw | ConvertFrom-Json -AsHashtable
            if ([string]$clonedConfig['appId'] -ne $sourceAppId -or [string]$clonedConfig['repoType'] -ne 'native') {
                throw "CMR cloned a different app or repository type for '$($entry.RelativePath)'."
            }

            $gitMetadataPath = Join-Path $stagingPath '.git'
            if (Test-Path -LiteralPath $gitMetadataPath) {
                Remove-Item -LiteralPath $gitMetadataPath -Recurse -Force
            }
            if (Test-Path -LiteralPath $entry.AppPath -PathType Container) {
                $backupPath = "$($entry.AppPath).cmr-backup-$([guid]::NewGuid().ToString('N'))"
                Move-Item -LiteralPath $entry.AppPath -Destination $backupPath
            }
            try {
                Move-Item -LiteralPath $stagingPath -Destination $entry.AppPath
            }
            catch {
                if ($backupPath -and (Test-Path -LiteralPath $backupPath -PathType Container)) {
                    Move-Item -LiteralPath $backupPath -Destination $entry.AppPath
                    $backupPath = $null
                }
                throw
            }
            if ($backupPath -and (Test-Path -LiteralPath $backupPath -PathType Container)) {
                Remove-Item -LiteralPath $backupPath -Recurse -Force
                $backupPath = $null
            }

            Write-Host "Exported CMR app source to '$($entry.RelativePath)' for display name template '$targetDisplayName'."
        }
        finally {
            if (Test-Path -LiteralPath $stagingPath -PathType Container) {
                Remove-Item -LiteralPath $stagingPath -Recurse -Force
            }
            if ($backupPath -and (Test-Path -LiteralPath $backupPath -PathType Container)) {
                if (-not (Test-Path -LiteralPath $entry.AppPath -PathType Container)) {
                    Move-Item -LiteralPath $backupPath -Destination $entry.AppPath
                }
                else {
                    Remove-Item -LiteralPath $backupPath -Recurse -Force
                }
            }
        }
    }
}

function Copy-CmrBuildOutput {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Definition,

        [Parameter(Mandatory)]
        [string]$ArtifactStagingDirectory
    )

    $buildRoot = Get-CodeAppBuildRoot -CodeAppPath $Definition.AppPath -BuildPath $Definition.BuildPath
    $entryPoint = [System.IO.Path]::GetFullPath((Join-Path $buildRoot $Definition.BuildEntryPoint))
    $buildPrefix = $buildRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) +
        [System.IO.Path]::DirectorySeparatorChar
    if ([System.IO.Path]::IsPathRooted($Definition.BuildEntryPoint) -or
        $Definition.BuildEntryPoint -split '[/\\]' -contains '..' -or
        -not $entryPoint.StartsWith($buildPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or
        -not (Test-Path -LiteralPath $entryPoint -PathType Leaf)) {
        throw "CMR app '$($Definition.RelativePath)' did not produce its configured build entry point."
    }

    $builtFiles = @(Get-ChildItem -LiteralPath $buildRoot -Recurse -Force)
    foreach ($item in $builtFiles) {
        if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "CMR app '$($Definition.RelativePath)' build output contains a linked path."
        }
    }

    if ($Definition.DeploymentMode -eq 'artifact') {
        foreach ($configurationFile in @($Definition.ConfigurationFiles)) {
            $builtConfigurationPath = Join-Path $buildRoot ([string]$configurationFile['buildPath'])
            $builtConfigurationPath = Assert-CodeAppPathHasNoReparsePoint `
                -BaseDirectory $buildRoot `
                -Path $builtConfigurationPath `
                -PathLabel "CMR app '$($Definition.RelativePath)' configuration file"
            if (-not (Test-Path -LiteralPath $builtConfigurationPath -PathType Leaf)) {
                throw "CMR app '$($Definition.RelativePath)' configurationFiles build path '$($configurationFile['buildPath'])' does not exist in the build output. Correct cmrApps configurationFiles or the app build."
            }
        }
    }

    $destinationRoot = Join-Path $ArtifactStagingDirectory $Definition.RelativePath
    if (Test-Path -LiteralPath $destinationRoot) {
        Remove-Item -LiteralPath $destinationRoot -Recurse -Force
    }
    $destinationBuildRoot = Join-Path $destinationRoot $Definition.BuildPath
    New-Item -ItemType Directory -Path $destinationBuildRoot -Force | Out-Null
    foreach ($item in (Get-ChildItem -LiteralPath $buildRoot -Force)) {
        Copy-Item -LiteralPath $item.FullName -Destination $destinationBuildRoot -Recurse -Force
    }

    $manifest = [ordered]@{
        schemaVersion = 4
        schema = $Definition.Schema
        targetDisplayName = $Definition.TargetDisplayName
        deploymentMode = $Definition.DeploymentMode
        buildPath = $Definition.BuildPath
        buildCommand = $Definition.BuildCommand
        buildEntryPoint = $Definition.BuildEntryPoint
        cloud = $Definition.Cloud
        version = $Definition.Version
        iconPath = $Definition.IconPath
        appSettings = $Definition.AppSettings
        appSettingsOverrides = $Definition.AppSettingsOverrides
        connectionReferenceOverrides = $Definition.ConnectionReferenceOverrides
        configurationFiles = @($Definition.ConfigurationFiles | ForEach-Object {
                [ordered]@{
                    path = [string]$_['path']
                    buildPath = [string]$_['buildPath']
                }
            })
        connectionReferences = @($Definition.ConnectionReferences | ForEach-Object {
                [ordered]@{
                    name = $_.ConnectionReferenceName
                    connectorId = $_.ConnectorId
                    usedSharedConnection = $_.UsedSharedConnection
                    connectionReference = $_.ConnectionReference
                }
            })
    }
    $manifestPath = Join-Path $destinationRoot $script:CmrArtifactManifestFileName
    $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath -Encoding utf8

    if ($Definition.DeploymentMode -eq 'source') {
        Copy-CmrSourceCode -Definition $Definition -DestinationRoot $destinationRoot
    }
}

function Copy-CmrSourceCode {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Definition,

        [Parameter(Mandatory)]
        [string]$DestinationRoot
    )

    $sourceRoot = Join-Path $DestinationRoot 'source'
    New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null
    $projectRoot = [System.IO.Path]::GetFullPath($Definition.AppPath)
    $buildRoot = [System.IO.Path]::GetFullPath($Definition.BuildRoot)
    $buildPrefix = $buildRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) +
        [System.IO.Path]::DirectorySeparatorChar
    $copiedFileCount = 0

    foreach ($item in (Get-ChildItem -LiteralPath $projectRoot -Recurse -Force)) {
        $relativePath = [System.IO.Path]::GetRelativePath($projectRoot, $item.FullName)
        $segments = $relativePath -split '[/\\]'
        if ($segments -contains '.git' -or $segments -contains 'node_modules') {
            continue
        }
        if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "CMR app '$($Definition.RelativePath)' source contains a linked or reparse path '$($item.FullName)'."
        }
        if ($item.PSIsContainer) {
            continue
        }
        if ($relativePath -ieq 'ms.config.json') {
            continue
        }

        $filePath = [System.IO.Path]::GetFullPath($item.FullName)
        if ($filePath.StartsWith($buildPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or
            $filePath.Equals($buildRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }
        if (Test-CodeAppRuntimeFileName -Name ([System.IO.Path]::GetFileName($relativePath))) {
            throw "CMR app '$($Definition.RelativePath)' source contains an unsafe file '$relativePath'."
        }

        $destinationPath = Join-Path $sourceRoot $relativePath
        $destinationDirectory = Split-Path -Parent $destinationPath
        New-Item -ItemType Directory -Path $destinationDirectory -Force | Out-Null
        Copy-Item -LiteralPath $item.FullName -Destination $destinationPath -Force
        $copiedFileCount++
    }

    if ($copiedFileCount -eq 0) {
        throw "CMR app '$($Definition.RelativePath)' contains no source files to stage."
    }
}

function Invoke-CmrNpmCommand {
    param(
        [Parameter(Mandatory)]
        [string]$WorkingDirectory,

        [Parameter(Mandatory)]
        [string]$NodeVersion,

        [Parameter(Mandatory)]
        [string[]]$Arguments
    )

    $runtime = Get-CmrNodeRuntime -VersionSpecifier $NodeVersion
    $oldPath = $env:PATH
    $pathSeparator = [System.IO.Path]::PathSeparator
    $env:PATH = "$($runtime.NodeDirectory)$pathSeparator$oldPath"
    Push-Location -LiteralPath $WorkingDirectory
    try {
        Invoke-CheckedNativeCommand -Command $runtime.NpmPath -Arguments $Arguments
    }
    finally {
        Pop-Location
        $env:PATH = $oldPath
    }
}

function Build-CmrApp {
    <#
    .SYNOPSIS
        Builds configured CMR apps and stages only client assets and safe metadata.
    #>
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config,

        [Parameter(Mandatory)]
        [string]$SourceDirectory,

        [Parameter(Mandatory)]
        [string]$ArtifactStagingDirectory
    )

    $entries = @(Get-CmrAppEntry -Config $Config -BaseDirectory $SourceDirectory)
    if ($entries.Count -gt 0) {
        $Config['cmrCliVersion'] = Resolve-CmrCliVersion -VersionSpecifier ([string]$Config.cmrCliVersion) -NodeVersion ([string]$Config.cmrNodeVersion)
    }
    $definitions = @($entries | ForEach-Object { Get-CmrAppDefinition -Entry $_ -Cloud ([string]$Config['cloud']) })
    $targetNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($definition in $definitions) {
        if (-not $targetNames.Add($definition.TargetDisplayName)) {
            throw "Duplicate CMR display name '$($definition.TargetDisplayName)'."
        }

        $packageJsonPath = Join-Path $definition.AppPath 'package.json'
        $lockPath = Join-Path $definition.AppPath 'package-lock.json'
        $shrinkwrapPath = Join-Path $definition.AppPath 'npm-shrinkwrap.json'
        if (-not (Test-Path -LiteralPath $packageJsonPath -PathType Leaf)) {
            throw "CMR app '$($definition.RelativePath)' must contain package.json."
        }
        if (-not (Test-Path -LiteralPath $lockPath -PathType Leaf) -and
            -not (Test-Path -LiteralPath $shrinkwrapPath -PathType Leaf)) {
            throw "CMR app '$($definition.RelativePath)' must contain package-lock.json or npm-shrinkwrap.json."
        }
    }
    foreach ($definition in $definitions) {
        Start-AlmCiGroup "Building CMR app: $($definition.RelativePath)"
        Invoke-CmrNpmCommand `
            -WorkingDirectory $definition.AppPath `
            -NodeVersion ([string]$Config.cmrNodeVersion) `
            -Arguments @('ci')
        $null = Invoke-CmrCli `
            -Arguments @('app', 'pack', '--non-interactive', '--json') `
            -WorkingDirectory $definition.AppPath `
            -CliVersion ([string]$Config.cmrCliVersion) `
            -NodeVersion ([string]$Config.cmrNodeVersion)
        Copy-CmrBuildOutput -Definition $definition -ArtifactStagingDirectory $ArtifactStagingDirectory
        Stop-AlmCiGroup
    }
}

function Assert-CmrAllowedActionList {
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][string]$Context
    )

    if ($Value -is [string] -or $Value -isnot [System.Collections.IList] -or $Value.Count -eq 0 -or
        @($Value | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
        throw "$Context must declare allowedActions as a non-empty array of action names."
    }
}

function Assert-CmrConnectionReference {
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Reference,
        [Parameter(Mandatory)][string]$Context
    )

    $connectorPath = [string]$Reference['id']
    if ($connectorPath -notmatch '^/providers/Microsoft\.PowerApps/apis/(?<Connector>[A-Za-z0-9][A-Za-z0-9_-]*)$') {
        throw "$Context has an invalid connector identifier."
    }
    if ([string]::IsNullOrWhiteSpace([string]$Reference['displayName'])) {
        throw "$Context has no displayName."
    }
    if ($null -ne $Reference['authenticationType'] -and $Reference['authenticationType'] -isnot [string]) {
        throw "$Context has an invalid authenticationType."
    }
    $dataSources = $Reference['dataSources']
    if ($null -ne $dataSources) {
        if ($dataSources -is [string] -or $dataSources -isnot [System.Collections.IList] -or
            @($dataSources | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
            throw "$Context has invalid dataSources metadata."
        }
    }
    $dataSets = $Reference['dataSets']
    if ($null -ne $dataSets -and $dataSets -isnot [System.Collections.IDictionary]) {
        throw "$Context has invalid dataSets metadata."
    }
    $sharedConnectionId = $Reference['sharedConnectionId']
    if ($null -ne $sharedConnectionId -and $sharedConnectionId -isnot [string]) {
        throw "$Context has an invalid sharedConnectionId."
    }
    if ([string]::IsNullOrWhiteSpace($sharedConnectionId)) {
        return
    }

    $dataSetBindings = [System.Collections.Generic.List[object]]::new()
    if ($dataSets -is [System.Collections.IDictionary]) {
        foreach ($dataSetEntry in $dataSets.GetEnumerator()) {
            $dataSet = $dataSetEntry.Value
            if ($dataSet -isnot [System.Collections.IDictionary]) {
                throw "$Context dataset '$($dataSetEntry.Key)' is invalid."
            }
            if ($null -eq $dataSet['dataSources']) {
                continue
            }
            if ($dataSet['dataSources'] -isnot [System.Collections.IDictionary]) {
                throw "$Context dataset '$($dataSetEntry.Key)' has invalid dataSources."
            }
            foreach ($dataSourceEntry in $dataSet['dataSources'].GetEnumerator()) {
                $dataSetBindings.Add([pscustomobject]@{
                        Dataset     = [string]$dataSetEntry.Key
                        DataSource  = [string]$dataSourceEntry.Key
                        Metadata    = $dataSourceEntry.Value
                    })
            }
        }
    }
    if ($dataSetBindings.Count -gt 0) {
        foreach ($binding in $dataSetBindings) {
            if ($binding.Metadata -isnot [System.Collections.IDictionary]) {
                throw "$Context table '$($binding.DataSource)' has invalid metadata."
            }
            if ($null -eq $binding.Metadata['allowedActions']) {
                throw "$Context uses a shared connection; every table data source must declare allowedActions (get, post, patch, delete)."
            }
            Assert-CmrAllowedActionList -Value $binding.Metadata['allowedActions'] -Context "$Context table '$($binding.DataSource)'"
        }
    }
    else {
        if ($null -eq $Reference['allowedActions']) {
            throw "$Context uses a shared connection and must declare connector-level allowedActions."
        }
        Assert-CmrAllowedActionList -Value $Reference['allowedActions'] -Context $Context
    }
}

function Read-CmrArtifactManifest {
    param([Parameter(Mandatory)][string]$AppArtifactPath)

    $manifestPath = Join-Path $AppArtifactPath $script:CmrArtifactManifestFileName
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw "CMR build metadata was not found at '$manifestPath'. Rebuild the artifact with a current ALM4Dataverse version."
    }
    try {
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "CMR build metadata at '$manifestPath' is invalid JSON. $($_.Exception.Message)"
    }
    if ($manifest -isnot [System.Collections.IDictionary] -or $manifest['schemaVersion'] -ne 4) {
        throw "CMR build metadata at '$manifestPath' has an unsupported schema. Rebuild the artifact with a current ALM4Dataverse version."
    }

    foreach ($field in @('targetDisplayName', 'buildPath', 'buildEntryPoint', 'cloud')) {
        if ([string]::IsNullOrWhiteSpace([string]$manifest[$field])) {
            throw "CMR build metadata at '$manifestPath' is missing '$field'."
        }
    }
    if ([string]::IsNullOrWhiteSpace([string]$manifest['deploymentMode'])) {
        $manifest['deploymentMode'] = 'artifact'
    }
    if ([string]$manifest['deploymentMode'] -notin @('artifact', 'source')) {
        throw "CMR build metadata at '$manifestPath' has an unsupported deploymentMode."
    }
    if ($manifest['deploymentMode'] -eq 'source' -and [string]::IsNullOrWhiteSpace([string]$manifest['buildCommand'])) {
        throw "CMR build metadata at '$manifestPath' is missing 'buildCommand' for source deployment."
    }
    if ([System.IO.Path]::IsPathRooted([string]$manifest['buildPath']) -or
        [string]$manifest['buildPath'] -split '[/\\]' -contains '..') {
        throw "CMR build metadata at '$manifestPath' has an unsafe buildPath."
    }
    if ([System.IO.Path]::IsPathRooted([string]$manifest['buildEntryPoint']) -or
        [string]$manifest['buildEntryPoint'] -split '[/\\]' -contains '..') {
        throw "CMR build metadata at '$manifestPath' has an unsafe buildEntryPoint."
    }
    if ($null -eq $manifest['iconPath']) {
        $manifest['iconPath'] = ''
    }
    elseif ($manifest['iconPath'] -isnot [string]) {
        throw "CMR build metadata at '$manifestPath' has invalid iconPath"
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$manifest['iconPath'])) {
        $manifest['iconPath'] = Assert-CmrRelativePath -Path ([string]$manifest['iconPath']) -Context "CMR build metadata at '$manifestPath' iconPath"
    }
    if ($null -eq $manifest['appSettings']) {
        $manifest['appSettings'] = [ordered]@{}
    }
    elseif ($manifest['appSettings'] -isnot [System.Collections.IDictionary]) {
        throw "CMR build metadata at '$manifestPath' has invalid appSettings. Rebuild the artifact with a current ALM4Dataverse version."
    }
    Assert-CmrPlainDataValue -Value $manifest['appSettings'] -Context "CMR build metadata at '$manifestPath' appSettings"
    if ($null -eq $manifest['appSettingsOverrides']) {
        $manifest['appSettingsOverrides'] = [ordered]@{}
    }
    elseif ($manifest['appSettingsOverrides'] -isnot [System.Collections.IDictionary]) {
        throw "CMR build metadata at '$manifestPath' has invalid appSettingsOverrides. Rebuild the artifact with a current ALM4Dataverse version."
    }
    Assert-CmrPlainDataValue -Value $manifest['appSettingsOverrides'] -Context "CMR build metadata at '$manifestPath' appSettingsOverrides"
    if ($null -eq $manifest['connectionReferenceOverrides']) {
        $manifest['connectionReferenceOverrides'] = [ordered]@{}
    }
    elseif ($manifest['connectionReferenceOverrides'] -isnot [System.Collections.IDictionary]) {
        throw "CMR build metadata at '$manifestPath' has invalid connectionReferenceOverrides. Rebuild the artifact with a current ALM4Dataverse version."
    }
    Assert-CmrPlainDataValue -Value $manifest['connectionReferenceOverrides'] -Context "CMR build metadata at '$manifestPath' connectionReferenceOverrides"
    $manifestConfigurationFiles = $manifest['configurationFiles']
    if ($null -eq $manifestConfigurationFiles) {
        $manifest['configurationFiles'] = @()
    }
    elseif ($manifestConfigurationFiles -isnot [array]) {
        throw "CMR build metadata at '$manifestPath' has invalid configurationFiles. Rebuild the artifact with a current ALM4Dataverse version."
    }
    else {
        $normalizedConfigurationFiles = [System.Collections.Generic.List[object]]::new()
        $seenConfigurationPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $seenConfigurationBuildPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($configurationFile in @($manifestConfigurationFiles)) {
            if ($configurationFile -isnot [System.Collections.IDictionary]) {
                throw "CMR build metadata at '$manifestPath' has an invalid configurationFiles entry. Rebuild the artifact with a current ALM4Dataverse version."
            }
            $configurationPath = Assert-CmrRelativePath -Path ([string]$configurationFile['path']) -Context "CMR build metadata at '$manifestPath' configurationFiles path"
            $configurationBuildPath = Assert-CmrRelativePath -Path ([string]$configurationFile['buildPath']) -Context "CMR build metadata at '$manifestPath' configurationFiles buildPath"
            if (-not $seenConfigurationPaths.Add($configurationPath) -or -not $seenConfigurationBuildPaths.Add($configurationBuildPath)) {
                throw "CMR build metadata at '$manifestPath' has duplicate configurationFiles paths. Rebuild the artifact with a current ALM4Dataverse version."
            }
            $normalizedConfigurationFiles.Add([ordered]@{
                    path      = $configurationPath
                    buildPath = $configurationBuildPath
                })
        }
        $manifest['configurationFiles'] = @($normalizedConfigurationFiles.ToArray())
    }

    $connectionReferences = $manifest['connectionReferences']
    if ($null -eq $connectionReferences) {
        $manifest['connectionReferences'] = @()
    }
    elseif ($connectionReferences -isnot [array]) {
        throw "CMR build metadata at '$manifestPath' has invalid connectionReferences. Rebuild the artifact with a current ALM4Dataverse version."
    }
    $referenceNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $referenceMap = @{}
    foreach ($entry in $manifest['connectionReferences']) {
        if ($entry -isnot [System.Collections.IDictionary]) {
            throw "CMR build metadata at '$manifestPath' has an invalid connection reference. Rebuild the artifact with a current ALM4Dataverse version."
        }
        $referenceName = [string]$entry['name']
        if ([string]::IsNullOrWhiteSpace($referenceName) -or -not $referenceNames.Add($referenceName)) {
            throw "CMR build metadata at '$manifestPath' has an invalid or duplicate connection reference name. Rebuild the artifact with a current ALM4Dataverse version."
        }
        $connectorId = [string]$entry['connectorId']
        if ($connectorId -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]*$') {
            throw "CMR build metadata at '$manifestPath' has an invalid connector identifier. Rebuild the artifact with a current ALM4Dataverse version."
        }
        if ($entry['usedSharedConnection'] -isnot [bool]) {
            throw "CMR build metadata at '$manifestPath' has invalid shared connection metadata. Rebuild the artifact with a current ALM4Dataverse version."
        }
        $reference = $entry['connectionReference']
        if ($reference -isnot [System.Collections.IDictionary]) {
            throw "CMR build metadata at '$manifestPath' has invalid connection reference details. Rebuild the artifact with a current ALM4Dataverse version."
        }
        Assert-CmrConnectionReference -Reference $reference -Context "CMR build metadata connection reference '$referenceName'"
        $metadataConnectorId = [regex]::Match([string]$reference['id'], '/apis/([^/]+)$').Groups[1].Value
        if ($metadataConnectorId -ine $connectorId) {
            throw "CMR build metadata connection reference '$referenceName' does not match its connector identifier. Rebuild the artifact with a current ALM4Dataverse version."
        }
        $referenceMap[$referenceName] = $reference
    }
    try {
        Assert-CmrConnectionReferenceOverride `
            -AppKey 'built artifact' `
            -ConnectionReferences $referenceMap `
            -Overrides $manifest['connectionReferenceOverrides']
    }
    catch {
        throw "CMR build metadata at '$manifestPath' has invalid connectionReferenceOverrides: $($_.Exception.Message)"
    }

    return $manifest
}

function Get-CmrTargetApp {
    param(
        [Parameter(Mandatory)]
        [string]$TargetDisplayName,

        [Parameter(Mandatory)]
        [string]$DeploymentMode,

        [Parameter(Mandatory)]
        [string]$EnvironmentId
    )

    $listPermission = if ($DeploymentMode -eq 'artifact') {
        'Repositories.MicrosoftApps.Play.Read'
    }
    else {
        'Repositories.Repositories.Write'
    }
    $appList = @(Get-CmrApiAppList -EnvironmentId $EnvironmentId -Permission $listPermission)
    $appMatches = @($appList | Where-Object {
            $_ -is [System.Collections.IDictionary] -and [string]$_['displayName'] -ieq $TargetDisplayName
        })
    if ($appMatches.Count -gt 1) {
        throw "Multiple CMR apps named '$TargetDisplayName' exist in the target environment."
    }
    if ($appMatches.Count -eq 0) {
        return $null
    }

    $appId = [string]$appMatches[0]['id']
    $parsedAppId = [guid]::Empty
    if (-not [guid]::TryParse($appId, [ref]$parsedAppId) -or $parsedAppId -eq [guid]::Empty) {
        throw "CMR app list returned an invalid app identifier for '$TargetDisplayName'."
    }
    $appInfo = Get-CmrApiAppInfo -EnvironmentId $EnvironmentId -AppId $parsedAppId.ToString()
    $targetRepoType = [string]$appInfo['repoType']
    if ($DeploymentMode -eq 'source' -and -not (Get-CmrPlatformManagedRepoType -RepoType $targetRepoType)) {
        throw "CMR target app '$TargetDisplayName' must use a platform-managed repository for source deployment."
    }
    if ($DeploymentMode -eq 'artifact' -and -not (Get-CmrNoRepositoryType -RepoType $targetRepoType)) {
        throw "CMR target app '$TargetDisplayName' must be an externally provided build app with no source repository."
    }
    if ([string]$appInfo['environmentId'] -ine $EnvironmentId) {
        throw "CMR target app '$TargetDisplayName' belongs to a different environment."
    }

    [pscustomobject]@{
        AppId         = $parsedAppId.ToString()
        DisplayName   = [string]$appInfo['displayName']
        RepoType      = $targetRepoType
        CloneUrl      = [string]$appInfo['cloneUrl']
        ProjectId     = [string]$appInfo['projectId']
        RepositoryId  = [string]$appInfo['repositoryId']
    }
}

function Get-CmrConnectionReferenceVariableName {
    <#
    .SYNOPSIS
        Builds the one provider variable name for an app's CMR connection references.
    .DESCRIPTION
        Uses the CMR_CONNECTION_REF_ prefix followed by the configured app key.
        Characters other than letters, digits and underscores are replaced with
        underscores so the result is valid in provider variables and secrets.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$AppKey
    )

    return Get-AlmCmrConnectionReferenceVariableName -AppKey $AppKey
}

function Get-CmrConnectionReferenceMap {
    <#
    .SYNOPSIS
        Reads target connection IDs for one configured CMR app key.
    .DESCRIPTION
        Each app uses one provider variable named by Get-CmrConnectionReferenceVariableName
        (CMR_CONNECTION_REF_<app-key>) containing a JSON object that maps connection
        reference names to target connection IDs. Matching is case-insensitive and
        errors avoid logging supplied values.
    #>
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)]
        [Alias('AppId')]
        [string]$Key
    )

    $connectionIds = @{}
    $variableName = Get-CmrConnectionReferenceVariableName -AppKey $Key
    $json = $null
    foreach ($item in Get-ChildItem Env:) {
        if ([string]$item.Name -ieq $variableName) {
            $json = [string]$item.Value
            break
        }
    }
    if ([string]::IsNullOrWhiteSpace($json)) {
        return $connectionIds
    }
    $parsed = ConvertFrom-AlmCmrConnectionReferenceMap -VariableName $variableName -Text $json
    if ($parsed.Issues.Count -gt 0) {
        throw [string]$parsed.Issues[0]
    }
    return $parsed.Map
}

function Get-CmrAppRoleAssignmentPlan {
    <#
    .SYNOPSIS
        Builds desired role assignments from cmrApps config.
    .DESCRIPTION
        Each cmrApps roleAssignments rule supplies static principals and/or $(ENV_VAR)
        placeholders for one actual platform role. Roles whose names start with
        MicrosoftApp target the app; roles whose names start with Repository target
        the app's managed Git repository (source deployment only). The configured
        environment variables are resolved here at deployment time; a missing
        variable fails, while an existing empty variable contributes no principals.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [Alias('AppId')]
        [string]$AppKey,

        [Parameter(Mandatory)]
        [ValidateSet('artifact', 'source')]
        [string]$DeploymentMode,

        [Parameter()]
        [AllowNull()]
        [object[]]$RoleAssignmentRules = @(),

        [Parameter()]
        [string]$LiquidVersion = '2.3.260'
    )

    $rules = @(@($RoleAssignmentRules) | Where-Object { $null -ne $_ })
    $appPlan = [ordered]@{}
    $repositoryPlan = [ordered]@{}
    $configuredRoles = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($rule in $rules) {
        $roleValue = if ($rule -is [System.Collections.IDictionary]) { $rule['role'] } else { $rule.Role }
        $principalsValue = if ($rule -is [System.Collections.IDictionary]) { $rule['principals'] } else { $rule.Principals }
        $role = ([string]$roleValue).Trim()
        if ([string]::IsNullOrWhiteSpace($role) -or $role -notmatch '^(?:MicrosoftApp|Repository)[A-Za-z0-9]+$') {
            throw "cmrApps roleAssignments rule for app '$AppKey' must specify an actual platform role name such as MicrosoftAppReader, MicrosoftAppContributor or RepositoryContributor."
        }
        if (-not $configuredRoles.Add($role)) {
            throw "cmrApps roleAssignments for app '$AppKey' configures role '$role' more than once."
        }

        if ($role -like 'Repository*') {
            if ($DeploymentMode -ne 'source') {
                throw "cmrApps roleAssignments configures repository role '$role' for app '$AppKey', but repository roles apply only to source deployment mode."
            }
            $targetPlan = $repositoryPlan
        }
        else {
            $targetPlan = $appPlan
        }

        $resolvedValue = Resolve-ConfiguredSettingValue `
            -Value $principalsValue `
            -SettingMapName 'cmrApps' `
            -SettingName "roleAssignments for app '$AppKey' role '$role'" `
            -LiquidVersion $LiquidVersion
        $resolvedStrings = if ($resolvedValue -is [string]) {
            @($resolvedValue)
        }
        elseif ($null -ne $resolvedValue -and $resolvedValue -is [System.Collections.IEnumerable] -and $resolvedValue -isnot [System.Collections.IDictionary]) {
            @($resolvedValue)
        }
        else {
            throw "cmrApps roleAssignments principals for role '$role' on app '$AppKey' must resolve to a string or an array of strings."
        }

        $entries = [System.Collections.Generic.List[object]]::new()
        $seenPrincipals = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($resolvedString in $resolvedStrings) {
            if ($resolvedString -isnot [string]) {
                throw "cmrApps roleAssignments principals for role '$role' on app '$AppKey' must resolve to strings."
            }
            foreach ($token in ($resolvedString -split '[,;\r\n]+')) {
                $principalText = $token.Trim()
                if ([string]::IsNullOrWhiteSpace($principalText)) {
                    continue
                }
                $isObjectId = $principalText -match '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
                $isEmail = (-not $isObjectId) -and $principalText -match '^[^@\s,;]+@[^@\s,;]+$' -and $principalText -notmatch '[\x00-\x1f\x7f]'
                if (-not $isObjectId -and -not $isEmail) {
                    throw "CMR role assignment principal for role '$role' on app '$AppKey' must be an email address or Entra object ID."
                }
                if (-not $seenPrincipals.Add($principalText)) {
                    continue
                }
                if ($isObjectId) {
                    $principal = [ordered]@{ id = $principalText }
                    $objectId = $principalText
                    $email = $null
                }
                else {
                    $principal = [ordered]@{ email = $principalText }
                    $objectId = $null
                    $email = $principalText
                }
                $entries.Add([pscustomobject]@{
                        Input     = $principalText
                        ObjectId  = $objectId
                        Email     = $email
                        Principal = $principal
                    })
            }
        }
        $targetPlan[$role] = @($entries.ToArray())
    }

    return [pscustomobject]@{
        App        = $appPlan
        Repository = $repositoryPlan
    }
}

function Get-CmrTargetProjectConfig {
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Manifest,

        [Parameter(Mandatory)]
        [string]$TargetDisplayName,

        [Parameter(Mandatory)]
        [string]$AppId,

        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [string]$DeploymentMode,

        [Parameter()]
        [System.Collections.IDictionary]$ConnectionReferenceOverrides = @{},

        [Parameter()]
        [System.Collections.IDictionary]$ConnectionReferenceMetadataOverrides = @{},

        [Parameter()]
        [System.Collections.IDictionary]$AppSettingsOverrides = @{},

        [Parameter()]
        [string]$AppKey = 'built artifact'
    )

    $projectConfig = [ordered]@{}
    if (-not [string]::IsNullOrWhiteSpace([string]$Manifest['schema'])) {
        $projectConfig['$schema'] = [string]$Manifest['schema']
    }
    $projectConfig['appDisplayName'] = $TargetDisplayName
    $projectConfig['appId'] = $AppId
    $buildCommand = if ([string]::IsNullOrWhiteSpace([string]$Manifest['buildCommand'])) { 'npm run build' } else { [string]$Manifest['buildCommand'] }
    $projectConfig['buildCommand'] = $buildCommand
    $projectConfig['buildEntryPoint'] = [string]$Manifest['buildEntryPoint']
    $projectConfig['buildPath'] = [string]$Manifest['buildPath']
    $projectConfig['cloud'] = [string]$Manifest['cloud']
    $projectConfig['environmentId'] = $EnvironmentId
    $projectConfig['repoType'] = if ($DeploymentMode -eq 'source') { 'native' } else { 'none' }
    $projectVersion = [string]$Manifest['version']
    $projectConfig['version'] = if ([string]::IsNullOrWhiteSpace($projectVersion)) { '0.0' } else { $projectVersion }
    if (-not [string]::IsNullOrWhiteSpace([string]$Manifest['iconPath'])) {
        $projectConfig['iconPath'] = Assert-CmrRelativePath -Path ([string]$Manifest['iconPath']) -Context "CMR build metadata iconPath for app '$AppKey'"
    }

    $projectAppSettings = Merge-CmrAppSetting -Base $Manifest['appSettings'] -Override @{}
    if ($null -ne $AppSettingsOverrides -and $AppSettingsOverrides.Count -gt 0) {
        $projectAppSettings = Merge-CmrAppSetting -Base $projectAppSettings -Override $AppSettingsOverrides
    }
    if ($projectAppSettings.Count -gt 0) {
        $projectConfig['appSettings'] = $projectAppSettings
    }

    $metadataOverridesByReference = @{}
    if ($null -ne $ConnectionReferenceMetadataOverrides) {
        foreach ($overrideKey in @($ConnectionReferenceMetadataOverrides.Keys)) {
            $overrideName = [string]$overrideKey
            if ([string]::IsNullOrWhiteSpace($overrideName)) {
                throw "cmrApps connectionReferenceOverrides for app '$AppKey' contains an empty connection reference name."
            }
            if ($null -ne (Find-CmrDictionaryKey -Dictionary $metadataOverridesByReference -Name $overrideName)) {
                throw "cmrApps connectionReferenceOverrides for app '$AppKey' configures connection reference '$overrideName' more than once."
            }
            $overrideValue = $ConnectionReferenceMetadataOverrides[$overrideKey]
            if ($overrideValue -isnot [System.Collections.IDictionary]) {
                throw "cmrApps connectionReferenceOverrides for app '$AppKey' reference '$overrideName' must be a hashtable."
            }
            $metadataOverridesByReference[$overrideName] = $overrideValue
        }
    }
    $usedMetadataOverrides = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    $connectionReferences = [ordered]@{}
    foreach ($entry in @($Manifest['connectionReferences'])) {
        if ($entry -isnot [System.Collections.IDictionary]) {
            throw 'CMR build metadata contains an invalid connection reference.'
        }
        $referenceName = [string]$entry['name']
        $reference = Copy-CmrJsonValue -Value $entry['connectionReference']
        if ($reference -isnot [System.Collections.IDictionary]) {
            throw "CMR build metadata connection reference '$referenceName' has invalid details."
        }
        foreach ($key in @($reference.Keys)) {
            if ([string]$key -ieq 'sharedConnectionId') {
                $reference.Remove($key)
            }
        }

        $usesSharedConnection = $entry['usedSharedConnection'] -is [bool] -and $entry['usedSharedConnection']
        $hasTargetConnectionId = $ConnectionReferenceOverrides.Contains($referenceName)
        if ($usesSharedConnection) {
            if (-not $hasTargetConnectionId) {
                throw "CMR connection reference '$referenceName' uses a shared connection in the source app but no target connection ID is configured. Set the CMR_CONNECTION_REF_<app-key> variable for the target environment with a JSON object keyed by connection reference name."
            }
            $connectionId = $ConnectionReferenceOverrides[$referenceName]
            if ($connectionId -isnot [string] -or [string]::IsNullOrWhiteSpace($connectionId)) {
                throw "CMR connection ID for reference '$referenceName' must be a non-empty string in the CMR_CONNECTION_REF_<app-key> JSON object."
            }
            $reference['sharedConnectionId'] = $connectionId.Trim()
        }
        elseif ($hasTargetConnectionId) {
            throw "The CMR_CONNECTION_REF_<app-key> variable configures a connection ID for '$referenceName', but the source app does not use a shared connection for that reference."
        }

        $metadataOverrideKey = Find-CmrDictionaryKey -Dictionary $metadataOverridesByReference -Name $referenceName
        if ($null -ne $metadataOverrideKey) {
            $null = $usedMetadataOverrides.Add($metadataOverrideKey)
            $reference = Merge-CmrConnectionReferenceOverride `
                -AppKey $AppKey `
                -ReferenceName $referenceName `
                -Reference $reference `
                -Override $metadataOverridesByReference[$metadataOverrideKey]
        }
        Assert-CmrConnectionReference -Reference $reference -Context "CMR target connection reference '$referenceName'"
        $connectionReferences[$referenceName] = $reference
    }
    foreach ($metadataOverrideName in @($metadataOverridesByReference.Keys)) {
        if (-not $usedMetadataOverrides.Contains($metadataOverrideName)) {
            throw "cmrApps connectionReferenceOverrides for app '$AppKey' references connection reference '$metadataOverrideName', which is not present in the built artifact. Rebuild the artifact after changing cmrApps."
        }
    }
    $projectConfig['connectionReferences'] = if ($connectionReferences.Count -eq 0) { @{} } else { $connectionReferences }
    return $projectConfig
}

function Get-CmrRoleAssignment {
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [string]$RoleAssignmentsPath,

        [Parameter(Mandatory)]
        [string]$Operation
    )

    $items = [System.Collections.Generic.List[object]]::new()
    $seenLinks = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $path = $RoleAssignmentsPath
    while (-not [string]::IsNullOrWhiteSpace($path)) {
        $page = Invoke-CmrApi `
            -EnvironmentId $EnvironmentId `
            -Method GET `
            -Path $path `
            -Operation $Operation
        if ($page -isnot [System.Collections.IDictionary] -or
            -not $page.Contains('value') -or
            $page['value'] -isnot [System.Collections.IList]) {
            throw "CMR API operation '$Operation' returned an invalid role assignment list."
        }
        foreach ($item in @($page['value'])) {
            if ($item -isnot [System.Collections.IDictionary]) {
                throw "CMR API operation '$Operation' returned an invalid role assignment."
            }
            $items.Add($item)
        }
        $nextLink = ''
        if ($page.Contains('nextLink') -and -not [string]::IsNullOrWhiteSpace([string]$page['nextLink'])) {
            $nextLink = [string]$page['nextLink']
        }
        elseif ($page.Contains('@odata.nextLink') -and -not [string]::IsNullOrWhiteSpace([string]$page['@odata.nextLink'])) {
            $nextLink = [string]$page['@odata.nextLink']
        }
        if ([string]::IsNullOrWhiteSpace($nextLink)) {
            break
        }
        if (-not $seenLinks.Add($nextLink)) {
            throw "CMR API operation '$Operation' returned a repeated pagination link."
        }
        $path = $nextLink
    }
    return $items.ToArray()
}

function Sync-CmrRoleAssignment {
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [string]$ResourcePath,

        [Parameter(Mandatory)]
        [string]$RoleName,

        [Parameter()]
        [object[]]$Principals = @(),

        [Parameter(Mandatory)]
        [string]$Operation
    )

    $desired = [System.Collections.Generic.List[object]]::new()
    $desiredIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $desiredEmails = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($principal in @($Principals)) {
        if ($principal -isnot [pscustomobject]) {
            throw "CMR role assignment plan for '$Operation' contains an invalid principal."
        }
        $objectId = [string]$principal.ObjectId
        $email = [string]$principal.Email
        if (-not [string]::IsNullOrWhiteSpace($objectId)) {
            if ($desiredIds.Add($objectId)) {
                $desired.Add($principal)
            }
        }
        elseif (-not [string]::IsNullOrWhiteSpace($email)) {
            if ($desiredEmails.Add($email)) {
                $desired.Add($principal)
            }
        }
        else {
            throw "CMR role assignment plan for '$Operation' contains a principal without an email or object ID."
        }
    }

    $current = @(Get-CmrRoleAssignment `
            -EnvironmentId $EnvironmentId `
            -RoleAssignmentsPath "$ResourcePath/roleAssignments?api-version=1" `
            -Operation $Operation)
    $put = [System.Collections.Generic.List[object]]::new()
    $delete = [System.Collections.Generic.List[object]]::new()
    $matchedDesired = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($assignment in $current) {
        if ([string]$assignment['roleDefinitionName'] -ne $RoleName) {
            continue
        }
        $assignmentId = [string]$assignment['principalObjectId']
        $assignmentEmail = [string]$assignment['principalEmail']
        if (-not [string]::IsNullOrWhiteSpace($assignmentId) -and $desiredIds.Contains($assignmentId)) {
            $null = $matchedDesired.Add("id:$assignmentId")
            continue
        }
        if (-not [string]::IsNullOrWhiteSpace($assignmentEmail) -and $desiredEmails.Contains($assignmentEmail)) {
            $null = $matchedDesired.Add("email:$assignmentEmail")
            continue
        }
        $delete.Add($assignment)
    }
    foreach ($principal in $desired) {
        $key = if (-not [string]::IsNullOrWhiteSpace([string]$principal.ObjectId)) {
            "id:$([string]$principal.ObjectId)"
        }
        else {
            "email:$([string]$principal.Email)"
        }
        if ($matchedDesired.Contains($key)) {
            continue
        }
        $put.Add([ordered]@{
                name       = [string]$principal.Input
                properties = [ordered]@{
                    roleName  = $RoleName
                    principal = $principal.Principal
                }
            })
    }
    if ($put.Count -eq 0 -and $delete.Count -eq 0) {
        return [pscustomobject]@{ Added = 0; Removed = 0 }
    }

    $body = [ordered]@{}
    if ($put.Count -gt 0) {
        $body['put'] = @($put.ToArray())
    }
    if ($delete.Count -gt 0) {
        $body['delete'] = @($delete.ToArray())
    }
    $null = Invoke-CmrApi `
        -EnvironmentId $EnvironmentId `
        -Method POST `
        -Path "$ResourcePath/modifyRoleAssignments?api-version=1" `
        -Body $body `
        -Operation $Operation
    return [pscustomobject]@{ Added = $put.Count; Removed = $delete.Count }
}

function Invoke-CmrAppRoleAssignment {
    param(
        [Parameter(Mandatory)]
        [string]$EnvironmentId,

        [Parameter(Mandatory)]
        [string]$AppId,

        [Parameter(Mandatory)]
        [string]$DeploymentMode,

        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$RepositoryId,

        [Parameter()]
        [AllowNull()]
        [object]$RoleAssignmentPlan
    )

    if ($null -eq $RoleAssignmentPlan) {
        return [pscustomobject]@{ Added = 0; Removed = 0 }
    }
    $appPlan = if ($RoleAssignmentPlan -is [System.Collections.IDictionary]) { $RoleAssignmentPlan['App'] } else { $RoleAssignmentPlan.App }
    $repositoryPlan = if ($RoleAssignmentPlan -is [System.Collections.IDictionary]) { $RoleAssignmentPlan['Repository'] } else { $RoleAssignmentPlan.Repository }
    $appRoles = if ($appPlan -is [System.Collections.IDictionary]) { $appPlan.Count } else { 0 }
    $repositoryRoles = if ($repositoryPlan -is [System.Collections.IDictionary]) { $repositoryPlan.Count } else { 0 }
    if ($appRoles -eq 0 -and $repositoryRoles -eq 0) {
        return [pscustomobject]@{ Added = 0; Removed = 0 }
    }
    if ($repositoryRoles -gt 0 -and $DeploymentMode -ne 'source') {
        throw 'CMR repository role assignments require a source deployment target with a managed Git repository.'
    }
    if ($repositoryRoles -gt 0 -and [string]::IsNullOrWhiteSpace($RepositoryId)) {
        throw 'CMR repository role assignments require the target app repository ID.'
    }

    $added = 0
    $removed = 0
    foreach ($roleName in @($appPlan.Keys)) {
        $principals = @($appPlan[$roleName])
        $result = Sync-CmrRoleAssignment `
            -EnvironmentId $EnvironmentId `
            -ResourcePath "/appframework/apps/$AppId" `
            -RoleName ([string]$roleName) `
            -Principals $principals `
            -Operation 'share app'
        $added += $result.Added
        $removed += $result.Removed
    }
    foreach ($roleName in @($repositoryPlan.Keys)) {
        $principals = @($repositoryPlan[$roleName])
        $repoResult = Sync-CmrRoleAssignment `
            -EnvironmentId $EnvironmentId `
            -ResourcePath "/appframework/git/repositories/$RepositoryId" `
            -RoleName ([string]$roleName) `
            -Principals $principals `
            -Operation 'share app repository'
        $added += $repoResult.Added
        $removed += $repoResult.Removed
    }
    return [pscustomobject]@{ Added = $added; Removed = $removed }
}

function Write-CmrArtifactZip {
    param(
        [Parameter(Mandatory)]
        [string]$WorkingDirectory,

        [Parameter(Mandatory)]
        [string]$BuildPath,

        [Parameter(Mandatory)]
        [string]$ArchivePath
    )

    $buildRoot = Get-CodeAppBuildRoot -CodeAppPath $WorkingDirectory -BuildPath $BuildPath
    if (-not (Test-Path -LiteralPath (Join-Path $WorkingDirectory 'ms.config.json') -PathType Leaf)) {
        throw "CMR deploy project '$WorkingDirectory' has no ms.config.json."
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::Open($ArchivePath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in (Get-ChildItem -LiteralPath $buildRoot -Recurse -File -Force)) {
            if (($file.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw 'CMR deploy artifact contains a linked build output file.'
            }
            $relativePath = [System.IO.Path]::GetRelativePath($WorkingDirectory, $file.FullName).Replace('\', '/')
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $archive,
                $file.FullName,
                $relativePath,
                [System.IO.Compression.CompressionLevel]::Optimal
            )
        }
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $archive,
            (Join-Path $WorkingDirectory 'ms.config.json'),
            'ms.config.json',
            [System.IO.Compression.CompressionLevel]::Optimal
        )
    }
    finally {
        $archive.Dispose()
    }
}

function Copy-CmrSourceArtifact {
    param(
        [Parameter(Mandatory)]
        [string]$AppArtifactPath,

        [Parameter(Mandatory)]
        [string]$TargetProjectPath
    )

    $sourceRoot = Join-Path $AppArtifactPath 'source'
    if (-not (Test-Path -LiteralPath $sourceRoot -PathType Container)) {
        throw "CMR source deployment files were not found at '$sourceRoot'. Rebuild the artifact with deploymentMode 'source'."
    }
    if (-not (Test-Path -LiteralPath (Join-Path $sourceRoot 'package.json') -PathType Leaf) -or
        (-not (Test-Path -LiteralPath (Join-Path $sourceRoot 'package-lock.json') -PathType Leaf) -and
            -not (Test-Path -LiteralPath (Join-Path $sourceRoot 'npm-shrinkwrap.json') -PathType Leaf))) {
        throw "CMR source deployment artifact at '$sourceRoot' must contain package.json and a lock file."
    }

    foreach ($item in (Get-ChildItem -LiteralPath $TargetProjectPath -Force)) {
        if ($item.Name -ne '.git') {
            Remove-Item -LiteralPath $item.FullName -Recurse -Force
        }
    }

    foreach ($item in (Get-ChildItem -LiteralPath $sourceRoot -Recurse -Force)) {
        if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "CMR source deployment artifact contains a linked or reparse path '$($item.FullName)'."
        }
        if ($item.PSIsContainer) {
            continue
        }

        $relativePath = [System.IO.Path]::GetRelativePath($sourceRoot, $item.FullName)
        $excludedDirectoryNames = @($relativePath -split '[/\\]' | Where-Object { $_ -in @('.git', 'node_modules') })
        if ($relativePath -ieq 'ms.config.json' -or
            $excludedDirectoryNames.Count -gt 0 -or
            (Test-CodeAppRuntimeFileName -Name ([System.IO.Path]::GetFileName($relativePath)))) {
            throw "CMR source deployment artifact contains an excluded source file '$relativePath'. Rebuild the artifact."
        }
        $destinationPath = Join-Path $TargetProjectPath $relativePath
        $destinationDirectory = Split-Path -Parent $destinationPath
        New-Item -ItemType Directory -Path $destinationDirectory -Force | Out-Null
        Copy-Item -LiteralPath $item.FullName -Destination $destinationPath -Force
    }
}

function Resolve-CmrDeploymentOverride {
    <#
    .SYNOPSIS
        Resolves target-environment override values and configuration file contents.
    .DESCRIPTION
        Reads the override templates recorded in the build manifest and renders their
        $(ENV_VAR) and $(ENV_VAR | filter) placeholders for the current deployment
        environment. Configuration files are read from the build artifact so a missing
        variable or file fails before the target app is created or changed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Entry,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Manifest,
        [Parameter(Mandatory)][string]$AppArtifactPath,
        [Parameter(Mandatory)][string]$LiquidVersion
    )

    $connectionReferenceOverrides = [ordered]@{}
    $manifestConnectionOverrides = $Manifest['connectionReferenceOverrides']
    if ($manifestConnectionOverrides -is [System.Collections.IDictionary]) {
        foreach ($referenceKey in @($manifestConnectionOverrides.Keys)) {
            $referenceName = [string]$referenceKey
            $resolved = Resolve-ConfiguredSettingValue `
                -Value $manifestConnectionOverrides[$referenceKey] `
                -SettingMapName 'cmrApps' `
                -SettingName "connectionReferenceOverrides for app '$($Entry.Key)' reference '$referenceName'" `
                -LiquidVersion $LiquidVersion
            if ($resolved -isnot [System.Collections.IDictionary]) {
                throw "cmrApps connectionReferenceOverrides for app '$($Entry.Key)' reference '$referenceName' must resolve to a hashtable."
            }
            $connectionReferenceOverrides[$referenceName] = Copy-CmrPlainDataValue -Value $resolved -Context "cmrApps connectionReferenceOverrides for app '$($Entry.Key)' reference '$referenceName'"
        }
    }

    $appSettingsOverrides = [ordered]@{}
    $manifestAppSettingsOverrides = $Manifest['appSettingsOverrides']
    if ($manifestAppSettingsOverrides -is [System.Collections.IDictionary] -and $manifestAppSettingsOverrides.Count -gt 0) {
        $resolved = Resolve-ConfiguredSettingValue `
            -Value $manifestAppSettingsOverrides `
            -SettingMapName 'cmrApps' `
            -SettingName "appSettings for app '$($Entry.Key)'" `
            -LiquidVersion $LiquidVersion
        if ($resolved -isnot [System.Collections.IDictionary]) {
            throw "cmrApps appSettings for app '$($Entry.Key)' must resolve to a hashtable."
        }
        $appSettingsOverrides = Copy-CmrPlainDataValue -Value $resolved -Context "cmrApps appSettings for app '$($Entry.Key)'"
    }

    $configurationFiles = [System.Collections.Generic.List[object]]::new()
    $manifestDeploymentMode = [string]$Manifest['deploymentMode']
    foreach ($configurationFile in @($Manifest['configurationFiles'])) {
        if ($configurationFile -isnot [System.Collections.IDictionary]) {
            throw "CMR build metadata for app '$($Entry.Key)' contains an invalid configurationFiles entry."
        }
        $sourcePath = [string]$configurationFile['path']
        $buildPath = [string]$configurationFile['buildPath']
        if ($manifestDeploymentMode -eq 'source') {
            $root = Join-Path $AppArtifactPath 'source'
            if (-not (Test-Path -LiteralPath $root -PathType Container)) {
                throw "CMR source deployment files for app '$($Entry.Key)' were not found at '$root'. Rebuild the artifact with deploymentMode 'source'."
            }
            $artifactFilePath = Join-Path $root $sourcePath
            $workspaceRelativePath = $sourcePath
        }
        else {
            $root = Get-CodeAppBuildRoot -CodeAppPath $AppArtifactPath -BuildPath ([string]$Manifest['buildPath'])
            $artifactFilePath = Join-Path $root $buildPath
            $workspaceRelativePath = ([string]$Manifest['buildPath']).Replace('\', '/').TrimEnd('/') + '/' + $buildPath
        }
        $artifactFilePath = Assert-CodeAppPathHasNoReparsePoint `
            -BaseDirectory $root `
            -Path $artifactFilePath `
            -PathLabel "CMR app '$($Entry.Key)' configuration file"
        if (-not (Test-Path -LiteralPath $artifactFilePath -PathType Leaf)) {
            throw "CMR configuration file '$sourcePath' for app '$($Entry.Key)' was not found in the built artifact. Rebuild the artifact after changing cmrApps configurationFiles or the app."
        }
        $content = [System.IO.File]::ReadAllText($artifactFilePath)
        $resolvedContent = Resolve-ConfiguredSettingValue `
            -Value $content `
            -SettingMapName 'cmrApps' `
            -SettingName "configurationFiles entry '$sourcePath' for CMR app '$($Entry.Key)'" `
            -LiquidVersion $LiquidVersion
        if ($resolvedContent -isnot [string]) {
            throw "cmrApps configurationFiles entry '$sourcePath' for CMR app '$($Entry.Key)' must resolve to text."
        }
        $configurationFiles.Add([pscustomobject]@{
                EntryPath             = $sourcePath
                WorkspaceRelativePath = $workspaceRelativePath
                Content               = [string]$resolvedContent
            })
    }

    return [pscustomobject]@{
        ConnectionReferenceMetadataOverrides = $connectionReferenceOverrides
        AppSettingsOverrides                 = $appSettingsOverrides
        ConfigurationFiles                   = @($configurationFiles.ToArray())
    }
}

function Write-CmrConfigurationFile {
    <#
    .SYNOPSIS
        Writes environment-resolved CMR app configuration files into a deploy workspace.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Files,
        [Parameter(Mandatory)][string]$Workspace
    )

    $workspaceRoot = [System.IO.Path]::GetFullPath($Workspace)
    foreach ($file in @($Files)) {
        if ($null -eq $file) { continue }
        $destinationPath = Join-Path $workspaceRoot ([string]$file.WorkspaceRelativePath)
        $destinationPath = Assert-CodeAppPathHasNoReparsePoint `
            -BaseDirectory $workspaceRoot `
            -Path $destinationPath `
            -PathLabel "CMR configuration file destination '$( [string]$file.EntryPath )'"
        $destinationDirectory = Split-Path -Parent $destinationPath
        if (-not [string]::IsNullOrWhiteSpace($destinationDirectory)) {
            New-Item -ItemType Directory -Path $destinationDirectory -Force | Out-Null
        }
        [System.IO.File]::WriteAllText($destinationPath, [string]$file.Content, [System.Text.UTF8Encoding]::new($false))
    }
}

function Assert-CmrAppUniqueTargetDisplayNames {
    <#
    .SYNOPSIS
        Rejects duplicate resolved CMR target display names before deployment mutates apps.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Validates all configured CMR target display names together as one collection.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config,

        [Parameter(Mandatory)]
        [string]$ArtifactsPath
    )

    $entries = @(Get-CmrAppEntry -Config $Config -BaseDirectory $ArtifactsPath)
    if ($entries.Count -eq 0) {
        return
    }
    $liquidVersion = Get-AlmNuGetDependencyVersion -Config $Config -PackageId 'DotLiquid' -DefaultVersion '2.3.260'
    $targetNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $entries) {
        $appArtifactPath = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $ArtifactsPath -Path $entry.AppPath
        $manifest = Read-CmrArtifactManifest -AppArtifactPath $appArtifactPath
        $manifestDisplayName = [string]$manifest['targetDisplayName']
        if (-not [string]::IsNullOrWhiteSpace($entry.DisplayName) -and $entry.DisplayName -ne $manifestDisplayName) {
            throw "Configured displayName for '$($entry.RelativePath)' does not match the built artifact; rebuild after changing cmrApps."
        }
        $displayNameTemplate = if ([string]::IsNullOrWhiteSpace($entry.DisplayName)) { $manifestDisplayName } else { $entry.DisplayName }
        $resolvedDisplayName = Resolve-ConfiguredSettingValue `
            -Value $displayNameTemplate `
            -SettingMapName 'cmrApps' `
            -SettingName "displayName for CMR app '$($entry.Key)'" `
            -LiquidVersion $liquidVersion
        $targetDisplayName = ([string]$resolvedDisplayName).Trim()
        if ([string]::IsNullOrWhiteSpace($targetDisplayName)) {
            throw "CMR displayName for '$($entry.RelativePath)' resolved to an empty value."
        }
        if (-not $targetNames.Add($targetDisplayName)) {
            throw "Duplicate CMR display name '$targetDisplayName'."
        }
    }
}

function Deploy-CmrApp {
    <#
    .SYNOPSIS
        Provisions environment-specific CMR targets and deploys their built assets.
    #>
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config,

        [Parameter(Mandatory)]
        [string]$ArtifactsPath,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$EnvironmentContext,

        [Parameter()]
        [Alias('AppIds')]
        [AllowEmptyCollection()]
        [string[]]$AppKeys = @()
    )

    $entries = @(Get-CmrAppEntry -Config $Config -BaseDirectory $ArtifactsPath)
    if ($AppKeys.Count -gt 0) {
        $wantedAppKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($appKey in $AppKeys) { $null = $wantedAppKeys.Add($appKey) }
        $entries = @($entries | Where-Object { $wantedAppKeys.Contains([string]$_.Key) })
    }
    if ($entries.Count -eq 0) {
        return
    }
    $environmentId = Resolve-CmrEnvironmentId -EnvironmentContext $EnvironmentContext -RequireEnvironmentVariable:(-not (Test-AlmRequiresDataverse -Config $Config))
    $targetNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($entry in $entries) {
        $appArtifactPath = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $ArtifactsPath -Path $entry.AppPath
        $manifest = Read-CmrArtifactManifest -AppArtifactPath $appArtifactPath
        $manifestDeploymentMode = [string]$manifest['deploymentMode']
        if ($entry.DeploymentMode -ne $manifestDeploymentMode) {
            throw "Configured deploymentMode '$($entry.DeploymentMode)' for '$($entry.RelativePath)' does not match the built artifact '$manifestDeploymentMode'; rebuild after changing cmrApps."
        }
        $connectionReferenceOverrides = Get-CmrConnectionReferenceMap -Key $entry.Key
        $liquidVersion = Get-AlmNuGetDependencyVersion -Config $Config -PackageId 'DotLiquid' -DefaultVersion '2.3.260'
        $roleAssignmentPlan = Get-CmrAppRoleAssignmentPlan `
            -AppKey $entry.Key `
            -DeploymentMode $manifestDeploymentMode `
            -RoleAssignmentRules @($entry.RoleAssignmentRules) `
            -LiquidVersion $liquidVersion
        # The artifact travels between jobs and can be edited or stale. Never let its
        # cloud override the pipeline configuration, which validated the target
        # environment and identity.
        $artifactCloud = Assert-CmrCloud -Cloud ([string]$manifest['cloud']) -SettingName 'cmr-app.json cloud'
        $configuredCloud = Resolve-CmrCloud -ConfiguredCloud ([string]$Config['cloud'])
        if ($artifactCloud -cne $configuredCloud) {
            throw "CMR artifact for '$($entry.RelativePath)' was built for cloud '$artifactCloud' but the configuration selects '$configuredCloud'. Rebuild the artifact after changing cloud."
        }
        $manifestDisplayName = [string]$manifest['targetDisplayName']
        if (-not [string]::IsNullOrWhiteSpace($entry.DisplayName) -and $entry.DisplayName -ne $manifestDisplayName) {
            throw "Configured displayName for '$($entry.RelativePath)' does not match the built artifact; rebuild after changing cmrApps."
        }
        $displayNameTemplate = if ([string]::IsNullOrWhiteSpace($entry.DisplayName)) { $manifestDisplayName } else { $entry.DisplayName }
        $resolvedDisplayName = Resolve-ConfiguredSettingValue `
            -Value $displayNameTemplate `
            -SettingMapName 'cmrApps' `
            -SettingName "displayName for CMR app '$($entry.Key)'" `
            -LiquidVersion $liquidVersion
        $targetDisplayName = ([string]$resolvedDisplayName).Trim()
        if ([string]::IsNullOrWhiteSpace($targetDisplayName)) {
            throw "CMR displayName for '$($entry.RelativePath)' resolved to an empty value."
        }
        if (-not $targetNames.Add($targetDisplayName)) {
            throw "Duplicate CMR display name '$targetDisplayName'."
        }

        $buildRoot = Get-CodeAppBuildRoot -CodeAppPath $appArtifactPath -BuildPath ([string]$manifest['buildPath'])
        $entryPoint = Join-Path $buildRoot ([string]$manifest['buildEntryPoint'])
        if (-not (Test-Path -LiteralPath $entryPoint -PathType Leaf)) {
            throw "CMR built assets for '$($entry.RelativePath)' are missing the configured entry point."
        }
        foreach ($item in (Get-ChildItem -LiteralPath $buildRoot -Recurse -Force)) {
            if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "CMR built assets for '$($entry.RelativePath)' contain a linked path."
            }
        }

        $manifestConnectionOverrides = $manifest['connectionReferenceOverrides']
        if ($manifestConnectionOverrides -isnot [System.Collections.IDictionary]) {
            $manifestConnectionOverrides = [ordered]@{}
        }
        if ((ConvertTo-CmrCanonicalJson -Value $entry.ConnectionReferenceOverrides) -ne (ConvertTo-CmrCanonicalJson -Value $manifestConnectionOverrides)) {
            throw "Configured connectionReferenceOverrides for '$($entry.RelativePath)' does not match the built artifact; rebuild after changing cmrApps."
        }
        $manifestAppSettingsOverrides = $manifest['appSettingsOverrides']
        if ($manifestAppSettingsOverrides -isnot [System.Collections.IDictionary]) {
            $manifestAppSettingsOverrides = [ordered]@{}
        }
        if ((ConvertTo-CmrCanonicalJson -Value $entry.AppSettingsOverrides) -ne (ConvertTo-CmrCanonicalJson -Value $manifestAppSettingsOverrides)) {
            throw "Configured appSettings for '$($entry.RelativePath)' does not match the built artifact; rebuild after changing cmrApps."
        }
        $manifestConfigurationFiles = @($manifest['configurationFiles'] | ForEach-Object {
                [ordered]@{
                    path      = [string]$_['path']
                    buildPath = [string]$_['buildPath']
                }
            })
        if ((ConvertTo-CmrCanonicalJson -Value @($entry.ConfigurationFiles)) -ne (ConvertTo-CmrCanonicalJson -Value $manifestConfigurationFiles)) {
            throw "Configured configurationFiles for '$($entry.RelativePath)' does not match the built artifact; rebuild after changing cmrApps."
        }

        $resolvedOverrides = Resolve-CmrDeploymentOverride `
            -Entry $entry `
            -Manifest $manifest `
            -AppArtifactPath $appArtifactPath `
            -LiquidVersion $liquidVersion
        # Validate the resolved target project metadata before creating or updating the target app.
        $null = Get-CmrTargetProjectConfig `
            -Manifest $manifest `
            -TargetDisplayName $targetDisplayName `
            -AppId ([guid]::Empty.ToString()) `
            -EnvironmentId $environmentId `
            -DeploymentMode ([string]$manifest['deploymentMode']) `
            -ConnectionReferenceOverrides $connectionReferenceOverrides `
            -ConnectionReferenceMetadataOverrides $resolvedOverrides.ConnectionReferenceMetadataOverrides `
            -AppSettingsOverrides $resolvedOverrides.AppSettingsOverrides `
            -AppKey $entry.Key

        $workspace = Join-Path ([System.IO.Path]::GetTempPath()) "alm4d-cmr-deploy-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory -Path $workspace | Out-Null
        try {
            $targetApp = Get-CmrTargetApp `
                -TargetDisplayName $targetDisplayName `
                -DeploymentMode ([string]$manifest['deploymentMode']) `
                -EnvironmentId $environmentId

            if ($null -eq $targetApp) {
                $createdApp = if ([string]$manifest['deploymentMode'] -eq 'source') {
                    New-CmrNativeApp -EnvironmentId $environmentId -DisplayName $targetDisplayName
                }
                else {
                    New-CmrExternalArtifactApp -EnvironmentId $environmentId -DisplayName $targetDisplayName
                }
                $createdAppId = [string]$createdApp['id']
                $parsedCreatedAppId = [guid]::Empty
                $createdRepoType = [string]$createdApp['repoType']
                $createdRepoTypeValid = if ([string]$manifest['deploymentMode'] -eq 'source') {
                    Get-CmrPlatformManagedRepoType -RepoType $createdRepoType
                }
                else {
                    Get-CmrNoRepositoryType -RepoType $createdRepoType
                }
                if (-not $createdRepoTypeValid -or
                    -not [guid]::TryParse($createdAppId, [ref]$parsedCreatedAppId) -or
                    $parsedCreatedAppId -eq [guid]::Empty) {
                    throw "CMR app create returned an invalid app for deploymentMode '$($manifest['deploymentMode'])' and target '$targetDisplayName'."
                }
                if (-not [string]::IsNullOrWhiteSpace([string]$createdApp['environmentId']) -and
                    [string]$createdApp['environmentId'] -ine $environmentId) {
                    throw "CMR app create returned an app in a different environment for target '$targetDisplayName'."
                }
                $targetApp = [pscustomobject]@{
                    AppId        = $parsedCreatedAppId.ToString()
                    DisplayName  = if ([string]::IsNullOrWhiteSpace([string]$createdApp['displayName'])) { $targetDisplayName } else { [string]$createdApp['displayName'] }
                    RepoType     = $createdRepoType
                    CloneUrl     = [string]$createdApp['cloneUrl']
                    ProjectId    = [string]$createdApp['projectId']
                    RepositoryId = [string]$createdApp['repositoryId']
                    Created      = $true
                }
            }

            if ([string]$manifest['deploymentMode'] -eq 'source') {
                if ([string]::IsNullOrWhiteSpace([string]$targetApp.CloneUrl)) {
                    $targetInfo = Get-CmrApiAppInfo -EnvironmentId $environmentId -AppId $targetApp.AppId
                    $targetApp.CloneUrl = [string]$targetInfo['cloneUrl']
                }
                Assert-CmrManagedGitUrl -Url ([string]$targetApp.CloneUrl)
                Copy-CmrManagedRepository -CloneUrl ([string]$targetApp.CloneUrl) -DestinationPath $workspace
                if (-not (Test-Path -LiteralPath (Join-Path $workspace '.git'))) {
                    throw "CMR source target '$targetDisplayName' did not provide its managed Git repository."
                }
                Copy-CmrSourceArtifact -AppArtifactPath $appArtifactPath -TargetProjectPath $workspace
                Write-CmrConfigurationFile -Files @($resolvedOverrides.ConfigurationFiles) -Workspace $workspace
            }

            # Write target connection metadata directly so the CLI data-source command
            # (client-secret only) and its current-environment/Dataverse assumptions
            # are not part of deployment.
            $projectConfig = Get-CmrTargetProjectConfig `
                -Manifest $manifest `
                -TargetDisplayName $targetDisplayName `
                -AppId $targetApp.AppId `
                -EnvironmentId $environmentId `
                -DeploymentMode ([string]$manifest['deploymentMode']) `
                -ConnectionReferenceOverrides $connectionReferenceOverrides `
                -ConnectionReferenceMetadataOverrides $resolvedOverrides.ConnectionReferenceMetadataOverrides `
                -AppSettingsOverrides $resolvedOverrides.AppSettingsOverrides `
                -AppKey $entry.Key
            $targetConfigPath = Join-Path $workspace 'ms.config.json'
            $projectConfig | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $targetConfigPath -Encoding utf8

            if ([string]$manifest['deploymentMode'] -eq 'source') {
                $gitPath = Join-Path $workspace '.git'
                if (-not (Test-Path -LiteralPath $gitPath)) {
                    throw "CMR source target '$targetDisplayName' has no Git repository."
                }
                $null = Invoke-CmrGitCommand -WorkingDirectory $workspace -Arguments @('add', '--all')
                $gitStatus = @(Invoke-CmrGitCommand -WorkingDirectory $workspace -Arguments @('status', '--porcelain'))
                if ($gitStatus.Count -gt 0) {
                    $null = Invoke-CmrGitCommand -WorkingDirectory $workspace -Arguments @('config', 'user.name', 'ALM4Dataverse')
                    $null = Invoke-CmrGitCommand -WorkingDirectory $workspace -Arguments @('config', 'user.email', 'alm4dataverse@users.noreply.github.com')
                    $null = Invoke-CmrGitCommand -WorkingDirectory $workspace -Arguments @('commit', '-m', 'Deploy app from ALM4Dataverse')
                }
                $branchOutput = @(Invoke-CmrGitCommand -WorkingDirectory $workspace -Arguments @('branch', '--show-current'))
                $branchName = if ($branchOutput.Count -gt 0) { [string]$branchOutput[-1] } else { '' }
                if ([string]::IsNullOrWhiteSpace($branchName)) {
                    throw "CMR source target '$targetDisplayName' has no current Git branch to deploy."
                }
                $accessToken = Get-PowerPlatformApiAccessToken
                $null = Invoke-CmrGitCommand `
                    -WorkingDirectory $workspace `
                    -Arguments @('push', '--set-upstream', [string]$targetApp.CloneUrl, $branchName) `
                    -GitAuthorizationUrl ([string]$targetApp.CloneUrl) `
                    -AccessToken $accessToken
                $commitOutput = @(Invoke-CmrGitCommand -WorkingDirectory $workspace -Arguments @('rev-parse', 'HEAD'))
                $commitSha = if ($commitOutput.Count -gt 0) { [string]$commitOutput[-1].Trim() } else { '' }
                if ($commitSha -notmatch '^[0-9a-f]{40,64}$') {
                    throw "CMR source target '$targetDisplayName' returned an invalid Git commit ID."
                }
                Invoke-CmrApiBuild -EnvironmentId $environmentId -AppId $targetApp.AppId -CommitSha $commitSha
                $null = Invoke-CmrApiDeploy -EnvironmentId $environmentId -AppId $targetApp.AppId -CommitSha $commitSha
            }
            else {
                $workspaceBuildRoot = Join-Path $workspace ([string]$manifest['buildPath'])
                New-Item -ItemType Directory -Path $workspaceBuildRoot -Force | Out-Null
                foreach ($file in (Get-ChildItem -LiteralPath $buildRoot -Force)) {
                    Copy-Item -LiteralPath $file.FullName -Destination $workspaceBuildRoot -Recurse -Force
                }
                Write-CmrConfigurationFile -Files @($resolvedOverrides.ConfigurationFiles) -Workspace $workspace
                $archivePath = Join-Path $workspace 'cmr-deploy.zip'
                Write-CmrArtifactZip -WorkingDirectory $workspace -BuildPath ([string]$manifest['buildPath']) -ArchivePath $archivePath
                try {
                    $uploadResult = Invoke-CmrApi `
                        -EnvironmentId $environmentId `
                        -Method POST `
                        -Path "/appframework/apps/$($targetApp.AppId)/uploadBuild?api-version=1" `
                        -ContentType 'application/zip' `
                        -InFile $archivePath `
                        -Operation 'upload build'
                    $uploadedCommit = if ($uploadResult -is [System.Collections.IDictionary]) { [string]$uploadResult['commitSha'] } else { '' }
                    if ($uploadedCommit -notmatch '^[0-9a-f]{40,64}$') {
                        throw "CMR artifact upload for '$targetDisplayName' returned an invalid Git commit ID."
                    }
                    $null = Invoke-CmrApiDeploy -EnvironmentId $environmentId -AppId $targetApp.AppId -CommitSha $uploadedCommit
                }
                catch {
                    if ($_.Exception.Message -match 'AllowExternalArtifactDeployment|ExternalArtifactDeploymentDisabled|External artifact deployment is not enabled') {
                        throw "CMR app '$targetDisplayName' cannot be deployed because AllowExternalArtifactDeployment is disabled in the target environment. Enable that environment setting and retry."
                    }
                    throw
                }
            }
            $roleAssignmentResult = Invoke-CmrAppRoleAssignment `
                -EnvironmentId $environmentId `
                -AppId $targetApp.AppId `
                -DeploymentMode ([string]$manifest['deploymentMode']) `
                -RepositoryId ([string]$targetApp.RepositoryId) `
                -RoleAssignmentPlan $roleAssignmentPlan
            if ($roleAssignmentResult.Added -gt 0 -or $roleAssignmentResult.Removed -gt 0) {
                Write-Host "Updated role assignments for CMR app '$targetDisplayName' (added $($roleAssignmentResult.Added), removed $($roleAssignmentResult.Removed))."
            }
            Write-Host "Deployed CMR app '$targetDisplayName'."
        }
        finally {
            if (Test-Path -LiteralPath $workspace -PathType Container) {
                Remove-Item -LiteralPath $workspace -Recurse -Force
            }
        }
    }
}
