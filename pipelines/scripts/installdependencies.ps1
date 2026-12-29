<#
.SYNOPSIS
    Installs required dependencies as defined in alm-config.psd1 with optional lock file.
.DESCRIPTION
    This script reads the alm-config.psd1 file to determine which PowerShell modules,
    NuGet libraries and PAC CLI version are needed for the scripts to run. Use -ForBuild
    when the operation may build configured Power Apps code apps or Power Pages code
    sites; Node.js is installed only when that operation has at least one configured
    code app or code site. Use -ForPlaywrightTests to install the configured nodeVersion
    before a UI test stage. Configured CMR apps install their pinned cmrNodeVersion for
    every pipeline phase.
    Use -InfrastructureOnly to install only the configured infrastructure CLIs and
    the Fabric CLI when workspaces are configured, including when no infrastructure
    modules are configured in the current directory.
    Configured Power BI and Fabric workspaces install the pinned ms-fabric-cli package
    in an isolated Python virtual environment under HOME/.alm4dataverse/tools.

    It supports version pinning via a scriptDependencies.lock.json file which is used
    for consistent dependency versions in the version that goes into artifacts.

    Module versions can be specified as:
    - '' (empty string): installs the latest version
    - 'prerelease': installs the latest prerelease version
    - specific version number (e.g. '1.2.3' or '1.2.3-beta.1'): installs that specific version

    NuGet libraries in nugetDependencies must use exact versions. They are downloaded
    from nuget.org and cached under HOME/.alm4dataverse/tools/nuget.

    The PAC CLI and infrastructure CLI selectors are read from the merged
    alm-config.psd1 configuration.
    When scriptDependencies.lock.json is present, its pacCliVersion and fabricCliVersion
    values take precedence and pin the exact versions recorded by BUILD.
    On Windows, usePackageDeployer = $true installs PAC CLI with the Power Platform CLI
    MSI launcher so pac package deploy is available. Other repositories keep the .NET
    tool installation, including prerelease selectors. Before the .NET tool install,
    the script reuses an installed .NET 10 SDK or installs one under
    HOME/.alm4dataverse/tools/dotnet-10; pinned PAC CLI packages target .NET 10, and
    older SDKs fail the tool install with a misleading package error.
.PARAMETER SkipPacInstall
    Skips PAC CLI installation because the caller already provides PAC, such as the
    Package Deployer host running inside pac package deploy. Other dependencies still
    install.
.NOTES
    Run from the directory containing alm-config.psd1 and any lock file. Installs
    modules for CurrentUser, imports their exact installed manifests in this process,
    downloads configured NuGet libraries and installs/updates PAC under
    HOME/.alm4dataverse/tools using dotnet, except on Windows with Package Deployer
    enabled where the MSI launcher is used. Azure CLI uses a versioned Python
    virtual environment with an isolated launcher; Python and pip are required.
    A lock replaces module selectors and, when present, the CLI and NuGet selectors.
    Resolved module versions must meet the bundled numeric minimums.
    PATH is updated for this process and exported through available CI path channels.
.EXAMPLE
    .\alm\pipelines\scripts\installdependencies.ps1
    .\alm\pipelines\scripts\installdependencies.ps1 -ForBuild
#>

param(
    [Parameter()]
    [switch]$ForBuild,

    [Parameter()]
    [switch]$ForPlaywrightTests,

    [Parameter()]
    [switch]$InfrastructureOnly,

    [Parameter()]
    [switch]$SkipPacInstall
)

$ErrorActionPreference = 'Stop'

. $PSScriptRoot/common.ps1
. (Join-Path $PSScriptRoot 'cmr-apps.ps1')
. (Join-Path $PSScriptRoot 'fabric.ps1')

function Get-NodePlatform {
    $architecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture
    $architectureName = switch ($architecture) {
        'X64' { 'x64' }
        'Arm64' { 'arm64' }
        'Arm' { 'armv7l' }
        default { throw "Node.js installation does not support architecture '$architecture'." }
    }

    if ($IsWindows) {
        if ($architectureName -eq 'armv7l') {
            throw "Node.js installation does not support Windows architecture '$architecture'."
        }
        return "win-$architectureName"
    }
    if ($IsLinux) {
        return "linux-$architectureName"
    }
    if ($IsMacOS -and $architectureName -in @('x64', 'arm64')) {
        return "darwin-$architectureName"
    }

    throw 'Node.js installation is supported only on Windows, Linux, and macOS.'
}

function Get-NodeVersionFromCommand {
    param(
        [Parameter(Mandatory = $true)]
        [string]$CommandPath
    )

    $versionOutput = @(& $CommandPath --version 2>&1)
    if ($LASTEXITCODE -ne 0 -or $versionOutput.Count -ne 1 -or $versionOutput[0] -notmatch '^v(\d+\.\d+\.\d+)$') {
        return $null
    }

    return [version]$Matches[1]
}

function Test-NodeVersionMatch {
    param(
        [Parameter(Mandatory = $true)]
        [version]$InstalledVersion,

        [Parameter(Mandatory = $true)]
        [string]$VersionSpecifier
    )

    if ($VersionSpecifier -match '^\d+$') {
        return $InstalledVersion.Major -eq [int]$VersionSpecifier
    }

    return $InstalledVersion -eq [version]$VersionSpecifier
}

function Add-ToolDirectoryToPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory
    )

    $pathSeparator = [System.IO.Path]::PathSeparator
    $remainingPaths = @($env:PATH -split [regex]::Escape([string]$pathSeparator) | Where-Object { $_ -ne $Directory })
    $env:PATH = (@($Directory) + $remainingPaths) -join $pathSeparator

    Add-AlmCiPath -Directory $Directory
}

function Get-DotNetCommandPath {
    <#
    .SYNOPSIS
        Returns the dotnet command in a private tools directory, or an empty string.
    .DESCRIPTION
        The dependency installer places its own .NET SDK under HOME/.alm4dataverse/tools.
        Windows accepts executable or command-wrapper names so a restored cache or
        wrapper can be validated the same way as a native dotnet.exe.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory
    )

    $candidateNames = if ($IsWindows) { @('dotnet.exe', 'dotnet.cmd', 'dotnet.bat') } else { @('dotnet') }
    foreach ($candidateName in $candidateNames) {
        $candidatePath = Join-Path $Directory $candidateName
        if (Test-Path -LiteralPath $candidatePath -PathType Leaf) {
            return $candidatePath
        }
    }
    return ''
}

function Get-DotNetSdkMajorVersion {
    <#
    .SYNOPSIS
        Returns the installed .NET SDK major versions reported by a dotnet command.
    .DESCRIPTION
        A missing, failing or unreadable command returns an empty collection. Callers
        use the collection to decide whether the host supports the .NET target of the
        pinned PAC CLI tool package instead of relying on a version error message.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all installed .NET SDK major versions as one collection.')]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DotNetPath
    )

    try {
        $listOutput = @(& $DotNetPath --list-sdks 2>&1)
        if ($LASTEXITCODE -ne 0) {
            return @()
        }
    }
    catch {
        return @()
    }

    $majorVersions = @()
    foreach ($line in $listOutput) {
        if ([string]$line -match '^(?<major>\d+)\.') {
            $majorVersions += [int]$Matches['major']
        }
    }
    return @($majorVersions)
}

function Install-RequiredDotNetSdk {
    <#
    .SYNOPSIS
        Ensures a .NET SDK major version is available to dotnet tool commands.
    .DESCRIPTION
        Uses an existing dotnet command when it reports the required major version (or
        newer). Otherwise reuses or downloads the official dotnet-install script into
        HOME/.alm4dataverse/tools/dotnet-<major> and adds that directory to PATH and
        DOTNET_ROOT for the current process and later CI steps. PAC CLI packages
        target a .NET major version; without its runtime dotnet tool install reports
        a misleading missing DotnetToolSettings.xml error.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [int]$RequiredMajorVersion
    )

    $existingDotNet = Get-Command dotnet -ErrorAction SilentlyContinue
    if ($existingDotNet) {
        $existingDotNetPath = if ($existingDotNet.Source) { $existingDotNet.Source } else { $existingDotNet.Path }
        if (-not [string]::IsNullOrWhiteSpace($existingDotNetPath) -and
            @(Get-DotNetSdkMajorVersion -DotNetPath $existingDotNetPath | Where-Object { $_ -ge $RequiredMajorVersion }).Count -gt 0) {
            Write-Host "Using existing .NET SDK (major $RequiredMajorVersion or newer) at $existingDotNetPath"
            return
        }
    }

    $toolsRoot = Join-Path $HOME '.alm4dataverse/tools'
    $dotNetDirectory = Join-Path $toolsRoot "dotnet-$RequiredMajorVersion"
    $cachedDotNetPath = Get-DotNetCommandPath -Directory $dotNetDirectory
    $hasUsableCache = -not [string]::IsNullOrWhiteSpace($cachedDotNetPath) -and
        @(Get-DotNetSdkMajorVersion -DotNetPath $cachedDotNetPath | Where-Object { $_ -ge $RequiredMajorVersion }).Count -gt 0
    if (-not $hasUsableCache) {
        if (Test-Path -LiteralPath $dotNetDirectory) {
            Remove-Item -LiteralPath $dotNetDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
        New-Item -ItemType Directory -Path $toolsRoot -Force | Out-Null
        $temporaryDirectory = Join-Path $toolsRoot "dotnet-$RequiredMajorVersion-$([guid]::NewGuid().ToString('N'))"
        $installerRoot = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-dotnet-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory -Path $installerRoot -Force | Out-Null
        try {
            try {
                # Pin the official install scripts to an immutable commit and verify
                # their SHA-256 before executing them on any CI platform.
                $installerSource = 'https://raw.githubusercontent.com/dotnet/install-scripts/ee83f9c42135205be4e0503bd472b6f99c9b7d51/src'
                if ($IsWindows) {
                    $installerPath = Join-Path $installerRoot 'dotnet-install.ps1'
                    $expectedInstallerHash = '3BB07BC8025211836C1E4F9D3F6A044E55B1FB6EEC518A6C78851D04E210442B'
                    Invoke-WebRequest -Uri "$installerSource/dotnet-install.ps1" -OutFile $installerPath -TimeoutSec 120
                }
                else {
                    $installerPath = Join-Path $installerRoot 'dotnet-install.sh'
                    $expectedInstallerHash = '082F7685E156738A1B2E2ED8381A621870D4CE8E8C59278034556F05C186EB2E'
                    Invoke-WebRequest -Uri "$installerSource/dotnet-install.sh" -OutFile $installerPath -TimeoutSec 120
                }
                $actualInstallerHash = (Get-FileHash -LiteralPath $installerPath -Algorithm SHA256).Hash.ToUpperInvariant()
                if ($actualInstallerHash -ne $expectedInstallerHash) {
                    throw "The dotnet-install script SHA-256 '$actualInstallerHash' did not match the pinned checksum '$expectedInstallerHash'."
                }
                if ($IsWindows) {
                    & $installerPath -Channel "$RequiredMajorVersion.0" -InstallDir $temporaryDirectory -NoPath
                }
                else {
                    $bash = Get-Command bash -ErrorAction SilentlyContinue
                    if (-not $bash) {
                        throw 'bash is required to install the .NET SDK.'
                    }
                    & $bash.Source $installerPath '--channel' "$RequiredMajorVersion.0" '--install-dir' $temporaryDirectory '--no-path'
                }
                if ($LASTEXITCODE -ne 0) {
                    throw "The dotnet-install script exited with code $LASTEXITCODE."
                }
            }
            catch {
                throw "Failed to install .NET $RequiredMajorVersion SDK: $_"
            }

            $installedDotNetPath = Get-DotNetCommandPath -Directory $temporaryDirectory
            if ([string]::IsNullOrWhiteSpace($installedDotNetPath) -or
                @(Get-DotNetSdkMajorVersion -DotNetPath $installedDotNetPath | Where-Object { $_ -ge $RequiredMajorVersion }).Count -eq 0) {
                throw "The .NET $RequiredMajorVersion SDK installation did not produce a usable dotnet command."
            }
            Move-Item -LiteralPath $temporaryDirectory -Destination $dotNetDirectory
        }
        finally {
            Remove-Item -LiteralPath $installerRoot -Recurse -Force -ErrorAction SilentlyContinue
            if (Test-Path -LiteralPath $temporaryDirectory) {
                Remove-Item -LiteralPath $temporaryDirectory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        $cachedDotNetPath = Get-DotNetCommandPath -Directory $dotNetDirectory
        if ([string]::IsNullOrWhiteSpace($cachedDotNetPath)) {
            throw "The .NET $RequiredMajorVersion SDK installation did not create a dotnet command under '$dotNetDirectory'."
        }
    }

    Add-ToolDirectoryToPath -Directory $dotNetDirectory
    Set-AlmCiVariable -Name 'DOTNET_ROOT' -Value $dotNetDirectory
    Write-Host "Using .NET SDK major $RequiredMajorVersion from $dotNetDirectory"
}

function Get-ExternalToolVersion {
    param([Parameter(Mandatory)][string]$CommandPath, [Parameter(Mandatory)][string[]]$Arguments, [Parameter(Mandatory)][string]$Pattern)
    $output = @(& $CommandPath @Arguments 2>&1)
    if ($LASTEXITCODE -ne 0) { return '' }
    foreach ($line in $output) { if ($line -match $Pattern) { return $Matches[1] } }
    return ''
}

function Get-ToolPlatform {
    $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
    $arch = @{ x64 = 'amd64'; arm64 = 'arm64' }[$arch]
    if (-not $arch) { throw 'Infrastructure CLI installation supports only x64 and arm64 runners.' }
    if ($IsWindows) { return @{ OS = 'windows'; Arch = $arch; Extension = 'zip' } }
    if ($IsLinux) { return @{ OS = 'linux'; Arch = $arch; Extension = 'zip' } }
    if ($IsMacOS) { return @{ OS = 'darwin'; Arch = $arch; Extension = 'zip' } }
    throw 'Infrastructure CLI installation supports only Windows, Linux, and macOS.'
}

function Save-VerifiedToolDownload {
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$OutFile,
        [Parameter(Mandatory)][string]$ExpectedSha256
    )

    Invoke-WebRequest -Uri $Uri -OutFile $OutFile -TimeoutSec 120
    $actualSha256 = (Get-FileHash -LiteralPath $OutFile -Algorithm SHA256).Hash
    if ($actualSha256 -ne $ExpectedSha256.ToUpperInvariant()) {
        Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue
        throw "Downloaded tool '$Uri' failed SHA-256 verification."
    }
}

function Get-BicepAssetHash {
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$Asset
    )

    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/Azure/bicep/releases/tags/v$Version" -Headers @{ Accept = 'application/vnd.github+json' } -TimeoutSec 120
    $assetInfo = @($release.assets | Where-Object name -eq $Asset)
    if ($assetInfo.Count -ne 1 -or [string]::IsNullOrWhiteSpace([string]$assetInfo[0].digest)) {
        throw "No vendor SHA-256 digest was published for Bicep asset '$Asset'."
    }
    return ([string]$assetInfo[0].digest) -replace '^sha256:', ''
}

function Get-TerraformArchiveHash {
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$ArchiveName
    )

    $sums = Invoke-WebRequest -Uri "https://releases.hashicorp.com/terraform/$Version/terraform_${Version}_SHA256SUMS" -TimeoutSec 120
    $pattern = '^(?<hash>[0-9a-fA-F]{{64}})\s+\*?{0}$' -f [regex]::Escape($ArchiveName)
    $match = @($sums.Content -split "`r?`n" | Where-Object { $_ -match $pattern })
    if ($match.Count -ne 1) {
        throw "No vendor SHA-256 digest was published for Terraform archive '$ArchiveName'."
    }
    return ([regex]::Match($match[0], '^[0-9a-fA-F]{64}')).Value
}

function Install-AzureCliPackage {
    param(
        [Parameter(Mandatory)][string]$Python,
        [Parameter(Mandatory)][string]$Version
    )

    # Ignore pip configuration and environment variables that could redirect
    # installation out of the virtual environment.
    & $Python -I -m pip --isolated install --disable-pip-version-check "azure-cli==$Version"
    if ($LASTEXITCODE -ne 0) { throw "Failed to install Azure CLI $Version." }
}

function Initialize-AzureCliEnvironment {
    param(
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string]$Version
    )

    $python = Get-Command python, python3 -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $python) { throw "Python is required to install Azure CLI $Version." }
    & $python.Source -I -m venv $Directory
    if ($LASTEXITCODE -ne 0) { throw "Failed to create a Python virtual environment for Azure CLI $Version." }

    $venvPython = Join-Path $Directory $(if ($IsWindows) { 'Scripts/python.exe' } else { 'bin/python' })
    Install-AzureCliPackage -Python $venvPython -Version $Version

    # A separate launcher avoids pip's absolute shebangs and Windows executable
    # wrappers, and -I prevents a caller's Python environment from leaking in.
    $launcherDirectory = Join-Path $Directory 'launcher'
    New-Item -ItemType Directory -Path $launcherDirectory -Force | Out-Null
    if ($IsWindows) {
        $launcher = Join-Path $launcherDirectory 'az.cmd'
        $content = '@"%~dp0..\Scripts\python.exe" -I -m azure.cli %*' + "`r`n"
    }
    else {
        $launcher = Join-Path $launcherDirectory 'az'
        $content = "#!/bin/sh`n" + 'exec "$(dirname "$0")/../bin/python" -I -m azure.cli "$@"' + "`n"
    }
    [System.IO.File]::WriteAllText($launcher, $content, [System.Text.UTF8Encoding]::new($false))
    if (-not $IsWindows) {
        & chmod +x $launcher
        if ($LASTEXITCODE -ne 0) { throw "Failed to make the Azure CLI launcher executable." }
    }
}

function Test-AzureCliEnvironment {
    param(
        [Parameter(Mandatory)][string]$Launcher,
        [Parameter(Mandatory)][string]$Version
    )

    if (-not (Test-Path -LiteralPath $Launcher -PathType Leaf)) { return $false }
    try {
        $output = @(& $Launcher version --output json 2>$null)
        if ($LASTEXITCODE -ne 0) { return $false }
        $actualVersion = ($output -join "`n" | ConvertFrom-Json -ErrorAction Stop).'azure-cli'
        return [string]$actualVersion -eq $Version
    }
    catch {
        return $false
    }
}

function Test-FabricCliEnvironment {
    param(
        [Parameter(Mandatory)][string]$Executable,
        [Parameter(Mandatory)][string]$Python,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Version
    )

    if (-not (Test-Path -LiteralPath $Executable -PathType Leaf)) { return $false }
    if ([string]::IsNullOrWhiteSpace($Version) -or $Version -eq 'prerelease') { return $true }
    try {
        return (Get-AlmFabricCliPackageVersion -Python $Python) -eq $Version
    }
    catch {
        return $false
    }
}

function Initialize-FabricCliEnvironment {
    param(
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Version
    )

    $python = Get-Command python, python3 -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $python) { throw "Python is required to install the Fabric CLI." }
    & $python.Source -I -m venv $Directory
    if ($LASTEXITCODE -ne 0) { throw "Failed to create a Python virtual environment for the Fabric CLI." }

    $venvPython = Join-Path $Directory $(if ($IsWindows) { 'Scripts/python.exe' } else { 'bin/python' })
    $installArgs = @('-m', 'pip', '--isolated', 'install', '--disable-pip-version-check', '--upgrade')
    if ([string]::IsNullOrWhiteSpace($Version)) {
        $installArgs += 'ms-fabric-cli'
    }
    elseif ($Version -eq 'prerelease') {
        $installArgs += @('--pre', 'ms-fabric-cli')
    }
    else {
        $installArgs += "ms-fabric-cli==$Version"
    }
    & $venvPython -I @installArgs
    if ($LASTEXITCODE -ne 0) { throw "Failed to install Fabric CLI selector '$Version'." }
}

function Install-ConfiguredFabricCli {
    <#
    .SYNOPSIS
        Installs the pinned Microsoft Fabric CLI when Fabric workspaces are configured.
    .DESCRIPTION
        Uses an isolated Python virtual environment under the existing tools directory.
        Exact package versions are verified before reusing the cache; floating
        selectors ('latest' or prerelease) are reinstalled so cached tools cannot stay
        stale across runs. Adds the environment's executable directory to PATH for
        this process and the current CI job.
    #>
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    $workspaces = @(Get-AlmFabricConfiguration -Config $Config -BaseDirectory (Get-Location).Path)
    if ($workspaces.Count -eq 0) { return }

    $selectorValue = if ($Config.Contains('fabricCliVersion') -and $null -ne $Config['fabricCliVersion']) { [string]$Config['fabricCliVersion'] } else { '' }
    $versionSelector = Resolve-AlmFabricCliVersion -Value $selectorValue
    $cacheKey = if ([string]::IsNullOrWhiteSpace($versionSelector)) { 'latest' } else { $versionSelector }
    $root = Join-Path $HOME '.alm4dataverse/tools'
    $dir = Join-Path $root "fabric-cli/$cacheKey"
    $executable = Join-Path $dir $(if ($IsWindows) { 'Scripts/fab.exe' } else { 'bin/fab' })
    $venvPython = Join-Path $dir $(if ($IsWindows) { 'Scripts/python.exe' } else { 'bin/python' })
    $verifyVersion = if ($versionSelector -match '^\d+\.\d+\.\d+') { $versionSelector } else { '' }
    $reuseCache = -not [string]::IsNullOrWhiteSpace($verifyVersion) -and
        (Test-FabricCliEnvironment -Executable $executable -Python $venvPython -Version $verifyVersion)

    if (-not $reuseCache) {
        if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
        try {
            Initialize-FabricCliEnvironment -Directory $dir -Version $versionSelector
            if (-not (Test-FabricCliEnvironment -Executable $executable -Python $venvPython -Version $verifyVersion)) {
                throw "Installed Fabric CLI selector '$versionSelector' failed its version check."
            }
        }
        catch {
            if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
            throw
        }
    }
    Add-ToolDirectoryToPath -Directory (Split-Path -Parent $executable)
    if ($reuseCache) {
        Write-Host "Using Fabric CLI selector '$versionSelector' from cache"
    }
    else {
        Write-Host "Installed Fabric CLI selector '$versionSelector'"
    }
}

function Install-ConfiguredInfrastructureTool {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    $root = Join-Path $HOME '.alm4dataverse/tools'
    $platform = Get-ToolPlatform
    $downloadRoot = Join-Path $root 'downloads'
    New-Item -ItemType Directory -Path $root, $downloadRoot -Force | Out-Null

    $bicepVersion = ([string]$Config.bicepCliVersion).Trim() -replace '^v', ''
    if ($bicepVersion) {
        if ($bicepVersion -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z.-]*)?$') { throw "Bicep CLI version '$bicepVersion' is invalid." }
        $dir = Join-Path $root "bicep/$bicepVersion"
        $exe = Join-Path $dir $(if ($IsWindows) { 'bicep.exe' } else { 'bicep' })
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            $bicepPlatform = if ($platform.OS -eq 'windows') { 'win' } elseif ($platform.OS -eq 'darwin') { 'osx' } else { 'linux' }
            $bicepArchitecture = if ($platform.Arch -eq 'amd64') { 'x64' } else { $platform.Arch }
            $asset = "bicep-$bicepPlatform-$bicepArchitecture$(if ($platform.OS -eq 'windows') { '.exe' })"
            $url = "https://github.com/Azure/bicep/releases/download/v$bicepVersion/$asset"
            Save-VerifiedToolDownload -Uri $url -OutFile $exe -ExpectedSha256 (Get-BicepAssetHash -Version $bicepVersion -Asset $asset)
            if (-not $IsWindows) {
                & chmod +x $exe
                if ($LASTEXITCODE -ne 0) { throw "Failed to make Bicep CLI $bicepVersion executable." }
            }
        }
        Add-ToolDirectoryToPath -Directory $dir
        Write-Host "Using Bicep CLI $bicepVersion from cache"
    }

    $terraformVersion = ([string]$Config.terraformCliVersion).Trim() -replace '^v', ''
    if ($terraformVersion) {
        if ($terraformVersion -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z.-]*)?$') { throw "Terraform CLI version '$terraformVersion' is invalid." }
        $dir = Join-Path $root "terraform/$terraformVersion"
        $exe = Join-Path $dir $(if ($IsWindows) { 'terraform.exe' } else { 'terraform' })
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            $archiveName = "terraform_$terraformVersion`_$($platform.OS)_$($platform.Arch).zip"
            $archive = Join-Path $downloadRoot $archiveName
            Save-VerifiedToolDownload -Uri "https://releases.hashicorp.com/terraform/$terraformVersion/$archiveName" -OutFile $archive -ExpectedSha256 (Get-TerraformArchiveHash -Version $terraformVersion -ArchiveName $archiveName)
            Expand-Archive -LiteralPath $archive -DestinationPath $dir -Force
        }
        Add-ToolDirectoryToPath -Directory $dir
        Write-Host "Using Terraform CLI $terraformVersion from cache"
    }

    $azureVersion = ([string]$Config.azureCliVersion).Trim() -replace '^v', ''
    if ($azureVersion) {
        if ($azureVersion -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z.-]*)?$') { throw "Azure CLI version '$azureVersion' is invalid." }
        $dir = Join-Path $root "azure-cli/$azureVersion"
        $az = Join-Path $dir $(if ($IsWindows) { 'launcher/az.cmd' } else { 'launcher/az' })
        if (-not (Test-AzureCliEnvironment -Launcher $az -Version $azureVersion)) {
            # Old --target installs and interrupted or relocated environments are
            # not trusted merely because they contain an executable.
            if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
            try {
                Initialize-AzureCliEnvironment -Directory $dir -Version $azureVersion
                if (-not (Test-AzureCliEnvironment -Launcher $az -Version $azureVersion)) {
                    throw "Installed Azure CLI $azureVersion failed its version check."
                }
            }
            catch {
                if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
                throw
            }
        }
        Add-ToolDirectoryToPath -Directory (Split-Path -Parent $az)
        Write-Host "Using Azure CLI $azureVersion from cache"
    }
}

function Install-ConfiguredNodeVersion {
    param(
        [Parameter(Mandatory = $true)]
        [string]$VersionSpecifier
    )

    $trimmedSpecifier = $VersionSpecifier.Trim() -replace '^v', ''
    if ($trimmedSpecifier -notmatch '^(\d+|\d+\.\d+\.\d+)$') {
        throw "nodeVersion '$VersionSpecifier' is invalid. Use a major version such as '26' or an exact version such as '26.0.0'."
    }

    $platform = Get-NodePlatform
    $versionParts = $trimmedSpecifier -split '\.'
    $versionMajor = [int]$versionParts[0]
    $requestedExactVersion = if ($versionParts.Count -eq 3) { [version]$trimmedSpecifier } else { $null }
    $existingNode = Get-Command node -ErrorAction SilentlyContinue
    if ($existingNode) {
        $existingVersion = Get-NodeVersionFromCommand -CommandPath $existingNode.Source
        if ($existingVersion -and (Test-NodeVersionMatch -InstalledVersion $existingVersion -VersionSpecifier $trimmedSpecifier)) {
            if (Get-Command npm -ErrorAction SilentlyContinue) {
                Write-Host "Using existing Node.js $existingVersion and npm"
                return
            }
        }
    }

    $nodeRoot = Join-Path $HOME '.alm4dataverse/tools/node'
    $cachedVersions = @()
    if (Test-Path -LiteralPath $nodeRoot -PathType Container) {
        foreach ($cachedDirectory in Get-ChildItem -LiteralPath $nodeRoot -Directory) {
            if ($cachedDirectory.Name -match ('^v' + $versionMajor + '\.(\d+)\.(\d+)-' + [regex]::Escape($platform) + '$')) {
                $cachedVersion = [version](($cachedDirectory.Name -replace ('-' + [regex]::Escape($platform) + '$'), '') -replace '^v', '')
                $cachedNodePath = Join-Path $cachedDirectory.FullName $(if ($IsWindows) { 'node.exe' } else { 'bin/node' })
                if (Test-Path -LiteralPath $cachedNodePath -PathType Leaf) {
                    $cachedVersions += [pscustomobject]@{ Version = $cachedVersion; Directory = $cachedDirectory.FullName; NodePath = $cachedNodePath }
                }
            }
        }
    }

    if ($requestedExactVersion) {
        $resolvedVersion = "v$requestedExactVersion"
    }
    elseif ($cachedVersions.Count -gt 0) {
        $cached = $cachedVersions | Sort-Object Version -Descending | Select-Object -First 1
        $resolvedVersion = "v$($cached.Version)"
    }
    else {
        $releases = Invoke-RestMethod -Uri 'https://nodejs.org/dist/index.json' -TimeoutSec 30
        $latestRelease = $releases | Where-Object { $_.version -match ('^v' + $versionMajor + '\.\d+\.\d+$') } | Select-Object -First 1
        if (-not $latestRelease) {
            throw "No stable Node.js release was found for major version $versionMajor."
        }
        $resolvedVersion = $latestRelease.version
    }

    $resolvedNodeDirectory = Join-Path $nodeRoot "$resolvedVersion-$platform"
    $nodeExecutable = Join-Path $resolvedNodeDirectory $(if ($IsWindows) { 'node.exe' } else { 'bin/node' })
    if (-not (Test-Path -LiteralPath $nodeExecutable -PathType Leaf)) {
        $archiveExtension = if ($IsWindows) { 'zip' } else { 'tar.xz' }
        $archiveName = "node-$resolvedVersion-$platform.$archiveExtension"
        $downloadRoot = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-node-$([guid]::NewGuid().ToString('N'))"
        $extractRoot = Join-Path $downloadRoot 'extract'
        New-Item -ItemType Directory -Path $extractRoot -Force | Out-Null

        try {
            $archivePath = Join-Path $downloadRoot $archiveName
            $checksumsPath = Join-Path $downloadRoot 'SHASUMS256.txt'
            $distributionUrl = "https://nodejs.org/dist/$resolvedVersion"
            Invoke-WebRequest -Uri "$distributionUrl/$archiveName" -OutFile $archivePath -TimeoutSec 120
            Invoke-WebRequest -Uri "$distributionUrl/SHASUMS256.txt" -OutFile $checksumsPath -TimeoutSec 30

            $checksumPattern = '^\s*([A-Fa-f0-9]{64})\s+\*?' + [regex]::Escape($archiveName) + '$'
            $checksumMatch = [regex]::Match((Get-Content -LiteralPath $checksumsPath -Raw), $checksumPattern, [System.Text.RegularExpressions.RegexOptions]::Multiline)
            if (-not $checksumMatch.Success) {
                throw "Node.js checksum for '$archiveName' was not found in SHASUMS256.txt."
            }
            $actualChecksum = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash
            if (-not $actualChecksum.Equals($checksumMatch.Groups[1].Value, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "Node.js archive checksum verification failed for '$archiveName'."
            }

            if ($IsWindows) {
                Expand-Archive -LiteralPath $archivePath -DestinationPath $extractRoot
            }
            else {
                $tar = Get-Command tar -ErrorAction SilentlyContinue
                if (-not $tar) {
                    throw "The tar command is required to extract Node.js for $platform."
                }
                & $tar.Source -xf $archivePath -C $extractRoot
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to extract Node.js archive '$archiveName'."
                }
            }

            $extractedDirectory = Join-Path $extractRoot "node-$resolvedVersion-$platform"
            if (-not (Test-Path -LiteralPath (Join-Path $extractedDirectory $(if ($IsWindows) { 'node.exe' } else { 'bin/node' })) -PathType Leaf)) {
                throw "Node.js archive '$archiveName' did not contain the expected executable."
            }
            New-Item -ItemType Directory -Path $nodeRoot -Force | Out-Null
            if (-not (Test-Path -LiteralPath $resolvedNodeDirectory)) {
                Move-Item -LiteralPath $extractedDirectory -Destination $resolvedNodeDirectory
            }
        }
        finally {
            Remove-Item -LiteralPath $downloadRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $installedNodeVersion = Get-NodeVersionFromCommand -CommandPath $nodeExecutable
    if (-not $installedNodeVersion -or -not (Test-NodeVersionMatch -InstalledVersion $installedNodeVersion -VersionSpecifier $trimmedSpecifier)) {
        throw "Installed Node.js version '$installedNodeVersion' does not satisfy nodeVersion '$VersionSpecifier'."
    }

    $npmExecutable = Join-Path $resolvedNodeDirectory $(if ($IsWindows) { 'npm.cmd' } else { 'bin/npm' })
    if (-not (Test-Path -LiteralPath $npmExecutable -PathType Leaf)) {
        throw "Node.js $installedNodeVersion was installed, but npm was not found at '$npmExecutable'."
    }
    $nodePathDirectory = if ($IsWindows) { $resolvedNodeDirectory } else { Join-Path $resolvedNodeDirectory 'bin' }
    Add-ToolDirectoryToPath -Directory $nodePathDirectory
    Write-Host "Using Node.js $installedNodeVersion and npm from $resolvedNodeDirectory"
}

Start-AlmCiGroup " Installing Dependencies"

$configDirectory = (Get-Location).Path
$config = Get-AlmConfig -BaseDirectory $configDirectory

if ($InfrastructureOnly) {
    $lockFile = Join-Path $configDirectory 'scriptDependencies.lock.json'
    if (Test-Path $lockFile) {
        $lockData = Get-Content $lockFile -Raw | ConvertFrom-Json -AsHashtable
        foreach ($toolKey in @('azureCliVersion', 'bicepCliVersion', 'terraformCliVersion', 'fabricCliVersion')) {
            if ($lockData.ContainsKey($toolKey)) { $config[$toolKey] = $lockData[$toolKey] }
        }
        Write-Host "Using pinned infrastructure CLI versions from lock file"
    }
    Install-ConfiguredInfrastructureTool -Config $config
    Install-ConfiguredFabricCli -Config $config
    Stop-AlmCiGroup
    return
}

$lockFile = 'scriptDependencies.lock.json'
if (Test-Path $lockFile) {
    $lockData = Get-Content $lockFile -Raw | ConvertFrom-Json -AsHashtable
    $config.scriptDependencies = $lockData.scriptDependencies
    foreach ($name in @('pacCliVersion', 'cmrCliVersion', 'cmrNodeVersion', 'fabricCliVersion', 'azureCliVersion', 'bicepCliVersion', 'terraformCliVersion')) {
        if ($lockData.ContainsKey($name)) {
            $config[$name] = $lockData[$name]
        }
    }
    if ($lockData.ContainsKey('nugetDependencies')) {
        $config.nugetDependencies = $lockData.nugetDependencies
    }
    Write-Host "Using pinned versions from lock file"
}

$configuredCmrApps = @(Get-CmrAppEntry -Config $config -BaseDirectory (Get-Location).Path -AllowMissingProject)
if ($configuredCmrApps.Count -gt 0) {
    if ([string]::IsNullOrWhiteSpace([string]$config.cmrNodeVersion)) {
        throw 'cmrNodeVersion must be configured when cmrApps are configured.'
    }
    Assert-CmrCliVersionSpecifier -VersionSpecifier ([string]$config.cmrCliVersion)
    Install-ConfiguredNodeVersion -VersionSpecifier ([string]$config.cmrNodeVersion)
}
Install-ConfiguredFabricCli -Config $config

$requiresDataverse = Test-AlmRequiresDataverse -Config $config
if ($ForBuild -and $requiresDataverse) {
    $configuredCodeApps = @()
    $configuredCodeSites = @()
    foreach ($solution in $config.solutions) {
        $configuredCodeApps += @(Get-SolutionCodeAppPath -Solution $solution -BaseDirectory (Get-Location).Path)
        $configuredCodeSites += @(Get-SolutionCodeSitePath -Solution $solution -BaseDirectory (Get-Location).Path)
    }

    if (($configuredCodeApps.Count + $configuredCodeSites.Count) -gt 0) {
        if (-not $config.ContainsKey('nodeVersion') -or [string]::IsNullOrWhiteSpace([string]$config.nodeVersion)) {
            throw "nodeVersion must be configured when BUILD or IMPORT includes Power Apps code apps or Power Pages code sites."
        }
        Install-ConfiguredNodeVersion -VersionSpecifier ([string]$config.nodeVersion)
    }
    else {
        Write-Host 'No Power Apps code apps or Power Pages code sites are configured; skipping Node.js installation.'
    }
}

if ($ForPlaywrightTests) {
    $playwrightSettings = Get-AlmPlaywrightTestConfiguration -Config $config
    if ($playwrightSettings.Enabled) {
        if (-not $config.ContainsKey('nodeVersion') -or [string]::IsNullOrWhiteSpace([string]$config.nodeVersion)) {
            throw 'nodeVersion must be configured when Playwright UI tests are enabled.'
        }
        Install-ConfiguredNodeVersion -VersionSpecifier ([string]$config.nodeVersion)
    }
    else {
        Write-Host 'Playwright UI tests are disabled; skipping Node.js installation for tests.'
    }
}

# Load PnP.PowerShell first so its authentication dependencies cannot be pre-loaded
# with incompatible versions by other dependency modules. Keep Az modules ahead of
# Dataverse dependencies to preserve their existing Azure assembly ordering.
$dependencyModuleNames = @($config.scriptDependencies.Keys)
if (-not $requiresDataverse) {
    $skippedModuleNames = @(Get-AlmDataverseDependentPowerShellModules -Config $config)
    $configuredSkippedModules = @($dependencyModuleNames | Where-Object { $_ -in $skippedModuleNames })
    if ($configuredSkippedModules.Count -gt 0) {
        Write-Host "requiresDataverse is `$false; skipping Dataverse PowerShell modules: $($configuredSkippedModules -join ', ')."
    }
    $dependencyModuleNames = @($dependencyModuleNames | Where-Object { $_ -notin $skippedModuleNames })
}
$dependencyModules = @(
    $dependencyModuleNames | Where-Object { $_ -eq 'PnP.PowerShell' }
    $dependencyModuleNames | Where-Object { $_ -eq 'Az.Accounts' }
    $dependencyModuleNames | Where-Object { $_ -like 'Az.*' -and $_ -ne 'Az.Accounts' -and $_ -ne 'PnP.PowerShell' }
    $dependencyModuleNames | Where-Object { $_ -notlike 'Az.*' -and $_ -ne 'PnP.PowerShell' }
)

$bundledModulesDirectory = Join-Path (Get-Location).Path 'modules'
$bundledModulesMarkerPath = Join-Path $bundledModulesDirectory 'alm4dataverse-bundled.json'
$usingBundledModules = (Test-Path -LiteralPath $bundledModulesDirectory -PathType Container) -and (Test-Path -LiteralPath $bundledModulesMarkerPath -PathType Leaf)
if ($usingBundledModules) {
    # Package Deployer writes the marker beside its saved modules; an unrelated
    # 'modules' directory in an application repository must keep the normal install path.
    Write-Host "Using bundled PowerShell modules from $bundledModulesDirectory"
    $modulePathSeparator = [string][System.IO.Path]::PathSeparator
    $env:PSModulePath = "$bundledModulesDirectory$modulePathSeparator$env:PSModulePath"
    foreach ($module in $dependencyModules) {
        $version = [string]$config.scriptDependencies[$module]
        $moduleRoot = Join-Path $bundledModulesDirectory $module
        $moduleVersionDirectory = if (-not [string]::IsNullOrWhiteSpace($version) -and $version -ne 'prerelease') { Join-Path $moduleRoot $version } else { '' }
        if ([string]::IsNullOrWhiteSpace($moduleVersionDirectory) -or -not (Test-Path -LiteralPath $moduleVersionDirectory -PathType Container)) {
            if (-not [string]::IsNullOrWhiteSpace($version) -and $version -ne 'prerelease') {
                throw "Bundled PowerShell module '$module' version '$version' was not found under '$moduleRoot'."
            }
            $versionDirectories = @(if (Test-Path -LiteralPath $moduleRoot -PathType Container) {
                    Get-ChildItem -LiteralPath $moduleRoot -Directory | Sort-Object Name -Descending
                })
            if ($versionDirectories.Count -eq 0) {
                throw "Bundled PowerShell module '$module' was not found under '$moduleRoot'."
            }
            $moduleVersionDirectory = $versionDirectories[0].FullName
        }
        $manifestPath = Join-Path $moduleVersionDirectory "$module.psd1"
        if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
            $manifestFiles = @(Get-ChildItem -LiteralPath $moduleVersionDirectory -Filter '*.psd1' -File -ErrorAction SilentlyContinue | Select-Object -First 1)
            if ($manifestFiles.Count -eq 0) {
                throw "Bundled PowerShell module '$module' has no module manifest under '$moduleVersionDirectory'."
            }
            $manifestPath = $manifestFiles[0].FullName
        }
        # Import the exact bundled manifest so another installed version or a
        # prerelease selector cannot resolve to a different module.
        Import-Module -Name $manifestPath -Force -ErrorAction Stop
        $loadedModule = Get-Module -Name $module | Select-Object -First 1
        if ($null -eq $loadedModule) {
            throw "Bundled PowerShell module '$module' was not loaded from '$manifestPath'."
        }
        $loadedVersion = "$($loadedModule.Version)$(if ($loadedModule.Prerelease) { "-$($loadedModule.Prerelease)" })"
        if (-not [string]::IsNullOrWhiteSpace($version) -and $version -ne 'prerelease' -and $loadedVersion -ne $version) {
            throw "Bundled PowerShell module '$module' loaded version '$loadedVersion' does not match locked version '$version'."
        }
        Write-Host "Loaded bundled $module version $loadedVersion"
    }
}

if (-not $usingBundledModules) {
foreach ($module in $dependencyModules) {

    $version = $config.scriptDependencies[$module]

    Write-Host "Installing $module module with version specifier: '$version'"
    if ($version -eq '') {
        $installedModules = @(Install-Module -Name $module -Scope CurrentUser -Force -PassThru)
    }
    elseif ($version -eq 'prerelease') {
        $installedModules = @(Install-Module -Name $module -Scope CurrentUser -Force -AllowPrerelease -PassThru)
    }
    else {
        $installedModules = @(Install-Module -Name $module -Scope CurrentUser -Force -RequiredVersion $version -AllowPrerelease:($version.Contains("-")) -PassThru)
    }

    # Install-Module can also return modules installed as dependencies.
    $installedModule = $installedModules | Where-Object { $_.Name -eq $module } | Select-Object -First 1
    if ($null -eq $installedModule) {
        throw "Install-Module did not return the requested module $module."
    }
    Write-Host "Installed $module version $($installedModule.Version)"

    if ($config._defaults.scriptDependencies.ContainsKey($module)) {
        $defaultVersion = $config._defaults.scriptDependencies[$module]
        $installedNumericVersion = [version](([string]$installedModule.Version -split '-', 2)[0])
        $minimumNumericVersion = [version](([string]$defaultVersion -split '-', 2)[0])
        if ($installedNumericVersion -lt $minimumNumericVersion) {
            throw "Installed version $($installedModule.Version) of $module is less than the default minimum required version $defaultVersion. Please update the version in alm-config.psd1."
        }
    }

    # Manually load the installed module to ensure the correct version is used
    # This is complex because Import-Module does not support version ranges or prerelease directly

    # This ensures that we load the exact installed version even when running locally
    # where multiple versions may be present

    $moduletoload = get-installedmodule -Name $module -RequiredVersion $installedModule.Version -AllowPrerelease:($installedModule.Version.Contains("-"))

    if (-not $moduletoload) {
        Write-AlmCiError "Failed to find installed module $module version $($installedModule.Version)"

        throw "Failed to find installed module $module version $($installedModule.Version)"
    }
    Import-Module "$($moduletoload.InstalledLocation)/*.psd1"

    $loadedModule = Get-Module -Name $module
    Write-Host "Loaded $module version $($loadedModule.Version) $($loadedModule.Prerelease)"
}
}

Install-AlmConfiguredNuGetDependency -Config $config
if (-not $requiresDataverse) {
    Write-Host 'requiresDataverse is $false; skipping PAC CLI and infrastructure dependency installation for Dataverse-independent operations.'
    Write-Host 'Dependencies Installed'
    Stop-AlmCiGroup
    return
}
if ($config.ContainsKey('modules') -and @($config.modules).Count -gt 0) {
    Install-ConfiguredInfrastructureTool -Config $config
}

function Get-PacCliInstalledPackageVersion {
    # Prefer the dotnet tool manifest for the .NET installation, then query the
    # Windows MSI launcher. Absence or unrecognized output yields '' for the caller
    # to reject; NuGet build metadata after '+' is not part of the pin.
    param(
        [string]$PacToolPath,
        [string]$PacPath
    )

    if (-not [string]::IsNullOrWhiteSpace($PacToolPath) -and (Test-Path $PacToolPath)) {
        $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
        if ($dotnet) {
            $toolListOutput = @(& $dotnet.Source tool list --tool-path $PacToolPath 2>&1)
            $toolListExitCode = $LASTEXITCODE
            if ($toolListExitCode -eq 0) {
                foreach ($line in $toolListOutput) {
                    if ([string]$line -match '^\s*microsoft\.powerapps\.cli\.tool\s+(\S+)\s+') {
                        return $Matches[1].Split('+')[0]
                    }
                }
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($PacPath) -or -not (Test-Path $PacPath)) {
        return ''
    }

    $versionOutput = @(& $PacPath --version 2>&1)
    if ($LASTEXITCODE -eq 0) {
        foreach ($line in $versionOutput) {
            $lineText = [string]$line
            if ($lineText -match '(?i)^\s*Version\s*:\s*(\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?)(?:\+[0-9A-Za-z\.-]+)?(?:\s|$)') {
                return $Matches[1]
            }
        }

        $versionText = ($versionOutput | ForEach-Object { [string]$_ }) -join "`n"
        if ($versionText -match '(?im)^\s*(\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?)(?:\+[0-9A-Za-z\.-]+)?\s*$') {
            return $Matches[1]
        }
    }

    $helpOutput = @(& $PacPath 2>&1)
    foreach ($line in $helpOutput) {
        $lineText = [string]$line
        if ($lineText -match '(?i)^\s*Version\s*:\s*(\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?)(?:\+[0-9A-Za-z\.-]+)?(?:\s|$)') {
            return $Matches[1]
        }
    }

    return ''
}

function Resolve-PacCliVersionSpecifier {
    <#
    .SYNOPSIS
        Normalizes a PAC NuGet selector or rejects unsupported version syntax.
    .DESCRIPTION
        Whitespace becomes '' (latest stable); 'prerelease' permits previews.
        Otherwise requires an exact three-part numeric version with an optional
        prerelease suffix, not a wildcard, range or build-metadata suffix.
    #>
    param(
        [Parameter(Mandatory = $false)]
        [string]$RawValue
    )

    if ([string]::IsNullOrWhiteSpace($RawValue)) {
        return ''
    }

    $trimmed = $RawValue.Trim()
    if ($trimmed -eq 'prerelease') {
        return 'prerelease'
    }

    if ($trimmed -match '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?$') {
        return $trimmed
    }

    throw "pacCliVersion '$RawValue' is invalid. Use '', 'prerelease', or an exact CLI version like '2.17.1' or '2.17.1-preview.1'."
}

function Test-IsWindowsMsiPacLauncher {
    <#
    .SYNOPSIS
        Reports whether a PAC executable is the Windows MSI launcher.
    .DESCRIPTION
        The Windows MSI package installs a full-framework PAC launcher that supports
        `install` and is required for `pac package deploy`. The .NET tool executable
        does not implement `pac install`, so its help identifies that form. The
        launcher banner mentions .NET Framework; newer MSI launchers may only expose
        install latest or manage versions.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$PacPath
    )

    if (-not (Test-Path -LiteralPath $PacPath)) {
        return $false
    }

    $installHelpOutput = @(& $PacPath install --help 2>&1)
    $installHelpText = ($installHelpOutput | ForEach-Object { [string]$_ }) -join "`n"
    if ($installHelpText -match '(?im)not a valid command|not understood in this context|unknown command') {
        return $false
    }

    $bannerOutput = @(& $PacPath 2>&1)
    $bannerText = ($bannerOutput | ForEach-Object { [string]$_ }) -join "`n"
    if ($bannerText -match '(?im)\.NET\s+Framework') {
        return $true
    }

    if ($installHelpText -match '(?im)\binstall\s+latest\b|\bmanage\s+versions\b') {
        return $true
    }

    return $false
}

function Get-PacCandidatePath {
    $candidates = New-Object System.Collections.Generic.List[string]

    $msiDefaultRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\PowerAppsCLI'

    foreach ($candidate in @(
            (Join-Path $msiDefaultRoot 'pac.cmd'),
            (Join-Path $msiDefaultRoot 'pac.launcher.exe'),
            (Join-Path $msiDefaultRoot 'pac.exe')
        )) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate) -and -not $candidates.Contains($candidate)) {
            $candidates.Add($candidate)
        }
    }

    foreach ($candidate in @(
            (Join-Path $env:ProgramFiles 'Power Platform CLI\pac.exe'),
            (Join-Path $env:ProgramFiles 'Microsoft Power Platform CLI\pac.exe'),
            (Join-Path $env:ProgramFiles 'Power Platform CLI\pac.cmd'),
            (Join-Path $env:ProgramFiles 'Microsoft Power Platform CLI\pac.cmd'),
            (Join-Path ${env:ProgramFiles(x86)} 'Power Platform CLI\pac.exe'),
            (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Power Platform CLI\pac.exe'),
            (Join-Path ${env:ProgramFiles(x86)} 'Power Platform CLI\pac.cmd'),
            (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Power Platform CLI\pac.cmd'),
            (Join-Path $env:LOCALAPPDATA 'Microsoft\PowerAppsCLI\pac.exe'),
            (Join-Path $env:LOCALAPPDATA 'Microsoft\PowerAppsCLI\pac.cmd'),
            (Join-Path $env:LOCALAPPDATA 'PowerAppsCLI\pac.exe'),
            (Join-Path $env:LOCALAPPDATA 'PowerAppsCLI\pac.cmd')
        )) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate) -and -not $candidates.Contains($candidate)) {
            $candidates.Add($candidate)
        }
    }

    $pacCommand = Get-Command pac -ErrorAction SilentlyContinue
    if ($pacCommand -and -not [string]::IsNullOrWhiteSpace($pacCommand.Source) -and -not $candidates.Contains($pacCommand.Source)) {
        $candidates.Add($pacCommand.Source)
    }

    $wherePac = Get-Command where.exe -ErrorAction SilentlyContinue
    if ($wherePac) {
        $whereOutput = @(& $wherePac.Source pac 2>$null)
        foreach ($line in $whereOutput) {
            $path = ([string]$line).Trim()
            if (-not [string]::IsNullOrWhiteSpace($path) -and (Test-Path -LiteralPath $path) -and -not $candidates.Contains($path)) {
                $candidates.Add($path)
            }
        }
    }

    return @($candidates.ToArray())
}

function Resolve-PacWindowsMsiExecutablePath {
    foreach ($candidate in (Get-PacCandidatePath)) {
        if (Test-IsWindowsMsiPacLauncher -PacPath $candidate) {
            return $candidate
        }
    }

    return ''
}

$pacCliVersion = ''
if ($config.ContainsKey('pacCliVersion') -and $null -ne $config.pacCliVersion) {
    $pacCliVersion = [string]$config.pacCliVersion
}

$pacCliVersion = Resolve-PacCliVersionSpecifier -RawValue $pacCliVersion

$pacToolPath = Join-Path $HOME '.alm4dataverse/tools'
if (-not (Test-Path $pacToolPath)) {
    New-Item -ItemType Directory -Path $pacToolPath -Force | Out-Null
}

$isWindowsOS = Test-AlmOperatingSystemWindows
$usePackageDeployerPac = $config.ContainsKey('usePackageDeployer') -and $config['usePackageDeployer'] -eq $true

if ($SkipPacInstall) {
    Write-Host 'Skipping PAC CLI installation; PAC is provided by the package deployment host.'
}
elseif ($isWindowsOS -and $usePackageDeployerPac) {
    # Package Deployer requires pac package deploy, which needs the full-framework
    # PAC build from the Windows MSI launcher; the .NET tool build does not support it.
    Write-Host "Installing PAC CLI on Windows using the MSI method with version specifier: '$pacCliVersion'"
    if ($pacCliVersion -eq 'prerelease') {
        throw "pacCliVersion 'prerelease' is not supported with the Windows MSI installation. Use '' (latest) or an exact version."
    }

    $msiPath = Join-Path ([System.IO.Path]::GetTempPath()) "powerapps-cli-$([guid]::NewGuid().ToString('N')).msi"
    try {
        Invoke-WebRequest -Uri 'https://aka.ms/PowerAppsCLI' -OutFile $msiPath
        $msiArguments = @('/i', "`"$msiPath`"", '/qn', '/norestart')
        $msiProcess = Start-Process -FilePath 'msiexec.exe' -ArgumentList $msiArguments -Wait -PassThru
        if ($msiProcess.ExitCode -ne 0) {
            throw "Power Platform CLI MSI installation failed with exit code $($msiProcess.ExitCode)."
        }
    }
    finally {
        if (Test-Path -LiteralPath $msiPath) {
            Remove-Item -LiteralPath $msiPath -Force -ErrorAction SilentlyContinue
        }
    }

    $pacPath = Resolve-PacWindowsMsiExecutablePath
    if ([string]::IsNullOrWhiteSpace($pacPath)) {
        $known = @(Get-PacCandidatePath)
        $knownText = if ($known.Count -gt 0) { $known -join ', ' } else { '<none>' }
        throw "Power Platform CLI MSI installation completed but the MSI launcher could not be resolved. PAC candidates found: $knownText"
    }

    if ([string]::IsNullOrWhiteSpace($pacCliVersion)) {
        & $pacPath install latest
    }
    else {
        & $pacPath install $pacCliVersion
    }
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to install PAC CLI version '$pacCliVersion' with the Windows MSI method (exit code $LASTEXITCODE)."
    }

    # The MSI launcher exits with code 0 even when the inner CLI fails and rejoins
    # arguments without quoting. Put the installed version's tools directory on PATH
    # so later steps use tools\pac.exe directly and propagate exit codes.
    $pacExecutablePath = $pacPath
    $pacLauncherDirectory = Split-Path -Parent $pacPath
    $installedPacDirectories = @(Get-ChildItem -LiteralPath $pacLauncherDirectory -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^Microsoft\.PowerApps\.CLI\.(?<version>\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?)$' })
    if ($installedPacDirectories.Count -gt 0) {
        $selectedPacDirectory = if (-not [string]::IsNullOrWhiteSpace($pacCliVersion)) {
            $installedPacDirectories | Where-Object { $_.Name -eq "Microsoft.PowerApps.CLI.$pacCliVersion" } | Select-Object -First 1
        }
        else {
            $null
        }
        if ($null -eq $selectedPacDirectory) {
            $selectedPacDirectory = $installedPacDirectories |
                Sort-Object { [version]($_.Name.Substring('Microsoft.PowerApps.CLI.'.Length).Split('-')[0]) } -Descending |
                Select-Object -First 1
        }
        $candidatePacExecutable = Join-Path (Join-Path $selectedPacDirectory.FullName 'tools') 'pac.exe'
        if (Test-Path -LiteralPath $candidatePacExecutable -PathType Leaf) {
            $pacExecutablePath = $candidatePacExecutable
        }
    }
    Add-ToolDirectoryToPath -Directory (Split-Path -Parent $pacExecutablePath)

    $pacVersion = Get-PacCliInstalledPackageVersion -PacPath $pacExecutablePath
    if ([string]::IsNullOrWhiteSpace($pacVersion)) {
        throw 'PAC CLI installation completed but the installed version could not be resolved from pac output.'
    }
    Write-Host "Installed PAC CLI version $pacVersion"
}
else {
    $installArgs = @('tool', 'install', 'Microsoft.PowerApps.CLI.Tool', '--tool-path', $pacToolPath)
    $updateArgs = @('tool', 'update', 'Microsoft.PowerApps.CLI.Tool', '--tool-path', $pacToolPath)

    if ($pacCliVersion -eq 'prerelease') {
        $installArgs += '--prerelease'
        $updateArgs += '--prerelease'
    }
    elseif (-not [string]::IsNullOrWhiteSpace($pacCliVersion)) {
        $installArgs += @('--version', $pacCliVersion)
        $updateArgs += @('--version', $pacCliVersion)
    }

    Write-Host "Installing PAC CLI with version specifier: '$pacCliVersion'"

    Install-RequiredDotNetSdk -RequiredMajorVersion 10
    $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
    if (-not $dotnet) {
        throw "dotnet command not found in PATH. The .NET 10 SDK is required to install PAC CLI."
    }

    $pacExecutableName = if ($isWindowsOS) { 'pac.exe' } else { 'pac' }
    $pacExecutablePath = Join-Path $pacToolPath $pacExecutableName
    if (Test-Path $pacExecutablePath) {
        # Updating an existing tool may fail (including version changes); fall back to
        # uninstall/install with the same selector instead of silently retaining it.
        # A failed uninstall can still leave a stale tool entry that install can repair,
        # so attempt install and include both exit codes only when install also fails.
        & dotnet @updateArgs
        $updateExitCode = $LASTEXITCODE
        if ($updateExitCode -ne 0) {
            Write-Host "PAC CLI update failed with exit code $updateExitCode. Reinstalling..."
            $null = & dotnet tool uninstall Microsoft.PowerApps.CLI.Tool --tool-path $pacToolPath
            $uninstallExitCode = $LASTEXITCODE
            if ($uninstallExitCode -ne 0) {
                Write-Host "PAC CLI uninstall failed with exit code $uninstallExitCode. Attempting installation anyway."
            }
            & dotnet @installArgs
            $installExitCode = $LASTEXITCODE
            if ($installExitCode -ne 0) {
                if ($uninstallExitCode -ne 0) {
                    throw "Failed to install PAC CLI after update failed (exit code $installExitCode) and uninstall failed (exit code $uninstallExitCode)."
                }
                throw "Failed to install PAC CLI after update failed (exit code $installExitCode)."
            }
        }
    }
    else {
        & dotnet @installArgs
        $installExitCode = $LASTEXITCODE
        if ($installExitCode -ne 0) {
            throw "Failed to install PAC CLI (exit code $installExitCode)."
        }
    }

    $pathSeparator = [string][System.IO.Path]::PathSeparator
    # The current process needs PATH immediately; runner-specific channels persist it
    # for later steps, whose shells do not inherit this process's environment changes.
    if (-not (($env:PATH -split [regex]::Escape($pathSeparator)) -contains $pacToolPath)) {
        $env:PATH = "$pacToolPath$pathSeparator$env:PATH"
    }

    Add-AlmCiPath -Directory $pacToolPath

    if (-not (Test-Path $pacExecutablePath)) {
        throw "PAC CLI installation completed but $pacExecutableName was not found at $pacExecutablePath"
    }

    $pacVersion = Get-PacCliInstalledPackageVersion -PacToolPath $pacToolPath

    if ([string]::IsNullOrWhiteSpace($pacVersion)) {
        throw "PAC CLI installation completed but the installed package version could not be resolved from 'dotnet tool list --tool-path $pacToolPath'."
    }
    Write-Host "Installed PAC CLI version $pacVersion"
}

Write-Host "Dependencies Installed"
Stop-AlmCiGroup
