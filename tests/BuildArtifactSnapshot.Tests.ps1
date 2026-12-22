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
        Copy-Item -LiteralPath (Join-Path $script:repositoryRoot 'pipelines/scripts/ci-output.ps1') -Destination $scripts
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

Describe 'Shared runtime artifact copy' {
    BeforeAll {
        . (Join-Path $script:repositoryRoot 'pipelines/scripts/common.ps1')
    }

    BeforeEach {
        $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:source = Join-Path $script:root 'shared'
        $script:destination = Join-Path $script:root 'artifacts/alm'
        $null = New-Item -ItemType Directory -Path $script:source, $script:root -Force
        $script:savedExitCode = $global:LASTEXITCODE
    }

    AfterEach {
        $global:LASTEXITCODE = $script:savedExitCode
    }

    It 'copies tracked and untracked non-ignored working-tree files without .git, ignored or maintainer files' {
        $null = New-Item -ItemType Directory -Path (Join-Path $script:source 'pipelines/scripts'), (Join-Path $script:source 'custom-hooks'), (Join-Path $script:source 'docs'), (Join-Path $script:source 'config'), (Join-Path $script:source 'ignored-dir') -Force
        Set-Content -LiteralPath (Join-Path $script:source '.gitignore') -Value "ignored.txt`nignored-dir/`n*.tmp"
        Set-Content -LiteralPath (Join-Path $script:source 'pipelines/scripts/run.ps1') -Value 'tracked version'
        $unicodeHook = "custom-hooks/$([char]0x00FC)nicode.ps1"
        $null = New-Item -ItemType Directory -Path (Join-Path $script:source 'cli') -Force
        Set-Content -LiteralPath (Join-Path $script:source 'cli/alm4d.psm1') -Value 'cli'
        Set-Content -LiteralPath (Join-Path $script:source 'custom-hooks/audit.ps1') -Value 'hook'
        Set-Content -LiteralPath (Join-Path $script:source $unicodeHook) -Value 'unicode'
        Set-Content -LiteralPath (Join-Path $script:source 'docs/guide.md') -Value 'guide'
        Set-Content -LiteralPath (Join-Path $script:source 'README.md') -Value 'readme'
        Set-Content -LiteralPath (Join-Path $script:source 'ignored.txt') -Value 'ignored'
        Set-Content -LiteralPath (Join-Path $script:source 'ignored-dir/file.txt') -Value 'ignored'
        Set-Content -LiteralPath (Join-Path $script:source 'scratch.tmp') -Value 'ignored'
        Set-Content -LiteralPath (Join-Path $script:source 'config/new.json') -Value '{}'

        & git -C $script:source init --quiet 2>$null
        & git -C $script:source add .gitignore pipelines/scripts/run.ps1 cli/alm4d.psm1 custom-hooks/audit.ps1 $unicodeHook docs/guide.md README.md 2>$null
        $global:LASTEXITCODE | Should -Be 0
        # The artifact must match the scripts executed from the working tree, not the index.
        Set-Content -LiteralPath (Join-Path $script:source 'pipelines/scripts/run.ps1') -Value 'working tree version'

        Copy-AlmSharedRuntime -SourcePath $script:source -DestinationPath $script:destination

        Get-Content -LiteralPath (Join-Path $script:destination 'pipelines/scripts/run.ps1') | Should -Be 'working tree version'
        Get-Content -LiteralPath (Join-Path $script:destination 'custom-hooks/audit.ps1') | Should -Be 'hook'
        Get-Content -LiteralPath (Join-Path $script:destination $unicodeHook) | Should -Be 'unicode'
        Get-Content -LiteralPath (Join-Path $script:destination 'config/new.json') | Should -Be '{}'
        Test-Path -LiteralPath (Join-Path $script:destination '.git') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination '.gitignore') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination 'cli') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination 'docs') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination 'README.md') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination 'ignored.txt') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination 'ignored-dir') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination 'scratch.tmp') | Should -BeFalse
    }

    It 'copies an extracted non-Git action tree without .git or maintainer entries' {
        $null = New-Item -ItemType Directory -Path (Join-Path $script:source 'pipelines/scripts'), (Join-Path $script:source 'custom-hooks'), (Join-Path $script:source 'cli'), (Join-Path $script:source 'docs'), (Join-Path $script:source 'nested/module/.git') -Force
        Set-Content -LiteralPath (Join-Path $script:source 'pipelines/scripts/run.ps1') -Value 'runtime'
        Set-Content -LiteralPath (Join-Path $script:source 'custom-hooks/audit.ps1') -Value 'hook'
        Set-Content -LiteralPath (Join-Path $script:source 'cli/alm4d.psm1') -Value 'cli'
        Set-Content -LiteralPath (Join-Path $script:source 'docs/guide.md') -Value 'guide'
        Set-Content -LiteralPath (Join-Path $script:source 'nested/module/.git/config') -Value 'metadata'
        Set-Content -LiteralPath (Join-Path $script:source 'nested/module/file.ps1') -Value 'module'

        Copy-AlmSharedRuntime -SourcePath $script:source -DestinationPath $script:destination

        Get-Content -LiteralPath (Join-Path $script:destination 'pipelines/scripts/run.ps1') | Should -Be 'runtime'
        Get-Content -LiteralPath (Join-Path $script:destination 'custom-hooks/audit.ps1') | Should -Be 'hook'
        Get-Content -LiteralPath (Join-Path $script:destination 'nested/module/file.ps1') | Should -Be 'module'
        Test-Path -LiteralPath (Join-Path $script:destination 'cli') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination 'docs') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination 'nested/module/.git') | Should -BeFalse
    }

    It 'resolves relative paths against the PowerShell location' {
        $work = Join-Path $script:root 'work'
        $other = Join-Path $script:root 'other'
        $null = New-Item -ItemType Directory -Path (Join-Path $work 'shared'), $other -Force
        Set-Content -LiteralPath (Join-Path $work 'shared/file.txt') -Value 'relative'
        $savedLocation = Get-Location
        $savedCurrentDirectory = [Environment]::CurrentDirectory
        try {
            Set-Location -LiteralPath $work
            [Environment]::CurrentDirectory = $other
            Copy-AlmSharedRuntime -SourcePath 'shared' -DestinationPath 'artifacts/alm'
            Get-Content -LiteralPath (Join-Path $work 'artifacts/alm/file.txt') | Should -Be 'relative'
            Test-Path -LiteralPath (Join-Path $other 'artifacts') | Should -BeFalse
        }
        finally {
            Set-Location -LiteralPath $savedLocation
            [Environment]::CurrentDirectory = $savedCurrentDirectory
        }
    }

    It 'excludes maintainer-only entries and nested maintenance paths in <Mode> copies' -ForEach @(
        @{ Mode = 'Git'; Git = $true }
        @{ Mode = 'non-Git'; Git = $false }
    ) {
        $null = New-Item -ItemType Directory -Path (Join-Path $script:source 'pipelines/scripts'), (Join-Path $script:source 'pipelines/maintenance'), (Join-Path $script:source '.agents') -Force
        Set-Content -LiteralPath (Join-Path $script:source 'pipelines/scripts/run.ps1') -Value 'runtime'
        Set-Content -LiteralPath (Join-Path $script:source 'pipelines/maintenance/track-upstream-release.yml') -Value 'maintenance'
        Set-Content -LiteralPath (Join-Path $script:source '.agents/notes.md') -Value 'agent instructions'
        Set-Content -LiteralPath (Join-Path $script:source '.gitleaks.toml') -Value 'scan configuration'
        if ($Git) {
            & git -C $script:source init --quiet 2>$null
            & git -C $script:source add pipelines/scripts/run.ps1 pipelines/maintenance/track-upstream-release.yml .agents/notes.md .gitleaks.toml 2>$null
            $global:LASTEXITCODE | Should -Be 0
        }

        Copy-AlmSharedRuntime -SourcePath $script:source -DestinationPath $script:destination

        Get-Content -LiteralPath (Join-Path $script:destination 'pipelines/scripts/run.ps1') | Should -Be 'runtime'
        Test-Path -LiteralPath (Join-Path $script:destination 'pipelines/maintenance') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination '.agents') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination '.gitleaks.toml') | Should -BeFalse
    }

    It 'classifies every real top-level repository entry as packaged or excluded' {
        $exclusions = Get-AlmSharedRuntimeExclusion
        $packagedTopLevelEntries = @('LICENSE', 'alm-config-defaults.psd1', 'pipelines')
        # Use tracked paths so local logs, coverage output and other ignored working-tree
        # files cannot make this classification test depend on who ran it.
        $realEntries = @(& git -C $script:repositoryRoot ls-files |
                ForEach-Object { ($_ -split '/')[0] } |
                Sort-Object -Unique)

        foreach ($entry in $realEntries) {
            $classified = ($exclusions.TopLevelEntries -contains $entry) -or ($packagedTopLevelEntries -contains $entry)
            $classified | Should -BeTrue -Because "top-level '$entry' must be deliberately packaged or excluded"
        }
        $exclusions.TopLevelEntries | Should -Contain '.agents'
        $exclusions.TopLevelEntries | Should -Contain '.gitleaks.toml'
        $exclusions.RelativePaths | Should -Contain 'pipelines/maintenance'
    }

    It 'accepts a Git checkout reached through a linked ancestor' {
        $realParent = Join-Path $script:root 'real-parent'
        $repoSource = Join-Path $realParent 'shared'
        $null = New-Item -ItemType Directory -Path (Join-Path $repoSource 'pipelines/scripts') -Force
        Set-Content -LiteralPath (Join-Path $repoSource 'pipelines/scripts/run.ps1') -Value 'runtime'
        & git -C $repoSource init --quiet 2>$null
        & git -C $repoSource add pipelines/scripts/run.ps1 2>$null
        $global:LASTEXITCODE | Should -Be 0
        $linkedParent = Join-Path $script:root 'linked-parent'
        try {
            $null = New-Item -ItemType SymbolicLink -Path $linkedParent -Target $realParent -ErrorAction Stop
        }
        catch {
            Set-ItResult -Skipped -Because 'creating symbolic links is not supported on this runner'
            return
        }
        Copy-AlmSharedRuntime -SourcePath (Join-Path $linkedParent 'shared') -DestinationPath $script:destination
        Get-Content -LiteralPath (Join-Path $script:destination 'pipelines/scripts/run.ps1') | Should -Be 'runtime'
    }

    It 'fails instead of copying when a .git directory is not a valid work tree' {
        $null = New-Item -ItemType Directory -Path (Join-Path $script:source '.git') -Force
        Set-Content -LiteralPath (Join-Path $script:source 'ignored.txt') -Value 'x'

        { Copy-AlmSharedRuntime -SourcePath $script:source -DestinationPath $script:destination } | Should -Throw '*Git work tree*'
        Test-Path -LiteralPath $script:destination | Should -BeFalse
    }

    It 'rejects linked or reparse paths in <Mode> copies' -ForEach @(
        @{ Mode = 'Git'; Git = $true }
        @{ Mode = 'non-Git'; Git = $false }
    ) {
        $outside = Join-Path $script:root 'outside'
        $null = New-Item -ItemType Directory -Path (Join-Path $script:source 'custom-hooks'), (Join-Path $script:source 'pipelines/scripts'), $outside -Force
        Set-Content -LiteralPath (Join-Path $script:source 'pipelines/scripts/run.ps1') -Value 'runtime'
        Set-Content -LiteralPath (Join-Path $outside 'secret.txt') -Value 'outside'
        $link = Join-Path $script:source 'custom-hooks/linked'
        try {
            $null = New-Item -ItemType SymbolicLink -Path $link -Target $outside -ErrorAction Stop
        }
        catch {
            Set-ItResult -Skipped -Because 'creating symbolic links is not supported on this runner'
            return
        }
        if ($Git) {
            & git -C $script:source init --quiet 2>$null
            & git -C $script:source add pipelines/scripts/run.ps1 custom-hooks/linked 2>$null
            $global:LASTEXITCODE | Should -Be 0
        }

        { Copy-AlmSharedRuntime -SourcePath $script:source -DestinationPath $script:destination } | Should -Throw '*linked or reparse*'
        Test-Path -LiteralPath (Join-Path $script:destination 'custom-hooks/linked') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:destination 'custom-hooks/linked/secret.txt') | Should -BeFalse
    }

    It 'refuses overlapping or already existing destinations' {
        Set-Content -LiteralPath (Join-Path $script:source 'file.txt') -Value 'x'
        { Copy-AlmSharedRuntime -SourcePath $script:source -DestinationPath (Join-Path $script:source 'nested') } | Should -Throw '*must be separate*'
        { Copy-AlmSharedRuntime -SourcePath $script:source -DestinationPath $script:root } | Should -Throw '*must be separate*'
        $null = New-Item -ItemType Directory -Path $script:destination -Force
        { Copy-AlmSharedRuntime -SourcePath $script:source -DestinationPath $script:destination } | Should -Throw '*already exists*'
    }
}
