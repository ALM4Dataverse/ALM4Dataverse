<#
.SYNOPSIS
    Plans and applies declarative Dataverse security assignments.
.DESCRIPTION
    Implements the securityAssignments configuration contract used by DEPLOY,
    IMPORT and Environment Analysis. The planner is read-only and returns a
    per-rule plan with resolved principals, roles, profiles and current direct
    associations. The applier executes that plan, grouped by principal, so
    COMPARE and deployment cannot disagree about the intended changes.

    Rules for one principal always run in configuration order. Different
    principals may run in parallel up to maxParallel. A planning or resolution
    failure is reported per rule; deployment refuses to apply any plan that is
    not fully assessed.
#>

$script:AlmSecurityAssignmentScriptPath = if (-not [string]::IsNullOrWhiteSpace($PSCommandPath)) {
    $PSCommandPath
}
else {
    $MyInvocation.MyCommand.Path
}

function Get-AlmSecurityValue {
    <#
    .SYNOPSIS
        Reads a property from a hashtable, PSObject or EntityReference-like value.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$InputObject,
        [Parameter(Mandatory)][string]$Name
    )

    if ($null -eq $InputObject) {
        return $null
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in @($InputObject.Keys)) {
            if ([string]$key -ieq $Name) {
                return $InputObject[$key]
            }
        }
        if ([string]$Name -match 'id$') {
            foreach ($key in @($InputObject.Keys)) {
                if ([string]$key -ieq 'Id') {
                    return $InputObject[$key]
                }
            }
        }
        return $null
    }

    $property = $InputObject.PSObject.Properties[$Name]
    if ($null -ne $property) {
        return $property.Value
    }
    if ([string]$Name -match 'id$') {
        $idProperty = $InputObject.PSObject.Properties['Id']
        if ($null -ne $idProperty) {
            return $idProperty.Value
        }
    }
    return $null
}

function Get-AlmSecurityLookupId {
    <#
    .SYNOPSIS
        Normalizes a lookup value to its GUID string.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Value)

    if ($null -eq $Value) {
        return ''
    }
    if ($Value -is [guid]) {
        return $Value.ToString()
    }
    if ($Value -is [string]) {
        return $Value.Trim()
    }

    $id = Get-AlmSecurityValue -InputObject $Value -Name 'Id'
    if ($null -eq $id -and $Value -is [System.Collections.IDictionary]) {
        $id = Get-AlmSecurityValue -InputObject $Value -Name 'id'
    }
    if ($null -eq $id) {
        $idProperty = $Value.PSObject.Properties['Id']
        if ($null -ne $idProperty) {
            $id = $idProperty.Value
        }
    }
    if ($null -eq $id) {
        return ''
    }
    return [string]$id
}

function ConvertTo-AlmSecurityStringArray {
    <#
    .SYNOPSIS
        Converts a string or enumerable value to a trimmed string array.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][string]$Label,
        [switch]$AllowEmpty
    )

    if ($null -eq $Value) {
        if ($AllowEmpty) { return @() }
        throw "$Label must not be empty."
    }
    if ($Value -is [string]) {
        $items = @($Value)
    }
    elseif ($Value -is [System.Collections.IDictionary] -or $Value -isnot [System.Collections.IEnumerable]) {
        throw "$Label must be a string or an array of strings."
    }
    else {
        $items = @($Value)
    }

    $result = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $items) {
        if ($item -isnot [string] -or [string]::IsNullOrWhiteSpace($item)) {
            throw "$Label must contain non-empty strings."
        }
        $result.Add($item.Trim())
    }
    if (-not $AllowEmpty -and $result.Count -eq 0) {
        throw "$Label must not be empty."
    }
    return @($result.ToArray())
}

function ConvertTo-AlmSecurityPrincipal {
    <#
    .SYNOPSIS
        Validates and normalizes one principal reference.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][string]$Label,
        [switch]$RequireUser
    )

    if ($Value -isnot [System.Collections.IDictionary]) {
        throw "$Label must be a hashtable with type and name."
    }

    $type = [string](Get-AlmSecurityValue -InputObject $Value -Name 'type')
    $type = $type.Trim()
    if ($type -in @('User', 'user')) { $type = 'User' }
    elseif ($type -in @('Team', 'team')) { $type = 'Team' }
    else { throw "$Label.type must be 'User' or 'Team'." }
    if ($RequireUser -and $type -ne 'User') {
        throw "$Label must target a User."
    }

    $name = [string](Get-AlmSecurityValue -InputObject $Value -Name 'name')
    if ([string]::IsNullOrWhiteSpace($name)) {
        throw "$Label.name must not be empty."
    }

    $businessUnit = [string](Get-AlmSecurityValue -InputObject $Value -Name 'businessUnit')
    if ($type -eq 'User' -and -not [string]::IsNullOrWhiteSpace($businessUnit)) {
        throw "$Label.businessUnit is only valid for a Team principal."
    }

    $systemManaged = $false
    $systemManagedValue = Get-AlmSecurityValue -InputObject $Value -Name 'systemManaged'
    if ($null -ne $systemManagedValue) {
        if ($systemManagedValue -isnot [bool]) {
            throw "$Label.systemManaged must be a boolean."
        }
        $systemManaged = [bool]$systemManagedValue
    }
    if ($type -eq 'User' -and $systemManaged) {
        throw "$Label.systemManaged is only valid for a Team principal."
    }

    return [pscustomobject]@{
        Type          = $type
        Name          = $name.Trim()
        BusinessUnit  = $businessUnit.Trim()
        SystemManaged = $systemManaged
    }
}

function ConvertTo-AlmSecurityTeamReference {
    <#
    .SYNOPSIS
        Validates a team membership target, which may be a name or a hashtable.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][string]$Label
    )

    if ($Value -is [string]) {
        if ([string]::IsNullOrWhiteSpace($Value)) { throw "$Label must not be empty." }
        return [pscustomobject]@{ Name = $Value.Trim(); BusinessUnit = '' }
    }
    if ($Value -isnot [System.Collections.IDictionary]) {
        throw "$Label must be a team name or a hashtable with name and optional businessUnit."
    }
    $name = [string](Get-AlmSecurityValue -InputObject $Value -Name 'name')
    if ([string]::IsNullOrWhiteSpace($name)) { throw "$Label.name must not be empty." }
    if ($null -ne (Get-AlmSecurityValue -InputObject $Value -Name 'systemManaged')) {
        throw "$Label does not support systemManaged. Owner-team membership cannot target a system-managed team."
    }
    return [pscustomobject]@{
        Name         = $name.Trim()
        BusinessUnit = ([string](Get-AlmSecurityValue -InputObject $Value -Name 'businessUnit')).Trim()
    }
}

function Get-AlmSecurityAssignmentConfiguration {
    <#
    .SYNOPSIS
        Validates securityAssignments and returns normalized runtime data.
    .DESCRIPTION
        Missing or null securityAssignments is a no-op. Known collections are
        validated strictly. Unknown properties are ignored at runtime so setup can
        preserve them for future compatibility. Rule order is retained.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    if (-not $Config.Contains('securityAssignments') -or $null -eq $Config['securityAssignments']) {
        return [pscustomobject]@{
            IsConfigured        = $false
            ExcludeEnvironments = @()
            MaxParallel          = 1
            SecurityRoles        = @()
            ColumnSecurityProfiles = @()
            TeamMemberships      = @()
            RuleCount            = 0
        }
    }

    $raw = $Config['securityAssignments']
    if ($raw -isnot [System.Collections.IDictionary]) {
        throw 'securityAssignments must be a hashtable.'
    }

    $excludeEnvironments = @()
    if ($raw.Contains('excludeEnvironments') -and $null -ne $raw['excludeEnvironments']) {
        $excludeEnvironments = @(ConvertTo-AlmSecurityStringArray `
                -Value $raw['excludeEnvironments'] `
                -Label 'securityAssignments.excludeEnvironments' `
                -AllowEmpty)
    }

    $maxParallel = 1
    if ($raw.Contains('maxParallel') -and $null -ne $raw['maxParallel']) {
        $parsed = 0
        if (-not [int]::TryParse([string]$raw['maxParallel'], [ref]$parsed) -or $parsed -lt 1 -or $parsed -gt 8) {
            throw 'securityAssignments.maxParallel must be an integer from 1 to 8.'
        }
        $maxParallel = $parsed
    }

    $roles = [System.Collections.Generic.List[object]]::new()
    if ($raw.Contains('securityRoles') -and $null -ne $raw['securityRoles']) {
        $rawRoles = $raw['securityRoles']
        if ($rawRoles -is [System.Collections.IDictionary] -or $rawRoles -is [string] -or $rawRoles -isnot [System.Collections.IEnumerable]) {
            throw 'securityAssignments.securityRoles must be an array of hashtables.'
        }
        $index = 0
        foreach ($entry in @($rawRoles)) {
            $label = "securityAssignments.securityRoles[$index]"
            if ($entry -isnot [System.Collections.IDictionary]) {
                throw "$label must be a hashtable."
            }
            $mode = [string](Get-AlmSecurityValue -InputObject $entry -Name 'mode')
            if ([string]::IsNullOrWhiteSpace($mode)) { $mode = 'Add' }
            switch -Regex ($mode.Trim()) {
                '^(?i)add$' { $mode = 'Add' }
                '^(?i)replace$' { $mode = 'Replace' }
                '^(?i)remove$' { $mode = 'Remove' }
                default { throw "$label.mode must be Add, Replace or Remove." }
            }

            $roleBusinessUnit = ([string](Get-AlmSecurityValue -InputObject $entry -Name 'roleBusinessUnit')).Trim()
            $roleNames = @(ConvertTo-AlmSecurityStringArray `
                    -Value (Get-AlmSecurityValue -InputObject $entry -Name 'roles') `
                    -Label "$label.roles")
            $seenRoles = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($roleName in $roleNames) {
                if (-not $seenRoles.Add($roleName)) {
                    throw "$label.roles contains duplicate role '$roleName'."
                }
            }

            $principal = ConvertTo-AlmSecurityPrincipal `
                -Value (Get-AlmSecurityValue -InputObject $entry -Name 'principal') `
                -Label "$label.principal"
            if ($mode -in @('Replace', 'Remove') -and $principal.Type -eq 'User' -and [string]::IsNullOrWhiteSpace($roleBusinessUnit)) {
                throw "$label.roleBusinessUnit is required for a User principal with mode $mode."
            }
            if ($mode -eq 'Replace' -and $principal.Type -eq 'Team' -and $principal.SystemManaged) {
                throw "$label cannot use Replace with a system-managed team."
            }

            $roles.Add([pscustomobject]@{
                    Index             = $index
                    Mode              = $mode
                    RoleBusinessUnit  = $roleBusinessUnit
                    Roles             = @($roleNames)
                    Principal         = $principal
                })
            $index++
        }
    }

    $profiles = [System.Collections.Generic.List[object]]::new()
    if ($raw.Contains('columnSecurityProfiles') -and $null -ne $raw['columnSecurityProfiles']) {
        $rawProfiles = $raw['columnSecurityProfiles']
        if ($rawProfiles -is [System.Collections.IDictionary] -or $rawProfiles -is [string] -or $rawProfiles -isnot [System.Collections.IEnumerable]) {
            throw 'securityAssignments.columnSecurityProfiles must be an array of hashtables.'
        }
        $index = 0
        foreach ($entry in @($rawProfiles)) {
            $label = "securityAssignments.columnSecurityProfiles[$index]"
            if ($entry -isnot [System.Collections.IDictionary]) {
                throw "$label must be a hashtable."
            }
            if ($null -ne (Get-AlmSecurityValue -InputObject $entry -Name 'mode')) {
                throw "$label.mode is not supported. Column security profile assignments are additive."
            }
            $name = [string](Get-AlmSecurityValue -InputObject $entry -Name 'name')
            if ([string]::IsNullOrWhiteSpace($name)) {
                throw "$label.name must not be empty."
            }
            $principal = ConvertTo-AlmSecurityPrincipal `
                -Value (Get-AlmSecurityValue -InputObject $entry -Name 'principal') `
                -Label "$label.principal"
            $profiles.Add([pscustomobject]@{
                    Index     = $index
                    Name      = $name.Trim()
                    Principal = $principal
                })
            $index++
        }
    }

    $memberships = [System.Collections.Generic.List[object]]::new()
    if ($raw.Contains('teamMemberships') -and $null -ne $raw['teamMemberships']) {
        $rawMemberships = $raw['teamMemberships']
        if ($rawMemberships -is [System.Collections.IDictionary] -or $rawMemberships -is [string] -or $rawMemberships -isnot [System.Collections.IEnumerable]) {
            throw 'securityAssignments.teamMemberships must be an array of hashtables.'
        }
        $index = 0
        foreach ($entry in @($rawMemberships)) {
            $label = "securityAssignments.teamMemberships[$index]"
            if ($entry -isnot [System.Collections.IDictionary]) {
                throw "$label must be a hashtable."
            }
            if ($null -ne (Get-AlmSecurityValue -InputObject $entry -Name 'mode')) {
                throw "$label.mode is not supported. Team membership is additive."
            }
            $team = ConvertTo-AlmSecurityTeamReference `
                -Value (Get-AlmSecurityValue -InputObject $entry -Name 'team') `
                -Label "$label.team"
            $principal = ConvertTo-AlmSecurityPrincipal `
                -Value (Get-AlmSecurityValue -InputObject $entry -Name 'principal') `
                -Label "$label.principal" `
                -RequireUser
            $memberships.Add([pscustomobject]@{
                    Index     = $index
                    Team      = $team
                    Principal = $principal
                })
            $index++
        }
    }

    $ruleCount = $roles.Count + $profiles.Count + $memberships.Count
    return [pscustomobject]@{
        IsConfigured           = ($ruleCount -gt 0)
        ExcludeEnvironments    = @($excludeEnvironments)
        MaxParallel            = $maxParallel
        SecurityRoles          = @($roles.ToArray())
        ColumnSecurityProfiles = @($profiles.ToArray())
        TeamMemberships        = @($memberships.ToArray())
        RuleCount              = $ruleCount
    }
}

function Test-AlmSecurityAssignmentEnvironmentExcluded {
    <#
    .SYNOPSIS
        Tests whether an environment name matches an exclusion pattern.
    .DESCRIPTION
        Patterns are case-insensitive PowerShell wildcards matched with -like.
        A missing environment name fails when exclusions are configured so a
        target cannot accidentally receive assignments it meant to skip.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][string[]]$ExcludeEnvironments = @(),
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = ''
    )

    if (@($ExcludeEnvironments).Count -eq 0) {
        return [pscustomobject]@{ Excluded = $false; Pattern = '' }
    }
    if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
        throw 'ALM_ENVIRONMENT_NAME is required when securityAssignments.excludeEnvironments is configured.'
    }

    foreach ($pattern in @($ExcludeEnvironments)) {
        if ($EnvironmentName -like $pattern) {
            return [pscustomobject]@{ Excluded = $true; Pattern = [string]$pattern }
        }
    }
    return [pscustomobject]@{ Excluded = $false; Pattern = '' }
}

function Get-AlmSecurityBusinessUnitCatalog {
    <#
    .SYNOPSIS
        Reads business units once for role and team resolution.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowNull()]$Connection)

    $records = @(Get-DataverseRecord -Connection $Connection -TableName 'businessunit' -Columns @('businessunitid', 'name', 'parentbusinessunitid'))
    $byName = @{}
    $byId = @{}
    $root = $null
    foreach ($record in $records) {
        $id = Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $record -Name 'businessunitid')
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        $name = [string](Get-AlmSecurityValue -InputObject $record -Name 'name')
        $item = [pscustomobject]@{ Id = $id; Name = $name; ParentId = Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $record -Name 'parentbusinessunitid') }
        $byId[$id] = $item
        if (-not [string]::IsNullOrWhiteSpace($name)) {
            if (-not $byName.ContainsKey($name)) { $byName[$name] = [System.Collections.Generic.List[object]]::new() }
            $byName[$name].Add($item)
        }
        if ([string]::IsNullOrWhiteSpace($item.ParentId)) { $root = $item }
    }
    return [pscustomobject]@{
        ById   = $byId
        ByName = $byName
        Root   = $root
    }
}

function Find-AlmSecurityBusinessUnit {
    <#
    .SYNOPSIS
        Resolves one business unit by name or returns the root unit.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyString()][string]$Name = '',
        [Parameter(Mandatory)]$Catalog
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        if ($null -eq $Catalog.Root) {
            return [pscustomobject]@{ Status = 'NotAssessed'; Reason = 'The root business unit could not be identified.'; BusinessUnit = $null }
        }
        return [pscustomobject]@{ Status = 'Assessed'; Reason = ''; BusinessUnit = $Catalog.Root }
    }

    if (-not $Catalog.ByName.ContainsKey($Name)) {
        return [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Business unit '$Name' was not found."; BusinessUnit = $null }
    }
    $matchedRecords = @($Catalog.ByName[$Name])
    if ($matchedRecords.Count -ne 1) {
        return [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Business unit '$Name' matched $($matchedRecords.Count) units; use a unique name."; BusinessUnit = $null }
    }
    return [pscustomobject]@{ Status = 'Assessed'; Reason = ''; BusinessUnit = $matchedRecords[0] }
}

function Resolve-AlmSecurityUser {
    <#
    .SYNOPSIS
        Resolves one system user by UPN.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Upn,
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][hashtable]$Cache,
        [Parameter(Mandatory)]$BusinessUnitCatalog
    )

    $key = $Upn.ToLowerInvariant()
    if ($Cache.ContainsKey($key)) { return $Cache[$key] }

    $records = @(Get-DataverseRecord -Connection $Connection -TableName 'systemuser' -FilterValues @{ domainname = $Upn } -Columns @('systemuserid', 'domainname', 'fullname', 'isdisabled', 'businessunitid'))
    $matchedRecords = @($records | Where-Object {
            [string](Get-AlmSecurityValue -InputObject $_ -Name 'domainname') -ieq $Upn
        })
    if ($matchedRecords.Count -eq 0) {
        $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = "User '$Upn' was not found."; User = $null }
    }
    elseif ($matchedRecords.Count -gt 1) {
        $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = "User '$Upn' matched more than one system user."; User = $null }
    }
    else {
        $record = $matchedRecords[0]
        $result = [pscustomobject]@{
            Status = 'Assessed'
            Reason = ''
            User   = [pscustomobject]@{
                Id           = Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $record -Name 'systemuserid')
                Name         = [string](Get-AlmSecurityValue -InputObject $record -Name 'domainname')
                DisplayName  = [string](Get-AlmSecurityValue -InputObject $record -Name 'fullname')
                Disabled     = [bool](Get-AlmSecurityValue -InputObject $record -Name 'isdisabled')
                BusinessUnitId = Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $record -Name 'businessunitid')
            }
        }
        $bu = $BusinessUnitCatalog.ById[$result.User.BusinessUnitId]
        if ($null -ne $bu) { $result.User | Add-Member -NotePropertyName BusinessUnit -NotePropertyValue $bu.Name -Force }
        else { $result.User | Add-Member -NotePropertyName BusinessUnit -NotePropertyValue '' -Force }
    }
    $Cache[$key] = $result
    return $result
}

function Resolve-AlmSecurityTeam {
    <#
    .SYNOPSIS
        Resolves one team by name with optional business-unit and system-managed selectors.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter()][AllowEmptyString()][string]$BusinessUnitName = '',
        [Parameter()][bool]$SystemManaged = $false,
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][hashtable]$Cache,
        [Parameter(Mandatory)]$BusinessUnitCatalog,
        [Parameter()][switch]$RequireOwnerTeam
    )

    $key = '{0}|{1}|{2}|{3}' -f $Name.ToLowerInvariant(), $BusinessUnitName.ToLowerInvariant(), $SystemManaged, [bool]$RequireOwnerTeam
    if ($Cache.ContainsKey($key)) { return $Cache[$key] }

    $records = @(Get-DataverseRecord -Connection $Connection -TableName 'team' -FilterValues @{ name = $Name } -Columns @('teamid', 'name', 'businessunitid', 'teamtype', 'isdefault', 'systemmanaged'))
    $matchedRecords = @($records | Where-Object {
            [string](Get-AlmSecurityValue -InputObject $_ -Name 'name') -ieq $Name
        })

    if (-not [string]::IsNullOrWhiteSpace($BusinessUnitName)) {
        $unit = Find-AlmSecurityBusinessUnit -Name $BusinessUnitName -Catalog $BusinessUnitCatalog
        if ($unit.Status -ne 'Assessed') {
            $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = $unit.Reason; Team = $null }
            $Cache[$key] = $result
            return $result
        }
        $matchedRecords = @($matchedRecords | Where-Object {
                (Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $_ -Name 'businessunitid')) -eq $unit.BusinessUnit.Id
            })
    }

    if ($matchedRecords.Count -eq 0) {
        $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Team '$Name' was not found."; Team = $null }
    }
    elseif ($matchedRecords.Count -gt 1) {
        $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Team '$Name' matched $($matchedRecords.Count) teams; use businessUnit to disambiguate."; Team = $null }
    }
    else {
        $record = $matchedRecords[0]
        $teamType = [int](Get-AlmSecurityValue -InputObject $record -Name 'teamtype')
        $isDefault = [bool](Get-AlmSecurityValue -InputObject $record -Name 'isdefault')
        $isSystemManaged = [bool](Get-AlmSecurityValue -InputObject $record -Name 'systemmanaged')
        $isSystem = $isDefault -or $isSystemManaged
        $businessUnitId = Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $record -Name 'businessunitid')
        $unit = $BusinessUnitCatalog.ById[$businessUnitId]
        $team = [pscustomobject]@{
            Id            = Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $record -Name 'teamid')
            Name          = [string](Get-AlmSecurityValue -InputObject $record -Name 'name')
            BusinessUnitId = $businessUnitId
            BusinessUnit  = if ($null -ne $unit) { $unit.Name } else { '' }
            TeamType      = $teamType
            IsDefault     = $isDefault
            SystemManaged = $isSystem
        }

        if ($RequireOwnerTeam -and ($teamType -ne 0 -or $isSystem)) {
            $kind = if ($isSystem) { 'a system-managed/default team' } elseif ($teamType -eq 1) { 'an access team' } else { 'an Entra group team' }
            $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Team '$Name' is $kind; owner-team membership requires a regular owner team."; Team = $null }
        }
        elseif ($SystemManaged -and -not $isSystem) {
            $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Team '$Name' is not system-managed; remove systemManaged = `$true or select a different team."; Team = $null }
        }
        elseif (-not $SystemManaged -and $isSystem) {
            $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Team '$Name' is a system-managed default team. Set principal.systemManaged = `$true to target it deliberately."; Team = $null }
        }
        elseif (-not $RequireOwnerTeam -and $teamType -eq 1) {
            $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Team '$Name' is an access team; access teams do not take role or column-profile assignments."; Team = $null }
        }
        else {
            $result = [pscustomobject]@{ Status = 'Assessed'; Reason = ''; Team = $team }
        }
    }

    $Cache[$key] = $result
    return $result
}

function Get-AlmSecurityRoleCatalog {
    <#
    .SYNOPSIS
        Reads the role copies for one business unit.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$BusinessUnitId,
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][hashtable]$Cache
    )

    if ($Cache.ContainsKey($BusinessUnitId)) { return $Cache[$BusinessUnitId] }

    $records = @(Get-DataverseRecord -Connection $Connection -TableName 'role' -FilterValues @{ businessunitid = $BusinessUnitId } -Columns @('roleid', 'name', 'isautoassigned'))
    $byId = @{}
    $byName = @{}
    foreach ($record in $records) {
        $id = Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $record -Name 'roleid')
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        $name = [string](Get-AlmSecurityValue -InputObject $record -Name 'name')
        $item = [pscustomobject]@{
            Id           = $id
            Name         = $name
            AutoAssigned = [bool](Get-AlmSecurityValue -InputObject $record -Name 'isautoassigned')
        }
        $byId[$id] = $item
        if (-not $byName.ContainsKey($name)) { $byName[$name] = [System.Collections.Generic.List[object]]::new() }
        $byName[$name].Add($item)
    }
    $catalog = [pscustomobject]@{ ById = $byId; ByName = $byName }
    $Cache[$BusinessUnitId] = $catalog
    return $catalog
}

function Resolve-AlmSecurityRole {
    <#
    .SYNOPSIS
        Resolves a role name inside one business unit's role catalog.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Catalog
    )

    if (-not $Catalog.ByName.ContainsKey($Name)) {
        return [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Role '$Name' was not found in the selected business unit."; Role = $null }
    }
    $matchedRecords = @($Catalog.ByName[$Name])
    if ($matchedRecords.Count -ne 1) {
        return [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Role '$Name' matched $($matchedRecords.Count) roles in the selected business unit."; Role = $null }
    }
    return [pscustomobject]@{ Status = 'Assessed'; Reason = ''; Role = $matchedRecords[0] }
}

function Resolve-AlmSecurityProfile {
    <#
    .SYNOPSIS
        Resolves a column security profile by name.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][hashtable]$Cache
    )

    $key = $Name.ToLowerInvariant()
    if ($Cache.ContainsKey($key)) { return $Cache[$key] }
    $records = @(Get-DataverseRecord -Connection $Connection -TableName 'fieldsecurityprofile' -FilterValues @{ name = $Name } -Columns @('fieldsecurityprofileid', 'name'))
    $matchedRecords = @($records | Where-Object { [string](Get-AlmSecurityValue -InputObject $_ -Name 'name') -ieq $Name })
    if ($matchedRecords.Count -eq 0) {
        $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Column security profile '$Name' was not found."; Profile = $null }
    }
    elseif ($matchedRecords.Count -gt 1) {
        $result = [pscustomobject]@{ Status = 'NotAssessed'; Reason = "Column security profile '$Name' matched more than one profile."; Profile = $null }
    }
    else {
        $result = [pscustomobject]@{
            Status  = 'Assessed'
            Reason  = ''
            Profile = [pscustomobject]@{
                Id   = Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $matchedRecords[0] -Name 'fieldsecurityprofileid')
                Name = [string](Get-AlmSecurityValue -InputObject $matchedRecords[0] -Name 'name')
            }
        }
    }
    $Cache[$key] = $result
    return $result
}

function Get-AlmSecurityCurrentRoleIds {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the role ID collection for one principal.')]
    [OutputType([object[]])]
    <#
    .SYNOPSIS
        Reads direct role IDs for one user or team.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('User', 'Team')][string]$PrincipalType,
        [Parameter(Mandatory)][string]$PrincipalId,
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][hashtable]$Cache
    )

    $key = "$PrincipalType|$PrincipalId"
    if ($Cache.ContainsKey($key)) { return $Cache[$key] }
    $table = if ($PrincipalType -eq 'User') { 'systemuserroles' } else { 'teamroles' }
    $filter = if ($PrincipalType -eq 'User') { @{ systemuserid = $PrincipalId } } else { @{ teamid = $PrincipalId } }
    $records = @(Get-DataverseRecord -Connection $Connection -TableName $table -FilterValues $filter -Columns @('roleid'))
    $ids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($record in $records) {
        $id = Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $record -Name 'roleid')
        if (-not [string]::IsNullOrWhiteSpace($id)) { [void]$ids.Add($id) }
    }
    $Cache[$key] = $ids
    return , $ids
}

function Get-AlmSecurityCurrentProfileIds {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the profile ID collection for one principal.')]
    [OutputType([object[]])]
    <#
    .SYNOPSIS
        Reads direct column security profile IDs for one user or team.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('User', 'Team')][string]$PrincipalType,
        [Parameter(Mandatory)][string]$PrincipalId,
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][hashtable]$Cache
    )

    $key = "$PrincipalType|$PrincipalId"
    if ($Cache.ContainsKey($key)) { return $Cache[$key] }
    $table = if ($PrincipalType -eq 'User') { 'systemuserprofiles' } else { 'teamprofiles' }
    $filter = if ($PrincipalType -eq 'User') { @{ systemuserid = $PrincipalId } } else { @{ teamid = $PrincipalId } }
    $records = @(Get-DataverseRecord -Connection $Connection -TableName $table -FilterValues $filter -Columns @('fieldsecurityprofileid'))
    $ids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($record in $records) {
        $id = Get-AlmSecurityLookupId (Get-AlmSecurityValue -InputObject $record -Name 'fieldsecurityprofileid')
        if (-not [string]::IsNullOrWhiteSpace($id)) { [void]$ids.Add($id) }
    }
    $Cache[$key] = $ids
    return , $ids
}

function Get-AlmSecurityCurrentTeamMembership {
    [OutputType([bool])]
    <#
    .SYNOPSIS
        Tests whether a user is already a direct member of one owner team.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TeamId,
        [Parameter(Mandatory)][string]$UserId,
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][hashtable]$Cache
    )

    $key = "$TeamId|$UserId"
    if ($Cache.ContainsKey($key)) { return [bool]$Cache[$key] }
    $record = Get-DataverseRecord -Connection $Connection -TableName 'teammembership' -FilterValues @{ teamid = $TeamId; systemuserid = $UserId } -Top 1
    $exists = $null -ne $record
    $Cache[$key] = $exists
    return $exists
}

function New-AlmSecurityRuleResult {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory result object; it does not change external state.')]
    <#
    .SYNOPSIS
        Creates one normalized rule result for the plan.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$Sequence,
        [Parameter(Mandatory)][string]$Collection,
        [Parameter(Mandatory)][int]$CollectionIndex,
        [Parameter(Mandatory)][string]$Type,
        [Parameter(Mandatory)][string]$PrincipalType,
        [Parameter(Mandatory)][string]$PrincipalName,
        [Parameter()][string]$PrincipalId = '',
        [Parameter()][string]$PrincipalUrl = '',
        [Parameter()][string]$Mode = '',
        [Parameter()][string]$RoleBusinessUnit = '',
        [Parameter()][string]$RoleBusinessUnitId = '',
        [Parameter()][string]$ResourceName = '',
        [Parameter()][string]$ResourceId = '',
        [Parameter()][string]$GroupKey = '',
        [Parameter()][string]$Status = 'Assessed',
        [Parameter()][string]$Reason = '',
        [Parameter()][object[]]$Changes = @()
    )

    return [pscustomobject]@{
        Sequence          = $Sequence
        Collection        = $Collection
        CollectionIndex   = $CollectionIndex
        Type              = $Type
        Mode              = $Mode
        PrincipalType     = $PrincipalType
        PrincipalName     = $PrincipalName
        PrincipalId       = $PrincipalId
        PrincipalUrl      = $PrincipalUrl
        RoleBusinessUnit  = $RoleBusinessUnit
        RoleBusinessUnitId = $RoleBusinessUnitId
        ResourceName      = $ResourceName
        ResourceId        = $ResourceId
        GroupKey          = $GroupKey
        Status            = $Status
        Reason            = $Reason
        Changes           = @($Changes)
    }
}

function Get-AlmSecurityAssignmentPlan {
    <#
    .SYNOPSIS
        Builds a read-only plan for configured security assignments.
    .DESCRIPTION
        Resolves every principal and resource, reads current direct associations,
        and simulates rules in configuration order so Replace/Add/Remove results
        match sequential deployment. The result is suitable for both DEPLOY and
        Environment Analysis. It never writes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $configuration = Get-AlmSecurityAssignmentConfiguration -Config $Config
    $exclusion = Test-AlmSecurityAssignmentEnvironmentExcluded `
        -ExcludeEnvironments $configuration.ExcludeEnvironments `
        -EnvironmentName $EnvironmentName

    if ($exclusion.Excluded) {
        return [pscustomobject]@{
            EnvironmentName = $EnvironmentName
            Excluded        = $true
            ExcludedBy      = $exclusion.Pattern
            Status          = 'Excluded'
            RuleCount       = $configuration.RuleCount
            MaxParallel     = $configuration.MaxParallel
            Rules           = @()
            Groups          = @()
            ChangeCounts    = [pscustomobject]@{ Add = 0; Remove = 0; NoChange = 0 }
        }
    }

    if ($configuration.RuleCount -eq 0) {
        return [pscustomobject]@{
            EnvironmentName = $EnvironmentName
            Excluded        = $false
            ExcludedBy      = ''
            Status          = 'NotConfigured'
            RuleCount       = 0
            MaxParallel     = $configuration.MaxParallel
            Rules           = @()
            Groups          = @()
            ChangeCounts    = [pscustomobject]@{ Add = 0; Remove = 0; NoChange = 0 }
        }
    }

    $businessUnitCatalog = Get-AlmSecurityBusinessUnitCatalog -Connection $Connection
    $userCache = @{}
    $teamCache = @{}
    $roleCatalogCache = @{}
    $profileCache = @{}
    $currentRoleCache = @{}
    $currentProfileCache = @{}
    $membershipCache = @{}
    $roleState = @{}
    $profileState = @{}
    $membershipState = @{}
    $ruleResults = [System.Collections.Generic.List[object]]::new()
    $sequence = 0

    foreach ($rule in @($configuration.SecurityRoles)) {
        $sequence++
        $principal = $rule.Principal
        $principalResult = if ($principal.Type -eq 'User') {
            Resolve-AlmSecurityUser -Upn $principal.Name -Connection $Connection -Cache $userCache -BusinessUnitCatalog $businessUnitCatalog
        }
        else {
            Resolve-AlmSecurityTeam -Name $principal.Name -BusinessUnitName $principal.BusinessUnit -SystemManaged $principal.SystemManaged -Connection $Connection -Cache $teamCache -BusinessUnitCatalog $businessUnitCatalog
        }
        if ($principalResult.Status -ne 'Assessed') {
            $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'securityRoles' -CollectionIndex $rule.Index -Type 'SecurityRole' -Mode $rule.Mode -PrincipalType $principal.Type -PrincipalName $principal.Name -RoleBusinessUnit $rule.RoleBusinessUnit -Status 'NotAssessed' -Reason $principalResult.Reason))
            continue
        }

        $principalId = if ($principal.Type -eq 'User') { $principalResult.User.Id } else { $principalResult.Team.Id }
        $dataverseHost = ([string]$env:DATAVERSE_URL -replace '^https?://', '').TrimEnd('/')
        if ([string]::IsNullOrWhiteSpace($dataverseHost)) {
            $principalUrl = ''
        }
        elseif ($principal.Type -eq 'User') {
            $principalUrl = "https://$dataverseHost/main.aspx?pagetype=entityrecord&etn=systemuser&id=$principalId"
        }
        else {
            $principalUrl = "https://$dataverseHost/main.aspx?pagetype=entityrecord&etn=team&id=$principalId"
        }

        $roleBusinessUnit = $rule.RoleBusinessUnit
        if ([string]::IsNullOrWhiteSpace($roleBusinessUnit) -and $principal.Type -eq 'Team') {
            $roleBusinessUnit = $principalResult.Team.BusinessUnit
        }
        if ([string]::IsNullOrWhiteSpace($roleBusinessUnit)) {
            if ($rule.Mode -eq 'Add') {
                $root = Find-AlmSecurityBusinessUnit -Name '' -Catalog $businessUnitCatalog
                if ($root.Status -ne 'Assessed') {
                    $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'securityRoles' -CollectionIndex $rule.Index -Type 'SecurityRole' -Mode $rule.Mode -PrincipalType $principal.Type -PrincipalName $principal.Name -PrincipalId $principalId -Status 'NotAssessed' -Reason $root.Reason))
                    continue
                }
                $roleBusinessUnit = $root.BusinessUnit.Name
            }
            else {
                $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'securityRoles' -CollectionIndex $rule.Index -Type 'SecurityRole' -Mode $rule.Mode -PrincipalType $principal.Type -PrincipalName $principal.Name -PrincipalId $principalId -Status 'NotAssessed' -Reason 'roleBusinessUnit is required for Replace and Remove with a User principal.'))
                continue
            }
        }

        $unit = Find-AlmSecurityBusinessUnit -Name $roleBusinessUnit -Catalog $businessUnitCatalog
        if ($unit.Status -ne 'Assessed') {
            $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'securityRoles' -CollectionIndex $rule.Index -Type 'SecurityRole' -Mode $rule.Mode -PrincipalType $principal.Type -PrincipalName $principal.Name -PrincipalId $principalId -RoleBusinessUnit $roleBusinessUnit -Status 'NotAssessed' -Reason $unit.Reason))
            continue
        }
        if ($principal.Type -eq 'Team' -and $principalResult.Team.BusinessUnitId -ne $unit.BusinessUnit.Id) {
            $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'securityRoles' -CollectionIndex $rule.Index -Type 'SecurityRole' -Mode $rule.Mode -PrincipalType $principal.Type -PrincipalName $principal.Name -PrincipalId $principalId -RoleBusinessUnit $roleBusinessUnit -Status 'NotAssessed' -Reason 'A team principal can only receive roles from its own business unit.'))
            continue
        }

        $roleCatalog = Get-AlmSecurityRoleCatalog -BusinessUnitId $unit.BusinessUnit.Id -Connection $Connection -Cache $roleCatalogCache
        $resolvedRoles = [System.Collections.Generic.List[object]]::new()
        $roleFailure = ''
        foreach ($roleName in @($rule.Roles)) {
            $resolved = Resolve-AlmSecurityRole -Name $roleName -Catalog $roleCatalog
            if ($resolved.Status -ne 'Assessed') { $roleFailure = $resolved.Reason; break }
            $resolvedRoles.Add($resolved.Role)
        }
        if (-not [string]::IsNullOrWhiteSpace($roleFailure)) {
            $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'securityRoles' -CollectionIndex $rule.Index -Type 'SecurityRole' -Mode $rule.Mode -PrincipalType $principal.Type -PrincipalName $principal.Name -PrincipalId $principalId -PrincipalUrl $principalUrl -RoleBusinessUnit $roleBusinessUnit -RoleBusinessUnitId $unit.BusinessUnit.Id -Status 'NotAssessed' -Reason $roleFailure))
            continue
        }

        $principalKey = if ($principal.Type -eq 'User') { "User|$principalId" } else { "Team|$principalId" }
        $stateKey = "$principalKey|$($unit.BusinessUnit.Id)"
        if (-not $roleState.ContainsKey($stateKey)) {
            $current = Get-AlmSecurityCurrentRoleIds -PrincipalType $principal.Type -PrincipalId $principalId -Connection $Connection -Cache $currentRoleCache
            $roleState[$stateKey] = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            $crossBusinessUnitRole = $false
            foreach ($currentRoleId in @($current)) {
                if ($roleCatalog.ById.ContainsKey($currentRoleId)) {
                    [void]$roleState[$stateKey].Add($currentRoleId)
                }
                elseif ($principal.Type -eq 'Team') {
                    $crossBusinessUnitRole = $true
                    break
                }
            }
            if ($crossBusinessUnitRole) {
                $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'securityRoles' -CollectionIndex $rule.Index -Type 'SecurityRole' -Mode $rule.Mode -PrincipalType $principal.Type -PrincipalName $principal.Name -PrincipalId $principalId -PrincipalUrl $principalUrl -RoleBusinessUnit $roleBusinessUnit -RoleBusinessUnitId $unit.BusinessUnit.Id -Status 'NotAssessed' -Reason "Team '$($principal.Name)' has a direct role from another business unit; inspect it before using role rules."))
                continue
            }
        }

        $changes = [System.Collections.Generic.List[object]]::new()
        $desiredIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($resolvedRole in $resolvedRoles) { [void]$desiredIds.Add($resolvedRole.Id) }

        if ($rule.Mode -eq 'Add') {
            foreach ($resolvedRole in $resolvedRoles) {
                $assigned = $roleState[$stateKey].Contains($resolvedRole.Id)
                $changes.Add([pscustomobject]@{ Action = if ($assigned) { 'NoChange' } else { 'Add' }; Name = $resolvedRole.Name; Id = $resolvedRole.Id; CurrentlyAssigned = $assigned })
                if (-not $assigned) { [void]$roleState[$stateKey].Add($resolvedRole.Id) }
            }
        }
        elseif ($rule.Mode -eq 'Remove') {
            foreach ($resolvedRole in $resolvedRoles) {
                $assigned = $roleState[$stateKey].Contains($resolvedRole.Id)
                $changes.Add([pscustomobject]@{ Action = if ($assigned) { 'Remove' } else { 'NoChange' }; Name = $resolvedRole.Name; Id = $resolvedRole.Id; CurrentlyAssigned = $assigned })
                if ($assigned) { [void]$roleState[$stateKey].Remove($resolvedRole.Id) }
            }
        }
        else {
            foreach ($currentId in @($roleState[$stateKey])) {
                if (-not $desiredIds.Contains($currentId)) {
                    $currentRole = $roleCatalog.ById[$currentId]
                    $changes.Add([pscustomobject]@{ Action = 'Remove'; Name = $currentRole.Name; Id = $currentId; CurrentlyAssigned = $true })
                }
            }
            foreach ($resolvedRole in $resolvedRoles) {
                $assigned = $roleState[$stateKey].Contains($resolvedRole.Id)
                $changes.Add([pscustomobject]@{ Action = if ($assigned) { 'NoChange' } else { 'Add' }; Name = $resolvedRole.Name; Id = $resolvedRole.Id; CurrentlyAssigned = $assigned })
            }
            $roleState[$stateKey] = [System.Collections.Generic.HashSet[string]]::new([string[]]@($desiredIds), [System.StringComparer]::OrdinalIgnoreCase)
        }

        $removingAutoAssigned = @($changes | Where-Object {
                $_.Action -eq 'Remove' -and $roleCatalog.ById.ContainsKey($_.Id) -and $roleCatalog.ById[$_.Id].AutoAssigned
            })
        if ($removingAutoAssigned.Count -gt 0) {
            Write-Warning "Security role rule $sequence will remove auto-assigned role(s) $((@($removingAutoAssigned | ForEach-Object { $_.Name }))) for '$($principal.Name)'. Include them in roles if that is not intended."
        }

        $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'securityRoles' -CollectionIndex $rule.Index -Type 'SecurityRole' -Mode $rule.Mode -PrincipalType $principal.Type -PrincipalName $principal.Name -PrincipalId $principalId -PrincipalUrl $principalUrl -RoleBusinessUnit $roleBusinessUnit -RoleBusinessUnitId $unit.BusinessUnit.Id -GroupKey $principalKey -Changes @($changes.ToArray())))
    }

    foreach ($rule in @($configuration.ColumnSecurityProfiles)) {
        $sequence++
        $principal = $rule.Principal
        $principalResult = if ($principal.Type -eq 'User') {
            Resolve-AlmSecurityUser -Upn $principal.Name -Connection $Connection -Cache $userCache -BusinessUnitCatalog $businessUnitCatalog
        }
        else {
            Resolve-AlmSecurityTeam -Name $principal.Name -BusinessUnitName $principal.BusinessUnit -SystemManaged $principal.SystemManaged -Connection $Connection -Cache $teamCache -BusinessUnitCatalog $businessUnitCatalog
        }
        if ($principalResult.Status -ne 'Assessed') {
            $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'columnSecurityProfiles' -CollectionIndex $rule.Index -Type 'ColumnSecurityProfile' -PrincipalType $principal.Type -PrincipalName $principal.Name -ResourceName $rule.Name -Status 'NotAssessed' -Reason $principalResult.Reason))
            continue
        }
        $principalId = if ($principal.Type -eq 'User') { $principalResult.User.Id } else { $principalResult.Team.Id }
        $profileResult = Resolve-AlmSecurityProfile -Name $rule.Name -Connection $Connection -Cache $profileCache
        if ($profileResult.Status -ne 'Assessed') {
            $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'columnSecurityProfiles' -CollectionIndex $rule.Index -Type 'ColumnSecurityProfile' -PrincipalType $principal.Type -PrincipalName $principal.Name -PrincipalId $principalId -ResourceName $rule.Name -Status 'NotAssessed' -Reason $profileResult.Reason))
            continue
        }
        $principalKey = if ($principal.Type -eq 'User') { "User|$principalId" } else { "Team|$principalId" }
        $stateKey = $principalKey
        if (-not $profileState.ContainsKey($stateKey)) {
            $profileState[$stateKey] = Get-AlmSecurityCurrentProfileIds -PrincipalType $principal.Type -PrincipalId $principalId -Connection $Connection -Cache $currentProfileCache
        }
        $assigned = $profileState[$stateKey].Contains($profileResult.Profile.Id)
        $changes = @([pscustomobject]@{ Action = if ($assigned) { 'NoChange' } else { 'Add' }; Name = $profileResult.Profile.Name; Id = $profileResult.Profile.Id; CurrentlyAssigned = $assigned })
        if (-not $assigned) { [void]$profileState[$stateKey].Add($profileResult.Profile.Id) }
        $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'columnSecurityProfiles' -CollectionIndex $rule.Index -Type 'ColumnSecurityProfile' -PrincipalType $principal.Type -PrincipalName $principal.Name -PrincipalId $principalId -GroupKey $principalKey -ResourceName $rule.Name -ResourceId $profileResult.Profile.Id -Changes $changes))
    }

    foreach ($rule in @($configuration.TeamMemberships)) {
        $sequence++
        $principal = $rule.Principal
        $userResult = Resolve-AlmSecurityUser -Upn $principal.Name -Connection $Connection -Cache $userCache -BusinessUnitCatalog $businessUnitCatalog
        if ($userResult.Status -ne 'Assessed') {
            $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'teamMemberships' -CollectionIndex $rule.Index -Type 'TeamMembership' -PrincipalType 'User' -PrincipalName $principal.Name -ResourceName $rule.Team.Name -Status 'NotAssessed' -Reason $userResult.Reason))
            continue
        }
        if ($userResult.User.Disabled) {
            $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'teamMemberships' -CollectionIndex $rule.Index -Type 'TeamMembership' -PrincipalType 'User' -PrincipalName $principal.Name -PrincipalId $userResult.User.Id -ResourceName $rule.Team.Name -Status 'NotAssessed' -Reason "User '$($principal.Name)' is disabled; disabled users cannot be added to an owner team."))
            continue
        }
        $teamResult = Resolve-AlmSecurityTeam -Name $rule.Team.Name -BusinessUnitName $rule.Team.BusinessUnit -Connection $Connection -Cache $teamCache -BusinessUnitCatalog $businessUnitCatalog -RequireOwnerTeam
        if ($teamResult.Status -ne 'Assessed') {
            $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'teamMemberships' -CollectionIndex $rule.Index -Type 'TeamMembership' -PrincipalType 'User' -PrincipalName $principal.Name -PrincipalId $userResult.User.Id -ResourceName $rule.Team.Name -Status 'NotAssessed' -Reason $teamResult.Reason))
            continue
        }
        $principalKey = "User|$($userResult.User.Id)"
        $membershipKey = "$($teamResult.Team.Id)|$($userResult.User.Id)"
        if (-not $membershipState.ContainsKey($membershipKey)) {
            $membershipState[$membershipKey] = Get-AlmSecurityCurrentTeamMembership `
                -TeamId $teamResult.Team.Id `
                -UserId $userResult.User.Id `
                -Connection $Connection `
                -Cache $membershipCache
        }
        $assigned = [bool]$membershipState[$membershipKey]
        $changes = @([pscustomobject]@{ Action = if ($assigned) { 'NoChange' } else { 'Add' }; Name = $userResult.User.Name; Id = $userResult.User.Id; CurrentlyAssigned = $assigned })
        if (-not $assigned) { $membershipState[$membershipKey] = $true }
        $ruleResults.Add((New-AlmSecurityRuleResult -Sequence $sequence -Collection 'teamMemberships' -CollectionIndex $rule.Index -Type 'TeamMembership' -PrincipalType 'User' -PrincipalName $principal.Name -PrincipalId $userResult.User.Id -GroupKey $principalKey -ResourceName $teamResult.Team.Name -ResourceId $teamResult.Team.Id -Changes $changes))
    }

    $assessed = @($ruleResults | Where-Object { $_.Status -eq 'Assessed' }).Count
    $notAssessed = $ruleResults.Count - $assessed
    $planStatus = if ($notAssessed -eq 0) { 'Assessed' } elseif ($assessed -eq 0) { 'NotAssessed' } else { 'PartiallyAssessed' }
    $changeCounts = [pscustomobject]@{
        Add      = @($ruleResults | ForEach-Object { $_.Changes } | Where-Object { $_.Action -eq 'Add' }).Count
        Remove   = @($ruleResults | ForEach-Object { $_.Changes } | Where-Object { $_.Action -eq 'Remove' }).Count
        NoChange = @($ruleResults | ForEach-Object { $_.Changes } | Where-Object { $_.Action -eq 'NoChange' }).Count
    }

    $groups = @(
        foreach ($group in @($ruleResults | Where-Object { $_.Status -eq 'Assessed' } | Group-Object -Property GroupKey)) {
            if ([string]::IsNullOrWhiteSpace($group.Name)) { continue }
            [pscustomobject]@{
                Key    = $group.Name
                Label  = if ($group.Group[0].PrincipalType -eq 'User') { "User $($group.Group[0].PrincipalName)" } else { "Team $($group.Group[0].PrincipalName)" }
                Rules  = @($group.Group | Sort-Object Sequence)
            }
        }
    )

    return [pscustomobject]@{
        EnvironmentName = $EnvironmentName
        Excluded        = $false
        ExcludedBy      = ''
        Status          = $planStatus
        RuleCount       = $configuration.RuleCount
        MaxParallel     = $configuration.MaxParallel
        Rules           = @($ruleResults.ToArray())
        Groups          = @($groups)
        ChangeCounts    = $changeCounts
    }
}

function Invoke-AlmSecurityAssignmentAssociation {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Internal deployment helper; the caller has already approved the plan.')]
    <#
    .SYNOPSIS
        Adds one association after checking it does not already exist.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][string]$TableName,
        [Parameter(Mandatory)][hashtable]$Keys,
        [Parameter(Mandatory)][string]$Label
    )

    $existing = Get-DataverseRecord -Connection $Connection -TableName $TableName -FilterValues $Keys -Top 1
    if ($null -ne $existing) {
        Write-Host "Already present: $Label"
        return
    }
    Write-Host "Adding: $Label"
    $Keys | Set-DataverseRecord -Connection $Connection -TableName $TableName -CreateOnly
}

function Remove-AlmSecurityAssignmentAssociation {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Internal deployment helper; the caller has already approved the plan.')]
    <#
    .SYNOPSIS
        Removes one association after checking it exists.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][string]$TableName,
        [Parameter(Mandatory)][hashtable]$Keys,
        [Parameter(Mandatory)][string]$Label
    )

    $existing = Get-DataverseRecord -Connection $Connection -TableName $TableName -FilterValues $Keys -Top 1
    if ($null -eq $existing) {
        Write-Host "Not assigned: $Label"
        return
    }
    Write-Host "Removing: $Label"
    $existing | Remove-DataverseRecord -Connection $Connection -TableName $TableName -IfExists
}

function Invoke-AlmSecurityAssignmentGroup {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Internal deployment helper; the caller has already approved the plan.')]
    <#
    .SYNOPSIS
        Applies the changes for one principal in plan order.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rules,
        [Parameter(Mandatory)][AllowNull()]$Connection
    )

    foreach ($rule in @($Rules | Sort-Object Sequence)) {
        $ruleMode = if ($null -ne $rule.PSObject.Properties['Mode']) { [string]$rule.Mode } else { '' }
        $modeLabel = if ([string]::IsNullOrWhiteSpace($ruleMode)) { '' } else { " $ruleMode" }
        Write-Host "##[group]Security assignment: $($rule.Type)$modeLabel for $($rule.PrincipalType) '$($rule.PrincipalName)'"
        try {
            switch ($rule.Type) {
                'SecurityRole' {
                    $table = if ($rule.PrincipalType -eq 'User') { 'systemuserroles' } else { 'teamroles' }
                    $ownerColumn = if ($rule.PrincipalType -eq 'User') { 'systemuserid' } else { 'teamid' }
                    foreach ($change in @($rule.Changes)) {
                        if ($change.Action -eq 'NoChange') { continue }
                        $keys = @{ $ownerColumn = $rule.PrincipalId; roleid = $change.Id }
                        $label = "role '$($change.Name)' to $($rule.PrincipalType.ToLower()) '$($rule.PrincipalName)'"
                        if ($change.Action -eq 'Add') {
                            Invoke-AlmSecurityAssignmentAssociation -Connection $Connection -TableName $table -Keys $keys -Label $label
                        }
                        else {
                            Remove-AlmSecurityAssignmentAssociation -Connection $Connection -TableName $table -Keys $keys -Label $label
                        }
                    }
                }
                'ColumnSecurityProfile' {
                    $table = if ($rule.PrincipalType -eq 'User') { 'systemuserprofiles' } else { 'teamprofiles' }
                    $ownerColumn = if ($rule.PrincipalType -eq 'User') { 'systemuserid' } else { 'teamid' }
                    foreach ($change in @($rule.Changes)) {
                        if ($change.Action -eq 'NoChange') { continue }
                        $keys = @{ $ownerColumn = $rule.PrincipalId; fieldsecurityprofileid = $change.Id }
                        $label = "column security profile '$($change.Name)' to $($rule.PrincipalType.ToLower()) '$($rule.PrincipalName)'"
                        if ($change.Action -eq 'Add') {
                            Invoke-AlmSecurityAssignmentAssociation -Connection $Connection -TableName $table -Keys $keys -Label $label
                        }
                        else {
                            Remove-AlmSecurityAssignmentAssociation -Connection $Connection -TableName $table -Keys $keys -Label $label
                        }
                    }
                }
                'TeamMembership' {
                    foreach ($change in @($rule.Changes)) {
                        if ($change.Action -eq 'NoChange') { continue }
                        $keys = @{ teamid = $rule.ResourceId; systemuserid = $rule.PrincipalId }
                        $label = "user '$($rule.PrincipalName)' to team '$($rule.ResourceName)'"
                        if ($change.Action -eq 'Add') {
                            Invoke-AlmSecurityAssignmentAssociation -Connection $Connection -TableName 'teammembership' -Keys $keys -Label $label
                        }
                        else {
                            Remove-AlmSecurityAssignmentAssociation -Connection $Connection -TableName 'teammembership' -Keys $keys -Label $label
                        }
                    }
                }
            }
        }
        finally {
            Write-Host '##[endgroup]'
        }
    }
}

function Invoke-AlmSecurityAssignmentPlan {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Deployment entry point; the surrounding pipeline has already approved the operation.')]
    <#
    .SYNOPSIS
        Applies a fully assessed security assignment plan.
    .DESCRIPTION
        Refuses to write when any rule is not assessed. Groups run sequentially
        per principal and may run in parallel for distinct principals up to
        maxParallel. A failed group stops new groups; already running groups may
        finish, and the deployment fails with the failed principal reported.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Plan,
        [Parameter(Mandatory)][AllowNull()]$Connection
    )

    if ($Plan.Excluded) {
        Write-Host "Security assignments skipped for '$($Plan.EnvironmentName)': matches exclude pattern '$($Plan.ExcludedBy)'."
        return
    }
    if ($Plan.Status -eq 'NotConfigured') {
        return
    }
    $unassessed = @($Plan.Rules | Where-Object { $_.Status -ne 'Assessed' })
    if ($unassessed.Count -gt 0) {
        $details = @($unassessed | ForEach-Object {
                "rule $($_.Sequence) ($($_.Type) for '$($_.PrincipalName)'): $($_.Reason)"
            }) -join [Environment]::NewLine
        throw "Security assignments cannot be applied because some rules could not be assessed.$([Environment]::NewLine)$details"
    }
    if (@($Plan.Groups).Count -eq 0) {
        return
    }

    $module = Get-Module -Name 'Rnwood.Dataverse.Data.PowerShell' -ErrorAction SilentlyContinue | Select-Object -First 1
    $modulePath = if ($null -ne $module) { $module.Path } else { '' }
    $maxParallel = [int]$Plan.MaxParallel
    if ($maxParallel -gt 1 -and [string]::IsNullOrWhiteSpace($modulePath) -and @($Plan.Groups).Count -gt 1) {
        Write-Warning 'Parallel security assignments require the Rnwood.Dataverse.Data.PowerShell module. Running sequentially.'
        $maxParallel = 1
    }
    if ($maxParallel -gt 1 -and @($Plan.Groups).Count -gt 1 -and $null -ne $Connection) {
        $cloneMethod = $Connection.GetType().GetMethods() | Where-Object {
            $_.Name -eq 'Clone' -and $_.GetParameters().Count -eq 1
        } | Select-Object -First 1
        if (-not $cloneMethod) {
            Write-Warning 'Parallel security assignments require a cloneable Dataverse connection. Running sequentially.'
            $maxParallel = 1
        }
    }

    $jobs = @(
        foreach ($group in @($Plan.Groups)) {
            [pscustomobject]@{
                Name              = $group.Key
                Label             = "Security assignments for $($group.Label)"
                DependsOn         = @()
                DependsOnProvided = $true
                ForceSequential   = $false
                Rules             = @($group.Rules)
                ScriptPath        = $script:AlmSecurityAssignmentScriptPath
                Action            = {
                    param($Task, $Client)
                    . $Task.ScriptPath
                    Invoke-AlmSecurityAssignmentGroup -Rules $Task.Rules -Connection $Client
                }
            }
        }
    )

    Invoke-AlmDataJobPhase `
        -Jobs $jobs `
        -Phase 'Security' `
        -MaxParallel $maxParallel `
        -Connection $Connection `
        -ModulePath $modulePath
}
