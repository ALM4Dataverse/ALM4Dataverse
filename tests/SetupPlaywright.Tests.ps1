BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')

    $script:menuAnswers = [System.Collections.Generic.Queue[int]]::new()
    $script:textAnswers = [System.Collections.Generic.Queue[string]]::new()
    $script:secretAnswers = [System.Collections.Generic.Queue[string]]::new()
    $script:yesNoAnswers = [System.Collections.Generic.Queue[bool]]::new()

    function Select-FromMenu {
        [CmdletBinding()]
        param(
            [string]$Title,
            [string[]]$Items,
            [string[]]$ActionItems = @(),
            [string]$ActionSectionTitle,
            [object[]]$MenuSections = @(),
            [switch]$PreserveExistingContent,
            [string[]]$PromptGuidanceLines,
            [string]$PromptGuidanceDocRelativePath,
            [string]$PromptGuidanceRef
        )
        $null = @($Title, $Items, $ActionItems, $ActionSectionTitle, $MenuSections, $PreserveExistingContent, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
        return $script:menuAnswers.Dequeue()
    }
    function Read-TextWithDefault {
        [CmdletBinding()]
        param(
            [string]$Prompt,
            [string]$DefaultValue,
            [switch]$AllowEmpty,
            [string[]]$PromptGuidanceLines,
            [string]$PromptGuidanceDocRelativePath,
            [string]$PromptGuidanceRef
        )
        $null = @($Prompt, $DefaultValue, $AllowEmpty, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
        return $script:textAnswers.Dequeue()
    }
    function Read-SecretText {
        [CmdletBinding()]
        param(
            [string]$Prompt,
            [switch]$AllowEmpty,
            [string[]]$PromptGuidanceLines,
            [string]$PromptGuidanceDocRelativePath,
            [string]$PromptGuidanceRef
        )
        $null = @($Prompt, $AllowEmpty, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
        return $script:secretAnswers.Dequeue()
    }
    function Read-YesNo {
        [CmdletBinding()]
        param(
            [string]$Prompt,
            [switch]$DefaultNo,
            [string[]]$PromptGuidanceLines,
            [string]$PromptGuidanceDocRelativePath,
            [string]$PromptGuidanceRef
        )
        $null = @($Prompt, $DefaultNo, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
        return $script:yesNoAnswers.Dequeue()
    }
    function Request-SetupWizardBack {
        param()
    }
}

Describe 'Playwright setup editor' {
    BeforeEach {
        $script:menuAnswers.Clear()
        $script:textAnswers.Clear()
        $script:secretAnswers.Clear()
        $script:yesNoAnswers.Clear()
        $script:configuration = Get-SetupPlaywrightTestConfiguration -Config @{}
    }

    It 'enables tests and selects default stages' {
        $script:menuAnswers.Enqueue(0)
        $script:menuAnswers.Enqueue(13)
        $result = Invoke-SetupPlaywrightTestEditor -Configuration $script:configuration -RepositoryRoot $TestDrive
        $result.Changed | Should -BeTrue
        $result.Configuration.enabled | Should -BeTrue
        $result.Configuration.runOn | Should -Be @('preExport', 'preDeploy')
    }

    It 'switches account authentication to certificate' {
        $script:menuAnswers.Enqueue(1)
        $script:menuAnswers.Enqueue(13)
        $result = Invoke-SetupPlaywrightTestEditor -Configuration $script:configuration -RepositoryRoot $TestDrive
        $result.Changed | Should -BeTrue
        $result.Configuration.accountAuthentication | Should -Be 'Certificate'
    }

    It 'edits the test path, stages, failure policy and DEV workflow' {
        $script:textAnswers.Enqueue('tests/ui')
        foreach ($answer in @(2, 3, 4, 5, 6, 7, 13)) { $script:menuAnswers.Enqueue($answer) }
        $result = Invoke-SetupPlaywrightTestEditor -Configuration $script:configuration -RepositoryRoot $TestDrive
        $result.Configuration.path | Should -Be 'tests/ui'
        $result.Configuration.runOn | Should -Be @('postDeploy')
        $result.Configuration.failOperation | Should -BeFalse
        $result.Configuration.devWorkflow | Should -BeFalse
    }

    It 'adds account slots from the table and edits opt-in environments' {
        $script:textAnswers.Enqueue('Maker')
        $script:textAnswers.Enqueue('approver')
        $script:textAnswers.Enqueue('Dev-main, TEST')
        # Add maker, then the account row shifts later actions down; add approver,
        # edit environments, choose opt-in, then Done.
        foreach ($answer in @(9, 10, 8, 0, 15)) { $script:menuAnswers.Enqueue($answer) }

        $result = Invoke-SetupPlaywrightTestEditor -Configuration $script:configuration -RepositoryRoot $TestDrive
        $result.Configuration.accounts | Should -Be @('maker', 'approver')
        $result.Configuration.environmentMode | Should -Be 'OptIn'
        $result.Configuration.environments | Should -Be @('Dev-main', 'TEST')
    }

    It 'fills account values for a selected environment' {
        Mock Get-SetupPlaywrightTargetEnvironments {
            [pscustomobject]@{
                Name          = 'TEST'
                Url           = 'https://contoso-test.crm.dynamics.com'
                Configuration = $environment
            }
        }
        $environment = [pscustomobject]@{
            ShortName              = 'TEST'
            Url                    = 'https://contoso-test.crm.dynamics.com'
            DataverseRuntimeValues = @{}
        }
        Mock Invoke-SetupPlaywrightAccountValuesEditor {}
        $script:configuration.accounts = @('maker')
        $script:menuAnswers.Enqueue(11)
        $script:menuAnswers.Enqueue(0)
        $script:menuAnswers.Enqueue(14)

        $null = Invoke-SetupPlaywrightTestEditor -Configuration $script:configuration -RepositoryRoot $TestDrive -BranchStates @()
        Should -Invoke Invoke-SetupPlaywrightAccountValuesEditor -Times 1 -ParameterFilter {
            $EnvironmentConfiguration.ShortName -eq 'TEST' -and $Accounts -contains 'maker'
        }
    }

    It 'warns when a selected environment has no account values' {
        $environment = [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://contoso-test.crm.dynamics.com'; DataverseRuntimeValues = @{} }
        Mock Get-SetupPlaywrightTargetEnvironments { [pscustomobject]@{ Name = 'TEST'; Url = $environment.Url; Configuration = $environment } }
        $configuration = Get-SetupPlaywrightTestConfiguration -Config @{
            playwright = @{ enabled = $true; accounts = @('maker'); environments = @('TEST') }
        }
        $warnings = @(Get-SetupPlaywrightTestWarning -Configuration $configuration -BranchStates @([pscustomobject]@{ BranchName = 'main' }))
        ($warnings -join ' ') | Should -Match "UI test environment 'TEST' is missing the username value for account slot 'maker'"
        ($warnings -join ' ') | Should -Match "UI test environment 'TEST' is missing the password value for account slot 'maker'"
    }

    It 'warns about a missing certificate instead of a password for certificate authentication' {
        $environment = [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://contoso-test.crm.dynamics.com'; DataverseRuntimeValues = @{} }
        Mock Get-SetupPlaywrightTargetEnvironments { [pscustomobject]@{ Name = 'TEST'; Url = $environment.Url; Configuration = $environment } }
        $configuration = Get-SetupPlaywrightTestConfiguration -Config @{
            playwright = @{ enabled = $true; accounts = @('maker'); environments = @('TEST'); accountAuthentication = 'Certificate' }
        }
        $warnings = @(Get-SetupPlaywrightTestWarning -Configuration $configuration -BranchStates @([pscustomobject]@{ BranchName = 'main' }))
        ($warnings -join ' ') | Should -Match "UI test environment 'TEST' is missing the username value for account slot 'maker'"
        ($warnings -join ' ') | Should -Match "UI test environment 'TEST' is missing the certificate value for account slot 'maker'"
        ($warnings -join ' ') | Should -Not -Match 'password value'
    }

    It 'runs the account sign-in test action without changing configuration' {
        $environment = [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://contoso-test.crm.dynamics.com'; DataverseRuntimeValues = @{} }
        Mock Get-SetupPlaywrightTargetEnvironments { [pscustomobject]@{ Name = 'TEST'; Url = $environment.Url; Configuration = $environment } }
        Mock Select-SetupPlaywrightTestTargetEnvironment { [pscustomobject]@{ Name = 'TEST'; Url = $environment.Url; Configuration = $environment } }
        Mock Select-SetupPlaywrightTestAccountSlot { 'maker' }
        Mock Invoke-SetupPlaywrightAccountSignInTest { [pscustomobject]@{ Tested = 1; Passed = 0; Failed = 1; Skipped = 0 } }
        $script:configuration.accounts = @('maker')
        $script:menuAnswers.Enqueue(12)
        $script:menuAnswers.Enqueue(14)

        $result = Invoke-SetupPlaywrightTestEditor -Configuration $script:configuration -RepositoryRoot $TestDrive

        $result.Changed | Should -BeFalse
        Should -Invoke Invoke-SetupPlaywrightAccountSignInTest -Times 1 -ParameterFilter { $Account -eq 'maker' }
    }

    It 'selects an account slot, all slots, or back' {
        $script:menuAnswers.Enqueue(0)
        Select-SetupPlaywrightTestAccountSlot -Accounts @('maker', 'approver') | Should -Be 'maker'
        $script:menuAnswers.Enqueue(2)
        Select-SetupPlaywrightTestAccountSlot -Accounts @('maker', 'approver') | Should -Be 'all'
        $script:menuAnswers.Enqueue(3)
        Select-SetupPlaywrightTestAccountSlot -Accounts @('maker', 'approver') | Should -BeNullOrEmpty
    }

    It 'skips account sign-in testing without a project and does not block' {
        $environment = [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://contoso-test.crm.dynamics.com'; DataverseRuntimeValues = @{} }
        $configuration = Get-SetupPlaywrightTestConfiguration -Config @{
            playwright = @{ enabled = $true; accounts = @('maker'); environments = @('TEST') }
        }
        $result = Invoke-SetupPlaywrightAccountSignInTest `
            -EnvironmentConfiguration $environment `
            -Configuration $configuration `
            -RepositoryRoot $TestDrive `
            -Account 'maker'
        $result.Skipped | Should -Be 1
        $result.Failed | Should -Be 0
    }

    It 'skips account sign-in testing when the current run has no secret values' {
        $project = Join-Path $TestDrive 'tests/playwright'
        New-Item -ItemType Directory -Path (Join-Path $project 'node_modules/.bin'), (Join-Path $project 'alm') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $project 'package.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $project 'alm/auth.setup.ts') -Value 'setup'
        $playwrightCommand = if ($IsWindows) { 'playwright.cmd' } else { 'playwright' }
        Set-Content -LiteralPath (Join-Path $project "node_modules/.bin/$playwrightCommand") -Value ''
        $environment = [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://contoso-test.crm.dynamics.com'; DataverseRuntimeValues = @{} }
        $configuration = Get-SetupPlaywrightTestConfiguration -Config @{
            playwright = @{ enabled = $true; accounts = @('maker'); environments = @('TEST') }
        }
        $result = Invoke-SetupPlaywrightAccountSignInTest `
            -EnvironmentConfiguration $environment `
            -Configuration $configuration `
            -RepositoryRoot $TestDrive `
            -Account 'maker'
        $result.Skipped | Should -Be 1
        $result.Tested | Should -Be 0
    }

    It 'scaffolds the project from the editor' {
        Mock New-SetupPlaywrightScaffold {
            [pscustomobject]@{ TestRoot = 'root'; Created = @('package.json'); Skipped = @() }
        }
        $script:menuAnswers.Enqueue(12)
        $script:menuAnswers.Enqueue(13)
        $null = Invoke-SetupPlaywrightTestEditor -Configuration $script:configuration -RepositoryRoot $TestDrive
        Should -Invoke New-SetupPlaywrightScaffold -Times 1
    }

    It 'rejects scaffold paths outside the repository without creating files' {
        $repository = Join-Path $TestDrive 'scaffold-repository'
        New-Item -ItemType Directory -Path $repository -Force | Out-Null
        $outside = Join-Path (Split-Path $repository -Parent) 'outside-project'
        { New-SetupPlaywrightScaffold -RepositoryRoot $repository -Configuration @{ path = '../outside-project' } } | Should -Throw '*repository-relative*'
        Test-Path -LiteralPath $outside | Should -BeFalse

        { New-SetupPlaywrightScaffold -RepositoryRoot $repository -Configuration @{ path = $outside } } | Should -Throw '*repository-relative*'
        Test-Path -LiteralPath $outside | Should -BeFalse

        $result = New-SetupPlaywrightScaffold -RepositoryRoot $repository -Configuration @{ path = 'tests/playwright' }
        Test-Path -LiteralPath (Join-Path $repository 'tests/playwright/package.json') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $repository 'tests/playwright/alm/auth.setup.ts') | Should -BeTrue
        Get-Content -LiteralPath (Join-Path $repository 'tests/playwright/alm/auth.setup.ts') -Raw | Should -Match 'waitForOtpOrCompletion'
        Get-Content -LiteralPath (Join-Path $repository 'tests/playwright/alm/auth.setup.ts') -Raw | Should -Match 'certauth\.login\.microsoftonline\.com'
        Get-Content -LiteralPath (Join-Path $repository 'tests/playwright/alm/auth.setup.ts') -Raw | Should -Match 'Use a certificate or smart card'
        Get-Content -LiteralPath (Join-Path $repository 'tests/playwright/alm/auth.setup.ts') -Raw | Should -Match 'waitForCertificateStep'
        $result.Created | Should -Contain 'package.json'
    }
}

Describe 'Playwright account value editor' {
    BeforeEach {
        $script:textAnswers.Clear()
        $script:secretAnswers.Clear()
        $script:yesNoAnswers.Clear()
        $script:environment = [pscustomobject]@{
            ShortName              = 'TEST'
            Url                    = 'https://contoso-test.crm.dynamics.com'
            DataverseRuntimeValues = @{}
        }
    }

    It 'stores username, password and TOTP values on the environment' {
        $script:textAnswers.Enqueue('maker@contoso.com')
        $script:yesNoAnswers.Enqueue($true) # TOTP MFA
        $script:secretAnswers.Enqueue('password-value')
        $script:secretAnswers.Enqueue('JBSWY3DPEHPK3PXP')

        Invoke-SetupPlaywrightAccountValuesEditor -EnvironmentConfiguration $script:environment -Accounts @('maker')

        (Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $script:environment -RuntimeName 'ALM_TEST_MAKER_USERNAME').Value | Should -Be 'maker@contoso.com'
        (Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $script:environment -RuntimeName 'ALM_TEST_MAKER_PASSWORD').Value | Should -Be 'password-value'
        (Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $script:environment -RuntimeName 'ALM_TEST_MAKER_TOTP_SECRET').Value | Should -Be 'JBSWY3DPEHPK3PXP'
    }

    It 'keeps existing secrets and skips TOTP for an account without MFA' {
        Update-SetupDataverseRuntimeValueState -EnvironmentConfiguration $script:environment -RuntimeName 'ALM_TEST_MAKER_PASSWORD' -Value 'existing' -IsConfigured:$true -IsSensitive:$true
        $script:textAnswers.Enqueue('maker@contoso.com')
        $script:yesNoAnswers.Enqueue($false) # keep existing password
        $script:yesNoAnswers.Enqueue($false) # no TOTP

        Invoke-SetupPlaywrightAccountValuesEditor -EnvironmentConfiguration $script:environment -Accounts @('maker')

        (Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $script:environment -RuntimeName 'ALM_TEST_MAKER_PASSWORD').Value | Should -Be 'existing'
        Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $script:environment -RuntimeName 'ALM_TEST_MAKER_TOTP_SECRET' | Should -BeNullOrEmpty
    }

    It 'stores a certificate and PFX password for certificate authentication' {
        $script:textAnswers.Enqueue('maker@contoso.com')
        $script:yesNoAnswers.Enqueue($true) # PFX has a password
        $script:secretAnswers.Enqueue("YmFzZTY0`nLXBmeA==")
        $script:secretAnswers.Enqueue('pfx-password-value')

        Invoke-SetupPlaywrightAccountValuesEditor -EnvironmentConfiguration $script:environment -Accounts @('maker') -Authentication Certificate

        (Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $script:environment -RuntimeName 'ALM_TEST_MAKER_USERNAME').Value | Should -Be 'maker@contoso.com'
        (Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $script:environment -RuntimeName 'ALM_TEST_MAKER_CERTIFICATE').Value | Should -Be 'YmFzZTY0LXBmeA=='
        (Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $script:environment -RuntimeName 'ALM_TEST_MAKER_CERTIFICATE_PASSWORD').Value | Should -Be 'pfx-password-value'
        Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $script:environment -RuntimeName 'ALM_TEST_MAKER_PASSWORD' | Should -BeNullOrEmpty
    }

    It 'lists only the secrets for the selected authentication method' {
        @(Get-SetupPlaywrightSecretVariableNames -Accounts @('maker')) | Should -Be @(
            'ALM_TEST_MAKER_PASSWORD'
            'ALM_TEST_MAKER_TOTP_SECRET'
        )
        @(Get-SetupPlaywrightSecretVariableNames -Accounts @('maker') -Authentication Certificate) | Should -Be @(
            'ALM_TEST_MAKER_CERTIFICATE'
            'ALM_TEST_MAKER_CERTIFICATE_PASSWORD'
        )
    }

    It 'lists no provider secret names while UI tests are disabled' {
        @(Get-SetupPlaywrightEnabledSecretVariableNames -Configuration @{ enabled = $false; accounts = @('maker') }) | Should -HaveCount 0
        @(Get-SetupPlaywrightEnabledSecretVariableNames -Configuration $null) | Should -HaveCount 0
        @(Get-SetupPlaywrightEnabledSecretVariableNames -Configuration @{ enabled = $true; accounts = @('maker') }) | Should -Be @(
            'ALM_TEST_MAKER_PASSWORD'
            'ALM_TEST_MAKER_TOTP_SECRET'
        )
        @(Get-SetupPlaywrightEnabledSecretVariableNames -Configuration ([pscustomobject]@{
                    enabled               = $true
                    accounts              = @('maker')
                    accountAuthentication = 'Certificate'
                })) | Should -Be @(
            'ALM_TEST_MAKER_CERTIFICATE'
            'ALM_TEST_MAKER_CERTIFICATE_PASSWORD'
        )
    }
}
