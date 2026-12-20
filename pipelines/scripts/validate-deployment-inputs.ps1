<#
.SYNOPSIS
    Validates authentication and deployment inputs before connection or mutation.
.DESCRIPTION
    Provides the Azure DevOps pre-mutation check equivalent to the GitHub
    validate-auth.ps1 step. Requires AZURE_CLIENT_ID and a GUID or DNS-shaped
    AZURE_TENANT_ID in the process environment, and always validates the
    connection-reference and environment-variable runtime maps. When the merged
    configuration requires Dataverse, also requires a target environment URL (the
    parameter or DATAVERSE_URL). With -RequireServiceAccount, requires every
    selected solution's configured service-account UPN environment variable and
    basic UPN syntax without surrounding whitespace. Values loaded from environment
    value sources must already be present in process environment. Throws on
    failure; performs no network request or target mutation.
.PARAMETER ConfigRoot
    Artifact or repository directory containing alm-config.psd1 and its shared
    configuration defaults.
.PARAMETER EnvironmentUrl
    Resolved target Dataverse environment URL. Falls back to DATAVERSE_URL when
    empty or omitted.
.PARAMETER RequireServiceAccount
    Requires the configured service-account UPN environment variables before a
    deployment, import or build validation that activates processes.
.EXAMPLE
    .\validate-deployment-inputs.ps1 -ConfigRoot .\artifacts -EnvironmentUrl $env:DATAVERSE_URL -RequireServiceAccount
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ConfigRoot,
    [Parameter()][AllowEmptyString()][string]$EnvironmentUrl = '',
    [switch]$RequireServiceAccount
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'deployment-preflight.ps1')

$config = Get-AlmConfig -BaseDirectory $ConfigRoot -LogConfig:$false
$requiresDataverse = Test-AlmRequiresDataverse -Config $config

if ([string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_ID)) {
    throw 'AZURE_CLIENT_ID is required. Set it in the target Environment-<name> variable group or pipeline variables.'
}
if ([string]::IsNullOrWhiteSpace($env:AZURE_TENANT_ID)) {
    throw 'AZURE_TENANT_ID is required. Set it in the target Environment-<name> variable group or pipeline variables.'
}

$tenant = $env:AZURE_TENANT_ID.Trim()
$isGuid = $tenant -match '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$'
$isDns = $tenant -match '^[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,}$'
if (-not ($isGuid -or $isDns)) {
    throw "AZURE_TENANT_ID value '$tenant' is invalid. Use a tenant GUID or tenant domain."
}

$connectionReferences = Get-AlmDeploymentPreflightConnectionReference
$environmentVariables = Get-AlmDeploymentPreflightEnvironmentVariable
$null = @($connectionReferences, $environmentVariables)

if ($requiresDataverse) {
    $targetUrl = if (-not [string]::IsNullOrWhiteSpace($EnvironmentUrl)) { $EnvironmentUrl.Trim() } elseif (-not [string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) { ([string]$env:DATAVERSE_URL).Trim() } else { '' }
    if ([string]::IsNullOrWhiteSpace($targetUrl)) {
        throw 'DATAVERSE_URL is required. Set the target environment URL for the deployment.'
    }
    if ($targetUrl -match '^\$\(.+\)$') {
        throw "DATAVERSE_URL value '$targetUrl' is unresolved. Check the target environment URL configuration."
    }
    if ($RequireServiceAccount) {
        Assert-AlmDeploymentServiceAccountConfigured -Config $config -RequireDefaultWhenUnconfigured
    }
}
