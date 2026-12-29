function Get-Alm4dGitHubToken {
    [CmdletBinding()]
    param([switch]$Optional)
    foreach ($name in @('GH_TOKEN', 'GITHUB_TOKEN')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim() }
    }
    $gh = Invoke-Alm4dProcess -FilePath 'gh' -Arguments @('auth', 'token')
    if ($gh.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($gh.StdOut)) { return $gh.StdOut.Trim() }
    if ($Optional) { return $null }
    Stop-Alm4d -ExitCode 3 -Code 'auth_required' -Message 'A GitHub token is required.' -Hint 'Run alm4d auth login --provider github, or set GH_TOKEN or GITHUB_TOKEN.'
}

function Get-Alm4dAzDoToken {
    [CmdletBinding()]
    param([switch]$Optional)
    foreach ($name in @('AZURE_DEVOPS_EXT_PAT', 'AZURE_DEVOPS_TOKEN', 'AZDO_TOKEN')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim() }
    }
    $az = Invoke-Alm4dProcess -FilePath 'az' -Arguments @('account', 'get-access-token', '--resource', '499b84ac-1321-427f-aa17-267ca6975798', '--query', 'accessToken', '-o', 'tsv')
    if ($az.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($az.StdOut)) { return $az.StdOut.Trim() }
    if ($Optional) { return $null }
    Stop-Alm4d -ExitCode 3 -Code 'auth_required' -Message 'An Azure DevOps token is required.' -Hint 'Run alm4d auth login --provider azdo, or set AZURE_DEVOPS_EXT_PAT.'
}

function Get-Alm4dGitLabToken {
    [CmdletBinding()]
    param([switch]$Optional)
    foreach ($name in @('GITLAB_TOKEN', 'GL_TOKEN', 'GITLAB_PAT', 'CI_JOB_TOKEN')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim() }
    }
    $glab = Invoke-Alm4dProcess -FilePath 'glab' -Arguments @('auth', 'status', '--hostname', ([uri](Get-Alm4dGitLabBaseUrl)).Host, '--show-token')
    if ($glab.ExitCode -eq 0) {
        $statusLines = @(([string]$glab.StdOut -split '\r?\n') + ([string]$glab.StdErr -split '\r?\n'))
        $tokenLine = $statusLines | Where-Object { $_ -match '(?i)\bToken\b' -and $_ -match ':' } | Select-Object -First 1
        if ($tokenLine) {
            $candidate = $tokenLine.Substring($tokenLine.LastIndexOf(':') + 1).Trim()
            if (-not [string]::IsNullOrWhiteSpace($candidate) -and $candidate -notmatch '\s') { return $candidate }
        }
    }
    if ($Optional) { return $null }
    Stop-Alm4d -ExitCode 3 -Code 'auth_required' -Message 'A GitLab token is required.' -Hint 'Run alm4d auth login --provider gitlab, or set GITLAB_TOKEN or GL_TOKEN.'
}

function Get-Alm4dGitLabProjectVariableList {
    <#
    .SYNOPSIS
        Lists every variable in one GitLab project across API pages.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][string]$ProjectEndpoint)

    $variables = [System.Collections.Generic.List[object]]::new()
    for ($page = 1; $page -le 100; $page++) {
        $response = @(Invoke-Alm4dGitLabApi -Path "$ProjectEndpoint/variables?per_page=100&page=$page")
        foreach ($variable in $response) { $variables.Add($variable) }
        if ($response.Count -lt 100) { break }
    }
    return @($variables.ToArray())
}

function Test-Alm4dGitLabVariableMaskable {
    <#
    .SYNOPSIS
        Reports whether a GitLab project variable value meets masking rules.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowEmptyString()][string]$Value = '',
        [Parameter(Mandatory)][string]$Name,
        [Parameter()][AllowEmptyCollection()][string[]]$ExistingNames = @()
    )

    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    if ($Value -notmatch '^[^\s]{8,}$') { return $false }
    if ($Value -cmatch '[\x00-\x1F\x7F]') { return $false }
    if ($Value -ceq $Name) { return $false }
    foreach ($existingName in @($ExistingNames)) {
        if (-not [string]::IsNullOrWhiteSpace($existingName) -and $Value -ceq $existingName) { return $false }
    }
    if ($Value -cmatch '^(CI|GITLAB)(_[A-Z0-9]+)+$') { return $false }
    return $true
}

function Invoke-Alm4dGitLabApi {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Returns parsed JSON objects or raw text depending on RawText; the return shape varies with the request.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$Method = 'GET',
        [object]$Body = $null,
        [switch]$Optional,
        [switch]$RawText
    )
    $token = Get-Alm4dGitLabToken
    $headers = @{ Accept = 'application/json' }
    $ciJobToken = [Environment]::GetEnvironmentVariable('CI_JOB_TOKEN')
    if (-not [string]::IsNullOrWhiteSpace($ciJobToken) -and $token -ceq $ciJobToken.Trim()) {
        $headers['JOB-TOKEN'] = $token
    }
    else {
        $headers['Authorization'] = "Bearer $token"
    }
    $uri = "$(Get-Alm4dGitLabBaseUrl)/api/v4/$($Path.TrimStart('/'))"
    if ($RawText) {
        try {
            $response = Invoke-RestMethod -Uri $uri -Method $Method -Headers $headers -ErrorAction Stop
            return [string]$response
        }
        catch {
            $code = 0
            try { if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode } } catch { Write-Verbose "Could not inspect the GitLab HTTP status: $($_.Exception.Message)" }
            if ($Optional -and $code -in @(404, 409)) { return $null }
            Stop-Alm4d -ExitCode (Get-Alm4dApiErrorExitCode -ErrorRecord $_) -Code 'provider_api_failed' -Message "$Method $uri failed: $($_.Exception.Message)" -Details @{ statusCode = $code; uri = $uri }
        }
    }
    return Invoke-Alm4dHttpJson -Uri $uri -Method $Method -Headers $headers -Body $Body -Optional:$Optional
}

function Get-Alm4dGitLabProjectPath {
    param([Parameter(Mandatory)][hashtable]$Target)
    $repository = [string]$Target.Repository
    if (-not $repository -and $Target.Owner -and $Target.RepoName) { $repository = "$($Target.Owner)/$($Target.RepoName)" }
    if (-not $repository) { $repository = [string](Get-Alm4dMapValue -Map $Target.Config -Key 'repository') }
    return $repository.Trim().Trim('/')
}

function Get-Alm4dGitLabProjectEndpoint {
    param([Parameter(Mandatory)][hashtable]$Target)
    $project = Get-Alm4dGitLabProjectPath -Target $Target
    if (-not $project) { Stop-Alm4d -ExitCode 3 -Code 'provider_target_unresolved' -Message 'The GitLab project could not be resolved for this target.' -Hint 'Add a GitLab origin remote, pass --gitlab group/project, or save a context.' }
    return "projects/$([uri]::EscapeDataString($project))"
}

function Get-Alm4dGraphToken {
    [CmdletBinding()]
    param([switch]$Optional)
    $az = Invoke-Alm4dProcess -FilePath 'az' -Arguments @('account', 'get-access-token', '--resource', 'https://graph.microsoft.com', '--query', 'accessToken', '-o', 'tsv')
    if ($az.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($az.StdOut)) { return $az.StdOut.Trim() }
    if ($Optional) { return $null }
    Stop-Alm4d -ExitCode 3 -Code 'auth_required' -Message 'A Microsoft Graph token is required.' -Hint 'Sign in with alm4d auth login --provider azdo (Azure CLI) and retry.'
}

function Invoke-Alm4dScaffoldCommand {
    <#
    .SYNOPSIS
        Creates a starter source project in a local repository target.
    .DESCRIPTION
        Shares the setup scaffold implementations so CLI and guided setup produce the
        same files, analyzer configuration, tests and dependency update coverage. Only
        local targets are accepted because remote targets resolve to ephemeral snapshots
        that cannot publish new source files.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)

    if ($Context.Global.ChangeSet -or (Test-Alm4dOption -Context $Context -Name 'change-set')) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_option' -Message 'scaffold commands write directly to the local checkout and do not support change sets.' -Hint 'Remove --change-set and run the scaffold command directly.'
    }
    $descriptor = Get-Alm4dTargetDescriptor -Global $Context.Global -StateDir $Context.StateDir
    if ([string]$descriptor['Mode'] -ne 'Local') {
        Stop-Alm4d -ExitCode 2 -Code 'local_target_required' -Message 'scaffold commands require a local repository target.' -Hint 'Pass --local <path> and commit and publish the generated files with your normal Git workflow.'
    }
    $root = [string]$descriptor['Path']
    $kind = (@($Context.Command -split ' ') | Select-Object -Last 1)
    $projectPath = if (@($Context.Positionals).Count -gt 0) { [string]$Context.Positionals[0] } else { '' }
    if ([string]::IsNullOrWhiteSpace($projectPath)) {
        Stop-Alm4d -ExitCode 2 -Code 'missing_argument' -Message "scaffold $kind requires a repository-relative path."
    }
    $defaultLeaf = Split-Path -Leaf ($projectPath.Trim().TrimEnd('/', '\'))
    try {
        $result = switch ($kind) {
            'playwright' {
                New-SetupPlaywrightScaffold -RepositoryRoot $root -Configuration @{ path = $projectPath }
            }
            'plugin' {
                New-SetupPluginSourceScaffold -RepositoryRoot $root -ProjectPath $projectPath -Kind ([string](Get-Alm4dOption -Context $Context -Name 'kind' -Default 'package')) -Author ([string](Get-Alm4dOption -Context $Context -Name 'author' -Default 'ALM4Dataverse')) -SkipSigning:([bool](Get-Alm4dOption -Context $Context -Name 'skip-signing' -Default $false))
            }
            'web-resource' {
                $name = [string](Get-Alm4dOption -Context $Context -Name 'name' -Default $defaultLeaf)
                New-SetupWebResourceScaffold -RepositoryRoot $root -ProjectPath $projectPath -Name $name -Kind ([string](Get-Alm4dOption -Context $Context -Name 'kind' -Default 'bundled')) -Template ([string](Get-Alm4dOption -Context $Context -Name 'template' -Default 'vanilla-ts'))
            }
            'code-app' {
                $displayName = [string](Get-Alm4dOption -Context $Context -Name 'display-name' -Default $defaultLeaf)
                New-SetupCodeAppScaffold -RepositoryRoot $root -ProjectPath $projectPath -DisplayName $displayName -EnvironmentId ([string](Get-Alm4dOption -Context $Context -Name 'environment-id' -Default '')) -Description ([string](Get-Alm4dOption -Context $Context -Name 'description' -Default ''))
            }
            'code-site' {
                $siteName = [string](Get-Alm4dOption -Context $Context -Name 'site-name' -Default $defaultLeaf)
                New-SetupCodeSiteScaffold -RepositoryRoot $root -ProjectPath $projectPath -SiteName $siteName -Template ([string](Get-Alm4dOption -Context $Context -Name 'template' -Default 'react-ts'))
            }
            'module' {
                New-SetupModuleSourceScaffold -RepositoryRoot $root -ProjectPath $projectPath -Type ([string](Get-Alm4dOption -Context $Context -Name 'type' -Default 'bicep')) -ScopeType ([string](Get-Alm4dOption -Context $Context -Name 'scope-type' -Default 'resourceGroup')) -Name ([string](Get-Alm4dOption -Context $Context -Name 'name' -Default ''))
            }
            'sharepoint' {
                $name = [string](Get-Alm4dOption -Context $Context -Name 'name' -Default $defaultLeaf)
                New-SetupSharePointTemplateScaffold -RepositoryRoot $root -ProjectPath $projectPath -Name $name
            }
            'fabric' {
                $name = [string](Get-Alm4dOption -Context $Context -Name 'name' -Default $defaultLeaf)
                New-SetupFabricWorkspaceScaffold -RepositoryRoot $root -ProjectPath $projectPath -Name $name
            }
            'hook' {
                $stage = [string](Get-Alm4dOption -Context $Context -Name 'stage' -Default '')
                if ([string]::IsNullOrWhiteSpace($stage)) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'scaffold hook requires --stage.' }
                New-SetupHookScriptScaffold -RepositoryRoot $root -ScriptPath $projectPath -Stage $stage
            }
            default { Stop-Alm4d -ExitCode 1 -Code 'unsupported_command' -Message "No scaffold handler exists for '$kind'." }
        }
    }
    catch {
        if ($_.Exception -is [Alm4dCliException]) { throw }
        Stop-Alm4d -ExitCode 2 -Code 'scaffold_failed' -Message $_.Exception.Message -Hint 'Check the path, required tools and existing files, then retry.'
    }
    $created = @(Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'Created')
    $skipped = @(Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'Skipped')
    $warnings = @(Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'Warnings')
    $resolvedProjectPath = [string](Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'ProjectPath')
    if ([string]::IsNullOrWhiteSpace($resolvedProjectPath)) { $resolvedProjectPath = $projectPath }
    $data = [ordered]@{
        kind                   = [string]$kind
        projectPath            = $resolvedProjectPath
        created                = @($created)
        skipped                = @($skipped)
        warnings               = @($warnings)
        mapping                = Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'Mapping'
        module                 = Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'Module'
        codeSitePath           = Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'CodeSitePath'
        hook                   = Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'Hook'
        sharePointSet          = Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'SharePointSet'
        fabricWorkspace        = Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'FabricWorkspace'
        dependencyUpdateConfig = Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'DependencyUpdateConfig'
    }
    $human = @("Created $($created.Count) starter file(s) for '$kind' under '$resolvedProjectPath'.")
    return New-Alm4dResult -Data $data -Human $human -Warnings $warnings
}

function Get-Alm4dApiErrorExitCode {
    param([object]$ErrorRecord)
    $status = 0
    try {
        if ($ErrorRecord.Exception.Response -and $ErrorRecord.Exception.Response.StatusCode) {
            $status = [int]$ErrorRecord.Exception.Response.StatusCode
        }
    }
    catch { Write-Verbose "Could not inspect the provider HTTP status: $($_.Exception.Message)" }
    if ($status -in @(401, 403)) { return 3 }
    if ($status -eq 404 -or $status -eq 409) { return 4 }
    return 1
}

function Invoke-Alm4dHttpJson {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Uri,
        [string]$Method = 'GET',
        [Parameter(Mandatory)][hashtable]$Headers,
        [object]$Body = $null,
        [switch]$Optional
    )
    $parameters = @{ Uri = $Uri; Method = $Method; Headers = $Headers; ErrorAction = 'Stop' }
    if ($null -ne $Body) {
        $parameters['Body'] = ConvertTo-Json -InputObject $Body -Depth 30 -Compress
        $parameters['ContentType'] = 'application/json'
    }
    try {
        $response = Invoke-RestMethod @parameters
        if ($null -eq $response) { return $null }
        # Normalize provider responses to hashtables so map-shaped values (variable
        # definitions, workflow inputs, pull-request links) have consistent key access.
        return (ConvertTo-Json -InputObject $response -Depth 60 | ConvertFrom-Json -AsHashtable -Depth 60)
    }
    catch {
        $code = 0
        try { if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode } } catch { Write-Verbose "Could not inspect the provider HTTP status: $($_.Exception.Message)" }
        if ($Optional -and $code -in @(404, 409)) { return $null }
        Stop-Alm4d -ExitCode (Get-Alm4dApiErrorExitCode -ErrorRecord $_) -Code 'provider_api_failed' -Message "$Method $Uri failed: $($_.Exception.Message)" -Details @{ statusCode = $code; uri = $Uri }
    }
}

function Invoke-Alm4dGitHubApi {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Endpoint,
        [string]$Method = 'GET',
        [object]$Body = $null,
        [switch]$Optional
    )
    $token = Get-Alm4dGitHubToken
    $headers = @{
        Authorization = "Bearer $token"; Accept = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'; 'User-Agent' = 'alm4d'
    }
    $uri = "https://api.github.com/$($Endpoint.TrimStart('/'))"
    return Invoke-Alm4dHttpJson -Uri $uri -Method $Method -Headers $headers -Body $Body -Optional:$Optional
}

function Invoke-Alm4dAzDoApi {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [string]$Project = '',
        [Parameter(Mandatory)][string]$Path,
        [string]$Method = 'GET',
        [object]$Body = $null,
        [switch]$Optional,
        [switch]$OrganizationLevel
    )
    $token = Get-Alm4dAzDoToken
    $headers = @{ Authorization = 'Basic ' + [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes(":$token")); Accept = 'application/json' }
    $prefix = if ($OrganizationLevel -or -not $Project) { "https://dev.azure.com/$([uri]::EscapeDataString($Organization))/_apis" } else { "https://dev.azure.com/$([uri]::EscapeDataString($Organization))/$([uri]::EscapeDataString($Project))/_apis" }
    $uri = if ($Path.StartsWith('http')) { $Path } else { "$prefix/$($Path.TrimStart('/'))" }
    return Invoke-Alm4dHttpJson -Uri $uri -Method $Method -Headers $headers -Body $Body -Optional:$Optional
}

function Invoke-Alm4dGraphApi {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [string]$Method = 'GET', [object]$Body = $null, [switch]$Optional)
    $token = Get-Alm4dGraphToken
    return Invoke-Alm4dHttpJson -Uri "https://graph.microsoft.com/v1.0/$($Path.TrimStart('/'))" -Method $Method -Headers @{ Authorization = "Bearer $token"; Accept = 'application/json' } -Body $Body -Optional:$Optional
}

function New-Alm4dPullRequest {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Called only while applying a reviewed plan with an explicit publication action.')]
    param(
        [Parameter(Mandatory)][hashtable]$Plan,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Publication,
        [Parameter(Mandatory)][string]$BranchName
    )
    $title = "Apply ALM4Dataverse plan $($Plan['id'])"
    $body = "Generated by alm4d from plan $($Plan['id']). Review the configuration and generated files before merging."
    $provider = [string]$Plan['target']['provider']
    if ($provider -eq 'GitHub') {
        $repo = [string]$Plan['target']['repository']
        if (-not $repo) { $repo = "$($Plan['target']['owner'])/$($Plan['target']['repoName'])" }
        $response = Invoke-Alm4dGitHubApi -Endpoint "repos/$repo/pulls" -Method 'POST' -Body @{ title = $title; head = $BranchName; base = [string]$Publication['targetBranch']; body = $body }
        return [pscustomobject]@{ Url = [string]$response.html_url; Number = [int]$response.number; Title = $title }
    }
    if ($provider -eq 'azDO') {
        $org = [string]$Plan['target']['organization']; $project = [string]$Plan['target']['project']; $repoName = [string]$Plan['target']['repoName']
        $response = Invoke-Alm4dAzDoApi -Organization $org -Project $project -Path "git/repositories/$([uri]::EscapeDataString($repoName))/pullrequests?api-version=7.1" -Method 'POST' -Body @{ sourceRefName = "refs/heads/$BranchName"; targetRefName = "refs/heads/$($Publication['targetBranch'])"; title = $title; description = $body }
        $url = if ($response._links.web.href) { [string]$response._links.web.href } else { '' }
        return [pscustomobject]@{ Url = $url; Number = [int]$response.pullRequestId; Title = $title }
    }
    if ($provider -eq 'GitLab') {
        $project = [string]$Plan['target']['repository']
        if (-not $project) { $project = "$($Plan['target']['owner'])/$($Plan['target']['repoName'])" }
        $response = Invoke-Alm4dGitLabApi -Path "projects/$([uri]::EscapeDataString($project))/merge_requests" -Method 'POST' -Body @{ source_branch = $BranchName; target_branch = [string]$Publication['targetBranch']; title = $title; description = $body }
        return [pscustomobject]@{ Url = [string]$response.web_url; Number = [int]$response.iid; Title = $title }
    }
    return $null
}

function Invoke-Alm4dProviderQuery {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][hashtable]$Target, [Parameter(Mandatory)][System.Collections.IDictionary]$Query)
    $kind = [string]$Query['Kind']
    if ($kind -eq 'identity') {
        $response = Invoke-Alm4dGraphApi -Path 'applications?$select=id,appId,displayName&$top=999'
        $rows = @(foreach ($app in @($response.value)) {
                [ordered]@{ Name = [string]$app.displayName; Auth = ''; AppId = [string]$app.appId; Tenant = ''; ObjectId = [string]$app.id }
            })
        $name = [string]$Query['Name']
        if ($name) { $rows = @($rows | Where-Object { $_.Name -ieq $name }); if ($rows.Count -eq 0) { Stop-Alm4d -ExitCode 4 -Code 'identity_not_found' -Message "Identity '$name' was not found in Microsoft Entra." }; return @{ identity = $rows[0]; identities = $rows } }
        return @{ identities = $rows }
    }
    if ($kind -eq 'value') {
        $environment = [string]$Query['Environment']
        if (-not $environment) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'value list requires --environment.' }
        if ($Target.Provider -eq 'GitHub') {
            $repo = if ($Target.Repository) { $Target.Repository } else { [string](Get-Alm4dMapValue -Map $Target.Config -Key 'repository') }
            $variables = Invoke-Alm4dGitHubApi -Endpoint "repos/$repo/environments/$([uri]::EscapeDataString($environment))/variables" -Optional
            $secrets = Invoke-Alm4dGitHubApi -Endpoint "repos/$repo/environments/$([uri]::EscapeDataString($environment))/secrets" -Optional
            $rows = @()
            foreach ($variable in @(if ($variables) { $variables.variables })) { $rows += [ordered]@{ Name = [string]$variable.name; Kind = 'variable'; Value = [string]$variable.value } }
            foreach ($secret in @(if ($secrets) { $secrets.secrets })) { $rows += [ordered]@{ Name = [string]$secret.name; Kind = 'secret'; Value = '(hidden)' } }
            return @{ environment = $environment; values = @($rows) }
        }
        if ($Target.Provider -eq 'azDO') {
            $groupName = "Environment-$environment"
            $response = Invoke-Alm4dAzDoApi -Organization $Target.Organization -Project $Target.Project -Path "distributedtask/variablegroups?groupName=$([uri]::EscapeDataString($groupName))&api-version=7.1"
            $rows = @()
            foreach ($group in @($response.value)) {
                if ($group.variables) {
                    foreach ($variableName in @($group.variables.Keys)) {
                        $variable = $group.variables[$variableName]
                        $isSecret = [bool](Get-Alm4dMapValue -Map $variable -Key 'isSecret' -Default $false)
                        $rows += [ordered]@{ Name = [string]$variableName; Kind = if ($isSecret) { 'secret' } else { 'variable' }; Value = if ($isSecret) { '(hidden)' } else { [string](Get-Alm4dMapValue -Map $variable -Key 'value') } }
                    }
                }
            }
            return @{ environment = $environment; values = @($rows) }
        }
        if ($Target.Provider -eq 'GitLab') {
            $projectEndpoint = Get-Alm4dGitLabProjectEndpoint -Target $Target
            $variables = @(Get-Alm4dGitLabProjectVariableList -ProjectEndpoint $projectEndpoint)
            $rows = @()
            foreach ($variable in @($variables)) {
                $scope = [string](Get-Alm4dMapValue -Map $variable -Key 'environment_scope' -Default '*')
                if ($scope -ne '*' -and $scope -ine $environment) { continue }
                $isMasked = [bool](Get-Alm4dMapValue -Map $variable -Key 'masked' -Default $false)
                $rows += [ordered]@{ Name = [string](Get-Alm4dMapValue -Map $variable -Key 'key'); Kind = if ($isMasked) { 'secret' } else { 'variable' }; Value = if ($isMasked) { '(hidden)' } else { [string](Get-Alm4dMapValue -Map $variable -Key 'value') } }
            }
            return @{ environment = $environment; values = @($rows) }
        }
        Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'Values can only be listed for a configured GitHub, Azure DevOps or GitLab target.'
    }
    Stop-Alm4d -ExitCode 2 -Code 'unsupported_query' -Message "Unsupported provider query '$kind'."
}

function Set-Alm4dAzDoVariableGroupValue {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Provider writes are invoked only by the apply engine after plan review and confirmation.')]
    param(
        [Parameter(Mandatory)][hashtable]$Target,
        [Parameter(Mandatory)][string]$Environment,
        [Parameter(Mandatory)][string]$Name,
        [string]$Value = '',
        [bool]$Secret = $false,
        [switch]$Remove
    )
    $groupName = "Environment-$Environment"
    $response = Invoke-Alm4dAzDoApi -Organization $Target.Organization -Project $Target.Project -Path "distributedtask/variablegroups?groupName=$([uri]::EscapeDataString($groupName))&api-version=7.1"
    $group = @(Get-Alm4dMapValue -Map $response -Key 'value' -Default @()) | Select-Object -First 1
    if ($group) {
        $lookupId = [string](Get-Alm4dMapValue -Map $group -Key 'id')
        if ($lookupId) {
            # The filtered list omits project references; fetch the full group so an
            # update can preserve references and secret metadata.
            $detailedGroup = Invoke-Alm4dAzDoApi -Organization $Target.Organization -Project $Target.Project -Path "distributedtask/variablegroups/$($lookupId)?api-version=7.1" -Optional
            if ($detailedGroup) { $group = $detailedGroup }
        }
    }
    $variables = @{}
    $groupVariables = Get-Alm4dMapValue -Map $group -Key 'variables' -Default @{}
    if ($groupVariables -is [System.Collections.IDictionary]) {
        foreach ($key in @($groupVariables.Keys)) { $variables[$key] = $groupVariables[$key] }
    }
    if ($Remove) {
        foreach ($key in @($variables.Keys | Where-Object { [string]$_ -ieq $Name })) { $variables.Remove($key) }
    }
    else {
        $variables[$Name] = @{ value = $Value; isSecret = $Secret }
    }
    # Azure DevOps variable group APIs expect the Vsts type and a project
    # reference; Vss causes a server error on create and update.
    $body = @{ name = $groupName; type = 'Vsts'; variables = $variables }
    $references = if ($group) { Get-Alm4dMapValue -Map $group -Key 'variableGroupProjectReferences' -Default $null } else { $null }
    if (-not $references) {
        $project = Invoke-Alm4dAzDoApi -Organization $Target.Organization -Project $Target.Project -Path "projects/$([uri]::EscapeDataString($Target.Project))?api-version=7.1" -OrganizationLevel -Optional
        $projectId = [string](Get-Alm4dMapValue -Map $project -Key 'id' -Default '')
        if ($projectId) {
            $references = @(@{ name = $groupName; projectReference = @{ id = $projectId } })
        }
    }
    if ($references) { $body['variableGroupProjectReferences'] = @($references) }
    if ($group) {
        $groupId = [string](Get-Alm4dMapValue -Map $group -Key 'id')
        $body['id'] = $groupId
        $description = [string](Get-Alm4dMapValue -Map $group -Key 'description' -Default '')
        if ($description) { $body['description'] = $description }
        $null = Invoke-Alm4dAzDoApi -Organization $Target.Organization -Project $Target.Project -Path "distributedtask/variablegroups/$($groupId)?api-version=7.1" -Method 'PUT' -Body $body
    }
    else {
        $null = Invoke-Alm4dAzDoApi -Organization $Target.Organization -Project $Target.Project -Path 'distributedtask/variablegroups?api-version=7.1' -Method 'POST' -Body $body
    }
}

function Set-Alm4dProviderValue {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Provider writes are invoked only by the apply engine after plan review and confirmation.')]
    param(
        [Parameter(Mandatory)][hashtable]$Target,
        [Parameter(Mandatory)][string]$Environment,
        [Parameter(Mandatory)][string]$Name,
        [string]$Value = '',
        [bool]$Secret = $false,
        [switch]$Remove
    )
    if ($Target.Provider -eq 'GitHub') {
        $repo = if ($Target.Repository) { $Target.Repository } else { "$($Target.Owner)/$($Target.RepoName)" }
        $escapedEnvironment = [uri]::EscapeDataString($Environment)
        if ($Secret) {
            if ($Remove) {
                $null = Invoke-Alm4dGitHubApi -Endpoint "repos/$repo/environments/$escapedEnvironment/secrets/$([uri]::EscapeDataString($Name))" -Method 'DELETE' -Optional
                return
            }
            $gh = Invoke-Alm4dProcess -FilePath 'gh' -Arguments @('secret', 'set', $Name, '--repo', $repo, '--env', $Environment) -InputText ($Value + "`n")
            if ($gh.ExitCode -ne 0) { Stop-Alm4d -ExitCode 3 -Code 'provider_api_failed' -Message "Could not set GitHub secret '$Name': $(($gh.StdErr + $gh.StdOut).Trim())" -Hint 'Install GitHub CLI and sign in with workflow scope.' }
            return
        }
        $base = "repos/$repo/environments/$escapedEnvironment/variables"
        $escapedName = [uri]::EscapeDataString($Name)
        if ($Remove) {
            $null = Invoke-Alm4dGitHubApi -Endpoint "$base/$escapedName" -Method 'DELETE' -Optional
        }
        else {
            # GitHub PATCH returns 204 with no body, which is indistinguishable from
            # the not-found fallback, so check existence before choosing PATCH or POST.
            $existing = Invoke-Alm4dGitHubApi -Endpoint "$base/$escapedName" -Optional
            if ($null -eq $existing) {
                $null = Invoke-Alm4dGitHubApi -Endpoint $base -Method 'POST' -Body @{ name = $Name; value = $Value }
            }
            else {
                $null = Invoke-Alm4dGitHubApi -Endpoint "$base/$escapedName" -Method 'PATCH' -Body @{ name = $Name; value = $Value }
            }
        }
        return
    }
    if ($Target.Provider -eq 'azDO') {
        Set-Alm4dAzDoVariableGroupValue -Target $Target -Environment $Environment -Name $Name -Value $Value -Secret $Secret -Remove:$Remove
        return
    }
    if ($Target.Provider -eq 'GitLab') {
        $projectEndpoint = Get-Alm4dGitLabProjectEndpoint -Target $Target
        $scope = if ([string]::IsNullOrWhiteSpace($Environment)) { '*' } else { $Environment }
        $variables = @(Get-Alm4dGitLabProjectVariableList -ProjectEndpoint $projectEndpoint)
        $existing = @($variables | Where-Object {
                [string](Get-Alm4dMapValue -Map $_ -Key 'key') -ieq $Name -and
                [string](Get-Alm4dMapValue -Map $_ -Key 'environment_scope' -Default '*') -ieq $scope
            }) | Select-Object -First 1
        $escapedName = [uri]::EscapeDataString($Name)
        $escapedScope = [uri]::EscapeDataString($scope)
        if ($Remove) {
            if ($null -ne $existing) {
                $null = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/variables/${escapedName}?filter%5Benvironment_scope%5D=$escapedScope" -Method 'DELETE' -Optional
            }
            return
        }
        $existingNames = @($variables | ForEach-Object { [string](Get-Alm4dMapValue -Map $_ -Key 'key' -Default '') } | Where-Object { $_ })
        $masked = $Secret -and (Test-Alm4dGitLabVariableMaskable -Value $Value -Name $Name -ExistingNames $existingNames)
        $body = @{ key = $Name; value = $Value; environment_scope = $scope; masked = $masked; protected = $false; raw = $true }
        if ($null -ne $existing) {
            $body.Remove('key')
            $null = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/variables/${escapedName}?filter%5Benvironment_scope%5D=$escapedScope" -Method 'PUT' -Body $body
        }
        else {
            $null = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/variables" -Method 'POST' -Body $body
        }
        return
    }
    Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'Provider variables require a GitHub, Azure DevOps or GitLab target.'
}

function Get-Alm4dRuntimeConfig {
    <#
    .SYNOPSIS
        Reads the committed configuration used by runtime operations.
    .DESCRIPTION
        Remote targets already resolve a committed snapshot. Local targets read
        alm-config.psd1 from the selected commit rather than the working tree so
        uncommitted configuration edits cannot validate or dispatch runtime actions.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][hashtable]$Target)

    $configSource = if ($Target.ContainsKey('ConfigSource')) { [string]$Target.ConfigSource } else { '' }
    if ([string]$Target.Mode -ne 'Local' -or -not [string]::IsNullOrWhiteSpace($configSource)) {
        return $Target.Config
    }
    $commit = [string]$Target.Commit
    if ([string]::IsNullOrWhiteSpace($commit)) {
        Stop-Alm4d -ExitCode 4 -Code 'committed_config_required' -Message 'Runtime operations require alm-config.psd1 committed on the selected branch.' -Hint 'Commit and push alm-config.psd1, then retry.'
    }
    $show = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', [string]$Target.Path, 'show', "${commit}:alm-config.psd1")
    if ($show.ExitCode -ne 0) {
        Stop-Alm4d -ExitCode 4 -Code 'committed_config_missing' -Message "Committed alm-config.psd1 was not found at $commit." -Hint 'Commit alm-config.psd1 on the selected branch, then retry.'
    }
    try {
        return ConvertFrom-AlmConfigContentForSetup -ConfigContent ([string]$show.StdOut)
    }
    catch {
        Stop-Alm4d -ExitCode 2 -Code 'config_invalid' -Message $_.Exception.Message -Hint 'Fix committed alm-config.psd1, then retry.'
    }
}

function Assert-Alm4dPipelineDispatchOptions {
    <#
    .SYNOPSIS
        Rejects pipeline dispatch inputs that the generated provider workflows cannot honor.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Validates dispatch options; it does not change state.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Validates the complete set of pipeline dispatch options.')]
    param(
        [Parameter(Mandatory)][string]$Operation,
        [Parameter(Mandatory)][string]$ContextLabel,
        [Parameter()][AllowEmptyString()][string]$Commit = '',
        [Parameter()][AllowEmptyCollection()][string[]]$Solutions = @(),
        [Parameter()][AllowEmptyString()][string]$BuildId = '',
        [Parameter()][AllowEmptyString()][string]$Environment = ''
    )

    if (-not [string]::IsNullOrWhiteSpace($Commit)) {
        Stop-Alm4d -ExitCode 2 -Code 'unsupported_option' -Message "Provider pipeline dispatch does not support --commit for '$ContextLabel'." -Hint 'Commit the source to the branch and dispatch without --commit.'
    }
    if (@($Solutions | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0) {
        Stop-Alm4d -ExitCode 2 -Code 'unsupported_option' -Message "Provider pipeline dispatch does not support --solution for '$ContextLabel'." -Hint 'Remove --solution; the configured pipeline selects its configured solutions.'
    }
    if (-not [string]::IsNullOrWhiteSpace($BuildId) -and $Operation -ne 'deploy') {
        Stop-Alm4d -ExitCode 2 -Code 'unsupported_option' -Message "--build is supported only for deploy request, not '$ContextLabel'."
    }
    if (-not [string]::IsNullOrWhiteSpace($Environment) -and $Operation -notin @('compare', 'deploy')) {
        Stop-Alm4d -ExitCode 2 -Code 'unsupported_option' -Message "--environment is supported only for compare and deploy requests, not '$ContextLabel'."
    }
}

function Get-Alm4dActionPlan {
    <#
    .SYNOPSIS
        Creates provider-level action proposals for a staged day-2 intent.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Target,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Intent
    )
    $actions = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    $blockers = [System.Collections.Generic.List[string]]::new()
    $files = [System.Collections.Generic.List[object]]::new()
    $type = [string]$Intent['type']
    $p = @($Intent['positionals'])
    $o = if ($Intent['options'] -is [System.Collections.IDictionary]) { $Intent['options'] } else { @{} }
    $config = if ($type -in @('export request', 'build request', 'compare request', 'deploy request')) {
        Get-Alm4dRuntimeConfig -Target $Target
    }
    else {
        $Target.Config
    }

    if ($type -in @('export request', 'build request', 'compare request', 'deploy request')) {
        $operation = ($type -split ' ')[0]
        $branch = [string](Get-Alm4dIntentOption -Options $o -Name 'branch')
        if (-not $branch) { $branch = $Target.Branch }
        if (-not $branch) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message "$type requires --branch." }
        $environment = [string](Get-Alm4dIntentOption -Options $o -Name 'environment')
        $buildId = [string](Get-Alm4dIntentOption -Options $o -Name 'build')
        Assert-Alm4dPipelineDispatchOptions -Operation $operation -ContextLabel $type `
            -Commit ([string](Get-Alm4dIntentOption -Options $o -Name 'commit')) `
            -Solutions @(Get-Alm4dIntentArray -Options $o -Name 'solution') `
            -BuildId $buildId -Environment $environment
        $branches = Get-Alm4dConfigMap -Config $config -Key 'branches'
        $branchEntry = $null
        if ($branches) {
            foreach ($key in $branches.Keys) {
                if ([string]$key -ieq $branch) {
                    # Use the configured spelling so generated callers and pipeline
                    # parameters match the committed branch and environment names.
                    $branch = [string]$key
                    $branchEntry = $branches[$key]
                    break
                }
            }
        }
        if ($null -eq $branchEntry) { $blockers.Add("Branch '$branch' is not configured in alm-config.psd1.") }
        if ($operation -in @('compare', 'deploy')) {
            if (-not $environment) { $blockers.Add("$type requires --environment.") }
            elseif ($branchEntry) {
                $deployments = @(Get-Alm4dMapValue -Map $branchEntry -Key 'deploymentEnvironments' -Default @())
                $configuredEnvironment = @($deployments | Where-Object { [string]$_ -ieq $environment } | Select-Object -First 1)
                if ($configuredEnvironment.Count -eq 0) { $blockers.Add("Environment '$environment' is not a deployment target of branch '$branch'.") }
                else { $environment = [string]$configuredEnvironment[0] }
            }
        }
        $title = switch ($operation) {
            'export' { "Dispatch EXPORT for branch '$branch'" }
            'build' { "Dispatch BUILD for branch '$branch'" }
            'compare' { "Dispatch COMPARE for '$branch' / '$environment'" }
            'deploy' { "Dispatch DEPLOY for branch '$branch' to '$environment'" }
        }
        $payload = @{
            operation = $operation; branch = $branch; environment = $environment
            buildId = $buildId
        }
        $null = Add-Alm4dPlanAction -Actions $actions -Type 'pipeline.dispatch' -Title $title -Summary "Dispatch the configured $($operation.ToUpperInvariant()) pipeline for branch '$branch'." -Payload $payload
    }
    elseif ($type -eq 'generate request') {
        $blockers.Add('Caller regeneration is still owned by the setup scripts and the APPLY-CONFIG pipeline or workflow in this build; no files were prepared.')
    }
    elseif ($type -eq 'run cancel') {
        $runId = [string]$p[0]
        $null = Add-Alm4dPlanAction -Actions $actions -Type 'pipeline.cancel' -Title "Cancel run $runId" -Summary 'Cancel the selected provider run.' -Payload @{ runId = $runId } -Risk 'destructive'
    }
    elseif ($type -eq 'approval approve' -or $type -eq 'approval reject') {
        $decision = if ($type -eq 'approval reject') { 'rejected' } else { 'approved' }
        $approvalId = [string]$p[0]
        $null = Add-Alm4dPlanAction -Actions $actions -Type 'approval.decide' -Title "$(if ($decision -eq 'approved') { 'Approve' } else { 'Reject' }) approval $approvalId" -Summary "Submit the $decision decision to the provider." -Payload @{ approvalId = $approvalId; decision = $decision; reason = [string](Get-Alm4dIntentOption -Options $o -Name 'reason') }
    }
    elseif ($type -eq 'shared update') {
        $sharedPlan = Get-Alm4dSharedUpdatePlan -Target $Target -Intent $Intent
        foreach ($warning in @($sharedPlan.Warnings)) { if ($warning) { $warnings.Add([string]$warning) } }
        foreach ($blocker in @($sharedPlan.Blockers)) { if ($blocker) { $blockers.Add([string]$blocker) } }
        foreach ($action in @($sharedPlan.Actions)) { if ($null -ne $action) { $actions.Add($action) } }
    }
    elseif ($type -eq 'shared create') {
        $sharedPlan = Get-Alm4dSharedCreatePlan -Target $Target -Intent $Intent
        foreach ($warning in @($sharedPlan.Warnings)) { if ($warning) { $warnings.Add([string]$warning) } }
        foreach ($blocker in @($sharedPlan.Blockers)) { if ($blocker) { $blockers.Add([string]$blocker) } }
        foreach ($action in @($sharedPlan.Actions)) { if ($null -ne $action) { $actions.Add($action) } }
    }
    elseif ($type -eq 'shared history backup') {
        $blockers.Add('Shared-repository history backups are not implemented by alm4d yet, so no branch was created. Use the setup wizard before a Rebase or Reset update, or create a backup branch manually.')
    }
    elseif ($type -eq 'provider project create') {
        $orgProject = [string]$p[0]
        $parts = $orgProject.Split('/', 2)
        if ($parts.Count -ne 2) { Stop-Alm4d -ExitCode 2 -Code 'invalid_argument' -Message 'provider project create expects <organization>/<project>.' }
        $null = Add-Alm4dPlanAction -Actions $actions -Type 'provider.project.create' -Title "Create Azure DevOps project '$orgProject'" -Summary 'Create the project before configuration.' -Payload @{ organization = $parts[0]; project = $parts[1]; process = [string](Get-Alm4dIntentOption -Options $o -Name 'process' -Default 'Agile'); visibility = [string](Get-Alm4dIntentOption -Options $o -Name 'visibility' -Default 'private') }
    }
    elseif ($type -eq 'provider extension ensure') {
        $org = [string](Get-Alm4dIntentOption -Options $o -Name 'organization')
        $extension = [string](Get-Alm4dIntentOption -Options $o -Name 'extension')
        $publisher = [string](Get-Alm4dIntentOption -Options $o -Name 'publisher' -Default 'ALM4Dataverse')
        if (-not $org -or -not $extension) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'provider extension ensure requires --organization and --extension.' }
        $null = Add-Alm4dPlanAction -Actions $actions -Type 'provider.extension.ensure' -Title "Ensure Azure DevOps extension '$publisher.$extension'" -Summary "Install the extension in organization '$org' when missing." -Payload @{ organization = $org; extension = $extension; publisher = $publisher }
    }
    elseif ($type -eq 'repo create') {
        $mode = $Target.Mode
        if ($mode -eq 'Local') { Stop-Alm4d -ExitCode 2 -Code 'invalid_target' -Message 'repo create requires --github, --azdo or --gitlab.' }
        $null = Add-Alm4dPlanAction -Actions $actions -Type 'provider.repo.create' -Title "Create repository '$($Target.Repository)'" -Summary 'Create an empty or initialized repository in the selected provider.' -Payload @{ mode = $mode; repository = $Target.Repository; owner = $Target.Owner; repoName = $Target.RepoName; organization = $Target.Organization; project = $Target.Project; visibility = [string](Get-Alm4dIntentOption -Options $o -Name 'visibility' -Default 'private'); initialize = [bool](Get-Alm4dIntentOption -Options $o -Name 'initialize' -Default $false) }
    }
    elseif ($type -eq 'repo initialize') {
        $templateRoot = Join-Path $script:Alm4dRepoRoot 'copy-to-your-repo'
        if (-not (Test-Path -LiteralPath $templateRoot)) { $blockers.Add("Template directory '$templateRoot' is missing.") }
        else {
            # -Force includes .github, which counts as hidden on Linux and macOS.
            foreach ($file in @(Get-ChildItem -LiteralPath $templateRoot -Recurse -File -Force)) {
                $relative = ([System.IO.Path]::GetRelativePath($templateRoot, $file.FullName)).Replace('\', '/')
                if (-not (Test-ApplicationScaffoldPathForPlatform -RelativePath $relative -Platform ([string]$Target.Provider))) { continue }
                $destination = Join-Path $Target.Path $relative
                if (Test-Path -LiteralPath $destination -PathType Leaf) { continue }
                $oldText = ''
                $newText = Get-Content -LiteralPath $file.FullName -Raw
                $files.Add([ordered]@{
                        path = $relative; content = $newText; oldContent = $oldText
                        oldHash = (Get-Alm4dConfigFileHash -Text $oldText); newHash = (Get-Alm4dConfigFileHash -Text $newText)
                        existed = $false
                    })
                $null = Add-Alm4dPlanAction -Actions $actions -Type 'file.write' -Title "Copy template '$relative'" -Summary 'Initialize repository file from the application template.' -Payload @{ path = $relative; newHash = (Get-Alm4dConfigFileHash -Text $newText) }
            }
        }
    }
    else {
        Stop-Alm4d -ExitCode 1 -Code 'unsupported_intent' -Message "No action planner exists for intent '$type'."
    }
    return [pscustomobject]@{ Actions = @($actions); Warnings = @($warnings); Blockers = @($blockers); Files = @($files) }
}

function Get-Alm4dPlanTargetContext {
    param([Parameter(Mandatory)][hashtable]$Plan, [Parameter(Mandatory)][hashtable]$Target)
    $context = @{
        Provider = [string]$Plan['target']['provider']; Repository = [string]$Plan['target']['repository']
        Owner = [string]$Plan['target']['owner']; RepoName = [string]$Plan['target']['repoName']
        Organization = [string]$Plan['target']['organization']; Project = [string]$Plan['target']['project']
        Path = [string]$Plan['target']['path']; Branch = [string]$Plan['target']['branch']; DefaultBranch = [string]$Plan['target']['defaultBranch']
        Config = $Target.Config; Mode = [string]$Plan['target']['mode']
    }
    if ($context.Provider -eq 'GitHub' -and -not $context.Repository) {
        if ($context.Owner -and $context.RepoName) { $context.Repository = "$($context.Owner)/$($context.RepoName)" }
    }
    if ($context.Provider -eq 'GitHub' -and -not $context.Repository) {
        Stop-Alm4d -ExitCode 3 -Code 'provider_target_unresolved' -Message 'The GitHub repository could not be resolved for this target.' -Hint 'Add a GitHub origin remote, pass --github owner/repo, or save a context.'
    }
    if ($context.Provider -eq 'azDO' -and (-not $context.Organization -or -not $context.Project -or -not $context.RepoName)) {
        Stop-Alm4d -ExitCode 3 -Code 'provider_target_unresolved' -Message 'The Azure DevOps organization, project and repository could not be resolved for this target.' -Hint 'Add an Azure DevOps origin remote, pass --azdo org/project/repo, or save a context.'
    }
    if ($context.Provider -eq 'GitLab' -and -not $context.Repository) {
        if ($context.Owner -and $context.RepoName) { $context.Repository = "$($context.Owner)/$($context.RepoName)" }
    }
    if ($context.Provider -eq 'GitLab' -and -not $context.Repository) {
        Stop-Alm4d -ExitCode 3 -Code 'provider_target_unresolved' -Message 'The GitLab project could not be resolved for this target.' -Hint 'Add a GitLab origin remote, pass --gitlab group/project, or save a context.'
    }
    return $context
}

function Find-Alm4dGitHubWorkflow {
    param([Parameter(Mandatory)][string]$Repo, [Parameter(Mandatory)][string]$PathSuffix)
    $response = Invoke-Alm4dGitHubApi -Endpoint "repos/$Repo/actions/workflows?per_page=100"
    foreach ($workflow in @($response.workflows)) {
        if ([string]$workflow.path -like "*$PathSuffix") { return $workflow }
    }
    return $null
}

function Invoke-Alm4dPipelineDispatch {
    param([Parameter(Mandatory)][hashtable]$Plan, [Parameter(Mandatory)][System.Collections.IDictionary]$Payload, [Parameter(Mandatory)][hashtable]$Target)
    $p = Get-Alm4dPlanTargetContext -Plan $Plan -Target $Target
    $operation = [string]$Payload['operation']
    $branch = [string]$Payload['branch']
    if ($branch -notmatch '^[A-Za-z0-9._/-]+$') { Stop-Alm4d -ExitCode 2 -Code 'invalid_branch' -Message "Branch '$branch' is not valid." }
    Assert-Alm4dPipelineDispatchOptions -Operation $operation -ContextLabel "pipeline dispatch '$operation'" `
        -Commit ([string]$Payload['commit']) `
        -Solutions @(if ($Payload.Contains('solutions')) { @($Payload['solutions']) } else { @() }) `
        -BuildId ([string]$Payload['buildId']) `
        -Environment ([string]$Payload['environment'])
    if ($p.Provider -eq 'GitHub') {
        $repo = if ($p.Repository) { $p.Repository } else { "$($p.Owner)/$($p.RepoName)" }
        $suffix = switch ($operation) {
            'export' { 'EXPORT.yml' }
            'build' { 'BUILD.yml' }
            'compare' { 'COMPARE.yml' }
            'deploy' { "DEPLOY-$($branch -replace '/', '-').yml" }
        }
        $workflow = Find-Alm4dGitHubWorkflow -Repo $repo -PathSuffix $suffix
        if ($null -eq $workflow) { Stop-Alm4d -ExitCode 4 -Code 'workflow_not_found' -Message "Generated workflow '$suffix' was not found in $repo." -Hint 'Apply configuration to generate the caller workflow first.' }
        $inputs = @{}
        if ($operation -eq 'deploy') {
            $inputs['target-environment'] = [string]$Payload['environment']
            if ($Payload['buildId']) { $inputs['build-run-name'] = [string]$Payload['buildId'] }
        }
        elseif ($operation -eq 'compare') {
            $inputs['target'] = "$branch / $($Payload['environment'])"
        }
        $body = @{ ref = $branch; inputs = $inputs }
        $null = Invoke-Alm4dGitHubApi -Endpoint "repos/$repo/actions/workflows/$($workflow.id)/dispatches" -Method 'POST' -Body $body
        return [pscustomobject]@{ Summary = "Dispatched $($operation.ToUpperInvariant()) for branch '$branch'."; Workflow = [string]$workflow.path; Ref = $branch; Inputs = $inputs }
    }
    if ($p.Provider -eq 'azDO') {
        $environment = [string]$Payload['environment']
        $definitionName = if ($operation -eq 'deploy') {
            "$($p.RepoName)-DEPLOY-$branch"
        }
        else {
            "$($p.RepoName)-$($operation.ToUpperInvariant())"
        }
        $response = Invoke-Alm4dAzDoApi -Organization $p.Organization -Project $p.Project -Path "build/definitions?name=$([uri]::EscapeDataString($definitionName))&api-version=7.1"
        $definition = @($response.value | Where-Object { [string]$_.name -ieq $definitionName }) | Select-Object -First 1
        if ($null -eq $definition) { Stop-Alm4d -ExitCode 4 -Code 'pipeline_not_found' -Message "Azure DevOps pipeline '$definitionName' was not found." }

        if ($operation -eq 'deploy') {
            $buildId = [string]$Payload['buildId']
            if ($buildId -notmatch '^\d+$') {
                Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'Azure DevOps deploy request requires --build with a numeric BUILD run ID.' -Hint 'Use the BUILD pipeline run ID from alm4d run list.'
            }
            $branches = Get-Alm4dConfigMap -Config $p.Config -Key 'branches'
            $branchEntry = $null
            if ($branches) {
                foreach ($key in $branches.Keys) {
                    if ([string]$key -ieq $branch) { $branchEntry = $branches[$key]; break }
                }
            }
            $environments = @(if ($null -ne $branchEntry) { Get-Alm4dMapValue -Map $branchEntry -Key 'deploymentEnvironments' -Default @() } else { @() })
            $stagesToSkip = @($environments | Where-Object { [string]$_ -ine $environment } | ForEach-Object {
                    $identifier = ([string]$_).Replace(' ', '_').Replace('-', '_').Replace('.', '_').Replace('(', '_').Replace(')', '_').Replace('/', '_')
                    "Deploy_$identifier"
                })
            $deployBody = @{
                resources = @{
                    repositories = @{ self = @{ refName = "refs/heads/$branch" } }
                    pipelines    = @{ build = @{ runId = [int]$buildId } }
                }
            }
            if ($stagesToSkip.Count -gt 0) { $deployBody['stagesToSkip'] = @($stagesToSkip) }
            $run = Invoke-Alm4dAzDoApi -Organization $p.Organization -Project $p.Project -Path "pipelines/$([uri]::EscapeDataString([string]$definition.id))/runs?api-version=7.1" -Method 'POST' -Body $deployBody
            return [pscustomobject]@{ Summary = "Queued DEPLOY to '$environment' as Azure DevOps pipeline run $($run.id)."; RunId = [string]$run.id; Definition = $definitionName; Environment = $environment; StagesToSkip = @($stagesToSkip) }
        }

        # YAML template parameters must use templateParameters rather than the classic
        # parameters JSON string. Generated callers define analysisTarget for COMPARE
        # and commitMessage for EXPORT.
        $templateParameters = @{}
        if ($operation -eq 'export') {
            $templateParameters['commitMessage'] = "ALM4Dataverse export for branch '$branch'"
        }
        elseif ($operation -eq 'compare') {
            $templateParameters['analysisTarget'] = "$branch|$environment"
        }
        $buildBody = @{ definition = @{ id = $definition.id }; sourceBranch = "refs/heads/$branch" }
        if ($templateParameters.Count -gt 0) { $buildBody['templateParameters'] = $templateParameters }
        $run = Invoke-Alm4dAzDoApi -Organization $p.Organization -Project $p.Project -Path 'build/builds?api-version=7.1' -Method 'POST' -Body $buildBody
        return [pscustomobject]@{ Summary = "Queued $($operation.ToUpperInvariant()) as Azure DevOps build $($run.id)."; RunId = [string]$run.id; Definition = $definitionName }
    }
    if ($p.Provider -eq 'GitLab') {
        if ($operation -eq 'deploy' -and -not [string]::IsNullOrWhiteSpace([string]$Payload['buildId']) -and ([string]$Payload['buildId']) -notmatch '^\d+$') {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'GitLab deploy request requires --build with a numeric BUILD pipeline ID.' -Hint 'Use the BUILD pipeline ID from alm4d run list.'
        }
        $projectEndpoint = Get-Alm4dGitLabProjectEndpoint -Target @{ Repository = $p.Repository; Owner = $p.Owner; RepoName = $p.RepoName; Config = $p.Config }
        $variables = @(
            @{ key = 'ALM_OPERATION'; value = $operation }
            @{ key = 'ALM_BRANCH'; value = $branch }
        )
        if ($operation -in @('compare', 'deploy')) {
            $variables += @{ key = 'ALM_ENVIRONMENT'; value = [string]$Payload['environment'] }
        }
        if ($operation -eq 'deploy' -and $Payload['buildId']) {
            $variables += @{ key = 'ALM_BUILD_ID'; value = [string]$Payload['buildId'] }
        }
        if ($operation -eq 'export') {
            $variables += @{ key = 'ALM_COMMIT_MESSAGE'; value = "ALM4Dataverse export for branch '$branch'" }
        }
        $response = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/pipeline?ref=$([uri]::EscapeDataString($branch))" -Method 'POST' -Body @{ variables = $variables }
        return [pscustomobject]@{ Summary = "Queued $($operation.ToUpperInvariant()) as GitLab pipeline $($response.id)."; RunId = [string]$response.id; Url = [string]$response.web_url; Ref = $branch; Variables = @($variables) }
    }
    Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'Pipeline dispatch requires a GitHub, Azure DevOps or GitLab target.'
}

function Invoke-Alm4dGraphEnsureIdentity {
    param([string]$Name, [string]$AppId = '')
    $objectId = ''; $resolvedAppId = $AppId
    if ($Name) {
        $existing = Invoke-Alm4dGraphApi -Path "applications?`$filter=displayName eq '$($Name.Replace("'", "''"))'&`$select=id,appId,displayName"
        $app = @($existing.value) | Select-Object -First 1
        if ($null -eq $app) {
            $created = Invoke-Alm4dGraphApi -Path 'applications' -Method 'POST' -Body @{ displayName = $Name }
            $app = $created
        }
        $objectId = [string]$app.id
        $resolvedAppId = [string]$app.appId
    }
    if ($resolvedAppId) {
        $sp = Invoke-Alm4dGraphApi -Path "servicePrincipals?`$filter=appId eq '$resolvedAppId'&`$select=id,appId" -Optional
        if ($sp -and @($sp.value).Count -eq 0) {
            $null = Invoke-Alm4dGraphApi -Path 'servicePrincipals' -Method 'POST' -Body @{ appId = $resolvedAppId }
        }
    }
    return [pscustomobject]@{ Name = $Name; ObjectId = $objectId; AppId = $resolvedAppId }
}

function Add-Alm4dFederatedCredential {
    <#
    .SYNOPSIS
        Makes an application trust one issuer and subject, unless it already does.
    .DESCRIPTION
        Matches existing credentials by issuer and subject, because that is what Entra ID
        checks at sign-in. A matching name isn't enough: another repository or project may
        own that credential. Every Graph failure is thrown, including a name conflict, so a
        bind never reports success without a working credential.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ApplicationObjectId,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Issuer,
        [Parameter(Mandatory)][string]$Subject
    )

    $path = "applications/$ApplicationObjectId/federatedIdentityCredentials"
    $listPath = "$path`?`$select=id,name,issuer,subject"
    # A new application can return 404 for a few seconds while Entra ID replicates it.
    $existing = $null
    for ($attempt = 0; $attempt -lt 5 -and $null -eq $existing; $attempt++) {
        if ($attempt -gt 0) { Start-Sleep -Seconds 2 }
        $existing = Invoke-Alm4dGraphApi -Path $listPath -Optional
    }
    if ($null -eq $existing) { $existing = Invoke-Alm4dGraphApi -Path $listPath }
    $match = @($existing.value | Where-Object { $null -ne $_ -and [string]$_.issuer -ceq $Issuer -and [string]$_.subject -ceq $Subject })
    if ($match.Count -gt 0) { return }
    $null = Invoke-Alm4dGraphApi -Path $path -Method 'POST' -Body @{ name = $Name; issuer = $Issuer; subject = $Subject; audiences = @('api://AzureADTokenExchange') }
}

function Invoke-Alm4dIdentityBind {
    param([Parameter(Mandatory)][hashtable]$Plan, [Parameter(Mandatory)][System.Collections.IDictionary]$Payload, [Parameter(Mandatory)][hashtable]$Target)
    $p = Get-Alm4dPlanTargetContext -Plan $Plan -Target $Target
    $name = [string]$Payload['name']; $environment = [string]$Payload['environment']; $serviceAccount = [string]$Payload['serviceAccount']
    $serviceAccountBusinessUnit = ([string]$Payload['serviceAccountBusinessUnit']).Trim()
    $setServiceAccountBusinessUnit = [bool]$Payload['setServiceAccountBusinessUnit']
    $graph = Invoke-Alm4dGraphEnsureIdentity -Name $name
    $tenant = ''
    $az = Invoke-Alm4dProcess -FilePath 'az' -Arguments @('account', 'show', '--query', 'tenantId', '-o', 'tsv')
    if ($az.ExitCode -eq 0) { $tenant = $az.StdOut.Trim() }
    $targetForValues = @{ Provider = $p.Provider; Repository = $p.Repository; Owner = $p.Owner; RepoName = $p.RepoName; Organization = $p.Organization; Project = $p.Project; Config = $p.Config }
    Set-Alm4dProviderValue -Target $targetForValues -Environment $environment -Name 'AZURE_CLIENT_ID' -Value $graph.AppId
    if ($tenant) { Set-Alm4dProviderValue -Target $targetForValues -Environment $environment -Name 'AZURE_TENANT_ID' -Value $tenant }
    if ($serviceAccount) { Set-Alm4dProviderValue -Target $targetForValues -Environment $environment -Name 'DATAVERSESERVICEACCOUNTUPN' -Value $serviceAccount }
    if ($setServiceAccountBusinessUnit -or -not [string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
        # Setup stores the business unit under provider-specific names: the GitHub
        # environment variable uses the compact runtime-style name, while Azure DevOps
        # uses the variable-group key that guided setup discovers. An explicit empty
        # value clears the override so the root business unit is used instead.
        $businessUnitVariableName = if ($p.Provider -in @('GitHub', 'GitLab')) { 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' } else { 'DataverseServiceAccountBusinessUnit' }
        if ([string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
            Set-Alm4dProviderValue -Target $targetForValues -Environment $environment -Name $businessUnitVariableName -Remove
        }
        else {
            Set-Alm4dProviderValue -Target $targetForValues -Environment $environment -Name $businessUnitVariableName -Value $serviceAccountBusinessUnit
        }
    }
    if ($p.Provider -eq 'GitHub' -and $graph.ObjectId) {
        $issuer = 'https://token.actions.githubusercontent.com'
        $subject = "repo:$($p.Owner)/$($p.RepoName):environment:$environment"
        # Include the repository: repositories can share an application, and Entra ID
        # requires unique credential names of at most 120 characters.
        $credentialSource = "alm4d-$($p.Owner)/$($p.RepoName)-$environment"
        $credentialName = Get-BoundedSetupIdentifier -Value ($credentialSource.Replace('/', '__') -replace '[^A-Za-z0-9_-]', '-') -HashSource $credentialSource -MaxLength 120 -Separator '-'
        Add-Alm4dFederatedCredential -ApplicationObjectId $graph.ObjectId -Name $credentialName -Issuer $issuer -Subject $subject
    }
    if ($p.Provider -eq 'GitLab' -and $graph.ObjectId) {
        $issuer = Get-Alm4dGitLabBaseUrl
        # GitLab ID token subjects name the branch, not the environment. Bind every
        # configured branch that runs jobs in this environment and fall back to the
        # convention environment prefix or repository branch when configuration is sparse.
        $branches = [System.Collections.Generic.List[string]]::new()
        $configuredBranches = if ($p.Config -is [System.Collections.IDictionary] -and $p.Config.Contains('branches')) { $p.Config['branches'] } else { $null }
        if ($configuredBranches -is [System.Collections.IDictionary]) {
            foreach ($branchKey in @($configuredBranches.Keys)) {
                $branchEntry = $configuredBranches[$branchKey]
                if ($branchEntry -isnot [System.Collections.IDictionary]) { continue }
                $matchesEnvironment = [string]$branchEntry['developmentEnvironment'] -ieq $environment
                $buildValidation = $branchEntry['buildValidation']
                if ($buildValidation -is [System.Collections.IDictionary] -and [string]$buildValidation['environmentName'] -ieq $environment) {
                    $matchesEnvironment = $true
                }
                foreach ($deploymentEnvironment in @($branchEntry['deploymentEnvironments'])) {
                    if ([string]$deploymentEnvironment -ieq $environment) { $matchesEnvironment = $true }
                }
                if ($matchesEnvironment) { $branches.Add([string]$branchKey) }
            }
        }
        if ($branches.Count -eq 0 -and $environment -match '^(?:Dev|Build)-(?<branch>.+)$') {
            $branches.Add([string]$Matches['branch'])
        }
        if ($branches.Count -eq 0) {
            $fallbackBranch = if ($p.DefaultBranch) { $p.DefaultBranch } elseif ($p.Branch) { $p.Branch } else { '' }
            if ($fallbackBranch) { $branches.Add([string]$fallbackBranch) }
        }
        if ($branches.Count -eq 0) {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_argument' -Message "Cannot determine the GitLab branch for environment '$environment'. Add the branch to alm-config.psd1 or bind a branch-specific environment such as Dev-main."
        }
        foreach ($branch in $branches) {
            $subject = Get-AlmGitLabFederatedSubject -ProjectPath $p.Repository -BranchName $branch
            $credentialName = Get-AlmGitLabFederatedCredentialName -ProjectPath $p.Repository -EnvironmentName $environment -BranchName $branch
            Add-Alm4dFederatedCredential -ApplicationObjectId $graph.ObjectId -Name $credentialName -Issuer $issuer -Subject $subject
        }
    }
    return [pscustomobject]@{ Summary = "Bound identity '$name' to environment '$environment'."; AppId = $graph.AppId; Environment = $environment; ServiceAccount = $serviceAccount; ServiceAccountBusinessUnit = $serviceAccountBusinessUnit }
}

function Invoke-Alm4dPipelineCancel {
    param([Parameter(Mandatory)][hashtable]$Plan, [Parameter(Mandatory)][System.Collections.IDictionary]$Payload, [Parameter(Mandatory)][hashtable]$Target)
    $p = Get-Alm4dPlanTargetContext -Plan $Plan -Target $Target
    $runId = [string]$Payload['runId']
    if ($p.Provider -eq 'GitHub') {
        $repo = if ($p.Repository) { $p.Repository } else { "$($p.Owner)/$($p.RepoName)" }
        $null = Invoke-Alm4dGitHubApi -Endpoint "repos/$repo/actions/runs/$runId/cancel" -Method 'POST'
        return [pscustomobject]@{ Summary = "Requested cancellation of GitHub run $runId."; RunId = $runId }
    }
    if ($p.Provider -eq 'azDO') {
        # Azure DevOps accepts the cancelling transition state; sending cancelled
        # is acknowledged but leaves the build queued or running.
        $null = Invoke-Alm4dAzDoApi -Organization $p.Organization -Project $p.Project -Path "build/builds/${runId}?api-version=7.1" -Method 'PATCH' -Body @{ status = 'cancelling' }
        return [pscustomobject]@{ Summary = "Requested cancellation of Azure DevOps build $runId."; RunId = $runId }
    }
    if ($p.Provider -eq 'GitLab') {
        $projectEndpoint = Get-Alm4dGitLabProjectEndpoint -Target @{ Repository = $p.Repository; Owner = $p.Owner; RepoName = $p.RepoName; Config = $p.Config }
        $null = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/pipelines/$([uri]::EscapeDataString($runId))/cancel" -Method 'POST'
        return [pscustomobject]@{ Summary = "Requested cancellation of GitLab pipeline $runId."; RunId = $runId }
    }
    Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'Run cancellation requires a provider target.'
}

function Invoke-Alm4dApprovalDecision {
    param([Parameter(Mandatory)][hashtable]$Plan, [Parameter(Mandatory)][System.Collections.IDictionary]$Payload, [Parameter(Mandatory)][hashtable]$Target)
    $p = Get-Alm4dPlanTargetContext -Plan $Plan -Target $Target
    $id = [string]$Payload['approvalId']; $decision = [string]$Payload['decision']; $reason = [string]$Payload['reason']
    if ($p.Provider -eq 'azDO') {
        if ([string]::IsNullOrWhiteSpace($id)) { Stop-Alm4d -ExitCode 2 -Code 'invalid_argument' -Message 'An Azure DevOps approval ID is required.' }
        # Azure DevOps pipeline approvals are identified by GUID; the PATCH payload
        # uses approvalId rather than the numeric id field from older release APIs.
        $body = @(@{ approvalId = $id; status = $decision; comment = $reason })
        $null = Invoke-Alm4dAzDoApi -Organization $p.Organization -Project $p.Project -Path 'pipelines/approvals?api-version=7.1' -Method 'PATCH' -Body $body
        return [pscustomobject]@{ Summary = "Submitted $decision for Azure DevOps approval $id." }
    }
    if ($p.Provider -eq 'GitLab') {
        Stop-Alm4d -ExitCode 4 -Code 'unsupported_provider_feature' -Message "Submitting deployment approvals is not implemented for GitLab. Approve the deployment in the GitLab environment UI for '$id'."
    }
    Stop-Alm4d -ExitCode 4 -Code 'unsupported_provider_feature' -Message "Submitting deployment approvals is only implemented for Azure DevOps. Use the GitHub environment UI for '$id'."
}

function Wait-Alm4dAzDoOperation {
    <#
    .SYNOPSIS
        Polls an Azure DevOps long-running operation until it succeeds or fails.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][object]$Operation,
        [int]$PollIntervalMilliseconds = 2000,
        [int]$TimeoutMilliseconds = 600000
    )

    $status = [string](Get-OptionalObjectPropertyValue -InputObject $Operation -PropertyName 'status')
    $url = [string](Get-OptionalObjectPropertyValue -InputObject $Operation -PropertyName 'url')
    if ([string]::IsNullOrWhiteSpace($status) -or $status -in @('succeeded', 'completed') -or [string]::IsNullOrWhiteSpace($url)) {
        return $Operation
    }
    $operationId = [string](Get-OptionalObjectPropertyValue -InputObject $Operation -PropertyName 'id')
    $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMilliseconds)
    $current = $Operation
    while ($true) {
        if ($status -in @('failed', 'cancelled', 'cancelledBySystem')) {
            Stop-Alm4d -ExitCode 4 -Code 'provider_operation_failed' -Message "Azure DevOps operation '$operationId' failed with status '$status'." -Details @{ operationId = $operationId; status = $status }
        }
        if ($status -in @('succeeded', 'completed')) { return $current }
        if ([DateTime]::UtcNow -ge $deadline) {
            Stop-Alm4d -ExitCode 4 -Code 'provider_operation_timeout' -Message "Azure DevOps operation '$operationId' did not finish within $([Math]::Ceiling($TimeoutMilliseconds / 1000)) seconds." -Details @{ operationId = $operationId; status = $status; unconfirmed = $true }
        }
        if ($PollIntervalMilliseconds -gt 0) { Start-Sleep -Milliseconds $PollIntervalMilliseconds }
        $next = Invoke-Alm4dAzDoApi -Organization $Organization -Path $url
        if ($null -eq $next) { $next = @{ id = $operationId; status = $status; url = $url } }
        $current = $next
        $status = [string](Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'status')
        $nextUrl = [string](Get-OptionalObjectPropertyValue -InputObject $current -PropertyName 'url')
        if (-not [string]::IsNullOrWhiteSpace($nextUrl)) { $url = $nextUrl }
    }
}

function Invoke-Alm4dPlanAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Action,
        [Parameter(Mandatory)][hashtable]$Plan,
        [Parameter(Mandatory)][hashtable]$Target,
        [Parameter(Mandatory)][string]$StateDir
    )
    $p = Get-Alm4dPlanTargetContext -Plan $Plan -Target $Target
    $payload = $Action['payload']
    switch ([string]$Action['type']) {
        'pipeline.dispatch' { return Invoke-Alm4dPipelineDispatch -Plan $Plan -Payload $payload -Target $Target }
        'pipeline.cancel' { return Invoke-Alm4dPipelineCancel -Plan $Plan -Payload $payload -Target $Target }
        'approval.decide' { return Invoke-Alm4dApprovalDecision -Plan $Plan -Payload $payload -Target $Target }
        'provider.environment.ensure' {
            $name = [string]$payload['environment']
            if ($p.Provider -eq 'GitHub') {
                $repo = if ($p.Repository) { $p.Repository } else { "$($p.Owner)/$($p.RepoName)" }
                $null = Invoke-Alm4dGitHubApi -Endpoint "repos/$repo/environments/$([uri]::EscapeDataString($name))" -Method 'PUT' -Body @{}
                if ($payload['dataverseUrl']) { Set-Alm4dProviderValue -Target $p -Environment $name -Name 'DATAVERSE_URL' -Value ([string]$payload['dataverseUrl']) }
                return [pscustomobject]@{ Summary = "Ensured GitHub environment '$name'."; Environment = $name }
            }
            if ($p.Provider -eq 'azDO') {
                $body = @{ name = $name; description = "Managed by alm4d for branch $($payload['branch'])" }
                $null = Invoke-Alm4dAzDoApi -Organization $p.Organization -Project $p.Project -Path 'distributedtask/environments?api-version=7.1' -Method 'POST' -Body $body -Optional
                if ($payload['dataverseUrl']) { Set-Alm4dAzDoVariableGroupValue -Target $p -Environment $name -Name 'DATAVERSE_URL' -Value ([string]$payload['dataverseUrl']) }
                return [pscustomobject]@{ Summary = "Ensured Azure DevOps environment '$name'."; Environment = $name }
            }
            if ($p.Provider -eq 'GitLab') {
                $projectEndpoint = Get-Alm4dGitLabProjectEndpoint -Target $p
                $existing = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/environments?name=$([uri]::EscapeDataString($name))" -Optional
                if ($null -eq $existing -or @($existing).Count -eq 0) {
                    $body = @{ name = $name }
                    if ($payload['dataverseUrl']) { $body['external_url'] = [string]$payload['dataverseUrl'] }
                    $null = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/environments" -Method 'POST' -Body $body
                }
                if ([bool](Get-Alm4dMapValue -Map $p.Config -Key 'GitLabUseProtectedEnvironments' -Default $true)) {
                    $protected = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/protected_environments/$([uri]::EscapeDataString($name))" -Optional
                    if ($null -eq $protected) {
                        $null = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/protected_environments" -Method 'POST' -Body @{ name = $name; deploy_access_levels = @(@{ access_level = 40 }) } -Optional
                    }
                }
                if ($payload['dataverseUrl']) { Set-Alm4dProviderValue -Target $p -Environment $name -Name 'DATAVERSE_URL' -Value ([string]$payload['dataverseUrl']) }
                return [pscustomobject]@{ Summary = "Ensured GitLab environment '$name'."; Environment = $name }
            }
            Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'Environment provisioning requires a GitHub, Azure DevOps or GitLab target.'
        }
        'provider.environment.remove' {
            $name = [string]$payload['environment']
            if ($p.Provider -eq 'GitHub') {
                $repo = if ($p.Repository) { $p.Repository } else { "$($p.Owner)/$($p.RepoName)" }
                $null = Invoke-Alm4dGitHubApi -Endpoint "repos/$repo/environments/$([uri]::EscapeDataString($name))" -Method 'DELETE' -Optional
                return [pscustomobject]@{ Summary = "Removed GitHub environment '$name' when it existed." }
            }
            if ($p.Provider -eq 'azDO') {
                $existing = Invoke-Alm4dAzDoApi -Organization $p.Organization -Project $p.Project -Path 'distributedtask/environments?api-version=7.1' -Optional
                if ($existing) {
                    $environment = @($existing.value | Where-Object { [string]$_.name -ieq $name }) | Select-Object -First 1
                    if ($environment) { $null = Invoke-Alm4dAzDoApi -Organization $p.Organization -Project $p.Project -Path "distributedtask/environments/$($environment.id)?api-version=7.1" -Method 'DELETE' -Optional }
                }
                return [pscustomobject]@{ Summary = "Removed Azure DevOps environment '$name' when it existed." }
            }
            if ($p.Provider -eq 'GitLab') {
                $projectEndpoint = Get-Alm4dGitLabProjectEndpoint -Target $p
                $null = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/protected_environments/$([uri]::EscapeDataString($name))" -Method 'DELETE' -Optional
                $existing = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/environments?name=$([uri]::EscapeDataString($name))" -Optional
                foreach ($environment in @($existing)) {
                    if ($null -ne $environment -and [string](Get-Alm4dMapValue -Map $environment -Key 'name') -ieq $name) {
                        $null = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/environments/$([string](Get-Alm4dMapValue -Map $environment -Key 'id'))" -Method 'DELETE' -Optional
                    }
                }
                return [pscustomobject]@{ Summary = "Removed GitLab environment '$name' when it existed." }
            }
            Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'Environment removal requires a provider target.'
        }
        'provider.value.set' {
            $value = if ([bool]$payload['secret']) { Get-Alm4dSecretValue -StateDir $StateDir -Id ([string]$payload['secretId']) } else { [string]$payload['value'] }
            Set-Alm4dProviderValue -Target $p -Environment ([string]$payload['environment']) -Name ([string]$payload['name']) -Value $value -Secret ([bool]$payload['secret'])
            return [pscustomobject]@{ Summary = "Set $(if ($payload['secret']) { 'secret' } else { 'value' }) '$($payload['name'])' in '$($payload['environment'])'." }
        }
        'provider.value.remove' {
            $environment = [string]$payload['environment']
            $name = [string]$payload['name']
            Set-Alm4dProviderValue -Target $p -Environment $environment -Name $name -Remove
            if ($p.Provider -eq 'GitHub') {
                # GitHub stores variables and secrets in separate endpoints; unset
                # removes both possible kinds for the requested name.
                Set-Alm4dProviderValue -Target $p -Environment $environment -Name $name -Secret $true -Remove
            }
            if ($p.Provider -eq 'GitLab') {
                # GitLab project variables are unified; the remove above already
                # deleted the environment-scoped entry.
            }
            return [pscustomobject]@{ Summary = "Removed '$name' from '$environment'." }
        }
        'provider.identity.ensure' {
            $identity = Invoke-Alm4dGraphEnsureIdentity -Name ([string]$payload['name']) -AppId ([string]$payload['appId'])
            return [pscustomobject]@{ Summary = "Ensured Entra application '$($payload['name'])' ($($identity.AppId))."; AppId = $identity.AppId }
        }
        'provider.identity.bind' { return Invoke-Alm4dIdentityBind -Plan $Plan -Payload $payload -Target $Target }
        'provider.identity.remove' {
            $name = [string]$payload['name']
            $existing = Invoke-Alm4dGraphApi -Path "applications?`$filter=displayName eq '$($name.Replace("'", "''"))'&`$select=id" -Optional
            $app = @(if ($existing) { $existing.value }) | Select-Object -First 1
            if ($app) { $null = Invoke-Alm4dGraphApi -Path "applications/$($app.id)" -Method 'DELETE' -Optional }
            return [pscustomobject]@{ Summary = "Removed Entra application '$name' when it existed." }
        }
        'provider.identity.secret.rotate' {
            $name = [string]$payload['name']
            $environment = [string]$payload['environment']
            if (-not $environment) { Stop-Alm4d -ExitCode 2 -Code 'environment_required' -Message "Rotating the secret for '$name' requires --environment." }
            $existing = Invoke-Alm4dGraphApi -Path "applications?`$filter=displayName eq '$($name.Replace("'", "''"))'&`$select=id" -Optional
            $app = @(if ($existing) { $existing.value }) | Select-Object -First 1
            if (-not $app) { Stop-Alm4d -ExitCode 4 -Code 'identity_not_found' -Message "Identity '$name' was not found." }
            $password = Invoke-Alm4dGraphApi -Path "applications/$($app.id)/addPassword" -Method 'POST' -Body @{ passwordCredential = @{ displayName = "alm4d-$([DateTime]::UtcNow.ToString('yyyyMMddHHmmss'))" } }
            $secretValue = [string](Get-Alm4dMapValue -Map $password -Key 'secretText')
            if (-not $secretValue) { Stop-Alm4d -ExitCode 4 -Code 'secret_not_returned' -Message "Microsoft Entra did not return a new secret value for '$name'." -Details @{ unconfirmed = $true } }
            Set-Alm4dProviderValue -Target $p -Environment $environment -Name 'AZURE_CLIENT_SECRET' -Value $secretValue -Secret $true
            return [pscustomobject]@{ Summary = "Rotated the client secret for '$name' and stored it in environment '$environment'."; Environment = $environment }
        }
        'provider.project.create' {
            $organization = [string]$payload['organization']
            $process = [string]$payload['process']
            $processTemplateId = $process
            $isGuid = $process -match '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
            if (-not $isGuid) {
                $processes = Invoke-Alm4dAzDoApi -Organization $organization -Path 'process/processes?api-version=7.1' -OrganizationLevel
                $processValues = @(if ($processes -and $processes.value) { @($processes.value) } else { @() })
                $matched = @($processValues | Where-Object { [string]$_.name -ieq $process } | Select-Object -First 1)
                if ($matched.Count -eq 0) {
                    $available = @($processValues | ForEach-Object { [string]$_.name } | Where-Object { $_ })
                    Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Azure DevOps process '$process' was not found." -Hint "Use one of: $($available -join ', ') or a process template GUID."
                }
                $processTemplateId = [string]$matched[0].id
            }
            $body = @{ name = [string]$payload['project']; visibility = [string]$payload['visibility']; capabilities = @{ versioncontrol = @{ sourceControlType = 'Git' }; processTemplate = @{ templateTypeId = $processTemplateId } } }
            $response = Invoke-Alm4dAzDoApi -Organization $organization -Path 'projects?api-version=7.1' -Method 'POST' -Body $body -OrganizationLevel
            $response = Wait-Alm4dAzDoOperation -Organization $organization -Operation $response
            return [pscustomobject]@{ Summary = "Created Azure DevOps project '$($payload['project'])'."; Id = [string]$response.id }
        }
        'provider.extension.ensure' {
            $org = [string]$payload['organization']; $publisher = [string]$payload['publisher']; $extension = [string]$payload['extension']
            $uri = "https://extmgmt.dev.azure.com/$org/_apis/extensionmanagement/installedextensionsbyname/$([uri]::EscapeDataString($publisher))/$([uri]::EscapeDataString($extension))?api-version=7.1-preview.1"
            $existing = Invoke-Alm4dAzDoApi -Organization $org -Path $uri -Method 'GET' -Optional
            if ($null -ne $existing) {
                return [pscustomobject]@{ Summary = "Azure DevOps extension '$publisher.$extension' is already installed in '$org'."; AlreadyInstalled = $true }
            }
            $null = Invoke-Alm4dAzDoApi -Organization $org -Path $uri -Method 'PUT' -Body @{} -Optional
            return [pscustomobject]@{ Summary = "Ensured Azure DevOps extension '$publisher.$extension' in '$org'." }
        }
        'provider.repo.create' {
            if ([string]$payload['mode'] -eq 'GitHub') {
                $body = @{ name = [string]$payload['repoName']; private = ([string]$payload['visibility'] -ne 'public'); auto_init = [bool]$payload['initialize'] }
                $owner = [string]$payload['owner']
                $endpoint = if ($owner) { "orgs/$owner/repos" } else { 'user/repos' }
                $response = Invoke-Alm4dGitHubApi -Endpoint $endpoint -Method 'POST' -Body $body
                return [pscustomobject]@{ Summary = "Created GitHub repository '$($response.full_name)'."; Repository = [string]$response.full_name; Url = [string]$response.html_url }
            }
            if ([string]$payload['mode'] -eq 'GitLab') {
                $groupPath = [string]$payload['owner']
                $body = @{ name = [string]$payload['repoName']; path = [string]$payload['repoName']; visibility = [string]$payload['visibility']; initialize_with_readme = [bool]$payload['initialize'] }
                if ($groupPath) {
                    # Namespaces cover both groups and personal namespaces; the groups API returns 404 for a user.
                    $namespace = Invoke-Alm4dGitLabApi -Path "namespaces/$([uri]::EscapeDataString($groupPath))"
                    $body['namespace_id'] = [int](Get-Alm4dMapValue -Map $namespace -Key 'id')
                }
                $response = Invoke-Alm4dGitLabApi -Path 'projects' -Method 'POST' -Body $body
                return [pscustomobject]@{ Summary = "Created GitLab project '$($response.path_with_namespace)'."; Repository = [string]$response.path_with_namespace; Url = [string]$response.web_url }
            }
            $body = @{ name = [string]$payload['repoName'] }
            $response = Invoke-Alm4dAzDoApi -Organization ([string]$payload['organization']) -Project ([string]$payload['project']) -Path 'git/repositories?api-version=7.1' -Method 'POST' -Body $body
            return [pscustomobject]@{ Summary = "Created Azure DevOps repository '$($response.name)'."; Repository = [string]$response.name; Url = [string]$response.webUrl }
        }
        'repo.initialize' {
            $templateRoot = Join-Path $script:Alm4dRepoRoot 'copy-to-your-repo'
            if (-not (Test-Path -LiteralPath $templateRoot)) { Stop-Alm4d -ExitCode 1 -Code 'template_missing' -Message "Template directory '$templateRoot' was not found." }
            $files = @(Get-ChildItem -LiteralPath $templateRoot -Recurse -File -Force | Where-Object {
                    Test-ApplicationScaffoldPathForPlatform -RelativePath ([System.IO.Path]::GetRelativePath($templateRoot, $_.FullName).Replace('\', '/')) -Platform ([string]$p.Provider)
                })
            $root = if ($p.Mode -eq 'Local') { $p.Path } else { $Target.Path }
            foreach ($file in $files) {
                $relative = [System.IO.Path]::GetRelativePath($templateRoot, $file.FullName)
                $destination = Join-Path $root $relative
                $parent = Split-Path -Parent $destination
                if ($parent -and -not (Test-Path -LiteralPath $parent)) { $null = New-Item -ItemType Directory -Path $parent -Force }
                if (-not (Test-Path -LiteralPath $destination)) { Copy-Item -LiteralPath $file.FullName -Destination $destination }
            }
            return [pscustomobject]@{ Summary = "Copied $($files.Count) template file(s) into '$root'." }
        }
        'repository.generate' {
            Stop-Alm4d -ExitCode 4 -Code 'generation_unavailable' -Message 'Caller generation is not available as a standalone action in this build of alm4d. Run alm4d setup --apply-config to regenerate callers.' -Hint 'No files or provider resources were changed.'
        }
        'shared.repository.create' {
            return Invoke-Alm4dSharedRepositoryCreateAction -Action $Action
        }
        'shared.repository.seed' {
            return Invoke-Alm4dSharedRepositorySeedAction -Action $Action
        }
        'shared.repository.update' {
            if ($p.Provider -notin @('GitHub', 'azDO', 'GitLab')) { Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'Shared repository updates require a GitHub, Azure DevOps or GitLab application target.' }
            return Invoke-Alm4dSharedRepositoryUpdateAction -Action $Action
        }
        'shared.repository.backup' {
            Stop-Alm4d -ExitCode 4 -Code 'unsupported_action' -Message 'Shared-repository history backups are not implemented by alm4d yet; no branch was created.' -Hint 'Use the setup wizard before a Rebase or Reset update, or create a backup branch manually.'
        }
        default { Stop-Alm4d -ExitCode 1 -Code 'unsupported_action' -Message "No apply handler exists for action type '$($Action['type'])'." }
    }
}

function Get-Alm4dProviderRunRows {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete collection of provider run rows.')]
    param([Parameter(Mandatory)][hashtable]$Target, [hashtable]$Options = @{})
    $rows = @()
    if ($Target.Provider -eq 'GitHub') {
        $repo = if ($Target.Repository) { $Target.Repository } else { [string](Get-Alm4dMapValue -Map $Target.Config -Key 'repository') }
        $response = Invoke-Alm4dGitHubApi -Endpoint "repos/$repo/actions/runs?per_page=30"
        foreach ($run in @($response.workflow_runs)) {
            $rows += [ordered]@{ Id = [string]$run.id; Name = [string]$run.name; Provider = 'GitHub'; Branch = [string]$run.head_branch; Status = [string]$run.status; Result = [string]$run.conclusion; Url = [string]$run.html_url; CreatedAt = [string]$run.created_at }
        }
    }
    elseif ($Target.Provider -eq 'azDO') {
        $response = Invoke-Alm4dAzDoApi -Organization $Target.Organization -Project $Target.Project -Path 'build/builds?$top=30&queryOrder=finishTimeDescending&api-version=7.1'
        foreach ($build in @(Get-Alm4dMapValue -Map $response -Key 'value' -Default @())) {
            $definition = Get-Alm4dMapValue -Map $build -Key 'definition' -Default @{}
            $links = Get-Alm4dMapValue -Map $build -Key '_links' -Default @{}
            $web = Get-Alm4dMapValue -Map $links -Key 'web' -Default @{}
            $rows += [ordered]@{
                Id        = [string](Get-Alm4dMapValue -Map $build -Key 'id')
                Name      = [string](Get-Alm4dMapValue -Map $definition -Key 'name')
                Provider  = 'Azure DevOps'
                Branch    = ([string](Get-Alm4dMapValue -Map $build -Key 'sourceBranch') -replace '^refs/heads/', '')
                Status    = [string](Get-Alm4dMapValue -Map $build -Key 'status')
                Result    = [string](Get-Alm4dMapValue -Map $build -Key 'result' -Default '')
                Url       = [string](Get-Alm4dMapValue -Map $web -Key 'href')
                CreatedAt = [string](Get-Alm4dMapValue -Map $build -Key 'queueTime')
            }
        }
    }
    elseif ($Target.Provider -eq 'GitLab') {
        $projectEndpoint = Get-Alm4dGitLabProjectEndpoint -Target $Target
        $pipelines = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/pipelines?per_page=30&order_by=updated_at&sort=desc"
        foreach ($pipeline in @($pipelines)) {
            $rows += [ordered]@{
                Id        = [string](Get-Alm4dMapValue -Map $pipeline -Key 'id')
                Name      = [string](Get-Alm4dMapValue -Map $pipeline -Key 'name' -Default 'Pipeline')
                Provider  = 'GitLab'
                Branch    = [string](Get-Alm4dMapValue -Map $pipeline -Key 'ref')
                Status    = [string](Get-Alm4dMapValue -Map $pipeline -Key 'status')
                Result    = [string](Get-Alm4dMapValue -Map $pipeline -Key 'status')
                Url       = [string](Get-Alm4dMapValue -Map $pipeline -Key 'web_url')
                CreatedAt = [string](Get-Alm4dMapValue -Map $pipeline -Key 'created_at')
            }
        }
    }
    else { Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'Runs require a configured GitHub, Azure DevOps or GitLab target.' }
    $branch = [string](Get-Alm4dMapValue -Map $Options -Key 'branch')
    $status = [string](Get-Alm4dMapValue -Map $Options -Key 'status')
    if ($branch) { $rows = @($rows | Where-Object { $_.Branch -ieq $branch }) }
    if ($status) { $rows = @($rows | Where-Object { $_.Status -ieq $status -or $_.Result -ieq $status }) }
    return @($rows)
}

function Get-Alm4dSharedSetupSource {
    <#
    .SYNOPSIS
        Fetches the configured shared repository at a destination ref for setup.
    .DESCRIPTION
        Used after a setup version upgrade when the running CLI checkout is older than
        the destination version. Returns an ephemeral checkout containing that version's
        setup entrypoints and helpers.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][hashtable]$Target,
        [Parameter(Mandatory)][string]$SharedRepository,
        [Parameter(Mandatory)][string]$SharedRef,
        [Parameter(Mandatory)][string]$StateDir
    )

    $provider = [string]$Target.Provider
    if ($provider -eq 'GitHub') {
        if ($SharedRepository -notmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$') {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "The shared GitHub repository '$SharedRepository' must use owner/repository format."
        }
        $parts = $SharedRepository.Split('/', 2)
        $descriptor = @{ Mode = 'GitHub'; Provider = 'GitHub'; Repository = $SharedRepository; Owner = $parts[0]; RepoName = $parts[1]; Organization = $parts[0]; Project = ''; Ref = $SharedRef }
    }
    elseif ($provider -eq 'GitLab') {
        $sharedPath = $SharedRepository.Trim().Trim('/')
        if ($sharedPath -notmatch '^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$') {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "The shared GitLab project '$SharedRepository' must use group/project format, including nested groups."
        }
        $parts = @($sharedPath.Split('/'))
        $descriptor = @{ Mode = 'GitLab'; Provider = 'GitLab'; Repository = $sharedPath; Owner = ($parts[0..($parts.Count - 2)] -join '/'); RepoName = $parts[-1]; Organization = ($parts[0..($parts.Count - 2)] -join '/'); Project = ''; Ref = $SharedRef }
    }
    else {
        if ($SharedRepository -match '[/\\]' -or $SharedRepository -in @('', '.', '..') -or [string]::IsNullOrWhiteSpace($SharedRepository)) {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "The shared Azure DevOps repository '$SharedRepository' must be a repository name in the application project."
        }
        $descriptor = @{ Mode = 'AzDo'; Provider = 'azDO'; Repository = "$($Target.Organization)/$($Target.Project)/$SharedRepository"; Owner = ''; RepoName = $SharedRepository; Organization = $Target.Organization; Project = $Target.Project; Ref = $SharedRef }
    }
    return (New-Alm4dRemoteSnapshot -Descriptor $descriptor -StateDir $StateDir)
}

function Get-Alm4dSetupInvocation {
    <#
    .SYNOPSIS
        Builds the guided setup script invocation for a resolved target.
    .DESCRIPTION
        Uses the configured shared repository and ref from committed configuration so
        setup edits the same shared source the repository already uses. If a version
        upgrade moves the target to a newer template version than the running CLI
        checkout, setup sources are fetched from that destination version instead of
        running the older checkout's setup entrypoint. Returns the script path and
        parameter map without executing setup.
    .PARAMETER TargetRef
        Version to change to. Setup still starts from the committed version, then writes
        this one together with the regenerated files when the user applies.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][hashtable]$Target,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Options,
        [Parameter()][AllowEmptyString()][string]$StateDir = '',
        [Parameter()][hashtable]$VersionState = $null,
        [Parameter()][AllowEmptyString()][string]$TargetRef = ''
    )

    $provider = [string]$Target.Provider
    $scriptName = if ($provider -eq 'GitHub') { 'setup-github.ps1' } elseif ($provider -eq 'azDO') { 'setup-azdo.ps1' } elseif ($provider -eq 'GitLab') { 'setup-gitlab.ps1' } else {
        Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'Guided setup requires a GitHub, Azure DevOps or GitLab target.' -Hint 'Use --local from a clone with a provider origin, pass --github, --azdo or --gitlab, or select a saved context.'
    }
    $sharedRepository = [string](Get-Alm4dMapValue -Map $Target.Config -Key 'repository')
    $sharedRef = [string](Get-Alm4dMapValue -Map $Target.Config -Key 'ref')
    if (-not $sharedRef) { $sharedRef = [string]$Target.Ref }
    if (-not $sharedRepository -or -not $sharedRef) {
        Stop-Alm4d -ExitCode 2 -Code 'config_incomplete' -Message 'Guided setup needs the committed alm-config.psd1 to specify the provider, shared repository and ref.' -Hint 'Run the released setup script once to finish initial repository configuration.'
    }
    $sourceRoot = $script:Alm4dRepoRoot
    $currentTemplateVersion = 0
    $null = [int]::TryParse([string](Get-AlmSharedTemplateVersion), [ref]$currentTemplateVersion)
    $destinationTemplateVersion = 0
    if ($null -ne $VersionState -and $VersionState.ContainsKey('TemplateVersion')) {
        $null = [int]::TryParse([string]$VersionState.TemplateVersion, [ref]$destinationTemplateVersion)
    }
    if ($destinationTemplateVersion -gt $currentTemplateVersion) {
        if ([string]::IsNullOrWhiteSpace($StateDir)) {
            Stop-Alm4d -ExitCode 1 -Code 'setup_source_missing' -Message 'Cannot fetch the destination setup sources without a state directory.'
        }
        $sourceRoot = Get-Alm4dSharedSetupSource -Target $Target -SharedRepository $sharedRepository -SharedRef $(if ($TargetRef) { $TargetRef } else { $sharedRef }) -StateDir $StateDir
    }
    $scriptPath = Join-Path $sourceRoot $scriptName
    if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
        Stop-Alm4d -ExitCode 3 -Code 'setup_script_missing' -Message "The setup entrypoint '$scriptName' is missing from the ALM4Dataverse source." -Hint 'Update the shared repository or extract the complete alm4d-cli.zip package.'
    }

    $parameters = @{ ALM4DataverseRef = $sharedRef; ConfiguredSharedRepository = $sharedRepository }
    if ($TargetRef) { $parameters['TargetRef'] = $TargetRef }
    if ($provider -eq 'GitHub') {
        $repository = [string]$Target.Repository
        if (-not $repository -and $Target.Owner -and $Target.RepoName) { $repository = "$($Target.Owner)/$($Target.RepoName)" }
        if (-not $repository) {
            Stop-Alm4d -ExitCode 3 -Code 'provider_target_unresolved' -Message 'The GitHub application repository could not be resolved for setup.' -Hint 'Add a GitHub origin remote, pass --github owner/repo, or save a context.'
        }
        $parameters['RepositoryFullName'] = $repository
    }
    elseif ($provider -eq 'GitLab') {
        $repository = [string]$Target.Repository
        if (-not $repository -and $Target.Owner -and $Target.RepoName) { $repository = "$($Target.Owner)/$($Target.RepoName)" }
        if (-not $repository) {
            Stop-Alm4d -ExitCode 3 -Code 'provider_target_unresolved' -Message 'The GitLab application project could not be resolved for setup.' -Hint 'Add a GitLab origin remote, pass --gitlab group/project, or save a context.'
        }
        $parameters['RepositoryFullName'] = $repository
        $parameters['AccessToken'] = Get-Alm4dGitLabToken
    }
    else {
        if (-not $Target.Organization -or -not $Target.Project -or -not $Target.RepoName) {
            Stop-Alm4d -ExitCode 3 -Code 'provider_target_unresolved' -Message 'The Azure DevOps organization, project and repository could not be resolved for setup.' -Hint 'Add an Azure DevOps origin remote, pass --azdo org/project/repo, or save a context.'
        }
        $parameters['OrganizationName'] = [string]$Target.Organization
        $parameters['ProjectName'] = [string]$Target.Project
        $parameters['RepositoryName'] = [string]$Target.RepoName
        # setup-azdo requires an access token to stay unattended because its
        # authentication step otherwise opens an interactive sign-in flow.
        $parameters['AccessToken'] = Get-Alm4dAzDoToken
    }
    if ([bool](Get-Alm4dMapValue -Map $Options -Key 'console' -Default $false)) { $parameters['Console'] = $true }
    if ([bool](Get-Alm4dMapValue -Map $Options -Key 'apply-config' -Default $false)) { $parameters['ApplyConfig'] = $true }
    if ([bool](Get-Alm4dMapValue -Map $Options -Key 'preview' -Default $false)) {
        if (-not $parameters.ContainsKey('ApplyConfig')) {
            Stop-Alm4d -ExitCode 2 -Code 'preview_requires_apply_config' -Message 'The --preview option requires --apply-config.'
        }
        $parameters['PreviewOnly'] = $true
    }
    return @{ ScriptPath = $scriptPath; ScriptName = $scriptName; Parameters = $parameters }
}

function Invoke-Alm4dSetupScript {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [Parameter(Mandatory)][hashtable]$Parameters
    )
    & $ScriptPath @Parameters
}

function Invoke-Alm4dVersionStatusCommand {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)

    $target = Get-Alm4dTargetForContext -Context $Context
    $state = Get-Alm4dVersionState -Target $target
    $unsupportedKeys = @(if ($state.Supported) { Get-AlmUnsupportedConfigKey -Config $target.Config -VersionProfile $state })
    $supportedProfiles = @(Get-AlmSupportedVersionProfiles | ForEach-Object { $_.Label })
    $data = [ordered]@{
        ref = $state.Ref; floating = [bool]$state.Floating; supported = [bool]$state.Supported
        profileId = $state.ProfileId; label = $state.Label; templateVersion = $state.TemplateVersion
        callerTemplateVersion = $state.CallerTemplateVersion; capabilities = @($state.Capabilities)
        pinOptions = @($state.PinOptions); supportedProfiles = $supportedProfiles
        upgradeOptions = @($state.UpgradeOptions); unsupportedFeatures = @($state.UnsupportedFeatures)
        unsupportedConfigKeys = @($unsupportedKeys); warnings = @($state.Warnings)
    }
    $human = [System.Collections.Generic.List[string]]::new()
    if ($state.Supported) {
        $mode = if ($state.Floating) { 'moving branch' } else { 'fixed version' }
        $human.Add("ALM4Dataverse version: $($state.Ref) ($mode)")
        $human.Add("Compatibility profile: $($state.Label) (template version $($state.TemplateVersion))")
        if ($state.Floating) {
            $pin = if (@($state.PinOptions).Count -gt 0) { "alm4d version pin $($state.PinOptions[0])" } else { 'alm4d version pin <version-or-sha>' }
            $human.Add("Choice: keep following the branch for automatic updates, or pin a fixed version with: $pin")
        }
        if (@($state.UpgradeOptions).Count -gt 0) {
            $upgradeLabels = @($state.UpgradeOptions | ForEach-Object { $_.Label }) -join ', '
            $human.Add("Upgrade available: $upgradeLabels (optional; use: alm4d setup --upgrade-to $($state.UpgradeOptions[-1].Label))")
        }
        if (@($state.UnsupportedFeatures).Count -gt 0) {
            $human.Add("Unavailable at this version: $(@($state.UnsupportedFeatures) -join ', ')")
        }
        if ($unsupportedKeys.Count -gt 0) {
            $human.Add("Unsupported configured keys at this version: $(@($unsupportedKeys | ForEach-Object { $_.Key }) -join ', ')")
        }
    }
    else {
        $human.Add("ALM4Dataverse version: $($state.Ref) (unsupported)")
        $human.Add("Compatibility profile: unsupported")
        $human.Add((Get-AlmUnsupportedVersionMessage -Ref ([string]$state.Ref)))
        $human.Add("Supported versions: $(Get-AlmSupportedVersionSummary)")
        if ($state.CallerTemplateVersion) { $human.Add("Detected caller template version: $($state.CallerTemplateVersion)") }
    }
    return New-Alm4dResult -Data $data -Human @($human)
}

function Assert-Alm4dSetupUpgradeTarget {
    <#
    .SYNOPSIS
        Stops unless the requested release is a supported upgrade from the configured version.
    .DESCRIPTION
        Compares release versions, so every supported release is accepted and not only the
        newest release of each profile. A deliberate move to an older release uses --pin-to.
        A moving branch or an unrecognized ref has no release version to compare.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$VersionState, [Parameter(Mandatory)][string]$UpgradeRef)

    if (Test-AlmNewerReleaseRef -Ref $UpgradeRef) {
        Stop-Alm4d -ExitCode 2 -Code 'version_profile_unsupported' -Message (Get-AlmUnsupportedVersionMessage -Ref $UpgradeRef) -Hint "Extract alm4d-cli.zip from the '$UpgradeRef' release and run its cli/bin/alm4d.ps1 with the same options."
    }
    $upgradeProfile = Resolve-AlmVersionProfile -Ref $UpgradeRef
    $upgradeVersion = ConvertTo-AlmReleaseVersion -Ref $UpgradeRef
    if (-not $upgradeProfile.Supported -or $null -eq $upgradeVersion) {
        Stop-Alm4d -ExitCode 2 -Code 'version_profile_unsupported' -Message "ALM4Dataverse version '$UpgradeRef' is not supported." -Hint "Use a supported version tag ($(Get-AlmSupportedVersionSummary))."
    }
    $configuredRef = [string]$VersionState.Ref -replace '^refs/(heads|tags)/', ''
    $configuredVersion = ConvertTo-AlmReleaseVersion -Ref $configuredRef
    $isOlder = $null -ne $configuredVersion -and $upgradeVersion -le $configuredVersion
    # A commit has no exact release version, so accept only the upgrades offered for it.
    $isUnknownStep = $VersionState.Supported -and $configuredRef -match '^[a-fA-F0-9]{40}$' -and @($VersionState.UpgradeOptions | ForEach-Object { [string]$_.Label }) -notcontains [string]$upgradeProfile.Label
    if ($isOlder -or $isUnknownStep) {
        $offered = @($VersionState.UpgradeOptions | ForEach-Object { $_.Label }) -join ', '
        $hint = if ($offered) { "Available upgrades: $offered." } else { 'No newer release is available in this version of the CLI.' }
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Version '$UpgradeRef' is not an upgrade from ALM4Dataverse '$($VersionState.Ref)'." -Hint "$hint Use --pin-to to choose an older version deliberately."
    }
}

function Invoke-Alm4dSetupCommand {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)

    $target = Get-Alm4dTargetForContext -Context $Context
    $versionState = Get-Alm4dVersionState -Target $target
    $pinRef = [string](Get-Alm4dOption -Context $Context -Name 'pin-to' -Default '')
    $upgradeRef = [string](Get-Alm4dOption -Context $Context -Name 'upgrade-to' -Default '')
    $keepFloating = [bool](Get-Alm4dOption -Context $Context -Name 'keep-floating' -Default $false)
    $applyConfig = [bool](Get-Alm4dOption -Context $Context -Name 'apply-config' -Default $false)
    if ($pinRef -and $upgradeRef) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_option' -Message 'Use either --pin-to or --upgrade-to, not both.'
    }
    if ($keepFloating -and ($pinRef -or $upgradeRef)) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_option' -Message '--keep-floating cannot be combined with --pin-to or --upgrade-to.'
    }
    if ($keepFloating -and (-not $versionState.Supported -or -not $versionState.Floating)) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_option' -Message "--keep-floating only applies when the repository follows a moving branch. The configured version is '$($versionState.Ref)'."
    }
    if ($upgradeRef) {
        Assert-Alm4dSetupUpgradeTarget -VersionState $versionState -UpgradeRef $upgradeRef
        $pinRef = $upgradeRef
    }
    if (-not $versionState.Supported) {
        if (-not $pinRef) {
            if (Test-AlmNewerReleaseRef -Ref ([string]$versionState.Ref)) {
                Stop-Alm4d -ExitCode 4 -Code 'version_profile_unsupported' -Message (Get-AlmUnsupportedVersionMessage -Ref ([string]$versionState.Ref)) -Hint "Extract alm4d-cli.zip from the '$($versionState.Ref)' release and run it instead." -Details @{ ref = $versionState.Ref; latestSupported = "v$(Get-AlmLatestReleaseVersion)" }
            }
            if ($Context.Global.NoInput) {
                $supported = @(Get-AlmSupportedVersionProfiles | ForEach-Object { $_.Label })
                Stop-Alm4d -ExitCode 4 -Code 'version_profile_unsupported' -Message "The configured ALM4Dataverse version '$($versionState.Ref)' is not supported, so setup cannot manage it in place." -Hint "Choose a supported version first with alm4d setup --upgrade-to <version> or --pin-to <version> (supported: $(Get-AlmSupportedVersionSummary))." -Details @{ ref = $versionState.Ref; supportedProfiles = $supported }
            }
            $selectedChoice = Read-Alm4dVersionChoice -VersionState $versionState
            if ($null -eq $selectedChoice -or $selectedChoice.Action -notin @('UpgradeRequired', 'Upgrade', 'Pin')) {
                Stop-Alm4d -ExitCode 6 -Code 'version_choice_required' -Message "The configured ALM4Dataverse version '$($versionState.Ref)' is not supported. Choose a supported version to upgrade and pin."
            }
            $pinRef = [string]$selectedChoice.Ref
        }
    }
    elseif ($versionState.Floating) {
        # ApplyConfig uses the committed version, so there is no version to choose.
        if (-not $pinRef -and -not $keepFloating -and ($Context.Global.NoInput -or -not $applyConfig)) {
            if ($Context.Global.NoInput) {
                Stop-Alm4d -ExitCode 6 -Code 'floating_ref_choice_required' -Message "The repository follows the moving branch '$($versionState.Ref)'. Choose whether to keep following it or pin a fixed version before running setup." -Hint 'Pass --keep-floating to keep automatic updates, or --pin-to <version|sha> to pin a fixed version.'
            }
            $selectedChoice = Read-Alm4dVersionChoice -VersionState $versionState
            if ($null -eq $selectedChoice) {
                Stop-Alm4d -ExitCode 6 -Code 'floating_ref_choice_declined' -Message 'Setup was cancelled before choosing whether to keep following the branch or pin a fixed version.'
            }
            if ($selectedChoice.Action -eq 'KeepFloating') { $keepFloating = $true }
            else { $pinRef = [string]$selectedChoice.Ref }
        }
    }
    elseif (-not $pinRef -and @($versionState.UpgradeOptions).Count -gt 0 -and -not $Context.Global.NoInput -and -not $applyConfig) {
        $selectedChoice = Read-Alm4dVersionChoice -VersionState $versionState
        if ($null -eq $selectedChoice) {
            Stop-Alm4d -ExitCode 6 -Code 'version_choice_declined' -Message 'Setup was cancelled before choosing whether to upgrade the shared version.'
        }
        if ($selectedChoice.Action -in @('Upgrade', 'Pin')) {
            $pinRef = [string]$selectedChoice.Ref
        }
    }
    if ($pinRef) {
        Assert-Alm4dPinnableRef -Ref $pinRef
        $pinRef = ConvertTo-AlmSharedVersionRef -Provider ([string]$target.Provider) -Ref $pinRef
        if ($applyConfig) {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_option' -Message '--apply-config regenerates files from the committed configuration, so it cannot be combined with --pin-to or --upgrade-to.' -Hint 'Leave out --apply-config to change the version and regenerate the files together in guided setup.'
        }
    }
    # Setup can't generate files for a release with an older template version, so stop
    # before it starts. A commit has no known template version, so it isn't checked.
    $effectiveRef = if ($pinRef) { $pinRef } else { [string]$versionState.Ref }
    $effectiveRequiredCapability = if ([string]$target.Provider -eq 'GitLab') { 'gitlab' } else { '' }
    $effectiveProfile = Resolve-AlmVersionProfile -Ref $effectiveRef -RequiredCapability $effectiveRequiredCapability
    if (-not $effectiveProfile.Supported -and $effectiveRequiredCapability -and $pinRef) {
        Stop-Alm4d -ExitCode 4 -Code 'version_profile_unsupported' -Message "ALM4Dataverse '$effectiveRef' cannot generate GitLab CI pipelines." -Hint 'Choose a supported GitLab-capable release or keep the moving shared branch. alm4d version status lists compatible versions.'
    }
    if ($effectiveProfile.Supported -and -not $effectiveProfile.Floating -and [int]$effectiveProfile.TemplateVersion -lt [int](Get-AlmSharedTemplateVersion)) {
        Stop-Alm4d -ExitCode 4 -Code 'version_template_mismatch' -Message "$(Get-AlmSetupTemplateVersionMismatchMessage -VersionState $effectiveProfile) Nothing was changed." -Hint 'Use --upgrade-to with a version that this setup can generate. alm4d version status lists the available upgrades.'
    }
    # Setup starts from the version on the default branch and publishes the new version
    # with the regenerated files, so nothing is written before the user applies.
    if ($pinRef) { $versionState = $effectiveProfile }
    $invocation = Get-Alm4dSetupInvocation -Target $target -Options $Context.Options -StateDir $Context.StateDir -VersionState $versionState -TargetRef $pinRef
    $workingDirectory = if ($target.Path -and (Test-Path -LiteralPath $target.Path -PathType Container)) { [string]$target.Path } else { '' }
    try {
        # Setup scripts resolve local configuration and relative paths from the current
        # directory, so run them from the selected application checkout or snapshot.
        if ($workingDirectory) { Push-Location -LiteralPath $workingDirectory }
        $null = Invoke-Alm4dSetupScript -ScriptPath $invocation.ScriptPath -Parameters $invocation.Parameters
    }
    finally {
        if ($workingDirectory) { Pop-Location }
    }
    # Never echo the provider access token passed to setup-azdo in structured
    # output; callers only need the non-secret setup routing parameters.
    $reportedParameters = [ordered]@{}
    foreach ($key in $invocation.Parameters.Keys) {
        if ($key -ne 'AccessToken') { $reportedParameters[$key] = $invocation.Parameters[$key] }
    }
    $scriptData = [ordered]@{ provider = [string]$target.Provider; script = [string]$invocation.ScriptName; parameters = $reportedParameters }
    return New-Alm4dResult -Data $scriptData -Human @("Guided setup finished for $(Get-Alm4dTargetDisplay -Target $target).")
}

function Get-Alm4dAzDoApprovalEnvironment {
    <#
    .SYNOPSIS
        Resolves the environment name for a pending Azure DevOps pipeline approval.
    .DESCRIPTION
        Azure DevOps pipeline approval responses identify the pipeline and run but
        can omit environment details from older approval shapes. Read the run
        timeline and map the stage that owns the pending approval to a configured
        environment, falling back to the analysis stage display name.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][hashtable]$Target,
        [Parameter(Mandatory)][object]$Approval,
        [Parameter(Mandatory)][hashtable]$TimelineCache
    )
    $environment = [string](Get-Alm4dMapValue -Map $Approval -Key 'environmentName' -Default '')
    if ($environment) { return $environment }
    $pipeline = Get-Alm4dMapValue -Map $Approval -Key 'pipeline' -Default @{}
    $owner = Get-Alm4dMapValue -Map $pipeline -Key 'owner' -Default @{}
    $buildId = [string](Get-Alm4dMapValue -Map $owner -Key 'id' -Default '')
    if ($buildId -notmatch '^\d+$') { return '' }
    if (-not $TimelineCache.ContainsKey($buildId)) {
        try {
            $TimelineCache[$buildId] = Invoke-Alm4dAzDoApi -Organization $Target.Organization -Project $Target.Project -Path "build/builds/$buildId/timeline?api-version=7.1"
        }
        catch {
            Write-Verbose "Could not read timeline for Azure DevOps build '$buildId': $($_.Exception.Message)"
            $TimelineCache[$buildId] = $null
        }
    }
    $timeline = $TimelineCache[$buildId]
    if ($null -eq $timeline) { return '' }
    $byId = @{}
    foreach ($record in @(Get-Alm4dMapValue -Map $timeline -Key 'records' -Default @())) {
        $recordId = [string](Get-Alm4dMapValue -Map $record -Key 'id' -Default '')
        if ($recordId) { $byId[$recordId] = $record }
    }
    $approvalId = [string](Get-Alm4dMapValue -Map $Approval -Key 'id' -Default '')
    $record = if ($approvalId -and $byId.ContainsKey($approvalId)) { $byId[$approvalId] } else { $null }
    $stageName = ''
    while ($null -ne $record) {
        if ([string](Get-Alm4dMapValue -Map $record -Key 'type' -Default '') -eq 'Stage') {
            $stageName = [string](Get-Alm4dMapValue -Map $record -Key 'name' -Default '')
            break
        }
        $parentId = [string](Get-Alm4dMapValue -Map $record -Key 'parentId' -Default '')
        if (-not $parentId -or -not $byId.ContainsKey($parentId)) { break }
        $record = $byId[$parentId]
    }
    if (-not $stageName) { return '' }
    if ($stageName -match '^Analyze .+? / (.+)$') { return $Matches[1] }
    if ($stageName -match '^Deploy_(.+)$') {
        $identifier = $Matches[1]
        $branches = Get-Alm4dConfigMap -Config $Target.Config -Key 'branches'
        if ($branches) {
            foreach ($branchKey in @($branches.Keys)) {
                $deployments = @(Get-Alm4dMapValue -Map $branches[$branchKey] -Key 'deploymentEnvironments' -Default @())
                foreach ($candidate in $deployments) {
                    $candidateIdentifier = ([string]$candidate).Replace(' ', '_').Replace('-', '_').Replace('.', '_').Replace('(', '_').Replace(')', '_').Replace('/', '_')
                    if ($candidateIdentifier -ceq $identifier) { return [string]$candidate }
                }
            }
        }
        return $identifier
    }
    return ''
}

function Invoke-Alm4dOperationsRead {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)
    $command = [string]$Context.Command
    if ($command -eq 'run list') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $rows = @(Get-Alm4dProviderRunRows -Target $target -Options @{ branch = Get-Alm4dOption -Context $Context -Name 'branch'; status = Get-Alm4dOption -Context $Context -Name 'status' })
        return New-Alm4dResult -Data @{ runs = @($rows) } -Human @(Format-Alm4dTable -Rows $rows -Properties 'Id', 'Name', 'Provider', 'Branch', 'Status', 'Result' -EmptyText 'No runs found.')
    }
    if ($command -in @('run show', 'run watch', 'run logs')) {
        $target = Get-Alm4dTargetForContext -Context $Context
        $runId = [string]$Context.Positionals[0]
        if ($target.Provider -eq 'GitHub') {
            $repo = if ($target.Repository) { $target.Repository } else { [string](Get-Alm4dMapValue -Map $target.Config -Key 'repository') }
            $run = Invoke-Alm4dGitHubApi -Endpoint "repos/$repo/actions/runs/$runId"
            $data = [ordered]@{ id = [string]$run.id; name = [string]$run.name; branch = [string]$run.head_branch; status = [string]$run.status; result = [string]$run.conclusion; url = [string]$run.html_url; logs = @() }
            if ($command -eq 'run logs') {
                $gh = Invoke-Alm4dProcess -FilePath 'gh' -Arguments @('run', 'view', $runId, '--repo', $repo, '--log')
                if ($gh.ExitCode -eq 0) { $data.logs = @($gh.StdOut -split "`r?`n") }
                else { $data.logs = @("Could not read logs: $(($gh.StdErr + $gh.StdOut).Trim())") }
            }
            $human = if ($command -eq 'run logs') { @($data.logs) } else { @("Run ${runId}: $($data.status) $($data.result)", "URL: $($data.url)") }
            return New-Alm4dResult -Data $data -Human $human
        }
        if ($target.Provider -eq 'GitLab') {
            $projectEndpoint = Get-Alm4dGitLabProjectEndpoint -Target $target
            $pipeline = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/pipelines/$([uri]::EscapeDataString($runId))"
            $data = [ordered]@{ id = [string](Get-Alm4dMapValue -Map $pipeline -Key 'id'); name = [string](Get-Alm4dMapValue -Map $pipeline -Key 'name' -Default 'Pipeline'); branch = [string](Get-Alm4dMapValue -Map $pipeline -Key 'ref'); status = [string](Get-Alm4dMapValue -Map $pipeline -Key 'status'); result = [string](Get-Alm4dMapValue -Map $pipeline -Key 'status'); url = [string](Get-Alm4dMapValue -Map $pipeline -Key 'web_url'); logs = @() }
            if ($command -eq 'run logs') {
                $jobs = @(Invoke-Alm4dGitLabApi -Path "$projectEndpoint/pipelines/$([uri]::EscapeDataString($runId))/jobs?per_page=100")
                $logLines = [System.Collections.Generic.List[string]]::new()
                foreach ($job in $jobs) {
                    $jobId = [string](Get-Alm4dMapValue -Map $job -Key 'id')
                    $jobName = [string](Get-Alm4dMapValue -Map $job -Key 'name')
                    $trace = Invoke-Alm4dGitLabApi -Path "$projectEndpoint/jobs/$([uri]::EscapeDataString($jobId))/trace" -RawText -Optional
                    if ($trace) {
                        $logLines.Add("== $jobName ($jobId) ==")
                        foreach ($line in @($trace -split "`r?`n")) { $logLines.Add($line) }
                    }
                }
                $data.logs = @($logLines.ToArray())
            }
            $human = if ($command -eq 'run logs') { @($data.logs) } else { @("Run ${runId}: $($data.status)", "URL: $($data.url)") }
            return New-Alm4dResult -Data $data -Human $human
        }
        if ($target.Provider -eq 'azDO') {
            $build = Invoke-Alm4dAzDoApi -Organization $target.Organization -Project $target.Project -Path "build/builds/$runId`?api-version=7.1"
            $definition = Get-Alm4dMapValue -Map $build -Key 'definition' -Default @{}
            $links = Get-Alm4dMapValue -Map $build -Key '_links' -Default @{}
            $web = Get-Alm4dMapValue -Map $links -Key 'web' -Default @{}
            $data = [ordered]@{
                id     = [string](Get-Alm4dMapValue -Map $build -Key 'id')
                name   = [string](Get-Alm4dMapValue -Map $definition -Key 'name')
                branch = ([string](Get-Alm4dMapValue -Map $build -Key 'sourceBranch') -replace '^refs/heads/', '')
                status = [string](Get-Alm4dMapValue -Map $build -Key 'status')
                result = [string](Get-Alm4dMapValue -Map $build -Key 'result' -Default '')
                url    = [string](Get-Alm4dMapValue -Map $web -Key 'href')
                logs   = @()
            }
            if ($command -eq 'run logs') {
                $timeline = Invoke-Alm4dAzDoApi -Organization $target.Organization -Project $target.Project -Path "build/builds/$runId/timeline?api-version=7.1"
                $data.logs = @(foreach ($record in @(Get-Alm4dMapValue -Map $timeline -Key 'records' -Default @())) {
                        $message = [string](Get-Alm4dMapValue -Map $record -Key 'message' -Default '')
                        if ($message) { "[$([string](Get-Alm4dMapValue -Map $record -Key 'type'))] $message" }
                    })
            }
            $human = if ($command -eq 'run logs') { @($data.logs) } else { @("Run ${runId}: $($data.status) $($data.result)", "URL: $($data.url)") }
            return New-Alm4dResult -Data $data -Human $human
        }
        Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'Run details require a configured GitHub, Azure DevOps or GitLab target.'
    }
    if ($command -eq 'approval list' -or $command -eq 'approval show') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $rows = @()
        if ($target.Provider -eq 'azDO') {
            $response = Invoke-Alm4dAzDoApi -Organization $target.Organization -Project $target.Project -Path 'pipelines/approvals?state=pending&api-version=7.1'
            $timelineCache = @{}
            foreach ($approval in @(Get-Alm4dMapValue -Map $response -Key 'value' -Default @())) {
                $createdAt = [string](Get-Alm4dMapValue -Map $approval -Key 'createdOn' -Default '')
                if (-not $createdAt) { $createdAt = [string](Get-Alm4dMapValue -Map $approval -Key 'createdDate' -Default '') }
                $createdBy = Get-Alm4dMapValue -Map $approval -Key 'createdBy' -Default @{}
                $rows += [ordered]@{
                    Id          = [string](Get-Alm4dMapValue -Map $approval -Key 'id')
                    Provider    = 'Azure DevOps'
                    Status      = [string](Get-Alm4dMapValue -Map $approval -Key 'status')
                    Environment = [string](Get-Alm4dAzDoApprovalEnvironment -Target $target -Approval $approval -TimelineCache $timelineCache)
                    CreatedBy   = [string](Get-Alm4dMapValue -Map $createdBy -Key 'displayName' -Default '')
                    CreatedAt   = $createdAt
                }
            }
        }
        if ($command -eq 'approval show') {
            $id = [string]$Context.Positionals[0]
            $rows = @($rows | Where-Object { $_.Id -eq $id })
            if ($rows.Count -eq 0) { Stop-Alm4d -ExitCode 4 -Code 'approval_not_found' -Message "Pending approval '$id' was not found." }
            return New-Alm4dResult -Data @{ approval = $rows[0] } -Human @((ConvertTo-Json -InputObject $rows[0] -Depth 10) -split "`n")
        }
        return New-Alm4dResult -Data @{ approvals = @($rows) } -Human @(Format-Alm4dTable -Rows $rows -Properties 'Id', 'Provider', 'Status', 'Environment', 'CreatedBy', 'CreatedAt' -EmptyText 'No pending approvals found.')
    }
    if ($command -eq 'dashboard snapshot') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $branches = @()
        $branchMap = Get-Alm4dMapValue -Map $target.Config -Key 'branches' -Default @{}
        foreach ($key in @($branchMap.Keys)) {
            $entry = $branchMap[$key]
            $branches += [ordered]@{ name = [string]$key; developmentEnvironment = [string](Get-Alm4dMapValue -Map $entry -Key 'developmentEnvironment'); deploymentEnvironments = @(Get-Alm4dMapValue -Map $entry -Key 'deploymentEnvironments' -Default @()); scheduledAnalysisEnvironments = @(Get-Alm4dMapValue -Map $entry -Key 'scheduledAnalysisEnvironments' -Default @()) }
        }
        $runs = @()
        try { $runs = @(Get-Alm4dProviderRunRows -Target $target -Options @{}) } catch { $runs = @() }
        $data = [ordered]@{ mode = 'snapshot'; provider = $target.Provider; repository = $target.Repository; branches = @($branches); runs = @($runs); capturedAt = [DateTime]::UtcNow.ToString('o') }
        return New-Alm4dResult -Data $data -Human @(Format-Alm4dTable -Rows $branches -Properties 'name', 'developmentEnvironment', 'deploymentEnvironments' -EmptyText 'No branches configured.')
    }
    if ($command -eq 'dashboard open') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $script = if ($target.Provider -eq 'azDO') { 'setup-azdo.ps1' } elseif ($target.Provider -eq 'GitHub') { 'setup-github.ps1' } elseif ($target.Provider -eq 'GitLab') { 'setup-gitlab.ps1' } else { '' }
        if (-not $script) { Stop-Alm4d -ExitCode 3 -Code 'provider_required' -Message 'dashboard open requires a configured GitHub, Azure DevOps or GitLab target.' }
        $scriptPath = Join-Path $script:Alm4dRepoRoot $script
        $arguments = @('-NoLogo', '-NoProfile', '-File', $scriptPath, '-Dashboard')
        if ($target.Provider -in @('GitHub', 'GitLab')) { $arguments += @('-RepositoryFullName', $target.Repository) }
        else { $arguments += @('-OrganizationName', $target.Organization, '-ProjectName', $target.Project, '-RepositoryName', $target.RepoName) }
        if (Test-Alm4dOption -Context $Context -Name 'console') { $arguments += '-Console' }
        $process = Start-Process -FilePath 'pwsh' -ArgumentList $arguments -PassThru
        return New-Alm4dResult -Data @{ started = $true; processId = $process.Id; command = "pwsh $($arguments -join ' ')" } -Human @("Started the project dashboard in process $($process.Id).")
    }
    Stop-Alm4d -ExitCode 1 -Code 'unsupported_command' -Message "No operations read handler exists for '$command'."
}
