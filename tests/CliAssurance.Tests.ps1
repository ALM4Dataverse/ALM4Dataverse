BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
}

Describe 'alm4d assurance commands' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $repo = Join-Path $TestDrive ("app-" + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $repo -Force | Out-Null
        @'
@{
    provider = 'GitHub'
    repository = 'acme/shared'
    ref = 'main'
    branches = @{ main = @{ deploymentEnvironments = @('TEST', 'PROD') } }
    deploymentAssurance = @{ preflight = $true; verification = $true; backup = @{ environments = @() } }
}
'@ | Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1')
        & git -C $repo init --quiet | Out-Null
        & git -C $repo config user.name 'Fixture'
        & git -C $repo config user.email 'fixture@example.invalid'
        & git -C $repo add -- alm-config.psd1 | Out-Null
        & git -C $repo commit --quiet -m 'Initial configuration' | Out-Null
        $script:Repo = $repo
    }

    It 'shows and sets deployment assurance settings' {
        $show = Invoke-Alm4dCli -Arguments @('assurance', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $show.ExitCode | Should -Be 0
        $show.Envelope.data.deploymentAssurance.preflight | Should -BeTrue
        $show.Envelope.data.deploymentAssurance.backup.environments.Count | Should -Be 0

        $set = Invoke-Alm4dCli -Arguments @('assurance', 'set', '--preflight', 'off', '--verification', 'on', '--backup-environment', 'PROD', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $set.ExitCode | Should -Be 0
        $show2 = Invoke-Alm4dCli -Arguments @('assurance', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $show2.Envelope.data.deploymentAssurance.preflight | Should -BeFalse
        $show2.Envelope.data.deploymentAssurance.backup.environments | Should -Contain 'PROD'

        $clear = Invoke-Alm4dCli -Arguments @('assurance', 'set', '--clear-backup-environments', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $clear.ExitCode | Should -Be 0
        $show3 = Invoke-Alm4dCli -Arguments @('assurance', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $show3.Envelope.data.deploymentAssurance.backup.environments.Count | Should -Be 0
    }

    It 'rejects backup environments that are not configured branches' {
        $before = Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw
        $invalidSet = Invoke-Alm4dCli -Arguments @('assurance', 'set', '--backup-environment', 'NOT_A_BRANCH_ENV', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $invalidSet.ExitCode | Should -Be 2
        (Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw) | Should -Be $before

        ($before -replace "environments = @\(\)", "environments = @('UNKNOWN_ENV')") | Set-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        $validate = Invoke-Alm4dCli -Arguments @('config', 'validate', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $validate.ExitCode | Should -Be 0
        $validate.Envelope.data.valid | Should -BeFalse
        @($validate.Envelope.data.issues | Where-Object Path -eq 'deploymentAssurance').Count | Should -BeGreaterThan 0
    }
}
