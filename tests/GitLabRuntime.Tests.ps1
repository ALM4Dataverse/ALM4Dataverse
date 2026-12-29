BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/ci-output.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/environment-values.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/deployment-assurance.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/configuration-diagnostics.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/static-analysis.ps1')
    . (Join-Path $script:repoRoot 'setup/common/version-profiles.ps1')

    function Connect-PnPOnline {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param(
            [string]$Url,
            [string]$ClientId,
            [string]$Tenant,
            [switch]$FederatedIdentity,
            [switch]$AzureADWorkloadIdentity
        )
    }

    function Save-TestEnvironmentVariables {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Saves the complete set of test environment variables.')]
        param()
        $names = @(
            'GITHUB_ACTIONS', 'TF_BUILD', 'GITLAB_CI', 'ALM_CI_DEBUG', 'CI_DEBUG_TRACE', 'GITLAB_ENV',
            'GITLAB_STEP_SUMMARY', 'CI_PROJECT_DIR', 'GITHUB_STEP_SUMMARY', 'GITHUB_ENV', 'CI_API_V4_URL',
            'CI_PROJECT_ID', 'GITLAB_TOKEN', 'GL_TOKEN', 'CI_JOB_TOKEN', 'CI_COMMIT_REF_NAME',
            'ALM_OIDC_TOKEN', 'CI_JOB_JWT_V2', 'CI_JOB_JWT', 'AZURE_FEDERATED_TOKEN_FILE',
            'AZURE_CLIENT_ID', 'AZURE_TENANT_ID', 'AZURE_CLIENT_SECRET', 'AZURE_AUTHORITY_HOST',
            'GITHUB_RUN_ID', 'BUILD_BUILDID', 'CI_PIPELINE_ID', 'CI_JOB_ID', 'GITHUB_RUN_NUMBER',
            'BUILD_BUILDNUMBER', 'CI_PIPELINE_IID', 'GITHUB_REF_NAME', 'BUILD_SOURCEBRANCH',
            'CI_COMMIT_SHA', 'GITHUB_SHA', 'BUILD_SOURCEVERSION', 'CI_MERGE_REQUEST_TARGET_BRANCH_NAME',
            'ACTIONS_ID_TOKEN_REQUEST_URL', 'ACTIONS_ID_TOKEN_REQUEST_TOKEN', 'SYSTEM_OIDCREQUESTURI',
            'SYSTEM_ACCESSTOKEN', 'AZURESUBSCRIPTION_SERVICE_CONNECTION_ID', 'AZURESUBSCRIPTION_CLIENT_ID',
            'AZURESUBSCRIPTION_TENANT_ID'
        )
        $saved = @{}
        foreach ($name in $names) {
            $saved[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        return $saved
    }

    function Restore-TestEnvironmentVariables {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Restores the complete set of test environment variables.')]
        param([hashtable]$Saved)
        foreach ($name in $Saved.Keys) {
            if ($null -eq $Saved[$name]) { Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue }
            else { [Environment]::SetEnvironmentVariable($name, [string]$Saved[$name]) }
        }
    }
}

Describe 'GitLab runtime CI output' {
    BeforeEach {
        $script:savedEnvironment = Save-TestEnvironmentVariables
    }
    AfterEach {
        Restore-TestEnvironmentVariables -Saved $script:savedEnvironment
    }

    It 'detects GitLab and emits GitLab sections, groups, annotations, summaries and paths' {
        $env:GITLAB_CI = 'true'
        $env:CI_PROJECT_DIR = Join-Path $TestDrive 'project'
        $null = New-Item -ItemType Directory -Path $env:CI_PROJECT_DIR -Force
        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $messages.Add([string]$Object[0]) }

        Get-AlmCiProvider | Should -Be 'GitLab'
        Get-AlmCiGitLabSectionId -Title 'Build phase!' | Should -Be 'Build_phase'
        Get-AlmCiGitLabSectionId -Title ('x' * 80) | ForEach-Object { $_.Length } | Should -Be 48
        Get-AlmCiGitLabSectionId -Title '' | Should -Be 'section'

        Write-AlmCiSection -Title 'Build phase'
        Start-AlmCiGroup -Title 'Step one'
        Write-AlmCiInfo -Message 'plain'
        Write-AlmCiDebug -Message 'hidden debug'
        $env:ALM_CI_DEBUG = '1'
        Write-AlmCiDebug -Message 'shown debug'
        Write-AlmCiWarning -Message 'careful'
        Write-AlmCiError -Message 'failed'
        Stop-AlmCiGroup

        $messages -join "`n" | Should -Match 'Build phase'
        $messages -join "`n" | Should -Match 'section_start:\d+:Step_one'
        $messages -join "`n" | Should -Match 'section_end:\d+'
        $messages -join "`n" | Should -Match 'WARNING: careful'
        $messages -join "`n" | Should -Match 'ERROR: failed'
        $messages -join "`n" | Should -Match '\[debug\] shown debug'
        $messages -join "`n" | Should -Not -Match '\[debug\] hidden debug'

        Write-AlmCiSummary -Markdown '# Summary'
        $fallbackPath = Join-Path $env:CI_PROJECT_DIR 'alm4dataverse-summary.md'
        (Get-Content -LiteralPath $fallbackPath -Raw) | Should -Match '# Summary'
        $env:GITLAB_STEP_SUMMARY = Join-Path $TestDrive 'gitlab-summary.md'
        Write-AlmCiSummary -Markdown '# Explicit'
        (Get-Content -LiteralPath $env:GITLAB_STEP_SUMMARY -Raw) | Should -Match '# Explicit'

        $env:GITLAB_ENV = Join-Path $TestDrive 'gitlab.env'
        Add-AlmCiPath -Directory 'C:\tools'
        Set-AlmCiSecret -Value 'hidden-value'
        (Get-Content -LiteralPath $env:GITLAB_ENV -Raw) | Should -Match 'PATH='
        (Get-Content -LiteralPath $env:GITLAB_ENV -Raw) | Should -Not -Match 'hidden-value'
    }
}

Describe 'GitLab environment values and deployment identity' {
    BeforeEach {
        $script:savedEnvironment = Save-TestEnvironmentVariables
    }
    AfterEach {
        Restore-TestEnvironmentVariables -Saved $script:savedEnvironment
    }

    It 'reserves GitLab CI names and writes GitLab env files' {
        foreach ($name in @('CI_JOB_ID', 'GITLAB_TOKEN', 'KUBERNETES_SERVICE_HOST')) {
            Test-AlmEnvironmentValueNameIsReserved -Name $name | Should -BeTrue
        }
        Test-AlmEnvironmentValueNameIsReserved -Name 'CUSTOM_VALUE' | Should -BeFalse
        $envPath = Join-Path $TestDrive 'job.env'
        $env:GITLAB_ENV = $envPath
        Set-AlmEnvironmentValue -Name 'CUSTOM_VALUE' -Value 'hello'
        Set-AlmEnvironmentValue -Name 'CUSTOM_SECRET' -Value 'secret' -IsSecret
        (Get-Content -LiteralPath $envPath -Raw) | Should -Match 'CUSTOM_VALUE=hello'
        (Get-Content -LiteralPath $envPath -Raw) | Should -Match 'CUSTOM_SECRET=secret'
        Set-AlmEnvironmentValue -Name 'CUSTOM_VALUE' -Value "line1`nline2"
        (Get-Content -LiteralPath $envPath -Raw) | Should -Not -Match "CUSTOM_VALUE=line1`nline2"
        [Environment]::GetEnvironmentVariable('CUSTOM_VALUE') | Should -Be "line1`nline2"
    }

    It 'reads an environment variables file through the GitLab API' {
        $env:CI_API_V4_URL = 'https://gitlab.example.com/api/v4/'
        $env:CI_PROJECT_ID = 'acme/app'
        $env:GITLAB_TOKEN = 'private-token'
        $env:CI_COMMIT_REF_NAME = 'main'
        Mock Invoke-AlmRestMethod {
            return '{ "DATAVERSE_URL": "https://env.example.invalid" }'
        }
        $content = Test-AlmEnvironmentVariablesFileFromGitLabApi -Path 'config/values.json'
        $content | Should -Match 'DATAVERSE_URL'
        Should -Invoke Invoke-AlmRestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://gitlab.example.com/api/v4/projects/acme%2Fapp/repository/files/config%2Fvalues.json/raw?ref=main' -and
            $Headers['Authorization'] -eq 'Bearer private-token' -and $Method -eq 'Get'
        }
        $env:GITLAB_TOKEN = $null
        $env:CI_JOB_TOKEN = 'job-token'
        $null = Test-AlmEnvironmentVariablesFileFromGitLabApi -Path 'config/values.json' -Branch 'release'
        Should -Invoke Invoke-AlmRestMethod -Times 1 -Exactly -ParameterFilter { $Headers['JOB-TOKEN'] -eq 'job-token' -and $Uri -like '*?ref=release' }
        $env:CI_PROJECT_ID = $null
        Test-AlmEnvironmentVariablesFileFromGitLabApi -Path 'config/values.json' | Should -BeNullOrEmpty
        $env:CI_PROJECT_ID = 'acme/app'
        Mock Invoke-AlmRestMethod { $null }
        { Test-AlmEnvironmentVariablesFileFromGitLabApi -Path 'config/values.json' } | Should -Throw '*did not return file content*'
    }

    It 'loads environment values from a local file or the GitLab API fallback' {
        $repo = Join-Path $TestDrive ("envrepo-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path (Join-Path $repo 'config') -Force
        Set-Content -LiteralPath (Join-Path $repo 'config/values.json') -Value '{"A":"1"}'
        Get-AlmEnvironmentVariablesFileContent -RepositoryRoot $repo -Path 'config/values.json' | Should -Match '"A":"1"'
        Set-Content -LiteralPath (Join-Path $repo 'config/other.json') -Value '{"B":"2"}'
        & git -C $repo init --quiet
        & git -C $repo config user.email 'fixture@example.invalid'
        & git -C $repo config user.name 'Fixture'
        & git -C $repo add config/other.json
        & git -C $repo commit --quiet -m 'Other'
        & git -C $repo branch -M release
        (Get-AlmEnvironmentVariablesFileContent -RepositoryRoot $repo -Path 'config/other.json' -Branch 'release') | Should -Match '"B":"2"'
        $env:CI_API_V4_URL = 'https://gitlab.example.com/api/v4'
        $env:CI_PROJECT_ID = 'acme/app'
        $env:GITLAB_TOKEN = 'token'
        Mock Test-AlmEnvironmentVariablesFileFromGitHubApi { $null }
        Mock Test-AlmEnvironmentVariablesFileFromGitLabApi { '{"FROM":"gitlab"}' }
        (Get-AlmEnvironmentVariablesFileContent -RepositoryRoot $repo -Path 'config/missing.json') | Should -Match 'gitlab'
        $emptyRepo = Join-Path $TestDrive ("emptyenv-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $emptyRepo -Force
        Mock Test-AlmEnvironmentVariablesFileFromGitHubApi { $null }
        Mock Test-AlmEnvironmentVariablesFileFromGitLabApi { $null }
        { Get-AlmEnvironmentVariablesFileContent -RepositoryRoot $emptyRepo -Path 'missing.json' } | Should -Throw '*was not found*'
        { Get-AlmEnvironmentVariablesFileContent -RepositoryRoot $emptyRepo -Path 'missing.json' -Branch 'main' } | Should -Throw '*could not be read from branch*'
    }

    It 'reads GitLab build identity variables when no build metadata exists' {
        $artifacts = Join-Path $TestDrive ("identity-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $artifacts -Force
        $env:GITLAB_CI = 'true'
        $env:CI_PIPELINE_ID = '77'
        $env:CI_PIPELINE_IID = '12'
        $env:CI_COMMIT_REF_NAME = 'main'
        $env:CI_COMMIT_SHA = 'a' * 40
        $identity = Get-AlmDeploymentBuildIdentity -ArtifactsPath $artifacts
        $identity.Provider | Should -Be 'gitlab'
        $identity.RunId | Should -Be '77'
        $identity.RunNumber | Should -Be '12'
        $identity.Branch | Should -Be 'main'
        $identity.SourceCommit | Should -Be ('a' * 40)
        $env:CI_PIPELINE_ID = $null
        $env:CI_JOB_ID = '88'
        (Get-AlmDeploymentBuildIdentity -ArtifactsPath $artifacts).RunId | Should -Be '88'
    }
}

Describe 'GitLab OIDC and build helpers' {
    BeforeEach {
        $script:savedEnvironment = Save-TestEnvironmentVariables
    }
    AfterEach {
        Restore-TestEnvironmentVariables -Saved $script:savedEnvironment
    }

    It 'reads GitLab OIDC tokens and materializes the Azure federated token file' {
        Get-AlmGitLabOidcToken | Should -Be ''
        $env:CI_JOB_JWT = 'legacy-token'
        Get-AlmGitLabOidcToken | Should -Be 'legacy-token'
        $env:CI_JOB_JWT_V2 = 'v2-token'
        Get-AlmGitLabOidcToken | Should -Be 'v2-token'
        $env:ALM_OIDC_TOKEN = ' oidc-token '
        Get-AlmGitLabOidcToken | Should -Be 'oidc-token'

        $existing = Join-Path $TestDrive 'existing.token'
        Set-Content -LiteralPath $existing -Value 'existing'
        $env:AZURE_FEDERATED_TOKEN_FILE = $existing
        Initialize-AlmGitLabFederatedTokenFile | Should -Be $existing

        $env:AZURE_FEDERATED_TOKEN_FILE = $null
        $materialized = Initialize-AlmGitLabFederatedTokenFile
        $materialized | Should -Not -BeNullOrEmpty
        (Get-Content -LiteralPath $materialized -Raw) | Should -Be 'oidc-token'
        $env:AZURE_FEDERATED_TOKEN_FILE | Should -Be $materialized
        if ($IsLinux) {
            (& stat -c '%a' -- $materialized).Trim() | Should -Be '600'
        }
        Clear-AlmGitLabFederatedTokenFile
        Test-Path -LiteralPath $materialized | Should -BeFalse
        $env:AZURE_FEDERATED_TOKEN_FILE | Should -BeNullOrEmpty
        $env:ALM_OIDC_TOKEN = $null
        $env:CI_JOB_JWT_V2 = $null
        $env:CI_JOB_JWT = $null
        Initialize-AlmGitLabFederatedTokenFile | Should -Be ''
    }

    It 'builds branch-scoped GitLab federated subjects' {
        Get-AlmGitLabFederatedSubject -ProjectPath '/acme/app/' -BranchName 'main' | Should -Be 'project_path:acme/app:ref_type:branch:ref:main'
        Get-AlmGitLabFederatedSubject -ProjectPath 'acme/app' -BranchName 'feature/x' | Should -Be 'project_path:acme/app:ref_type:branch:ref:feature/x'
        { Get-AlmGitLabFederatedSubject -ProjectPath '' -BranchName 'main' } | Should -Throw '*project path is required*'
        { Get-AlmGitLabFederatedSubject -ProjectPath 'acme/app' -BranchName '' } | Should -Throw '*branch name is required*'
    }

    It 'resolves merge-request branches and GitLab build versions' {
        Resolve-AlmBuildBranch -SourceBranch 'refs/merge-requests/12/head' -TargetBranch 'refs/heads/main' | Should -Be 'refs/heads/main'
        Resolve-AlmBuildBranch -SourceBranch 'refs/merge-requests/12/merge' -TargetBranch 'develop' | Should -Be 'refs/heads/develop'
        { Resolve-AlmBuildBranch -SourceBranch 'refs/merge-requests/12/head' -TargetBranch '' } | Should -Throw '*no target branch*'
        { Resolve-AlmBuildBranch -SourceBranch 'refs/merge-requests/12/head' -TargetBranch 'refs/tags/v1' } | Should -Throw '*not a refs/heads branch*'
        Resolve-AlmBuildBranch -SourceBranch 'main' -TargetBranch '' | Should -Be 'main'

        $config = @{ buildVersion = @{ default = '1.0'; branches = @{ main = '2.0' } } }
        $version = Resolve-AlmBuildVersion -Config $config -BranchName 'main' -RunNumber '42' -Provider gitlab
        $version.Version | Should -Be '2.0.42-main'
        $version.TagName | Should -Be 'v2.0.42-main'
        $version.Provider | Should -Be 'gitlab'
    }

    It 'resolves GitLab PnP federation context and diagnostics capabilities' {
        $env:ALM_OIDC_TOKEN = 'oidc-token'
        $env:AZURE_CLIENT_ID = 'app-id'
        $env:AZURE_TENANT_ID = 'tenant-id'
        $context = Resolve-AlmSharePointPnpAuthenticationContext
        $context.Mode | Should -Be 'WorkloadIdentity'
        $context.TokenFile | Should -Not -BeNullOrEmpty
        $context.AuthorityHost | Should -Be 'https://login.microsoftonline.com/'
        $env:AZURE_CLIENT_ID = $null
        { Resolve-AlmSharePointPnpAuthenticationContext } | Should -Throw '*requires AZURE_CLIENT_ID and AZURE_TENANT_ID*'
        Remove-Item -LiteralPath $context.TokenFile -Force -ErrorAction SilentlyContinue

        $ownership = Get-AlmConfigurationOwnershipDefinition
        $ownership['GitLabDeploymentPromotionMode'] | Should -Be 'Managed'
        $ownership['GitLabUseProtectedEnvironments'] | Should -Be 'Managed'

        $root = Join-Path $TestDrive ("diagnostics-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $root -Force
        Set-Content -LiteralPath (Join-Path $root '.gitlab-ci.yml') -Value "stages: [build]`nvariables:`n  ALM_SHARED_TEMPLATE_VERSION: '15'"
        Get-AlmCallerTemplateVersion -RepositoryRoot $root | Should -Be '15'
        $config = @{ provider = 'GitLab'; usePackageDeployer = $true; solutions = @(@{ name = 'Core' }); runner = @{ GitLab = @{ default = @{ tags = @('ubuntu') } } } }
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $config -RepositoryRoot $root -Facts @{ ApplicationConfiguration = $config })
        $runnerFindings = @($findings | Where-Object { $_.Code -eq 'ALM-118' })
        $runnerFindings.Count | Should -BeGreaterOrEqual 1
        $runnerFindings[0].RunnerProvider | Should -Be 'GitLab'
        $runnerFindings[0].RunnerStatus | Should -Be 'Unsupported'
        $facts = @(Get-AlmRepositoryDependencyUpdateFact -Configuration $config -RepositoryRoot $root)
        $facts.Count | Should -BeGreaterOrEqual 1
        ($facts | Where-Object Key -eq 'gitlab-ci').Count | Should -Be 1
    }
}
