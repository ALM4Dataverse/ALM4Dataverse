[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Method', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Body', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Optional', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Arguments', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'WorkingDirectory', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'InputText', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TimeoutMilliseconds', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Organization', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Project', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'OrganizationLevel', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixtures create isolated temporary files under Pester TestDrive.')]
param()

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    $env:ALM4D_CLI_TESTING = '1'
    Import-Module (Join-Path $script:repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
    $script:moduleName = 'Alm4Dataverse.Cli'

    function New-OperationRepository {
        param([string]$Provider = 'GitHub')
        $path = Join-Path $TestDrive ("ops-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $path -Force
        $config = @"
@{
    provider = '$Provider'
    repository = 'acme/shared'
    ref = 'main'
    branches = @{
        main = @{
            developmentEnvironment = 'Dev-main'
            deploymentEnvironments = @('TEST', 'PROD')
            scheduledAnalysisEnvironments = @('TEST')
            buildValidation = @{ environmentName = ''; baselineRelease = '' }
        }
    }
    solutions = @()
}
"@
        [System.IO.File]::WriteAllText((Join-Path $path 'alm-config.psd1'), $config)
        $remoteUrl = if ($Provider -eq 'GitHub') { 'https://github.com/acme/app.git' } else { 'https://dev.azure.com/acme/MyProject/_git/app' }
        & git -C $path init --quiet | Out-Null
        & git -C $path config user.name 'Fixture'
        & git -C $path config user.email 'fixture@example.invalid'
        & git -C $path add -- alm-config.psd1 | Out-Null
        & git -C $path commit --quiet -m 'Initial configuration' | Out-Null
        & git -C $path remote add origin $remoteUrl | Out-Null
        return $path
    }
}

AfterAll {
    Remove-Item Env:\ALM4D_CLI_TESTING -ErrorAction SilentlyContinue
}

Describe 'alm4d provider operations with mocked APIs' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $script:Repo = New-OperationRepository
        $script:AzRepo = New-OperationRepository -Provider 'azDO'
    }

    It 'plans and dispatches GitHub workflows and publishes a pull request' {
        InModuleScope $script:moduleName -Parameters @{ StateDir = $script:State; RepoPath = $script:Repo } {
            param($StateDir, $RepoPath)
            Mock Get-Alm4dGitHubToken { 'test-token' }
            Mock Invoke-Alm4dGitHubApi {
                param($Endpoint, $Method, $Body, [switch]$Optional)
                if ($Endpoint -like '*/actions/workflows?*') {
                    return @{ workflows = @(
                            @{ id = 10; path = '.github/workflows/EXPORT.yml' }, @{ id = 11; path = '.github/workflows/BUILD.yml' }
                            @{ id = 12; path = '.github/workflows/COMPARE.yml' }, @{ id = 13; path = '.github/workflows/DEPLOY-main.yml' }
                        )
                    }
                }
                if ($Endpoint -like '*/dispatches' -or $Endpoint -like '*/cancel') { return $null }
                return @{}
            }
            $apply = Invoke-Alm4dCli -Arguments @('export', 'request', '--branch', 'main', '--local', $RepoPath, '--yes', '--output', 'json') -StateDir $StateDir
            $apply.ExitCode | Should -Be 0
            $apply.Envelope.data.actions[0].details.Workflow | Should -Be '.github/workflows/EXPORT.yml'
            $apply.Envelope.data.planId | Should -Not -BeNullOrEmpty

            $compareApply = Invoke-Alm4dCli -Arguments @('compare', 'request', '--branch', 'main', '--environment', 'TEST', '--local', $RepoPath, '--yes', '--output', 'json') -StateDir $StateDir
            $compareApply.ExitCode | Should -Be 0
            $compareApply.Envelope.data.actions[0].details.Inputs['target'] | Should -Be 'main / TEST'

            $deployApply = Invoke-Alm4dCli -Arguments @('deploy', 'request', '--branch', 'main', '--environment', 'TEST', '--build', 'build-7', '--local', $RepoPath, '--yes', '--output', 'json') -StateDir $StateDir
            $deployApply.ExitCode | Should -Be 0
            $deployApply.Envelope.data.actions[0].details.Inputs['target-environment'] | Should -Be 'TEST'

            $null = Invoke-Alm4dCli -Arguments @('branch', 'add', 'develop', '--dev', 'Dev-develop', '--local', $RepoPath, '--change-set', 'publish-check', '--output', 'json') -StateDir $StateDir
            $publishPlan = Invoke-Alm4dCli -Arguments @('change-set', 'plan', 'publish-check', '--local', $RepoPath, '--publish', 'pull-request', '--output', 'json') -StateDir $StateDir
            $publishPlan.ExitCode | Should -Be 0
            @($publishPlan.Envelope.data.actions | Where-Object { $_.type -eq 'repository.publish' }).Count | Should -Be 1
        }
    }

    It 'dispatches Azure DevOps pipelines with template parameters and deployment stage skips' {
        InModuleScope $script:moduleName -Parameters @{ StateDir = $script:State; RepoPath = $script:AzRepo } {
            param($StateDir, $RepoPath)
            Mock Get-Alm4dAzDoToken { 'test-token' }
            $script:azDispatchBodies = [System.Collections.Generic.List[object]]::new()
            Mock Invoke-Alm4dAzDoApi {
                param($Organization, $Project, $Path, $Method = 'GET', $Body, [switch]$Optional, [switch]$OrganizationLevel)
                if ($Path -like 'build/definitions?*') {
                    $name = if ($Path -match 'name=([^&]+)') { [uri]::UnescapeDataString($Matches[1]) } else { '' }
                    $id = switch ($name) {
                        'app-COMPARE' { 178 }
                        'app-EXPORT' { 176 }
                        'app-DEPLOY-main' { 179 }
                        default { 180 }
                    }
                    return @{ value = @([pscustomobject]@{ id = $id; name = $name }) }
                }
                $script:azDispatchBodies.Add([pscustomobject]@{ Path = $Path; Body = $Body })
                return @{ id = 501 }
            }
            $compare = Invoke-Alm4dCli -Arguments @('compare', 'request', '--branch', 'main', '--environment', 'test', '--local', $RepoPath, '--yes', '--output', 'json') -StateDir $StateDir
            $compare.ExitCode | Should -Be 0 -Because $(if ($compare.Envelope.errors) { $compare.Envelope.errors[0].message } else { 'no error' })
            $compareBody = $script:azDispatchBodies[0].Body
            $compareBody.templateParameters.analysisTarget | Should -Be 'main|TEST'

            $export = Invoke-Alm4dCli -Arguments @('export', 'request', '--branch', 'main', '--local', $RepoPath, '--yes', '--output', 'json') -StateDir $StateDir
            $export.ExitCode | Should -Be 0 -Because $(if ($export.Envelope.errors) { $export.Envelope.errors[0].message } else { 'no error' })
            $exportBody = $script:azDispatchBodies[1].Body
            $exportBody.templateParameters.commitMessage | Should -Match 'main'

            $deploy = Invoke-Alm4dCli -Arguments @('deploy', 'request', '--branch', 'main', '--environment', 'prod', '--build', '501', '--local', $RepoPath, '--yes', '--output', 'json') -StateDir $StateDir
            $deploy.ExitCode | Should -Be 0 -Because $(if ($deploy.Envelope.errors) { $deploy.Envelope.errors[0].message } else { 'no error' })
            $deployDispatch = $script:azDispatchBodies[2]
            $deployDispatch.Path | Should -Be 'pipelines/179/runs?api-version=7.1'
            $deployDispatch.Body.resources.pipelines.build.runId | Should -Be 501
            $deployDispatch.Body.stagesToSkip | Should -Be @('Deploy_TEST')
        }
    }

    It 'lists, shows, logs and cancels GitHub runs' {
        InModuleScope $script:moduleName -Parameters @{ StateDir = $script:State; RepoPath = $script:Repo } {
            param($StateDir, $RepoPath)
            Mock Get-Alm4dGitHubToken { 'test-token' }
            Mock Invoke-Alm4dGitHubApi {
                param($Endpoint, $Method = 'GET', $Body, [switch]$Optional)
                if ($Endpoint -like '*/actions/runs?per_page=*') {
                    return @{ workflow_runs = @([pscustomobject]@{ id = 100; name = 'EXPORT'; head_branch = 'main'; status = 'completed'; conclusion = 'success'; html_url = 'https://example.invalid/run/100'; created_at = '2026-01-01T00:00:00Z' }) }
                }
                if ($Endpoint -match '/actions/runs/100$') {
                    return [pscustomobject]@{ id = 100; name = 'EXPORT'; head_branch = 'main'; status = 'completed'; conclusion = 'success'; html_url = 'https://example.invalid/run/100'; created_at = '2026-01-01T00:00:00Z' }
                }
                return $null
            }
            Mock Invoke-Alm4dProcess {
                param($FilePath, $Arguments, $WorkingDirectory, $InputText, $TimeoutMilliseconds)
                if ($FilePath -eq 'git') { $out = (& git @Arguments 2>&1 | Out-String); return [pscustomobject]@{ ExitCode = $LASTEXITCODE; StdOut = $out; StdErr = ''; Available = $true } }
                if ($FilePath -eq 'gh' -and $Arguments[0] -eq 'run') { return [pscustomobject]@{ ExitCode = 0; StdOut = "line one`nline two"; StdErr = ''; Available = $true } }
                return [pscustomobject]@{ ExitCode = 1; StdOut = ''; StdErr = 'mocked'; Available = $true }
            }
            $list = Invoke-Alm4dCli -Arguments @('run', 'list', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $list.ExitCode | Should -Be 0
            $list.Envelope.data.runs[0].Id | Should -Be '100'
            $show = Invoke-Alm4dCli -Arguments @('run', 'show', '100', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $show.ExitCode | Should -Be 0 -Because $(if ($show.Envelope.errors) { $show.Envelope.errors[0].message } else { 'no error' })
            $logs = Invoke-Alm4dCli -Arguments @('run', 'logs', '100', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $logs.ExitCode | Should -Be 0
            ($logs.Envelope.data.logs -join "`n") | Should -Match 'line one'
            $watch = Invoke-Alm4dCli -Arguments @('run', 'watch', '100', '--follow', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $watch.ExitCode | Should -Be 0
            $cancelApply = Invoke-Alm4dCli -Arguments @('run', 'cancel', '100', '--local', $RepoPath, '--yes', '--output', 'json') -StateDir $StateDir
            $cancelApply.ExitCode | Should -Be 0
        }
    }

    It 'queries and applies GitHub environment values and settings' {
        InModuleScope $script:moduleName -Parameters @{ StateDir = $script:State; RepoPath = $script:Repo; Drive = $TestDrive } {
            param($StateDir, $RepoPath, $Drive)
            $script:githubApiCalls = [System.Collections.Generic.List[object]]::new()
            Mock Get-Alm4dGitHubToken { 'test-token' }
            Mock Invoke-Alm4dGitHubApi {
                param($Endpoint, $Method = 'GET', $Body, [switch]$Optional)
                $script:githubApiCalls.Add([pscustomobject]@{ Endpoint = $Endpoint; Method = $Method })
                if ($Endpoint -like '*/environments/*/variables' -and $Method -eq 'GET') { return @{ variables = @([pscustomobject]@{ name = 'DATAVERSE_URL'; value = 'https://example.crm.dynamics.com' }) } }
                if ($Endpoint -like '*/environments/*/secrets' -and $Method -eq 'GET') { return @{ secrets = @([pscustomobject]@{ name = 'CLIENT_SECRET' }) } }
                if ($Endpoint -like '*/environments/*/variables/*' -and $Method -eq 'PATCH') { return @{} }
                if ($Endpoint -like '*/environments/*/variables') { return @{} }
                return @{}
            }
            Mock Invoke-Alm4dProcess {
                param($FilePath, $Arguments, $WorkingDirectory, $InputText, $TimeoutMilliseconds)
                if ($FilePath -eq 'git') { $out = (& git @Arguments 2>&1 | Out-String); return [pscustomobject]@{ ExitCode = $LASTEXITCODE; StdOut = $out; StdErr = ''; Available = $true } }
                if ($FilePath -eq 'gh' -and $Arguments[0] -eq 'secret') { return [pscustomobject]@{ ExitCode = 0; StdOut = ''; StdErr = ''; Available = $true } }
                return [pscustomobject]@{ ExitCode = 1; StdOut = ''; StdErr = 'mocked'; Available = $true }
            }
            $values = Invoke-Alm4dCli -Arguments @('value', 'list', '--environment', 'TEST', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $values.ExitCode | Should -Be 0 -Because $(if ($values.Envelope.errors) { $values.Envelope.errors[0].message } else { 'no error' })
            @($values.Envelope.data.values | Where-Object { $_.Kind -eq 'secret' })[0].Value | Should -Be '(hidden)'
            $secretFile = Join-Path $Drive 'secret.txt'
            Set-Content -LiteralPath $secretFile -Value 'secret-value' -NoNewline
            $valueChangeSet = 'value-actions'
            $null = Invoke-Alm4dCli -Arguments @('value', 'set', 'DATAVERSE_URL', '--environment', 'TEST', '--value', 'https://example.crm.dynamics.com', '--local', $RepoPath, '--change-set', $valueChangeSet, '--output', 'json') -StateDir $StateDir
            $null = Invoke-Alm4dCli -Arguments @('value', 'set', 'CLIENT_SECRET', '--environment', 'TEST', '--secret', '--secret-file', $secretFile, '--change-set', $valueChangeSet, '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $null = Invoke-Alm4dCli -Arguments @('value', 'unset', 'DATAVERSE_URL', '--environment', 'TEST', '--change-set', $valueChangeSet, '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $null = Invoke-Alm4dCli -Arguments @('value', 'unset', 'CLIENT_SECRET', '--environment', 'TEST', '--change-set', $valueChangeSet, '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $apply = Invoke-Alm4dCli -Arguments @('change-set', 'apply', $valueChangeSet, '--yes', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $apply.ExitCode | Should -Be 0 -Because $(if ($apply.Envelope.errors) { $apply.Envelope.errors[0].message } elseif ($apply.Envelope.data.actions) { ($apply.Envelope.data.actions | ForEach-Object { $_.summary }) -join '; ' } else { 'no detail' })
            @($script:githubApiCalls | Where-Object { $_.Method -eq 'DELETE' -and $_.Endpoint -like '*/environments/TEST/variables/DATAVERSE_URL' }).Count | Should -Be 1
            @($script:githubApiCalls | Where-Object { $_.Method -eq 'DELETE' -and $_.Endpoint -like '*/environments/TEST/secrets/CLIENT_SECRET' }).Count | Should -Be 1
        }
    }

    It 'dispatches and manages Azure DevOps runs, approvals, values and identities' {
        InModuleScope $script:moduleName -Parameters @{ StateDir = $script:State; RepoPath = $script:AzRepo } {
            param($StateDir, $RepoPath)
            $script:approvalId = '11111111-1111-1111-1111-111111111111'
            $script:approvalPatchBodies = [System.Collections.Generic.List[object]]::new()
            $script:cancelBodies = [System.Collections.Generic.List[object]]::new()
            $script:variableGroupBodies = [System.Collections.Generic.List[object]]::new()
            $script:projectBodies = [System.Collections.Generic.List[object]]::new()
            $script:extensionPutCount = 0
            Mock Get-Alm4dAzDoToken { 'test-pat' }
            Mock Invoke-Alm4dAzDoApi {
                param($Organization, $Project, $Path, $Method, $Body, [switch]$Optional, [switch]$OrganizationLevel)
                if ($Path -like 'build/definitions*') { return @{ value = @([pscustomobject]@{ id = 42; name = 'app-EXPORT' }) } }
                if ($Path -like 'build/builds?*' -and $Method -eq 'POST') { return [pscustomobject]@{ id = 501 } }
                if ($Path -match 'build/builds/\d+\?' -and $Method -eq 'PATCH') { $script:cancelBodies.Add([pscustomobject]@{ Path = $Path; Body = $Body }); return @{} }
                if ($Path -like 'build/builds?$top*') {
                    return @{ value = @(
                            @{ id = 502; sourceBranch = 'refs/heads/main'; status = 'inProgress'; queueTime = '2026-01-02T00:00:00Z'; definition = @{ name = 'app-EXPORT' } }
                            @{ id = 501; sourceBranch = 'refs/heads/main'; status = 'completed'; result = 'succeeded'; queueTime = '2026-01-01T00:00:00Z'; definition = @{ name = 'app-EXPORT' }; _links = @{ web = @{ href = 'https://example.invalid/build/501' } } }
                        ) }
                }
                if ($Path -match 'build/builds/501\?') { return @{ id = 501; sourceBranch = 'refs/heads/main'; status = 'completed'; result = 'succeeded'; definition = @{ name = 'app-EXPORT' } } }
                if ($Path -like 'build/builds/501/timeline*') {
                    return @{ records = @(
                            @{ id = 'stage-1'; type = 'Stage'; name = 'Analyze main / TEST' }
                            @{ id = 'checkpoint-1'; type = 'Checkpoint'; parentId = 'stage-1' }
                            @{ id = $script:approvalId; type = 'Checkpoint.Approval'; parentId = 'checkpoint-1' }
                            @{ type = 'Task'; message = 'Deployment finished' }
                        ) }
                }
                if ($Path -like 'build/builds/502/timeline*') {
                    return @{ records = @(
                            @{ id = 'stage-2'; type = 'Stage'; name = 'Deploy_TEST' }
                            @{ id = 'checkpoint-2'; type = 'Checkpoint'; parentId = 'stage-2' }
                            @{ id = '22222222-2222-2222-2222-222222222222'; type = 'Checkpoint.Approval'; parentId = 'checkpoint-2' }
                        ) }
                }
                if ($Path -like 'pipelines/approvals?state=pending*') {
                    return @{ value = @(
                            @{ id = $script:approvalId; status = 'pending'; createdOn = '2026-01-02T00:00:00Z'; pipeline = @{ id = '178'; name = 'app-COMPARE'; owner = @{ id = 501 } } }
                            @{ id = '22222222-2222-2222-2222-222222222222'; status = 'pending'; createdDate = '2026-01-01T00:00:00Z'; createdBy = @{ displayName = 'Alice' }; pipeline = @{ id = '179'; name = 'app-DEPLOY-main'; owner = @{ id = 502 } } }
                        ) }
                }
                if ($Path -like 'pipelines/approvals?api-version*' -and $Method -eq 'PATCH') { $script:approvalPatchBodies.Add($Body); return @{} }
                if ($Path -like 'distributedtask/variablegroups?groupName*') {
                    if ($Path -match 'STAGE') { return @{ value = @() } }
                    return @{ value = @(@{ id = 5; name = 'Environment-TEST'; variables = @{ DATAVERSE_URL = @{ value = 'https://example.crm.dynamics.com' }; CLIENT_SECRET = @{ value = ''; isSecret = $true } } }) }
                }
                if ($Path -like 'distributedtask/variablegroups/5?*' -and $Method -eq 'GET') {
                    return @{ id = 5; name = 'Environment-TEST'; variableGroupProjectReferences = @(@{ name = 'Environment-TEST'; projectReference = @{ id = 'project-id' } }); variables = @{ DATAVERSE_URL = @{ value = 'https://example.crm.dynamics.com' }; CLIENT_SECRET = @{ value = ''; isSecret = $true } } }
                }
                if ($Path -like 'distributedtask/variablegroups*') { $script:variableGroupBodies.Add([pscustomobject]@{ Path = $Path; Method = $Method; Body = $Body }); return @{} }
                if ($Path -like 'distributedtask/environments?*') { return @{ value = @([pscustomobject]@{ id = 9; name = 'TEST' }) } }
                if ($Path -like 'distributedtask/environments*') { return @{} }
                if ($Path -like 'process/processes?*') { return @{ value = @(@{ id = 'agile-process'; name = 'Agile' }, @{ id = 'scrum-process'; name = 'Scrum' }) } }
                if ($Path -like 'projects?*') {
                    if ($Method -eq 'POST') { $script:projectBodies.Add($Body) }
                    return @{ id = 'project-id' }
                }
                if ($Path -like 'projects/*?api-version=*' -or $Path -like 'projects/*') { return @{ id = 'project-id' } }
                if ($Path -like 'git/repositories*') { return @{} }
                if ($Path -like 'https://extmgmt.dev.azure.com/*installedextensionsbyname*') {
                    if ($Method -eq 'GET') { return @{ extensionId = 'alm4d' } }
                    if ($Method -eq 'PUT') { $script:extensionPutCount++; return @{} }
                    return @{}
                }
                return @{}
            }
            Mock Get-Alm4dGraphToken { 'graph-token' }
            Mock Invoke-Alm4dGraphApi {
                param($Path, $Method, $Body, [switch]$Optional)
                if ($Path -like 'applications?*') { return @{ value = @([pscustomobject]@{ id = 'object-1'; appId = 'app-1'; displayName = 'deploy-test'; tenantId = 'tenant-1' }) } }
                if ($Path -like 'servicePrincipals?*') { return @{ value = @([pscustomobject]@{ id = 'sp-1'; appId = 'app-1' }) } }
                if ($Path -like 'applications/*/federatedIdentityCredentials?*') { return @{ value = @() } }
                return @{}
            }
            Mock Invoke-Alm4dProcess {
                param($FilePath, $Arguments, $WorkingDirectory, $InputText, $TimeoutMilliseconds)
                if ($FilePath -eq 'git') { $out = (& git @Arguments 2>&1 | Out-String); return [pscustomobject]@{ ExitCode = $LASTEXITCODE; StdOut = $out; StdErr = ''; Available = $true } }
                if ($FilePath -eq 'az' -and $Arguments[0] -eq 'account') { return [pscustomobject]@{ ExitCode = 0; StdOut = 'tenant-1'; StdErr = ''; Available = $true } }
                return [pscustomobject]@{ ExitCode = 1; StdOut = ''; StdErr = 'mocked'; Available = $true }
            }
            function Invoke-Local([string[]]$Arguments) {
                return (Invoke-Alm4dCli -Arguments ($Arguments + @('--local', $RepoPath, '--output', 'json')) -StateDir $StateDir)
            }
            $apply = Invoke-Local @('export', 'request', '--branch', 'main', '--yes')
            $apply.ExitCode | Should -Be 0 -Because $(if ($apply.Envelope.data.actions) { $apply.Envelope.data.actions[0].summary } elseif ($apply.Envelope.errors) { $apply.Envelope.errors[0].message } else { 'no detail' })

            $list = Invoke-Local @('run', 'list')
            $list.ExitCode | Should -Be 0
            $list.Envelope.data.runs[0].Id | Should -Be '502'
            $list.Envelope.data.runs[0].Result | Should -Be ''
            $show = Invoke-Local @('run', 'show', '501')
            $show.ExitCode | Should -Be 0
            $logs = Invoke-Local @('run', 'logs', '501')
            ($logs.Envelope.data.logs -join "`n") | Should -Match 'Deployment finished'

            $approvals = Invoke-Local @('approval', 'list')
            $approvals.Envelope.data.approvals[0].Id | Should -Be $script:approvalId
            $approvals.Envelope.data.approvals[0].Environment | Should -Be 'TEST'
            $approvals.Envelope.data.approvals[0].CreatedAt | Should -Be '2026-01-02T00:00:00Z'
            $approvals.Envelope.data.approvals[1].Environment | Should -Be 'TEST'
            $approvals.Envelope.data.approvals[1].CreatedBy | Should -Be 'Alice'
            $approvals.Envelope.data.approvals[1].CreatedAt | Should -Be '2026-01-01T00:00:00Z'
            $approvalShow = Invoke-Local @('approval', 'show', $script:approvalId)
            $approvalShow.ExitCode | Should -Be 0

            $values = Invoke-Local @('value', 'list', '--environment', 'TEST')
            @($values.Envelope.data.values | Where-Object { $_.Kind -eq 'secret' })[0].Value | Should -Be '(hidden)'
            $identities = Invoke-Local @('identity', 'list')
            $identities.Envelope.data.identities[0].Name | Should -Be 'deploy-test'
            $identityShow = Invoke-Local @('identity', 'show', 'deploy-test')
            $identityShow.ExitCode | Should -Be 0

            $idChangeSet = 'az-provider'
            $null = Invoke-Local @('identity', 'add', 'deploy-test', '--change-set', $idChangeSet)
            $null = Invoke-Local @('identity', 'bind', 'deploy-test', '--environment', 'TEST', '--service-account', 'svc@example.com', '--change-set', $idChangeSet)
            $null = Invoke-Local @('identity', 'remove', 'deploy-test', '--change-set', $idChangeSet)
            $null = Invoke-Local @('environment', 'add', 'STAGE', '--branch', 'main', '--order', '2', '--dataverse', 'https://example.crm.dynamics.com', '--change-set', $idChangeSet)
            $null = Invoke-Local @('environment', 'set', 'TEST', '--branch', 'main', '--reviewer', 'alice', '--compare-schedule', 'on', '--change-set', $idChangeSet)
            $null = Invoke-Local @('environment', 'remove', 'PROD', '--branch', 'main', '--change-set', $idChangeSet)
            $idApply = Invoke-Alm4dCli -Arguments @('change-set', 'apply', $idChangeSet, '--yes', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $idApply.ExitCode | Should -Be 0 -Because $(if ($idApply.Envelope.errors) { $idApply.Envelope.errors[0].message } elseif ($idApply.Envelope.data.actions) { ($idApply.Envelope.data.actions | ForEach-Object { "$($_.type): $($_.summary)" }) -join '; ' } else { 'no detail' })
            @($idApply.Envelope.data.actions).Count | Should -BeGreaterThan 4
            $variableGroupUpdates = @($script:variableGroupBodies | Where-Object { $_.Method -eq 'PUT' -and $_.Body.name -eq 'Environment-TEST' })
            $variableGroupUpdates.Count | Should -BeGreaterThan 0
            $variableGroupUpdates[0].Body.type | Should -Be 'Vsts'
            $variableGroupUpdates[0].Body.variableGroupProjectReferences[0].projectReference.id | Should -Be 'project-id'
            $variableGroupCreate = @($script:variableGroupBodies | Where-Object { $_.Method -eq 'POST' -and $_.Body.name -eq 'Environment-STAGE' })
            $variableGroupCreate.Count | Should -Be 1
            $variableGroupCreate[0].Body.type | Should -Be 'Vsts'
            $variableGroupCreate[0].Body.variableGroupProjectReferences[0].projectReference.id | Should -Be 'project-id'

            foreach ($command in @(
                    @('run', 'cancel', '501'), @('approval', 'approve', $script:approvalId), @('approval', 'reject', $script:approvalId, '--reason', 'not ready')
                )) {
                $actionApply = Invoke-Local ($command + @('--yes'))
                $detail = if ($actionApply.Envelope.errors) { $actionApply.Envelope.errors[0].message } elseif ($actionApply.Envelope.data.actions) { ($actionApply.Envelope.data.actions | ForEach-Object { $_.summary }) -join '; ' } else { 'no detail' }
                $actionApply.ExitCode | Should -Be 0 -Because "$($command -join ' '): $detail"
            }
            $script:approvalPatchBodies.Count | Should -Be 2
            @($script:approvalPatchBodies | ForEach-Object { $_[0].approvalId }) | Should -Be @($script:approvalId, $script:approvalId)
            @($script:approvalPatchBodies | ForEach-Object { $_[0].status }) | Should -Be @('approved', 'rejected')
            $script:cancelBodies.Count | Should -Be 1
            $script:cancelBodies[0].Body.status | Should -Be 'cancelling'

            $repoStage = Invoke-Alm4dCli -Arguments @('repo', 'create', '--github', 'acme/new-app', '--visibility', 'private', '--change-set', 'repo-create', '--output', 'json') -StateDir $StateDir
            $repoStage.ExitCode | Should -Be 0
            $projectApply = Invoke-Alm4dCli -Arguments @('provider', 'project', 'create', 'acme/NewProject', '--azdo', 'acme/NewProject/app', '--process', 'Agile', '--yes', '--output', 'json') -StateDir $StateDir
            $projectApply.ExitCode | Should -Be 0
            @($script:projectBodies)[0].capabilities.processTemplate.templateTypeId | Should -Be 'agile-process'
            $extensionApply = Invoke-Alm4dCli -Arguments @('provider', 'extension', 'ensure', '--organization', 'acme', '--extension', 'alm4d', '--azdo', 'acme/NewProject/app', '--yes', '--output', 'json') -StateDir $StateDir
            $extensionApply.ExitCode | Should -Be 0
            @($extensionApply.Envelope.data.actions)[0].details.AlreadyInstalled | Should -BeTrue
            $script:extensionPutCount | Should -Be 0
            $unknownProcess = Invoke-Alm4dCli -Arguments @('provider', 'project', 'create', 'acme/OtherProject', '--azdo', 'acme/OtherProject/app', '--process', 'MissingProcess', '--yes', '--output', 'json') -StateDir $StateDir
            $unknownProcess.ExitCode | Should -Be 5
            @($unknownProcess.Envelope.data.actions)[0].status | Should -Be 'failed'
            @($unknownProcess.Envelope.data.actions)[0].summary | Should -Match "MissingProcess' was not found"
        }
    }

    It 'stops a plan after an action fails and resumes only the unfinished actions' {
        InModuleScope $script:moduleName -Parameters @{ StateDir = $script:State; RepoPath = $script:Repo } {
            param($StateDir, $RepoPath)
            $script:setValueAttempts = 0
            Mock Set-Alm4dProviderValue {
                $script:setValueAttempts++
                if ($script:setValueAttempts -eq 1) { throw 'simulated provider failure' }
            }
            $stageOne = Invoke-Alm4dCli -Arguments @('value', 'set', 'FIRST', '--environment', 'TEST', '--value', 'one', '--change-set', 'stop-on-failure', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $stageOne.ExitCode | Should -Be 0 -Because $(if ($stageOne.Envelope.errors) { $stageOne.Envelope.errors[0].message } else { 'no error' })
            $stageTwo = Invoke-Alm4dCli -Arguments @('value', 'set', 'SECOND', '--environment', 'TEST', '--value', 'two', '--change-set', 'stop-on-failure', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $stageTwo.ExitCode | Should -Be 0 -Because $(if ($stageTwo.Envelope.errors) { $stageTwo.Envelope.errors[0].message } else { 'no error' })
            $plan = Invoke-Alm4dCli -Arguments @('change-set', 'plan', 'stop-on-failure', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $plan.ExitCode | Should -Be 0 -Because $(if ($plan.Envelope.errors) { $plan.Envelope.errors[0].message } else { 'no error' })
            @($plan.Envelope.data.actions).Count | Should -Be 2

            $apply = Invoke-Alm4dCli -Arguments @('apply', $plan.Envelope.data.planId, '--yes', '--output', 'json') -StateDir $StateDir
            $apply.ExitCode | Should -Be 5
            $actions = @($apply.Envelope.data.actions)
            $actions[0].status | Should -Be 'failed'
            $actions[0].retryable | Should -BeTrue
            $actions[1].status | Should -Be 'not_run'
            $script:setValueAttempts | Should -Be 1

            $resume = Invoke-Alm4dCli -Arguments @('apply', $plan.Envelope.data.planId, '--resume', '--yes', '--output', 'json') -StateDir $StateDir
            $resume.ExitCode | Should -Be 0 -Because $(if ($resume.Envelope.errors) { $resume.Envelope.errors[0].message } else { 'no error' })
            @($resume.Envelope.data.actions | Where-Object { $_.status -eq 'applied' }).Count | Should -Be 2
            $script:setValueAttempts | Should -Be 3
        }
    }

    It 'reports auth status and diagnostics with mocked credentials' {
        InModuleScope $script:moduleName -Parameters @{ StateDir = $script:State; RepoPath = $script:Repo } {
            param($StateDir, $RepoPath)
            Mock Get-Alm4dGitHubToken { 'token' }
            Mock Get-Alm4dAzDoToken { 'token' }
            Mock Invoke-Alm4dProcess {
                param($FilePath,$Arguments,$WorkingDirectory,$InputText,$TimeoutMilliseconds)
                if ($FilePath -eq 'pac') { return [pscustomobject]@{ ExitCode=0; StdOut="Microsoft PowerPlatform CLI`nVersion: 2.17.1+test"; StdErr=''; Available=$true } }
                return [pscustomobject]@{ ExitCode=0; StdOut='version 1.0'; StdErr=''; Available=$true }
            }
            $auth = Invoke-Alm4dCli -Arguments @('auth', 'status', '--output', 'json') -StateDir $StateDir
            $auth.ExitCode | Should -Be 0
            $auth.Envelope.data.providers.Count | Should -Be 2
            $doctor = Invoke-Alm4dCli -Arguments @('doctor', '--output', 'json') -StateDir $StateDir
            $doctor.ExitCode | Should -Be 0
            $doctor.Envelope.data.findings.Count | Should -BeGreaterThan 2
            $pacFinding = @($doctor.Envelope.data.findings | Where-Object { $_.Area -eq 'tools' -and $_.Check -eq 'pac' }) | Select-Object -First 1
            $pacFinding.Status | Should -Be 'ok'
            $pacFinding.Detail | Should -Be '2.17.1+test'
            Should -Invoke Invoke-Alm4dProcess -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'pac' -and ($Arguments -contains 'help') }
            $doctorTarget = Invoke-Alm4dCli -Arguments @('doctor', '--scope', 'config,provider,dataverse', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $doctorTarget.ExitCode | Should -Be 0
            Should -Invoke Invoke-Alm4dProcess -Times 2 -Exactly -ParameterFilter { $FilePath -eq 'pac' -and ($Arguments -contains 'help') }
        }
    }
}
