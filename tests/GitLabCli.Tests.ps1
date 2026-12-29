param()

$script:repoRoot = Split-Path $PSScriptRoot -Parent
$env:ALM4D_CLI_TESTING = '1'
Import-Module (Join-Path $script:repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
$script:moduleName = 'Alm4Dataverse.Cli'

AfterAll {
    Remove-Item Env:\ALM4D_CLI_TESTING -ErrorAction SilentlyContinue
}

Describe 'alm4d GitLab CLI helpers' {
    InModuleScope 'Alm4Dataverse.Cli' {
        BeforeEach {
            $script:savedGitLabEnv = @{}
            foreach ($name in @('GITLAB_TOKEN', 'GL_TOKEN', 'GITLAB_PAT', 'CI_JOB_TOKEN', 'ALM_GITLAB_URL', 'GITLAB_URL', 'CI_SERVER_URL')) {
                $script:savedGitLabEnv[$name] = [Environment]::GetEnvironmentVariable($name)
                [Environment]::SetEnvironmentVariable($name, $null)
            }
        }
        AfterEach {
            foreach ($name in $script:savedGitLabEnv.Keys) {
                [Environment]::SetEnvironmentVariable($name, $script:savedGitLabEnv[$name])
            }
        }

        It 'parses GitLab target selectors and resolves origins and configuration' {
            $parsed = ConvertFrom-Alm4dGlobalArguments -Arguments @('--gitlab', 'acme/sub/app', '--source-gitlab', 'acme/sub/shared', 'target', 'show')
            $parsed.Global.GitLab | Should -Be 'acme/sub/app'
            $parsed.Global.SourceGitLab | Should -Be 'acme/sub/shared'

            $descriptor = Get-Alm4dTargetDescriptor -Global (ConvertFrom-Alm4dGlobalArguments -Arguments @('--gitlab', '/acme/sub/app/')).Global -StateDir $TestDrive
            $descriptor.Mode | Should -Be 'GitLab'
            $descriptor.Provider | Should -Be 'GitLab'
            $descriptor.Repository | Should -Be 'acme/sub/app'
            $descriptor.Owner | Should -Be 'acme/sub'
            $descriptor.RepoName | Should -Be 'app'
            { Get-Alm4dTargetDescriptor -Global (ConvertFrom-Alm4dGlobalArguments -Arguments @('--gitlab', 'invalid')).Global -StateDir $TestDrive } | Should -Throw '*group/project format*'
            { Get-Alm4dTargetDescriptor -Global (ConvertFrom-Alm4dGlobalArguments -Arguments @('--gitlab', 'acme/app', '--local', 'C:\x')).Global -StateDir $TestDrive } | Should -Throw '*only one target selector*'

            Get-Alm4dGitLabBaseUrl | Should -Be 'https://gitlab.com'
            $env:ALM_GITLAB_URL = 'https://gitlab.example.com/'
            Get-Alm4dGitLabBaseUrl | Should -Be 'https://gitlab.example.com'
            Get-Alm4dRepositoryUrl -Descriptor @{ Mode = 'GitLab'; Repository = 'acme/sub/app' } | Should -Be 'https://gitlab.example.com/acme/sub/app.git'
            $fromUrl = Get-Alm4dProviderFromGitUrl -Url 'https://gitlab.example.com/acme/sub/app.git'
            $fromUrl.Provider | Should -Be 'GitLab'
            $fromUrl.Repository | Should -Be 'acme/sub/app'
            $fromUrl.Owner | Should -Be 'acme/sub'

            $valid = @(Test-Alm4dConfigData -Config @{ provider = 'GitLab'; repository = 'acme/sub/shared'; ref = 'main' })
            @($valid | Where-Object { $_.Path -eq 'provider' }).Count | Should -Be 0
            $invalid = @(Test-Alm4dConfigData -Config @{ provider = 'Other'; repository = 'acme/shared'; ref = 'main' })
            ($invalid | Where-Object Path -eq 'provider').Message | Should -Match 'GitLab'
        }

        It 'reads tokens and calls GitLab APIs with the right headers and errors' {
            $env:CI_JOB_TOKEN = ' job-token '
            Get-Alm4dGitLabToken | Should -Be 'job-token'
            $env:GITLAB_PAT = 'pat'
            Get-Alm4dGitLabToken | Should -Be 'pat'
            $env:GL_TOKEN = 'gl'
            Get-Alm4dGitLabToken | Should -Be 'gl'
            $env:GITLAB_TOKEN = 'token'
            Get-Alm4dGitLabToken | Should -Be 'token'

            $env:GITLAB_TOKEN = $null; $env:GL_TOKEN = $null; $env:GITLAB_PAT = $null; $env:CI_JOB_TOKEN = $null
            Mock Invoke-Alm4dProcess {
                [pscustomobject]@{ ExitCode = 0; StdOut = "gitlab.com`n  x Token found in keyring: glab-token`n"; StdErr = ''; Available = $true }
            }
            Get-Alm4dGitLabToken | Should -Be 'glab-token'
            Get-Alm4dGitLabToken -Optional | Should -Be 'glab-token'
            Mock Invoke-Alm4dProcess { [pscustomobject]@{ ExitCode = 1; StdOut = ''; StdErr = ''; Available = $false } }
            Get-Alm4dGitLabToken -Optional | Should -BeNullOrEmpty
            { Get-Alm4dGitLabToken } | Should -Throw '*GitLab token is required*'

            $env:GITLAB_TOKEN = 'token'
            Mock Invoke-Alm4dHttpJson { @{ id = 7 } }
            $result = Invoke-Alm4dGitLabApi -Path '/projects/acme%2Fapp'
            $result.id | Should -Be 7
            Should -Invoke Invoke-Alm4dHttpJson -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://gitlab.com/api/v4/projects/acme%2Fapp' -and $Headers['Authorization'] -eq 'Bearer token'
            }
            Mock Invoke-Alm4dHttpJson { @{ id = 8 } }
            $null = Invoke-Alm4dGitLabApi -Path 'projects' -Method 'POST' -Body @{ name = 'demo' }

            $env:CI_JOB_TOKEN = 'job-token'; $env:GITLAB_TOKEN = $null
            Mock Invoke-Alm4dHttpJson { @{ id = 9 } }
            $null = Invoke-Alm4dGitLabApi -Path 'projects'
            Should -Invoke Invoke-Alm4dHttpJson -ParameterFilter { $Headers['JOB-TOKEN'] -eq 'job-token' }

            $env:GITLAB_TOKEN = 'token'
            Mock Invoke-RestMethod { 'raw text' }
            Invoke-Alm4dGitLabApi -Path 'jobs/1/trace' -RawText | Should -Be 'raw text'
            Mock Invoke-RestMethod {
                throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Not found', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound))
            }
            Invoke-Alm4dGitLabApi -Path 'missing' -RawText -Optional | Should -BeNullOrEmpty
            Mock Invoke-RestMethod { throw 'raw failed' }
            { Invoke-Alm4dGitLabApi -Path 'broken/raw' -RawText } | Should -Throw '*failed: raw failed*'

            (Get-Alm4dGitLabProjectPath -Target @{ Repository = '/acme/sub/app/'; Owner = ''; RepoName = ''; Config = @{} }) | Should -Be 'acme/sub/app'
            (Get-Alm4dGitLabProjectEndpoint -Target @{ Repository = 'acme/sub/app' }) | Should -Be 'projects/acme%2Fsub%2Fapp'
            { Get-Alm4dGitLabProjectEndpoint -Target @{ Repository = ''; Owner = ''; RepoName = ''; Config = @{} } } | Should -Throw '*could not be resolved*'
        }

        It 'lists and sets environment-scoped GitLab project variables' {
            $target = @{ Provider = 'GitLab'; Repository = 'acme/sub/app'; Config = @{} }
            $script:variables = @(
                @{ key = 'DATAVERSE_URL'; environment_scope = 'TEST'; value = 'https://test.example.invalid'; masked = $false }
                @{ key = 'AZURE_CLIENT_SECRET'; environment_scope = '*'; value = 'hidden'; masked = $true }
                @{ key = 'OTHER_ENV'; environment_scope = 'PROD'; value = 'x'; masked = $false }
            )
            Mock Invoke-Alm4dGitLabApi {
                param($Path, $Method = 'GET', $Body, [switch]$Optional, [switch]$RawText)
                $null = @($Path, $Body, $Optional, $RawText)
                if ($Method -eq 'GET') { return $script:variables }
                if ($Method -eq 'DELETE') { return $null }
                return @{}
            }
            $listed = Invoke-Alm4dProviderQuery -Target $target -Query @{ Kind = 'value'; Environment = 'TEST' }
            $listed.values.Count | Should -Be 2
            ($listed.values | Where-Object Name -eq 'AZURE_CLIENT_SECRET').Value | Should -Be '(hidden)'
            ($listed.values | Where-Object Name -eq 'DATAVERSE_URL').Value | Should -Be 'https://test.example.invalid'

            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'NEW_VAR' -Value 'v'
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Method -eq 'POST' -and $Body.key -eq 'NEW_VAR' -and $Body.environment_scope -eq 'TEST' }
            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'DATAVERSE_URL' -Value 'https://new.example.invalid'
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Method -eq 'PUT' -and $Body.value -eq 'https://new.example.invalid' }
            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'DATAVERSE_URL' -Value 'secret value' -Secret $true
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Method -eq 'PUT' -and $Body.masked -eq $false -and $Body.protected -eq $false }
            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'DATAVERSE_URL' -Remove
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Method -eq 'DELETE' -and $Path -like '*variables/DATAVERSE_URL*' }
        }

        It 'dispatches, cancels and reads GitLab pipelines and runs' {
            Mock Invoke-Alm4dGitLabApi {
                param($Path, $Method = 'GET', $Body, [switch]$Optional, [switch]$RawText)
                $null = @($Method, $Body, $Optional, $RawText)
                if ($Path -eq 'projects/acme%2Fapp/pipeline?ref=main') {
                    return @{ id = 42; web_url = 'https://gitlab.example.com/acme/app/-/pipelines/42' }
                }
                if ($Path.StartsWith('projects/acme%2Fapp/pipelines?')) {
                    return @(@{ id = 42; name = 'Pipeline'; ref = 'main'; status = 'running'; web_url = 'https://gitlab.example.com/acme/app/-/pipelines/42'; created_at = '2026-01-01' })
                }
                if ($Path -like 'projects/acme%2Fapp/pipelines/42/jobs*') {
                    return @(@{ id = 7; name = 'build' })
                }
                if ($Path -like 'projects/acme%2Fapp/jobs/7/trace*') { return "line one`nline two" }
                if ($Path.StartsWith('projects/acme%2Fapp/pipelines/42')) {
                    return @{ id = 42; name = 'Pipeline'; ref = 'main'; status = 'success'; web_url = 'https://gitlab.example.com/acme/app/-/pipelines/42' }
                }
                return @{}
            }
            $plan = @{ target = @{ provider = 'GitLab'; repository = 'acme/app'; owner = 'acme'; repoName = 'app'; branch = 'main'; defaultBranch = 'main'; mode = 'GitLab' } }
            $target = @{ Provider = 'GitLab'; Repository = 'acme/app'; Config = @{} }
            $dispatch = Invoke-Alm4dPipelineDispatch -Plan $plan -Payload @{ operation = 'deploy'; branch = 'main'; environment = 'TEST'; buildId = '11' } -Target $target
            $dispatch.RunId | Should -Be '42'
            { Invoke-Alm4dPipelineDispatch -Plan $plan -Payload @{ operation = 'deploy'; branch = 'main'; environment = 'TEST'; buildId = 'latest' } -Target $target } | Should -Throw '*numeric BUILD pipeline ID*'
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Method -eq 'POST' -and $Body.variables.Count -eq 4 -and ($Body.variables | Where-Object { $_.key -eq 'ALM_BUILD_ID' -and $_.value -eq '11' }) }
            $null = Invoke-Alm4dPipelineDispatch -Plan $plan -Payload @{ operation = 'export'; branch = 'main' } -Target $target
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Body.variables | Where-Object { $_.key -eq 'ALM_COMMIT_MESSAGE' -and $_.value -like '*main*' } }

            $cancel = Invoke-Alm4dPipelineCancel -Plan $plan -Payload @{ runId = '42' } -Target $target
            $cancel.RunId | Should -Be '42'
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Method -eq 'POST' -and $Path -like '*pipelines/42/cancel' }
            { Invoke-Alm4dApprovalDecision -Plan $plan -Payload @{ approvalId = '1'; decision = 'approve' } -Target $target } | Should -Throw '*not implemented for GitLab*'

            $runs = @(Get-Alm4dProviderRunRows -Target $target)
            $runs.Count | Should -Be 1
            $runs[0].Provider | Should -Be 'GitLab'
            $runs[0].Result | Should -Be 'running'
            $context = @{ Global = @{}; Command = 'run logs'; Positionals = @('42'); Options = @{}; ContextData = @{} }
            Mock Get-Alm4dTargetForContext { $target }
            $logs = Invoke-Alm4dOperationsRead -Context $context
            $logs.Data.logs | Should -Contain '== build (7) =='
            $logs.Data.logs | Should -Contain 'line two'
            $context.Command = 'run show'
            $show = Invoke-Alm4dOperationsRead -Context $context
            $show.Data.status | Should -Be 'success'
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $RawText }
        }

        It 'binds GitLab federated identities and provisions environments and projects' {
            Mock Invoke-Alm4dGraphApi {
                param($Path, $Method = 'GET', $Body, [switch]$Optional)
                $null = @($Body, $Optional)
                if ($Path -like 'applications?*deploy-test*') { return @{ value = @(@{ id = 'object-1'; appId = 'app-1'; displayName = 'deploy-test' }) } }
                if ($Path -like 'applications?*') { return @{ value = @() } }
                if ($Path -eq 'applications' -and $Method -eq 'POST') { return @{ id = 'object-new'; appId = 'app-new' } }
                if ($Path -like 'servicePrincipals?*') { return @{ value = @() } }
                if ($Path -like 'applications/*/federatedIdentityCredentials?*') { return @{ value = @() } }
                return @{}
            }
            Mock Invoke-Alm4dGitLabApi { @{} }
            Mock Invoke-Alm4dProcess { [pscustomobject]@{ ExitCode = 0; StdOut = 'tenant-1'; StdErr = ''; Available = $true } }
            $env:ALM_GITLAB_URL = 'https://gitlab.example.com'
            $plan = @{ id = 'pln_test'; target = @{ provider = 'GitLab'; repository = 'acme/sub/app'; owner = 'acme/sub'; repoName = 'app'; branch = 'main'; defaultBranch = 'main'; mode = 'GitLab' } }
            $target = @{ Provider = 'GitLab'; Repository = 'acme/sub/app'; Config = @{ repository = 'acme/sub/shared'; ref = 'main'; branches = @{ main = @{ developmentEnvironment = 'Dev-main'; deploymentEnvironments = @('TEST') }; release = @{ developmentEnvironment = 'Dev-release'; deploymentEnvironments = @('PROD') } } }; Path = '' }
            $bound = Invoke-Alm4dIdentityBind -Plan $plan -Payload @{ name = 'deploy-new'; environment = 'TEST'; serviceAccount = 'svc@example.com'; serviceAccountBusinessUnit = 'Contoso' } -Target $target
            $bound.AppId | Should -Be 'app-new'
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Method -eq 'POST' -and $Body.key -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' -and $Body.value -eq 'Contoso' -and $Body.environment_scope -eq 'TEST' }
            Should -Invoke Invoke-Alm4dGraphApi -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Body.issuer -eq 'https://gitlab.example.com' -and $Body.subject -eq 'project_path:acme/sub/app:ref_type:branch:ref:main' -and $Body.name -eq 'gitlab-acme__sub__app-TEST-main' }
            $null = Invoke-Alm4dIdentityBind -Plan $plan -Payload @{ name = 'deploy-new'; environment = 'Dev-release'; serviceAccount = 'svc@example.com' } -Target $target
            Should -Invoke Invoke-Alm4dGraphApi -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Body.subject -eq 'project_path:acme/sub/app:ref_type:branch:ref:release' -and $Body.name -eq 'gitlab-acme__sub__app-Dev-release-release' }
            $releasePlan = @{ target = @{ provider = 'GitLab'; repository = 'acme/sub/app'; owner = 'acme/sub'; repoName = 'app'; branch = 'main'; defaultBranch = 'main'; mode = 'GitLab' } }
            $null = Invoke-Alm4dIdentityBind -Plan $releasePlan -Payload @{ name = 'deploy-new'; environment = 'PROD'; serviceAccount = 'svc@example.com' } -Target $target
            Should -Invoke Invoke-Alm4dGraphApi -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Body.subject -eq 'project_path:acme/sub/app:ref_type:branch:ref:release' -and $Body.name -eq 'gitlab-acme__sub__app-PROD-release' }

            $script:envCalls = [System.Collections.Generic.List[object]]::new()
            Mock Invoke-Alm4dGitLabApi {
                param($Path, $Method = 'GET', $Body, [switch]$Optional, [switch]$RawText)
                $null = @($Optional, $RawText)
                $script:envCalls.Add([pscustomobject]@{ Path = $Path; Method = $Method; Body = $Body })
                if ($Path -like '*environments?name=TEST') { return @() }
                if ($Path -like '*protected_environments/TEST') { return $null }
                if ($Path -like '*environments?name=PROD') { return @(@{ id = 5; name = 'PROD' }) }
                if ($Path -eq 'projects' -and $Method -eq 'POST') { return @{ id = '99'; path_with_namespace = 'acme/sub/app'; web_url = 'https://gitlab.example.com/acme/sub/app' } }
                if ($Path -like 'namespaces/*') { return @{ id = 77 } }
                return @{}
            }
            $ensure = Invoke-Alm4dPlanAction -Action @{ type = 'provider.environment.ensure'; payload = @{ environment = 'TEST'; dataverseUrl = 'https://test.example.invalid' } } -Plan $plan -Target $target -StateDir $TestDrive
            $ensure.Environment | Should -Be 'TEST'
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Method -eq 'POST' -and $Path -like '*environments' -and $Body.external_url -eq 'https://test.example.invalid' }
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Method -eq 'POST' -and $Path -like '*protected_environments' -and $Body.name -eq 'TEST' }
            $remove = Invoke-Alm4dPlanAction -Action @{ type = 'provider.environment.remove'; payload = @{ environment = 'PROD' } } -Plan $plan -Target $target -StateDir $TestDrive
            $remove.Summary | Should -Match 'Removed GitLab environment'
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Method -eq 'DELETE' -and $Path -like '*environments/5' }
            $createdProject = Invoke-Alm4dPlanAction -Action @{ type = 'provider.repo.create'; payload = @{ mode = 'GitLab'; repository = 'acme/sub/app'; owner = 'acme/sub'; repoName = 'app'; visibility = 'private'; initialize = $false } } -Plan $plan -Target $target -StateDir $TestDrive
            $createdProject.Summary | Should -Match 'Created GitLab project'
            Should -Invoke Invoke-Alm4dGitLabApi -ParameterFilter { $Path -eq 'projects' -and $Method -eq 'POST' -and $Body.namespace_id -eq 77 }
        }

        It 'adds a federated credential unless the same issuer and subject is already trusted' {
            $script:trusted = @()
            Mock Invoke-Alm4dGraphApi { if ($Method -eq 'POST') { return @{} }; return @{ value = $script:trusted } }
            Mock Start-Sleep { }
            $new = @{ ApplicationObjectId = 'object-1'; Name = 'gitlab-acme__app-TEST-main'; Issuer = 'https://gitlab.com'; Subject = 'project_path:acme/app:ref_type:branch:ref:main' }

            # Another project's credential must not count, even with the name this one would use.
            $script:trusted = @(@{ name = $new.Name; issuer = $new.Issuer; subject = 'project_path:acme/other:ref_type:branch:ref:main' })
            Add-Alm4dFederatedCredential @new
            Should -Invoke Invoke-Alm4dGraphApi -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Body.subject -eq 'project_path:acme/app:ref_type:branch:ref:main' -and -not $Optional }

            $script:trusted = @(@{ name = 'alm4d-TEST-main'; issuer = $new.Issuer; subject = $new.Subject })
            Add-Alm4dFederatedCredential @new
            Should -Invoke Invoke-Alm4dGraphApi -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' }

            Mock Invoke-Alm4dGraphApi { if ($Method -eq 'POST') { throw 'name conflict' }; return @{ value = @() } }
            { Add-Alm4dFederatedCredential @new } | Should -Throw '*name conflict*'

            # A new application that stays unavailable is reported, not skipped.
            Mock Invoke-Alm4dGraphApi { if ($Optional) { return $null }; throw 'not found' }
            { Add-Alm4dFederatedCredential @new } | Should -Throw '*not found*'
        }

        It 'initializes a <Provider> repository with <Expected>' -ForEach @(
            @{ Provider = 'GitHub'; Expected = '.github/workflows/APPLY-CONFIG.yml,.github/workflows/CLEANUP-RELEASES.yml' }
            @{ Provider = 'azDO'; Expected = 'pipelines/APPLY-CONFIG.yml' }
            @{ Provider = 'GitLab'; Expected = '' }
            @{ Provider = ''; Expected = '.github/workflows/APPLY-CONFIG.yml,.github/workflows/CLEANUP-RELEASES.yml,pipelines/APPLY-CONFIG.yml' }
        ) {
            $path = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $path
            $target = @{ Provider = $Provider; Mode = 'Local'; Path = $path; Config = @{} }
            $planned = Get-Alm4dActionPlan -Target $target -Intent @{ type = 'repo initialize'; options = @{}; positionals = @() }
            $paths = @($planned.Files | ForEach-Object { $_.path })
            $paths | Should -Contain 'alm-config.psd1'
            (@($paths | Where-Object { $_ -match '^(\.github|pipelines)/' } | Sort-Object) -join ',') | Should -Be $Expected
        }

        It 'builds guided setup and shared repository plans for GitLab' {
            $env:GITLAB_TOKEN = 'token'
            $target = @{ Provider = 'GitLab'; Repository = 'acme/sub/app'; Owner = 'acme/sub'; RepoName = 'app'; Organization = 'acme/sub'; Project = ''; Config = @{ provider = 'GitLab'; repository = 'acme/sub/shared'; ref = 'main' }; Ref = 'main' }
            $invocation = Get-Alm4dSetupInvocation -Target $target -Options @{ 'apply-config' = $true; preview = $true }
            $invocation.ScriptName | Should -Be 'setup-gitlab.ps1'
            $invocation.Parameters.RepositoryFullName | Should -Be 'acme/sub/app'
            $invocation.Parameters.AccessToken | Should -Be 'token'
            $invocation.Parameters.ApplyConfig | Should -BeTrue
            $invocation.Parameters.PreviewOnly | Should -BeTrue
            Mock Invoke-Alm4dGitLabApi { @{} }
            Mock New-Alm4dRemoteSnapshot {
                [pscustomobject]@{ Descriptor = $Descriptor; StateDir = $StateDir }
            }
            $snapshot = Get-Alm4dSharedSetupSource -Target $target -SharedRepository 'acme/sub/shared' -SharedRef 'main' -StateDir $TestDrive
            $snapshot.Descriptor.Mode | Should -Be 'GitLab'
            $snapshot.Descriptor.Repository | Should -Be 'acme/sub/shared'
            { Get-Alm4dSharedSetupSource -Target $target -SharedRepository 'invalid' -SharedRef 'main' -StateDir $TestDrive } | Should -Throw '*group/project format*'

            (ConvertTo-Alm4dSharedRepositoryName -Value 'acme/sub/shared.git' -Provider GitLab) | Should -Be 'acme/sub/shared'
            $rebasePlan = Get-Alm4dSharedUpdatePlan -Target $target -Intent @{ options = @{ strategy = 'rebase' } }
            $rebasePlan.Blockers.Count | Should -Be 1
            $rebasePlan.Blockers[0] | Should -Match 'not implemented'
            Mock Resolve-Alm4dSharedUpstreamRepository { 'acme/shared' }
            Mock Resolve-Alm4dSharedUpstreamRef { 'stable' }
            $configOnly = @{ Provider = 'GitLab'; Repository = 'acme/shared'; Owner = 'acme/sub'; RepoName = 'shared'; Organization = 'acme'; Project = 'app'; Config = @{ provider = 'GitLab'; repository = 'acme/shared'; ref = 'main' } }
            $blocked = Get-Alm4dSharedUpdatePlan -Target $configOnly -Intent @{ options = @{ strategy = 'fast-forward'; backup = $false; 'upstream-ref' = 'stable' } }
            $blocked.Blockers | Should -Contain 'The configured shared repository ''acme/shared'' is the upstream repository itself and is never modified. Configure a GitLab fork or copy before updating.'
            $badConfig = @{ Provider = 'GitLab'; Repository = 'invalid'; Owner = ''; RepoName = ''; Organization = 'acme'; Project = 'app'; Config = @{ provider = 'GitLab'; repository = 'invalid'; ref = 'main' } }
            $blockedBad = Get-Alm4dSharedUpdatePlan -Target $badConfig -Intent @{ options = @{ strategy = 'fast-forward'; backup = $false; 'upstream-ref' = 'stable' } }
            $blockedBad.Blockers -join ' ' | Should -Match 'group/project format'
            $localTarget = @{ Mode = 'Local'; Provider = ''; Config = @{} }
            $localPlan = Get-Alm4dSharedCreatePlan -Target $localTarget -Intent @{ options = @{ visibility = 'private'; branch = 'main' } }
            $localPlan.Blockers -join ' ' | Should -Match 'requires a GitHub, Azure DevOps or GitLab target'

            $createTarget = @{ Mode = 'GitLab'; Provider = 'GitLab'; Repository = 'acme/sub/new-shared'; Owner = 'acme/sub'; RepoName = 'new-shared'; Organization = 'acme/sub'; Project = ''; Config = @{} }
            Mock Test-Alm4dSharedCreateTargetRepository { $false }
            Mock Resolve-Alm4dSharedUpstreamRepository { 'ALM4Dataverse/ALM4Dataverse' }
            Mock Resolve-Alm4dSharedUpstreamRef { 'stable' }
            Mock Get-Alm4dSharedCreateUpstreamCommit { ('a' * 40) }
            $createPlan = Get-Alm4dSharedCreatePlan -Target $createTarget -Intent @{ options = @{ visibility = 'private'; branch = 'main'; 'upstream-ref' = 'stable' } }
            $createPlan.Blockers.Count | Should -Be 0
            $createPlan.Actions.Count | Should -Be 2
            $createPlan.Actions[0].payload.sharedProvider | Should -Be 'GitLab'
            $createPlan.Actions[0].Summary | Should -Match 'Create GitLab project'
            $createPlan.Actions[0].payload.owner | Should -Be 'acme/sub'

            Mock Invoke-Alm4dGitLabApi {
                param($Path, $Method = 'GET', $Body, [switch]$Optional, [switch]$RawText)
                $null = @($Body, $Optional, $RawText)
                if ($Path -like 'namespaces/*') { return @{ id = 77 } }
                if ($Path -eq 'projects' -and $Method -eq 'POST') { return @{ id = '99'; path_with_namespace = 'acme/sub/new-shared'; web_url = 'https://gitlab.example.com/acme/sub/new-shared' } }
                return $null
            }
            $created = Invoke-Alm4dSharedRepositoryCreateAction -Action $createPlan.Actions[0]
            $created.Summary | Should -Match 'Created GitLab project'
            $created.SharedProvider | Should -Be 'GitLab'
            $created.RepositoryId | Should -Be '99'
        }
    }
}
