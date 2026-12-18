BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/security-assignments.ps1')

    function Get-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester mock signature.')]
        [CmdletBinding()]
        param($Connection, $TableName, $FilterValues, $Columns, $Top)
    }
    function Set-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty Pester stub; the mock replaces the body.')]
        [CmdletBinding()]
        param($Connection, $TableName, [Parameter(ValueFromPipeline = $true)]$InputObject, [switch]$CreateOnly)
        process { $null = @($Connection, $TableName, $InputObject, $CreateOnly) }
    }
    function Remove-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty Pester stub; the mock replaces the body.')]
        [CmdletBinding()]
        param($Connection, $TableName, [Parameter(ValueFromPipeline = $true)]$InputObject, [switch]$IfExists)
        process { $null = @($Connection, $TableName, $InputObject, $IfExists) }
    }
    function Invoke-AlmDataJobPhase {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester mock signature.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty Pester stub; the mock replaces the body.')]
        [CmdletBinding()]
        param($Jobs, $Phase, $MaxParallel, $Connection, $ModulePath)
    }
    function Get-Module {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester mock signature.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = 'Pester mock signature for the module lookup.')]
        [CmdletBinding()]
        param($Name, [switch]$ListAvailable)
    }

    function Get-PlanConfig {
        param([hashtable]$Security)
        return @{ securityAssignments = $Security }
    }

    $env:DATAVERSE_URL = 'https://example.crm.dynamics.com'
}

Describe 'Security assignment configuration' {
    It 'treats a missing key as not configured' {
        $configuration = Get-AlmSecurityAssignmentConfiguration -Config @{}
        $configuration.IsConfigured | Should -BeFalse
        $configuration.RuleCount | Should -Be 0
        $configuration.MaxParallel | Should -Be 1
    }

    It 'validates maxParallel and exclusion patterns' {
        { Get-AlmSecurityAssignmentConfiguration -Config @{ securityAssignments = @{ maxParallel = 0 } } } | Should -Throw '*maxParallel*'
        { Get-AlmSecurityAssignmentConfiguration -Config @{ securityAssignments = @{ maxParallel = 9 } } } | Should -Throw '*maxParallel*'
        { Get-AlmSecurityAssignmentConfiguration -Config @{ securityAssignments = @{ excludeEnvironments = @('') } } } | Should -Throw '*excludeEnvironments*'
        (Get-AlmSecurityAssignmentConfiguration -Config @{ securityAssignments = @{ excludeEnvironments = @('BUILD-*', 'DEV-*'); maxParallel = 2 } }).ExcludeEnvironments | Should -Be @('BUILD-*', 'DEV-*')
    }

    It 'requires a role business unit for user Replace and Remove' {
        { Get-AlmSecurityAssignmentConfiguration -Config @{ securityAssignments = @{ securityRoles = @(@{ mode = 'Replace'; roles = @('Role A'); principal = @{ type = 'User'; name = 'user@example.com' } }) } } } | Should -Throw '*roleBusinessUnit*'
        { Get-AlmSecurityAssignmentConfiguration -Config @{ securityAssignments = @{ securityRoles = @(@{ mode = 'Remove'; roles = @('Role A'); principal = @{ type = 'User'; name = 'user@example.com' } }) } } } | Should -Throw '*roleBusinessUnit*'
    }

    It 'rejects Replace on a system-managed team and non-user team membership' {
        { Get-AlmSecurityAssignmentConfiguration -Config @{ securityAssignments = @{ securityRoles = @(@{ mode = 'Replace'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'Team'; name = 'BU1'; systemManaged = $true } }) } } } | Should -Throw '*system-managed*'
        { Get-AlmSecurityAssignmentConfiguration -Config @{ securityAssignments = @{ teamMemberships = @(@{ team = 'Team A'; principal = @{ type = 'Team'; name = 'Team A' } }) } } } | Should -Throw '*User*'
    }

    It 'matches exclusions case-insensitively with wildcards' {
        $result = Test-AlmSecurityAssignmentEnvironmentExcluded -ExcludeEnvironments @('BUILD-*') -EnvironmentName 'build-validation'
        $result.Excluded | Should -BeTrue
        $result.Pattern | Should -Be 'BUILD-*'
    }

    It 'fails closed when exclusions are configured but the environment name is missing' {
        { Test-AlmSecurityAssignmentEnvironmentExcluded -ExcludeEnvironments @('BUILD-*') -EnvironmentName '' } | Should -Throw '*ALM_ENVIRONMENT_NAME*'
    }
}

Describe 'Security assignment planning' {
    BeforeEach {
        $script:records = @{
            businessunit = @(
                [pscustomobject]@{ businessunitid = 'bu-root'; name = 'Root'; parentbusinessunitid = $null }
                [pscustomobject]@{ businessunitid = 'bu-1'; name = 'BU1'; parentbusinessunitid = 'bu-root' }
            )
            systemuser = @(
                [pscustomobject]@{ systemuserid = 'user-1'; domainname = 'maker@example.com'; fullname = 'Maker'; isdisabled = $false; businessunitid = 'bu-root' }
            )
            team = @(
                [pscustomobject]@{ teamid = 'team-1'; name = 'Team A'; businessunitid = 'bu-1'; teamtype = 0; isdefault = $false; systemmanaged = $false }
                [pscustomobject]@{ teamid = 'team-default'; name = 'BU1'; businessunitid = 'bu-1'; teamtype = 0; isdefault = $true; systemmanaged = $true }
                [pscustomobject]@{ teamid = 'team-access'; name = 'Access A'; businessunitid = 'bu-1'; teamtype = 1; isdefault = $false; systemmanaged = $false }
                [pscustomobject]@{ teamid = 'team-group'; name = 'Group A'; businessunitid = 'bu-1'; teamtype = 2; isdefault = $false; systemmanaged = $false }
            )
            role = @(
                [pscustomobject]@{ roleid = 'role-a'; name = 'Role A'; businessunitid = 'bu-1'; isautoassigned = $false }
                [pscustomobject]@{ roleid = 'role-b'; name = 'Role B'; businessunitid = 'bu-1'; isautoassigned = $false }
                [pscustomobject]@{ roleid = 'role-c'; name = 'Role C'; businessunitid = 'bu-1'; isautoassigned = $false }
                [pscustomobject]@{ roleid = 'role-other'; name = 'Other BU Role'; businessunitid = 'bu-root'; isautoassigned = $false }
            )
            fieldsecurityprofile = @(
                [pscustomobject]@{ fieldsecurityprofileid = 'profile-1'; name = 'Field Security' }
            )
            systemuserroles = @()
            teamroles = @()
            systemuserprofiles = @()
            teamprofiles = @()
            teammembership = @()
        }

        Mock Get-DataverseRecord {
            param($Connection, $TableName, $FilterValues, $Columns, $Top)
            $null = @($Connection, $Columns)
            $rows = @($script:records[$TableName])
            if ($null -ne $FilterValues) {
                foreach ($key in @($FilterValues.Keys)) {
                    $expected = $FilterValues[$key]
                    $rows = @($rows | Where-Object {
                            $actual = Get-AlmSecurityValue -InputObject $_ -Name ([string]$key)
                            [string]$actual -ieq [string]$expected
                        })
                }
            }
            if ($Top -eq 1) { return @($rows | Select-Object -First 1) }
            return @($rows)
        }
        Mock Set-DataverseRecord { }
        Mock Remove-DataverseRecord { }
        Mock Invoke-AlmDataJobPhase { }
    }

    It 'plans an Add without changing other roles' {
        $config = Get-PlanConfig @{
            securityRoles = @(
                @{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'User'; name = 'maker@example.com' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        $plan.Status | Should -Be 'Assessed'
        $plan.ChangeCounts.Add | Should -Be 1
        $plan.Rules[0].Changes[0].Action | Should -Be 'Add'
    }

    It 'plans Remove only for assigned roles' {
        $script:records.systemuserroles = @([pscustomobject]@{ systemuserid = 'user-1'; roleid = 'role-a' })
        $config = Get-PlanConfig @{
            securityRoles = @(
                @{ mode = 'Remove'; roleBusinessUnit = 'BU1'; roles = @('Role A', 'Role B'); principal = @{ type = 'User'; name = 'maker@example.com' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        @($plan.Rules[0].Changes | Where-Object Action -eq 'Remove').Count | Should -Be 1
        @($plan.Rules[0].Changes | Where-Object Action -eq 'NoChange').Count | Should -Be 1
    }

    It 'plans Replace as the exact role set in one business unit' {
        $script:records.systemuserroles = @(
            [pscustomobject]@{ systemuserid = 'user-1'; roleid = 'role-a' }
            [pscustomobject]@{ systemuserid = 'user-1'; roleid = 'role-b' }
            [pscustomobject]@{ systemuserid = 'user-1'; roleid = 'role-other' }
        )
        $config = Get-PlanConfig @{
            securityRoles = @(
                @{ mode = 'Replace'; roleBusinessUnit = 'BU1'; roles = @('Role B', 'Role C'); principal = @{ type = 'User'; name = 'maker@example.com' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        ($plan.Rules[0].Changes | Where-Object Action -eq 'Remove').Name | Should -Contain 'Role A'
        ($plan.Rules[0].Changes | Where-Object Action -eq 'Add').Name | Should -Contain 'Role C'
        ($plan.Rules[0].Changes | Where-Object Action -eq 'NoChange').Name | Should -Contain 'Role B'
        ($plan.Rules[0].Changes | Where-Object Action -eq 'Remove').Name | Should -Not -Contain 'Other BU Role'
    }

    It 'simulates Add then Remove sequentially for one principal' {
        $config = Get-PlanConfig @{
            securityRoles = @(
                @{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'User'; name = 'maker@example.com' } }
                @{ mode = 'Remove'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'User'; name = 'maker@example.com' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        $plan.Rules[0].Changes[0].Action | Should -Be 'Add'
        $plan.Rules[1].Changes[0].Action | Should -Be 'Remove'
        $plan.ChangeCounts.Add | Should -Be 1
        $plan.ChangeCounts.Remove | Should -Be 1
    }

    It 'skips an excluded environment without reading records' {
        $config = Get-PlanConfig @{
            excludeEnvironments = @('BUILD-*')
            securityRoles = @(
                @{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'User'; name = 'maker@example.com' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'BUILD-VAL'
        $plan.Status | Should -Be 'Excluded'
        $plan.ExcludedBy | Should -Be 'BUILD-*'
        Should -Invoke Get-DataverseRecord -Times 0 -Exactly
    }

    It 'plans an empty environment name when no exclusions are configured' {
        $plan = Get-AlmSecurityAssignmentPlan -Config @{} -Connection $null -EnvironmentName ''
        $plan.Status | Should -Be 'NotConfigured'
        $plan.Excluded | Should -BeFalse
        Should -Invoke Get-DataverseRecord -Times 0 -Exactly
    }

    It 'plans assignments with an empty environment name when no exclusions are configured' {
        $config = Get-PlanConfig @{
            securityRoles = @(
                @{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'User'; name = 'maker@example.com' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName ''
        $plan.Status | Should -Be 'Assessed'
        $plan.Excluded | Should -BeFalse
        $plan.ChangeCounts.Add | Should -Be 1
        $plan.Rules[0].Changes[0].Action | Should -Be 'Add'
    }

    It 'fails closed for an empty environment name when exclusions are configured' {
        $config = Get-PlanConfig @{
            excludeEnvironments = @('BUILD-*')
            securityRoles = @(
                @{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'User'; name = 'maker@example.com' } }
            )
        }
        { Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName '' } | Should -Throw '*ALM_ENVIRONMENT_NAME*'
    }

    It 'rejects a string reference to a system-managed team but accepts explicit opt-in' {
        $config = Get-PlanConfig @{
            securityRoles = @(
                @{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'Team'; name = 'BU1' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        $plan.Rules[0].Status | Should -Be 'NotAssessed'
        $plan.Rules[0].Reason | Should -Match 'systemManaged'

        $config = Get-PlanConfig @{
            securityRoles = @(
                @{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'Team'; name = 'BU1'; systemManaged = $true } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        $plan.Rules[0].Status | Should -Be 'Assessed'
    }

    It 'rejects team membership on an access team' {
        $config = Get-PlanConfig @{
            teamMemberships = @(
                @{ team = 'Access A'; principal = @{ type = 'User'; name = 'maker@example.com' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        $plan.Rules[0].Status | Should -Be 'NotAssessed'
        $plan.Rules[0].Reason | Should -Match 'owner team'
    }

    It 'tells a default-team membership rule to use an owner team' {
        $config = Get-PlanConfig @{
            teamMemberships = @(
                @{ team = 'BU1'; principal = @{ type = 'User'; name = 'maker@example.com' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        $plan.Rules[0].Status | Should -Be 'NotAssessed'
        $plan.Rules[0].Reason | Should -Match 'regular owner team'
        $plan.Rules[0].Reason | Should -Not -Match 'systemManaged'
    }

    It 'normalizes the Dataverse URL when building principal links' {
        $savedUrl = $env:DATAVERSE_URL
        try {
            $env:DATAVERSE_URL = 'https://example.crm.dynamics.com/'
            $config = Get-PlanConfig @{
                securityRoles = @(
                    @{ mode = 'Add'; roleBusinessUnit = 'Root'; roles = @('Role A'); principal = @{ type = 'User'; name = 'maker@example.com' } }
                )
            }
            $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
            $plan.Rules[0].PrincipalUrl | Should -Be 'https://example.crm.dynamics.com/main.aspx?pagetype=entityrecord&etn=systemuser&id=user-1'
        }
        finally {
            $env:DATAVERSE_URL = $savedUrl
        }
    }

    It 'ignores a team role from another business unit when planning this unit' {
        $script:records.teamroles = @([pscustomobject]@{ teamid = 'team-1'; roleid = 'role-other' })
        $config = Get-PlanConfig @{
            securityRoles = @(
                @{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'Team'; name = 'Team A' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        $plan.Rules[0].Status | Should -Be 'Assessed'
        $plan.ChangeCounts.Add | Should -Be 1
        $plan.ChangeCounts.Remove | Should -Be 0
    }

    It 'allows role assignments on an Entra group team but not manual membership' {
        $config = Get-PlanConfig @{
            securityRoles = @(
                @{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'Team'; name = 'Group A' } }
            )
            teamMemberships = @(
                @{ team = 'Group A'; principal = @{ type = 'User'; name = 'maker@example.com' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        $plan.Rules[0].Status | Should -Be 'Assessed'
        $plan.Rules[1].Status | Should -Be 'NotAssessed'
        $plan.Rules[1].Reason | Should -Match 'owner team'
    }

    It 'plans a column security profile add' {
        $config = Get-PlanConfig @{
            columnSecurityProfiles = @(
                @{ name = 'Field Security'; principal = @{ type = 'Team'; name = 'Team A' } }
            )
        }
        $plan = Get-AlmSecurityAssignmentPlan -Config $config -Connection $null -EnvironmentName 'TEST'
        $plan.Rules[0].Status | Should -Be 'Assessed'
        $plan.Rules[0].Changes[0].Action | Should -Be 'Add'
    }
}

Describe 'Security assignment application' {
    BeforeEach {
        Mock Get-DataverseRecord { return $null }
        Mock Set-DataverseRecord { }
        Mock Remove-DataverseRecord { }
        Mock Invoke-AlmDataJobPhase { }
        Mock Get-Module { return $null }
    }

    It 'applies role and profile changes to the intersect tables' {
        $rules = @(
            [pscustomobject]@{
                Sequence = 1
                Type = 'SecurityRole'
                PrincipalType = 'User'
                PrincipalName = 'maker@example.com'
                PrincipalId = 'user-1'
                Changes = @([pscustomobject]@{ Action = 'Add'; Name = 'Role A'; Id = 'role-a' })
            }
            [pscustomobject]@{
                Sequence = 2
                Type = 'ColumnSecurityProfile'
                PrincipalType = 'User'
                PrincipalName = 'maker@example.com'
                PrincipalId = 'user-1'
                Changes = @([pscustomobject]@{ Action = 'Add'; Name = 'Profile'; Id = 'profile-1' })
            }
        )
        Invoke-AlmSecurityAssignmentGroup -Rules $rules -Connection $null
        Should -Invoke Set-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $TableName -eq 'systemuserroles' -and $InputObject.systemuserid -eq 'user-1' -and $InputObject.roleid -eq 'role-a'
        }
        Should -Invoke Set-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $TableName -eq 'systemuserprofiles' -and $InputObject.systemuserid -eq 'user-1' -and $InputObject.fieldsecurityprofileid -eq 'profile-1'
        }
    }

    It 'removes an existing association through the intersect record' {
        Mock Get-DataverseRecord {
            return [pscustomobject]@{ teamid = 'team-1'; roleid = 'role-a' }
        }
        $rules = @(
            [pscustomobject]@{
                Sequence = 1
                Type = 'SecurityRole'
                PrincipalType = 'Team'
                PrincipalName = 'Team A'
                PrincipalId = 'team-1'
                Changes = @([pscustomobject]@{ Action = 'Remove'; Name = 'Role A'; Id = 'role-a' })
            }
        )
        Invoke-AlmSecurityAssignmentGroup -Rules $rules -Connection $null
        Should -Invoke Remove-DataverseRecord -Times 1 -Exactly -ParameterFilter { $TableName -eq 'teamroles' }
    }

    It 'refuses to apply a plan with an unassessed rule' {
        $plan = [pscustomobject]@{
            Excluded = $false
            Status = 'PartiallyAssessed'
            Rules = @([pscustomobject]@{ Sequence = 1; Type = 'SecurityRole'; PrincipalName = 'missing'; Status = 'NotAssessed'; Reason = 'not found' })
            Groups = @()
            MaxParallel = 1
        }
        { Invoke-AlmSecurityAssignmentPlan -Plan $plan -Connection $null } | Should -Throw '*could not be assessed*'
        Should -Invoke Set-DataverseRecord -Times 0 -Exactly
    }

    It 'passes groups and maxParallel to the job scheduler' {
        $plan = [pscustomobject]@{
            Excluded = $false
            Status = 'Assessed'
            Rules = @()
            Groups = @(
                [pscustomobject]@{ Key = 'User|user-1'; Label = 'User maker'; Rules = @() }
                [pscustomobject]@{ Key = 'User|user-2'; Label = 'User other'; Rules = @() }
            )
            MaxParallel = 2
        }
        Mock Get-Module { return [pscustomobject]@{ Path = 'C:\module\Rnwood.Dataverse.Data.PowerShell.psd1' } }
        Invoke-AlmSecurityAssignmentPlan -Plan $plan -Connection $null
        Should -Invoke Invoke-AlmDataJobPhase -Times 1 -Exactly -ParameterFilter {
            $Phase -eq 'Security' -and $MaxParallel -eq 2 -and @($Jobs).Count -eq 2
        }
    }
}
