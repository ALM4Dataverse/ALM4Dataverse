function Install-PortableGitHubCli {
    <#
    .SYNOPSIS
        Returns the bin directory of the GitHub CLI used by setup.
    .DESCRIPTION
        Uses gh from PATH on non-Windows systems, where setup cannot install system
        packages. On Windows, reuses a cached gh.exe only when its version and
        architecture marker matches the pinned release, otherwise downloads the
        architecture-specific pinned release, verifies its SHA-256 digest before
        extraction and replaces
        the installation directory. Throws for a missing non-Windows gh, unsupported
        Windows architectures, checksum mismatches or download/extraction failures.
        The Windows archive and any rejected download are removed in finally; the
        verified installation is retained for reuse.
    .PARAMETER Destination
        Windows installation directory for the downloaded GitHub CLI.
    .PARAMETER Platform
        Defaults to the current platform; overridable for testing the Windows installer path.
    #>
    param(
        [Parameter(Mandatory)][string]$Destination,
        [System.PlatformID]$Platform = [System.Environment]::OSVersion.Platform
    )

    if ($Platform -ne [System.PlatformID]::Win32NT) {
        $ghCommand = Get-Command gh -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if (-not $ghCommand) {
            throw 'GitHub CLI (gh) must be installed and available on PATH on non-Windows systems. Azure Cloud Shell includes it.'
        }

        Write-Host "Using system GitHub CLI at: $($ghCommand.Source)"
        return (Split-Path -Parent $ghCommand.Source)
    }

    $architecture = switch ($env:PROCESSOR_ARCHITECTURE) {
        'AMD64' { 'amd64' }
        'ARM64' { 'arm64' }
        'x86' { '386' }
        default { throw "Unsupported processor architecture '$env:PROCESSOR_ARCHITECTURE' for GitHub CLI." }
    }

    $ghInfo = Get-GitHubCliBootstrapInfo -Architecture $architecture
    $installDir = Join-Path $Destination 'GitHubCLI'
    $ghBinDir = Join-Path $installDir 'bin'
    $ghExe = Join-Path $ghBinDir 'gh.exe'
    $versionMarker = Join-Path $installDir '.alm4dataverse-version'
    # Architecture belongs in the marker because each Windows architecture has its
    # own pinned archive and digest, even when the release version is the same.
    $cacheMarkerVersion = "$($ghInfo.Version)-$architecture"
    if ((Test-Path -LiteralPath $ghExe -PathType Leaf) -and
        (Test-BootstrapCacheVersion -MarkerPath $versionMarker -ExpectedVersion $cacheMarkerVersion)) {
        Write-Host "GitHub CLI already available at: $ghExe"
        return $ghBinDir
    }

    $archivePath = Join-Path $Destination 'GitHubCLI.zip'
    try {
        if ($PSVersionTable.PSVersion.Major -lt 6) {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        }

        Write-Host "Downloading GitHub CLI $($ghInfo.Version)..." -ForegroundColor Yellow
        Invoke-WebRequest -Uri $ghInfo.Url -OutFile $archivePath -UseBasicParsing
        if (-not (Test-Path -LiteralPath $archivePath -PathType Leaf)) {
            throw "Failed to download GitHub CLI archive $($ghInfo.FileName)."
        }

        Assert-BootstrapDownloadHash -Path $archivePath -ExpectedSha256 $ghInfo.Sha256 -Label "GitHub CLI $($ghInfo.Version)"

        if (Test-Path -LiteralPath $installDir) {
            Remove-Item -LiteralPath $installDir -Recurse -Force
        }
        Expand-SetupConsoleArchive -ArchivePath $archivePath -DestinationPath $installDir

        $ghBinDir = Join-Path $installDir 'bin'
        $ghExe = Join-Path $ghBinDir 'gh.exe'
        if (-not (Test-Path -LiteralPath $ghExe)) {
            throw "GitHub CLI was extracted but gh.exe was not found at the expected location: $ghExe"
        }

        Write-BootstrapCacheVersion -MarkerPath $versionMarker -Version $cacheMarkerVersion

        Write-Host "GitHub CLI downloaded to: $ghExe"
        return $ghBinDir
    }
    catch {
        Write-Host "Failed to download GitHub CLI: $($_.Exception.Message)" -ForegroundColor Red
        throw
    }
    finally {
        if (Test-Path -LiteralPath $archivePath) {
            Remove-Item -LiteralPath $archivePath -Force -ErrorAction SilentlyContinue
        }
    }
}
