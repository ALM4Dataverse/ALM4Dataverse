BeforeAll {
    $script:repositoryRoot = Split-Path $PSScriptRoot -Parent
    $script:snapshotScript = Join-Path $script:repositoryRoot 'pipelines/scripts/snapshot-build-artifacts.ps1'
}

Describe 'GitHub BUILD step snapshot ordering' {
    BeforeAll {
        $policy = Import-PowerShellDataFile (Join-Path $script:repositoryRoot 'scripts/powershell-validation.psd1')
        Import-Module powershell-yaml -RequiredVersion $policy.Tools['powershell-yaml']
        $action = ConvertFrom-Yaml (Get-Content -LiteralPath (Join-Path $script:repositoryRoot '.github/actions/build/action.yml') -Raw)
        $script:buildStep = @($action.runs.steps | Where-Object name -eq 'Build artifacts and validate deployment')[0].run
    }

    BeforeEach {
        $script:fixture = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:actionPath = Join-Path $script:fixture '.github/actions/build'
        $scripts = Join-Path $script:fixture 'pipelines/scripts'
        $common = Join-Path $script:fixture '.github/actions/common'
        $workspace = Join-Path $script:fixture 'workspace'
        $null = New-Item -ItemType Directory -Force -Path $script:actionPath, $scripts, $common, (Join-Path $workspace 'self')
        Copy-Item -LiteralPath $script:snapshotScript -Destination $scripts
        Set-Content -LiteralPath (Join-Path $scripts 'installdependencies.ps1') -Value ''
        Set-Content -LiteralPath (Join-Path $scripts 'connect.ps1') -Value 'param($Url)'
        Set-Content -LiteralPath (Join-Path $scripts 'build.ps1') -Value @'
param($SourceDirectory, $ArtifactStagingDirectory)
New-Item -ItemType Directory -Path "$ArtifactStagingDirectory/solution-check" -Force | Out-Null
Set-Content -LiteralPath "$ArtifactStagingDirectory/solution-check/report.txt" -Value 'diagnostic'
if ($env:TEST_STATE_IN_BUILD -eq 'true') { Set-Content -LiteralPath "$ArtifactStagingDirectory/terraform.tfstate" -Value 'existing state' }
if ($env:TEST_BUILD_FAIL -eq 'true') { throw 'build failed' }
'@
        Set-Content -LiteralPath (Join-Path $scripts 'common.ps1') -Value @'
function Get-AlmConfig { param($BaseDirectory, $LogConfig) return @{} }
function Resolve-AlmBuildVersion { param($Config, $BranchName, $RunNumber, $Provider) return @{} }
function Write-AlmBuildVersionInfo { param($ArtifactsPath, $BuildVersion, $RunId, $SourceCommit) }
'@
        Set-Content -LiteralPath (Join-Path $common 'deploy-build-validation.ps1') -Value @'
param($ArtifactsPath, $EnvironmentName, $BranchName)
Set-Content -LiteralPath "$ArtifactsPath/terraform.tfstate" -Value 'validation state'
if ($env:TEST_DEPLOY_FAIL -eq 'true') { throw 'deployment failed' }
'@
        $script:savedEnvironment = @{}
        foreach ($name in @('GITHUB_ACTION_PATH', 'GITHUB_WORKSPACE', 'RUNNER_TEMP', 'GITHUB_OUTPUT', 'BUILD_ENVIRONMENT_NAME', 'BUILD_BRANCH', 'TEST_BUILD_FAIL', 'TEST_DEPLOY_FAIL', 'TEST_STATE_IN_BUILD')) {
            $script:savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        $env:GITHUB_ACTION_PATH = $script:actionPath
        $env:GITHUB_WORKSPACE = $workspace
        $env:RUNNER_TEMP = $script:fixture
        $env:GITHUB_OUTPUT = Join-Path $script:fixture 'outputs.txt'
        $env:BUILD_ENVIRONMENT_NAME = 'TEST'
        $env:BUILD_BRANCH = 'main'
        $env:TEST_BUILD_FAIL = 'false'
        $env:TEST_DEPLOY_FAIL = 'false'
        $env:TEST_STATE_IN_BUILD = 'false'
        $script:executable = $script:buildStep.Replace('${{ github.action_path }}', $script:actionPath).
            Replace('${{ github.workspace }}', $workspace).
            Replace('${{ github.run_number }}', '1').
            Replace('${{ github.run_id }}', '1')
    }

    AfterEach {
        foreach ($name in $script:savedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedEnvironment[$name], 'Process')
        }
    }

    It 'publishes a pristine snapshot when candidate deployment <outcome>' -ForEach @(
        @{ outcome = 'succeeds'; fail = 'false' }
        @{ outcome = 'fails'; fail = 'true' }
    ) {
        $env:TEST_DEPLOY_FAIL = $fail
        if ($fail -eq 'true') { { & ([scriptblock]::Create($script:executable)) } | Should -Throw '*deployment failed*' }
        else { & ([scriptblock]::Create($script:executable)) }
        $publish = (Get-Content -LiteralPath $env:GITHUB_OUTPUT | Where-Object { $_ -like 'publish_path=*' }).Substring(13)
        Test-Path -LiteralPath (Join-Path $publish 'solution-check/report.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $publish 'terraform.tfstate') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $env:GITHUB_WORKSPACE 'artifacts/terraform.tfstate') | Should -BeTrue
    }

    It 'preserves partial reports on build failure without starting deployment' {
        $env:TEST_BUILD_FAIL = 'true'
        { & ([scriptblock]::Create($script:executable)) } | Should -Throw '*build failed*'
        $publish = (Get-Content -LiteralPath $env:GITHUB_OUTPUT | Where-Object { $_ -like 'publish_path=*' }).Substring(13)
        Test-Path -LiteralPath (Join-Path $publish 'solution-check/report.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $env:GITHUB_WORKSPACE 'artifacts/terraform.tfstate') | Should -BeFalse
    }

    It 'does not enable publication or deployment after snapshot failure' {
        $env:TEST_STATE_IN_BUILD = 'true'
        { & ([scriptblock]::Create($script:executable)) } | Should -Throw '*Terraform state or runtime files*'
        Test-Path -LiteralPath $env:GITHUB_OUTPUT | Should -BeFalse
        Get-Content -LiteralPath (Join-Path $env:GITHUB_WORKSPACE 'artifacts/terraform.tfstate') | Should -Be 'existing state'
    }

    It 'retains the build failure if snapshotting also fails' {
        $env:TEST_STATE_IN_BUILD = 'true'
        $env:TEST_BUILD_FAIL = 'true'
        { & ([scriptblock]::Create($script:executable)) 2>$null } | Should -Throw '*build failed*'
        Test-Path -LiteralPath $env:GITHUB_OUTPUT | Should -BeFalse
    }
}

Describe 'BUILD artifact snapshot' {
    BeforeEach {
        $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:source = Join-Path $script:root 'staging'
        $script:destination = Join-Path $script:root 'publish'
        $null = New-Item -ItemType Directory -Path (Join-Path $script:source 'solution-check') -Force
        Set-Content -LiteralPath (Join-Path $script:source 'solution-check/report.txt') -Value 'diagnostic'
        Set-Content -LiteralPath (Join-Path $script:source '.hidden') -Value 'original'
    }

    It 'preserves partial diagnostics and remains independent of candidate and baseline deployment writes' {
        & $script:snapshotScript -SourcePath $script:source -DestinationPath $script:destination
        Set-Content -LiteralPath (Join-Path $script:source '.hidden') -Value 'changed'
        Set-Content -LiteralPath (Join-Path $script:source 'terraform.tfstate') -Value 'candidate state'
        $baseline = Join-Path $script:root 'baseline'
        $null = New-Item -ItemType Directory -Path $baseline
        Set-Content -LiteralPath (Join-Path $baseline 'terraform.tfstate') -Value 'baseline state'
        Get-Content -LiteralPath (Join-Path $script:destination '.hidden') | Should -Be 'original'
        Get-Content -LiteralPath (Join-Path $script:destination 'solution-check/report.txt') | Should -Be 'diagnostic'
        Test-Path -LiteralPath (Join-Path $script:destination 'terraform.tfstate') | Should -BeFalse
    }

    It 'rejects state or runtime files without deleting the original: <name>' -ForEach @(
        @{ name = 'nested.TFSTATE.backup'; directory = $false }
        @{ name = '.terraform'; directory = $true }
    ) {
        $path = Join-Path $script:source $name
        if ($directory) { $null = New-Item -ItemType Directory -Path $path }
        else { Set-Content -LiteralPath $path -Value 'sensitive' }
        { & $script:snapshotScript -SourcePath $script:source -DestinationPath $script:destination } | Should -Throw '*Terraform state or runtime files*'
        Test-Path -LiteralPath $path | Should -BeTrue
    }

    It 'rejects file and directory symbolic links instead of following them' {
        foreach ($target in @((Join-Path $script:source '.hidden'), (Join-Path $script:source 'solution-check'))) {
            $link = Join-Path $script:source 'linked'
            try {
                $null = New-Item -ItemType SymbolicLink -Path $link -Target $target -ErrorAction Stop
            }
            catch {
                Set-ItResult -Skipped -Because 'creating symbolic links is not supported on this runner'
                return
            }
            { & $script:snapshotScript -SourcePath $script:source -DestinationPath $script:destination } | Should -Throw '*linked or reparse*'
            Remove-Item -LiteralPath $link -Force
            if (Test-Path -LiteralPath $script:destination) { Remove-Item -LiteralPath $script:destination -Recurse -Force }
        }
    }

    It 'refuses overlapping or already existing destinations' {
        { & $script:snapshotScript -SourcePath $script:source -DestinationPath (Join-Path $script:source 'nested') } | Should -Throw '*must be separate*'
        { & $script:snapshotScript -SourcePath $script:source -DestinationPath $script:root } | Should -Throw '*must be separate*'
        $null = New-Item -ItemType Directory -Path $script:destination
        { & $script:snapshotScript -SourcePath $script:source -DestinationPath $script:destination } | Should -Throw '*already exists*'
    }
}
