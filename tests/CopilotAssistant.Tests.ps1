BeforeAll {
    $script:repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $script:repoRoot 'setup/setup-common.ps1')
    $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('copilot-assistant-' + [guid]::NewGuid().ToString('n'))
    [void][System.IO.Directory]::CreateDirectory($script:tempRoot)
    $script:originalHome = $env:ALM4DATAVERSE_COPILOT_HOME
    $script:originalSidecar = $env:ALM4DATAVERSE_COPILOT_SIDECAR
    $script:originalLoader = $env:ALM4DATAVERSE_COPILOT_LOADER
    $script:originalDependencies = $env:ALM4DATAVERSE_COPILOT_DEPENDENCIES
    $script:originalReferenceDirectory = $env:ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY
    $script:originalFake = $env:COPILOT_SIDECAR_FAKE
    $script:originalFakeAuth = $env:COPILOT_SIDECAR_FAKE_AUTH
    $script:originalDisabled = $env:ALM4DATAVERSE_COPILOT_DISABLED
    $script:originalMcpBridge = $env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE
    $script:originalMcpLoader = $env:ALM4DATAVERSE_COPILOT_MCP_LOADER
    $env:ALM4DATAVERSE_COPILOT_HOME = $script:tempRoot
}

AfterAll {
    Stop-SetupCopilotMcpHttpServer
    Stop-SetupCopilotSidecar
    $env:ALM4DATAVERSE_COPILOT_HOME = $script:originalHome
    $env:ALM4DATAVERSE_COPILOT_SIDECAR = $script:originalSidecar
    $env:ALM4DATAVERSE_COPILOT_LOADER = $script:originalLoader
    $env:ALM4DATAVERSE_COPILOT_DEPENDENCIES = $script:originalDependencies
    $env:ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY = $script:originalReferenceDirectory
    $env:COPILOT_SIDECAR_FAKE = $script:originalFake
    $env:COPILOT_SIDECAR_FAKE_AUTH = $script:originalFakeAuth
    $env:ALM4DATAVERSE_COPILOT_DISABLED = $script:originalDisabled
    $env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE = $script:originalMcpBridge
    $env:ALM4DATAVERSE_COPILOT_MCP_LOADER = $script:originalMcpLoader
    Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Copilot assistant' {
BeforeEach {
    Stop-SetupCopilotMcpHttpServer
    Stop-SetupCopilotSidecar
    $script:SetupCopilotUiState = $null
    $script:SetupCopilotContext = $null
    $script:SetupCopilotModelSource = 'auto'
    $script:SetupCopilotSettingsLoaded = $false
    $script:SetupCopilotDeviceFlowPending = $false
    $script:SetupCopilotByokOverride = $null
    $script:SetupCopilotByokDraft = $null
    $script:SetupCopilotPreferredModel = ''
    $script:SetupCopilotRepositoryRoot = ''
    $script:SetupCopilotPendingPlanData = @{}
    $script:SetupCopilotSetupMode = ''
    $script:SetupCopilotSetupOverview = $null
    $script:SetupCopilotActivePromptChoiceState = $null
    $script:SetupCopilotPromptPlanTokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $script:SetupCopilotOperatorConfirmations = @()
    $script:SetupCopilotOperatorConfirmationPrompts = @{}
    $script:SetupCopilotAgentResumeAfterPrompt = $false
    $script:SetupCopilotAgentTurnCount = 0
    $script:SetupCopilotMcpInfo = $null
    $script:SetupCopilotMcpHttpError = ''
    foreach ($byokVariable in @('ALM4DATAVERSE_BYOK_BASE_URL', 'ALM4DATAVERSE_BYOK_MODEL', 'ALM4DATAVERSE_BYOK_API_KEY', 'ALM4DATAVERSE_BYOK_API_KEY_COMMAND', 'ALM4DATAVERSE_BYOK_TYPE', 'ALM4DATAVERSE_BYOK_PROVIDER', 'ALM4DATAVERSE_BYOK_WIRE_API', 'ALM4DATAVERSE_BYOK_AZURE_API_VERSION')) {
        Remove-Item -Path ("Env:$byokVariable") -ErrorAction SilentlyContinue
    }
    $env:ALM4DATAVERSE_COPILOT_DISABLED = $null
    $env:COPILOT_SIDECAR_FAKE = '1'
    $env:COPILOT_SIDECAR_FAKE_AUTH = $null
    $env:ALM4DATAVERSE_COPILOT_SIDECAR = Join-Path $script:repoRoot 'setup/copilot/sidecar/CopilotSidecarHelper.cs'
    $env:ALM4DATAVERSE_COPILOT_LOADER = Join-Path $script:repoRoot 'setup/copilot/loader.ps1'
    $env:ALM4DATAVERSE_COPILOT_DEPENDENCIES = $null
    $env:ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY = $null
    $env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE = Join-Path $script:repoRoot 'setup/copilot/mcp/CopilotMcpBridgeHelper.cs'
    $env:ALM4DATAVERSE_COPILOT_MCP_LOADER = $null
    $copilotHome = Join-Path $script:tempRoot ([guid]::NewGuid().ToString('n'))
    $env:ALM4DATAVERSE_COPILOT_HOME = $copilotHome
}

Describe 'Copilot preference and consent' {
    It 'is off by default and persists an opt-in privately' {
        (Get-SetupCopilotPreference).Enabled | Should -BeFalse
        Set-SetupCopilotPreference -Enabled $true
        $preference = Get-SetupCopilotPreference
        $preference.Enabled | Should -BeTrue
        $preference.ConsentVersion | Should -Be 1
        Set-SetupCopilotPreference -Enabled $false
        (Get-SetupCopilotPreference).Enabled | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $env:ALM4DATAVERSE_COPILOT_HOME 'preference.json') | Should -BeFalse
    }

    It 'does not allow a local policy to be overridden by enabling' {
        Set-SetupCopilotPreference -Enabled $true
        $env:ALM4DATAVERSE_COPILOT_DISABLED = '1'
        (Get-SetupCopilotPreference).Enabled | Should -BeFalse
        { Set-SetupCopilotPreference -Enabled $true } | Should -Throw '*disabled by local policy*'
        $env:ALM4DATAVERSE_COPILOT_DISABLED = $null
    }

    It 'keeps MCP consent independent from the built-in assistant preference' {
        Set-SetupCopilotMcpPreference -Enabled $true
        $preference = Get-SetupCopilotPreference
        $preference.Enabled | Should -BeFalse
        $preference.McpEnabled | Should -BeTrue
        Set-SetupCopilotPreference -Enabled $true
        $preference = Get-SetupCopilotPreference
        $preference.Enabled | Should -BeTrue
        $preference.McpEnabled | Should -BeTrue
        Set-SetupCopilotPreference -Enabled $false
        $preference = Get-SetupCopilotPreference
        $preference.Enabled | Should -BeFalse
        $preference.McpEnabled | Should -BeTrue
        Set-SetupCopilotMcpPreference -Enabled $false
        Test-Path -LiteralPath (Join-Path $env:ALM4DATAVERSE_COPILOT_HOME 'preference.json') | Should -BeFalse
    }

    It 'ignores corrupt preference files' {
        $copilotHome = $env:ALM4DATAVERSE_COPILOT_HOME
        [void][System.IO.Directory]::CreateDirectory($copilotHome)
        Set-Content -LiteralPath (Join-Path $copilotHome 'preference.json') -Value '{not json'
        (Get-SetupCopilotPreference).Enabled | Should -BeFalse
    }
}

Describe 'External MCP assistant option' {
    It 'enables MCP access without enabling the built-in assistant and exposes safe context' {
        Set-SetupCopilotContext -Surface 'Test dashboard' -Context @{ branch = 'develop'; token = 'hidden' } -Actions @([pscustomobject]@{
                Id = 'export-1'; Title = 'Start EXPORT'; Summary = 'Start export'; Risk = 'normal'; RequiresConfirmation = $false; Payload = @{ operation = 'export' }
            })
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable-mcp' })
        $preference = Get-SetupCopilotPreference
        $preference.Enabled | Should -BeFalse
        $preference.McpEnabled | Should -BeTrue
        $state = Get-SetupCopilotUiState
        $state.mcpEnabled | Should -BeTrue
        $state.mcpHttpUrl | Should -Match '^http://127\.0\.0\.1:\d+/mcp$'
        $state.mcpHttpToken | Should -Not -BeNullOrEmpty
        $state.mcpHttpToken.Length | Should -BeGreaterThan 32
        @($state.Keys) | Should -Not -Contain 'mcpCommand'

        $bridge = Get-SetupCopilotAssistantBridgeState
        $bridge.enabled | Should -BeTrue
        $bridge.surface | Should -Be 'Test dashboard'
        $bridge.context.Contains('token') | Should -BeFalse
        ($bridge.actions | ConvertTo-Json -Depth 6) | Should -Not -Match 'payload'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'disable-mcp' })
        (Get-SetupCopilotPreference).McpEnabled | Should -BeFalse
        (Get-SetupCopilotAssistantBridgeState).enabled | Should -BeFalse
        $state = Get-SetupCopilotUiState
        $state.Contains('mcpHttpUrl') | Should -BeFalse
        $state.Contains('mcpHttpToken') | Should -BeFalse
    }

    It 'accepts an external proposal only through the registered catalogue and shows it for user approval' {
        Set-SetupCopilotContext -Surface 'Test dashboard' -Context @{} -Actions @([pscustomobject]@{
                Id = 'export-1'; Title = 'Start EXPORT'; Summary = 'Start export'; Risk = 'normal'; RequiresConfirmation = $false; Payload = @{ operation = 'export' }
            })
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable-mcp' })
        $proposal = [pscustomobject]@{
            operation = 'propose-external'; requestId = 'req-1'; summary = 'Export develop'
            steps = @([pscustomobject]@{ actionId = 'export-1'; reason = 'User asked to export.' })
        }
        Invoke-SetupCopilotUiAction -Action $proposal
        $state = Get-SetupCopilotUiState
        $state.plan.steps.Count | Should -Be 1
        $state.plan.steps[0].actionId | Should -Be 'export-1'
        $state.mcpResult.status | Should -Be 'pending'
        $state.mcpResult.requestId | Should -Be 'req-1'
        ($state.plan | ConvertTo-Json -Depth 8) | Should -Not -Match 'payload'

        $bad = [pscustomobject]@{
            operation = 'propose-external'; requestId = 'req-2'; summary = 'Bad'
            steps = @([pscustomobject]@{ actionId = 'unknown'; reason = 'No' })
        }
        $state.plan.id | Should -Not -BeNullOrEmpty
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'dismiss-plan' })
        (Get-SetupCopilotUiState).lastPlan.status | Should -Be 'rejected'
        (Get-SetupCopilotUiState).status | Should -Be 'off'
        Invoke-SetupCopilotUiAction -Action $bad
        $state = Get-SetupCopilotUiState
        $state.mcpResult.status | Should -Be 'error'
        $state.mcpResult.requestId | Should -Be 'req-2'
        $state.plan | Should -BeNullOrEmpty
    }

    It 'accepts external repository file edit proposals and clears pending content when dismissed' {
        $repo = Join-Path $script:tempRoot ('mcp-repo-' + [guid]::NewGuid().ToString('n'))
        [void][System.IO.Directory]::CreateDirectory($repo)
        try {
            Set-SetupCopilotRepositoryRoot -Path $repo
            Set-SetupCopilotContext -Surface 'Test dashboard' -Context @{} -Actions @()
            Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable-mcp' })
            Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{
                    operation = 'propose-external'; requestId = 'req-file'; summary = 'Add hook'
                    fileEdits = @([pscustomobject]@{ path = 'hooks/pre-deploy.ps1'; content = 'Write-Host ready'; reason = 'Add hook' })
                })
            $state = Get-SetupCopilotUiState
            $state.plan.steps.Count | Should -Be 0
            $state.plan.fileEdits.Count | Should -Be 1
            $state.plan.fileEdits[0].path | Should -Be 'hooks/pre-deploy.ps1'
            ($state.plan | ConvertTo-Json -Depth 8) | Should -Not -Match 'Write-Host ready'
            $planId = [string]$state.plan.id
            $script:SetupCopilotPendingPlanData.ContainsKey($planId) | Should -BeTrue

            Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'dismiss-plan' })
            $script:SetupCopilotPendingPlanData.ContainsKey($planId) | Should -BeFalse
            (Get-SetupCopilotUiState).plan | Should -BeNullOrEmpty
        }
        finally {
            Set-SetupCopilotRepositoryRoot -Path ''
            Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'rejects an expired external proposal and accepts a fresh one' {
        Set-SetupCopilotContext -Surface 'Test dashboard' -Context @{} -Actions @([pscustomobject]@{
                Id = 'export-1'; Title = 'Start EXPORT'; Summary = 'Start export'; Risk = 'normal'; RequiresConfirmation = $false; Payload = @{ operation = 'export' }
            })
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable-mcp' })
        $expired = [DateTime]::UtcNow.AddSeconds(-5).ToString('o')
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{
                operation = 'propose-external'; requestId = 'expired-1'; expiresAt = $expired; summary = 'Too late'
                steps = @([pscustomobject]@{ actionId = 'export-1'; reason = 'User asked.' })
            })
        $state = Get-SetupCopilotUiState
        $state.plan | Should -BeNullOrEmpty
        $state.mcpResult.requestId | Should -Be 'expired-1'
        $state.mcpResult.status | Should -Be 'error'
        $state.mcpResult.message | Should -Match 'expired'

        $fresh = [DateTime]::UtcNow.AddSeconds(30).ToString('o')
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{
                operation = 'propose-external'; requestId = 'fresh-1'; expiresAt = $fresh; summary = 'Fresh'
                steps = @([pscustomobject]@{ actionId = 'export-1'; reason = 'User asked.' })
            })
        $state = Get-SetupCopilotUiState
        $state.plan.steps.Count | Should -Be 1
        $state.mcpResult.requestId | Should -Be 'fresh-1'
        $state.mcpResult.status | Should -Be 'pending'
    }
}

Describe 'Copilot context and actions' {
    BeforeAll {
        $script:githubSnapshot = [pscustomobject]@{
            Provider    = 'GitHub'
            Repository  = 'example-org/service-hub'
            RetrievedAt = [datetime]'2026-12-19T10:00:00Z'
            Branches    = @(
                [pscustomobject]@{
                    Name       = 'develop'
                    Commits    = @([pscustomobject]@{ Id = 'f42d8c11'; Message = 'Add table' })
                    Environments = @(
                        [pscustomobject]@{ Name = 'Dev-develop'; IsDevelopment = $true; PendingApproval = $false; PendingDeployments = @(); ApprovalId = $null }
                        [pscustomobject]@{ Name = 'TEST'; IsDevelopment = $false; PendingApproval = $true; ApprovalId = $null; PendingDeployments = @([pscustomobject]@{ RunId = '101'; EnvironmentId = '202' }) }
                        [pscustomobject]@{ Name = 'PROD'; IsDevelopment = $false; PendingApproval = $true; ApprovalId = $null; PendingDeployments = @([pscustomobject]@{ RunId = '101'; EnvironmentId = '303' }, [pscustomobject]@{ RunId = '102'; EnvironmentId = '303' }) }
                    )
                }
            )
        }
    }

    It 'drops secret keys and redacts token-like values from context' {
        $context = ConvertTo-SetupCopilotSafeContext -Value ([ordered]@{
                title       = 'Configure settings'
                clientSecret = 'do-not-send'
                nested      = [ordered]@{ apiToken = 'abc'; note = 'Bearer abcdefghijklmnop'; ok = 'value' }
                connection  = 'Server=x;Password=y'
                many        = 1..250
            })
        $context.Contains('clientSecret') | Should -BeFalse
        $context.nested.Contains('apiToken') | Should -BeFalse
        $context.nested.note | Should -Be '[redacted]'
        $context.connection | Should -Be '[redacted]'
        $context.many.Count | Should -Be 200
    }

    It 'exposes full prompt guidance and the same setup help link as F1' {
        Set-SetupCopilotPromptContext -Prompt ([ordered]@{
                kind = 'menu'; title = 'Configure solutions'; message = 'Choose a solution'
                guidance = @('First guidance line.', 'Second full guidance line with details.')
                helpUrl = 'https://example.test/docs/config/alm-config.md'
                items = @([ordered]@{ label = 'Core'; secretPayload = 'hidden' }, [ordered]@{ label = 'Sales' })
                actions = @([ordered]@{ label = 'Back' }, [ordered]@{ label = 'Save' })
                fileContent = 'not allowlisted'
            })
        $script:SetupCopilotContext.context.title | Should -Be 'Configure solutions'
        $script:SetupCopilotContext.context.items | Should -Be @('Core', 'Sales')
        $script:SetupCopilotContext.context.guidance | Should -Be @('First guidance line.', 'Second full guidance line with details.')
        $script:SetupCopilotContext.context.helpUrl | Should -Be 'https://example.test/docs/config/alm-config.md'
        $script:SetupCopilotContext.context.helpHint | Should -Match 'F1'
        $script:SetupCopilotContext.actions.Count | Should -Be 0
        ($script:SetupCopilotContext.context | ConvertTo-Json -Depth 8) | Should -Not -Match 'fileContent|secretPayload'
    }

    It 'exposes full repository file paths and applies confirmed file edits only when approved' {
        $repo = Join-Path $script:tempRoot ('repo-' + [guid]::NewGuid().ToString('n'))
        [void][System.IO.Directory]::CreateDirectory((Join-Path $repo 'hooks'))
        Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') -Value "@{ cloud = 'public' }" -Encoding utf8
        Set-Content -LiteralPath (Join-Path $repo 'hooks/existing.ps1') -Value "Write-Host 'old'" -Encoding utf8
        try {
            Set-SetupCopilotRepositoryRoot -Path $repo
            Set-SetupCopilotContext -Surface 'Test' -Context ([ordered]@{ title = 'Test' }) -Actions @()
            $script:SetupCopilotContext.context.repository.files | Should -Contain 'alm-config.psd1'
            $script:SetupCopilotContext.context.repository.files | Should -Contain 'hooks/existing.ps1'

            $proposal = [pscustomobject]@{
                summary = 'Add hook script and update existing hook'
                steps = @()
                fileEdits = @(
                    [pscustomobject]@{ path = 'hooks/pre-deploy.ps1'; content = "Write-Host 'new hook'`n"; reason = 'Create hook script' }
                    [pscustomobject]@{ path = 'hooks/existing.ps1'; content = "Write-Host 'updated'`n"; reason = 'Update existing hook' }
                )
            }
            $plan = ConvertTo-SetupCopilotPlan -Proposal $proposal -Actions @()
            $plan.steps.Count | Should -Be 0
            $plan.fileEdits.Count | Should -Be 2
            $plan.fileEdits[0].change | Should -Be 'create'
            $plan.fileEdits[1].change | Should -Be 'update'
            $plan.fileEdits[0].requiresConfirmation | Should -BeTrue
            ($plan | ConvertTo-Json -Depth 10) | Should -Not -Match "new hook|updated"

            $tokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
            $handler = { param($payload) $null = $payload; throw 'No registered action should run for file-only plans.' }
            $unconfirmed = [pscustomobject]@{ planToken = $plan.id; steps = @(); confirmedRiskStepIds = @(); confirmedFileEditPaths = @() }
            { Invoke-SetupCopilotApprovedPlan -Plan $unconfirmed -Actions @() -ExecuteAction $handler -ExecutedPlanTokens $tokens } | Should -Throw '*own confirmation*'
            Test-Path -LiteralPath (Join-Path $repo 'hooks/pre-deploy.ps1') | Should -BeFalse

            $plan2 = ConvertTo-SetupCopilotPlan -Proposal $proposal -Actions @()
            $confirmed = [pscustomobject]@{
                planToken = $plan2.id; steps = @(); confirmedRiskStepIds = @()
                confirmedFileEditPaths = @('hooks/pre-deploy.ps1', 'hooks/existing.ps1')
            }
            $completed = @(Invoke-SetupCopilotApprovedPlan -Plan $confirmed -Actions @() -ExecuteAction $handler -ExecutedPlanTokens $tokens)
            $completed.Count | Should -Be 2
            (Get-Content -LiteralPath (Join-Path $repo 'hooks/pre-deploy.ps1') -Raw).Trim() | Should -Be "Write-Host 'new hook'"
            (Get-Content -LiteralPath (Join-Path $repo 'hooks/existing.ps1') -Raw).Trim() | Should -Be "Write-Host 'updated'"

            $stalePlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                    summary = 'Update existing hook'; steps = @()
                    fileEdits = @([pscustomobject]@{ path = 'hooks/existing.ps1'; content = "Write-Host 'stale'`n"; reason = 'Change again' })
                }) -Actions @()
            Set-Content -LiteralPath (Join-Path $repo 'hooks/existing.ps1') -Value "Write-Host 'external change'`n" -Encoding utf8
            $staleConfirm = [pscustomobject]@{
                planToken = $stalePlan.id; steps = @(); confirmedRiskStepIds = @(); confirmedFileEditPaths = @('hooks/existing.ps1')
            }
            { Invoke-SetupCopilotApprovedPlan -Plan $staleConfirm -Actions @() -ExecuteAction $handler -ExecutedPlanTokens $tokens } | Should -Throw '*changed after the plan*'
            { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Escape'; steps = @(); fileEdits = @([pscustomobject]@{ path = '../outside.ps1'; content = ''; reason = 'Bad' }) }) -Actions @() } | Should -Throw '*inside the repository*'
        }
        finally {
            Set-SetupCopilotRepositoryRoot -Path ''
            Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'keeps more than two hundred repository files in context and rejects linked folders' {
        $repo = Join-Path $script:tempRoot ('repo-large-' + [guid]::NewGuid().ToString('n'))
        $outside = Join-Path $script:tempRoot ('outside-' + [guid]::NewGuid().ToString('n'))
        [void][System.IO.Directory]::CreateDirectory($repo)
        [void][System.IO.Directory]::CreateDirectory($outside)
        Set-Content -LiteralPath (Join-Path $outside 'secret.txt') -Value 'outside secret' -Encoding utf8
        $useWindowsLinks = ($IsWindows -or $env:OS -eq 'Windows_NT')
        for ($index = 0; $index -lt 250; $index++) {
            [System.IO.File]::WriteAllText((Join-Path $repo ('file-{0:D3}.txt' -f $index)), "file $index")
        }
        $linkPath = Join-Path $repo 'linked'
        $linkCreated = $false
        try {
            if ($useWindowsLinks) {
                & cmd.exe /d /c mklink /J "$linkPath" "$outside" | Out-Null
                $linkCreated = (Test-Path -LiteralPath $linkPath)
            }
            else {
                [void][System.IO.Directory]::CreateSymbolicLink($linkPath, $outside)
                $linkCreated = (Test-Path -LiteralPath $linkPath)
            }
            $linkCreated | Should -BeTrue

            $files = @(Get-SetupCopilotRepositoryFileList -Root $repo)
            $files.Count | Should -Be 250
            $files | Should -Contain 'file-000.txt'
            $files | Should -Contain 'file-249.txt'
            @($files | Where-Object { $_ -like 'linked/*' }).Count | Should -Be 0

            Set-SetupCopilotRepositoryRoot -Path $repo
            Set-SetupCopilotContext -Surface 'Test' -Context ([ordered]@{ title = 'Test' }) -Actions @()
            $contextFiles = @($script:SetupCopilotContext.context.repository.files)
            $contextFiles.Count | Should -Be 250
            $contextFiles | Should -Contain 'file-249.txt'

            { Resolve-SetupCopilotRepositoryPath -RelativePath 'linked/secret.txt' } | Should -Throw '*symbolic link or junction*'
            { Resolve-SetupCopilotRepositoryPath -RelativePath 'linked/new.ps1' } | Should -Throw '*symbolic link or junction*'
            { Resolve-SetupCopilotRepositoryPath -RelativePath '.GIT/config' } | Should -Throw '*inside the repository*'
            { Resolve-SetupCopilotRepositoryPath -RelativePath '.Alm4Dataverse/state.json' } | Should -Throw '*inside the repository*'
            if ($useWindowsLinks) {
                { Resolve-SetupCopilotRepositoryPath -RelativePath '.git./config' } | Should -Throw '*inside the repository*'
                { Resolve-SetupCopilotRepositoryPath -RelativePath 'hooks./pre-deploy.ps1' } | Should -Throw '*inside the repository*'
            }
        }
        finally {
            Set-SetupCopilotRepositoryRoot -Path ''
            if ($linkCreated) {
                try {
                    if ($useWindowsLinks) { & cmd.exe /d /c rmdir "$linkPath" | Out-Null }
                    else { [System.IO.Directory]::Delete($linkPath) }
                }
                catch { Write-Verbose 'Could not remove the repository test junction.' }
            }
            Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $outside -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'builds only resolvable dashboard actions and strips payloads from model metadata' {
        $actions = @(New-SetupCopilotDashboardAction -Snapshot $script:githubSnapshot -SessionKey 'session-1')
        $actions.Count | Should -Be 2
        @($actions | Where-Object Kind -eq 'export').Count | Should -Be 1
        @($actions | Where-Object Kind -eq 'approve').Count | Should -Be 1
        $approve = $actions | Where-Object Kind -eq 'approve'
        $approve.RequiresConfirmation | Should -BeTrue
        $approve.Risk | Should -Be 'high'
        $approve.Payload.runId | Should -Be '101'
        $approve.Payload.environmentId | Should -Be '202'
        $approve.Id | Should -Match '^approve-[0-9a-f]{16}$'

        $modelActions = @(ConvertTo-SetupCopilotActionCatalogForModel -Actions $actions)
        ($modelActions | ConvertTo-Json -Depth 8) | Should -Not -Match 'payload|"runId"|"environmentId"'
        $again = @(New-SetupCopilotDashboardAction -Snapshot $script:githubSnapshot -SessionKey 'session-1')
        $again[0].Id | Should -Be $actions[0].Id
        $other = @(New-SetupCopilotDashboardAction -Snapshot $script:githubSnapshot -SessionKey 'session-2')
        $other[0].Id | Should -Not -Be $actions[0].Id
    }

    It 'validates plan proposals and rejects unknown or repeated actions' {
        $actions = @(New-SetupCopilotDashboardAction -Snapshot $script:githubSnapshot -SessionKey 'session-1')
        $export = ($actions | Where-Object Kind -eq 'export').Id
        $proposal = [pscustomobject]@{ summary = 'Export develop'; steps = @([pscustomobject]@{ actionId = $export; reason = 'User asked' }) }
        $plan = ConvertTo-SetupCopilotPlan -Proposal $proposal -Actions $actions
        $plan.steps.Count | Should -Be 1
        $plan.steps[0].title | Should -Match 'EXPORT'
        $plan.steps[0].Contains('payload') | Should -BeFalse

        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ steps = @([pscustomobject]@{ actionId = 'invented' }) }) -Actions $actions } | Should -Throw '*not available*'
        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ steps = @([pscustomobject]@{ actionId = $export }, [pscustomobject]@{ actionId = $export }) }) -Actions $actions } | Should -Throw '*repeats*'
        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ steps = @() }) -Actions $actions } | Should -Throw '*between 1 and 12*'
    }

    It 'executes only approved actions, requires high-risk confirmation and consumes the token once' {
        $actions = @(New-SetupCopilotDashboardAction -Snapshot $script:githubSnapshot -SessionKey 'session-1')
        $export = ($actions | Where-Object Kind -eq 'export')
        $approve = ($actions | Where-Object Kind -eq 'approve')
        $tokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $calls = [System.Collections.Generic.List[object]]::new()
        $handler = { param($payload) $calls.Add($payload) }

        $plan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                summary = 'Start export'; steps = @([pscustomobject]@{ actionId = $export.Id; reason = 'User asked.' })
            }) -Actions $actions
        $request = [pscustomobject]@{ planToken = $plan.id; steps = @([pscustomobject]@{ actionId = $export.Id }); confirmedRiskStepIds = @() }
        $completed = @(Invoke-SetupCopilotApprovedPlan -Plan $request -Actions $actions -ExecuteAction $handler -ExecutedPlanTokens $tokens)
        $completed.Count | Should -Be 1
        $calls.Count | Should -Be 1
        $calls[0].operation | Should -Be 'export'
        { Invoke-SetupCopilotApprovedPlan -Plan $request -Actions $actions -ExecuteAction $handler -ExecutedPlanTokens $tokens } | Should -Throw '*already been used*'

        $highRiskPlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                summary = 'Approve'; steps = @([pscustomobject]@{ actionId = $approve.Id; reason = 'User asked.' })
            }) -Actions $actions
        $highRisk = [pscustomobject]@{ planToken = $highRiskPlan.id; steps = @([pscustomobject]@{ actionId = $approve.Id }); confirmedRiskStepIds = @() }
        { Invoke-SetupCopilotApprovedPlan -Plan $highRisk -Actions $actions -ExecuteAction $handler -ExecutedPlanTokens $tokens } | Should -Throw '*own confirmation*'
        $calls.Count | Should -Be 1

        $confirmedPlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                summary = 'Approve'; steps = @([pscustomobject]@{ actionId = $approve.Id; reason = 'User asked.' })
            }) -Actions $actions
        $confirmed = [pscustomobject]@{ planToken = $confirmedPlan.id; steps = @([pscustomobject]@{ actionId = $approve.Id }); confirmedRiskStepIds = @($approve.Id) }
        $null = Invoke-SetupCopilotApprovedPlan -Plan $confirmed -Actions $actions -ExecuteAction $handler -ExecutedPlanTokens $tokens
        $calls.Count | Should -Be 2
        $calls[1].operation | Should -Be 'approve'

        $stalePlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                summary = 'Start export'; steps = @([pscustomobject]@{ actionId = $export.Id; reason = 'User asked.' })
            }) -Actions $actions
        $stale = [pscustomobject]@{ planToken = $stalePlan.id; steps = @([pscustomobject]@{ actionId = 'gone' }) }
        { Invoke-SetupCopilotApprovedPlan -Plan $stale -Actions $actions -ExecuteAction $handler -ExecutedPlanTokens $tokens } | Should -Throw '*no longer available*'
        { Invoke-SetupCopilotApprovedPlan -Plan ([pscustomobject]@{ planToken = 'not-prepared'; steps = @([pscustomobject]@{ actionId = $export.Id }) }) -Actions $actions -ExecuteAction $handler -ExecutedPlanTokens $tokens } | Should -Throw '*no longer available*'
        { Invoke-SetupCopilotApprovedPlan -Plan ([pscustomobject]@{ planToken = ''; steps = @(@{ actionId = $export.Id }) }) -Actions $actions -ExecuteAction $handler -ExecutedPlanTokens $tokens } | Should -Throw '*one-time token*'
    }

    It 'stops executing a plan after a failing step' {
        $actions = @(New-SetupCopilotDashboardAction -Snapshot $script:githubSnapshot -SessionKey 'session-1')
        $tokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $calls = [pscustomobject]@{ Count = 0 }
        $handler = { $calls.Count++; if ($calls.Count -eq 1) { throw 'Provider failed' } }
        $approve = $actions | Where-Object Kind -eq 'approve'
        $pending = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                summary = 'Run steps'; steps = @($actions | ForEach-Object { [pscustomobject]@{ actionId = $_.Id; reason = 'test' } })
            }) -Actions $actions
        $plan = [pscustomobject]@{
            planToken = $pending.id
            steps = @($actions | ForEach-Object { [pscustomobject]@{ actionId = $_.Id } })
            confirmedRiskStepIds = @($approve.Id)
        }
        { Invoke-SetupCopilotApprovedPlan -Plan $plan -Actions $actions -ExecuteAction $handler -ExecutedPlanTokens $tokens } | Should -Throw 'Provider failed'
        $calls.Count | Should -Be 1
    }
}

Describe 'Copilot full setup and screen choices' {
    It 'publishes new or modify mode and the whole setup overview in context' {
        Set-SetupCopilotSetupMode -Mode 'new'
        $script:SetupCopilotSetupOverview = [ordered]@{
            mode   = 'new'
            title  = 'GitHub Actions ALM4Dataverse setup'
            steps  = @(
                [ordered]@{ name = 'Choose branches and environments'; complete = $true; optional = $false; subItems = @([ordered]@{ label = 'main / DEV'; depth = 2 }) }
                [ordered]@{ name = 'Configure solutions'; complete = $false; optional = $true; subItems = @() }
            )
            progress = [ordered]@{ completed = 1; total = 2; remainingSteps = @('Configure solutions') }
            canPreview = $true
            canApply   = $false
        }
        Set-SetupCopilotContext -Surface 'Setup: Configure solutions' -Context ([ordered]@{ title = 'Configure solutions' }) -Actions @()
        $context = $script:SetupCopilotContext.context
        $context.setup.mode | Should -Be 'new'
        $context.setup.steps[0].subItems[0].label | Should -Be 'main / DEV'
        $context.setup.progress.completed | Should -Be 1
        $context.setup.canApply | Should -BeFalse

        Set-SetupCopilotSetupMode -Mode 'modify'
        Set-SetupCopilotContext -Surface 'Test' -Context @{} -Actions @()
        $script:SetupCopilotContext.context.setup.mode | Should -Be 'modify'
        Set-SetupCopilotSetupMode -Mode ''
    }

    It 'validates menu yes/no multi-select and text screen choices against the active prompt' {
        $tokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{
                id    = 'prompt-menu'
                kind  = 'menu'
                title = 'New or existing repository'
                items = @(
                    [ordered]@{ label = 'Set up a new application repository'; dimmed = $false }
                    [ordered]@{ label = 'Configure an existing repository'; dimmed = $false }
                    [ordered]@{ label = 'Unavailable choice'; dimmed = $true }
                )
            })
        $script:SetupCopilotContext.context.promptChoice.kind | Should -Be 'menu'
        $script:SetupCopilotContext.context.promptChoice.options | Should -Be @('Set up a new application repository', 'Configure an existing repository')
        $menuPlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                summary       = 'Configure the existing repository'
                promptChoices = @([pscustomobject]@{ reason = 'The repository already exists.'; value = 'Configure an existing repository' })
            }) -Actions @()
        $menuPlan.promptChoice.title | Should -Be 'Choose Configure an existing repository'
        $menuPlan.promptChoice.summary | Should -Match 'Configure an existing repository'
        ($menuPlan | ConvertTo-Json -Depth 8) | Should -Not -Match 'prompt-menu'
        $script:SetupCopilotPendingPlanData[$menuPlan.id].PromptChoice.PromptId | Should -Be 'prompt-menu'
        $completed = @(Invoke-SetupCopilotApprovedPlan -Plan ([pscustomobject]@{ planToken = $menuPlan.id; steps = @(); confirmedRiskStepIds = @(); confirmedFileEditPaths = @() }) -Actions @() -ExecuteAction { param($payload) $script:capturedChoicePayload = $payload } -ExecutedPlanTokens $tokens)
        $completed.Count | Should -Be 1
        $completed[0].ActionId | Should -Be 'prompt-choice'
        $script:capturedChoicePayload.action | Should -Be 'choose'
        $script:capturedChoicePayload.value | Should -Be '1'
        $script:capturedChoicePayload.id | Should -Be 'prompt-menu'

        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Disabled'; promptChoices = @([pscustomobject]@{ reason = 'x'; value = 'Unavailable choice' }) }) -Actions @() } | Should -Throw '*not available*'

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-yesno'; kind = 'yesno'; title = 'Continue?'; defaultYes = $true })
        $yesPlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Yes'; promptChoices = @([pscustomobject]@{ reason = 'Proceed'; value = $true }) }) -Actions @()
        $script:capturedChoicePayload = $null
        $null = Invoke-SetupCopilotApprovedPlan -Plan ([pscustomobject]@{ planToken = $yesPlan.id; steps = @(); confirmedRiskStepIds = @(); confirmedFileEditPaths = @() }) -Actions @() -ExecuteAction { param($payload) $script:capturedChoicePayload = $payload } -ExecutedPlanTokens $tokens
        $script:capturedChoicePayload.action | Should -Be 'yes'
        $script:capturedChoicePayload.id | Should -Be 'prompt-yesno'
        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Bad'; promptChoices = @([pscustomobject]@{ reason = 'x'; value = 'Yes' }) }) -Actions @() } | Should -Throw '*boolean*'

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{
                id    = 'prompt-multi'
                kind  = 'multiselect'
                title = 'Choose solutions'
                items = @(
                    [ordered]@{ label = 'Core'; selected = $true }
                    [ordered]@{ label = 'Sales'; selected = $false }
                )
            })
        $script:SetupCopilotContext.context.promptChoice.selected | Should -Be @('Core')
        $multiPlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Select both'; promptChoices = @([pscustomobject]@{ reason = 'Both are required'; value = @('Sales', 'Core') }) }) -Actions @()
        $script:capturedChoicePayload = $null
        $null = Invoke-SetupCopilotApprovedPlan -Plan ([pscustomobject]@{ planToken = $multiPlan.id; steps = @(); confirmedRiskStepIds = @(); confirmedFileEditPaths = @() }) -Actions @() -ExecuteAction { param($payload) $script:capturedChoicePayload = $payload } -ExecutedPlanTokens $tokens
        $script:capturedChoicePayload.action | Should -Be 'submit'
        $script:capturedChoicePayload.values | Should -Be @(0, 1)
        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Unknown'; promptChoices = @([pscustomobject]@{ reason = 'x'; value = @('Unknown', 'Core') }) }) -Actions @() } | Should -Throw '*not available*'

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-text'; kind = 'text'; title = 'Environment suffix'; default = 'dev'; allowEmpty = $false })
        $script:SetupCopilotContext.context.promptChoice.defaultValue | Should -Be 'dev'
        $textPlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Set suffix'; promptChoices = @([pscustomobject]@{ reason = 'Matches naming'; value = 'test' }) }) -Actions @()
        $script:capturedChoicePayload = $null
        $null = Invoke-SetupCopilotApprovedPlan -Plan ([pscustomobject]@{ planToken = $textPlan.id; steps = @(); confirmedRiskStepIds = @(); confirmedFileEditPaths = @() }) -Actions @() -ExecuteAction { param($payload) $script:capturedChoicePayload = $payload } -ExecutedPlanTokens $tokens
        $script:capturedChoicePayload.action | Should -Be 'submit'
        $script:capturedChoicePayload.value | Should -Be 'test'
        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Bad'; promptChoices = @([pscustomobject]@{ reason = 'x'; value = $true }) }) -Actions @() } | Should -Throw '*string*'
    }

    It 'answers notices, review screens and repository browser choices while blocking operator confirmations' {
        $tokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-notice'; kind = 'notice'; title = 'Notice'; continueLabel = 'Open browser' })
        $script:SetupCopilotContext.context.promptChoice.options | Should -Be @('Open browser')
        $noticePlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Continue'; promptChoices = @([pscustomobject]@{ reason = 'Acknowledge'; value = 'Open browser' }) }) -Actions @()
        $script:capturedChoicePayload = $null
        $null = Invoke-SetupCopilotApprovedPlan -Plan ([pscustomobject]@{ planToken = $noticePlan.id; steps = @(); confirmedRiskStepIds = @(); confirmedFileEditPaths = @() }) -Actions @() -ExecuteAction { param($payload) $script:capturedChoicePayload = $payload } -ExecutedPlanTokens $tokens
        $script:capturedChoicePayload.action | Should -Be 'continue'
        $script:capturedChoicePayload.id | Should -Be 'prompt-notice'

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-review'; kind = 'review'; title = 'Review setup changes'; doneLabel = 'Done reviewing' })
        $reviewPlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Done'; promptChoices = @([pscustomobject]@{ reason = 'Review complete'; value = 'Done reviewing' }) }) -Actions @()
        $script:capturedChoicePayload = $null
        $null = Invoke-SetupCopilotApprovedPlan -Plan ([pscustomobject]@{ planToken = $reviewPlan.id; steps = @(); confirmedRiskStepIds = @(); confirmedFileEditPaths = @() }) -Actions @() -ExecuteAction { param($payload) $script:capturedChoicePayload = $payload } -ExecutedPlanTokens $tokens
        $script:capturedChoicePayload.action | Should -Be 'review'
        $script:capturedChoicePayload.operation | Should -Be 'done'
        $script:capturedChoicePayload.id | Should -Be 'prompt-review'

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-review-item'; kind = 'reviewItem'; title = 'Action details' })
        $script:SetupCopilotContext.context.promptChoice.options | Should -Be @('Close details')
        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-diff'; kind = 'diff'; title = 'File diff' })
        $script:SetupCopilotContext.context.promptChoice.options | Should -Be @('Close diff')

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{
                id         = 'prompt-browse'
                kind       = 'browse'
                title      = 'Choose a component path'
                path       = 'hooks'
                allowFiles = $true
                entries    = @(
                    [ordered]@{ name = 'sub'; path = 'hooks/sub'; directory = $true }
                    [ordered]@{ name = 'pre-deploy.ps1'; path = 'hooks/pre-deploy.ps1'; directory = $false }
                )
            })
        $browseContext = $script:SetupCopilotContext.context.promptChoice
        $browseContext.currentPath | Should -Be 'hooks'
        $browseContext.options | Should -Contain 'hooks/sub'
        $browseContext.options | Should -Contain 'hooks/pre-deploy.ps1'
        $browseContext.options | Should -Contain '@up'
        $browseContext.options | Should -Contain '@current'

        $browsePlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Select file'; promptChoices = @([pscustomobject]@{ reason = 'Use hook'; value = 'hooks/pre-deploy.ps1' }) }) -Actions @()
        $script:capturedChoicePayload = $null
        $null = Invoke-SetupCopilotApprovedPlan -Plan ([pscustomobject]@{ planToken = $browsePlan.id; steps = @(); confirmedRiskStepIds = @(); confirmedFileEditPaths = @() }) -Actions @() -ExecuteAction { param($payload) $script:capturedChoicePayload = $payload } -ExecutedPlanTokens $tokens
        $script:capturedChoicePayload.action | Should -Be 'select'
        $script:capturedChoicePayload.value | Should -Be 'hooks/pre-deploy.ps1'
        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Invalid'; promptChoices = @([pscustomobject]@{ reason = 'x'; value = 'hooks/missing.ps1' }) }) -Actions @() } | Should -Throw '*not available*'

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-confirm'; kind = 'review'; title = 'Apply these changes?'; confirmation = $true })
        $script:SetupCopilotContext.context.promptChoice.operatorOnly | Should -BeTrue
        $script:SetupCopilotContext.context.promptChoice.supported | Should -BeFalse
        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Apply'; promptChoices = @([pscustomobject]@{ reason = 'x'; value = 'Yes' }) }) -Actions @() } | Should -Throw '*final apply confirmation*'

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-danger'; kind = 'yesno'; title = 'Create repository now?'; defaultYes = $false; operatorConfirmation = $true })
        $script:SetupCopilotContext.context.promptChoice.operatorOnly | Should -BeTrue
        $script:SetupCopilotContext.context.promptChoice.supported | Should -BeFalse
        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Create'; promptChoices = @([pscustomobject]@{ reason = 'x'; value = $true }) }) -Actions @() } | Should -Throw '*immediate-action confirmation*'
    }

    It 'records operator-only confirmation prompts and responses in later assistant context' {
        Set-SetupCopilotPromptContext -Prompt ([ordered]@{
                id         = 'confirm-final'
                kind       = 'review'
                title      = 'Apply these reviewed changes?'
                confirmation = $true
                guidance   = @('Review the plan before applying.', 'Changes cannot be rolled back automatically.')
            })
        $script:SetupCopilotContext.context.Contains('operatorConfirmations') | Should -BeFalse

        Add-SetupCopilotOperatorConfirmationResult -PromptId 'confirm-final' -Response 'No'
        Add-SetupCopilotOperatorConfirmationResult -PromptId 'never-shown' -Response 'Yes'
        Set-SetupCopilotContext -Surface 'Setup: Next screen' -Context ([ordered]@{ title = 'Next screen' }) -Actions @()
        $confirmations = @($script:SetupCopilotContext.context.operatorConfirmations)
        $confirmations.Count | Should -Be 1
        $confirmations[0].prompt | Should -Be 'Apply these reviewed changes?'
        $confirmations[0].kind | Should -Be 'review'
        $confirmations[0].confirmationType | Should -Be 'final-apply'
        $confirmations[0].guidance | Should -Contain 'Changes cannot be rolled back automatically.'
        $confirmations[0].response | Should -Be 'No'
        ($confirmations | ConvertTo-Json -Depth 8) | Should -Not -Match 'secret'

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{
                id                   = 'confirm-immediate'
                kind                 = 'yesno'
                title                = 'Create repository now?'
                operatorConfirmation = $true
            })
        Add-SetupCopilotOperatorConfirmationResult -PromptId 'confirm-immediate' -Response 'No'
        Set-SetupCopilotContext -Surface 'Setup: Next screen' -Context ([ordered]@{ title = 'Next screen' }) -Actions @()
        $confirmations = @($script:SetupCopilotContext.context.operatorConfirmations)
        $confirmations.Count | Should -Be 2
        $confirmations[1].confirmationType | Should -Be 'immediate-action'
        $confirmations[1].response | Should -Be 'No'
    }

    It 'keeps only the most recent operator confirmation history entries' {
        for ($index = 0; $index -lt 25; $index++) {
            $id = "confirmation-$index"
            Set-SetupCopilotPromptContext -Prompt ([ordered]@{
                    id                   = $id
                    kind                 = 'yesno'
                    title                = "Confirm action ${index}?"
                    operatorConfirmation = $true
                })
            Add-SetupCopilotOperatorConfirmationResult -PromptId $id -Response 'No'
        }
        Set-SetupCopilotContext -Surface 'Setup: Next screen' -Context @{} -Actions @()
        $confirmations = @($script:SetupCopilotContext.context.operatorConfirmations)
        $confirmations.Count | Should -Be 20
        $confirmations[0].prompt | Should -Be 'Confirm action 5?'
        $confirmations[-1].prompt | Should -Be 'Confirm action 24?'
    }

    It 'stores distinct message kinds for action and status transcript entries' {
        Add-SetupCopilotMessage -Role 'assistant' -Text 'Agent action: Apply changes.' -Kind 'action'
        Add-SetupCopilotMessage -Role 'assistant' -Text 'Agent stopped by operator.' -Kind 'warning'
        Add-SetupCopilotMessage -Role 'assistant' -Text 'The plan stopped. Screen changed.' -Kind 'error'
        Add-SetupCopilotMessage -Role 'assistant' -Text 'Conversational answer.'
        $state = Get-SetupCopilotUiState
        $state.messages[0].kind | Should -Be 'action'
        $state.messages[1].kind | Should -Be 'warning'
        $state.messages[2].kind | Should -Be 'error'
        $state.messages[3].kind | Should -Be 'message'
    }

    It 'rejects secret choices, multiple screen choices and choices after the prompt changed' {
        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-secret'; kind = 'secret'; title = 'Client secret' })
        $script:SetupCopilotContext.context.promptChoice.supported | Should -BeFalse
        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Secret'; promptChoices = @([pscustomobject]@{ reason = 'x'; value = 'value' }) }) -Actions @() } | Should -Throw '*secret*'

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-menu-a'; kind = 'menu'; title = 'Pick one'; items = @([ordered]@{ label = 'A'; dimmed = $false }) })
        { ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Many'; promptChoices = @([pscustomobject]@{ reason = 'a'; value = 'A' }, [pscustomobject]@{ reason = 'b'; value = 'A' }) }) -Actions @() } | Should -Throw '*at most one*'
        $stalePlan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{ summary = 'Pick A'; promptChoices = @([pscustomobject]@{ reason = 'ok'; value = 'A' }) }) -Actions @()
        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'prompt-menu-b'; kind = 'menu'; title = 'Pick one'; items = @([ordered]@{ label = 'A'; dimmed = $false }) })
        $tokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        { Invoke-SetupCopilotApprovedPlan -Plan ([pscustomobject]@{ planToken = $stalePlan.id; steps = @(); confirmedRiskStepIds = @(); confirmedFileEditPaths = @() }) -Actions @() -ExecuteAction { param($payload) $null = $payload } -ExecutedPlanTokens $tokens } | Should -Throw '*screen changed*'
    }
}

Describe 'Copilot assistant actions with the fake sidecar' {
    It 'enables, signs in with the existing credential, chats and proposes a validated plan' {
        Set-SetupCopilotContext -Surface 'Test' -Context @{ screen = 'dashboard' } -Actions @([pscustomobject]@{
                Id = 'export-1'; Title = 'Start EXPORT'; Summary = 'Start export'; Risk = 'normal'; RequiresConfirmation = $false; Payload = @{ operation = 'export' }
            })
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable' })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'ready'
        $state.runtimeReady | Should -BeTrue
        $state.models.Count | Should -Be 2
        $state.selectedModel | Should -Be 'auto'
        (Get-SetupCopilotPreference).Enabled | Should -BeTrue

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'select-model'; model = 'fake-model' })
        $state = Get-SetupCopilotUiState
        $state.selectedModel | Should -Be 'fake-model'
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'select-model'; model = 'not-in-list' })
        (Get-SetupCopilotUiState).selectedModel | Should -Be 'fake-model'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'chat'; message = 'PLAN' })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'ready'
        $state.messages.Count | Should -Be 2
        $state.messages[0].role | Should -Be 'user'
        $state.plan.steps[0].actionId | Should -Be 'export-1'
        ($state.plan | ConvertTo-Json -Depth 8) | Should -Not -Match 'payload'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'dismiss-plan' })
        (Get-SetupCopilotUiState).plan | Should -BeNullOrEmpty
    }

    It 'runs auto-approved plans as an agent, pauses for operator confirmations and can stop' {
        Set-SetupCopilotContext -Surface 'Test' -Context @{ screen = 'dashboard' } -Actions @([pscustomobject]@{
                Id = 'export-1'; Title = 'Start EXPORT'; Summary = 'Start export'; Risk = 'normal'; RequiresConfirmation = $false; Payload = @{ operation = 'export' }
            })
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable' })
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'chat'; message = 'PLAN help me set up HR' })
        $state = Get-SetupCopilotUiState
        $state.agentActive | Should -BeTrue
        $state.plan.autoRun | Should -BeTrue

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'confirm-immediate'; kind = 'yesno'; title = 'Create repository now?'; operatorConfirmation = $true })
        Set-SetupCopilotAgentContinuationReady
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'agent-continue' })
        $state = Get-SetupCopilotUiState
        $state.agentActive | Should -BeTrue
        $state.agentPaused | Should -BeTrue
        $state.agentWaiting | Should -BeFalse
        $state.agentPausedReason | Should -Match 'immediate action'

        $script:SetupCopilotAgentResumeAfterPrompt = $true
        Resume-SetupCopilotAgentAfterOperator
        $state = Get-SetupCopilotUiState
        $state.agentPaused | Should -BeFalse
        $state.agentWaiting | Should -BeTrue

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'confirm-final'; kind = 'review'; title = 'Apply these changes?'; confirmation = $true })
        Set-SetupCopilotAgentContinuationReady
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'agent-continue' })
        (Get-SetupCopilotUiState).agentPausedReason | Should -Match 'applying changes'

        Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = 'confirm-secret'; kind = 'secret'; title = 'Client secret' })
        Set-SetupCopilotAgentContinuationReady
        Set-SetupCopilotUiState -AgentWaiting $true
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'agent-continue' })
        $state = Get-SetupCopilotUiState
        $state.agentPaused | Should -BeTrue
        $state.agentPausedReason | Should -Match 'secret value'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'stop-agent' })
        $state = Get-SetupCopilotUiState
        $state.agentActive | Should -BeFalse
        $state.agentWaiting | Should -BeFalse
        $state.agentPaused | Should -BeFalse
        $state.messages[-1].text | Should -Match 'Agent stopped by operator'
    }

    It 'starts device-code sign-in when no existing authorization is found and can cancel' {
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable' })
        Stop-SetupCopilotSidecar
        $env:COPILOT_SIDECAR_FAKE_AUTH = '0'
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'chat'; message = 'hello' })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'device-code'
        $state.deviceCode | Should -Be 'ABCD-1234'
        $state.verificationUri | Should -Be 'https://github.com/login/device'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'auth-cancel' })
        (Get-SetupCopilotUiState).status | Should -Be 'needs-sign-in'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'auth-begin' })
        (Get-SetupCopilotUiState).status | Should -Be 'device-code'
        Update-SetupCopilotDeviceFlow
        (Get-SetupCopilotUiState).status | Should -Be 'device-code'
        (Get-SetupCopilotUiState).deviceCode | Should -Be 'ABCD-1234'

        Stop-SetupCopilotSidecar
        $env:COPILOT_SIDECAR_FAKE_AUTH = $null
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'check' })
        (Get-SetupCopilotUiState).status | Should -Be 'ready'
    }

    It 'switches directly from the device-code screen to BYOK without leaving a pending flow' {
        $env:COPILOT_SIDECAR_FAKE_AUTH = '0'
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable' })
        (Get-SetupCopilotUiState).status | Should -Be 'device-code'
        $script:SetupCopilotDeviceFlowPending | Should -BeTrue
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{
                operation = 'use-byok'; baseUrl = 'http://127.0.0.1:9555/v1'; model = 'fake-helpful-model'; apiKey = ''; type = 'openai'
            })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'ready'
        $state.modelSource | Should -Be 'byok'
        $script:SetupCopilotDeviceFlowPending | Should -BeFalse
        Update-SetupCopilotDeviceFlow
        (Get-SetupCopilotUiState).status | Should -Be 'ready'
    }

    It 'accepts BYOK details on the sign-in page and uses a model text box value' {
        $env:COPILOT_SIDECAR_FAKE_AUTH = '0'
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable' })
        (Get-SetupCopilotUiState).status | Should -Be 'device-code'
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'auth-cancel' })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'needs-sign-in'
        $state.byokEntryType | Should -Be 'openai'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{
                operation = 'use-byok'; baseUrl = 'not-a-url'; model = ''; apiKey = 'secret-not-for-output'; type = 'openai'
            })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'needs-sign-in'
        $state.notice | Should -Match 'endpoint URL'
        $state.byokEntryBaseUrl | Should -Be 'not-a-url'
        ($state | ConvertTo-Json -Depth 8) | Should -Not -Match 'secret-not-for-output'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{
                operation = 'use-byok'; baseUrl = 'http://user:secret@127.0.0.1:9555/v1'; model = 'm'; apiKey = ''; type = 'openai'
            })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'needs-sign-in'
        $state.notice | Should -Match 'must not include a username or password'
        ($state | ConvertTo-Json -Depth 8) | Should -Not -Match 'user:secret'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{
                operation = 'use-byok'; baseUrl = 'http://127.0.0.1:9555/v1'; model = 'fake-helpful-model'; apiKey = 'secret-not-for-output'; type = 'openai'
            })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'ready'
        $state.runtimeReady | Should -BeTrue
        $state.modelSource | Should -Be 'byok'
        $state.byok | Should -BeTrue
        $state.byokHost | Should -Be '127.0.0.1:9555'
        $state.byokModel | Should -Be 'fake-helpful-model'
        $state.byokHasKey | Should -BeTrue
        $state.models.Count | Should -Be 0
        ($state | ConvertTo-Json -Depth 8) | Should -Not -Match 'secret-not-for-output'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'set-byok-model'; model = 'another-model' })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'ready'
        $state.byokModel | Should -Be 'another-model'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'set-byok-model'; model = '' })
        (Get-SetupCopilotUiState).notice | Should -Match 'Enter a model name'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'auth-begin' })
        (Get-SetupCopilotUiState).status | Should -Be 'device-code'
        (Get-SetupCopilotUiState).modelSource | Should -Be 'copilot'
        Stop-SetupCopilotSidecar
        $env:COPILOT_SIDECAR_FAKE_AUTH = $null
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'check' })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'ready'
        $state.modelSource | Should -Be 'copilot'
        $state.models.Count | Should -Be 2
    }

    It 'remembers model choice, BYOK details and a protected API key across setup sessions' {
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable' })
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'select-model'; model = 'fake-model' })
        (Get-SetupCopilotUiState).selectedModel | Should -Be 'fake-model'
        $preferencePath = Join-Path $env:ALM4DATAVERSE_COPILOT_HOME 'preference.json'
        (Get-Content -LiteralPath $preferencePath -Raw) | Should -Match '"copilotModel":"fake-model"'

        Stop-SetupCopilotSidecar
        $script:SetupCopilotUiState = $null
        $script:SetupCopilotModelSource = 'auto'
        $script:SetupCopilotPreferredModel = ''
        $script:SetupCopilotByokOverride = $null
        $script:SetupCopilotSettingsLoaded = $false
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable' })
        $state = Get-SetupCopilotUiState
        $state.models.Count | Should -Be 2
        $state.selectedModel | Should -Be 'fake-model'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{
                operation = 'use-byok'; baseUrl = 'http://127.0.0.1:9555/v1'; model = 'remembered-model'; apiKey = 'persisted-secret-not-for-output'; type = 'openai'
            })
        $state = Get-SetupCopilotUiState
        $state.modelSource | Should -Be 'byok'
        $state.byokModel | Should -Be 'remembered-model'
        $rawPreference = Get-Content -LiteralPath $preferencePath -Raw
        $rawPreference | Should -Not -Match 'persisted-secret-not-for-output'
        $rawPreference | Should -Match 'apiKeyProtected'
        $rawPreference | Should -Match 'remembered-model'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'set-byok-model'; model = 'remembered-model-2' })
        (Get-SetupCopilotUiState).byokModel | Should -Be 'remembered-model-2'

        Stop-SetupCopilotSidecar
        $script:SetupCopilotUiState = $null
        $script:SetupCopilotModelSource = 'auto'
        $script:SetupCopilotPreferredModel = ''
        $script:SetupCopilotByokOverride = $null
        $script:SetupCopilotSettingsLoaded = $false
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'ready'
        $state.modelSource | Should -Be 'byok'
        $state.byokModel | Should -Be 'remembered-model-2'
        $state.byokEntryBaseUrl | Should -Be 'http://127.0.0.1:9555/v1'
        if ($IsWindows -or $env:OS -eq 'Windows_NT') {
            $script:SetupCopilotByokOverride.ApiKey | Should -Be 'persisted-secret-not-for-output'
        }
    }

    It 'does not persist environment-provided BYOK keys or key commands when the model changes' {
        $saved = @{
            Base = $env:ALM4DATAVERSE_BYOK_BASE_URL
            Model = $env:ALM4DATAVERSE_BYOK_MODEL
            Key = $env:ALM4DATAVERSE_BYOK_API_KEY
            Command = $env:ALM4DATAVERSE_BYOK_API_KEY_COMMAND
        }
        try {
            $env:ALM4DATAVERSE_BYOK_BASE_URL = 'http://127.0.0.1:9555/v1'
            $env:ALM4DATAVERSE_BYOK_MODEL = 'environment-model'
            $env:ALM4DATAVERSE_BYOK_API_KEY = 'environment-secret-not-for-output'
            $env:ALM4DATAVERSE_BYOK_API_KEY_COMMAND = 'environment-key-command'
            Set-SetupCopilotPreference -Enabled $true
            (Get-SetupCopilotModelSource) | Should -Be 'byok'

            Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'set-byok-model'; model = 'panel-model' })
            $state = Get-SetupCopilotUiState
            $state.byokModel | Should -Be 'panel-model'
            $state.byokKeyStored | Should -BeFalse
            [string]$script:SetupCopilotByokOverride.ApiKey | Should -Be ''
            [string]$script:SetupCopilotByokOverride.ApiKeyCommand | Should -Be ''

            $preferencePath = Join-Path $env:ALM4DATAVERSE_COPILOT_HOME 'preference.json'
            $raw = Get-Content -LiteralPath $preferencePath -Raw
            $raw | Should -Not -Match 'environment-secret-not-for-output|environment-key-command'
            $savedPreference = $raw | ConvertFrom-Json
            $savedPreference.byok.model | Should -Be 'panel-model'
            [string]$savedPreference.byok.apiKeyProtected | Should -Be ''
            $effective = Get-SetupCopilotByokEffectiveConfig
            $effective.ApiKey | Should -Be 'environment-secret-not-for-output'
            $effective.ApiKeyCommand | Should -Be 'environment-key-command'

            Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{
                    operation = 'use-byok'; baseUrl = 'http://127.0.0.1:9555/v1'; model = 'panel-model-2'; apiKey = ''; type = 'openai'
                })
            $raw = Get-Content -LiteralPath $preferencePath -Raw
            $raw | Should -Not -Match 'environment-secret-not-for-output|environment-key-command'
            [string](($raw | ConvertFrom-Json).byok.apiKeyProtected) | Should -Be ''
            [string]$script:SetupCopilotByokOverride.ApiKey | Should -Be ''
        }
        finally {
            $env:ALM4DATAVERSE_BYOK_BASE_URL = $saved.Base
            $env:ALM4DATAVERSE_BYOK_MODEL = $saved.Model
            $env:ALM4DATAVERSE_BYOK_API_KEY = $saved.Key
            $env:ALM4DATAVERSE_BYOK_API_KEY_COMMAND = $saved.Command
        }
    }

    It 'restores the previous BYOK endpoint when switching endpoints fails' {
        $previous = [ordered]@{
            BaseUrl = 'http://127.0.0.1:9555/v1'; Model = 'working-model'; ApiKey = 'panel-key-not-for-output'; ApiKeyCommand = ''
            Type = 'openai'; Provider = 'byok'; WireApi = ''; AzureApiVersion = ''
        }
        $script:SetupCopilotByokOverride = $previous
        $script:SetupCopilotModelSource = 'byok'
        Set-SetupCopilotPreference -Enabled $true
        Mock Test-SetupCopilotSidecarAuthentication { return $false }

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{
                operation = 'use-byok'; baseUrl = 'http://127.0.0.1:9666/v1'; model = 'broken-model'; apiKey = 'new-key-not-for-output'; type = 'openai'
            })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'needs-sign-in'
        $state.notice | Should -Match 'could not be started'
        (Get-SetupCopilotModelSource) | Should -Be 'byok'
        $script:SetupCopilotByokOverride.BaseUrl | Should -Be 'http://127.0.0.1:9555/v1'
        $script:SetupCopilotByokOverride.Model | Should -Be 'working-model'
        $script:SetupCopilotByokOverride.ApiKey | Should -Be 'panel-key-not-for-output'

        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'set-byok-model'; model = 'broken-model-2' })
        $state = Get-SetupCopilotUiState
        $state.notice | Should -Match 'Could not switch model'
        $script:SetupCopilotByokOverride.BaseUrl | Should -Be 'http://127.0.0.1:9555/v1'
        $script:SetupCopilotByokOverride.Model | Should -Be 'working-model'
        $script:SetupCopilotByokOverride.ApiKey | Should -Be 'panel-key-not-for-output'
    }

    It 'reports the unavailable runtime without hiding normal setup' {
        $env:ALM4DATAVERSE_COPILOT_SIDECAR = Join-Path $script:tempRoot 'missing.dll'
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable' })
        $state = Get-SetupCopilotUiState
        $state.status | Should -Be 'unavailable'
        $state.runtimeReady | Should -BeFalse
        $state.notice | Should -Not -BeNullOrEmpty
    }

    It 'honours policy without launching a sidecar' {
        $env:ALM4DATAVERSE_COPILOT_DISABLED = '1'
        Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'enable' })
        (Get-SetupCopilotUiState).status | Should -Be 'disabled'
        $env:ALM4DATAVERSE_COPILOT_DISABLED = $null
    }
}

Describe 'Copilot runtime helpers' {
    It 'maps the pinned Copilot native runtime and lists pinned managed packages' {
        $target = Get-SetupCopilotNativeRuntimeTarget
        $target.Version | Should -Be '1.0.129'
        $target.Sha256 | Should -Match '^[a-f0-9]{64}$'
        $target.Url | Should -Match '^https://github\.com/github/copilot-cli/releases/download/v1\.0\.129/github-copilot-1\.0\.129-'
        $target.Platform | Should -Match '^(win32|linux|darwin)-(x64|arm64)$'
        $target.WrapperName | Should -Match '^copilot-runtime(\.exe)?$'

        $packages = @(Get-SetupCopilotManagedPackages)
        $packages.Count | Should -Be 18
        $sdk = @($packages | Where-Object Id -eq 'Microsoft.Copilot.SDK')
        $sdk.Count | Should -Be 1
        $sdk[0].Version | Should -Be '2.0.16'
        $sdk[0].Sha256 | Should -Match '^[a-f0-9]{64}$'
        $compileRefs = @($packages | Where-Object Id -eq 'NETStandard.Library')
        $compileRefs.Count | Should -Be 1
        $compileRefs[0].Destination | Should -Be 'compile-refs'
        (Get-SetupCopilotPackageRoot) | Should -Match 'helper-sidecar-1\.0\.0-sdk-2\.0\.16$'
        (Get-SetupCopilotMcpPackageRoot) | Should -Match 'helper-mcp-1\.0\.0$'
        (Get-SetupCopilotSha256String -Text 'abc') | Should -Be 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
    }

    It 'materializes embedded helper source text that matches the source package' {
        $package = Join-Path $script:tempRoot ('package-' + [guid]::NewGuid().ToString('n'))
        Write-SetupCopilotPackageSource -PackageRoot $package
        foreach ($file in @('CopilotSidecarHelper.cs', 'CopilotMcpBridgeHelper.cs', 'loader.ps1')) {
            $embedded = Get-SetupCopilotSidecarPackageFile -Name $file
            $sourcePath = switch ($file) {
                'CopilotSidecarHelper.cs' { Join-Path $script:repoRoot 'setup/copilot/sidecar/CopilotSidecarHelper.cs' }
                'CopilotMcpBridgeHelper.cs' { Join-Path $script:repoRoot 'setup/copilot/mcp/CopilotMcpBridgeHelper.cs' }
                default { Join-Path $script:repoRoot 'setup/copilot/loader.ps1' }
            }
            $sourceText = ([System.IO.File]::ReadAllText($sourcePath) -replace "`r`n", "`n")
            ($embedded -replace "`r`n", "`n") | Should -Be $sourceText
            $actual = ([System.IO.File]::ReadAllText((Join-Path $package $file)) -replace "`r`n", "`n")
            $actual | Should -Be $sourceText
        }
        (Get-SetupCopilotSidecarPackageFile -Name 'not-there') | Should -Be ''
    }

    It 'prefers the embedded helper package source over checkout files' {
        Mock Get-SetupCopilotSidecarPackageFile {
            param($Name)
            if ($Name -eq 'CopilotSidecarHelper.cs') { return 'embedded-helper-source' }
            return ''
        }
        (Get-SetupCopilotPackageFileContent -Name 'CopilotSidecarHelper.cs') | Should -Be 'embedded-helper-source'
    }

    It 'creates random MCP bearer tokens with Windows PowerShell 5.1 compatible APIs' {
        $first = New-SetupCopilotToken
        $second = New-SetupCopilotToken
        $first | Should -Match '^[0-9a-f]{64}$'
        $second | Should -Match '^[0-9a-f]{64}$'
        $first | Should -Not -Be $second
        $runtimeSource = Get-Content -LiteralPath (Join-Path $script:repoRoot 'setup/common/copilot-runtime.ps1') -Raw
        $runtimeSource | Should -Not -Match '\[Convert\]::ToHexString|RandomNumberGenerator\]::GetBytes\(32\)'
    }

    It 'starts, configures, chats and stops the sidecar using existing authorization' {
        $process = Start-SetupCopilotSidecar
        $process.HasExited | Should -BeFalse
        $authenticated = Initialize-SetupCopilotSidecarHandshake -Process $process
        $script:SetupCopilotSidecarNeedsHandshake = $false
        $authenticated | Should -BeTrue
        Set-SetupCopilotContext -Surface 'Test' -Context @{} -Actions @()
        (Invoke-SetupCopilotSidecarConfigure) | Should -BeTrue
        $reply = Invoke-SetupCopilotSidecarChat -Message 'hello'
        $reply.Success | Should -BeTrue
        $reply.Text | Should -Be 'Fake reply: hello'
        Stop-SetupCopilotSidecar
        $script:SetupCopilotSidecarProcess | Should -BeNullOrEmpty
    }
}

Describe 'Copilot runtime installation and MCP setup' {
    It 'downloads, verifies and extracts pinned managed packages and rejects a bad hash' {
        $fixtureRoot = Join-Path $script:tempRoot ('managed-fixture-' + [guid]::NewGuid().ToString('n'))
        $libDirectory = Join-Path $fixtureRoot 'lib/netstandard2.0'
        [void][System.IO.Directory]::CreateDirectory($libDirectory)
        Set-Content -LiteralPath (Join-Path $libDirectory 'Fixture.dll') -Value 'fixture assembly'
        $archive = Join-Path $script:tempRoot ('fixture-' + [guid]::NewGuid().ToString('n') + '.zip')
        Compress-Archive -Path (Join-Path $fixtureRoot '*') -DestinationPath $archive -Force
        $script:managedFixtureArchive = $archive
        $script:managedFixtureSha = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
        Mock Get-SetupCopilotManagedPackages {
            @([ordered]@{ Id = 'Fixture.Package'; Version = '1.0.0'; Sha256 = $script:managedFixtureSha })
        }
        Mock Invoke-SetupCopilotDownload { Copy-Item -LiteralPath $script:managedFixtureArchive -Destination $OutFile -Force }
        Mock Set-SetupCopilotDownloadNotice { }

        $packageRoot = Join-Path $script:tempRoot ('managed-' + [guid]::NewGuid().ToString('n'))
        Install-SetupCopilotManagedSdk -PackageRoot $packageRoot | Should -Be $packageRoot
        Test-Path -LiteralPath (Join-Path $packageRoot 'Fixture.dll') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $packageRoot '.managed-sdk.sha256') | Should -BeTrue
        Should -Invoke Set-SetupCopilotDownloadNotice -ParameterFilter { $Message -eq 'Downloading Copilot dependencies (1 of 1): Fixture.Package 1.0.0...' } -Times 1 -Exactly
        Should -Invoke Set-SetupCopilotDownloadNotice -ParameterFilter { $Message -eq 'Verifying and extracting Fixture.Package 1.0.0...' } -Times 1 -Exactly
        (Install-SetupCopilotManagedSdk -PackageRoot $packageRoot) | Should -Be $packageRoot

        $script:managedFixtureSha = ('0' * 64)
        $badRoot = Join-Path $script:tempRoot ('managed-bad-' + [guid]::NewGuid().ToString('n'))
        { Install-SetupCopilotManagedSdk -PackageRoot $badRoot } | Should -Throw '*SHA-256*'
    }

    It 'downloads, verifies and extracts the pinned native runtime archive and rejects a bad hash' {
        if (-not (Get-Command tar -ErrorAction SilentlyContinue)) {
            Set-ItResult -Skipped -Because 'tar is not available on PATH.'
            return
        }
        $stage = Join-Path $script:tempRoot ('runtime-fixture-' + [guid]::NewGuid().ToString('n'))
        $platformRoot = Join-Path $stage 'fixture/prebuilds/test-platform'
        [void][System.IO.Directory]::CreateDirectory($platformRoot)
        Set-Content -LiteralPath (Join-Path $platformRoot 'copilot-runtime') -Value 'fixture runtime'
        Set-Content -LiteralPath (Join-Path $platformRoot 'runtime.node') -Value 'fixture native'
        $archive = Join-Path $script:tempRoot ('runtime-' + [guid]::NewGuid().ToString('n') + '.tgz')
        Push-Location -LiteralPath $stage
        try { & tar -czf $archive 'fixture' } finally { Pop-Location }
        $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
        $script:nativeFixtureArchive = $archive
        $script:nativeFixtureTarget = [ordered]@{
            Version = 'test'; Rid = 'test'; Platform = 'test-platform'; FileName = 'fixture.tgz'; Sha256 = $hash
            WrapperName = 'copilot-runtime'; Url = 'https://example.invalid/fixture.tgz'
        }
        Mock Get-SetupCopilotNativeRuntimeTarget { $script:nativeFixtureTarget }
        Mock Invoke-SetupCopilotDownload { Copy-Item -LiteralPath $script:nativeFixtureArchive -Destination $OutFile -Force }
        Mock Set-SetupCopilotDownloadNotice { }

        $packageRoot = Join-Path $script:tempRoot ('native-' + [guid]::NewGuid().ToString('n'))
        $wrapper = Install-SetupCopilotNativeRuntime -PackageRoot $packageRoot
        $wrapper | Should -Match 'prebuilds[/\\]test-platform[/\\]copilot-runtime$'
        Test-Path -LiteralPath $wrapper | Should -BeTrue
        Test-Path -LiteralPath (Join-Path (Split-Path -Parent $wrapper) 'runtime.node') | Should -BeTrue
        Should -Invoke Set-SetupCopilotDownloadNotice -ParameterFilter { $Message -eq 'Downloading the Copilot native runtime test for test...' } -Times 1 -Exactly
        Should -Invoke Set-SetupCopilotDownloadNotice -ParameterFilter { $Message -eq 'Verifying and extracting the Copilot native runtime...' } -Times 1 -Exactly
        (Install-SetupCopilotNativeRuntime -PackageRoot $packageRoot) | Should -Be $wrapper

        $script:nativeFixtureTarget.Sha256 = ('0' * 64)
        $badRoot = Join-Path $script:tempRoot ('native-bad-' + [guid]::NewGuid().ToString('n'))
        { Install-SetupCopilotNativeRuntime -PackageRoot $badRoot } | Should -Throw '*SHA-256*'
    }

    It 'publishes throttled download progress through the assistant busy notice' {
        Mock Publish-SetupWebState { }
        $script:SetupCopilotUiState = $null
        $script:SetupCopilotDownloadNoticeAt = [DateTime]::MinValue
        Set-SetupCopilotUiState -Status 'busy' -Notice 'Preparing the pinned assistant runtime.'
        $message = 'Downloading Copilot dependencies (1 of 18): Microsoft.Copilot.SDK 2.0.16: 45% (12.6 MB of 28.1 MB)'
        Set-SetupCopilotDownloadNotice -Message $message -Force
        (Get-SetupCopilotUiState).notice | Should -Be $message
        Should -Invoke Publish-SetupWebState -Times 1 -Exactly
        Set-SetupCopilotDownloadNotice -Message 'Downloading Copilot dependencies (1 of 18): Microsoft.Copilot.SDK 2.0.16: 60%'
        (Get-SetupCopilotUiState).notice | Should -Be $message
        Should -Invoke Publish-SetupWebState -Times 1 -Exactly
        $script:SetupCopilotDownloadNoticeAt = [DateTime]::UtcNow.AddSeconds(-1)
        $throttledMessage = 'Downloading Copilot dependencies (1 of 18): Microsoft.Copilot.SDK 2.0.16: 60%'
        Set-SetupCopilotDownloadNotice -Message $throttledMessage
        (Get-SetupCopilotUiState).notice | Should -Be $throttledMessage
        Should -Invoke Publish-SetupWebState -Times 2 -Exactly
        $finalMessage = 'Downloading Copilot dependencies (1 of 18): Microsoft.Copilot.SDK 2.0.16: 100% (28.1 MB of 28.1 MB)'
        Set-SetupCopilotDownloadNotice -Message $finalMessage -Force
        (Get-SetupCopilotUiState).notice | Should -Be $finalMessage
        Should -Invoke Publish-SetupWebState -Times 3 -Exactly
        (Format-SetupCopilotDownloadSize -Bytes 1048576) | Should -Be '1.0 MB'
        (Format-SetupCopilotDownloadSize -Bytes 512) | Should -Be '512 B'
    }

    It 'does not download runtime dependencies before the assistant is started' {
        $savedSidecar = $env:ALM4DATAVERSE_COPILOT_SIDECAR
        $savedLoader = $env:ALM4DATAVERSE_COPILOT_LOADER
        $savedReferenceDirectory = $env:ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY
        try {
            $env:ALM4DATAVERSE_COPILOT_SIDECAR = $null
            $env:ALM4DATAVERSE_COPILOT_LOADER = $null
            $env:ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY = $null
            Mock Install-SetupCopilotManagedSdk { throw 'The dependency download must wait for the first assistant use.' }
            Mock Install-SetupCopilotNativeRuntime { throw 'The native runtime download must wait for the first assistant use.' }
            (Get-SetupCopilotPreference).Enabled | Should -BeFalse
            $state = Get-SetupCopilotUiState
            $state.status | Should -Be 'off'
            Should -Invoke Install-SetupCopilotManagedSdk -Times 0 -Exactly
            Should -Invoke Install-SetupCopilotNativeRuntime -Times 0 -Exactly
        }
        finally {
            $env:ALM4DATAVERSE_COPILOT_SIDECAR = $savedSidecar
            $env:ALM4DATAVERSE_COPILOT_LOADER = $savedLoader
            $env:ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY = $savedReferenceDirectory
        }
    }

    It 'runs the sidecar and MCP bridge in-process without a PowerShell executable and unloads their load contexts' {
        Mock Get-SetupCopilotPowerShellPath { '' }
        $transport = Start-SetupCopilotSidecar
        $sidecarLoadContext = $transport.LoadContext
        $sidecarWeak = [WeakReference]::new($sidecarLoadContext)
        $sidecarLoadContext = $null
        $mcpTransport = $null
        $mcpWeak = $null
        $mcpRuntime = $null
        $server = $null
        $response = $null
        try {
            $transport.Kind | Should -Be 'in-process'
            $transport.HasExited | Should -BeFalse
            $authenticated = Initialize-SetupCopilotSidecarHandshake -Process $transport
            $script:SetupCopilotSidecarNeedsHandshake = $false
            $authenticated | Should -BeTrue
            Set-SetupCopilotContext -Surface 'In-process test' -Context @{} -Actions @()
            (Invoke-SetupCopilotSidecarConfigure) | Should -BeTrue
            $reply = Invoke-SetupCopilotSidecarChat -Message 'hello'
            $reply.Success | Should -BeTrue
            $reply.Text | Should -Be 'Fake reply: hello'

            $mcpRuntime = Get-SetupCopilotMcpRuntime
            $mcpRuntime.HostMode | Should -Be 'in-process'
            $server = Start-SetupCopilotMcpHttpServer -Runtime $mcpRuntime
            $mcpTransport = $script:SetupCopilotMcpHttpProcess
            $mcpTransport.Kind | Should -Be 'in-process'
            $mcpLoadContext = $mcpTransport.LoadContext
            $mcpWeak = [WeakReference]::new($mcpLoadContext)
            $mcpLoadContext = $null
            $server.Url | Should -Match '^http://127\.0\.0\.1:\d+/mcp$'
            $body = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}'
            $response = Invoke-WebRequest -Uri $server.Url -Method Post -ContentType 'application/json' -Headers @{ Authorization = 'Bearer ' + $server.Token } -Body $body -UseBasicParsing -SkipHttpErrorCheck
            $response.StatusCode | Should -Be 200
            (($response.Content | ConvertFrom-Json).result.serverInfo.name) | Should -Be 'alm4dataverse-setup'
        }
        finally {
            Stop-SetupCopilotMcpHttpServer
            Stop-SetupCopilotSidecar
        }
        $transport.HasExited | Should -BeTrue
        $mcpTransport.HasExited | Should -BeTrue
        $transport = $null
        $mcpTransport = $null
        $reply = $null
        $mcpRuntime = $null
        $server = $null
        $response = $null
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        [GC]::Collect()
        $sidecarWeak.IsAlive | Should -BeFalse
        $mcpWeak.IsAlive | Should -BeFalse
    }

    It 'prepares the MCP bridge without installing the Copilot SDK' {
        $savedBridge = $env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE
        $savedLoader = $env:ALM4DATAVERSE_COPILOT_MCP_LOADER
        try {
            $env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE = $null
            $env:ALM4DATAVERSE_COPILOT_MCP_LOADER = $null
            $runtime = Get-SetupCopilotMcpRuntime
            $runtime.PowerShellPath | Should -Not -BeNullOrEmpty
            $runtime.HelperSource | Should -Match 'CopilotMcpBridgeHelper\.cs$'
            Test-Path -LiteralPath $runtime.HelperSource | Should -BeTrue
            Test-Path -LiteralPath $runtime.LoaderPath | Should -BeTrue
            $runtime.HandshakePath | Should -Match 'setup-host\.json$'

            $env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE = Join-Path $TestDrive 'missing-bridge.dll'
            { Get-SetupCopilotMcpRuntime } | Should -Throw '*does not point to a file*'
        }
        finally {
            $env:ALM4DATAVERSE_COPILOT_MCP_BRIDGE = $savedBridge
            $env:ALM4DATAVERSE_COPILOT_MCP_LOADER = $savedLoader
        }
    }

    It 'reports a sidecar process that has already exited and validates runtime overrides' {
        $info = [System.Diagnostics.ProcessStartInfo]::new()
        $info.FileName = Get-SetupCopilotPowerShellPath
        $info.Arguments = '-NoLogo -NoProfile -NonInteractive -Command "exit 1"'
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $process = [System.Diagnostics.Process]::Start($info)
        try {
            $process.WaitForExit(5000) | Should -BeTrue
            { Read-SetupCopilotSidecarMessage -Process $process -TimeoutMilliseconds 100 } | Should -Throw '*stopped unexpectedly*'
        }
        finally {
            $process.Dispose()
        }
        $savedSidecar = $env:ALM4DATAVERSE_COPILOT_SIDECAR
        $savedLoader = $env:ALM4DATAVERSE_COPILOT_LOADER
        try {
            $env:ALM4DATAVERSE_COPILOT_SIDECAR = Join-Path $TestDrive 'missing-helper.dll'
            { Get-SetupCopilotRuntime } | Should -Throw '*does not point to a file*'
            $env:ALM4DATAVERSE_COPILOT_SIDECAR = Join-Path $script:repoRoot 'setup/copilot/sidecar/CopilotSidecarHelper.cs'
            $env:ALM4DATAVERSE_COPILOT_LOADER = Join-Path $TestDrive 'missing-loader.ps1'
            { Get-SetupCopilotRuntime } | Should -Throw '*does not point to a file*'
        }
        finally {
            $env:ALM4DATAVERSE_COPILOT_SIDECAR = $savedSidecar
            $env:ALM4DATAVERSE_COPILOT_LOADER = $savedLoader
        }
    }
    It 'omits credentials embedded in an environment BYOK URL from status and browser state' {
        $saved = @{
            Base = $env:ALM4DATAVERSE_BYOK_BASE_URL
            Model = $env:ALM4DATAVERSE_BYOK_MODEL
            Key = $env:ALM4DATAVERSE_BYOK_API_KEY
        }
        try {
            $env:ALM4DATAVERSE_BYOK_BASE_URL = 'http://user:secret@127.0.0.1:9555/v1'
            $env:ALM4DATAVERSE_BYOK_MODEL = 'fake-helpful-model'
            $env:ALM4DATAVERSE_BYOK_API_KEY = 'test-secret-not-for-output'
            $status = Get-SetupCopilotByokStatus
            $status.Configured | Should -BeFalse
            $status.BaseUrl | Should -Be ''
            $status.Host | Should -Be ''
            ($status | ConvertTo-Json) | Should -Not -Match 'user:secret|127\.0\.0\.1:9555'
            $script:SetupCopilotUiState = $null
            $ui = Get-SetupCopilotUiState
            $ui.byok | Should -BeFalse
            ($ui | ConvertTo-Json -Depth 8) | Should -Not -Match 'user:secret|127\.0\.0\.1:9555'
        }
        finally {
            $env:ALM4DATAVERSE_BYOK_BASE_URL = $saved.Base
            $env:ALM4DATAVERSE_BYOK_MODEL = $saved.Model
            $env:ALM4DATAVERSE_BYOK_API_KEY = $saved.Key
        }
    }

    It 'describes operator-local BYOK configuration without exposing its credential' {
        $saved = @{
            Base = $env:ALM4DATAVERSE_BYOK_BASE_URL
            Model = $env:ALM4DATAVERSE_BYOK_MODEL
            Key = $env:ALM4DATAVERSE_BYOK_API_KEY
        }
        try {
            (Get-SetupCopilotByokStatus).Configured | Should -BeFalse
            $env:ALM4DATAVERSE_BYOK_BASE_URL = 'http://127.0.0.1:9555/v1'
            $env:ALM4DATAVERSE_BYOK_MODEL = 'fake-helpful-model'
            $env:ALM4DATAVERSE_BYOK_API_KEY = 'test-secret-not-for-output'
            $status = Get-SetupCopilotByokStatus
            $status.Configured | Should -BeTrue
            $status.Host | Should -Be '127.0.0.1:9555'
            $status.Model | Should -Be 'fake-helpful-model'
            ($status | ConvertTo-Json) | Should -Not -Match 'test-secret-not-for-output|ALM4DATAVERSE_BYOK_API_KEY'
            $script:SetupCopilotUiState = $null
            $ui = Get-SetupCopilotUiState
            $ui.byok | Should -BeTrue
            $ui.byokHost | Should -Be '127.0.0.1:9555'
            ($ui | ConvertTo-Json -Depth 8) | Should -Not -Match 'test-secret-not-for-output'
        }
        finally {
            $env:ALM4DATAVERSE_BYOK_BASE_URL = $saved.Base
            $env:ALM4DATAVERSE_BYOK_MODEL = $saved.Model
            $env:ALM4DATAVERSE_BYOK_API_KEY = $saved.Key
        }
    }
}
}
