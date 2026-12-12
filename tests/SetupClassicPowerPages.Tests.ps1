BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    # CI does not install the Dataverse module; these empty stubs let Pester mock the site listing.
    function Get-DataverseConnection {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($Url, $AccessToken)
    }
    function Get-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($Connection, $TableName, $Columns)
    }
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
        New-Item -ItemType Directory -Path (Join-Path $root 'pages/portal/deployment-profiles') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'pages/portal/deployment-profiles/test.deployment.yml') -Value 'a: b'
        $good = @{ name = 'Portal'; path = 'pages/portal'; websiteId = [guid]::NewGuid().ToString(); modelVersion = 2; deploymentProfiles = @{ Test = 'test' } }

        @(Get-SetupClassicPowerPagesSiteIssue -RepositoryRoot $root -Site @($good)).Count | Should -Be 0
        Get-SetupClassicPowerPagesSiteWarning -RepositoryRoot $root -Site @($good) | Should -Be ''

        $missingProfile = @{ name = 'Portal'; path = 'pages/portal'; websiteId = [guid]::NewGuid().ToString(); deploymentProfiles = @{ Prod = 'prod' } }
        (Get-SetupClassicPowerPagesSiteIssue -RepositoryRoot $root -Site @($missingProfile)).Message |
            Should -Match 'deployment-profiles/prod.deployment.yml was not found'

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
        @(Get-SetupClassicPowerPagesSiteForPreservation -RepositoryRoot (Join-Path $TestDrive 'nowhere') -Site $null).Count | Should -Be 0

        # Edited and relocated sites keep the folders already in the committed configuration.
        $paths = @(Get-SetupClassicPowerPagesSiteForPreservation -RepositoryRoot $root -Site @(@{ name = 'Other'; path = 'pages\other\' }, @{ name = 'Again'; path = 'pages/other' })).path
        $paths | Should -Be @('pages\other\', 'pages/portal')
        @(Get-SetupClassicPowerPagesSiteForPreservation -RepositoryRoot $root -Site @()).path | Should -Be @('pages/portal')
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

Describe 'Classic Power Pages site setup prompts' {
    BeforeEach {
        Mock Write-Host {}
        Mock Write-Section {}
        $script:menuAnswers = [System.Collections.Generic.Queue[object]]::new()
    }

    It 'lists standard and enhanced sites by name and leaves out code sites' {
        Mock Get-SetupAccessTokenCallback { { param($resource) $null = $resource; 'token' } }
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Get-DataverseConnection { [pscustomobject]@{ Name = 'connection' } }
        Mock Get-DataverseRecord {
            if ($TableName -eq 'adx_website') { return [pscustomobject]@{ adx_websiteid = 'id-1'; adx_name = 'Zed' } }
            [pscustomobject]@{ powerpagesiteid = 'id-2'; name = 'Alpha'; powerpagesitetype = 1 }
            [pscustomobject]@{ powerpagesiteid = 'id-3'; name = 'Code'; powerpagesitetype = 2 }
        }

        $candidates = @(Get-SetupClassicPowerPagesSiteCandidate -EnvironmentUrl 'https://dev.example.invalid')

        $candidates.Name | Should -Be @('Alpha', 'Zed')
        $candidates[0].ModelVersion | Should -Be 2
        $candidates[1].ModelVersion | Should -Be 1
    }

    It 'treats a table missing from the environment as having no sites and fails without a connection' {
        Mock Get-SetupAccessTokenCallback { { param($resource) $null = $resource; 'token' } }
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Get-DataverseConnection { [pscustomobject]@{ Name = 'connection' } }
        Mock Get-DataverseRecord {
            if ($TableName -eq 'adx_website') { throw 'Table does not exist' }
            [pscustomobject]@{ powerpagesiteid = 'id-2'; name = 'Alpha'; powerpagesitetype = 1 }
        }

        @(Get-SetupClassicPowerPagesSiteCandidate -EnvironmentUrl 'https://dev.example.invalid').Count | Should -Be 1

        Mock Get-DataverseConnection { $null }
        { Get-SetupClassicPowerPagesSiteCandidate -EnvironmentUrl 'https://dev.example.invalid' } | Should -Throw '*Failed to connect*'
    }

    It 'shows the site table rows with profile text, data model and status' {
        Mock Get-SetupWebHost { [pscustomobject]@{} }
        Mock Add-SetupWebContentBlock { $script:block = $Block }

        Show-SetupClassicPowerPagesSiteTable `
            -Site @(@{ name = 'Portal'; path = 'pages/portal'; modelVersion = 2; deploymentProfiles = @{ Test = 'test' } }, @{ name = 'Broken'; path = 'x' }) `
            -Issue @([pscustomobject]@{ Site = 'Broken' })

        $script:block.rows[0] | Should -Be @('Portal', 'pages/portal', 'Enhanced (2)', 'Test=test', 'Ready')
        $script:block.rows[1] | Should -Be @('Broken', 'x', 'Standard (1)', 'PAC default', 'Error')
    }

    It 'includes site details and validation status in its selectable menu row' {
        Get-SetupClassicPowerPagesSiteMenuLabel `
            -Site @{ name = 'Portal'; path = 'pages/portal'; modelVersion = 2; deploymentProfiles = @{ Test = 'test' } } `
            -Issue @([pscustomobject]@{ Site = 'Portal' }) |
            Should -Be 'Portal | Folder: pages/portal | Data model: Enhanced (2) | Profiles: Test=test | Status: Error'
    }

    It 'maps deployment profiles per environment and lets a dash remove one' {
        Mock Read-TextWithDefault {
            switch -Wildcard ($Prompt) {
                '*Test*' { '-' }
                '*Prod*' { ' prod ' }
                default { '' }
            }
        }

        $profiles = Read-SetupClassicPowerPagesDeploymentProfile -SiteName 'Portal' -Current @{ Test = 'old'; Extra = 'kept' } `
            -EnvironmentName @('Test', 'Prod') -HelpDocRelativePath 'docs/x.md' -HelpRef 'main'

        $profiles.Keys | Should -Be @('Prod')
        $profiles['Prod'] | Should -Be 'prod'

        Mock Read-TextWithDefault { '' }
        Read-SetupClassicPowerPagesDeploymentProfile -SiteName 'Portal' -Current $null -EnvironmentName @('Test') `
            -HelpDocRelativePath 'docs/x.md' -HelpRef 'main' | Should -BeNullOrEmpty

        Mock Read-TextWithDefault { $null }
        (Read-SetupClassicPowerPagesDeploymentProfile -SiteName 'Portal' -Current @{ Test = 'old' } -EnvironmentName @('Test') `
                -HelpDocRelativePath 'docs/x.md' -HelpRef 'main')['Test'] | Should -Be 'old'
    }

    It 'applies valid field edits and rejects duplicate names and invalid ids' {
        $arguments = @{ RepositoryRoot = $TestDrive; HelpDocRelativePath = 'docs/x.md'; HelpRef = 'main' }
        $entry = [ordered]@{ name = 'Portal' }
        $other = @(@{ name = 'Other' })

        Mock Read-TextWithDefault { 'other' }
        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field Name -OtherSite $other @arguments | Should -BeTrue
        $entry['name'] | Should -Be 'Portal'
        Mock Read-TextWithDefault { 'Renamed' }
        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field Name -OtherSite $other @arguments | Should -BeTrue
        $entry['name'] | Should -Be 'Renamed'
        Mock Read-TextWithDefault { '' }
        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field Name @arguments | Should -BeFalse

        Mock Select-SetupRepositoryPath { 'pages\portal\' }
        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field Path @arguments | Should -BeTrue
        $entry['path'] | Should -Be 'pages/portal'
        Mock Select-SetupRepositoryPath { '' }
        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field Path @arguments | Should -BeFalse

        $id = [guid]::NewGuid().ToString()
        Mock Read-TextWithDefault { "{$id}" }
        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field WebsiteId @arguments | Should -BeTrue
        $entry['websiteId'] | Should -Be $id
        Mock Read-TextWithDefault { 'not-a-guid' }
        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field WebsiteId @arguments | Should -BeTrue
        $entry['websiteId'] | Should -Be $id

        Mock Select-FromMenu { 1 }
        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field ModelVersion @arguments | Should -BeTrue
        $entry['modelVersion'] | Should -Be 2

        Mock Read-SetupClassicPowerPagesDeploymentProfile { @{ Test = 'test' } }
        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field Profiles @arguments | Should -BeTrue
        $entry['deploymentProfiles']['Test'] | Should -Be 'test'
        Mock Read-SetupClassicPowerPagesDeploymentProfile { $null }
        [void](Read-SetupClassicPowerPagesSiteField -Entry $entry -Field Profiles @arguments)
        $entry.Contains('deploymentProfiles') | Should -BeFalse
    }

    It 'takes the website id from a site listed in the DEV environment' {
        $arguments = @{ RepositoryRoot = $TestDrive; HelpDocRelativePath = 'docs/x.md'; HelpRef = 'main'; EnvironmentUrl = 'https://dev.example.invalid' }
        $entry = [ordered]@{ name = 'Portal' }
        Mock Read-YesNo { $true }
        Mock Get-SetupClassicPowerPagesSiteCandidate { [pscustomobject]@{ Id = 'id-9'; Name = 'Portal'; ModelVersion = 2 } }
        Mock Select-FromMenu { 0 }

        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field WebsiteId @arguments | Should -BeTrue

        $entry['websiteId'] | Should -Be 'id-9'
        $entry['modelVersion'] | Should -Be 2

        Mock Get-SetupClassicPowerPagesSiteCandidate { throw 'offline' }
        Mock Read-TextWithDefault { '' }
        Read-SetupClassicPowerPagesSiteField -Entry $entry -Field WebsiteId @arguments | Should -BeFalse
    }

    It 'adds a site from the focused Add target' {
        $root = Join-Path $TestDrive 'repo-add'
        New-Item -ItemType Directory -Path (Join-Path $root 'pages/portal') -Force | Out-Null
        $id = [guid]::NewGuid().ToString()
        Mock Show-SetupClassicPowerPagesSiteTable {}
        Mock Read-TextWithDefault { if ($Prompt -like 'Name*') { 'Portal' } else { $id } }
        Mock Select-SetupRepositoryPath { 'pages/portal' }
        Mock Select-FromMenu { 1 }
        Mock Read-YesNo { $false }

        $result = Invoke-SetupClassicPowerPagesSiteEditor -RepositoryRoot $root -Site @() -HelpDocRelativePath 'docs/x.md' -HelpRef 'main' `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'Add' })

        $result.Changed | Should -BeTrue
        $result.Site.Count | Should -Be 1
        $result.Site[0]['name'] | Should -Be 'Portal'
        $result.Site[0]['websiteId'] | Should -Be $id
        $result.Site[0]['modelVersion'] | Should -Be 2
        @($result.Issues).Count | Should -Be 0
    }

    It 'does not add a site when the data-model prompt is cancelled' {
        $root = Join-Path $TestDrive 'repo-cancel'
        New-Item -ItemType Directory -Path (Join-Path $root 'pages/portal') -Force | Out-Null
        $id = [guid]::NewGuid().ToString()
        Mock Show-SetupClassicPowerPagesSiteTable {}
        Mock Read-TextWithDefault { if ($Prompt -like 'Name*') { 'Portal' } else { $id } }
        Mock Select-SetupRepositoryPath { 'pages/portal' }
        Mock Select-FromMenu { $null }
        Mock Read-YesNo { $false }

        $result = Invoke-SetupClassicPowerPagesSiteEditor -RepositoryRoot $root -Site @() -HelpDocRelativePath 'docs/x.md' -HelpRef 'main' `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'Add' })

        $result.Changed | Should -BeFalse
        @($result.Site).Count | Should -Be 0
        Should -Invoke Read-YesNo -Times 0 -Exactly
    }

    It 'edits then removes a site from the main menu and reports the change' {
        $root = Join-Path $TestDrive 'repo-edit'
        New-Item -ItemType Directory -Path (Join-Path $root 'pages/portal') -Force | Out-Null
        $site = @{ name = 'Portal'; path = 'pages/portal'; websiteId = [guid]::NewGuid().ToString() }
        Mock Show-SetupClassicPowerPagesSiteTable {}
        # Select Portal, choose Edit, change its data model, finish editing, then choose Remove and Done.
        foreach ($answer in 1, 0, 3, 1, 6, 1, 1, 1) { $script:menuAnswers.Enqueue($answer) }
        Mock Select-FromMenu {
            if ($script:menuAnswers.Count -eq 0) { throw "No selection was queued for '$Title'." }
            $script:menuAnswers.Dequeue()
        }
        Mock Read-YesNo { $true }

        $result = Invoke-SetupClassicPowerPagesSiteEditor -RepositoryRoot $root -Site @($site) -HelpDocRelativePath 'docs/x.md' -HelpRef 'main'

        $result.Changed | Should -BeTrue
        @($result.Site).Count | Should -Be 0
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'leaves the list unchanged on Done and returns null when the menu is cancelled' {
        $root = Join-Path $TestDrive 'repo-done'
        New-Item -ItemType Directory -Path (Join-Path $root 'pages/portal') -Force | Out-Null
        $site = @(Get-SetupClassicPowerPagesSiteConfiguration -Config @{ classicPowerPagesSites = @(@{ name = 'Portal'; path = 'pages/portal'; websiteId = [guid]::NewGuid().ToString() }) })[0]
        $script:classicTableCalls = 0
        $script:classicMainMenuItems = @()
        $script:classicMenuAnswers = [System.Collections.Generic.Queue[object]]::new()
        $script:classicMenuAnswers.Enqueue(2)
        $script:classicMenuAnswers.Enqueue($null)
        Mock Show-SetupClassicPowerPagesSiteTable { $script:classicTableCalls++ }
        Mock Select-FromMenu {
            if ($Title -eq 'Configure classic Power Pages sites') {
                $script:classicMainMenuItems = @($Items)
            }
            $script:classicMenuAnswers.Dequeue()
        }

        $result = Invoke-SetupClassicPowerPagesSiteEditor -RepositoryRoot $root -Site @($site) -HelpDocRelativePath 'docs/x.md' -HelpRef 'main'
        $result.Changed | Should -BeFalse
        @($result.Site).Count | Should -Be 1
        $script:classicMainMenuItems[1] | Should -Match 'Portal'
        $script:classicMainMenuItems[1] | Should -Match 'Folder: pages/portal'
        $script:classicMainMenuItems[1] | Should -Match 'Data model: Standard \(1\)'
        $script:classicTableCalls | Should -Be 0

        Invoke-SetupClassicPowerPagesSiteEditor -RepositoryRoot $root -Site @($site) -HelpDocRelativePath 'docs/x.md' -HelpRef 'main' | Should -BeNullOrEmpty
    }

    It 'ignores key order when deciding whether the sites changed' {
        $root = Join-Path $TestDrive 'repo-order'
        New-Item -ItemType Directory -Path (Join-Path $root 'pages/portal') -Force | Out-Null
        $site = [ordered]@{ websiteId = [guid]::NewGuid().ToString(); path = 'pages/portal'; name = 'Portal'; deploymentProfiles = [ordered]@{ Test = 'x'; Prod = 'y' } }
        Mock Show-SetupClassicPowerPagesSiteTable {}
        Mock Select-FromMenu { 2 }

        (Invoke-SetupClassicPowerPagesSiteEditor -RepositoryRoot $root -Site @($site) -HelpDocRelativePath 'docs/x.md' -HelpRef 'main').Changed | Should -BeFalse
    }
}
