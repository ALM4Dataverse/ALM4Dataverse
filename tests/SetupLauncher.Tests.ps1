BeforeAll {
    $script:launcher = Join-Path (Split-Path $PSScriptRoot -Parent) 'copy-to-your-repo/alm4d.ps1'

    function Invoke-FixtureGit {
        param([string[]]$Arguments)

        & git @Arguments
        if ($LASTEXITCODE -ne 0) { throw "Fixture Git command failed: $Arguments" }
    }

    function Initialize-LauncherFixture {
        param([string]$Provider, [string]$Reference)

        $application = Join-Path $script:fixtureRoot 'application'
        $shared = Join-Path $script:fixtureRoot 'shared'
        Invoke-FixtureGit @('init', '-q', '-b', 'main', $application)
        Invoke-FixtureGit @('init', '-q', '-b', 'main', $shared)
        if ($Provider -eq 'GitHub') {
            $appUrl = 'https://github.com/example/app.git'
            $sharedUrl = 'https://github.com/example/shared.git'
            $sharedName = 'example/shared'
        }
        elseif ($Provider -eq 'GitLab') {
            $appUrl = 'https://gitlab.com/example/sub/app.git'
            $sharedUrl = 'https://gitlab.com/example/sub/shared.git'
            $sharedName = 'example/sub/shared'
        }
        else {
            $appUrl = 'git@ssh.dev.azure.com:v3/example/Example%20Project/App'
            $sharedUrl = 'git@ssh.dev.azure.com:v3/example/Example%20Project/Shared%20Repo'
            $sharedName = 'Shared Repo'
        }

        Invoke-FixtureGit @('config', '--file', $env:GIT_CONFIG_GLOBAL, '--add', "url.$application.insteadOf", $appUrl)
        Invoke-FixtureGit @('config', '--file', $env:GIT_CONFIG_GLOBAL, '--add', "url.$shared.insteadOf", $sharedUrl)
        Invoke-FixtureGit @('-C', $application, 'remote', 'add', 'origin', $appUrl)
        Set-Content -LiteralPath (Join-Path $application 'alm-config.psd1') "@{ provider = '$Provider'; repository = '$sharedName'; ref = '$Reference' }"
        Invoke-FixtureGit @('-C', $application, 'add', 'alm-config.psd1')
        Invoke-FixtureGit @('-C', $application, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qm', 'Application config')

        $cliBin = Join-Path $shared 'cli/bin'
        $null = New-Item -ItemType Directory -Path $cliBin -Force
        Set-Content -LiteralPath (Join-Path $cliBin 'alm4d.ps1') @'
$sharedRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$configText = ''
$argumentList = @($args)
for ($index = 0; $index -lt $argumentList.Count; $index++) {
    if ($argumentList[$index] -eq '--config-source' -and $index + 1 -lt $argumentList.Count) {
        $configText = Get-Content -LiteralPath $argumentList[$index + 1] -Raw
    }
}
[pscustomobject]@{
    Source = $sharedRoot
    EntryPoint = 'cli/bin/alm4d.ps1'
    Arguments = $argumentList
    Marker = Get-Content -LiteralPath (Join-Path $sharedRoot 'marker.txt') -Raw
    ConfigText = $configText
}
'@
        Set-Content -LiteralPath (Join-Path $shared 'marker.txt') -NoNewline 'configured source'
        Invoke-FixtureGit @('-C', $shared, 'add', '.')
        Invoke-FixtureGit @('-C', $shared, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qm', 'Pinned source')

        [pscustomobject]@{
            Application = $application
            Config = Join-Path $application 'alm-config.psd1'
            Shared = $shared
        }
    }
}

Describe 'Application CLI launcher' {
    BeforeEach {
        $script:previousGitConfig = $env:GIT_CONFIG_GLOBAL
        $script:fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $script:fixtureRoot -Force
        $env:GIT_CONFIG_GLOBAL = Join-Path $script:fixtureRoot 'gitconfig'
    }

    AfterEach {
        $env:GIT_CONFIG_GLOBAL = $script:previousGitConfig
    }

    It 'runs the committed shared CLI for a GitHub fork tag ahead of a same-named branch and targets the application clone' {
        $fixture = Initialize-LauncherFixture -Provider GitHub -Reference 'v1.2.3'
        Invoke-FixtureGit @('-C', $fixture.Shared, 'tag', 'v1.2.3')
        Set-Content -LiteralPath (Join-Path $fixture.Shared 'marker.txt') -NoNewline 'newer source'
        Invoke-FixtureGit @('-C', $fixture.Shared, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qam', 'Newer source')
        Invoke-FixtureGit @('-C', $fixture.Shared, 'branch', 'v1.2.3')
        Set-Content -LiteralPath $fixture.Config "@{ provider = 'GitHub'; repository = 'example/shared'; ref = 'main' }"
        $before = Get-Content -LiteralPath $fixture.Config -Raw

        $result = & $script:launcher -RepositoryPath $fixture.Application setup --console

        $result.Marker | Should -Be 'configured source'
        $result.EntryPoint | Should -Be 'cli/bin/alm4d.ps1'
        $result.Arguments | Should -Contain 'setup'
        $result.Arguments | Should -Contain '--console'
        $result.Arguments | Should -Contain '--local'
        $result.Arguments | Should -Contain $fixture.Application
        $result.Arguments | Should -Contain '--config-source'
        $configSourceIndex = [Array]::IndexOf([string[]]$result.Arguments, '--config-source')
        $result.Arguments[$configSourceIndex + 1] | Should -Not -Be (Join-Path $fixture.Application 'alm-config.psd1')
        $result.ConfigText | Should -Match "ref = 'v1\.2\.3'"
        $result.ConfigText | Should -Not -Match "ref = 'main'"
        $result.Source | Should -Not -Exist
        (Get-Content -LiteralPath $fixture.Config -Raw) | Should -Be $before
    }

    It 'runs the shared CLI for a GitLab nested-group repository tag and treats --gitlab as an explicit target' {
        $fixture = Initialize-LauncherFixture -Provider GitLab -Reference 'v1.2.3'
        Invoke-FixtureGit @('-C', $fixture.Shared, 'tag', 'v1.2.3')
        Set-Content -LiteralPath (Join-Path $fixture.Shared 'marker.txt') -NoNewline 'newer source'
        Invoke-FixtureGit @('-C', $fixture.Shared, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qam', 'Newer source')
        Invoke-FixtureGit @('-C', $fixture.Shared, 'branch', 'v1.2.3')
        Set-Content -LiteralPath (Join-Path $fixture.Shared '.gitlab-ci.yml') "variables:`n  ALM_SHARED_TEMPLATE_VERSION: '15'"
        Invoke-FixtureGit @('-C', $fixture.Shared, 'tag', '-f', 'v1.2.3', 'HEAD~1')
        Invoke-FixtureGit @('-C', $fixture.Shared, 'add', '.gitlab-ci.yml')
        Invoke-FixtureGit @('-C', $fixture.Shared, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qm', 'GitLab pipeline')

        $result = & $script:launcher -RepositoryPath $fixture.Application setup --gitlab example/sub/app

        $result.Marker | Should -Be 'configured source'
        $result.Arguments | Should -Contain '--gitlab'
        $result.Arguments | Should -Not -Contain '--local'
        $result.Arguments | Should -Not -Contain '--config-source'

        $script:fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $script:fixtureRoot -Force
        $fixture2 = Initialize-LauncherFixture -Provider GitLab -Reference 'main'
        $result2 = & $script:launcher -RepositoryPath $fixture2.Application
        $result2.Arguments[0] | Should -Be '--local'
        $result2.ConfigText | Should -Match "provider = 'GitLab'"
        $result2.ConfigText | Should -Match "repository = 'example/sub/shared'"
    }

    It 'runs the shared CLI for an Azure DevOps branch and supplies the local target without arguments' {
        $fixture = Initialize-LauncherFixture -Provider azDO -Reference 'releases/production'
        Invoke-FixtureGit @('-C', $fixture.Shared, 'branch', 'releases/production')

        $result = & $script:launcher -RepositoryPath $fixture.Application

        $result.Marker | Should -Be 'configured source'
        $result.EntryPoint | Should -Be 'cli/bin/alm4d.ps1'
        $result.Arguments.Count | Should -Be 4
        $result.Arguments[0] | Should -Be '--local'
        $result.Arguments[1] | Should -Be $fixture.Application
        $result.Arguments[2] | Should -Be '--config-source'
        $result.Arguments[3] | Should -BeLike '*alm-config.psd1'
        $result.ConfigText | Should -Match "ref = 'releases/production'"
        $result.Source | Should -Not -Exist
    }

    It 'runs the shared CLI for an Azure DevOps <Kind>' -ForEach @(@{ Kind = 'release tag' }, @{ Kind = 'commit' }) {
        $fixture = Initialize-LauncherFixture -Provider azDO -Reference 'refs/tags/v1.2.3'
        Invoke-FixtureGit @('-C', $fixture.Shared, 'tag', 'v1.2.3')
        if ($Kind -eq 'commit') {
            $commit = [string](& git -C $fixture.Shared rev-parse HEAD)
            Set-Content -LiteralPath $fixture.Config "@{ provider = 'azDO'; repository = 'Shared Repo'; ref = '$commit' }"
            Invoke-FixtureGit @('-C', $fixture.Application, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qam', 'Pin commit')
        }
        Set-Content -LiteralPath (Join-Path $fixture.Shared 'marker.txt') -NoNewline 'newer source'
        Invoke-FixtureGit @('-C', $fixture.Shared, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qam', 'Newer source')

        (& $script:launcher -RepositoryPath $fixture.Application).Marker | Should -Be 'configured source'
    }

    It 'does not override an explicit target supplied to the CLI' {
        $fixture = Initialize-LauncherFixture -Provider GitHub -Reference 'main'

        $result = & $script:launcher -RepositoryPath $fixture.Application help branch --local 'C:\src\other-app'

        $result.Arguments | Should -Contain 'help'
        $result.Arguments | Should -Contain 'branch'
        $result.Arguments | Should -Contain 'C:\src\other-app'
        $result.Arguments | Should -Not -Contain $fixture.Application
        $result.Arguments | Should -Not -Contain '--config-source'
    }

    It 'fails rather than running the shared default branch when the configured ref is missing' {
        $fixture = Initialize-LauncherFixture -Provider GitHub -Reference 'missing-ref'

        { & $script:launcher -RepositoryPath $fixture.Application } | Should -Throw "*fetch 'missing-ref' from 'example/shared'*"
    }

    It 'runs the shared CLI without terminating the host and cleans up when it fails' {
        $fixture = Initialize-LauncherFixture -Provider GitHub -Reference 'main'
        $marker = Join-Path $TestDrive ("launcher-nested-" + [guid]::NewGuid().ToString('n') + '.txt')
        Set-Content -LiteralPath (Join-Path $fixture.Shared 'cli/bin/alm4d.ps1') @'
if ($env:ALM4D_LAUNCHER_NO_EXIT -ne '1') { exit 9 }
$sharedRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Set-Content -LiteralPath $env:ALM4D_LAUNCHER_TEST_OUTPUT -Value $sharedRoot -NoNewline
Write-Output 'nested failure output'
return 7
'@
        Invoke-FixtureGit @('-C', $fixture.Shared, 'add', '-A')
        Invoke-FixtureGit @('-C', $fixture.Shared, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qm', 'Nested exit scenario')
        $previousMarker = $env:ALM4D_LAUNCHER_TEST_OUTPUT
        $env:ALM4D_LAUNCHER_TEST_OUTPUT = $marker
        try {
            $output = @(& pwsh -NoProfile -File $script:launcher -RepositoryPath $fixture.Application 2>&1)
            $nestedExitCode = $LASTEXITCODE
            $nestedExitCode | Should -Be 7
        }
        finally {
            if ($null -eq $previousMarker) { Remove-Item Env:\ALM4D_LAUNCHER_TEST_OUTPUT -ErrorAction SilentlyContinue }
            else { $env:ALM4D_LAUNCHER_TEST_OUTPUT = $previousMarker }
        }
        ($output -join "`n") | Should -Match 'nested failure output'
        @($output | Where-Object { ([string]$_).Trim() -eq '7' }).Count | Should -Be 0
        $sharedPath = Get-Content -LiteralPath $marker -Raw
        Test-Path -LiteralPath $sharedPath | Should -BeFalse
    }

    It 'fails clearly when the configured shared ref does not include the CLI' {
        $fixture = Initialize-LauncherFixture -Provider GitHub -Reference 'main'
        Remove-Item -LiteralPath (Join-Path $fixture.Shared 'cli') -Recurse -Force
        Invoke-FixtureGit @('-C', $fixture.Shared, 'add', '-A')
        Invoke-FixtureGit @('-C', $fixture.Shared, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qm', 'Remove CLI')

        { & $script:launcher -RepositoryPath $fixture.Application } | Should -Throw "*does not contain cli/bin/alm4d.ps1*"
    }
}
