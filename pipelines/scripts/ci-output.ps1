<#
.SYNOPSIS
    Provider-aware console output and run-summary helpers for pipeline scripts.
.DESCRIPTION
    Detects GitHub Actions, Azure Pipelines or a local host from the process
    environment and emits the matching logging syntax. Dot-source this file before
    calling the Write-AlmCi*, Start-AlmCiGroup, Stop-AlmCiGroup, Add-AlmCiPath and
    Set-AlmCiSecret helpers.
#>

function Get-AlmCiProvider {
    <#
    .SYNOPSIS
        Returns GitHub, AzureDevOps or Local for the current process environment.
    .DESCRIPTION
        GITHUB_ACTIONS=true selects GitHub Actions. Otherwise TF_BUILD=True selects
        Azure Pipelines. Any other combination is a local run.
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
    return 'Local'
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
        default { Write-Host "ERROR: $Message" }
    }
}

function Write-AlmCiSummary {
    <#
    .SYNOPSIS
        Publishes Markdown to the GitHub step summary and/or Azure Pipelines run summary.
    .DESCRIPTION
        Appends to GITHUB_STEP_SUMMARY when set. On Azure Pipelines, writes a temporary
        Markdown file and emits task.uploadsummary. Does nothing when neither summary
        channel is available. The Markdown is written verbatim, so callers should end
        sections with a newline when appending multiple summaries.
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
        Adds a directory to the current job's PATH through GitHub or Azure channels.
    .DESCRIPTION
        The caller is responsible for updating the current process PATH. This helper
        persists the directory for later steps in GitHub Actions or Azure Pipelines.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Directory)

    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_PATH)) {
        $Directory | Out-File -FilePath $env:GITHUB_PATH -Append -Encoding utf8
    }
    if ([string]::Equals([string]$env:TF_BUILD, 'True', [System.StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "##vso[task.prependpath]$Directory"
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
}
