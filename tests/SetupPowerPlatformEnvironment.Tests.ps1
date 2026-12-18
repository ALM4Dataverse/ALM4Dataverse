BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    . (Join-Path $repoRoot 'tests/helpers/SetupTestHelpers.ps1')
}

Describe 'Power Platform environment setup helpers' {
    BeforeEach {
        Remove-Variable -Name 'powerPlatformEnvironmentCatalog' -Scope Script -ErrorAction SilentlyContinue
    }

    It 'normalizes and validates Power Platform environment IDs' {
        ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId '' | Should -BeNullOrEmpty
        ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ' 00000000-0000-0000-0000-00000000000A ' |
            Should -Be '00000000-0000-0000-0000-00000000000a'
        ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId 'Default-AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE' |
            Should -Be 'Default-aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ' not-a-guid ' | Should -Be 'not-a-guid'

        Test-SetupPowerPlatformEnvironmentId -EnvironmentId '00000000-0000-0000-0000-00000000000a' | Should -BeTrue
        Test-SetupPowerPlatformEnvironmentId -EnvironmentId 'Default-00000000-0000-0000-0000-00000000000a' | Should -BeTrue
        Test-SetupPowerPlatformEnvironmentId -EnvironmentId '' | Should -BeFalse
        Test-SetupPowerPlatformEnvironmentId -EnvironmentId '00000000-0000-0000-0000-000000000000' | Should -BeFalse
        Test-SetupPowerPlatformEnvironmentId -EnvironmentId 'not-a-guid' | Should -BeFalse
    }

    It 'prompts until a valid Power Platform environment ID is entered' {
        $script:promptValues = [System.Collections.Generic.Queue[string]]::new()
        $script:promptValues.Enqueue('not-a-guid')
        $script:promptValues.Enqueue('AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE')
        $script:promptGuidance = @()
        Mock Read-TextWithDefault {
            $script:promptGuidance += , @($PromptGuidanceLines)
            $script:promptValues.Dequeue()
        }

        $result = Read-SetupPowerPlatformEnvironmentId -Prompt 'Environment ID'

        $result | Should -Be 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        $script:promptValues.Count | Should -Be 0
        $script:promptGuidance.Count | Should -Be 2
        ($script:promptGuidance[0] -join ' ') | Should -Not -Match 'Enter a Power Platform environment ID as a GUID'
        ($script:promptGuidance[1] -join ' ') | Should -Match 'Enter a Power Platform environment ID as a GUID'
    }

    It 'lists cached Power Platform environments including environments without Dataverse' {
        Mock Get-SetupCloudConfiguration { [pscustomobject]@{ BapApiUrl = 'https://api.bap.example.invalid' } }
        Mock Get-SetupAccessToken { 'example-token' }
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        name       = '11111111-1111-1111-1111-111111111111'
                        properties = [pscustomobject]@{
                            displayName              = 'Contoso Sales'
                            linkedEnvironmentMetadata = [pscustomobject]@{ instanceUrl = 'https://contoso-sales.crm.dynamics.com/' }
                        }
                    }
                    [pscustomobject]@{
                        name       = '22222222-2222-2222-2222-222222222222'
                        properties = [pscustomobject]@{
                            displayName = 'Contoso Portal'
                        }
                    }
                )
            }
        }

        $catalog = @(Get-SetupPowerPlatformEnvironmentCatalog)

        $catalog.Count | Should -Be 2
        $catalog[0].PowerPlatformEnvironmentId | Should -Be '11111111-1111-1111-1111-111111111111'
        $catalog[0].FriendlyName | Should -Be 'Contoso Sales'
        $catalog[0].HasDataverse | Should -BeTrue
        $catalog[0].DataverseUrl | Should -Be 'https://contoso-sales.crm.dynamics.com'
        $catalog[1].PowerPlatformEnvironmentId | Should -Be '22222222-2222-2222-2222-222222222222'
        $catalog[1].FriendlyName | Should -Be 'Contoso Portal'
        $catalog[1].HasDataverse | Should -BeFalse
        $catalog[1].DataverseUrl | Should -Be ''
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://api.bap.example.invalid/providers/Microsoft.BusinessAppPlatform/scopes/admin/environments?api-version=2020-10-01' -and
            $Headers.Authorization -eq 'Bearer example-token'
        }

        @(Get-SetupPowerPlatformEnvironmentCatalog).Count | Should -Be 2
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly

        @(Get-SetupPowerPlatformEnvironmentCatalog -ForceRefresh).Count | Should -Be 2
        Should -Invoke Invoke-RestMethod -Times 2 -Exactly
    }

    It 'shows a status while retrieving environments and fails when none are returned' {
        Mock Get-SetupCloudConfiguration { [pscustomobject]@{ BapApiUrl = 'https://api.bap.example.invalid' } }
        Mock Get-SetupAccessToken { 'example-token' }
        Mock Invoke-RestMethod { [pscustomobject]@{ value = @() } }
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Write-Host {}

        { Get-SetupPowerPlatformEnvironmentCatalog -ShowStatus } | Should -Throw '*No Power Platform environments*'
        Should -Invoke Invoke-WithSpectreStatus -Times 1 -Exactly
    }

    It 'lists, excludes, prefers and manually enters Power Platform environments' {
        $script:ppEnvironments = @(
            [pscustomobject]@{
                PowerPlatformEnvironmentId = '11111111-1111-1111-1111-111111111111'
                FriendlyName               = 'Contoso Development'
                HasDataverse               = $true
                DataverseUrl               = 'https://contoso-development.crm.dynamics.com'
            }
            [pscustomobject]@{
                PowerPlatformEnvironmentId = '22222222-2222-2222-2222-222222222222'
                FriendlyName               = 'Contoso Portal'
                HasDataverse               = $false
                DataverseUrl               = ''
            }
            [pscustomobject]@{
                PowerPlatformEnvironmentId = '33333333-3333-3333-3333-333333333333'
                FriendlyName               = 'Contoso Test'
                HasDataverse               = $true
                DataverseUrl               = ''
            }
        )
        Mock Get-SetupPowerPlatformEnvironmentCatalog { $script:ppEnvironments }
        $script:chooseManualEntry = $false
        Mock Select-FromMenu {
            $script:menuItems = @($Items)
            if ($script:chooseManualEntry) {
                return @($Items).Count - 1
            }
            0
        }
        Mock Write-Host {}

        $selected = Select-SetupPowerPlatformEnvironment `
            -Prompt 'Select a Power Platform environment' `
            -ExcludeEnvironmentId '11111111-1111-1111-1111-111111111111' `
            -PreferredEnvironmentId '33333333-3333-3333-3333-333333333333' `
            -PreferredSelectionSummary 'Saved target'

        $selected.PowerPlatformEnvironmentId | Should -Be '33333333-3333-3333-3333-333333333333'
        $script:menuItems[0] | Should -Be 'Use existing environment: Contoso Test (33333333-3333-3333-3333-333333333333) | Saved target'
        @($script:menuItems | Where-Object { $_ -match 'Contoso Portal' }).Count | Should -Be 1
        ($script:menuItems -join "`n") | Should -Match 'Contoso Portal \(22222222-2222-2222-2222-222222222222\) - no Dataverse'
        ($script:menuItems -join "`n") | Should -Not -Match 'Contoso Development'
        $script:menuItems[-1] | Should -Be 'Enter a Power Platform environment ID'

        $script:chooseManualEntry = $true
        Mock Read-SetupPowerPlatformEnvironmentId { '44444444-4444-4444-4444-444444444444' }
        $manual = Select-SetupPowerPlatformEnvironment -Prompt 'Select a Power Platform environment'
        $manual.PowerPlatformEnvironmentId | Should -Be '44444444-4444-4444-4444-444444444444'
        $manual.FriendlyName | Should -Be '44444444-4444-4444-4444-444444444444'
        $manual.HasDataverse | Should -BeFalse
    }

    It 'offers manual entry when environment discovery fails' {
        Mock Get-SetupPowerPlatformEnvironmentCatalog { throw 'Access denied' }
        Mock Write-Host {}
        Mock Select-FromMenu {
            $script:menuItems = @($Items)
            0
        }
        Mock Read-SetupPowerPlatformEnvironmentId { '55555555-5555-5555-5555-555555555555' }

        $selected = Select-SetupPowerPlatformEnvironment -Prompt 'Select a Power Platform environment'

        $selected.PowerPlatformEnvironmentId | Should -Be '55555555-5555-5555-5555-555555555555'
        $script:menuItems | Should -Be @('Enter a Power Platform environment ID')
    }

    It 'returns null when the environment menu is cancelled' {
        Mock Get-SetupPowerPlatformEnvironmentCatalog { @() }
        Mock Write-Host {}
        Mock Select-FromMenu { $null }
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }

        Select-SetupPowerPlatformEnvironment -Prompt 'Select a Power Platform environment' | Should -BeNullOrEmpty
    }
}

Describe 'Dataverse-independent environment wizard' {
    BeforeEach {
        Mock Initialize-SpectreConsole {}
        $script:wizardSelections = [System.Collections.Generic.Queue[int]]::new()
        $script:wizardMenuItems = @()
        Mock Select-FromMenu {
            $script:wizardMenuItems += , @($Items)
            if ($script:wizardSelections.Count -eq 0) {
                throw "Unexpected setup menu: $Title :: $($Items -join ' || ')"
            }
            $script:wizardSelections.Dequeue()
        }
        Set-Variable -Name SetupCommandBindingOverrides -Scope Global -Value @{
            'Select-FromMenu' = {
                param($Title, $Items, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
                $null = @($PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
                $script:wizardMenuItems += , @($Items)
                if ($script:wizardSelections.Count -eq 0) {
                    throw "Unexpected setup menu: $Title"
                }
                $script:wizardSelections.Dequeue()
            }
        }
    }

    AfterEach {
        Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
        Clear-SetupWizardContext
    }

    It 'configures a Power Platform environment without Dataverse service-account steps' {
        foreach ($selection in @(0, 1, 2, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $credential = [pscustomobject]@{ Name = 'CMR app'; ApplicationId = 'cmr-app'; AuthType = 'Secret' }

        $result = Invoke-SetupEnvironmentConfigurationWizard `
            -Title 'Configure deployment environment' `
            -RequiresDataverse $false `
            -PowerPlatformEnvironmentStepName 'Power Platform environment' `
            -SelectPowerPlatformEnvironmentAction {
                [pscustomobject]@{
                    FriendlyName               = 'Contoso Portal'
                    PowerPlatformEnvironmentId = '22222222-2222-2222-2222-222222222222'
                }
            } `
            -SelectTargetNameAction { 'TEST' } `
            -SelectCredentialsAction { $credential }

        $result.ShortName | Should -Be 'TEST'
        $result.Url | Should -BeNullOrEmpty
        $result.PowerPlatformEnvironmentId | Should -Be '22222222-2222-2222-2222-222222222222'
        $result.FriendlyName | Should -Be 'Contoso Portal'
        $result.Credentials | Should -Be $credential
        $result.ServiceAccountUPN | Should -Be ''
        $result.ServiceAccountBusinessUnit | Should -Be ''
        ($script:wizardMenuItems | ForEach-Object { $_ -join ' ' }) -join "`n" | Should -Not -Match 'Service account'
        ($script:wizardMenuItems | ForEach-Object { $_ -join ' ' }) -join "`n" | Should -Match 'Power Platform environment'
        $script:wizardSelections.Count | Should -Be 0
    }

    It 'clears credentials when a different Power Platform environment is selected' {
        foreach ($selection in @(1, 1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $oldCredential = [pscustomobject]@{ Name = 'Old app'; ApplicationId = 'old-app'; AuthType = 'Secret' }
        $newCredential = [pscustomobject]@{ Name = 'New app'; ApplicationId = 'new-app'; AuthType = 'Secret' }
        $script:credentialCalls = 0

        $result = Invoke-SetupEnvironmentConfigurationWizard `
            -Title 'Configure deployment environment' `
            -RequiresDataverse $false `
            -PowerPlatformEnvironmentStepName 'Power Platform environment' `
            -InitialConfiguration ([pscustomobject]@{
                    ShortName                  = 'TEST'
                    FriendlyName               = 'Old Portal'
                    PowerPlatformEnvironmentId = '22222222-2222-2222-2222-222222222222'
                    Credentials                = $oldCredential
                    ServiceAccountUPN          = 'old@example.com'
                }) `
            -SelectPowerPlatformEnvironmentAction {
                [pscustomobject]@{
                    FriendlyName               = 'New Portal'
                    PowerPlatformEnvironmentId = '44444444-4444-4444-4444-444444444444'
                }
            } `
            -SelectCredentialsAction {
                param($environmentState)
                $environmentState.Credentials | Should -BeNullOrEmpty
                $environmentState.ServiceAccountUPN | Should -BeNullOrEmpty
                $script:credentialCalls++
                $newCredential
            }

        $result.PowerPlatformEnvironmentId | Should -Be '44444444-4444-4444-4444-444444444444'
        $result.FriendlyName | Should -Be 'New Portal'
        $result.Credentials | Should -Be $newCredential
        $script:credentialCalls | Should -Be 1
        $script:wizardSelections.Count | Should -Be 0
    }

    It 'summarizes and validates Dataverse-independent environments by environment ID' {
        $environment = [pscustomobject]@{
            ShortName                  = 'TEST'
            FriendlyName               = 'Contoso Portal'
            PowerPlatformEnvironmentId = '22222222-2222-2222-2222-222222222222'
            Credentials                = [pscustomobject]@{ Name = 'CMR app'; ApplicationId = 'cmr-app'; AuthType = 'Secret' }
        }

        Get-SetupEnvironmentConfigurationSummary -EnvironmentConfiguration $environment |
            Should -Be 'Contoso Portal (22222222-2222-2222-2222-222222222222) - Secret - CMR app - no service account'

        Test-BranchEnvironmentConfigurationComplete -RequiresDataverse $false -BranchStates @(
            [pscustomobject]@{
                BranchName               = 'main'
                DeploymentEnvironments   = @($environment)
                BuildValidationEnabled   = $false
            }
        ) | Should -BeTrue

        $missingId = $environment.PSObject.Copy()
        $missingId.PowerPlatformEnvironmentId = ''
        $missingId.Credentials = $null
        Test-BranchEnvironmentConfigurationComplete -RequiresDataverse $false -BranchStates @(
            [pscustomobject]@{
                BranchName             = 'main'
                DeploymentEnvironments = @($missingId)
                BuildValidationEnabled = $false
            }
        ) | Should -BeFalse
    }
}
