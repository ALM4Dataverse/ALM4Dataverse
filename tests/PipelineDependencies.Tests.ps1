BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $PSScriptRoot 'helpers/PesterMockHelpers.ps1')
    if (-not ('AlmDependencyImportCapture' -as [type])) {
        Add-Type -TypeDefinition @'
public static class AlmDependencyImportCapture
{
    public static System.Collections.Generic.List<string> ImportOrder { get; set; }
}
'@
    }

    # Seed the NuGet cache with the default library so dependency-installation
    # tests do not download packages or consume their Invoke-WebRequest mocks.
    $script:nugetCache = Join-Path $TestDrive 'nuget-cache'
    $framework = @(Get-AlmNuGetTargetFramework)[0]
    $assemblyDirectory = Join-Path $script:nugetCache "DotLiquid/2.3.260/lib/$framework"
    New-Item -ItemType Directory -Path $assemblyDirectory -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $assemblyDirectory 'DotLiquid.dll') -Value 'test fixture'

    function dotnet {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($Verb, $Operation, $PackageName)
    }
    function Get-TestNodeLink {
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter(Mandatory)][string]$Target
        )

        if ($IsWindows) {
            Copy-Item -LiteralPath $Target -Destination $Path
            return
        }

        New-Item -ItemType SymbolicLink -Path $Path -Target $Target | Out-Null
    }
    function Get-TestNodeRuntime {
        $nodeCommand = Get-Command node -ErrorAction Stop
        $versionOutput = @(& $nodeCommand.Source --version 2>&1)
        if ($LASTEXITCODE -ne 0 -or $versionOutput.Count -ne 1 -or $versionOutput[0] -notmatch '^v(\d+\.\d+\.\d+)$') {
            throw 'A working Node.js command is required for dependency tests.'
        }

        [pscustomobject]@{
            Path = $nodeCommand.Source
            Version = [version]$Matches[1]
        }
    }
    function New-TestDotNetScript {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an isolated test executable under Pester TestDrive.')]
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter(Mandatory)][string]$SdkMajor,
            [string]$PacVersion = '2.16.1'
        )

        New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
        if ($IsWindows) {
            $content = @'
@echo off
if "%1"=="--list-sdks" (
  echo __SDK__.0.404 [C:\fake\sdk]
  exit /b 0
)
if "%1"=="tool" if "%2"=="list" (
  echo microsoft.powerapps.cli.tool __PAC__ pac
  exit /b 0
)
exit /b 0
'@
            $content = $content.Replace('__SDK__', $SdkMajor).Replace('__PAC__', $PacVersion)
            [System.IO.File]::WriteAllText($Path, $content)
            return
        }

        $content = @'
#!/bin/sh
if [ "$1" = "--list-sdks" ]; then
  echo "__SDK__.0.404 [/fake/sdk]"
  exit 0
fi
if [ "$1" = "tool" ] && [ "$2" = "list" ]; then
  echo "microsoft.powerapps.cli.tool __PAC__ pac"
  exit 0
fi
exit 0
'@
        $content = ($content.Replace('__SDK__', $SdkMajor).Replace('__PAC__', $PacVersion)) + "`n"
        [System.IO.File]::WriteAllText($Path, $content)
        [System.IO.File]::SetUnixFileMode($Path, [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite -bor [System.IO.UnixFileMode]::UserExecute)
    }
    function New-TestDotNetInstallScript {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an isolated test installer script under Pester TestDrive.')]
        param([Parameter(Mandatory)][string]$Path)

        if ($IsWindows) {
            $content = @'
param([string]$Channel, [string]$InstallDir, [switch]$NoPath)
$global:LASTEXITCODE = 0
New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
$dotnetScript = @"
@echo off
if "%1"=="--list-sdks" (
  echo 10.0.404 [C:\fake\sdk]
  exit /b 0
)
if "%1"=="tool" if "%2"=="list" (
  echo microsoft.powerapps.cli.tool 2.17.1 pac
  exit /b 0
)
exit /b 0
"@
Set-Content -LiteralPath (Join-Path $InstallDir 'dotnet.cmd') -Value $dotnetScript -Encoding ascii
'@
            [System.IO.File]::WriteAllText($Path, $content)
            return
        }

        $content = @'
#!/bin/sh
install_dir=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --install-dir) install_dir="$2"; shift 2 ;;
    *) shift ;;
  esac
done
mkdir -p "$install_dir"
cat > "$install_dir/dotnet" <<'EOF'
#!/bin/sh
if [ "$1" = "--list-sdks" ]; then
  echo "10.0.404 [/fake/sdk]"
  exit 0
fi
if [ "$1" = "tool" ] && [ "$2" = "list" ]; then
  echo "microsoft.powerapps.cli.tool 2.17.1 pac"
  exit 0
fi
exit 0
EOF
chmod +x "$install_dir/dotnet"
'@
        [System.IO.File]::WriteAllText($Path, $content + "`n")
    }
}

Describe 'Dependency installation' {
    BeforeEach {
        # Installation updates PATH and action path files; keep those effects local while mocks
        # prevent package installation and the fixture directory owns lock/config writes.
        $script:savedEnvironment = @{
            PATH = $env:PATH
            GITHUB_PATH = $env:GITHUB_PATH
            GITHUB_ENV = $env:GITHUB_ENV
            GITLAB_ENV = $env:GITLAB_ENV
            GITLAB_CI = $env:GITLAB_CI
            DOTNET_ROOT = $env:DOTNET_ROOT
            TF_BUILD = $env:TF_BUILD
            PSModulePath = $env:PSModulePath
            ALM4DATAVERSE_NUGET_CACHE = $env:ALM4DATAVERSE_NUGET_CACHE
            FAKE_FABRIC_PYTHON_LOG = $env:FAKE_FABRIC_PYTHON_LOG
            LOCALAPPDATA = $env:LOCALAPPDATA
            ProgramFiles = $env:ProgramFiles
            'ProgramFiles(x86)' = ${env:ProgramFiles(x86)}
            PAC_TEST_ARGS = $env:PAC_TEST_ARGS
            TEST_PAC_BAD_VERSION = $env:TEST_PAC_BAD_VERSION
            ALM_TEST_DOTNET_SOURCE = $env:ALM_TEST_DOTNET_SOURCE
        }
        $script:savedHome = $HOME
        $script:savedExitCode = $global:LASTEXITCODE
        $env:ALM4DATAVERSE_NUGET_CACHE = $script:nugetCache
        $env:TEST_PAC_BAD_VERSION = 'false'
        # Exercise the default .NET tool path in shared tests; the Windows MSI launcher
        # has dedicated cases below.
        Mock Test-AlmOperatingSystemWindows { $false }
        # Pester 6 fails an unmatched filtered mock instead of calling the real command, so
        # capture it and delegate unlisted names through the capture.
        $null = Get-PesterRealCommand -Name Get-Command
        $script:dependencyDirectory = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:dependencyDirectory -Force | Out-Null
        $env:GITHUB_PATH = Join-Path $script:dependencyDirectory 'github-path.txt'
        $env:GITHUB_ENV = Join-Path $script:dependencyDirectory 'github-env.txt'
        $env:GITLAB_ENV = $null
        $env:GITLAB_CI = $null
        $env:DOTNET_ROOT = $null
        Set-Content -LiteralPath $env:GITHUB_ENV -Value ''
        $env:ALM_TEST_DOTNET_SOURCE = 'dotnet'
        $env:TF_BUILD = 'True'
        Mock Install-Module {
            $version = switch ($Name) {
                'Az.Accounts' { '5.5.5' }
                'Az.Resources' { '2.0.0' }
                default { '4.1.1-preview.1' }
            }
            [pscustomobject]@{ Name = $Name; Version = $version }
        }
        Mock Get-InstalledModule { [pscustomobject]@{ InstalledLocation = (Join-Path $TestDrive 'mock-module') } }
        Mock Import-Module {} -ParameterFilter { $Name -like '*mock-module*' }
        Mock Get-Module { [pscustomobject]@{ Version = [version]'5.5.5'; Prerelease = '' } } -ParameterFilter { $Name -eq 'Az.Accounts' }
        Mock Get-Module { [pscustomobject]@{ Version = [version]'2.0.0'; Prerelease = '' } } -ParameterFilter { $Name -eq 'Az.Resources' }

        Mock Get-Module {
            $version = switch ($Name) {
                'PnP.PowerShell' { [version]'3.5.0' }
                'Az.Accounts' { [version]'5.5.5' }
                'Az.Resources' { [version]'2.0.0' }
                default { [version]'4.1.1' }
            }
            $prerelease = if ($Name -eq 'Rnwood.Dataverse.Data.PowerShell') { 'preview.1' } else { '' }
            [pscustomobject]@{ Version = $version; Prerelease = $prerelease }
        } -ParameterFilter { $Name -in @('PnP.PowerShell', 'Az.Accounts', 'Az.Resources', 'Rnwood.Dataverse.Data.PowerShell') }
        Mock Get-Command { [pscustomobject]@{ Source = $env:ALM_TEST_DOTNET_SOURCE } } -ParameterFilter { $Name -eq 'dotnet' }
        Mock Get-Command { Invoke-PesterRealCommand -Name Get-Command -Parameters $PesterBoundParameters }
        Mock Test-Path {
            param($Path, $LiteralPath)
            $testPath = if ($Path) { $Path } else { $LiteralPath }
            if ($testPath -match '[\\/]\.alm4dataverse[\\/]tools' -and $testPath -notmatch '[\\/]dotnet-\d+') {
                return $true
            }
            $fullPath = if ([System.IO.Path]::IsPathRooted($testPath)) {
                [System.IO.Path]::GetFullPath($testPath)
            }
            else {
                [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $testPath))
            }
            [System.IO.File]::Exists($fullPath) -or [System.IO.Directory]::Exists($fullPath)
        }
        Mock dotnet {
            $global:LASTEXITCODE = 0
            if ($Verb -eq '--list-sdks') { return '10.0.404 [C:\fake\sdk]' }
            'microsoft.powerapps.cli.tool 2.16.1 pac'
        }
        Push-Location $script:dependencyDirectory
    }

    AfterEach {
        Pop-Location
        foreach ($name in $script:savedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedEnvironment[$name])
        }
        Set-Variable -Name HOME -Value $script:savedHome -Scope Global -Force
        $global:LASTEXITCODE = $script:savedExitCode
        [AlmDependencyImportCapture]::ImportOrder = $null
    }

    It 'accepts selector <Selector> when the resolved version meets the minimum' -ForEach @(
        @{ Selector = '' }
        @{ Selector = 'prerelease' }
        @{ Selector = '4.1.1-preview.1' }
    ) {
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ scriptDependencies = @{ 'Rnwood.Dataverse.Data.PowerShell' = '$Selector' } }"
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Not -Throw
        Should -Invoke Get-InstalledModule -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'Rnwood.Dataverse.Data.PowerShell' -and
            $RequiredVersion -eq '4.1.1-preview.1' -and $AllowPrerelease
        }
        Should -Invoke dotnet -Times 1 -Exactly -ParameterFilter { $Operation -eq 'update' }
        (Get-Content -LiteralPath $env:GITHUB_PATH -Raw).Trim() | Should -Be (Join-Path $HOME '.alm4dataverse/tools')
    }

    It 'rejects a resolved version below the default minimum even for floating selectors' {
        Mock Install-Module {
            $version = if ($Name -eq 'Rnwood.Dataverse.Data.PowerShell') { '1.0.0' } else { '5.5.5' }
            [pscustomobject]@{ Name = $Name; Version = $version }
        }
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ scriptDependencies = @{ 'Rnwood.Dataverse.Data.PowerShell' = '' } }"
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*less than the default minimum*'
        Should -Invoke Get-InstalledModule -Times 0 -Exactly -ParameterFilter { $Name -eq 'Rnwood.Dataverse.Data.PowerShell' }
    }

    It 'uses the requested module version when installation also returns dependency modules' {
        Mock Install-Module {
            if ($Name -eq 'Az.Accounts') {
                return [pscustomobject]@{ Name = $Name; Version = '5.5.5' }
            }
            if ($Name -eq 'Az.Resources') {
                return @(
                    [pscustomobject]@{ Name = 'Az.Accounts'; Version = '5.5.6' }
                    [pscustomobject]@{ Name = $Name; Version = '2.0.0' }
                )
            }
            [pscustomobject]@{ Name = $Name; Version = '4.1.1-preview.1' }
        }
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ scriptDependencies = @{ 'Az.Resources' = '2.0.0' } }"

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Not -Throw

        Should -Invoke Get-InstalledModule -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'Az.Resources' -and $RequiredVersion -eq '2.0.0'
        }
    }

    It 'imports PnP before other modules and Az modules before Dataverse modules' {
        [AlmDependencyImportCapture]::ImportOrder = [System.Collections.Generic.List[string]]::new()
        Mock Install-Module { [pscustomobject]@{ Name = $Name; Version = '3.5.0' } } -ParameterFilter { $Name -eq 'PnP.PowerShell' }
        Mock Install-Module { [pscustomobject]@{ Name = $Name; Version = '5.5.5' } } -ParameterFilter { $Name -eq 'Az.Accounts' }
        Mock Install-Module { [pscustomobject]@{ Name = $Name; Version = '2.0.0' } } -ParameterFilter { $Name -eq 'Az.Resources' }
        Mock Install-Module { [pscustomobject]@{ Name = $Name; Version = '4.1.1-preview.1' } } -ParameterFilter { $Name -eq 'Rnwood.Dataverse.Data.PowerShell' }
        Mock Get-InstalledModule {
            [pscustomobject]@{ InstalledLocation = (Join-Path $TestDrive $Name) }
        } -ParameterFilter { $Name -in @('PnP.PowerShell', 'Az.Accounts', 'Az.Resources', 'Rnwood.Dataverse.Data.PowerShell') }
        Mock Import-Module { [AlmDependencyImportCapture]::ImportOrder.Add([string]$Name) } -ParameterFilter { $Name -like '*.psd1' }
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ scriptDependencies = @{ 'PnP.PowerShell' = '3.5.0'; 'Rnwood.Dataverse.Data.PowerShell' = '4.1.1-preview.1'; 'Az.Resources' = '2.0.0' } }"

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Not -Throw

        [AlmDependencyImportCapture]::ImportOrder | Should -HaveCount 4
        [AlmDependencyImportCapture]::ImportOrder[0] | Should -Match 'PnP.PowerShell'
        [AlmDependencyImportCapture]::ImportOrder[1] | Should -Match 'Az.Accounts'
        [AlmDependencyImportCapture]::ImportOrder[2] | Should -Match 'Az.Resources'
        [AlmDependencyImportCapture]::ImportOrder[3] | Should -Match 'Rnwood.Dataverse.Data.PowerShell'
    }

    It 'uses pinned lock-file module and CLI selectors' {
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{ pacCliVersion = "2.7.4" }'
        @{ scriptDependencies = @{ 'Rnwood.Dataverse.Data.PowerShell' = '4.1.1-preview.1' }; pacCliVersion = 'prerelease' } |
            ConvertTo-Json | Set-Content -LiteralPath 'scriptDependencies.lock.json'
        & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1')
        Should -Invoke Install-Module -Times 1 -Exactly -ParameterFilter { $RequiredVersion -eq '4.1.1-preview.1' -and $AllowPrerelease }
    }

    It 'does not resolve Node.js when no build was requested, even with code apps configured' {
        New-Item -ItemType Directory -Path (Join-Path $script:dependencyDirectory 'apps/code') -Force | Out-Null
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ nodeVersion = 'invalid'; solutions = @(@{ name = 'Contoso'; codeApps = @('apps/code') }) }"
        Mock Invoke-WebRequest {}

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Not -Throw
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'does not resolve Node.js for BUILD when no code apps are configured' {
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ nodeVersion = 'invalid'; solutions = @(@{ name = 'Contoso' }) }"
        Mock Invoke-WebRequest {}

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') -ForBuild } | Should -Not -Throw
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'validates nodeVersion only when BUILD has a configured code app' {
        New-Item -ItemType Directory -Path (Join-Path $script:dependencyDirectory 'apps/code') -Force | Out-Null
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ nodeVersion = 'invalid'; solutions = @(@{ name = 'Contoso'; codeApps = @('apps/code') }) }"
        Mock Invoke-WebRequest {}

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') -ForBuild } | Should -Throw '*nodeVersion*invalid*'
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'uses an installed Node version matching the configured <VersionKind>' -ForEach @(
        @{ VersionKind = 'major' }
        @{ VersionKind = 'exact version' }
    ) {
        $nodeRuntime = Get-TestNodeRuntime
        $versionSpecifier = if ($VersionKind -eq 'major') { [string]$nodeRuntime.Version.Major } else { $nodeRuntime.Version.ToString() }
        Set-Variable -Name HOME -Value $script:dependencyDirectory -Scope Global -Force
        New-Item -ItemType Directory -Path (Join-Path $script:dependencyDirectory 'apps/code') -Force | Out-Null
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ nodeVersion = '$versionSpecifier'; solutions = @(@{ name = 'Contoso'; codeApps = @('apps/code') }) }"
        Mock Get-Command { [pscustomobject]@{ Source = $nodeRuntime.Path } } -ParameterFilter { $Name -eq 'node' }
        Mock Get-Command { [pscustomobject]@{ Source = 'npm' } } -ParameterFilter { $Name -eq 'npm' }
        Mock Invoke-WebRequest {}

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') -ForBuild } | Should -Not -Throw
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'uses the newest cached Node version when the existing Node command is invalid' {
        $nodeRuntime = Get-TestNodeRuntime
        $platform = if ($IsWindows) { 'win-x64' } else { 'linux-x64' }
        $cachedDirectory = Join-Path $script:dependencyDirectory ".alm4dataverse/tools/node/v$($nodeRuntime.Version)-$platform"
        $cachedNodePath = Join-Path $cachedDirectory $(if ($IsWindows) { 'node.exe' } else { 'bin/node' })
        $cachedNpmPath = Join-Path $cachedDirectory $(if ($IsWindows) { 'npm.cmd' } else { 'bin/npm' })
        Set-Variable -Name HOME -Value $script:dependencyDirectory -Scope Global -Force
        New-Item -ItemType Directory -Path (Join-Path $script:dependencyDirectory 'apps/code'), (Split-Path -Parent $cachedNodePath), (Split-Path -Parent $cachedNpmPath) -Force | Out-Null
        Get-TestNodeLink -Path $cachedNodePath -Target $nodeRuntime.Path
        Set-Content -LiteralPath $cachedNpmPath -Value ''
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ nodeVersion = '$($nodeRuntime.Version.Major)'; solutions = @(@{ name = 'Contoso'; codeApps = @('apps/code') }) }"
        Mock Get-Command { [pscustomobject]@{ Source = 'pwsh' } } -ParameterFilter { $Name -eq 'node' }
        Mock Invoke-WebRequest {}

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') -ForBuild } | Should -Not -Throw
        (Get-Content -LiteralPath $env:GITHUB_PATH -Raw) -split "`r?`n" |
            Should -Contain (Split-Path -Parent $cachedNodePath)
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'accepts PAC selector <Selector>' -ForEach @(
        @{ Selector = '' }
        @{ Selector = 'prerelease' }
        @{ Selector = '2.7.4-preview.1' }
    ) {
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ pacCliVersion = '$Selector' }"
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Not -Throw
    }

    It 'installs PAC CLI on Windows with the configured MSI version' -Skip:(-not $IsWindows) {
        Mock Test-AlmOperatingSystemWindows { $true }
        $env:LOCALAPPDATA = Join-Path $script:dependencyDirectory 'LocalAppData'
        $pacDirectory = Join-Path $env:LOCALAPPDATA 'Microsoft\PowerAppsCLI'
        New-Item -ItemType Directory -Path $pacDirectory -Force | Out-Null
        $env:PAC_TEST_ARGS = Join-Path $script:dependencyDirectory 'pac-arguments.txt'
        Set-Content -LiteralPath (Join-Path $pacDirectory 'pac.cmd') -Value @'
@echo off
if "%1"=="install" (
  if "%2"=="--help" (
    echo manage versions
    exit /b 0
  )
  echo %* > "%PAC_TEST_ARGS%"
  exit /b 0
)
if "%1"=="--version" (
  if "%TEST_PAC_BAD_VERSION%"=="true" (
    echo not a PAC version
  ) else (
    echo Version : 2.17.1
  )
  exit /b 0
)
if "%TEST_PAC_BAD_VERSION%"=="true" (
  echo not a PAC version
) else (
  echo Version : 2.17.1
)
'@
        Mock Invoke-WebRequest {}
        Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'pac' }
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ usePackageDeployer = `$true; pacCliVersion = '2.17.1' }"

        $output = & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') 6>&1 | Out-String

        (Get-Content -LiteralPath $env:PAC_TEST_ARGS -Raw).Trim() | Should -Be 'install 2.17.1'
        $output | Should -Match 'Installed PAC CLI version 2.17.1'
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://aka.ms/PowerAppsCLI' }
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'msiexec.exe' }
    }

    It 'installs PAC CLI through the mocked Windows MSI launcher branch on non-Windows hosts' -Skip:$IsWindows {
        Mock Test-AlmOperatingSystemWindows { $true }
        $env:LOCALAPPDATA = Join-Path $script:dependencyDirectory 'LocalAppData'
        $env:ProgramFiles = Join-Path $script:dependencyDirectory 'ProgramFiles'
        ${env:ProgramFiles(x86)} = Join-Path $script:dependencyDirectory 'ProgramFilesX86'
        $pacDirectory = Join-Path $env:LOCALAPPDATA 'Microsoft\PowerAppsCLI'
        $pacToolsDirectory = Join-Path (Join-Path $pacDirectory 'Microsoft.PowerApps.CLI.2.17.1') 'tools'
        New-Item -ItemType Directory -Path $pacToolsDirectory -Force | Out-Null
        $env:PAC_TEST_ARGS = Join-Path $script:dependencyDirectory 'pac-arguments.txt'
        $pacLauncherPath = Join-Path $pacDirectory 'pac.exe'
        Set-Content -LiteralPath $pacLauncherPath -Value @'
#!/bin/sh
if [ "$1" = "install" ] && [ "$2" = "--help" ]; then
  echo "Microsoft Power Platform CLI"
  echo "Usage: pac install latest"
  exit 0
fi
if [ "$1" = "install" ]; then
  echo "$*" > "$PAC_TEST_ARGS"
  exit 0
fi
echo "Microsoft Power Platform CLI"
echo "Version: 2.17.1+gd54795c (.NET Framework 4.8.10011.0)"
exit 0
'@
        $pacExecutablePath = Join-Path $pacToolsDirectory 'pac.exe'
        Set-Content -LiteralPath $pacExecutablePath -Value @'
#!/bin/sh
if [ "$TEST_PAC_BAD_VERSION" = "true" ]; then
  echo "not a PAC version"
  exit 0
fi
echo "Microsoft Power Platform CLI"
echo "Version: 2.17.1+gd54795c (.NET Framework 4.8.10011.0)"
exit 0
'@
        foreach ($scriptPath in @($pacLauncherPath, $pacExecutablePath)) {
            [System.IO.File]::SetUnixFileMode($scriptPath, [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite -bor [System.IO.UnixFileMode]::UserExecute)
        }
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'pac' }
        Mock Invoke-WebRequest {}
        Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ usePackageDeployer = `$true; pacCliVersion = '' }"

        $output = & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') 6>&1 | Out-String
        (Get-Content -LiteralPath $env:PAC_TEST_ARGS -Raw).Trim() | Should -Be 'install latest'
        $output | Should -Match 'Installed PAC CLI version 2.17.1'
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'msiexec.exe' }
        ($env:PATH -split [regex]::Escape([string][System.IO.Path]::PathSeparator))[0] | Should -Be $pacToolsDirectory

        $env:TEST_PAC_BAD_VERSION = 'true'
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*installed version could not be resolved*'
    }

    It 'fails when the Windows MSI installation exits unsuccessfully' {
        Mock Test-AlmOperatingSystemWindows { $true }
        Mock Invoke-WebRequest { param($Uri, $OutFile) $null = $Uri; Set-Content -LiteralPath $OutFile -Value 'msi' }
        Mock Start-Process { [pscustomobject]@{ ExitCode = 1603 } }
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ usePackageDeployer = `$true; pacCliVersion = '2.17.1' }"

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*MSI installation failed with exit code 1603*'
    }

    It 'fails when the Windows MSI launcher cannot be resolved' {
        Mock Test-AlmOperatingSystemWindows { $true }
        $env:LOCALAPPDATA = Join-Path $script:dependencyDirectory 'EmptyLocalAppData'
        $env:ProgramFiles = Join-Path $script:dependencyDirectory 'EmptyProgramFiles'
        ${env:ProgramFiles(x86)} = Join-Path $script:dependencyDirectory 'EmptyProgramFilesX86'
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'pac' }
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'where.exe' }
        Mock Invoke-WebRequest { param($Uri, $OutFile) $null = $Uri; Set-Content -LiteralPath $OutFile -Value 'msi' }
        Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ usePackageDeployer = `$true; pacCliVersion = '2.17.1' }"

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*MSI launcher could not be resolved*'
    }

    It 'rejects prerelease PAC selection on the Windows MSI path when Package Deployer is enabled' {
        Mock Test-AlmOperatingSystemWindows { $true }
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ usePackageDeployer = `$true; pacCliVersion = 'prerelease' }"

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*prerelease*not supported*'
    }

    It 'keeps the dotnet tool PAC path on Windows when Package Deployer is disabled, including prerelease' -Skip:(-not $IsWindows) {
        Mock Test-AlmOperatingSystemWindows { $true }
        Mock Invoke-WebRequest {}
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ pacCliVersion = 'prerelease' }"

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Not -Throw
        Should -Invoke dotnet -Times 1 -Exactly -ParameterFilter { $Operation -eq 'update' }
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'skips PAC CLI installation when SkipPacInstall is set for package deployment' {
        Mock Invoke-WebRequest {}
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') -SkipPacInstall } | Should -Not -Throw
        Should -Invoke dotnet -Times 0 -Exactly
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'loads bundled PowerShell modules from the package modules folder' {
        $bundledModulesDirectory = Join-Path $script:dependencyDirectory 'modules'
        New-Item -ItemType Directory -Path (Join-Path $bundledModulesDirectory 'Az.Accounts/5.5.5') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $bundledModulesDirectory 'Az.Accounts/5.5.5/Az.Accounts.psd1') -Value '@{}'
        $bundledModuleDirectory = Join-Path $bundledModulesDirectory 'Rnwood.Dataverse.Data.PowerShell/4.1.1-preview.1'
        New-Item -ItemType Directory -Path $bundledModuleDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $bundledModulesDirectory 'alm4dataverse-bundled.json') -Value '{"formatVersion":1}'
        $manifestPath = Join-Path $bundledModuleDirectory 'Rnwood.Dataverse.Data.PowerShell.psd1'
        Set-Content -LiteralPath $manifestPath -Value '@{}'
        Mock Import-Module {}
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ scriptDependencies = @{ 'Rnwood.Dataverse.Data.PowerShell' = '4.1.1-preview.1' } }"

        & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1')

        $modulePathEntries = $env:PSModulePath -split [regex]::Escape([string][System.IO.Path]::PathSeparator)
        $modulePathEntries[0] | Should -Be $bundledModulesDirectory
        Should -Invoke Import-Module -Times 1 -Exactly -ParameterFilter { $Name -eq $manifestPath -and $Force }
        Should -Invoke Import-Module -Times 2 -Exactly
        Should -Invoke Install-Module -Times 0 -Exactly
    }

    It 'ignores an unrelated modules directory when Package Deployer bundle metadata is absent' {
        $unrelatedModulesDirectory = Join-Path $script:dependencyDirectory 'modules'
        New-Item -ItemType Directory -Path (Join-Path $unrelatedModulesDirectory 'shared-assets') -Force | Out-Null
        Mock Import-Module {}
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ scriptDependencies = @{ 'Rnwood.Dataverse.Data.PowerShell' = '4.1.1-preview.1' } }"

        & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1')

        $modulePathEntries = $env:PSModulePath -split [regex]::Escape([string][System.IO.Path]::PathSeparator)
        $modulePathEntries | Should -Not -Contain $unrelatedModulesDirectory
        Should -Invoke Install-Module -Times 1 -Exactly -ParameterFilter { $Name -eq 'Rnwood.Dataverse.Data.PowerShell' }
        Should -Invoke Import-Module -Times 2 -Exactly -ParameterFilter { $Name -like '*mock-module*' }
    }

    It 'rejects a bundled PowerShell module whose loaded version differs from the lock' {
        $bundledModulesDirectory = Join-Path $script:dependencyDirectory 'modules'
        New-Item -ItemType Directory -Path (Join-Path $bundledModulesDirectory 'Az.Accounts/5.5.5') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $bundledModulesDirectory 'Az.Accounts/5.5.5/Az.Accounts.psd1') -Value '@{}'
        $bundledModuleDirectory = Join-Path $bundledModulesDirectory 'Rnwood.Dataverse.Data.PowerShell/4.1.1-preview.1'
        New-Item -ItemType Directory -Path $bundledModuleDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $bundledModulesDirectory 'alm4dataverse-bundled.json') -Value '{"formatVersion":1}'
        Set-Content -LiteralPath (Join-Path $bundledModuleDirectory 'Rnwood.Dataverse.Data.PowerShell.psd1') -Value '@{}'
        Mock Import-Module {}
        Mock Get-Module { [pscustomobject]@{ Version = [version]'4.1.1'; Prerelease = '' } } -ParameterFilter { $Name -eq 'Rnwood.Dataverse.Data.PowerShell' }
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ scriptDependencies = @{ 'Rnwood.Dataverse.Data.PowerShell' = '4.1.1-preview.1' } }"

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } |
            Should -Throw '*loaded version*does not match locked version*'
        Should -Invoke Install-Module -Times 0 -Exactly
    }

    It 'reinstalls PAC CLI when update fails after uninstalling the existing tool' {
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'
        Mock dotnet { $global:LASTEXITCODE = 1; 'update failed' } -ParameterFilter { $Operation -eq 'update' }
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Not -Throw
        Should -Invoke dotnet -Times 1 -Exactly -ParameterFilter { $Operation -eq 'update' }
        Should -Invoke dotnet -Times 1 -Exactly -ParameterFilter { $Operation -eq 'uninstall' }
        Should -Invoke dotnet -Times 1 -Exactly -ParameterFilter { $Operation -eq 'install' }
    }

    It 'still attempts PAC CLI install after a failed uninstall and succeeds when install succeeds' {
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'
        Mock dotnet { $global:LASTEXITCODE = 1; 'update failed' } -ParameterFilter { $Operation -eq 'update' }
        Mock dotnet { $global:LASTEXITCODE = 1; 'uninstall failed' } -ParameterFilter { $Operation -eq 'uninstall' }
        Mock dotnet { $global:LASTEXITCODE = 0; 'install succeeded' } -ParameterFilter { $Operation -eq 'install' }
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Not -Throw
        Should -Invoke dotnet -Times 1 -Exactly -ParameterFilter { $Operation -eq 'install' }
    }

    It 'reports both uninstall and install failures when PAC CLI fallback reinstall fails' {
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'
        Mock dotnet { $global:LASTEXITCODE = 1; 'update failed' } -ParameterFilter { $Operation -eq 'update' }
        Mock dotnet { $global:LASTEXITCODE = 1; 'uninstall failed' } -ParameterFilter { $Operation -eq 'uninstall' }
        Mock dotnet { $global:LASTEXITCODE = 1; 'install failed' } -ParameterFilter { $Operation -eq 'install' }
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } |
            Should -Throw '*Failed to install PAC CLI*uninstall failed*'
        Should -Invoke dotnet -Times 1 -Exactly -ParameterFilter { $Operation -eq 'install' }
    }

    It 'fails PAC CLI install when the fallback install exits unsuccessfully' {
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'
        Mock dotnet { $global:LASTEXITCODE = 1; 'update failed' } -ParameterFilter { $Operation -eq 'update' }
        Mock dotnet { $global:LASTEXITCODE = 0; 'uninstall succeeded' } -ParameterFilter { $Operation -eq 'uninstall' }
        Mock dotnet { $global:LASTEXITCODE = 1; 'install failed' } -ParameterFilter { $Operation -eq 'install' }
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*Failed to install PAC CLI*'
    }

    It 'rejects invalid CLI versions before calling dotnet' {
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{ pacCliVersion = "invalid" }'
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*pacCliVersion*invalid*'
        Should -Invoke dotnet -Times 0 -Exactly
    }

    It 'installs the .NET 10 SDK when the existing dotnet only reports an older SDK' {
        Set-Variable -Name HOME -Value $script:dependencyDirectory -Scope Global -Force
        $oldDotNetPath = Join-Path $script:dependencyDirectory $(if ($IsWindows) { 'old-dotnet.cmd' } else { 'old-dotnet' })
        New-TestDotNetScript -Path $oldDotNetPath -SdkMajor 9
        $env:ALM_TEST_DOTNET_SOURCE = $oldDotNetPath
        Mock Invoke-WebRequest {
            param($Uri, $OutFile)
            $null = $Uri
            New-TestDotNetInstallScript -Path $OutFile
        }
        $expectedInstallerHash = if ($IsWindows) { '3BB07BC8025211836C1E4F9D3F6A044E55B1FB6EEC518A6C78851D04E210442B' } else { '082F7685E156738A1B2E2ED8381A621870D4CE8E8C59278034556F05C186EB2E' }
        Mock Get-FileHash { [pscustomobject]@{ Hash = $expectedInstallerHash } } -ParameterFilter { $LiteralPath -like '*dotnet-install.*' }
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Not -Throw

        $cacheDirectory = Join-Path $HOME '.alm4dataverse/tools/dotnet-10'
        $cachedDotNetPath = Join-Path $cacheDirectory $(if ($IsWindows) { 'dotnet.cmd' } else { 'dotnet' })
        [System.IO.File]::Exists($cachedDotNetPath) | Should -BeTrue
        ($env:PATH -split [regex]::Escape([string][System.IO.Path]::PathSeparator)) | Should -Contain $cacheDirectory
        [Environment]::GetEnvironmentVariable('DOTNET_ROOT') | Should -Be $cacheDirectory
        (Get-Content -LiteralPath $env:GITHUB_ENV -Raw) | Should -Match ([regex]::Escape("DOTNET_ROOT=$cacheDirectory"))
        $expectedInstallerUri = if ($IsWindows) { 'https://raw.githubusercontent.com/dotnet/install-scripts/ee83f9c42135205be4e0503bd472b6f99c9b7d51/src/dotnet-install.ps1' } else { 'https://raw.githubusercontent.com/dotnet/install-scripts/ee83f9c42135205be4e0503bd472b6f99c9b7d51/src/dotnet-install.sh' }
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq $expectedInstallerUri }
    }

    It 'reuses a cached .NET 10 SDK when the existing dotnet only reports an older SDK' {
        Set-Variable -Name HOME -Value $script:dependencyDirectory -Scope Global -Force
        $oldDotNetPath = Join-Path $script:dependencyDirectory $(if ($IsWindows) { 'old-dotnet.cmd' } else { 'old-dotnet' })
        New-TestDotNetScript -Path $oldDotNetPath -SdkMajor 9
        $env:ALM_TEST_DOTNET_SOURCE = $oldDotNetPath
        $cacheDirectory = Join-Path $HOME '.alm4dataverse/tools/dotnet-10'
        $cachedDotNetPath = Join-Path $cacheDirectory $(if ($IsWindows) { 'dotnet.cmd' } else { 'dotnet' })
        New-TestDotNetScript -Path $cachedDotNetPath -SdkMajor 10 -PacVersion '2.17.1'
        Mock Invoke-WebRequest { throw 'The cached SDK should not download an installer.' }
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'

        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Not -Throw

        ($env:PATH -split [regex]::Escape([string][System.IO.Path]::PathSeparator)) | Should -Contain $cacheDirectory
        [Environment]::GetEnvironmentVariable('DOTNET_ROOT') | Should -Be $cacheDirectory
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'fails when dotnet is unavailable and the .NET 10 SDK cannot be installed' {
        Set-Variable -Name HOME -Value $script:dependencyDirectory -Scope Global -Force
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'dotnet' }
        Mock Invoke-WebRequest { throw 'network offline' }
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*Failed to install .NET 10 SDK*network offline*'
    }

    It 'fails when the installed CLI version cannot be resolved' {
        Mock dotnet {
            if ($Verb -eq '--list-sdks') { $global:LASTEXITCODE = 0; return '10.0.404 [C:\fake\sdk]' }
            $global:LASTEXITCODE = 0
            'No matching package'
        }
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*installed package version could not be resolved*'
    }

    It 'fails when dotnet tool list exits unsuccessfully during PAC version resolution' {
        Mock dotnet { $global:LASTEXITCODE = 1; 'microsoft.powerapps.cli.tool 2.16.1 pac' } -ParameterFilter { $Operation -eq 'list' }
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*installed package version could not be resolved*'
    }

    It 'skips Dataverse PowerShell modules and unneeded tools when requiresDataverse is false' {
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{ requiresDataverse = $false; pacCliVersion = "invalid"; scriptDependencies = @{ "Rnwood.Dataverse.Data.PowerShell" = "1.0.0"; "PnP.PowerShell" = "3.5.0" } }'
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') -ForBuild } | Should -Not -Throw
        Should -Invoke Install-Module -Times 0 -Exactly -ParameterFilter { $Name -eq 'Rnwood.Dataverse.Data.PowerShell' }
        Should -Invoke Install-Module -Times 1 -Exactly -ParameterFilter { $Name -eq 'PnP.PowerShell' }
        Should -Invoke Install-Module -Times 1 -Exactly -ParameterFilter { $Name -eq 'Az.Accounts' }
        Should -Invoke dotnet -Times 0 -Exactly
    }

    It 'fails when the installed PowerShell module cannot be located' {
        Mock Get-InstalledModule { $null }
        Set-Content -LiteralPath 'alm-config.psd1' -Value '@{}'
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*Failed to find installed module*'
    }

    It 'rejects an invalid Fabric CLI version before installing packages' {
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ fabricCliVersion = 'invalid'; fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' }) } }"
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*fabricCliVersion*invalid*'
    }

    It 'prepares an isolated Fabric CLI virtual environment when workspaces are configured' {
        $fakePython = Join-Path $script:dependencyDirectory 'fake-python.ps1'
        Set-Content -LiteralPath $fakePython -Value @'
$args | Set-Content -LiteralPath $env:FAKE_FABRIC_PYTHON_LOG
$global:LASTEXITCODE = 0
'@
        Mock Get-Command { [pscustomobject]@{ Source = $fakePython } } -ParameterFilter { @($Name) -contains 'python' }
        $env:FAKE_FABRIC_PYTHON_LOG = Join-Path $script:dependencyDirectory 'fabric-python-args.txt'
        Set-Variable -Name HOME -Value $script:dependencyDirectory -Scope Global -Force
        $fabricToolsDirectory = Join-Path $script:dependencyDirectory '.alm4dataverse/tools/fabric-cli/1.9.0'
        New-Item -ItemType Directory -Path $fabricToolsDirectory -Force | Out-Null
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ fabricCliVersion = '1.9.0'; fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' }) } }"
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw
        (Get-Content -LiteralPath $env:FAKE_FABRIC_PYTHON_LOG -Raw) | Should -Match '-m\s+venv'
    }

    It 'reinstalls cached Fabric CLI environments for floating selector <Selector>' -ForEach @(
        @{ Selector = ''; CacheKey = 'latest' }
        @{ Selector = 'prerelease'; CacheKey = 'prerelease' }
    ) {
        $fakePython = Join-Path $script:dependencyDirectory 'fake-python.ps1'
        Set-Content -LiteralPath $fakePython -Value @'
$args | Set-Content -LiteralPath $env:FAKE_FABRIC_PYTHON_LOG
$global:LASTEXITCODE = 0
'@
        Mock Get-Command { [pscustomobject]@{ Source = $fakePython } } -ParameterFilter { @($Name) -contains 'python' }
        $env:FAKE_FABRIC_PYTHON_LOG = Join-Path $script:dependencyDirectory 'fabric-python-args.txt'
        Set-Variable -Name HOME -Value $script:dependencyDirectory -Scope Global -Force
        $fabricToolsDirectory = Join-Path $script:dependencyDirectory ".alm4dataverse/tools/fabric-cli/$CacheKey"
        New-Item -ItemType Directory -Path $fabricToolsDirectory -Force | Out-Null
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ fabricCliVersion = '$Selector'; fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' }) } }"
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw
        $arguments = Get-Content -LiteralPath $env:FAKE_FABRIC_PYTHON_LOG -Raw
        $arguments | Should -Match '-m\s+venv'
        $arguments | Should -Match ("fabric-cli[\\/]" + [regex]::Escape($CacheKey))
    }

    It 'fails Fabric CLI setup when Python is unavailable' {
        Mock Get-Command { $null } -ParameterFilter { @($Name) -contains 'python' }
        Set-Variable -Name HOME -Value $script:dependencyDirectory -Scope Global -Force
        $fabricToolsDirectory = Join-Path $script:dependencyDirectory '.alm4dataverse/tools/fabric-cli/1.9.0'
        New-Item -ItemType Directory -Path $fabricToolsDirectory -Force | Out-Null
        Set-Content -LiteralPath 'alm-config.psd1' -Value "@{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' }) } }"
        { & (Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1') } | Should -Throw '*Python is required*'
    }
}
