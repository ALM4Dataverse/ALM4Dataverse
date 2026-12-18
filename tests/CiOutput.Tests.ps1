BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/ci-output.ps1')
}

Describe 'CI output provider detection' {
    BeforeEach {
        $script:savedEnvironment = @{}
        foreach ($name in @(
                'GITHUB_ACTIONS', 'TF_BUILD', 'GITHUB_STEP_SUMMARY', 'GITHUB_PATH', 'GITHUB_ENV',
                'AGENT_TEMPDIRECTORY', 'ALM_CI_DEBUG'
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
}
