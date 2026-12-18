<#
.SYNOPSIS
    Runs configured Playwright UI tests for one environment and stage.
.DESCRIPTION
    Entry point for direct PowerShell runs and the generated DEV test workflow or
    pipeline. Loads common helpers, evaluates the playwright configuration, and
    exits non-zero when tests ran and failed, even when failOperation is false.
    A disabled feature or an environment outside the selection succeeds without
    running tests so callers can invoke this script unconditionally.
.PARAMETER BaseDirectory
    Repository or artifact directory containing alm-config.psd1.
.PARAMETER Stage
    preExport, preDeploy, postDeploy or standalone. Standalone is the default for
    manual DEV runs.
.PARAMETER EnvironmentName
    Provider environment name used for opt-in selection.
.PARAMETER BaseUrl
    Application URL. Defaults to DATAVERSE_URL.
.PARAMETER ResultPath
    Optional file that receives the run result as JSON. Secret values are excluded.
.EXAMPLE
    .\pipelines\scripts\run-playwright-tests.ps1 -BaseDirectory . -Stage standalone -EnvironmentName 'Dev-main' -BaseUrl 'https://contoso-dev.crm.dynamics.com'
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$BaseDirectory,

    [Parameter()]
    [ValidateSet('preExport', 'preDeploy', 'postDeploy', 'standalone')]
    [string]$Stage = 'standalone',

    [Parameter()]
    [AllowEmptyString()]
    [string]$EnvironmentName = '',

    [Parameter()]
    [AllowEmptyString()]
    [string]$BaseUrl = '',

    [Parameter()]
    [AllowEmptyString()]
    [string]$TestFilter = '',

    [Parameter()]
    [AllowEmptyString()]
    [string]$ResultPath = ''
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'playwright-tests.ps1')

$result = Invoke-AlmPlaywrightTestRun `
    -BaseDirectory $BaseDirectory `
    -Stage $Stage `
    -EnvironmentName $EnvironmentName `
    -BaseUrl $BaseUrl `
    -TestFilter $TestFilter

if (-not [string]::IsNullOrWhiteSpace($ResultPath)) {
    $result | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ResultPath -Encoding utf8
}

if ($result.Ran -and -not $result.Succeeded) {
    exit 1
}
