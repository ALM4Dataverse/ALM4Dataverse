BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
}

Describe 'Module configuration review under strict mode' {
    BeforeEach { Set-StrictMode -Version Latest }
    AfterEach { Set-StrictMode -Off }

    It 'accepts null parameters without hiding other validation issues' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; parameters = $null })
        }

        $issues = @(Get-SetupModuleConfigurationIssue -Configuration $configuration)
        $issues.Message | Should -Contain 'Module 1 must define a valid deployment scope.'
        $issues.Message | Should -Not -Contain 'Module 1 parameters must be a hashtable.'
    }

    It 'reports missing required fields for <ScopeType> scope' -ForEach @(
        @{ ScopeType = 'resourceGroup'; Expected = 'resourceGroup scope requires subscriptionId and resourceGroup' }
        @{ ScopeType = 'subscription'; Expected = 'subscription scope requires subscriptionId and location' }
        @{ ScopeType = 'managementGroup'; Expected = 'managementGroup scope requires managementGroupId and location' }
        @{ ScopeType = 'tenant'; Expected = 'tenant scope requires location' }
    ) {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; scope = @{ type = $ScopeType } })
        }

        @(Get-SetupModuleConfigurationIssue -Configuration $configuration).Message |
            Should -Match $Expected
    }

    It 'validates scope environment definitions and optional scope fields' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{
                type = 'terraform'; path = 'infra'
                scope = @{ type = 'subscription'; subscriptionId = @{ env = '' }; location = 'west'; resourceGroup = ' ' }
            })
        }

        $messages = @(Get-SetupModuleConfigurationIssue -Configuration $configuration).Message
        $messages | Should -Contain "Module 1 scope 'subscriptionId' must not be empty."
        $messages | Should -Contain "Module 1 scope 'resourceGroup' must not be empty."
    }

    It 'accepts valid scope environment definitions and null parameters' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{
                type = 'bicep'; path = 'infra/main.bicep'; parameters = $null
                scope = @{ type = 'resourceGroup'; subscriptionId = @{ env = 'SUBSCRIPTION' }; resourceGroup = 'RESOURCE_GROUP' }
            })
        }
        @(Get-SetupModuleConfigurationIssue -Configuration $configuration) | Should -BeNullOrEmpty
    }

    It 'reports a scope without a type rather than throwing' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; scope = @{} })
        }
        @(Get-SetupModuleConfigurationIssue -Configuration $configuration).Message |
            Should -Contain 'Module 1 must define a valid deployment scope.'
    }

    It 'reports non-hashtable parameters and scope' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; parameters = 'bad'; scope = 'bad' })
        }
        $messages = @(Get-SetupModuleConfigurationIssue -Configuration $configuration).Message
        $messages | Should -Contain 'Module 1 parameters must be a hashtable.'
        $messages | Should -Contain 'Module 1 must define a valid deployment scope.'
    }

    It 'reports malformed module lists and entries' {
        $shape = Get-SetupModuleConfiguration -Config @{ modules = 'bad' }
        @(Get-SetupModuleConfigurationIssue -Configuration $shape).Message |
            Should -Contain 'modules must be an array of hashtables.'
        $entries = Get-SetupModuleConfiguration -Config @{ modules = @('bad', @{ type = 'other'; path = ''; parameters = @{ x = '' } }) }
        $messages = @(Get-SetupModuleConfigurationIssue -Configuration $entries).Message
        $messages | Should -Contain 'Module 1 must be a hashtable.'
        $messages | Should -Contain "Module 2 type must be 'bicep' or 'terraform'."
        $messages | Should -Contain "Module 2 parameter 'x' must name an environment variable."
    }

    It 'refuses to write an invalid list and honors WhatIf for a valid list' {
        $path = Join-Path $TestDrive 'config.psd1'
        Set-Content -LiteralPath $path -Value '@{ provider = ''GitHub'' }'
        $invalid = Get-SetupModuleConfiguration -Config @{ modules = 'bad' }
        { Set-AlmConfigModulesInFile -ConfigPath $path -Configuration $invalid } | Should -Throw '*invalid*'
        $valid = Get-SetupModuleConfiguration -Config @{ modules = @() }
        Set-AlmConfigModulesInFile -ConfigPath $path -Configuration $valid -WhatIf | Should -BeFalse
        (Get-Content -LiteralPath $path -Raw).Trim() | Should -Be "@{ provider = 'GitHub' }"
    }
}

Describe 'Module editor cancellation' {
    BeforeEach { Set-StrictMode -Version Latest }
    AfterEach { Set-StrictMode -Off }

    It 'preserves malformed list shape when adding is cancelled' {
        $configuration = Get-SetupModuleConfiguration -Config @{ modules = 'malformed' }
        Mock Read-SetupModuleEntry { $null }

        Invoke-SetupModuleEditor -Configuration $configuration -InitialEditTarget @{ Kind = 'AddModule' } | Should -BeFalse
        $configuration.ShapeError | Should -Be 'modules must be an array of hashtables.'
        $configuration.Modules.Count | Should -Be 0
    }

    It 'preserves malformed parameters when the parameter editor is cancelled' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; parameters = 'malformed' })
        }
        # Return from the item editor after cancelling the parameter submenu.
        $script:itemSelections = 0
        Mock Select-FromMenu {
            if ($Title -like 'Edit module:*') {
                $script:itemSelections++
                if ($script:itemSelections -eq 1) { return 1 }
                return 3
            }
            return $null
        }

        Invoke-SetupModuleEditor -Configuration $configuration -InitialEditTarget @{ Kind = 'ModuleEntry'; Index = 0 } | Should -BeFalse
        $configuration.Modules[0].parameters | Should -Be 'malformed'
    }

    It 'keeps malformed parameters when editing only module details' {
        Mock Select-FromMenu { 0 }
        Mock Read-TextWithDefault {
            if ($Prompt -eq 'Repository-relative module path') { return 'infra/main.bicep' }
            return 'EXAMPLE'
        }
        $module = @{ type = 'bicep'; path = 'infra/old.bicep'; parameters = 'malformed' }

        $updated = Read-SetupModuleEntry -ExistingModule $module -SkipParameters
        $updated.parameters | Should -Be 'malformed'
        $module.path | Should -Be 'infra/old.bicep'
    }

    It 'discards changes if the item editor is cancelled after an edit' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{ type = 'bicep'; path = 'infra/original.bicep'; parameters = 'malformed' })
        }
        $script:itemSelections = 0
        Mock Select-FromMenu {
            $script:itemSelections++
            if ($script:itemSelections -eq 1) { return 0 }
            return $null
        }
        Mock Read-SetupModuleEntry { @{ type = 'bicep'; path = 'infra/changed.bicep' } }

        Invoke-SetupModuleEditor -Configuration $configuration -InitialEditTarget @{ Kind = 'ModuleEntry'; Index = 0 } | Should -BeFalse
        $configuration.Modules[0].path | Should -Be 'infra/original.bicep'
        $configuration.Modules[0].parameters | Should -Be 'malformed'
    }

    It 'commits an added module when its editor succeeds' {
        $configuration = Get-SetupModuleConfiguration -Config @{ modules = @() }
        Mock Read-SetupModuleEntry { @{ type = 'bicep'; path = 'infra/main.bicep' } }
        Invoke-SetupModuleEditor -Configuration $configuration -InitialEditTarget @{ Kind = 'AddModule' } | Should -BeTrue
        $configuration.Modules[0].path | Should -Be 'infra/main.bicep'
    }

    It 'commits parameter changes when both editors finish' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; parameters = 'malformed' })
        }
        $script:itemSelections = 0
        $script:parameterSelections = 0
        Mock Select-FromMenu {
            if ($Title -like 'Edit module:*') {
                $script:itemSelections++
                if ($script:itemSelections -eq 1) { return 1 }
                return 3
            }
            $script:parameterSelections++
            if ($script:parameterSelections -eq 1) { return 0 }
            return 2
        }
        Mock Read-TextWithDefault {
            if ($Prompt -eq 'Module parameter name') { return 'location' }
            return 'LOCATION'
        }
        Mock Read-YesNo { $false }

        Invoke-SetupModuleEditor -Configuration $configuration -InitialEditTarget @{ Kind = 'ModuleEntry'; Index = 0 } | Should -BeTrue
        $configuration.Modules[0].parameters.location.env | Should -Be 'LOCATION'
    }

    It 'discards parameter changes when the parameter submenu is cancelled' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; parameters = 'malformed' })
        }
        $script:itemSelections = 0
        $script:parameterSelections = 0
        Mock Select-FromMenu {
            if ($Title -like 'Edit module:*') {
                $script:itemSelections++
                if ($script:itemSelections -eq 1) { return 1 }
                return 3
            }
            $script:parameterSelections++
            if ($script:parameterSelections -eq 1) { return 0 }
            return $null
        }
        Mock Read-TextWithDefault {
            if ($Prompt -eq 'Module parameter name') { return 'location' }
            return 'LOCATION'
        }
        Mock Read-YesNo { $false }

        Invoke-SetupModuleEditor -Configuration $configuration -InitialEditTarget @{ Kind = 'ModuleEntry'; Index = 0 } | Should -BeFalse
        $configuration.Modules[0].parameters | Should -Be 'malformed'
    }

    It 'adds and edits a module through the full list editor' {
        $configuration = Get-SetupModuleConfiguration -Config @{ modules = @() }
        $script:selections = @(0, 1, 0, 3, 2)
        $script:readCount = 0
        Mock Write-Section {}
        Mock Select-FromMenu {
            $next = $script:selections[0]
            $script:selections = @($script:selections | Select-Object -Skip 1)
            return $next
        }
        Mock Read-SetupModuleEntry {
            $script:readCount++
            return @{ type = 'bicep'; path = "infra/$($script:readCount).bicep"; scope = @{ type = 'tenant'; location = 'west' } }
        }

        Invoke-SetupModuleEditor -Configuration $configuration | Should -BeTrue
        $configuration.Modules[0].path | Should -Be 'infra/2.bicep'
    }

    It 'removes a module directly from its table row' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; scope = @{ type = 'tenant'; location = 'west' } })
        }
        $script:selections = @(
            [pscustomobject]@{ Kind = 'RowAction'; Index = 1; Action = 'Remove' }
            1
        )
        Mock Write-Section {}
        Mock Select-FromMenu {
            $next = $script:selections[0]
            $script:selections = @($script:selections | Select-Object -Skip 1)
            return $next
        }
        Mock Read-YesNo { $true }

        Invoke-SetupModuleEditor -Configuration $configuration | Should -BeTrue

        $configuration.Modules | Should -BeNullOrEmpty
        Should -Invoke Read-YesNo -Times 1 -Exactly
    }

    It 'does not commit list edits when the list editor is cancelled' {
        $configuration = Get-SetupModuleConfiguration -Config @{ modules = 'bad' }
        $script:menuCalls = 0
        Mock Write-Section {}
        Mock Select-FromMenu {
            $script:menuCalls++
            if ($script:menuCalls -eq 1) { return 0 }
            return $null
        }
        Mock Read-SetupModuleEntry { @{ type = 'bicep'; path = 'infra/main.bicep' } }

        Invoke-SetupModuleEditor -Configuration $configuration | Should -BeFalse
        $configuration.ShapeError | Should -Be 'modules must be an array of hashtables.'
        $configuration.Modules.Count | Should -Be 0
    }

    It 'removes a module after confirmation' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep' })
        }
        $script:selections = @(1, 2, 1)
        Mock Select-FromMenu {
            $next = $script:selections[0]
            $script:selections = @($script:selections | Select-Object -Skip 1)
            return $next
        }
        Mock Read-YesNo { $true }

        Invoke-SetupModuleEditor -Configuration $configuration | Should -BeTrue
        $configuration.Modules.Count | Should -Be 0
    }

    It 'creates a <ScopeType> scope through the module entry editor' -ForEach @(
        @{ ScopeType = 'subscription'; ScopeIndex = 1 }
        @{ ScopeType = 'managementGroup'; ScopeIndex = 2 }
        @{ ScopeType = 'tenant'; ScopeIndex = 3 }
    ) {
        Mock Select-FromMenu {
            if ($Title -eq 'Deployment scope') { return $ScopeIndex }
            return 0
        }
        Mock Read-TextWithDefault {
            if ($Prompt -eq 'Repository-relative module path') { return 'infra/main.bicep' }
            return 'EXAMPLE'
        }
        $module = Read-SetupModuleEntry -SkipParameters
        $module['scope']['type'] | Should -Be $ScopeType
        $module['scope']['location'] | Should -Be 'EXAMPLE'
    }

    It 'edits and removes an existing module parameter' {
        $parameters = [ordered]@{ example = @{ env = 'OLD'; optional = $true } }
        $script:menuCalls = 0
        Mock Select-FromMenu {
            $script:menuCalls++
            switch ($script:menuCalls) {
                1 { return 1 }
                2 { return 0 }
                3 { return 1 }
                4 { return 1 }
                5 { return 1 }
            }
        }
        Mock Read-TextWithDefault { 'NEW' }

        Invoke-SetupModuleParameterEditor -Parameters $parameters | Should -BeTrue
        $parameters.Count | Should -Be 0
    }
}
