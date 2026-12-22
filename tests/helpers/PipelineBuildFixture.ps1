. (Join-Path $PSScriptRoot 'PesterMockHelpers.ps1')

function Initialize-BuildArtifactsFixture {
    <#
    .SYNOPSIS
        Creates the build fixture and the external-command mocks every build test shares.
    .DESCRIPTION
        Creates source and artifact directories under the test drive, redirects action output
        there, and mocks the tools build.ps1 calls. Tests that simulate parallel work add their
        own ForEach-Object mock afterwards; it is deliberately absent here because a mock is
        invoked once per pipeline item, so the real-parallel tests could not delegate to the
        real cmdlet through it.
        The real commands are captured before they are mocked. Pester 6 fails an unmatched
        filtered mock instead of calling the original command, and a module-qualified call
        inside a mock reaches that mock again, so the catch-all mocks delegate through the
        captures.
    #>
    $null = Get-PesterRealCommand -Name Test-Path
    $null = Get-PesterRealCommand -Name Get-Command
    $null = Get-PesterRealCommand -Name Copy-Item
    $null = Get-PesterRealCommand -Name ForEach-Object
    $script:savedEnvironment = @{
        GITHUB_STEP_SUMMARY             = $env:GITHUB_STEP_SUMMARY
        TF_BUILD                        = $env:TF_BUILD
        ALM_BUILD_TEST_REAL_PARALLEL    = $env:ALM_BUILD_TEST_REAL_PARALLEL
        ALM_BUILD_TEST_MODULE_PATH      = $env:ALM_BUILD_TEST_MODULE_PATH
        ALM_BUILD_TEST_REQUIRE_PACK_COMMAND = $env:ALM_BUILD_TEST_REQUIRE_PACK_COMMAND
        ALM_BUILD_TEST_PACK_COMMAND_RESOLVED = $env:ALM_BUILD_TEST_PACK_COMMAND_RESOLVED
        ALM_BUILD_TEST_PARALLEL_COMMAND_STAGE = $env:ALM_BUILD_TEST_PARALLEL_COMMAND_STAGE
        ALM_BUILD_TEST_PACKAGE_DIRECTORY = $env:ALM_BUILD_TEST_PACKAGE_DIRECTORY
        sub                             = $env:sub
        rg                              = $env:rg
    }
    $env:ALM_BUILD_TEST_REAL_PARALLEL = $null
    $env:ALM_BUILD_TEST_MODULE_PATH = $null
    $env:ALM_BUILD_TEST_REQUIRE_PACK_COMMAND = $null
    $env:ALM_BUILD_TEST_PACK_COMMAND_RESOLVED = $null
    $env:ALM_BUILD_TEST_PARALLEL_COMMAND_STAGE = $null
    $env:ALM_BUILD_TEST_PACKAGE_DIRECTORY = $null
    $env:sub = 'test-subscription'
    $env:rg = 'test-resource-group'
    $script:savedExitCode = $global:LASTEXITCODE
    $fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    $script:sourceDirectory = Join-Path $fixtureRoot 'source'
    $script:artifactDirectory = Join-Path $fixtureRoot 'artifacts'
    New-Item -ItemType Directory -Path (Join-Path $script:sourceDirectory 'data'), (Join-Path $script:sourceDirectory 'solutions/Example/Other'), (Join-Path $script:sourceDirectory 'plugins'), (Join-Path $script:artifactDirectory 'solutions') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'solutions/Example/Other/Solution.xml') -Value '<ImportExportXml><SolutionManifest><Version>1.0.0.0</Version></SolutionManifest></ImportExportXml>'
    Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'data/example.txt') -Value 'asset'
    Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'plugins/Example.dll') -Value 'plugin'
    Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'plugins/Second.dll') -Value 'plugin'
    Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
solutions = @(@{ name = 'Example'; solutionCheck = @{} })
assets = @('data')
hooks = @{}
}
'@
    $env:GITHUB_STEP_SUMMARY = Join-Path $fixtureRoot 'job-summary.md'
    $env:TF_BUILD = 'True'
    Mock Compress-DataverseSolutionFile {
        if (-not [string]::IsNullOrWhiteSpace($MappingFile)) {
            [AlmBuildMappingTestCapture]::MappingPath = $MappingFile
            [AlmBuildMappingTestCapture]::MappingXml = Get-Content -LiteralPath $MappingFile -Raw
        }
        $archive = [System.IO.Compression.ZipFile]::Open($OutputPath, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entry = $archive.CreateEntry('Other/Solution.xml')
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            try { $writer.Write('<Solution/>') }
            finally { $writer.Dispose() }
        }
        finally { $archive.Dispose() }
    }
    Mock Register-AlmSolutionContent {}
    Mock Copy-AlmSharedRuntime { New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null }
    Mock Copy-Item { Invoke-PesterRealCommand -Name Copy-Item -Parameters $PesterBoundParameters }
    Mock Get-Module {
        if ($env:ALM_BUILD_TEST_REQUIRE_PACK_COMMAND -eq 'true' -and $env:ALM_BUILD_TEST_PACK_COMMAND_RESOLVED -ne 'true') {
            throw 'Pack command was not resolved before module lookup.'
        }
        [pscustomobject]@{
            Path        = $env:ALM_BUILD_TEST_MODULE_PATH
            Version     = [version]'3.0.4'
            PrivateData = @{ PSData = @{ Prerelease = 'preview.1' } }
        }
    } -ParameterFilter { $Name -eq 'Rnwood.Dataverse.Data.PowerShell' }
    Mock Get-Module {
        [pscustomobject]@{
            Path        = ''
            Version     = [version]'5.5.0'
            PrivateData = @{ PSData = @{} }
        }
    } -ParameterFilter { $Name -eq 'Az.Accounts' }
    Mock Get-Command {
        $env:ALM_BUILD_TEST_PACK_COMMAND_RESOLVED = 'true'
        [pscustomobject]@{
            Name = 'Compress-DataverseSolutionFile'
            Parameters = @{ MappingFile = [pscustomobject]@{ Name = 'MappingFile' } }
        }
    } -ParameterFilter { $Name -eq 'Compress-DataverseSolutionFile' }
    Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-TestDotnet' } } -ParameterFilter { $Name -eq 'dotnet' }
    Mock Test-Path { $true } -ParameterFilter {
        $candidatePath = if ($null -ne $LiteralPath) { [string]$LiteralPath } else { [string]$Path }
        $candidatePath -match '[\\/]\.alm4dataverse[\\/]tools$'
    }
    Mock Test-Path { Invoke-PesterRealCommand -Name Test-Path -Parameters $PesterBoundParameters }
    Mock Invoke-TestDotnet { $global:LASTEXITCODE = 0; 'microsoft.powerapps.cli.tool 2.16.1+build pac' }
    Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-TestPac' } } -ParameterFilter { $Name -eq 'pac' }
    Mock Get-Command { Invoke-PesterRealCommand -Name Get-Command -Parameters $PesterBoundParameters }
    Mock Invoke-TestPac { $global:LASTEXITCODE = 0; 'Critical: 0'; 'High: 1'; 'Low: 2' }
    Mock Initialize-PacAuthentication {}
}

function Restore-BuildArtifactsFixture {
    <#
    .SYNOPSIS
        Restores the process state that Initialize-BuildArtifactsFixture saved.
    #>
    foreach ($name in $script:savedEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $script:savedEnvironment[$name])
    }
    $global:LASTEXITCODE = $script:savedExitCode
    Remove-Variable -Name ALM_BUILD_TEST_PAC_PACK_ARGUMENTS -Scope Global -ErrorAction SilentlyContinue
    Remove-Variable -Name ALM_BUILD_TEST_CAPTURED_MAPPING_PATH, ALM_BUILD_TEST_CAPTURED_MAPPING_XML -Scope Global -ErrorAction SilentlyContinue
}

