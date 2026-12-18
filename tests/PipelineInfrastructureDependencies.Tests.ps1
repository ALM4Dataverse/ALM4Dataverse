BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $source = Join-Path $repoRoot 'pipelines/scripts/installdependencies.ps1'
    # Load the real functions before configuration fails, so Pester instruments
    # their original source rather than an extracted copy of the function text.
    $previousDirectory = [Environment]::CurrentDirectory
    $previousPreference = $ErrorActionPreference
    Push-Location $TestDrive
    try {
        [Environment]::CurrentDirectory = $TestDrive
        try {
            . $source
            throw 'The empty test directory unexpectedly contained a configuration.'
        }
        catch {
            if ($_.Exception.Message -notlike 'alm-config.psd1 not found*') { throw }
        }
    }
    finally {
        [Environment]::CurrentDirectory = $previousDirectory
        $ErrorActionPreference = $previousPreference
        Pop-Location
    }
    $script:realPackageInstaller = ${function:Install-AzureCliPackage}

    # This offline wheel exercises real venv, pip, and Python launchers without
    # downloading Azure CLI or touching the runner's installed Python packages.
    $wheelRoot = Join-Path $TestDrive 'wheel source'
    $packageDir = Join-Path $wheelRoot 'azure/cli'
    $metadataDir = Join-Path $wheelRoot 'azure_cli-2.99.0.dist-info'
    New-Item -ItemType Directory -Path $packageDir, $metadataDir -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $wheelRoot 'azure/__init__.py') -Value ''
    Set-Content -LiteralPath (Join-Path $packageDir '__init__.py') -Value ''
    Set-Content -LiteralPath (Join-Path $packageDir '__main__.py') -Value @'
import json
import sys
if sys.argv[1:] == ["version", "--output", "json"]:
    print(json.dumps({"azure-cli": "2.99.0"}))
else:
    print(json.dumps({"arguments": sys.argv[1:], "isolated": sys.flags.isolated}))
'@
    Set-Content -LiteralPath (Join-Path $metadataDir 'METADATA') -Value "Metadata-Version: 2.1`nName: azure-cli`nVersion: 2.99.0`n"
    Set-Content -LiteralPath (Join-Path $metadataDir 'WHEEL') -Value "Wheel-Version: 1.0`nGenerator: test`nRoot-Is-Purelib: true`nTag: py3-none-any`n"
    Set-Content -LiteralPath (Join-Path $metadataDir 'RECORD') -Value 'azure_cli-2.99.0.dist-info/RECORD,,'
    $wheelDirectory = Join-Path $TestDrive 'wheelhouse'
    New-Item -ItemType Directory -Path $wheelDirectory -Force | Out-Null
    $zip = Join-Path $wheelDirectory 'wheel.zip'
    Compress-Archive -Path (Join-Path $wheelRoot '*') -DestinationPath $zip
    Move-Item -LiteralPath $zip -Destination (Join-Path $wheelDirectory 'azure_cli-2.99.0-py3-none-any.whl')
}

Describe 'Azure CLI infrastructure dependency' {
    BeforeEach {
        $script:savedHome = $HOME
        $script:savedExitCode = $global:LASTEXITCODE
        $script:savedEnv = @{}
        foreach ($name in @('PATH', 'GITHUB_PATH', 'TF_BUILD', 'PYTHONPATH', 'PYTHONHOME', 'ALM_TEST_ARGUMENTS', 'ALM_TEST_EXIT')) {
            $script:savedEnv[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        $script:homePath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + ' home')
        New-Item -ItemType Directory -Path $script:homePath -Force | Out-Null
        Set-Variable -Name HOME -Value $script:homePath -Scope Global -Force
        $env:GITHUB_PATH = Join-Path $script:homePath 'github path'
        $env:TF_BUILD = 'True'
        $env:PYTHONPATH = Join-Path $script:homePath 'hostile python path'
        $env:PYTHONHOME = Join-Path $script:homePath 'invalid python home'
        $script:config = @{ azureCliVersion = '2.99.0'; bicepCliVersion = ''; terraformCliVersion = '' }
        $script:directory = Join-Path $script:homePath '.alm4dataverse/tools/azure-cli/2.99.0'
        $script:launcherDirectory = Join-Path $script:directory 'launcher'
        $script:launcher = Join-Path $script:launcherDirectory $(if ($IsWindows) { 'az.cmd' } else { 'az' })
        Mock Install-AzureCliPackage {
            & $Python -I -m pip --isolated install --disable-pip-version-check --no-index --find-links $wheelDirectory "azure-cli==$Version"
            if ($LASTEXITCODE -ne 0) { throw 'Offline fixture installation failed.' }
        }
    }

    AfterEach {
        foreach ($name in $script:savedEnv.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedEnv[$name])
        }
        Set-Variable -Name HOME -Value $script:savedHome -Scope Global -Force
        $global:LASTEXITCODE = $script:savedExitCode
    }

    It 'installs an isolated usable CLI and exports its path for both CI providers and later processes' {
        $messages = @(Install-ConfiguredInfrastructureTool -Config $script:config 6>&1)
        Test-AzureCliEnvironment -Launcher $script:launcher -Version '2.99.0' | Should -BeTrue
        (Get-Command az -CommandType Application | Select-Object -First 1).Source | Should -Be $script:launcher
        $result = & az 'argument with spaces' 'other' | ConvertFrom-Json
        $result.isolated | Should -Be 1
        $result.arguments | Should -Be @('argument with spaces', 'other')
        (Get-Content -LiteralPath $env:GITHUB_PATH) | Should -Contain $script:launcherDirectory
        ($messages | Out-String) | Should -Match ([regex]::Escape("##vso[task.prependpath]$script:launcherDirectory"))
        $laterResult = & (Get-Process -Id $PID).Path -NoLogo -NoProfile -Command 'az version --output json'
        $LASTEXITCODE | Should -Be 0
        ($laterResult | ConvertFrom-Json).'azure-cli' | Should -Be '2.99.0'
    }

    It 'reuses a verified cached CLI without invoking pip again' {
        Install-ConfiguredInfrastructureTool -Config $script:config
        Mock Initialize-AzureCliEnvironment { throw 'Unexpected installation' }
        $env:PATH = "$($script:savedEnv.PATH)$([IO.Path]::PathSeparator)$script:launcherDirectory"
        Install-ConfiguredInfrastructureTool -Config $script:config
        Should -Invoke Initialize-AzureCliEnvironment -Times 0 -Exactly
        ($env:PATH -split [regex]::Escape([string][IO.Path]::PathSeparator))[0] | Should -Be $script:launcherDirectory
    }

    It 'replaces a broken or legacy cache before exporting it' {
        New-Item -ItemType Directory -Path $script:directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:directory 'legacy-target') -Value 'incomplete'
        Install-ConfiguredInfrastructureTool -Config $script:config
        Test-Path -LiteralPath (Join-Path $script:directory 'legacy-target') | Should -BeFalse
        Test-AzureCliEnvironment -Launcher $script:launcher -Version '2.99.0' | Should -BeTrue
    }

    It 'removes incomplete installations and does not export their path' {
        Mock Initialize-AzureCliEnvironment {
            New-Item -ItemType Directory -Path $Directory -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $Directory 'partial') -Value 'partial'
            throw 'pip failed'
        }
        { Install-ConfiguredInfrastructureTool -Config $script:config } | Should -Throw '*pip failed*'
        Test-Path -LiteralPath $script:directory | Should -BeFalse
        Test-Path -LiteralPath $env:GITHUB_PATH | Should -BeFalse
        ($env:PATH -split [regex]::Escape([string][IO.Path]::PathSeparator)) | Should -Not -Contain $script:launcherDirectory
    }

    It 'rejects a successful installer that did not produce the requested CLI' {
        Mock Initialize-AzureCliEnvironment { New-Item -ItemType Directory -Path $Directory -Force | Out-Null }
        { Install-ConfiguredInfrastructureTool -Config $script:config } | Should -Throw '*failed its version check*'
        Test-Path -LiteralPath $script:directory | Should -BeFalse
        Test-Path -LiteralPath $env:GITHUB_PATH | Should -BeFalse
    }

    It 'reinstalls a cache whose executable reports the wrong version' {
        Install-ConfiguredInfrastructureTool -Config $script:config
        $sitePackages = Get-ChildItem -LiteralPath $script:directory -Directory -Recurse |
            Where-Object Name -eq 'site-packages' | Select-Object -First 1
        $main = Join-Path $sitePackages.FullName 'azure/cli/__main__.py'
        (Get-Content -LiteralPath $main -Raw).Replace('2.99.0', '2.98.0') | Set-Content -LiteralPath $main
        Test-AzureCliEnvironment -Launcher $script:launcher -Version '2.99.0' | Should -BeFalse
        Install-ConfiguredInfrastructureTool -Config $script:config
        Test-AzureCliEnvironment -Launcher $script:launcher -Version '2.99.0' | Should -BeTrue
    }

    It 'installs only locked infrastructure CLIs even without configured modules' {
        Install-ConfiguredInfrastructureTool -Config $script:config
        Set-Content -LiteralPath (Join-Path $script:homePath 'alm-config.psd1') -Value "@{ azureCliVersion = ''; bicepCliVersion = ''; terraformCliVersion = ''; nodeVersion = 'invalid' }"
        @{ azureCliVersion = '2.99.0' } | ConvertTo-Json |
            Set-Content -LiteralPath (Join-Path $script:homePath 'scriptDependencies.lock.json')
        Mock Install-Module { throw 'Unexpected PowerShell module installation' }
        Mock Invoke-WebRequest { throw 'Unexpected download' }
        Push-Location $script:homePath
        try {
            { & $source -InfrastructureOnly -ForBuild } | Should -Not -Throw
            (Get-Command az -CommandType Application | Select-Object -First 1).Source | Should -Be $script:launcher
            Should -Invoke Install-Module -Times 0 -Exactly
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
        finally {
            Pop-Location
        }
    }

    It 'installs the locked Fabric CLI in infrastructure-only mode without configured modules' {
        $python = Get-Command python, python3 -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $python) {
            Set-ItResult -Skipped -Because 'Python is required to build the cached Fabric CLI fixture.'
            return
        }
        $fabricDirectory = Join-Path $script:homePath '.alm4dataverse/tools/fabric-cli/1.9.0'
        & $python.Source -I -m venv $fabricDirectory
        $venvPython = Join-Path $fabricDirectory $(if ($IsWindows) { 'Scripts/python.exe' } else { 'bin/python' })
        $sitePackages = [string](& $venvPython -I -c "import sysconfig; print(sysconfig.get_paths()['purelib'])")
        $distInfo = Join-Path $sitePackages.Trim() 'ms_fabric_cli-1.9.0.dist-info'
        New-Item -ItemType Directory -Path $distInfo -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $distInfo 'METADATA') -Value "Metadata-Version: 2.1`nName: ms-fabric-cli`nVersion: 1.9.0`n"
        $fabricExecutableDirectory = Join-Path $fabricDirectory $(if ($IsWindows) { 'Scripts' } else { 'bin' })
        New-Item -ItemType Directory -Path $fabricExecutableDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $fabricExecutableDirectory $(if ($IsWindows) { 'fab.exe' } else { 'fab' })) -Value 'cached'
        Set-Content -LiteralPath (Join-Path $script:homePath 'alm-config.psd1') -Value "@{ azureCliVersion = ''; bicepCliVersion = ''; terraformCliVersion = ''; fabricCliVersion = 'invalid'; fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' }) } }"
        @{ fabricCliVersion = '1.9.0' } | ConvertTo-Json |
            Set-Content -LiteralPath (Join-Path $script:homePath 'scriptDependencies.lock.json')
        Push-Location $script:homePath
        try {
            { & $source -InfrastructureOnly } | Should -Not -Throw
            ($env:PATH -split [regex]::Escape([string][IO.Path]::PathSeparator))[0] |
                Should -Be $fabricExecutableDirectory
            (Get-Content -LiteralPath $env:GITHUB_PATH) | Should -Contain $fabricExecutableDirectory
        }
        finally { Pop-Location }
    }

    It 'selects the baseline lock using current defaults, then restores candidate CLI versions' {
        $baseline = Join-Path $script:homePath 'baseline'
        $candidate = Join-Path $script:homePath 'candidate'
        $currentVersion = (Import-PowerShellDataFile (Join-Path $repoRoot 'alm-config-defaults.psd1')).bicepCliVersion
        foreach ($artifact in @($baseline, $candidate)) {
            New-Item -ItemType Directory -Path (Join-Path $artifact 'alm') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $artifact 'alm/alm-config-defaults.psd1') -Value "@{ bicepCliVersion = '1.0.0' }"
        }
        Set-Content -LiteralPath (Join-Path $baseline 'alm-config.psd1') -Value "@{ azureCliVersion = ''; terraformCliVersion = '' }"
        Set-Content -LiteralPath (Join-Path $candidate 'alm-config.psd1') -Value "@{ azureCliVersion = ''; terraformCliVersion = ''; bicepCliVersion = '3.0.0' }"
        foreach ($version in @($currentVersion, '2.0.0', '3.0.0', '4.0.0')) {
            $toolDir = Join-Path $script:homePath ".alm4dataverse/tools/bicep/$version"
            New-Item -ItemType Directory -Path $toolDir -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $toolDir $(if ($IsWindows) { 'bicep.exe' } else { 'bicep' })) -Value 'cached'
        }
        Mock Invoke-WebRequest { throw 'Unexpected download' }
        foreach ($case in @(
                @{ Directory = $baseline; Version = $currentVersion; Lock = $false }
                @{ Directory = $baseline; Version = '2.0.0'; Lock = $true }
                @{ Directory = $candidate; Version = '3.0.0'; Lock = $false }
                @{ Directory = $candidate; Version = '4.0.0'; Lock = $true }
            )) {
            if ($case.Lock) {
                @{ bicepCliVersion = $case.Version } | ConvertTo-Json |
                    Set-Content -LiteralPath (Join-Path $case.Directory 'scriptDependencies.lock.json')
            }
            Push-Location $case.Directory
            try {
                & $source -InfrastructureOnly
                ($env:PATH -split [regex]::Escape([string][IO.Path]::PathSeparator))[0] |
                    Should -Be (Join-Path $script:homePath ".alm4dataverse/tools/bicep/$($case.Version)")
            }
            finally { Pop-Location }
        }
        $processDirectory = [Environment]::CurrentDirectory
        try {
            [Environment]::CurrentDirectory = $candidate
            foreach ($case in @(
                    @{ Directory = $baseline; Version = '2.0.0' }
                    @{ Directory = $candidate; Version = '4.0.0' }
                )) {
                Push-Location $case.Directory
                try {
                    [Environment]::CurrentDirectory | Should -Be $candidate
                    if ($case.Directory -eq $baseline) {
                        [Environment]::CurrentDirectory | Should -Not -Be (Get-Location).Path
                    }
                    & $source -InfrastructureOnly
                    ($env:PATH -split [regex]::Escape([string][IO.Path]::PathSeparator))[0] |
                        Should -Be (Join-Path $script:homePath ".alm4dataverse/tools/bicep/$($case.Version)")
                    [Environment]::CurrentDirectory | Should -Be $candidate
                }
                finally { Pop-Location }
            }
        }
        finally { [Environment]::CurrentDirectory = $processDirectory }
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'rejects invalid versions before invoking Python' {
        $script:config.azureCliVersion = '../bad'
        Mock Initialize-AzureCliEnvironment {}
        { Install-ConfiguredInfrastructureTool -Config $script:config } | Should -Throw '*invalid*'
        Should -Invoke Initialize-AzureCliEnvironment -Times 0 -Exactly
    }

    It 'uses isolated pip and fails when pip exits unsuccessfully' {
        $env:ALM_TEST_ARGUMENTS = Join-Path $script:homePath 'arguments.txt'
        $env:ALM_TEST_EXIT = '0'
        $stub = Join-Path $script:homePath $(if ($IsWindows) { 'python.cmd' } else { 'python' })
        $content = if ($IsWindows) {
            "@echo off`r`necho %* > `"%ALM_TEST_ARGUMENTS%`"`r`nexit /b %ALM_TEST_EXIT%`r`n"
        }
        else {
            "#!/bin/sh`n" + 'printf "%s\n" "$@" > "$ALM_TEST_ARGUMENTS"' + "`n" + 'exit "$ALM_TEST_EXIT"' + "`n"
        }
        [IO.File]::WriteAllText($stub, $content, [Text.UTF8Encoding]::new($false))
        if (-not $IsWindows) { & chmod +x $stub }
        & $script:realPackageInstaller -Python $stub -Version '2.99.0'
        $arguments = (Get-Content -LiteralPath $env:ALM_TEST_ARGUMENTS -Raw) -replace '\s+', ' '
        $arguments | Should -Match '-I -m pip --isolated install --disable-pip-version-check azure-cli==2\.99\.0'
        $env:ALM_TEST_EXIT = '1'
        { & $script:realPackageInstaller -Python $stub -Version '2.99.0' } | Should -Throw '*Failed to install Azure CLI*'
    }

    It 'uses cached Bicep and Terraform binaries without downloads' {
        $script:config.azureCliVersion = ''
        $script:config.bicepCliVersion = '1.2.3'
        $script:config.terraformCliVersion = '1.4.5'
        foreach ($tool in @('bicep/1.2.3/bicep', 'terraform/1.4.5/terraform')) {
            $binary = Join-Path (Join-Path $script:homePath '.alm4dataverse/tools') ($tool + $(if ($IsWindows) { '.exe' }))
            New-Item -ItemType Directory -Path (Split-Path -Parent $binary) -Force | Out-Null
            Set-Content -LiteralPath $binary -Value 'cached'
        }
        Mock Save-VerifiedToolDownload { throw 'Unexpected download' }
        Install-ConfiguredInfrastructureTool -Config $script:config
        Should -Invoke Save-VerifiedToolDownload -Times 0 -Exactly
        (Get-Content -LiteralPath $env:GITHUB_PATH).Count | Should -Be 2
    }

    It 'rejects invalid infrastructure tool versions before downloading' -ForEach @(
        @{ Key = 'bicepCliVersion' }
        @{ Key = 'terraformCliVersion' }
    ) {
        $script:config.azureCliVersion = ''
        $script:config[$Key] = '../invalid'
        Mock Save-VerifiedToolDownload { throw 'Unexpected download' }
        { Install-ConfiguredInfrastructureTool -Config $script:config } | Should -Throw '*invalid*'
        Should -Invoke Save-VerifiedToolDownload -Times 0 -Exactly
    }

    It 'verifies downloaded tool checksums and removes mismatches' {
        $download = Join-Path $script:homePath 'download'
        Mock Invoke-WebRequest { Set-Content -LiteralPath $OutFile -Value 'fixture' }
        Set-Content -LiteralPath $download -Value 'fixture'
        $hash = (Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash
        Save-VerifiedToolDownload -Uri 'https://example.invalid/tool' -OutFile $download -ExpectedSha256 $hash
        Test-Path -LiteralPath $download | Should -BeTrue
        { Save-VerifiedToolDownload -Uri 'https://example.invalid/tool' -OutFile $download -ExpectedSha256 ('0' * 64) } | Should -Throw '*SHA-256 verification*'
        Test-Path -LiteralPath $download | Should -BeFalse
    }

    It 'reads vendor checksums and rejects missing digests' {
        $hash = 'a' * 64
        Mock Invoke-RestMethod { @{ assets = @(@{ name = 'bicep-linux-x64'; digest = "sha256:$hash" }) } }
        Mock Invoke-WebRequest { @{ Content = "$hash  terraform_1.2.3_linux_amd64.zip`n" } }
        Get-BicepAssetHash -Version '1.2.3' -Asset 'bicep-linux-x64' | Should -Be $hash
        { Get-BicepAssetHash -Version '1.2.3' -Asset 'missing' } | Should -Throw '*No vendor SHA-256 digest*'
        Get-TerraformArchiveHash -Version '1.2.3' -ArchiveName 'terraform_1.2.3_linux_amd64.zip' | Should -Be $hash
        { Get-TerraformArchiveHash -Version '1.2.3' -ArchiveName 'missing.zip' } | Should -Throw '*No vendor SHA-256 digest*'
    }
}
