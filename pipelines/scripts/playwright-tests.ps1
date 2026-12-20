function Invoke-AlmPlaywrightNativeCommand {
    <#
    .SYNOPSIS
        Runs one native test command and returns its exit code.
    .DESCRIPTION
        Resolves the command through PATH, runs it in the requested directory and
        streams its output to the host. Missing commands and launch failures throw
        a message that names the tool. A non-zero exit code is returned rather than
        thrown so the caller can apply the configured failure policy after reports
        have been written.
    .PARAMETER Command
        Executable name such as npm or npx.
    .PARAMETER Arguments
        Arguments passed without shell interpolation.
    .PARAMETER WorkingDirectory
        Directory containing the Playwright project.
    .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][string]$Command,
        [Parameter()][AllowEmptyCollection()][string[]]$Arguments = @(),
        [Parameter(Mandatory)][string]$WorkingDirectory
    )

    $resolved = Get-Command -Name $Command -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $resolved) {
        throw "Playwright UI tests require '$Command' on PATH. Install Node.js with npm, or run installdependencies.ps1 with -ForPlaywrightTests."
    }

    Push-Location -LiteralPath $WorkingDirectory
    try {
        & $resolved.Source @Arguments 2>&1 | ForEach-Object { Write-Host ([string]$_) }
        $exitCode = $LASTEXITCODE
        return [int]$exitCode
    }
    finally {
        Pop-Location
    }
}

function Invoke-AlmPlaywrightTestRun {
    <#
    .SYNOPSIS
        Runs configured Playwright UI tests for one environment and stage.
    .DESCRIPTION
        Does nothing unless the feature is enabled, the environment is selected,
        and the stage is configured. Resolves the configured credential values per
        account slot, prepares stage-specific report paths, installs the project and
        Chromium, then runs npx playwright test. The account manifest contains
        usernames, the authentication method and variable names only; secret values
        stay in process variables passed to Playwright. Missing values fail before
        any test starts. A failed run is thrown when failOperation is true and warned
        otherwise, after reports are produced.
    .PARAMETER BaseDirectory
        Repository or artifact directory containing alm-config.psd1 and the test path.
    .PARAMETER Stage
        preExport, preDeploy, postDeploy or standalone.
    .PARAMETER EnvironmentName
        Provider environment name used for selection and diagnostics.
    .PARAMETER BaseUrl
        Application URL; defaults to DATAVERSE_URL.
    .PARAMETER Config
        Merged configuration. Loaded from BaseDirectory when omitted.
    .OUTPUTS
        PSCustomObject with Ran, Succeeded, ExitCode, Reason, EnvironmentName,
        Stage, ReportDirectory and JUnitPath.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$BaseDirectory,
        [Parameter(Mandatory)][ValidateSet('preExport', 'preDeploy', 'postDeploy', 'standalone')][string]$Stage,
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = '',
        [Parameter()][AllowEmptyString()][string]$BaseUrl = '',
        [Parameter()][AllowEmptyString()][string]$TestFilter = '',
        [Parameter()][System.Collections.IDictionary]$Config,
        [Parameter()][AllowEmptyString()][string]$TimingPath = '',
        [Parameter()][AllowEmptyString()][string]$TimingScope = ''
    )

    if (-not $Config) {
        $Config = Get-AlmConfig -BaseDirectory $BaseDirectory -LogConfig:$false
    }
    $settings = Get-AlmPlaywrightTestConfiguration -Config $Config
    $result = [pscustomobject]@{
        Ran              = $false
        Succeeded        = $true
        ExitCode         = 0
        Reason           = ''
        EnvironmentName  = $EnvironmentName
        Stage            = $Stage
        ReportDirectory  = ''
        JUnitPath        = ''
    }

    if (-not $settings.Enabled) {
        $result.Reason = 'Playwright UI tests are disabled.'
        return $result
    }
    if (-not (Test-AlmPlaywrightEnvironmentSelected -Settings $settings -EnvironmentName $EnvironmentName)) {
        $result.Reason = "Environment '$EnvironmentName' is not selected for Playwright UI tests."
        return $result
    }
    if ($Stage -ne 'standalone' -and $settings.RunOn -notcontains $Stage) {
        $result.Reason = "Stage '$Stage' is not configured for Playwright UI tests."
        return $result
    }
    if (@($settings.Accounts).Count -eq 0) {
        throw "Playwright UI tests are enabled for '$EnvironmentName' but playwright.accounts is empty. Add at least one account slot in alm-config.psd1."
    }
    if ([string]::IsNullOrWhiteSpace($BaseUrl)) {
        $BaseUrl = [string]$env:DATAVERSE_URL
    }
    if ([string]::IsNullOrWhiteSpace($BaseUrl)) {
        throw "Playwright UI tests for '$EnvironmentName' require a base URL. Set DATAVERSE_URL or pass -BaseUrl."
    }

    $projectPath = [System.IO.Path]::GetFullPath((Join-Path $BaseDirectory $settings.Path))
    $packagePath = Join-Path $projectPath 'package.json'
    if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) {
        throw "Playwright UI tests expect a package.json at '$projectPath'. Run guided setup to scaffold tests, or correct playwright.path."
    }

    $reportDirectory = if (-not [string]::IsNullOrWhiteSpace([string]$env:ALM_TEST_REPORT_DIR)) {
        [string]$env:ALM_TEST_REPORT_DIR
    }
    else {
        Join-Path $BaseDirectory "playwright-report/$Stage"
    }
    $junitPath = if (-not [string]::IsNullOrWhiteSpace([string]$env:ALM_TEST_JUNIT_FILE)) {
        [string]$env:ALM_TEST_JUNIT_FILE
    }
    else {
        Join-Path $BaseDirectory "playwright-results/$Stage/results.xml"
    }
    New-Item -ItemType Directory -Path $reportDirectory -Force | Out-Null
    $junitDirectory = Split-Path -Parent $junitPath
    if (-not [string]::IsNullOrWhiteSpace($junitDirectory)) {
        New-Item -ItemType Directory -Path $junitDirectory -Force | Out-Null
    }

    $manifest = @(Get-AlmPlaywrightAccountManifest -Settings $settings -EnvironmentName $EnvironmentName -Stage $Stage)
    $envNames = @(
        'ALM_TEST_BASE_URL'
        'ALM_TEST_ACCOUNTS'
        'ALM_TEST_STAGE'
        'ALM_TEST_ENVIRONMENT_NAME'
        'ALM_TEST_REPORT_DIR'
        'ALM_TEST_JUNIT_FILE'
        'ALM_TEST_TIMEOUT_MINUTES'
        'PLAYWRIGHT_HTML_OUTPUT_DIR'
        'PLAYWRIGHT_JUNIT_OUTPUT_FILE'
    )
    $previousEnvironment = @{}
    foreach ($envName in $envNames) {
        $previousEnvironment[$envName] = [Environment]::GetEnvironmentVariable($envName)
    }
    $resolvedTimingPath = if (-not [string]::IsNullOrWhiteSpace($TimingPath)) { $TimingPath } else { Get-AlmCiTimingPath }
    $playwrightTiming = Start-AlmCiTimingPhase -Name "Playwright UI tests ($Stage)" -Category 'Playwright' -Path $resolvedTimingPath -Scope $TimingScope
    $playwrightTimingStatus = 'Succeeded'

    try {
        $env:ALM_TEST_BASE_URL = $BaseUrl.TrimEnd('/')
        $env:ALM_TEST_ACCOUNTS = ConvertTo-Json -InputObject @($manifest) -Depth 5 -Compress
        $env:ALM_TEST_STAGE = $Stage
        $env:ALM_TEST_ENVIRONMENT_NAME = $EnvironmentName
        $env:ALM_TEST_REPORT_DIR = $reportDirectory
        $env:ALM_TEST_JUNIT_FILE = $junitPath
        $env:ALM_TEST_TIMEOUT_MINUTES = [string]$settings.TimeoutMinutes
        $env:PLAYWRIGHT_HTML_OUTPUT_DIR = $reportDirectory
        $env:PLAYWRIGHT_JUNIT_OUTPUT_FILE = $junitPath

        Write-AlmCiSection "Playwright UI tests for '$EnvironmentName' ($Stage)"
        Write-Host "Project: $projectPath"
        Write-Host "Account slots: $(@($settings.Accounts) -join ', ')"

        $lockPath = Join-Path $projectPath 'package-lock.json'
        $installArguments = if (Test-Path -LiteralPath $lockPath -PathType Leaf) {
            @('ci', '--no-audit', '--no-fund')
        }
        else {
            Write-AlmCiWarning "No package-lock.json was found at '$projectPath'; using npm install. Commit the generated lock file so test runs are repeatable."
            @('install', '--no-audit', '--no-fund')
        }
        $installTiming = Start-AlmCiTimingPhase -Name "Install Playwright project ($Stage)" -Category 'Playwright' -Path $resolvedTimingPath -Scope $TimingScope
        $installTimingStatus = 'Succeeded'
        try {
            $installExitCode = Invoke-AlmPlaywrightNativeCommand -Command 'npm' -Arguments $installArguments -WorkingDirectory $projectPath
            if ($installExitCode -ne 0) {
                $installTimingStatus = 'Failed'
                throw "npm dependency installation failed for '$projectPath' with exit code $installExitCode."
            }
        }
        catch {
            $installTimingStatus = 'Failed'
            throw
        }
        finally {
            Stop-AlmCiTimingPhase -Timer $installTiming -Status $installTimingStatus
        }

        if ([string]$env:ALM_TEST_SKIP_BROWSER_INSTALL -ne 'true') {
            $browserTiming = Start-AlmCiTimingPhase -Name "Install Playwright Chromium ($Stage)" -Category 'Playwright' -Path $resolvedTimingPath -Scope $TimingScope
            $browserTimingStatus = 'Succeeded'
            try {
                $browserExitCode = Invoke-AlmPlaywrightNativeCommand -Command 'npx' -Arguments @('playwright', 'install', 'chromium') -WorkingDirectory $projectPath
                if ($browserExitCode -ne 0) {
                    $browserTimingStatus = 'Failed'
                    throw "Playwright Chromium installation failed with exit code $browserExitCode."
                }
            }
            catch {
                $browserTimingStatus = 'Failed'
                throw
            }
            finally {
                Stop-AlmCiTimingPhase -Timer $browserTiming -Status $browserTimingStatus
            }
        }

        $testArguments = @('playwright', 'test')
        if (-not [string]::IsNullOrWhiteSpace($TestFilter)) {
            $testArguments += @('--grep', $TestFilter)
        }
        $testTiming = Start-AlmCiTimingPhase -Name "Run Playwright tests ($Stage)" -Category 'Playwright' -Path $resolvedTimingPath -Scope $TimingScope
        $testTimingStatus = 'Succeeded'
        try {
            $testExitCode = Invoke-AlmPlaywrightNativeCommand -Command 'npx' -Arguments $testArguments -WorkingDirectory $projectPath
            if ($testExitCode -ne 0) { $testTimingStatus = 'Failed' }
        }
        catch {
            $testTimingStatus = 'Failed'
            throw
        }
        finally {
            Stop-AlmCiTimingPhase -Timer $testTiming -Status $testTimingStatus
        }
        if ($testExitCode -ne 0) { $playwrightTimingStatus = 'Failed' }
        $result.Ran = $true
        $result.ExitCode = $testExitCode
        $result.ReportDirectory = $reportDirectory
        $result.JUnitPath = $junitPath
        $result.Succeeded = $testExitCode -eq 0
        if ($testExitCode -ne 0) {
            $message = "Playwright UI tests failed for '$EnvironmentName' at '$Stage' with exit code $testExitCode. Reports: '$reportDirectory' and '$junitPath'."
            if ($settings.FailOperation) {
                throw $message
            }
            Write-AlmCiWarning "$message The operation continues because playwright.failOperation is false."
        }
        return $result
    }
    catch {
        $playwrightTimingStatus = 'Failed'
        throw
    }
    finally {
        foreach ($envName in $envNames) {
            [Environment]::SetEnvironmentVariable($envName, $previousEnvironment[$envName])
        }
        Stop-AlmCiTimingPhase -Timer $playwrightTiming -Status $playwrightTimingStatus
    }
}
