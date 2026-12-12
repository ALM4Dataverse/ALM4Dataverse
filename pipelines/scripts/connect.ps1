<#
.SYNOPSIS
    Connects PAC and the default Dataverse client using an existing Azure identity.
.DESCRIPTION

    This script establishes a connection to the Dataverse environment specified
    by the URL. After connecting, it validates the connection by
    calling WhoAmI to ensure the identity has access to the target environment.

.PARAMETER Url
    The URL of the Dataverse environment to connect to.
.NOTES
    Requires installed PAC and Dataverse cmdlets plus a non-interactive Azure
    sign-in context. Creates/selects the PAC profile before setting the default
    Dataverse connection; WhoAmI failures propagate rather than reporting success.
.EXAMPLE
    .\pipelines\scripts\connect.ps1 -Url https://example.crm.dynamics.com
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$url
)

. (Join-Path $PSScriptRoot 'common.ps1')

$configPath = Join-Path (Get-Location).Path 'alm-config.psd1'
$cloud = if (Test-Path -LiteralPath $configPath -PathType Leaf) {
    Get-AlmConfiguredCloud -Config (Get-AlmConfig -BaseDirectory (Split-Path -Parent $configPath) -LogConfig:$false)
}
else {
    Get-AlmCloudConfiguration
}
$script:AlmCloudConfiguration = $cloud
# DefaultAzureCredential and the Dataverse module read this before acquiring the
# organization-scoped token. The organization URL still selects the Dataverse API.
$env:AZURE_AUTHORITY_HOST = $cloud.AuthorityHostWithSlash

Initialize-PacAuthentication -Url $url

$env:DATAVERSE_URL = $url

Write-Host "##[group] Connecting to Dataverse environment with URL: $url"
Get-DataverseConnection -setasdefault -DefaultAzureCredential -Url $url | out-null
Write-Host "Validating connection using WhoAmI..."
$whoAmI = Get-DataverseWhoAmI
Write-Host "Connected to Dataverse environment. UserId: $($whoAmI.UserId), BusinessUnitId: $($whoAmI.BusinessUnitId), OrganizationId: $($whoAmI.OrganizationId)"
Write-Host "##[endgroup]"