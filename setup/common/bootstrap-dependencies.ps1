function Get-PortableGitBootstrapInfo {
    <#
    .SYNOPSIS
        Returns the pinned portable Git download used by Windows setup.
    .DESCRIPTION
        The version, direct release URL and SHA-256 digest are fixed together so the
        installer never resolves a floating latest release. Update all three from the
        reviewed upstream release when changing the pin.
    .OUTPUTS
        PSCustomObject with Version, FileName, Url and Sha256 properties.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    return [pscustomobject]@{
        Version  = '2.56.1.windows.2'
        FileName = 'PortableGit-2.56.1.2-64-bit.7z.exe'
        Url      = 'https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.2/PortableGit-2.56.1.2-64-bit.7z.exe'
        Sha256   = '61C3B2828A05E801C8B0F70ABFD6DF3D8AF8C25DFD117D96AADB28F6F326F391'
    }
}

function Get-GitHubCliBootstrapInfo {
    <#
    .SYNOPSIS
        Returns the pinned portable GitHub CLI download for a Windows architecture.
    .PARAMETER Architecture
        Windows release architecture: amd64, arm64 or 386.
    .DESCRIPTION
        Each architecture has its own GitHub-published archive digest. The version,
        direct release URL and digest are fixed together instead of querying the
        floating latest release API at install time.
    .OUTPUTS
        PSCustomObject with Version, FileName, Url and Sha256 properties.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('amd64', 'arm64', '386')]
        [string]$Architecture
    )

    $version = '2.108.0'
    $sha256ByArchitecture = @{
        amd64 = 'FBF16C540C4C167FD0B55DA15E52CD62EE47A36BDB54E3092583699EFF301EF7'
        arm64 = 'B5C83AB9C836E89EBBE779902495565903B9EDDF98688C7BF4AF8898693C087E'
        '386' = '98B271472AAD678952B86DAE3DC9A564B0F9699E1D9D43F48977E35C8407F47D'
    }
    $fileName = "gh_${version}_windows_${Architecture}.zip"

    return [pscustomobject]@{
        Version  = $version
        FileName = $fileName
        Url      = "https://github.com/cli/cli/releases/download/v$version/$fileName"
        Sha256   = $sha256ByArchitecture[$Architecture]
    }
}

function Assert-BootstrapDownloadHash {
    <#
    .SYNOPSIS
        Verifies a downloaded bootstrap archive against its pinned SHA-256 digest.
    .PARAMETER Path
        Downloaded file to hash.
    .PARAMETER ExpectedSha256
        Expected SHA-256 digest from the bootstrap pin.
    .PARAMETER Label
        Product name used in the failure message.
    .DESCRIPTION
        Computes SHA-256 over the downloaded file before extraction or execution.
        Throws when the digest differs so callers never execute an unverified file.
        The caller is responsible for removing the downloaded file, including after
        a verification failure.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$ExpectedSha256,
        [Parameter(Mandatory)][string]$Label
    )

    $actualHash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    if ($actualHash -ne $ExpectedSha256) {
        throw "$Label download failed SHA-256 checksum verification. Expected $ExpectedSha256 but found $actualHash."
    }
}

function Test-BootstrapCacheVersion {
    <#
    .SYNOPSIS
        Reports whether a cached bootstrap installation matches the pinned version.
    .PARAMETER MarkerPath
        File that records the version extracted into the cache directory.
    .PARAMETER ExpectedVersion
        Version required by the current bootstrap pin.
    .DESCRIPTION
        Missing, unreadable or different markers return false so stale caches from an
        older release are replaced rather than silently reused.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$MarkerPath,
        [Parameter(Mandatory)][string]$ExpectedVersion
    )

    if (-not (Test-Path -LiteralPath $MarkerPath -PathType Leaf)) {
        return $false
    }

    try {
        $installedVersion = (Get-Content -LiteralPath $MarkerPath -Raw).Trim()
    }
    catch {
        return $false
    }
    return $installedVersion -eq $ExpectedVersion
}

function Write-BootstrapCacheVersion {
    <#
    .SYNOPSIS
        Records the pinned version extracted into a bootstrap cache directory.
    .PARAMETER MarkerPath
        File that records the version extracted into the cache directory.
    .PARAMETER Version
        Version that was just verified and extracted.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$MarkerPath,
        [Parameter(Mandatory)][string]$Version
    )

    $parentDirectory = Split-Path -Parent $MarkerPath
    if (-not [string]::IsNullOrWhiteSpace($parentDirectory)) {
        New-Item -ItemType Directory -Path $parentDirectory -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($MarkerPath, $Version, [System.Text.UTF8Encoding]::new($false))
}
