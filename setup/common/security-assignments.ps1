function Get-SetupSecurityValue {
    # Reads a property from a Dataverse record or an editable dictionary without
    # assuming the cmdlet's primary-key property shape.
    param(
        [Parameter()][AllowNull()][object]$InputObject,
        [Parameter(Mandatory)][string]$Name
    )

    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in @($InputObject.Keys)) {
            if ([string]$key -ieq $Name) { return $InputObject[$key] }
        }
        if ([string]$Name -match 'id$') {
            foreach ($key in @($InputObject.Keys)) {
                if ([string]$key -ieq 'Id') { return $InputObject[$key] }
            }
        }
        return $null
    }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($null -ne $property) { return $property.Value }
    if ([string]$Name -match 'id$') {
        $idProperty = $InputObject.PSObject.Properties['Id']
        if ($null -ne $idProperty) { return $idProperty.Value }
    }
    return $null
}

function Get-SetupSecurityLookupId {
    # Normalizes a Dataverse lookup value to its GUID string.
    param([Parameter()][AllowNull()][object]$Value)

    if ($null -eq $Value) { return '' }
    if ($Value -is [guid]) { return $Value.ToString() }
    if ($Value -is [string]) { return $Value.Trim() }
    $id = Get-SetupSecurityValue -InputObject $Value -Name 'Id'
    if ($null -eq $id) {
        $idProperty = $Value.PSObject.Properties['Id']
        if ($null -ne $idProperty) { $id = $idProperty.Value }
    }
    if ($null -eq $id) { return '' }
    return [string]$id
}

function Get-SetupSecurityAssignmentConfiguration {
    <#
    .SYNOPSIS
        Returns an editable copy of securityAssignments for guided setup.
    .DESCRIPTION
        Missing collections and defaults are added in memory so the editor can work
        with one shape. Unknown properties are copied and preserved. The caller
        writes the value only when the editor reports a change.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $raw = if ($null -ne $Config -and $Config.Contains('securityAssignments') -and $null -ne $Config['securityAssignments']) {
        if ($Config['securityAssignments'] -isnot [System.Collections.IDictionary]) {
            throw 'securityAssignments must be a hashtable.'
        }
        Copy-SetupDataValue -Value $Config['securityAssignments']
    }
    else {
        [ordered]@{}
    }

    if (-not $raw.Contains('securityRoles')) { $raw['securityRoles'] = @() }
    if (-not $raw.Contains('columnSecurityProfiles')) { $raw['columnSecurityProfiles'] = @() }
    if (-not $raw.Contains('teamMemberships')) { $raw['teamMemberships'] = @() }
    if (-not $raw.Contains('excludeEnvironments')) { $raw['excludeEnvironments'] = @() }
    if (-not $raw.Contains('maxParallel')) { $raw['maxParallel'] = 1 }
    return $raw
}

function Get-SetupSecurityAssignmentRuleCount {
    <#
    .SYNOPSIS
        Counts configured assignment rules for the Advanced summary.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    if ($null -eq $Configuration) { return 0 }
    $count = 0
    foreach ($name in @('securityRoles', 'columnSecurityProfiles', 'teamMemberships')) {
        if ($Configuration.Contains($name) -and $null -ne $Configuration[$name]) {
            $count += @($Configuration[$name]).Count
        }
    }
    return $count
}

function Get-SetupSecurityAssignmentIssue {
    <#
    .SYNOPSIS
        Validates the editable security assignment configuration.
    .DESCRIPTION
        Returns Error and Warning records. Errors block preview and apply. Warnings
        describe broad effects such as Replace, system-managed teams, and a global
        exclusion pattern.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $Configuration) { return @() }

    $exclude = @()
    if ($Configuration.Contains('excludeEnvironments') -and $null -ne $Configuration['excludeEnvironments']) {
        try {
            $exclude = @($Configuration['excludeEnvironments'])
            foreach ($pattern in $exclude) {
                if ($pattern -isnot [string] -or [string]::IsNullOrWhiteSpace($pattern)) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = 'Excluded environments'; Message = 'Every exclusion pattern must be a non-empty string.' })
                }
            }
        }
        catch {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = 'Excluded environments'; Message = 'Excluded environments must be an array of strings.' })
        }
    }
    $maxParallel = 1
    if ($Configuration.Contains('maxParallel') -and $null -ne $Configuration['maxParallel']) {
        if (-not [int]::TryParse([string]$Configuration['maxParallel'], [ref]$maxParallel) -or $maxParallel -lt 1 -or $maxParallel -gt 8) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = 'Max parallel'; Message = 'Max parallel must be an integer from 1 to 8.' })
        }
    }

    $validatePrincipal = {
        param($Principal, $Label, [switch]$RequireUser)
        if ($Principal -isnot [System.Collections.IDictionary]) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $Label; Message = "$Label must be a hashtable with type and name." })
            return
        }
        $type = [string](Get-OptionalObjectPropertyValue -InputObject $Principal -PropertyName 'type')
        $name = [string](Get-OptionalObjectPropertyValue -InputObject $Principal -PropertyName 'name')
        if ($type -notin @('User', 'Team')) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $Label; Message = "$Label.type must be User or Team." })
        }
        if ($RequireUser -and $type -ne 'User') {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $Label; Message = "$Label must target a User." })
        }
        if ([string]::IsNullOrWhiteSpace($name)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $Label; Message = "$Label.name must not be empty." })
        }
    }

    if ($Configuration.Contains('securityRoles') -and $null -ne $Configuration['securityRoles']) {
        $roleIndex = 0
        foreach ($rule in @($Configuration['securityRoles'])) {
            $label = "securityRoles[$roleIndex]"
            if ($rule -isnot [System.Collections.IDictionary]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label must be a hashtable." })
                $roleIndex++
                continue
            }
            $mode = [string](Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'mode')
            if ([string]::IsNullOrWhiteSpace($mode)) { $mode = 'Add' }
            if ($mode -notin @('Add', 'Replace', 'Remove')) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label.mode must be Add, Replace or Remove." })
            }
            $roles = @(Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'roles')
            if ($roles.Count -eq 0 -or @($roles | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label.roles must contain at least one non-empty role name." })
            }
            else {
                $seenRoles = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                $duplicateRoles = @($roles | Where-Object { -not $seenRoles.Add([string]$_) })
                if ($duplicateRoles.Count -gt 0) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label.roles contains duplicate role name(s): $((@($duplicateRoles | Select-Object -Unique)) -join ', ')." })
                }
            }
            $principal = Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'principal'
            & $validatePrincipal $principal "$label.principal"
            $principalType = if ($principal -is [System.Collections.IDictionary]) { [string](Get-OptionalObjectPropertyValue -InputObject $principal -PropertyName 'type') } else { '' }
            $principalSystemManaged = if ($principal -is [System.Collections.IDictionary]) { [bool](Get-OptionalObjectPropertyValue -InputObject $principal -PropertyName 'systemManaged') } else { $false }
            $roleBusinessUnit = [string](Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'roleBusinessUnit')
            if ($mode -in @('Replace', 'Remove') -and $principalType -eq 'User' -and [string]::IsNullOrWhiteSpace($roleBusinessUnit)) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label.roleBusinessUnit is required for a User principal with mode $mode." })
            }
            if ($mode -eq 'Replace' -and $principalSystemManaged) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label cannot use Replace with a system-managed/default team." })
            }
            $roleIndex++
        }
    }

    if ($Configuration.Contains('columnSecurityProfiles') -and $null -ne $Configuration['columnSecurityProfiles']) {
        $profileIndex = 0
        foreach ($rule in @($Configuration['columnSecurityProfiles'])) {
            $label = "columnSecurityProfiles[$profileIndex]"
            if ($rule -isnot [System.Collections.IDictionary]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label must be a hashtable." })
                $profileIndex++
                continue
            }
            if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'name'))) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label.name must not be empty." })
            }
            & $validatePrincipal (Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'principal') "$label.principal"
            $profileIndex++
        }
    }

    if ($Configuration.Contains('teamMemberships') -and $null -ne $Configuration['teamMemberships']) {
        $membershipIndex = 0
        foreach ($rule in @($Configuration['teamMemberships'])) {
            $label = "teamMemberships[$membershipIndex]"
            if ($rule -isnot [System.Collections.IDictionary]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label must be a hashtable." })
                $membershipIndex++
                continue
            }
            $team = Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'team'
            $teamName = if ($team -is [string]) { $team } elseif ($team -is [System.Collections.IDictionary]) { [string](Get-OptionalObjectPropertyValue -InputObject $team -PropertyName 'name') } else { '' }
            if ([string]::IsNullOrWhiteSpace($teamName)) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label.team must name an owner team." })
            }
            if ($team -is [System.Collections.IDictionary] -and $null -ne (Get-OptionalObjectPropertyValue -InputObject $team -PropertyName 'systemManaged')) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Scope = $label; Message = "$label does not support systemManaged." })
            }
            & $validatePrincipal (Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'principal') "$label.principal" -RequireUser
            $membershipIndex++
        }
    }

    $diagnosticConfiguration = [ordered]@{
        securityAssignments = $Configuration
        warningSuppressions = @($Suppressions)
    }
    $facts = @{ ApplicationConfiguration = $diagnosticConfiguration }
    foreach ($finding in @(Get-AlmConfigurationDiagnostic -Configuration $diagnosticConfiguration -RepositoryRoot '.' -Facts $facts |
                Where-Object { $_.Code -in @('ALM-027', 'ALM-028', 'ALM-029') })) {
        $scope = [string](Get-AlmDiagnosticPropertyValue -InputObject $finding -PropertyName 'Scope')
        $issues.Add([pscustomobject]@{
                Severity = 'Warning'
                Scope    = $scope
                Message  = [string]$finding.Message
                Code     = [string]$finding.Code
            })
    }
    return @($issues.ToArray())
}

function Get-SetupSecurityAssignmentWarning {
    <#
    .SYNOPSIS
        Returns a compact Advanced-step warning.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $issues = @(Get-SetupSecurityAssignmentIssue -Configuration $Configuration -Suppressions $Suppressions)
    $errors = @($issues | Where-Object Severity -eq 'Error').Count
    $warningIssues = @($issues | Where-Object Severity -eq 'Warning')
    $warnings = $warningIssues.Count
    if ($errors -gt 0) { return "$errors security assignment error(s) must be fixed before apply." }
    if ($warnings -gt 0) {
        $codes = @($warningIssues | ForEach-Object { [string]$_.Code } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique | Sort-Object)
        $codeText = if ($codes.Count -gt 0) { " ($($codes -join ', '))" } else { '' }
        return "$warnings security assignment warning(s)$codeText; review Replace and system-managed team targets."
    }
    return ''
}

function Get-SetupSecurityAssignmentCatalog {
    <#
    .SYNOPSIS
        Reads DEV business units, teams, users, roles and profiles for pickers.
    .DESCRIPTION
        Discovery is optional. A missing connection or denied read returns null so
        the editor can fall back to free-text entry.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyString()][string]$EnvironmentUrl = '',
        [Parameter()][AllowEmptyString()][string]$TenantId = ''
    )

    if ([string]::IsNullOrWhiteSpace($EnvironmentUrl)) { return $null }
    $normalizedUrl = ConvertTo-NormalizedEnvironmentUrl -Url $EnvironmentUrl
    $cacheKey = "$normalizedUrl|$TenantId".ToLowerInvariant()
    if ($null -eq $script:SetupSecurityAssignmentCatalogCache) {
        $script:SetupSecurityAssignmentCatalogCache = @{}
    }
    if ($script:SetupSecurityAssignmentCatalogCache.ContainsKey($cacheKey)) {
        return $script:SetupSecurityAssignmentCatalogCache[$cacheKey]
    }

    try {
        $accessTokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $normalizedUrl -TenantId $TenantId
        $connection = Get-DataverseConnection -Url $normalizedUrl -AccessToken $accessTokenCallback
        if ($null -eq $connection) { throw 'No Dataverse connection was returned.' }

        $businessUnits = @(Get-DataverseRecord -Connection $connection -TableName 'businessunit' -Columns @('businessunitid', 'name', 'parentbusinessunitid'))
        $teams = @(Get-DataverseRecord -Connection $connection -TableName 'team' -Columns @('teamid', 'name', 'businessunitid', 'teamtype', 'isdefault', 'systemmanaged') -Top 2000)
        $users = @(Get-DataverseRecord -Connection $connection -TableName 'systemuser' -FilterValues @{ isdisabled = $false } -Columns @('systemuserid', 'domainname', 'fullname', 'isdisabled', 'businessunitid') -Top 2000)
        $profiles = @(Get-DataverseRecord -Connection $connection -TableName 'fieldsecurityprofile' -Columns @('fieldsecurityprofileid', 'name'))
        $roles = @(Get-DataverseRecord -Connection $connection -TableName 'role' -Columns @('roleid', 'name', 'businessunitid', 'isautoassigned'))

        $businessUnitById = @{}
        foreach ($unit in $businessUnits) {
            $id = Get-SetupSecurityLookupId (Get-SetupSecurityValue -InputObject $unit -Name 'businessunitid')
            if (-not [string]::IsNullOrWhiteSpace($id)) {
                $businessUnitById[$id] = [string](Get-SetupSecurityValue -InputObject $unit -Name 'name')
            }
        }
        foreach ($team in $teams) {
            $businessUnitId = Get-SetupSecurityLookupId (Get-SetupSecurityValue -InputObject $team -Name 'businessunitid')
            $team | Add-Member -NotePropertyName SetupBusinessUnitName -NotePropertyValue ([string]$businessUnitById[$businessUnitId]) -Force
        }

        $catalog = [pscustomobject]@{
            BusinessUnits = $businessUnits
            Teams         = $teams
            Users         = $users
            Profiles      = $profiles
            Roles         = $roles
        }
        $script:SetupSecurityAssignmentCatalogCache[$cacheKey] = $catalog
        return $catalog
    }
    catch {
        Write-Warning "Security assignment discovery is unavailable for '$normalizedUrl': $($_.Exception.Message). Enter names manually."
        $script:SetupSecurityAssignmentCatalogCache[$cacheKey] = $null
        return $null
    }
}

function Select-SetupSecurityUser {
    [OutputType([string])]
    <#
    .SYNOPSIS
        Selects one user UPN from DEV or accepts manual input.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()]$Catalog,
        [Parameter()][AllowEmptyString()][string]$CurrentName = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter()][AllowEmptyString()][string]$HelpRef = ''
    )

    if ($null -ne $Catalog -and @($Catalog.Users).Count -gt 0) {
        $users = @($Catalog.Users | Sort-Object { [string](Get-SetupSecurityValue -InputObject $_ -Name 'domainname') })
        $items = @(
            foreach ($user in $users) {
                $upn = [string](Get-SetupSecurityValue -InputObject $user -Name 'domainname')
                $display = [string](Get-SetupSecurityValue -InputObject $user -Name 'fullname')
                "$upn - $display"
            }
            'Enter a UPN manually'
        )
        $selection = Select-FromMenu `
            -Title 'Select the user' `
            -Items $items `
            -PromptGuidanceLines @(
                'Users are resolved in each target environment by UPN.',
                'Discovery lists enabled users from DEV. Enter a UPN when the target user is not listed.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $null }
        if ($selection -lt $users.Count) {
            return [string](Get-SetupSecurityValue -InputObject $users[$selection] -Name 'domainname')
        }
    }

    return Read-TextWithDefault `
        -Prompt 'User principal UPN' `
        -DefaultValue $CurrentName `
        -PromptGuidanceLines @('Use the Dataverse systemuser domainname, usually the sign-in UPN.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
}

function Select-SetupSecurityTeam {
    <#
    .SYNOPSIS
        Selects one team from DEV or accepts manual input.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()]$Catalog,
        [Parameter()][AllowEmptyString()][string]$CurrentName = '',
        [Parameter()][AllowEmptyString()][string]$CurrentBusinessUnit = '',
        [Parameter()][switch]$RequireOwnerTeam,
        [Parameter()][switch]$AllowSystemManaged,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter()][AllowEmptyString()][string]$HelpRef = ''
    )

    if ($null -ne $Catalog -and @($Catalog.Teams).Count -gt 0) {
        $validTeams = @($Catalog.Teams | Where-Object {
                $teamType = [int](Get-SetupSecurityValue -InputObject $_ -Name 'teamtype')
                if ($teamType -eq 1) {
                    # Access teams are dynamic and cannot take role or profile assignments.
                    return $false
                }
                if ($RequireOwnerTeam) {
                    $teamType -eq 0 -and
                    -not [bool](Get-SetupSecurityValue -InputObject $_ -Name 'isdefault') -and
                    -not [bool](Get-SetupSecurityValue -InputObject $_ -Name 'systemmanaged')
                }
                elseif (-not $AllowSystemManaged) {
                    -not [bool](Get-SetupSecurityValue -InputObject $_ -Name 'isdefault') -and
                    -not [bool](Get-SetupSecurityValue -InputObject $_ -Name 'systemmanaged')
                }
                else {
                    $true
                }
            } | Sort-Object { [string](Get-SetupSecurityValue -InputObject $_ -Name 'name') })
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        foreach ($team in $validTeams) {
            $name = [string](Get-SetupSecurityValue -InputObject $team -Name 'name')
            $businessUnit = [string](Get-SetupSecurityValue -InputObject $team -Name 'SetupBusinessUnitName')
            $teamType = [int](Get-SetupSecurityValue -InputObject $team -Name 'teamtype')
            $isDefault = [bool](Get-SetupSecurityValue -InputObject $team -Name 'isdefault') -or [bool](Get-SetupSecurityValue -InputObject $team -Name 'systemmanaged')
            $typeLabel = if ($isDefault) { 'default/system-managed' } elseif ($teamType -eq 1) { 'access' } elseif ($teamType -in @(2, 3)) { 'Entra group' } else { 'owner' }
            $items.Add("$name - $businessUnit ($typeLabel)")
            $actions.Add($team)
        }
        $items.Add('Enter a team name manually')
        $selection = Select-FromMenu `
            -Title 'Select the team' `
            -Items $items.ToArray() `
            -PromptGuidanceLines @(
                'Teams are resolved in each target environment by name and optional business unit.',
                'System-managed/default teams require an explicit confirmation and affect every user in their business unit.',
                'Access teams cannot receive roles or profiles. Entra group teams cannot use manual member management.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $null }
        if ($selection -lt $actions.Count) {
            $team = $actions[$selection]
            $isDefault = [bool](Get-SetupSecurityValue -InputObject $team -Name 'isdefault') -or [bool](Get-SetupSecurityValue -InputObject $team -Name 'systemmanaged')
            if ($isDefault) {
                if (-not $AllowSystemManaged) {
                    Write-Host 'This is a system-managed/default team. Use the explicit system-managed option if you intend to target it.' -ForegroundColor Yellow
                    return Select-SetupSecurityTeam -Catalog $Catalog -CurrentName $CurrentName -CurrentBusinessUnit $CurrentBusinessUnit -RequireOwnerTeam:$RequireOwnerTeam -AllowSystemManaged -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                }
                if (-not (Read-YesNo -Prompt "Target system-managed team '$([string](Get-SetupSecurityValue -InputObject $team -Name 'name'))'? This affects every user in its business unit." -DefaultNo)) {
                    return $null
                }
            }
            return [pscustomobject]@{
                Name          = [string](Get-SetupSecurityValue -InputObject $team -Name 'name')
                BusinessUnit  = [string](Get-SetupSecurityValue -InputObject $team -Name 'SetupBusinessUnitName')
                SystemManaged = $isDefault
            }
        }
    }

    $name = Read-TextWithDefault `
        -Prompt 'Team name' `
        -DefaultValue $CurrentName `
        -PromptGuidanceLines @('The name must match the target environment. Use business unit when names repeat.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ([string]::IsNullOrWhiteSpace($name)) { return $null }
    $businessUnit = Read-TextWithDefault `
        -Prompt 'Team business unit (optional)' `
        -DefaultValue $CurrentBusinessUnit `
        -AllowEmpty `
        -PromptGuidanceLines @('Optional. Use it when the same team name exists in more than one business unit.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    $systemManaged = $false
    if ($AllowSystemManaged) {
        $systemManaged = Read-YesNo -Prompt 'Is this a system-managed/default team?' -DefaultNo
    }
    return [pscustomobject]@{
        Name          = $name.Trim()
        BusinessUnit  = ([string]$businessUnit).Trim()
        SystemManaged = $systemManaged
    }
}

function Select-SetupSecurityPrincipal {
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    <#
    .SYNOPSIS
        Selects one user or team principal.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()]$Catalog,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$CurrentPrincipal,
        [Parameter()][switch]$AllowSystemManaged,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter()][AllowEmptyString()][string]$HelpRef = ''
    )

    $currentType = if ($null -ne $CurrentPrincipal) { [string](Get-OptionalObjectPropertyValue -InputObject $CurrentPrincipal -PropertyName 'type') } else { '' }
    $typeSelection = Select-FromMenu `
        -Title 'Principal type' `
        -Items @('User', 'Team') `
        -PromptGuidanceLines @('Every rule targets exactly one user or team.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $typeSelection) { return $null }
    $type = if ($typeSelection -eq 0) { 'User' } else { 'Team' }

    if ($type -eq 'User') {
        $name = Select-SetupSecurityUser `
            -Catalog $Catalog `
            -CurrentName $(if ($currentType -eq 'User') { [string](Get-OptionalObjectPropertyValue -InputObject $CurrentPrincipal -PropertyName 'name') } else { '' }) `
            -HelpDocRelativePath $HelpDocRelativePath `
            -HelpRef $HelpRef
        if ([string]::IsNullOrWhiteSpace($name)) { return $null }
        return [ordered]@{ type = 'User'; name = $name.Trim() }
    }

    $team = Select-SetupSecurityTeam `
        -Catalog $Catalog `
        -CurrentName $(if ($currentType -eq 'Team') { [string](Get-OptionalObjectPropertyValue -InputObject $CurrentPrincipal -PropertyName 'name') } else { '' }) `
        -CurrentBusinessUnit $(if ($currentType -eq 'Team') { [string](Get-OptionalObjectPropertyValue -InputObject $CurrentPrincipal -PropertyName 'businessUnit') } else { '' }) `
        -AllowSystemManaged:$AllowSystemManaged `
        -HelpDocRelativePath $HelpDocRelativePath `
        -HelpRef $HelpRef
    if ($null -eq $team) { return $null }
    $principal = [ordered]@{ type = 'Team'; name = $team.Name }
    if (-not [string]::IsNullOrWhiteSpace($team.BusinessUnit)) { $principal['businessUnit'] = $team.BusinessUnit }
    if ($team.SystemManaged) { $principal['systemManaged'] = $true }
    return $principal
}

function Select-SetupSecurityBusinessUnit {
    [OutputType([string])]
    <#
    .SYNOPSIS
        Selects a business unit, or returns the entered name.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()]$Catalog,
        [Parameter()][AllowEmptyString()][string]$CurrentName = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter()][AllowEmptyString()][string]$HelpRef = ''
    )

    if ($null -ne $Catalog -and @($Catalog.BusinessUnits).Count -gt 0) {
        $units = @($Catalog.BusinessUnits | Sort-Object { [string](Get-SetupSecurityValue -InputObject $_ -Name 'name') })
        $items = @($units | ForEach-Object { [string](Get-SetupSecurityValue -InputObject $_ -Name 'name') })
        $items += 'Enter a business unit name manually'
        $selection = Select-FromMenu -Title 'Role business unit' -Items $items -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $null }
        if ($selection -lt $units.Count) { return [string](Get-SetupSecurityValue -InputObject $units[$selection] -Name 'name') }
    }

    return Read-TextWithDefault `
        -Prompt 'Role business unit' `
        -DefaultValue $CurrentName `
        -AllowEmpty `
        -PromptGuidanceLines @('The business unit whose role copy is managed. Leave empty for Add to use the root unit.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
}

function Select-SetupSecurityRoleSet {
    [OutputType([object[]])]
    <#
    .SYNOPSIS
        Selects role names from one business unit or accepts a manual list.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()]$Catalog,
        [Parameter()][AllowEmptyString()][string]$BusinessUnit = '',
        [Parameter()][AllowEmptyCollection()][string[]]$CurrentRoles = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter()][AllowEmptyString()][string]$HelpRef = ''
    )

    if ($null -ne $Catalog -and -not [string]::IsNullOrWhiteSpace($BusinessUnit)) {
        $unit = @($Catalog.BusinessUnits | Where-Object { [string](Get-SetupSecurityValue -InputObject $_ -Name 'name') -ieq $BusinessUnit } | Select-Object -First 1)
        if ($unit.Count -eq 1) {
            $unitId = Get-SetupSecurityLookupId (Get-SetupSecurityValue -InputObject $unit[0] -Name 'businessunitid')
            $roles = @($Catalog.Roles | Where-Object { (Get-SetupSecurityLookupId (Get-SetupSecurityValue -InputObject $_ -Name 'businessunitid')) -eq $unitId } | Sort-Object { [string](Get-SetupSecurityValue -InputObject $_ -Name 'name') })
            if ($roles.Count -gt 0) {
                $items = @($roles | ForEach-Object { [string](Get-SetupSecurityValue -InputObject $_ -Name 'name') })
                $selection = Select-MultipleFromMenu `
                    -Title "Roles in '$BusinessUnit'" `
                    -Items $items `
                    -SelectedItems $CurrentRoles `
                    -PromptGuidanceLines @('Select the roles for this rule. Replace removes every other direct role in this business unit.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($selection.Cancelled) { return $null }
                return @($selection.Items)
            }
        }
    }

    $text = Read-TextWithDefault `
        -Prompt 'Role names (comma-separated)' `
        -DefaultValue ($CurrentRoles -join ', ') `
        -PromptGuidanceLines @('Enter role names exactly as they appear in the target business unit.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    $names = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($name in @($text -split ',')) {
        $trimmed = $name.Trim()
        if (-not [string]::IsNullOrWhiteSpace($trimmed) -and $seen.Add($trimmed)) {
            $names.Add($trimmed)
        }
    }
    return @($names)
}

function Select-SetupSecurityProfile {
    [OutputType([string])]
    <#
    .SYNOPSIS
        Selects a column security profile from DEV or accepts a manual name.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()]$Catalog,
        [Parameter()][AllowEmptyString()][string]$CurrentName = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter()][AllowEmptyString()][string]$HelpRef = ''
    )

    if ($null -ne $Catalog -and @($Catalog.Profiles).Count -gt 0) {
        $profiles = @($Catalog.Profiles | Sort-Object { [string](Get-SetupSecurityValue -InputObject $_ -Name 'name') })
        $items = @($profiles | ForEach-Object { [string](Get-SetupSecurityValue -InputObject $_ -Name 'name') })
        $items += 'Enter a profile name manually'
        $selection = Select-FromMenu -Title 'Column security profile' -Items $items -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $null }
        if ($selection -lt $profiles.Count) { return [string](Get-SetupSecurityValue -InputObject $profiles[$selection] -Name 'name') }
    }

    return Read-TextWithDefault `
        -Prompt 'Column security profile name' `
        -DefaultValue $CurrentName `
        -PromptGuidanceLines @('The profile is normally a solution component. Enter its name exactly as it appears in the target.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
}

function Copy-SetupSecurityUnknownProperty {
    <#
    .SYNOPSIS
        Copies properties that the editor does not manage to an edited rule.
    .DESCRIPTION
        Setup reports unknown security assignment properties as preserved. When a
        user edits a rule, the editor rebuilds the known shape; this helper keeps
        forward-compatible keys so a later version can still read them.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)][AllowNull()][System.Collections.IDictionary]$Source,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Target,
        [Parameter(Mandatory)][string[]]$Known
    )

    if ($null -eq $Source) { return $Target }
    foreach ($key in @($Source.Keys)) {
        if ([string]$key -in $Known) { continue }
        $Target[[string]$key] = Copy-SetupDataValue -Value $Source[$key]
    }
    return $Target
}

function Read-SetupSecurityRoleRule {
    <#
    .SYNOPSIS
        Edits one security role rule.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Rule,
        [Parameter()][AllowNull()]$Catalog,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter()][AllowEmptyString()][string]$HelpRef = ''
    )

    $current = if ($null -ne $Rule) { Copy-SetupDataValue -Value $Rule } else { [ordered]@{} }
    $mode = [string](Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'mode')
    if ([string]::IsNullOrWhiteSpace($mode)) { $mode = 'Add' }
    $modeItems = @('Add - grant these roles', 'Replace - these are the only direct roles in one business unit', 'Remove - remove only these direct roles')

    $modeSelection = Select-FromMenu -Title "Role rule mode (current: $mode)" -Items $modeItems -PromptGuidanceLines @(
        'Add leaves other roles alone.'
        'Replace removes other direct roles in the selected business unit. It does not remove roles from other business units or roles inherited from team membership.'
        'Remove only removes the listed direct roles.'
    ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    if ($null -eq $modeSelection) { return $null }
    $mode = @('Add', 'Replace', 'Remove')[$modeSelection]

    $principal = Select-SetupSecurityPrincipal `
        -Catalog $Catalog `
        -CurrentPrincipal (Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'principal') `
        -AllowSystemManaged `
        -HelpDocRelativePath $HelpDocRelativePath `
        -HelpRef $HelpRef
    if ($null -eq $principal) { return $null }
    if ($mode -eq 'Replace' -and [bool](Get-OptionalObjectPropertyValue -InputObject $principal -PropertyName 'systemManaged')) {
        Write-Host 'Replace cannot target a system-managed/default team. Use Add or Remove with explicit roles instead.' -ForegroundColor Yellow
        return $null
    }

    $roleBusinessUnit = [string](Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'roleBusinessUnit')
    if ($principal.type -eq 'Team' -and -not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $principal -PropertyName 'businessUnit'))) {
        $roleBusinessUnit = [string](Get-OptionalObjectPropertyValue -InputObject $principal -PropertyName 'businessUnit')
    }
    else {
        $roleBusinessUnit = Select-SetupSecurityBusinessUnit -Catalog $Catalog -CurrentName $roleBusinessUnit -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
        if ($null -eq $roleBusinessUnit) { return $null }
    }
    if ($mode -in @('Replace', 'Remove') -and $principal.type -eq 'User' -and [string]::IsNullOrWhiteSpace($roleBusinessUnit)) {
        Write-Host 'A user Replace or Remove rule requires a role business unit.' -ForegroundColor Yellow
        return $null
    }

    $roles = Select-SetupSecurityRoleSet `
        -Catalog $Catalog `
        -BusinessUnit $roleBusinessUnit `
        -CurrentRoles @(Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'roles') `
        -HelpDocRelativePath $HelpDocRelativePath `
        -HelpRef $HelpRef
    if ($null -eq $roles -or @($roles).Count -eq 0) { return $null }

    if ($mode -eq 'Replace') {
        Write-Host 'Replace removes every other direct role for this principal in the selected business unit. Include Basic User if it should stay.' -ForegroundColor Yellow
        if (-not (Read-YesNo -Prompt 'Save this Replace rule?' -DefaultNo)) { return $null }
    }

    $result = [ordered]@{
        mode             = $mode
        roleBusinessUnit = $roleBusinessUnit
        roles            = @($roles)
        principal        = $principal
    }
    $null = Copy-SetupSecurityUnknownProperty `
        -Source (Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'principal') `
        -Target $result.principal `
        -Known @('type', 'name', 'businessUnit', 'systemManaged')
    return (Copy-SetupSecurityUnknownProperty `
            -Source $current `
            -Target $result `
            -Known @('mode', 'roleBusinessUnit', 'roles', 'principal'))
}

function Read-SetupSecurityProfileRule {
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    <#
    .SYNOPSIS
        Edits one column security profile rule.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Rule,
        [Parameter()][AllowNull()]$Catalog,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter()][AllowEmptyString()][string]$HelpRef = ''
    )

    $current = if ($null -ne $Rule) { Copy-SetupDataValue -Value $Rule } else { [ordered]@{} }
    $name = Select-SetupSecurityProfile -Catalog $Catalog -CurrentName ([string](Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'name')) -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
    if ([string]::IsNullOrWhiteSpace($name)) { return $null }
    $principal = Select-SetupSecurityPrincipal `
        -Catalog $Catalog `
        -CurrentPrincipal (Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'principal') `
        -AllowSystemManaged `
        -HelpDocRelativePath $HelpDocRelativePath `
        -HelpRef $HelpRef
    if ($null -eq $principal) { return $null }
    $result = [ordered]@{ name = $name.Trim(); principal = $principal }
    $null = Copy-SetupSecurityUnknownProperty `
        -Source (Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'principal') `
        -Target $result.principal `
        -Known @('type', 'name', 'businessUnit', 'systemManaged')
    return (Copy-SetupSecurityUnknownProperty `
            -Source $current `
            -Target $result `
            -Known @('name', 'principal'))
}

function Read-SetupSecurityTeamMembershipRule {
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    <#
    .SYNOPSIS
        Edits one owner-team membership rule.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Rule,
        [Parameter()][AllowNull()]$Catalog,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter()][AllowEmptyString()][string]$HelpRef = ''
    )

    $current = if ($null -ne $Rule) { Copy-SetupDataValue -Value $Rule } else { [ordered]@{} }
    $team = Select-SetupSecurityTeam `
        -Catalog $Catalog `
        -CurrentName ([string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'team') -PropertyName 'name')) `
        -CurrentBusinessUnit ([string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'team') -PropertyName 'businessUnit')) `
        -RequireOwnerTeam `
        -HelpDocRelativePath $HelpDocRelativePath `
        -HelpRef $HelpRef
    if ($null -eq $team) { return $null }
    $user = Select-SetupSecurityUser `
        -Catalog $Catalog `
        -CurrentName ([string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'principal') -PropertyName 'name')) `
        -HelpDocRelativePath $HelpDocRelativePath `
        -HelpRef $HelpRef
    if ([string]::IsNullOrWhiteSpace($user)) { return $null }
    $teamReference = [ordered]@{ name = $team.Name }
    if (-not [string]::IsNullOrWhiteSpace($team.BusinessUnit)) { $teamReference['businessUnit'] = $team.BusinessUnit }
    $null = Copy-SetupSecurityUnknownProperty `
        -Source (Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'team') `
        -Target $teamReference `
        -Known @('name', 'businessUnit')
    $principal = [ordered]@{ type = 'User'; name = $user.Trim() }
    $null = Copy-SetupSecurityUnknownProperty `
        -Source (Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'principal') `
        -Target $principal `
        -Known @('type', 'name')
    $result = [ordered]@{
        team      = $teamReference
        principal = $principal
    }
    return (Copy-SetupSecurityUnknownProperty `
            -Source $current `
            -Target $result `
            -Known @('team', 'principal'))
}

function Show-SetupSecurityAssignmentReview {
    <#
    .SYNOPSIS
        Renders validation and warnings for the security assignment editor.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $issues = @(Get-SetupSecurityAssignmentIssue -Configuration $Configuration -Suppressions $Suppressions)
    if ($issues.Count -eq 0) {
        Write-Host 'No security assignment errors or warnings.' -ForegroundColor Green
        return
    }
    $issueRows = [System.Collections.Generic.List[object]]::new()
    foreach ($issue in $issues) {
        $issueRows.Add([string[]]@($issue.Severity, [string](Get-OptionalObjectPropertyValue -InputObject $issue -PropertyName 'Code'), [string]$issue.Scope, [string]$issue.Message))
    }
    $rows = @($issueRows.ToArray())
    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = 'Security assignment review'
                columns = @('Severity', 'Rule', 'Scope', 'Message')
                rows    = $rows
            })
        return
    }
    $table = New-SpectreTable -Columns @('Severity', 'Rule', 'Scope', 'Message')
    foreach ($row in $rows) { Add-SpectreTableRow -Table $table -Cells $row }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Invoke-SetupSecurityAssignmentEditor {
    <#
    .SYNOPSIS
        Edits securityAssignments in guided setup.
    .DESCRIPTION
        Returns an object with Configuration, Changed and Issues, or null when the
        user cancels. Rules are edited one principal at a time. Role order is
        preserved and can be changed with Move up/Move down.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter()][AllowEmptyString()][string]$EnvironmentUrl = '',
        [Parameter()][AllowEmptyString()][string]$TenantId = '',
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter()][AllowEmptyString()][string]$HelpRef = ''
    )

    $current = Get-SetupSecurityAssignmentConfiguration -Config @{ securityAssignments = $Configuration }
    $changed = $false
    $catalog = Get-SetupSecurityAssignmentCatalog -EnvironmentUrl $EnvironmentUrl -TenantId $TenantId
    if ($null -eq $catalog) {
        Write-Host 'Dataverse discovery is unavailable. Name pickers will use manual entry.' -ForegroundColor Yellow
    }

    while ($true) {
        $issues = @(Get-SetupSecurityAssignmentIssue -Configuration $current -Suppressions $Suppressions)
        Write-Section `
            -Message 'Configure security assignments' `
            -GuidanceLines @(
                'Rules are applied after data and the postDeploy hook by DEPLOY and IMPORT.'
                'One rule targets one user or team. Role rules run in listed order for that principal.'
                'Replace is exact for one business unit. It does not change other business units or roles inherited from team membership.'
                'Excluded environments are case-insensitive wildcard patterns matched against ALM_ENVIRONMENT_NAME.'
            ) `
            -GuidanceDocRelativePath $HelpDocRelativePath `
            -GuidanceRef $HelpRef

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()

        $roleRows = [System.Collections.Generic.List[object]]::new()
        $roleStart = $items.Count
        $roleRules = @($current['securityRoles'])
        for ($index = 0; $index -lt $roleRules.Count; $index++) {
            $rule = $roleRules[$index]
            $principal = Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'principal'
            $principalType = [string](Get-OptionalObjectPropertyValue -InputObject $principal -PropertyName 'type')
            $principalName = [string](Get-OptionalObjectPropertyValue -InputObject $principal -PropertyName 'name')
            $roles = @(Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'roles') -join ', '
            $items.Add("Role rule $($index + 1): $principalType $principalName")
            $actions.Add([pscustomobject]@{ Kind = 'RoleRule'; Index = $index })
            $roleRows.Add([pscustomobject]@{
                    Cells   = @([string]($index + 1), [string](Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'mode'), "$principalType`: $principalName", [string](Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'roleBusinessUnit'), $roles)
                    Actions = @([pscustomobject]@{ Name = 'Remove' }, [pscustomobject]@{ Name = 'MoveUp' }, [pscustomobject]@{ Name = 'MoveDown' })
                })
        }
        if ($roleRows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title = 'Security roles'
                    StartIndex = $roleStart
                    ItemCount = $roleRows.Count
                    Columns = @('#', 'Mode', 'Principal', 'Role business unit', 'Roles')
                    Rows = $roleRows.ToArray()
                })
        }

        $profileRows = [System.Collections.Generic.List[object]]::new()
        $profileStart = $items.Count
        $profileRules = @($current['columnSecurityProfiles'])
        for ($index = 0; $index -lt $profileRules.Count; $index++) {
            $rule = $profileRules[$index]
            $principal = Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'principal'
            $principalType = [string](Get-OptionalObjectPropertyValue -InputObject $principal -PropertyName 'type')
            $principalName = [string](Get-OptionalObjectPropertyValue -InputObject $principal -PropertyName 'name')
            $items.Add("Profile rule $($index + 1): $($rule.name)")
            $actions.Add([pscustomobject]@{ Kind = 'ProfileRule'; Index = $index })
            $profileRows.Add([pscustomobject]@{
                    Cells   = @([string](Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'name'), "$principalType`: $principalName")
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($profileRows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title = 'Column security profiles'
                    StartIndex = $profileStart
                    ItemCount = $profileRows.Count
                    Columns = @('Profile', 'Principal')
                    Rows = $profileRows.ToArray()
                })
        }

        $membershipRows = [System.Collections.Generic.List[object]]::new()
        $membershipStart = $items.Count
        $membershipRules = @($current['teamMemberships'])
        for ($index = 0; $index -lt $membershipRules.Count; $index++) {
            $rule = $membershipRules[$index]
            $team = Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'team'
            $principal = Get-OptionalObjectPropertyValue -InputObject $rule -PropertyName 'principal'
            $items.Add("Membership rule $($index + 1)")
            $actions.Add([pscustomobject]@{ Kind = 'MembershipRule'; Index = $index })
            $membershipRows.Add([pscustomobject]@{
                    Cells   = @([string](Get-OptionalObjectPropertyValue -InputObject $team -PropertyName 'name'), [string](Get-OptionalObjectPropertyValue -InputObject $principal -PropertyName 'name'))
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($membershipRows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title = 'Team memberships'
                    StartIndex = $membershipStart
                    ItemCount = $membershipRows.Count
                    Columns = @('Team', 'User')
                    Rows = $membershipRows.ToArray()
                })
        }

        $optionsStart = $items.Count
        $items.Add('Max parallel'); $actions.Add([pscustomobject]@{ Kind = 'MaxParallel' })
        $items.Add('Excluded environments'); $actions.Add([pscustomobject]@{ Kind = 'ExcludedEnvironments' })
        $sections.Add([pscustomobject]@{
                Title = 'Options'
                StartIndex = $optionsStart
                ItemCount = 2
                Layout = 'Form'
                Columns = @('Setting', 'Value')
                Rows = @(
                    [pscustomobject]@{ Cells = @('Max parallel', [string]$current['maxParallel']) }
                    [pscustomobject]@{ Cells = @('Excluded environments', $(if (@($current['excludeEnvironments']).Count -gt 0) { @($current['excludeEnvironments']) -join ', ' } else { 'None' })) }
                )
            })

        $actionStart = $items.Count
        $items.Add('Add security role rule'); $actions.Add([pscustomobject]@{ Kind = 'AddRole' })
        $items.Add('Add column security profile rule'); $actions.Add([pscustomobject]@{ Kind = 'AddProfile' })
        $items.Add('Add team membership rule'); $actions.Add([pscustomobject]@{ Kind = 'AddMembership' })
        $items.Add('Review configuration and warnings'); $actions.Add([pscustomobject]@{ Kind = 'Review' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{ Title = 'Actions'; StartIndex = $actionStart; ItemCount = 5; IsAction = $true })

        $selection = Select-FromMenu `
            -Title $(if ($issues.Count -gt 0) { "Configure security assignments ($(@($issues | Where-Object Severity -eq 'Error').Count) error(s))" } else { 'Configure security assignments' }) `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PromptGuidanceLines @(
                'Select a rule to edit it. Role rows can be moved up or down because order matters for the same principal.'
                'Use Add actions to create one rule per principal.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $null }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -eq 'RoleRule') {
                if ($rowAction.Action -eq 'Remove') {
                    if (Read-YesNo -Prompt 'Remove this role rule?' -DefaultNo) {
                        $current['securityRoles'] = @($roleRules | Where-Object { $_ -ne $roleRules[$action.Index] })
                        $changed = $true
                    }
                }
                elseif ($rowAction.Action -in @('MoveUp', 'MoveDown')) {
                    $target = if ($rowAction.Action -eq 'MoveUp') { $action.Index - 1 } else { $action.Index + 1 }
                    if ($target -ge 0 -and $target -lt $roleRules.Count) {
                        $copy = @($roleRules)
                        $swap = $copy[$target]
                        $copy[$target] = $copy[$action.Index]
                        $copy[$action.Index] = $swap
                        $current['securityRoles'] = @($copy)
                        $changed = $true
                    }
                }
            }
            elseif ($action.Kind -in @('ProfileRule', 'MembershipRule')) {
                if ($rowAction.Action -eq 'Remove' -and (Read-YesNo -Prompt 'Remove this rule?' -DefaultNo)) {
                    $property = if ($action.Kind -eq 'ProfileRule') { 'columnSecurityProfiles' } else { 'teamMemberships' }
                    $collection = @($current[$property])
                    $current[$property] = @($collection | Where-Object { $_ -ne $collection[$action.Index] })
                    $changed = $true
                }
            }
            continue
        }

        $selectedAction = $actions[$selection]
        switch ($selectedAction.Kind) {
            'AddRole' {
                $rule = Read-SetupSecurityRoleRule -Rule $null -Catalog $catalog -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $rule) {
                    $current['securityRoles'] = @($roleRules + $rule)
                    $changed = $true
                }
            }
            'RoleRule' {
                $rule = Read-SetupSecurityRoleRule -Rule $roleRules[$selectedAction.Index] -Catalog $catalog -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $rule) {
                    $copy = @($roleRules)
                    $copy[$selectedAction.Index] = $rule
                    $current['securityRoles'] = @($copy)
                    $changed = $true
                }
            }
            'AddProfile' {
                $rule = Read-SetupSecurityProfileRule -Rule $null -Catalog $catalog -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $rule) {
                    $current['columnSecurityProfiles'] = @($profileRules + $rule)
                    $changed = $true
                }
            }
            'ProfileRule' {
                $rule = Read-SetupSecurityProfileRule -Rule $profileRules[$selectedAction.Index] -Catalog $catalog -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $rule) {
                    $copy = @($profileRules)
                    $copy[$selectedAction.Index] = $rule
                    $current['columnSecurityProfiles'] = @($copy)
                    $changed = $true
                }
            }
            'AddMembership' {
                $rule = Read-SetupSecurityTeamMembershipRule -Rule $null -Catalog $catalog -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $rule) {
                    $current['teamMemberships'] = @($membershipRules + $rule)
                    $changed = $true
                }
            }
            'MembershipRule' {
                $rule = Read-SetupSecurityTeamMembershipRule -Rule $membershipRules[$selectedAction.Index] -Catalog $catalog -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $rule) {
                    $copy = @($membershipRules)
                    $copy[$selectedAction.Index] = $rule
                    $current['teamMemberships'] = @($copy)
                    $changed = $true
                }
            }
            'MaxParallel' {
                $value = Read-TextWithDefault -Prompt 'Maximum parallel principals' -DefaultValue ([string]$current['maxParallel']) -PromptGuidanceLines @('1 to 8. Rules for one principal always run sequentially.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $parsed = 0
                if ([int]::TryParse($value, [ref]$parsed) -and $parsed -ge 1 -and $parsed -le 8) {
                    $current['maxParallel'] = $parsed
                    $changed = $true
                }
                else {
                    Write-Host 'Max parallel must be an integer from 1 to 8.' -ForegroundColor Yellow
                }
            }
            'ExcludedEnvironments' {
                while ($true) {
                    $patterns = @($current['excludeEnvironments'])
                    $menuItems = @($patterns) + @('Add an exclusion pattern', 'Done')
                    $choice = Select-FromMenu -Title 'Excluded environments' -Items $menuItems -PromptGuidanceLines @('Patterns are case-insensitive wildcards matched against ALM_ENVIRONMENT_NAME, for example BUILD-* or DEV-*.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                    if ($null -eq $choice -or $choice -eq $menuItems.Count - 1) { break }
                    if ($choice -eq $menuItems.Count - 2) {
                        $pattern = Read-TextWithDefault -Prompt 'Exclusion pattern' -PromptGuidanceLines @('Use * and ? wildcards. An empty list excludes nothing.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                        if (-not [string]::IsNullOrWhiteSpace($pattern)) {
                            $current['excludeEnvironments'] = @($patterns + $pattern.Trim())
                            $changed = $true
                        }
                    }
                    else {
                        $current['excludeEnvironments'] = @($patterns | Where-Object { $_ -ne $patterns[$choice] })
                        $changed = $true
                    }
                }
            }
            'Review' { Show-SetupSecurityAssignmentReview -Configuration $current -Suppressions $Suppressions }
            'Done' {
                $finalIssues = @(Get-SetupSecurityAssignmentIssue -Configuration $current -Suppressions $Suppressions)
                return [pscustomobject]@{
                    Configuration = $current
                    Changed       = $changed
                    Issues        = $finalIssues
                }
            }
        }
    }
}

function Get-SetupSecurityAssignmentWriteSetting {
    <#
    .SYNOPSIS
        Adds securityAssignments to setup's root write settings when changed.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter()][switch]$Changed
    )

    if (-not $Changed -or $null -eq $Configuration) { return $null }
    return @{ securityAssignments = (Copy-SetupDataValue -Value $Configuration) }
}
