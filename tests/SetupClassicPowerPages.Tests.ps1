BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
}

Describe 'Classic Power Pages site setup helpers' {
    It 'reads site copies, ignores non-table entries and summarizes them' {
        $config = @{ classicPowerPagesSites = @(@{ name = 'Portal'; path = 'pages/portal'; extra = 'kept' }, 'junk') }

        $sites = @(Get-SetupClassicPowerPagesSiteConfiguration -Config $config)

        $sites.Count | Should -Be 1
        $sites[0]['extra'] | Should -Be 'kept'
        $sites[0]['name'] = 'Changed'
        $config.classicPowerPagesSites[0]['name'] | Should -Be 'Portal'
        @(Get-SetupClassicPowerPagesSiteConfiguration -Config @{}).Count | Should -Be 0
        Get-SetupClassicPowerPagesSiteSummary -Site @() | Should -Be 'Not configured'
        Get-SetupClassicPowerPagesSiteSummary -Site $sites | Should -Be '1 site: Changed'
    }

    It 'validates the runtime contract for each site' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'pages/portal') -Force | Out-Null
        $good = @{ name = 'Portal'; path = 'pages/portal'; websiteId = [guid]::NewGuid().ToString(); modelVersion = 2; deploymentProfiles = @{ Test = 'test' } }

        @(Get-SetupClassicPowerPagesSiteIssue -RepositoryRoot $root -Site @($good)).Count | Should -Be 0
        Get-SetupClassicPowerPagesSiteWarning -RepositoryRoot $root -Site @($good) | Should -Be ''

        $bad = @(
            @{ name = 'Portal'; path = 'missing'; websiteId = 'nope'; modelVersion = 3; deploymentProfiles = @{ Test = 'a/b' } }
            @{ name = 'portal'; path = 'pages/portal'; websiteId = [guid]::NewGuid().ToString() }
            @{ path = 'pages/portal'; websiteId = [guid]::NewGuid().ToString(); deploymentProfiles = 'x' }
        )
        $messages = (Get-SetupClassicPowerPagesSiteIssue -RepositoryRoot $root -Site $bad).Message -join "`n"

        $messages | Should -Match 'not a folder'
        $messages | Should -Match 'websiteId must be'
        $messages | Should -Match 'modelVersion must be'
        $messages | Should -Match "needs a profile name"
        $messages | Should -Match 'name must be unique'
        $messages | Should -Match 'name is required'
        $messages | Should -Match 'must map environment names'
        Get-SetupClassicPowerPagesSiteWarning -RepositoryRoot $root -Site $bad | Should -Match '^Fix \d+ classic Power Pages site issue'
    }

    It 'applies the runtime profile-name and duplicate-folder rules' {
        $root = Join-Path $TestDrive 'repo-rules'
        New-Item -ItemType Directory -Path (Join-Path $root 'pages/portal') -Force | Out-Null
        $id = [guid]::NewGuid().ToString()
        $sites = @(
            @{ name = 'First'; path = 'pages/portal'; websiteId = $id; deploymentProfiles = @{ Test = 'test west'; Prod = '.prod' } }
            @{ name = 'Second'; path = 'Pages\Portal\'; websiteId = $id }
        )

        $messages = (Get-SetupClassicPowerPagesSiteIssue -RepositoryRoot $root -Site $sites).Message

        @($messages | Where-Object { $_ -like "*needs a profile name*" }).Count | Should -Be 2
        @($messages | Where-Object { $_ -like "*already used by another site*" }).Count | Should -Be 1
    }

    It 'reads the existing sites for preservation only when none were changed' {
        $root = Join-Path $TestDrive 'repo-preserve'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value "@{ classicPowerPagesSites = @(@{ name = 'Portal'; path = 'pages/portal' }) }"

        @(Get-SetupClassicPowerPagesSiteForPreservation -RepositoryRoot $root -Site $null)[0]['path'] | Should -Be 'pages/portal'
        @(Get-SetupClassicPowerPagesSiteForPreservation -RepositoryRoot $root -Site @(@{ name = 'Other'; path = 'pages/other' }))[0]['path'] | Should -Be 'pages/other'
        @(Get-SetupClassicPowerPagesSiteForPreservation -RepositoryRoot (Join-Path $TestDrive 'nowhere') -Site $null).Count | Should -Be 0
    }

    It 'lists unique environment names and builds setup-map items' {
        $state = @([pscustomobject]@{ DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'Test' }, 'Prod') },
            [pscustomobject]@{ DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'Test' }) })

        @(Get-SetupClassicPowerPagesEnvironmentName -BranchState $state) | Should -Be @('Test', 'Prod')

        $items = @(Get-SetupClassicPowerPagesSiteMenuItems -Site @(@{ name = 'Portal'; path = 'pages/portal' }))
        $items.Count | Should -Be 2
        $items[0].Target.Kind | Should -Be 'Site'
        $items[1].Target.Kind | Should -Be 'Add'
    }

    It 'writes and removes the classicPowerPagesSites value while keeping other settings' {
        $path = Join-Path $TestDrive 'alm-config.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    nodeVersion = '22'`n}"
        $site = @{ name = 'Portal'; path = 'pages/portal'; websiteId = '00000000-0000-0000-0000-000000000001'; deploymentProfiles = @{ Test = 'test' } }

        Set-AlmClassicPowerPagesSitesInFile -ConfigPath $path -Site @($site) | Should -BeTrue

        $written = Import-PowerShellDataFile -LiteralPath $path
        $written.nodeVersion | Should -Be '22'
        @($written.classicPowerPagesSites)[0].deploymentProfiles.Test | Should -Be 'test'

        Set-AlmClassicPowerPagesSitesInFile -ConfigPath $path -Site @() | Should -BeTrue
        $cleared = Import-PowerShellDataFile -LiteralPath $path
        $cleared.ContainsKey('classicPowerPagesSites') | Should -BeFalse
        $cleared.nodeVersion | Should -Be '22'
    }
}
