<#
.SYNOPSIS
    Provider-aware console output and run-summary helpers for pipeline scripts.
.DESCRIPTION
    Detects GitHub Actions, Azure Pipelines, GitLab CI or a local host from the
    process environment and emits the matching logging syntax. Dot-source this file
    before calling the Write-AlmCi*, Start-AlmCiGroup, Stop-AlmCiGroup, Add-AlmCiPath,
    Set-AlmCiVariable and Set-AlmCiSecret helpers.
#>

function Get-AlmCiProvider {
    <#
    .SYNOPSIS
        Returns GitHub, AzureDevOps, GitLab or Local for the current process environment.
    .DESCRIPTION
        GITHUB_ACTIONS=true selects GitHub Actions. Otherwise TF_BUILD=True selects
        Azure Pipelines. Otherwise GITLAB_CI=true selects GitLab CI. Any other
        combination is a local run.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if ([string]::Equals([string]$env:GITHUB_ACTIONS, 'true', [System.StringComparison]::OrdinalIgnoreCase)) {
        return 'GitHub'
    }
    if ([string]::Equals([string]$env:TF_BUILD, 'True', [System.StringComparison]::OrdinalIgnoreCase)) {
        return 'AzureDevOps'
    }
    if ([string]::Equals([string]$env:GITLAB_CI, 'true', [System.StringComparison]::OrdinalIgnoreCase)) {
        return 'GitLab'
    }
    return 'Local'
}

function Get-AlmCiGitLabSectionId {
    <#
    .SYNOPSIS
        Builds a GitLab collapsible-section identifier from a display title.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$Title = '')

    $identifier = ([string]$Title -replace '[^A-Za-z0-9_-]+', '_').Trim('_')
    if ([string]::IsNullOrWhiteSpace($identifier)) { $identifier = 'section' }
    if ($identifier.Length -gt 48) { $identifier = $identifier.Substring(0, 48) }
    return $identifier
}

function ConvertTo-AlmCiGitHubEscapedData {
    <#
    .SYNOPSIS
        Escapes message data for a GitHub Actions workflow command.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$Text = '')

    return $Text.Replace('%', '%25').Replace("`r", '%0D').Replace("`n", '%0A')
}

function ConvertTo-AlmCiAzureEscapedData {
    <#
    .SYNOPSIS
        Escapes message data for an Azure Pipelines logging command.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$Text = '')

    return $Text.Replace('%', '%AZP25').Replace("`r", '%0D').Replace("`n", '%0A').Replace(';', '%3B').Replace(']', '%5D')
}

function ConvertTo-AlmCiSingleLine {
    <#
    .SYNOPSIS
        Collapses line breaks so a title or summary cell stays on one line.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Text = '')

    if ($null -eq $Text) { return '' }
    return ((@($Text -split '\r?\n' | ForEach-Object { $_.Trim() }) -join ' ').Trim())
}

function Write-AlmCiInfo {
    <#
    .SYNOPSIS
        Writes a normal informational log line to the host.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Message)

    Write-Host $Message
}

function Write-AlmCiSection {
    <#
    .SYNOPSIS
        Writes a top-level operation heading in the current provider's style.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Title)

    $safeTitle = ConvertTo-AlmCiSingleLine -Text $Title
    switch (Get-AlmCiProvider) {
        'AzureDevOps' { Write-Host "##[section]$safeTitle" }
        'GitHub' { Write-Host "== $safeTitle ==" }
        'GitLab' { Write-Host "`e[1;36m$safeTitle`e[0m" }
        default { Write-Host $safeTitle }
    }
}

function Start-AlmCiGroup {
    <#
    .SYNOPSIS
        Opens a collapsible log group in the current provider's style.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes a CI log marker; it does not change repository or service state.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Title)

    $safeTitle = ConvertTo-AlmCiSingleLine -Text $Title
    switch (Get-AlmCiProvider) {
        'GitHub' { Write-Host "::group::$safeTitle" }
        'AzureDevOps' { Write-Host "##[group] $safeTitle" }
        'GitLab' {
            $timestamp = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            $sectionId = Get-AlmCiGitLabSectionId -Title $safeTitle
            Write-Host "section_start:${timestamp}:${sectionId}`r`e[0K$safeTitle"
        }
        default { Write-Host "--- $safeTitle ---" }
    }
}

function Stop-AlmCiGroup {
    <#
    .SYNOPSIS
        Closes the current log group in the current provider's style.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes a CI log marker; it does not change repository or service state.')]
    [CmdletBinding()]
    param()

    switch (Get-AlmCiProvider) {
        'GitHub' { Write-Host '::endgroup::' }
        'AzureDevOps' { Write-Host '##[endgroup]' }
        'GitLab' {
            $timestamp = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            Write-Host "section_end:${timestamp}`r`e[0K"
        }
        default { }
    }
}

function Write-AlmCiDebug {
    <#
    .SYNOPSIS
        Writes a diagnostic line that CI providers hide unless debug logging is on.
    .DESCRIPTION
        GitHub Actions and Azure Pipelines receive their native debug command so the
        provider controls visibility. Local runs print nothing unless ALM_CI_DEBUG is
        set to true or 1.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Message)

    switch (Get-AlmCiProvider) {
        'GitHub' { Write-Host "::debug::$(ConvertTo-AlmCiGitHubEscapedData -Text $Message)" }
        'AzureDevOps' { Write-Host "##[debug]$(ConvertTo-AlmCiAzureEscapedData -Text $Message)" }
        'GitLab' {
            if ([string]::Equals([string]$env:ALM_CI_DEBUG, 'true', [System.StringComparison]::OrdinalIgnoreCase) -or
                [string]::Equals([string]$env:ALM_CI_DEBUG, '1', [System.StringComparison]::OrdinalIgnoreCase) -or
                [string]::Equals([string]$env:CI_DEBUG_TRACE, 'true', [System.StringComparison]::OrdinalIgnoreCase)) {
                Write-Host "[debug] $Message"
            }
        }
        default {
            if ([string]::Equals([string]$env:ALM_CI_DEBUG, 'true', [System.StringComparison]::OrdinalIgnoreCase) -or
                [string]::Equals([string]$env:ALM_CI_DEBUG, '1', [System.StringComparison]::OrdinalIgnoreCase)) {
                Write-Host "[debug] $Message"
            }
        }
    }
}

function Write-AlmCiWarning {
    <#
    .SYNOPSIS
        Writes a warning line that becomes a provider annotation where supported.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Message)

    switch (Get-AlmCiProvider) {
        'GitHub' { Write-Host "::warning::$(ConvertTo-AlmCiGitHubEscapedData -Text $Message)" }
        'AzureDevOps' { Write-Host "##vso[task.logissue type=warning]$(ConvertTo-AlmCiAzureEscapedData -Text $Message)" }
        'GitLab' { Write-Host "`e[33mWARNING: $Message`e[0m" }
        default { Write-Warning $Message }
    }
}

function Write-AlmCiError {
    <#
    .SYNOPSIS
        Writes an error annotation without throwing, so callers can still add context.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Message)

    switch (Get-AlmCiProvider) {
        'GitHub' { Write-Host "::error::$(ConvertTo-AlmCiGitHubEscapedData -Text $Message)" }
        'AzureDevOps' { Write-Host "##vso[task.logissue type=error]$(ConvertTo-AlmCiAzureEscapedData -Text $Message)" }
        'GitLab' { Write-Host "`e[31mERROR: $Message`e[0m" }
        default { Write-Host "ERROR: $Message" }
    }
}

function Write-AlmCiSummary {
    <#
    .SYNOPSIS
        Publishes Markdown to the GitHub step summary, Azure Pipelines run summary or GitLab summary file.
    .DESCRIPTION
        Appends to GITHUB_STEP_SUMMARY when set. On Azure Pipelines, writes a temporary
        Markdown file and emits task.uploadsummary. On GitLab CI, appends to
        GITLAB_STEP_SUMMARY or CI_PROJECT_DIR/alm4dataverse-summary.md so the generated
        pipeline can publish it as an artifact. Does nothing when no summary channel is
        available. The Markdown is written verbatim, so callers should end sections with
        a newline when appending multiple summaries.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Markdown)

    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_STEP_SUMMARY)) {
        Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value $Markdown -NoNewline -Encoding utf8
    }
    if ([string]::Equals([string]$env:TF_BUILD, 'True', [System.StringComparison]::OrdinalIgnoreCase)) {
        $temporaryRoot = if (-not [string]::IsNullOrWhiteSpace($env:AGENT_TEMPDIRECTORY)) { $env:AGENT_TEMPDIRECTORY } else { [System.IO.Path]::GetTempPath() }
        $summaryPath = Join-Path $temporaryRoot "alm4dataverse-summary-$([guid]::NewGuid().ToString('N')).md"
        Set-Content -LiteralPath $summaryPath -Value $Markdown -NoNewline -Encoding utf8
        Write-Host "##vso[task.uploadsummary]$summaryPath"
    }
    if ([string]::Equals([string]$env:GITLAB_CI, 'true', [System.StringComparison]::OrdinalIgnoreCase)) {
        $gitLabSummaryPath = if (-not [string]::IsNullOrWhiteSpace($env:GITLAB_STEP_SUMMARY)) {
            $env:GITLAB_STEP_SUMMARY
        }
        elseif (-not [string]::IsNullOrWhiteSpace($env:CI_PROJECT_DIR)) {
            Join-Path $env:CI_PROJECT_DIR 'alm4dataverse-summary.md'
        }
        else { '' }
        if (-not [string]::IsNullOrWhiteSpace($gitLabSummaryPath)) {
            Add-Content -LiteralPath $gitLabSummaryPath -Value $Markdown -NoNewline -Encoding utf8
        }
    }
}

function Write-AlmCiSummaryFile {
    <#
    .SYNOPSIS
        Publishes an existing Markdown file to the configured run summaries.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Summary file was not found: $Path"
    }
    $markdown = Get-Content -LiteralPath $Path -Raw
    if ($null -eq $markdown) { $markdown = '' }
    Write-AlmCiSummary -Markdown $markdown
}

function Write-AlmCiOperationSummary {
    <#
    .SYNOPSIS
        Writes a standard operation summary with a status, key fields and optional notes.
    .PARAMETER Operation
        Short uppercase operation name shown as the summary heading, such as BUILD.
    .PARAMETER Status
        Outcome label; Failed and Cancelled receive a prominent warning marker.
    .PARAMETER Fields
        Ordered label/value pairs rendered as a two-column Markdown table.
    .PARAMETER Notes
        Raw Markdown lines appended below the table; callers must only pass safe text.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Operation,
        [Parameter(Mandatory)][string]$Status,
        [Parameter()][System.Collections.IDictionary]$Fields = @{},
        [Parameter()][AllowEmptyCollection()][string[]]$Notes = @()
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("# $Operation")
    $lines.Add('')
    $statusText = switch -Regex ($Status) {
        '^(?i)succeeded|passed|success$' { 'Succeeded' }
        '^(?i)failed|failure|error$' { 'Failed' }
        '^(?i)cancelled|canceled$' { 'Cancelled' }
        default { ConvertTo-AlmCiSingleLine -Text $Status }
    }
    $statusLabel = if ($statusText -eq 'Failed') { '**Failed**' } elseif ($statusText -eq 'Cancelled') { '**Cancelled**' } else { $statusText }
    $lines.Add("**Result:** $statusLabel")
    $lines.Add('')
    if ($Fields.Count -gt 0) {
        $lines.Add('| Item | Value |')
        $lines.Add('| --- | --- |')
        foreach ($key in $Fields.Keys) {
            $value = ConvertTo-AlmCiSingleLine -Text ([string]$Fields[$key] ?? '')
            $escapedValue = $value.Replace('|', '\|')
            $escapedKey = ([string]$key).Replace('|', '\|')
            $lines.Add("| $escapedKey | $escapedValue |")
        }
        $lines.Add('')
    }
    foreach ($note in @($Notes)) {
        if (-not [string]::IsNullOrWhiteSpace($note)) {
            $lines.Add($note)
        }
    }
    if ($lines.Count -gt 0 -and $lines[$lines.Count - 1] -ne '') {
        $lines.Add('')
    }
    Write-AlmCiSummary -Markdown (($lines -join "`n") + "`n")
}

function Add-AlmCiPath {
    <#
    .SYNOPSIS
        Adds a directory to the current job's PATH through GitHub, Azure or GitLab channels.
    .DESCRIPTION
        The caller is responsible for updating the current process PATH. This helper
        persists the directory for later steps in GitHub Actions or Azure Pipelines.
        When a caller sets GITLAB_ENV, it also records PATH in that GitLab dotenv file;
        the generated GitLab job runs all operation scripts in one PowerShell process,
        so its own PATH change already applies to every later script in that job.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Directory)

    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_PATH)) {
        $Directory | Out-File -FilePath $env:GITHUB_PATH -Append -Encoding utf8
    }
    if ([string]::Equals([string]$env:TF_BUILD, 'True', [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "##vso[task.prependpath]$Directory"
    }
    if ([string]::Equals([string]$env:GITLAB_CI, 'true', [System.StringComparison]::OrdinalIgnoreCase) -and
        -not [string]::IsNullOrWhiteSpace($env:GITLAB_ENV)) {
        Add-Content -LiteralPath $env:GITLAB_ENV -Value "PATH=$Directory$([System.IO.Path]::PathSeparator)$([Environment]::GetEnvironmentVariable('PATH'))" -Encoding utf8
    }
}

function Set-AlmCiVariable {
    <#
    .SYNOPSIS
        Sets one non-secret environment variable for the current and later job steps.
    .DESCRIPTION
        Updates the current process and persists the value for later steps through
        GitHub Actions (GITHUB_ENV) or Azure Pipelines task variables. When a caller
        sets GITLAB_ENV it also writes that GitLab dotenv file; the generated GitLab
        job keeps the value in its single PowerShell process. Values must be
        single-line so every channel can carry them without escaping differences.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates process environment variables and the CI job environment file for the current job only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Value
    )

    if ($Value -match '[\r\n]') {
        throw "CI environment variable '$Name' must be a single-line value."
    }
    [System.Environment]::SetEnvironmentVariable($Name, $Value)
    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_ENV)) {
        Add-Content -LiteralPath $env:GITHUB_ENV -Value "$Name=$Value" -Encoding utf8
    }
    if ([string]::Equals([string]$env:TF_BUILD, 'True', [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "##vso[task.setvariable variable=$Name]$(ConvertTo-AlmCiAzureEscapedData -Text $Value)"
    }
    if ([string]::Equals([string]$env:GITLAB_CI, 'true', [System.StringComparison]::OrdinalIgnoreCase) -and
        -not [string]::IsNullOrWhiteSpace($env:GITLAB_ENV)) {
        Add-Content -LiteralPath $env:GITLAB_ENV -Value "$Name=$Value" -Encoding utf8
    }
}

function Set-AlmCiSecret {
    <#
    .SYNOPSIS
        Masks a single-line secret value in the current CI provider.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes a CI masking command; it does not change repository or service state.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Value)

    if ($Value -match '[\r\n]') {
        throw 'Secret values emitted to CI logs must be single-line.'
    }
    if ([string]::Equals([string]$env:GITHUB_ACTIONS, 'true', [System.StringComparison]::OrdinalIgnoreCase) -or
        -not [string]::IsNullOrWhiteSpace($env:GITHUB_ENV)) {
        Write-Host "::add-mask::$($Value.Replace('%', '%25'))"
    }
    elseif ([string]::Equals([string]$env:TF_BUILD, 'True', [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "##vso[task.setsecret]$(ConvertTo-AlmCiAzureEscapedData -Text $Value)"
    }
    # GitLab masks values configured as masked project, group or environment
    # variables. It has no runtime masking command, so there is nothing to emit.
}

function Get-AlmCiTimingPath {
    <#
    .SYNOPSIS
        Selects the shared phase timing file for the current run.
    .DESCRIPTION
        ALM_TIMING_FILE lets callers combine build and validation deployment timings
        into one file outside the published artifact. Otherwise the supplied
        DefaultPath is used; an empty default disables timing writes.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$DefaultPath = '')

    if (-not [string]::IsNullOrWhiteSpace($env:ALM_TIMING_FILE)) {
        return [string]$env:ALM_TIMING_FILE
    }
    return $DefaultPath
}

function Format-AlmCiDuration {
    <#
    .SYNOPSIS
        Formats seconds for phase timing tables.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][double]$Seconds)

    if ($Seconds -ge 3600) {
        return ('{0}h {1:00}m {2:00}s' -f [math]::Floor($Seconds / 3600), [math]::Floor(($Seconds % 3600) / 60), [math]::Floor($Seconds % 60))
    }
    if ($Seconds -ge 60) {
        return ('{0}m {1:00}s' -f [math]::Floor($Seconds / 60), [math]::Floor($Seconds % 60))
    }
    return ('{0:0.0}s' -f $Seconds)
}

function Read-AlmCiTimingState {
    <#
    .SYNOPSIS
        Reads phase timing entries and tolerates a missing or malformed file.
    .DESCRIPTION
        Timing is diagnostic; an unreadable timing file must not stop a build or
        deployment. Relative timestamps are stored in the file as ISO 8601 UTC.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Path)

    $entries = [System.Collections.Generic.List[object]]::new()
    $nextOrder = 0
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        try {
            $raw = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
            if (-not [string]::IsNullOrWhiteSpace($raw)) {
                $parsed = $raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                if ($parsed -is [System.Collections.IDictionary] -and $parsed.Contains('entries') -and $null -ne $parsed['entries']) {
                    foreach ($item in @($parsed['entries'])) {
                        if ($item -isnot [System.Collections.IDictionary]) { continue }
                        $order = if ($item.Contains('order') -and $null -ne $item['order']) { [int]$item['order'] } else { $entries.Count }
                        $startedValue = if ($item.Contains('startedAt')) { $item['startedAt'] } else { $null }
                        $completedValue = if ($item.Contains('completedAt')) { $item['completedAt'] } else { $null }
                        $entry = [ordered]@{
                            order       = $order
                            name        = [string]$item['name']
                            scope       = [string]$item['scope']
                            category    = [string]$item['category']
                            status      = if ($item.Contains('status')) { [string]$item['status'] } else { 'Succeeded' }
                            startedAt   = if ($startedValue -is [DateTime]) { $startedValue.ToUniversalTime().ToString('o') } else { [string]$startedValue }
                            completedAt = if ($completedValue -is [DateTime]) { $completedValue.ToUniversalTime().ToString('o') } else { [string]$completedValue }
                            seconds     = if ($item.Contains('seconds') -and $null -ne $item['seconds']) { [double]$item['seconds'] } else { 0 }
                            detail      = if ($item.Contains('detail')) { [string]$item['detail'] } else { '' }
                        }
                        $entries.Add($entry)
                        if ($order -ge $nextOrder) { $nextOrder = $order + 1 }
                    }
                }
            }
        }
        catch {
            $entries.Clear()
            $nextOrder = 0
        }
    }

    return [pscustomobject]@{
        Path      = $Path
        Entries   = $entries
        NextOrder = $nextOrder
    }
}

function Save-AlmCiTimingState {
    <#
    .SYNOPSIS
        Atomically writes phase timing entries as JSON.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$State)

    $directory = Split-Path -Parent $State.Path
    $document = [ordered]@{
        schemaVersion = 1
        entries       = @($State.Entries.ToArray())
    }
    $json = $document | ConvertTo-Json -Depth 10
    $temporaryPath = "$($State.Path).$([guid]::NewGuid().ToString('N')).tmp"
    try {
        if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory -PathType Container)) {
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }
        [System.IO.File]::WriteAllText($temporaryPath, $json, [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::Move($temporaryPath, $State.Path, $true)
    }
    catch {
        # Timing is diagnostic; an unwritable location must not fail the operation
        # or replace the real failure in an outer finally block.
        Write-AlmCiWarning "Could not write phase timings to '$($State.Path)': $($_.Exception.Message)"
    }
    finally {
        try {
            if (Test-Path -LiteralPath $temporaryPath -PathType Leaf) {
                Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
            }
        }
        catch {
            $null = $_
        }
    }
}

function Add-AlmCiTimingEntry {
    <#
    .SYNOPSIS
        Appends one completed phase timing entry to the shared timing file.
    .PARAMETER Path
        Timing JSON path; blank disables recording.
    .PARAMETER Name
        Human-readable phase name shown in the summary.
    .PARAMETER Category
        Optional grouping label such as Build, Validation or Publication.
    .PARAMETER Scope
        Optional run scope such as Build, Baseline deployment or Candidate deployment.
    .PARAMETER Status
        Succeeded, Failed or Skipped outcome for the phase.
    .PARAMETER Seconds
        Non-negative elapsed seconds.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyString()][string]$Path = '',
        [Parameter(Mandatory)][string]$Name,
        [Parameter()][AllowEmptyString()][string]$Category = '',
        [Parameter()][AllowEmptyString()][string]$Scope = '',
        [Parameter()][ValidateSet('Succeeded', 'Failed', 'Skipped')][string]$Status = 'Succeeded',
        [Parameter()][AllowNull()][Nullable[datetime]]$StartedAt = $null,
        [Parameter()][AllowNull()][Nullable[datetime]]$CompletedAt = $null,
        [Parameter(Mandatory)][double]$Seconds,
        [Parameter()][AllowEmptyString()][string]$Detail = ''
    )

    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    if ([double]::IsNaN($Seconds) -or [double]::IsInfinity($Seconds) -or $Seconds -lt 0) { $Seconds = 0 }
    $state = Read-AlmCiTimingState -Path $Path
    $completed = if ($null -ne $CompletedAt) { [DateTime]$CompletedAt } else { [DateTime]::UtcNow }
    $started = if ($null -ne $StartedAt) { [DateTime]$StartedAt } else { $completed.AddSeconds(-$Seconds) }
    $entry = [ordered]@{
        order       = [int]$state.NextOrder
        name        = $Name
        scope       = $Scope
        category    = $Category
        status      = $Status
        startedAt   = $started.ToUniversalTime().ToString('o')
        completedAt = $completed.ToUniversalTime().ToString('o')
        seconds     = [math]::Round($Seconds, 3)
        detail      = $Detail
    }
    $state.Entries.Add($entry)
    Save-AlmCiTimingState -State $state
}

function Start-AlmCiTimingPhase {
    <#
    .SYNOPSIS
        Starts a stopwatch-backed phase timing entry.
    .DESCRIPTION
        Returns $null when no timing path is available so callers can wrap phases
        without optional-timing branches. Stop-AlmCiTimingPhase records the entry
        once; stopping a completed or null timer is a no-op.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts an in-memory diagnostic stopwatch only; no repository or target state changes.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter()][AllowEmptyString()][string]$Category = '',
        [Parameter()][AllowEmptyString()][string]$Detail = '',
        [Parameter()][AllowEmptyString()][string]$Path = '',
        [Parameter()][AllowEmptyString()][string]$Scope = ''
    )

    $resolvedPath = if ([string]::IsNullOrWhiteSpace($Path)) { Get-AlmCiTimingPath } else { $Path }
    if ([string]::IsNullOrWhiteSpace($resolvedPath)) { return $null }
    return [pscustomobject]@{
        Name         = $Name
        Category     = $Category
        Detail       = $Detail
        Path         = $resolvedPath
        Scope        = $Scope
        StartedAtUtc = [DateTime]::UtcNow
        Stopwatch    = [System.Diagnostics.Stopwatch]::StartNew()
        Recorded     = $false
    }
}

function Stop-AlmCiTimingPhase {
    <#
    .SYNOPSIS
        Stops one phase timer and appends its duration to the timing file.
    .PARAMETER Timer
        Object returned by Start-AlmCiTimingPhase; null is ignored.
    .PARAMETER Status
        Succeeded, Failed or Skipped outcome. Callers commonly derive it from $?
        in a finally block so failed phases still appear in the breakdown.
    .PARAMETER Detail
        Optional replacement detail; omitted keeps the detail supplied at start.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stops an in-memory diagnostic stopwatch and writes a local timing summary file only.')]
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$Timer,
        [Parameter()][ValidateSet('Succeeded', 'Failed', 'Skipped')][string]$Status = 'Succeeded',
        [Parameter()][AllowEmptyString()][string]$Detail = ''
    )

    if ($null -eq $Timer -or [bool]$Timer.Recorded) { return }
    $Timer.Stopwatch.Stop()
    $Timer.Recorded = $true
    $effectiveDetail = if ([string]::IsNullOrWhiteSpace($Detail)) { [string]$Timer.Detail } else { $Detail }
    Add-AlmCiTimingEntry -Path $Timer.Path -Name $Timer.Name -Category $Timer.Category -Scope $Timer.Scope `
        -Status $Status -StartedAt $Timer.StartedAtUtc -CompletedAt ([DateTime]::UtcNow) `
        -Seconds $Timer.Stopwatch.Elapsed.TotalSeconds -Detail $effectiveDetail
}

function Get-AlmCiTimingMarkdown {
    <#
    .SYNOPSIS
        Renders recorded phase timings as a Markdown table.
    .DESCRIPTION
        Returns an empty array when no timing file or entries exist. Values are
        collapsed to single lines and pipe characters are escaped so the table
        remains readable in CI job summaries.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Empty timing tables return PowerShell''s empty pipeline; callers consume only string lines.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowEmptyString()][string]$Path = '',
        [Parameter()][AllowEmptyString()][string]$Heading = 'Phase timings'
    )

    $resolvedPath = if ([string]::IsNullOrWhiteSpace($Path)) { Get-AlmCiTimingPath } else { $Path }
    if ([string]::IsNullOrWhiteSpace($resolvedPath)) { return @() }
    $state = Read-AlmCiTimingState -Path $resolvedPath
    if ($state.Entries.Count -eq 0) { return @() }

    $lines = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($Heading)) {
        $lines.Add("## $Heading")
        $lines.Add('')
    }
    $lines.Add('| Phase | Scope | Status | Duration | Detail |')
    $lines.Add('| --- | --- | --- | ---: | --- |')
    foreach ($entry in @($state.Entries.ToArray() | Sort-Object { $_.order })) {
        $cells = @(
            [string]$entry.name
            [string]$entry.scope
            [string]$entry.status
            Format-AlmCiDuration -Seconds ([double]$entry.seconds)
            [string]$entry.detail
        ) | ForEach-Object {
            (ConvertTo-AlmCiSingleLine -Text $_).Replace('|', '\|')
        }
        $lines.Add("| $($cells -join ' | ') |")
    }
    return @($lines.ToArray())
}

function Write-AlmCiTimingSummary {
    <#
    .SYNOPSIS
        Prints the recorded phase timing table to the current operation log.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyString()][string]$Path = '',
        [Parameter()][AllowEmptyString()][string]$Title = 'Phase timings'
    )

    $resolvedPath = if ([string]::IsNullOrWhiteSpace($Path)) { Get-AlmCiTimingPath } else { $Path }
    if ([string]::IsNullOrWhiteSpace($resolvedPath)) { return }
    $markdown = @(Get-AlmCiTimingMarkdown -Path $resolvedPath -Heading '')
    if ($markdown.Count -eq 0) { return }
    Write-AlmCiSection -Title $Title
    foreach ($line in $markdown) {
        Write-Host $line
    }
}
