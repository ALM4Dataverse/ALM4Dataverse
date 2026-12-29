BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    $script:jobScript = Join-Path $script:repoRoot 'pipelines/scripts/gitlab-run-job.ps1'

    function Save-JobEnvironmentVariables {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Saves the complete set of job environment variables.')]
        param()
        $names = @(
            'ALM_GITLAB_JOB_SKIP_MAIN', 'GITLAB_PUSH_TOKEN', 'GITLAB_TOKEN', 'GL_TOKEN', 'GITLAB_PAT',
            'CI_JOB_TOKEN', 'CI_API_V4_URL', 'CI_SERVER_URL', 'CI_PROJECT_ID', 'CI_PROJECT_PATH', 'CI_PROJECT_DIR',
            'CI_PIPELINE_ID', 'CI_PIPELINE_IID', 'CI_PIPELINE_URL', 'CI_COMMIT_REF_NAME', 'CI_COMMIT_SHA',
            'CI_DEFAULT_BRANCH', 'ALM_DEFAULT_BRANCH', 'ALM_BRANCH', 'ALM_ENVIRONMENT', 'ALM_ENVIRONMENT_NAME',
            'ALM_BUILD_ID', 'ALM_COMMIT_MESSAGE', 'ALM_SHARED_REF', 'ALM_TIMING_SCOPE', 'DATAVERSE_URL',
            'AZURE_CLIENT_ID', 'AZURE_TENANT_ID', 'AZURE_CLIENT_SECRET'
        )
        $saved = @{}
        foreach ($name in $names) {
            $saved[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        return $saved
    }

    function Restore-JobEnvironmentVariables {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Restores the complete set of job environment variables.')]
        param([hashtable]$Saved)
        foreach ($name in $Saved.Keys) {
            if ($null -eq $Saved[$name]) { Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue }
            else { [Environment]::SetEnvironmentVariable($name, [string]$Saved[$name]) }
        }
    }

    function New-JobTestRepository {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an isolated temporary Git repository under Pester TestDrive.')]
        param([switch]$WithRemote)
        $path = Join-Path $TestDrive ("jobrepo-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $path -Force
        & git init --quiet $path
        & git -C $path config user.email 'fixture@example.invalid'
        & git -C $path config user.name 'Fixture'
        Set-Content -LiteralPath (Join-Path $path 'README.md') -Value 'base'
        & git -C $path add README.md
        & git -C $path commit --quiet -m 'Base'
        & git -C $path branch -M main
        if ($WithRemote) {
            $remote = Join-Path $TestDrive ("jobremote-" + [guid]::NewGuid().ToString('n'))
            & git init --bare --quiet $remote
            & git -C $path remote add origin $remote
        }
        return $path
    }

    function New-JobTestArtifactScripts {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates isolated temporary artifact script files under Pester TestDrive.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Creates the complete set of artifact script files for a fixture.')]
        param([string]$ArtifactsPath)
        $scripts = Join-Path $ArtifactsPath 'alm/pipelines/scripts'
        $null = New-Item -ItemType Directory -Path $scripts -Force
        foreach ($name in @('installdependencies.ps1', 'validate-deployment-inputs.ps1', 'connect-az.ps1', 'connect.ps1', 'deploy.ps1', 'analyze-environment.ps1', 'assert-environment-analysis-drift.ps1')) {
            Set-Content -LiteralPath (Join-Path $scripts $name) -Value 'param([string]$ArtifactsPath, [string]$ReportPath, [string]$ConfigRoot, [string]$EnvironmentUrl, [switch]$RequireServiceAccount, [string]$Operation)'
        }
    }

    $env:ALM_GITLAB_JOB_SKIP_MAIN = 'true'
    . $script:jobScript -Operation Build
    Remove-Item Env:\ALM_GITLAB_JOB_SKIP_MAIN -ErrorAction SilentlyContinue
}

Describe 'GitLab job helpers' {
    BeforeEach {
        $script:savedEnvironment = Save-JobEnvironmentVariables
        $env:CI_API_V4_URL = 'https://gitlab.example.com/api/v4'
        $env:CI_PROJECT_ID = 'acme/app'
    }
    AfterEach {
        Restore-JobEnvironmentVariables -Saved $script:savedEnvironment
    }

    It 'reads job tokens in precedence order' {
        $env:CI_JOB_TOKEN = ' job-token '
        Get-GitLabJobToken | Should -Be 'job-token'
        $env:GITLAB_PAT = 'pat'
        Get-GitLabJobToken | Should -Be 'pat'
        $env:GL_TOKEN = 'gl'
        Get-GitLabJobToken | Should -Be 'gl'
        $env:GITLAB_TOKEN = 'token'
        Get-GitLabJobToken | Should -Be 'token'
        $env:GITLAB_PUSH_TOKEN = 'push'
        Get-GitLabJobToken | Should -Be 'push'
        Get-GitLabJobGitUserName | Should -Be 'oauth2'
        $env:GITLAB_PUSH_TOKEN = $null
        $env:GITLAB_TOKEN = $null
        $env:GL_TOKEN = $null
        $env:GITLAB_PAT = $null
        Get-GitLabJobGitUserName | Should -Be 'gitlab-ci-token'
        $env:GITLAB_PAT = 'pat'
        Get-GitLabJobGitUserName | Should -Be 'oauth2'
    }

    It 'calls GitLab job API endpoints and handles not-found responses' {
        $env:GITLAB_TOKEN = 'private-token'
        Mock Invoke-AlmRestMethod { [pscustomobject]@{ id = 11; status = 'success' } }
        $response = Invoke-GitLabJobApi -Path '/pipelines/11'
        $response['id'] | Should -Be 11
        Should -Invoke Invoke-AlmRestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://gitlab.example.com/api/v4/projects/acme%2Fapp/pipelines/11' -and
            $Headers['Authorization'] -eq 'Bearer private-token' -and $Method -eq 'GET'
        }

        Mock Invoke-AlmRestMethod { 'raw-response' }
        Invoke-GitLabJobApi -Path 'jobs/9/trace' -RawText | Should -Be 'raw-response'

        Mock Invoke-AlmRestMethod { [pscustomobject]@{ id = 12 } }
        $created = Invoke-GitLabJobApi -Path 'pipeline?ref=main' -Method 'POST' -Body @{ variables = @(@{ key = 'A'; value = '1' }) }
        $created['id'] | Should -Be 12
        Should -Invoke Invoke-AlmRestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'POST' -and $Body -match '"variables"' -and $ContentType -eq 'application/json'
        }

        Mock Invoke-AlmRestMethod {
            throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Not found', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound))
        }
        Invoke-GitLabJobApi -Path 'releases/missing' -AllowNotFound | Should -BeNullOrEmpty
        Mock Invoke-AlmRestMethod { throw 'transport failure' }
        { Invoke-GitLabJobApi -Path 'projects/broken' } | Should -Throw '*GitLab API GET projects/broken failed with HTTP 0*'

        $env:GITLAB_TOKEN = $null
        $env:CI_JOB_TOKEN = 'job-token'
        Mock Invoke-AlmRestMethod { [pscustomobject]@{ ok = $true } }
        $null = Invoke-GitLabJobApi -Path 'user'
        Should -Invoke Invoke-AlmRestMethod -ParameterFilter { $Headers['JOB-TOKEN'] -eq 'job-token' }
        $env:GITLAB_PUSH_TOKEN = 'push-token'
        $null = Invoke-GitLabJobApi -Path 'user'
        Should -Invoke Invoke-AlmRestMethod -ParameterFilter { $Headers['Authorization'] -eq 'Bearer push-token' -and -not $Headers.ContainsKey('JOB-TOKEN') }
        $env:GITLAB_PUSH_TOKEN = $null
        $env:CI_JOB_TOKEN = $null
        { Invoke-GitLabJobApi -Path 'user' } | Should -Throw '*GitLab token is required*'
        $env:CI_PROJECT_ID = $null
        { Invoke-GitLabJobApi -Path 'user' } | Should -Throw '*CI_PROJECT_ID is required*'
    }

    It 'sets and replaces the host credential header in a job checkout' {
        $repo = Join-Path $TestDrive ("gitconfig-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path (Join-Path $repo '.git') -Force
        Set-Content -LiteralPath (Join-Path $repo '.git/config') -Value "[core]`n`trepositoryformatversion = 0`n[remote `"origin`"]`n`turl = https://gitlab-ci-token:job-token@gitlab.example.com/acme/app.git`n[credential]`n`thelper = manager"
        $env:CI_SERVER_URL = 'https://gitlab.example.com'
        $env:CI_PROJECT_PATH = 'acme/app'
        $env:GITLAB_TOKEN = 'token-1'
        Set-GitLabJobGitAuthentication -RepositoryPath $repo
        $content = Get-Content -LiteralPath (Join-Path $repo '.git/config') -Raw
        $content | Should -Match '\[http "https://gitlab\.example\.com/"\]'
        $content | Should -Match 'extraheader = AUTHORIZATION: basic'
        $content | Should -Match 'url = https://gitlab\.example\.com/acme/app\.git'
        $content | Should -Not -Match 'gitlab-ci-token'
        $content | Should -Match '(?m)^[ \t]*helper[ \t]*=\s*$'
        $content | Should -Not -Match 'helper = manager'
        $env:GITLAB_TOKEN = 'token-2'
        Set-GitLabJobGitAuthentication -RepositoryPath $repo
        $content = Get-Content -LiteralPath (Join-Path $repo '.git/config') -Raw
        @([regex]::Matches($content, 'extraheader = AUTHORIZATION: basic')).Count | Should -Be 1
        $env:GITLAB_TOKEN = $null
        Set-GitLabJobGitAuthentication -RepositoryPath $repo
        Set-GitLabJobGitAuthentication -RepositoryPath (Join-Path $TestDrive 'missing-git-dir')
    }

    It 'downloads and expands job artifact archives' {
        $env:GITLAB_TOKEN = 'token'
        $source = Join-Path $TestDrive ("zip-src-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $source -Force
        Set-Content -LiteralPath (Join-Path $source 'alm-config.psd1') -Value '@{ provider = ''GitLab'' }'
        Set-Content -LiteralPath (Join-Path $source 'build-version.json') -Value '{"version":"1.0.1-main","tag":"v1.0.1-main","branch":"main","sourceCommit":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}'
        Mock Invoke-WebRequest {
            Compress-Archive -Path (Join-Path $source '*') -DestinationPath $OutFile -Force
        }
        $destination = Join-Path $TestDrive ("zip-dst-" + [guid]::NewGuid().ToString('n'))
        Expand-GitLabArtifactZip -JobId '55' -Destination $destination
        Test-Path -LiteralPath (Join-Path $destination 'alm-config.psd1') | Should -BeTrue
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -like '*/projects/acme%2Fapp/jobs/55/artifacts' -and $Headers['Authorization'] -eq 'Bearer token' }

        $nestedSource = Join-Path $TestDrive ("zip-nested-" + [guid]::NewGuid().ToString('n'))
        $nestedArtifacts = Join-Path $nestedSource 'artifacts'
        $null = New-Item -ItemType Directory -Path (Join-Path $nestedArtifacts 'alm/pipelines/scripts') -Force
        Set-Content -LiteralPath (Join-Path $nestedArtifacts 'alm-config.psd1') -Value '@{ provider = ''GitLab'' }'
        Set-Content -LiteralPath (Join-Path $nestedArtifacts 'alm/pipelines/scripts/deploy.ps1') -Value '# deploy'
        Set-Content -LiteralPath (Join-Path $nestedSource 'alm4dataverse-summary.md') -Value '# Summary'
        $script:zipSource = $nestedSource
        Mock Invoke-WebRequest { Compress-Archive -Path (Join-Path $script:zipSource '*') -DestinationPath $OutFile -Force }
        $nestedDestination = Join-Path $TestDrive ("zip-nested-dst-" + [guid]::NewGuid().ToString('n'))
        Expand-GitLabArtifactZip -JobId '57' -Destination $nestedDestination
        Test-Path -LiteralPath (Join-Path $nestedDestination 'alm-config.psd1') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $nestedDestination 'alm/pipelines/scripts/deploy.ps1') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $nestedDestination 'artifacts') | Should -BeFalse

        $emptySource = Join-Path $TestDrive ("zip-empty-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $emptySource -Force
        Set-Content -LiteralPath (Join-Path $emptySource 'other.txt') -Value 'x'
        $script:zipSource = $emptySource
        Mock Invoke-WebRequest { Compress-Archive -Path (Join-Path $script:zipSource '*') -DestinationPath $OutFile -Force }
        $env:CI_JOB_TOKEN = 'job-token'
        $env:GITLAB_TOKEN = $null
        { Expand-GitLabArtifactZip -JobId '56' -Destination (Join-Path $TestDrive 'zip-missing') } | Should -Throw '*do not contain alm-config.psd1*'
        Should -Invoke Invoke-WebRequest -ParameterFilter { $Headers['JOB-TOKEN'] -eq 'job-token' }
    }

    It 'selects BUILD jobs and resolves branch or explicit pipeline artifacts' {
        Mock Invoke-GitLabJobApi {
            if ($Path -like 'pipelines/11/jobs*') {
                return @(
                    [pscustomobject]@{ id = 110; name = 'build'; status = 'success'; artifacts_file = @{ filename = 'artifacts.zip' } }
                    [pscustomobject]@{ id = 19360430727; name = 'build'; status = 'success'; artifacts_file = @{ filename = 'artifacts.zip' } }
                    [pscustomobject]@{ id = 111; name = 'deploy-test'; status = 'success'; artifacts_file = $null }
                )
            }
            if ($Path -like 'pipelines/11') { return [pscustomobject]@{ id = 11; status = 'success' } }
            if ($Path -like 'pipelines/12/jobs*') {
                return @([pscustomobject]@{ id = 120; name = 'build'; status = 'success'; artifacts_file = @{ filename = 'artifacts.zip' } })
            }
            if ($Path -like 'pipelines/12') { return [pscustomobject]@{ id = 12; status = 'failed' } }
            if ($Path -like 'pipelines/13/jobs*') {
                return @([pscustomobject]@{ id = 130; name = 'build-validation'; status = 'success'; artifacts_file = @{ filename = 'artifacts.zip' } })
            }
            if ($Path.StartsWith('pipelines?ref=')) {
                return @(
                    [pscustomobject]@{ id = 12; status = 'success' }
                    [pscustomobject]@{ id = 11; status = 'success' }
                )
            }
            return $null
        }
        Mock Expand-GitLabArtifactZip {
            $null = New-Item -ItemType Directory -Path $Destination -Force
            $metadata = if ($Destination -like '*branch*') { '{"version":"1.0.11-main","tag":"v1.0.11-main","branch":"main","sourceCommit":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}' } else { '{"version":"1.0.12-main","tag":"v1.0.12-main","branch":"main","sourceCommit":"cccccccccccccccccccccccccccccccccccccccc"}' }
            Set-Content -LiteralPath (Join-Path $Destination 'build-version.json') -Value $metadata
        }
        (Find-GitLabBuildJob -PipelineId '11').id | Should -Be 19360430727
        (Find-GitLabBuildJob -PipelineId '13').id | Should -Be 130
        $explicit = Resolve-GitLabBuildArtifact -Branch 'main' -PipelineId '11' -Destination (Join-Path $TestDrive 'artifact-explicit')
        $explicit.PipelineId | Should -Be '11'
        $explicit.JobId | Should -Be '19360430727'
        $explicit.Version | Should -Be '1.0.12-main'
        $discovered = Resolve-GitLabBuildArtifact -Branch 'main' -Destination (Join-Path $TestDrive 'artifact-branch')
        $discovered.PipelineId | Should -Be '12'
        $discovered.Version | Should -Be '1.0.11-main'
        { Resolve-GitLabBuildArtifact -Branch 'main' -PipelineId '404' -Destination (Join-Path $TestDrive 'artifact-missing') } | Should -Throw '*was not found*'
        { Resolve-GitLabBuildArtifact -Branch 'main' -PipelineId '12' -Destination (Join-Path $TestDrive 'artifact-failed') } | Should -Throw '*not successful*'
        Mock Invoke-GitLabJobApi { @() }
        { Resolve-GitLabBuildArtifact -Branch 'none' -Destination (Join-Path $TestDrive 'artifact-none') } | Should -Throw '*No successful BUILD pipeline*'
    }

    It 'resolves deployment pointer and build validation baselines' {
        Mock Invoke-GitLabJobApi {
            if ($Path -like 'repository/tags/deployed%2FTEST') {
                return [pscustomobject]@{ name = 'deployed/TEST'; message = "Build: 1.0.1-main`nBUILD run: 11`nRelease tag: v1.0.1-main" }
            }
            if ($Path -like 'releases/v1.0.1-main') {
                return [pscustomobject]@{ tag_name = 'v1.0.1-main'; description = "Build: 1.0.1-main`nBUILD run: [11](https://gitlab.example.com/acme/app/-/pipelines/11)`nRelease tag: v1.0.1-main" }
            }
            if ($Path -like 'releases/bad-release') {
                return [pscustomobject]@{ tag_name = 'bad-release'; description = 'no metadata' }
            }
            return $null
        }
        Mock Resolve-GitLabBuildArtifact {
            $null = New-Item -ItemType Directory -Path $Destination -Force
            return [pscustomobject]@{ PipelineId = $PipelineId; JobId = '110'; Version = '1.0.1-main'; Tag = 'v1.0.1-main'; Branch = 'main'; SourceCommit = ('a' * 40) }
        }
        Get-GitLabDeploymentPointerTagName -Environment 'Test Env' | Should -Be 'deployed/Test-Env'
        Get-GitLabDeploymentPointerTagName -Environment 'TEST' | Should -Be 'deployed/TEST'
        $existing = Resolve-GitLabBaselineArtifact -Environment 'TEST' -Destination (Join-Path $TestDrive 'baseline-test')
        $existing.State | Should -Be 'Available'
        $existing.BuildId | Should -Be '11'
        $existing.Tag | Should -Be 'v1.0.1-main'
        $missing = Resolve-GitLabBaselineArtifact -Environment 'PROD' -Destination (Join-Path $TestDrive 'baseline-prod')
        $missing.State | Should -Be 'NoDeploymentRecorded'

        Mock Invoke-GitLabJobApi { [pscustomobject]@{ name = 'deployed/BAD'; message = 'no BUILD run' } }
        { Resolve-GitLabBaselineArtifact -Environment 'BAD' -Destination (Join-Path $TestDrive 'baseline-bad') } | Should -Throw '*no resolvable BUILD pipeline*'

        Mock Resolve-GitLabBaselineArtifact { [pscustomobject]@{ State = 'Available'; BuildId = '11'; JobId = '110'; Tag = 'v1.0.1-main'; SourceCommit = ('a' * 40) } }
        $numeric = Resolve-GitLabBuildValidationBaseline -Selector '11' -BranchName 'main' -Destination (Join-Path $TestDrive 'validate-numeric')
        $numeric.BuildId | Should -Be '11'
        $fromEnvironment = Resolve-GitLabBuildValidationBaseline -Selector '@TEST' -BranchName 'main' -Destination (Join-Path $TestDrive 'validate-env')
        $fromEnvironment.BuildId | Should -Be '11'
        Mock Resolve-GitLabBaselineArtifact { [pscustomobject]@{ State = 'NoDeploymentRecorded'; BuildId = ''; Tag = ''; SourceCommit = '' } }
        Resolve-GitLabBuildValidationBaseline -Selector '@PROD' -BranchName 'main' -Destination (Join-Path $TestDrive 'validate-missing') | Should -BeNullOrEmpty
        Resolve-GitLabBuildValidationBaseline -Selector '' -BranchName 'main' -Destination (Join-Path $TestDrive 'validate-blank') | Should -BeNullOrEmpty
        { Resolve-GitLabBuildValidationBaseline -Selector '@../bad' -BranchName 'main' -Destination (Join-Path $TestDrive 'validate-invalid') } | Should -Throw '*Invalid BUILD validation baseline*'

        Mock Invoke-GitLabJobApi {
            if ($Path -like 'releases/v1.0.1-main') { return [pscustomobject]@{ tag_name = 'v1.0.1-main'; description = "BUILD run: [11](https://example)" } }
            if ($Path -like 'releases/bad-release') { return [pscustomobject]@{ tag_name = 'bad-release'; description = 'no metadata' } }
            return $null
        }
        $release = Resolve-GitLabBuildValidationBaseline -Selector 'v1.0.1-main' -BranchName 'main' -Destination (Join-Path $TestDrive 'validate-release')
        $release.BuildId | Should -Be '11'
        { Resolve-GitLabBuildValidationBaseline -Selector 'missing-release' -BranchName 'main' -Destination (Join-Path $TestDrive 'validate-missing-release') } | Should -Throw '*was not found*'
        { Resolve-GitLabBuildValidationBaseline -Selector 'bad-release' -BranchName 'main' -Destination (Join-Path $TestDrive 'validate-bad-release') } | Should -Throw '*does not contain complete*'
    }

    It 'detects infrastructure dependencies and restores candidate dependencies' {
        $root = Join-Path $TestDrive ("infra-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $root -Force
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value '@{ modules = @() }'
        Test-GitLabArtifactHasInfrastructureDependency -BuildArtifactsPath $root | Should -BeFalse
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value '@{ modules = @(@{ type = ''bicep''; path = ''main.bicep'' }) }'
        Test-GitLabArtifactHasInfrastructureDependency -BuildArtifactsPath $root | Should -BeTrue
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value '@{ fabric = @{ workspaces = @(@{ name = ''WS'' }) } }'
        Test-GitLabArtifactHasInfrastructureDependency -BuildArtifactsPath $root | Should -BeTrue
        $defaultsDir = Join-Path $root 'alm'
        $null = New-Item -ItemType Directory -Path $defaultsDir -Force
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value '@{ }'
        Set-Content -LiteralPath (Join-Path $defaultsDir 'alm-config-defaults.psd1') -Value '@{ modules = @(@{ type = ''bicep'' }) }'
        Test-GitLabArtifactHasInfrastructureDependency -BuildArtifactsPath $root | Should -BeTrue

        Mock Invoke-GitLabScriptFile { }
        $originalLocation = (Get-Location).Path
        Restore-GitLabBuildInfrastructureDependency -BuildArtifactsPath $root
        (Get-Location).Path | Should -Be $originalLocation
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*installdependencies.ps1' -and $Arguments.InfrastructureOnly }
    }

    It 'invokes baseline and candidate deploy scripts and restores timing scope' {
        $withOperation = Join-Path $TestDrive 'with-operation.ps1'
        Set-Content -LiteralPath $withOperation -Value 'param([string]$ArtifactsPath, [string]$Operation)'
        $withoutOperation = Join-Path $TestDrive 'without-operation.ps1'
        Set-Content -LiteralPath $withoutOperation -Value 'param([string]$ArtifactsPath)'
        Mock Invoke-GitLabScriptFile { }
        $env:ALM_TIMING_SCOPE = 'original'
        Invoke-GitLabArtifactDeployScript -ScriptPath $withOperation -ArtifactsPath '/artifacts' -Operation 'BUILD_VALIDATION' -TimingScope 'Candidate'
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Arguments.ArtifactsPath -eq '/artifacts' -and $Arguments.Operation -eq 'BUILD_VALIDATION' }
        Invoke-GitLabArtifactDeployScript -ScriptPath $withoutOperation -ArtifactsPath '/artifacts' -Operation 'BUILD_VALIDATION'
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -eq $withoutOperation -and $Arguments.ArtifactsPath -eq '/artifacts' -and -not $Arguments.ContainsKey('Operation') }
        $env:ALM_TIMING_SCOPE | Should -Be 'original'
        { Invoke-GitLabArtifactDeployScript -ScriptPath (Join-Path $TestDrive 'missing-deploy.ps1') -ArtifactsPath '/artifacts' -Operation 'DEPLOY' } | Should -Throw '*does not contain deploy script*'
    }

    It 'runs BUILD validation for candidate only, missing pointer and baseline cases' {
        $candidate = Join-Path $TestDrive ("candidate-" + [guid]::NewGuid().ToString('n'))
        $baseline = Join-Path $TestDrive ("baseline-" + [guid]::NewGuid().ToString('n'))
        $script:testBaselineDirectory = $baseline
        New-JobTestArtifactScripts -ArtifactsPath $candidate
        New-JobTestArtifactScripts -ArtifactsPath $baseline
        Mock Initialize-AlmGitLabFederatedTokenFile { }
        Mock Resolve-AlmEnvironmentValues { }
        Mock Connect-GitLabJobEnvironment { }
        Mock Test-GitLabArtifactHasInfrastructureDependency { $false }
        Mock Invoke-GitLabArtifactDeployScript { }
        Mock Write-Host { }
        Mock Write-AlmCiWarning { }

        $validation = [pscustomobject]@{ Enabled = $true; EnvironmentName = 'Build-main'; BaselineRelease = '' }
        Invoke-GitLabBuildValidation -ConfigRoot $candidate -SourceDirectory $candidate -ArtifactsPath $candidate -BuildValidation $validation -BranchName 'main'
        Should -Invoke Invoke-GitLabArtifactDeployScript -Times 1 -Exactly -ParameterFilter { $ArtifactsPath -eq $candidate -and $Operation -eq 'BUILD_VALIDATION' }

        Mock Invoke-GitLabArtifactDeployScript { }
        $validation.BaselineRelease = '@TEST'
        Mock Resolve-GitLabBuildValidationBaseline { $null }
        Invoke-GitLabBuildValidation -ConfigRoot $candidate -SourceDirectory $candidate -ArtifactsPath $candidate -BuildValidation $validation -BranchName 'main'
        Should -Invoke Write-AlmCiWarning -Times 1 -Exactly -ParameterFilter { $Message -like '*No successful deployment pointer*' }

        Mock Invoke-GitLabArtifactDeployScript { }
        Mock Resolve-GitLabBuildValidationBaseline { [pscustomobject]@{ BuildId = '11'; Directory = $script:testBaselineDirectory; ReleaseTag = 'v1.0.1-main' } }
        Mock Test-GitLabArtifactHasInfrastructureDependency { $true }
        Mock Restore-GitLabBuildInfrastructureDependency { }
        Invoke-GitLabBuildValidation -ConfigRoot $candidate -SourceDirectory $candidate -ArtifactsPath $candidate -BuildValidation $validation -BranchName 'main'
        Should -Invoke Invoke-GitLabArtifactDeployScript -Times 4 -Exactly
        Should -Invoke Invoke-GitLabArtifactDeployScript -Times 1 -Exactly -ParameterFilter { $TimingScope -eq 'Build validation (baseline)' }
        Should -Invoke Restore-GitLabBuildInfrastructureDependency -Times 1 -Exactly -ParameterFilter { $BuildArtifactsPath -eq $candidate }

        Mock Invoke-GitLabBuildValidation {
            [pscustomobject]@{ Enabled = $false; EnvironmentName = ''; BaselineRelease = '' }
        }
        $disabled = [pscustomobject]@{ Enabled = $false; EnvironmentName = ''; BaselineRelease = '' }
        Invoke-GitLabBuildValidation -ConfigRoot $candidate -SourceDirectory $candidate -ArtifactsPath $candidate -BuildValidation $disabled -BranchName 'main'
    }

    It 'creates tags and releases through the API' {
        Mock Invoke-GitLabJobApi {
            if ($Path -like 'repository/tags/*') { return [pscustomobject]@{ name = 'existing' } }
            return [pscustomobject]@{ id = 1 }
        }
        $null = New-GitLabTag -TagName 'v1.0.1-main' -Ref 'abc' -Message 'Release'
        Should -Invoke Invoke-GitLabJobApi -ParameterFilter { $Method -eq 'DELETE' -and $Path -like 'repository/tags/*' }
        Should -Invoke Invoke-GitLabJobApi -ParameterFilter { $Method -eq 'POST' -and $Body.tag_name -eq 'v1.0.1-main' -and $Body.ref -eq 'abc' -and $Body.message -eq 'Release' }
        Mock Invoke-GitLabJobApi { return $null }
        $null = New-GitLabTag -TagName 'v1.0.2-main' -Ref 'def'
        Should -Invoke Invoke-GitLabJobApi -ParameterFilter { $Method -eq 'POST' -and $Body.tag_name -eq 'v1.0.2-main' -and -not $Body.ContainsKey('message') }

        Mock Invoke-GitLabJobApi { [pscustomobject]@{ name = 'existing-release' } }
        $null = New-GitLabRelease -TagName 'v1.0.1-main' -Name '1.0.1-main' -Description 'Desc'
        Should -Invoke Invoke-GitLabJobApi -ParameterFilter { $Method -eq 'PUT' -and $Body.name -eq '1.0.1-main' -and -not $Body.ContainsKey('tag_name') }
        Mock Invoke-GitLabJobApi { return $null }
        $null = New-GitLabRelease -TagName 'v1.0.2-main' -Name '1.0.2-main' -Description 'Desc'
        Should -Invoke Invoke-GitLabJobApi -ParameterFilter { $Method -eq 'POST' -and $Body.tag_name -eq 'v1.0.2-main' }
    }

    It 'connects the job environment with validation and Dataverse sign-in' {
        $repo = Join-Path $TestDrive ("connect-job-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $repo -Force
        Mock Initialize-AlmGitLabFederatedTokenFile { '/tmp/token' }
        Mock Resolve-AlmEnvironmentValues { }
        Mock Get-AlmConfig { @{ requiresDataverse = $true } }
        Mock Test-AlmRequiresDataverse { $true }
        Mock Invoke-GitLabScriptFile { }
        $env:DATAVERSE_URL = 'https://env.example.invalid'
        $env:AZURE_CLIENT_ID = 'app-id'
        $env:AZURE_TENANT_ID = 'tenant-id'
        $env:AZURE_CLIENT_SECRET = 'secret'
        Connect-GitLabJobEnvironment -ConfigRoot $repo -Environment 'TEST' -SourceDirectory $repo -RequireServiceAccount
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*validate-deployment-inputs.ps1' -and $Arguments.RequireServiceAccount }
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*connect-az.ps1' }
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*connect.ps1' -and $Arguments.Url -eq 'https://env.example.invalid' }

        Mock Invoke-GitLabScriptFile { }
        $env:DATAVERSE_URL = $null
        Mock Test-AlmRequiresDataverse { $true }
        { Connect-GitLabJobEnvironment -ConfigRoot $repo -Environment 'TEST' -SourceDirectory $repo } | Should -Throw '*DATAVERSE_URL is required*'
        Mock Test-AlmRequiresDataverse { $false }
        Connect-GitLabJobEnvironment -ConfigRoot $repo -Environment '' -SourceDirectory $repo
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*connect.ps1' }
    }

    It 'writes operation summaries through the CI helper' {
        Mock Write-AlmCiOperationSummary { }
        Write-GitLabOperationSummary -OperationName 'BUILD' -Status 'Succeeded' -Fields @{ Version = '1.0.1-main' } -Notes @('Note')
        Should -Invoke Write-AlmCiOperationSummary -Times 1 -Exactly -ParameterFilter { $Operation -eq 'BUILD' -and $Status -eq 'Succeeded' -and $Fields.Version -eq '1.0.1-main' -and $Notes -contains 'Note' }
    }
}

Describe 'GitLab job operations' {
    BeforeEach {
        $script:savedEnvironment = Save-JobEnvironmentVariables
        $script:summaryCalls = [System.Collections.Generic.List[object]]::new()
        $script:scriptCalls = [System.Collections.Generic.List[object]]::new()
        $script:warnings = [System.Collections.Generic.List[string]]::new()
        Mock Initialize-AlmGitLabFederatedTokenFile { }
        Mock Resolve-AlmEnvironmentValues { }
        Mock Get-AlmConfig { @{ requiresDataverse = $false } }
        Mock Test-AlmRequiresDataverse { $false }
        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
        }
        Mock Write-GitLabOperationSummary {
            param($OperationName, $Status, $Fields, $Notes)
            $script:summaryCalls.Add([pscustomobject]@{ Operation = $OperationName; Status = $Status; Fields = $Fields; Notes = $Notes })
        }
        Mock Write-AlmCiWarning { param($Message) $script:warnings.Add([string]$Message) }
        Mock Write-AlmCiError { param($Message) $script:warnings.Add("ERROR: $Message") }
        Mock Write-Host { }
    }
    AfterEach {
        Restore-JobEnvironmentVariables -Saved $script:savedEnvironment
    }

    It 'exports changes, excludes the shared runtime clone and lets the push start BUILD' {
        $repo = New-JobTestRepository -WithRemote
        $script:exportTestRepo = $repo
        $null = New-Item -ItemType Directory -Path (Join-Path $repo 'solutions'), (Join-Path $repo 'alm') -Force
        Set-Content -LiteralPath (Join-Path $repo 'solutions/change.txt') -Value 'exported'
        Set-Content -LiteralPath (Join-Path $repo 'alm/shared.txt') -Value 'shared runtime'
        Mock Get-AlmConfig { @{ requiresDataverse = $true } }
        Mock Test-AlmRequiresDataverse { $true }
        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
            if ($Path -like '*export.ps1') {
                $logs = Join-Path $Arguments.ArtifactStagingDirectory 'export-logs'
                $null = New-Item -ItemType Directory -Path $logs -Force
                Set-Content -LiteralPath (Join-Path $logs 'export.log') -Value 'log'
            }
        }
        Mock Set-GitLabJobGitAuthentication { }
        $env:DATAVERSE_URL = 'https://env.example.invalid'
        $env:CI_PIPELINE_ID = '7'
        $env:CI_PIPELINE_URL = 'https://gitlab.example.com/acme/app/-/pipelines/7'
        $env:GITLAB_TOKEN = 'token'
        Invoke-GitLabJobOperation -Operation Export -SourceDirectory $repo -BranchName 'main' -DefaultBranchName 'main' -CommitMessage 'Export now'
        $summary = $script:summaryCalls[-1]
        $summary.Operation | Should -Be 'EXPORT'
        $summary.Status | Should -Be 'Succeeded'
        $summary.Fields.Result | Should -Match 'Committed and pushed'
        Test-Path -LiteralPath (Join-Path $repo 'export-logs/export.log') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $repo 'solutions/change.txt') | Should -BeTrue

        $remote = (& git -C $repo remote get-url origin).Trim()
        (& git -C $remote rev-parse refs/heads/main).Trim() | Should -Match '^[0-9a-f]{40}$'
        $tracked = @(& git -C $remote ls-tree -r --name-only refs/heads/main)
        $tracked | Should -Contain 'solutions/change.txt'
        $tracked | Should -Not -Contain 'alm/shared.txt'
        $tracked | Should -Not -Contain 'alm'

        $script:summaryCalls.Clear()
        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
        }
        Mock Set-GitLabJobGitAuthentication { }
        Invoke-GitLabJobOperation -Operation Export -SourceDirectory $repo -BranchName 'main' -DefaultBranchName 'main'
        $script:summaryCalls[-1].Fields.Result | Should -Be 'No source changes were exported.'
    }

    It 'builds artifacts and publishes the tag and release' {
        $source = Join-Path $TestDrive ("build-src-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $source -Force
        $artifacts = Join-Path $source 'artifacts'
        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
            if ($Path -like '*build.ps1') { $null = New-Item -ItemType Directory -Path $Arguments.ArtifactStagingDirectory -Force }
        }
        Mock Resolve-AlmBuildVersion { [pscustomobject]@{ Version = '1.0.3-main'; TagName = 'v1.0.3-main'; BranchName = 'main'; Provider = 'gitlab'; RunNumber = '3' } }
        Mock Write-AlmBuildVersionInfo { }
        Mock Get-AlmBuildValidationConfiguration { [pscustomobject]@{ Enabled = $false; EnvironmentName = ''; BaselineRelease = '' } }
        Mock New-GitLabTag { @{ name = 'v1.0.3-main' } }
        Mock New-GitLabRelease { @{ _links = @{ self = 'https://gitlab.example.com/acme/app/-/releases/v1.0.3-main' } } }
        $env:CI_PIPELINE_ID = '7'
        $env:CI_PIPELINE_IID = '4'
        $env:CI_COMMIT_SHA = ('a' * 40)
        $env:CI_PIPELINE_URL = 'https://gitlab.example.com/acme/app/-/pipelines/7'
        Invoke-GitLabJobOperation -Operation Build -SourceDirectory $source -ArtifactsPath $artifacts -BranchName 'main'
        $script:summaryCalls[-1].Operation | Should -Be 'BUILD'
        $script:summaryCalls[-1].Fields.Version | Should -Be '1.0.3-main'
        Should -Invoke New-GitLabTag -Times 1 -Exactly -ParameterFilter { $TagName -eq 'v1.0.3-main' -and $Ref -eq ('a' * 40) -and $Message -eq 'ALM4Dataverse BUILD 1.0.3-main' }
        Should -Invoke New-GitLabRelease -Times 1 -Exactly -ParameterFilter { $Name -eq '1.0.3-main' }
        Should -Invoke Write-AlmBuildVersionInfo -Times 1 -Exactly

        $script:summaryCalls.Clear()
        $script:scriptCalls.Clear()
        Mock Connect-GitLabJobEnvironment { }
        Mock Get-AlmBuildValidationConfiguration { [pscustomobject]@{ Enabled = $true; EnvironmentName = 'Build-main'; BaselineRelease = '@TEST' } }
        Mock Invoke-GitLabBuildValidation { $script:scriptCalls.Add([pscustomobject]@{ Path = 'validation'; Arguments = @{} }) }
        Mock New-GitLabTag { throw 'tag failure' }
        $script:warnings.Clear()
        $artifacts2 = Join-Path $source 'artifacts2'
        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
            if ($Path -like '*build.ps1') { $null = New-Item -ItemType Directory -Path $Arguments.ArtifactStagingDirectory -Force }
        }
        Invoke-GitLabJobOperation -Operation Build -SourceDirectory $source -ArtifactsPath $artifacts2 -BranchName 'main' -EnvironmentName 'Build-main'
        Should -Invoke Invoke-GitLabBuildValidation -Times 1 -Exactly -ParameterFilter { $BranchName -eq 'main' -and $BuildValidation.EnvironmentName -eq 'Build-main' }
        $script:warnings | Should -Contain 'BUILD artifacts were created, but publishing the GitLab tag or release failed: tag failure'
        Should -Invoke Connect-GitLabJobEnvironment -Times 1 -Exactly -ParameterFilter { $Environment -eq 'Build-main' }
        Should -Invoke Resolve-AlmEnvironmentValues -Times 1 -Exactly -ParameterFilter { $EnvironmentName -eq 'Build-main' }

        $blocked = Join-Path $source 'blocked-artifacts'
        $null = New-Item -ItemType Directory -Path $blocked -Force
        Set-Content -LiteralPath (Join-Path $blocked 'existing.txt') -Value 'x'
        { Invoke-GitLabJobOperation -Operation Build -SourceDirectory $source -ArtifactsPath $blocked -BranchName 'main' } | Should -Throw '*BUILD staging directory is not empty*'
        @($script:warnings | Where-Object { $_ -like 'ERROR: BUILD staging directory is not empty*' }).Count | Should -BeGreaterThan 0
    }

    It 'deploys artifacts and records the deployment pointer tag' {
        $source = Join-Path $TestDrive ("deploy-src-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $source -Force
        $artifacts = Join-Path $source 'artifacts'
        New-JobTestArtifactScripts -ArtifactsPath $artifacts
        Mock Resolve-GitLabBuildArtifact {
            [pscustomobject]@{ PipelineId = '11'; JobId = '110'; Version = '1.0.1-main'; Tag = 'v1.0.1-main'; Branch = 'main'; SourceCommit = ('a' * 40) }
        }
        Mock Resolve-GitLabBaselineArtifact {
            [pscustomobject]@{ State = 'Available'; BuildId = '10'; JobId = '100'; Tag = 'v1.0.0-main'; SourceCommit = ('b' * 40) }
        }
        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
        }
        Mock New-GitLabTag { }
        $env:DATAVERSE_URL = 'https://env.example.invalid'
        $env:AZURE_CLIENT_ID = 'app-id'
        $env:AZURE_TENANT_ID = 'tenant-id'
        $env:AZURE_CLIENT_SECRET = 'secret'
        Invoke-GitLabJobOperation -Operation Deploy -SourceDirectory $source -BranchName 'main' -EnvironmentName 'TEST'
        $script:summaryCalls[-1].Operation | Should -Be 'DEPLOY'
        $script:summaryCalls[-1].Fields.Baseline | Should -Be '10'
        Should -Invoke Resolve-GitLabBaselineArtifact -ParameterFilter { $MetadataOnly }
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*deploy.ps1' -and $Arguments.Operation -eq 'DEPLOY' -and $Arguments.ArtifactsPath -eq $artifacts }
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*validate-deployment-inputs.ps1' -and $Arguments.RequireServiceAccount }
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*connect-az.ps1' }
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*connect.ps1' }
        Should -Invoke New-GitLabTag -Times 1 -Exactly -ParameterFilter {
            $TagName -eq 'deployed/TEST' -and $Ref -eq ('a' * 40) -and $Message -match 'BUILD run: 11' -and $Message -match 'Release tag: v1.0.1-main'
        }
        Invoke-GitLabJobOperation -Operation Deploy -SourceDirectory $source -BranchName 'main' -EnvironmentName 'Test Env'
        Should -Invoke New-GitLabTag -Times 1 -Exactly -ParameterFilter { $TagName -eq 'deployed/Test-Env' }

        Mock Resolve-GitLabBaselineArtifact { [pscustomobject]@{ State = 'NoDeploymentRecorded'; BuildId = ''; JobId = ''; Tag = ''; SourceCommit = '' } }
        Mock Invoke-GitLabScriptFile { }
        Invoke-GitLabJobOperation -Operation Deploy -SourceDirectory $source -BranchName 'main' -EnvironmentName 'TEST'
        $script:summaryCalls[-1].Fields.Baseline | Should -Be 'No deployment recorded'

        Mock Resolve-GitLabBaselineArtifact { throw 'deployment pointer metadata is unreadable' }
        Mock Invoke-GitLabScriptFile { }
        $script:warnings.Clear()
        Invoke-GitLabJobOperation -Operation Deploy -SourceDirectory $source -BranchName 'main' -EnvironmentName 'TEST'
        $script:summaryCalls[-1].Fields.Baseline | Should -Be 'Previous pointer unavailable'
        ($script:warnings -join ' ') | Should -Match 'Could not read the previous deployment pointer'

        { Invoke-GitLabJobOperation -Operation Deploy -SourceDirectory $source -BranchName 'main' -EnvironmentName '' } | Should -Throw '*DEPLOY requires an environment name*'
        $script:warnings | Should -Contain 'ERROR: DEPLOY requires an environment name.'
    }

    It 'imports changes and copies Playwright report folders' {
        $source = Join-Path $TestDrive ("import-src-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $source -Force
        Mock Connect-GitLabJobEnvironment { }
        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
            if ($Path -like '*import.ps1') {
                foreach ($folder in @('playwright-report', 'playwright-results')) {
                    $dir = Join-Path $Arguments.ArtifactStagingDirectory $folder
                    $null = New-Item -ItemType Directory -Path $dir -Force
                    Set-Content -LiteralPath (Join-Path $dir 'result.txt') -Value $folder
                }
            }
        }
        $existing = Join-Path $source 'playwright-report'
        $null = New-Item -ItemType Directory -Path $existing -Force
        Set-Content -LiteralPath (Join-Path $existing 'old.txt') -Value 'old'
        Invoke-GitLabJobOperation -Operation Import -SourceDirectory $source -BranchName 'main'
        $script:summaryCalls[-1].Operation | Should -Be 'IMPORT'
        $script:summaryCalls[-1].Fields.Environment | Should -Be 'Dev-main'
        Test-Path -LiteralPath (Join-Path $source 'playwright-report/result.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $source 'playwright-report/old.txt') | Should -BeFalse
        Should -Invoke Connect-GitLabJobEnvironment -Times 1 -Exactly -ParameterFilter { $Environment -eq 'Dev-main' -and $RequireServiceAccount }
    }

    It 'compares environments and writes report summaries and gates' {
        $source = Join-Path $TestDrive ("compare-src-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $source -Force
        $artifacts = Join-Path $source 'artifacts'
        New-JobTestArtifactScripts -ArtifactsPath $artifacts
        Mock Resolve-GitLabBuildArtifact {
            [pscustomobject]@{ PipelineId = '11'; JobId = '110'; Version = '1.0.1-main'; Tag = 'v1.0.1-main'; Branch = 'main'; SourceCommit = ('a' * 40) }
        }
        Mock Resolve-GitLabBaselineArtifact {
            [pscustomobject]@{ State = 'NoDeploymentRecorded'; BuildId = ''; JobId = ''; Tag = ''; SourceCommit = '' }
        }
        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
            if ($Path -like '*analyze-environment.ps1') {
                Set-Content -LiteralPath $Arguments.ReportPath -Value '{"status":"ok"}'
                Set-Content -LiteralPath ([System.IO.Path]::ChangeExtension($Arguments.ReportPath, '.md')) -Value '# Report'
            }
        }
        Mock Write-AlmCiSummaryFile { }
        $env:DATAVERSE_URL = 'https://env.example.invalid'
        Mock Get-AlmConfig { @{ requiresDataverse = $true } }
        Mock Test-AlmRequiresDataverse { $true }
        Invoke-GitLabJobOperation -Operation Compare -SourceDirectory $source -BranchName 'main' -EnvironmentName 'TEST' -BuildId '11'
        $script:summaryCalls[-1].Operation | Should -Be 'COMPARE'
        $script:summaryCalls[-1].Fields.Baseline | Should -Be 'No deployment recorded'
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*analyze-environment.ps1' -and $Arguments.CandidateBuildId -eq '11' -and $Arguments.BaselineState -eq 'NoDeploymentRecorded' -and -not $Arguments.ContainsKey('BaselineArtifactsPath') }
        Should -Invoke Write-AlmCiSummaryFile -Times 1 -Exactly
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*assert-environment-analysis-drift.ps1' }

        Mock Resolve-GitLabBaselineArtifact {
            [pscustomobject]@{ State = 'Available'; BuildId = '10'; JobId = '100'; Tag = 'v1.0.0-main'; SourceCommit = ('b' * 40) }
        }
        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
            if ($Path -like '*analyze-environment.ps1') {
                Set-Content -LiteralPath $Arguments.ReportPath -Value '{"status":"ok"}'
            }
        }
        Mock Write-AlmCiSummaryFile { }
        Invoke-GitLabJobOperation -Operation Compare -SourceDirectory $source -BranchName 'main' -EnvironmentName 'TEST' -BuildId '11'
        $script:summaryCalls[-1].Fields.Baseline | Should -Be '10'
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*analyze-environment.ps1' -and $Arguments.BaselineArtifactsPath -eq (Join-Path $source 'baseline') }
        { Invoke-GitLabJobOperation -Operation Compare -SourceDirectory $source -BranchName 'main' -EnvironmentName '' } | Should -Throw '*COMPARE requires an environment name*'
    }

    It 'runs Playwright tests, applies configuration and handles defaults' {
        $source = Join-Path $TestDrive ("test-src-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $source -Force
        Mock Connect-GitLabJobEnvironment { }
        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
        }
        $env:DATAVERSE_URL = 'https://env.example.invalid'
        $env:CI_COMMIT_REF_NAME = 'main'
        $env:ALM_BRANCH = 'release'
        $env:ALM_DEFAULT_BRANCH = 'trunk'
        $env:ALM_ENVIRONMENT = 'QA'
        $env:ALM_BUILD_ID = '33'
        $env:ALM_COMMIT_MESSAGE = 'Environment commit'
        Invoke-GitLabJobOperation -Operation Test -SourceDirectory $source -TestFilter 'smoke'
        $script:summaryCalls[-1].Operation | Should -Be 'TEST'
        $script:summaryCalls[-1].Fields.Environment | Should -Be 'QA'
        $script:summaryCalls[-1].Fields.Branch | Should -Be 'release'
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter { $Path -like '*run-playwright-tests.ps1' -and $Arguments.EnvironmentName -eq 'QA' -and $Arguments.TestFilter -eq 'smoke' -and $Arguments.BaseUrl -eq 'https://env.example.invalid' }

        $script:summaryCalls.Clear()
        $script:scriptCalls.Clear()
        $env:CI_PROJECT_PATH = 'acme/app'
        $env:ALM_SHARED_REF = 'main'
        $env:GITLAB_TOKEN = 'token'
        $env:ALM_BRANCH = $null
        $env:ALM_ENVIRONMENT = $null
        Invoke-GitLabJobOperation -Operation Test -SourceDirectory $source
        $script:summaryCalls[-1].Fields.Environment | Should -Be 'Dev-main'

        Mock Invoke-GitLabScriptFile {
            $script:scriptCalls.Add([pscustomobject]@{ Path = $Path; Arguments = $Arguments })
        }
        Invoke-GitLabJobOperation -Operation ApplyConfig -SourceDirectory $source
        $script:summaryCalls[-1].Operation | Should -Be 'APPLY-CONFIG'
        $script:summaryCalls[-1].Fields.Project | Should -Be 'acme/app'
        Should -Invoke Invoke-GitLabScriptFile -Times 1 -Exactly -ParameterFilter {
            $Path -like '*setup-gitlab.ps1' -and $Arguments.ApplyConfig -and $Arguments.RepositoryFullName -eq 'acme/app' -and $Arguments.AccessToken -eq 'token' -and $Arguments.ALM4DataverseRef -eq 'main' -and $Arguments.Commit
        }
    }

    It 'rejects outdated shared template versions before running an operation' {
        $source = Join-Path $TestDrive ("outdated-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $source -Force
        { Invoke-GitLabJobOperation -Operation Build -SourceDirectory $source -SharedTemplateVersion '0' } | Should -Throw '*ALM4D_OUTDATED_WORKFLOW*'
    }
}
