BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'setup/setup-common.ps1')
}

Describe 'Setup warning suppressions' {
    BeforeEach {
        $script:suppressionMenuChoices = [System.Collections.Generic.Queue[object]]::new()
        $script:suppressionMenuSnapshots = [System.Collections.Generic.List[object]]::new()
        $script:suppressionScopeAnswer = 'solutions/ContosoApp'
        $script:suppressionYesNoAnswer = $true
        Mock Select-FromMenu {
            $script:suppressionMenuSnapshots.Add([pscustomobject]@{
                    Title        = $Title
                    Items        = @($Items)
                    MenuSections = @($MenuSections)
                })
            if ($script:suppressionMenuChoices.Count -eq 0) { throw "Unexpected menu: $Title" }
            $choice = $script:suppressionMenuChoices.Dequeue()
            if ($null -eq $choice) { return $null }
            if ($choice -is [pscustomobject]) { return $choice }
            return [int]$choice
        }
        Mock Read-TextWithDefault {
            if ($Prompt -eq 'Warning suppressions') { return $DefaultValue }
            if ($Prompt -like '*scope*') { return $script:suppressionScopeAnswer }
            if ($Prompt -like '*Justification*') { return 'Accepted for this repository.' }
            return $DefaultValue
        }
        Mock Read-YesNo { return [bool]$script:suppressionYesNoAnswer }
    }

    It 'reads configured suppressions and summarizes them' {
        $suppressions = @(Get-SetupWarningSuppressionConfiguration -Config @{
                warningSuppressions = @(
                    @{ id = 'ALM-001'; scope = 'solutions/Contoso'; reason = 'Known.' }
                    @{ id = 'ALM-002'; reason = 'Global.' }
                )
            })

        $suppressions.Count | Should -Be 2
        $suppressions[0].scope | Should -Be 'solutions/Contoso'
        $suppressions[1].scope | Should -Be 'global'
        Get-SetupWarningSuppressionSummary -Suppressions $suppressions | Should -Be '2 suppressed warnings'
    }

    It 'requires a justification and lets the user add and remove a suppression' {
        $script:suppressionMenuChoices.Enqueue(0)       # Add
        $script:suppressionMenuChoices.Enqueue(0)       # ALM-001
        $added = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @() `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'

        $added.Changed | Should -BeTrue
        $added.Suppressions.Count | Should -Be 1
        $added.Suppressions[0].scope | Should -Be 'solutions/ContosoApp'
        $added.Suppressions[0].reason | Should -Be 'Accepted for this repository.'
        Should -Invoke Read-TextWithDefault -Times 2 -Exactly

        $script:suppressionMenuChoices.Enqueue(0)       # Existing suppression form
        $script:suppressionMenuChoices.Enqueue(3)       # Remove suppression action
        $removed = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions $added.Suppressions `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'

        $removed.Changed | Should -BeTrue
        $removed.Suppressions.Count | Should -Be 0
    }

    It 'shows suppressions and error-level warnings in tables with row actions and form editors' {
        $script:suppressionMenuChoices.Enqueue($null)
        $null = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @([ordered]@{ id = 'ALM-001'; scope = 'solutions/ContosoApp'; reason = 'Accepted.' }) `
            -InitialErrors @('ALM-007') `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'

        $mainMenu = $script:suppressionMenuSnapshots[0]
        $mainMenu.Title | Should -Be 'Configuration warning suppressions'
        $mainMenu.Items[0] | Should -Be 'Suppression ALM-001 (solutions/ContosoApp): Accepted.'
        $mainMenu.Items[1] | Should -Be 'Error-level warning ALM-007 (Managed identity entry has no name)'
        $mainMenu.Items[2] | Should -Be 'Add a warning suppression'
        $mainMenu.Items[3] | Should -Be 'Add an error-level warning'
        $mainMenu.Items[4] | Should -Be 'Done'

        $suppressionSection = $mainMenu.MenuSections[0]
        $suppressionSection.Title | Should -Be 'Suppressions'
        $suppressionSection.Columns | Should -Be @('Warning ID', 'Scope', 'Justification')
        $suppressionSection.Rows[0].Cells | Should -Be @('ALM-001', 'solutions/ContosoApp', 'Accepted.')
        $suppressionSection.Rows[0].Actions[0].Name | Should -Be 'Remove'

        $errorSection = $mainMenu.MenuSections[1]
        $errorSection.Title | Should -Be 'Error-level warnings'
        $errorSection.Columns | Should -Be @('Warning ID', 'Rule')
        $errorSection.Rows[0].Cells | Should -Be @('ALM-007', 'Managed identity entry has no name')
        $errorSection.Rows[0].Actions[0].Name | Should -Be 'Remove'

        $actionSection = $mainMenu.MenuSections[2]
        $actionSection.IsAction | Should -BeTrue
        $actionSection.StartIndex | Should -Be 2
        $actionSection.ItemCount | Should -Be 3

        $script:suppressionMenuChoices.Enqueue(0)       # Open suppression form
        $script:suppressionMenuChoices.Enqueue($null)
        $script:suppressionMenuChoices.Enqueue($null)
        $null = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @([ordered]@{ id = 'ALM-001'; scope = 'solutions/ContosoApp'; reason = 'Accepted.' }) `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'

        $suppressionEditor = @($script:suppressionMenuSnapshots | Where-Object Title -eq 'Suppression ALM-001 (solutions/ContosoApp)')[-1]
        $suppressionEditor.Title | Should -Be 'Suppression ALM-001 (solutions/ContosoApp)'
        $suppressionEditor.MenuSections[0].Layout | Should -Be 'Form'
        $suppressionEditor.MenuSections[0].Columns | Should -Be @('Setting', 'Value')
        $suppressionEditor.MenuSections[0].Rows[0].Cells | Should -Be @('Warning ID', 'ALM-001')
        $resolvedSuppressionSections = @(Resolve-SetupMenuSection -Items $suppressionEditor.Items -MenuSections $suppressionEditor.MenuSections)
        $resolvedSuppressionSections[0].Rows[0].CanEdit | Should -BeTrue
        $suppressionEditor.MenuSections[0].Rows[1].Cells | Should -Be @('Scope', 'solutions/ContosoApp')
        $suppressionEditor.MenuSections[0].Rows[2].Cells | Should -Be @('Justification', 'Accepted.')
        $suppressionEditor.MenuSections[1].StartIndex | Should -Be 3
        $suppressionEditor.MenuSections[1].ItemCount | Should -Be 2
        $suppressionEditor.Items[3] | Should -Be 'Remove suppression'
        $suppressionEditor.Items[4] | Should -Be 'Done'

        $script:suppressionMenuChoices.Enqueue(0)       # Open error-level warning form
        $script:suppressionMenuChoices.Enqueue($null)
        $script:suppressionMenuChoices.Enqueue($null)
        $null = Invoke-SetupWarningSuppressionEditor `
            -InitialErrors @('ALM-007') `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'

        $errorEditor = @($script:suppressionMenuSnapshots | Where-Object Title -eq 'Error-level warning ALM-007')[-1]
        $errorEditor.Title | Should -Be 'Error-level warning ALM-007'
        $errorEditor.MenuSections[0].Layout | Should -Be 'Form'
        $errorEditor.MenuSections[0].Columns | Should -Be @('Setting', 'Value')
        $errorEditor.MenuSections[0].Rows[0].Cells | Should -Be @('Warning ID', 'ALM-007')
        $resolvedErrorSections = @(Resolve-SetupMenuSection -Items $errorEditor.Items -MenuSections $errorEditor.MenuSections)
        $resolvedErrorSections[0].Rows[0].CanEdit | Should -BeTrue
        $errorEditor.MenuSections[1].StartIndex | Should -Be 1
        $errorEditor.MenuSections[1].ItemCount | Should -Be 2
        $errorEditor.Items[1] | Should -Be 'Stop treating as an error'
        $errorEditor.Items[2] | Should -Be 'Done'
    }

    It 'removes table rows through integrated row actions and edits suppression scope' {
        $script:suppressionMenuChoices.Enqueue([pscustomobject]@{ Kind = 'RowAction'; Index = 0; Action = 'Remove' })
        $removedSuppression = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @([ordered]@{ id = 'ALM-001'; scope = 'global'; reason = 'Accepted.' }) `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'
        $removedSuppression.Changed | Should -BeTrue
        $removedSuppression.Suppressions.Count | Should -Be 0
        Should -Invoke Read-YesNo -Times 1 -Exactly

        $script:suppressionMenuChoices.Enqueue([pscustomobject]@{ Kind = 'RowAction'; Index = 0; Action = 'Remove' })
        $removedError = Invoke-SetupWarningSuppressionEditor `
            -InitialErrors @('ALM-007') `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'
        $removedError.Changed | Should -BeTrue
        @($removedError.Errors).Count | Should -Be 0

        $script:suppressionScopeAnswer = 'global'
        $script:suppressionMenuChoices.Enqueue(0)       # Open suppression form
        $script:suppressionMenuChoices.Enqueue(1)       # Edit scope
        $editedScope = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @([ordered]@{ id = 'ALM-001'; scope = 'solutions/ContosoApp'; reason = 'Accepted.' }) `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'
        $editedScope.Changed | Should -BeTrue
        $editedScope.Suppressions[0].scope | Should -Be 'global'

        $script:suppressionMenuChoices.Enqueue(0)       # Open suppression form
        $script:suppressionMenuChoices.Enqueue(0)       # Edit warning ID
        $script:suppressionMenuChoices.Enqueue(1)       # ALM-002
        $editedId = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @([ordered]@{ id = 'ALM-001'; scope = 'global'; reason = 'Accepted.' }) `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'
        $editedId.Changed | Should -BeTrue
        $editedId.Suppressions[0].id | Should -Be 'ALM-002'

        $script:suppressionMenuChoices.Enqueue(0)       # Open error-level warning form
        $script:suppressionMenuChoices.Enqueue(0)       # Edit warning ID
        $script:suppressionMenuChoices.Enqueue(0)       # ALM-001
        $editedErrorId = Invoke-SetupWarningSuppressionEditor `
            -InitialErrors @('ALM-007') `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'
        $editedErrorId.Changed | Should -BeTrue
        @($editedErrorId.Errors) | Should -Be @('ALM-001')
    }

    It 'ignores malformed configured suppressions and rejects duplicate additions in the editor' {
        $suppressions = @(Get-SetupWarningSuppressionConfiguration -Config @{
                warningSuppressions = @(
                    @{ id = 'ALM-001'; scope = 'solutions/ContosoApp'; reason = 'Known.' }
                    @{ id = 'ALM-999'; scope = 'global'; reason = 'Unknown ID.' }
                    @{ id = 'ALM-002'; scope = 'bad/scope'; reason = 'Bad scope.' }
                    @{ id = 'ALM-003'; scope = 'global'; reason = '   ' }
                    'not-a-hashtable'
                )
            })

        $suppressions.Count | Should -Be 1
        $suppressions[0].id | Should -Be 'ALM-001'

        $script:suppressionMenuChoices.Enqueue(1)       # Add
        $script:suppressionMenuChoices.Enqueue(0)       # ALM-001
        $result = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions $suppressions `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'
        $result.Suppressions.Count | Should -Be 1
        $result.Changed | Should -BeFalse
    }

    It 'edits a suppression justification and requires a non-empty reason' {
        $script:suppressionMenuChoices.Enqueue(0)       # Open suppression form
        $script:suppressionMenuChoices.Enqueue(2)       # Edit justification field
        $result = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @(@{ id = 'ALM-001'; scope = 'global'; reason = 'Old.' }) `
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
            @{ id = 'ALM-001'; scope = 'solutions/Contoso'; reason = 'Known.' }
        ) | Should -BeTrue
        $config = Import-PowerShellDataFile -LiteralPath $configPath
        $config.customRoot | Should -Be 'keep'
        $config.solutions[0].custom | Should -Be 'keep'
        $config.warningSuppressions[0].id | Should -Be 'ALM-001'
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
            warningSuppressions  = @(@{ id = 'ALM-001'; scope = 'global'; reason = 'Accepted.' })
        }

        $result = Invoke-SetupConfigurationSettingsEditor `
            -InitialSettings $initial `
            -DevEnvironmentUrl '' `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'

        $result['warningSuppressions'].Count | Should -Be 1
        $result['warningSuppressions'][0].id | Should -Be 'ALM-001'
    }

    It 'builds an Advanced wizard step that edits suppressions in the settings map' {
        $state = [pscustomobject]@{
            ConfigurationSettings = [ordered]@{ warningSuppressions = @(@{ id = 'ALM-002'; scope = 'global'; reason = 'Accepted.' }) }
        }
        $step = Get-SetupWarningSuppressionWizardStep -WizardState $state -HelpRef 'main'

        $step.Name | Should -Be 'Warning suppressions'
        (& $step.Summary) | Should -Be '1 suppressed warning'
        # The environment settings editor replaces the map object; the step must follow it.
        $state.ConfigurationSettings = [ordered]@{ warningSuppressions = @(@{ id = 'ALM-002'; scope = 'global'; reason = 'Updated.' }) }
        (& $step.Summary) | Should -Be '1 suppressed warning'
    }

    It 'adds and removes error-level warning rules in the editor and summarizes them' {
        $script:suppressionMenuChoices.Enqueue(1)       # Add an error-level warning
        $script:suppressionMenuChoices.Enqueue(0)       # ALM-001
        $added = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @() `
            -InitialErrors @() `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'
        $added.Changed | Should -BeTrue
        $added.Errors | Should -Be @('ALM-001')

        $script:suppressionMenuChoices.Enqueue(0)       # Open error-level warning form
        $script:suppressionMenuChoices.Enqueue(1)       # Stop treating as an error
        $removed = Invoke-SetupWarningSuppressionEditor `
            -InitialSuppressions @() `
            -InitialErrors @('ALM-001') `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef 'main'
        $removed.Changed | Should -BeTrue
        @($removed.Errors).Count | Should -Be 0

        Get-SetupWarningSettingsSummary -Suppressions @(@{ id = 'ALM-001' }) -Errors @('ALM-007') |
            Should -Be '1 suppressed warning; 1 warning treated as error'

        $state = [pscustomobject]@{
            ConfigurationSettings = [ordered]@{
                warningSuppressions = @(@{ id = 'ALM-002'; scope = 'global'; reason = 'Accepted.' })
                warningErrors       = @('ALM-007')
            }
        }
        $step = Get-SetupWarningSuppressionWizardStep -WizardState $state -HelpRef 'main'
        (& $step.Summary) | Should -Be '1 suppressed warning; 1 warning treated as error'
    }

    It 'writes and removes warningErrors while preserving unrelated configuration' {
        $configPath = Join-Path $TestDrive 'warning-errors.psd1'
        Set-Content -LiteralPath $configPath -Value @'
@{
    customRoot = 'keep'
    warningErrors = @('ALM-001')
}
'@
        Set-AlmConfigWarningErrorsInFile -ConfigPath $configPath -Errors @('alm-007', 'ALM-001', 'ALM-001', 'ALM-999') | Should -BeTrue
        $config = Import-PowerShellDataFile -LiteralPath $configPath
        $config.customRoot | Should -Be 'keep'
        @($config.warningErrors) | Should -Be @('ALM-007', 'ALM-001')

        Set-AlmConfigWarningErrorsInFile -ConfigPath $configPath -Errors @() | Should -BeTrue
        $removed = Import-PowerShellDataFile -LiteralPath $configPath
        $removed.ContainsKey('warningErrors') | Should -BeFalse
        $removed.customRoot | Should -Be 'keep'
    }
}
