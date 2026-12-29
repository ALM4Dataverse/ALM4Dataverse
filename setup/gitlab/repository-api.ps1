function Get-GitLabBaseUrl {
    <#
    .SYNOPSIS
        Returns the GitLab instance base URL used by setup.
    .DESCRIPTION
        Reads ALM_GITLAB_URL, GITLAB_URL or CI_SERVER_URL so self-hosted GitLab
        instances can be configured without changing source. Defaults to
        https://gitlab.com.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    foreach ($name in @('ALM_GITLAB_URL', 'GITLAB_URL', 'CI_SERVER_URL')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim().TrimEnd('/') }
    }
    return 'https://gitlab.com'
}

function Get-GitLabToken {
    <#
    .SYNOPSIS
        Returns a GitLab access token from the environment or GitLab CLI.
    .DESCRIPTION
        Checks GITLAB_TOKEN, GL_TOKEN, GITLAB_PAT and CI_JOB_TOKEN, then asks the
        GitLab CLI for its token. Returns an empty string when Optional is set and
        no token is available; otherwise throws with sign-in guidance.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([switch]$Optional)

    foreach ($name in @('GITLAB_TOKEN', 'GL_TOKEN', 'GITLAB_PAT', 'GITLAB_PUSH_TOKEN', 'CI_JOB_TOKEN')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim() }
    }
    $glab = Get-Command glab -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($glab) {
        $previous = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $hostName = ([uri](Get-GitLabBaseUrl)).Host
            $status = @(& $glab.Source auth status --hostname $hostName --show-token 2>&1 | ForEach-Object { [string]$_ })
            $tokenLine = $status | Where-Object { $_ -match '(?i)\bToken\b' -and $_ -match ':' } | Select-Object -First 1
            if ($tokenLine) {
                $candidate = $tokenLine.Substring($tokenLine.LastIndexOf(':') + 1).Trim()
                if (-not [string]::IsNullOrWhiteSpace($candidate) -and $candidate -notmatch '\s') {
                    return $candidate
                }
            }
        }
        finally {
            $ErrorActionPreference = $previous
        }
    }
    if ($Optional) { return '' }
    throw 'A GitLab access token is required. Set GITLAB_TOKEN (or GL_TOKEN), run glab auth login, or pass -AccessToken.'
}

function ConvertTo-GitLabApiData {
    <#
    .SYNOPSIS
        Converts parsed JSON objects into ordered hashtables recursively.
    .DESCRIPTION
        Windows PowerShell 5.1 lacks ConvertFrom-Json -AsHashtable, which ALM4Dataverse
        setup supports. Converting PowerShell objects after parsing keeps GitLab setup
        compatible with both Windows PowerShell and PowerShell 7.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Returns ordered hashtables, arrays or scalar values recursively depending on the JSON shape.')]
    param([Parameter()][AllowNull()]$Value)

    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Collections.IDictionary]) {
        $map = [ordered]@{}
        foreach ($key in @($Value.Keys)) { $map[[string]$key] = ConvertTo-GitLabApiData -Value $Value[$key] }
        return $map
    }
    # Check lists before objects: Invoke-RestMethod returns a wrapped array, which also
    # matches [pscustomobject] and would become a map of the array's own properties.
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $Value) { $items.Add((ConvertTo-GitLabApiData -Value $item)) }
        return @($items.ToArray())
    }
    if ($Value -is [pscustomobject]) {
        $map = [ordered]@{}
        foreach ($property in $Value.PSObject.Properties) { $map[[string]$property.Name] = ConvertTo-GitLabApiData -Value $property.Value }
        return $map
    }
    return $Value
}

function Invoke-GitLabApi {
    <#
    .SYNOPSIS
        Calls the GitLab REST API with the configured token.
    .DESCRIPTION
        Sends JSON bodies and returns parsed JSON. AllowNotFound returns null for
        HTTP 404. AllowForbidden returns null for HTTP 403. Other failures throw
        with the response text so setup can report actionable errors.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Returns parsed JSON objects or raw text depending on RawText; the return shape varies with the request.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$Method = 'GET',
        [object]$Body = $null,
        [switch]$AllowNotFound,
        [switch]$AllowForbidden,
        [switch]$RawText
    )

    $token = Get-GitLabToken
    $headers = @{ Accept = 'application/json' }
    $ciJobToken = [Environment]::GetEnvironmentVariable('CI_JOB_TOKEN')
    if (-not [string]::IsNullOrWhiteSpace($ciJobToken) -and $token -ceq $ciJobToken.Trim()) {
        $headers['JOB-TOKEN'] = $token
    }
    else {
        $headers['Authorization'] = "Bearer $token"
    }
    $uri = "$(Get-GitLabBaseUrl)/api/v4/$($Path.TrimStart('/'))"
    $parameters = @{ Uri = $uri; Method = $Method; Headers = $headers; ErrorAction = 'Stop' }
    if ($null -ne $Body) {
        $parameters['Body'] = ConvertTo-Json -InputObject $Body -Depth 20 -Compress
        $parameters['ContentType'] = 'application/json'
    }
    try {
        $response = Invoke-RestMethod @parameters
        if ($RawText) { return [string]$response }
        if ($null -eq $response) { return $null }
        return (ConvertTo-GitLabApiData -Value $response)
    }
    catch {
        $statusCode = 0
        try { if ($_.Exception.Response) { $statusCode = [int]$_.Exception.Response.StatusCode } } catch { Write-Verbose 'Could not inspect the GitLab HTTP status.' }
        if ($AllowNotFound -and $statusCode -eq 404) { return $null }
        if ($AllowForbidden -and $statusCode -eq 403) { return $null }
        throw "GitLab API $Method $Path failed with HTTP $statusCode`: $($_.Exception.Message)"
    }
}

function Get-GitLabCurrentUser {
    <#
    .SYNOPSIS
        Returns the authenticated GitLab user.
    #>
    [CmdletBinding()]
    param()
    return Invoke-GitLabApi -Path 'user'
}

function Get-GitLabAccessibleRepository {
    <#
    .SYNOPSIS
        Lists GitLab projects visible to the authenticated user.
    .DESCRIPTION
        Returns project records with pathWithNamespace, name, namespace, defaultBranch,
        webUrl and id. Supports a search filter and pagination up to five pages.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param([string]$Search = '')

    $projects = [System.Collections.Generic.List[object]]::new()
    for ($page = 1; $page -le 5; $page++) {
        $query = "projects?membership=true&simple=true&per_page=100&page=$page&order_by=last_activity_at"
        if (-not [string]::IsNullOrWhiteSpace($Search)) { $query += "&search=$([uri]::EscapeDataString($Search))" }
        $response = @(Invoke-GitLabApi -Path $query)
        if ($response.Count -eq 0) { break }
        foreach ($project in $response) {
            $projects.Add([pscustomobject]@{
                    id                = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'id')
                    name              = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'name')
                    pathWithNamespace = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'path_with_namespace')
                    defaultBranch     = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'default_branch')
                    webUrl            = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'web_url')
                    visibility        = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'visibility')
                })
        }
        if ($response.Count -lt 100) { break }
    }
    return @($projects.ToArray())
}

function Get-GitLabProject {
    <#
    .SYNOPSIS
        Returns one GitLab project by its full path.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [switch]$AllowNotFound
    )
    return Invoke-GitLabApi -Path "projects/$([uri]::EscapeDataString($ProjectPath.Trim().Trim('/')))" -AllowNotFound:$AllowNotFound
}

function New-GitLabProject {
    <#
    .SYNOPSIS
        Creates a GitLab project in a group or user namespace.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The guided setup caller obtains explicit confirmation before calling this project creation helper.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [string]$Visibility = 'private',
        [switch]$InitializeWithReadme
    )
    $normalized = $ProjectPath.Trim().Trim('/')
    $parts = @($normalized.Split('/'))
    if ($parts.Count -lt 2) { throw "GitLab project '$ProjectPath' must use group/project format." }
    $projectName = $parts[-1]
    # The namespaces endpoint finds both groups and personal namespaces; groups doesn't.
    $namespacePath = ($parts[0..($parts.Count - 2)] -join '/')
    $namespace = Invoke-GitLabApi -Path "namespaces/$([uri]::EscapeDataString($namespacePath))"
    $body = @{
        name                     = $projectName
        path                     = $projectName
        namespace_id             = [int](Get-OptionalObjectPropertyValue -InputObject $namespace -PropertyName 'id')
        visibility               = $Visibility
        initialize_with_readme   = [bool]$InitializeWithReadme
    }
    return Invoke-GitLabApi -Path 'projects' -Method 'POST' -Body $body
}

function Confirm-GitLabProjectCreation {
    <#
    .SYNOPSIS
        Asks for default-No confirmation before setup creates a GitLab project.
    .DESCRIPTION
        Throws when the user declines, so no code path can carry on and create the
        project or report success.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$Visibility,
        [Parameter()][string[]]$DetailLines = @(),
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/automated-setup.md#before-you-start',
        [Parameter()][string]$HelpRef = ''
    )

    if (-not (Read-YesNo `
                -Prompt "Create GitLab project '$ProjectPath' now?" `
                -PromptGuidanceLines (@("Visibility: $Visibility.") + $DetailLines) `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef `
                -DefaultNo)) {
        throw "Creation of GitLab project '$ProjectPath' was not confirmed."
    }
}

function New-GitLabProjectInteractive {
    <#
    .SYNOPSIS
        Asks for a project path and visibility, confirms, then creates the project.
    .DESCRIPTION
        Returns the new project path. Canceling the visibility menu or declining the
        confirmation throws before anything is created.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Asks for explicit confirmation before creating the project.')]
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][string]$HelpRef = '')

    $projectPath = ([string](Read-TextWithDefault -Prompt 'New GitLab project path (group/project)' -DefaultValue '')).Trim().Trim('/')
    if ([string]::IsNullOrWhiteSpace($projectPath)) { throw 'No GitLab project path was entered.' }
    $visibilityIndex = Read-GitLabVisibilitySelection -HelpRef $HelpRef
    if ($null -eq $visibilityIndex) { throw 'No GitLab project visibility selected.' }
    $visibility = @('private', 'internal', 'public')[[int]$visibilityIndex]
    Confirm-GitLabProjectCreation -ProjectPath $projectPath -Visibility $visibility -HelpRef $HelpRef -DetailLines @(
        'The project is created immediately, before preview. If setup is later stopped, the project remains.'
    )
    $null = New-GitLabProject -ProjectPath $projectPath -Visibility $visibility -InitializeWithReadme
    return $projectPath
}

function Read-GitLabProjectSelection {
    <#
    .SYNOPSIS
        Selects one accessible GitLab project from a table menu.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Projects,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][switch]$IncludeCreateNew,
        [Parameter()][string]$HelpRef = ''
    )

    $items = [System.Collections.Generic.List[string]]::new()
    $rows = [System.Collections.Generic.List[object]]::new()
    for ($index = 0; $index -lt @($Projects).Count; $index++) {
        $project = @($Projects)[$index]
        $path = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'pathWithNamespace')
        if ([string]::IsNullOrWhiteSpace($path)) { $path = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'path_with_namespace') }
        $defaultBranch = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'defaultBranch')
        if ([string]::IsNullOrWhiteSpace($defaultBranch)) { $defaultBranch = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'default_branch') }
        if ([string]::IsNullOrWhiteSpace($defaultBranch)) { $defaultBranch = 'main' }
        $visibility = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'visibility')
        if ([string]::IsNullOrWhiteSpace($visibility)) { $visibility = 'private' }
        $items.Add($path)
        $rows.Add([pscustomobject]@{ Cells = @($path, $defaultBranch, $visibility) })
    }
    $sections = [System.Collections.Generic.List[object]]::new()
    if ($rows.Count -gt 0) {
        $sections.Add([pscustomobject]@{
                Title      = 'GitLab projects'
                StartIndex = 0
                ItemCount  = $rows.Count
                Columns    = @('Project', 'Default branch', 'Visibility')
                Rows       = $rows.ToArray()
            })
    }
    if ($IncludeCreateNew) {
        $items.Add('Create a new GitLab project')
        $sections.Add([pscustomobject]@{ Title = 'Actions'; StartIndex = $rows.Count; ItemCount = 1; IsAction = $true })
    }
    $selection = Select-FromMenu `
        -Title $Title `
        -Items $items.ToArray() `
        -MenuSections $sections.ToArray() `
        -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md' `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection) { return $null }
    return [int]$selection
}

function Read-GitLabVisibilitySelection {
    <#
    .SYNOPSIS
        Selects a GitLab project visibility from a table menu.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter()][string]$HelpRef = ''
    )

    $options = @(
        [pscustomobject]@{ Label = 'Private'; Description = 'Only project members can see the project.' }
        [pscustomobject]@{ Label = 'Internal'; Description = 'Any signed-in GitLab user can see the project.' }
        [pscustomobject]@{ Label = 'Public'; Description = 'Anyone can see the project.' }
    )
    $rows = @($options | ForEach-Object { [pscustomobject]@{ Cells = @($_.Label, $_.Description) } })
    $sections = @([pscustomobject]@{ Title = 'Project visibility'; StartIndex = 0; ItemCount = $rows.Count; Columns = @('Visibility', 'Access'); Rows = $rows })
    $selection = Select-FromMenu `
        -Title 'Project visibility' `
        -Items @($options | ForEach-Object { $_.Label }) `
        -MenuSections $sections `
        -PromptGuidanceDocRelativePath 'docs/setup/gitlab-manual-setup.md' `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection) { return $null }
    return [int]$selection
}

function Get-GitLabRepositoryRef {
    <#
    .SYNOPSIS
        Lists branches and tags for a GitLab project.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][string]$ProjectPath)

    $encoded = [uri]::EscapeDataString($ProjectPath.Trim().Trim('/'))
    $refs = [System.Collections.Generic.List[object]]::new()
    foreach ($branch in @(Invoke-GitLabApi -Path "projects/$encoded/repository/branches?per_page=100")) {
        $name = [string](Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'name')
        if ($name) { $refs.Add([pscustomobject]@{ Name = $name; Kind = 'branch'; Commit = [string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'commit') -PropertyName 'id') }) }
    }
    foreach ($tag in @(Invoke-GitLabApi -Path "projects/$encoded/repository/tags?per_page=100")) {
        $name = [string](Get-OptionalObjectPropertyValue -InputObject $tag -PropertyName 'name')
        if ($name) { $refs.Add([pscustomobject]@{ Name = $name; Kind = 'tag'; Commit = [string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $tag -PropertyName 'commit') -PropertyName 'id') }) }
    }
    return @($refs.ToArray())
}

function Get-GitLabProjectVariable {
    <#
    .SYNOPSIS
        Lists project variables, including their environment scopes.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][string]$ProjectPath)

    $encoded = [uri]::EscapeDataString($ProjectPath.Trim().Trim('/'))
    $variables = [System.Collections.Generic.List[object]]::new()
    for ($page = 1; $page -le 100; $page++) {
        $response = @(Invoke-GitLabApi -Path "projects/$encoded/variables?per_page=100&page=$page")
        foreach ($variable in $response) { $variables.Add($variable) }
        if ($response.Count -lt 100) { break }
    }
    return @($variables.ToArray())
}

function Test-GitLabMaskableVariableValue {
    <#
    .SYNOPSIS
        Reports whether a value meets GitLab project variable masking rules.
    .DESCRIPTION
        GitLab only masks single-line values of at least eight characters with no
        whitespace, and rejects values that match the variable's own key or an
        existing project variable name.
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

function Set-GitLabProjectVariable {
    <#
    .SYNOPSIS
        Creates or updates one environment-scoped GitLab project variable.
    .DESCRIPTION
        GitLab masks a variable only when its value meets masking rules. Secrets that
        cannot be masked are stored without masking and a warning is written so the
        operator knows the value is visible to maintainers. Protected is opt-in because
        GitLab protected variables are unavailable on non-protected branches.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][AllowEmptyString()][string]$EnvironmentScope,
        [Parameter(Mandatory)][string]$Name,
        [Parameter()][AllowEmptyString()][string]$Value = '',
        [switch]$Secret,
        [switch]$Protected,
        [switch]$Remove
    )

    $scope = if ([string]::IsNullOrWhiteSpace($EnvironmentScope)) { '*' } else { $EnvironmentScope }
    $target = "$ProjectPath variable $Name ($scope)"
    if (-not $PSCmdlet.ShouldProcess($target, $(if ($Remove) { 'Remove GitLab variable' } else { 'Set GitLab variable' }))) { return }

    $encoded = [uri]::EscapeDataString($ProjectPath.Trim().Trim('/'))
    $allVariables = @(Get-GitLabProjectVariable -ProjectPath $ProjectPath)
    $existing = @($allVariables | Where-Object {
            $variableScope = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'environment_scope')
            if ([string]::IsNullOrWhiteSpace($variableScope)) { $variableScope = '*' }
            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'key') -ieq $Name -and
            $variableScope -ieq $scope
        }) | Select-Object -First 1
    $escapedName = [uri]::EscapeDataString($Name)
    $escapedScope = [uri]::EscapeDataString($scope)
    if ($Remove) {
        if ($null -ne $existing) {
            $null = Invoke-GitLabApi -Path "projects/$encoded/variables/${escapedName}?filter%5Benvironment_scope%5D=$escapedScope" -Method 'DELETE' -AllowNotFound
        }
        return
    }
    $existingNames = @($allVariables | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'key') } | Where-Object { $_ })
    $canMask = $Secret -and (Test-GitLabMaskableVariableValue -Value $Value -Name $Name -ExistingNames $existingNames)
    if ($Secret -and -not $canMask) {
        Write-Warning "GitLab cannot mask variable '$Name' because its value does not meet GitLab masking rules; it is stored without masking."
    }
    $body = @{ key = $Name; value = $Value; environment_scope = $scope; masked = [bool]$canMask; protected = [bool]$Protected; raw = $true }
    if ($null -ne $existing) {
        $body.Remove('key')
        $null = Invoke-GitLabApi -Path "projects/$encoded/variables/${escapedName}?filter%5Benvironment_scope%5D=$escapedScope" -Method 'PUT' -Body $body
    }
    else {
        $null = Invoke-GitLabApi -Path "projects/$encoded/variables" -Method 'POST' -Body $body
    }
}

function Initialize-GitLabEnvironment {
    <#
    .SYNOPSIS
        Ensures a GitLab environment exists and optionally protects it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [string]$ExternalUrl = '',
        [switch]$Protect
    )

    $encoded = [uri]::EscapeDataString($ProjectPath.Trim().Trim('/'))
    $existing = @(Invoke-GitLabApi -Path "projects/$encoded/environments?name=$([uri]::EscapeDataString($EnvironmentName))" -AllowNotFound)
    if ($existing.Count -eq 0) {
        $body = @{ name = $EnvironmentName }
        if (-not [string]::IsNullOrWhiteSpace($ExternalUrl)) { $body['external_url'] = $ExternalUrl }
        $null = Invoke-GitLabApi -Path "projects/$encoded/environments" -Method 'POST' -Body $body
    }
    if ($Protect) {
        $protected = Invoke-GitLabApi -Path "projects/$encoded/protected_environments/$([uri]::EscapeDataString($EnvironmentName))" -AllowNotFound
        if ($null -eq $protected) {
            $null = Invoke-GitLabApi -Path "projects/$encoded/protected_environments" -Method 'POST' -Body @{ name = $EnvironmentName; deploy_access_levels = @(@{ access_level = 40 }) }
        }
    }
}

function Get-GitLabProjectFile {
    <#
    .SYNOPSIS
        Reads a repository file from a GitLab project at an optional ref.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$Path,
        [string]$Ref = ''
    )
    $encoded = [uri]::EscapeDataString($ProjectPath.Trim().Trim('/'))
    $encodedPath = [uri]::EscapeDataString($Path.TrimStart('/'))
    $query = if ([string]::IsNullOrWhiteSpace($Ref)) { '' } else { "?ref=$([uri]::EscapeDataString($Ref))" }
    return Invoke-GitLabApi -Path "projects/$encoded/repository/files/$encodedPath/raw$query" -RawText
}

function New-GitLabMergeRequest {
    <#
    .SYNOPSIS
        Opens a GitLab merge request for a source branch.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Called only while publishing reviewed setup changes through the selected publication plan.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$SourceBranch,
        [Parameter(Mandatory)][string]$TargetBranch,
        [Parameter(Mandatory)][string]$Title,
        [string]$Description = ''
    )
    $encoded = [uri]::EscapeDataString($ProjectPath.Trim().Trim('/'))
    return Invoke-GitLabApi -Path "projects/$encoded/merge_requests" -Method 'POST' -Body @{ source_branch = $SourceBranch; target_branch = $TargetBranch; title = $Title; description = $Description }
}

function Set-GitLabCloneCredential {
    <#
    .SYNOPSIS
        Writes a host-scoped Git authorization header for a temporary GitLab clone.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes temporary credentials only into an ephemeral setup clone that is removed after publication.')]
    param(
        [Parameter(Mandatory)][string]$RepositoryPath,
        [Parameter()][string]$Token = ''
    )

    if ([string]::IsNullOrWhiteSpace($Token)) { $Token = Get-GitLabToken -Optional }
    if ([string]::IsNullOrWhiteSpace($Token)) { return }
    $baseUrl = Get-GitLabBaseUrl
    $ciJobToken = [Environment]::GetEnvironmentVariable('CI_JOB_TOKEN')
    $userName = if (-not [string]::IsNullOrWhiteSpace($ciJobToken) -and $Token -ceq $ciJobToken.Trim()) { 'gitlab-ci-token' } else { 'oauth2' }
    $basic = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes("${userName}:$Token"))
    $gitConfigPath = Join-Path (Join-Path $RepositoryPath '.git') 'config'
    $parent = Split-Path -Parent $gitConfigPath
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) { $null = New-Item -ItemType Directory -Path $parent -Force }
    $existing = if (Test-Path -LiteralPath $gitConfigPath -PathType Leaf) { [System.IO.File]::ReadAllText($gitConfigPath) } else { '' }
    $header = "[http `"$baseUrl/`"]"
    $lines = [System.Collections.Generic.List[string]]::new()
    $skip = $false
    foreach ($line in @($existing -split "`r?`n")) {
        if ($line -match '^\s*\[.+\]\s*$') { $skip = ($line.Trim() -ieq $header) }
        if ($skip) { continue }
        $lines.Add($line)
    }
    $lines.Add($header)
    $lines.Add("`textraheader = AUTHORIZATION: basic $basic")
    [System.IO.File]::WriteAllText($gitConfigPath, (($lines -join "`n").TrimEnd() + "`n"), [System.Text.UTF8Encoding]::new($false))
}

function Invoke-GitLabClone {
    <#
    .SYNOPSIS
        Clones a GitLab project into a temporary working tree.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$Destination,
        [string]$Ref = ''
    )
    $url = "$(Get-GitLabBaseUrl)/$($ProjectPath.Trim().Trim('/')).git"
    $init = & git init --quiet $Destination 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Could not initialize Git clone for '$ProjectPath': $($init -join ' ')" }
    $remote = & git -C $Destination remote add origin $url 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Could not configure origin for '$ProjectPath': $($remote -join ' ')" }
    Set-GitLabCloneCredential -RepositoryPath $Destination
    $fetchRef = if ([string]::IsNullOrWhiteSpace($Ref)) { 'HEAD' } else { $Ref }
    $fetch = & git -C $Destination fetch --quiet --depth 1 origin $fetchRef 2>&1
    if ($LASTEXITCODE -ne 0) {
        $fetch = & git -C $Destination fetch --quiet origin $fetchRef 2>&1
    }
    if ($LASTEXITCODE -ne 0) { throw "Could not fetch '$ProjectPath' at '$fetchRef': $($fetch -join ' ')" }
    $checkout = & git -C $Destination checkout --quiet --detach FETCH_HEAD 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Could not check out '$ProjectPath': $($checkout -join ' ')" }
}

function Publish-GitLabRepoChange {
    <#
    .SYNOPSIS
        Commits generated setup changes in a clone and pushes or opens a merge request.
    .DESCRIPTION
        Uses the configured publication plan. Direct mode pushes to the target branch;
        PullRequest mode pushes a new branch and opens a GitLab merge request. Returns
        the publication result including branch, commit and merge request URL.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryPath,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$BranchName,
        [Parameter(Mandatory)][string]$TargetBranch,
        [Parameter(Mandatory)][string]$CommitMessage,
        [string]$PullRequestTitle = '',
        [string]$PullRequestDescription = '',
        [ValidateSet('Direct', 'PullRequest')][string]$Mode = 'Direct',
        [switch]$NoPush
    )

    $status = @(& git -C $RepositoryPath status --porcelain 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "Could not inspect Git status: $($status -join ' ')" }
    if (@($status | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -eq 0) {
        return [pscustomobject]@{ Published = $false; Mode = $Mode; Branch = $BranchName; Commit = ''; PullRequestUrl = ''; Message = 'No file changes to publish.' }
    }
    $null = & git -C $RepositoryPath config user.email 'alm4dataverse@users.noreply.gitlab.com'
    $null = & git -C $RepositoryPath config user.name 'ALM4Dataverse setup'
    $null = & git -C $RepositoryPath add -A
    if ($LASTEXITCODE -ne 0) { throw 'Could not stage generated setup changes.' }
    $commit = & git -C $RepositoryPath commit --quiet -m $CommitMessage 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Could not commit generated setup changes: $($commit -join ' ')" }
    $head = (& git -C $RepositoryPath rev-parse HEAD).Trim()
    if ($NoPush) {
        return [pscustomobject]@{ Published = $false; Mode = $Mode; Branch = $BranchName; Commit = $head; PullRequestUrl = ''; Message = 'Generated changes are in the working tree.' }
    }
    if ($Mode -eq 'PullRequest') {
        $localBranch = $BranchName
        $null = & git -C $RepositoryPath checkout --quiet -b $localBranch 2>&1
        if ($LASTEXITCODE -ne 0) {
            $null = & git -C $RepositoryPath checkout --quiet $localBranch 2>&1
        }
        $push = & git -C $RepositoryPath push --quiet origin "HEAD:refs/heads/$localBranch" 2>&1
        if ($LASTEXITCODE -ne 0) { throw "Could not push setup branch '$localBranch': $($push -join ' ')" }
        $title = if ([string]::IsNullOrWhiteSpace($PullRequestTitle)) { $CommitMessage } else { $PullRequestTitle }
        $mergeRequest = New-GitLabMergeRequest -ProjectPath $ProjectPath -SourceBranch $localBranch -TargetBranch $TargetBranch -Title $title -Description $PullRequestDescription
        return [pscustomobject]@{ Published = $true; Mode = $Mode; Branch = $localBranch; Commit = $head; PullRequestUrl = [string](Get-OptionalObjectPropertyValue -InputObject $mergeRequest -PropertyName 'web_url'); Message = "Pushed branch '$localBranch' and opened a merge request." }
    }
    $push = & git -C $RepositoryPath push --quiet origin "HEAD:refs/heads/$TargetBranch" 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Could not push setup changes to '$TargetBranch': $($push -join ' ')" }
    return [pscustomobject]@{ Published = $true; Mode = $Mode; Branch = $TargetBranch; Commit = $head; PullRequestUrl = ''; Message = "Pushed setup changes to '$TargetBranch'." }
}
