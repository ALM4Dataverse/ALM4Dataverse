<#
.SYNOPSIS
    Resolves GitHub Actions dependency cache keys from ALM configuration.
.DESCRIPTION
    Reads alm-config.psd1 (merged with defaults) and optional scriptDependencies.lock.json
    and produces deterministic cache keys from requested dependency version
    specifiers.

    Caching is based on the requested specifiers (including floating values like
    '' / latest and 'prerelease'), infrastructure CLI versions, and configured
    NuGet library versions. The PAC
    cache path holds PAC and downloaded NuGet libraries.

    Output variables are written to GITHUB_OUTPUT:
    - module_cache_enabled (true/false)
    - module_cache_key
    - module_cache_path (current-user module directory for this runner OS)
    - pac_cache_enabled (true/false)
    - pac_cache_key
.PARAMETER BaseDirectory
    Configuration/lock-file directory; must exist and contain alm-config.psd1.
.PARAMETER AlmScriptsRoot
    Directory containing common.ps1, allowing artifact-bundled defaults to be used.
.NOTES
    Keys are partitioned by RUNNER_OS (or 'unknown'). Missing GITHUB_OUTPUT prints
    name=value pairs to the host instead. Cache hits do not replace dependency
    installation: floating selectors are requested versions, not resolved versions.
.EXAMPLE
    .\pipelines\scripts\resolvedependencycache.ps1 -BaseDirectory .
#>

param(
    [Parameter(Mandatory = $false)]
    [string]$BaseDirectory = '.',

    [Parameter(Mandatory = $false)]
    [string]$AlmScriptsRoot = $PSScriptRoot
)

$ErrorActionPreference = 'Stop'

function ConvertTo-VersionSpecifier {
    # Cache identity treats blank as latest and ignores selector casing/outer spaces.
    param(
        [Parameter(Mandatory = $false)]
        [string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return 'latest'
    }

    return $Value.Trim().ToLowerInvariant()
}

function Get-HashHex {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Value)
    $hashBytes = [System.Security.Cryptography.SHA256]::HashData($bytes)
    return [System.Convert]::ToHexString($hashBytes).ToLowerInvariant()
}

function Write-StepOutput {
    # This helper only emits single-line values; cache hashes/flags need no heredoc.
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($env:GITHUB_OUTPUT)) {
        Write-Host "$Name=$Value"
        return
    }

    "$Name=$Value" | Out-File -FilePath $env:GITHUB_OUTPUT -Append -Encoding utf8
}

$commonScriptPath = Join-Path $AlmScriptsRoot 'common.ps1'
if (-not (Test-Path $commonScriptPath)) {
    throw "common.ps1 not found at '$commonScriptPath'."
}

$resolvedBaseDirectory = $BaseDirectory
if (-not (Test-Path $resolvedBaseDirectory)) {
    throw "Base directory '$BaseDirectory' does not exist."
}

$resolvedBaseDirectory = (Resolve-Path $resolvedBaseDirectory | Select-Object -ExpandProperty Path)

. $commonScriptPath

$config = Get-AlmConfig -BaseDirectory $resolvedBaseDirectory

$lockPath = Join-Path $resolvedBaseDirectory 'scriptDependencies.lock.json'
if (Test-Path $lockPath) {
    $lockData = Get-Content $lockPath -Raw | ConvertFrom-Json -AsHashtable
    if ($lockData.ContainsKey('scriptDependencies')) {
        $config.scriptDependencies = $lockData.scriptDependencies
    }
    if ($lockData.ContainsKey('pacCliVersion')) {
        $config.pacCliVersion = $lockData.pacCliVersion
    }
    if ($lockData.ContainsKey('nugetDependencies')) {
        $config.nugetDependencies = $lockData.nugetDependencies
    }
    foreach ($toolKey in @('azureCliVersion', 'bicepCliVersion', 'terraformCliVersion', 'fabricCliVersion')) {
        if ($lockData.ContainsKey($toolKey)) { $config[$toolKey] = $lockData[$toolKey] }
    }

    Write-Host "Resolved cache versions from lock file '$lockPath'."
}
else {
    Write-Host "Resolved cache versions from alm-config.psd1/defaults (no lock file found)."
}

# Sort both collection and serialization so hashtable iteration order cannot
# invalidate an otherwise identical dependency cache key.
$moduleSpecs = @{}
if ($config.scriptDependencies -is [hashtable]) {
    foreach ($name in ($config.scriptDependencies.Keys | Sort-Object)) {
        $moduleSpecs[$name] = ConvertTo-VersionSpecifier -Value ([string]$config.scriptDependencies[$name])
    }
}

$moduleCacheEnabled = $moduleSpecs.Count -gt 0

$moduleCacheKey = ''
$runnerOs = if ([string]::IsNullOrWhiteSpace($env:RUNNER_OS)) { 'unknown' } else { $env:RUNNER_OS }
if ($moduleCacheEnabled) {
    $moduleStamp = ($moduleSpecs.GetEnumerator() |
        Sort-Object -Property Key |
        ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ';'

    $moduleCacheKey = "alm4dataverse-$runnerOs-psmodules-$(Get-HashHex -Value $moduleStamp)"
    Write-Host "Module cache enabled with key: $moduleCacheKey"
}
else {
    Write-Host "Module cache disabled (no modules configured)."
}

$pacVersion = ''
if ($config.ContainsKey('pacCliVersion') -and $null -ne $config.pacCliVersion) {
    $pacVersion = [string]$config.pacCliVersion
}

$pacSpec = ConvertTo-VersionSpecifier -Value $pacVersion
$pacCacheEnabled = $true
$pacCacheKey = ''
if ($pacCacheEnabled) {
    $toolStampParts = [System.Collections.Generic.List[string]]::new()
    $toolStampParts.Add("Microsoft.PowerApps.CLI.Tool=$pacSpec")

    if ($config.ContainsKey('nugetDependencies') -and $null -ne $config.nugetDependencies) {
        if ($config.nugetDependencies -isnot [hashtable]) {
            throw "nugetDependencies must be a hashtable of package identifiers and exact versions."
        }
        foreach ($toolKey in @('azureCliVersion', 'bicepCliVersion', 'terraformCliVersion', 'fabricCliVersion')) {
            if ($config.ContainsKey($toolKey)) {
                $toolStampParts.Add("$toolKey=$(ConvertTo-VersionSpecifier -Value ([string]$config[$toolKey]))")
            }
        }
        foreach ($packageId in ($config.nugetDependencies.Keys | Sort-Object)) {
            $packageVersion = ConvertTo-VersionSpecifier -Value ([string]$config.nugetDependencies[$packageId])
            $toolStampParts.Add("NuGet:$($packageId.ToLowerInvariant())=$packageVersion")
        }
    }

    $pacStamp = $toolStampParts -join ';'
    $pacCacheKey = "alm4dataverse-$runnerOs-paccli-$(Get-HashHex -Value $pacStamp)"
    Write-Host "PAC CLI and NuGet cache enabled with key: $pacCacheKey"
}
else {
    Write-Host "PAC CLI cache disabled."
}

$moduleCachePath = if ($IsWindows) {
    Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell/Modules'
}
else {
    Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'powershell/Modules'
}
Write-StepOutput -Name 'module_cache_enabled' -Value ($moduleCacheEnabled.ToString().ToLowerInvariant())
Write-StepOutput -Name 'module_cache_key' -Value $moduleCacheKey
Write-StepOutput -Name 'module_cache_path' -Value $moduleCachePath
Write-StepOutput -Name 'pac_cache_enabled' -Value ($pacCacheEnabled.ToString().ToLowerInvariant())
Write-StepOutput -Name 'pac_cache_key' -Value $pacCacheKey
