BeforeAll {
    # setup-gitlab.ps1 runs in strict mode, so these helpers must too.
    Set-StrictMode -Version Latest
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $script:repoRoot 'setup/setup-common.ps1')
    . (Join-Path $script:repoRoot 'setup/setup-gitlab.ps1')
    . (Join-Path $script:repoRoot 'tests/helpers/SetupTestHelpers.ps1')

    function New-GitLabTestConfig {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an isolated temporary configuration directory under Pester TestDrive.')]
        param()
        $path = Join-Path $TestDrive ("gitlab-config-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $path -Force
        $config = @"
@{
    provider = 'GitLab'
    repository = 'acme/shared'
    ref = 'main'
    branches = @{
        main = @{
            developmentEnvironment = 'Dev-main'
            deploymentEnvironments = @('TEST', 'PROD')
        }
    }
    solutions = @()
}
"@
        [System.IO.File]::WriteAllText((Join-Path $path 'alm-config.psd1'), $config)
        return $path
    }
}

Describe 'GitLab setup repository API' {
    BeforeEach {
        $script:savedGitLabToken = $env:GITLAB_TOKEN
        $script:savedGlToken = $env:GL_TOKEN
        $script:savedGitLabPat = $env:GITLAB_PAT
        $script:savedJobToken = $env:CI_JOB_TOKEN
        $script:savedGitLabUrl = $env:ALM_GITLAB_URL
        $script:savedGitLabUrlFallback = $env:GITLAB_URL
        $script:savedCiServerUrl = $env:CI_SERVER_URL
        $env:ALM_GITLAB_URL = $null
        $env:GITLAB_URL = $null
        $env:CI_SERVER_URL = $null
        $env:GITLAB_TOKEN = $null
        $env:GL_TOKEN = $null
        $env:GITLAB_PAT = $null
        $env:CI_JOB_TOKEN = $null
    }
    AfterEach {
        $env:GITLAB_TOKEN = $script:savedGitLabToken
        $env:GL_TOKEN = $script:savedGlToken
        $env:GITLAB_PAT = $script:savedGitLabPat
        $env:CI_JOB_TOKEN = $script:savedJobToken
        $env:ALM_GITLAB_URL = $script:savedGitLabUrl
        $env:GITLAB_URL = $script:savedGitLabUrlFallback
        $env:CI_SERVER_URL = $script:savedCiServerUrl
    }

    It 'reads GitLab base URL and token from the environment' {
        Get-GitLabBaseUrl | Should -Be 'https://gitlab.com'
        $env:GITLAB_URL = 'https://gitlab.example.com/'
        Get-GitLabBaseUrl | Should -Be 'https://gitlab.example.com'
        $env:CI_SERVER_URL = 'https://ci.example.com'
        Get-GitLabBaseUrl | Should -Be 'https://gitlab.example.com'
        $env:ALM_GITLAB_URL = 'https://alm.example.com/'
        Get-GitLabBaseUrl | Should -Be 'https://alm.example.com'

        $env:GITLAB_TOKEN = '  token-1  '
        Get-GitLabToken | Should -Be 'token-1'
        Get-GitLabToken -Optional | Should -Be 'token-1'
        $env:GITLAB_TOKEN = $null
        $env:GL_TOKEN = 'gl-token'
        Get-GitLabToken | Should -Be 'gl-token'
        $env:GL_TOKEN = $null
        $env:GITLAB_PAT = 'pat-token'
        Get-GitLabToken | Should -Be 'pat-token'
        $env:GITLAB_PAT = $null
        $env:CI_JOB_TOKEN = 'job-token'
        Get-GitLabToken | Should -Be 'job-token'
        $env:CI_JOB_TOKEN = $null
        Get-GitLabToken -Optional | Should -BeNullOrEmpty
        { Get-GitLabToken } | Should -Throw '*GitLab access token is required*'
    }

    It 'calls GitLab API endpoints with the right headers, method and body' {
        $env:GITLAB_TOKEN = 'secret-token'
        Mock Invoke-RestMethod { [pscustomobject]@{ id = 7; username = 'example-user' } }
        $result = Invoke-GitLabApi -Path '/user'
        $result.id | Should -Be 7
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://gitlab.com/api/v4/user' -and $Method -eq 'GET' -and $Headers['Authorization'] -eq 'Bearer secret-token' -and -not $Headers.ContainsKey('JOB-TOKEN')
        }

        Mock Invoke-RestMethod { 'raw-text' }
        Invoke-GitLabApi -Path 'projects/acme%2Fapp/repository/files/a.txt/raw' -RawText | Should -Be 'raw-text'

        Mock Invoke-RestMethod { [pscustomobject]@{ id = 9 } }
        $created = Invoke-GitLabApi -Path 'projects' -Method 'POST' -Body @{ name = 'demo' }
        $created.id | Should -Be 9
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'POST' -and $Body -match '"name":"demo"' -and $ContentType -eq 'application/json'
        }
    }

    It 'uses the job token header and handles allowed HTTP failures' {
        $env:CI_JOB_TOKEN = 'job-token'
        Mock Invoke-RestMethod { [pscustomobject]@{ id = 1 } }
        $null = Invoke-GitLabApi -Path 'projects'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Headers['JOB-TOKEN'] -eq 'job-token' }

        Mock Invoke-RestMethod {
            throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Not found', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound))
        }
        Invoke-GitLabApi -Path 'projects/missing' -AllowNotFound | Should -BeNullOrEmpty
        Mock Invoke-RestMethod {
            throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Forbidden', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Forbidden))
        }
        Invoke-GitLabApi -Path 'projects/private' -AllowForbidden | Should -BeNullOrEmpty
        Mock Invoke-RestMethod { throw 'transport failed' }
        { Invoke-GitLabApi -Path 'projects/broken' } | Should -Throw '*GitLab API GET projects/broken failed with HTTP 0*'
        Mock Invoke-RestMethod { throw 'raw transport failed' }
        { Invoke-GitLabApi -Path 'projects/broken/raw' -RawText } | Should -Throw '*GET*projects/broken/raw*'
        Mock Invoke-RestMethod {
            throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Not found', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound))
        }
        Invoke-GitLabApi -Path 'projects/missing/raw' -RawText -AllowNotFound | Should -BeNullOrEmpty
    }

    It 'reads users, projects, refs, variables and files' {
        $env:GITLAB_TOKEN = 'token'
        Mock Invoke-GitLabApi {
            param($Path, $Method = 'GET', $Body, [switch]$AllowNotFound, [switch]$AllowForbidden, [switch]$RawText)
            $null = @($Method, $Body, $AllowNotFound, $AllowForbidden, $RawText)
            if ($Path -eq 'user') { return [pscustomobject]@{ username = 'alice' } }
            if ($Path -like 'projects?membership*page=1&*') { return @(1..100 | ForEach-Object { @{ id = $_; name = "p$_"; path_with_namespace = "acme/p$_"; default_branch = 'main'; web_url = "https://gitlab.com/acme/p$_"; visibility = 'private' } }) }
            if ($Path -like 'projects?membership*page=2&*') { return @(@{ id = 101; name = 'p101'; path_with_namespace = 'acme/p101'; default_branch = 'main'; web_url = 'https://gitlab.com/acme/p101'; visibility = 'private' }) }
            if ($Path -like 'projects/acme%2Fp2') { return [pscustomobject]@{ id = 2; path_with_namespace = 'acme/p2' } }
            if ($Path -like 'projects/acme%2Fp2/repository/branches*') { return @(@{ name = 'main'; commit = @{ id = 'abc' } }) }
            if ($Path -like 'projects/acme%2Fp2/repository/tags*') { return @(@{ name = 'v1'; commit = @{ id = 'def' } }) }
            if ($Path -like 'projects/acme%2Fp2/variables*') { return @(@{ key = 'K'; value = 'V'; environment_scope = 'TEST' }) }
            if ($Path -like 'projects/acme%2Fp2/repository/files/*') { return 'file-content' }
            if ($Path -eq 'projects/acme%2Fp2/merge_requests') { return [pscustomobject]@{ web_url = 'https://gitlab.com/acme/p2/-/merge_requests/1'; iid = 1 } }
            return $null
        }
        (Get-GitLabCurrentUser).username | Should -Be 'alice'
        $projects = @(Get-GitLabAccessibleRepository -Search 'a b')
        $projects.Count | Should -Be 101
        $projects[0].pathWithNamespace | Should -Be 'acme/p1'
        $projects[100].id | Should -Be '101'
        (Get-GitLabProject -ProjectPath '/acme/p2/').path_with_namespace | Should -Be 'acme/p2'
        (Get-GitLabProject -ProjectPath 'acme/missing' -AllowNotFound) | Should -BeNullOrEmpty
        $refs = @(Get-GitLabRepositoryRef -ProjectPath 'acme/p2')
        $refs.Count | Should -Be 2
        $refs[0].Kind | Should -Be 'branch'
        $refs[1].Name | Should -Be 'v1'
        $variables = @(Get-GitLabProjectVariable -ProjectPath 'acme/p2')
        $variables[0].key | Should -Be 'K'
        Get-GitLabProjectFile -ProjectPath 'acme/p2' -Path 'a.txt' -Ref 'main' | Should -Be 'file-content'
        (New-GitLabMergeRequest -ProjectPath 'acme/p2' -SourceBranch 'feature' -TargetBranch 'main' -Title 'Title' -Description 'Description').iid | Should -Be 1
        Should -Invoke Invoke-GitLabApi -ParameterFilter { $Method -eq 'POST' -and $Body.source_branch -eq 'feature' }
    }

    It 'creates a project and manages environment-scoped variables and environments' {
        $env:GITLAB_TOKEN = 'token'
        $script:apiCalls = [System.Collections.Generic.List[object]]::new()
        Mock Invoke-GitLabApi {
            param($Path, $Method = 'GET', $Body, [switch]$AllowNotFound, [switch]$AllowForbidden, [switch]$RawText)
            $null = @($AllowNotFound, $AllowForbidden, $RawText)
            $script:apiCalls.Add([pscustomobject]@{ Path = $Path; Method = $Method; Body = $Body })
            if ($Path -like 'namespaces/*') { return @{ id = 42 } }
            if ($Path -eq 'projects' -and $Method -eq 'POST') { return @{ id = 7; path_with_namespace = 'acme/app' } }
            if ($Path -like 'projects/acme%2Fapp/variables?*') { return @() }
            if ($Path -like 'projects/acme%2Fapp/environments?*') { return @() }
            if ($Path -like 'projects/acme%2Fapp/protected_environments/*') { return $null }
            return @{ id = 1 }
        }
        (New-GitLabProject -ProjectPath 'acme/app' -Visibility 'internal' -InitializeWithReadme).id | Should -Be 7
        Should -Invoke Invoke-GitLabApi -ParameterFilter { $Path -eq 'projects' -and $Body.namespace_id -eq 42 -and $Body.visibility -eq 'internal' -and $Body.initialize_with_readme }

        Set-GitLabProjectVariable -ProjectPath 'acme/app' -EnvironmentScope 'TEST' -Name 'DATAVERSE_URL' -Value 'https://test.example.invalid'
        Set-GitLabProjectVariable -ProjectPath 'acme/app' -EnvironmentScope '*' -Name 'AZURE_CLIENT_SECRET' -Value 'short' -Secret -WarningVariable variableWarning
        $variableWarning.Count | Should -BeGreaterThan 0
        Mock Invoke-GitLabApi {
            param($Path, $Method = 'GET', $Body, [switch]$AllowNotFound, [switch]$AllowForbidden, [switch]$RawText)
            $null = @($Method, $Body, $AllowNotFound, $AllowForbidden, $RawText)
            if ($Path -like 'projects/acme%2Fapp/variables?*') { return @(@{ key = 'DATAVERSE_URL'; environment_scope = 'TEST'; value = 'old' }) }
            if ($Path -like 'projects/acme%2Fapp/environments?*') { return @() }
            if ($Path -like 'projects/acme%2Fapp/protected_environments/*') { return $null }
            return @{ id = 1 }
        }
        Set-GitLabProjectVariable -ProjectPath 'acme/app' -EnvironmentScope 'TEST' -Name 'DATAVERSE_URL' -Value 'https://new.example.invalid'
        Set-GitLabProjectVariable -ProjectPath 'acme/app' -EnvironmentScope 'TEST' -Name 'DATAVERSE_URL' -Remove
        Should -Invoke Invoke-GitLabApi -ParameterFilter { $Method -eq 'PUT' -and $Path -like '*variables/DATAVERSE_URL*' }
        Should -Invoke Invoke-GitLabApi -ParameterFilter { $Method -eq 'DELETE' -and $Path -like '*variables/DATAVERSE_URL*' }

        Initialize-GitLabEnvironment -ProjectPath 'acme/app' -EnvironmentName 'TEST' -ExternalUrl 'https://test.example.invalid' -Protect
        Should -Invoke Invoke-GitLabApi -ParameterFilter { $Path -like 'projects/acme%2Fapp/environments' -and $Method -eq 'POST' -and $Body.name -eq 'TEST' -and $Body.external_url -eq 'https://test.example.invalid' }
        Should -Invoke Invoke-GitLabApi -ParameterFilter { $Path -like 'projects/acme%2Fapp/protected_environments' -and $Method -eq 'POST' -and $Body.name -eq 'TEST' }

        { New-GitLabProject -ProjectPath 'invalid' } | Should -Throw '*group/project format*'
    }

    It 'reads GitLab lists the way Invoke-RestMethod returns them' {
        # Invoke-RestMethod returns a JSON list as one wrapped array, not as separate items.
        $env:GITLAB_TOKEN = 'token'
        $script:listJson = '[]'
        Mock Invoke-RestMethod { ConvertFrom-Json -InputObject $script:listJson -NoEnumerate }
        @(Invoke-GitLabApi -Path 'projects/1/environments').Count | Should -Be 0
        @(Get-GitLabAccessibleRepository).Count | Should -Be 0
        $script:listJson = '[{"key":"DATAVERSE_URL","environment_scope":"TEST"},{"key":"AZURE_CLIENT_ID","environment_scope":"TEST"}]'
        $variables = @(Get-GitLabProjectVariable -ProjectPath 'acme/app')
        $variables.Count | Should -Be 2
        $variables[1].key | Should -Be 'AZURE_CLIENT_ID'
        $script:listJson = '{"id":7,"path":"app"}'
        (Invoke-GitLabApi -Path 'projects/1').id | Should -Be 7
    }

    It 'paginates project variables and validates masking and protected environment failures' {
        $env:GITLAB_TOKEN = 'token'
        Mock Invoke-GitLabApi {
            param($Path, $Method = 'GET', $Body, [switch]$AllowNotFound, [switch]$AllowForbidden, [switch]$RawText)
            $null = @($Method, $Body, $AllowNotFound, $AllowForbidden, $RawText)
            if ($Path -like 'projects/acme%2Fapp/variables?per_page=100&page=1') { return @(1..100 | ForEach-Object { @{ key = "K$_"; value = 'v'; environment_scope = '*' } }) }
            if ($Path -like 'projects/acme%2Fapp/variables?per_page=100&page=2') { return @(@{ key = 'K101'; value = 'v'; environment_scope = '*' }) }
            if ($Path -like 'projects/acme%2Fapp/environments?*') { return @() }
            if ($Path -like 'projects/acme%2Fapp/protected_environments/*') { return $null }
            if ($Path -like 'projects/acme%2Fapp/protected_environments' -and $Method -eq 'POST') {
                throw 'protected environment creation failed'
            }
            return @{ id = 1 }
        }
        @(Get-GitLabProjectVariable -ProjectPath 'acme/app').Count | Should -Be 101
        Test-GitLabMaskableVariableValue -Value 'long-secret' -Name 'SECRET' | Should -BeTrue
        Test-GitLabMaskableVariableValue -Value 'short' -Name 'SECRET' | Should -BeFalse
        Test-GitLabMaskableVariableValue -Value 'CI_JOB_TOKEN' -Name 'SECRET' | Should -BeFalse
        Test-GitLabMaskableVariableValue -Value 'SECRET' -Name 'SECRET' | Should -BeFalse
        { Initialize-GitLabEnvironment -ProjectPath 'acme/app' -EnvironmentName 'TEST' -Protect } | Should -Throw '*protected environment creation failed*'
    }

    It 'configures clone credentials and clones, fetches and checks out a project' {
        $root = Join-Path $TestDrive ("gitlab-remote-" + [guid]::NewGuid().ToString('n'))
        $bare = Join-Path $root 'acme/app.git'
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $bare) -Force
        & git init --bare --quiet $bare
        $seed = Join-Path $TestDrive ("gitlab-seed-" + [guid]::NewGuid().ToString('n'))
        & git init --quiet $seed
        & git -C $seed config user.email 'fixture@example.invalid'
        & git -C $seed config user.name 'Fixture'
        Set-Content -LiteralPath (Join-Path $seed 'README.md') -Value 'one'
        & git -C $seed add README.md
        & git -C $seed commit --quiet -m 'First'
        & git -C $seed branch -M main
        & git -C $seed push --quiet $bare 'HEAD:refs/heads/main'

        $env:ALM_GITLAB_URL = $root
        $env:GITLAB_TOKEN = 'token'
        $clone = Join-Path $TestDrive ("gitlab-clone-" + [guid]::NewGuid().ToString('n'))
        Invoke-GitLabClone -ProjectPath 'acme/app' -Destination $clone -Ref 'main'
        (Get-Content -LiteralPath (Join-Path $clone 'README.md') -Raw).Trim() | Should -Be 'one'
        $configContent = Get-Content -LiteralPath (Join-Path $clone '.git/config') -Raw
        $configContent | Should -Match 'extraheader = AUTHORIZATION: basic'
        Set-GitLabCloneCredential -RepositoryPath $clone -Token 'new-token'
        $configContent = Get-Content -LiteralPath (Join-Path $clone '.git/config') -Raw
        @([regex]::Matches($configContent, 'extraheader = AUTHORIZATION: basic')).Count | Should -Be 1
        { Invoke-GitLabClone -ProjectPath 'acme/missing' -Destination (Join-Path $TestDrive 'missing-clone') -Ref 'main' } | Should -Throw '*Could not fetch*'
    }

    It 'publishes direct changes, merge requests and working-tree changes' {
        $remote = Join-Path $TestDrive ("gitlab-publish-remote-" + [guid]::NewGuid().ToString('n'))
        $working = Join-Path $TestDrive ("gitlab-publish-work-" + [guid]::NewGuid().ToString('n'))
        & git init --bare --quiet $remote
        & git init --quiet $working
        & git -C $working config user.email 'fixture@example.invalid'
        & git -C $working config user.name 'Fixture'
        & git -C $working remote add origin $remote
        Set-Content -LiteralPath (Join-Path $working 'README.md') -Value 'base'
        & git -C $working add README.md
        & git -C $working commit --quiet -m 'Base'
        & git -C $working branch -M main

        $noChange = Publish-GitLabRepoChange -RepositoryPath $working -ProjectPath 'acme/app' -BranchName main -TargetBranch main -CommitMessage 'Apply'
        $noChange.Published | Should -BeFalse
        $noChange.Message | Should -Be 'No file changes to publish.'

        Set-Content -LiteralPath (Join-Path $working 'README.md') -Value 'changed'
        $noPush = Publish-GitLabRepoChange -RepositoryPath $working -ProjectPath 'acme/app' -BranchName main -TargetBranch main -CommitMessage 'Apply' -NoPush
        $noPush.Published | Should -BeFalse
        $noPush.Commit | Should -Match '^[0-9a-f]{40}$'

        Set-Content -LiteralPath (Join-Path $working 'README.md') -Value 'changed again'
        $direct = Publish-GitLabRepoChange -RepositoryPath $working -ProjectPath 'acme/app' -BranchName main -TargetBranch main -CommitMessage 'Apply direct'
        $direct.Published | Should -BeTrue
        $direct.Branch | Should -Be 'main'
        $head = (& git -C $remote rev-parse refs/heads/main).Trim()
        $head | Should -Be $direct.Commit

        Set-Content -LiteralPath (Join-Path $working 'README.md') -Value 'second'
        Mock New-GitLabMergeRequest {
            [pscustomobject]@{ web_url = 'https://gitlab.com/acme/app/-/merge_requests/3'; iid = 3 }
        }
        $mr = Publish-GitLabRepoChange -RepositoryPath $working -ProjectPath 'acme/app' -BranchName 'setup/apply' -TargetBranch main -CommitMessage 'Apply MR' -Mode PullRequest -PullRequestDescription 'Details'
        $mr.Published | Should -BeTrue
        $mr.PullRequestUrl | Should -Be 'https://gitlab.com/acme/app/-/merge_requests/3'
        Should -Invoke New-GitLabMergeRequest -Times 1 -Exactly -ParameterFilter { $SourceBranch -eq 'setup/apply' -and $TargetBranch -eq 'main' }

        Mock New-GitLabMergeRequest { }
        # Cover the existing branch fallback in PullRequest mode.
        Set-Content -LiteralPath (Join-Path $working 'README.md') -Value 'third'
        $existingBranch = Publish-GitLabRepoChange -RepositoryPath $working -ProjectPath 'acme/app' -BranchName 'setup/apply' -TargetBranch main -CommitMessage 'Apply MR 2' -Mode PullRequest
        $existingBranch.Published | Should -BeTrue
    }

    It 'throws when publication Git commands fail' {
        $notRepo = Join-Path $TestDrive ("gitlab-not-repo-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $notRepo -Force
        { Publish-GitLabRepoChange -RepositoryPath $notRepo -ProjectPath 'acme/app' -BranchName main -TargetBranch main -CommitMessage 'Commit' } | Should -Throw '*Could not inspect Git status*'
        $broken = Join-Path $TestDrive ("gitlab-broken-" + [guid]::NewGuid().ToString('n'))
        & git init --quiet $broken
        & git -C $broken config user.email 'fixture@example.invalid'
        & git -C $broken config user.name 'Fixture'
        Set-Content -LiteralPath (Join-Path $broken 'a.txt') -Value 'a'
        & git -C $broken add a.txt
        & git -C $broken commit --quiet -m 'Base'
        Set-Content -LiteralPath (Join-Path $broken 'a.txt') -Value 'b'
        { Publish-GitLabRepoChange -RepositoryPath $broken -ProjectPath 'acme/app' -BranchName main -TargetBranch main -CommitMessage 'Apply' } | Should -Throw '*Could not push*'
    }
}

Describe 'GitLab generated pipelines and configuration artifacts' {
    It 'generates jobs for branches, environments, scheduled analysis, tests and runner scopes' {
        $branches = @(
            [pscustomobject]@{
                BranchName = 'main'
                BuildValidationEnabled = $true
                BuildValidationEnvironmentName = 'Build-main'
                DeploymentEnvironments = @(
                    [pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $true }
                    [pscustomobject]@{ ShortName = 'Prod Stage'; ScheduledAnalysisEnabled = $false }
                    [pscustomobject]@{ ShortName = 'Prod-Stage'; ScheduledAnalysisEnabled = $false }
                )
            }
            [pscustomobject]@{
                BranchName = 'feature/release'
                DeploymentEnvironments = @(
                    [pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false }
                )
            }
        )
        $runner = Get-SetupRunnerConfiguration -Configuration @{
            runner = @{
                GitLab = @{
                    default = @{ tags = @('windows'); image = 'mcr.microsoft.com/powershell:latest' }
                    jobs = @{ deployment = @{ tags = @('windows', 'deploy') } }
                }
            }
        }
        $playwright = Get-SetupPlaywrightTestConfiguration -Config @{
            playwright = @{ enabled = $true; devWorkflow = $true }
        }
        $yaml = Get-GitLabPipelineYaml -SharedRepository 'acme/shared' -SharedRef 'stable' -BranchDefinitions $branches -PromotionMode 'environment-approval' -UseProtectedEnvironments $false -RequiresDataverse $false -Playwright $playwright -DefaultBranch 'main' -RunnerConfiguration $runner -SharedTemplateVersion '15'
        $yaml | Should -Match "ALM_SHARED_REPOSITORY: 'acme/shared'"
        $yaml | Should -Match "ALM_SHARED_REF: 'stable'"
        $yaml | Should -Match "ALM_SHARED_TEMPLATE_VERSION: '15'"
        $yaml | Should -Match '\$user = if \(\$env:GITLAB_SHARED_TOKEN -or \$env:GITLAB_TOKEN -or \$env:GL_TOKEN -or \$env:GITLAB_PAT\) \{ ''oauth2'' \} else \{ ''gitlab-ci-token'' \}'
        $yaml | Should -Match '\$basic = \[Convert\]::ToBase64String\(\[Text\.Encoding\]::ASCII\.GetBytes\("\$\(\$user\):\$token"\)\)'
        $yaml | Should -Match 'ALM_DEFAULT_BRANCH: ''main'''
        $yaml | Should -Match 'ALM_REQUIRES_DATAVERSE: ''false'''
        $yaml | Should -Match 'ALM_DEPLOYMENT_PROMOTION_MODE: ''environment-approval'''
        $yaml | Should -Match 'ALM_PROTECTED_ENVIRONMENTS: ''false'''
        $yaml | Should -Match "(?ms)^deploy-test:.*?\`$CI_PIPELINE_SOURCE == \`"web\`".*?\n\s+when: on_success"
        $yaml | Should -Match '\$CI_COMMIT_REF_NAME == "main" \|\| \$ALM_BRANCH == "main"'
        $manualYaml = Get-GitLabPipelineYaml -SharedRepository 'acme/shared' -SharedRef 'stable' -BranchDefinitions $branches -PromotionMode 'manual' -UseProtectedEnvironments $true -RequiresDataverse $true -Playwright $null -DefaultBranch 'main' -RunnerConfiguration @{} -SharedTemplateVersion '15'
        $manualYaml | Should -Match "(?ms)^deploy-test:.*?\`$CI_PIPELINE_SOURCE == \`"web\`".*?\n\s+when: manual"
        $yaml | Should -Match 'tags: \[''windows''\]'
        $yaml | Should -Match "image: 'mcr.microsoft.com/powershell:latest'"
        $yaml | Should -Match "tags: \['windows', 'deploy'\]"
        $yaml | Should -Match '(?m)^export:$'
        $yaml | Should -Match '(?m)^build-validation:$'
        $yaml | Should -Match '(?m)^build:$'
        $yaml | Should -Match '(?m)^import:$'
        $yaml | Should -Match '(?m)^test:$'
        $yaml | Should -Not -Match '(?m)^(export|import|test)-[a-z]+:$'
        $yaml | Should -Not -Match '(?m)^build-(?!validation:)[a-z]+:$'
        $yaml | Should -Match '(?m)^\s+name: Dev-\$CI_COMMIT_REF_NAME$'
        $yaml | Should -Match '(?m)^\s+name: Build-\$CI_COMMIT_REF_NAME$'
        $yaml | Should -Match '\$CI_COMMIT_REF_NAME == "main" \|\| \$CI_COMMIT_REF_NAME == "feature/release"'
        $yaml | Should -Match '-Operation Build -EnvironmentName "Build-\$\(\$env:CI_COMMIT_REF_NAME\)"'
        $yaml | Should -Match '(?m)^deploy-test:$'
        $yaml | Should -Match '(?m)^deploy-prod-stage:$'
        $yaml | Should -Match '(?m)^deploy-prod-stage-2:$'
        $yaml | Should -Not -Match '(?m)^deploy-test-2:$'
        $yaml | Should -Match '(?m)^compare-test:$'
        $yaml | Should -Match '(?m)^compare-prod-stage:$'
        $yaml | Should -Match '(?m)^compare-prod-stage-2:$'
        $yaml | Should -Match '\$CI_PIPELINE_SOURCE == "schedule"'
        $yaml | Should -Match 'environment:\n    name: ''Prod Stage'''
        $yaml | Should -Not -Match '\\\$'
        $yaml | Should -Not -Match "name: 'Prod Stage'\s*\n\s*name:"

        { Get-GitLabPipelineYaml -SharedRepository 'acme/shared' -SharedRef 'main' -BranchDefinitions @([pscustomobject]@{ BranchName = 'main'; DevEnvironmentName = 'QA'; DeploymentEnvironments = @() }) -Playwright $null -RunnerConfiguration @{} -SharedTemplateVersion '15' } | Should -Throw "*must be 'Dev-main'*"
        { Get-GitLabPipelineYaml -SharedRepository 'acme/shared' -SharedRef 'main' -BranchDefinitions @([pscustomobject]@{ BranchName = 'main'; BuildValidationEnabled = $true; BuildValidationEnvironmentName = 'QA'; DeploymentEnvironments = @() }) -Playwright $null -RunnerConfiguration @{} -SharedTemplateVersion '15' } | Should -Throw "*must be 'Build-main'*"

        $minimal = Get-GitLabPipelineYaml -SharedRepository "acme/shared's" -SharedRef 'main' -BranchDefinitions @() -Playwright $null -RunnerConfiguration @{} -SharedTemplateVersion ''
        $minimal | Should -Match "ALM_SHARED_REPOSITORY: 'acme/shared''s'"
        $minimal | Should -Not -Match '(?m)^test:$'
        $minimal | Should -Not -Match '(?m)^(export|build|import):$'
        $minimal | Should -Match "tags: \['windows'\]"
    }

    It 'copies templates, writes configuration and updates the pipeline file' {
        $repo = New-GitLabTestConfig
        $target = Join-Path $TestDrive ("gitlab-artifacts-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $target -Force
        Set-Content -LiteralPath (Join-Path $target 'AGENTS.md') -Value 'keep'
        Set-Content -LiteralPath (Join-Path $target 'alm-config.psd1') -Value "@{ provider = 'GitLab'; customKept = 'yes' }"
        $null = New-Item -ItemType Directory -Path (Join-Path $target 'data') -Force
        Set-Content -LiteralPath (Join-Path $target 'data/seed.json') -Value 'keep'
        Copy-GitLabTemplatesToRepo -SourceRoot (Join-Path $script:repoRoot 'copy-to-your-repo') -TargetRoot $target
        (Get-Content -LiteralPath (Join-Path $target 'AGENTS.md') -Raw).Trim() | Should -Be 'keep'
        Test-Path -LiteralPath (Join-Path $target '.github/workflows/BUILD.yml') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $target 'pipelines/APPLY-CONFIG.yml') | Should -BeFalse

        $branches = @([pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentName = 'Dev-main'
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false })
                BuildValidationEnabled = $true
                BuildValidationEnvironmentName = 'Build-main'
                BuildValidationBaselineRelease = ''
            })
        $runner = Get-SetupRunnerConfiguration -Configuration @{ runner = @{ GitLab = @{ default = @{ tags = @('windows') } } } }
        $modules = Get-SetupModuleConfiguration -Config @{ modules = @() }
        $tuning = Get-SetupBuildExportTuningSettings -Config @{ buildExportTuning = @{}; export = @{}; build = @{} }
        $runtime = Get-SetupRuntimeDependencyConfiguration -Config @{ runtimeDependencies = @{} }
        $runtimeDefaults = Get-SetupRuntimeDependencyDefaults
        $assets = Get-SetupDeploymentAssetAndHookConfiguration -Config @{}
        $dataSettings = Get-SetupDataJobSettingsFromConfig -ConfigPath (Join-Path $repo 'alm-config.psd1')
        $sites = @(Get-SetupClassicPowerPagesSiteConfiguration -Config @{})
        $solutionChecker = [ordered]@{ enabled = $true }
        $null = Invoke-GitLabSetupArtifactGeneration -RepoRoot $repo -CopyRoot (Join-Path $script:repoRoot 'copy-to-your-repo') -SharedRepository 'acme/shared' -SharedRef 'main' -BranchDefinitions $branches -PromotionMode 'manual' -UseProtectedEnvironments $true -RequiresDataverse $true -Playwright $null -DefaultBranch 'main' -RunnerConfiguration $runner -Solutions @([ordered]@{ name = 'Core'; deployUnmanaged = $false }) -Data @() -DataJobSettings $dataSettings -AssetsAndHooks $assets -ClassicPowerPagesSites $sites -BuildValidationEnabled $true -SolutionCheckerSettings $solutionChecker -RuntimeDependencies $runtime -RuntimeDependencyDefaults $runtimeDefaults -BuildExportTuning $tuning -Modules $modules -ProviderOptions @{ GitLabDeploymentPromotionMode = 'manual'; GitLabUseProtectedEnvironments = $true } -ConfigurationSettings @{ cloud = 'public' }
        Test-Path -LiteralPath (Join-Path $repo '.gitlab-ci.yml') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $repo 'alm-config.psd1') | Should -BeTrue
        $configText = Get-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') -Raw
        $configText | Should -Match "provider = 'GitLab'"
        $configText | Should -Match "GitLabDeploymentPromotionMode = 'manual'"
        $configText | Should -Match 'buildValidation'
        (Invoke-GitLabSetupArtifactGeneration -RepoRoot $repo -CopyRoot (Join-Path $script:repoRoot 'copy-to-your-repo') -SharedRepository 'acme/shared' -SharedRef 'main' -BranchDefinitions $branches -PromotionMode 'manual' -UseProtectedEnvironments $true -RequiresDataverse $true -Playwright $null -DefaultBranch 'main' -RunnerConfiguration $runner -ProviderOptions @{} -ConfigurationSettings @{}) | Should -BeNullOrEmpty
        Update-GitLabPipelineInRepoClone -RepoRoot $repo -SharedRepository 'acme/shared' -SharedRef 'main' -BranchDefinitions $branches -WhatIf | Should -BeFalse
    }

    It 'builds branch definitions and setup state from committed configuration' {
        $repo = New-GitLabTestConfig
        $config = Get-AlmConfigForSetup -ConfigPath (Join-Path $repo 'alm-config.psd1')
        $definitions = @(Get-GitLabBranchDefinitionsFromConfig -Config $config)
        $definitions.Count | Should -Be 1
        $definitions[0].BranchName | Should -Be 'main'
        $definitions[0].DevEnvironmentName | Should -Be 'Dev-main'
        $definitions[0].DeploymentEnvironments[0].ShortName | Should -Be 'TEST'
        @(Get-GitLabBranchDefinitionsFromConfig -Config @{}).Count | Should -Be 0
        $defaultName = @(Get-GitLabBranchDefinitionsFromConfig -Config @{ branches = @{ main = @{ deploymentEnvironments = @() } } })
        $defaultName[0].DevEnvironmentName | Should -Be 'Dev-main'
        { Get-GitLabBranchDefinitionsFromConfig -Config @{ branches = @{ main = @{ developmentEnvironment = 'QA'; deploymentEnvironments = @() } } } } | Should -Throw "*must be 'Dev-main'*"
        { Get-GitLabBranchDefinitionsFromConfig -Config @{ branches = @{ main = @{ buildValidation = @{ environmentName = 'QA' } } } } } | Should -Throw "*must be 'Build-main'*"
        $states = @(Get-GitLabBranchStatesFromConfig -Config $config)
        $states[0].DeploymentEnvironments.Count | Should -Be 2
        $state = Get-GitLabSetupState -RepoRoot $repo -Config $config
        $state.PromotionMode | Should -Be 'manual'
        $state.UseProtectedEnvironments | Should -BeTrue
        $state.SharedRepository | Should -Be 'acme/shared'
        $state.RunnerConfiguration | Should -Not -BeNullOrEmpty
        $empty = Get-GitLabSetupState -RepoRoot $repo -Config @{ GitLabDeploymentPromotionMode = 'environment-approval'; GitLabUseProtectedEnvironments = $false }
        $empty.PromotionMode | Should -Be 'environment-approval'
        $empty.UseProtectedEnvironments | Should -BeFalse

        $baselineRepo = Join-Path $TestDrive ("gitlab-baseline-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $baselineRepo -Force
        Set-Content -LiteralPath (Join-Path $baselineRepo 'alm-config.psd1') -Value "@{ provider = 'GitLab'; repository = 'acme/shared'; ref = 'main'; branches = @{ main = @{ developmentEnvironment = 'Dev-main'; deploymentEnvironments = @('TEST'); buildValidation = @{ environmentName = 'Build-main'; baselineRelease = '@TEST' } } } }"
        $baselineState = Get-GitLabSetupState -RepoRoot $baselineRepo
        $baselineState.BranchStates[0].BuildValidationBaselineRelease | Should -Be '@TEST'
        @(Get-GitLabBranchDefinitionsFromConfig -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $baselineRepo 'alm-config.psd1')))[0].BuildValidationBaselineRelease | Should -Be '@TEST'
    }

    It 'collects credentials without writing to GitLab or Entra ID' {
        $script:secretText = 'client-secret'
        Mock Read-Host {
            $secure = [System.Security.SecureString]::new()
            foreach ($character in $script:secretText.ToCharArray()) { $secure.AppendChar($character) }
            return $secure
        }
        Mock Write-Host { }
        Mock Invoke-GitLabApi { throw 'The credentials form must not contact GitLab.' }
        Mock Resolve-EntraIdApplicationByAppId { throw 'The credentials form must not contact Entra ID.' }
        Mock Add-EntraIdFederatedCredential { throw 'The credentials form must not contact Entra ID.' }
        $initial = @{
            DataverseUrl = 'https://test.example.invalid'; ServiceAccountUPN = 'svc@example.invalid'
            ClientId = 'app-id'; TenantId = 'tenant-id'; Authentication = 'secret'
        }
        $script:capturedMenu = $null
        Mock Select-FromMenu {
            param($Items, $MenuSections)
            $script:capturedMenu = [pscustomobject]@{ Items = @($Items); MenuSections = @($MenuSections) }
            return 6
        }
        $saved = Read-GitLabEnvironmentCredential -EnvironmentName 'TEST' -InitialValues $initial
        $saved.EnvironmentName | Should -Be 'TEST'
        $saved.ClientId | Should -Be 'app-id'
        $saved.ClientSecret | Should -BeOfType [securestring]
        $script:capturedMenu.Items[6] | Should -Be 'Save credentials'
        $script:capturedMenu.MenuSections[0].Columns | Should -Be @('Setting', 'Value')

        # A blank secret keeps the one already entered, and only that one.
        $script:secretText = ''
        $again = @{}
        foreach ($property in $saved.PSObject.Properties) { $again[$property.Name] = $property.Value }
        (Read-GitLabEnvironmentCredential -EnvironmentName 'TEST' -InitialValues $again).ClientSecret | Should -Be $saved.ClientSecret
        (Read-GitLabEnvironmentCredential -EnvironmentName 'TEST' -InitialValues $initial).ClientSecret | Should -BeNullOrEmpty

        Mock Select-FromMenu { 7 }
        Read-GitLabEnvironmentCredential -EnvironmentName 'TEST' -InitialValues $initial | Should -BeNullOrEmpty
        Should -Invoke Invoke-GitLabApi -Times 0 -Exactly
    }

    It 'lists the planned credential writes without secret values and applies the same set' {
        $secure = [System.Security.SecureString]::new()
        foreach ($character in 'client-secret'.ToCharArray()) { $secure.AppendChar($character) }
        $secretPlan = [pscustomobject]@{
            EnvironmentName = 'TEST'; Authentication = 'secret'; DataverseUrl = 'https://test.example.invalid'; PowerPlatformEnvironmentId = 'env-id'
            ServiceAccountUPN = 'svc@example.invalid'; ServiceAccountBusinessUnit = ''; ClientId = 'app-id'; TenantId = 'tenant-id'; ClientSecret = $secure
        }
        $wifPlan = $secretPlan.PSObject.Copy()
        $wifPlan.EnvironmentName = 'Dev-main'; $wifPlan.Authentication = 'wif'; $wifPlan.ClientSecret = $null
        $branch = [pscustomobject]@{ BranchName = 'main'; PendingCredentials = @($wifPlan, $secretPlan) }

        $changes = @(Get-GitLabSetupResourceChange -ProjectPath 'acme/group/app' -BranchStates @($branch, [pscustomobject]@{ BranchName = 'release' }))
        ($changes | ConvertTo-Json -Depth 5) | Should -Not -Match 'client-secret'
        @($changes | Where-Object Resource -EQ 'GitLab environment').Count | Should -Be 2
        @($changes | Where-Object Resource -EQ 'GitLab environment secret').Count | Should -Be 1
        $federation = @($changes | Where-Object Resource -EQ 'Entra federated identity credential')
        $federation.Count | Should -Be 1
        $federation[0].Details | Should -Match 'project_path:acme/group/app:ref_type:branch:ref:main'
        $plan = Get-SetupReviewActionPlan -ResourceChanges $changes -PublicationTarget ([pscustomobject]@{ RepositoryName = 'acme/group/app'; RepositoryUrl = 'https://gitlab.com/acme/group/app' })
        $plan.ActionCount | Should -Be $changes.Count
        @($plan.Items | Where-Object { $_.OperationName -eq 'Set variable DATAVERSE_URL' -and $_.ParentName -eq 'GitLab environment TEST' -and $_.GroupName -eq 'GitLab project: acme/group/app' }).Count | Should -Be 1
        @($plan.Items | Where-Object OperationName -EQ 'Set secret AZURE_CLIENT_SECRET').Count | Should -Be 1

        Mock Initialize-GitLabEnvironment { }
        $script:variableCalls = [System.Collections.Generic.List[object]]::new()
        Mock Set-GitLabProjectVariable { $script:variableCalls.Add([pscustomobject]@{ Name = $Name; Value = $Value; Secret = [bool]$Secret }) }
        Set-GitLabEnvironmentCredentials -ProjectPath 'acme/group/app' -BranchName 'main' -EnvironmentPlan $secretPlan -ProtectEnvironment | Should -BeTrue
        Should -Invoke Initialize-GitLabEnvironment -Times 1 -Exactly -ParameterFilter { $EnvironmentName -eq 'TEST' -and $Protect -and $ExternalUrl -eq 'https://test.example.invalid' }
        $planned = @($changes | Where-Object { $_.Target -like '*/TEST' -and $_.Details -match "^Set (variable|secret) '([^']+)'" } | ForEach-Object { [regex]::Match($_.Details, "'([^']+)'").Groups[1].Value })
        @($script:variableCalls.Name) | Should -Be $planned
        @($script:variableCalls | Where-Object { $_.Secret -and $_.Value -eq 'client-secret' }).Count | Should -Be 1

        $script:variableCalls.Clear()
        Set-GitLabEnvironmentCredentials -ProjectPath 'acme/app' -BranchName 'main' -EnvironmentPlan $secretPlan -RequiresDataverse $false | Should -BeTrue
        @($script:variableCalls.Name) | Should -Contain 'POWER_PLATFORM_ENVIRONMENT_ID'
        @($script:variableCalls.Name) | Should -Not -Contain 'DATAVERSE_URL'
    }

    It 'adds the federated credential from the Graph application id and reports a failure' {
        Mock Initialize-GitLabEnvironment { }
        Mock Set-GitLabProjectVariable { }
        Mock Get-GitLabBaseUrl { 'https://gitlab.example.com' }
        Mock Add-EntraIdFederatedCredential { }
        # This is the shape Microsoft Graph returns; there is no ApplicationObjectId property.
        Mock Resolve-EntraIdApplicationByAppId { [pscustomobject]@{ id = 'object-id'; appId = 'app-id'; displayName = 'App' } }
        $credential = [pscustomobject]@{
            EnvironmentName = 'TEST'; Authentication = 'wif'; DataverseUrl = ''; PowerPlatformEnvironmentId = ''
            ServiceAccountUPN = ''; ServiceAccountBusinessUnit = ''; ClientId = 'app-id'; TenantId = 'tenant-id'; ClientSecret = $null
        }
        Set-GitLabEnvironmentCredentials -ProjectPath 'acme/app' -BranchName 'main' -EnvironmentPlan $credential | Should -BeTrue
        Should -Invoke Add-EntraIdFederatedCredential -Times 1 -Exactly -ParameterFilter { $ApplicationObjectId -eq 'object-id' -and $Issuer -eq 'https://gitlab.example.com' -and $Provider -eq 'GitLab' -and $Subject -eq 'project_path:acme/app:ref_type:branch:ref:main' -and $CredentialName -eq 'gitlab-acme__app-TEST-main' }

        Mock Resolve-EntraIdApplicationByAppId { $null }
        Set-GitLabEnvironmentCredentials -ProjectPath 'acme/app' -BranchName 'main' -EnvironmentPlan $credential -WarningVariable missingApplication -WarningAction SilentlyContinue | Should -BeFalse
        ($missingApplication -join ' ') | Should -Match 'ALM-038.*https://gitlab\.example\.com.*project_path:acme/app:ref_type:branch:ref:main'

        Mock Set-GitLabProjectVariable { throw 'GitLab refused the variable.' }
        { Set-GitLabEnvironmentCredentials -ProjectPath 'acme/app' -BranchName 'main' -EnvironmentPlan $credential } | Should -Throw '*refused the variable*'
    }

    It 'creates a GitLab project only after a visibility choice and confirmation' {
        Mock Read-TextWithDefault { ' acme/app/ ' }
        Mock New-GitLabProject { }
        Mock Read-GitLabVisibilitySelection { $null }
        Mock Read-YesNo { $true }
        { New-GitLabProjectInteractive } | Should -Throw '*visibility*'
        Mock Read-GitLabVisibilitySelection { 1 }
        Mock Read-YesNo { $false }
        { New-GitLabProjectInteractive } | Should -Throw '*was not confirmed*'
        Should -Invoke New-GitLabProject -Times 0 -Exactly
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter { $DefaultNo }
        Mock Read-YesNo { $true }
        New-GitLabProjectInteractive | Should -Be 'acme/app'
        Should -Invoke New-GitLabProject -Times 1 -Exactly -ParameterFilter { $ProjectPath -eq 'acme/app' -and $Visibility -eq 'internal' -and $InitializeWithReadme }

        $entrypoint = Get-Content -LiteralPath (Join-Path $script:repoRoot 'setup-gitlab.ps1') -Raw
        $entrypoint.IndexOf('Confirm-GitLabProjectCreation -ProjectPath $sharedPath') | Should -BeGreaterThan 0
        $entrypoint.IndexOf('Confirm-GitLabProjectCreation -ProjectPath $sharedPath') | Should -BeLessThan $entrypoint.IndexOf('New-GitLabProject -ProjectPath $sharedPath')
    }

    It 'previews generated changes and applies committed configuration' {
        Mock Get-GitLabProjectFile { Get-Content -LiteralPath (Join-Path $script:repoRoot 'alm-config-defaults.psd1') -Raw }
        $repo = New-GitLabTestConfig
        & git -C $repo init --quiet
        & git -C $repo config user.email 'fixture@example.invalid'
        & git -C $repo config user.name 'Fixture'
        & git -C $repo add alm-config.psd1
        & git -C $repo commit --quiet -m 'Base'
        $state = Get-GitLabSetupState -RepoRoot $repo
        $changes = @(Get-GitLabSetupArtifactsPreview -RepoRoot $repo -CopyRoot (Join-Path $script:repoRoot 'copy-to-your-repo') -State $state)
        $changes.Count | Should -BeGreaterThan 0
        @($changes | Where-Object Path -eq '.gitlab-ci.yml').Count | Should -Be 1

        Mock Publish-GitLabRepoChange {
            [pscustomobject]@{ Published = $true; Mode = $Mode; Branch = $BranchName; Commit = 'abc'; PullRequestUrl = ''; Message = 'Published.' }
        }
        $preview = Invoke-GitLabApplyConfig -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot (Join-Path $script:repoRoot 'copy-to-your-repo') -PreviewOnly
        $preview.Published | Should -BeFalse
        $committed = Invoke-GitLabApplyConfig -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot (Join-Path $script:repoRoot 'copy-to-your-repo') -Commit
        $committed.Published | Should -BeTrue
        Should -Invoke Publish-GitLabRepoChange -Times 1 -Exactly -ParameterFilter { $Mode -eq 'PullRequest' -and $TargetBranch -eq 'main' -and $BranchName -like '*apply-config-*' }

        $missing = Join-Path $TestDrive ("gitlab-missing-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $missing -Force
        { Invoke-GitLabApplyConfig -ProjectPath 'acme/app' -CloneRoot $missing -CopyRoot (Join-Path $script:repoRoot 'copy-to-your-repo') } | Should -Throw '*alm-config.psd1 was not found*'
    }

    It 'reviews ApplyConfig changes and publishes the selected merge request plan' {
        Mock Get-GitLabProjectFile { Get-Content -LiteralPath (Join-Path $script:repoRoot 'alm-config-defaults.psd1') -Raw }
        $repo = New-GitLabTestConfig
        & git -C $repo init --quiet
        & git -C $repo config user.email 'fixture@example.invalid'
        & git -C $repo config user.name 'Fixture'
        & git -C $repo add alm-config.psd1
        & git -C $repo commit --quiet -m 'Base'
        Mock Show-SetupChangeReview { }
        Mock Get-SetupSingleBranchPublishPlan {
            [pscustomobject]@{
                Mode = 'PullRequest'; BranchName = 'feature/apply-config'; TargetBranch = 'main'
                CommitMessage = 'Apply'; PullRequestTitle = 'Apply'; PullRequestDescription = 'Generated changes'
            }
        }
        Mock Get-SetupReviewPublicationTarget { [pscustomobject]@{ Mode = 'PullRequest' } }
        Mock Confirm-SetupApplyPlan { [pscustomobject]@{ Confirmed = $true; ActionCount = 2 } }
        Mock Publish-GitLabRepoChange {
            [pscustomobject]@{ Published = $true; Mode = $Mode; Branch = $BranchName; Commit = 'abc'; PullRequestUrl = 'https://gitlab.com/acme/app/-/merge_requests/1'; Message = 'Published.' }
        }
        $result = Invoke-GitLabApplyConfig -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot (Join-Path $script:repoRoot 'copy-to-your-repo')
        $result.Published | Should -BeTrue
        Should -Invoke Show-SetupChangeReview -Times 1 -Exactly
        Should -Invoke Confirm-SetupApplyPlan -Times 1 -Exactly
        Should -Invoke Publish-GitLabRepoChange -Times 1 -Exactly -ParameterFilter { $Mode -eq 'PullRequest' -and $BranchName -eq 'feature/apply-config' -and $TargetBranch -eq 'main' }
    }

    It 'does not publish ApplyConfig changes when confirmation is declined' {
        $repo = New-GitLabTestConfig
        & git -C $repo init --quiet
        & git -C $repo config user.email 'fixture@example.invalid'
        & git -C $repo config user.name 'Fixture'
        & git -C $repo add alm-config.psd1
        & git -C $repo commit --quiet -m 'Base'
        Mock Show-SetupChangeReview { }
        Mock Get-SetupSingleBranchPublishPlan {
            [pscustomobject]@{ Mode = 'Direct'; BranchName = 'main'; TargetBranch = 'main'; CommitMessage = 'Apply'; PullRequestTitle = ''; PullRequestDescription = '' }
        }
        Mock Get-SetupReviewPublicationTarget { [pscustomobject]@{ Mode = 'Direct' } }
        Mock Confirm-SetupApplyPlan { [pscustomobject]@{ Confirmed = $false; ActionCount = 2 } }
        Mock Publish-GitLabRepoChange { throw 'Publish should not run when confirmation is declined.' }
        $result = Invoke-GitLabApplyConfig -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot (Join-Path $script:repoRoot 'copy-to-your-repo')
        $result.Published | Should -BeFalse
        $result.Mode | Should -Be 'Cancelled'
        Should -Invoke Publish-GitLabRepoChange -Times 0 -Exactly
    }

    It 'preserves committed solution check and baseline settings when applying configuration' {
        $repo = Join-Path $TestDrive ("gitlab-apply-preserve-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $repo -Force
        Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') -Value "@{ provider = 'GitLab'; repository = 'acme/shared'; ref = 'main'; solutionCheck = @{ enabled = `$true }; branches = @{ main = @{ developmentEnvironment = 'Dev-main'; deploymentEnvironments = @('TEST'); buildValidation = @{ environmentName = 'Build-main'; baselineRelease = '@TEST' } } } }"
        & git -C $repo init --quiet
        & git -C $repo config user.email 'fixture@example.invalid'
        & git -C $repo config user.name 'Fixture'
        & git -C $repo add alm-config.psd1
        & git -C $repo commit --quiet -m 'Base'
        Mock Publish-GitLabRepoChange {
            [pscustomobject]@{ Published = $true; Mode = $Mode; Branch = $BranchName; Commit = 'abc'; PullRequestUrl = ''; Message = 'Published.' }
        }
        $committed = Invoke-GitLabApplyConfig -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot (Join-Path $script:repoRoot 'copy-to-your-repo') -Commit
        $committed.Published | Should -BeTrue
        $configText = Get-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') -Raw
        $configText | Should -Match 'enabled = \$true'
        $configText | Should -Match "'baselineRelease'\s*=\s*'@TEST'"
        Test-Path -LiteralPath (Join-Path $repo '.gitlab-ci.yml') | Should -BeTrue
    }

    It 'declares TargetRef and validates GitLab target selection parameters' {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:repoRoot 'setup-gitlab.ps1'), [ref]$tokens, [ref]$parseErrors)
        @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) | Should -Contain 'TargetRef'
        @($parseErrors).Count | Should -Be 0
    }

    It 'builds the GitLab project dashboard snapshot and reports API failures as issues' {
        $repo = New-GitLabTestConfig
        Mock Invoke-GitLabApi {
            @(
                [pscustomobject]@{ id = 11; ref = 'main'; status = 'running'; sha = 'abc'; created_at = '2026-01-01T00:00:00Z'; web_url = 'https://gitlab.com/acme/app/-/pipelines/11' }
                [pscustomobject]@{ id = 10; ref = 'main'; status = 'success'; sha = 'def'; created_at = '2025-12-31T00:00:00Z'; web_url = 'https://gitlab.com/acme/app/-/pipelines/10' }
            )
        }
        $snapshot = Get-GitLabDashboardSnapshot -ProjectPath 'acme/app' -RepositoryRoot $repo
        $snapshot.Repository | Should -Be 'acme/app'
        $snapshot.Branches.Count | Should -Be 1
        $snapshot.Branches[0].Name | Should -Be 'main'
        $snapshot.Branches[0].Environments.Count | Should -Be 3
        $snapshot.Branches[0].RunningJobs.Count | Should -Be 1
        $snapshot.Branches[0].Commits.Count | Should -Be 1
        $snapshot.Branches[0].Commits[0].Message | Should -Be 'Pipeline 11'
        $snapshot.Branches[0].Url | Should -Match '/acme/app/-/tree/main'

        Mock Invoke-GitLabApi { throw 'API unavailable' }
        $failed = Get-GitLabDashboardSnapshot -ProjectPath 'acme/app' -RepositoryRoot $repo
        $failed.Issues.Count | Should -Be 1
        $failed.Issues[0].Message | Should -Be 'API unavailable'

        $noConfig = Join-Path $TestDrive ("gitlab-noconfig-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $noConfig -Force
        Mock Invoke-GitLabApi { @() }
        (Get-GitLabDashboardSnapshot -ProjectPath 'acme/app' -RepositoryRoot $noConfig).Branches.Count | Should -Be 0
    }
}

Describe 'GitLab setup common integration' {
    It 'validates and resolves GitLab runner settings' {
        $configuration = Get-SetupRunnerConfiguration -Configuration @{ runner = @{ GitLab = @{ default = @{ tags = @('windows'); image = 'img' }; jobs = @{ deployment = @{ tags = @('deploy') } } } } }
        { Get-SetupRunnerConfigurationSummary -Configuration $configuration } | Should -Not -BeNullOrEmpty
        $effective = Get-SetupEffectiveRunner -Provider GitLab -Scope deployment -Configuration $configuration
        $effective.tags | Should -Be @('deploy')
        $effective.image | Should -Be 'img'
        Get-SetupGitLabTagsYaml -Scope deployment -Configuration $configuration | Should -Be "tags: ['deploy']"
        Get-SetupGitLabImageYaml -Scope deployment -Configuration $configuration | Should -Be "image: 'img'"
        Get-SetupGitLabTagsYaml -Scope build -Configuration @{} | Should -Be "tags: ['windows']"
        Get-SetupGitLabImageYaml -Scope build -Configuration @{} | Should -Be ''
        { Assert-SetupRunnerConfiguration -Configuration @{ GitLab = @{ default = @{ tags = @() } } } } | Should -Throw '*GitLab runner tags*'
        { Assert-SetupRunnerConfiguration -Configuration @{ GitLab = @{ default = @{ image = ' ' } } } } | Should -Throw '*GitLab runner image*'
    }

    It 'recognizes GitLab configuration keys and launcher prerequisites' {
        $nestedDefinitions = Get-SetupConfigurationOwnershipNestedDefinition
        $nestedDefinitions['runner'] | Should -Contain 'GitLab'
        Get-SetupLauncherPrerequisite -Provider gitlab | Should -Not -BeNullOrEmpty
        $guidance = @(Get-SetupEntraIdApplicationCreationGuidance -ProviderName GitLab -WorkloadIdentityFederationSubject 'project_path:acme/app:ref_type:branch:ref:main')
        $guidance -join ' ' | Should -Match 'Other issuer'
        $guidance -join ' ' | Should -Match 'project_path:acme/app:ref_type:branch:ref:main'
        Get-AlmConfigKeyCapability -Key 'GitLabDeploymentPromotionMode' | Should -Be 'gitlab'
        Get-AlmConfigKeyCapability -Key 'GitLabUseProtectedEnvironments' | Should -Be 'gitlab'
        (Get-AlmVersionProfileFeatureLabel -Capability 'gitlab') | Should -Be 'GitLab CI'
        (Test-AlmVersionProfileCapability -ProfileId 'current' -Capability 'gitlab') | Should -BeTrue
        (Test-AlmVersionProfileCapability -ProfileId 'v1.58.2' -Capability 'gitlab') | Should -BeFalse
        (Resolve-AlmVersionProfile -Ref ('a' * 40) -CallerTemplateVersion '15').Capabilities | Should -Not -Contain 'gitlab'
        $gitLabCommitProfile = Resolve-AlmVersionProfile -Ref ('a' * 40) -CallerTemplateVersion '15' -RequiredCapability 'gitlab'
        $gitLabCommitProfile.Supported | Should -BeTrue
        $gitLabCommitProfile.Capabilities | Should -Contain 'gitlab'
        $releasedGitLabCommitPins = @(Get-AlmSupportedVersionProfiles | Where-Object {
                [string]$_.TemplateVersion -eq '15' -and (Test-AlmVersionProfileCapability -ProfileId ([string]$_.ProfileId) -Capability 'gitlab')
            } | Sort-Object ReleaseVersion | Select-Object -First 1 | ForEach-Object { [string]$_.Label })
        (@($gitLabCommitProfile.PinOptions) -join ',') | Should -Be (@($releasedGitLabCommitPins) -join ',')
        $missingGitLabProfile = Resolve-AlmVersionProfile -Ref ('a' * 40) -CallerTemplateVersion '99' -RequiredCapability 'gitlab'
        $missingGitLabProfile.Supported | Should -BeFalse
        (Test-AlmSetupFeatureConfigured -Capability 'gitlab' -Configuration @{ provider = 'GitLab' }) | Should -BeTrue
        (Test-AlmSetupFeatureConfigured -Capability 'gitlab' -Configuration @{ provider = 'GitHub' }) | Should -BeFalse
        @(Get-AlmUnsupportedConfigKey -Config @{ provider = 'GitLab' } -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.58.2')).Key | Should -Contain 'provider'
        $templateConfig = Get-AlmConfigForSetup -ConfigPath (Join-Path $script:repoRoot 'copy-to-your-repo/alm-config.psd1')
        @(Get-AlmUnsupportedConfigKey -Config $templateConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.58.2')).Count | Should -Be 0
        $oldGitLabProfile = Resolve-AlmVersionProfile -Ref 'v1.58.2' -RequiredCapability 'gitlab'
        $oldGitLabProfile.Supported | Should -BeFalse
        $oldGitLabState = Resolve-AlmSetupVersionState -Ref 'v1.58.2' -RequiredCapability 'gitlab'
        $oldGitLabState.Supported | Should -BeFalse
        $mainGitLabState = Resolve-AlmSetupVersionState -Ref 'main' -RequiredCapability 'gitlab'
        $latestReleasedProfile = @(Get-AlmSupportedVersionProfiles | Sort-Object ReleaseVersion | Select-Object -Last 1)
        $expectedMainGitLabPins = @(if ($latestReleasedProfile.Count -gt 0 -and [string]$latestReleasedProfile[-1].TemplateVersion -eq (Get-AlmSharedTemplateVersion) -and (Test-AlmVersionProfileCapability -ProfileId ([string]$latestReleasedProfile[-1].ProfileId) -Capability 'gitlab')) { [string]$latestReleasedProfile[-1].Label })
        (@($mainGitLabState.PinOptions) -join ',') | Should -Be (@($expectedMainGitLabPins) -join ',')
        $preflight = Invoke-SetupVersionPreflight -Ref 'v1.58.2' -RequiredCapability 'gitlab' -NonInteractive
        $preflight.VersionState.Supported | Should -BeFalse
    }
}
