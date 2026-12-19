# Runtime bootstrap and JSON-lines transport management for the optional Copilot
# sidecar. The pinned C# helper sources and NuGet assemblies are prepared only after
# the operator opts in. Node.js/npm are not used, and no helper binary is embedded:
# Roslyn compiles the source into the per-user cache on first use.

$script:SetupCopilotSidecarProcess = $null
$script:SetupCopilotSidecarStatus = $null
$script:SetupCopilotSidecarNeedsHandshake = $false
$script:SetupCopilotModelSource = 'auto'
$script:SetupCopilotSettingsLoaded = $false
$script:SetupCopilotDeviceFlowPending = $false
$script:SetupCopilotByokOverride = $null
$script:SetupCopilotByokDraft = $null
$script:SetupCopilotPreferredModel = ''
$script:SetupCopilotMcpHttpProcess = $null
$script:SetupCopilotMcpHttpUrl = ''
$script:SetupCopilotMcpHttpToken = ''
$script:SetupCopilotMcpHttpError = ''
$script:SetupCopilotDownloadNoticeAt = [DateTime]::MinValue

function Get-SetupCopilotSourceRoot {
    # Locates the repository source setup folder for development and tests.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if ($script:SetupRepositoryRoot) { return (Join-Path $script:SetupRepositoryRoot 'setup') }
    return (Split-Path -Parent $PSScriptRoot)
}

function Get-SetupCopilotPowerShellPath {
    # Returns a usable child PowerShell executable, or an empty string when the host
    # has no PowerShell executable and must run the helper in-process. A plugin host
    # whose own binary is not PowerShell prefers an installed PowerShell 7 instead.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $processPath = ''
    try { $processPath = [string][System.Environment]::ProcessPath } catch { Write-Verbose 'ProcessPath is unavailable on this PowerShell host.' }
    if (-not [string]::IsNullOrWhiteSpace($processPath) -and (Test-Path -LiteralPath $processPath -PathType Leaf)) {
        $leaf = [System.IO.Path]::GetFileNameWithoutExtension($processPath)
        if ($leaf -ieq 'pwsh') {
            return $processPath
        }
        if ($leaf -ieq 'powershell') {
            $pwshCommand = Get-Command -Name 'pwsh' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($null -ne $pwshCommand -and -not [string]::IsNullOrWhiteSpace([string]$pwshCommand.Source) -and (Test-Path -LiteralPath ([string]$pwshCommand.Source) -PathType Leaf)) {
                return [string]$pwshCommand.Source
            }
            return $processPath
        }
    }
    $command = Get-Command -Name 'pwsh' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $command -and -not [string]::IsNullOrWhiteSpace([string]$command.Source) -and (Test-Path -LiteralPath ([string]$command.Source) -PathType Leaf)) {
        return [string]$command.Source
    }
    if (-not [string]::IsNullOrWhiteSpace($PSHOME)) {
        $name = if ($IsWindows -or $env:OS -eq 'Windows_NT') { 'pwsh.exe' } else { 'pwsh' }
        $candidate = Join-Path $PSHOME $name
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return ''
}

function Get-SetupCopilotNativeRuntimeTarget {
    # Maps the current host to the pinned .NET Copilot runtime archive and platform folder.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    $rid = if ($IsWindows -or $env:OS -eq 'Windows_NT') {
        if ($env:PROCESSOR_ARCHITECTURE -match 'ARM64') { 'win-arm64' } else { 'win-x64' }
    }
    else {
        $machine = ''
        try { $machine = (& uname -m 2>$null | Select-Object -First 1) } catch { Write-Verbose 'Could not read the processor architecture from uname.' }
        if ($IsMacOS) {
            if ($machine -match 'arm64') { 'darwin-arm64' } else { 'darwin-x64' }
        }
        elseif ($machine -match 'aarch64|arm64') { 'linux-arm64' }
        else { 'linux-x64' }
    }

    $version = '1.0.129'
    $artifacts = @{
        'win-x64'     = @{ Platform = 'win32-x64';   Hash = '0e787c593bed9f1b25281f23ed5fa6f41a746a9270ab7ddcc0436cd5164775a0'; Wrapper = 'copilot-runtime.exe' }
        'win-arm64'   = @{ Platform = 'win32-arm64'; Hash = 'ce7771f57ed6b332ddc5d7bed939bf834aac9cbc610ba9a32c11ebef865aa287'; Wrapper = 'copilot-runtime.exe' }
        'linux-x64'   = @{ Platform = 'linux-x64';   Hash = '1024a7b2e52576173bb07773a19078d38500110f46d72ec6b167de18020f9e03'; Wrapper = 'copilot-runtime' }
        'linux-arm64' = @{ Platform = 'linux-arm64'; Hash = '26510b318f3d260f31f11140ad18b2d6e9f8819e369793cca3c25d1f52c53b58'; Wrapper = 'copilot-runtime' }
        'darwin-x64'  = @{ Platform = 'darwin-x64';  Hash = '70bbfcd457d91de1ec67417743c6c2f05d4d807f81c8dd944d674cd7333d92bf'; Wrapper = 'copilot-runtime' }
        'darwin-arm64'= @{ Platform = 'darwin-arm64';Hash = '15b6fb2f3eb38460221dd00d6df40bf6ae4f2f05222039192127a0a698293d97'; Wrapper = 'copilot-runtime' }
    }
    if (-not $artifacts.ContainsKey($rid)) {
        throw "The Copilot assistant is not published for this platform ($rid)."
    }
    $artifact = $artifacts[$rid]
    $fileName = "github-copilot-$version-$($artifact.Platform).tgz"
    return [ordered]@{
        Version         = $version
        Rid             = $rid
        Platform        = $artifact.Platform
        FileName        = $fileName
        Sha256          = $artifact.Hash
        WrapperName     = $artifact.Wrapper
        Url             = "https://github.com/github/copilot-cli/releases/download/v$version/$fileName"
    }
}

function Get-SetupCopilotPackageRoot {
    # Location of the materialized .NET sidecar helper source, managed assemblies,
    # compile references and native runtime.
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $runtimeRoot = Join-Path (Get-SetupCopilotHomePath) 'runtime'
    return (Join-Path $runtimeRoot 'helper-sidecar-1.0.0-sdk-2.0.16')
}

function Get-SetupCopilotMcpPackageRoot {
    # Location of the materialized loopback HTTP MCP bridge helper source.
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $runtimeRoot = Join-Path (Get-SetupCopilotHomePath) 'runtime'
    return (Join-Path $runtimeRoot 'helper-mcp-1.0.0')
}

function Get-SetupCopilotManagedPackages {
    # Returns the pinned NuGet packages, their SHA-256 hashes and extraction layout.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The function returns the full list of pinned package records.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param()
    return @(
        [ordered]@{ Id = 'Microsoft.Copilot.SDK'; Version = '2.0.16'; Sha256 = 'c22b85d825ce1677e84b0551dac5201b91509b0ea85f232d3e30a69fbd9a1f50' }
        [ordered]@{ Id = 'Microsoft.Bcl.AsyncInterfaces'; Version = '11.0.1'; Sha256 = 'eaebdaca59cdc565d8ad4e2d883e1b959c309c155bc6c2bd5e9e19bc3868006d' }
        [ordered]@{ Id = 'Microsoft.Extensions.AI.Abstractions'; Version = '10.11.0'; Sha256 = '87e1367f89d8a4957ff281df09703c860a93786830930fb2ba1f5d0af3ad2245' }
        [ordered]@{ Id = 'Microsoft.Extensions.DependencyInjection.Abstractions'; Version = '10.0.15'; Sha256 = '0192135c4c8cf40f6287c64e482e0d0c0e5ee2893ae1624e79f91c034e7b06e2' }
        [ordered]@{ Id = 'Microsoft.Extensions.Logging.Abstractions'; Version = '10.0.15'; Sha256 = 'e4f897f294eaf318276f6e5d16fbd5b9fc5465d9b088007416beef94062f098b' }
        [ordered]@{ Id = 'System.Buffers'; Version = '4.6.1'; Sha256 = 'b00451e91d016fbec091ad1e361f3a7015e1d91d4047f7e48a74455b2a673d79' }
        [ordered]@{ Id = 'System.Collections.Immutable'; Version = '11.0.1'; Sha256 = 'f18898058e0e40fd0d634eb5908f2419878785db22a505a5e9216f8d9045a479' }
        [ordered]@{ Id = 'System.ComponentModel.Annotations'; Version = '5.0.0'; Sha256 = 'd29493d541e0a5e13ac49ad87f947e53b0302251f7ad50b74a982e8a523f3008' }
        [ordered]@{ Id = 'System.Diagnostics.DiagnosticSource'; Version = '10.0.15'; Sha256 = 'ddd06230fbf45922e10d133c74b1f5e9465d44f2f11d9df5f9a3fdd1686f8587' }
        [ordered]@{ Id = 'System.IO.Pipelines'; Version = '10.0.16'; Sha256 = '8dde2b09afda3d8f30f1dd5057109e9137f2cf575639d9c968ee3391a78237b3' }
        [ordered]@{ Id = 'System.Memory'; Version = '4.6.3'; Sha256 = '26078aeb758c9ae985e8bf851f973026061da6a5eb4837204d0c2d2204c72955' }
        [ordered]@{ Id = 'System.Numerics.Vectors'; Version = '4.6.1'; Sha256 = '2bc500a86dcb02f2032d6d877f9e2d6e9e4a79080e57239b4198679d4031f2c7' }
        [ordered]@{ Id = 'System.Runtime.CompilerServices.Unsafe'; Version = '6.1.2'; Sha256 = '5f6a7f53af3465f92beb6da873ebe0e496206c313313b98badee4355a6b25937' }
        [ordered]@{ Id = 'System.Text.Encodings.Web'; Version = '10.0.16'; Sha256 = 'fe42ab593dd56a97ccca21b9d9cf7d372387ffcab1eb790222d83ca95f62a553' }
        [ordered]@{ Id = 'System.Text.Json'; Version = '10.0.16'; Sha256 = '017dfc648fb2acd4d3d0e9e650a43725fdbedf2cd3cef9ce07da4246a9eee5ed' }
        [ordered]@{ Id = 'System.Threading.Channels'; Version = '11.0.1'; Sha256 = '2c27e1380655762d1a4e86c7e2b253d5a39c4eefe2b26bbd84641819ee3b3a36' }
        [ordered]@{ Id = 'System.Threading.Tasks.Extensions'; Version = '4.6.3'; Sha256 = '1abc92c7517a021ead7e79d0b7f3c70be75bce0fac7cfe3b38e157d32245ff1a' }
        [ordered]@{ Id = 'NETStandard.Library'; Version = '2.0.3'; Sha256 = '3eb87644f79bcffb3c0331dbdac3c7837265f2cdf58a7bfd93e431776f77c9ba'; SubPath = 'build/netstandard2.0/ref'; Destination = 'compile-refs' }
    )
}

function Get-SetupCopilotSha256String {
    # Computes a lowercase SHA-256 digest for a UTF-8 string without writing temp files.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([System.BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

function Get-SetupCopilotPackageFileContent {
    # Returns the embedded helper source text for released scripts, falling back to
    # the repository checkout only when the package function is unavailable. The
    # embedded copy is preferred so repository content cannot replace helper source.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)

    if (Get-Command Get-SetupCopilotSidecarPackageFile -CommandType Function -ErrorAction SilentlyContinue) {
        $embedded = Get-SetupCopilotSidecarPackageFile -Name $Name
        if (-not [string]::IsNullOrEmpty($embedded)) { return [string]$embedded }
    }
    $sourceRoot = Join-Path (Get-SetupCopilotSourceRoot) 'copilot'
    $sourcePath = switch ($Name) {
        'CopilotSidecarHelper.cs' { Join-Path $sourceRoot 'sidecar/CopilotSidecarHelper.cs' }
        'CopilotMcpBridgeHelper.cs' { Join-Path $sourceRoot 'mcp/CopilotMcpBridgeHelper.cs' }
        'loader.ps1' { Join-Path $sourceRoot 'loader.ps1' }
        default { '' }
    }
    if (-not [string]::IsNullOrWhiteSpace($sourcePath) -and (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
        return [System.IO.File]::ReadAllText($sourcePath)
    }
    throw "The Copilot helper source '$Name' was not found. Use a released setup script or the repository checkout."
}

function Write-SetupCopilotPackageSource {
    # Materializes the helper C# source and loader into the per-user package cache.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$PackageRoot)

    [void][System.IO.Directory]::CreateDirectory($PackageRoot)
    foreach ($name in @('CopilotSidecarHelper.cs', 'CopilotMcpBridgeHelper.cs', 'loader.ps1')) {
        $content = Get-SetupCopilotPackageFileContent -Name $name
        $destination = Join-Path $PackageRoot $name
        $needsWrite = $true
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            $existing = [System.IO.File]::ReadAllText($destination)
            $needsWrite = ($existing -cne $content)
        }
        if ($needsWrite) {
            [System.IO.File]::WriteAllText($destination, $content, [System.Text.UTF8Encoding]::new($false))
        }
    }
}

function Format-SetupCopilotDownloadSize {
    # Formats a byte count for the browser download progress notice.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][long]$Bytes)

    if ($Bytes -ge 1073741824) { return ([string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.0} GB', ($Bytes / 1073741824.0))) }
    if ($Bytes -ge 1048576) { return ([string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.0} MB', ($Bytes / 1048576.0))) }
    if ($Bytes -ge 1024) { return ([string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0} KB', ($Bytes / 1024.0))) }
    return "$Bytes B"
}

function Set-SetupCopilotDownloadNotice {
    # Publishes download progress through the existing assistant busy notice without
    # interrupting the synchronous action. Publishing is throttled to avoid flooding
    # browser state updates while a large archive streams.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates the in-memory assistant busy notice during an operator-requested download.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message,
        [switch]$Force
    )

    if ($null -eq $script:SetupCopilotUiState) { return }
    if (-not $script:SetupCopilotUiState.Contains('status') -or [string]$script:SetupCopilotUiState.status -ne 'busy') { return }
    if (-not $script:SetupCopilotUiState.Contains('notice')) { return }
    if (-not $Force -and [string]$script:SetupCopilotUiState.notice -eq $Message) { return }
    $now = [DateTime]::UtcNow
    if (-not $Force -and ($now - $script:SetupCopilotDownloadNoticeAt).TotalMilliseconds -lt 200) { return }
    $script:SetupCopilotUiState.notice = $Message
    $script:SetupCopilotDownloadNoticeAt = $now
    if (Get-Command Publish-SetupWebState -CommandType Function -ErrorAction SilentlyContinue) {
        try { Publish-SetupWebState -Force }
        catch { Write-Verbose "Could not publish Copilot download progress: $($_.Exception.Message)" }
    }
}

function Invoke-SetupCopilotDownload {
    # Streams one pinned download to disk and reports bounded transfer progress. The
    # callback updates the assistant busy notice and browser state while bytes arrive.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$OutFile,
        [Parameter()][int]$TimeoutSeconds = 300,
        [Parameter(Mandatory)][string]$Label
    )

    $request = [System.Net.HttpWebRequest]::Create($Uri)
    $request.Method = 'GET'
    $request.UserAgent = 'ALM4Dataverse-Setup'
    $request.Timeout = [int][Math]::Max(1, $TimeoutSeconds) * 1000
    $request.ReadWriteTimeout = [Math]::Min(([int][Math]::Max(1, $TimeoutSeconds) * 1000), 120000)
    $response = $null
    $network = $null
    $file = $null
    try {
        $response = $request.GetResponse()
        $totalBytes = [long]$response.ContentLength
        $network = $response.GetResponseStream()
        $parent = Split-Path -Parent $OutFile
        if (-not [string]::IsNullOrWhiteSpace($parent)) { [void][System.IO.Directory]::CreateDirectory($parent) }
        $file = [System.IO.File]::Open($OutFile, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        $buffer = New-Object byte[] 131072
        $readBytes = [long]0
        $lastReport = [DateTime]::MinValue
        $labelText = $Label
        $report = {
            param([long]$Bytes, [long]$Total, [switch]$Force)
            $percent = if ($Total -gt 0) { [int][Math]::Min(100, [Math]::Floor(($Bytes * 100.0) / $Total)) } else { -1 }
            $detail = if ($Total -gt 0) {
                '{0}% ({1} of {2})' -f $percent, (Format-SetupCopilotDownloadSize -Bytes $Bytes), (Format-SetupCopilotDownloadSize -Bytes $Total)
            }
            else {
                Format-SetupCopilotDownloadSize -Bytes $Bytes
            }
            Set-SetupCopilotDownloadNotice -Message ("${labelText}: $detail") -Force:$Force
        }
        & $report 0 $totalBytes
        while (($count = $network.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $file.Write($buffer, 0, $count)
            $readBytes += $count
            $now = [DateTime]::UtcNow
            if ((($now - $lastReport).TotalMilliseconds -ge 250) -or ($totalBytes -gt 0 -and $readBytes -ge $totalBytes)) {
                $lastReport = $now
                & $report $readBytes $totalBytes
            }
        }
        & $report $readBytes $totalBytes -Force
    }
    catch {
        if (Test-Path -LiteralPath $OutFile -PathType Leaf) {
            try { Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue } catch { Write-Verbose 'Could not remove a partial Copilot download.' }
        }
        throw
    }
    finally {
        if ($null -ne $file) { try { $file.Dispose() } catch { Write-Verbose 'Could not close the Copilot download file.' } }
        if ($null -ne $network) { try { $network.Dispose() } catch { Write-Verbose 'Could not close the Copilot download stream.' } }
        if ($null -ne $response) { try { $response.Close() } catch { Write-Verbose 'Could not close the Copilot download response.' } }
    }
}

function Install-SetupCopilotManagedSdk {
    # Downloads, checks and extracts the pinned .NET SDK assemblies and the
    # netstandard compile references beside the helper.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$PackageRoot)

    [void][System.IO.Directory]::CreateDirectory($PackageRoot)
    $packages = @(Get-SetupCopilotManagedPackages)
    $pinText = (@($packages | ForEach-Object {
                $packageSubPath = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'SubPath')
                $packageDestination = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Destination')
                "$($_.Id)|$($_.Version)|$($_.Sha256)|$packageSubPath|$packageDestination"
            }) -join "`n")
    $pinHash = Get-SetupCopilotSha256String -Text $pinText
    $marker = Join-Path $PackageRoot '.managed-sdk.sha256'
    if (Test-Path -LiteralPath $marker -PathType Leaf) {
        $stored = (Get-Content -LiteralPath $marker -Raw -ErrorAction SilentlyContinue).Trim()
        if ($stored -eq $pinHash) { return $PackageRoot }
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $packageIndex = 0
    foreach ($package in $packages) {
        $packageIndex++
        $lowerId = ([string]$package.Id).ToLowerInvariant()
        $version = [string]$package.Version
        $url = "https://api.nuget.org/v3-flatcontainer/$lowerId/$version/$lowerId.$version.nupkg"
        $archive = Join-Path $PackageRoot ('.download-' + $lowerId + '.nupkg')
        $extract = Join-Path $PackageRoot ('.extract-' + $lowerId + '-' + [guid]::NewGuid().ToString('n'))
        $label = "Downloading Copilot dependencies ($packageIndex of $($packages.Count)): $($package.Id) $version"
        Set-SetupCopilotDownloadNotice -Message "${label}..." -Force
        try {
            Invoke-SetupCopilotDownload -Uri $url -OutFile $archive -TimeoutSeconds 300 -Label $label
            Set-SetupCopilotDownloadNotice -Message "Verifying and extracting $($package.Id) $version..." -Force
            $actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -ne ([string]$package.Sha256).ToLowerInvariant()) {
                throw "The .NET package '$($package.Id)' failed its SHA-256 check. Expected $($package.Sha256) but found $actual."
            }
            [void][System.IO.Directory]::CreateDirectory($extract)
            [System.IO.Compression.ZipFile]::ExtractToDirectory($archive, $extract)
            $packageSubPath = [string](Get-OptionalObjectPropertyValue -InputObject $package -PropertyName 'SubPath')
            $subPath = if (-not [string]::IsNullOrWhiteSpace($packageSubPath)) { $packageSubPath } else { 'lib/netstandard2.0' }
            $sourceDirectory = Join-Path $extract $subPath
            $dlls = @(Get-ChildItem -LiteralPath $sourceDirectory -Filter '*.dll' -File -ErrorAction SilentlyContinue)
            if ($dlls.Count -eq 0) { throw "The .NET package '$($package.Id)' did not contain $subPath assemblies." }
            $packageDestination = [string](Get-OptionalObjectPropertyValue -InputObject $package -PropertyName 'Destination')
            $destinationDirectory = if (-not [string]::IsNullOrWhiteSpace($packageDestination)) {
                $resolved = Join-Path $PackageRoot $packageDestination
                [void][System.IO.Directory]::CreateDirectory($resolved)
                $resolved
            }
            else {
                $PackageRoot
            }
            foreach ($dll in $dlls) { Copy-Item -LiteralPath $dll.FullName -Destination (Join-Path $destinationDirectory $dll.Name) -Force }
        }
        finally {
            if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue }
            if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
    [System.IO.File]::WriteAllText($marker, $pinHash, [System.Text.UTF8Encoding]::new($false))
    return $PackageRoot
}

function Install-SetupCopilotNativeRuntime {
    # Downloads, checks and extracts the pinned Copilot native runtime for this platform.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$PackageRoot)

    $target = Get-SetupCopilotNativeRuntimeTarget
    $nativeRoot = Join-Path $PackageRoot 'native'
    $platformRoot = Join-Path $nativeRoot ("prebuilds/$($target.Platform)")
    $wrapper = Join-Path $platformRoot ([string]$target.WrapperName)
    $runtimeNode = Join-Path $platformRoot 'runtime.node'
    $marker = Join-Path $nativeRoot '.native-runtime.sha256'
    if ((Test-Path -LiteralPath $wrapper -PathType Leaf) -and (Test-Path -LiteralPath $runtimeNode -PathType Leaf) -and (Test-Path -LiteralPath $marker -PathType Leaf)) {
        $stored = (Get-Content -LiteralPath $marker -Raw -ErrorAction SilentlyContinue).Trim()
        if ($stored -eq [string]$target.Sha256) { return $wrapper }
    }
    if (Test-Path -LiteralPath $nativeRoot) { Remove-Item -LiteralPath $nativeRoot -Recurse -Force }
    [void][System.IO.Directory]::CreateDirectory($nativeRoot)
    $archive = Join-Path $nativeRoot ([string]$target.FileName + '.download')
    try {
        $label = "Downloading the Copilot native runtime $($target.Version) for $($target.Rid)"
        Set-SetupCopilotDownloadNotice -Message "${label}..." -Force
        Invoke-SetupCopilotDownload -Uri ([string]$target.Url) -OutFile $archive -TimeoutSeconds 600 -Label $label
        Set-SetupCopilotDownloadNotice -Message 'Verifying and extracting the Copilot native runtime...' -Force
        $actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne ([string]$target.Sha256).ToLowerInvariant()) {
            throw "The Copilot runtime download failed its SHA-256 check. Expected $($target.Sha256) but found $actual."
        }
        $tar = if ($IsWindows -or $env:OS -eq 'Windows_NT') {
            $systemTar = Join-Path $env:SystemRoot 'System32/tar.exe'
            if (Test-Path -LiteralPath $systemTar -PathType Leaf) { $systemTar } else { 'tar' }
        } else { 'tar' }
        & $tar -xzf $archive --strip-components=1 '--exclude=*/prebuilds/*/copilot-voice' '--exclude=*/prebuilds/*/copilot-voice.*' '--exclude=*/prebuilds/*/copilot-voice-assets.*' '--exclude=*/prebuilds/*/copilot-node' '--exclude=*/prebuilds/*/copilot-node.exe' -C $nativeRoot
        if ($LASTEXITCODE -ne 0) { throw 'Could not extract the Copilot runtime archive.' }
        if (-not (Test-Path -LiteralPath $wrapper -PathType Leaf) -or -not (Test-Path -LiteralPath $runtimeNode -PathType Leaf)) {
            throw 'The Copilot runtime archive was missing its native runtime files.'
        }
        [System.IO.File]::WriteAllText($marker, [string]$target.Sha256, [System.Text.UTF8Encoding]::new($false))
        return $wrapper
    }
    finally {
        if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue }
    }
}

function Get-SetupCopilotRuntime {
    <#
    .SYNOPSIS
        Returns the helper source paths, transport mode and runtime metadata, preparing
        the pinned dependencies on first opt-in.
    .DESCRIPTION
        ALM4DATAVERSE_COPILOT_SIDECAR points at C# helper source for deterministic
        tests and development. ALM4DATAVERSE_COPILOT_DEPENDENCIES optionally supplies
        dependency assemblies, and ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY can supply
        netstandard compile references. Normal users get embedded helper source,
        verified pinned NuGet assemblies, compile references and the pinned native
        Copilot runtime; the source is compiled on first use by Roslyn.
    .OUTPUTS
        OrderedDictionary with PowerShellPath, HostMode, HelperSource, LoaderPath,
        CompiledDirectory, DependencyDirectory, ReferenceDirectory, DefineConstants
        and RuntimePath.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    $powerShellPath = Get-SetupCopilotPowerShellPath
    $hostMode = if ([string]::IsNullOrWhiteSpace($powerShellPath)) { 'in-process' } else { 'process' }

    if ($env:ALM4DATAVERSE_COPILOT_SIDECAR) {
        if (-not (Test-Path -LiteralPath $env:ALM4DATAVERSE_COPILOT_SIDECAR -PathType Leaf)) { throw 'ALM4DATAVERSE_COPILOT_SIDECAR does not point to a file.' }
        $loaderPath = if ($env:ALM4DATAVERSE_COPILOT_LOADER) {
            if (-not (Test-Path -LiteralPath $env:ALM4DATAVERSE_COPILOT_LOADER -PathType Leaf)) { throw 'ALM4DATAVERSE_COPILOT_LOADER does not point to a file.' }
            $env:ALM4DATAVERSE_COPILOT_LOADER
        }
        else {
            Join-Path (Get-SetupCopilotSourceRoot) 'copilot/loader.ps1'
        }
        if (-not (Test-Path -LiteralPath $loaderPath -PathType Leaf)) { throw 'ALM4DATAVERSE_COPILOT_LOADER does not point to a file.' }
        $dependencyDirectory = ''
        if ($env:ALM4DATAVERSE_COPILOT_DEPENDENCIES) {
            if (-not (Test-Path -LiteralPath $env:ALM4DATAVERSE_COPILOT_DEPENDENCIES -PathType Container)) { throw 'ALM4DATAVERSE_COPILOT_DEPENDENCIES does not point to a folder.' }
            $dependencyDirectory = [string]$env:ALM4DATAVERSE_COPILOT_DEPENDENCIES
        }
        $referenceDirectory = ''
        if ($env:ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY) {
            if (-not (Test-Path -LiteralPath $env:ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY -PathType Container)) { throw 'ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY does not point to a folder.' }
            $referenceDirectory = [string]$env:ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY
        }
        $defineConstants = if (-not [string]::IsNullOrWhiteSpace($dependencyDirectory)) { @('COPILOT_SDK') } else { @() }
        return [ordered]@{
            PowerShellPath      = $powerShellPath
            HostMode            = $hostMode
            HelperSource        = [string]$env:ALM4DATAVERSE_COPILOT_SIDECAR
            LoaderPath          = $loaderPath
            CompiledDirectory   = Join-Path (Join-Path (Get-SetupCopilotHomePath) 'runtime') 'helper-sidecar-compiled'
            DependencyDirectory = $dependencyDirectory
            ReferenceDirectory  = $referenceDirectory
            DefineConstants     = $defineConstants
            RuntimePath         = [string]$env:ALM4DATAVERSE_COPILOT_RUNTIME_PATH
        }
    }

    $packageRoot = Get-SetupCopilotPackageRoot
    [void][System.IO.Directory]::CreateDirectory($packageRoot)
    Write-SetupCopilotPackageSource -PackageRoot $packageRoot
    $null = Install-SetupCopilotManagedSdk -PackageRoot $packageRoot
    $runtimePath = Install-SetupCopilotNativeRuntime -PackageRoot $packageRoot
    return [ordered]@{
        PowerShellPath      = $powerShellPath
        HostMode            = $hostMode
        HelperSource        = Join-Path $packageRoot 'CopilotSidecarHelper.cs'
        LoaderPath          = Join-Path $packageRoot 'loader.ps1'
        CompiledDirectory   = Join-Path $packageRoot 'compiled'
        DependencyDirectory = $packageRoot
        ReferenceDirectory  = Join-Path $packageRoot 'compile-refs'
        DefineConstants     = @('COPILOT_SDK')
        RuntimePath         = $runtimePath
    }
}

function Initialize-SetupCopilotHelperHostType {
    # Compiles the small host-side bridge that owns a collectible helper runtime and
    # never hands helper-defined types back to PowerShell script call sites.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Loads the fixed host bridge type used by the in-process helper fallback.')]
    [CmdletBinding()]
    param()

    if ('Alm4DataverseCopilotHelperHost' -as [type]) { return }
    Add-Type -Language CSharp -ErrorAction Stop -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;

public sealed class Alm4DataverseCopilotHelperHost
{
    private object loadContext;
    private Assembly assembly;
    private object runtime;
    private Type runtimeType;
    private WeakReference contextReference;

    public object LoadContext
    {
        get { return loadContext; }
    }

    public bool LoadContextAlive
    {
        get { return contextReference != null && contextReference.IsAlive; }
    }

    public bool IsRunning
    {
        get
        {
            if (runtime == null || runtimeType == null) { return false; }
            try
            {
                PropertyInfo property = runtimeType.GetProperty("IsRunning", BindingFlags.Public | BindingFlags.Instance);
                object value = property != null ? property.GetValue(runtime, null) : null;
                return value is bool && (bool)value;
            }
            catch
            {
                return false;
            }
        }
    }

    public string FailureMessage
    {
        get
        {
            if (runtime == null || runtimeType == null) { return ""; }
            try
            {
                PropertyInfo property = runtimeType.GetProperty("FailureMessage", BindingFlags.Public | BindingFlags.Instance);
                object value = property != null ? property.GetValue(runtime, null) : null;
                return value == null ? "" : Convert.ToString(value);
            }
            catch
            {
                return "";
            }
        }
    }

    public int Port
    {
        get
        {
            if (runtime == null || runtimeType == null) { return 0; }
            PropertyInfo property = runtimeType.GetProperty("Port", BindingFlags.Public | BindingFlags.Instance);
            object value = property != null ? property.GetValue(runtime, null) : null;
            return value is int ? (int)value : 0;
        }
    }

    public void Load(string helperPath, string dependencyDirectory, string contextName)
    {
        string resolvedHelper = Path.GetFullPath(helperPath);
        Type alcType = Type.GetType("System.Runtime.Loader.AssemblyLoadContext, System.Runtime.Loader", false);
        if (alcType == null)
        {
            alcType = Type.GetType("System.Runtime.Loader.AssemblyLoadContext", false);
        }
        if (alcType == null)
        {
            assembly = Assembly.LoadFrom(resolvedHelper);
            return;
        }
        ConstructorInfo constructor = alcType.GetConstructor(new Type[] { typeof(string), typeof(bool) });
        MethodInfo loadFrom = alcType.GetMethod("LoadFromAssemblyPath", new Type[] { typeof(string) });
        if (constructor == null || loadFrom == null)
        {
            throw new InvalidOperationException("The collectible helper load context is unavailable.");
        }
        object context = constructor.Invoke(new object[] { contextName, true });
        try
        {
            if (!string.IsNullOrEmpty(dependencyDirectory) && Directory.Exists(dependencyDirectory))
            {
                foreach (string dependency in Directory.GetFiles(dependencyDirectory, "*.dll"))
                {
                    if (string.Equals(Path.GetFullPath(dependency), resolvedHelper, StringComparison.OrdinalIgnoreCase)) { continue; }
                    try { loadFrom.Invoke(context, new object[] { dependency }); } catch { }
                }
            }
            assembly = (Assembly)loadFrom.Invoke(context, new object[] { resolvedHelper });
            loadContext = context;
            contextReference = new WeakReference(context);
        }
        catch
        {
            try
            {
                MethodInfo unload = alcType.GetMethod("Unload", Type.EmptyTypes);
                if (unload != null) { unload.Invoke(context, null); }
            }
            catch { }
            throw;
        }
    }

    public void StartSidecar(Dictionary<string, string> environment)
    {
        if (assembly == null) { throw new InvalidOperationException("The Copilot helper was not loaded."); }
        Type type = assembly.GetType("Alm4Dataverse.Copilot.SidecarRuntime", true);
        ConstructorInfo constructor = type.GetConstructor(new Type[] { typeof(Dictionary<string, string>) });
        if (constructor == null) { throw new InvalidOperationException("The Copilot sidecar runtime could not be created."); }
        runtimeType = type;
        runtime = constructor.Invoke(new object[] { environment });
        InvokeRuntime("Start", Type.EmptyTypes, null);
    }

    public void StartMcp(string[] args, string httpToken, string bridgeToken)
    {
        if (assembly == null) { throw new InvalidOperationException("The MCP helper was not loaded."); }
        Type type = assembly.GetType("Alm4Dataverse.Copilot.McpBridgeEntry+McpBridgeRuntime", true);
        runtimeType = type;
        runtime = Activator.CreateInstance(type);
        InvokeRuntime("Start", new Type[] { typeof(string[]), typeof(string), typeof(string) }, new object[] { args, httpToken, bridgeToken });
    }

    public void WriteLine(string line)
    {
        InvokeRuntime("WriteLine", new Type[] { typeof(string) }, new object[] { line });
    }

    public string ReadLine(int timeoutMilliseconds)
    {
        object result = InvokeRuntime("ReadLine", new Type[] { typeof(int) }, new object[] { timeoutMilliseconds });
        return result == null ? null : Convert.ToString(result);
    }

    public void StopAndUnload()
    {
        object currentRuntime = runtime;
        Type currentType = runtimeType;
        runtime = null;
        runtimeType = null;
        assembly = null;
        if (currentRuntime != null && currentType != null)
        {
            try
            {
                MethodInfo stop = currentType.GetMethod("Stop", BindingFlags.Public | BindingFlags.Instance, null, Type.EmptyTypes, null);
                if (stop != null) { stop.Invoke(currentRuntime, null); }
            }
            catch { }
            try
            {
                MethodInfo dispose = currentType.GetMethod("Dispose", BindingFlags.Public | BindingFlags.Instance, null, Type.EmptyTypes, null);
                if (dispose != null) { dispose.Invoke(currentRuntime, null); }
            }
            catch { }
        }
        currentRuntime = null;
        currentType = null;
        object currentContext = loadContext;
        loadContext = null;
        if (currentContext != null)
        {
            try
            {
                MethodInfo unload = currentContext.GetType().GetMethod("Unload", BindingFlags.Public | BindingFlags.Instance, null, Type.EmptyTypes, null);
                if (unload != null) { unload.Invoke(currentContext, null); }
            }
            catch { }
        }
    }

    private object InvokeRuntime(string methodName, Type[] parameterTypes, object[] arguments)
    {
        object currentRuntime = runtime;
        Type currentType = runtimeType;
        if (currentRuntime == null || currentType == null)
        {
            throw new InvalidOperationException("The Copilot assistant stopped unexpectedly.");
        }
        MethodInfo method = currentType.GetMethod(methodName, BindingFlags.Public | BindingFlags.Instance, null, parameterTypes, null);
        if (method == null)
        {
            throw new InvalidOperationException("The Copilot helper method is unavailable: " + methodName);
        }
        try
        {
            return method.Invoke(currentRuntime, arguments);
        }
        catch (TargetInvocationException error)
        {
            if (error.InnerException != null) { throw error.InnerException; }
            throw;
        }
    }
}
'@
}

function New-SetupCopilotHelperHost {
    # Creates a fresh host bridge and returns it as a PowerShell-friendly object.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory host bridge for the current setup session.')]
    [CmdletBinding()]
    [OutputType([object])]
    param()

    Initialize-SetupCopilotHelperHostType
    return (New-Object -TypeName 'Alm4DataverseCopilotHelperHost')
}

function New-SetupCopilotTransport {
    # Creates a uniform transport wrapper for a child PowerShell process or an
    # in-process helper runtime owned by the host bridge in a collectible load context.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory transport wrapper without changing host state.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateSet('process', 'in-process')][string]$Kind,
        [AllowNull()][System.Diagnostics.Process]$Process = $null,
        [AllowNull()][object]$HelperHost = $null,
        [AllowNull()][object]$LoadContext = $null,
        [AllowEmptyString()][string]$HelperPath = '',
        [bool]$RestoreCopilotCliPath = $false,
        [AllowNull()][AllowEmptyString()][string]$PreviousCopilotCliPath = $null
    )

    $transport = [pscustomobject]@{
        Kind                     = $Kind
        Process                  = $Process
        Host                     = $HelperHost
        Runtime                  = $HelperHost
        LoadContext              = $LoadContext
        HelperPath               = $HelperPath
        RestoreCopilotCliPath    = $RestoreCopilotCliPath
        PreviousCopilotCliPath   = $PreviousCopilotCliPath
    }
    $transport | Add-Member -MemberType ScriptProperty -Name HasExited -Value {
        if ($this.Kind -eq 'process') {
            if ($null -eq $this.Process) { return $true }
            try { return [bool]$this.Process.HasExited } catch { return $true }
        }
        if ($null -eq $this.Host) { return $true }
        try { return (-not [bool]$this.Host.IsRunning) } catch { return $true }
    }
    return $transport
}

function Write-SetupCopilotSidecarLine {
    # Sends one JSON-lines message to either transport kind.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Transport,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Line
    )

    if ($Transport -is [System.Diagnostics.Process]) {
        $Transport.StandardInput.WriteLine($Line)
        $Transport.StandardInput.Flush()
        return
    }
    if ($Transport.Kind -eq 'process') {
        if ($null -eq $Transport.Process) { throw 'The Copilot assistant stopped unexpectedly.' }
        $Transport.Process.StandardInput.WriteLine($Line)
        $Transport.Process.StandardInput.Flush()
        return
    }
    if ($null -eq $Transport.Host) { throw 'The Copilot assistant stopped unexpectedly.' }
    try {
        $Transport.Host.WriteLine($Line)
    }
    catch {
        throw $_.Exception.GetBaseException().Message
    }
}

function Write-SetupCopilotSidecarObject {
    # Serializes one protocol object and sends it to the sidecar transport.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Transport,
        [Parameter(Mandatory)][object]$Message
    )

    Write-SetupCopilotSidecarLine -Transport $Transport -Line (ConvertTo-Json -InputObject $Message -Depth 32 -Compress)
}

function Get-SetupCopilotTransportErrorText {
    # Reads any captured stderr text or in-process runtime failure for diagnostics.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Transport)

    if ($Transport -is [System.Diagnostics.Process]) {
        try { return [string]$Transport.StandardError.ReadToEnd() } catch { return '' }
    }
    if ($Transport.Kind -eq 'process') {
        if ($null -eq $Transport.Process) { return '' }
        try { return [string]$Transport.Process.StandardError.ReadToEnd() } catch { return '' }
    }
    if ($null -ne $Transport.Host) {
        try { return [string]$Transport.Host.FailureMessage } catch { return '' }
    }
    return ''
}

function Invoke-SetupCopilotSidecarAuthRequest {
    # Sends one device-auth protocol request and waits for its matching response.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)][ValidateSet('auth-begin', 'auth-poll', 'auth-cancel')][string]$Type)

    if ($Type -eq 'auth-cancel' -and ($null -eq $script:SetupCopilotSidecarProcess -or $script:SetupCopilotSidecarProcess.HasExited)) {
        return [ordered]@{ state = 'cancelled' }
    }
    $process = Start-SetupCopilotSidecar
    if ($script:SetupCopilotSidecarNeedsHandshake) {
        $authenticated = Initialize-SetupCopilotSidecarHandshake -Process $process
        $script:SetupCopilotSidecarNeedsHandshake = $false
        if ($authenticated -and $Type -ne 'auth-cancel') {
            return [ordered]@{ state = 'authenticated' }
        }
    }
    $requestId = [guid]::NewGuid().ToString('n')
    $request = [ordered]@{ type = $Type; requestId = $requestId }
    Write-SetupCopilotSidecarObject -Transport $process -Message $request
    $deadline = [DateTime]::UtcNow.AddSeconds(45)
    while ($true) {
        if ([DateTime]::UtcNow -ge $deadline) { throw 'The Copilot assistant did not answer the sign-in request in time.' }
        $remaining = [int][Math]::Max(1000, ($deadline - [DateTime]::UtcNow).TotalMilliseconds)
        $message = Read-SetupCopilotSidecarMessage -Process $process -TimeoutMilliseconds $remaining
        if ($null -eq $message) { continue }
        $messageType = [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'type')
        if ($messageType -eq 'status') {
            Set-SetupCopilotSidecarStatus -Message $message
            continue
        }
        $eventRequestId = [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'requestId')
        if ($eventRequestId -ne $requestId) { continue }
        if ($messageType -eq 'error') {
            return [ordered]@{ state = 'error'; message = [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'message') }
        }
        if ($messageType -eq 'auth') {
            return [ordered]@{
                state           = [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'state')
                userCode        = [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'userCode')
                verificationUri = [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'verificationUri')
                expiresIn       = [int](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'expiresIn')
                message         = [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'message')
            }
        }
    }
}

function Start-SetupCopilotDeviceFlow {
    <#
    .SYNOPSIS
        Starts GitHub device-code sign-in and returns the resulting state.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts the per-session GitHub device-code flow after operator opt-in.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    try {
        $response = Invoke-SetupCopilotSidecarAuthRequest -Type 'auth-begin'
    }
    catch {
        return [ordered]@{ state = 'error'; message = $_.Exception.Message }
    }
    if ($response.state -eq 'device-code') {
        $script:SetupCopilotDeviceFlowPending = $true
    }
    return $response
}

function Update-SetupCopilotDeviceFlow {
    <#
    .SYNOPSIS
        Polls an active device-code flow and publishes the next visible state.
    .DESCRIPTION
        Called while the host waits for browser actions. Completion changes the UI to
        ready; cancellation or failure returns to the sign-in prompt.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Polls the per-session device-code flow and updates in-memory browser state.')]
    [CmdletBinding()]
    param()

    if (-not $script:SetupCopilotDeviceFlowPending) { return }
    try {
        $response = Invoke-SetupCopilotSidecarAuthRequest -Type 'auth-poll'
    }
    catch {
        $script:SetupCopilotDeviceFlowPending = $false
        Set-SetupCopilotUiState -Status 'needs-sign-in' -Notice $_.Exception.Message -ClearDeviceCode
        Publish-SetupWebState -Force
        return
    }

    switch ($response.state) {
        'device-code' {
            $current = Get-SetupCopilotUiState
            if ($current.status -ne 'device-code' -or [string]$current.deviceCode -ne [string]$response.userCode) {
                Set-SetupCopilotUiState -Status 'device-code' -DeviceCode $response.userCode -VerificationUri $response.verificationUri -Notice '' -RuntimeReady $true
                Publish-SetupWebState -Force
            }
        }
        'completed' {
            $script:SetupCopilotDeviceFlowPending = $false
            Update-SetupCopilotModelList
            Set-SetupCopilotUiState -Status 'ready' -RuntimeReady $true -ClearDeviceCode -Notice '' -ClearPlan
            Publish-SetupWebState -Force
        }
        'authenticated' {
            $script:SetupCopilotDeviceFlowPending = $false
            Update-SetupCopilotModelList
            Set-SetupCopilotUiState -Status 'ready' -RuntimeReady $true -ClearDeviceCode -Notice '' -ClearPlan
            Publish-SetupWebState -Force
        }
        default {
            $script:SetupCopilotDeviceFlowPending = $false
            $message = if ([string]::IsNullOrWhiteSpace([string]$response.message)) { 'GitHub sign-in did not complete. Choose Sign in with GitHub to try again.' } else { [string]$response.message }
            Set-SetupCopilotUiState -Status 'needs-sign-in' -Notice $message -ClearDeviceCode
            Publish-SetupWebState -Force
        }
    }
}

function Stop-SetupCopilotDeviceFlow {
    # Cancels the active device-code flow and returns the panel to its sign-in prompt.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Cancels the per-session device-code flow when the operator leaves sign-in.')]
    [CmdletBinding()]
    param()

    if ($script:SetupCopilotDeviceFlowPending) {
        try { $null = Invoke-SetupCopilotSidecarAuthRequest -Type 'auth-cancel' } catch { Write-Verbose 'Device-code flow cancellation did not reach the sidecar.' }
    }
    $script:SetupCopilotDeviceFlowPending = $false
}

function Stop-SetupCopilotSidecar {
    <#
    .SYNOPSIS
        Closes the session sidecar, terminating a child process or stopping the
        in-process runtime and releasing its collectible load context.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Closes the per-session helper during normal host cleanup.')]
    [CmdletBinding()]
    param()

    $process = $script:SetupCopilotSidecarProcess
    $script:SetupCopilotSidecarProcess = $null
    $script:SetupCopilotSidecarStatus = $null
    $script:SetupCopilotSidecarNeedsHandshake = $false
    $script:SetupCopilotDeviceFlowPending = $false
    if ($null -eq $process) { return }

    if ($process -is [System.Diagnostics.Process]) {
        try {
            if (-not $process.HasExited) {
                try { $process.StandardInput.WriteLine('{"type":"shutdown"}'); $process.StandardInput.Flush() } catch { Write-Verbose 'The Copilot sidecar input was already closed.' }
                if (-not $process.WaitForExit(1500)) { $process.Kill() }
            }
        }
        catch { Write-Verbose 'The Copilot sidecar had already exited while closing.' }
        finally {
            try { $process.Dispose() } catch { Write-Verbose 'The Copilot sidecar process handle was already disposed.' }
        }
        return
    }

    if ($process.Kind -eq 'process') {
        $child = $process.Process
        if ($null -ne $child) {
            try {
                if (-not $child.HasExited) {
                    try { $child.StandardInput.WriteLine('{"type":"shutdown"}'); $child.StandardInput.Flush() } catch { Write-Verbose 'The Copilot sidecar input was already closed.' }
                    if (-not $child.WaitForExit(1500)) { $child.Kill() }
                }
            }
            catch { Write-Verbose 'The Copilot sidecar had already exited while closing.' }
            finally {
                try { $child.Dispose() } catch { Write-Verbose 'The Copilot sidecar process handle was already disposed.' }
            }
            $process.Process = $null
        }
        return
    }

    $helperHost = $process.Host
    try {
        if ($null -ne $helperHost) {
            try { $helperHost.StopAndUnload() } catch { Write-Verbose 'The in-process Copilot helper had already stopped.' }
        }
    }
    finally {
        if ($process.RestoreCopilotCliPath) {
            try { [System.Environment]::SetEnvironmentVariable('COPILOT_CLI_PATH', $process.PreviousCopilotCliPath) } catch { Write-Verbose 'Could not restore COPILOT_CLI_PATH after stopping the in-process Copilot helper.' }
        }
        $process.Host = $null
        $process.Runtime = $null
        $process.LoadContext = $null
        # Clear every local strong reference before collecting so the collectible
        # load context can unload instead of being kept alive by this frame.
        $helperHost = $null
        $process = $null
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }
}

function Get-SetupCopilotLoaderArguments {
    # Builds the loader command line for a helper entry point in the child PowerShell runtime.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The function returns the list of command-line arguments for the helper loader.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Runtime,
        [Parameter(Mandatory)][string]$EntryType,
        [Parameter(Mandatory)][string]$EntryMethod
    )

    $quote = { param($value) '"' + ([string]$value).Replace('"', '\"') + '"' }
    $arguments = [System.Collections.Generic.List[string]]::new()
    foreach ($item in @('-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (& $quote ([string]$Runtime.LoaderPath)), '-HelperSource', (& $quote ([string]$Runtime.HelperSource)), '-EntryType', (& $quote $EntryType), '-EntryMethod', (& $quote $EntryMethod), '-CompiledDirectory', (& $quote ([string]$Runtime.CompiledDirectory)))) {
        $arguments.Add($item)
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Runtime.DependencyDirectory)) {
        $arguments.Add('-DependencyDirectory')
        $arguments.Add((& $quote ([string]$Runtime.DependencyDirectory)))
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Runtime.ReferenceDirectory)) {
        $arguments.Add('-ReferenceDirectory')
        $arguments.Add((& $quote ([string]$Runtime.ReferenceDirectory)))
    }
    $defines = @($Runtime.DefineConstants | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    if ($defines.Count -gt 0) {
        $arguments.Add('-DefineConstants')
        $arguments.Add((& $quote ($defines -join ',')))
    }
    return ($arguments -join ' ')
}

function Start-SetupCopilotSidecarInProcess {
    # Loads the compiled sidecar helper inside the current PowerShell SDK host. This
    # path is used only when no child PowerShell executable is available.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts the per-session helper on a background thread after operator opt-in.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Runtime)

    $helperHost = $null
    $previousCliPath = $null
    $restoreCliPath = $false
    try {
        . ([string]$Runtime.LoaderPath)
        $compiledPath = Compile-SetupCopilotLoaderHelper `
            -SourcePath ([string]$Runtime.HelperSource) `
            -CompiledDirectory ([string]$Runtime.CompiledDirectory) `
            -DependencyDirectory ([string]$Runtime.DependencyDirectory) `
            -ReferenceDirectory ([string]$Runtime.ReferenceDirectory) `
            -DefineConstants @($Runtime.DefineConstants)
        $helperHost = New-SetupCopilotHelperHost
        $helperHost.Load($compiledPath, [string]$Runtime.DependencyDirectory, ('alm4d-copilot-' + [guid]::NewGuid().ToString('n')))

        $overrides = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $overrides['ALM4DATAVERSE_COPILOT_SOURCE'] = Get-SetupCopilotModelSource
        $overrides['ALM4DATAVERSE_COPILOT_HOME'] = Get-SetupCopilotHomePath
        $byokConfig = Get-SetupCopilotByokEffectiveConfig
        $byokVariables = [ordered]@{
            ALM4DATAVERSE_BYOK_BASE_URL          = [string]$byokConfig.BaseUrl
            ALM4DATAVERSE_BYOK_MODEL             = [string]$byokConfig.Model
            ALM4DATAVERSE_BYOK_API_KEY           = [string]$byokConfig.ApiKey
            ALM4DATAVERSE_BYOK_API_KEY_COMMAND   = [string]$byokConfig.ApiKeyCommand
            ALM4DATAVERSE_BYOK_TYPE              = [string]$byokConfig.Type
            ALM4DATAVERSE_BYOK_PROVIDER          = [string]$byokConfig.Provider
            ALM4DATAVERSE_BYOK_WIRE_API          = [string]$byokConfig.WireApi
            ALM4DATAVERSE_BYOK_AZURE_API_VERSION = [string]$byokConfig.AzureApiVersion
        }
        foreach ($variable in $byokVariables.Keys) {
            $overrides[$variable] = [string]$byokVariables[$variable]
        }

        if (-not [string]::IsNullOrWhiteSpace([string]$Runtime.RuntimePath)) {
            $previousCliPath = [System.Environment]::GetEnvironmentVariable('COPILOT_CLI_PATH')
            [System.Environment]::SetEnvironmentVariable('COPILOT_CLI_PATH', [string]$Runtime.RuntimePath)
            $restoreCliPath = $true
        }

        $helperHost.StartSidecar($overrides)
        $transport = New-SetupCopilotTransport -Kind 'in-process' -HelperHost $helperHost -LoadContext $helperHost.LoadContext -HelperPath ([string]$Runtime.HelperSource) -RestoreCopilotCliPath $restoreCliPath -PreviousCopilotCliPath $previousCliPath
        $helperHost = $null
        return $transport
    }
    catch {
        if ($restoreCliPath) {
            try { [System.Environment]::SetEnvironmentVariable('COPILOT_CLI_PATH', $previousCliPath) } catch { Write-Verbose 'Could not restore COPILOT_CLI_PATH after a helper start failure.' }
        }
        if ($null -ne $helperHost) {
            try { $helperHost.StopAndUnload() } catch { Write-Verbose 'The failed helper host could not be unloaded.' }
            $helperHost = $null
        }
        throw
    }
}

function Start-SetupCopilotSidecar {
    <#
    .SYNOPSIS
        Starts the optional sidecar helper when it is not already running.
    .OUTPUTS
        Transport wrapper for the running sidecar process or in-process runtime.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts the per-session helper after operator opt-in.')]
    [CmdletBinding()]
    [OutputType([object])]
    param()

    $existing = $script:SetupCopilotSidecarProcess
    if ($null -ne $existing -and -not $existing.HasExited) { return $existing }
    Stop-SetupCopilotSidecar
    $runtime = Get-SetupCopilotRuntime

    if ([string]$runtime.HostMode -eq 'in-process') {
        $transport = Start-SetupCopilotSidecarInProcess -Runtime $runtime
        $script:SetupCopilotSidecarProcess = $transport
        $script:SetupCopilotSidecarStatus = $null
        $script:SetupCopilotSidecarNeedsHandshake = $true
        return $transport
    }

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = [string]$runtime.PowerShellPath
    $startInfo.Arguments = Get-SetupCopilotLoaderArguments -Runtime $runtime -EntryType 'Alm4Dataverse.Copilot.SidecarProgram' -EntryMethod 'RunSidecar'
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.WorkingDirectory = [System.IO.Path]::GetTempPath()
    if (-not [string]::IsNullOrWhiteSpace([string]$runtime.RuntimePath)) {
        $startInfo.EnvironmentVariables['COPILOT_CLI_PATH'] = [string]$runtime.RuntimePath
    }
    $startInfo.EnvironmentVariables['ALM4DATAVERSE_COPILOT_SOURCE'] = Get-SetupCopilotModelSource
    $startInfo.EnvironmentVariables['ALM4DATAVERSE_COPILOT_HELPER_ARGS'] = '[]'
    if ((Get-SetupCopilotModelSource) -eq 'byok') {
        $byokConfig = Get-SetupCopilotByokEffectiveConfig
        $byokVariables = [ordered]@{
            ALM4DATAVERSE_BYOK_BASE_URL        = [string]$byokConfig.BaseUrl
            ALM4DATAVERSE_BYOK_MODEL           = [string]$byokConfig.Model
            ALM4DATAVERSE_BYOK_API_KEY         = [string]$byokConfig.ApiKey
            ALM4DATAVERSE_BYOK_API_KEY_COMMAND = [string]$byokConfig.ApiKeyCommand
            ALM4DATAVERSE_BYOK_TYPE            = [string]$byokConfig.Type
            ALM4DATAVERSE_BYOK_PROVIDER        = [string]$byokConfig.Provider
            ALM4DATAVERSE_BYOK_WIRE_API        = [string]$byokConfig.WireApi
            ALM4DATAVERSE_BYOK_AZURE_API_VERSION = [string]$byokConfig.AzureApiVersion
        }
        foreach ($variable in $byokVariables.Keys) {
            if ([string]::IsNullOrWhiteSpace($byokVariables[$variable])) {
                [void]$startInfo.EnvironmentVariables.Remove($variable)
            }
            else {
                $startInfo.EnvironmentVariables[$variable] = [string]$byokVariables[$variable]
            }
        }
    }
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    [void]$process.Start()
    $transport = New-SetupCopilotTransport -Kind 'process' -Process $process -HelperPath ([string]$runtime.HelperSource)
    $script:SetupCopilotSidecarProcess = $transport
    $script:SetupCopilotSidecarStatus = $null
    $script:SetupCopilotSidecarNeedsHandshake = $true
    return $transport
}

function Read-SetupCopilotSidecarMessage {
    # Reads one JSON-lines message from the sidecar with a bounded wait.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Process,
        [Parameter(Mandatory)][int]$TimeoutMilliseconds
    )

    $childProcess = $null
    if ($Process -is [System.Diagnostics.Process]) {
        $childProcess = $Process
    }
    elseif ($Process.Kind -eq 'process') {
        $childProcess = $Process.Process
    }
    if ($null -ne $childProcess) {
        if ($childProcess.HasExited) {
            $stderr = ''
            try { $stderr = $childProcess.StandardError.ReadToEnd() } catch { Write-Verbose 'Could not read the Copilot sidecar error output.' }
            throw "The Copilot assistant stopped unexpectedly. $($stderr.Trim())"
        }
        $task = $childProcess.StandardOutput.ReadLineAsync()
        if (-not $task.Wait($TimeoutMilliseconds)) {
            throw 'The Copilot assistant took too long to respond.'
        }
        $line = $task.Result
        if ($null -eq $line) {
            $stderr = ''
            try { $stderr = $childProcess.StandardError.ReadToEnd() } catch { Write-Verbose 'Could not read the Copilot sidecar error output.' }
            throw "The Copilot assistant stopped unexpectedly. $($stderr.Trim())"
        }
        if ([string]::IsNullOrWhiteSpace($line)) { return $null }
        return ($line | ConvertFrom-Json)
    }

    $helperHost = $Process.Host
    if ($null -eq $helperHost) { throw 'The Copilot assistant stopped unexpectedly.' }
    try {
        $line = $helperHost.ReadLine($TimeoutMilliseconds)
    }
    catch {
        throw $_.Exception.GetBaseException().Message
    }
    if ($null -eq $line) {
        $running = $false
        try { $running = [bool]$helperHost.IsRunning } catch { $running = $false }
        if (-not $running) {
            $failure = ''
            try { $failure = [string]$helperHost.FailureMessage } catch { $failure = '' }
            if (-not [string]::IsNullOrWhiteSpace($failure)) {
                throw ('The Copilot assistant stopped unexpectedly. ' + $failure)
            }
            throw 'The Copilot assistant stopped unexpectedly.'
        }
        return $null
    }
    if ([string]::IsNullOrWhiteSpace($line)) { return $null }
    return ($line | ConvertFrom-Json)
}

function Get-SetupCopilotModelSource {
    <#
    .SYNOPSIS
        Resolves the active model source: copilot, or BYOK for an operator-configured endpoint.
    .DESCRIPTION
        An explicit browser choice wins. Otherwise an operator-configured environment
        endpoint selects BYOK, preserving the headless environment configuration path.
    .OUTPUTS
        'copilot' or 'byok'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    Initialize-SetupCopilotSavedPreference
    if ($script:SetupCopilotModelSource -in @('copilot', 'byok')) {
        return [string]$script:SetupCopilotModelSource
    }
    if ((Get-SetupCopilotByokStatus).Configured) { return 'byok' }
    return 'copilot'
}

function Get-SetupCopilotByokEnvironmentConfig {
    # Internal view of environment-provided BYOK settings. Never return this object to the browser.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    return [ordered]@{
        BaseUrl        = [string][Environment]::GetEnvironmentVariable('ALM4DATAVERSE_BYOK_BASE_URL')
        Model          = [string][Environment]::GetEnvironmentVariable('ALM4DATAVERSE_BYOK_MODEL')
        ApiKey         = [string][Environment]::GetEnvironmentVariable('ALM4DATAVERSE_BYOK_API_KEY')
        ApiKeyCommand  = [string][Environment]::GetEnvironmentVariable('ALM4DATAVERSE_BYOK_API_KEY_COMMAND')
        Type           = if ([string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable('ALM4DATAVERSE_BYOK_TYPE'))) { 'openai' } else { [string][Environment]::GetEnvironmentVariable('ALM4DATAVERSE_BYOK_TYPE') }
        Provider       = if ([string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable('ALM4DATAVERSE_BYOK_PROVIDER'))) { 'byok' } else { [string][Environment]::GetEnvironmentVariable('ALM4DATAVERSE_BYOK_PROVIDER') }
        WireApi        = [string][Environment]::GetEnvironmentVariable('ALM4DATAVERSE_BYOK_WIRE_API')
        AzureApiVersion = [string][Environment]::GetEnvironmentVariable('ALM4DATAVERSE_BYOK_AZURE_API_VERSION')
    }
}

function Get-SetupCopilotByokEffectiveConfig {
    # Merges operator-entered details over environment defaults. The API key remains internal.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    Initialize-SetupCopilotSavedPreference
    $envConfig = Get-SetupCopilotByokEnvironmentConfig
    $override = $script:SetupCopilotByokOverride
    if ($null -eq $override) {
        return $envConfig
    }
    $pick = {
        param($name)
        $value = [string](Get-OptionalObjectPropertyValue -InputObject $override -PropertyName $name)
        if ([string]::IsNullOrWhiteSpace($value)) {
            return [string]$envConfig[$name]
        }
        return $value
    }
    return [ordered]@{
        BaseUrl         = [string](& $pick 'BaseUrl')
        Model           = [string](& $pick 'Model')
        ApiKey          = [string](& $pick 'ApiKey')
        ApiKeyCommand   = [string](& $pick 'ApiKeyCommand')
        Type            = [string](& $pick 'Type')
        Provider        = [string](& $pick 'Provider')
        WireApi         = [string](& $pick 'WireApi')
        AzureApiVersion = [string](& $pick 'AzureApiVersion')
    }
}

function Get-SetupCopilotByokStatus {
    <#
    .SYNOPSIS
        Describes operator or UI-entered BYOK configuration without exposing credentials.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    $config = Get-SetupCopilotByokEffectiveConfig
    $baseUrl = [string]$config.BaseUrl
    $model = [string]$config.Model
    $hostName = ''
    $validUrl = $false
    if (-not [string]::IsNullOrWhiteSpace($baseUrl)) {
        try {
            $uri = [uri]$baseUrl
            if (-not [string]::IsNullOrWhiteSpace($uri.UserInfo)) {
                # Never return or display credentials embedded in an environment endpoint URL.
                $baseUrl = ''
            }
            else {
                $validUrl = ($uri.Scheme -in @('http', 'https')) -and -not [string]::IsNullOrWhiteSpace($uri.Host)
                $hostName = $uri.Authority
            }
        }
        catch { $validUrl = $false }
    }
    return [ordered]@{
        Configured = ($validUrl -and -not [string]::IsNullOrWhiteSpace($model))
        Host       = $hostName
        Model      = $model
        BaseUrl    = $baseUrl
        Type       = [string]$config.Type
        HasKey     = (-not [string]::IsNullOrWhiteSpace([string]$config.ApiKey)) -or (-not [string]::IsNullOrWhiteSpace([string]$config.ApiKeyCommand))
    }
}

function Get-SetupCopilotMcpHandshakePath {
    # The MCP bridge reads the same launcher handshake written by the setup host.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $webHost = Get-Variable -Name 'SetupWebHost' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    $workingDirectory = if ($null -ne $webHost -and -not [string]::IsNullOrWhiteSpace([string]$webHost.StateDirectory)) {
        [string]$webHost.StateDirectory
    }
    else {
        Join-Path (Get-Location).Path '.alm4dataverse'
    }
    return (Join-Path $workingDirectory 'setup-host.json')
}

function Get-SetupCopilotMcpRuntime {
    <#
    .SYNOPSIS
        Prepares the loopback HTTP MCP bridge helper for the operator's own assistant.
    .DESCRIPTION
        Does not install the Copilot SDK, compile references or native runtime. The
        bridge is a self-contained C# helper that talks only to the existing
        authenticated setup host handshake; its source is compiled on first start.
    .OUTPUTS
        OrderedDictionary with PowerShellPath, HostMode, HelperSource, LoaderPath,
        CompiledDirectory, DependencyDirectory, ReferenceDirectory, DefineConstants
        and HandshakePath.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    $powerShellPath = Get-SetupCopilotPowerShellPath
    $hostMode = if ([string]::IsNullOrWhiteSpace($powerShellPath)) { 'in-process' } else { 'process' }

    if ($env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE) {
        if (-not (Test-Path -LiteralPath $env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE -PathType Leaf)) {
            throw 'ALM4DATAVERSE_COPILOT_MCP_BRIDGE does not point to a file.'
        }
        $loaderPath = if ($env:ALM4DATAVERSE_COPILOT_MCP_LOADER) {
            if (-not (Test-Path -LiteralPath $env:ALM4DATAVERSE_COPILOT_MCP_LOADER -PathType Leaf)) { throw 'ALM4DATAVERSE_COPILOT_MCP_LOADER does not point to a file.' }
            $env:ALM4DATAVERSE_COPILOT_MCP_LOADER
        }
        elseif ($env:ALM4DATAVERSE_COPILOT_LOADER) {
            if (-not (Test-Path -LiteralPath $env:ALM4DATAVERSE_COPILOT_LOADER -PathType Leaf)) { throw 'ALM4DATAVERSE_COPILOT_LOADER does not point to a file.' }
            $env:ALM4DATAVERSE_COPILOT_LOADER
        }
        else {
            Join-Path (Get-SetupCopilotSourceRoot) 'copilot/loader.ps1'
        }
        if (-not (Test-Path -LiteralPath $loaderPath -PathType Leaf)) { throw 'The MCP bridge loader is missing.' }
        return [ordered]@{
            PowerShellPath      = $powerShellPath
            HostMode            = $hostMode
            HelperSource        = [string]$env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE
            LoaderPath          = $loaderPath
            CompiledDirectory   = Join-Path (Join-Path (Get-SetupCopilotHomePath) 'runtime') 'helper-mcp-compiled'
            DependencyDirectory = ''
            ReferenceDirectory  = ''
            DefineConstants     = @()
            HandshakePath       = Get-SetupCopilotMcpHandshakePath
        }
    }

    $packageRoot = Get-SetupCopilotMcpPackageRoot
    [void][System.IO.Directory]::CreateDirectory($packageRoot)
    Write-SetupCopilotPackageSource -PackageRoot $packageRoot
    return [ordered]@{
        PowerShellPath      = $powerShellPath
        HostMode            = $hostMode
        HelperSource        = Join-Path $packageRoot 'CopilotMcpBridgeHelper.cs'
        LoaderPath          = Join-Path $packageRoot 'loader.ps1'
        CompiledDirectory   = Join-Path $packageRoot 'compiled'
        DependencyDirectory = ''
        ReferenceDirectory  = ''
        DefineConstants     = @()
        HandshakePath       = Get-SetupCopilotMcpHandshakePath
    }
}

function Start-SetupCopilotMcpHttpInProcess {
    # Loads and starts the MCP bridge runtime inside the current PowerShell SDK host.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts the per-session loopback MCP helper on a background thread after operator opt-in.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Runtime,
        [Parameter(Mandatory)][string]$HandshakePath,
        [Parameter(Mandatory)][string]$Token,
        [Parameter(Mandatory)][string]$BridgeToken
    )

    $helperHost = $null
    try {
        . ([string]$Runtime.LoaderPath)
        $compiledPath = Compile-SetupCopilotLoaderHelper -SourcePath ([string]$Runtime.HelperSource) -CompiledDirectory ([string]$Runtime.CompiledDirectory) -DependencyDirectory ([string]$Runtime.DependencyDirectory) -ReferenceDirectory ([string]$Runtime.ReferenceDirectory) -DefineConstants @()
        $helperHost = New-SetupCopilotHelperHost
        $helperHost.Load($compiledPath, [string]$Runtime.DependencyDirectory, ('alm4d-copilot-mcp-' + [guid]::NewGuid().ToString('n')))
        try {
            $helperHost.StartMcp([string[]]@('--handshake', $HandshakePath, '--port', '0'), $Token, $BridgeToken)
        }
        catch {
            throw $_.Exception.GetBaseException().Message
        }
        $port = [int]$helperHost.Port
        $transport = New-SetupCopilotTransport -Kind 'in-process' -HelperHost $helperHost -LoadContext $helperHost.LoadContext -HelperPath ([string]$Runtime.HelperSource)
        $helperHost = $null
        return [pscustomobject]@{ Transport = $transport; Port = $port }
    }
    catch {
        if ($null -ne $helperHost) {
            try { $helperHost.StopAndUnload() } catch { Write-Verbose 'The failed MCP helper host could not be unloaded.' }
            $helperHost = $null
        }
        throw
    }
}

function Stop-SetupCopilotMcpHttpServer {
    <#
    .SYNOPSIS
        Stops the optional loopback HTTP MCP bridge process or in-process runtime.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stops the per-session HTTP MCP bridge during normal host cleanup.')]
    [CmdletBinding()]
    param()

    if (Get-Command Get-SetupWebHost -ErrorAction SilentlyContinue) {
        $webHost = Get-SetupWebHost
        $server = if ($null -ne $webHost) { Get-OptionalObjectPropertyValue -InputObject $webHost -PropertyName 'Server' } else { $null }
        if ($null -ne $server -and @($server.PSObject.Methods.Name) -contains 'SetCopilotRepositoryBridgeToken') {
            try { $server.SetCopilotRepositoryBridgeToken('') }
            catch { Write-Verbose 'The setup host bridge token was already cleared.' }
        }
    }
    $process = $script:SetupCopilotMcpHttpProcess
    $script:SetupCopilotMcpHttpProcess = $null
    $script:SetupCopilotMcpHttpUrl = ''
    $script:SetupCopilotMcpHttpToken = ''
    if ($null -eq $process) { return }

    if ($process -is [System.Diagnostics.Process]) {
        try {
            if (-not $process.HasExited) {
                try { $process.Kill() } catch { Write-Verbose 'The HTTP MCP bridge had already stopped.' }
                try { [void]$process.WaitForExit(1500) } catch { Write-Verbose 'The HTTP MCP bridge did not report exit.' }
            }
        }
        finally {
            try { $process.Dispose() } catch { Write-Verbose 'The HTTP MCP bridge process handle was already disposed.' }
        }
        return
    }

    if ($process.Kind -eq 'process') {
        $child = $process.Process
        if ($null -ne $child) {
            try {
                if (-not $child.HasExited) {
                    try { $child.Kill() } catch { Write-Verbose 'The HTTP MCP bridge had already stopped.' }
                    try { [void]$child.WaitForExit(1500) } catch { Write-Verbose 'The HTTP MCP bridge did not report exit.' }
                }
            }
            finally {
                try { $child.Dispose() } catch { Write-Verbose 'The HTTP MCP bridge process handle was already disposed.' }
                $process.Process = $null
            }
        }
        return
    }

    $helperHost = $process.Host
    try {
        if ($null -ne $helperHost) {
            try { $helperHost.StopAndUnload() } catch { Write-Verbose 'The in-process HTTP MCP bridge had already stopped.' }
        }
    }
    finally {
        $process.Host = $null
        $process.Runtime = $null
        $process.LoadContext = $null
        # Clear every local strong reference before collecting so the collectible
        # load context can unload instead of being kept alive by this frame.
        $helperHost = $null
        $process = $null
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
    }
}

function New-SetupCopilotToken {
    # Creates a random hex bearer token using APIs available in Windows PowerShell 5.1 and PowerShell 7.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory bearer token for the current setup session.')]
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $bytes = New-Object byte[] 32
        $rng.GetBytes($bytes)
        return ([System.BitConverter]::ToString($bytes).Replace('-', '')).ToLowerInvariant()
    }
    finally {
        $rng.Dispose()
    }
}

function Start-SetupCopilotMcpHttpServer {
    <#
    .SYNOPSIS
        Starts a loopback-only Streamable HTTP MCP endpoint for the current setup session.
    .DESCRIPTION
        Runs the self-contained C# MCP bridge helper in a child PowerShell process when
        one is available, or in-process inside a PowerShell 7 SDK host. The endpoint
        requires a per-session bearer token and is stopped when MCP access or setup closes.
    .OUTPUTS
        OrderedDictionary with Url, Token and Port.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts the per-session HTTP MCP bridge after operator opt-in.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Runtime)

    Stop-SetupCopilotMcpHttpServer
    $hostMode = [string](Get-OptionalObjectPropertyValue -InputObject $Runtime -PropertyName 'HostMode')
    $powerShellPath = [string](Get-OptionalObjectPropertyValue -InputObject $Runtime -PropertyName 'PowerShellPath')
    $helperSource = [string](Get-OptionalObjectPropertyValue -InputObject $Runtime -PropertyName 'HelperSource')
    $loaderPath = [string](Get-OptionalObjectPropertyValue -InputObject $Runtime -PropertyName 'LoaderPath')
    $compiledDirectory = [string](Get-OptionalObjectPropertyValue -InputObject $Runtime -PropertyName 'CompiledDirectory')
    $handshakePath = [string](Get-OptionalObjectPropertyValue -InputObject $Runtime -PropertyName 'HandshakePath')
    if ([string]::IsNullOrWhiteSpace($hostMode)) {
        $hostMode = if ([string]::IsNullOrWhiteSpace($powerShellPath)) { 'in-process' } else { 'process' }
    }
    if ([string]::IsNullOrWhiteSpace($helperSource) -or [string]::IsNullOrWhiteSpace($loaderPath) -or
        [string]::IsNullOrWhiteSpace($compiledDirectory) -or [string]::IsNullOrWhiteSpace($handshakePath)) {
        throw 'The MCP bridge connection details are incomplete.'
    }
    if ($hostMode -eq 'process' -and [string]::IsNullOrWhiteSpace($powerShellPath)) {
        throw 'The MCP bridge child PowerShell executable is unavailable.'
    }

    $token = New-SetupCopilotToken
    $bridgeToken = New-SetupCopilotToken
    $port = 0
    if ($hostMode -eq 'in-process') {
        $started = Start-SetupCopilotMcpHttpInProcess -Runtime $Runtime -HandshakePath $handshakePath -Token $token -BridgeToken $bridgeToken
        $script:SetupCopilotMcpHttpProcess = $started.Transport
        $script:SetupCopilotMcpHttpToken = $token
        $port = [int]$started.Port
    }
    else {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $powerShellPath
        $startInfo.Arguments = Get-SetupCopilotLoaderArguments -Runtime $Runtime -EntryType 'Alm4Dataverse.Copilot.McpBridgeEntry' -EntryMethod 'RunMcpBridge'
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.RedirectStandardInput = $false
        $startInfo.EnvironmentVariables['ALM4DATAVERSE_MCP_HTTP_TOKEN'] = $token
        $startInfo.EnvironmentVariables['ALM4DATAVERSE_MCP_BRIDGE_TOKEN'] = $bridgeToken
        $startInfo.EnvironmentVariables['ALM4DATAVERSE_COPILOT_HELPER_ARGS'] = (ConvertTo-Json -InputObject @('--handshake', $handshakePath, '--port', '0') -Compress)
        $process = [System.Diagnostics.Process]::new()
        $process.StartInfo = $startInfo
        try {
            [void]$process.Start()
        }
        catch {
            $process.Dispose()
            throw "The HTTP MCP bridge could not start. $($_.Exception.Message)"
        }
        $transport = New-SetupCopilotTransport -Kind 'process' -Process $process -HelperPath $helperSource
        $script:SetupCopilotMcpHttpProcess = $transport
        $script:SetupCopilotMcpHttpToken = $token
        $task = $process.StandardOutput.ReadLineAsync()
        if (-not $task.Wait(15000)) {
            Stop-SetupCopilotMcpHttpServer
            throw 'The HTTP MCP bridge did not become ready in time.'
        }
        $line = $task.Result
        if ($null -eq $line -or $line -notmatch '^MCP_HTTP_READY\s+(\d+)$') {
            $stderr = ''
            try {
                try { [void]$process.WaitForExit(250) } catch { Write-Verbose 'The HTTP MCP bridge did not report exit before error handling.' }
                if ($process.HasExited) { $stderr = $process.StandardError.ReadToEnd() }
            }
            catch { Write-Verbose 'Could not read the HTTP MCP bridge error output.' }
            Stop-SetupCopilotMcpHttpServer
            $detail = if ([string]::IsNullOrWhiteSpace($stderr)) { '' } else { ' ' + $stderr.Trim() }
            throw "The HTTP MCP bridge could not start.$detail"
        }
        $port = [int]$Matches[1]
    }

    $url = 'http://127.0.0.1:' + $port + '/mcp'
    $script:SetupCopilotMcpHttpUrl = $url
    if (Get-Command Get-SetupWebHost -ErrorAction SilentlyContinue) {
        $webHost = Get-SetupWebHost
        $server = if ($null -ne $webHost) { Get-OptionalObjectPropertyValue -InputObject $webHost -PropertyName 'Server' } else { $null }
        if ($null -ne $server -and @($server.PSObject.Methods.Name) -contains 'SetCopilotRepositoryBridgeToken') {
            try {
                if (Get-Command Get-SetupCopilotRepositoryRoot -ErrorAction SilentlyContinue) {
                    $server.SetCopilotRepositoryRoot((Get-SetupCopilotRepositoryRoot))
                }
                $server.SetCopilotRepositoryBridgeToken($bridgeToken)
            }
            catch {
                Stop-SetupCopilotMcpHttpServer
                throw "The MCP bridge could not register repository access. $($_.Exception.Message)"
            }
        }
    }
    return [ordered]@{ Url = $url; Token = $token; Port = $port }
}
function Set-SetupCopilotSidecarStatus {
    # Records the latest sidecar authentication status for the UI and next request.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Records in-memory sidecar authentication status.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Message)

    $script:SetupCopilotSidecarStatus = [ordered]@{
        authenticated = [bool](Get-OptionalObjectPropertyValue -InputObject $Message -PropertyName 'authenticated')
        message       = [string](Get-OptionalObjectPropertyValue -InputObject $Message -PropertyName 'message')
    }
}
