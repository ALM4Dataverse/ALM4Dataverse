BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'setup/setup-common.ps1')
}

Describe 'Setup warning suppressions' {
    BeforeEach {
        $script:suppressionMenuChoices = [System.Collections.Generic.Queue[object]]::new()
        Mock Select-FromMenu {
            if ($script:suppressionMenuChoices.Count -eq 0) { throw "Unexpected menu: $Title" }
            $choice = $script:suppressionMenuChoices.Dequeue()
            if ($null -eq $choice) { return $null }
            return [int]$choice
        }
        Mock Read-TextWithDefault {
            if ($Prompt -eq 'Warning suppressions') { return $DefaultValue }
            if ($Prompt -like '*scope*') { return 'solutions/ContosoApp' }
            if ($Prompt -like '*Justification*') { return 'Accepted for this repository.' }
            return $DefaultValue
        }
    }

    It 'reads configured suppressions and summarizes them' {
        $suppressions = @(Get-SetupWarningSuppressionConfiguration -Config @{
                warningSuppressions = @(
                    @{ id = 'ALM-WARN-001'; scope = 'solutions/Contoso'; reason = 'Known.' }
                    @{ id = 'ALM-WARN-002'; reason = 'Global.' }
                )
            })

        $suppressions.Count | Should -Be 2
        $suppressions[0].scope | Should -Be 'solutions/Contoso'
        $suppressions[1].scope | Should -Be 'global'
        Get-SetupWarningSuppressionSummary -Suppressions $suppressions | Should -Be '2 suppressed warnings'
    }

    It 'requires a justification and lets the user add and remove a suppression' {
        $script:suppressionMenuChoices.Enqueue(0)       # Add
        $script:suppressionMenuChoices.Enqueue(0)       # ALM-WARN-001
        $added = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @() `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'

        $added.Changed | Should -BeTrue
        $added.Suppressions.Count | Should -Be 1
        $added.Suppressions[0].scope | Should -Be 'solutions/ContosoApp'
        $added.Suppressions[0].reason | Should -Be 'Accepted for this repository.'
        Should -Invoke Read-TextWithDefault -Times 2 -Exactly

        $script:suppressionMenuChoices.Enqueue(0)       # Existing suppression
        $script:suppressionMenuChoices.Enqueue(1)       # Remove
        $removed = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions $added.Suppressions `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'

        $removed.Changed | Should -BeTrue
        $removed.Suppressions.Count | Should -Be 0
    }

    It 'ignores malformed configured suppressions and rejects duplicate additions in the editor' {
        $suppressions = @(Get-SetupWarningSuppressionConfiguration -Config @{
                warningSuppressions = @(
                    @{ id = 'ALM-WARN-001'; scope = 'solutions/ContosoApp'; reason = 'Known.' }
                    @{ id = 'ALM-WARN-999'; scope = 'global'; reason = 'Unknown ID.' }
                    @{ id = 'ALM-WARN-002'; scope = 'bad/scope'; reason = 'Bad scope.' }
                    @{ id = 'ALM-WARN-003'; scope = 'global'; reason = '   ' }
                    'not-a-hashtable'
                )
            })

        $suppressions.Count | Should -Be 1
        $suppressions[0].id | Should -Be 'ALM-WARN-001'

        $script:suppressionMenuChoices.Enqueue(1)       # Add
        $script:suppressionMenuChoices.Enqueue(0)       # ALM-WARN-001
        $result = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions $suppressions `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'
        $result.Suppressions.Count | Should -Be 1
        $result.Changed | Should -BeFalse
    }

    It 'edits a suppression justification and requires a non-empty reason' {
        $script:suppressionMenuChoices.Enqueue(0)       # Existing suppression
        $script:suppressionMenuChoices.Enqueue(0)       # Edit justification
        $result = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @(@{ id = 'ALM-WARN-001'; scope = 'global'; reason = 'Old.' }) `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'

        $result.Changed | Should -BeTrue
        $result.Suppressions[0].reason | Should -Be 'Accepted for this repository.'
    }

    It 'writes and removes warningSuppressions while preserving unrelated configuration' {
        $configPath = Join-Path $TestDrive 'alm-config.psd1'
        Set-Content -LiteralPath $configPath -Value @'
@{
    customRoot = 'keep'
    solutions = @(@{ name = 'Contoso'; custom = 'keep' })
}
'@
        Set-AlmConfigWarningSuppressionsInFile -ConfigPath $configPath -Suppressions @(
            @{ id = 'ALM-WARN-001'; scope = 'solutions/Contoso'; reason = 'Known.' }
        ) | Should -BeTrue
        $config = Import-PowerShellDataFile -LiteralPath $configPath
        $config.customRoot | Should -Be 'keep'
        $config.solutions[0].custom | Should -Be 'keep'
        $config.warningSuppressions[0].id | Should -Be 'ALM-WARN-001'
        $config.warningSuppressions[0].reason | Should -Be 'Known.'

        Set-AlmConfigWarningSuppressionsInFile -ConfigPath $configPath -Suppressions @() | Should -BeTrue
        $removed = Import-PowerShellDataFile -LiteralPath $configPath
        $removed.ContainsKey('warningSuppressions') | Should -BeFalse
        $removed.customRoot | Should -Be 'keep'
    }

    It 'preserves warningSuppressions when the environment settings editor is opened' {
        Mock Get-SetupConfigurationSettingDevDefaults { return [pscustomobject]@{ Catalog = @() } }
        Mock Select-FromMenu { return 1 } # Done
        $initial = [ordered]@{
            organizationSettings = [ordered]@{}
            warningSuppressions  = @(@{ id = 'ALM-WARN-001'; scope = 'global'; reason = 'Accepted.' })
        }

        $result = Invoke-SetupConfigurationSettingsEditor `
            -InitialSettings $initial `
            -DevEnvironmentUrl '' `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'

        $result['warningSuppressions'].Count | Should -Be 1
        $result['warningSuppressions'][0].id | Should -Be 'ALM-WARN-001'
    }

    It 'builds an Advanced wizard step that edits suppressions in the settings map' {
        $state = [pscustomobject]@{
            ConfigurationSettings = [ordered]@{ warningSuppressions = @(@{ id = 'ALM-WARN-002'; scope = 'global'; reason = 'Accepted.' }) }
        }
        $step = Get-SetupWarningSuppressionWizardStep -WizardState $state -HelpRef 'main'

        $step.Name | Should -Be 'Warning suppressions'
        (& $step.Summary) | Should -Be '1 suppressed warning'
        # The environment settings editor replaces the map object; the step must follow it.
        $state.ConfigurationSettings = [ordered]@{ warningSuppressions = @(@{ id = 'ALM-WARN-002'; scope = 'global'; reason = 'Updated.' }) }
        (& $step.Summary) | Should -Be '1 suppressed warning'
    }
}
