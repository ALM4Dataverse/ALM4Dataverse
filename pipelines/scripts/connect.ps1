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
    [Parameter(Mandatory=$false)]
    [AllowNull()]
    [AllowEmptyString()]
    [string]$url = ''
)

. (Join-Path $PSScriptRoot 'common.ps1')

$configPath = Join-Path (Get-Location).Path 'alm-config.psd1'
$configuration = if (Test-Path -LiteralPath $configPath -PathType Leaf) {
    Get-AlmConfig -BaseDirectory (Split-Path -Parent $configPath) -LogConfig:$false
}
else {
    $null
}
if ($null -ne $configuration -and -not (Test-AlmRequiresDataverse -Config $configuration)) {
    Write-Host 'requiresDataverse is $false; skipping the default Dataverse connection for this Dataverse-independent run.'
    return
}
if ([string]::IsNullOrWhiteSpace($url)) {
    throw 'DATAVERSE_URL is required to connect to Dataverse. Set DATAVERSE_URL, or set requiresDataverse to $false for CMR app operations.'
}
$cloud = if ($null -ne $configuration) {
    Get-AlmConfiguredCloud -Config $configuration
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

Start-AlmCiGroup "Connecting to Dataverse environment $url"
try {
    Get-DataverseConnection -setasdefault -DefaultAzureCredential -Url $url | out-null
    Write-AlmCiInfo "Validating connection using WhoAmI..."
    $whoAmI = Get-DataverseWhoAmI
    Write-AlmCiInfo "Connected to Dataverse environment. UserId: $($whoAmI.UserId), BusinessUnitId: $($whoAmI.BusinessUnitId), OrganizationId: $($whoAmI.OrganizationId)"
}
finally {
    Stop-AlmCiGroup
}