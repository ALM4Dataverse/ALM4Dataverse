BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/ci-output.ps1')
}

Describe 'CI output provider detection' {
    BeforeEach {
        $script:savedEnvironment = @{}
        foreach ($name in @(
                'GITHUB_ACTIONS', 'TF_BUILD', 'GITHUB_STEP_SUMMARY', 'GITHUB_PATH', 'GITHUB_ENV',
                'GITLAB_CI', 'GITLAB_ENV', 'AGENT_TEMPDIRECTORY', 'ALM_CI_DEBUG'
            )) {
            $script:savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
    }

    AfterEach {
        foreach ($name in $script:savedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedEnvironment[$name])
        }
    }

    It 'prefers GitHub Actions, then Azure Pipelines, otherwise local' {
        Get-AlmCiProvider | Should -Be 'Local'
        $env:TF_BUILD = 'True'
        Get-AlmCiProvider | Should -Be 'AzureDevOps'
        $env:GITHUB_ACTIONS = 'true'
        Get-AlmCiProvider | Should -Be 'GitHub'
    }

    It 'escapes workflow-command message data for each provider' {
        ConvertTo-AlmCiGitHubEscapedData -Text "100%`r`nline" | Should -Be '100%25%0D%0Aline'
        ConvertTo-AlmCiAzureEscapedData -Text "100%];`r`nline" | Should -Be '100%AZP25%5D%3B%0D%0Aline'
        ConvertTo-AlmCiSingleLine -Text " first `r`n second " | Should -Be 'first second'
        ConvertTo-AlmCiSingleLine -Text $null | Should -Be ''
    }

    It 'emits GitHub workflow commands for groups, sections, annotations and debug' {
        $env:GITHUB_ACTIONS = 'true'
        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $messages.Add([string]$Object[0]) }

        Write-AlmCiSection -Title "Build`nphase"
        Start-AlmCiGroup -Title 'Step one'
        Write-AlmCiInfo -Message 'plain'
        Write-AlmCiDebug -Message "50%`ndetail"
        Write-AlmCiWarning -Message "line1`nline2"
        Write-AlmCiError -Message 'failed 100%'
        Stop-AlmCiGroup

        $messages | Should -Contain '== Build phase =='
        $messages | Should -Contain '::group::Step one'
        $messages | Should -Contain 'plain'
        $messages | Should -Contain '::debug::50%25%0Adetail'
        $messages | Should -Contain '::warning::line1%0Aline2'
        $messages | Should -Contain '::error::failed 100%25'
        $messages | Should -Contain '::endgroup::'
    }

    It 'emits Azure logging commands for groups, sections, annotations and debug' {
        $env:TF_BUILD = 'True'
        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $messages.Add([string]$Object[0]) }

        Write-AlmCiSection -Title 'Build'
        Start-AlmCiGroup -Title 'Step one'
        Write-AlmCiInfo -Message 'plain'
        Write-AlmCiDebug -Message "50%`ndetail"
        Write-AlmCiWarning -Message "line1`nline2"
        Write-AlmCiError -Message 'failed 100%'
        Stop-AlmCiGroup

        $messages | Should -Contain '##[section]Build'
        $messages | Should -Contain '##[group] Step one'
        $messages | Should -Contain 'plain'
        $messages | Should -Contain '##[debug]50%AZP25%0Adetail'
        $messages | Should -Contain '##vso[task.logissue type=warning]line1%0Aline2'
        $messages | Should -Contain '##vso[task.logissue type=error]failed 100%AZP25'
        $messages | Should -Contain '##[endgroup]'
    }

    It 'uses readable local markers and Write-Warning for local warnings' {
        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $messages.Add([string]$Object[0]) }
        Mock Write-Warning {}

        Write-AlmCiSection -Title 'Build'
        Start-AlmCiGroup -Title 'Step one'
        Write-AlmCiDebug -Message 'detail'
        Write-AlmCiWarning -Message 'careful'
        Write-AlmCiError -Message 'broken'
        Stop-AlmCiGroup

        $messages | Should -Contain 'Build'
        $messages | Should -Contain '--- Step one ---'
        $messages | Should -Not -Contain '[debug] detail'
        $messages | Should -Contain 'ERROR: broken'
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq 'careful' }

        $env:ALM_CI_DEBUG = 'true'
        Write-AlmCiDebug -Message 'detail'
        $messages | Should -Contain '[debug] detail'
    }

    It 'publishes summaries to GitHub, Azure or an existing Markdown file' {
        $githubSummary = Join-Path $TestDrive 'github-summary.md'
        $env:GITHUB_STEP_SUMMARY = $githubSummary
        Write-AlmCiSummary -Markdown "# First`n"
        Write-AlmCiSummary -Markdown "## Second`n"
        Get-Content -LiteralPath $githubSummary -Raw | Should -Be "# First`n## Second`n"

        $env:GITHUB_STEP_SUMMARY = $null
        $env:GITHUB_ACTIONS = $null
        $env:TF_BUILD = $null
        $azureDirectory = Join-Path $TestDrive 'azure'
        New-Item -ItemType Directory -Path $azureDirectory -Force | Out-Null
        $env:TF_BUILD = 'True'
        $env:AGENT_TEMPDIRECTORY = $azureDirectory
        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $messages.Add([string]$Object[0]) }
        Write-AlmCiSummary -Markdown '# Azure only'
        $uploadMessage = @($messages | Where-Object { $_.StartsWith('##vso[task.uploadsummary]', [StringComparison]::Ordinal) })
        $uploadMessage.Count | Should -Be 1
        $uploadedPath = $uploadMessage[0].Substring('##vso[task.uploadsummary]'.Length)
        Get-Content -LiteralPath $uploadedPath -Raw | Should -Be '# Azure only'
    }

    It 'uploads an existing Markdown file on Azure' {
        $sourcePath = Join-Path $TestDrive 'source-summary.md'
        Set-Content -LiteralPath $sourcePath -Value "# Report`n" -NoNewline
        $azureDirectory = Join-Path $TestDrive 'azure-upload'
        New-Item -ItemType Directory -Path $azureDirectory -Force | Out-Null
        $env:TF_BUILD = 'True'
        $env:AGENT_TEMPDIRECTORY = $azureDirectory
        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $messages.Add([string]$Object[0]) }

        Write-AlmCiSummaryFile -Path $sourcePath

        $uploadMessage = @($messages | Where-Object { $_.StartsWith('##vso[task.uploadsummary]', [StringComparison]::Ordinal) })
        $uploadMessage.Count | Should -Be 1
        $uploadedPath = $uploadMessage[0].Substring('##vso[task.uploadsummary]'.Length)
        Get-Content -LiteralPath $uploadedPath -Raw | Should -Be "# Report`n"
    }

    It 'throws when a summary file does not exist' {
        { Write-AlmCiSummaryFile -Path (Join-Path $TestDrive 'missing.md') } | Should -Throw '*Summary file was not found*'
    }

    It 'renders a Markdown operation summary with escaped values and notes' {
        $summaryPath = Join-Path $TestDrive 'operation-summary.md'
        $env:GITHUB_STEP_SUMMARY = $summaryPath
        Write-AlmCiOperationSummary -Operation BUILD -Status Failed -Fields ([ordered]@{
                'Branch' = 'main | release'
                'Line'   = "one`ntwo"
                'Empty'  = $null
            }) -Notes @('Inspect logs.', '')

        $content = Get-Content -LiteralPath $summaryPath -Raw
        $content | Should -Match '(?m)^# BUILD$'
        $content | Should -Match '\*\*Result:\*\* \*\*Failed\*\*'
        $content | Should -Match '\| Branch \| main \\\| release \|'
        $content | Should -Match '\| Line \| one two \|'
        $content | Should -Match '\| Empty \|  \|'
        $content | Should -Match 'Inspect logs\.'
        $content | Should -Match "Inspect logs\.`n$"
    }

    It 'adds paths to the provider path channel and masks secrets' {
        $pathFile = Join-Path $TestDrive 'github-path.txt'
        $env:GITHUB_PATH = $pathFile
        Add-AlmCiPath -Directory 'C:\tools\bin'
        Get-Content -LiteralPath $pathFile -Raw | Should -Match 'C:\\tools\\bin'

        $env:GITHUB_PATH = $null
        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $messages.Add([string]$Object[0]) }
        $env:GITHUB_ACTIONS = 'true'
        Set-AlmCiSecret -Value 'masked%value'
        $messages | Should -Contain '::add-mask::masked%25value'

        $env:GITHUB_ACTIONS = $null
        $env:TF_BUILD = 'True'
        Set-AlmCiSecret -Value 'plain-secret'
        $messages | Should -Contain '##vso[task.setsecret]plain-secret'
        Set-AlmCiSecret -Value 'azure%secret'
        $messages | Should -Contain '##vso[task.setsecret]azure%AZP25secret'
        $env:TF_BUILD = 'True'
        Add-AlmCiPath -Directory '/opt/tools'
        $messages | Should -Contain '##vso[task.prependpath]/opt/tools'
        { Set-AlmCiSecret -Value "two`nlines" } | Should -Throw '*single-line*'
    }

    It 'sets environment variables through GitHub, Azure and GitLab channels' {
        $githubEnv = Join-Path $TestDrive 'github-env.txt'
        $gitlabEnv = Join-Path $TestDrive 'gitlab.env'
        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $messages.Add([string]$Object[0]) }
        $oldValue = [Environment]::GetEnvironmentVariable('ALM_CI_VARIABLE_TEST')
        try {
            $env:GITHUB_ENV = $githubEnv
            $env:TF_BUILD = 'True'
            Set-AlmCiVariable -Name 'ALM_CI_VARIABLE_TEST' -Value '100%value'
            [Environment]::GetEnvironmentVariable('ALM_CI_VARIABLE_TEST') | Should -Be '100%value'
            (Get-Content -LiteralPath $githubEnv -Raw) | Should -Match 'ALM_CI_VARIABLE_TEST=100%value'
            $messages | Should -Contain '##vso[task.setvariable variable=ALM_CI_VARIABLE_TEST]100%AZP25value'

            $env:GITHUB_ENV = $null
            $env:TF_BUILD = $null
            $env:GITLAB_CI = 'true'
            $env:GITLAB_ENV = $gitlabEnv
            Set-AlmCiVariable -Name 'ALM_CI_VARIABLE_TEST' -Value 'gitlab-value'
            (Get-Content -LiteralPath $gitlabEnv -Raw) | Should -Match 'ALM_CI_VARIABLE_TEST=gitlab-value'

            { Set-AlmCiVariable -Name 'ALM_CI_VARIABLE_TEST' -Value "line1`nline2" } | Should -Throw '*single-line*'
        }
        finally {
            [Environment]::SetEnvironmentVariable('ALM_CI_VARIABLE_TEST', $oldValue)
        }
    }
}

Describe 'Phase timing output' {
    BeforeEach {
        $script:savedTimingFile = $env:ALM_TIMING_FILE
        $script:savedTimingProvider = @{
            GITHUB_ACTIONS = $env:GITHUB_ACTIONS
            TF_BUILD       = $env:TF_BUILD
        }
        $env:ALM_TIMING_FILE = $null
        $env:GITHUB_ACTIONS = $null
        $env:TF_BUILD = $null
        $script:timingPath = Join-Path $TestDrive "timings-$([guid]::NewGuid().ToString('N')).json"
    }

    AfterEach {
        $env:ALM_TIMING_FILE = $script:savedTimingFile
        foreach ($name in $script:savedTimingProvider.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedTimingProvider[$name])
        }
    }

    It 'selects the environment timing file over the default path' {
        Get-AlmCiTimingPath -DefaultPath $script:timingPath | Should -Be $script:timingPath
        $env:ALM_TIMING_FILE = Join-Path $TestDrive 'shared-timings.json'
        Get-AlmCiTimingPath -DefaultPath $script:timingPath | Should -Be $env:ALM_TIMING_FILE
        Format-AlmCiDuration -Seconds 12.34 | Should -Be '12.3s'
        Format-AlmCiDuration -Seconds 90 | Should -Be '1m 30s'
        Format-AlmCiDuration -Seconds 3725 | Should -Be '1h 02m 05s'
    }

    It 'records timers once and keeps entries ordered with status and detail' {
        $first = Start-AlmCiTimingPhase -Name 'First phase' -Category 'Build' -Detail 'initial' -Path $script:timingPath -Scope 'Build'
        $first | Should -Not -BeNullOrEmpty
        Stop-AlmCiTimingPhase -Timer $first -Status 'Succeeded'
        Stop-AlmCiTimingPhase -Timer $first -Status 'Failed' -Detail 'ignored duplicate'
        $second = Start-AlmCiTimingPhase -Name 'Second | phase' -Category 'Validation' -Path $script:timingPath -Scope "Scope`nline"
        Stop-AlmCiTimingPhase -Timer $second -Status 'Failed' -Detail "detail | value`nnext"
        Stop-AlmCiTimingPhase -Timer $null -Status 'Failed'

        $state = Read-AlmCiTimingState -Path $script:timingPath
        $state.Entries.Count | Should -Be 2
        $state.Entries[0].name | Should -Be 'First phase'
        $state.Entries[0].detail | Should -Be 'initial'
        $state.Entries[0].status | Should -Be 'Succeeded'
        $state.Entries[1].status | Should -Be 'Failed'
        $state.Entries[1].order | Should -Be 1
        ($state.Entries[1].startedAt -match '^\d{4}-\d{2}-\d{2}T') | Should -BeTrue

        $markdown = @(Get-AlmCiTimingMarkdown -Path $script:timingPath -Heading 'Timings')
        $markdown[0] | Should -Be '## Timings'
        ($markdown -join "`n") | Should -Match 'Second \\\| phase'
        ($markdown -join "`n") | Should -Match 'Scope line'
        ($markdown -join "`n") | Should -Match 'detail \\\| value next'
        @(Get-AlmCiTimingMarkdown -Path $script:timingPath -Heading '')[-1] | Should -Match 'Failed'
    }

    It 'tolerates missing or malformed timing files and entries with blank paths' {
        $missingState = Read-AlmCiTimingState -Path $script:timingPath
        $missingState.Entries.Count | Should -Be 0
        @(Get-AlmCiTimingMarkdown -Path $script:timingPath) | Should -Be @()

        Set-Content -LiteralPath $script:timingPath -Value '{not-json'
        (Read-AlmCiTimingState -Path $script:timingPath).Entries.Count | Should -Be 0
        Add-AlmCiTimingEntry -Path $script:timingPath -Name 'Recovered' -Seconds -5
        (Read-AlmCiTimingState -Path $script:timingPath).Entries[0].seconds | Should -Be 0

        Add-AlmCiTimingEntry -Path '' -Name 'Ignored' -Seconds 1
        $nullTimer = Start-AlmCiTimingPhase -Name 'Disabled' -Path ''
        $nullTimer | Should -BeNullOrEmpty
        Stop-AlmCiTimingPhase -Timer $nullTimer -Status 'Succeeded'
    }

    It 'prints a timing summary section and skips empty tables' {
        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $messages.Add([string]$Object[0]) }
        Write-AlmCiTimingSummary -Path $script:timingPath -Title 'Build phase timings'
        $messages.Count | Should -Be 0

        Add-AlmCiTimingEntry -Path $script:timingPath -Name 'Packing' -Category 'Build' -Scope 'Build' -Seconds 2 -Detail 'ok'
        Write-AlmCiTimingSummary -Path $script:timingPath -Title 'Build phase timings'
        $messages | Should -Contain 'Build phase timings'
        $messages | Should -Contain '| Packing | Build | Succeeded | 2.0s | ok |'
    }

    It 'warns instead of failing when a timing file cannot be written' {
        $blockedParent = Join-Path $TestDrive "timing-blocker-$([guid]::NewGuid().ToString('N'))"
        Set-Content -LiteralPath $blockedParent -Value 'file blocks directory creation'
        $blockedTimingPath = Join-Path $blockedParent 'timing.json'
        Mock Write-Warning {}

        { Add-AlmCiTimingEntry -Path $blockedTimingPath -Name 'Unwritable' -Seconds 1 } | Should -Not -Throw
        $timer = Start-AlmCiTimingPhase -Name 'Unwritable timer' -Path $blockedTimingPath
        { Stop-AlmCiTimingPhase -Timer $timer -Status 'Succeeded' } | Should -Not -Throw

        Should -Invoke Write-Warning -Times 2 -Exactly -ParameterFilter { $Message -match 'Could not write phase timings' }
    }
}
