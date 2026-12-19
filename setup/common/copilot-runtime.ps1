# Runtime bootstrap and JSON-lines process management for the optional Copilot sidecar.
# Node.js and the pinned SDK are installed only after the operator opts in. Existing
# Node/npm used by a workspace are never modified.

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

function Get-SetupCopilotNodeTarget {
    # Maps the current host to the pinned Node.js archive. Unsupported platforms are
    # reported explicitly so the browser can leave ordinary setup available.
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

    $version = '22.14.0'
    $artifacts = @{
        'win-x64'    = @{ File = "node-v$version-win-x64.zip"; Hash = '55b639295920b219bb2acbcfa00f90393a2789095b7323f79475c9f34795f217'; Kind = 'zip' }
        'linux-x64'  = @{ File = "node-v$version-linux-x64.tar.xz"; Hash = '69b09dba5c8dcb05c4e4273a4340db1005abeafe3927efda2bc5b249e80437ec'; Kind = 'tarxz' }
        'linux-arm64' = @{ File = "node-v$version-linux-arm64.tar.xz"; Hash = '08bfbf538bad0e8cbb0269f0173cca28d705874a67a22f60b57d99dc99e30050'; Kind = 'tarxz' }
        'darwin-x64' = @{ File = "node-v$version-darwin-x64.tar.gz"; Hash = '6698587713ab565a94a360e091df9f6d91c8fadda6d00f0cf6526e9b40bed250'; Kind = 'targz' }
        'darwin-arm64' = @{ File = "node-v$version-darwin-arm64.tar.gz"; Hash = 'e9404633bc02a5162c5c573b1e2490f5fb44648345d64a958b17e325729a5e42'; Kind = 'targz' }
    }
    if (-not $artifacts.ContainsKey($rid)) {
        throw "The Copilot assistant is not published for this platform ($rid)."
    }
    $artifact = $artifacts[$rid]
    return [ordered]@{
        Version  = $version
        Rid      = $rid
        FileName = $artifact.File
        Sha256   = $artifact.Hash
        Kind     = $artifact.Kind
        Url      = "https://nodejs.org/dist/v$version/$($artifact.File)"
    }
}

function Get-SetupCopilotPackageRoot {
    # Location of the extracted embedded sidecar source and installed pinned SDK.
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $runtimeRoot = Join-Path (Get-SetupCopilotHomePath) 'runtime'
    return (Join-Path $runtimeRoot 'sidecar-1.0.0-sdk-2.0.16')
}

function Get-SetupCopilotNodeInstallPath {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Version, [Parameter(Mandatory)][string]$Rid)
    return (Join-Path (Join-Path (Get-SetupCopilotHomePath) 'runtime') "node-v$Version-$Rid")
}

function Find-SetupCopilotNodeExecutable {
    # Returns the cached or system Node executable when it meets the SDK minimum.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$NodeDirectory)

    $names = if ($IsWindows -or $env:OS -eq 'Windows_NT') { @('node.exe') } else { @('bin/node', 'node') }
    foreach ($name in $names) {
        $candidate = Join-Path $NodeDirectory $name
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return $null
}

function Install-SetupCopilotNodeRuntime {
    <#
    .SYNOPSIS
        Downloads and verifies the pinned Node.js runtime into the per-user cache.
    .PARAMETER Target
        Archive description from Get-SetupCopilotNodeTarget.
    .OUTPUTS
        System.String path to node or node.exe.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Target)

    $installPath = Get-SetupCopilotNodeInstallPath -Version $Target.Version -Rid $Target.Rid
    $existing = Find-SetupCopilotNodeExecutable -NodeDirectory $installPath
    if ($existing -and (Test-SetupCopilotNodeVersion -NodePath $existing)) { return $existing }

    $runtimeRoot = Join-Path (Get-SetupCopilotHomePath) 'runtime'
    [void][System.IO.Directory]::CreateDirectory($runtimeRoot)
    $archivePath = Join-Path $runtimeRoot ($Target.FileName + '.download')
    try {
        $progress = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'
        try {
            Invoke-WebRequest -Uri $Target.Url -OutFile $archivePath -UseBasicParsing -TimeoutSec 300
        }
        finally {
            $ProgressPreference = $progress
        }
        $actual = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $Target.Sha256.ToLowerInvariant()) {
            throw "The Node.js download for the Copilot assistant failed its SHA-256 check. Expected $($Target.Sha256) but found $actual."
        }
        if (Test-Path -LiteralPath $installPath) { Remove-Item -LiteralPath $installPath -Recurse -Force }
        [void][System.IO.Directory]::CreateDirectory($installPath)
        switch ($Target.Kind) {
            'zip' { Expand-Archive -LiteralPath $archivePath -DestinationPath $installPath -Force }
            'tarxz' {
                & tar -xJf $archivePath -C $installPath
                if ($LASTEXITCODE -ne 0) { throw 'Could not extract the Node.js archive.' }
            }
            'targz' {
                & tar -xzf $archivePath -C $installPath
                if ($LASTEXITCODE -ne 0) { throw 'Could not extract the Node.js archive.' }
            }
        }
        $extracted = @(Get-ChildItem -LiteralPath $installPath -Directory | Select-Object -First 1)
        if ($extracted.Count -eq 0) { throw 'The Node.js archive did not contain its runtime directory.' }
        $expectedNested = Join-Path $extracted[0].FullName ($Target.FileName -replace '\.(zip|tar\.xz|tar\.gz)$', '')
        if (Test-Path -LiteralPath $expectedNested -PathType Container) {
            Get-ChildItem -LiteralPath $expectedNested -Force | Move-Item -Destination $installPath -Force
            Remove-Item -LiteralPath $extracted[0].FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
        elseif ($extracted[0].FullName -ne $installPath) {
            Get-ChildItem -LiteralPath $extracted[0].FullName -Force | Move-Item -Destination $installPath -Force
            Remove-Item -LiteralPath $extracted[0].FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
        $node = Find-SetupCopilotNodeExecutable -NodeDirectory $installPath
        if (-not $node) { throw 'Node.js was extracted but node was not found.' }
        if (-not (Test-SetupCopilotNodeVersion -NodePath $node)) { throw 'The installed Node.js does not meet the assistant runtime requirement.' }
        return $node
    }
    finally {
        if (Test-Path -LiteralPath $archivePath) { Remove-Item -LiteralPath $archivePath -Force -ErrorAction SilentlyContinue }
    }
}

function Get-SetupCopilotNpmCliPath {
    # Locates npm's JavaScript entry point next to a Node.js executable.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$NodePath)

    $nodeDirectory = [System.IO.Path]::GetDirectoryName($NodePath)
    $candidates = @(
        (Join-Path $nodeDirectory 'node_modules/npm/bin/npm-cli.js'),
        (Join-Path $nodeDirectory 'lib/node_modules/npm/bin/npm-cli.js'),
        (Join-Path ([System.IO.Path]::GetDirectoryName($nodeDirectory)) 'lib/node_modules/npm/bin/npm-cli.js')
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return $null
}

function Write-SetupCopilotSidecarSource {
    # Materializes the embedded sidecar package without modifying the repository.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$PackageRoot)

    $files = @('package.json', 'package-lock.json', 'sidecar.mjs', 'mcp-bridge.mjs')
    foreach ($relative in $files) {
        $destination = Join-Path $PackageRoot ($relative -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($destination))
        $bytes = $null
        if (Get-Command Get-SetupCopilotSidecarPackageFile -CommandType Function -ErrorAction SilentlyContinue) {
            $base64 = Get-SetupCopilotSidecarPackageFile -Name $relative
            if (-not [string]::IsNullOrWhiteSpace($base64)) { $bytes = [Convert]::FromBase64String($base64) }
        }
        if ($null -eq $bytes -or $bytes.Length -eq 0) {
            $sourceRoot = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot 'setup/copilot' } else { $null }
            if (-not $sourceRoot -or -not (Test-Path -LiteralPath (Join-Path $sourceRoot $relative) -PathType Leaf)) {
                throw "The Copilot assistant package is missing '$relative'. Use a released setup script or run from a source checkout."
            }
            $bytes = [System.IO.File]::ReadAllBytes((Join-Path $sourceRoot $relative))
        }
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try { $sourceHash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '') } finally { $sha.Dispose() }
        $needsWrite = $true
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            $existingSha = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
            $needsWrite = ($existingSha -ne $sourceHash)
        }
        if ($needsWrite) {
            [System.IO.File]::WriteAllBytes($destination, $bytes)
        }
    }
}

function Install-SetupCopilotSdk {
    # Runs the bundled npm against the pinned lock file in the per-user cache.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$NodePath)

    $packageRoot = Get-SetupCopilotPackageRoot
    [void][System.IO.Directory]::CreateDirectory($packageRoot)
    Write-SetupCopilotSidecarSource -PackageRoot $packageRoot
    $marker = Join-Path $packageRoot '.sdk-install.sha256'
    $lockHash = (Get-FileHash -LiteralPath (Join-Path $packageRoot 'package-lock.json') -Algorithm SHA256).Hash
    if ((Test-Path -LiteralPath $marker) -and (Test-Path -LiteralPath (Join-Path $packageRoot 'node_modules/@microsoft/copilot-sdk'))) {
        $stored = (Get-Content -LiteralPath $marker -Raw -ErrorAction SilentlyContinue).Trim()
        if ($stored -eq $lockHash) { return (Join-Path $packageRoot 'sidecar.mjs') }
    }

    $npmCli = Get-SetupCopilotNpmCliPath -NodePath $NodePath
    if (-not $npmCli) { throw 'npm was not found next to the Node.js runtime needed for the Copilot assistant.' }
    Push-Location -LiteralPath $packageRoot
    try {
        $output = @(& $NodePath $npmCli 'ci' '--omit=dev' '--ignore-scripts' '--no-audit' '--no-fund' 2>&1)
        if ($LASTEXITCODE -ne 0) {
            $tail = (@($output | Select-Object -Last 6) -join ' ')
            throw "Could not install the pinned Copilot SDK. $tail"
        }
    }
    finally {
        Pop-Location
    }
    [System.IO.File]::WriteAllText($marker, $lockHash, [System.Text.UTF8Encoding]::new($false))
    $sidecar = Join-Path $packageRoot 'sidecar.mjs'
    if (-not (Test-Path -LiteralPath $sidecar -PathType Leaf)) { throw 'The Copilot SDK was installed but the sidecar entry point is missing.' }
    return $sidecar
}

function Get-SetupCopilotRuntime {
    <#
    .SYNOPSIS
        Returns the Node executable and sidecar entry point, installing them on first opt-in.
    .DESCRIPTION
        ALM4DATAVERSE_COPILOT_NODE and ALM4DATAVERSE_COPILOT_SIDECAR override the paths for
        deterministic tests and development. Normal users get a pinned Node.js archive
        verified by SHA-256 and the SDK restored from the committed lock file.
    .OUTPUTS
        OrderedDictionary with NodePath and SidecarPath.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    if ($env:ALM4DATAVERSE_COPILOT_NODE -and $env:ALM4DATAVERSE_COPILOT_SIDECAR) {
        if (-not (Test-Path -LiteralPath $env:ALM4DATAVERSE_COPILOT_NODE -PathType Leaf)) { throw 'ALM4DATAVERSE_COPILOT_NODE does not point to a file.' }
        if (-not (Test-Path -LiteralPath $env:ALM4DATAVERSE_COPILOT_SIDECAR -PathType Leaf)) { throw 'ALM4DATAVERSE_COPILOT_SIDECAR does not point to a file.' }
        return [ordered]@{ NodePath = $env:ALM4DATAVERSE_COPILOT_NODE; SidecarPath = $env:ALM4DATAVERSE_COPILOT_SIDECAR }
    }

    $target = Get-SetupCopilotNodeTarget
    $installPath = Get-SetupCopilotNodeInstallPath -Version $target.Version -Rid $target.Rid
    $node = Find-SetupCopilotNodeExecutable -NodeDirectory $installPath
    if (-not $node -or -not (Test-SetupCopilotNodeVersion -NodePath $node)) {
        $node = Install-SetupCopilotNodeRuntime -Target $target
    }
    $sidecar = Install-SetupCopilotSdk -NodePath $node
    return [ordered]@{ NodePath = $node; SidecarPath = $sidecar }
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
    $process.StandardInput.WriteLine((ConvertTo-Json -InputObject $request -Depth 8 -Compress))
    $process.StandardInput.Flush()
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
        Closes the session sidecar, terminating the child if it does not exit promptly.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Closes the per-session child process during normal host cleanup.')]
    [CmdletBinding()]
    param()

    $process = $script:SetupCopilotSidecarProcess
    $script:SetupCopilotSidecarProcess = $null
    $script:SetupCopilotSidecarStatus = $null
    $script:SetupCopilotSidecarNeedsHandshake = $false
    $script:SetupCopilotDeviceFlowPending = $false
    if ($null -eq $process) { return }
    try {
        if (-not $process.HasExited) {
            try { $process.StandardInput.WriteLine('{\"type\":\"shutdown\"}'); $process.StandardInput.Flush() } catch { Write-Verbose 'The Copilot sidecar input was already closed.' }
            if (-not $process.WaitForExit(1500)) { $process.Kill() }
        }
    }
    catch { Write-Verbose 'The Copilot sidecar had already exited while closing.' }
    finally {
        try { $process.Dispose() } catch { Write-Verbose 'The Copilot sidecar process handle was already disposed.' }
    }
}

function Start-SetupCopilotSidecar {
    <#
    .SYNOPSIS
        Starts the optional sidecar when it is not already running.
    .OUTPUTS
        System.Diagnostics.Process for the running sidecar.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts the per-session sidecar process after operator opt-in.')]
    [CmdletBinding()]
    [OutputType([System.Diagnostics.Process])]
    param()

    $existing = $script:SetupCopilotSidecarProcess
    if ($null -ne $existing -and -not $existing.HasExited) { return $existing }
    Stop-SetupCopilotSidecar
    $runtime = Get-SetupCopilotRuntime

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = [string]$runtime.NodePath
    $startInfo.Arguments = '"' + ([string]$runtime.SidecarPath).Replace('"', '\"') + '"'
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.WorkingDirectory = [System.IO.Path]::GetTempPath()
    $startInfo.EnvironmentVariables['ALM4DATAVERSE_COPILOT_SOURCE'] = Get-SetupCopilotModelSource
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
    $script:SetupCopilotSidecarProcess = $process
    $script:SetupCopilotSidecarStatus = $null
    $script:SetupCopilotSidecarNeedsHandshake = $true
    return $process
}

function Read-SetupCopilotSidecarMessage {
    # Reads one JSON-lines message from the sidecar with a bounded wait.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Diagnostics.Process]$Process,
        [Parameter(Mandatory)][int]$TimeoutMilliseconds
    )

    if ($Process.HasExited) {
        $stderr = ''
        try { $stderr = $Process.StandardError.ReadToEnd() } catch { Write-Verbose 'Could not read the Copilot sidecar error output.' }
        throw "The Copilot assistant stopped unexpectedly. $($stderr.Trim())"
    }
    $task = $Process.StandardOutput.ReadLineAsync()
    if (-not $task.Wait($TimeoutMilliseconds)) {
        throw 'The Copilot assistant took too long to respond.'
    }
    $line = $task.Result
    if ($null -eq $line) {
        $stderr = ''
        try { $stderr = $Process.StandardError.ReadToEnd() } catch { Write-Verbose 'Could not read the Copilot sidecar error output.' }
        throw "The Copilot assistant stopped unexpectedly. $($stderr.Trim())"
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
            $validUrl = ($uri.Scheme -in @('http', 'https')) -and -not [string]::IsNullOrWhiteSpace($uri.Host)
            $hostName = $uri.Authority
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

function Get-SetupCopilotMcpCachedNode {
    # Returns an already-installed Node executable without downloading anything.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    foreach ($variable in @('ALM4DATAVERSE_COPILOT_MCP_NODE', 'ALM4DATAVERSE_COPILOT_NODE')) {
        $override = [Environment]::GetEnvironmentVariable($variable)
        if ($override -and (Test-Path -LiteralPath $override -PathType Leaf) -and (Test-SetupCopilotNodeVersion -NodePath $override)) {
            return $override
        }
    }
    $target = Get-SetupCopilotNodeTarget
    $installPath = Get-SetupCopilotNodeInstallPath -Version $target.Version -Rid $target.Rid
    $cached = Find-SetupCopilotNodeExecutable -NodeDirectory $installPath
    if ($cached -and (Test-SetupCopilotNodeVersion -NodePath $cached)) { return $cached }
    return $null
}

function Get-SetupCopilotMcpRuntime {
    <#
    .SYNOPSIS
        Prepares the pinned Node.js runtime and loopback HTTP MCP bridge for the operator's own assistant.
    .DESCRIPTION
        Does not install the Copilot SDK. The bridge is a dependency-free Node script that
        talks only to the existing authenticated setup host handshake.
    .OUTPUTS
        OrderedDictionary with NodePath, BridgePath and HandshakePath.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([switch]$Install)

    if ($env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE) {
        if (-not (Test-Path -LiteralPath $env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE -PathType Leaf)) {
            throw 'ALM4DATAVERSE_COPILOT_MCP_BRIDGE does not point to a file.'
        }
        $nodePath = Get-SetupCopilotMcpCachedNode
        if (-not $nodePath) { throw 'ALM4DATAVERSE_COPILOT_MCP_NODE or ALM4DATAVERSE_COPILOT_NODE must point to Node.js when overriding the MCP bridge.' }
        $handshakePath = Get-SetupCopilotMcpHandshakePath
        return [ordered]@{
            NodePath = $nodePath; BridgePath = $env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE; HandshakePath = $handshakePath
        }
    }

    $packageRoot = Get-SetupCopilotPackageRoot
    [void][System.IO.Directory]::CreateDirectory($packageRoot)
    Write-SetupCopilotSidecarSource -PackageRoot $packageRoot
    $bridgePath = Join-Path $packageRoot 'mcp-bridge.mjs'
    $nodePath = Get-SetupCopilotMcpCachedNode
    if (-not $nodePath) {
        if (-not $Install) {
            $nodePath = ''
        }
        else {
            $target = Get-SetupCopilotNodeTarget
            $nodePath = Install-SetupCopilotNodeRuntime -Target $target
        }
    }
    $handshakePath = Get-SetupCopilotMcpHandshakePath
    return [ordered]@{
        NodePath      = $nodePath
        BridgePath    = $bridgePath
        HandshakePath = $handshakePath
    }
}

function Stop-SetupCopilotMcpHttpServer {
    <#
    .SYNOPSIS
        Stops the optional loopback HTTP MCP bridge process.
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
    try {
        if (-not $process.HasExited) {
            try { $process.Kill() } catch { Write-Verbose 'The HTTP MCP bridge had already stopped.' }
            try { [void]$process.WaitForExit(1500) } catch { Write-Verbose 'The HTTP MCP bridge did not report exit.' }
        }
    }
    finally {
        try { $process.Dispose() } catch { Write-Verbose 'The HTTP MCP bridge process handle was already disposed.' }
    }
}

function Start-SetupCopilotMcpHttpServer {
    <#
    .SYNOPSIS
        Starts a loopback-only Streamable HTTP MCP endpoint for the current setup session.
    .DESCRIPTION
        Uses the existing MCP bridge script with a loopback-only HTTP endpoint. The
        endpoint requires a per-session bearer token and is stopped when MCP access
        or setup closes.
    .OUTPUTS
        OrderedDictionary with Url, Token and Port.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts the per-session HTTP MCP bridge after operator opt-in.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Runtime)

    Stop-SetupCopilotMcpHttpServer
    $nodePath = [string](Get-OptionalObjectPropertyValue -InputObject $Runtime -PropertyName 'NodePath')
    $bridgePath = [string](Get-OptionalObjectPropertyValue -InputObject $Runtime -PropertyName 'BridgePath')
    $handshakePath = [string](Get-OptionalObjectPropertyValue -InputObject $Runtime -PropertyName 'HandshakePath')
    if ([string]::IsNullOrWhiteSpace($nodePath) -or [string]::IsNullOrWhiteSpace($bridgePath) -or [string]::IsNullOrWhiteSpace($handshakePath)) {
        throw 'The MCP bridge connection details are incomplete.'
    }

    $token = [Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
    $bridgeToken = [Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $nodePath
    $startInfo.Arguments = '"' + $bridgePath.Replace('"', '\"') + '" --handshake "' + $handshakePath.Replace('"', '\"') + '" --port 0'
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.RedirectStandardInput = $false
    $startInfo.EnvironmentVariables['ALM4DATAVERSE_MCP_HTTP_TOKEN'] = $token
    $startInfo.EnvironmentVariables['ALM4DATAVERSE_MCP_BRIDGE_TOKEN'] = $bridgeToken
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    try {
        [void]$process.Start()
    }
    catch {
        $process.Dispose()
        throw "The HTTP MCP bridge could not start. $($_.Exception.Message)"
    }
    $script:SetupCopilotMcpHttpProcess = $process
    $script:SetupCopilotMcpHttpToken = $token
    $task = $process.StandardOutput.ReadLineAsync()
    if (-not $task.Wait(15000)) {
        Stop-SetupCopilotMcpHttpServer
        throw 'The HTTP MCP bridge did not become ready in time.'
    }
    $line = $task.Result
    if ($null -eq $line -or $line -notmatch '^MCP_HTTP_READY\s+(\d+)$') {
        $stderr = ''
        try { if ($process.HasExited) { $stderr = $process.StandardError.ReadToEnd() } } catch { Write-Verbose 'Could not read the HTTP MCP bridge error output.' }
        Stop-SetupCopilotMcpHttpServer
        $detail = if ([string]::IsNullOrWhiteSpace($stderr)) { '' } else { ' ' + $stderr.Trim() }
        throw "The HTTP MCP bridge could not start.$detail"
    }
    $port = [int]$Matches[1]
    $url = 'http://127.0.0.1:' + $port + '/mcp'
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
    $script:SetupCopilotMcpHttpUrl = $url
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


