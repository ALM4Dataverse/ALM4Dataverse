BeforeAll {
    $script:snapshotScript = Join-Path (Split-Path $PSScriptRoot -Parent) 'pipelines/scripts/snapshot-build-artifacts.ps1'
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
