function Register-Alm4dCommand {
    param(
        [Parameter(Mandatory)][string]$Command,
        [Parameter(Mandatory)][string]$Summary,
        [Parameter(Mandatory)][scriptblock]$Handler,
        [string]$Kind = 'Read',
        [hashtable]$Options = @{},
        [int]$MinPositionals = 0,
        [int]$MaxPositionals = 0,
        [bool]$Target = $true,
        [bool]$Mutating = $false,
        [bool]$RequiresAuth = $false,
        [string]$Capability = ''
    )
    $normalized = @{}
    foreach ($key in $Options.Keys) { $normalized[$key.ToLowerInvariant()] = [string]$Options[$key] }
    $resolvedCapability = if ($Capability) { $Capability } else { Get-AlmCommandCapability -CommandName $Command }
    $script:Alm4dCommands.Add(@{
            Command        = @($Command.Split(' '))
            Summary        = $Summary
            Kind           = $Kind
            Handler        = $Handler
            Options        = $normalized
            MinPositionals = $MinPositionals
            MaxPositionals = $MaxPositionals
            Target         = $Target
            Mutating       = $Mutating
            RequiresAuth   = $RequiresAuth
            Capability     = $resolvedCapability
        })
}

function Get-Alm4dCommandCatalog {
    [CmdletBinding()]
    [OutputType([object[]])]
    param()
    return @(foreach ($spec in $script:Alm4dCommands) {
            $options = [ordered]@{}
            foreach ($key in @($spec['Options'].Keys | Sort-Object)) { $options[$key] = $spec['Options'][$key] }
            [ordered]@{
                command        = (@($spec['Command']) -join ' ')
                summary        = $spec['Summary']
                kind           = $spec['Kind']
                targetRequired = [bool]$spec['Target']
                mutating       = [bool]$spec['Mutating']
                requiresAuth   = [bool]$spec['RequiresAuth']
                capability     = [string]$spec['Capability']
                minPositionals = [int]$spec['MinPositionals']
                maxPositionals = [int]$spec['MaxPositionals']
                options        = $options
            }
        })
}

function Get-Alm4dDefaultHelpLines {
    [CmdletBinding()]
    [OutputType([object[]])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all default help text lines as one array.')]
    param()
    return @(
        'alm4d - ALM4Dataverse command-line interface',
        '',
        'Start guided setup:',
        '  alm4d setup                  Open the setup wizard for this application',
        '  alm4d setup --console        Use the terminal setup menu',
        '  alm4d setup --apply-config   Regenerate callers from committed configuration',
        '',
        'Change configuration:',
        '  Single change                Run the command; review the plan and confirm, or add --yes',
        '  Multi-step plan              Add --change-set <name> to each command, then run:',
        '  alm4d change-set plan <name>    Review the combined plan',
        '  alm4d change-set apply <name>   Apply it (add --yes non-interactively)',
        '',
        'Common commands:',
        '  alm4d dashboard              Open the project dashboard',
        '  alm4d help                   Show all command groups and commands',
        '  alm4d help setup             Show setup command options',
        '  alm4d doctor                 Check tools, authentication and configuration',
        '  alm4d change-set plan x      Stage and review a multi-step change',
        '  alm4d apply <plan-id> --yes  Apply a reviewed plan',
        '  alm4d schema --output json   Machine-readable command catalog',
        '',
        "Run 'alm4d help' for the full command list."
    )
}

function Get-Alm4dHelpLines {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all help text lines as one array.')]
    param([object]$Spec = $null, [string]$Group = '')
    if ($null -eq $Spec -and -not $Group) {
        $lines = @(
            'alm4d - ALM4Dataverse command-line interface',
            '',
            'Usage: alm4d <group> [<subgroup>] <verb> [name] [options]',
            '',
            'Start guided setup:',
            '  alm4d setup',
            '',
            'Change modes:',
            '  Single change: run a mutation command; it plans, confirms and applies. Use --yes non-interactively.',
            '  Multi-step: add --change-set <name> to each mutation, then run alm4d change-set plan <name> or change-set apply <name>.',
            '',
            'Groups:'
        )
        $groups = @($script:Alm4dCommands | ForEach-Object { $_['Command'][0] } | Select-Object -Unique | Sort-Object)
        foreach ($name in $groups) {
            $first = $script:Alm4dCommands | Where-Object { $_['Command'][0] -ieq $name } | Select-Object -First 1
            $lines += ('  {0,-24} {1}' -f $name, $first['Summary'])
        }
        $lines += @('', 'Global options:', '  --local <path> | --github <owner>/<repo> | --azdo <org>/<project>/<repo> | --gitlab <group>/<project> | --context <name>', '  --change-set <name> (stage multi-step changes)  --ref <ref>  --publish none|commit|pull-request', '  --output human|json|ndjson  --yes  --no-input  --state-dir <path>  --config-source <path>', '', "Run 'alm4d help <group>' or 'alm4d schema --json' for details.")
        return @($lines)
    }
    if (-not $Spec -and $Group) {
        $groupMatches = @($script:Alm4dCommands | Where-Object { (@($_['Command']) -join ' ').StartsWith("$Group ", [StringComparison]::OrdinalIgnoreCase) })
        if ($groupMatches.Count -eq 0) { Stop-Alm4d -ExitCode 2 -Code 'unknown_command' -Message "No command group '$Group' exists." }
        $lines = @("Commands in '$Group':")
        foreach ($item in $groupMatches | Sort-Object { @($_['Command']) -join ' ' }) {
            $lines += ('  {0,-38} {1}' -f (@($item['Command']) -join ' '), $item['Summary'])
        }
        return @($lines)
    }
    $name = @($Spec['Command']) -join ' '
    $positionalText = if ($Spec['MinPositionals'] -gt 0 -or $Spec['MaxPositionals'] -gt 0) { ' [arguments]' } else { '' }
    $lines = @("Usage: alm4d $name$positionalText [options]", '', [string]$Spec['Summary'], '', "Kind: $($Spec['Kind']); target required: $([bool]$Spec['Target']); mutating: $([bool]$Spec['Mutating'])")
    if ($Spec['Options'].Count -gt 0) {
        $lines += '', 'Options:'
        foreach ($key in @($Spec['Options'].Keys | Sort-Object)) {
            $type = $Spec['Options'][$key]
            $suffix = if ($type -eq 'Switch') { '' } else { ' <value>' }
            $lines += "  --$key$suffix ($type)"
        }
    }
    return @($lines)
}

function Invoke-Alm4dSessionCommand {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)
    $command = [string]$Context.Command
    switch ($command) {
        'version' {
            $data = [ordered]@{ cli = $script:Alm4dVersion; outputSchema = $script:Alm4dOutputSchemaVersion; sharedTemplateVersion = (Get-AlmSharedTemplateVersion); powershell = $PSVersionTable.PSVersion.ToString() }
            return New-Alm4dResult -Data $data -Human @("alm4d $($data.cli) (shared template version $($data.sharedTemplateVersion))")
        }
        'schema' {
            $catalog = @(Get-Alm4dCommandCatalog)
            $data = [ordered]@{ schemaVersion = $script:Alm4dOutputSchemaVersion; cliVersion = $script:Alm4dVersion; commands = $catalog }
            return New-Alm4dResult -Data $data -Human @("Command schema contains $($catalog.Count) commands. Use --output json for the full catalog.")
        }
        'completion' {
            $shell = [string]$Context.Positionals[0]
            if ($shell -notin @('pwsh', 'bash', 'zsh', 'fish')) { Stop-Alm4d -ExitCode 2 -Code 'invalid_shell' -Message "Unsupported shell '$shell'." -Hint 'Use pwsh, bash, zsh or fish.' }
            $commands = @(Get-Alm4dCommandCatalog | ForEach-Object { $_.command })
            $snippet = switch ($shell) {
                'pwsh' { "Register-ArgumentCompleter -Native -CommandName alm4d -ScriptBlock { param(`$wordToComplete) @('$($commands -join "','")') | Where-Object { `$_ -like `"`$wordToComplete*`" } }" }
                'bash' { "complete -W '$($commands -join ' ')' alm4d" }
                'zsh' { "#compdef alm4d`n_arguments '1:command:($($commands -join ' '))'" }
                'fish' { "complete -c alm4d -f -a '$($commands -join ' ')'" }
            }
            return New-Alm4dResult -Status 'succeeded' -Data @{ shell = $shell; completion = $snippet } -Human @($snippet)
        }
        'target show' {
            $target = Get-Alm4dTargetForContext -Context $Context
            $data = [ordered]@{ mode = $target.Mode; provider = $target.Provider; repository = $target.Repository; path = $target.Path; branch = $target.Branch; defaultBranch = $target.DefaultBranch; commit = $target.Commit; ref = $target.Ref; configPath = $target.ConfigPath; context = $target.ContextName }
            return New-Alm4dResult -Data $data -Human @("Target: $(Get-Alm4dTargetDisplay -Target $target)", "Branch: $($data.branch); commit: $($data.commit); config: $($data.configPath)")
        }
        'context list' {
            $contexts = Get-Alm4dContexts -StateDir $Context.StateDir
            $rows = @(foreach ($name in @($contexts.Keys | Sort-Object)) {
                    $value = $contexts[$name]
                    $display = if ($value['mode'] -eq 'Local') { [string]$value['path'] } else { "$($value['provider']):$($value['repository'])" }
                    [ordered]@{ Name = [string]$name; Mode = [string]$value['mode']; Target = $display; Ref = [string]$value['ref'] }
                })
            return New-Alm4dResult -Data @{ contexts = @(ConvertTo-Alm4dJsonCompatible -Value $contexts) } -Human @(Format-Alm4dTable -Rows $rows -Properties 'Name', 'Mode', 'Target', 'Ref' -EmptyText 'No contexts saved.')
        }
        'context show' {
            $contexts = Get-Alm4dContexts -StateDir $Context.StateDir
            $name = [string]$Context.Positionals[0]
            $match = $null
            foreach ($key in $contexts.Keys) { if ([string]$key -ieq $name) { $match = $contexts[$key]; break } }
            if ($null -eq $match) { Stop-Alm4d -ExitCode 4 -Code 'context_not_found' -Message "Context '$name' does not exist." }
            return New-Alm4dResult -Data @{ name = $name; context = ConvertTo-Alm4dJsonCompatible -Value $match } -Human @((ConvertTo-Alm4dJsonCompatible -Value $match | ConvertTo-Json -Depth 10) -split "`n")
        }
        'context use' {
            $name = [string]$Context.Positionals[0]
            if ($Context.Global.Context) { Stop-Alm4d -ExitCode 2 -Code 'multiple_targets' -Message 'context use cannot combine a context name with --context.' }
            $descriptor = Get-Alm4dTargetDescriptor -Global $Context.Global -StateDir $Context.StateDir
            $contexts = Get-Alm4dContexts -StateDir $Context.StateDir
            $stored = [ordered]@{ mode = $descriptor.Mode; provider = $descriptor.Provider; path = $descriptor.Path; repository = $descriptor.Repository; owner = $descriptor.Owner; repoName = $descriptor.RepoName; organization = $descriptor.Organization; project = $descriptor.Project; ref = $descriptor.Ref }
            foreach ($key in @($contexts.Keys)) { if ([string]$key -ieq $name) { $contexts.Remove($key) } }
            $contexts[$name] = $stored
            Save-Alm4dContexts -StateDir $Context.StateDir -Contexts $contexts
            return New-Alm4dResult -Data @{ name = $name; context = $stored } -Human @("Saved context '$name'. Use --context $name on later commands.")
        }
        'context remove' {
            $name = [string]$Context.Positionals[0]
            $contexts = Get-Alm4dContexts -StateDir $Context.StateDir
            $key = @($contexts.Keys | Where-Object { [string]$_ -ieq $name } | Select-Object -First 1)
            if ($key.Count -eq 0) { Stop-Alm4d -ExitCode 4 -Code 'context_not_found' -Message "Context '$name' does not exist." }
            $contexts.Remove($key[0])
            Save-Alm4dContexts -StateDir $Context.StateDir -Contexts $contexts
            return New-Alm4dResult -Data @{ name = $name } -Human @("Removed context '$name'.")
        }
    }
    Stop-Alm4d -ExitCode 1 -Code 'unsupported_command' -Message "No session handler exists for '$command'."
}

function Invoke-Alm4dProviderShow {
    param([Parameter(Mandatory)][hashtable]$Context)
    $target = Get-Alm4dTargetForContext -Context $Context
    $data = [ordered]@{ provider = $target.Provider; repository = $target.Repository; owner = $target.Owner; organization = $target.Organization; project = $target.Project; remoteUrl = $target.RemoteUrl }
    return New-Alm4dResult -Data $data -Human @("Provider: $($data.provider)", "Repository: $($data.repository)")
}

function Invoke-Alm4dAuthCommand {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)
    $command = [string]$Context.Command
    $provider = [string](Get-Alm4dOption -Context $Context -Name 'provider' -Default 'github')
    $normalized = if ($provider -ieq 'github') { 'github' } elseif ($provider -in @('azdo', 'AzureDevOps')) { 'azdo' } elseif ($provider -in @('gitlab', 'GitLab')) { 'gitlab' } else { Stop-Alm4d -ExitCode 2 -Code 'invalid_provider' -Message "Provider '$provider' must be github, azdo or gitlab." }
    if ($command -eq 'auth status') {
        $rows = @()
        $ghToken = Get-Alm4dGitHubToken -Optional
        $azToken = Get-Alm4dAzDoToken -Optional
        $glToken = Get-Alm4dGitLabToken -Optional
        $rows += [ordered]@{ Provider = 'github'; Credential = if ($ghToken) { 'available' } else { 'missing' }; Detail = if ($env:GH_TOKEN -or $env:GITHUB_TOKEN) { 'environment token' } elseif ($ghToken) { 'GitHub CLI session' } else { 'run gh auth login' } }
        $rows += [ordered]@{ Provider = 'azdo'; Credential = if ($azToken) { 'available' } else { 'missing' }; Detail = if ($env:AZURE_DEVOPS_EXT_PAT -or $env:AZURE_DEVOPS_TOKEN -or $env:AZDO_TOKEN) { 'environment token' } elseif ($azToken) { 'Azure CLI session' } else { 'run az login or set a PAT' } }
        $rows += [ordered]@{ Provider = 'gitlab'; Credential = if ($glToken) { 'available' } else { 'missing' }; Detail = if ($env:GITLAB_TOKEN -or $env:GL_TOKEN -or $env:GITLAB_PAT -or $env:CI_JOB_TOKEN) { 'environment token' } elseif ($glToken) { 'GitLab CLI session' } else { 'run glab auth login or set GITLAB_TOKEN' } }
        return New-Alm4dResult -Data @{ providers = @($rows) } -Human @(Format-Alm4dTable -Rows $rows -Properties 'Provider', 'Credential', 'Detail')
    }
    if ($command -eq 'auth login') {
        $method = [string](Get-Alm4dOption -Context $Context -Name 'method' -Default 'browser')
        if ($normalized -eq 'github') {
            $ghArgs = @('auth', 'login', '--hostname', 'github.com', '--git-protocol', 'https')
            if ($method -eq 'browser') { $ghArgs += '--web' }
            $result = Invoke-Alm4dProcess -FilePath 'gh' -Arguments $ghArgs
            if ($result.ExitCode -ne 0) { Stop-Alm4d -ExitCode 3 -Code 'auth_failed' -Message "GitHub sign-in did not complete: $(($result.StdErr + $result.StdOut).Trim())" -Hint 'Run gh auth login interactively in a terminal.' }
            return New-Alm4dResult -Data @{ provider = 'github'; method = $method } -Human @('GitHub sign-in complete.')
        }
        if ($normalized -eq 'gitlab') {
            if (Get-Alm4dGitLabToken -Optional) {
                return New-Alm4dResult -Data @{ provider = 'gitlab'; method = 'token' } -Human @('GitLab token is already available from the environment or GitLab CLI.')
            }
            $glabArgs = @('auth', 'login', '--hostname', ([uri](Get-Alm4dGitLabBaseUrl)).Host, '--git-protocol', 'https')
            if ($method -eq 'browser') { $glabArgs += '--web' }
            $result = Invoke-Alm4dProcess -FilePath 'glab' -Arguments $glabArgs
            if ($result.ExitCode -ne 0) { Stop-Alm4d -ExitCode 3 -Code 'auth_failed' -Message "GitLab sign-in did not complete: $(($result.StdErr + $result.StdOut).Trim())" -Hint 'Install GitLab CLI (glab) and run glab auth login, or set GITLAB_TOKEN.' }
            return New-Alm4dResult -Data @{ provider = 'gitlab'; method = $method } -Human @('GitLab sign-in complete.')
        }
        $azArgs = @('login')
        $result = Invoke-Alm4dProcess -FilePath 'az' -Arguments $azArgs
        if ($result.ExitCode -ne 0) { Stop-Alm4d -ExitCode 3 -Code 'auth_failed' -Message "Azure sign-in did not complete: $(($result.StdErr + $result.StdOut).Trim())" -Hint 'Run az login interactively in a terminal.' }
        return New-Alm4dResult -Data @{ provider = 'azdo'; method = $method } -Human @('Azure sign-in complete.')
    }
    if ($command -eq 'auth logout') {
        if ($normalized -eq 'github') {
            $result = Invoke-Alm4dProcess -FilePath 'gh' -Arguments @('auth', 'logout', '--hostname', 'github.com')
            if ($result.ExitCode -ne 0) { Stop-Alm4d -ExitCode 3 -Code 'auth_failed' -Message "GitHub sign-out did not complete: $(($result.StdErr + $result.StdOut).Trim())" }
            return New-Alm4dResult -Data @{ provider = 'github' } -Human @('Signed out of GitHub CLI.')
        }
        if ($normalized -eq 'gitlab') {
            $result = Invoke-Alm4dProcess -FilePath 'glab' -Arguments @('auth', 'logout', '--hostname', ([uri](Get-Alm4dGitLabBaseUrl)).Host)
            if ($result.ExitCode -ne 0) { Stop-Alm4d -ExitCode 3 -Code 'auth_failed' -Message "GitLab sign-out did not complete: $(($result.StdErr + $result.StdOut).Trim())" }
            return New-Alm4dResult -Data @{ provider = 'gitlab' } -Human @('Signed out of GitLab CLI.')
        }
        $result = Invoke-Alm4dProcess -FilePath 'az' -Arguments @('logout')
        if ($result.ExitCode -ne 0) { Stop-Alm4d -ExitCode 3 -Code 'auth_failed' -Message "Azure sign-out did not complete: $(($result.StdErr + $result.StdOut).Trim())" }
        return New-Alm4dResult -Data @{ provider = 'azdo' } -Human @('Signed out of Azure CLI.')
    }
    Stop-Alm4d -ExitCode 1 -Code 'unsupported_command' -Message "No auth handler exists for '$command'."
}

function Invoke-Alm4dDoctor {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)
    $scope = [string](Get-Alm4dOption -Context $Context -Name 'scope' -Default 'all')
    $want = if ($scope -eq 'all') { @('tools', 'auth', 'config', 'provider', 'dataverse') } else { @($scope.Split(',') | ForEach-Object { $_.Trim().ToLowerInvariant() }) }
    $findings = [System.Collections.Generic.List[object]]::new()
    if ('tools' -in $want) {
        # PAC CLI rejects --version as an unknown argument, so ask for help instead
        # and read its version line from the banner.
        foreach ($tool in @(@('pwsh', @('--version')), @('git', @('--version')), @('gh', @('--version')), @('az', @('--version')), @('pac', @('help')))) {
            $result = Invoke-Alm4dProcess -FilePath $tool[0] -Arguments $tool[1] -TimeoutMilliseconds 15000
            $ok = $result.ExitCode -eq 0
            $version = if ($ok) {
                $lines = @(($result.StdOut -split "`r?`n") | Where-Object { $_.Trim() })
                $versionLine = @($lines | Where-Object { $_ -match '^\s*Version:\s*\S+' } | Select-Object -First 1)
                if ($versionLine.Count -gt 0) { ($versionLine[0] -replace '^\s*Version:\s*', '').Trim() } else { [string]$lines[0] }
            }
            else { 'not found' }
            $findings.Add([ordered]@{ Area = 'tools'; Check = [string]$tool[0]; Status = if ($ok) { 'ok' } else { 'missing' }; Detail = [string]$version; Remedy = if ($ok) { '' } else { "Install $($tool[0]) and ensure it is on PATH." } })
        }
    }
    if ('auth' -in $want) {
        $gh = [bool](Get-Alm4dGitHubToken -Optional)
        $az = [bool](Get-Alm4dAzDoToken -Optional)
        $gl = [bool](Get-Alm4dGitLabToken -Optional)
        $findings.Add([ordered]@{ Area = 'auth'; Check = 'github'; Status = if ($gh) { 'ok' } else { 'missing' }; Detail = if ($gh) { 'credential available' } else { 'no GitHub token' }; Remedy = if ($gh) { '' } else { 'Run alm4d auth login --provider github.' } })
        $findings.Add([ordered]@{ Area = 'auth'; Check = 'azdo'; Status = if ($az) { 'ok' } else { 'missing' }; Detail = if ($az) { 'credential available' } else { 'no Azure DevOps token' }; Remedy = if ($az) { '' } else { 'Run alm4d auth login --provider azdo or set AZURE_DEVOPS_EXT_PAT.' } })
        $findings.Add([ordered]@{ Area = 'auth'; Check = 'gitlab'; Status = if ($gl) { 'ok' } else { 'missing' }; Detail = if ($gl) { 'credential available' } else { 'no GitLab token' }; Remedy = if ($gl) { '' } else { 'Run alm4d auth login --provider gitlab or set GITLAB_TOKEN.' } })
    }
    $target = $null
    if (($Context.Global.Local -or $Context.Global.GitHub -or $Context.Global.AzDo -or $Context.Global.GitLab -or $Context.Global.Context) -and ('config' -in $want -or 'provider' -in $want -or 'dataverse' -in $want)) {
        $target = Get-Alm4dTargetForContext -Context $Context
    }
    if ('config' -in $want -and $target) {
        $issues = @(Test-Alm4dConfigData -Config $target.Config)
        if ($issues.Count -eq 0) { $findings.Add([ordered]@{ Area = 'config'; Check = 'alm-config.psd1'; Status = 'ok'; Detail = 'valid configuration'; Remedy = '' }) }
        foreach ($issue in $issues) {
            $findings.Add([ordered]@{ Area = 'config'; Check = [string]$issue.Path; Status = if ($issue.Severity -eq 'error') { 'error' } else { 'warning' }; Detail = [string]$issue.Message; Remedy = 'Run alm4d config explain for this setting.' })
        }
    }
    if ('provider' -in $want -and $target) {
        $ready = if ($target.Provider -eq 'GitHub') { [bool](Get-Alm4dGitHubToken -Optional) } elseif ($target.Provider -eq 'azDO') { [bool](Get-Alm4dAzDoToken -Optional) } elseif ($target.Provider -eq 'GitLab') { [bool](Get-Alm4dGitLabToken -Optional) } else { $false }
        $findings.Add([ordered]@{ Area = 'provider'; Check = 'target'; Status = if ($ready) { 'ok' } else { 'warning' }; Detail = if ($target.Provider) { "$($target.Provider) $($target.Repository)" } else { 'provider not resolved' }; Remedy = if ($ready) { '' } else { 'Save a target with a provider remote or sign in.' } })
    }
    if ('dataverse' -in $want -and $target) {
        $hasPac = (Invoke-Alm4dProcess -FilePath 'pac' -Arguments @('help') -TimeoutMilliseconds 15000).ExitCode -eq 0
        $findings.Add([ordered]@{ Area = 'dataverse'; Check = 'pac'; Status = if ($hasPac) { 'ok' } else { 'warning' }; Detail = if ($hasPac) { 'PAC CLI available' } else { 'PAC CLI not found' }; Remedy = if ($hasPac) { '' } else { 'Install Power Platform CLI to create Dataverse users and roles.' } })
    }
    $errors = @($findings | Where-Object { $_.Status -in @('error', 'missing') })
    $data = [ordered]@{ healthy = ($errors.Count -eq 0); scope = $want; findings = @($findings) }
    return New-Alm4dResult -Status $(if ($data.healthy) { 'healthy' } else { 'findings' }) -Data $data -Human @(Format-Alm4dTable -Rows $findings -Properties 'Area', 'Check', 'Status', 'Detail', 'Remedy' -EmptyText 'No checks selected.')
}

function Invoke-Alm4dStageActionCommand {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)
    $changeSet = Add-Alm4dChangeSetIntent -Context $Context -Kind Action -IntentType $Context.Command -CommandName $Context.Command -Positionals $Context.Positionals -Options $Context.Options
    if ($Context.Global.ChangeSet) {
        return Invoke-Alm4dStageResult -ChangeSet $changeSet -Kind 'action'
    }
    return Complete-Alm4dChangeSetPlan -Context $Context -ChangeSetId ([string]$changeSet['id']) -Apply
}

function Invoke-Alm4dLifecycleCommand {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)
    $command = [string]$Context.Command
    switch ($command) {
        'change-set list' {
            $items = @(Get-Alm4dStateItems -StateDir $Context.StateDir -Kind changeset)
            $rows = @($items | ForEach-Object { [ordered]@{ Name = [string]$_['id']; Kind = [string]$_['kind']; Status = if ($_['status']) { [string]$_['status'] } else { 'open' }; Intents = @($_['intents']).Count; CreatedAt = [string]$_['createdAt'] } })
            return New-Alm4dResult -Data @{ changeSets = @($items) } -Human @(Format-Alm4dTable -Rows $rows -Properties 'Name', 'Kind', 'Status', 'Intents', 'CreatedAt' -EmptyText 'No change sets.')
        }
        'change-set show' {
            $item = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind changeset -Id ([string]$Context.Positionals[0])
            return New-Alm4dResult -Data @{ changeSet = $item } -Human @((ConvertTo-Json -InputObject $item -Depth 30) -split "`n")
        }
        'change-set remove' {
            $id = [string]$Context.Positionals[0]
            $item = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind changeset -Id $id
            foreach ($intent in @($item['intents'])) { if ($intent['payload'] -is [System.Collections.IDictionary] -and $intent['payload'].Contains('secretId')) { Remove-Alm4dSecretValue -StateDir $Context.StateDir -Id ([string]$intent['payload']['secretId']) } }
            Remove-Item -LiteralPath (Get-Alm4dStateFilePath -StateDir $Context.StateDir -Folder 'changesets' -Id $id -Label 'change set') -Force
            return New-Alm4dResult -Data @{ changeSetId = $id } -Human @("Removed change set $id.")
        }
        'change-set plan' {
            $changeSetName = [string]$Context.Positionals[0]
            $plan = Get-Alm4dChangeSetPlan -Context $Context -ChangeSetId $changeSetName
            return New-Alm4dPlanSummaryResult -Plan $plan
        }
        'change-set apply' {
            $changeSetName = [string]$Context.Positionals[0]
            $plan = Get-Alm4dChangeSetPlan -Context $Context -ChangeSetId $changeSetName
            if ([string]$plan['status'] -eq 'blocked') {
                return New-Alm4dBlockedApplyResult -Plan $plan
            }
            $applyResult = Invoke-Alm4dApplyPlan -Context $Context -PlanId ([string]$plan['id']) -Resume:([bool](Get-Alm4dOption -Context $Context -Name 'resume' -Default $false))
            return New-Alm4dAppliedPlanResult -Plan $plan -ApplyResult $applyResult
        }
        'plan list' {
            $items = @(Get-Alm4dStateItems -StateDir $Context.StateDir -Kind plan)
            $rows = @($items | ForEach-Object { [ordered]@{ Id = [string]$_['id']; Status = [string]$_['status']; Kind = [string]$_['kind']; Actions = @($_['actions']).Count; CreatedAt = [string]$_['createdAt'] } })
            return New-Alm4dResult -Data @{ plans = @($items) } -Human @(Format-Alm4dTable -Rows $rows -Properties 'Id', 'Status', 'Kind', 'Actions', 'CreatedAt' -EmptyText 'No plans.')
        }
        'plan show' {
            $plan = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind plan -Id ([string]$Context.Positionals[0])
            return New-Alm4dResult -Status ([string]$plan['status']) -Data @{ plan = $plan } -Human @(Show-Alm4dPlan -Plan $plan)
        }
        'plan diff' {
            $plan = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind plan -Id ([string]$Context.Positionals[0])
            $lines = @(Show-Alm4dPlan -Plan $plan -IncludeDiff)
            return New-Alm4dResult -Data @{ planId = [string]$plan['id']; files = @($plan['files'] | ForEach-Object { @{ path = $_['path']; diff = (Get-Alm4dTextDiff -Old ([string]$_['oldContent']) -New ([string]$_['content']) -Path ([string]$_['path'])) } }) } -Human $lines
        }
        'plan export' {
            $file = [string](Get-Alm4dOption -Context $Context -Name 'file')
            if (-not $file) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'plan export requires --file <path>.' }
            return Send-Alm4dPlanBundle -Context $Context -PlanId ([string]$Context.Positionals[0]) -FilePath $file
        }
        'plan import' {
            $file = [string](Get-Alm4dOption -Context $Context -Name 'file')
            if (-not $file) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'plan import requires --file <path>.' }
            return Receive-Alm4dPlanBundle -Context $Context -FilePath $file
        }
        'apply' {
            return Invoke-Alm4dApplyPlan -Context $Context -PlanId ([string]$Context.Positionals[0]) -Resume:([bool](Get-Alm4dOption -Context $Context -Name 'resume' -Default $false))
        }
        'result list' {
            $items = @(Get-Alm4dStateItems -StateDir $Context.StateDir -Kind result)
            $rows = @($items | ForEach-Object { [ordered]@{ Id = [string]$_['id']; PlanId = [string]$_['planId']; Status = [string]$_['status']; FinishedAt = [string]$_['finishedAt'] } })
            return New-Alm4dResult -Data @{ results = @($items) } -Human @(Format-Alm4dTable -Rows $rows -Properties 'Id', 'PlanId', 'Status', 'FinishedAt' -EmptyText 'No apply results.')
        }
        'result show' {
            $item = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind result -Id ([string]$Context.Positionals[0])
            return New-Alm4dResult -Status ([string]$item['status']) -Data @{ result = $item } -Human @(Show-Alm4dApplyResult -Result $item)
        }
    }
    Stop-Alm4d -ExitCode 1 -Code 'unsupported_command' -Message "No lifecycle handler exists for '$command'."
}

function Initialize-Alm4dCommandRegistry {
    $script:Alm4dCommands.Clear()
    Register-Alm4dCommand -Command 'version' -Summary 'Show CLI, core and schema versions.' -Handler { param($c) Invoke-Alm4dSessionCommand -Context $c } -Kind 'Session' -Target $false
    Register-Alm4dCommand -Command 'version status' -Summary 'Show the target version profile, floating-ref status and pin choices.' -Handler { param($c) Invoke-Alm4dVersionStatusCommand -Context $c } -Kind 'Read' -Capability 'core'
    Register-Alm4dCommand -Command 'setup' -Summary 'Open guided setup for the selected application repository.' -Handler { param($setupContext) Invoke-Alm4dSetupCommand -Context $setupContext } -Kind 'Action' -Options @{ console = 'Switch'; 'apply-config' = 'Switch'; preview = 'Switch'; 'keep-floating' = 'Switch'; 'pin-to' = 'String'; 'upgrade-to' = 'String' } -Mutating $true
    Register-Alm4dCommand -Command 'help' -Summary 'Show help for commands and groups.' -Handler { param($helpContext) Invoke-Alm4dHelpOutput -Tokens @($helpContext.Positionals) } -Kind 'Session' -MinPositionals 0 -MaxPositionals 10 -Target $false
    Register-Alm4dCommand -Command 'schema' -Summary 'Return the machine-readable command catalog.' -Handler { param($c) Invoke-Alm4dSessionCommand -Context $c } -Kind 'Session' -Target $false
    Register-Alm4dCommand -Command 'completion' -Summary 'Generate shell completion.' -Handler { param($c) Invoke-Alm4dSessionCommand -Context $c } -Kind 'Session' -MinPositionals 1 -MaxPositionals 1 -Target $false
    Register-Alm4dCommand -Command 'target show' -Summary 'Show the resolved target.' -Handler { param($c) Invoke-Alm4dSessionCommand -Context $c } -Kind 'Session'
    Register-Alm4dCommand -Command 'context list' -Summary 'List saved targets.' -Handler { param($c) Invoke-Alm4dSessionCommand -Context $c } -Kind 'Session' -Target $false
    Register-Alm4dCommand -Command 'context show' -Summary 'Show a saved target.' -Handler { param($c) Invoke-Alm4dSessionCommand -Context $c } -Kind 'Session' -MinPositionals 1 -MaxPositionals 1 -Target $false
    Register-Alm4dCommand -Command 'context use' -Summary 'Save a target under a name.' -Handler { param($c) Invoke-Alm4dSessionCommand -Context $c } -Kind 'Session' -MinPositionals 1 -MaxPositionals 1
    Register-Alm4dCommand -Command 'context remove' -Summary 'Remove a saved target.' -Handler { param($c) Invoke-Alm4dSessionCommand -Context $c } -Kind 'Session' -MinPositionals 1 -MaxPositionals 1 -Target $false
    Register-Alm4dCommand -Command 'auth status' -Summary 'Show available provider sessions.' -Handler { param($c) Invoke-Alm4dAuthCommand -Context $c } -Kind 'Session' -Target $false
    Register-Alm4dCommand -Command 'auth login' -Summary 'Sign in to a provider CLI.' -Handler { param($c) Invoke-Alm4dAuthCommand -Context $c } -Kind 'Session' -Options @{ provider = 'String'; method = 'String' } -Target $false
    Register-Alm4dCommand -Command 'auth logout' -Summary 'Sign out of a provider CLI.' -Handler { param($c) Invoke-Alm4dAuthCommand -Context $c } -Kind 'Session' -Options @{ provider = 'String' } -Target $false
    Register-Alm4dCommand -Command 'doctor' -Summary 'Check tools, authentication and configuration.' -Handler { param($c) Invoke-Alm4dDoctor -Context $c } -Kind 'Read' -Options @{ scope = 'String' } -Target $false
    Register-Alm4dCommand -Command 'provider show' -Summary 'Show the resolved provider and repository.' -Handler { param($c) Invoke-Alm4dProviderShow -Context $c } -Kind 'Read'

    $readCommands = @(
        @('repo show', 'Show application repository details.', 0, 0), @('shared show', 'Show the configured shared workflow source.', 0, 0),
        @('shared upstream releases', 'List published upstream GitHub releases for the shared repository.', 0, 0),
        @('publication show', 'Show publication and promotion settings.', 0, 0), @('cloud show', 'Show the configured Microsoft cloud.', 0, 0),
        @('dataverse-requirement show', 'Show whether every Power Platform environment includes Dataverse.', 0, 0),
        @('static-analysis show', 'Show effective static analysis check settings.', 0, 0),
        @('config show', 'Show alm-config.psd1 values.', 0, 0), @('config validate', 'Validate the configuration.', 0, 0),
        @('config diff', 'Show uncommitted configuration changes.', 0, 0), @('config explain', 'Explain one configuration key.', 1, 1),
        @('config ownership', 'Classify configured and unknown keys.', 0, 1),
        @('warning list', 'List configured configuration warning suppressions.', 0, 0),
        @('warning show', 'Show configuration warning suppressions for one warning ID.', 1, 1),
        @('warning error list', 'List configuration warning IDs promoted to errors.', 0, 0),
        @('branch list', 'List configured branches.', 0, 0), @('branch show', 'Show one branch.', 1, 1),
        @('environment list', 'List configured environments.', 0, 0), @('environment show', 'Show one environment.', 1, 1),
        @('solution list', 'List solutions in order.', 0, 0), @('solution show', 'Show one solution.', 1, 1),
        @('solution mapping list', 'List mappings for a solution.', 1, 1), @('solution mapping show', 'Show a solution mapping.', 1, 2),
        @('solution-check show', 'Show Solution Checker settings.', 0, 0), @('d365-app list', 'List Dynamics 365 apps.', 0, 0), @('d365-app show', 'Show a Dynamics 365 app.', 1, 1),
        @('cmr list', 'List CMR apps.', 0, 0), @('cmr show', 'Show a CMR app entry.', 1, 1),
        @('classic-pages list', 'List classic Power Pages sites.', 0, 0), @('classic-pages show', 'Show a classic Power Pages site.', 1, 1),
        @('data list', 'List data entries.', 0, 0), @('data show', 'Show a data entry.', 1, 1), @('asset list', 'List deployment assets.', 0, 0), @('asset show', 'Show a deployment asset.', 1, 1),
        @('hook list', 'List hooks.', 0, 0), @('hook show', 'Show a hook stage.', 1, 1), @('sharepoint list', 'List SharePoint PnP sets.', 0, 0), @('sharepoint show', 'Show a SharePoint PnP set.', 1, 1),
        @('fabric list', 'List Power BI and Fabric workspaces.', 0, 0), @('fabric show', 'Show a Power BI and Fabric workspace.', 1, 1),
        @('data parallel show', 'Show declarative data job parallelism.', 0, 0),
        @('solution code-site list', 'List code sites for a solution.', 1, 1), @('solution code-site show', 'Show a code site for a solution.', 2, 2),
        @('deployment-order show', 'Show deployment phases, aliases and hook slots.', 0, 0), @('deployment-order plan', 'Show the resolved deployment order and waits.', 0, 0),
        @('playwright show', 'Show Playwright UI test settings.', 0, 0), @('playwright account list', 'List Playwright account slots and their provider variables.', 0, 0),
        @('infrastructure-module list', 'List infrastructure modules.', 0, 0), @('infrastructure-module show', 'Show an infrastructure module.', 1, 1),
        @('runner show', 'Show job runner settings.', 0, 0), @('tuning show', 'Show build, export and deployment tuning.', 0, 0),
        @('workaround show', 'Show build workaround settings.', 0, 0),
        @('value-source show', 'Show environment variable and secret source settings.', 0, 0),
        @('deployment show', 'Show deployment strategy settings.', 0, 0), @('assurance show', 'Show deployment assurance settings.', 0, 0), @('runtime list', 'Show runtime dependency versions.', 0, 0), @('runtime show', 'Show runtime dependency versions.', 0, 0),
        @('identity list', 'List identities from Microsoft Entra.', 0, 0), @('identity show', 'Show an identity.', 1, 1)
    )
    foreach ($entry in $readCommands) {
        $options = @{}
        if ($entry[0] -eq 'config show') { $options['effective'] = 'Switch' }
        if ($entry[0] -eq 'warning list') { $options['id'] = 'String'; $options['scope'] = 'String' }
        if ($entry[0] -eq 'warning show') { $options['scope'] = 'String' }
        if ($entry[0] -eq 'branch show' -or $entry[0] -eq 'environment show') { $options['branch'] = 'String' }
        if ($entry[0] -eq 'shared upstream releases') { $options['upstream-github'] = 'String' }
        $handler = if ($entry[0] -eq 'shared upstream releases') { { param($c) Invoke-Alm4dSharedUpstreamRead -Context $c } } else { { param($c) Invoke-Alm4dConfigRead -Context $c } }
        Register-Alm4dCommand -Command $entry[0] -Summary $entry[1] -Handler $handler -Kind 'Read' -Options $options -MinPositionals ([int]$entry[2]) -MaxPositionals ([int]$entry[3])
    }
    Register-Alm4dCommand -Command 'value list' -Summary 'List provider values for an environment.' -Handler { param($c) Invoke-Alm4dConfigRead -Context $c } -Kind 'Read' -Options @{ environment = 'String' } -RequiresAuth $true

    $mutating = @(
        @('version pin', 'Pin the shared ALM4Dataverse version to a release tag or commit SHA.', @{}, 1, 1),
        @('cloud set', 'Set the Microsoft cloud.', @{}, 1, 1),
        @('dataverse-requirement set', 'Set whether every Power Platform environment includes Dataverse.', @{}, 1, 1),
        @('publication set', 'Record publication preferences for planning.', @{ mode = 'String'; 'target-branch' = 'String'; 'branch-name-prefix' = 'String' }, 0, 0),
        @('branch add', 'Add a branch mapping.', @{ dev = 'String'; environment = 'StringArray'; 'scheduled-analysis' = 'StringArray'; 'build-environment' = 'String'; 'build-validation' = 'Bool'; baseline = 'String' }, 1, 1),
        @('branch set', 'Update a branch mapping.', @{ dev = 'String'; environment = 'StringArray'; 'scheduled-analysis' = 'StringArray'; 'build-environment' = 'String'; 'build-validation' = 'Bool'; baseline = 'String' }, 1, 1),
        @('branch remove', 'Remove a branch mapping.', @{}, 1, 1),
        @('environment add', 'Add a deployment environment to a branch.', @{ branch = 'String'; order = 'Int'; dataverse = 'String' }, 1, 1),
        @('environment set', 'Update an environment setting.', @{ branch = 'String'; 'compare-schedule' = 'Bool'; 'approval-mode' = 'String'; reviewer = 'StringArray' }, 1, 1),
        @('environment remove', 'Remove a deployment environment.', @{ branch = 'String' }, 1, 1),
        @('identity add', 'Create or register an application identity.', @{ auth = 'String'; 'app-id' = 'String'; tenant = 'String' }, 1, 1),
        @('identity set', 'Update an identity.', @{ auth = 'String'; 'app-id' = 'String'; tenant = 'String' }, 1, 1),
        @('identity bind', 'Bind an identity to an environment.', @{ environment = 'String'; 'service-account' = 'String'; 'service-account-business-unit' = 'String' }, 1, 1),
        @('identity remove', 'Remove an identity.', @{}, 1, 1),
        @('identity secret rotate', 'Rotate an application client secret.', @{ environment = 'String' }, 1, 1),
        @('value set', 'Set a provider variable or secret.', @{ environment = 'String'; value = 'String'; secret = 'Switch'; 'secret-file' = 'String'; 'secret-stdin' = 'Switch' }, 1, 1),
        @('value unset', 'Remove a provider variable or secret.', @{ environment = 'String' }, 1, 1),
        @('solution add', 'Add a solution to process.', @{ folder = 'String'; unmanaged = 'Bool'; 'unmanaged-cleanup' = 'String'; 'service-account-key' = 'String'; 'publish-method' = 'String'; check = 'Bool'; 'code-app' = 'StringArray'; 'code-site' = 'StringArray' }, 1, 1),
        @('solution set', 'Update a solution.', @{ folder = 'String'; unmanaged = 'Bool'; 'unmanaged-cleanup' = 'String'; 'service-account-key' = 'String'; 'publish-method' = 'String'; check = 'Bool'; 'code-app' = 'StringArray'; 'code-site' = 'StringArray' }, 1, 1),
        @('solution remove', 'Remove a solution.', @{}, 1, 1),
        @('solution move', 'Move a solution in dependency order.', @{ before = 'String'; after = 'String'; index = 'Int' }, 1, 1),
        @('solution mapping add', 'Add a component mapping to a solution.', @{ type = 'String'; source = 'String'; destination = 'String'; 'build-executable' = 'String'; 'build-name' = 'String'; 'build-arguments' = 'StringArray'; 'build-working-directory' = 'String'; 'build-parallel' = 'Bool' }, 1, 1),
        @('solution mapping set', 'Update a component mapping.', @{ source = 'String'; destination = 'String'; type = 'String'; 'build-executable' = 'String'; 'build-name' = 'String'; 'build-arguments' = 'StringArray'; 'build-working-directory' = 'String'; 'build-parallel' = 'Bool' }, 1, 1),
        @('solution mapping remove', 'Remove a component mapping.', @{ source = 'String' }, 1, 1),
        @('solution code-site add', 'Add a code site to a solution.', @{ 'depends-on' = 'StringArray' }, 2, 2),
        @('solution code-site set', 'Update a code site dependency.', @{ 'depends-on' = 'StringArray' }, 2, 2),
        @('solution code-site remove', 'Remove a code site from a solution.', @{}, 2, 2),
        @('solution-check set', 'Update Solution Checker settings.', @{ enabled = 'Bool'; geo = 'String'; 'fail-threshold' = 'String'; 'rule-set' = 'String'; 'max-parallel' = 'Int'; 'excluded-file' = 'StringArray' }, 0, 0),
        @('d365-app add', 'Add a Dynamics 365 app requirement.', @{ 'minimum-version' = 'String' }, 1, 1),
        @('d365-app set', 'Update a Dynamics 365 app requirement.', @{ 'minimum-version' = 'String' }, 1, 1),
        @('d365-app remove', 'Remove a Dynamics 365 app requirement.', @{}, 1, 1),
        @('classic-pages add', 'Add a classic Power Pages site.', @{ path = 'String'; 'website-id' = 'String'; 'model-version' = 'String'; 'depends-on' = 'StringArray' }, 1, 1),
        @('classic-pages set', 'Update a classic Power Pages site.', @{ path = 'String'; 'website-id' = 'String'; 'model-version' = 'String'; 'depends-on' = 'StringArray' }, 1, 1),
        @('classic-pages remove', 'Remove a classic Power Pages site.', @{}, 1, 1),
        @('cmr add', 'Add a CMR app entry.', @{ 'source-name-pattern' = 'String'; 'display-name' = 'String'; 'deployment-mode' = 'String'; 'connection-reference-overrides-json' = 'String'; 'app-settings-json' = 'String'; 'role-assignments-json' = 'String'; 'configuration-file' = 'StringArray'; 'depends-on' = 'StringArray' }, 1, 1),
        @('cmr set', 'Update a CMR app entry.', @{ 'source-name-pattern' = 'String'; 'display-name' = 'String'; 'deployment-mode' = 'String'; 'connection-reference-overrides-json' = 'String'; 'app-settings-json' = 'String'; 'role-assignments-json' = 'String'; 'configuration-file' = 'StringArray'; 'depends-on' = 'StringArray' }, 1, 1),
        @('cmr remove', 'Remove a CMR app entry.', @{}, 1, 1),
        @('data convert-cmt', 'Convert a Configuration Migration Tool schema into data entries.', @{}, 1, 1),
        @('data parallel set', 'Set the maximum concurrent declarative data jobs.', @{ 'max-parallel' = 'Int' }, 0, 0),
        @('data add', 'Add a configuration data entry.', @{ table = 'String'; path = 'String'; 'fetch-xml' = 'String'; 'depends-on' = 'StringArray'; columns = 'StringArray'; 'exclude-columns' = 'StringArray'; upsert = 'Bool'; 'create-only' = 'Bool'; 'no-update' = 'Bool'; 'no-create' = 'Bool'; 'active-only' = 'Bool'; top = 'Int'; 'order-by' = 'String' }, 1, 1),
        @('data set', 'Update a configuration data entry.', @{ table = 'String'; path = 'String'; 'fetch-xml' = 'String'; 'depends-on' = 'StringArray'; columns = 'StringArray'; 'exclude-columns' = 'StringArray'; upsert = 'Bool'; 'create-only' = 'Bool'; 'no-update' = 'Bool'; 'no-create' = 'Bool'; 'active-only' = 'Bool'; top = 'Int'; 'order-by' = 'String' }, 1, 1),
        @('data remove', 'Remove a configuration data entry.', @{}, 1, 1),
        @('asset add', 'Add a deployment asset path.', @{}, 1, 1), @('asset remove', 'Remove a deployment asset path.', @{}, 1, 1),
        @('hook set', 'Set scripts for a hook stage or add a named hook entry.', @{ path = 'StringArray'; name = 'String'; 'depends-on' = 'StringArray' }, 1, 1), @('hook remove', 'Remove hooks for a stage or one named entry.', @{ name = 'String' }, 1, 1),
        @('sharepoint add', 'Add a SharePoint PnP template set.', @{ path = 'String'; 'site-url-env' = 'String'; export = 'Bool'; 'depends-on' = 'StringArray' }, 1, 1),
        @('sharepoint set', 'Update a SharePoint PnP template set.', @{ path = 'String'; 'site-url-env' = 'String'; export = 'Bool'; 'depends-on' = 'StringArray' }, 1, 1),
        @('sharepoint remove', 'Remove a SharePoint PnP template set.', @{}, 1, 1),
        @('fabric add', 'Add a Power BI and Fabric workspace.', @{ path = 'String'; 'workspace-id-env' = 'String'; 'item-types' = 'StringArray'; 'parameter-file' = 'String'; unpublish = 'Bool' }, 1, 1),
        @('fabric set', 'Update a Power BI and Fabric workspace.', @{ path = 'String'; 'workspace-id-env' = 'String'; 'item-types' = 'StringArray'; 'parameter-file' = 'String'; unpublish = 'Bool' }, 1, 1),
        @('fabric remove', 'Remove a Power BI and Fabric workspace.', @{}, 1, 1),
        @('playwright set', 'Set Playwright UI test configuration.', @{ enabled = 'Bool'; path = 'String'; 'run-on' = 'StringArray'; 'fail-operation' = 'Bool'; 'timeout-minutes' = 'Int'; 'account-authentication' = 'String'; 'environment-mode' = 'String'; environments = 'StringArray'; 'excluded-environments' = 'StringArray'; 'dev-workflow' = 'Bool' }, 0, 0),
        @('playwright account add', 'Add a Playwright account slot.', @{}, 1, 1),
        @('playwright account remove', 'Remove a Playwright account slot.', @{}, 1, 1),
        @('infrastructure-module add', 'Add a Bicep or Terraform module.', @{ type = 'String'; 'scope-type' = 'String'; 'subscription-id' = 'String'; 'resource-group' = 'String'; 'parameters-json' = 'String'; 'depends-on' = 'StringArray' }, 1, 1),
        @('infrastructure-module set', 'Update an infrastructure module.', @{ type = 'String'; 'scope-type' = 'String'; 'subscription-id' = 'String'; 'resource-group' = 'String'; 'parameters-json' = 'String'; 'depends-on' = 'StringArray' }, 1, 1),
        @('infrastructure-module remove', 'Remove an infrastructure module.', @{}, 1, 1),
        @('setting set', 'Set an organization or Power Platform setting.', @{ phase = 'String'; value = 'String' }, 1, 1),
        @('setting unset', 'Remove an organization or Power Platform setting.', @{ phase = 'String' }, 1, 1),
        @('runner set', 'Set job runner configuration.', @{ provider = 'String'; scope = 'String'; 'runs-on' = 'StringArray'; 'vm-image' = 'String'; pool = 'String'; demands = 'StringArray'; 'container-image' = 'String'; tags = 'StringArray'; image = 'String' }, 0, 0),
        @('tuning set', 'Set build, export, versioning or timeout tuning.', @{ 'version-default' = 'String'; 'branch-version' = 'StringArray'; 'export-parallel' = 'Bool'; 'export-max-parallel' = 'Int'; 'build-parallel' = 'Bool'; 'build-max-parallel' = 'Int'; 'version-collision-guard' = 'Bool'; 'use-package-deployer' = 'Bool'; 'import-timeout' = 'Int'; baseline = 'String' }, 0, 0),
        @('workaround set', 'Set build workaround settings.', @{ 'agent-file-attachment-paths' = 'Bool' }, 0, 0),
        @('static-analysis set', 'Set static analysis check settings and exclusions.', @{ npm = 'Bool'; dotnet = 'Bool'; exclude = 'StringArray'; 'clear-exclude' = 'Switch'; reset = 'Switch' }, 0, 0),
        @('runtime set', 'Set a runtime dependency version.', @{ kind = 'String'; name = 'String'; version = 'String' }, 0, 0),
        @('runtime remove', 'Remove a runtime dependency override.', @{ kind = 'String'; name = 'String' }, 0, 0),
        @('deployment set', 'Set deployment strategy and credential storage.', @{ promotion = 'String'; 'use-environments' = 'Bool'; 'use-repository-variable-prefix' = 'Bool'; 'immutable-subject' = 'Bool'; 'use-extension' = 'Bool'; 'gitlab-promotion' = 'String'; 'gitlab-protected-environments' = 'Bool' }, 0, 0),
        @('assurance set', 'Set deployment assurance settings.', @{ preflight = 'Bool'; verification = 'Bool'; 'backup-environment' = 'StringArray'; 'clear-backup-environments' = 'Switch' }, 0, 0),
        @('value-source set', 'Set environment variable and secret sources.', @{ environment = 'String'; 'variables-mode' = 'String'; 'variables-path' = 'String'; 'variables-branch' = 'String'; 'secrets-mode' = 'String'; 'key-vault' = 'String'; 'convention-enabled' = 'Bool'; 'convention-template' = 'String'; 'unprefixed-fallback' = 'Bool'; 'secret-mapping' = 'StringArray' }, 0, 0),
        @('value-source remove', 'Remove environment value source settings or an environment override.', @{ environment = 'String' }, 0, 0),
        @('warning add', 'Add a configuration warning suppression.', @{ scope = 'String'; reason = 'String' }, 1, 1),
        @('warning set', 'Update the justification for a configuration warning suppression.', @{ scope = 'String'; reason = 'String' }, 1, 1),
        @('warning remove', 'Remove a configuration warning suppression.', @{ scope = 'String' }, 1, 1),
        @('warning error add', 'Promote a configuration warning to an error.', @{}, 1, 1),
        @('warning error remove', 'Stop promoting a configuration warning to an error.', @{}, 1, 1),
        @('shared source set', 'Set the shared workflow repository and ref.', @{}, 0, 0)
    )
    foreach ($entry in $mutating) {
        Register-Alm4dCommand -Command $entry[0] -Summary $entry[1] -Handler { param($c) Invoke-Alm4dStageConfigCommand -Context $c } -Kind 'Configuration' -Options $entry[2] -MinPositionals ([int]$entry[3]) -MaxPositionals ([int]$entry[4]) -Mutating $true
    }

    Register-Alm4dCommand -Command 'repo create' -Summary 'Plan creation of a provider repository.' -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -Options @{ visibility = 'String'; initialize = 'Bool' } -Mutating $true
    Register-Alm4dCommand -Command 'repo initialize' -Summary 'Plan seeding an empty application repository.' -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -Mutating $true
    Register-Alm4dCommand -Command 'provider project create' -Summary 'Plan creation of an Azure DevOps project.' -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -Options @{ process = 'String'; visibility = 'String' } -MinPositionals 1 -MaxPositionals 1 -Mutating $true
    foreach ($scaffold in @(
            @('scaffold playwright', 'Create a starter Playwright UI test project.', @{}),
            @('scaffold plugin', 'Create a Dataverse plug-in package or assembly starter project.', @{ kind = 'String'; author = 'String'; 'skip-signing' = 'Bool' }),
            @('scaffold web-resource', 'Create a static or Vite-bundled web resource starter project.', @{ name = 'String'; kind = 'String'; template = 'String' }),
            @('scaffold code-app', 'Create a Power Apps Code App starter project.', @{ 'display-name' = 'String'; 'environment-id' = 'String'; description = 'String' }),
            @('scaffold code-site', 'Create a Power Pages code site starter project.', @{ 'site-name' = 'String'; template = 'String' }),
            @('scaffold module', 'Create a Bicep or Terraform infrastructure module starter.', @{ type = 'String'; 'scope-type' = 'String'; name = 'String' }),
            @('scaffold sharepoint', 'Create a SharePoint PnP template set starter.', @{ name = 'String' }),
            @('scaffold fabric', 'Create a Power BI and Fabric workspace starter.', @{ name = 'String' }),
            @('scaffold hook', 'Create a deployment hook script starter.', @{ stage = 'String' })
        )) {
        Register-Alm4dCommand -Command $scaffold[0] -Summary $scaffold[1] -Handler { param($c) Invoke-Alm4dScaffoldCommand -Context $c } -Kind 'Action' -Options $scaffold[2] -MinPositionals 1 -MaxPositionals 1 -Mutating $true
    }
    Register-Alm4dCommand -Command 'provider extension ensure' -Summary 'Plan installation of an Azure DevOps extension.' -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -Options @{ organization = 'String'; extension = 'String'; publisher = 'String' } -Mutating $true
    Register-Alm4dCommand -Command 'shared create' -Summary 'Plan and apply creation of a shared repository copy from upstream.' -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -Options @{ visibility = 'String'; branch = 'String'; 'upstream-github' = 'String'; 'upstream-ref' = 'String' } -Mutating $true -RequiresAuth $true
    Register-Alm4dCommand -Command 'shared update' -Summary 'Plan and apply a fast-forward update of the shared repository from upstream.' -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -Options @{ strategy = 'String'; backup = 'Bool'; 'upstream-github' = 'String'; 'upstream-ref' = 'String' } -Mutating $true -RequiresAuth $true
    Register-Alm4dCommand -Command 'shared history backup' -Summary 'Plan a backup of shared repository history.' -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -Options @{ branch = 'String' } -Mutating $true -RequiresAuth $true

    foreach ($operation in @('generate', 'export', 'build', 'compare', 'deploy')) {
        $options = @{ branch = 'String' }
        if ($operation -in @('compare', 'deploy')) { $options['environment'] = 'String' }
        if ($operation -eq 'deploy') { $options['build'] = 'String' }
        Register-Alm4dCommand -Command "$operation request" -Summary "Plan a $($operation.ToUpperInvariant()) operation." -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -Options $options -Mutating $true
    }

    Register-Alm4dCommand -Command 'run list' -Summary 'List provider runs.' -Handler { param($c) Invoke-Alm4dOperationsRead -Context $c } -Kind 'Read' -Options @{ branch = 'String'; status = 'String' } -RequiresAuth $true
    Register-Alm4dCommand -Command 'run show' -Summary 'Show a provider run.' -Handler { param($c) Invoke-Alm4dOperationsRead -Context $c } -Kind 'Read' -MinPositionals 1 -MaxPositionals 1 -RequiresAuth $true
    Register-Alm4dCommand -Command 'run watch' -Summary 'Show the current state of a provider run.' -Handler { param($c) Invoke-Alm4dOperationsRead -Context $c } -Kind 'Read' -Options @{ follow = 'Switch' } -MinPositionals 1 -MaxPositionals 1 -RequiresAuth $true
    Register-Alm4dCommand -Command 'run logs' -Summary 'Read provider run logs.' -Handler { param($c) Invoke-Alm4dOperationsRead -Context $c } -Kind 'Read' -Options @{ job = 'String'; follow = 'Switch' } -MinPositionals 1 -MaxPositionals 1 -RequiresAuth $true
    Register-Alm4dCommand -Command 'run cancel' -Summary 'Plan cancellation of a provider run.' -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -MinPositionals 1 -MaxPositionals 1 -Mutating $true
    Register-Alm4dCommand -Command 'approval list' -Summary 'List pending deployment approvals.' -Handler { param($c) Invoke-Alm4dOperationsRead -Context $c } -Kind 'Read' -Options @{ pending = 'Switch' } -RequiresAuth $true
    Register-Alm4dCommand -Command 'approval show' -Summary 'Show a pending deployment approval.' -Handler { param($c) Invoke-Alm4dOperationsRead -Context $c } -Kind 'Read' -MinPositionals 1 -MaxPositionals 1 -RequiresAuth $true
    Register-Alm4dCommand -Command 'approval approve' -Summary 'Plan approval of a pending deployment.' -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -MinPositionals 1 -MaxPositionals 1 -Mutating $true
    Register-Alm4dCommand -Command 'approval reject' -Summary 'Plan rejection of a pending deployment.' -Handler { param($c) Invoke-Alm4dStageActionCommand -Context $c } -Kind 'Action' -Options @{ reason = 'String' } -MinPositionals 1 -MaxPositionals 1 -Mutating $true
    Register-Alm4dCommand -Command 'dashboard' -Summary 'Open the project dashboard for the selected target.' -Handler { param($dashboardContext) $dashboardContext.Command = 'dashboard open'; Invoke-Alm4dOperationsRead -Context $dashboardContext } -Kind 'Read' -Options @{ console = 'Switch' } -RequiresAuth $true
    Register-Alm4dCommand -Command 'dashboard open' -Summary 'Open the project dashboard in a separate PowerShell process.' -Handler { param($c) Invoke-Alm4dOperationsRead -Context $c } -Kind 'Read' -Options @{ console = 'Switch' } -RequiresAuth $true
    Register-Alm4dCommand -Command 'dashboard snapshot' -Summary 'Return the current project dashboard state.' -Handler { param($c) Invoke-Alm4dOperationsRead -Context $c } -Kind 'Read' -Options @{ branch = 'String' } -RequiresAuth $true

    Register-Alm4dCommand -Command 'change-set list' -Summary 'List staged change sets.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -Target $false
    Register-Alm4dCommand -Command 'change-set show' -Summary 'Show a staged change set.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -MinPositionals 1 -MaxPositionals 1 -Target $false
    Register-Alm4dCommand -Command 'change-set plan' -Summary 'Compute or reuse the reviewable plan for a change set.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -MinPositionals 1 -MaxPositionals 1 -Target $false
    Register-Alm4dCommand -Command 'change-set apply' -Summary 'Apply the plan for a change set, computing one when needed.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -Options @{ resume = 'Switch' } -MinPositionals 1 -MaxPositionals 1 -Target $false -Mutating $true
    Register-Alm4dCommand -Command 'change-set remove' -Summary 'Discard a staged change set.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -MinPositionals 1 -MaxPositionals 1 -Target $false
    Register-Alm4dCommand -Command 'plan list' -Summary 'List plans.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -Target $false
    Register-Alm4dCommand -Command 'plan show' -Summary 'Show a plan.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -MinPositionals 1 -MaxPositionals 1 -Target $false
    Register-Alm4dCommand -Command 'plan diff' -Summary 'Show a plan with file diffs.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -MinPositionals 1 -MaxPositionals 1 -Target $false
    Register-Alm4dCommand -Command 'plan export' -Summary 'Write a portable plan bundle.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -Options @{ file = 'String' } -MinPositionals 1 -MaxPositionals 1 -Target $false
    Register-Alm4dCommand -Command 'plan import' -Summary 'Import a portable plan bundle.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -Options @{ file = 'String' } -Target $false
    Register-Alm4dCommand -Command 'apply' -Summary 'Execute an immutable plan.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -Options @{ resume = 'Switch' } -MinPositionals 1 -MaxPositionals 1 -Target $false -Mutating $true
    Register-Alm4dCommand -Command 'result list' -Summary 'List apply results.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -Target $false
    Register-Alm4dCommand -Command 'result show' -Summary 'Show an apply result.' -Handler { param($c) Invoke-Alm4dLifecycleCommand -Context $c } -Kind 'Lifecycle' -MinPositionals 1 -MaxPositionals 1 -Target $false
}

function Invoke-Alm4dHelpOutput {
    param([string[]]$Tokens)
    $tokensWithoutOptions = @($Tokens | Where-Object { -not ([string]$_).StartsWith('-') })
    $found = Find-Alm4dCommand -Tokens $tokensWithoutOptions
    if ($found.Spec) { return Get-Alm4dHelpLines -Spec $found.Spec }
    $group = if ($tokensWithoutOptions.Count -gt 0) { [string]$tokensWithoutOptions[0] } else { '' }
    return Get-Alm4dHelpLines -Group $group
}

function ConvertTo-Alm4dErrorEnvelope {
    param([string]$Command, [string]$Code, [string]$Message, [string]$Hint, [int]$ExitCode, [object]$Details = $null, [string]$OutputFormat = 'human')
    $retryable = $Code -notin @('plan_stale', 'confirmation_required', 'confirmation_declined', 'partial_apply', 'outcome_unconfirmed', 'shared_update_diverged', 'shared_update_unconfirmed', 'shared_repository_exists', 'shared_repository_unconfirmed', 'shared_create_unconfirmed')
    $errors = @([ordered]@{ code = $Code; message = $Message; hint = $Hint; retryable = $retryable; details = $Details })
    $envelope = [ordered]@{ schemaVersion = $script:Alm4dOutputSchemaVersion; command = $Command; status = 'failed'; exitCode = $ExitCode; data = $null; warnings = @(); errors = $errors }
    $lines = if ($OutputFormat -eq 'human') { @("Error: $Message") + $(if ($Hint) { @("Hint: $Hint") } else { @() }) } else { @(($envelope | ConvertTo-Json -Depth 30 -Compress)) }
    return [pscustomobject]@{ ExitCode = $ExitCode; Output = @($lines); Envelope = $envelope }
}

function Invoke-Alm4dCli {
    <#
    .SYNOPSIS
        Runs one alm4d command and returns its output and exit code.
    .DESCRIPTION
        This is the module entry point used by the launchers and tests. It does not
        terminate the host process; it returns an object with ExitCode, Output and
        the structured Envelope.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$Arguments = @(),
        [string]$StateDir = ''
    )
    if ($script:Alm4dCommands.Count -eq 0) { Initialize-Alm4dCommandRegistry }
    $parsed = $null
    $commandName = ''
    $outputFormat = 'human'
    $versionWarnings = @()
    try {
        $parsed = ConvertFrom-Alm4dGlobalArguments -Arguments $Arguments
        $global = $parsed.Global
        $outputFormat = [string]$global.Output
        $resolvedStateDir = Get-Alm4dStateDirectory -Explicit $(if ($StateDir) { $StateDir } else { [string]$global.StateDir })
        Initialize-Alm4dStateDirectory -StateDir $resolvedStateDir

        if ($global.Help -or @($parsed.Remaining).Count -eq 0 -or $parsed.Remaining[0] -ieq 'help') {
            $isHelpCommand = $parsed.Remaining.Count -gt 0 -and $parsed.Remaining[0] -ieq 'help'
            $tokens = if ($isHelpCommand) { @($parsed.Remaining | Select-Object -Skip 1) } else { @($parsed.Remaining) }
            $lines = if ($isHelpCommand -or $global.Help -or @($tokens).Count -gt 0) {
                @(Invoke-Alm4dHelpOutput -Tokens $tokens)
            }
            else {
                @(Get-Alm4dDefaultHelpLines)
            }
            $result = New-Alm4dResult -Status 'succeeded' -Data @{ help = @($lines) } -Human $lines
            $commandName = if ($isHelpCommand -or $global.Help -or @($tokens).Count -gt 0) { 'help' } else { 'default-help' }
        }
        else {
            $found = Find-Alm4dCommand -Tokens @($parsed.Remaining)
            if ($null -eq $found.Spec) {
                $unknown = [string]$parsed.Remaining[0]
                $suggestion = @($script:Alm4dCommands | ForEach-Object { @($_['Command']) -join ' ' } | Where-Object { $_ -like "$unknown*" } | Select-Object -First 3) -join ', '
                Stop-Alm4d -ExitCode 2 -Code 'unknown_command' -Message "Unknown command '$unknown'." -Hint $(if ($suggestion) { "Did you mean: ${suggestion}?" } else { "Run 'alm4d help' to list commands." })
            }
            $spec = $found.Spec
            $commandName = ConvertTo-Alm4dCommandName -Spec $spec
            $tokens = @($parsed.Remaining | Select-Object -Skip $found.Consumed)
            $commandArgs = ConvertFrom-Alm4dCommandArguments -Spec $spec -Tokens $tokens
            $context = @{
                Command = $commandName; CommandPath = @($spec['Command']); Spec = $spec
                Positionals = @($commandArgs.Positionals); Options = $commandArgs.Options
                Global = $global; StateDir = $resolvedStateDir; OutputFormat = $outputFormat
            }
            $skipVersionGating = $commandName -in @('repo create', 'provider project create', 'provider extension ensure', 'repo initialize', 'shared create') -or $commandName.StartsWith('scaffold ', [System.StringComparison]::OrdinalIgnoreCase)
            $hasResolvableConfig = $false
            if ([bool]$spec['Target'] -and $spec['Kind'] -notin @('Session', 'Lifecycle') -and -not $skipVersionGating) {
                $target = Get-Alm4dTargetForContext -Context $context
                $hasResolvableConfig = Test-Path -LiteralPath $target.ConfigPath -PathType Leaf
            }
            if ([bool]$spec['Target'] -and $spec['Kind'] -notin @('Session', 'Lifecycle') -and -not $skipVersionGating -and $hasResolvableConfig) {
                $versionState = Get-Alm4dVersionState -Target $target
                $versionWarnings = @($versionState.Warnings)
                $capability = [string]$spec['Capability']
                $allowUnsupported = $commandName -in @('setup', 'version status', 'version pin', 'doctor', 'repo show', 'provider show', 'config show', 'config validate', 'config explain', 'config ownership', 'config diff', 'target show')
                if (-not $versionState.Supported -and -not $allowUnsupported -and ([bool]$spec['Mutating'] -or $capability -ne 'core')) {
                    Stop-Alm4d -ExitCode 4 -Code 'version_profile_unsupported' -Message "The configured ALM4Dataverse version '$($versionState.Ref)' is not supported by this tool for '$commandName'." -Hint $(if (Test-AlmNewerReleaseRef -Ref ([string]$versionState.Ref)) { Get-AlmUnsupportedVersionMessage -Ref ([string]$versionState.Ref) } else { 'Check supported versions with alm4d version status, then upgrade or pin to a supported release.' }) -Details @{ ref = $versionState.Ref; supportedProfiles = @(Get-AlmSupportedVersionProfiles | ForEach-Object { $_.Label }) }
                }
                if ($versionState.Supported -and -not (Test-AlmVersionProfileCapability -ProfileId $versionState.ProfileId -Capability $capability)) {
                    Stop-Alm4d -ExitCode 4 -Code 'feature_unsupported' -Message "Feature '$capability' required by '$commandName' is not supported by ALM4Dataverse $($versionState.Label) (configured as '$($versionState.Ref)')." -Hint 'Upgrade the ALM4Dataverse version to use this feature or choose a command compatible with this version.' -Details @{ feature = $capability; profile = $versionState.ProfileId; label = $versionState.Label; ref = $versionState.Ref; capabilities = @($versionState.Capabilities) }
                }
            }
            $result = & $spec['Handler'] $context
        }
    }
    catch {
        $exception = $_.Exception
        if ($exception -is [Alm4dCliException]) {
            $failure = ConvertTo-Alm4dErrorEnvelope -Command $commandName -Code $exception.Code -Message $exception.Message -Hint $exception.Hint -ExitCode $exception.ExitCode -Details $exception.Details -OutputFormat $outputFormat
        }
        else {
            $failure = ConvertTo-Alm4dErrorEnvelope -Command $commandName -Code 'unexpected_error' -Message $exception.Message -Hint 'Run with --verbose or inspect the error details.' -ExitCode 1 -Details @{ type = $exception.GetType().FullName } -OutputFormat $outputFormat
        }
        Remove-Alm4dEphemeralPaths
        return [pscustomobject]@{ ExitCode = $failure.ExitCode; Output = @($failure.Output); Envelope = $failure.Envelope }
    }
    finally {
        Remove-Alm4dEphemeralPaths
    }

    if ($null -eq $result) { $result = New-Alm4dResult }
    if (@($versionWarnings).Count -gt 0) {
        $result.Warnings = @($result.Warnings) + @($versionWarnings)
    }
    $envelope = [ordered]@{
        schemaVersion = $script:Alm4dOutputSchemaVersion; command = $commandName; status = [string]$result.Status
        exitCode = [int]$result.ExitCode; data = $result.Data; warnings = @($result.Warnings); errors = @($result.Errors)
    }
    $lines = [System.Collections.Generic.List[string]]::new()
    if ($outputFormat -eq 'human') {
        foreach ($line in @($result.Human)) { if ($null -ne $line) { $lines.Add([string]$line) } }
        foreach ($warning in @($result.Warnings)) { if ($warning) { $lines.Add("Warning: $warning") } }
    }
    elseif ($outputFormat -eq 'json') {
        $lines.Add(($envelope | ConvertTo-Json -Depth 60))
    }
    else {
        if ($result.Data -is [System.Collections.IDictionary] -and $result.Data.Contains('actions')) {
            foreach ($action in @($result.Data['actions'])) {
                $lines.Add(([ordered]@{ schemaVersion = $script:Alm4dOutputSchemaVersion; event = 'action'; command = $commandName; action = $action } | ConvertTo-Json -Depth 20 -Compress))
            }
        }
        $lines.Add(($envelope | ConvertTo-Json -Depth 60 -Compress))
    }
    return [pscustomobject]@{ ExitCode = [int]$result.ExitCode; Output = @($lines); Envelope = $envelope }
}

Initialize-Alm4dCommandRegistry
