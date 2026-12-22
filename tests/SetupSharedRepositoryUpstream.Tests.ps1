param()

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'setup/setup-common.ps1')
    . (Join-Path $script:repoRoot 'tests/helpers/SetupTestHelpers.ps1')
}

Describe 'Shared repository upstream repository names' {
    It 'normalizes owner/repository names and GitHub URLs' {
        ConvertTo-SharedRepositoryUpstreamRepositoryName -Value 'contoso/upstream' | Should -Be 'contoso/upstream'
        ConvertTo-SharedRepositoryUpstreamRepositoryName -Value 'https://github.com/contoso/upstream.git' | Should -Be 'contoso/upstream'
        ConvertTo-SharedRepositoryUpstreamRepositoryName -Value 'git@github.com:contoso/upstream.git' | Should -Be 'contoso/upstream'
        ConvertTo-SharedRepositoryUpstreamRepositoryName -Value '' -Default 'contoso/default' | Should -Be 'contoso/default'
        ConvertTo-SharedRepositoryUpstreamGitSource -RepositoryFullName 'contoso/upstream' | Should -Be 'https://github.com/contoso/upstream.git'
    }

    It 'strips a .git suffix from the owner/repository shorthand' {
        ConvertTo-SharedRepositoryUpstreamRepositoryName -Value 'contoso/upstream.git' | Should -Be 'contoso/upstream'
        ConvertTo-SharedRepositoryUpstreamGitSource -RepositoryFullName 'contoso/upstream.git' | Should -Be 'https://github.com/contoso/upstream.git'
    }

    It 'rejects values that are not GitHub repository names or URLs' {
        { ConvertTo-SharedRepositoryUpstreamRepositoryName -Value 'not a repository' } | Should -Throw '*owner/repository*'
        { ConvertTo-SharedRepositoryUpstreamRepositoryName -Value 'contoso/.git' } | Should -Throw '*owner/repository*'
    }

    It 'ignores an invalid detected upstream and falls back to the prompt default' {
        $script:promptDefault = ''
        Mock Read-TextWithDefault {
            param($Prompt, $DefaultValue)
            $null = $Prompt
            $script:promptDefault = $DefaultValue
            $DefaultValue
        }
        $script:invalidDetectedWarning = $null
        Mock Write-Warning { param($Message) $script:invalidDetectedWarning = $Message }
        Read-SharedRepositoryUpstreamRepositoryName -DetectedRepository 'not-a-repository' -FallbackRepository 'contoso/fallback' | Should -Be 'contoso/fallback'
        $script:promptDefault | Should -Be 'contoso/fallback'
        $script:invalidDetectedWarning | Should -Match 'Ignoring invalid detected upstream'
        { Read-SharedRepositoryUpstreamRepositoryName -DetectedRepository 'contoso/valid' -PreferredRepository 'not-a-repository' } | Should -Throw '*owner/repository*'
    }
}

Describe 'Shared repository upstream releases' {
    It 'parses and orders stable and prerelease version tags like upstream tracking' {
        $stable = New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.20.0'
        $beta2 = New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.21.0-beta.2'
        $beta10 = New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.21.0-beta.10'
        $stable.IsPrerelease | Should -BeFalse
        $beta2.IsPrerelease | Should -BeTrue
        (Compare-SharedRepositoryRelease -Left $beta10 -Right $beta2) | Should -BeGreaterThan 0
        (Compare-SharedRepositoryRelease -Left $stable -Right $beta2) | Should -BeLessThan 0
        New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'not-a-version' | Should -BeNullOrEmpty
    }

    It 'rejects version tags with numeric parts too large for a .NET version' {
        ConvertTo-SharedRepositoryReleaseVersion -Tag 'v99999999999.1.1' | Should -BeNullOrEmpty
        New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v99999999999.1.1' | Should -BeNullOrEmpty
        (ConvertTo-SharedRepositoryReleaseVersion -Tag 'v2147483647.1.1').Version | Should -Be ([version]::new(2147483647, 1, 1, 0))
    }

    It 'lists releases after the current release with the latest stable first and prereleases included' {
        $releases = @(
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.4.0-beta.2'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.2.1-beta.1'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.3.0'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.2.0'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.1.0'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.2.5'
        )
        $selected = @(Get-SharedRepositorySelectableRelease -Releases $releases -CurrentTag 'v1.2.0')
        $selected[0].Tag | Should -Be 'v1.3.0'
        $selected.Tag | Should -Contain 'v1.4.0-beta.2'
        $selected.Tag | Should -Contain 'v1.2.1-beta.1'
        $selected.Tag | Should -Contain 'v1.2.5'
        $selected.Tag | Should -Not -Contain 'v1.2.0'

        $all = @(Get-SharedRepositorySelectableRelease -Releases $releases -IncludeAll)
        $all[0].Tag | Should -Be 'v1.3.0'
        $all.Count | Should -Be 6
    }

    It 'treats a single selectable release as the chosen tag without a menu' {
        $release = New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.5.0'
        Select-SharedRepositoryUpstreamRelease -Releases @($release) -Title 'Select release' | Should -Be 'v1.5.0'
    }

    It 'shows selectable releases in a version table and returns the selected tag' {
        $releases = @(
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.5.0'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.6.0-beta.1'
        )
        $script:capturedMenu = $null
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections)
            $script:capturedMenu = @{ Title = $Title; Items = @($Items); Sections = @($MenuSections) }
            1
        }
        Select-SharedRepositoryUpstreamRelease -Releases $releases -Title 'Select the upstream release' | Should -Be 'v1.6.0-beta.1'
        $script:capturedMenu.Sections[0].Columns | Should -Be @('Version', 'Type')
        $script:capturedMenu.Sections[0].Rows.Count | Should -Be 2
        $script:capturedMenu.Sections[0].Rows[0].Cells[0] | Should -Be 'v1.5.0'
        $script:capturedMenu.Sections[0].Rows[0].Cells[1] | Should -Be 'Stable'
        $script:capturedMenu.Sections[0].Rows[1].Cells[1] | Should -Be 'Prerelease'
    }
}

Describe 'Shared repository tracking metadata and current release' {
    It 'formats the current release source for user-facing prompts and tables' {
        Get-SharedRepositoryCurrentReleaseSourceText -Source 'StateFile' | Should -Be 'the .github/upstream-release.json tracking metadata'
        Get-SharedRepositoryCurrentReleaseSourceText -Source 'History' | Should -Match 'history'
        Get-SharedRepositoryCurrentReleaseSourceText -Source 'RunningSetup' | Should -Be 'the running setup version'
        Get-SharedRepositoryCurrentReleaseSourceText -Source 'Other' | Should -Be 'the shared copy metadata'
    }

    It 'parses committed tracking metadata and ignores incomplete content' {
        $metadata = ConvertFrom-SharedRepositoryTrackingMetadataJson -JsonContent '{"upstreamRepository":"contoso/upstream","tag":"v1.4.0","commit":"abc"}'
        $metadata.UpstreamRepository | Should -Be 'contoso/upstream'
        $metadata.Tag | Should -Be 'v1.4.0'
        ConvertFrom-SharedRepositoryTrackingMetadataJson -JsonContent 'not-json' | Should -BeNullOrEmpty
        ConvertFrom-SharedRepositoryTrackingMetadataJson -JsonContent '{"other":true}' | Should -BeNullOrEmpty
    }

    It 'reads tracking metadata from a local checkout when present' {
        $root = Join-Path $TestDrive 'local-metadata'
        $null = New-Item -ItemType Directory -Path (Join-Path $root '.github') -Force
        Set-Content -LiteralPath (Join-Path $root '.github/upstream-release.json') -Value '{"upstreamRepository":"contoso/upstream","tag":"v1.4.0"}'
        $metadata = Read-SharedRepositoryTrackingMetadataFile -RepositoryRoot $root
        $metadata.UpstreamRepository | Should -Be 'contoso/upstream'
        $metadata.Tag | Should -Be 'v1.4.0'
        Read-SharedRepositoryTrackingMetadataFile -RepositoryRoot (Join-Path $TestDrive 'missing') | Should -BeNullOrEmpty
    }

    It 'prefers matching state file metadata, then history, then the running setup tag' {
        $releases = @(
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.2.0'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.3.0'
        )
        $stateResult = Get-SharedRepositoryCurrentUpstreamRelease -Releases $releases -UpstreamRepository 'contoso/upstream' -StateFileUpstreamRepository 'contoso/upstream' -StateFileTag 'v1.2.0' -FallbackTag 'v1.3.0'
        $stateResult.Tag | Should -Be 'v1.2.0'
        $stateResult.Source | Should -Be 'StateFile'

        $historyResult = Get-SharedRepositoryCurrentUpstreamRelease -Releases $releases -UpstreamRepository 'contoso/upstream' -StateFileUpstreamRepository 'other/upstream' -StateFileTag 'v1.1.0' -FallbackTag 'v1.2.0' -FindHistoryTag { param($releaseList, $token, $repo) $null = @($releaseList, $token, $repo); 'v1.3.0' }
        $historyResult.Tag | Should -Be 'v1.3.0'
        $historyResult.Source | Should -Be 'History'

        $fallbackResult = Get-SharedRepositoryCurrentUpstreamRelease -Releases $releases -UpstreamRepository 'contoso/upstream' -FallbackTag 'v1.2.0'
        $fallbackResult.Tag | Should -Be 'v1.2.0'
        $fallbackResult.Source | Should -Be 'RunningSetup'
        $noneResult = Get-SharedRepositoryCurrentUpstreamRelease -Releases $releases -UpstreamRepository 'contoso/upstream' -FallbackTag 'main'
        $noneResult.Tag | Should -Be ''
        $noneResult.Source | Should -Be 'None'
    }

    It 'finds the newest upstream tag present in a local repository history' {
        $root = Join-Path $TestDrive 'history-repo'
        $null = New-Item -ItemType Directory -Path $root -Force
        & git -C $root init --quiet --initial-branch=main | Out-Null
        & git -C $root config user.name 'Fixture'
        & git -C $root config user.email 'fixture@example.invalid'
        Set-Content -LiteralPath (Join-Path $root 'file.txt') -Value 'one'
        & git -C $root add file.txt | Out-Null
        & git -C $root commit --quiet -m 'one' | Out-Null
        $first = (& git -C $root rev-parse HEAD).Trim()
        Set-Content -LiteralPath (Join-Path $root 'file.txt') -Value 'two'
        & git -C $root add file.txt | Out-Null
        & git -C $root commit --quiet -m 'two' | Out-Null
        $second = (& git -C $root rev-parse HEAD).Trim()
        & git -C $root update-ref 'refs/setup-upstream-tags/v1.2.0' $first | Out-Null
        & git -C $root update-ref 'refs/setup-upstream-tags/v1.3.0' $second | Out-Null
        & git -C $root update-ref 'refs/setup-upstream-tags/v1.4.0' $second | Out-Null
        $releases = @(
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.2.0'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.3.0'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.4.0'
        )
        Find-SharedRepositoryUpstreamHistoryTag -RepositoryPath $root -Releases $releases | Should -Be 'v1.4.0'
    }
}

Describe 'Shared repository upstream authentication and prompting' {
    BeforeAll {
        $script:ghCapturedArguments = @()
        $script:ghOutputLines = @()
        $script:ghExitCode = 0
        function script:gh {
            $script:ghCapturedArguments = @($args)
            foreach ($line in @($script:ghOutputLines)) {
                Microsoft.PowerShell.Utility\Write-Output ([string]$line)
            }
            $global:LASTEXITCODE = [int]$script:ghExitCode
        }
    }
    AfterAll {
        Remove-Item Function:\script:gh -ErrorAction SilentlyContinue
    }

    It 'builds GitHub-only authentication arguments and omits them for local or blank sources' {
        $argsWithToken = @(Get-SharedRepositoryUpstreamGitAuthArguments -UpstreamGitSource 'https://github.com/contoso/upstream.git' -AccessToken 'fixture-token')
        $argsWithToken.Count | Should -Be 2
        $argsWithToken[0] | Should -Be '-c'
        $encoded = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('x-access-token:fixture-token'))
        $argsWithToken[1] | Should -Match ([regex]::Escape("AUTHORIZATION: basic $encoded"))
        @(Get-SharedRepositoryUpstreamGitAuthArguments -UpstreamGitSource 'https://github.com/contoso/upstream.git' -AccessToken '').Count | Should -Be 0
        @(Get-SharedRepositoryUpstreamGitAuthArguments -UpstreamGitSource 'C:\local\upstream' -AccessToken 'fixture-token').Count | Should -Be 0
    }

    It 'lists releases anonymously and returns no token when public access succeeds' {
        Mock Get-SharedRepositoryUpstreamRelease { @(New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.2.0') }
        $result = Resolve-SharedRepositoryUpstreamRelease -UpstreamRepository 'contoso/upstream'
        $result.Releases.Count | Should -Be 1
        $result.Token | Should -Be ''
        Should -Invoke Get-SharedRepositoryUpstreamRelease -Times 1 -Exactly -ParameterFilter { -not $Token }
    }

    It 'reuses a stored GitHub login that can read the private upstream' {
        $script:releaseAttempts = 0
        Mock Get-SharedRepositoryUpstreamRelease {
            param($UpstreamRepository, $Token)
            $script:releaseAttempts++
            if (-not $Token) { throw 'HTTP 404 Not Found' }
            @(New-SharedRepositoryReleaseRecord -UpstreamRepository $UpstreamRepository -Tag 'v1.3.0')
        }
        Mock Get-SharedRepositoryUpstreamReadToken { '' }
        Mock Get-SharedRepositoryUpstreamGitHubAccountList { @('alice', 'bob') }
        Mock Select-FromMenu { 1 }
        Mock Get-SharedRepositoryUpstreamGitHubTokenForAccount {
            param($Account)
            "$Account-token"
        }
        $originalToken = $env:UPSTREAM_READ_TOKEN
        try {
            $env:UPSTREAM_READ_TOKEN = ''
            $result = Resolve-SharedRepositoryUpstreamRelease -UpstreamRepository 'contoso/private-upstream'
            $result.Token | Should -Be 'bob-token'
            $result.Account | Should -Be 'bob'
            $result.PromptedToken | Should -BeTrue
            $result.Releases[0].Tag | Should -Be 'v1.3.0'
            $script:releaseAttempts | Should -Be 2
            Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
                $Title -eq "GitHub authentication for upstream repository 'contoso/private-upstream'" -and
                $Items -contains 'Use existing GitHub login: alice' -and
                $Items -contains 'Use existing GitHub login: bob' -and
                $Items -contains 'Sign in with a different GitHub account' -and
                ($PromptGuidanceLines -join ' ') -match 'rest of setup is not changed'
            }
        }
        finally {
            $env:UPSTREAM_READ_TOKEN = $originalToken
        }
    }

    It 'signs in with a different GitHub account for upstream access only' {
        Mock Get-SharedRepositoryUpstreamRelease {
            param($UpstreamRepository, $Token)
            if (-not $Token) { throw 'HTTP 404 Not Found' }
            @(New-SharedRepositoryReleaseRecord -UpstreamRepository $UpstreamRepository -Tag 'v1.4.0')
        }
        Mock Get-SharedRepositoryUpstreamReadToken { '' }
        Mock Get-SharedRepositoryUpstreamGitHubAccountList { @('alice') }
        Mock Select-FromMenu { 1 }
        Mock Invoke-SharedRepositoryUpstreamGitHubBrowserSignIn {
            [pscustomobject]@{ Account = 'carol'; Token = 'carol-token' }
        }
        $originalToken = $env:UPSTREAM_READ_TOKEN
        try {
            $env:UPSTREAM_READ_TOKEN = ''
            $result = Resolve-SharedRepositoryUpstreamRelease -UpstreamRepository 'contoso/private-upstream'
            $result.Token | Should -Be 'carol-token'
            $result.Account | Should -Be 'carol'
            $result.PromptedToken | Should -BeTrue
            $result.Releases[0].Tag | Should -Be 'v1.4.0'
            Should -Invoke Invoke-SharedRepositoryUpstreamGitHubBrowserSignIn -Times 1 -Exactly
        }
        finally {
            $env:UPSTREAM_READ_TOKEN = $originalToken
        }
    }

    It 'signs in with a different GitHub account in an isolated configuration directory' {
        $script:loginEnvironment = $null
        $script:loginArguments = $null
        Mock Invoke-SharedRepositoryUpstreamGitHubLoginProcess {
            param($Arguments, $EnvironmentOverrides, $Status)
            $script:loginArguments = @($Arguments)
            $script:loginEnvironment = $EnvironmentOverrides
            $null = $Status
            0
        }
        Mock Invoke-SharedRepositoryGitHubCliCapture {
            param($Arguments, $EnvironmentOverrides)
            $null = $EnvironmentOverrides
            if ($Arguments -contains 'user') {
                return [pscustomobject]@{ Output = @('alice'); ExitCode = 0 }
            }
            return [pscustomobject]@{ Output = @('isolated-token'); ExitCode = 0 }
        }
        $signedIn = Invoke-SharedRepositoryUpstreamGitHubBrowserSignIn
        $signedIn.Account | Should -Be 'alice'
        $signedIn.Token | Should -Be 'isolated-token'
        $script:loginArguments | Should -Contain '--insecure-storage'
        $script:loginArguments | Should -Contain '--web'
        $script:loginArguments | Should -Contain '--hostname'
        $script:loginEnvironment['GH_CONFIG_DIR'] | Should -Match 'ALM4Dataverse-UpstreamGitHub-'
        $script:loginEnvironment['GH_TOKEN'] | Should -BeNullOrEmpty
        $script:loginEnvironment['GITHUB_TOKEN'] | Should -BeNullOrEmpty
        Test-Path -LiteralPath $script:loginEnvironment['GH_CONFIG_DIR'] | Should -BeFalse
    }

    It 'resolves upstream repository, latest stable release and private token through the target helper' {
        Mock Read-SharedRepositoryUpstreamRepositoryName { 'contoso/upstream' }
        Mock Resolve-SharedRepositoryUpstreamRelease {
            [pscustomobject]@{
                Releases = @(
                    (New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.2.0'),
                    (New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.3.0'),
                    (New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/upstream' -Tag 'v1.4.0-beta.1')
                )
                Token = 'fixture-token'
                PromptedToken = $false
            }
        }
        Mock Select-SharedRepositoryUpstreamRelease {
            param($Releases, $Title)
            $null = $Title
            $Releases[0].Tag
        }
        $result = Resolve-SharedRepositoryUpstreamTarget -DetectedRepository 'contoso/upstream' -PreferredRepository 'contoso/upstream' -FallbackCurrentTag 'v1.1.0' -SelectionTitle 'Choose release'
        $result.UpstreamRepository | Should -Be 'contoso/upstream'
        $result.TargetReference | Should -Be 'v1.3.0'
        $result.UpstreamAccessToken | Should -Be 'fixture-token'
        $result.AvailableReleases.Tag | Should -Contain 'v1.4.0-beta.1'
    }

    It 'captures GitHub CLI output and restores temporary environment overrides' {
        $script:ghCapturedArguments = @()
        $script:ghOutputLines = @('fixture-output')
        $script:ghExitCode = 0
        $originalValue = $env:ALM4D_SHARED_UPSTREAM_TEST
        try {
            $env:ALM4D_SHARED_UPSTREAM_TEST = 'before'
            $result = Invoke-SharedRepositoryGitHubCliCapture `
                -Arguments @('auth', 'status') `
                -EnvironmentOverrides @{ ALM4D_SHARED_UPSTREAM_TEST = 'during'; ALM4D_SHARED_UPSTREAM_REMOVED = $null }
            $result.ExitCode | Should -Be 0
            ($result.Output -join ' ') | Should -Be 'fixture-output'
            $script:ghCapturedArguments | Should -Be @('auth', 'status')
            $env:ALM4D_SHARED_UPSTREAM_TEST | Should -Be 'before'
            $env:ALM4D_SHARED_UPSTREAM_REMOVED | Should -BeNullOrEmpty
        }
        finally {
            $env:ALM4D_SHARED_UPSTREAM_TEST = $originalValue
        }
    }

    It 'lists stored GitHub accounts and returns a per-account token without switching accounts' {
        Mock Invoke-SharedRepositoryGitHubCliCapture {
            param($Arguments, $EnvironmentOverrides)
            $null = $EnvironmentOverrides
            if ($Arguments -contains 'status') {
                return [pscustomobject]@{ Output = @('alice', 'not a login', 'alice', 'bob'); ExitCode = 0 }
            }
            if ($Arguments -contains 'token') {
                return [pscustomobject]@{ Output = @('bob-token'); ExitCode = 0 }
            }
            return [pscustomobject]@{ Output = @(); ExitCode = 1 }
        }
        @(Get-SharedRepositoryUpstreamGitHubAccountList) | Should -Be @('alice', 'bob')
        Get-SharedRepositoryUpstreamGitHubTokenForAccount -Account 'bob' | Should -Be 'bob-token'

        Mock Invoke-SharedRepositoryGitHubCliCapture { [pscustomobject]@{ Output = @(); ExitCode = 1 } }
        @(Get-SharedRepositoryUpstreamGitHubAccountList).Count | Should -Be 0
        Get-SharedRepositoryUpstreamGitHubTokenForAccount -Account 'bob' | Should -Be ''
    }

    It 'prompts to sign in directly when no stored GitHub login exists' {
        Mock Get-SharedRepositoryUpstreamGitHubAccountList { [string[]]@() }
        $selection = Read-SharedRepositoryUpstreamGitHubAuthentication -UpstreamRepository 'contoso/private-upstream'
        $selection.Kind | Should -Be 'SignIn'
        $selection.Account | Should -Be ''
    }

    It 'runs the GitHub login command with isolated environment and browser device messages' {
        $script:ghOutputLines = @(
            '! First copy your one-time code: ABCD-1234',
            'Open https://github.com/login/device in your browser.'
        )
        $script:ghExitCode = 0
        $script:deviceMessages = [System.Collections.Generic.List[string]]::new()
        Mock Get-SetupWebHost { [pscustomobject]@{ Title = 'Setup' } }
        Mock Publish-SetupWebBusy { param($Message) $null = $Message }
        Mock Publish-SetupWebDeviceCode { param($Message) $script:deviceMessages.Add([string]$Message) }
        $originalConfig = $env:GH_CONFIG_DIR
        $originalToken = $env:GH_TOKEN
        try {
            $env:GH_TOKEN = 'main-token'
            $exitCode = Invoke-SharedRepositoryUpstreamGitHubLoginProcess `
                -Arguments @('auth', 'login', '--web') `
                -EnvironmentOverrides @{ GH_CONFIG_DIR = 'C:\temp\isolated-gh'; GH_TOKEN = $null } `
                -Status 'Waiting for sign-in...'
            $exitCode | Should -Be 0
            ($script:deviceMessages -join ' ') | Should -Match 'ABCD-1234'
            $env:GH_TOKEN | Should -Be 'main-token'
            $env:GH_CONFIG_DIR | Should -BeNullOrEmpty
        }
        finally {
            $env:GH_CONFIG_DIR = $originalConfig
            $env:GH_TOKEN = $originalToken
        }
    }

    It 'runs the GitHub login command in console mode and reports login failure' {
        $script:ghOutputLines = @('console device code')
        $script:ghExitCode = 0
        Mock Get-SetupWebHost { $null }
        $exitCode = Invoke-SharedRepositoryUpstreamGitHubLoginProcess -Arguments @('auth', 'login') -Status 'Waiting'
        $exitCode | Should -Be 0
        Mock Invoke-SharedRepositoryUpstreamGitHubLoginProcess { 1 }
        { Invoke-SharedRepositoryUpstreamGitHubBrowserSignIn } | Should -Throw '*GitHub authentication failed*'
    }

    It 'requires GitHub CLI for browser sign-in' {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'gh' -and $CommandType -eq 'Application' }
        { Invoke-SharedRepositoryUpstreamGitHubBrowserSignIn } | Should -Throw '*GitHub CLI (gh) is required*'
    }
}
