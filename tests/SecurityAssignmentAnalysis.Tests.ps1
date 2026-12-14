BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/security-assignments.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/security-assignments.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/security-assignment-impact.ps1')

    function Get-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester mock signature.')]
        [CmdletBinding()]
        param($Connection, $TableName, $FilterValues, $Columns, $Top)
    }

    $script:records = @{
        businessunit = @([pscustomobject]@{ businessunitid = 'bu-root'; name = 'Root'; parentbusinessunitid = $null })
        systemuser = @([pscustomobject]@{ systemuserid = 'user-1'; domainname = 'maker@example.com'; fullname = 'Maker'; isdisabled = $false; businessunitid = 'bu-root' })
        team = @()
        role = @([pscustomobject]@{ roleid = 'role-a'; name = 'Role A'; businessunitid = 'bu-root'; isautoassigned = $false })
        fieldsecurityprofile = @()
        systemuserroles = @()
        teamroles = @()
        systemuserprofiles = @()
        teamprofiles = @()
        teammembership = @()
    }
    $env:DATAVERSE_URL = 'https://example.crm.dynamics.com'
}

Describe 'Security assignment analysis integration' {
    BeforeEach {
        Mock Get-DataverseRecord {
            param($Connection, $TableName, $FilterValues, $Columns, $Top)
            $null = @($Connection, $Columns)
            $rows = @($script:records[$TableName])
            if ($null -ne $FilterValues) {
                foreach ($key in @($FilterValues.Keys)) {
                    $expected = $FilterValues[$key]
                    $rows = @($rows | Where-Object { [string](Get-AlmSecurityValue -InputObject $_ -Name ([string]$key)) -ieq [string]$expected })
                }
            }
            if ($Top -eq 1) { return @($rows | Select-Object -First 1) }
            return @($rows)
        }
    }

    It 'returns the shared plan and an unsupported inventory entry for a missing role' {
        $config = @{
            securityAssignments = @{
                securityRoles = @(
                    @{ mode = 'Add'; roleBusinessUnit = 'Root'; roles = @('Missing Role'); principal = @{ type = 'User'; name = 'maker@example.com' } }
                )
            }
        }
        $impact = Get-AnalysisSecurityAssignmentImpact -Config $config -Connection $null -EnvironmentName 'TEST'
        $impact.Plan.Status | Should -Be 'NotAssessed'
        $impact.UnsupportedItems.Count | Should -Be 1
        $impact.UnsupportedItems[0].Type | Should -Be 'SecurityRoleAssignment'
        $impact.UnsupportedItems[0].ConfigPath | Should -Be 'securityAssignments.securityRoles[0]'
    }

    It 'reports an excluded environment as excluded' {
        $config = @{
            securityAssignments = @{
                excludeEnvironments = @('BUILD-*')
                securityRoles = @(
                    @{ mode = 'Add'; roleBusinessUnit = 'Root'; roles = @('Role A'); principal = @{ type = 'User'; name = 'maker@example.com' } }
                )
            }
        }
        $impact = Get-AnalysisSecurityAssignmentImpact -Config $config -Connection $null -EnvironmentName 'BUILD-VAL'
        $impact.Plan.Status | Should -Be 'Excluded'
        $impact.Plan.ExcludedBy | Should -Be 'BUILD-*'
        $impact.UnsupportedItems.Count | Should -Be 0
    }

    It 'renders assessed changes and unassessed rules' {
        $plan = [pscustomobject]@{
            Status = 'PartiallyAssessed'
            ExcludedBy = ''
            ChangeCounts = [pscustomobject]@{ Add = 1; Remove = 1; NoChange = 0 }
            Rules = @(
                [pscustomobject]@{
                    Sequence = 1
                    Mode = 'Add'
                    Type = 'SecurityRole'
                    PrincipalType = 'Team'
                    PrincipalName = 'Team A'
                    RoleBusinessUnit = 'Root'
                    PrincipalUrl = 'https://example.crm.dynamics.com/main.aspx'
                    Changes = @([pscustomobject]@{ Action = 'Add'; Name = 'Role A' })
                    Status = 'Assessed'
                    Reason = ''
                }
                [pscustomobject]@{
                    Sequence = 2
                    Mode = 'Remove'
                    Type = 'SecurityRole'
                    PrincipalType = 'User'
                    PrincipalName = 'maker@example.com'
                    RoleBusinessUnit = 'Root'
                    PrincipalUrl = ''
                    Changes = @([pscustomobject]@{ Action = 'Remove'; Name = 'Role B' })
                    Status = 'NotAssessed'
                    Reason = 'Role B was not found.'
                }
            )
        }
        $report = [pscustomobject]@{ DeploymentImpact = [pscustomobject]@{ SecurityAssignments = $plan } }
        $lines = [System.Collections.Generic.List[string]]::new()
        Add-AnalysisSecurityAssignmentReportSection -Lines $lines -Report $report
        ($lines -join "`n") | Should -Match '### Security assignments'
        ($lines -join "`n") | Should -Match '1 addition\(s\), 1 removal\(s\)'
        ($lines -join "`n") | Should -Match 'Role B was not found'
    }

    It 'reports an excluded section without a change table' {
        $plan = [pscustomobject]@{ Status = 'Excluded'; ExcludedBy = 'BUILD-*'; ChangeCounts = [pscustomobject]@{ Add = 0; Remove = 0; NoChange = 0 }; Rules = @() }
        $report = [pscustomobject]@{ DeploymentImpact = [pscustomobject]@{ SecurityAssignments = $plan } }
        $lines = [System.Collections.Generic.List[string]]::new()
        Add-AnalysisSecurityAssignmentReportSection -Lines $lines -Report $report
        $text = $lines -join "`n"
        $text | Should -Match 'Assessment: \*\*Excluded\*\*'
        $text | Should -Match 'BUILD-\*'
        $text | Should -Not -Match '\| Change \|'
    }

    It 'wraps the exclusion pattern in a Markdown code span' {
        $plan = [pscustomobject]@{ Status = 'Excluded'; ExcludedBy = 'BUILD-*'; ChangeCounts = [pscustomobject]@{ Add = 0; Remove = 0; NoChange = 0 }; Rules = @() }
        $report = [pscustomobject]@{ DeploymentImpact = [pscustomobject]@{ SecurityAssignments = $plan } }
        $lines = [System.Collections.Generic.List[string]]::new()
        Add-AnalysisSecurityAssignmentReportSection -Lines $lines -Report $report
        $lines | Should -Contain 'These assignments are skipped in this environment by pattern `BUILD-*`.'
        ($lines -join "`n") | Should -Not -Match 'ExcludedBy'
    }

    It 'reports an excluded plan in the deployment impact summary' {
        $report = [pscustomobject]@{
            Builds = [pscustomobject]@{ Baseline = [pscustomobject]@{ Id = '' }; Candidate = [pscustomobject]@{ Id = '' } }
            Drift = [pscustomobject]@{ Status = 'Assessed'; ConfirmedFindingCount = 0; Solutions = @() }
            DeploymentImpact = [pscustomobject]@{
                Status = 'Assessed'
                PossibleRiskCount = 0
                Solutions = @()
                Data = [pscustomobject]@{ Counts = [pscustomobject]@{ Create = 0; Update = 0; Delete = 0; Deactivate = 0 } }
                Infrastructure = [pscustomobject]@{ Operations = @() }
                SecurityAssignments = [pscustomobject]@{
                    Status = 'Excluded'
                    ChangeCounts = [pscustomobject]@{ Add = 0; Remove = 0; NoChange = 0 }
                }
            }
            GeneratedAtUtc = '2026-01-01T00:00:00Z'
            EnvironmentName = 'BUILD-VAL'
        }
        $lines = [System.Collections.Generic.List[string]]::new()
        . (Join-Path (Split-Path $PSScriptRoot -Parent) 'pipelines/scripts/environment-analysis/report/solution-impact.ps1')
        Add-AnalysisSolutionReportSection -Lines $lines -Report $report
        $summary = $lines -join "`n"
        $summary | Should -Match 'security assignments excluded'
        $summary | Should -Not -Match '0 security assignment changes'
    }

    It 'adds the security change count to the deployment impact summary' {
        $report = [pscustomobject]@{
            Builds = [pscustomobject]@{ Baseline = [pscustomobject]@{ Id = '' }; Candidate = [pscustomobject]@{ Id = '' } }
            Drift = [pscustomobject]@{ Status = 'Assessed'; ConfirmedFindingCount = 0; Solutions = @() }
            DeploymentImpact = [pscustomobject]@{
                Status = 'Assessed'
                PossibleRiskCount = 0
                Solutions = @()
                Data = [pscustomobject]@{ Counts = [pscustomobject]@{ Create = 0; Update = 0; Delete = 0; Deactivate = 0 } }
                Infrastructure = [pscustomobject]@{ Operations = @() }
                SecurityAssignments = [pscustomobject]@{
                    Status = 'Assessed'
                    ChangeCounts = [pscustomobject]@{ Add = 1; Remove = 0; NoChange = 0 }
                }
            }
            GeneratedAtUtc = '2026-01-01T00:00:00Z'
            EnvironmentName = 'TEST'
        }
        $lines = [System.Collections.Generic.List[string]]::new()
        . (Join-Path (Split-Path $PSScriptRoot -Parent) 'pipelines/scripts/environment-analysis/report/solution-impact.ps1')
        Add-AnalysisSolutionReportSection -Lines $lines -Report $report
        ($lines -join "`n") | Should -Match '1 security assignment change'
    }
}
