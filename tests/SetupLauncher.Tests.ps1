BeforeAll {
    $script:launcher = Join-Path (Split-Path $PSScriptRoot -Parent) 'copy-to-your-repo/edit-alm-config.ps1'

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
            $entrypoint = 'setup-github.ps1'
        }
        else {
            $appUrl = 'git@ssh.dev.azure.com:v3/example/Example%20Project/App'
            $sharedUrl = 'git@ssh.dev.azure.com:v3/example/Example%20Project/Shared%20Repo'
            $sharedName = 'Shared Repo'
            $entrypoint = 'setup-azdo.ps1'
        }

        Invoke-FixtureGit @('config', '--file', $env:GIT_CONFIG_GLOBAL, '--add', "url.$application.insteadOf", $appUrl)
        Invoke-FixtureGit @('config', '--file', $env:GIT_CONFIG_GLOBAL, '--add', "url.$shared.insteadOf", $sharedUrl)
        Invoke-FixtureGit @('-C', $application, 'remote', 'add', 'origin', $appUrl)
        Set-Content -LiteralPath (Join-Path $application 'alm-config.psd1') "@{ provider = '$Provider'; repository = '$sharedName'; ref = '$Reference' }"
        Invoke-FixtureGit @('-C', $application, 'add', 'alm-config.psd1')
        Invoke-FixtureGit @('-C', $application, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qm', 'Application config')

        Set-Content -LiteralPath (Join-Path $shared $entrypoint) @'
[CmdletBinding()]
param(
    [string]$ALM4DataverseRef, [string]$ConfiguredSharedRepository,
    [string]$RepositoryFullName, [string]$OrganizationName, [string]$ProjectName,
    [string]$RepositoryName, [switch]$ApplyConfig, [switch]$PreviewOnly, [switch]$Console
)
[pscustomobject]@{
    Source = Split-Path $PSScriptRoot -Parent
    EntryPoint = Split-Path $PSCommandPath -Leaf
    Arguments = $PSBoundParameters
    Marker = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'marker.txt') -Raw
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

Describe 'Application setup launcher' {
    BeforeEach {
        $script:previousGitConfig = $env:GIT_CONFIG_GLOBAL
        $script:fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:fixtureRoot | Out-Null
        $env:GIT_CONFIG_GLOBAL = Join-Path $script:fixtureRoot 'gitconfig'
    }

    AfterEach {
        $env:GIT_CONFIG_GLOBAL = $script:previousGitConfig
    }

    It 'runs a GitHub fork tag ahead of a same-named branch and ignores an uncommitted ref' {
        $fixture = Initialize-LauncherFixture -Provider GitHub -Reference 'v1.2.3'
        Invoke-FixtureGit @('-C', $fixture.Shared, 'tag', 'v1.2.3')
        Set-Content -LiteralPath (Join-Path $fixture.Shared 'marker.txt') -NoNewline 'newer source'
        Invoke-FixtureGit @('-C', $fixture.Shared, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qam', 'Newer source')
        Invoke-FixtureGit @('-C', $fixture.Shared, 'branch', 'v1.2.3')
        Set-Content -LiteralPath $fixture.Config "@{ provider = 'GitHub'; repository = 'example/shared'; ref = 'main' }"

        $result = & $script:launcher -RepositoryPath $fixture.Application -ApplyConfig -PreviewOnly -Console

        $result.Marker | Should -Be 'configured source'
        $result.EntryPoint | Should -Be 'setup-github.ps1'
        $result.Arguments.ALM4DataverseRef | Should -Be 'v1.2.3'
        $result.Arguments.ConfiguredSharedRepository | Should -Be 'example/shared'
        $result.Arguments.RepositoryFullName | Should -Be 'example/app'
        $result.Arguments.ApplyConfig | Should -BeTrue
        $result.Arguments.PreviewOnly | Should -BeTrue
        $result.Arguments.Console | Should -BeTrue
        $fixture.Config | Should -FileContentMatch "ref = 'main'"
        $result.Source | Should -Not -Exist
    }

    It 'runs the Azure DevOps branch using the application project from its SSH origin' {
        $fixture = Initialize-LauncherFixture -Provider azDO -Reference 'releases/production'
        Invoke-FixtureGit @('-C', $fixture.Shared, 'branch', 'releases/production')

        $result = & $script:launcher -RepositoryPath $fixture.Application

        $result.Marker | Should -Be 'configured source'
        $result.EntryPoint | Should -Be 'setup-azdo.ps1'
        $result.Arguments.ConfiguredSharedRepository | Should -Be 'Shared Repo'
        $result.Arguments.OrganizationName | Should -Be 'example'
        $result.Arguments.ProjectName | Should -Be 'Example Project'
        $result.Arguments.RepositoryName | Should -Be 'App'
        $result.Arguments.ALM4DataverseRef | Should -Be 'releases/production'
        $result.Arguments.ContainsKey('ApplyConfig') | Should -BeFalse
    }

    It 'fails rather than running the shared default branch when the configured ref is missing' {
        $fixture = Initialize-LauncherFixture -Provider GitHub -Reference 'missing-ref'

        { & $script:launcher -RepositoryPath $fixture.Application } | Should -Throw "*fetch 'missing-ref' from 'example/shared'*"
    }

    It 'runs matching older GitHub setup without passing unsupported repository options' {
        $fixture = Initialize-LauncherFixture -Provider GitHub -Reference 'main'
        Set-Content -LiteralPath (Join-Path $fixture.Shared 'setup-github.ps1') @'
param([string]$ALM4DataverseRef, [switch]$Console)
"$ALM4DataverseRef console=$Console"
'@
        Invoke-FixtureGit @('-C', $fixture.Shared, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qam', 'Older entrypoint')

        $result = & $script:launcher -RepositoryPath $fixture.Application -Console -WarningVariable launcherWarning

        $result | Should -Be 'main console=True'
        $launcherWarning | Should -Match 'cannot preselect'
    }
}
