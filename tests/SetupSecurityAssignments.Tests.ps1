BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
}

Describe 'Setup security assignments' {
    It 'creates an editable shape while preserving unknown properties' {
        $configuration = Get-SetupSecurityAssignmentConfiguration -Config @{
            securityAssignments = @{
                unknownRoot = 'keep'
                securityRoles = @(@{ mode = 'Add'; unknownRule = 'keep'; roles = @('Role A'); roleBusinessUnit = 'BU1'; principal = @{ type = 'User'; name = 'user@example.com' } })
            }
        }
        $configuration['unknownRoot'] | Should -Be 'keep'
        $configuration['securityRoles'][0]['unknownRule'] | Should -Be 'keep'
        $configuration['columnSecurityProfiles'] | Should -Be @()
        $configuration['excludeEnvironments'] | Should -Be @()
        $configuration['maxParallel'] | Should -Be 1
    }

    It 'validates roles, principals and exact-mode business units' {
        $issues = @(Get-SetupSecurityAssignmentIssue -Configuration @{
                securityRoles = @(
                    @{ mode = 'Replace'; roles = @(); principal = @{ type = 'User'; name = 'user@example.com' } }
                )
            })
        @($issues | Where-Object Severity -eq 'Error').Count | Should -BeGreaterThan 0
        ($issues.Message -join ' ') | Should -Match 'roles'
        ($issues.Message -join ' ') | Should -Match 'roleBusinessUnit'
    }

    It 'blocks Replace on a system-managed team and warns about Replace' {
        $issues = @(Get-SetupSecurityAssignmentIssue -Configuration @{
                securityRoles = @(
                    @{ mode = 'Replace'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'Team'; name = 'BU1'; systemManaged = $true } }
                    @{ mode = 'Replace'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = @{ type = 'User'; name = 'user@example.com' } }
                )
            })
        @($issues | Where-Object Severity -eq 'Error' | Where-Object Message -Match 'system-managed').Count | Should -Be 1
        @($issues | Where-Object Severity -eq 'Warning' | Where-Object Message -Match 'Replace').Count | Should -BeGreaterThan 0
    }

    It 'warns about a global exclusion pattern' {
        $warning = Get-SetupSecurityAssignmentWarning -Configuration @{ excludeEnvironments = @('*') }
        $warning | Should -Match 'warning'
    }

    It 'writes only when changed and writes an empty value after clearing' {
        (Get-SetupSecurityAssignmentWriteSetting -Configuration @{ securityRoles = @() } -Changed:$false) | Should -BeNullOrEmpty
        $setting = Get-SetupSecurityAssignmentWriteSetting -Configuration @{ securityRoles = @() } -Changed
        $setting.securityAssignments | Should -Not -BeNullOrEmpty
        $setting.securityAssignments.securityRoles | Should -Be @()
    }

    It 'classifies the new root key as managed and preserves unknown nested properties' {
        $ownership = @(Get-SetupConfigurationOwnership -Configuration @{
                securityAssignments = @{
                    unknownRoot = 'keep'
                    securityRoles = @(@{
                            mode = 'Add'
                            roleBusinessUnit = 'BU1'
                            roles = @('Role A')
                            unknownRule = 'keep'
                            principal = @{ type = 'User'; name = 'user@example.com'; unknownPrincipal = 'keep' }
                        })
                    columnSecurityProfiles = @()
                    teamMemberships = @()
                    excludeEnvironments = @()
                    maxParallel = 1
                }
            })
        ($ownership | Where-Object { $_.Path -eq 'securityAssignments' } | Select-Object -First 1).Status | Should -Be 'Managed'
        ($ownership | Where-Object { $_.Path -eq 'securityAssignments.unknownRoot' } | Select-Object -First 1).Status | Should -Be 'Preserved'
        ($ownership | Where-Object { $_.Path -eq 'securityAssignments.securityRoles[1].unknownRule' } | Select-Object -First 1).Status | Should -Be 'Preserved'
        ($ownership | Where-Object { $_.Path -eq 'securityAssignments.securityRoles[1].principal.unknownPrincipal' } | Select-Object -First 1).Status | Should -Be 'Preserved'
    }
}
