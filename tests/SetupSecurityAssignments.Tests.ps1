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

    It 'shows rule IDs and applies suppressions in the review table' {
        $configuration = @{
            excludeEnvironments = @('*')
            securityRoles       = @(@{ mode = 'Replace'; roles = @('Role A'); principal = @{ type = 'User'; name = 'user@example.com' } })
        }
        $script:securityReviewBlock = $null
        Mock Get-SetupWebHost { return [pscustomobject]@{} }
        Mock Add-SetupWebContentBlock { param($Block) $script:securityReviewBlock = $Block }
        Show-SetupSecurityAssignmentReview `
            -Configuration $configuration `
            -Suppressions @(@{ id = 'ALM-027'; scope = 'global'; reason = 'Accepted exclusion.' })
        $script:securityReviewBlock.columns | Should -Be @('Severity', 'Rule', 'Scope', 'Message')
        @($script:securityReviewBlock.rows | Where-Object { $_[1] -eq 'ALM-027' }).Count | Should -Be 0
        @($script:securityReviewBlock.rows | Where-Object { $_[1] -eq 'ALM-029' }).Count | Should -Be 1
    }

    It 'rejects duplicate role names and de-duplicates manual entry' {
        $issues = @(Get-SetupSecurityAssignmentIssue -Configuration @{
                securityRoles = @(
                    @{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A', 'role a'); principal = @{ type = 'User'; name = 'user@example.com' } }
                )
            })
        @($issues | Where-Object Severity -eq 'Error' | Where-Object Message -Match 'duplicate').Count | Should -Be 1

        Mock Read-TextWithDefault { return 'Role A, role a, Role B' }
        $roles = Select-SetupSecurityRoleSet -Catalog $null -BusinessUnit '' -HelpDocRelativePath 'docs/usage/security-assignments.md' -HelpRef 'stable'
        $roles | Should -Be @('Role A', 'Role B')
    }

    It 'hides access teams from role and profile pickers' {
        $script:teamItems = @()
        Mock Select-FromMenu {
            param($Title, $Items)
            $null = $Title
            $script:teamItems = @($Items)
            for ($index = 0; $index -lt @($Items).Count; $index++) {
                if ([string]$Items[$index] -match '^Team A ') { return $index }
            }
            return 0
        }
        $catalog = [pscustomobject]@{
            Teams = @(
                [pscustomobject]@{ teamid = 'team-1'; name = 'Team A'; teamtype = 0; isdefault = $false; systemmanaged = $false; SetupBusinessUnitName = 'BU1' }
                [pscustomobject]@{ teamid = 'team-access'; name = 'Access A'; teamtype = 1; isdefault = $false; systemmanaged = $false; SetupBusinessUnitName = 'BU1' }
                [pscustomobject]@{ teamid = 'team-default'; name = 'BU1'; teamtype = 0; isdefault = $true; systemmanaged = $true; SetupBusinessUnitName = 'BU1' }
            )
        }
        $team = Select-SetupSecurityTeam `
            -Catalog $catalog `
            -AllowSystemManaged `
            -HelpDocRelativePath 'docs/usage/security-assignments.md' `
            -HelpRef 'stable'
        $team.Name | Should -Be 'Team A'
        ($script:teamItems -join '|') | Should -Not -Match 'Access A'
    }

    It 'keeps unknown rule and principal properties when a rule is edited' {
        Mock Select-FromMenu { return 0 }
        Mock Select-SetupSecurityPrincipal {
            return [ordered]@{ type = 'Team'; name = 'Team A'; businessUnit = 'BU1' }
        }
        Mock Select-SetupSecurityRoleSet { return @('Role A') }
        $rule = [ordered]@{
            mode             = 'Add'
            roleBusinessUnit = 'BU1'
            roles            = @('Role A')
            principal        = [ordered]@{ type = 'Team'; name = 'Team A'; businessUnit = 'BU1'; extraPrincipal = 'keep' }
            unknownRule      = 'keep'
        }
        $result = Read-SetupSecurityRoleRule `
            -Rule $rule `
            -Catalog $null `
            -HelpDocRelativePath 'docs/usage/security-assignments.md' `
            -HelpRef 'stable'
        $result['unknownRule'] | Should -Be 'keep'
        $result.principal['extraPrincipal'] | Should -Be 'keep'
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

    It 'writes the edited configuration and leaves a repeated write unchanged' {
        $path = Join-Path $TestDrive 'alm-config.psd1'
        Set-Content -LiteralPath $path -Value @'
@{
    provider = 'GitHub'
}
'@ -NoNewline
        $configuration = Get-SetupSecurityAssignmentConfiguration -Config @{}
        $configuration['excludeEnvironments'] = @('BUILD-*')
        $configuration['securityRoles'] = @(
            [ordered]@{
                mode             = 'Add'
                roleBusinessUnit = 'Contoso'
                roles            = @('Contoso App User')
                principal        = [ordered]@{ type = 'Team'; name = 'Contoso App Team' }
            }
        )
        $setting = Get-SetupSecurityAssignmentWriteSetting -Configuration $configuration -Changed
        (Set-AlmConfigSetupSettingsInFile -ConfigPath $path -Settings $setting) | Should -BeTrue
        $parsed = Import-PowerShellDataFile -LiteralPath $path
        $parsed.securityAssignments.securityRoles[0].mode | Should -Be 'Add'
        $parsed.securityAssignments.securityRoles[0].principal.type | Should -Be 'Team'
        $parsed.securityAssignments.excludeEnvironments | Should -Be @('BUILD-*')
        (Set-AlmConfigSetupSettingsInFile -ConfigPath $path -Settings $setting) | Should -BeFalse
    }

    It 'drives the editor through add, options, exclusions, review and done' {
        $script:menuStep = 0
        $script:exclusionStep = 0
        Mock Get-SetupSecurityAssignmentCatalog { return $null }
        Mock Write-Section { }
        Mock Show-SetupSecurityAssignmentReview { }
        Mock Read-YesNo { return $true }
        Mock Read-TextWithDefault {
            param($Prompt, $DefaultValue, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, [switch]$AllowEmpty)
            $null = @($PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, $AllowEmpty)
            switch -Regex ($Prompt) {
                'Maximum parallel' { return '2' }
                'Exclusion pattern' { return 'BUILD-*' }
                'Team name' { return 'Team A' }
                'Team business unit' { return 'BU1' }
                'Role names' { return 'Role A, Role B' }
                'User principal UPN' { return 'user@example.com' }
                'Column security profile name' { return 'Profile A' }
                default { return $DefaultValue }
            }
        }
        Mock Select-MultipleFromMenu { return [pscustomobject]@{ Items = @('Role A'); Cancelled = $false } }
        Mock Select-FromMenu {
            param($Title, $Items)
            switch -Regex ($Title) {
                'Role rule mode' { return 0 }
                'Principal type' { return 1 }
                'Configure security assignments' {
                    $labels = @('Add security role rule', 'Add column security profile rule', 'Add team membership rule', 'Max parallel', 'Excluded environments', 'Review configuration and warnings', 'Done')
                    $label = $labels[[Math]::Min($script:menuStep, $labels.Count - 1)]
                    $script:menuStep++
                    return [Array]::IndexOf($Items, $label)
                }
                'Excluded environments' {
                    if ($script:exclusionStep -eq 0) {
                        $script:exclusionStep++
                        return [Array]::IndexOf($Items, 'Add an exclusion pattern')
                    }
                    return [Array]::IndexOf($Items, 'Done')
                }
                default { return 0 }
            }
        }

        $result = Invoke-SetupSecurityAssignmentEditor `
            -Configuration ([ordered]@{}) `
            -EnvironmentUrl '' `
            -HelpDocRelativePath 'docs/usage/security-assignments.md' `
            -HelpRef 'stable'

        $result.Changed | Should -BeTrue
        @($result.Configuration.securityRoles).Count | Should -Be 1
        @($result.Configuration.columnSecurityProfiles).Count | Should -Be 1
        @($result.Configuration.teamMemberships).Count | Should -Be 1
        $result.Configuration.maxParallel | Should -Be 2
        $result.Configuration.excludeEnvironments | Should -Be @('BUILD-*')
    }

    It 'edits, reorders and removes collection rows' {
        $script:menuStep = 0
        Mock Get-SetupSecurityAssignmentCatalog { return $null }
        Mock Write-Section { }
        Mock Show-SetupSecurityAssignmentReview { }
        Mock Read-YesNo { return $true }
        Mock Read-TextWithDefault {
            param($Prompt, $DefaultValue, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, [switch]$AllowEmpty)
            $null = @($PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, $AllowEmpty)
            switch -Regex ($Prompt) {
                'Team name' { return 'Team A' }
                'Team business unit' { return 'BU1' }
                'Role names' { return 'Role A' }
                default { return $DefaultValue }
            }
        }
        Mock Select-MultipleFromMenu { return [pscustomobject]@{ Items = @('Role A'); Cancelled = $false } }
        Mock Select-FromMenu {
            param($Title, $Items)
            if ($Title -match 'Role rule mode') { return 0 }
            if ($Title -eq 'Principal type') { return 1 }
            if ($Title -match 'Configure security assignments') {
                switch ($script:menuStep) {
                    0 { $script:menuStep++; return 0 }
                    1 { $script:menuStep++; return [pscustomobject]@{ Kind = 'RowAction'; Index = 0; Action = 'MoveDown' } }
                    2 { $script:menuStep++; return [pscustomobject]@{ Kind = 'RowAction'; Index = 0; Action = 'Remove' } }
                    3 { $script:menuStep++; return [pscustomobject]@{ Kind = 'RowAction'; Index = 1; Action = 'Remove' } }
                    4 { $script:menuStep++; return [pscustomobject]@{ Kind = 'RowAction'; Index = 1; Action = 'Remove' } }
                    default { return [Array]::IndexOf($Items, 'Done') }
                }
            }
            return 0
        }

        $configuration = [ordered]@{
            securityRoles = @(
                [ordered]@{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role A'); principal = [ordered]@{ type = 'Team'; name = 'Team A'; businessUnit = 'BU1' } }
                [ordered]@{ mode = 'Add'; roleBusinessUnit = 'BU1'; roles = @('Role B'); principal = [ordered]@{ type = 'Team'; name = 'Team B'; businessUnit = 'BU1' } }
            )
            columnSecurityProfiles = @([ordered]@{ name = 'Profile A'; principal = [ordered]@{ type = 'Team'; name = 'Team A'; businessUnit = 'BU1' } })
            teamMemberships = @([ordered]@{ team = [ordered]@{ name = 'Team A'; businessUnit = 'BU1' }; principal = [ordered]@{ type = 'User'; name = 'user@example.com' } })
            excludeEnvironments = @()
            maxParallel = 1
        }

        $result = Invoke-SetupSecurityAssignmentEditor `
            -Configuration $configuration `
            -EnvironmentUrl '' `
            -HelpDocRelativePath 'docs/usage/security-assignments.md' `
            -HelpRef 'stable'

        $result.Changed | Should -BeTrue
        @($result.Configuration.securityRoles).Count | Should -Be 1
        @($result.Configuration.columnSecurityProfiles).Count | Should -Be 0
        @($result.Configuration.teamMemberships).Count | Should -Be 0
    }

    It 'drives catalog-backed pickers and assignment helpers' {
        Mock Select-FromMenu {
            param($Title)
            if ($Title -eq 'Select the team') { return 1 }
            return 0
        }
        Mock Select-MultipleFromMenu { return [pscustomobject]@{ Items = @('Role A'); Cancelled = $false } }
        Mock Read-YesNo { return $true }

        $catalog = [pscustomobject]@{
            BusinessUnits = @([pscustomobject]@{ businessunitid = 'bu-1'; name = 'BU1'; parentbusinessunitid = $null })
            Teams         = @(
                [pscustomobject]@{ teamid = 'team-1'; name = 'Team A'; businessunitid = 'bu-1'; teamtype = 0; isdefault = $false; systemmanaged = $false; SetupBusinessUnitName = 'BU1' }
                [pscustomobject]@{ teamid = 'team-default'; name = 'BU1'; businessunitid = 'bu-1'; teamtype = 0; isdefault = $true; systemmanaged = $true; SetupBusinessUnitName = 'BU1' }
            )
            Users         = @([pscustomobject]@{ systemuserid = 'user-1'; domainname = 'user@example.com'; fullname = 'User'; isdisabled = $false; businessunitid = 'bu-1' })
            Profiles      = @([pscustomobject]@{ fieldsecurityprofileid = 'profile-1'; name = 'Profile A' })
            Roles         = @([pscustomobject]@{ roleid = 'role-a'; name = 'Role A'; businessunitid = 'bu-1'; isautoassigned = $false })
        }
        $catalog.Teams.Count | Should -Be 2
        (Select-SetupSecurityUser -Catalog $catalog -HelpDocRelativePath 'docs/usage/security-assignments.md' -HelpRef 'stable') | Should -Be 'user@example.com'
        $team = Select-SetupSecurityTeam -Catalog $catalog -AllowSystemManaged -HelpDocRelativePath 'docs/usage/security-assignments.md' -HelpRef 'stable'
        $team.Name | Should -Be 'Team A'
        $profileName = Select-SetupSecurityProfile -Catalog $catalog -HelpDocRelativePath 'docs/usage/security-assignments.md' -HelpRef 'stable'
        $profileName | Should -Be 'Profile A'
        (Select-SetupSecurityBusinessUnit -Catalog $catalog -HelpDocRelativePath 'docs/usage/security-assignments.md' -HelpRef 'stable') | Should -Be 'BU1'
        $roles = Select-SetupSecurityRoleSet -Catalog $catalog -BusinessUnit 'BU1' -HelpDocRelativePath 'docs/usage/security-assignments.md' -HelpRef 'stable'
        $roles | Should -Be @('Role A')
        $principal = Select-SetupSecurityPrincipal -Catalog $catalog -AllowSystemManaged -HelpDocRelativePath 'docs/usage/security-assignments.md' -HelpRef 'stable'
        $principal.type | Should -Be 'User'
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
