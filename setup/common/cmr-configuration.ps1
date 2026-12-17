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
            'Configure the repository Dataverse requirement, CMR runtime versions, apps and target role assignment rules.',
            'Display names support $(ENV_VAR) placeholders; role assignment rules use actual platform role names and static principals or $(ENV_VAR) placeholders.',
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

                    $appItems = [System.Collections.Generic.List[string]]::new()
                    $appActions = [System.Collections.Generic.List[object]]::new()
                    $appSections = [System.Collections.Generic.List[object]]::new()
                    $appItems.Add("Key: $appKey"); $appActions.Add([pscustomobject]@{ Kind = 'Key' })
                    $appItems.Add("Source name pattern: $sourcePattern"); $appActions.Add([pscustomobject]@{ Kind = 'SourceNamePattern' })
                    $appItems.Add("Deployment mode: $mode"); $appActions.Add([pscustomobject]@{ Kind = 'Mode' })
                    $appItems.Add("Display name: $displayName"); $appActions.Add([pscustomobject]@{ Kind = 'DisplayName' })
                    $appSections.Add([pscustomobject]@{
                            Title      = 'App settings'
                            StartIndex = 0
                            ItemCount  = 4
                            Layout     = 'Form'
                            Columns    = @('Field', 'Value')
                            Rows       = @(
                                [pscustomobject]@{ Cells = @('Key', $appKey) }
                                [pscustomobject]@{ Cells = @('Source name pattern', $sourcePattern) }
                                [pscustomobject]@{ Cells = @('Deployment mode', $mode) }
                                [pscustomobject]@{ Cells = @('Display name', $displayName) }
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
