<#
.SYNOPSIS
    Rejects missing mapped authentication inputs before azure/login runs.
.DESCRIPTION
    Reads AZURE_CLIENT_ID, AZURE_TENANT_ID and DATAVERSE_URL from this process.
    Tenant must resemble a GUID or DNS name; this is local presence/shape validation,
    not credential, URL or Dataverse authorization verification. Throws on failure.
    When ConfigPath points to an alm-config.psd1 with requiresDataverse = $false,
    Dataverse-dependent values are optional because CMR-only operations use the
    Power Platform API with the same Azure identity.
.PARAMETER RequireServiceAccount
    Also requires DATAVERSESERVICEACCOUNTUPN for deployment/process activation;
    export does not require that value.
.PARAMETER ConfigPath
    Optional alm-config.psd1 path used to read requiresDataverse before validation.
#>
param(
    [switch]$RequireServiceAccount,
    [Parameter()][AllowEmptyString()][string]$ConfigPath = ''
)

$ErrorActionPreference = 'Stop'

$requiresDataverse = $true
if (-not [string]::IsNullOrWhiteSpace($ConfigPath) -and (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
    $config = Import-PowerShellDataFile -LiteralPath $ConfigPath -ErrorAction Stop
    if ($config.ContainsKey('requiresDataverse') -and $null -ne $config['requiresDataverse']) {
        if ($config['requiresDataverse'] -isnot [bool]) {
            throw 'requiresDataverse must be $true or $false.'
        }
        $requiresDataverse = [bool]$config['requiresDataverse']
    }
}

if ([string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_ID)) {
    throw 'AZURE_CLIENT_ID is required. Set a GitHub environment variable or provide a prefixed repository variable.'
}

if ([string]::IsNullOrWhiteSpace($env:AZURE_TENANT_ID)) {
    throw 'AZURE_TENANT_ID is required. Set a GitHub environment variable or provide a prefixed repository variable.'
}

$tenant = $env:AZURE_TENANT_ID.Trim()
$isGuid = $tenant -match '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$'
$isDns = $tenant -match '^[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,}$'
if (-not ($isGuid -or $isDns)) {
    throw "AZURE_TENANT_ID value '$tenant' is invalid. Use a tenant GUID or tenant domain."
}

if (-not $requiresDataverse) {
    return
}

if ([string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
    throw 'DATAVERSE_URL is required. Set a GitHub environment variable or provide a prefixed repository variable.'
}

if ($RequireServiceAccount -and [string]::IsNullOrWhiteSpace($env:DATAVERSESERVICEACCOUNTUPN)) {
    throw 'DATAVERSESERVICEACCOUNTUPN is required. Set a GitHub environment variable or provide a prefixed repository variable.'
}