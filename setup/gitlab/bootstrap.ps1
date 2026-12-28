function Install-PortableGit {
    <#
    .SYNOPSIS
    Returns the Git bin directory, using system Git off Windows or installing portable Git on Windows.
    .NOTES
    Non-Windows systems require Git on PATH. On Windows, a cached installation is
    reused only when its version marker matches the pinned version; download,
    SHA-256 verification, extraction and missing-executable failures terminate
    setup and remove the downloaded installer. PATH is updated by the caller.
    .PARAMETER Platform
    Defaults to the current platform; overridable for testing the Windows installer path.
    #>
    param(
        [Parameter(Mandatory)][string]$Destination,
        [System.PlatformID]$Platform = [System.Environment]::OSVersion.Platform
    )

    if ($Platform -ne [System.PlatformID]::Win32NT) {
        $gitCommand = Get-Command git -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if (-not $gitCommand) {
            throw 'Git must be installed and available on PATH on non-Windows systems.'
        }

        $gitBinDir = Split-Path -Parent $gitCommand.Source
        Write-Host "Using system Git at: $($gitCommand.Source)"
        return $gitBinDir
    }

    $gitInfo = Get-PortableGitBootstrapInfo
    $gitDir = Join-Path $Destination "Git"
    $gitBinDir = Join-Path $gitDir 'bin'
    $gitExe = Join-Path $gitBinDir 'git.exe'
    $versionMarker = Join-Path $gitDir '.alm4dataverse-version'

    if ((Test-Path -LiteralPath $gitExe -PathType Leaf) -and
        (Test-BootstrapCacheVersion -MarkerPath $versionMarker -ExpectedVersion $gitInfo.Version)) {
        Write-Host "Git already available at: $gitExe"
        return $gitBinDir
    }

    Write-Host "Downloading portable Git $($gitInfo.Version)..." -ForegroundColor Yellow
    $gitInstaller = Join-Path $Destination "PortableGit.exe"

    try {
        # PowerShell 5.1 sometimes needs TLS 1.2 explicitly.
        try {
            if ($PSVersionTable.PSVersion.Major -lt 6) {
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            }
        }
        catch {
            Write-Verbose 'Could not set the legacy TLS preference; continuing with the current protocol settings.'
        }

        Invoke-WebRequest -Uri $gitInfo.Url -OutFile $gitInstaller -UseBasicParsing

        if (-not (Test-Path -LiteralPath $gitInstaller -PathType Leaf)) {
            throw "Failed to download Git installer"
        }

        Assert-BootstrapDownloadHash -Path $gitInstaller -ExpectedSha256 $gitInfo.Sha256 -Label "Portable Git $($gitInfo.Version)"

        # Replace a stale cache only after the replacement download is verified, so
        # a transient download or checksum failure leaves any existing installation.
        if (Test-Path -LiteralPath $gitDir) {
            Remove-Item -LiteralPath $gitDir -Recurse -Force
        }
        Write-Host "Extracting portable Git to $gitDir..." -ForegroundColor Yellow
        New-DirectoryIfMissing -Path $gitDir

        # The .7z.exe is a self-extracting archive
        $extractArgs = @('-o"' + $gitDir + '"', '-y')
        $process = Start-Process -FilePath $gitInstaller -ArgumentList $extractArgs -Wait -NoNewWindow -PassThru

        if ($process.ExitCode -ne 0) {
            throw "Git extraction failed with exit code $($process.ExitCode)"
        }

        if (-not (Test-Path -LiteralPath $gitExe -PathType Leaf)) {
            throw "Git extraction completed but git.exe not found at expected location"
        }

        Write-BootstrapCacheVersion -MarkerPath $versionMarker -Version $gitInfo.Version

        Write-Host "Git extracted successfully to: $gitDir"
        return $gitBinDir
    }
    catch {
        Write-Host "Failed to install portable Git: $($_.Exception.Message)" -ForegroundColor Red
        throw
    }
    finally {
        if (Test-Path -LiteralPath $gitInstaller) {
            Remove-Item -LiteralPath $gitInstaller -Force -ErrorAction SilentlyContinue
        }
    }
}
