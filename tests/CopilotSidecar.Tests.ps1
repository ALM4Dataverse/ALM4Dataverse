BeforeAll {
    $script:repoRoot = Split-Path -Parent $PSScriptRoot
    $script:loaderPath = Join-Path $script:repoRoot 'setup/copilot/loader.ps1'
    $script:sidecarPath = Join-Path $script:repoRoot 'setup/copilot/sidecar/CopilotSidecarHelper.cs'
    $script:mcpPath = Join-Path $script:repoRoot 'setup/copilot/mcp/CopilotMcpBridgeHelper.cs'
    $script:powerShellPath = [Environment]::ProcessPath
    if ([string]::IsNullOrWhiteSpace($script:powerShellPath)) {
        $script:powerShellPath = (Get-Command pwsh -ErrorAction Stop).Source
    }
    $script:savedEnvironment = @{}
    foreach ($name in @('COPILOT_SIDECAR_FAKE', 'COPILOT_SIDECAR_FAKE_AUTH', 'ALM4DATAVERSE_COPILOT_SOURCE', 'ALM4DATAVERSE_MCP_HTTP_TOKEN', 'ALM4DATAVERSE_COPILOT_HELPER_ARGS')) {
        $script:savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
    }
}

AfterAll {
    foreach ($name in $script:savedEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $script:savedEnvironment[$name])
    }
}

Describe 'Copilot .NET helper protocol' {
    It 'runs fake mode serially and returns scripted replies and a validated plan' {
        $inputPath = Join-Path $TestDrive 'fake-input.jsonl'
        @(
            '{"type":"configure","context":{"screen":"test"},"actions":[{"id":"action.one","title":"One"}],"model":"auto"}'
            '{"type":"chat","requestId":"r1","message":"hello"}'
            '{"type":"chat","requestId":"r2","message":"PLAN please"}'
            '{"type":"models","requestId":"m1"}'
            '{"type":"shutdown"}'
            '{"type":"chat","requestId":"late","message":"ignored"}'
        ) | Set-Content -LiteralPath $inputPath
        $env:COPILOT_SIDECAR_FAKE = '1'
        $env:COPILOT_SIDECAR_FAKE_AUTH = $null
        $env:ALM4DATAVERSE_COPILOT_SOURCE = 'copilot'
        $compiledDirectory = Join-Path $TestDrive 'compiled'
        $output = Get-Content -LiteralPath $inputPath | & $script:powerShellPath -NoLogo -NoProfile -NonInteractive -File $script:loaderPath -HelperSource $script:sidecarPath -CompiledDirectory $compiledDirectory -EntryType 'Alm4Dataverse.Copilot.SidecarProgram' -EntryMethod 'RunSidecar'
        $events = @($output | ForEach-Object { $_ | ConvertFrom-Json })
        @($events | Where-Object type -eq 'error').Count | Should -Be 0
        $statusEvents = @($events | Where-Object type -eq 'status')
        @($statusEvents).Count | Should -BeGreaterThan 0
        $replies = @($events | Where-Object type -eq 'reply')
        @($replies).Count | Should -Be 2
        $replies[0].text | Should -Be 'Fake reply: hello'
        $replies[1].plan.steps[0].actionId | Should -Be 'action.one'
        @($events | Where-Object { $_.PSObject.Properties['requestId'] -and $_.requestId -eq 'late' }).Count | Should -Be 0
    }

    It 'ignores malformed lines and rejects bad chat requests without stopping' {
        $inputPath = Join-Path $TestDrive 'malformed-input.jsonl'
        @(
            'not json'
            'null'
            '[1,2,3]'
            '{"type":"chat","requestId":"bad-1"}'
            '{"type":"chat","requestId":"bad-2","message":42}'
            '{"type":"configure","context":[],"actions":[]}'
            '{"type":"unknown"}'
            '{"type":"configure","context":{},"actions":[],"model":"auto"}'
            '{"type":"chat","requestId":"good","message":"hello"}'
            '{"type":"shutdown"}'
        ) | Set-Content -LiteralPath $inputPath
        $env:COPILOT_SIDECAR_FAKE = '1'
        $env:COPILOT_SIDECAR_FAKE_AUTH = $null
        $env:ALM4DATAVERSE_COPILOT_SOURCE = 'copilot'
        $compiledDirectory = Join-Path $TestDrive 'compiled'
        $output = Get-Content -LiteralPath $inputPath | & $script:powerShellPath -NoLogo -NoProfile -NonInteractive -File $script:loaderPath -HelperSource $script:sidecarPath -CompiledDirectory $compiledDirectory -EntryType 'Alm4Dataverse.Copilot.SidecarProgram' -EntryMethod 'RunSidecar'
        $events = @($output | ForEach-Object { $_ | ConvertFrom-Json })
        $errors = @($events | Where-Object type -eq 'error')
        @($errors).Count | Should -Be 2
        @($errors | ForEach-Object code | Select-Object -Unique) | Should -Be 'invalid-request'
        $replies = @($events | Where-Object type -eq 'reply')
        @($replies).Count | Should -Be 1
        $replies[0].requestId | Should -Be 'good'
        @($events | Where-Object type -eq 'status').Count | Should -BeGreaterThan 0
    }

    It 'supports fake device-code sign-in, cancellation and unauthenticated chat errors' {
        $inputPath = Join-Path $TestDrive 'auth-input.jsonl'
        @(
            '{"type":"configure","context":{},"actions":[]}'
            '{"type":"auth-begin","requestId":"a1"}'
            '{"type":"auth-poll","requestId":"a2"}'
            '{"type":"auth-cancel","requestId":"a3"}'
            '{"type":"chat","requestId":"c1","message":"hello"}'
            '{"type":"models","requestId":"m1"}'
            '{"type":"shutdown"}'
        ) | Set-Content -LiteralPath $inputPath
        $env:COPILOT_SIDECAR_FAKE = '1'
        $env:COPILOT_SIDECAR_FAKE_AUTH = '0'
        $env:ALM4DATAVERSE_COPILOT_SOURCE = 'copilot'
        $compiledDirectory = Join-Path $TestDrive 'compiled'
        $output = Get-Content -LiteralPath $inputPath | & $script:powerShellPath -NoLogo -NoProfile -NonInteractive -File $script:loaderPath -HelperSource $script:sidecarPath -CompiledDirectory $compiledDirectory -EntryType 'Alm4Dataverse.Copilot.SidecarProgram' -EntryMethod 'RunSidecar'
        $events = @($output | ForEach-Object { $_ | ConvertFrom-Json })
        $authEvents = @($events | Where-Object type -eq 'auth')
        $authEvents[0].state | Should -Be 'device-code'
        $authEvents[0].userCode | Should -Be 'ABCD-1234'
        $authEvents[1].state | Should -Be 'device-code'
        $authEvents[2].state | Should -Be 'cancelled'
        $errorEvent = @($events | Where-Object { $_.type -eq 'error' -and $_.requestId -eq 'c1' })
        $errorEvent[0].code | Should -Be 'not-authenticated'
        $models = @($events | Where-Object { $_.type -eq 'models' -and $_.requestId -eq 'm1' })
        @($models[0].models).Count | Should -Be 0
    }
}

Describe 'Copilot .NET MCP bridge helper' {
    It 'starts loopback-only and serves initialize and tool listing with the ALM4Dataverse instructions' {
        $env:ALM4DATAVERSE_MCP_HTTP_TOKEN = 'test-mcp-token'
        $env:ALM4DATAVERSE_COPILOT_HELPER_ARGS = (@('--port', '0') | ConvertTo-Json -Compress)
        $compiledDirectory = Join-Path $TestDrive 'compiled'
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $script:powerShellPath
        $startInfo.Arguments = '-NoLogo -NoProfile -NonInteractive -File "' + $script:loaderPath.Replace('"', '\"') + '" -HelperSource "' + $script:mcpPath.Replace('"', '\"') + '" -CompiledDirectory "' + $compiledDirectory.Replace('"', '\"') + '" -EntryType "Alm4Dataverse.Copilot.McpBridgeEntry" -EntryMethod "RunMcpBridge"'
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.RedirectStandardInput = $false
        $process = [System.Diagnostics.Process]::new()
        $process.StartInfo = $startInfo
        [void]$process.Start()
        try {
            $task = $process.StandardOutput.ReadLineAsync()
            $task.Wait(15000) | Should -BeTrue
            if ($task.Result -notmatch '^MCP_HTTP_READY\s+(\d+)$') { throw "Unexpected MCP ready line: $($task.Result)" }
            $port = [int]$Matches[1]
            $url = 'http://127.0.0.1:' + $port + '/mcp'
            $unauthorized = Invoke-WebRequest -Uri $url -Method Post -ContentType 'application/json' -Body '{"jsonrpc":"2.0","id":1,"method":"initialize"}' -UseBasicParsing -SkipHttpErrorCheck
            $unauthorized.StatusCode | Should -Be 401
            $headers = @{ Authorization = 'Bearer test-mcp-token' }
            $origin = Invoke-WebRequest -Uri $url -Method Post -ContentType 'application/json' -Headers $headers -Body '{"jsonrpc":"2.0","id":1,"method":"initialize"}' -UseBasicParsing -SkipHttpErrorCheck
            $origin.StatusCode | Should -Be 200
            $initializeBody = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}'
            $initialized = Invoke-WebRequest -Uri $url -Method Post -ContentType 'application/json' -Headers $headers -Body $initializeBody -UseBasicParsing -SkipHttpErrorCheck
            $initialized.StatusCode | Should -Be 200
            $parsed = $initialized.Content | ConvertFrom-Json
            $parsed.result.serverInfo.name | Should -Be 'alm4dataverse-setup'
            $parsed.result.instructions | Should -Match 'ALM4Dataverse'
            $parsed.result.instructions | Should -Match 'project dashboard'
            $tools = Invoke-WebRequest -Uri $url -Method Post -ContentType 'application/json' -Headers $headers -Body '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' -UseBasicParsing -SkipHttpErrorCheck
            $tools.StatusCode | Should -Be 200
            $names = @(($tools.Content | ConvertFrom-Json).result.tools | ForEach-Object name)
            $names | Should -Contain 'get_setup_context'
            $names | Should -Contain 'list_actions'
            $names | Should -Contain 'read_repository_file'
            $names | Should -Contain 'propose_plan'
            $names | Should -Contain 'get_plan_status'

            $sendRaw = {
                param([string]$RequestText)
                $client = [System.Net.Sockets.TcpClient]::new()
                try {
                    $client.ReceiveTimeout = 5000
                    $client.SendTimeout = 5000
                    $client.Connect('127.0.0.1', $port)
                    $stream = $client.GetStream()
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes($RequestText)
                    $stream.Write($bytes, 0, $bytes.Length)
                    $stream.Flush()
                    $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8)
                    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
                }
                finally { $client.Dispose() }
            }
            $commonHead = "Host: 127.0.0.1:$port`r`nAuthorization: Bearer test-mcp-token`r`nConnection: close`r`n"
            $json = '{"jsonrpc":"2.0","id":7,"method":"ping"}'
            $split = [int]($json.Length / 2)
            $chunk1 = $json.Substring(0, $split)
            $chunk2 = $json.Substring($split)
            $chunkedBody = $chunk1.Length.ToString('x') + "`r`n" + $chunk1 + "`r`n" + $chunk2.Length.ToString('x') + "`r`n" + $chunk2 + "`r`n0`r`n`r`n"
            $chunkedResponse = & $sendRaw ("POST /mcp HTTP/1.1`r`n" + $commonHead + "Transfer-Encoding: chunked`r`n`r`n" + $chunkedBody)
            $chunkedResponse | Should -Match '^HTTP/1\.1 200'
            $chunkedResponse | Should -Match '"id":7'

            $negativeLength = & $sendRaw ("POST /mcp HTTP/1.1`r`n" + $commonHead + "Content-Length: -1`r`n`r`n{}")
            $negativeLength | Should -Match '^HTTP/1\.1 400'
            $invalidLength = & $sendRaw ("POST /mcp HTTP/1.1`r`n" + $commonHead + "Content-Length: nope`r`n`r`n{}")
            $invalidLength | Should -Match '^HTTP/1\.1 400'
            $zeroLength = & $sendRaw ("POST /mcp HTTP/1.1`r`n" + $commonHead + "Content-Length: 0`r`n`r`n")
            $zeroLength | Should -Match '^HTTP/1\.1 400'
            $missingLength = & $sendRaw ("POST /mcp HTTP/1.1`r`n" + $commonHead + "`r`n{}")
            $missingLength | Should -Match '^HTTP/1\.1 411'
            $unsupportedEncoding = & $sendRaw ("POST /mcp HTTP/1.1`r`n" + $commonHead + "Transfer-Encoding: gzip`r`n`r`n{}")
            $unsupportedEncoding | Should -Match '^HTTP/1\.1 501'
            $bothLengths = & $sendRaw ("POST /mcp HTTP/1.1`r`n" + $commonHead + "Content-Length: 2`r`nTransfer-Encoding: chunked`r`n`r`n{}")
            $bothLengths | Should -Match '^HTTP/1\.1 400'
            $tooLarge = & $sendRaw ("POST /mcp HTTP/1.1`r`n" + $commonHead + "Content-Length: 2000000`r`n`r`n")
            $tooLarge | Should -Match '^HTTP/1\.1 413'
            $badChunked = & $sendRaw ("POST /mcp HTTP/1.1`r`n" + $commonHead + "Transfer-Encoding: chunked`r`n`r`nzz`r`n`r`n")
            $badChunked | Should -Match '^HTTP/1\.1 400'
        }
        finally {
            if (-not $process.HasExited) { try { $process.Kill() } catch { Write-Verbose 'The MCP bridge child had already stopped.' } }
            $process.Dispose()
            $env:ALM4DATAVERSE_MCP_HTTP_TOKEN = $null
            $env:ALM4DATAVERSE_COPILOT_HELPER_ARGS = $null
        }
    }
}

Describe 'Copilot helper source compiler' {
    BeforeAll {
        . $script:loaderPath
    }

    It 'compiles helper source into a keyed cache and reuses the compiled DLL' {
        $referenceDirectory = Join-Path $PSHOME 'ref'
        if (-not (Test-Path -LiteralPath (Join-Path $referenceDirectory 'System.Runtime.dll') -PathType Leaf)) {
            Set-ItResult -Skipped -Because 'PowerShell reference assemblies are unavailable.'
            return
        }
        $compiledDirectory = Join-Path $TestDrive 'compiled'
        $dependencyDirectory = Join-Path $TestDrive 'empty-dependencies'
        [void][System.IO.Directory]::CreateDirectory($dependencyDirectory)
        $first = Compile-SetupCopilotLoaderHelper -SourcePath $script:mcpPath -CompiledDirectory $compiledDirectory -DependencyDirectory $dependencyDirectory -ReferenceDirectory $referenceDirectory
        $second = Compile-SetupCopilotLoaderHelper -SourcePath $script:mcpPath -CompiledDirectory $compiledDirectory -DependencyDirectory $dependencyDirectory -ReferenceDirectory $referenceDirectory
        $first | Should -Be $second
        @(Get-SetupCopilotLoaderReferencePaths -DependencyDirectory $dependencyDirectory -ReferenceDirectory $referenceDirectory) | Should -Contain (Join-Path $referenceDirectory 'netstandard.dll')
        Test-Path -LiteralPath $first -PathType Leaf | Should -BeTrue
        $first | Should -Match 'CopilotMcpBridgeHelper\.[0-9a-f]{64}\.dll$'
    }

    It 'reports compile errors without leaving a partial output' {
        $badSource = Join-Path $TestDrive 'BrokenHelper.cs'
        Set-Content -LiteralPath $badSource -Value 'public class BrokenHelper {'
        $compiledDirectory = Join-Path $TestDrive 'broken-compiled'
        { Compile-SetupCopilotLoaderHelper -SourcePath $badSource -CompiledDirectory $compiledDirectory } | Should -Throw '*could not be compiled*'
        @(Get-ChildItem -LiteralPath $compiledDirectory -Filter '*.dll' -File -ErrorAction SilentlyContinue).Count | Should -Be 0
        $output = & $script:powerShellPath -NoLogo -NoProfile -NonInteractive -File $script:loaderPath -HelperSource $badSource -CompiledDirectory (Join-Path $TestDrive 'child-compiled') -EntryType 'Alm4Dataverse.Copilot.McpBridgeEntry' -EntryMethod 'RunMcpBridge' 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($output -join "`n") | Should -Match 'could not be compiled'
    }

    It 'fingerprints dependency folders and finds host compile references' {
        $dependencyDirectory = Join-Path $TestDrive 'dependencies'
        [void][System.IO.Directory]::CreateDirectory($dependencyDirectory)
        Set-Content -LiteralPath (Join-Path $dependencyDirectory 'Dependency.dll') -Value 'fixture'
        $fingerprint = Get-SetupCopilotLoaderDirectoryFingerprint -Path $dependencyDirectory
        $fingerprint | Should -Be (Get-SetupCopilotLoaderDirectoryFingerprint -Path $dependencyDirectory)
        $fingerprint | Should -Match '^[0-9a-f]{64}$'
        Set-Content -LiteralPath (Join-Path $dependencyDirectory '.managed-sdk.sha256') -Value 'pinned-content'
        Get-SetupCopilotLoaderDirectoryFingerprint -Path $dependencyDirectory | Should -Be 'marker:pinned-content'
        @(Get-SetupCopilotLoaderReferencePaths -DependencyDirectory $dependencyDirectory) | Should -Contain (Join-Path (Resolve-Path -LiteralPath $dependencyDirectory).Path 'Dependency.dll')
        (Get-SetupCopilotLoaderSha256 -Text 'abc') | Should -Be 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
    }

    It 'loads a compiled helper into a collectible load context and rejects a missing source' {
        $compiledDirectory = Join-Path ([System.IO.Path]::GetTempPath()) ('copilot-loader-load-' + [guid]::NewGuid().ToString('n'))
        $loadContext = $null
        try {
            $loaded = Get-SetupCopilotLoaderAssembly -HelperSource $script:mcpPath -CompiledDirectory $compiledDirectory
            $loadContext = $loaded.LoadContext
            $loaded.Collectible | Should -BeTrue
            $loaded.Assembly.GetName().Name | Should -Be 'CopilotMcpBridgeHelper'
            $loaded = $null
        }
        finally {
            if ($null -ne $loadContext) {
                $loadContext.Unload()
                $loadContext = $null
                [GC]::Collect()
                [GC]::WaitForPendingFinalizers()
                [GC]::Collect()
            }
            Remove-Item -LiteralPath $compiledDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
        { Get-SetupCopilotLoaderAssembly -HelperSource (Join-Path $TestDrive 'missing.cs') -CompiledDirectory (Join-Path $TestDrive 'compiled') } | Should -Throw '*was not found*'
    }

    It 'runs helper entry points in-process and reports invalid entries' {
        $source = Join-Path $TestDrive 'ProbeHelper.cs'
        Set-Content -LiteralPath $source -Value @'
public static class ProbeHelper
{
    public static int Run(string[] args) { return args.Length == 0 ? 7 : args.Length; }
    public static int Zero() { return 0; }
}
'@
        $compiledDirectory = Join-Path ([System.IO.Path]::GetTempPath()) ('copilot-entry-' + [guid]::NewGuid().ToString('n'))
        $savedArgs = $env:ALM4DATAVERSE_COPILOT_HELPER_ARGS
        try {
            $env:ALM4DATAVERSE_COPILOT_HELPER_ARGS = $null
            (Invoke-SetupCopilotLoaderEntryPoint -HelperSource $source -CompiledDirectory $compiledDirectory -EntryType 'ProbeHelper' -EntryMethod 'Run' -DefineConstants @('PROBE')) | Should -Be 7
            $env:ALM4DATAVERSE_COPILOT_HELPER_ARGS = '["one","two"]'
            (Invoke-SetupCopilotLoaderEntryPoint -HelperSource $source -CompiledDirectory $compiledDirectory -EntryType 'ProbeHelper' -EntryMethod 'Run') | Should -Be 2
            (Invoke-SetupCopilotLoaderEntryPoint -HelperSource $source -CompiledDirectory $compiledDirectory -EntryType 'ProbeHelper' -EntryMethod 'Zero') | Should -Be 0
            (Invoke-SetupCopilotLoaderEntryPoint -HelperSource $source -CompiledDirectory $compiledDirectory -EntryType 'ProbeHelper' -EntryMethod 'Missing') | Should -Be 1
            (Invoke-SetupCopilotLoaderEntryPoint -HelperSource $source -CompiledDirectory $compiledDirectory -EntryType 'NoSuchType' -EntryMethod 'Run') | Should -Be 1
            (Invoke-SetupCopilotLoaderEntryPoint) | Should -Be 1
        }
        finally {
            $env:ALM4DATAVERSE_COPILOT_HELPER_ARGS = $savedArgs
        }
        $emptySource = Join-Path $TestDrive 'EmptyHelper.cs'
        Set-Content -LiteralPath $emptySource -Value ' '
        { Compile-SetupCopilotLoaderHelper -SourcePath $emptySource -CompiledDirectory $compiledDirectory } | Should -Throw '*is empty*'
        { Compile-SetupCopilotLoaderHelper -SourcePath $source -CompiledDirectory $compiledDirectory -ReferenceDirectory (Join-Path $TestDrive 'missing-refs') } | Should -Throw '*reference folder was not found*'
    }
}

Describe 'Copilot helper repository containment' {
    BeforeAll {
        . $script:loaderPath
        $script:containmentRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('copilot-containment-' + [guid]::NewGuid().ToString('n'))
        [void][System.IO.Directory]::CreateDirectory($script:containmentRoot)
        $script:containmentCompiled = Join-Path $script:containmentRoot 'compiled'
        $script:sidecarLoaded = Get-SetupCopilotLoaderAssembly -HelperSource $script:sidecarPath -CompiledDirectory $script:containmentCompiled
        $script:mcpLoaded = Get-SetupCopilotLoaderAssembly -HelperSource $script:mcpPath -CompiledDirectory $script:containmentCompiled
    }

    AfterAll {
        $sidecarContext = $script:sidecarLoaded.LoadContext
        $mcpContext = $script:mcpLoaded.LoadContext
        $script:sidecarLoaded = $null
        $script:mcpLoaded = $null
        if ($null -ne $sidecarContext) { try { $sidecarContext.Unload() } catch { Write-Verbose 'Sidecar containment load context was already unloaded.' } }
        if ($null -ne $mcpContext) { try { $mcpContext.Unload() } catch { Write-Verbose 'MCP containment load context was already unloaded.' } }
        $sidecarContext = $null
        $mcpContext = $null
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
        Remove-Item -LiteralPath $script:containmentRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'rejects reserved repository folders case-insensitively in both helpers' {
        $sidecarType = $script:sidecarLoaded.Assembly.GetType('Alm4Dataverse.Copilot.CopilotProtocol', $true)
        $sidecarNormalize = $sidecarType.GetMethod('NormalizeRepositoryRelativePath', [System.Reflection.BindingFlags]'Public,Static')
        $mcpType = $script:mcpLoaded.Assembly.GetType('Alm4Dataverse.Copilot.McpBridgeEntry', $true)
        $mcpNormalize = $mcpType.GetMethod('NormalizeRepositoryRelativePath', [System.Reflection.BindingFlags]'NonPublic,Static')

        $rejected = @('.GIT/config', '.Alm4Dataverse/state.json')
        if ($IsWindows -or $env:OS -eq 'Windows_NT') {
            $rejected += @('.git./config', '.alm4dataverse /state.json', 'hooks./pre-deploy.ps1')
        }
        foreach ($case in $rejected) {
            { $sidecarNormalize.Invoke($null, [object[]]@($case)) } | Should -Throw '*reserved folders*'
            { $mcpNormalize.Invoke($null, [object[]]@($case)) } | Should -Throw '*reserved folders*'
        }
        $sidecarNormalize.Invoke($null, [object[]]@('hooks/pre-deploy.ps1')) | Should -Be 'hooks/pre-deploy.ps1'
        $mcpNormalize.Invoke($null, [object[]]@('hooks/pre-deploy.ps1')) | Should -Be 'hooks/pre-deploy.ps1'
    }

    It 'rejects repository links in both helper containment checks' {
        $repo = Join-Path $script:containmentRoot ('repo-' + [guid]::NewGuid().ToString('n'))
        $outside = Join-Path $script:containmentRoot ('outside-' + [guid]::NewGuid().ToString('n'))
        [void][System.IO.Directory]::CreateDirectory($repo)
        [void][System.IO.Directory]::CreateDirectory($outside)
        Set-Content -LiteralPath (Join-Path $outside 'secret.txt') -Value 'outside secret' -Encoding utf8
        $useWindowsLinks = ($IsWindows -or $env:OS -eq 'Windows_NT')
        $linkPath = Join-Path $repo 'linked'
        $linkCreated = $false
        try {
            if ($useWindowsLinks) {
                & cmd.exe /d /c mklink /J "$linkPath" "$outside" | Out-Null
                $linkCreated = Test-Path -LiteralPath $linkPath
            }
            else {
                [void][System.IO.Directory]::CreateSymbolicLink($linkPath, $outside)
                $linkCreated = Test-Path -LiteralPath $linkPath
            }
            $linkCreated | Should -BeTrue

            $sidecarType = $script:sidecarLoaded.Assembly.GetType('Alm4Dataverse.Copilot.CopilotProtocol', $true)
            $sidecarContained = $sidecarType.GetMethod('NormalizeRepositoryPathContained', [System.Reflection.BindingFlags]'Public,Static')
            $sidecarArguments = [object[]]::new(2)
            $sidecarArguments[0] = [string]$repo
            $sidecarArguments[1] = [string]'linked/secret.txt'
            { $sidecarContained.Invoke($null, $sidecarArguments) } | Should -Throw '*symbolic link or junction*'

            $mcpType = $script:mcpLoaded.Assembly.GetType('Alm4Dataverse.Copilot.McpBridgeEntry', $true)
            $mcpReparse = $mcpType.GetMethod('EnsureNoRepositoryReparsePoints', [System.Reflection.BindingFlags]'NonPublic,Static')
            $rootFull = [System.IO.Path]::GetFullPath($repo).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
            $candidate = [System.IO.Path]::GetFullPath((Join-Path $rootFull 'linked/secret.txt'))
            $mcpArguments = [object[]]::new(2)
            $mcpArguments[0] = [string]$rootFull
            $mcpArguments[1] = [string]$candidate
            { $mcpReparse.Invoke($null, $mcpArguments) } | Should -Throw '*symbolic link or junction*'
        }
        finally {
            if ($linkCreated) {
                try {
                    if ($useWindowsLinks) { & cmd.exe /d /c rmdir "$linkPath" | Out-Null }
                    else { [System.IO.Directory]::Delete($linkPath) }
                }
                catch { Write-Verbose 'Could not remove the repository containment junction.' }
            }
            Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $outside -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
