BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    if (-not ('Alm4DataverseSetupWebTestActions' -as [type])) {
        Add-Type -TypeDefinition @'
using System.Collections.Generic;

public static class Alm4DataverseSetupWebTestActions
{
    public static readonly Queue<object> Queue = new Queue<object>();
}
'@
    }
    $script:launcherRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-web-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:launcherRoot -Force | Out-Null
    $script:webHost = Initialize-SetupWebHost -Provider 'GitHub' -ProductVersion '1.2.3-test' -Title 'Test setup' -NoBrowser -LauncherWorkingDirectory $script:launcherRoot
    $script:baseUrl = "http://127.0.0.1:$($script:webHost.Port)"
}

AfterAll {
    Close-SetupWebHost
    Remove-Item -LiteralPath $script:launcherRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Embedded browser setup assets' {
    It 'serves complete HTML, CSS and JavaScript assets' {
        $html = Get-SetupWebUiAsset -Name 'index.html'
        $css = Get-SetupWebUiAsset -Name 'app.css'
        $js = Get-SetupWebUiAsset -Name 'app.js'

        $html | Should -Match 'logo\.png'
        $html | Should -Match 'app\.css'
        $html | Should -Match 'app\.js'
        $html | Should -Match 'id="stage"'
        $html | Should -Match 'repository-chip'
        $html | Should -Match 'footer-status'
        $html | Should -Not -Match 'busy-indicator'
        $js | Should -Match 'busy-spinner'
        $html | Should -Match 'id="device-banner"'
        $html | Should -Match 'role="dialog"'
        $html | Should -Match 'aria-modal="true"'
        $css | Should -Match 'body\.device-signin'
        $css | Should -Match '\.device-banner'
        $css | Should -Match '(?s)\.device-banner\s*\{[^}]*z-index:\s*60'
        $js | Should -Match "classList\.add\('device-signin'\)"
        $html | Should -Not -Match 'Everything runs locally'
        $js | Should -Match 'data-reset-default'
        $js | Should -Match 'Default: <strong>'
        $js | Should -Not -Match 'Leave blank to keep'
        $css | Should -Match '\.step-card'
        $css | Should -Match '\.step-card-main'
        $css | Should -Match '\.step-subitems'
        $css | Should -Match '\.wizard-menu-actions'
        $css | Should -Match '\.wizard-warnings'
        $css | Should -Match '\.step-warning'
        $css | Should -Match '\.diff-context-collapsed'
        $css | Should -Match '\.subitem-tree'
        $css | Should -Match '\.subitem-branch-icon\.is-warning'
        $js | Should -Match "typeIcon === 'warning'"
        $css | Should -Not -Match '\.busy-indicator'
        $css | Should -Match '\.busy-spinner-arc'
        $css | Should -Match '\.working-card'
        $css | Should -Match '\.working-status'
        $css | Should -Match '\.working-latest-output'
        $css | Should -Match '\.working-output'
        $js | Should -Match '<details class="working-output"'
        $js | Should -Match 'var isWorking = promptBusy'
        $js | Should -Match 'getWorkingRenderSignature'
        $js | Should -Match 'updateWorkingStatusLine'
        $js | Should -Match 'working-output-log'
        $js | Should -Match 'updateWorkingOutput'
        $css | Should -Not -Match '\.wizard-progress'
        $js | Should -Not -Match 'wizard-progress'
        $js | Should -Match 'renderPromptContext'
        $js | Should -Match 'renderBrowse'
        $js | Should -Match 'blockingSteps'
        $js | Should -Match 'Warnings to review before Preview'
        $js | Should -Match 'collapsedcontext'
        $js | Should -Match '<details class="diff-context-collapsed">'
        $js | Should -Match 'Nothing is blocking Preview or Apply'
        $js | Should -Not -Match 'var reasons = actions\.filter'
        $js | Should -Not -Match "actionButtons \+ '</div>' \+ reasons"
        $js | Should -Match 'data-browse-enter'
        $js | Should -Match 'data-browse-select'
        $js | Should -Match 'data-browse-use'
        $html | Should -Match 'icon-folder'
        $html | Should -Match 'icon-file'
        $html | Should -Match 'id="icon-dashboard"'
        $html | Should -Match 'icon-runtimevalues'
        $css | Should -Match '\.browse-grid'
        $css | Should -Match '\.browse-tile'
        $js | Should -Match "if \(prompt\.kind === 'review'\) \{"
        $css | Should -Match '\.context-card \.blocks'
        $css | Should -Match 'data-theme="dark"'
        $html | Should -Match 'theme-toggle'
        $js | Should -Match 'api/state'
        $js | Should -Match 'wizard'
        $js | Should -Match 'choice-filter'
        $js | Should -Match 'menu-action btn-'
        $js | Should -Match 'renderMultiSelect'
        $js | Should -Match 'data-row-action'
        $js | Should -Match 'menu-table-row-action-primary'
        $js | Should -Match 'item\.editable === false'
        $js | Should -Match 'var rowLabel = item\.editable === false'
        $js | Should -Match 'function formHtml\(section\)'
        $js | Should -Match 'function treeHtml\(section\)'
        $js | Should -Match 'menu-tree-children'
        $js | Should -Match 'type="text" readonly tabindex="-1"'
        $css | Should -Match '\.menu-action-section'
        $css | Should -Match '\.menu-table-row-actions'
        $css | Should -Match '\.menu-tree-children'
        $css | Should -Match '\.menu-form-field'
        $css | Should -Match '\.menu-action-buttons'
        $css | Should -Match '\.multi-choice-list'
        $js | Should -Not -Match 'showBusy'
        $js | Should -Match 'buildSubItemTree'
        $js | Should -Match 'renderSubItemTree'
        $js | Should -Match 'wizard\.menuActions'
        $js | Should -Match 'wizard-menu-action'
        $js | Should -Match "icon\('dashboard'\)"
        $js | Should -Match 'interactiveVersion'
        $js | Should -Match 'asArray'
        $js | Should -Match 'checkStatusLabel'
        $js | Should -Match 'aria-label="PR #'
        $js | Should -Match 'dashboardErrorHtml'
        $js | Should -Match 'role="alert"'
        $js | Should -Match 'dashboard-statusline'
        $js | Should -Match "classList\.toggle\('dashboard-mode'"
        $js | Should -Match 'data-dashboard-action="settings"'
        $js | Should -Match 'data-dashboard-action="compare"'
        $js | Should -Match 'renderDashboardReleaseView'
        $js | Should -Match 'data-dashboard-view="release"'
        $js | Should -Match 'dashboard-release-table'
        $js | Should -Match 'dashboard-release-pinned'
        $js | Should -Match 'dashboard-release-group-toggle'
        $js | Should -Match 'dashboard-release-check is-superseded'
        $js | Should -Match 'dashboardExpandedGroups'
        $js | Should -Match 'data-dashboard-action="deploy"'
        $js | Should -Match 'dashboard-branch-filter'
        $css | Should -Match ':root\.dashboard-mode body'
        $css | Should -Match '\.dashboard-deployments'
        $css | Should -Match '\.dashboard-env-card'
        $css | Should -Match '\.dashboard-view-switch'
        $js | Should -Match 'postToLauncher'
        $js | Should -Match 'publishEmbeddedState'
        $js | Should -Match 'alm4dataverse-setup'
        $js | Should -Match 'pptb-alm4dataverse-setup'
        $js | Should -Match 'open-url'
        $js | Should -Match "postToLauncher\('copy'"
        $js | Should -Match "copyText\(text, 'Device code copied\.'\)"
        $js | Should -Match "classList\.add\('embedded'\)"
        $css | Should -Match ':root\.embedded \.shell-header'
        $css | Should -Match 'display:\s*none'
        $css | Should -Match 'search-field'
        $css.Length | Should -BeGreaterThan 10000
        $html | Should -Not -Match 'id="copilot-model-select"'
        $html | Should -Match 'id="github-copilot-colour"'
        $html | Should -Match 'url\(#github-copilot-colour\)'
        $html | Should -Match 'for ALM4Dataverse'
        $html | Should -Match '<span class="copilot-preview-tag">Experimental</span>'
        $html | Should -Match 'id="copilot-env-dialog"'
        $html | Should -Match 'ALM4DATAVERSE_BYOK_BASE_URL'
        $html | Should -Match 'ALM4DATAVERSE_BYOK_API_KEY_COMMAND'
        $html | Should -Match 'Environment-provided keys and commands stay in memory only'
        $js | Should -Match 'byokKeyStored'
        $js | Should -Match 'Using key from environment or session'
        $js | Should -Match 'Non-secret endpoint details and model are remembered'
        $js | Should -Match 'copilot-copilot-model'
        $js | Should -Match 'copilot-byok-model'
        $js | Should -Match 'Use your own model endpoint \(BYOK\)'
        $js | Should -Match 'show-byok-env'
        $js | Should -Match 'showModal'
        $html | Should -Match 'AI answers can be wrong'
        $js | Should -Match 'copilot-mcp-info'
        $js | Should -Match 'copy-mcp-token'
        $js | Should -Match 'mcpHttpUrl'
        $js | Should -Match 'Use MCP'
        $js | Should -Match 'No GitHub Copilot sign-in or BYOK is needed'
        $js | Should -Match 'fileEdits'
        $js | Should -Match 'confirmedFileEditPaths'
        $js | Should -Match 'promptChoice'
        $js | Should -Match 'planPromptChoice'
        $js | Should -Match 'copilot-agent-bar'
        $js | Should -Match 'stop-agent'
        [regex]::IsMatch($js, "close\.addEventListener\('click',[\s\S]{0,500}postCopilotAction\(\{ operation: 'stop-agent' \}, false, true\)") | Should -BeTrue
        $js | Should -Match 'driveCopilotAgent'
        $js | Should -Match 'agent-continue'
        $js | Should -Match 'data-message-kind="action"'
        $js | Should -Match 'copilot-action-label'
        $css | Should -Match '\.copilot-msg\.action'
        $css | Should -Match '\.copilot-msg\.warning'
        $css | Should -Match '\.copilot-msg\.error'
        $js | Should -Match 'reads repository files'
        $js | Should -Match 'repository file edits for your approval'
        $js | Should -Match 'Read existing repository text files when needed'
        $js | Should -Match 'Plans a new or existing setup end to end'
        $js | Should -Match 'screen choices and repository file edits'
        $html | Should -Not -Match 'Your repository cannot turn'
        $js | Should -Not -Match 'Answers are AI-generated'
        $js | Should -Match 'data-copilot-action="use-byok"'
        $html | Should -Match 'id="icon-model"'
        $js | Should -Match 'copilot-model-picker'
        $js | Should -Match 'copilotModelPickerHtml'
        $html | Should -Not -Match '<label for="copilot-copilot-model">|>Model</label>'
        $css | Should -Match '\.copilot-byok-card'
        $css | Should -Match '\.copilot-byok-fields'
        $css | Should -Match '\.copilot-model-picker'
        $css | Should -Match '\.copilot-subtitle'
        $css | Should -Match '\.copilot-env-dialog'
        $css | Should -Match '\.copilot-fab-subtitle'
        $html | Should -Not -Match 'paperclip|Paperclip'
        $js.Length | Should -BeGreaterThan 10000
    }

    It 'embeds the pinned Lucide icon set with every semantic symbol' {
        $html = Get-SetupWebUiAsset -Name 'index.html'
        $js = Get-SetupWebUiAsset -Name 'app.js'
        $expectedIcons = @(
            'check', 'dismiss', 'info', 'sun', 'moon', 'repo', 'search', 'activity',
            'warning', 'clock', 'branch', 'pull-request', 'commit', 'tag', 'environment',
            'settings', 'solution', 'data', 'runtimevalues', 'asset', 'hook', 'plus',
            'blocked', 'folder', 'file', 'identity', 'key', 'shield', 'project',
            'mapping', 'export', 'import', 'codeapp', 'codesite', 'chevron', 'refresh',
            'arrow-left', 'arrow-up', 'dashboard'
        )
        $symbols = @([regex]::Matches($html, '<symbol id="icon-(?<id>[^"]+)"[^>]*>') |
                ForEach-Object { $_.Groups['id'].Value })
        foreach ($name in $expectedIcons) {
            $symbols | Should -Contain $name
        }
        $html | Should -Match 'Lucide v1\.91\.0'
        $html | Should -Match 'ISC license'
        foreach ($symbol in [regex]::Matches($html, '<symbol id="icon-[^>]+>')) {
            $symbol.Value | Should -Match 'viewBox="0 0 24 24"'
            $symbol.Value | Should -Match 'fill="none"'
            $symbol.Value | Should -Match 'stroke="currentColor"'
            $symbol.Value | Should -Match 'stroke-width="2"'
        }

        $literalIcons = @([regex]::Matches($js, "icon\('(?<name>[a-z0-9-]+)'") |
                ForEach-Object { $_.Groups['name'].Value } |
                Select-Object -Unique)
        foreach ($name in $literalIcons) {
            $symbols | Should -Contain $name
        }
    }

    It 'keeps the embedded logo identical to logo.png' {
        $expected = [System.IO.File]::ReadAllBytes((Join-Path $repoRoot 'logo.png'))
        $actual = Get-SetupWebLogo
        $actual | Should -BeOfType [byte]
        $actual.Length | Should -Be $expected.Length
        [System.Linq.Enumerable]::SequenceEqual([byte[]]$actual, [byte[]]$expected) | Should -BeTrue
    }
}

Describe 'Loopback setup web server' {
    It 'compiles the server type once' {
        (Get-SetupWebServerType).FullName | Should -Be 'ALM4Dataverse.SetupWebHost'
        (Get-SetupWebServerType) | Should -Be (Get-SetupWebServerType)
    }

    It 'serves the application shell, logo and API state' {
        $page = Invoke-WebRequest -Uri "$script:baseUrl/" -UseBasicParsing
        $page.StatusCode | Should -Be 200
        $page.Content | Should -Match 'ALM4Dataverse'

        $logo = Invoke-WebRequest -Uri "$script:baseUrl/logo.png" -UseBasicParsing
        $logo.StatusCode | Should -Be 200
        $logo.RawContentLength | Should -BeGreaterThan 1000

        $state = Invoke-WebRequest -Uri "$script:baseUrl/api/state?token=$($script:webHost.Token)" -UseBasicParsing | ConvertFrom-Json
        $state.state.app | Should -Be 'GitHub'
        $state.state.version | Should -Be '1.2.3-test'
        $state.deviceCode | Should -Be ''
    }

    It 'rejects API requests without the action token' {
        { Invoke-WebRequest -Uri "$script:baseUrl/api/state?token=wrong" -UseBasicParsing } | Should -Throw '*403*'
        { Invoke-WebRequest -Uri "$script:baseUrl/api/heartbeat?token=wrong" -UseBasicParsing } | Should -Throw '*403*'
        { Invoke-WebRequest -Uri "$script:baseUrl/api/action?token=wrong" -Method Post -Body '{}' -UseBasicParsing } | Should -Throw '*403*'
        { Invoke-WebRequest -Uri "$script:baseUrl/api/shutdown?token=wrong" -Method Post -Body '{}' -UseBasicParsing } | Should -Throw '*403*'
    }

    It 'accepts one action and exposes device code text separately from state' {
        $payload = '{"action":"choose","value":2}'
        $response = Invoke-WebRequest -Uri "$script:baseUrl/api/action?token=$($script:webHost.Token)" -Method Post -ContentType 'application/json' -Body $payload -UseBasicParsing
        $response.StatusCode | Should -Be 200
        $script:webHost.Server.WaitForAction(2000) | Should -Be $payload

        $script:webHost.Server.PublishDeviceCode("Sign in with code ABC-123`nhttps://example.com/device")
        $state = Invoke-WebRequest -Uri "$script:baseUrl/api/state?token=$($script:webHost.Token)" -UseBasicParsing | ConvertFrom-Json
        $state.deviceCode | Should -Match 'ABC-123'
        $script:webHost.Server.ClearDeviceCode()
        $state = Invoke-WebRequest -Uri "$script:baseUrl/api/state?token=$($script:webHost.Token)" -UseBasicParsing | ConvertFrom-Json
        $state.deviceCode | Should -Be ''
    }

    It 'accepts action bodies up to sixteen MiB and rejects larger requests' {
        $largePayload = '{"action":"choose","value":1,"padding":"' + ('x' * 1200000) + '"}'
        $response = Invoke-WebRequest -Uri "$script:baseUrl/api/action?token=$($script:webHost.Token)" -Method Post -ContentType 'application/json' -Body $largePayload -UseBasicParsing
        $response.StatusCode | Should -Be 200
        $script:webHost.Server.WaitForAction(2000) | Should -Be $largePayload

        $client = [System.Net.Sockets.TcpClient]::new()
        try {
            $client.Connect('127.0.0.1', [int]$script:webHost.Port)
            $stream = $client.GetStream()
            $request = "POST /api/action?token=$($script:webHost.Token) HTTP/1.1`r`nHost: 127.0.0.1`r`nContent-Type: application/json`r`nContent-Length: 16777217`r`nConnection: close`r`n`r`n"
            $requestBytes = [System.Text.Encoding]::ASCII.GetBytes($request)
            $stream.Write($requestBytes, 0, $requestBytes.Length)
            $stream.Flush()
            $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::ASCII)
            $reader.ReadLine() | Should -Match '^HTTP/1\.1 413'
            $reader.Dispose()
        }
        finally {
            $client.Dispose()
        }
    }

    It 'publishes immediate-action confirmation prompts as operator-only choices' {
        Mock Read-SetupWebPromptAction { [pscustomobject]@{ action = 'no' } }
        Mock Publish-SetupWebPrompt {
            param($Prompt)
            $script:capturedOperatorPrompt = $Prompt
            return 'prompt-operator-confirmation'
        }
        try {
            $result = Read-SetupWebYesNo -Prompt 'Create repository now?' -DefaultNo -OperatorConfirmation
            $result | Should -BeFalse
            $script:capturedOperatorPrompt.operatorConfirmation | Should -BeTrue
            $script:capturedOperatorPrompt.kind | Should -Be 'yesno'
        }
        finally {
            Remove-Variable -Name capturedOperatorPrompt -Scope Script -ErrorAction SilentlyContinue
            $script:SetupWebLastPublish = [datetime]::MinValue
        }
    }

    It 'returns not found for unknown assets and method errors for wrong verbs' {
        { Invoke-WebRequest -Uri "$script:baseUrl/missing.txt" -UseBasicParsing } | Should -Throw '*404*'
        { Invoke-WebRequest -Uri "$script:baseUrl/api/state?token=$($script:webHost.Token)" -Method Post -Body '{}' -UseBasicParsing } | Should -Throw '*405*'
    }

    It 'serves the repository root only to the MCP bridge token and tracks the configured root' {
        $previousRoot = Get-SetupCopilotRepositoryRoot
        $repository = (Resolve-Path -LiteralPath 'setup').Path
        Set-SetupCopilotRepositoryRoot -Path $repository
        $script:webHost.Server.SetCopilotRepositoryBridgeToken('bridge-test')
        try {
            $uri = "$script:baseUrl/api/copilot/repository-root?token=$($script:webHost.Token)"
            { Invoke-WebRequest -Uri $uri -Method Post -UseBasicParsing } | Should -Throw '*403*'
            { Invoke-WebRequest -Uri $uri -Method Post -Headers @{ 'X-Copilot-Bridge-Token' = 'wrong' } -UseBasicParsing } | Should -Throw '*403*'
            { Invoke-WebRequest -Uri "$script:baseUrl/api/copilot/repository-root?token=wrong" -Method Post -Headers @{ 'X-Copilot-Bridge-Token' = 'bridge-test' } -UseBasicParsing } | Should -Throw '*403*'
            { Invoke-WebRequest -Uri $uri -UseBasicParsing } | Should -Throw '*405*'
            $result = Invoke-RestMethod -Uri $uri -Method Post -Headers @{ 'X-Copilot-Bridge-Token' = 'bridge-test' }
            $result.root | Should -Be $repository
        }
        finally {
            Set-SetupCopilotRepositoryRoot -Path $previousRoot
            $script:webHost.Server.SetCopilotRepositoryBridgeToken('')
        }
    }

    It 'pauses an active agent at an operator-only confirmation and resumes after the answer' {
        Mock Get-SetupCopilotPreference {
            [pscustomobject]@{
                Enabled        = $true
                McpEnabled     = $false
                ConsentVersion = 1
                UpdatedAt      = $null
                ModelSource    = ''
                CopilotModel   = ''
                Byok           = $null
            }
        }
        $savedUiState = $script:SetupCopilotUiState
        $savedPrompt = $script:SetupWebPrompt
        $savedBusy = $script:SetupWebBusy
        $savedFinished = $script:SetupWebFinished
        $savedResumeFlag = $script:SetupCopilotAgentResumeAfterPrompt
        $savedConfirmations = @($script:SetupCopilotOperatorConfirmations)
        $savedPendingConfirmations = @{}
        foreach ($confirmationKey in @($script:SetupCopilotOperatorConfirmationPrompts.Keys)) {
            $savedPendingConfirmations[$confirmationKey] = $script:SetupCopilotOperatorConfirmationPrompts[$confirmationKey]
        }
        $script:SetupCopilotOperatorConfirmations = @()
        $script:SetupCopilotOperatorConfirmationPrompts = @{}
        try {
            $null = Get-SetupCopilotUiState
            Set-SetupCopilotUiState -Status 'ready' -Notice '' -ClearPlan -AgentActive $true -AgentWaiting $true -AgentPaused $false -AgentPausedReason '' -AgentWakeId 0
            $script:SetupWebFinished = $false
            $script:SetupWebPrompt = [ordered]@{ id = 'confirm-immediate'; kind = 'yesno'; title = 'Create repository now?' }
            Set-SetupCopilotPromptContext -Prompt ([ordered]@{
                    id                   = 'confirm-immediate'
                    kind                 = 'yesno'
                    title                = 'Create repository now?'
                    operatorConfirmation = $true
                    defaultYes           = $true
                })
            Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'agent-continue' })
            $state = Get-SetupCopilotUiState
            $state.agentActive | Should -BeTrue
            $state.agentPaused | Should -BeTrue
            $state.agentWaiting | Should -BeFalse
            $state.agentPausedReason | Should -Match 'immediate action'

            Mock Read-SetupWebAction { [pscustomobject]@{ id = 'confirm-immediate'; action = 'no' } }
            $answer = Read-SetupWebPromptAction -PromptId 'confirm-immediate'
            $answer.action | Should -Be 'no'
            $script:SetupCopilotAgentResumeAfterPrompt | Should -BeTrue
            $wakeBefore = [int](Get-SetupCopilotUiState).agentWakeId
            Complete-SetupWebPrompt -Message 'Continuing...'
            $state = Get-SetupCopilotUiState
            $state.agentWaiting | Should -BeTrue
            $state.agentPaused | Should -BeFalse
            $state.agentPausedReason | Should -Be ''
            $state.agentWakeId | Should -BeGreaterThan $wakeBefore

            Set-SetupCopilotContext -Surface 'Setup: Next screen' -Context ([ordered]@{ title = 'Next screen' }) -Actions @()
            $confirmations = @($script:SetupCopilotContext.context.operatorConfirmations)
            $confirmations.Count | Should -Be 1
            $confirmations[0].prompt | Should -Be 'Create repository now?'
            $confirmations[0].kind | Should -Be 'yesno'
            $confirmations[0].confirmationType | Should -Be 'immediate-action'
            $confirmations[0].response | Should -Be 'No'

            Invoke-SetupCopilotUiAction -Action ([pscustomobject]@{ operation = 'stop-agent' })
            $state = Get-SetupCopilotUiState
            $state.agentActive | Should -BeFalse
            $state.agentWaiting | Should -BeFalse
            $state.agentPaused | Should -BeFalse
            $state.messages[-1].text | Should -Match 'Agent stopped by operator'
            $state.messages[-1].kind | Should -Be 'warning'
        }
        finally {
            Stop-SetupCopilotAgentRun
            Clear-SetupCopilotPromptChoiceState
            $script:SetupCopilotAgentResumeAfterPrompt = $savedResumeFlag
            $script:SetupWebPrompt = $savedPrompt
            $script:SetupWebBusy = $savedBusy
            $script:SetupWebFinished = $savedFinished
            $script:SetupCopilotOperatorConfirmations = $savedConfirmations
            $script:SetupCopilotOperatorConfirmationPrompts = $savedPendingConfirmations
            $script:SetupCopilotUiState = $savedUiState
            $script:SetupWebLastPublish = [datetime]::MinValue
        }
    }

    It 'stops an active agent when the operator goes back or cancels a protected prompt' {
        Mock Get-SetupCopilotPreference {
            [pscustomobject]@{
                Enabled        = $true
                McpEnabled     = $false
                ConsentVersion = 1
                UpdatedAt      = $null
                ModelSource    = ''
                CopilotModel   = ''
                Byok           = $null
            }
        }
        $savedUiState = $script:SetupCopilotUiState
        $savedPrompt = $script:SetupWebPrompt
        $savedBusy = $script:SetupWebBusy
        $savedFinished = $script:SetupWebFinished
        $savedResumeFlag = $script:SetupCopilotAgentResumeAfterPrompt
        $savedConfirmations = @($script:SetupCopilotOperatorConfirmations)
        $savedPendingConfirmations = @{}
        foreach ($confirmationKey in @($script:SetupCopilotOperatorConfirmationPrompts.Keys)) {
            $savedPendingConfirmations[$confirmationKey] = $script:SetupCopilotOperatorConfirmationPrompts[$confirmationKey]
        }
        $script:SetupCopilotOperatorConfirmations = @()
        $script:SetupCopilotOperatorConfirmationPrompts = @{}
        $script:protectedPromptAction = $null
        try {
            foreach ($case in @(
                    @{ Action = 'back'; Id = 'confirm-back'; Response = 'Back' }
                    @{ Action = 'cancel'; Id = 'confirm-cancel'; Response = 'Cancelled' }
                )) {
                $null = Get-SetupCopilotUiState
                Set-SetupCopilotUiState -Status 'ready' -Notice 'old notice' -ClearPlan -AgentActive $true -AgentWaiting $false -AgentPaused $true -AgentPausedReason 'Waiting for confirmation.' -AgentWakeId 0
                $script:SetupWebFinished = $false
                $script:SetupWebPrompt = [ordered]@{ id = $case.Id; kind = 'review'; title = 'Apply changes?'; confirmation = $true }
                Set-SetupCopilotPromptContext -Prompt ([ordered]@{ id = $case.Id; kind = 'review'; title = 'Apply changes?'; confirmation = $true })
                $script:protectedPromptAction = [pscustomobject]@{ id = $case.Id; action = $case.Action }
                Mock Read-SetupWebAction { return $script:protectedPromptAction }
                $answer = Read-SetupWebPromptAction -PromptId $case.Id
                $answer.action | Should -Be $case.Action
                $state = Get-SetupCopilotUiState
                $state.agentActive | Should -BeFalse
                $state.agentWaiting | Should -BeFalse
                $state.agentPaused | Should -BeFalse
                $state.plan | Should -BeNullOrEmpty
                $state.notice | Should -Be ''
                $state.messages[-1].kind | Should -Be 'warning'
                $state.messages[-1].text | Should -Match ('answered ' + $case.Response)
                @($script:SetupCopilotOperatorConfirmations | Where-Object { $_.response -eq $case.Response }).Count | Should -BeGreaterThan 0
            }
        }
        finally {
            Stop-SetupCopilotAgentRun
            Clear-SetupCopilotPromptChoiceState
            $script:SetupCopilotAgentResumeAfterPrompt = $savedResumeFlag
            $script:SetupWebPrompt = $savedPrompt
            $script:SetupWebBusy = $savedBusy
            $script:SetupWebFinished = $savedFinished
            $script:SetupCopilotOperatorConfirmations = $savedConfirmations
            $script:SetupCopilotOperatorConfirmationPrompts = $savedPendingConfirmations
            $script:SetupCopilotUiState = $savedUiState
            $script:SetupWebLastPublish = [datetime]::MinValue
        }
    }

    It 'logs and continues an active agent after a dashboard plan executes' {
        $savedUiState = $script:SetupCopilotUiState
        $savedPrompt = $script:SetupWebPrompt
        $savedBusy = $script:SetupWebBusy
        $savedFinished = $script:SetupWebFinished
        $script:dashboardAgentReads = 0
        $script:dashboardAgentPayloads = [System.Collections.Generic.List[object]]::new()
        try {
            $null = Get-SetupCopilotUiState
            Set-SetupCopilotUiState -Status 'ready' -Notice '' -ClearPlan -AgentActive $true -AgentWaiting $false -AgentPaused $false -AgentPausedReason '' -AgentWakeId 0
            $script:SetupWebFinished = $false
            Mock Read-SetupWebPromptAction {
                $script:dashboardAgentReads++
                if ($script:dashboardAgentReads -eq 1) {
                    $exportAction = @($script:SetupCopilotContext.actions | Where-Object Kind -eq 'export' | Select-Object -First 1)[0]
                    $plan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                            summary = 'Start an export'
                            steps   = @([pscustomobject]@{ actionId = $exportAction.Id; reason = 'User asked for an export.' })
                        }) -Actions @($script:SetupCopilotContext.actions)
                    return [pscustomobject]@{
                        action               = 'copilot'
                        operation            = 'execute'
                        planToken            = $plan.id
                        steps                = @([pscustomobject]@{ actionId = $exportAction.Id })
                        confirmedRiskStepIds = @()
                        confirmedFileEditPaths = @()
                    }
                }
                return [pscustomobject]@{ action = 'dashboard'; operation = 'return' }
            }
            Invoke-SetupDashboardWeb -Title 'Agent dashboard' -Refresh { Get-SetupDashboardDemoSnapshot } -ActionHandler {
                param($payload)
                $script:dashboardAgentPayloads.Add($payload)
            }
            $script:dashboardAgentPayloads.Count | Should -Be 1
            $script:dashboardAgentPayloads[0].operation | Should -Be 'export'
            $state = Get-SetupCopilotUiState
            $state.agentActive | Should -BeTrue
            $state.agentWaiting | Should -BeTrue
            $state.agentPaused | Should -BeFalse
            @($state.messages | Where-Object { $_.text -match 'Agent action: Start EXPORT' }).Count | Should -BeGreaterThan 0
            @($state.messages | Where-Object { $_.text -match 'Agent action: Start EXPORT' })[0].kind | Should -Be 'action'
            $state.lastPlan.status | Should -Be 'completed'
        }
        finally {
            Stop-SetupCopilotAgentRun
            $script:SetupCopilotUiState = $savedUiState
            $script:SetupWebPrompt = $savedPrompt
            $script:SetupWebBusy = $savedBusy
            $script:SetupWebFinished = $savedFinished
            $script:SetupWebLastPublish = [datetime]::MinValue
        }
    }

    It 'returns the approved assistant screen choice through the active prompt wait' {
        Set-SetupCopilotPromptContext -Prompt ([ordered]@{
                id    = 'prompt-choice-test'
                kind  = 'menu'
                title = 'New or existing repository'
                items = @(
                    [ordered]@{ label = 'Set up a new application repository'; dimmed = $false }
                    [ordered]@{ label = 'Configure an existing repository'; dimmed = $false }
                )
            })
        $plan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                summary       = 'Configure existing repository'
                promptChoices = @([pscustomobject]@{ reason = 'Repository already exists.'; value = 'Configure an existing repository' })
            }) -Actions @()
        $script:queuedPromptAction = [pscustomobject]@{
            action     = 'copilot'
            operation  = 'execute'
            planToken  = $plan.id
            steps      = @()
            confirmedRiskStepIds = @()
            confirmedFileEditPaths = @()
        }
        Mock Read-SetupWebAction { return $script:queuedPromptAction }
        try {
            $choiceAction = Read-SetupWebPromptAction -PromptId 'prompt-choice-test'
            $choiceAction.action | Should -Be 'choose'
            $choiceAction.value | Should -Be '1'
            $choiceAction.id | Should -Be 'prompt-choice-test'
            (Get-SetupCopilotUiState).lastPlan.status | Should -Be 'completed'
        }
        finally {
            Clear-SetupCopilotPromptChoiceState
            $script:queuedPromptAction = $null
            $script:SetupWebLastPublish = [datetime]::MinValue
        }
    }

    It 'stops cleanly and wakes a waiting action reader' {
        $serverType = Get-SetupWebServerType
        $server = [System.Activator]::CreateInstance($serverType)
        $server.SetToken('token')
        $server.Start(0)
        $server.Port | Should -BeGreaterThan 0

        $shutdown = Invoke-WebRequest -Uri "http://127.0.0.1:$($server.Port)/api/shutdown?token=token" -Method Post -Body '{}' -UseBasicParsing
        $shutdown.StatusCode | Should -Be 200
        $server.WaitForAction(100) | Should -BeNullOrEmpty
        $server.Dispose()
    }

    It 'stops device-code polling when the web host is no longer running' {
        $serverType = Get-SetupWebServerType
        $server = [System.Activator]::CreateInstance($serverType)
        $server.SetToken('token')
        $server.Start(0)
        $savedHost = $script:SetupWebHost
        $savedPending = $script:SetupCopilotDeviceFlowPending
        $script:devicePollCount = 0
        try {
            $server.Stop()
            $script:SetupWebHost = [pscustomobject]@{ Server = $server; Token = 'token'; Port = $server.Port }
            $script:SetupCopilotDeviceFlowPending = $true
            Mock Update-SetupCopilotDeviceFlow {
                $script:devicePollCount++
                throw 'Device-code polling continued after the web host stopped.'
            }
            $result = Read-SetupWebAction -TimeoutSeconds -1
            $result | Should -BeNullOrEmpty
            $script:devicePollCount | Should -Be 0
        }
        finally {
            $script:SetupWebHost = $savedHost
            $script:SetupCopilotDeviceFlowPending = $savedPending
            $server.Dispose()
        }
    }

    It 'launches the browser only when the platform launcher succeeds' {
        $originalOS = $env:OS
        try {
            $env:OS = 'Windows_NT'
            Mock Start-Process { }
            Open-SetupWebBrowser -Url 'https://example.com' | Should -BeTrue

            Mock Start-Process { throw [System.InvalidOperationException]::new('no launcher') }
            Open-SetupWebBrowser -Url 'https://example.com' | Should -BeFalse
        }
        finally {
            $env:OS = $originalOS
        }
    }
}

Describe 'Browser state and prompt model' {
    BeforeEach {
        [Alm4DataverseSetupWebTestActions]::Queue.Clear()
        Mock Read-SetupWebAction {
            if ([Alm4DataverseSetupWebTestActions]::Queue.Count -gt 0) { return [Alm4DataverseSetupWebTestActions]::Queue.Dequeue() }
            throw [System.OperationCanceledException]::new('No queued test action.')
        }
        $script:SetupWebPendingGuidance = $null
        $script:SetupWebPendingBlocks = @()
    }

    It 'publishes activity with tones and caps the drawer' {
        $before = $script:webHost.Server.GetStateVersion()
        Add-SetupWebActivity -Text 'info line' -Tone 'info'
        Add-SetupWebActivity -Text 'warning line' -Tone 'warn'
        Add-SetupWebActivity -Text '' -Tone 'info'
        $payload = Get-SetupWebStatePayload
        @($payload.activity | Where-Object { $_.text -eq 'warning line' }).Count | Should -BeGreaterThan 0
        $script:webHost.Server.GetStateVersion() | Should -BeGreaterThan $before

        for ($index = 0; $index -lt 420; $index++) {
            Add-SetupWebActivity -Text "line $index" -Tone 'muted'
        }
        $payload = Get-SetupWebStatePayload
        @($payload.activity).Count | Should -Be 400
        $payload.activity[-1].text | Should -Be 'line 419'
    }

    It 'updates identity, busy state and explicit prompt blocks' {
        Publish-SetupWebIdentity -ProductVersion '9.9.9' -Reference 'feature/test'
        Publish-SetupWebRepository -Name 'contoso/app-platform' -Url 'https://example.com/contoso/app-platform'
        $payload = Get-SetupWebStatePayload
        $payload.version | Should -Be '9.9.9'
        $payload.ref | Should -Be 'feature/test'
        $payload.repository | Should -Be 'contoso/app-platform'
        $payload.repositoryUrl | Should -Be 'https://example.com/contoso/app-platform'
        $payload.documentationRepository | Should -Be 'ALM4Dataverse/ALM4Dataverse'

        $script:SetupWebPendingBlocks = @([ordered]@{ type = 'keyvalue'; heading = 'Queued'; values = @() })
        $prompt = Get-SetupWebPromptBase -Kind 'notice' -Title 'Queued blocks'
        $prompt.blocks.Count | Should -Be 1
        $prompt.eyebrow | Should -Not -BeNullOrEmpty
        @(Get-SetupWebContentQueue).Count | Should -Be 0

        $explicit = Get-SetupWebPromptBase -Kind 'notice' -Title 'Explicit' -Blocks @([ordered]@{ type = 'file'; path = 'x' })
        $explicit.blocks[0].path | Should -Be 'x'

        $beforeInteractive = (Get-SetupWebStatePayload).interactiveVersion
        $promptId = Publish-SetupWebPrompt -Prompt $prompt
        $payload = Get-SetupWebStatePayload
        $payload.prompt.id | Should -Be $promptId
        $payload.interactiveVersion | Should -BeGreaterThan $beforeInteractive
        Publish-SetupWebBusy -Message 'Working'
        $payload = Get-SetupWebStatePayload
        $payload.prompt | Should -BeNullOrEmpty
        $payload.busy | Should -Be 'Working'
    }

    It 'publishes the shared documentation source with the browser identity and help links' {
        $beforeApplicationRepository = (Get-SetupWebStatePayload).repository
        try {
            Publish-SetupWebIdentity -Reference 'feature/setup-guide' -Repository 'contoso/ALM4Dataverse'
            $payload = Get-SetupWebStatePayload
            $payload.ref | Should -Be 'feature/setup-guide'
            $payload.documentationRepository | Should -Be 'contoso/ALM4Dataverse'
            $payload.repository | Should -Be $beforeApplicationRepository
            $script:webHost.DocumentationRepository | Should -Be 'contoso/ALM4Dataverse'

            Get-SetupPromptHelpUrl -DocRelativePath 'docs/setup/automated-setup.md' |
                Should -Be 'https://github.com/contoso/ALM4Dataverse/tree/feature/setup-guide/docs/setup/automated-setup.md'

            Publish-SetupWebIdentity -Reference 'release/2026.12' -Repository 'fabrikam/shared-alm'
            $payload = Get-SetupWebStatePayload
            $payload.ref | Should -Be 'release/2026.12'
            $payload.documentationRepository | Should -Be 'fabrikam/shared-alm'
            Get-SetupPromptHelpUrl -DocRelativePath 'docs/usage/deploying.md' |
                Should -Be 'https://github.com/fabrikam/shared-alm/tree/release/2026.12/docs/usage/deploying.md'

            Write-SetupLauncherHandshake -Force
            $handshake = Get-Content -LiteralPath (Join-Path $script:webHost.StateDirectory 'setup-host.json') -Raw | ConvertFrom-Json
            $handshake.sharedRef | Should -Be 'release/2026.12'
            $handshake.sharedRepository | Should -Be 'fabrikam/shared-alm'
        }
        finally {
            Publish-SetupWebIdentity -Reference 'stable' -Repository 'ALM4Dataverse/ALM4Dataverse'
        }
    }

    It 'synchronizes documentation source updates with the browser identity' {
        $beforeApplicationRepository = (Get-SetupWebStatePayload).repository
        try {
            Set-Alm4DataverseDocumentationSource -Repository 'contoso/ALM4Dataverse' -Ref 'feature/selected'
            $payload = Get-SetupWebStatePayload
            $payload.ref | Should -Be 'feature/selected'
            $payload.documentationRepository | Should -Be 'contoso/ALM4Dataverse'
            $payload.repository | Should -Be $beforeApplicationRepository

            Set-Alm4DataverseDocumentationSource -Repository 'fabrikam/updated' -Ref 'main'
            $payload = Get-SetupWebStatePayload
            $payload.ref | Should -Be 'main'
            $payload.documentationRepository | Should -Be 'fabrikam/updated'
        }
        finally {
            Publish-SetupWebIdentity -Reference 'stable' -Repository 'ALM4Dataverse/ALM4Dataverse'
        }
    }

    It 'publishes device instructions beside the prompt state' {
        $prompt = Get-SetupWebPromptBase -Kind 'notice' -Title 'Device'
        $promptId = Publish-SetupWebPrompt -Prompt $prompt
        try {
            Publish-SetupWebDeviceCode -Message 'one-time code ABCD-1234'
            $state = Invoke-RestMethod -Uri "$script:baseUrl/api/state?token=$($script:webHost.Token)"
            $state.deviceCode | Should -Be 'one-time code ABCD-1234'
            $state.state.prompt.id | Should -Be $promptId
        }
        finally {
            Publish-SetupWebDeviceCode -Message ''
            Publish-SetupWebBusy -Message 'test cleanup'
        }

        $state = Invoke-RestMethod -Uri "$script:baseUrl/api/state?token=$($script:webHost.Token)"
        $state.deviceCode | Should -BeNullOrEmpty
    }

    It 'converts escaped Spectre markup to plain text' {
        ConvertFrom-SetupWebMarkup -Text '[[literal]] [red]error[/] [bold]bold[/]' | Should -Be '[literal] error bold'
        ConvertFrom-SetupWebMarkup -Text '' | Should -Be ''
    }

    It 'adds content blocks to capture instead of pending state' {
        $capture = [System.Collections.Generic.List[object]]::new()
        $script:SetupWebCaptureBlocks = $capture
        try {
            Add-SetupWebContentBlock -Block ([ordered]@{ type = 'file'; path = 'captured' })
            $capture.Count | Should -Be 1
            @(Get-SetupWebContentQueue).Count | Should -Be 0
        }
        finally {
            $script:SetupWebCaptureBlocks = $null
        }

        Add-SetupWebContentBlock -Block ([ordered]@{ type = 'file'; path = 'pending' })
        @(Get-SetupWebContentQueue)[0].path | Should -Be 'pending'
    }
}

Describe 'Browser prompt readers' {
    BeforeEach {
        [Alm4DataverseSetupWebTestActions]::Queue.Clear()
        Mock Read-SetupWebAction {
            if ([Alm4DataverseSetupWebTestActions]::Queue.Count -gt 0) { return [Alm4DataverseSetupWebTestActions]::Queue.Dequeue() }
            throw [System.OperationCanceledException]::new('No queued test action.')
        }
        $script:publishedPrompts = [System.Collections.Generic.List[object]]::new()
        Mock Publish-SetupWebPrompt {
            $script:publishedPrompts.Add($Prompt)
            return [string]$Prompt['id']
        }
        $script:SetupWebPendingGuidance = $null
        $script:SetupWebPendingBlocks = @()
        Clear-SetupWizardContext
        Clear-SetupPromptDocContext
        Remove-Variable -Name 'SetupCurrentSectionMessage' -Scope Script -ErrorAction SilentlyContinue
        $script:SetupGuidancePanelVisible = $false
    }

    AfterEach {
        Clear-SetupWizardContext
        Clear-SetupPromptDocContext
        Remove-Variable -Name 'SetupCurrentSectionMessage' -Scope Script -ErrorAction SilentlyContinue
    }

    It 'returns null for an empty menu' {
        Read-SetupWebMenu -Title 'Empty' -Items @() | Should -BeNullOrEmpty
        $script:publishedPrompts.Count | Should -Be 0
    }

    It 'publishes and returns browser multi-selections in source order' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; values = @(2, 0) })
        $selection = Read-SetupWebMultipleSelection `
            -Title 'Choose environments' `
            -Items @('Development', 'Test', 'Production') `
            -SelectedItems @('Test')

        $selection.Items | Should -Be @('Development', 'Production')
        $selection.Cancelled | Should -BeFalse
        $prompt = $script:publishedPrompts[0]
        $prompt.kind | Should -Be 'multiselect'
        $prompt.items[0].label | Should -Be 'Development'
        $prompt.items[1].selected | Should -BeTrue
        $prompt.items[2].selected | Should -BeFalse
    }

    It 'returns the original browser multi-selection when cancelled' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'cancel' })
        $selection = Read-SetupWebMultipleSelection `
            -Title 'Choose environments' `
            -Items @('Development', 'Test') `
            -SelectedItems @('Test')
        $selection.Items | Should -Be @('Test')
        $selection.Cancelled | Should -BeTrue
    }

    It 'shows per-item help under the browser menu choices' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 0 })
        Read-SetupWebMenu -Title 'Choose' -Items @('One', 'Two') -ItemHelp @{ One = 'First option.' } | Should -Be 0
        $script:publishedPrompts[0].items[0].hint | Should -Be 'First option.'
        $script:publishedPrompts[0].items[1].hint | Should -Be ''
    }

    It 'projects step help into the browser step view' {
        $step = [pscustomobject]@{ Name = 'Configure'; Help = 'Does a thing.'; Action = {} }
        $view = Get-SetupWebWizardStepView -Step $step -Index 0 -Complete $false -Locked $false -FurthestStepIndex 0 -RequireSequentialSteps $false -CurrentStepIndex 0
        $view.help | Should -Be 'Does a thing.'
    }

    It 'marks version-gated steps unavailable as plain text unless configuration needs attention' {
        $steps = @(
            [pscustomobject]@{ Name = 'Configure'; Action = {} }
            [pscustomobject]@{ Name = 'Configure Dynamics 365 apps'; IsOptional = $true; UnavailableReason = { 'Requires v1.37.1 or later.' }; Action = {} }
            [pscustomobject]@{ Name = 'Configure Solution Checker'; IsOptional = $true; UnavailableReason = 'Requires v1.37.1 or later.'; UnavailableWarning = 'Solution Checker has custom configuration.'; Action = {} }
        )
        $view = Get-SetupWebWizardView `
            -Title 'Version gated' `
            -Steps $steps `
            -CompletedSteps ([bool[]]@($false, $false, $false)) `
            -LockedSteps ([bool[]]@($false, $false, $false)) `
            -FurthestStepIndex 0 `
            -CurrentStepIndex 0 `
            -RequireSequentialSteps $false
        $view.steps[1].status | Should -Be 'blocked'
        $view.steps[1].statusLabel | Should -Be 'Unavailable'
        $view.steps[1].available | Should -BeFalse
        $view.steps[1].note | Should -Be 'Requires v1.37.1 or later.'
        $view.steps[1].warning | Should -Be ''
        $view.steps[2].status | Should -Be 'warning'
        $view.steps[2].statusLabel | Should -Be 'Warning'
        $view.steps[2].warning | Should -Be 'Solution Checker has custom configuration.'
        $view.steps[2].note | Should -Be ''
        $view.warnings | Should -Be @('Configure Solution Checker: Solution Checker has custom configuration.')
    }

    It 'returns the selected menu index and records the choice' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 1 })
        Read-SetupWebMenu -Title 'Choose' -Items @('One', 'Two', 'Three') -PromptGuidanceLines @('Warning: First issue.', 'Warning: Second issue.') | Should -Be 1
        $script:publishedPrompts[0].kind | Should -Be 'menu'
        $script:publishedPrompts[0].items.Count | Should -Be 3
        $script:publishedPrompts[0].guidance | Should -Contain 'Warning: First issue.'
        $script:publishedPrompts[0].guidance | Should -Contain 'Warning: Second issue.'
    }

    It 'browses folders visually and returns the selected folder' {
        $root = Join-Path $TestDrive 'browse-repo'
        $portal = Join-Path $root 'code-apps/portal'
        New-Item -ItemType Directory -Path $portal -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $portal 'power.config.json') -Value '{}'

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'enter'; value = 'code-apps/portal' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'use-current' })

        Read-SetupWebRepositoryPath -RepositoryRoot $root -InitialRelativePath 'code-apps' -Title 'Browse project' -RepositoryBranch '' |
            Should -Be 'code-apps/portal'

        $script:publishedPrompts[0].kind | Should -Be 'browse'
        $script:publishedPrompts[0].path | Should -Be 'code-apps'
        $script:publishedPrompts[0].entries[0].name | Should -Be 'portal'
        $script:publishedPrompts[0].entries[0].markers | Should -Contain 'Code App'
        $script:publishedPrompts[1].path | Should -Be 'code-apps/portal'
        $script:publishedPrompts[1].breadcrumbs[-1].label | Should -Be 'portal'
    }

    It 'renders the repository browser upload control and sends base64 file content' {
        $js = Get-SetupWebUiAsset -Name 'app.js'
        $css = Get-SetupWebUiAsset -Name 'app.css'

        $js | Should -Match 'data-browse-upload'
        $js | Should -Match 'class="sr-only browse-upload-input" type="file" data-browse-upload'
        $js | Should -Match "action: 'upload'"
        $js | Should -Match 'readAsDataURL'
        $js | Should -Match 'file\.size > 8 \* 1024 \* 1024'
        $css | Should -Match '\.browse-upload:focus-within'
    }

    It 'uploads a repository file into the current folder and selects it' {
        $root = Join-Path $TestDrive 'browse-upload'
        New-Item -ItemType Directory -Path (Join-Path $root 'config') -Force | Out-Null
        $content = '<entities><entity name="contact"><fields><field name="contactid" /></fields></entity></entities>'
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'enter'; value = 'config' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{
                action        = 'upload'
                name          = 'uploaded-schema.xml'
                contentBase64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($content))
            })

        $result = Read-SetupWebRepositoryPath `
            -RepositoryRoot $root `
            -Title 'Choose a schema' `
            -AllowFiles `
            -UploadExtensions @('.xml') `
            -RepositoryBranch ''

        $result | Should -Be 'config/uploaded-schema.xml'
        Get-Content -LiteralPath (Join-Path $root 'config/uploaded-schema.xml') -Raw | Should -Be $content
        $script:publishedPrompts[0].allowUpload | Should -BeTrue
        $script:publishedPrompts[0].uploadAccept | Should -Be '.xml'
    }

    It 'rejects unsupported or existing uploaded files and keeps browsing' {
        $root = Join-Path $TestDrive 'browse-upload-errors'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'existing.xml') -Value '<entities />'
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{
                action        = 'upload'
                name          = 'notes.txt'
                contentBase64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('notes'))
            })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{
                action        = 'upload'
                name          = 'existing.xml'
                contentBase64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('<entities />'))
            })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'select'; value = 'existing.xml' })

        $result = Read-SetupWebRepositoryPath `
            -RepositoryRoot $root `
            -Title 'Choose a schema' `
            -AllowFiles `
            -UploadExtensions @('.xml') `
            -RepositoryBranch ''

        $result | Should -Be 'existing.xml'
        $script:publishedPrompts.Count | Should -Be 3
        $script:publishedPrompts[1].error | Should -Match 'must end in: \.xml'
        $script:publishedPrompts[2].error | Should -Match 'already exists'
    }

    It 'uploads empty files and rejects uploads without content' {
        $emptyRoot = Join-Path $TestDrive 'browse-empty-upload'
        New-Item -ItemType Directory -Path $emptyRoot -Force | Out-Null
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{
                action        = 'upload'
                name          = 'empty.xml'
                contentBase64 = ''
            })

        Read-SetupWebRepositoryPath `
            -RepositoryRoot $emptyRoot `
            -Title 'Choose a schema' `
            -AllowFiles `
            -UploadExtensions @('.xml') `
            -RepositoryBranch '' | Should -Be 'empty.xml'
        Test-Path -LiteralPath (Join-Path $emptyRoot 'empty.xml') -PathType Leaf | Should -BeTrue
        (Get-Item -LiteralPath (Join-Path $emptyRoot 'empty.xml')).Length | Should -Be 0

        $missingRoot = Join-Path $TestDrive 'browse-missing-upload-content'
        New-Item -ItemType Directory -Path $missingRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $missingRoot 'existing.xml') -Value '<entities />'
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{
                action = 'upload'
                name   = 'missing.xml'
            })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'select'; value = 'existing.xml' })

        Read-SetupWebRepositoryPath `
            -RepositoryRoot $missingRoot `
            -Title 'Choose a schema' `
            -AllowFiles `
            -UploadExtensions @('.xml') `
            -RepositoryBranch '' | Should -Be 'existing.xml'
        Test-Path -LiteralPath (Join-Path $missingRoot 'missing.xml') | Should -BeFalse
        $script:publishedPrompts[-1].error | Should -Match 'missing its content'
    }

    It 'reports a typed path error and stays in the browser' {
        $root = Join-Path $TestDrive 'browse-error-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'manual'; value = '../outside' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'use-current' })

        Read-SetupWebRepositoryPath -RepositoryRoot $root -Title 'Browse' -RepositoryBranch '' | Should -Be ''
        $script:publishedPrompts.Count | Should -Be 2
        $script:publishedPrompts[1].error | Should -Match 'inside'
    }

    It 'carries the current branch configuration summary into the edit menu prompt' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 0 })
        $mapping = [pscustomobject]@{
            BranchName    = 'main'
            Environments  = @([pscustomobject]@{ ShortName = 'TEST' })
            DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main' }
        }

        Show-SetupWebBranchEnvironmentMappingTable -BranchMappings @($mapping) | Out-Null
        $null = Read-SetupWebMenu -Title "Edit branch 'main'" -Items @('Done')

        $script:publishedPrompts[0].blocks.Count | Should -Be 1
        $script:publishedPrompts[0].blocks[0].type | Should -Be 'table'
        $script:publishedPrompts[0].blocks[0].rows[0][0] | Should -Be 'main'
    }

    It 'styles action and dim items without changing their indexes' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 1 })
        $result = Read-SetupWebMenu `
            -Title 'Styled' `
            -Items @('Setup one', 'Action', 'Dimmed one') `
            -ActionItems @('Action') `
            -ActionSectionFirst `
            -DimItems @('Dimmed one') `
            -ActionSectionTitle 'Actions' `
            -ItemStyles @{ 'Setup one' = 'bold white' }
        $result | Should -Be 1
        $prompt = $script:publishedPrompts[0]
        $prompt.actionFirst | Should -BeTrue
        $prompt.actionSectionTitle | Should -Be 'Actions'
        @($prompt.items | Where-Object { $_.label -eq 'Action' })[0].action | Should -BeTrue
        @($prompt.items | Where-Object { $_.label -eq 'Action' })[0].actionRole | Should -Be 'secondary'
        @($prompt.items | Where-Object { $_.label -eq 'Dimmed one' })[0].dimmed | Should -BeTrue
    }

    It 'publishes ordered menu sections while preserving the original choice indexes' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 1 })
        $result = Read-SetupWebMenu `
            -Title 'Configure records' `
            -Items @('Add record', 'Configured record', 'Done') `
            -MenuSections @(
                [pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true }
                [pscustomobject]@{ Title = 'Configured records'; StartIndex = 1; ItemCount = 1; IsAction = $false }
                [pscustomobject]@{ Title = 'More options'; StartIndex = 2; ItemCount = 1; IsAction = $true }
            )

        $result | Should -Be 1
        $prompt = $script:publishedPrompts[0]
        $prompt.sections.Count | Should -Be 3
        $prompt.sections[0].title | Should -Be 'Add'
        $prompt.sections[0].isAction | Should -BeTrue
        $prompt.sections[1].startIndex | Should -Be 1
        $prompt.sections[1].isAction | Should -BeFalse
        $prompt.sections[2].itemCount | Should -Be 1
        $prompt.sections[2].isAction | Should -BeTrue
        $prompt.items[0].action | Should -BeTrue
        $prompt.items[0].actionRole | Should -Be 'primary'
        $prompt.items[1].action | Should -BeFalse
        $prompt.items[2].action | Should -BeTrue
        $prompt.items[2].actionRole | Should -Be 'primary'
    }

    It 'publishes row actions and returns a validated table action result' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{
                action    = 'rowAction'
                value     = 1
                rowAction = 'Remove'
            })

        $result = Read-SetupWebMenu `
            -Title 'Configure records' `
            -Items @('Add record', 'Configured record', 'Done') `
            -MenuSections @(
                [pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true }
                [pscustomobject]@{
                    Title = 'Configured records'
                    StartIndex = 1
                    ItemCount = 1
                    Columns = @('Name')
                    Rows = @([pscustomobject]@{
                            Cells = @('Configured record')
                            CanEdit = $false
                            Actions = @([pscustomobject]@{ Name = 'Remove' })
                        })
                }
                [pscustomobject]@{ Title = 'More options'; StartIndex = 2; ItemCount = 1; IsAction = $true }
            )

        $result.Kind | Should -Be 'RowAction'
        $result.Index | Should -Be 1
        $result.Action | Should -Be 'Remove'
        $script:publishedPrompts[0].items[1].rowActions[0].name | Should -Be 'Remove'
        $script:publishedPrompts[0].items[1].editable | Should -BeFalse
    }

    It 'publishes nested menu rows with icons and validated row actions' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{
                action    = 'rowAction'
                value     = 1
                rowAction = 'Remove'
            })

        $result = Read-SetupWebMenu `
            -Title 'Configure branches and environments' `
            -Items @('Add a branch mapping', 'main', 'DEV: Dev-main - Full environment details', 'Done') `
            -MenuSections @(
                [pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true }
                [pscustomobject]@{
                    Title = 'Branches and environments'
                    StartIndex = 1
                    ItemCount = 2
                    Layout = 'Tree'
                    Rows = @(
                        [pscustomobject]@{
                            Depth = 1
                            Icon = 'branch'
                            Actions = @([pscustomobject]@{ Name = 'Remove' })
                        }
                        [pscustomobject]@{
                            Depth = 2
                            Icon = 'environment'
                            ConsoleLabel = 'DEV: Dev-main'
                            Actions = @()
                        }
                    )
                }
                [pscustomobject]@{ Title = 'More options'; StartIndex = 3; ItemCount = 1; IsAction = $true }
            )

        $result.Kind | Should -Be 'RowAction'
        $result.Index | Should -Be 1
        $result.Action | Should -Be 'Remove'
        $prompt = $script:publishedPrompts[0]
        $prompt.sections[1].layout | Should -Be 'tree'
        $prompt.items[1].depth | Should -Be 1
        $prompt.items[1].icon | Should -Be 'branch'
        $prompt.items[1].editable | Should -BeTrue
        $prompt.items[1].rowActions[0].name | Should -Be 'Remove'
        $prompt.items[2].depth | Should -Be 2
        $prompt.items[2].icon | Should -Be 'environment'
        $prompt.items[2].label | Should -Be 'DEV: Dev-main - Full environment details'
    }

    It 'publishes read-only form fields with their original edit indexes' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 1 })

        $result = Read-SetupWebMenu `
            -Title 'Configure settings' `
            -Items @('Enabled: true', 'Geography: Europe') `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Settings'
                    StartIndex = 0
                    ItemCount = 2
                    Layout = 'Form'
                    Columns = @('Field', 'Value')
                    Rows = @(
                        [pscustomobject]@{ Cells = @('Enabled', 'true') }
                        [pscustomobject]@{ Cells = @('Geography', 'Europe') }
                    )
                }
            )

        $result | Should -Be 1
        $prompt = $script:publishedPrompts[0]
        $prompt.sections[0].layout | Should -Be 'form'
        $prompt.items[1].label | Should -Be 'Geography: Europe'
        $prompt.items[1].cells | Should -Be @('Geography', 'Europe')
    }

    It 'rejects table actions that are not declared on the selected row' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{
                action    = 'rowAction'
                value     = 1
                rowAction = 'MoveDown'
            })

        $result = Read-SetupWebMenu `
            -Title 'Configure records' `
            -Items @('Add record', 'Configured record', 'Done') `
            -MenuSections @(
                [pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true }
                [pscustomobject]@{
                    Title = 'Configured records'
                    StartIndex = 1
                    ItemCount = 1
                    Columns = @('Name')
                    Rows = @([pscustomobject]@{ Cells = @('Configured record'); Actions = @() })
                }
                [pscustomobject]@{ Title = 'More options'; StartIndex = 2; ItemCount = 1; IsAction = $true }
            )

        $result | Should -BeNullOrEmpty
    }

    It 'returns null for an invalid menu choice' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 99 })
        Read-SetupWebMenu -Title 'Choose' -Items @('One', 'Two') | Should -BeNullOrEmpty
    }

    It 'treats a Back menu item as wizard navigation' {
        Set-SetupWizardContext -Title 'Wizard' -StepNames @('Step') -CurrentStepIndex 0
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 0 })
        { Read-SetupWebMenu -Title 'Choose' -Items @('Back', 'Other') } | Should -Throw '*__ALM4DATAVERSE_WIZARD_BACK__*'
    }

    It 'renders a single-item menu as a normal choice' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 0 })

        Read-SetupWebMenu -Title 'Continue?' -Items @('Continue') | Should -Be 0

        $script:publishedPrompts[0].kind | Should -Be 'menu'
        @($script:publishedPrompts[0].items).Count | Should -Be 1
        $script:publishedPrompts[0].items[0].label | Should -Be 'Continue'
    }

    It 'handles Back and Cancel actions on a menu' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'back' })
        { Read-SetupWebMenu -Title 'Root' -Items @('One', 'Two') } | Should -Throw '*cancelled*'

        Set-SetupWizardContext -Title 'Wizard' -StepNames @('Step') -CurrentStepIndex 0
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'back' })
        { Read-SetupWebMenu -Title 'Step prompt' -Items @('One', 'Two') } | Should -Throw '*__ALM4DATAVERSE_WIZARD_BACK__*'

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'cancel' })
        { Read-SetupWebYesNo -Prompt 'Cancel?' } | Should -Throw '*cancelled*'
    }

    It 'ignores an unknown menu action and accepts the next one' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'unexpected' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 0 })
        Read-SetupWebMenu -Title 'Choose' -Items @('One', 'Two') | Should -Be 0
    }

    It 'reads yes and no answers with the configured default' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'yes' })
        Read-SetupWebYesNo -Prompt 'Confirm?' | Should -BeTrue
        $script:publishedPrompts[0].defaultYes | Should -BeTrue

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'no' })
        Read-SetupWebYesNo -Prompt 'Confirm?' -DefaultNo | Should -BeFalse
        $script:publishedPrompts[1].defaultYes | Should -BeFalse
    }

    It 'accepts a default, trims typed text and allows an empty value' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = '' })
        Read-SetupWebTextWithDefault -Prompt 'Name' -DefaultValue 'default-name' | Should -Be 'default-name'
        $script:publishedPrompts[0].kind | Should -Be 'text'
        $script:publishedPrompts[0].default | Should -Be 'default-name'

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = '  typed  ' })
        Read-SetupWebTextWithDefault -Prompt 'Name' | Should -Be 'typed'

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = '   ' })
        Read-SetupWebTextWithDefault -Prompt 'Name' -AllowEmpty | Should -Be ''

        $script:publishedPrompts[2].allowEmpty | Should -BeTrue
    }

    It 'republishes text input with a validation error before accepting a value' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = '' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = 'valid' })
        Read-SetupWebTextWithDefault -Prompt 'Required' | Should -Be 'valid'
        $script:publishedPrompts.Count | Should -Be 2
        $script:publishedPrompts[1].error | Should -Match 'required'
    }

    It 'reads multi-line text and keeps a pre-filled value when blank' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = "<fetch>`n  <entity name=`"contact`" />`n</fetch>" })
        Read-SetupWebMultilineText -Prompt 'FetchXML query' | Should -Be "<fetch>`n  <entity name=`"contact`" />`n</fetch>"
        $script:publishedPrompts[0].kind | Should -Be 'multiline'

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = '' })
        Read-SetupWebMultilineText -Prompt 'FetchXML query' -DefaultValue '<fetch />' | Should -Be '<fetch />'
        $script:publishedPrompts[1].default | Should -Be '<fetch />'
    }

    It 'keeps secret whitespace and never publishes the entered value' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = ' secret value ' })
        Read-SetupWebSecretText -Prompt 'Client secret' | Should -Be ' secret value '
        $script:publishedPrompts[0].kind | Should -Be 'secret'
        $script:publishedPrompts[0].Contains('secret value') | Should -BeFalse

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = '' })
        Read-SetupWebSecretText -Prompt 'Client secret' -AllowEmpty | Should -Be ''

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = '' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'submit'; value = 'value' })
        Read-SetupWebSecretText -Prompt 'Client secret' | Should -Be 'value'
        $script:publishedPrompts[3].error | Should -Match 'required'
    }

    It 'discards actions addressed to a different prompt' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ id = 'stale'; action = 'choose'; value = 1 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ id = 'active'; action = 'choose'; value = 0 })
        $action = Read-SetupWebPromptAction -PromptId 'active'
        $action.id | Should -Be 'active'
        $action.value | Should -Be 0
    }

    It 'waits for an acknowledgement' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'continue' })
        Wait-SetupWebAcknowledgement -Message 'Review complete' -ContinueLabel 'Next'
        $script:publishedPrompts[0].kind | Should -Be 'notice'
        $script:publishedPrompts[0].continueLabel | Should -Be 'Next'
    }

    It 'stores section guidance and help metadata without drawing console output' {
        Write-SetupWebSection -Message 'Configure solutions' -GuidanceLines @('Pick solutions.') -GuidanceDocRelativePath 'docs/config/alm-config.md'
        (Get-SetupWebStatePayload).section | Should -Be 'Configure solutions'
        $guidance = Get-SetupWebPendingGuidance
        $guidance.Lines | Should -Contain 'Pick solutions.'
        $guidance.HelpUrl | Should -Match 'https://alm4dataverse\.github\.io/stable/config/alm-config/'

        Show-SetupWebPromptGuidance -PromptText 'Prompt help' -GuidanceLines @('Prompt-specific help.') -DocRelativePath 'docs/config/alm-config.md'
        (Get-SetupWebPendingGuidance).Lines | Should -Contain 'Prompt-specific help.'
    }

    It 'escapes and logs captured operation output' {
        Show-SetupWebActivityOutputPanel -Heading 'Output' -Lines @()
        Show-SetupWebActivityOutputPanel -Heading 'Output' -Lines @('[red]first[/]', '[grey]second[/]', '[green]third[/]') -MaxLines 2
        Show-SetupWebActivityOutputPanel -Heading 'Output' -Lines @('[red]first[/]') -MaxLines 5
        $payload = Get-SetupWebStatePayload
        @($payload.activity | Where-Object { $_.text -match 'second' }).Count | Should -BeGreaterThan 0
        @($payload.activity | Where-Object { $_.text -match 'omitted' }).Count | Should -BeGreaterThan 0
    }
}

Describe 'Browser setup wizard' {
    BeforeEach {
        [Alm4DataverseSetupWebTestActions]::Queue.Clear()
        Mock Read-SetupWebAction {
            if ([Alm4DataverseSetupWebTestActions]::Queue.Count -gt 0) { return [Alm4DataverseSetupWebTestActions]::Queue.Dequeue() }
            throw [System.OperationCanceledException]::new('No queued test action.')
        }
        Clear-SetupWizardContext
        $script:SetupWebWizardNotice = $null
        $script:firstStepRuns = 0
        $script:secondStepRuns = 0
        $script:previewRuns = 0
        $script:applyRuns = 0
        $script:preApplyRuns = 0
        $script:entryTarget = $null
        Set-SetupReviewOutcomePlan -ActionPlan $null
    }

    AfterEach {
        Clear-SetupWizardContext
    }

    It 'rejects preview or return-to-caller without an apply action' {
        { Invoke-SetupWebWizard -Title 'Bad' -Steps @([pscustomobject]@{ Name = 'Only'; Action = {} }) -PreviewAction {} } |
            Should -Throw '*PreviewAction requires ApplyAction*'
        { Invoke-SetupWebWizard -Title 'Bad' -Steps @([pscustomobject]@{ Name = 'Only'; Action = {} }) -ReturnToCaller } |
            Should -Throw '*ReturnToCaller requires ApplyAction*'
    }

    It 'completes a multi-step board and returns the apply result' {
        Set-SetupReviewOutcomePlan -ActionPlan (Get-SetupReviewActionPlan -ResourceChanges @(
                [pscustomobject]@{ Action = 'Create'; Resource = 'GitHub environment'; Target = 'owner/repo/PROD' }
            ))
        $steps = @(
            [pscustomobject]@{
                Name = 'First'
                Summary = { if ($script:firstStepRuns -gt 0) { 'First configured' } else { 'Not configured' } }
                Action = { $script:firstStepRuns++ }
            }
            [pscustomobject]@{
                Name = 'Second'
                Summary = { if ($script:secondStepRuns -gt 0) { 'Second configured' } else { 'Not configured' } }
                Action = { $script:secondStepRuns++ }
            }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 1 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })

        $result = Invoke-SetupWebWizard -Title 'Board' -Steps $steps -ApplyActionName 'Apply changes' -ApplyAction {
            $script:applyRuns++
            'applied-result'
        }
        $result | Should -Be 'applied-result'
        $script:firstStepRuns | Should -Be 1
        $script:secondStepRuns | Should -Be 1
        $script:applyRuns | Should -Be 1
        (Get-SetupReviewOutcomeReport).Items[0].Outcome | Should -Be 'Completed'
        (Get-SetupWebStatePayload).wizard | Should -BeNullOrEmpty
    }

    It 'explains blocked, locked and not-ready actions before completing' {
        $steps = @(
            [pscustomobject]@{
                Name = 'Locked'
                IsLocked = $true
                WebMenuAction = $true
                WebMenuActionDisabledReason = 'Available only for existing repositories.'
                Action = { throw 'locked step must not run' }
            }
            [pscustomobject]@{ Name = 'Second'; Action = { $script:secondStepRuns++ } }
            [pscustomobject]@{ Name = 'Third'; Action = { $script:firstStepRuns++ } }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 1 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 2 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })

        $result = Invoke-SetupWebWizard -Title 'Sequential' -Steps $steps -RequireSequentialSteps -ApplyAction { 'done' }
        $result | Should -Be 'done'
        $script:secondStepRuns | Should -Be 1
        $script:firstStepRuns | Should -Be 1
    }

    It 'keeps a version-gated browser step from running and explains the reason' {
        $script:gatedBrowserActionRuns = 0
        $steps = @(
            [pscustomobject]@{ Name = 'Configure'; Action = {} }
            [pscustomobject]@{
                Name = 'Configure Dynamics 365 apps'
                IsOptional = $true
                UnavailableReason = { 'Requires v1.37.1 or later.' }
                Action = { $script:gatedBrowserActionRuns++ }
            }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 1 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })

        Invoke-SetupWebWizard -Title 'Gated' -Steps $steps -ApplyAction { 'applied' } | Should -Be 'applied'
        $script:gatedBrowserActionRuns | Should -Be 0
    }

    It 'runs an available web menu action through its underlying optional step' {
        $script:dashboardMenuActionRuns = 0
        $steps = @(
            [pscustomobject]@{
                Name = 'Dashboard'
                IsOptional = $true
                WebMenuAction = $true
                Action = { $script:dashboardMenuActionRuns++ }
            }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })

        Invoke-SetupWebWizard -Title 'Menu action' -Steps $steps -ApplyAction { 'applied' } | Should -Be 'applied'
        $script:dashboardMenuActionRuns | Should -Be 1
    }

    It 'prevents repeating a step locked after completion' {
        $steps = @(
            [pscustomobject]@{
                Name = 'One-time'
                IsComplete = $true
                LockAfterCompletion = $true
                Action = { throw 'locked step must not run' }
            }
            [pscustomobject]@{ Name = 'Second'; Action = { $script:secondStepRuns++ } }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 1 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        Invoke-SetupWebWizard -Title 'Locked' -Steps $steps -ApplyAction { 'ok' } | Should -Be 'ok'
        $script:secondStepRuns | Should -Be 1
    }

    It 'refreshes dynamic locks and completion when repository selection changes' {
        $script:repositoryIsNew = $true
        $script:strategyChosen = $false
        $script:strategyRuns = 0
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 1 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        $steps = @(
            [pscustomobject]@{
                Name = 'Select repository'
                IsComplete = $true
                Action = { $script:repositoryIsNew = $false }
            }
            [pscustomobject]@{
                Name = 'Define update strategy'
                IsLocked = { $script:repositoryIsNew }
                IsComplete = { $script:repositoryIsNew -or $script:strategyChosen }
                Action = {
                    $script:strategyRuns++
                    $script:strategyChosen = $true
                }
            }
        )

        Invoke-SetupWebWizard -Title 'Setup' -Steps $steps -ApplyAction {
            $script:applyRuns++
            'applied'
        } | Should -Be 'applied'

        $script:strategyRuns | Should -Be 1
        $script:applyRuns | Should -Be 1
    }

    It 'runs preview before apply only when every step is complete' {
        $steps = @(
            [pscustomobject]@{ Name = 'First'; IsComplete = $true; Action = { } }
            [pscustomobject]@{ Name = 'Optional'; IsOptional = $true; Warning = 'Recommended: review'; Action = { } }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'preview' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        Invoke-SetupWebWizard `
            -Title 'Preview' `
            -Steps $steps `
            -PreviewAction { $script:previewRuns++ } `
            -PreviewActionName 'Preview changes' `
            -ApplyAction { 'applied' } | Should -Be 'applied'
        $script:previewRuns | Should -Be 1
    }

    It 'requires a successful preview and invalidates it when the target changes' {
        $script:previewTargets = @()
        $script:targetName = $null
        $steps = @(
            [pscustomobject]@{
                Name = 'Target'
                Summary = { $script:targetName }
                Action = {
                    if ($null -eq $script:targetName) {
                        $script:targetName = 'repository-one'
                    }
                    else {
                        $script:targetName = 'repository-two'
                    }
                }
            }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'preview' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'preview' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })

        Invoke-SetupWebWizard `
            -Title 'Required preview' `
            -Steps $steps `
            -PreviewAction { $script:previewTargets += $script:targetName } `
            -RequirePreview `
            -ApplyAction {
                $script:applyRuns++
                'applied'
            } | Should -Be 'applied'

        $script:previewTargets | Should -Be @('repository-one', 'repository-two')
        $script:applyRuns | Should -Be 1
    }

    It 'does not treat an unsuccessful preview as approval to apply' {
        $script:previewAttempts = 0
        $steps = @([pscustomobject]@{ Name = 'First'; IsComplete = $true; Action = {} })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'preview' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'preview' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })

        Invoke-SetupWebWizard `
            -Title 'Failed preview' `
            -Steps $steps `
            -PreviewAction {
                $script:previewAttempts++
                $script:previewAttempts -gt 1
            } `
            -RequirePreview `
            -ApplyAction {
                $script:applyRuns++
                'applied'
            } | Should -Be 'applied'

        $script:previewAttempts | Should -Be 2
        $script:applyRuns | Should -Be 1
    }

    It 'reports preview and apply attempts before steps are complete' {
        $steps = @([pscustomobject]@{ Name = 'First'; Action = { $script:firstStepRuns++ } })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'preview' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        Invoke-SetupWebWizard `
            -Title 'Not ready' `
            -Steps $steps `
            -PreviewAction { $script:previewRuns++ } `
            -PreviewActionName 'Preview changes' `
            -ApplyAction { 'applied' } | Should -Be 'applied'
        $script:previewRuns | Should -Be 0
        $script:firstStepRuns | Should -Be 1
    }

    It 'shows a step failure on the board and keeps the step incomplete' {
        $script:branchStepAttempts = 0
        $steps = @(
            [pscustomobject]@{
                Name = 'Branches'
                Action = {
                    $script:branchStepAttempts++
                    if ($script:branchStepAttempts -eq 1) {
                        throw 'Each configured branch must have at least one mapped environment.'
                    }

                    $state = Get-SetupWebStatePayload
                    $script:stepFailureNotice = $state.wizard.notice
                    $script:stepFailureTone = $state.wizard.noticeTone
                    $script:stepFailureStatus = $state.wizard.steps[0].statusLabel
                }
            }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })

        Invoke-SetupWebWizard -Title 'Step errors' -Steps $steps -ApplyAction { 'applied' } | Should -Be 'applied'

        $script:branchStepAttempts | Should -Be 2
        $script:stepFailureNotice | Should -Match 'Error in Branches'
        $script:stepFailureNotice | Should -Match 'Each configured branch'
        $script:stepFailureTone | Should -Be 'error'
        $script:stepFailureStatus | Should -Be 'Next'
    }

    It 'recovers from an apply failure and keeps the board available' {
        $steps = @([pscustomobject]@{ Name = 'First'; IsComplete = $true; Action = { } })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        $result = Invoke-SetupWebWizard -Title 'Retry apply' -Steps $steps -ApplyAction {
            $script:applyRuns++
            if ($script:applyRuns -eq 1) { throw 'transient apply failure' }
            'recovered'
        }
        $result | Should -Be 'recovered'
        $script:applyRuns | Should -Be 2
    }

    It 'recovers from a pre-apply failure' {
        $steps = @([pscustomobject]@{ Name = 'First'; IsComplete = $true; Action = { } })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        $result = Invoke-SetupWebWizard -Title 'Pre-apply' -Steps $steps -PreApplyAction {
            $script:preApplyRuns++
            if ($script:preApplyRuns -eq 1) { throw 'pre-apply failure' }
        } -ApplyAction { 'applied' }
        $result | Should -Be 'applied'
        $script:preApplyRuns | Should -Be 2
    }

    It 'confirms exit without applying and supports declining it' {
        $steps = @([pscustomobject]@{ Name = 'First'; IsComplete = $true; Action = { } })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'exit' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'no' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        Invoke-SetupWebWizard -Title 'Exit declined' -Steps $steps -ApplyAction { 'applied' } | Should -Be 'applied'

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'exit' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'yes' })
        { Invoke-SetupWebWizard -Title 'Exit accepted' -Steps $steps -ApplyAction { 'applied' } } |
            Should -Throw '*Setup exited without applying changes*'
    }

    It 'returns to the board when exit confirmation is backed out' {
        $steps = @([pscustomobject]@{ Name = 'First'; IsComplete = $true; Action = { } })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'exit' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'back' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        Invoke-SetupWebWizard -Title 'Back from exit' -Steps $steps -ApplyAction { 'applied' } | Should -Be 'applied'
    }

    It 'supports cancel action, nested cancel and top-level cancel semantics' {
        $steps = @([pscustomobject]@{ Name = 'First'; IsComplete = $true; Action = { } })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'cancelAction' })
        Invoke-SetupWebWizard -Title 'Nested' -Steps $steps -ApplyAction { 'unused' } -CancelActionName 'Do not configure' | Should -BeNullOrEmpty

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'cancel' })
        Invoke-SetupWebWizard -Title 'Nested back' -Steps $steps -ApplyAction { 'unused' } -ReturnToCaller | Should -BeNullOrEmpty

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'cancel' })
        { Invoke-SetupWebWizard -Title 'Top-level cancel' -Steps $steps -ApplyAction { 'unused' } } |
            Should -Throw '*Setup cancelled before changes were applied*'
    }

    It 'opens a sub-item target and handles an unavailable entry' {
        $steps = @(
            [pscustomobject]@{
                Name = 'Branches'
                SubItems = {
                    [pscustomobject]@{ Label = 'main / DEV'; Depth = 1; Target = 'main-target' }
                }
                Action = { param($target) $script:entryTarget = $target }
            }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectEntry'; index = 0; entryId = '0:0' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectEntry'; index = 0; entryId = '0:9' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        Invoke-SetupWebWizard -Title 'Entries' -Steps $steps -ApplyAction { 'applied' } | Should -Be 'applied'
        $script:entryTarget | Should -Be 'main-target'
    }

    It 'blocks unavailable steps when selecting a row entry' {
        $script:unavailableEntryRuns = 0
        $steps = @(
            [pscustomobject]@{
                Name = 'Configure data'
                UnavailableReason = 'Requires v1.37.1 or later.'
                SubItems = {
                    [pscustomobject]@{ Label = 'Contoso'; Depth = 1; Target = 'data-target' }
                }
                Action = { param($target) $script:unavailableEntryTarget = $target; $script:unavailableEntryRuns++ }
            }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectEntry'; index = 0; entryId = '0:0' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'cancel' })
        Invoke-SetupWebWizard -Title 'Unavailable entry' -Steps $steps -ApplyAction { 'applied' } -ReturnToCaller | Should -BeNullOrEmpty
        $script:unavailableEntryRuns | Should -Be 0
    }

    It 'publishes nested wizard entries as assistant jump actions when their parents are enabled' {
        $script:nestedBoardActions0 = $null
        $script:nestedBoardActions1 = $null
        $script:nestedSetup0 = $null
        $script:nestedSetup1 = $null
        Set-SetupCopilotSetupMode -Mode 'modify'
        $steps = @(
            [pscustomobject]@{
                Name = 'Branches'
                Help = 'Choose branches and environments.'
                SubItems = {
                    [pscustomobject]@{ Label = 'main'; Depth = 1; Target = 'main-target' }
                    [pscustomobject]@{ Label = 'Dev-main'; Depth = 2; Target = 'dev-target' }
                }
                Action = {
                    $script:nestedBoardActions0 = @($script:SetupCopilotContext.actions)
                    $script:nestedSetup0 = $script:SetupCopilotContext.context.setup
                }
            }
            [pscustomobject]@{
                Name = 'Configure environment'
                SubItems = {
                    [pscustomobject]@{ Label = 'PROD'; Depth = 1; Target = 'prod-target' }
                }
                Action = {
                    $script:nestedBoardActions1 = @($script:SetupCopilotContext.actions)
                    $script:nestedSetup1 = $script:SetupCopilotContext.context.setup
                }
            }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 1 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        Invoke-SetupWebWizard -Title 'Nested actions' -Steps $steps -RequireSequentialSteps -ApplyAction { 'applied' } | Should -Be 'applied'
        Set-SetupCopilotSetupMode -Mode ''

        $firstEntries = @($script:nestedBoardActions0 | Where-Object Kind -eq 'setup.open-entry')
        $firstEntries.Count | Should -Be 2
        $firstEntries[0].Payload.operation | Should -Be 'selectEntry'
        $firstEntries[0].Payload.index | Should -Be 0
        $firstEntries[0].Payload.entryId | Should -Be '0:0'
        $firstEntries[1].Payload.entryId | Should -Be '0:1'
        @($script:nestedBoardActions0 | Where-Object Kind -eq 'setup.open-step').Count | Should -Be 1

        $secondEntries = @($script:nestedBoardActions1 | Where-Object Kind -eq 'setup.open-entry')
        @($secondEntries | Where-Object { $_.Payload.index -eq 1 -and $_.Payload.entryId -eq '1:0' }).Count | Should -Be 1

        $script:nestedSetup0.mode | Should -Be 'modify'
        $script:nestedSetup0.activeStep | Should -Be 'Branches'
        $script:nestedSetup0.activeStepIndex | Should -Be 0
        @($script:nestedSetup0.steps).Count | Should -Be 2
        $script:nestedSetup0.steps[0].name | Should -Be 'Branches'
        $script:nestedSetup0.steps[0].help | Should -Be 'Choose branches and environments.'
        @($script:nestedSetup0.steps[0].subItems).Count | Should -Be 2
        $script:nestedSetup0.steps[0].subItems[0].label | Should -Be 'main'
        $script:nestedSetup0.steps[1].blocked | Should -BeTrue
        $script:nestedSetup0.steps[1].available | Should -BeFalse
        $script:nestedSetup0.sequential | Should -BeTrue
        $script:nestedSetup1.activeStep | Should -Be 'Configure environment'
        $script:nestedSetup1.activeStepIndex | Should -Be 1
        $script:nestedSetup1.steps[0].complete | Should -BeTrue
    }

    It 'updates the assistant setup overview with manual progress, summaries and warnings' {
        $savedOverview = $script:SetupCopilotSetupOverview
        $script:manualStepSummary = 'Not configured'
        $script:manualOverviewCaptures = [System.Collections.Generic.List[object]]::new()
        try {
            Mock Read-SetupWebAction {
                $script:manualOverviewCaptures.Add($script:SetupCopilotContext.context.setup)
                if ($script:manualOverviewCaptures.Count -eq 1) {
                    return [pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 }
                }
                return [pscustomobject]@{ action = 'wizard'; operation = 'apply' }
            }
            $steps = @(
                [pscustomobject]@{
                    Name = 'Configure HR branch'
                    Help = 'Configure the HR branch manually.'
                    Summary = { $script:manualStepSummary }
                    Warning = { if ($script:manualStepSummary -eq 'Not configured') { 'Warning: HR branch needs configuration.' } else { '' } }
                    Action = { $script:manualStepSummary = 'Configured branch main with DEV and PROD' }
                }
            )
            Invoke-SetupWebWizard -Title 'Manual tracking' -Steps $steps -ApplyAction { 'applied' } | Should -Be 'applied'

            $script:manualOverviewCaptures.Count | Should -Be 2
            $before = $script:manualOverviewCaptures[0]
            $before.steps[0].summary | Should -Be 'Not configured'
            $before.steps[0].status | Should -Be 'warning'
            $before.steps[0].statusLabel | Should -Be 'Warning'
            $before.steps[0].warning | Should -Match 'HR branch needs configuration'
            $before.steps[0].complete | Should -BeFalse
            $before.progress.completed | Should -Be 0
            $before.canApply | Should -BeFalse

            $after = $script:manualOverviewCaptures[1]
            $after.steps[0].summary | Should -Be 'Configured branch main with DEV and PROD'
            $after.steps[0].status | Should -Be 'complete'
            $after.steps[0].statusLabel | Should -Be 'Complete'
            $after.steps[0].warning | Should -Be ''
            $after.steps[0].complete | Should -BeTrue
            $after.progress.completed | Should -Be 1
            $after.canApply | Should -BeTrue
        }
        finally {
            $script:SetupCopilotSetupOverview = $savedOverview
        }
    }

    It 'runs a board plan for an active agent, logs the action and marks continuation ready' {
        $savedUiState = $script:SetupCopilotUiState
        $script:copilotWizardApplyRuns = 0
        try {
            $script:SetupCopilotUiState = $null
            $null = Get-SetupCopilotUiState
            Set-SetupCopilotUiState -Status 'ready' -Notice '' -ClearPlan -LastPlan $null -AgentActive $true -AgentWaiting $false -AgentPaused $false -AgentPausedReason '' -AgentWakeId 0
            Mock Read-SetupWebAction {
                $applyAction = @($script:SetupCopilotContext.actions | Where-Object Kind -eq 'setup.apply' | Select-Object -First 1)
                if ($applyAction.Count -eq 0) { throw 'The apply action was not registered.' }
                $actionId = [string]$applyAction[0].Id
                $plan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                        summary = 'Apply the reviewed setup changes'
                        steps   = @([pscustomobject]@{ actionId = $actionId; reason = 'User asked to complete setup.' })
                    }) -Actions @($script:SetupCopilotContext.actions)
                return [pscustomobject]@{
                    action               = 'copilot'
                    operation            = 'execute'
                    planToken            = $plan.id
                    steps                = @([pscustomobject]@{ actionId = $actionId })
                    confirmedRiskStepIds = @($actionId)
                    confirmedFileEditPaths = @()
                }
            }
            $steps = @([pscustomobject]@{ Name = 'Configure'; IsComplete = $true; Action = {} })
            $result = Invoke-SetupWebWizard -Title 'Agent board' -Steps $steps -PreviewAction {} -ApplyAction {
                $script:copilotWizardApplyRuns++
                'agent-applied'
            }
            $result | Should -Be 'agent-applied'
            $script:copilotWizardApplyRuns | Should -Be 1
            $state = Get-SetupCopilotUiState
            $state.agentActive | Should -BeTrue
            $state.agentWaiting | Should -BeTrue
            $state.agentPaused | Should -BeFalse
            $state.lastPlan.status | Should -Be 'completed'
            @($state.messages | Where-Object { $_.text -match 'Agent action: Apply changes' }).Count | Should -BeGreaterThan 0
            @($state.messages | Where-Object { $_.text -match 'Agent action: Apply changes' })[0].kind | Should -Be 'action'
        }
        finally {
            Stop-SetupCopilotAgentRun
            $script:SetupCopilotUiState = $savedUiState
            $script:SetupWebLastPublish = [datetime]::MinValue
        }
    }

    It 'stops the active agent when a board plan fails validation' {
        $savedUiState = $script:SetupCopilotUiState
        $script:copilotWizardReads = 0
        try {
            $null = Get-SetupCopilotUiState
            Set-SetupCopilotUiState -Status 'ready' -Notice '' -ClearPlan -AgentActive $true -AgentWaiting $true -AgentPaused $false -AgentPausedReason '' -AgentWakeId 0
            Mock Read-SetupWebAction {
                $script:copilotWizardReads++
                if ($script:copilotWizardReads -eq 1) {
                    return [pscustomobject]@{
                        action               = 'copilot'
                        operation            = 'execute'
                        planToken            = 'missing-plan'
                        steps                = @()
                        confirmedRiskStepIds = @()
                        confirmedFileEditPaths = @()
                    }
                }
                return [pscustomobject]@{ action = 'wizard'; operation = 'cancelAction' }
            }
            $steps = @([pscustomobject]@{ Name = 'Configure'; IsComplete = $true; Action = {} })
            Invoke-SetupWebWizard -Title 'Agent board failure' -Steps $steps -ApplyAction { 'unused' } | Should -BeNullOrEmpty
            $state = Get-SetupCopilotUiState
            $state.agentActive | Should -BeFalse
            $state.agentWaiting | Should -BeFalse
            $state.agentPaused | Should -BeFalse
            $state.lastPlan.status | Should -Be 'failed'
            $state.lastPlan.message | Should -Match 'no longer available'
            @($state.messages | Where-Object { $_.text -match 'The plan stopped' }).Count | Should -BeGreaterThan 0
            @($state.messages | Where-Object { $_.text -match 'The plan stopped' })[0].kind | Should -Be 'error'
        }
        finally {
            Stop-SetupCopilotAgentRun
            $script:SetupCopilotUiState = $savedUiState
            $script:SetupWebLastPublish = [datetime]::MinValue
        }
    }

    It 'marks a deferred board plan failed when apply confirmation is cancelled' {
        $savedUiState = $script:SetupCopilotUiState
        $script:cancelledBoardReads = 0
        try {
            $script:SetupCopilotUiState = $null
            $null = Get-SetupCopilotUiState
            Set-SetupCopilotUiState -Status 'ready' -Notice '' -ClearPlan -LastPlan $null -AgentActive $true -AgentWaiting $false -AgentPaused $false -AgentPausedReason '' -AgentWakeId 0
            Mock Read-SetupWebAction {
                $script:cancelledBoardReads++
                if ($script:cancelledBoardReads -eq 1) {
                    $applyAction = @($script:SetupCopilotContext.actions | Where-Object Kind -eq 'setup.apply' | Select-Object -First 1)
                    if ($applyAction.Count -eq 0) { throw 'The apply action was not registered.' }
                    $actionId = [string]$applyAction[0].Id
                    $plan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                            summary = 'Apply the reviewed setup changes'
                            steps   = @([pscustomobject]@{ actionId = $actionId; reason = 'User asked to complete setup.' })
                        }) -Actions @($script:SetupCopilotContext.actions)
                    return [pscustomobject]@{
                        action                 = 'copilot'
                        operation              = 'execute'
                        planToken              = $plan.id
                        steps                  = @([pscustomobject]@{ actionId = $actionId })
                        confirmedRiskStepIds   = @($actionId)
                        confirmedFileEditPaths = @()
                    }
                }
                return [pscustomobject]@{ action = 'wizard'; operation = 'cancel' }
            }
            $steps = @([pscustomobject]@{ Name = 'Configure'; IsComplete = $true; Action = {} })
            $result = Invoke-SetupWebWizard -Title 'Agent board cancel' -Steps $steps -ApplyAction { throw 'Apply must not run.' } -ConfirmApplyAction { return $false } -ReturnToCaller
            $result | Should -BeNullOrEmpty
            $state = Get-SetupCopilotUiState
            $state.agentActive | Should -BeFalse
            $state.lastPlan.status | Should -Be 'failed'
            $state.lastPlan.message | Should -Match 'Apply was cancelled'
            @($state.messages | Where-Object { $_.text -match 'The plan stopped' }).Count | Should -BeGreaterThan 0
        }
        finally {
            Stop-SetupCopilotAgentRun
            $script:SetupCopilotUiState = $savedUiState
            $script:SetupWebLastPublish = [datetime]::MinValue
        }
    }

    It 'marks a deferred board plan failed when the selected step throws' {
        $savedUiState = $script:SetupCopilotUiState
        $script:failedBoardReads = 0
        try {
            $script:SetupCopilotUiState = $null
            $null = Get-SetupCopilotUiState
            Set-SetupCopilotUiState -Status 'ready' -Notice '' -ClearPlan -LastPlan $null -AgentActive $true -AgentWaiting $false -AgentPaused $false -AgentPausedReason '' -AgentWakeId 0
            Mock Read-SetupWebAction {
                $script:failedBoardReads++
                if ($script:failedBoardReads -eq 1) {
                    $stepAction = @($script:SetupCopilotContext.actions | Where-Object Kind -eq 'setup.open-step' | Select-Object -First 1)
                    if ($stepAction.Count -eq 0) { throw 'The step action was not registered.' }
                    $actionId = [string]$stepAction[0].Id
                    $plan = ConvertTo-SetupCopilotPlan -Proposal ([pscustomobject]@{
                            summary = 'Open the failing step'
                            steps   = @([pscustomobject]@{ actionId = $actionId; reason = 'User asked to open it.' })
                        }) -Actions @($script:SetupCopilotContext.actions)
                    return [pscustomobject]@{
                        action                 = 'copilot'
                        operation              = 'execute'
                        planToken              = $plan.id
                        steps                  = @([pscustomobject]@{ actionId = $actionId })
                        confirmedRiskStepIds   = @()
                        confirmedFileEditPaths = @()
                    }
                }
                return [pscustomobject]@{ action = 'wizard'; operation = 'cancel' }
            }
            $steps = @([pscustomobject]@{ Name = 'Broken step'; Action = { throw 'Step exploded' } })
            $result = Invoke-SetupWebWizard -Title 'Agent board failure' -Steps $steps -ApplyAction { 'unused' } -ReturnToCaller
            $result | Should -BeNullOrEmpty
            $state = Get-SetupCopilotUiState
            $state.agentActive | Should -BeFalse
            $state.lastPlan.status | Should -Be 'failed'
            $state.lastPlan.message | Should -Match 'Step exploded|Broken step'
            @($state.messages | Where-Object { $_.text -match 'The plan stopped' }).Count | Should -BeGreaterThan 0
        }
        finally {
            Stop-SetupCopilotAgentRun
            $script:SetupCopilotUiState = $savedUiState
            $script:SetupWebLastPublish = [datetime]::MinValue
        }
    }

    It 'invalidates later steps when their input signature changes' {
        $script:signatureValue = 'one'
        $steps = @(
            [pscustomobject]@{ Name = 'First'; Action = { $script:signatureValue = 'two' } }
            [pscustomobject]@{
                Name = 'Second'
                InputSignature = { $script:signatureValue }
                Action = { $script:secondStepRuns++ }
            }
        )
        # Start with both steps complete and a stale signature on the second step.
        $steps[0] | Add-Member -NotePropertyName IsComplete -NotePropertyValue $true
        $steps[1] | Add-Member -NotePropertyName IsComplete -NotePropertyValue $true
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 1 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        Invoke-SetupWebWizard -Title 'Signatures' -Steps $steps -ApplyAction { 'applied' } | Should -Be 'applied'
        $script:secondStepRuns | Should -BeGreaterThan 0
    }

    It 'handles an unrecognized action and an invalid step index with a notice' {
        $steps = @([pscustomobject]@{ Name = 'First'; Action = { $script:firstStepRuns++ } })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'choose'; value = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 99 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'selectStep'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'wizard'; operation = 'apply' })
        Invoke-SetupWebWizard -Title 'Notices' -Steps $steps -ApplyAction { 'applied' } | Should -Be 'applied'
        $script:firstStepRuns | Should -Be 1
    }

    It 'executes the linear wizard and returns to the previous step on back' {
        $script:linearAttempts = 0
        $script:linearOrder = @()
        $steps = @(
            [pscustomobject]@{
                Name = 'First'
                Action = {
                    $script:linearAttempts++
                    $script:linearOrder += 'first'
                    if ($script:linearAttempts -eq 2) { Request-SetupWizardBack }
                }
            }
            [pscustomobject]@{
                Name = 'Second'
                Action = { $script:linearOrder += 'second' }
            }
        )
        Invoke-SetupWebWizard -Title 'Linear' -Steps $steps | Out-Null
        $script:linearOrder | Should -Be @('first', 'second')
    }

    It 'cancels a back navigation from the first linear step' {
        $steps = @(
            [pscustomobject]@{ Name = 'First'; Action = { Request-SetupWizardBack } }
        )
        { Invoke-SetupWebWizard -Title 'Linear cancel' -Steps $steps } | Should -Throw '*cancelled*'
    }

    It 'builds a wizard view with statuses and summaries' {
        $steps = @(
            [pscustomobject]@{ Name = 'Complete'; Summary = 'Configured'; Action = {} }
            [pscustomobject]@{ Name = 'Active'; Action = {} }
            [pscustomobject]@{ Name = 'Locked'; IsLocked = $true; Action = {} }
            [pscustomobject]@{ Name = 'Blocked'; Action = {} }
            [pscustomobject]@{
                Name = 'PREVIEW: Show project dashboard'
                IsOptional = $true
                IsLocked = $true
                WebMenuAction = $true
                WebMenuActionDisabledReason = 'The project dashboard is available only for existing repositories.'
                Action = {}
            }
        )
        $view = Get-SetupWebWizardView `
            -Title 'View' `
            -Steps $steps `
            -CompletedSteps ([bool[]]@($true, $false, $true, $false, $true)) `
            -LockedSteps ([bool[]]@($false, $false, $true, $false, $true)) `
            -FurthestStepIndex 1 `
            -CurrentStepIndex 1 `
            -RequireSequentialSteps $true `
            -Actions @() `
            -Notice 'Pay attention'
        $view.steps[0].statusLabel | Should -Be 'Complete'
        $view.steps[1].statusLabel | Should -Be 'Next'
        $view.steps[2].statusLabel | Should -Be 'Locked'
        $view.steps[3].statusLabel | Should -Be 'Earlier steps first'
        $view.steps.Count | Should -Be 4
        $view.menuActions.Count | Should -Be 1
        $view.menuActions[0].index | Should -Be 4
        $view.menuActions[0].label | Should -Be 'PREVIEW: Show project dashboard'
        $view.menuActions[0].enabled | Should -BeFalse
        $view.menuActions[0].reason | Should -Be 'The project dashboard is available only for existing repositories.'
        $view.notice | Should -Be 'Pay attention'
    }

    It 'distinguishes recommendations from other warnings and lists only required blockers' {
        $steps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Warning = 'A configured environment needs review.'; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; IsOptional = $true; Warning = 'Recommended: add a solution.'; Action = {} }
            [pscustomobject]@{ Name = 'Choose publication method'; Action = {} }
        )
        $view = Get-SetupWebWizardView `
            -Title 'Readiness' `
            -Steps $steps `
            -CompletedSteps ([bool[]]@($true, $false, $false)) `
            -LockedSteps ([bool[]]@($false, $false, $false)) `
            -FurthestStepIndex 2 `
            -CurrentStepIndex 2 `
            -RequireSequentialSteps $false `
            -Actions @()

        $view.steps[0].statusLabel | Should -Be 'Warning'
        $view.steps[1].statusLabel | Should -Be 'Recommended'
        $view.blockingSteps | Should -Be @('Choose publication method')
        $view.warnings | Should -Be @(
            'Choose branches and environments: A configured environment needs review.'
            'Configure solutions: Recommended: add a solution.'
        )
    }

    It 'exposes an available web menu action above the setup cards' {
        $steps = @(
            [pscustomobject]@{ Name = 'Required'; Action = {} }
            [pscustomobject]@{ Name = 'Dashboard'; IsOptional = $true; WebMenuAction = $true; Action = {} }
        )
        $view = Get-SetupWebWizardView `
            -Title 'Available menu action' `
            -Steps $steps `
            -CompletedSteps ([bool[]]@($false, $false)) `
            -LockedSteps ([bool[]]@($false, $false)) `
            -FurthestStepIndex 0 `
            -CurrentStepIndex 0 `
            -RequireSequentialSteps $true

        $view.steps.Count | Should -Be 1
        $view.menuActions[0].index | Should -Be 1
        $view.menuActions[0].enabled | Should -BeTrue
        $view.menuActions[0].reason | Should -Be ''
    }

    It 'omits the status label for an optional step that is not started' {
        $steps = @(
            [pscustomobject]@{ Name = 'Required'; Action = {} }
            [pscustomobject]@{ Name = 'Optional'; IsOptional = $true; Action = {} }
            [pscustomobject]@{ Name = 'Later'; Action = {} }
        )
        $view = Get-SetupWebWizardView `
            -Title 'Optional' `
            -Steps $steps `
            -CompletedSteps ([bool[]]@($false, $false, $false)) `
            -LockedSteps ([bool[]]@($false, $false, $false)) `
            -FurthestStepIndex 0 `
            -CurrentStepIndex 0 `
            -RequireSequentialSteps $false `
            -Actions @()
        $view.steps[1].statusLabel | Should -Be ''
        $view.steps[2].statusLabel | Should -Be 'Not started'
    }

    It 'never shows an optional step as next or complete' {
        $steps = @(
            [pscustomobject]@{ Name = 'Optional done'; IsOptional = $true; Summary = 'Set'; Action = {} }
            [pscustomobject]@{ Name = 'Optional current'; IsOptional = $true; Action = {} }
        )
        $view = Get-SetupWebWizardView `
            -Title 'Optional' `
            -Steps $steps `
            -CompletedSteps ([bool[]]@($true, $false)) `
            -LockedSteps ([bool[]]@($false, $false)) `
            -FurthestStepIndex 1 `
            -CurrentStepIndex 1 `
            -RequireSequentialSteps $false `
            -Actions @()
        $view.steps[0].statusLabel | Should -Be ''
        $view.steps[0].complete | Should -BeFalse
        $view.steps[1].statusLabel | Should -Be ''
        $view.steps[1].active | Should -BeFalse
    }

    It 'keeps sub-item depth for grouped browser rendering' {
        $steps = @(
            [pscustomobject]@{
                Name = 'Branches'
                SubItems = {
                    [pscustomobject]@{ Label = 'main'; Depth = 1; Target = 'branch' }
                    [pscustomobject]@{ Label = 'DEV: Dev-Main'; Depth = 2; Target = 'dev' }
                    [pscustomobject]@{ Label = 'Dataverse values: configured'; Depth = 3; Icon = 'runtimevalues'; Target = 'runtime-values' }
                    [pscustomobject]@{ Label = 'Dataverse values: action needed (1 missing: DataverseEnvVar_Test)'; Depth = 3; Icon = 'warning'; Target = 'runtime-values' }
                }
                Action = {}
            }
        )
        $view = Get-SetupWebWizardView `
            -Title 'Grouped' `
            -Steps $steps `
            -CompletedSteps ([bool[]]@($false)) `
            -LockedSteps ([bool[]]@($false)) `
            -FurthestStepIndex 0 `
            -CurrentStepIndex 0 `
            -RequireSequentialSteps $false
        $view.steps[0].subItems[0].depth | Should -Be 1
        $view.steps[0].subItems[1].depth | Should -Be 2
        $view.steps[0].subItems[1].label | Should -Be 'DEV: Dev-Main'
        $view.steps[0].subItems[2].icon | Should -Be 'runtimevalues'
        $view.steps[0].subItems[3].icon | Should -Be 'warning'
    }

    It 'rejects invalid sub-item declarations' {
        $invalidSteps = @([pscustomobject]@{ Name = 'Bad'; SubItems = { $null }; Action = {} })
        { Get-SetupWebWizardView -Title 'Bad' -Steps $invalidSteps -CompletedSteps ([bool[]]@($false)) -LockedSteps ([bool[]]@($false)) -FurthestStepIndex 0 -CurrentStepIndex 0 -RequireSequentialSteps $false } |
            Should -Throw '*null SubItems entry*'

        $missingProperties = @([pscustomobject]@{ Name = 'Bad'; SubItems = { [pscustomobject]@{ Label = 'missing' } }; Action = {} })
        { Get-SetupWebWizardView -Title 'Bad' -Steps $missingProperties -CompletedSteps ([bool[]]@($false)) -LockedSteps ([bool[]]@($false)) -FurthestStepIndex 0 -CurrentStepIndex 0 -RequireSequentialSteps $false } |
            Should -Throw '*must have Label, Depth, and Target*'

        $invalidDepth = @([pscustomobject]@{ Name = 'Bad'; SubItems = { [pscustomobject]@{ Label = 'nested'; Depth = 0; Target = 'target' } }; Action = {} })
        { Get-SetupWebWizardView -Title 'Bad' -Steps $invalidDepth -CompletedSteps ([bool[]]@($false)) -LockedSteps ([bool[]]@($false)) -FurthestStepIndex 0 -CurrentStepIndex 0 -RequireSequentialSteps $false } |
            Should -Throw '*invalid SubItems entry*'
    }

    It 'records apply failure details for the board notice' {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new('apply exploded'),
            'ApplyError',
            [System.Management.Automation.ErrorCategory]::OperationStopped,
            $null
        )
        Write-SetupWebWizardApplyFailure -OperationName 'Apply changes' -ErrorRecord $errorRecord
        (Get-Variable -Name 'SetupWebWizardNotice' -Scope Script -ValueOnly) | Should -Match 'apply exploded'
        @((Get-SetupWebStatePayload).activity | Where-Object { $_.text -match 'Apply failed' }).Count | Should -BeGreaterThan 0
    }
}

Describe 'Browser change review and display helpers' {
    BeforeEach {
        [Alm4DataverseSetupWebTestActions]::Queue.Clear()
        Mock Read-SetupWebAction {
            if ([Alm4DataverseSetupWebTestActions]::Queue.Count -gt 0) { return [Alm4DataverseSetupWebTestActions]::Queue.Dequeue() }
            throw [System.OperationCanceledException]::new('No queued test action.')
        }
        $script:publishedPrompts = [System.Collections.Generic.List[object]]::new()
        Mock Publish-SetupWebPrompt {
            $script:publishedPrompts.Add($Prompt)
            return [string]$Prompt['id']
        }
        $script:SetupWebPendingBlocks = @()
        $script:SetupWebPendingGuidance = $null
        $script:SetupWebCaptureBlocks = $null
    }

    It 'captures repository files, resources, tables and metrics' {
        Show-SetupWebFileChangeSummary -FileChanges @(
            [pscustomobject]@{ Path = 'b.yml'; Status = 'Added' }
            [pscustomobject]@{ Path = 'a.yml'; Status = 'Modified' }
        )
        Show-SetupWebResourceChangeSummary -ResourceChanges @(
            [pscustomobject]@{ Action = 'Create'; Resource = 'Pipeline'; Target = 'app-BUILD'; Details = 'Deferred' }
        ) -Note 'Note text'
        Show-SetupWebKeyValueSummaryTable -Heading 'Summary' -Values ([ordered]@{ Repository = 'app' })
        $metricCards = @(
            @{ Label = 'Selected'; Value = '2'; Detail = 'Chosen' }
            [pscustomobject]@{ Label = 'Pending'; Value = '1'; Detail = 'Remaining' }
        )
        Show-SetupWebMetricCard -Cards $metricCards
        Show-SetupWebFilePreview -Path 'alm-config.psd1' -Content "line one`r`nline two`r`n"

        $blocks = @(Get-SetupWebContentQueue)
        $blocks.Count | Should -Be 5
        $blocks[0].files[0].path | Should -Be 'a.yml'
        $blocks[1].items[0].resource | Should -Be 'Pipeline'
        $blocks[2].values[0].label | Should -Be 'Repository'
        $blocks[3].cards.Count | Should -Be 2
        $blocks[4].content | Should -Be "line one`r`nline two"
    }

    It 'rejects incomplete resource descriptions and accepts empty lists' {
        { Show-SetupWebResourceChangeSummary -ResourceChanges @([pscustomobject]@{ Action = 'Create'; Resource = 'Pipeline' }) } |
            Should -Throw "*missing required 'Target'*"
        Show-SetupWebFileChangeSummary -FileChanges @()
        Show-SetupWebResourceChangeSummary -ResourceChanges @()
        $blocks = @(Get-SetupWebContentQueue)
        $blocks[0].files.Count | Should -Be 0
        $blocks[1].items.Count | Should -Be 0
    }

    It 'projects configuration data jobs into the editor menu' {
        Show-SetupWebDataEntriesTable -Entries @()
        Show-SetupWebDataEntriesTable -Entries @(
            @{ name = 'categories'; tableName = 'contoso_category'; dependsOn = @(); onDelete = 'none' }
            @{ tableName = 'contoso_setting'; idProperties = @('contoso_name'); onDelete = 'deactivate' }
        )

        $blocks = @(Get-SetupWebContentQueue)
        $blocks.Count | Should -Be 2
        $blocks[0].rows.Count | Should -Be 0
        $blocks[1].rows[0][0] | Should -Be 'categories'
        $blocks[1].rows[0][1] | Should -Be 'contoso_category'
        $blocks[1].rows[0][3] | Should -Be 'Keep'
        $blocks[1].rows[0][4] | Should -Be 'Independent'
        $blocks[1].rows[1][3] | Should -Be 'Deactivate'
        $blocks[1].rows[1][4] | Should -Be 'Previous entries'
    }

    It 'projects branch and environment tables without secrets' {
        Show-SetupWebBranchEnvironmentMappingTable -BranchMappings @()
        $mapping = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'DEV' }
            Environments = @([pscustomobject]@{ ShortName = 'TEST' }, [pscustomobject]@{ FriendlyName = 'Production' })
            BuildValidationEnabled = $true
            BuildValidationEnvironmentName = 'BUILD'
            BuildValidationBaselineRelease = 'v1.0.0'
        }
        Show-SetupWebBranchEnvironmentMappingTable -BranchMappings @($mapping)
        Show-SetupWebEnvironmentConfigurationTable -EnvironmentConfigurations @()
        Show-SetupWebEnvironmentConfigurationTable -EnvironmentConfigurations @(
            [pscustomobject]@{
                ShortName = 'DEV'
                FriendlyName = 'Development'
                Url = 'https://dev.example.com'
                Credentials = [pscustomobject]@{ AuthType = 'WIF'; Name = 'app' }
                ServiceAccountUPN = 'service@example.com'
            }
        )
        $blocks = @(Get-SetupWebContentQueue)
        $blocks.Count | Should -Be 4
        $blocks[1].rows[0][1] | Should -Be 'DEV'
        $blocks[1].rows[0][2] | Should -Be 'TEST, Production'
        $blocks[1].rows[0][3] | Should -Match 'v1.0.0'
        $blocks[3].rows[0][0] | Should -Be 'DEV'
        $blocks[3].Contains('note') | Should -BeFalse
    }

    It 'adds a note to the browser environment plan when identities are shared' {
        $shared = [pscustomobject]@{ ApplicationId = 'app'; TenantId = 't'; AuthType = 'WIF'; Name = 'app' }
        Show-SetupWebEnvironmentConfigurationTable -EnvironmentConfigurations @(
            [pscustomobject]@{ ShortName = 'TEST'; FriendlyName = 'Test'; Url = 'https://test.example.com'; Credentials = $shared; ServiceAccountUPN = 'a@example.com' },
            [pscustomobject]@{ ShortName = 'PROD'; FriendlyName = 'Prod'; Url = 'https://prod.example.com'; Credentials = $shared; ServiceAccountUPN = 'a@example.com' }
        )
        $block = @(Get-SetupWebContentQueue)[-1]
        $block.note | Should -Match 'Warning:'
    }

    It 'renders a changed and an unchanged file diff' {
        $change = [pscustomobject]@{ Path = 'a.txt'; Status = 'Modified'; BeforeContent = "one`ntwo"; AfterContent = "one`nthree" }
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'diff'; operation = 'close' })
        Show-SetupWebSideBySideDiff -FileChanges @($change)
        $script:publishedPrompts[0].kind | Should -Be 'diff'
        $script:publishedPrompts[0].rows.Count | Should -BeGreaterThan 0

        $unchanged = [pscustomobject]@{ Path = 'b.txt'; Status = 'Modified'; BeforeContent = 'same'; AfterContent = 'same' }
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'back' })
        Show-SetupWebSideBySideDiff -FileChanges @($unchanged)
        $script:publishedPrompts[1].rows[0].type | Should -Be 'Notice'

        $unchangedLines = @(1..13 | ForEach-Object { "unchanged line $_" })
        $longContextChange = [pscustomobject]@{
            Path = 'long.txt'
            Status = 'Modified'
            BeforeContent = (@($unchangedLines) + 'old line') -join "`n"
            AfterContent = (@($unchangedLines) + 'new line') -join "`n"
        }
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'diff'; operation = 'close' })
        Show-SetupWebSideBySideDiff -FileChanges @($longContextChange)
        $script:publishedPrompts[2].rows[0].type | Should -Be 'CollapsedContext'
        $script:publishedPrompts[2].rows[0].count | Should -Be 13
        $script:publishedPrompts[2].rows[0].contextRows.Count | Should -Be 13

        Show-SetupWebSideBySideDiff -FileChanges @()
        { Show-SetupWebSideBySideDiff -FileChanges @($change, $change) } | Should -Throw '*one file at a time*'
    }

    It 'reviews files interactively, opens a diff and returns' {
        $change = [pscustomobject]@{ Path = 'a.txt'; Status = 'Modified'; BeforeContent = 'before'; AfterContent = 'after' }
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'review'; operation = 'openFile'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'diff'; operation = 'close' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'review'; operation = 'done' })
        Show-SetupWebChangeReview `
            -FileChanges @($change) `
            -ResourceChanges @(
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'GitHub environment variable'
                    Target = 'owner/repo/PROD/DATAVERSE_URL'
                    Details = 'Set the production Dataverse URL.'
                }
                [pscustomobject]@{
                    Action = 'Already applied'
                    Resource = 'Entra application user'
                    Target = 'Production'
                    Details = 'Created during setup.'
                }
            ) `
            -PublicationTarget ([pscustomobject]@{
                RepositoryName = 'owner/repo'
                RepositoryUrl = 'https://github.com/owner/repo'
                TargetBranch = 'main'
                Publication = 'Commit directly to main.'
            }) `
            -SummaryAction {
            Show-SetupWebKeyValueSummaryTable -Heading 'Setup summary' -Values @{ Repository = 'app' }
        }
        $script:publishedPrompts[0].kind | Should -Be 'review'
        $script:publishedPrompts[0].title | Should -Be 'Review setup changes'
        $script:publishedPrompts[0].actions[0].summary | Should -Be 'Set the production Dataverse URL.'
        $script:publishedPrompts[0].actions[1].summary | Should -Match 'Select to inspect the exact diff'
        $script:publishedPrompts[0].actions[1].label | Should -Be 'Update a.txt'
        $script:publishedPrompts[0].actions.Count | Should -Be 2
        $script:publishedPrompts[0].actions[0].type | Should -Be 'Variable'
        $script:publishedPrompts[0].actions[0].icon | Should -Be 'settings'
        $script:publishedPrompts[0].actions[0].displayName | Should -Be 'GitHub environment variable DATAVERSE_URL'
        $script:publishedPrompts[0].actions[0].parentName | Should -Be 'GitHub environment PROD'
        $script:publishedPrompts[0].actions[0].operationName | Should -Be 'Update variable'
        $script:publishedPrompts[0].actions[0].groupName | Should -Be 'GitHub repository: owner/repo'
        $script:publishedPrompts[0].actions[1].type | Should -Be 'File'
        $script:publishedPrompts[0].actions[1].icon | Should -Be 'file'
        $script:publishedPrompts[0].actions[1].displayName | Should -Be 'File a.txt'
        $script:publishedPrompts[0].actions[1].parentName | Should -Be 'Branch: main (commit to branch)'
        $script:publishedPrompts[0].actions[1].operationName | Should -Be 'Update a.txt'
        $script:publishedPrompts[0].actions[1].groupName | Should -Be 'GitHub repository: owner/repo'
        $script:publishedPrompts[0].actions[0].Contains('category') | Should -BeFalse
    }

    It 'shows the resource identity and action summary in selected review details' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'reviewItem' })
        Show-SetupWebReviewActionDetails -ActionItem ([pscustomobject]@{
            Action = 'Update'
            Resource = 'GitHub environment secret'
            Type = 'Secret'
            Icon = 'key'
            DisplayName = 'GitHub environment secret PROD'
            ParentName = 'GitHub environment PROD'
            ParentIcon = 'environment'
            OperationName = 'Update secret'
            GroupName = 'GitHub repository: owner/repo'
            GroupIcon = 'repo'
            Target = 'owner/repo/PROD'
            Summary = 'Update: Set AZURE_CLIENT_SECRET for the production application.'
            Details = 'The secret value is hidden.'
            Links = @()
        })

        $script:publishedPrompts[0].title | Should -Be 'GitHub environment PROD'
        $script:publishedPrompts[0].titleIcon | Should -Be 'environment'
        $script:publishedPrompts[0].message | Should -Be 'Update: Set AZURE_CLIENT_SECRET for the production application.'
        $script:publishedPrompts[0].item.summary | Should -Be $script:publishedPrompts[0].message
        $script:publishedPrompts[0].item.operationName | Should -Be 'Update secret'
    }

    It 'serializes a pull request as a separate action under the source branch' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'review'; operation = 'done' })
        Show-SetupWebChangeReview `
            -FileChanges @([pscustomobject]@{ Path = '.github/workflows/BUILD.yml'; Status = 'Modified' }) `
            -PublicationTarget ([pscustomobject]@{
                RepositoryName = 'owner/repo'
                RepositoryUrl = 'https://github.com/owner/repo'
                Mode = 'PullRequest'
                SourceBranch = 'setup/alm4dataverse-review'
                TargetBranch = 'main'
                PullRequestTitle = 'Add ALM4Dataverse workflows'
            }) `
            -SummaryAction { }

        $actions = $script:publishedPrompts[0].actions
        $actions.Count | Should -Be 2
        $actions[0].parentName | Should -Be 'Branch: setup/alm4dataverse-review (commit to branch)'
        $actions[0].summary | Should -Match "branch 'setup/alm4dataverse-review'"
        $actions[1].parentName | Should -Be $actions[0].parentName
        $actions[1].operationName | Should -Be 'Open or update pull request'
        $actions[1].summary | Should -Be "Open or update a pull request from 'setup/alm4dataverse-review' into 'main'."
    }

    It 'labels preview mode and skips an interactive surface when requested' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'review'; operation = 'done' })
        Show-SetupWebChangeReview -FileChanges @([pscustomobject]@{ Path = 'a.txt'; Status = 'Added'; BeforeContent = $null; AfterContent = 'x' }) -PreviewOnly -SummaryAction { }
        $script:publishedPrompts[0].title | Should -Be 'Preview setup changes'
        $script:publishedPrompts[0].doneLabel | Should -Be 'Done previewing'

        $publishedCount = $script:publishedPrompts.Count
        Show-SetupWebChangeReview -FileChanges @() -SkipReview -SummaryAction { }
        $script:publishedPrompts.Count | Should -Be $publishedCount
    }

    It 'confirms Apply with the same selectable action plan as Preview' {
        $publicationTarget = [pscustomobject]@{
            RepositoryName = 'owner/repo'
            RepositoryUrl = 'https://github.com/owner/repo'
            TargetBranch = 'main'
        }
        $actionPlan = Get-SetupReviewActionPlan `
            -FileChanges @([pscustomobject]@{
                Path = '.github/workflows/BUILD.yml'
                Status = 'Modified'
                BeforeContent = 'before'
                AfterContent = 'after'
            }) `
            -ResourceChanges @(
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'GitHub environment variable'
                    Target = 'owner/repo/PROD/DATAVERSE_API_URL'
                    Summary = 'Update: Set DATAVERSE_API_URL to "https://api.example.com/v1".'
                    Details = 'Set the production API URL to "https://api.example.com/v1".'
                }
            ) `
            -PublicationTarget $publicationTarget
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'review'; operation = 'openItem'; index = 0 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'reviewItem' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'review'; operation = 'openItem'; index = 1 })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'diff'; operation = 'close' })
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'yes' })

        $confirmed = Read-SetupWebApplyConfirmation `
            -Prompt 'Apply these 2 reviewed actions now?' `
            -ActionPlan $actionPlan `
            -Context ([ordered]@{
                'Repository/project' = 'owner/repo'
                'Entra tenant' = 'tenant-123'
                'Affected Dataverse environments' = 'PROD (https://prod.example.com)'
            }) `
            -PlanNotes @('1 optional action is listed in Preview and requires separate confirmation.') `
            -Warnings @(
                'Secret values are intentionally omitted.'
                'Setup can leave partial changes if it fails or is interrupted.'
            )

        $confirmed | Should -BeTrue
        $script:publishedPrompts.Count | Should -Be 5
        $applyPrompt = $script:publishedPrompts[0]
        $applyPrompt.kind | Should -Be 'review'
        $applyPrompt.title | Should -Be 'Apply these 2 reviewed actions now?'
        $applyPrompt.confirmation | Should -BeTrue
        $applyPrompt.actions[1].type | Should -Be 'File'
        $applyPrompt.blocks[0].type | Should -Be 'keyvalue'
        $applyPrompt.blocks[0].heading | Should -Be 'Setup target'
        $applyPrompt.blocks[0].values[0].value | Should -Be 'owner/repo'
        $applyPrompt.blocks[0].values[1].value | Should -Be 'tenant-123'
        $applyPrompt.actions[0].summary | Should -Be 'Update: Set DATAVERSE_API_URL to "https://api.example.com/v1".'
        $applyPrompt.planNotes | Should -Contain '1 optional action is listed in Preview and requires separate confirmation.'
        $applyPrompt.warnings | Should -Contain 'Setup can leave partial changes if it fails or is interrupted.'
        $script:publishedPrompts[1].kind | Should -Be 'reviewItem'
        $script:publishedPrompts[1].item.details | Should -Be 'Set the production API URL to "https://api.example.com/v1".'
        $script:publishedPrompts[3].kind | Should -Be 'diff'
        $script:publishedPrompts[3].file.repository | Should -Be 'owner/repo'
        $script:publishedPrompts[3].file.repositoryUrl | Should -Be 'https://github.com/owner/repo'
        $script:publishedPrompts[3].file.branch | Should -Be 'main'
        $script:publishedPrompts[4].confirmation | Should -BeTrue
    }

    It 'does not apply when the user declines the Apply confirmation' {
        $actionPlan = Get-SetupReviewActionPlan -ResourceChanges @(
            [pscustomobject]@{ Action = 'Create'; Resource = 'GitHub environment'; Target = 'owner/repo/PROD' }
        )
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'no' })

        Read-SetupWebApplyConfirmation `
            -Prompt 'Apply these 1 reviewed action now?' `
            -ActionPlan $actionPlan `
            -Context ([ordered]@{ 'Repository/project' = 'owner/repo' }) |
            Should -BeFalse
    }

    It 'publishes completion details, next-step forms and a stop screen' {
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'complete'; operation = 'ack' })
        Show-SetupWebCompletionScreen `
            -Heading 'Completed' `
            -AccessLabel 'Open project' `
            -AccessUrl 'https://example.com/project' `
            -SummaryValues ([ordered]@{ Repository = 'app'; Branches = '2' }) `
            -ActionOutcomes @(
                [pscustomobject]@{
                    Type = 'Environment'
                    Icon = 'environment'
                    DisplayName = 'GitHub environment PROD'
                    GroupName = 'GitHub repository: owner/repo'
                    GroupIcon = 'repo'
                    ParentName = 'GitHub environment PROD'
                    ParentIcon = 'environment'
                    OperationName = 'Create GitHub environment'
                    Label = 'Create GitHub environment'
                    Target = 'owner/repo/PROD'
                    Summary = 'Create the production environment.'
                    Details = 'Completed during setup.'
                    Outcome = 'Completed'
                    Links = @()
                }
            ) `
            -OutcomeMessage 'The setup action sequence completed.' `
            -NextStepLinks @(
                'https://example.com/plain',
                @{ Url = 'https://example.com/label'; Label = 'Labeled' },
                @{ Url = 'https://example.com/description'; Description = 'Described' },
                @{ Url = 'https://example.com/text'; Text = 'Textual' },
                @{ Label = 'Missing URL' }
            )
        $prompt = (Get-SetupWebStatePayload).prompt
        $prompt.kind | Should -Be 'complete'
        $prompt.summary.Count | Should -Be 2
        $prompt.actionOutcomes.Count | Should -Be 1
        $prompt.actionOutcomes[0].outcome | Should -Be 'Completed'
        $prompt.actionOutcomes[0].type | Should -Be 'Environment'
        $prompt.actionOutcomes[0].icon | Should -Be 'environment'
        $prompt.actionOutcomes[0].displayName | Should -Be 'GitHub environment PROD'
        $prompt.actionOutcomes[0].parentName | Should -Be 'GitHub environment PROD'
        $prompt.actionOutcomes[0].operationName | Should -Be 'Create GitHub environment'
        $prompt.outcomeMessage | Should -Be 'The setup action sequence completed.'
        $prompt.nextSteps.Count | Should -Be 4
        $prompt.nextSteps[0].label | Should -Be 'https://example.com/plain'
        $prompt.nextSteps[1].label | Should -Be 'Labeled'
        $prompt.nextSteps[2].label | Should -Be 'Described'
        $prompt.nextSteps[3].label | Should -Be 'Textual'
        (Get-SetupWebStatePayload).finished | Should -BeTrue

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'stopped'; operation = 'ack' })
        Show-SetupWebStopScreen `
            -Title 'Stopped' `
            -Message 'Setup stopped.' `
            -ActionOutcomes @(
                [pscustomobject]@{
                    Type = 'Environment'
                    Icon = 'environment'
                    DisplayName = 'GitHub environment PROD'
                    GroupName = 'GitHub repository: owner/repo'
                    GroupIcon = 'repo'
                    ParentName = 'GitHub environment PROD'
                    ParentIcon = 'environment'
                    OperationName = 'Create GitHub environment'
                    Label = 'Create GitHub environment'
                    Target = 'owner/repo/PROD'
                    Summary = 'Create the production environment.'
                    Details = ''
                    Outcome = 'Not run'
                    Links = @()
                }
            ) `
            -OutcomeMessage 'The action was not started.'
        $stoppedPrompt = (Get-SetupWebStatePayload).prompt
        $stoppedPrompt.actionOutcomes[0].outcome | Should -Be 'Not run'
        $stoppedPrompt.outcomeMessage | Should -Be 'The action was not started.'
        $stoppedPrompt.kind | Should -Be 'stopped'
    }

    It 'tolerates a missing completion acknowledgement' {
        Mock Read-SetupWebAction { throw [System.OperationCanceledException]::new('window closed') }
        Show-SetupWebCompletionScreen -Heading 'Done' -AccessLabel 'Open' -AccessUrl 'https://example.com'
        (Get-SetupWebStatePayload).prompt.kind | Should -Be 'complete'
    }

    It 'keeps status-bar, dashboard and guidance compatibility helpers quiet' {
        Show-SetupWebStatusBar -PromptKind 'Menu' -SearchEnabled -StatusDetail 'rows 1-2'
        Clear-SetupWebStatusBar
        Write-SetupWebDashboard -Message 'Dashboard heading' -IncludeTrailingSpacer -ShowProductBrand
        (Get-SetupWebStatePayload).section | Should -Be 'Dashboard heading'
        Show-SetupWebPromptGuidance -PromptText 'No guidance' -GuidanceLines @() | Should -BeNullOrEmpty
        { Write-SetupWebGuidance -Header 'Header' -Lines @('line') -SkipContextUpdate } | Should -Not -Throw
        { Write-SetupWebGuidance -Header '   ' -Lines @('line') -SkipContextUpdate } | Should -Throw '*non-empty header*'
    }

    It 'mirrors console output into activity and forwards it to the host' {
        Write-SetupWebHost -Object 'plain message'
        Write-SetupWebHost -Object @('first', 'second') -Separator ':' -ForegroundColor Yellow -NoNewline
        Write-SetupWebHost -Object 'error message' -ForegroundColor Red -BackgroundColor Black
        $activity = @((Get-SetupWebStatePayload).activity)
        @($activity | Where-Object { $_.text -eq 'first:second' })[0].tone | Should -Be 'warn'
        @($activity | Where-Object { $_.text -eq 'error message' })[0].tone | Should -Be 'error'
    }
}

Describe 'Setup interface mode selection' {
    BeforeEach {
        $script:savedEnvironment = @{}
        foreach ($name in @('ACC_CLOUD', 'AZUREPS_HOST_ENVIRONMENT', 'REMOTE_CONTAINERS', 'REMOTE_CONTAINERS_IPC', 'REMOTE_CONTAINERS_SOCKETS', 'VSCODE_REMOTE_CONTAINERS_SESSION', 'CODESPACES', 'SSH_CONNECTION', 'SSH_CLIENT', 'SSH_TTY', 'DISPLAY', 'WAYLAND_DISPLAY')) {
            $script:savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
    }

    AfterEach {
        foreach ($name in $script:savedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedEnvironment[$name])
        }
    }

    It 'uses the browser setup by default' {
        $selection = Resolve-SetupInterfaceMode

        $selection.Mode | Should -Be 'Web'
        $selection.Reason | Should -BeNullOrEmpty
        $selection.BrowserAccess | Should -Be 'Local'
    }

    It 'accepts the deprecated Web switch without changing the default' {
        (Resolve-SetupInterfaceMode -Web).Mode | Should -Be 'Web'
    }

    It 'forces the console when Console is requested' {
        $selection = Resolve-SetupInterfaceMode -Console

        $selection.Mode | Should -Be 'Console'
        $selection.Reason | Should -BeNullOrEmpty
        $selection.BrowserAccess | Should -Be 'Local'
    }

    It 'rejects Console with the deprecated Web switch' {
        { Resolve-SetupInterfaceMode -Console -Web } |
            Should -Throw '*Console cannot be combined with the deprecated Web switch*'
    }

    It 'keeps the browser setup for the Azure Cloud Shell Web preview' {
        $env:ACC_CLOUD = '1'

        $selection = Resolve-SetupInterfaceMode

        $selection.Mode | Should -Be 'Web'
        $selection.Reason | Should -BeNullOrEmpty
        $selection.BrowserAccess | Should -Be 'CloudShell'
    }

    It 'recognizes Cloud Shell from its PowerShell host environment' {
        $env:AZUREPS_HOST_ENVIRONMENT = 'CloudShell'

        $selection = Resolve-SetupInterfaceMode

        $selection.Mode | Should -Be 'Web'
        $selection.BrowserAccess | Should -Be 'CloudShell'
    }

    It 'does not request Cloud Shell preview handling when Console is forced' {
        $env:ACC_CLOUD = '1'

        $selection = Resolve-SetupInterfaceMode -Console

        $selection.Mode | Should -Be 'Console'
        $selection.BrowserAccess | Should -Be 'Local'
    }

    It 'keeps the browser setup for a development container port forward' {
        $env:REMOTE_CONTAINERS = 'true'

        $selection = Resolve-SetupInterfaceMode

        $selection.Mode | Should -Be 'Web'
        $selection.Reason | Should -BeNullOrEmpty
        $selection.BrowserAccess | Should -Be 'DevContainer'
    }

    It 'recognizes GitHub Codespaces as a development container' {
        $env:CODESPACES = 'true'

        $selection = Resolve-SetupInterfaceMode

        $selection.Mode | Should -Be 'Web'
        $selection.BrowserAccess | Should -Be 'DevContainer'
    }

    It 'keeps the forwarded browser in a development container reached over SSH' {
        $env:REMOTE_CONTAINERS = 'true'
        $env:SSH_CONNECTION = '192.0.2.1 4242 192.0.2.2 22'

        $selection = Resolve-SetupInterfaceMode

        $selection.Mode | Should -Be 'Web'
        $selection.BrowserAccess | Should -Be 'DevContainer'
    }

    It 'prefers the Azure Cloud Shell Web preview when both markers are present' {
        $env:ACC_CLOUD = '1'
        $env:REMOTE_CONTAINERS = 'true'

        (Resolve-SetupInterfaceMode).BrowserAccess | Should -Be 'CloudShell'
    }

    It 'falls back to the console for a remote session without a local display' {
        $env:SSH_CONNECTION = '192.0.2.1 4242 192.0.2.2 22'

        $selection = Resolve-SetupInterfaceMode

        $selection.Mode | Should -Be 'Console'
        $selection.Reason | Should -Match 'remote session'
        $selection.BrowserAccess | Should -Be 'Local'
    }

    It 'keeps the browser setup in a remote session with a forwarded display' -Skip:(!$IsLinux) {
        $env:SSH_CONNECTION = '192.0.2.1 4242 192.0.2.2 22'
        $env:DISPLAY = ':10'

        (Resolve-SetupInterfaceMode).Mode | Should -Be 'Web'
    }

    It 'falls back to the console for unattended runs' {
        $selection = Resolve-SetupInterfaceMode -Unattended

        $selection.Mode | Should -Be 'Console'
        $selection.Reason | Should -Match 'without prompts'
        $selection.BrowserAccess | Should -Be 'Local'
    }
}

Describe 'Forwarded browser setup' {
    It 'chooses a free Cloud Shell port inside the Web preview ranges' {
        $port = Get-SetupCloudShellPort

        (@(8000..8079) + @(8091..8290)) | Should -Contain $port
    }

    It 'uses the development container port that devcontainer.json forwards' {
        $devContainerPath = Join-Path $repoRoot '.devcontainer/devcontainer.json'
        $options = [System.Text.Json.JsonDocumentOptions]::new()
        $options.CommentHandling = [System.Text.Json.JsonCommentHandling]::Skip
        $options.AllowTrailingCommas = $true
        $document = [System.Text.Json.JsonDocument]::Parse((Get-Content -LiteralPath $devContainerPath -Raw), $options)
        try {
            $forwardPorts = @()
            foreach ($item in $document.RootElement.GetProperty('forwardPorts').EnumerateArray()) {
                $forwardPorts += [int]$item.GetInt32()
            }
        }
        finally {
            $document.Dispose()
        }

        $forwardPorts | Should -Contain (Get-SetupDevContainerPort)
    }

    It 'detects Cloud Shell from either environment marker' {
        $savedCloud = [Environment]::GetEnvironmentVariable('ACC_CLOUD')
        $savedHost = [Environment]::GetEnvironmentVariable('AZUREPS_HOST_ENVIRONMENT')
        try {
            [Environment]::SetEnvironmentVariable('ACC_CLOUD', $null)
            [Environment]::SetEnvironmentVariable('AZUREPS_HOST_ENVIRONMENT', $null)
            Test-SetupCloudShell | Should -BeFalse

            [Environment]::SetEnvironmentVariable('ACC_CLOUD', '1')
            Test-SetupCloudShell | Should -BeTrue

            [Environment]::SetEnvironmentVariable('ACC_CLOUD', '0')
            Test-SetupCloudShell | Should -BeTrue

            [Environment]::SetEnvironmentVariable('ACC_CLOUD', $null)
            [Environment]::SetEnvironmentVariable('AZUREPS_HOST_ENVIRONMENT', 'CloudShell')
            Test-SetupCloudShell | Should -BeTrue
        }
        finally {
            [Environment]::SetEnvironmentVariable('ACC_CLOUD', $savedCloud)
            [Environment]::SetEnvironmentVariable('AZUREPS_HOST_ENVIRONMENT', $savedHost)
        }
    }

    It 'detects development containers from any environment marker' {
        $markers = @(
            'REMOTE_CONTAINERS'
            'REMOTE_CONTAINERS_IPC'
            'REMOTE_CONTAINERS_SOCKETS'
            'VSCODE_REMOTE_CONTAINERS_SESSION'
            'CODESPACES'
        )
        $saved = @{}
        foreach ($name in $markers) {
            $saved[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        try {
            Test-SetupDevContainer | Should -BeFalse

            foreach ($name in $markers) {
                [Environment]::SetEnvironmentVariable($name, 'true')
                try {
                    Test-SetupDevContainer | Should -BeTrue
                }
                finally {
                    [Environment]::SetEnvironmentVariable($name, $null)
                }
            }
        }
        finally {
            foreach ($name in $markers) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }
        }
    }

    It 'redirects an untokenized forwarded root to the action token' {
        $script:webHost.Server.SetRootTokenRedirect($true)
        try {
            $response = Invoke-WebRequest -Uri "$script:baseUrl/" -MaximumRedirection 0 -SkipHttpErrorCheck -ErrorAction SilentlyContinue

            $response.StatusCode | Should -Be 302
            $response.Headers.Location | Should -Be "?token=$($script:webHost.Token)"
        }
        finally {
            $script:webHost.Server.SetRootTokenRedirect($false)
        }
    }

    It 'serves the page when the forwarded browser follows the token redirect' {
        $script:webHost.Server.SetRootTokenRedirect($true)
        try {
            $page = Invoke-WebRequest -Uri "$script:baseUrl/?token=$($script:webHost.Token)" -UseBasicParsing

            $page.StatusCode | Should -Be 200
            $page.Content | Should -Match 'ALM4Dataverse'
        }
        finally {
            $script:webHost.Server.SetRootTokenRedirect($false)
        }
    }

    It 'keeps API requests token-protected while the root redirect is enabled' {
        $script:webHost.Server.SetRootTokenRedirect($true)
        try {
            { Invoke-WebRequest -Uri "$script:baseUrl/api/state?token=wrong" -UseBasicParsing } | Should -Throw '*403*'
        }
        finally {
            $script:webHost.Server.SetRootTokenRedirect($false)
        }
    }

    It 'serves root normally when the root redirect is not enabled' {
        $page = Invoke-WebRequest -Uri "$script:baseUrl/" -UseBasicParsing

        $page.StatusCode | Should -Be 200
    }
}

Describe 'Browser status and error handling' {
    BeforeEach {
        [Alm4DataverseSetupWebTestActions]::Queue.Clear()
        Mock Read-SetupWebAction {
            if ([Alm4DataverseSetupWebTestActions]::Queue.Count -gt 0) { return [Alm4DataverseSetupWebTestActions]::Queue.Dequeue() }
            throw [System.OperationCanceledException]::new('No queued test action.')
        }
        $script:publishedPrompts = [System.Collections.Generic.List[object]]::new()
        Mock Publish-SetupWebPrompt {
            $script:publishedPrompts.Add($Prompt)
            return [string]$Prompt['id']
        }
        Clear-SetupWizardContext
        Remove-Variable -Name 'headlessMode' -Scope Script -ErrorAction SilentlyContinue
    }

    AfterEach {
        Clear-SetupWizardContext
        Remove-Variable -Name 'headlessMode' -Scope Script -ErrorAction SilentlyContinue
    }

    It 'runs status callbacks with and without captured output' {
        Invoke-SetupWebStatus -Status 'Simple' -ScriptBlock { 42 } | Should -Be 42
        $captured = Invoke-SetupWebStatus -Status 'Captured' -CaptureOutputInPanel -ScriptBlock {
            Write-Host 'host output'
            Write-Warning 'warning output'
            Write-Verbose 'verbose output'
            Write-Debug 'debug output'
            Write-Output 'string output'
            [pscustomobject]@{ Result = 'ok' }
        }
        $captured.Result | Should -Be 'ok'
        $activity = @((Get-SetupWebStatePayload).activity)
        @($activity | Where-Object { $_.text -eq 'warning output' }).Count | Should -BeGreaterThan 0
        @($activity | Where-Object { $_.text -eq 'host output' }).Count | Should -BeGreaterThan 0

        { Invoke-SetupWebStatus -Status 'Failure' -CaptureOutputInPanel -ScriptBlock { throw 'captured failure' } } |
            Should -Throw '*captured failure*'
    }

    It 'keeps the dashboard open and displays action failures' {
        $script:dashboardWebActions = [System.Collections.Generic.Queue[object]]::new()
        $script:dashboardWebActions.Enqueue([pscustomobject]@{ operation = 'export' })
        $script:dashboardWebActions.Enqueue([pscustomobject]@{ operation = 'return' })
        $script:dashboardRefreshCount = 0
        Mock Read-SetupWebPromptAction {
            $script:dashboardWebActions.Dequeue()
        }

        Invoke-SetupDashboardWeb -Title 'Test dashboard' -Refresh {
            $script:dashboardRefreshCount++
            [pscustomobject]@{ Provider = 'GitHub'; Branches = @() }
        } -ActionHandler {
            throw 'Export could not be started.'
        }

        $script:dashboardRefreshCount | Should -Be 2
        $script:publishedPrompts.Count | Should -Be 2
        $script:publishedPrompts[1].error | Should -Be 'Export could not be started.'
    }

    It 'forwards dashboard settings actions with their branch and environment context' {
        $script:dashboardSettingsActions = [System.Collections.Generic.Queue[object]]::new()
        $script:dashboardSettingsActions.Enqueue([pscustomobject]@{
                operation     = 'settings'
                branch        = 'main'
                environment   = 'DEV'
                isDevelopment = $true
            })
        $script:dashboardSettingsActions.Enqueue([pscustomobject]@{ operation = 'return' })
        $script:dashboardSettingsForwarded = [System.Collections.Generic.List[object]]::new()
        Mock Read-SetupWebPromptAction {
            $script:dashboardSettingsActions.Dequeue()
        }

        Invoke-SetupDashboardWeb -Title 'Settings dashboard' -Refresh {
            [pscustomobject]@{ Provider = 'GitHub'; Branches = @() }
        } -ActionHandler {
            param($action)
            [void]$script:dashboardSettingsForwarded.Add($action)
        }

        $script:dashboardSettingsForwarded.Count | Should -Be 1
        $script:dashboardSettingsForwarded[0].branch | Should -Be 'main'
        $script:dashboardSettingsForwarded[0].environment | Should -Be 'DEV'
        $script:dashboardSettingsForwarded[0].isDevelopment | Should -BeTrue
    }

    It 'falls back to direct execution without a host and keeps back navigation' {
        $savedHost = Get-SetupWebHost
        try {
            $script:SetupWebHost = $null
            Invoke-SetupWebStatus -Status 'No host' -ScriptBlock { 'direct' } | Should -Be 'direct'
        }
        finally {
            $script:SetupWebHost = $savedHost
        }

        Set-SetupWizardContext -Title 'Wizard' -StepNames @('Step') -CurrentStepIndex 0
        { Invoke-SetupWebStatus -Status 'Back' -ScriptBlock { Request-SetupWizardBack } } |
            Should -Throw '*__ALM4DATAVERSE_WIZARD_BACK__*'
    }

    It 'publishes an unhandled entrypoint failure to the stop screen' {
        Mock Get-SetupWebHost { [pscustomobject]@{} }
        Mock Add-SetupWebActivity {}
        Mock Show-SetupWebStopScreen {}
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new('branch validation exploded'),
            'BranchValidation',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $null
        )

        Show-SetupWebFailure -Title 'Setup failed' -ErrorRecord $errorRecord

        Should -Invoke Add-SetupWebActivity -Times 1 -Exactly -ParameterFilter {
            $Text -match 'branch validation exploded' -and $Tone -eq 'error'
        }
        Should -Invoke Show-SetupWebStopScreen -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'Setup failed' -and $Message -match 'branch validation exploded'
        }
    }

    It 'offers retry, skip and abort after an error' {
        $script:attempts = 0
        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'error'; value = 'retry' })
        $result = Invoke-SetupWebErrorHandling -OperationName 'Retry operation' -AllowSkip -ScriptBlock {
            $script:attempts++
            if ($script:attempts -eq 1) { throw 'first failure' }
            'recovered'
        }
        $result | Should -Be 'recovered'
        $script:publishedPrompts[0].kind | Should -Be 'error'
        $script:publishedPrompts[0].options.Count | Should -Be 3

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'error'; value = 'skip' })
        Invoke-SetupWebErrorHandling -OperationName 'Skip operation' -AllowSkip -ScriptBlock { throw 'skip failure' } |
            Should -BeNullOrEmpty

        [Alm4DataverseSetupWebTestActions]::Queue.Enqueue([pscustomobject]@{ action = 'error'; value = 'abort' })
        { Invoke-SetupWebErrorHandling -OperationName 'Abort operation' -ScriptBlock { throw 'abort failure' } } |
            Should -Throw '*Setup aborted by user after error*'
    }

    It 'propagates back and interrupt exceptions without a retry card' {
        Set-SetupWizardContext -Title 'Wizard' -StepNames @('Step') -CurrentStepIndex 0
        { Invoke-SetupWebErrorHandling -OperationName 'Back operation' -ScriptBlock { Request-SetupWizardBack } } |
            Should -Throw '*__ALM4DATAVERSE_WIZARD_BACK__*'

        $script:publishedBefore = $script:publishedPrompts.Count
        { Invoke-SetupWebErrorHandling -OperationName 'Cancel operation' -ScriptBlock { throw [System.OperationCanceledException]::new('user cancelled') } } |
            Should -Throw '*user cancelled*'
        $script:publishedPrompts.Count | Should -Be $script:publishedBefore
    }

    It 'rethrows unattended headless failures without drawing a prompt' {
        $script:headlessMode = $true
        { Invoke-SetupWebErrorHandling -OperationName 'Headless operation' -ScriptBlock { throw 'headless failure' } } |
            Should -Throw '*headless failure*'
        $script:publishedPrompts.Count | Should -Be 0
    }

    It 'runs a status message through the capture path' {
        Invoke-SetupWebErrorHandling -OperationName 'Status operation' -StatusMessage 'Working' -CaptureOutputInPanel -ScriptBlock {
            Write-Host 'status output'
            'status result'
        } | Should -BeNullOrEmpty
        @((Get-SetupWebStatePayload).activity | Where-Object { $_.text -eq 'status result' }).Count | Should -BeGreaterThan 0
    }
}

Describe 'Launcher host options' {
    It 'supports a fixed port on both setup entrypoints' {
        foreach ($name in 'setup-github.ps1', 'setup-azdo.ps1') {
            $command = Get-Command (Join-Path $repoRoot $name)
            $command.Parameters.Keys | Should -Contain 'Port'
        }
    }

    It 'supports a launcher working folder and an opt-out for tests and captures' {
        $parameters = (Get-Command Initialize-SetupWebHost).Parameters.Keys
        $parameters | Should -Contain 'LauncherWorkingDirectory'
        $parameters | Should -Contain 'NoLauncherHandshake'
    }

    It 'keeps launcher file permissions compatible with PowerShell 7.2' {
        foreach ($relativePath in 'setup/common/web-setup-host.ps1', 'setup/common/launcher-operations.ps1') {
            Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw |
                Should -Not -Match '\[System\.IO\.File\]::SetUnixFileMode|\[System\.IO\.UnixFileMode\]'
        }
    }
}

Describe 'Launcher handshake' {
    BeforeAll {
        Remove-Variable -Name 'SetupLauncherTerminalState' -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name 'SetupLauncherLastHandshakeWrite' -Scope Script -ErrorAction SilentlyContinue
        Write-SetupLauncherHandshake -Force
    }

    It 'writes a user-only handshake beside the setup working folder' {
        $path = Join-Path $script:webHost.StateDirectory 'setup-host.json'
        Test-Path -LiteralPath $path | Should -BeTrue
        $handshake = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $handshake.schemaVersion | Should -Be 1
        $handshake.product | Should -Be 'ALM4Dataverse'
        $handshake.provider | Should -Be 'github'
        $handshake.setupVersion | Should -Be $script:webHost.Version
        $handshake.browserAccess | Should -Be 'Local'
        $handshake.url | Should -Be $script:webHost.Url
        $handshake.token | Should -Be $script:webHost.Token
        $handshake.port | Should -Be $script:webHost.Port
        $handshake.pid | Should -Be $PID
        $handshake.workingDirectory | Should -Be ([System.IO.Path]::GetFullPath($script:launcherRoot))
        $handshake.finished | Should -BeFalse
        $handshake.cancelled | Should -BeFalse
        $handshake.error | Should -BeNullOrEmpty
        $handshake.result | Should -BeNullOrEmpty
        if (-not $IsWindows) {
            $mode = (Get-Item -LiteralPath $path).UnixFileMode
            ($mode -band [System.IO.UnixFileMode]::UserRead) | Should -Not -Be 0
            ($mode -band [System.IO.UnixFileMode]::UserWrite) | Should -Not -Be 0
            ($mode -band [System.IO.UnixFileMode]::GroupRead) | Should -Be 0
            ($mode -band [System.IO.UnixFileMode]::OtherRead) | Should -Be 0
        }
    }

    It 'touches the heartbeat while the wizard polls state' {
        $server = [System.Activator]::CreateInstance((Get-SetupWebServerType))
        $heartbeat = Join-Path $script:launcherRoot 'heartbeat-check'
        $token = [guid]::NewGuid().ToString('N')
        try {
            $server.Start(0)
            $server.SetToken($token)
            $server.SetHeartbeatPath($heartbeat)
            Invoke-WebRequest -Uri "http://127.0.0.1:$($server.Port)/api/state?token=$token" -UseBasicParsing | Out-Null
            Test-Path -LiteralPath $heartbeat | Should -BeTrue
            { [DateTimeOffset]::Parse((Get-Content -LiteralPath $heartbeat -Raw)) } | Should -Not -Throw
        }
        finally {
            $server.Stop()
        }
    }

    It 'publishes the repository and provider with state changes' {
        $script:webHost.Repository = 'example/app'
        Publish-SetupWebState -Force
        $path = Join-Path $script:webHost.StateDirectory 'setup-host.json'
        $handshake = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $handshake.applicationRepository | Should -Be 'example/app'
        $handshake.provider | Should -Be 'github'
    }

    It 'clears the token and records the completion result' {
        $completion = [ordered]@{
            repositoryUrl = 'https://github.com/example/app'
            provider      = 'github'
            applied       = $true
            summary       = 'Applied 4 changes'
        }
        Register-SetupLauncherTerminalState -Finished -Result $completion
        Write-SetupLauncherHandshake -Force
        $path = Join-Path $script:webHost.StateDirectory 'setup-host.json'
        $handshake = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $handshake.finished | Should -BeTrue
        $handshake.cancelled | Should -BeFalse
        $handshake.url | Should -Be ''
        $handshake.token | Should -Be ''
        $handshake.error | Should -BeNullOrEmpty
        $handshake.result.repositoryUrl | Should -Be $completion.repositoryUrl
        $handshake.result.provider | Should -Be 'github'
        $handshake.result.applied | Should -BeTrue
        $handshake.result.summary | Should -Be $completion.summary
        Test-Path -LiteralPath (Join-Path $script:webHost.StateDirectory 'setup-host.heartbeat') | Should -BeFalse
    }
}
