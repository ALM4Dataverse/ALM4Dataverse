BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/configuration-diagnostics.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/playwright-tests.ps1')
    . (Join-Path $repoRoot 'setup/common/source-project-scaffolding.ps1')
    . (Join-Path $repoRoot 'setup/common/playwright-test-configuration.ps1')

    $script:playwrightEnvironmentNames = @(
        'ALM_TEST_BASE_URL'
        'ALM_TEST_ACCOUNTS'
        'ALM_TEST_STAGE'
        'ALM_TEST_ENVIRONMENT_NAME'
        'ALM_TEST_REPORT_DIR'
        'ALM_TEST_JUNIT_FILE'
        'ALM_TEST_TIMEOUT_MINUTES'
        'PLAYWRIGHT_HTML_OUTPUT_DIR'
        'PLAYWRIGHT_JUNIT_OUTPUT_FILE'
        'ALM_TEST_SKIP_BROWSER_INSTALL'
    )
}

Describe 'Playwright UI test configuration' {
    It 'defaults to disabled, opt-in and pre-export plus pre-deploy stages' {
        $settings = Get-AlmPlaywrightTestConfiguration -Config @{}

        $settings.Enabled | Should -BeFalse
        $settings.Path | Should -Be 'tests/playwright'
        $settings.RunOn | Should -Be @('preExport', 'preDeploy')
        $settings.EnvironmentMode | Should -Be 'OptIn'
        $settings.FailOperation | Should -BeTrue
        $settings.Accounts.Count | Should -Be 0
        $settings.AccountAuthentication | Should -Be 'Password'
    }

    It 'normalizes account slots and rejects duplicate names' {
        $settings = Get-AlmPlaywrightTestConfiguration -Config @{
            playwright = @{
                enabled  = $true
                accounts = @('Maker', 'approver')
            }
        }

        $settings.Accounts | Should -Be @('maker', 'approver')
        { Get-AlmPlaywrightTestConfiguration -Config @{ playwright = @{ enabled = $true; accounts = @('maker', 'MAKER') } } } |
            Should -Throw '*duplicate slot*'
    }

    It 'rejects unsafe paths and unknown stages' {
        { Get-AlmPlaywrightTestConfiguration -Config @{ playwright = @{ enabled = $true; path = '../outside' } } } |
            Should -Throw '*repository-relative path*'
        { Get-AlmPlaywrightTestConfiguration -Config @{ playwright = @{ enabled = $true; runOn = @('afterLunch') } } } |
            Should -Throw '*unsupported stage*'
    }

    It 'accepts only password or certificate account authentication' {
        (Get-AlmPlaywrightTestConfiguration -Config @{ playwright = @{ accountAuthentication = 'Certificate' } }).AccountAuthentication | Should -Be 'Certificate'
        (Get-AlmPlaywrightTestConfiguration -Config @{ playwright = @{ accountAuthentication = 'password' } }).AccountAuthentication | Should -Be 'Password'
        { Get-AlmPlaywrightTestConfiguration -Config @{ playwright = @{ accountAuthentication = 'Federated' } } } |
            Should -Throw '*accountAuthentication*Password*Certificate*'
    }

    It 'selects opt-in environments case-insensitively and supports all with exclusions' {
        $optIn = Get-AlmPlaywrightTestConfiguration -Config @{
            playwright = @{ enabled = $true; environmentMode = 'OptIn'; environments = @('TEST', 'Dev-main') }
        }
        (Test-AlmPlaywrightEnvironmentSelected -Settings $optIn -EnvironmentName 'test') | Should -BeTrue
        (Test-AlmPlaywrightEnvironmentSelected -Settings $optIn -EnvironmentName 'PROD') | Should -BeFalse

        $all = Get-AlmPlaywrightTestConfiguration -Config @{
            playwright = @{ enabled = $true; environmentMode = 'All'; excludedEnvironments = @('PROD') }
        }
        (Test-AlmPlaywrightEnvironmentSelected -Settings $all -EnvironmentName 'TEST') | Should -BeTrue
        (Test-AlmPlaywrightEnvironmentSelected -Settings $all -EnvironmentName 'prod') | Should -BeFalse
        (Test-AlmPlaywrightEnvironmentSelected -Settings $all -EnvironmentName '') | Should -BeFalse
    }

    It 'derives provider names and lists only secret names' {
        Get-AlmPlaywrightAccountVariableName -Account 'maker' -Kind username | Should -Be 'ALM_TEST_MAKER_USERNAME'
        Get-AlmPlaywrightAccountVariableName -Account 'maker' -Kind password | Should -Be 'ALM_TEST_MAKER_PASSWORD'
        Get-AlmPlaywrightAccountVariableName -Account 'maker' -Kind totpSecret | Should -Be 'ALM_TEST_MAKER_TOTP_SECRET'
        Get-AlmPlaywrightAccountVariableName -Account 'maker' -Kind certificate | Should -Be 'ALM_TEST_MAKER_CERTIFICATE'
        Get-AlmPlaywrightAccountVariableName -Account 'maker' -Kind certificatePassword | Should -Be 'ALM_TEST_MAKER_CERTIFICATE_PASSWORD'
        @(Get-AlmPlaywrightSecretVariableNames -Accounts @('maker')) | Should -Be @(
            'ALM_TEST_MAKER_PASSWORD'
            'ALM_TEST_MAKER_TOTP_SECRET'
        )
        @(Get-AlmPlaywrightSecretVariableNames -Accounts @('maker') -Authentication Certificate) | Should -Be @(
            'ALM_TEST_MAKER_CERTIFICATE'
            'ALM_TEST_MAKER_CERTIFICATE_PASSWORD'
        )
    }
}

Describe 'Playwright account manifest and runner' {
    BeforeEach {
        $script:previousValues = @{}
        foreach ($name in $script:playwrightEnvironmentNames) {
            $script:previousValues[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
    }

    AfterEach {
        foreach ($name in $script:playwrightEnvironmentNames) {
            [Environment]::SetEnvironmentVariable($name, $script:previousValues[$name])
        }
    }

    It 'requires a username and password but keeps TOTP optional' {
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_USERNAME', 'maker@example.invalid')
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_PASSWORD', 'secret-value')
        $settings = Get-AlmPlaywrightTestConfiguration -Config @{ playwright = @{ enabled = $true; accounts = @('maker') } }

        $manifest = @(Get-AlmPlaywrightAccountManifest -Settings $settings -EnvironmentName 'TEST' -Stage 'preDeploy')
        $manifest.Count | Should -Be 1
        $manifest[0].Id | Should -Be 'maker'
        $manifest[0].Username | Should -Be 'maker@example.invalid'
        $manifest[0].TotpEnvironmentVariable | Should -Be ''
        (ConvertTo-Json -InputObject $manifest -Compress) | Should -Not -Match 'secret-value'
    }

    It 'builds a certificate manifest without password or certificate values' {
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_USERNAME', 'maker@example.invalid')
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_CERTIFICATE', 'YmFzZTY0LXBmeA==')
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_CERTIFICATE_PASSWORD', 'pfx-password-value')
        $settings = Get-AlmPlaywrightTestConfiguration -Config @{
            playwright = @{ enabled = $true; accounts = @('maker'); accountAuthentication = 'Certificate' }
        }

        $manifest = @(Get-AlmPlaywrightAccountManifest -Settings $settings -EnvironmentName 'TEST' -Stage 'preDeploy')
        $manifest.Count | Should -Be 1
        $manifest[0].Authentication | Should -Be 'Certificate'
        $manifest[0].CertificateEnvironmentVariable | Should -Be 'ALM_TEST_MAKER_CERTIFICATE'
        $manifest[0].CertificatePasswordEnvironmentVariable | Should -Be 'ALM_TEST_MAKER_CERTIFICATE_PASSWORD'
        $manifest[0].PSObject.Properties.Name | Should -Not -Contain 'PasswordEnvironmentVariable'
        $serialized = ConvertTo-Json -InputObject $manifest -Compress
        $serialized | Should -Not -Match 'YmFzZTY0LXBmeA'
        $serialized | Should -Not -Match 'pfx-password-value'

        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_CERTIFICATE', $null)
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_CERTIFICATE_PASSWORD', $null)
    }

    It 'names every missing provider value without reading secrets' {
        foreach ($name in @('ALM_TEST_MAKER_USERNAME', 'ALM_TEST_MAKER_PASSWORD', 'ALM_TEST_MAKER_TOTP_SECRET')) {
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        $settings = Get-AlmPlaywrightTestConfiguration -Config @{ playwright = @{ enabled = $true; accounts = @('maker') } }

        { Get-AlmPlaywrightAccountManifest -Settings $settings -EnvironmentName 'TEST' -Stage 'preDeploy' } |
            Should -Throw '*ALM_TEST_MAKER_USERNAME*ALM_TEST_MAKER_PASSWORD*'
    }

    It 'names a missing certificate without requiring a password' {
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_USERNAME', 'maker@example.invalid')
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_PASSWORD', $null)
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_CERTIFICATE', $null)
        $settings = Get-AlmPlaywrightTestConfiguration -Config @{
            playwright = @{ enabled = $true; accounts = @('maker'); accountAuthentication = 'Certificate' }
        }

        { Get-AlmPlaywrightAccountManifest -Settings $settings -EnvironmentName 'TEST' -Stage 'preDeploy' } |
            Should -Throw '*ALM_TEST_MAKER_CERTIFICATE*'
    }

    It 'does nothing when disabled or outside the selected environment' {
        $disabled = Invoke-AlmPlaywrightTestRun -BaseDirectory $TestDrive -Stage preDeploy -EnvironmentName 'TEST' -Config @{}
        $disabled.Ran | Should -BeFalse
        $disabled.Reason | Should -Match 'disabled'

        $notSelected = Invoke-AlmPlaywrightTestRun -BaseDirectory $TestDrive -Stage preDeploy -EnvironmentName 'TEST' -Config @{
            playwright = @{ enabled = $true; accounts = @('maker'); environmentMode = 'OptIn'; environments = @('PROD') }
        }
        $notSelected.Ran | Should -BeFalse
        $notSelected.Reason | Should -Match 'not selected'
    }

    It 'runs the PowerShell entrypoint and writes a JSON result' {
        $baseDirectory = Join-Path $TestDrive 'entrypoint'
        New-Item -ItemType Directory -Path $baseDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $baseDirectory 'alm-config.psd1') -Value '@{ playwright = @{ enabled = $false; accounts = @(''maker'') } }'
        $resultPath = Join-Path $TestDrive 'playwright-result.json'

        & (Join-Path $repoRoot 'pipelines/scripts/run-playwright-tests.ps1') -BaseDirectory $baseDirectory -Stage preDeploy -EnvironmentName 'TEST' -ResultPath $resultPath

        $written = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
        $written.Ran | Should -BeFalse
        $written.Reason | Should -Match 'disabled'
    }

    It 'accepts a minimal playwright section when merging defaults' {
        $baseDirectory = Join-Path $TestDrive 'minimal'
        New-Item -ItemType Directory -Path $baseDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $baseDirectory 'alm-config.psd1') -Value '@{ playwright = @{ enabled = $true; accounts = @(''maker'') } }'

        $config = Get-AlmConfig -BaseDirectory $baseDirectory -LogConfig:$false
        $settings = Get-AlmPlaywrightTestConfiguration -Config $config

        $settings.Enabled | Should -BeTrue
        $settings.Accounts | Should -Be @('maker')
        $settings.RunOn | Should -Be @('preExport', 'preDeploy')
        $settings.Environments.Count | Should -Be 0
        $settings.ExcludedEnvironments.Count | Should -Be 0
    }

    It 'allows a standalone run even when no deployment stage is selected' {
        $project = Join-Path $TestDrive 'tests/playwright'
        New-Item -ItemType Directory -Path $project -Force | Out-Null
        Set-Content -Path (Join-Path $project 'package.json') -Value '{}'
        Set-Content -Path (Join-Path $project 'package-lock.json') -Value '{}'
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_USERNAME', 'maker@example.invalid')
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_PASSWORD', 'secret-value')
        [Environment]::SetEnvironmentVariable('ALM_TEST_SKIP_BROWSER_INSTALL', 'true')
        Mock Invoke-AlmPlaywrightNativeCommand { return 0 }

        $result = Invoke-AlmPlaywrightTestRun -BaseDirectory $TestDrive -Stage standalone -EnvironmentName 'Dev-main' -BaseUrl 'https://contoso.example.invalid' -Config @{
            playwright = @{ enabled = $true; accounts = @('maker'); environments = @('Dev-main'); runOn = @() }
        }

        $result.Ran | Should -BeTrue
        $result.Succeeded | Should -BeTrue
    }

    It 'runs the project and passes only variable names to Playwright' {
        $project = Join-Path $TestDrive 'tests/playwright'
        New-Item -ItemType Directory -Path $project -Force | Out-Null
        Set-Content -Path (Join-Path $project 'package.json') -Value '{}'
        Set-Content -Path (Join-Path $project 'package-lock.json') -Value '{}'
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_USERNAME', 'maker@example.invalid')
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_PASSWORD', 'secret-value')
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_TOTP_SECRET', 'JBSWY3DPEHPK3PXP')
        [Environment]::SetEnvironmentVariable('ALM_TEST_SKIP_BROWSER_INSTALL', 'true')

        $script:recordedCommands = @()
        $script:manifestDuringTest = $null
        Mock Invoke-AlmPlaywrightNativeCommand {
            $script:recordedCommands += "$Command $($Arguments -join ' ')"
            if ($Command -eq 'npx') {
                $script:manifestDuringTest = $env:ALM_TEST_ACCOUNTS
            }
            return 0
        }

        $result = Invoke-AlmPlaywrightTestRun -BaseDirectory $TestDrive -Stage preDeploy -EnvironmentName 'TEST' -BaseUrl 'https://contoso.example.invalid' -Config @{
            playwright = @{ enabled = $true; accounts = @('maker'); environments = @('TEST'); runOn = @('preDeploy') }
        }

        $result.Ran | Should -BeTrue
        $result.Succeeded | Should -BeTrue
        $result.ReportDirectory | Should -Match 'playwright-report[\\/]preDeploy'
        $result.JUnitPath | Should -Match 'playwright-results[\\/]preDeploy[\\/]results\.xml'
        $script:recordedCommands | Should -Contain 'npm ci --no-audit --no-fund'
        $script:recordedCommands | Should -Contain 'npx playwright test'
        $script:manifestDuringTest | Should -Match 'PasswordEnvironmentVariable'
        $script:manifestDuringTest | Should -Not -Match 'secret-value'
    }

    It 'honors failOperation after writing reports' {
        $project = Join-Path $TestDrive 'tests/playwright'
        New-Item -ItemType Directory -Path $project -Force | Out-Null
        Set-Content -Path (Join-Path $project 'package.json') -Value '{}'
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_USERNAME', 'maker@example.invalid')
        [Environment]::SetEnvironmentVariable('ALM_TEST_MAKER_PASSWORD', 'secret-value')
        [Environment]::SetEnvironmentVariable('ALM_TEST_SKIP_BROWSER_INSTALL', 'true')
        Mock Invoke-AlmPlaywrightNativeCommand { return 0 }
        Mock Invoke-AlmPlaywrightNativeCommand { if ($Command -eq 'npx' -and $Arguments -contains 'test') { return 1 } return 0 }

        $warned = Invoke-AlmPlaywrightTestRun -BaseDirectory $TestDrive -Stage preDeploy -EnvironmentName 'TEST' -BaseUrl 'https://contoso.example.invalid' -Config @{
            playwright = @{ enabled = $true; accounts = @('maker'); environments = @('TEST'); failOperation = $false }
        }
        $warned.Succeeded | Should -BeFalse
        $warned.ExitCode | Should -Be 1

        { Invoke-AlmPlaywrightTestRun -BaseDirectory $TestDrive -Stage preDeploy -EnvironmentName 'TEST' -BaseUrl 'https://contoso.example.invalid' -Config @{
                playwright = @{ enabled = $true; accounts = @('maker'); environments = @('TEST'); failOperation = $true }
            } } | Should -Throw '*Playwright UI tests failed*'
    }
}

Describe 'Playwright report summary' {
    BeforeEach {
        $script:savedSummaryEnvironment = @{}
        foreach ($name in @('GITHUB_STEP_SUMMARY', 'GITHUB_WORKSPACE', 'GITHUB_SERVER_URL', 'GITHUB_REPOSITORY', 'GITHUB_RUN_ID')) {
            $script:savedSummaryEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        $script:summaryPath = Join-Path $TestDrive 'step-summary.md'
        Remove-Item -LiteralPath $script:summaryPath -Force -ErrorAction SilentlyContinue
        $env:GITHUB_STEP_SUMMARY = $script:summaryPath
        $env:GITHUB_WORKSPACE = $TestDrive
        $env:GITHUB_SERVER_URL = 'https://github.com'
        $env:GITHUB_REPOSITORY = 'owner/repository'
        $env:GITHUB_RUN_ID = '12345'
        $script:summaryScript = Join-Path $repoRoot '.github/actions/common/write-playwright-summary.ps1'
    }

    AfterEach {
        foreach ($name in $script:savedSummaryEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedSummaryEnvironment[$name])
        }
    }

    It 'lists stage folders and links to the run artifacts' {
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'playwright-report/preExport'), (Join-Path $TestDrive 'playwright-report/preDeploy') -Force | Out-Null

        & $script:summaryScript -ReportDirectory 'playwright-report' -ArtifactName 'playwright-report'

        $content = Get-Content -LiteralPath $script:summaryPath -Raw
        $content | Should -Match 'Playwright UI tests'
        $content | Should -Match 'preDeploy'
        $content | Should -Match 'preExport'
        $content | Should -Match 'preDeploy/index\.html'
        $content | Should -Match 'runs/12345#artifacts'
        $content | Should -Match '`playwright-report` artifact'
    }

    It 'writes nothing when the report folder is missing' {
        & $script:summaryScript -ReportDirectory 'missing-report'

        Test-Path -LiteralPath $script:summaryPath | Should -BeFalse
    }

    It 'summarizes JUnit results and failed tests for each stage' {
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'playwright-report/preDeploy'), (Join-Path $TestDrive 'playwright-results/preDeploy') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'playwright-results/preDeploy/results.xml') -Value @'
<?xml version="1.0" encoding="UTF-8"?>
<testsuites tests="3" failures="1" errors="0" skipped="1" time="42.5">
  <testsuite name="MDA" tests="3" failures="1" errors="0" skipped="1" time="42.5">
    <testcase name="opens app" classname="MDA" time="2.0"><failure message="Expected title to match">Snapshot</failure></testcase>
    <testcase name="records data" classname="MDA" time="1.0" />
    <testcase name="edits data" classname="MDA" time="1.0"><skipped /></testcase>
  </testsuite>
</testsuites>
'@

        & $script:summaryScript -ReportDirectory 'playwright-report' -ArtifactName 'playwright-report'

        $content = Get-Content -LiteralPath $script:summaryPath -Raw
        $content | Should -Match '\| preDeploy \| Failed \| 3 \| 1 \| 1 \| 1 \| 42\.5s \|'
        $content | Should -Match '### Failed tests'
        $content | Should -Match 'MDA > opens app'
        $content | Should -Match 'Expected title to match'
        $content | Should -Match '`playwright-results` artifact'
        $content | Should -Match 'preDeploy/index\.html'
    }

    It 'writes nothing outside GitHub Actions without an Azure summary channel' {
        $savedTfBuild = $env:TF_BUILD
        try {
            $env:GITHUB_STEP_SUMMARY = ''
            $env:TF_BUILD = $null
            New-Item -ItemType Directory -Path (Join-Path $TestDrive 'missing-standalone-report/standalone') -Force | Out-Null

            & $script:summaryScript -ReportDirectory 'missing-standalone-report'

            Test-Path -LiteralPath $script:summaryPath | Should -BeFalse
        }
        finally {
            $env:TF_BUILD = $savedTfBuild
        }
    }
}

Describe 'Playwright setup configuration and scaffold' {
    It 'writes known keys first and preserves unknown keys' {
        $configuration = Get-SetupPlaywrightTestConfiguration -Config @{
            playwright = @{
                enabled         = $true
                path            = 'tests/ui'
                accounts        = @('Maker')
                accountAuthentication = 'Certificate'
                environmentMode = 'All'
                futureSetting   = 'keep-me'
            }
        }
        $data = ConvertTo-SetupPlaywrightConfigurationData -Configuration $configuration

        $data.enabled | Should -BeTrue
        $data.path | Should -Be 'tests/ui'
        $data.accounts | Should -Be @('maker')
        $data.accountAuthentication | Should -Be 'Certificate'
        $data.environmentMode | Should -Be 'All'
        $data.futureSetting | Should -Be 'keep-me'
    }

    It 'selects stored account values only for selected environments' {
        $configuration = [ordered]@{
            enabled              = $true
            environmentMode      = 'OptIn'
            environments         = @('TEST')
            excludedEnvironments = @()
        }
        (Test-SetupPlaywrightEnvironmentSelected -Configuration $configuration -EnvironmentName 'test') | Should -BeTrue
        (Test-SetupPlaywrightEnvironmentSelected -Configuration $configuration -EnvironmentName 'PROD') | Should -BeFalse
        (Test-SetupPlaywrightEnvironmentSelected -Configuration @{ enabled = $false } -EnvironmentName 'TEST') | Should -BeFalse
    }

    It 'warns about missing accounts, environments and test folders' {
        $warnings = @(Get-SetupPlaywrightTestWarning -Configuration ([ordered]@{
                    enabled         = $true
                    path            = 'tests/missing'
                    runOn           = @()
                    accounts        = @()
                    environmentMode = 'OptIn'
                    environments    = @()
                }) -RepositoryRoot $TestDrive)

        ($warnings -join ' ') | Should -Match 'no test account slots'
        ($warnings -join ' ') | Should -Match 'no environments'
        ($warnings -join ' ') | Should -Match 'does not exist'
        ($warnings -join ' ') | Should -Match 'no run stages'

        $unsafe = @(Get-SetupPlaywrightTestWarning -Configuration ([ordered]@{
                    enabled         = $true
                    path            = '../outside'
                    runOn           = @('preExport')
                    accounts        = @('maker')
                    environmentMode = 'OptIn'
                    environments    = @('TEST')
                }))
        ($unsafe -join ' ') | Should -Match 'relative path inside the repository'
    }

    It 'summarizes stages, accounts and environment selection' {
        $summary = Get-SetupPlaywrightTestSummary -Configuration ([ordered]@{
                enabled              = $true
                runOn                = @('preExport', 'preDeploy')
                accounts             = @('maker', 'approver')
                environmentMode      = 'OptIn'
                environments         = @('Dev-main', 'TEST')
                excludedEnvironments = @()
            })

        $summary | Should -Match 'preExport, preDeploy'
        $summary | Should -Match 'maker, approver'
        $summary | Should -Match 'Dev-main, TEST'
    }

    It 'scaffolds missing files and keeps existing ones' {
        $root = Join-Path $TestDrive 'scaffold'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $configuration = [ordered]@{ path = 'tests/playwright'; accounts = @('maker') }

        $first = New-SetupPlaywrightScaffold -RepositoryRoot $root -Configuration $configuration
        $first.Created | Should -Contain 'package.json'
        $first.Created | Should -Contain 'alm/auth.setup.ts'
        $first.Created | Should -Contain 'alm/accounts.ts'
        Test-Path (Join-Path $root 'tests/playwright/package.json') | Should -BeTrue
        Get-Content (Join-Path $root 'tests/playwright/package.json') -Raw | Should -Match 'otpauth'
        Get-Content (Join-Path $root 'tests/playwright/package.json') -Raw | Should -Match '@types/node'
        Get-Content (Join-Path $root 'tests/playwright/alm/auth.setup.ts') -Raw | Should -Match 'ALM_TEST_ACCOUNTS'
        Get-Content (Join-Path $root 'tests/playwright/alm/auth.setup.ts') -Raw | Should -Match 'OTPAuth'
        Get-Content (Join-Path $root 'tests/playwright/alm/auth.setup.ts') -Raw | Should -Match 'clientCertificates'
        Get-Content (Join-Path $root 'tests/playwright/alm/auth.setup.ts') -Raw | Should -Match 'CertificateEnvironmentVariable'
        Get-Content (Join-Path $root 'tests/playwright/alm/auth.setup.ts') -Raw | Should -Match 'readSignInError'

        $second = New-SetupPlaywrightScaffold -RepositoryRoot $root -Configuration $configuration
        $second.Created.Count | Should -Be 0
        $second.Skipped | Should -Contain 'package.json'
    }
}

Describe 'Playwright phase timings' {
    BeforeEach {
        $script:savedTimingEnvironment = @{}
        foreach ($name in @($script:playwrightEnvironmentNames + @('ALM_TEST_TIMINGACCOUNT_USERNAME', 'ALM_TEST_TIMINGACCOUNT_PASSWORD', 'ALM_TEST_TIMINGACCOUNT_TOTP_SECRET', 'ALM_TEST_TIMINGACCOUNT_CERTIFICATE', 'ALM_TEST_TIMINGACCOUNT_CERTIFICATE_PASSWORD'))) {
            $script:savedTimingEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        $script:timingProject = Join-Path $TestDrive "timing-playwright-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory -Path $script:timingProject -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:timingProject 'package.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $script:timingProject 'package-lock.json') -Value '{}'
        [Environment]::SetEnvironmentVariable('ALM_TEST_TIMINGACCOUNT_USERNAME', 'timing@example.invalid')
        [Environment]::SetEnvironmentVariable('ALM_TEST_TIMINGACCOUNT_PASSWORD', 'secret-value')
        $script:timingFile = Join-Path $TestDrive "playwright-timings-$([guid]::NewGuid().ToString('N')).json"
    }

    AfterEach {
        foreach ($name in $script:savedTimingEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedTimingEnvironment[$name])
        }
    }

    It 'records project install, browser install and test phase timings' {
        Mock Invoke-AlmPlaywrightNativeCommand { return 0 }
        $result = Invoke-AlmPlaywrightTestRun -BaseDirectory $TestDrive -Stage preDeploy -EnvironmentName 'TEST' -BaseUrl 'https://contoso.example.invalid' -TimingPath $script:timingFile -TimingScope 'Deploy test' -Config @{
            playwright = @{ enabled = $true; path = (Split-Path -Leaf $script:timingProject); accounts = @('timingaccount'); environments = @('TEST'); runOn = @('preDeploy') }
        }

        $result.Ran | Should -BeTrue
        $entries = @((Get-Content -LiteralPath $script:timingFile -Raw | ConvertFrom-Json).entries)
        @($entries.name) | Should -Contain 'Playwright UI tests (preDeploy)'
        @($entries.name) | Should -Contain 'Install Playwright project (preDeploy)'
        @($entries.name) | Should -Contain 'Install Playwright Chromium (preDeploy)'
        @($entries.name) | Should -Contain 'Run Playwright tests (preDeploy)'
        @($entries | Where-Object { $_.category -ne 'Playwright' -or $_.scope -ne 'Deploy test' }).Count | Should -Be 0
        @($entries | Where-Object { $_.status -ne 'Succeeded' }).Count | Should -Be 0
    }

    It 'marks a failed test phase as failed when the run continues' {
        Mock Invoke-AlmPlaywrightNativeCommand {
            if ($Command -eq 'npx' -and $Arguments -contains 'test') { return 1 }
            return 0
        }
        $result = Invoke-AlmPlaywrightTestRun -BaseDirectory $TestDrive -Stage preDeploy -EnvironmentName 'TEST' -BaseUrl 'https://contoso.example.invalid' -TimingPath $script:timingFile -TimingScope 'Deploy test' -Config @{
            playwright = @{ enabled = $true; path = (Split-Path -Leaf $script:timingProject); accounts = @('timingaccount'); environments = @('TEST'); runOn = @('preDeploy'); failOperation = $false }
        }

        $result.Succeeded | Should -BeFalse
        $entries = @((Get-Content -LiteralPath $script:timingFile -Raw | ConvertFrom-Json).entries)
        @($entries | Where-Object { $_.name -eq 'Run Playwright tests (preDeploy)' })[0].status | Should -Be 'Failed'
        @($entries | Where-Object { $_.name -eq 'Playwright UI tests (preDeploy)' })[0].status | Should -Be 'Failed'
    }
}
