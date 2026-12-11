BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    . (Join-Path $repoRoot 'setup/setup-github.ps1')
    . (Join-Path $repoRoot 'setup/setup-azdo.ps1')

    function Set-VSTeamAccount {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty test stub; it performs no account or service mutation.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($Account, $SecurePersonalAccessToken, [switch]$UseBearerToken, [switch]$Force)
    }

    function Get-VSTeamProject {
        [CmdletBinding()]
        param()
    }

    function Get-VSTeamGitRepository {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Mock command signature; Pester inspects this argument.')]
        [CmdletBinding()]
        param($ProjectName)
    }

    function Invoke-GitHubSetupParameterValidation {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingInvokeExpression', '', Justification = 'The regression test must reproduce an Invoke-Expression caller scope.')]
        [CmdletBinding()]
        param([Parameter(Mandatory)][string]$ScriptText)

        Set-Variable -Name SharedRepository -Value '' -Scope Local
        Invoke-Expression $ScriptText
    }
}

Describe 'Launcher operation result files' {
    It 'writes an atomic JSON result and reads it back' {
        $path = Join-Path $TestDrive '.alm4dataverse/launcher-result.json'
        $payload = New-SetupLauncherOperationResult `
            -Operation ListRepositories `
            -Provider github `
            -SignedIn:$true `
            -Account 'octocat' `
            -Repositories @([ordered]@{ id = 'octocat/app'; name = 'octocat/app' })

        Write-SetupLauncherOperationResult -Path $path -Payload $payload
        Write-SetupLauncherOperationResult -Path $path -Payload $payload

        Test-Path -LiteralPath $path | Should -BeTrue
        $written = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $written.schemaVersion | Should -Be 1
        $written.product | Should -Be 'ALM4Dataverse'
        $written.operation | Should -Be 'ListRepositories'
        $written.provider | Should -Be 'github'
        $written.signedIn | Should -BeTrue
        $written.account | Should -Be 'octocat'
        $written.repositories[0].id | Should -Be 'octocat/app'
        if (-not $IsWindows) {
            $mode = (Get-Item -LiteralPath $path).UnixFileMode
            ($mode -band [System.IO.UnixFileMode]::UserRead) | Should -Not -Be 0
            ($mode -band [System.IO.UnixFileMode]::GroupRead) | Should -Be 0
            ($mode -band [System.IO.UnixFileMode]::OtherRead) | Should -Be 0
        }
    }

    It 'resolves a relative result path against the PowerShell location' {
        $payload = New-SetupLauncherOperationResult -Operation ListRepositories -Provider github
        Push-Location $TestDrive
        try {
            Write-SetupLauncherOperationResult -Path '.alm4dataverse/relative-result.json' -Payload $payload
            Test-Path -LiteralPath (Join-Path $TestDrive '.alm4dataverse/relative-result.json') | Should -BeTrue
        }
        finally {
            Pop-Location
        }
    }
}

Describe 'Launcher prerequisite checks' {
    It 'reports the GitHub prerequisites and whether setup will install a missing tool' {
        $originalTemp = $env:TEMP
        $originalTmp = $env:TMP
        $env:TEMP = $TestDrive
        $env:TMP = $TestDrive
        try {
            Mock Get-Command {
                param($Name)
                if ($Name -eq 'git') {
                    return [pscustomobject]@{ Name = 'git'; Source = 'git.exe' }
                }
            }

            $result = Get-SetupLauncherPrerequisite -Provider github

            $result.operation | Should -Be 'CheckPrerequisites'
            $result.provider | Should -Be 'github'
            $result.prerequisites.Count | Should -Be 2
            $result.prerequisites[0].id | Should -Be 'git'
            $result.prerequisites[0].present | Should -BeTrue
            $result.prerequisites[0].setupWillInstall | Should -BeFalse
            $result.prerequisites[1].id | Should -Be 'gh'
            $result.prerequisites[1].present | Should -BeFalse
            $result.prerequisites[1].setupWillInstall | Should -Be ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
        }
        finally {
            $env:TEMP = $originalTemp
            $env:TMP = $originalTmp
        }
    }

    It 'reports a GitHub CLI on PATH without claiming setup will install it' {
        $originalTemp = $env:TEMP
        $originalTmp = $env:TMP
        $env:TEMP = $TestDrive
        $env:TMP = $TestDrive
        try {
            Mock Get-Command {
                param($Name)
                if ($Name -eq 'gh') {
                    return [pscustomobject]@{ Name = 'gh'; Source = 'gh.exe' }
                }
            }

            $result = Get-SetupLauncherPrerequisite -Provider github

            $result.prerequisites[1].present | Should -BeTrue
            $result.prerequisites[1].setupWillInstall | Should -BeFalse
        }
        finally {
            $env:TEMP = $originalTemp
            $env:TMP = $originalTmp
        }
    }

    It 'reports a cached GitHub CLI without claiming setup will install it' {
        if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
            Set-ItResult -Skipped -Because 'The GitHub CLI cache is used only on Windows.'
            return
        }

        $originalTemp = $env:TEMP
        $originalTmp = $env:TMP
        $env:TEMP = $TestDrive
        $env:TMP = $TestDrive
        try {
            Mock Get-Command { $null }

            $cachedGh = Join-Path $TestDrive 'ALM4Dataverse\Modules\GitHubCLI\bin\gh.exe'
            New-Item -ItemType Directory -Path (Split-Path -Parent $cachedGh) -Force | Out-Null
            New-Item -ItemType File -Path $cachedGh -Force | Out-Null

            $result = Get-SetupLauncherPrerequisite -Provider github

            $result.prerequisites[1].present | Should -BeTrue
            $result.prerequisites[1].setupWillInstall | Should -BeFalse
        }
        finally {
            $env:TEMP = $originalTemp
            $env:TMP = $originalTmp
        }
    }

    It 'reports only Git for Azure DevOps' {
        $originalTemp = $env:TEMP
        $originalTmp = $env:TMP
        $env:TEMP = $TestDrive
        $env:TMP = $TestDrive
        try {
            Mock Get-Command { $null }

            $result = Get-SetupLauncherPrerequisite -Provider azdo

            $result.provider | Should -Be 'azdo'
            $result.prerequisites.Count | Should -Be 1
            $result.prerequisites[0].id | Should -Be 'git'
            $result.prerequisites[0].present | Should -BeFalse
            $result.prerequisites[0].setupWillInstall | Should -Be ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
        }
        finally {
            $env:TEMP = $originalTemp
            $env:TMP = $originalTmp
        }
    }

    It 'reports Azure portable Git installation from its cache instead of system PATH' {
        if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
            Set-ItResult -Skipped -Because 'Azure DevOps uses portable Git only on Windows.'
            return
        }

        $originalTemp = $env:TEMP
        $originalTmp = $env:TMP
        $env:TEMP = $TestDrive
        $env:TMP = $TestDrive
        try {
            Mock Get-Command {
                [pscustomobject]@{ Name = 'git'; Source = 'git.exe' }
            }

            $missingCache = Get-SetupLauncherPrerequisite -Provider azdo
            $missingCache.prerequisites[0].present | Should -BeTrue
            $missingCache.prerequisites[0].setupWillInstall | Should -BeTrue

            $cachedGit = Join-Path $TestDrive 'ALM4Dataverse\Modules\Git\bin\git.exe'
            New-Item -ItemType Directory -Path (Split-Path -Parent $cachedGit) -Force | Out-Null
            New-Item -ItemType File -Path $cachedGit -Force | Out-Null
            $existingCache = Get-SetupLauncherPrerequisite -Provider azdo
            $existingCache.prerequisites[0].present | Should -BeTrue
            $existingCache.prerequisites[0].setupWillInstall | Should -BeFalse
        }
        finally {
            $env:TEMP = $originalTemp
            $env:TMP = $originalTmp
        }
    }
}

Describe 'GitHub launcher repositories' {
    BeforeEach {
        $script:originalErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Stop'
    }

    AfterEach {
        $ErrorActionPreference = $script:originalErrorActionPreference
    }

    It 'reports signed out without asking for credentials' {
        Mock Invoke-GitHubCliCapture {
            param($Arguments)
            $null = $Arguments
            [pscustomobject]@{ Output = @('not logged in'); ExitCode = 1 }
        }

        $result = Get-GitHubLauncherRepositories

        $result.signedIn | Should -BeFalse
        $result.account | Should -BeNullOrEmpty
        $result.repositories.Count | Should -Be 0
        Should -Invoke Invoke-GitHubCliCapture -Times 1 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'api' -and $Arguments[1] -eq 'user'
        }
    }

    It 'returns signed-in repositories with their default branch' {
        Mock Invoke-GitHubCliCapture {
            param($Arguments)
            if ($Arguments[0] -eq 'auth') {
                return [pscustomobject]@{ Output = @('Logged in'); ExitCode = 0 }
            }
            return [pscustomobject]@{ Output = @('octocat'); ExitCode = 0 }
        }
        Mock Get-GitHubRepoList {
            [pscustomobject]@{
                nameWithOwner    = 'octocat/example'
                name             = 'example'
                defaultBranchRef = [pscustomobject]@{ name = 'main' }
            }
        }

        $result = Get-GitHubLauncherRepositories

        $result.signedIn | Should -BeTrue
        $result.account | Should -Be 'octocat'
        $result.repositories.Count | Should -Be 1
        $result.repositories[0].id | Should -Be 'octocat/example'
        $result.repositories[0].defaultBranch | Should -Be 'main'
    }

    It 'returns no account when the GitHub user cannot be read' {
        Mock Invoke-GitHubCliCapture {
            return [pscustomobject]@{ Output = @('token cannot read user'); ExitCode = 1 }
        }

        Get-GitHubLauncherAccount | Should -BeNullOrEmpty
        Should -Invoke Invoke-GitHubCliCapture -Times 1 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'api' -and $Arguments[1] -eq 'user'
        }
    }

    It 'lists GitHub accounts without requesting token values' {
        Mock Invoke-GitHubCliCapture {
            [pscustomobject]@{ Output = @('octocat', 'hubot', 'mona_contoso', 'invalid-', 'bad--login', '_leading'); ExitCode = 1 }
        }

        @(Get-GitHubLauncherAccountList) | Should -Be @('octocat', 'hubot', 'mona_contoso')
        Should -Invoke Invoke-GitHubCliCapture -Times 1 -Exactly -ParameterFilter {
            $Arguments -contains '--json' -and
            $Arguments -contains 'hosts' -and
            $Arguments -notcontains '--show-token'
        }
    }

    It 'returns an empty GitHub account list when nobody is signed in' {
        Mock Invoke-GitHubCliCapture {
            [pscustomobject]@{
                Output = @('You are not logged into any GitHub hosts. Run gh auth login to authenticate.')
                ExitCode = 1
            }
        }

        @(Get-GitHubLauncherAccountList) | Should -BeNullOrEmpty
    }
}

Describe 'GitHub launcher sign-in' {
    It 'returns the existing account without starting a sign-in' {
        Mock Get-GitHubLauncherAccount { 'octocat' }
        Mock Invoke-GitHubCliAuthenticationCommand { throw 'Unexpected sign-in command.' }

        Connect-GitHubLauncherAccount | Should -Be 'octocat'
        Should -Invoke Invoke-GitHubCliAuthenticationCommand -Times 0 -Exactly
    }

    It 'starts GitHub CLI sign-in when no account is available' {
        $script:accountCalls = 0
        Mock Get-GitHubLauncherAccount {
            $script:accountCalls++
            if ($script:accountCalls -eq 1) { return '' }
            return 'octocat'
        }
        Mock Invoke-GitHubCliAuthenticationCommand { 0 }

        Connect-GitHubLauncherAccount | Should -Be 'octocat'
        Should -Invoke Invoke-GitHubCliAuthenticationCommand -Times 1 -Exactly
    }

    It 'fails when GitHub CLI sign-in fails' {
        Mock Get-GitHubLauncherAccount { '' }
        Mock Invoke-GitHubCliAuthenticationCommand { 1 }

        { Connect-GitHubLauncherAccount } | Should -Throw '*GitHub authentication failed*'
    }

    It 'switches to the selected existing GitHub account' {
        $script:accountCalls = 0
        Mock Get-GitHubLauncherAccount {
            $script:accountCalls++
            if ($script:accountCalls -eq 1) { return 'octocat' }
            return 'hubot'
        }
        Mock Get-GitHubLauncherAccountList { @('octocat', 'hubot') }
        Mock Select-FromMenu { 1 }
        Mock Invoke-GitHubCliCapture { [pscustomobject]@{ Output = @(); ExitCode = 0 } }

        Connect-GitHubLauncherAccount -SwitchAccount | Should -Be 'hubot'
        Should -Invoke Invoke-GitHubCliCapture -Times 1 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'auth' -and
            $Arguments[1] -eq 'switch' -and
            $Arguments -contains 'hubot'
        }
    }

    It 'offers cached-account switching even when the current GitHub login is invalid' {
        $script:githubAccountCalls = 0
        Mock Get-GitHubLauncherAccountList { @('octocat', 'hubot') }
        Mock Get-GitHubLauncherAccount {
            $script:githubAccountCalls++
            if ($script:githubAccountCalls -eq 1) { return '' }
            return 'hubot'
        }
        Mock Select-FromMenu { 1 }
        Mock Invoke-GitHubCliCapture { [pscustomobject]@{ Output = @(); ExitCode = 0 } }

        Connect-GitHubLauncherAccount -SwitchAccount | Should -Be 'hubot'
        Should -Invoke Select-FromMenu -Times 1 -Exactly
        Should -Invoke Invoke-GitHubCliCapture -Times 1 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'auth' -and
            $Arguments[1] -eq 'switch' -and
            $Arguments -contains 'hubot'
        }
    }

    It 'starts sign-in when account switching has no cached accounts' {
        Mock Get-GitHubLauncherAccountList { @() }
        Mock Get-GitHubLauncherAccount { 'octocat' }
        Mock Select-FromMenu { throw 'Unexpected account menu.' }
        Mock Invoke-GitHubCliAuthenticationCommand { 0 }

        Connect-GitHubLauncherAccount -SwitchAccount | Should -Be 'octocat'
        Should -Invoke Invoke-GitHubCliAuthenticationCommand -Times 1 -Exactly
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }
}

Describe 'Azure DevOps launcher repositories' {
    It 'returns the cached Azure DevOps token when one is available' {
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = 'example-token' } }

        (Get-AzDoLauncherAuthentication -TenantId 'example.com').AccessToken | Should -Be 'example-token'
        Should -Invoke Get-AuthToken -Times 1 -Exactly -ParameterFilter {
            $ResourceUrl -eq '499b84ac-1321-427f-aa17-267ca6975798' -and
            $TenantId -eq 'example.com' -and
            $SilentOnly
        }
    }

    It 'uses the selected cached Azure account for repository authentication' {
        Mock Get-AuthToken {
            if ($ListAccountsOnly) {
                return @('first@example.com', 'selected@example.com')
            }
            return [pscustomobject]@{
                AccessToken = 'example-token'
                Account     = [pscustomobject]@{ Username = $PreferredUsername }
            }
        }

        $result = Get-AzDoLauncherAuthentication -TenantId 'example.com' -PreferredUsername 'selected@example.com'

        $result.Account.Username | Should -Be 'selected@example.com'
        Should -Invoke Get-AuthToken -Times 2 -Exactly -ParameterFilter {
            $ListAccountsOnly -or
            ($PreferredUsername -eq 'selected@example.com' -and $SilentOnly)
        }
    }

    It 'reuses the selected Azure account without showing the account chooser' {
        Mock Write-Section {}
        Mock Write-Host {}
        Mock Get-AuthToken {
            if ($ListAccountsOnly) {
                return @('first@example.com', 'selected@example.com')
            }
            return [pscustomobject]@{
                AccessToken = 'example-token'
                Account     = [pscustomobject]@{ Username = $PreferredUsername }
                TenantId    = 'example.com'
            }
        }
        Mock Invoke-WithErrorHandling { & $ScriptBlock }
        Mock Select-FromMenu { throw 'The account chooser should not be shown.' }

        $result = Initialize-AzDoAuthentication -TenantId 'example.com' -PreferredUsername 'selected@example.com'

        $result.AuthResult.Account.Username | Should -Be 'selected@example.com'
        Should -Invoke Select-FromMenu -Times 0 -Exactly
        Should -Invoke Get-AuthToken -Times 2 -Exactly -ParameterFilter {
            $ListAccountsOnly -or
            ($PreferredUsername -eq 'selected@example.com' -and -not $ListAccountsOnly)
        }
    }

    It 'reports signed out when no silent token can be acquired' {
        Mock Get-AzDoLauncherAuthentication { $null }

        $result = Get-AzDoLauncherRepositories

        $result.signedIn | Should -BeFalse
        $result.repositories.Count | Should -Be 0
    }

    It 'returns organizations, projects and repositories from a cached sign-in' {
        Mock Get-AzDoLauncherAuthentication {
            [pscustomobject]@{
                AccessToken = 'example-token'
                Account     = [pscustomobject]@{ Username = 'rob@example.com' }
            }
        }
        Mock Get-AzDoOrganizationList {
            [pscustomobject]@{
                Orgs = @(
                    [pscustomobject]@{ accountName = 'contoso'; accountUri = 'https://dev.azure.com/contoso' }
                )
            }
        }
        Mock Set-VSTeamAccount {}
        Mock Get-VSTeamProject {
            [pscustomobject]@{ Name = 'Platform' }
        }
        Mock Get-VSTeamGitRepository {
            [pscustomobject]@{
                Name          = 'App'
                defaultBranch = 'refs/heads/main'
                webUrl        = 'https://dev.azure.com/contoso/Platform/_git/App'
            }
        }

        $result = Get-AzDoLauncherRepositories

        $result.signedIn | Should -BeTrue
        $result.account | Should -Be 'rob@example.com'
        $result.repositories.Count | Should -Be 1
        $result.repositories[0].id | Should -Be 'contoso/Platform/App'
        $result.repositories[0].organization | Should -Be 'contoso'
        $result.repositories[0].project | Should -Be 'Platform'
        $result.repositories[0].defaultBranch | Should -Be 'refs/heads/main'
        Should -Invoke Set-VSTeamAccount -Times 1 -Exactly -ParameterFilter {
            $Account -eq 'contoso' -and $UseBearerToken -and $Force
        }
    }

    It 'reports a failed organization without discarding other results' {
        Mock Get-AzDoLauncherAuthentication {
            [pscustomobject]@{
                AccessToken = 'example-token'
                Account     = [pscustomobject]@{ Username = 'rob@example.com' }
            }
        }
        Mock Get-AzDoOrganizationList {
            [pscustomobject]@{
                Orgs = @(
                    [pscustomobject]@{ accountName = 'broken'; accountUri = 'https://dev.azure.com/broken' }
                    [pscustomobject]@{ accountName = 'working'; accountUri = 'https://dev.azure.com/working' }
                )
            }
        }
        Mock Set-VSTeamAccount {
            if ($Account -eq 'broken') { throw 'Access denied.' }
        }
        Mock Get-VSTeamProject {
            [pscustomobject]@{ Name = 'Platform' }
        }
        Mock Get-VSTeamGitRepository {
            [pscustomobject]@{ Name = 'App'; defaultBranch = 'main' }
        }

        $result = Get-AzDoLauncherRepositories

        $result.repositories.Count | Should -Be 1
        $result.error | Should -Match 'broken: Access denied'
    }

    It 'returns the Azure DevOps account from sign-in' {
        Mock Initialize-AzDoAuthentication {
            [pscustomobject]@{ AuthResult = [pscustomobject]@{ Account = [pscustomobject]@{ Username = 'rob@example.com' } } }
        }

        Connect-AzDoLauncherAccount -TenantId 'example.com' | Should -Be 'rob@example.com'
    }
}

Describe 'Azure DevOps launcher shared refs' {
    It 'returns stable branches and tags and marks prerelease tags' {
        Mock Get-AzDoLauncherAuthentication {
            [pscustomobject]@{
                AccessToken = 'example-token'
                Account     = [pscustomobject]@{ Username = 'rob@example.com' }
            }
        }
        Mock Set-VSTeamAccount {}
        Mock Get-VSTeamGitRepository {
            [pscustomobject]@{ Id = 'shared-id'; Name = 'ALM4Dataverse' }
        }
        Mock Invoke-WebRequest {
            [pscustomobject]@{
                Content = ConvertTo-Json -Compress -InputObject @{
                    value = @(
                        [pscustomobject]@{ name = 'refs/heads/stable' }
                        [pscustomobject]@{ name = 'refs/heads/v1.3.0-beta.1' }
                        [pscustomobject]@{ name = 'refs/tags/v1.2.0' }
                        [pscustomobject]@{ name = 'refs/tags/v1.3.0-beta.1' }
                        [pscustomobject]@{ name = 'refs/pull/42/merge' }
                    )
                }
                Headers = @{}
            }
        }

        $result = Get-AzDoLauncherRepositoryRefs `
            -PreferredUsername 'selected@example.com' `
            -OrganizationName 'contoso' `
            -ProjectName 'Platform' `
            -SharedRepository 'ALM4Dataverse'

        $result.operation | Should -Be 'ListSharedRefs'
        $result.signedIn | Should -BeTrue
        $result.refs.Count | Should -Be 4
        $result.refs[0].tag | Should -Be 'refs/heads/stable'
        $result.refs[0].kind | Should -Be 'branch'
        $result.refs[1].tag | Should -Be 'refs/heads/v1.3.0-beta.1'
        $result.refs[1].isPrerelease | Should -BeFalse
        $result.refs[2].tag | Should -Be 'refs/tags/v1.2.0'
        $result.refs[2].version | Should -Be '1.2.0'
        $result.refs[2].isPrerelease | Should -BeFalse
        $result.refs[3].isPrerelease | Should -BeTrue
        Should -Invoke Get-AzDoLauncherAuthentication -Times 1 -Exactly -ParameterFilter {
            $PreferredUsername -eq 'selected@example.com'
        }
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Get' -and
            $Uri -eq 'https://dev.azure.com/contoso/Platform/_apis/git/repositories/shared-id/refs?$top=1000&api-version=7.1' -and
            $Headers.Authorization -eq 'Bearer example-token'
        }
    }

    It 'follows Azure DevOps ref continuation tokens' {
        Mock Get-AzDoLauncherAuthentication {
            [pscustomobject]@{
                AccessToken = 'example-token'
                Account     = [pscustomobject]@{ Username = 'rob@example.com' }
            }
        }
        Mock Set-VSTeamAccount {}
        Mock Get-VSTeamGitRepository {
            [pscustomobject]@{ Id = 'shared-id'; Name = 'ALM4Dataverse' }
        }
        Mock Invoke-WebRequest {
            if ($Uri -like '*continuationToken=*') {
                [pscustomobject]@{
                    Content = '{"value":[{"name":"refs/tags/v1.2.0"}]}'
                    Headers = @{}
                }
            }
            else {
                [pscustomobject]@{
                    Content = '{"value":[{"name":"refs/heads/stable"}]}'
                    Headers = @{ 'x-ms-continuationtoken' = 'next/page+1' }
                }
            }
        }

        $result = Get-AzDoLauncherRepositoryRefs `
            -OrganizationName 'contoso' `
            -ProjectName 'Platform' `
            -SharedRepository 'ALM4Dataverse'

        $result.refs.Count | Should -Be 2
        $result.refs[0].tag | Should -Be 'refs/heads/stable'
        $result.refs[1].tag | Should -Be 'refs/tags/v1.2.0'
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Uri -like '*&continuationToken=next%2Fpage%2B1'
        }
        Should -Invoke Invoke-WebRequest -Times 2 -Exactly
    }

    It 'does not query Azure DevOps when no cached sign-in is available' {
        Mock Get-AzDoLauncherAuthentication { $null }
        Mock Invoke-WebRequest { throw 'Should not query Azure DevOps.' }

        $result = Get-AzDoLauncherRepositoryRefs `
            -OrganizationName 'contoso' `
            -ProjectName 'Platform' `
            -SharedRepository 'ALM4Dataverse'

        $result.signedIn | Should -BeFalse
        $result.refs.Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'reports an authentication failure as signed out' {
        Mock Get-AzDoLauncherAuthentication { throw 'Authentication cache is unavailable.' }

        $result = Get-AzDoLauncherRepositoryRefs `
            -OrganizationName 'contoso' `
            -ProjectName 'Platform' `
            -SharedRepository 'ALM4Dataverse'

        $result.signedIn | Should -BeFalse
        $result.error | Should -Be 'Authentication cache is unavailable.'
        $result.refs | Should -BeNullOrEmpty
    }
}

Describe 'Remote repository setup parameters' {
    It 'exposes launcher modes and target parameters on both entrypoints' {
        foreach ($name in 'setup-github.ps1', 'setup-azdo.ps1') {
            $parameters = (Get-Command (Join-Path $repoRoot $name)).Parameters.Keys
            $parameters | Should -Contain 'LauncherMode'
            $parameters | Should -Contain 'LauncherResultPath'
            $parameters | Should -Contain 'SharedRepository'
            $parameters | Should -Contain 'SharedRepositoryRef'
            (Get-Command (Join-Path $repoRoot $name)).Parameters['LauncherMode'].Attributes |
                Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } |
                ForEach-Object ValidValues | Should -Contain 'CheckPrerequisites'
            if ($name -eq 'setup-github.ps1') {
                $parameters | Should -Contain 'RepositoryFullName'
            }
            else {
                $parameters | Should -Contain 'OrganizationName'
                $parameters | Should -Contain 'ProjectName'
                $parameters | Should -Contain 'RepositoryName'
                (Get-Command (Join-Path $repoRoot $name)).Parameters['LauncherMode'].Attributes |
                    Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } |
                    ForEach-Object ValidValues | Should -Contain 'ListSharedRefs'
            }
        }
    }

    It 'runs GitHub setup through Invoke-Expression when the caller has an empty SharedRepository variable' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'setup-github.ps1') -Raw
        $validationEnd = $scriptText.IndexOf('$resolveDevRefAfterGitIsAvailable = $false')
        $validationEnd | Should -BeGreaterThan 0
        $scriptText = $scriptText.Substring(0, $validationEnd)

        { Invoke-GitHubSetupParameterValidation -ScriptText $scriptText } | Should -Not -Throw
    }

    It 'rejects a malformed preferred GitHub shared repository' {
        {
            & (Join-Path $repoRoot 'setup-github.ps1') -SharedRepository 'not/a/repository/name'
        } | Should -Throw '*SharedRepository must be a GitHub owner/repository name*'
    }

    It 'rejects an explicitly empty preferred GitHub shared repository' {
        {
            & (Join-Path $repoRoot 'setup-github.ps1') -SharedRepository ''
        } | Should -Throw '*SharedRepository must be a GitHub owner/repository name*'
    }
}
