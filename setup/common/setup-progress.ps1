function ConvertTo-SetupActivityOutputLine {
    # Converts stream records/plain values into escaped, severity-colored markup.
    # Null/whitespace entries yield null; surrounding whitespace is intentionally lost.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()]$Entry
    )

    if ($null -eq $Entry) {
        return $null
    }

    $style = 'white'
    $text = $null

    if ($Entry -is [System.Management.Automation.InformationRecord]) {
        $text = [string]$Entry.MessageData
        $style = 'grey'
    }
    elseif ($Entry -is [System.Management.Automation.WarningRecord]) {
        $text = [string]$Entry.Message
        $style = 'yellow'
    }
    elseif ($Entry -is [System.Management.Automation.VerboseRecord]) {
        $text = [string]$Entry.Message
        $style = 'deepskyblue1'
    }
    elseif ($Entry -is [System.Management.Automation.DebugRecord]) {
        $text = [string]$Entry.Message
        $style = 'mediumpurple3'
    }
    elseif ($Entry -is [System.Management.Automation.ErrorRecord]) {
        $text = [string]$Entry.ToString()
        $style = 'red3_1'
    }
    else {
        $text = [string]$Entry
    }

    if ([string]::IsNullOrWhiteSpace($text)) {
        return $null
    }

    return "[$style]$(ConvertTo-SpectreMarkupLiteral -Text $text.Trim())[/]"
}

function Show-SetupActivityOutputPanel {
    <#
    .SYNOPSIS
        Displays the tail of preformatted activity markup in a panel.
    .PARAMETER Lines
        Trusted markup, normally produced by ConvertTo-SetupActivityOutputLine.
        These strings are not escaped again.
    .PARAMETER MaxLines
        Tail entry count, normally positive; embedded newlines are not split or
        counted. Omitted entries are reported and empty output gets a placeholder.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Heading,
        [Parameter()][string[]]$Lines,
        [Parameter()][int]$MaxLines = 12
    )

    Initialize-SpectreConsole

    $effectiveLines = @($Lines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($effectiveLines.Count -eq 0) {
        $effectiveLines = @('[grey]No additional output was produced for this action.[/]')
    }
    elseif ($effectiveLines.Count -gt $MaxLines) {
        $hiddenCount = $effectiveLines.Count - $MaxLines
        $effectiveLines = @("[grey]... $hiddenCount earlier line(s) omitted ...[/]") + $effectiveLines[($effectiveLines.Count - $MaxLines)..($effectiveLines.Count - 1)]
    }

    $content = [Spectre.Console.Markup]::new(($effectiveLines -join [Environment]::NewLine))
    [Spectre.Console.AnsiConsole]::Write((New-SpectrePanel -Content $content -Header $Heading -BorderColor 'grey42' -Expand))
    [Spectre.Console.AnsiConsole]::WriteLine()
}

function Invoke-WithSpectreStatus {
    <#
    .SYNOPSIS
        Runs a callback under a status spinner with optional output capture.
    .PARAMETER ScriptBlock
        Receives Spectre StatusContext, or null when falling back without a spinner.
    .PARAMETER CaptureOutputInPanel
        Merges streams 2-6, displays strings/stream records, and returns only the last
        non-string result object. With no such result returns null. Once execution
        starts it is never retried automatically in this mode; a post-completion
        display failure returns the stored result instead of repeating the operation.
    .DESCRIPTION
        Back/cancellation exceptions propagate. With capture, a callback failure first
        displays the output captured before the failure and then rethrows, so
        unattended runs still show what the failed operation wrote. Without capture,
        other spinner or
        callback failures fall back to running ScriptBlock with null, which can
        repeat side effects; callers needing at-most-once execution should not rely
        on the uncaptured fallback as a transaction boundary.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'context', Justification = 'Status-context callback argument forwarded into the nested captured-output script block.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Status,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [Parameter()][switch]$CaptureOutputInPanel
    )

    Initialize-SpectreConsole

    $statusExecutionState = @{
        Started = $false
        Completed = $false
        Result = $null
    }

    try {
        $statusDisplay = [Spectre.Console.AnsiConsole]::Status()
        $statusDisplay.AutoRefresh = $true
        $statusDisplay.SpinnerStyle = [Spectre.Console.Style]::Parse('bold deepskyblue1')

        if (-not $CaptureOutputInPanel) {
            return $statusDisplay.Start(
                "[bold deepskyblue1]$(ConvertTo-SpectreMarkupLiteral -Text $Status)[/]",
                [System.Func[Spectre.Console.StatusContext, object]]{
                    param($context)
                    & $ScriptBlock $context
                }
            )
        }

        $capturedLines = [System.Collections.Generic.List[string]]::new()

        $result = $statusDisplay.Start(
            "[bold deepskyblue1]$(ConvertTo-SpectreMarkupLiteral -Text $Status)[/]",
            [System.Func[Spectre.Console.StatusContext, object]]{
                param($context)

                $statusExecutionState.Started = $true
                $capturedOutput = @(& { & $ScriptBlock $context } 6>&1 5>&1 4>&1 3>&1 2>&1)
                $capturedResult = $null
                foreach ($entry in $capturedOutput) {
                    if (
                        $entry -is [System.Management.Automation.InformationRecord] -or
                        $entry -is [System.Management.Automation.WarningRecord] -or
                        $entry -is [System.Management.Automation.VerboseRecord] -or
                        $entry -is [System.Management.Automation.DebugRecord] -or
                        $entry -is [System.Management.Automation.ErrorRecord] -or
                        $entry -is [string]
                    ) {
                        $line = ConvertTo-SetupActivityOutputLine -Entry $entry
                        if (-not [string]::IsNullOrWhiteSpace($line)) {
                            $capturedLines.Add($line)
                        }
                    }
                    else {
                        $capturedResult = $entry
                    }
                }

                $statusExecutionState.Completed = $true
                $statusExecutionState.Result = $capturedResult
                return $capturedResult
            }
        )

        Show-SetupActivityOutputPanel -Heading $Status -Lines $capturedLines
        return $result
    }
    catch {
        if (Test-IsSetupWizardBackException -Exception $_.Exception) {
            throw
        }

        if (Test-IsUserInterruptException -Exception $_.Exception) {
            throw
        }

        if ($CaptureOutputInPanel -and ($statusExecutionState.Started -or $statusExecutionState.Completed)) {
            if ($statusExecutionState.Completed) {
                return $statusExecutionState.Result
            }

            # The operation failed after producing output. Show what it captured so the
            # failure can be diagnosed, then rethrow for the caller's error handling.
            if ($capturedLines.Count -gt 0) {
                Show-SetupActivityOutputPanel -Heading $Status -Lines $capturedLines
            }

            throw
        }

        return & $ScriptBlock $null
    }
}

function Invoke-WithErrorHandling {
    <#
    .SYNOPSIS
        Offers interactive retry, optional skip, or abort after an operation error.
    .DESCRIPTION
        Returns operation output or null when skipped. Retry invokes the operation
        again without rollback, so partial side effects must be handled by callers.
        Back/cancellation exceptions bypass the error menu, and an unattended
        headless run rethrows instead of offering a menu it cannot show.
        Abort or a cancelled
        menu throws a setup-aborted error. When a .NET callback wraps a PowerShell
        failure, the innermost error and its source location are shown when available.
    .PARAMETER StatusMessage
        Nonblank enables Invoke-WithSpectreStatus and its callback/output semantics;
        blank invokes ScriptBlock directly with no positional arguments.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [Parameter(Mandatory)][string]$OperationName,
        [Parameter()][switch]$AllowSkip,
        [Parameter()][string]$StatusMessage,
        [Parameter()][switch]$CaptureOutputInPanel
    )

    while ($true) {
        try {
            if ([string]::IsNullOrWhiteSpace($StatusMessage)) {
                return & $ScriptBlock
            }

            return Invoke-WithSpectreStatus -Status $StatusMessage -ScriptBlock $ScriptBlock -CaptureOutputInPanel:$CaptureOutputInPanel
        }
        catch {
            if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                throw
            }

            if (Test-IsUserInterruptException -Exception $_.Exception) {
                throw
            }

            $headlessMode = Get-Variable -Name 'headlessMode' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
            if ($headlessMode) {
                # An unattended run cannot answer the retry menu, so surface the
                # original error instead of failing later while drawing the prompt.
                throw
            }

            Initialize-SpectreConsole

            $errorLines = @(
                "[bold red]ERROR in $(ConvertTo-SpectreMarkupLiteral -Text $OperationName)[/]",
                "[yellow]Error Type:[/] $(ConvertTo-SpectreMarkupLiteral -Text $_.Exception.GetType().Name)",
                "[yellow]Error Message:[/] $(ConvertTo-SpectreMarkupLiteral -Text $_.Exception.Message)"
            )

            $innerException = $_.Exception.InnerException
            while ($null -ne $innerException -and $null -ne $innerException.InnerException) {
                $innerException = $innerException.InnerException
            }
            if ($innerException) {
                $errorLines += "[yellow]Inner Error Type:[/] $(ConvertTo-SpectreMarkupLiteral -Text $innerException.GetType().Name)"
                $errorLines += "[yellow]Inner Error Message:[/] $(ConvertTo-SpectreMarkupLiteral -Text $innerException.Message)"

                $innerInvocationInfo = $null
                $innerStackTrace = $null
                if ($innerException -is [System.Management.Automation.RuntimeException]) {
                    $innerErrorRecord = $innerException.ErrorRecord
                    if ($innerErrorRecord) {
                        $innerInvocationInfo = $innerErrorRecord.InvocationInfo
                        $innerStackTrace = $innerErrorRecord.ScriptStackTrace
                    }
                }
                if ($innerInvocationInfo -and $innerInvocationInfo.PositionMessage) {
                    $errorLines += "[grey]Inner Location:[/] $(ConvertTo-SpectreMarkupLiteral -Text $innerInvocationInfo.PositionMessage.Trim())"
                }
                if (-not $innerStackTrace) {
                    $innerStackTrace = $innerException.StackTrace
                }
                if ($innerStackTrace) {
                    $errorLines += "[grey]Inner Stack Trace:[/] $(ConvertTo-SpectreMarkupLiteral -Text $innerStackTrace.Trim())"
                }
            }

            if ($_.InvocationInfo.PositionMessage) {
                $errorLines += "[grey]Location:[/] $(ConvertTo-SpectreMarkupLiteral -Text $_.InvocationInfo.PositionMessage.Trim())"
            }

            if ($_.ScriptStackTrace) {
                $errorLines += "[grey]Stack Trace:[/] $(ConvertTo-SpectreMarkupLiteral -Text $_.ScriptStackTrace.Trim())"
            }

            [Spectre.Console.AnsiConsole]::WriteLine()
            [Spectre.Console.AnsiConsole]::Write((New-SpectrePanel -Content ([Spectre.Console.Markup]::new(($errorLines -join [Environment]::NewLine))) -Header 'Setup error' -BorderColor 'red3_1' -Expand -PaddingY 1))
            [Spectre.Console.AnsiConsole]::WriteLine()

            $options = @('Retry')
            if ($AllowSkip) {
                $options += 'Skip (Not Recommended)'
            }
            $options += 'Abort Setup'

            $choice = Select-FromMenu -Title "How would you like to proceed?" -Items $options -PreserveExistingContent

            if ($null -eq $choice) {
                Write-Host "Setup aborted by user." -ForegroundColor Yellow
                throw "Setup aborted by user."
            }

            switch ($options[$choice]) {
                'Retry' {
                    Initialize-SpectreConsole
                    $script:SetupGuidancePanelVisible = $false
                    [Spectre.Console.AnsiConsole]::Clear()
                    Write-Host "Retrying $OperationName..." -ForegroundColor Cyan
                    continue
                }
                'Skip (Not Recommended)' {
                    Write-Host "Skipping $OperationName. This may cause issues later." -ForegroundColor Yellow
                    return $null
                }
                'Abort Setup' {
                    Write-Host "Setup aborted by user." -ForegroundColor Yellow
                    throw "Setup aborted by user after error in $OperationName"
                }
            }
        }
    }
}

function Show-SetupActionOutcomeSummary {
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$ActionOutcomes = @(),
        [Parameter()][AllowEmptyString()][string]$OutcomeMessage = ''
    )

    if (-not [string]::IsNullOrWhiteSpace($OutcomeMessage)) {
        Write-Host $OutcomeMessage -ForegroundColor DarkGray
    }
    if ($ActionOutcomes.Count -eq 0) {
        return
    }

    Write-Host ''
    Write-Host 'Setup action results' -ForegroundColor Cyan
    foreach ($contextGroup in @($ActionOutcomes | Group-Object {
                $contextName = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'GroupName')
                if ([string]::IsNullOrWhiteSpace($contextName)) {
                    $contextName = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Category')
                }
                if ([string]::IsNullOrWhiteSpace($contextName)) {
                    $contextName = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Target')
                }
                $contextName
            })) {
        Write-Host $contextGroup.Name -ForegroundColor White
        foreach ($targetGroup in @($contextGroup.Group | Group-Object {
                    $parentName = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ParentName')
                    if ([string]::IsNullOrWhiteSpace($parentName)) {
                        $parentName = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Target')
                    }
                    $parentName
                })) {
            Write-Host "  $($targetGroup.Name)" -ForegroundColor DarkCyan
            foreach ($item in $targetGroup.Group) {
                $outcomeColor = switch ([string]$item.Outcome) {
                    'Completed' { 'Green' }
                    'Completed during setup' { 'Green' }
                    'Todo for you' { 'Yellow' }
                    'Review only' { 'DarkGray' }
                    'Not run' { 'Yellow' }
                    'Outcome not confirmed' { 'Red' }
                    default { 'Yellow' }
                }
                $operationName = [string](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'OperationName')
                if ([string]::IsNullOrWhiteSpace($operationName)) {
                    $operationName = [string](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'Label')
                }
                Write-Host "    $($item.Outcome): $operationName" -ForegroundColor $outcomeColor
                if (-not [string]::IsNullOrWhiteSpace([string]$item.Summary)) {
                    Write-Host "      $($item.Summary)" -ForegroundColor DarkGray
                }
                if (-not [string]::IsNullOrWhiteSpace([string]$item.Details)) {
                    Write-Host "      $($item.Details)" -ForegroundColor DarkGray
                }
                foreach ($link in @($item.Links)) {
                    Write-Host "      $($link.Label): $($link.Url)" -ForegroundColor Blue
                }
            }
        }
    }
}

function Get-SetupNextStepDetail {
    # Reads the optional sentence that explains a next-step link.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$NextStep)

    if ($NextStep -is [System.Collections.IDictionary]) {
        return [string]$(if ($NextStep.Contains('Detail')) { $NextStep['Detail'] } else { '' })
    }
    if ($null -eq $NextStep -or $NextStep -is [string]) { return '' }
    return [string](Get-OptionalObjectPropertyValue -InputObject $NextStep -PropertyName 'Detail')
}

function Get-SetupFirstReleaseNextStep {
    <#
    .SYNOPSIS
        Lists what to do after setup, in order, for both platforms.
    .PARAMETER PublishResult
        Publication results. Each setup pull request becomes the first thing to do.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$PublishResult = @())

    foreach ($result in @($PublishResult | Where-Object { $null -ne $_ -and $_.Mode -eq 'PullRequest' -and -not [string]::IsNullOrWhiteSpace($_.PullRequestUrl) })) {
        @{
            Label  = "Review and merge the setup pull request for branch '$($result.TargetBranch)'"
            Detail = 'Your new files take effect after you merge it.'
            Url    = $result.PullRequestUrl
        }
    }
    @{
        Label  = 'Get connections ready in each environment'
        Detail = "Share each connection with that environment's app registration, so DEPLOY can turn your flows on. Skip this if your app has no connections."
        Url    = (Get-Alm4DataverseDocUrl -RelativePath 'docs/concepts/settings-and-connections.md#prepare-the-target-connection')
    }
    @{
        Label  = 'Run EXPORT'
        Detail = 'Publish your changes in development first. EXPORT saves your solutions in Git, and BUILD then makes a numbered package.'
        Url    = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/exporting-changes.md')
    }
    @{
        Label  = 'Deploy that build to test'
        Detail = 'Then sign in to test as an ordinary user and complete one real task.'
        Url    = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/deploying.md')
    }
    @{
        Label  = 'Agree how your team will work'
        Detail = 'Decide who exports, reviews and approves before you use this for production.'
        Url    = (Get-Alm4DataverseDocUrl -RelativePath 'docs/concepts/how-your-team-works.md')
    }
}

function Show-SetupCompletionScreen {
    <#
    .SYNOPSIS
        Clears the console and displays completion details and next-step links.
    .PARAMETER NextStepLinks
        URLs as strings, dictionaries or custom objects with Url and optional Label,
        Description or Text (in that precedence). An optional Detail explains the step.
        Entries without URLs are skipped.
    .DESCRIPTION
        Summary and link labels are escaped; URLs are trusted markup targets supplied
        by callers, not validated here. This display does not verify setup success.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Heading,
        [Parameter(Mandatory)][string]$AccessLabel,
        [Parameter(Mandatory)][string]$AccessUrl,
        [Parameter()][System.Collections.IDictionary]$SummaryValues,
        [Parameter()][array]$NextStepLinks,
        [Parameter()][AllowEmptyCollection()][string[]]$NextStepGuidance = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$ActionOutcomes = @(),
        [Parameter()][AllowEmptyString()][string]$OutcomeMessage = ''
    )

    Initialize-SpectreConsole
    $script:SetupGuidancePanelVisible = $false
    [Spectre.Console.AnsiConsole]::Clear()

    Write-SetupDashboard -Message $Heading -IncludeTrailingSpacer

    if ($SummaryValues -and $SummaryValues.Count -gt 0) {
        [Spectre.Console.AnsiConsole]::Write((New-SpectrePanel -Content (New-SpectreInfoGrid -Values $SummaryValues -LabelWidth 18) -Header 'Result summary' -BorderColor 'deepskyblue1' -Expand))
        [Spectre.Console.AnsiConsole]::WriteLine()
    }

    Show-SetupActionOutcomeSummary -ActionOutcomes $ActionOutcomes -OutcomeMessage $OutcomeMessage

    $heroLines = @(
        '[grey]The guided setup has finished and the generated automation assets are ready for review.[/]',
        "[grey]$([string](ConvertTo-SpectreMarkupLiteral -Text $AccessLabel)):[/] [link=$AccessUrl]$AccessUrl[/]"
    )

    [Spectre.Console.AnsiConsole]::Write((New-SpectrePanel -Content ([Spectre.Console.Markup]::new(($heroLines -join [Environment]::NewLine))) -Header 'Ready to open' -BorderColor 'green3_1' -Expand -PaddingY 1))
    [Spectre.Console.AnsiConsole]::WriteLine()

    $guidanceLines = @($NextStepGuidance | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($guidanceLines.Count -gt 0) {
        $guidanceMarkup = @($guidanceLines | ForEach-Object { "- $(ConvertTo-SpectreMarkupLiteral -Text $_)" }) -join [Environment]::NewLine
        [Spectre.Console.AnsiConsole]::Write((New-SpectrePanel -Content ([Spectre.Console.Markup]::new($guidanceMarkup)) -Header 'After this update' -BorderColor 'deepskyblue1' -Expand))
        [Spectre.Console.AnsiConsole]::WriteLine()
    }

    if ($NextStepLinks -and $NextStepLinks.Count -gt 0) {
        $nextStepNumber = 0
        $linkMarkup = @(
            foreach ($nextStep in $NextStepLinks) {
                $nextStepUrl = $null
                $nextStepLabel = $null

                if ($nextStep -is [string]) {
                    $nextStepUrl = $nextStep
                    $nextStepLabel = $nextStep
                }
                elseif ($nextStep -is [System.Collections.IDictionary]) {
                    if ($nextStep.Contains('Url')) {
                        $nextStepUrl = [string]$nextStep['Url']
                    }

                    if ($nextStep.Contains('Label') -and -not [string]::IsNullOrWhiteSpace($nextStep['Label'])) {
                        $nextStepLabel = [string]$nextStep['Label']
                    }
                    elseif ($nextStep.Contains('Description') -and -not [string]::IsNullOrWhiteSpace($nextStep['Description'])) {
                        $nextStepLabel = [string]$nextStep['Description']
                    }
                    elseif ($nextStep.Contains('Text') -and -not [string]::IsNullOrWhiteSpace($nextStep['Text'])) {
                        $nextStepLabel = [string]$nextStep['Text']
                    }
                }
                elseif ($nextStep -is [pscustomobject]) {
                    if ($nextStep.PSObject.Properties.Name -contains 'Url') {
                        $nextStepUrl = [string]$nextStep.Url
                    }

                    if ($nextStep.PSObject.Properties.Name -contains 'Label' -and -not [string]::IsNullOrWhiteSpace($nextStep.Label)) {
                        $nextStepLabel = [string]$nextStep.Label
                    }
                    elseif ($nextStep.PSObject.Properties.Name -contains 'Description' -and -not [string]::IsNullOrWhiteSpace($nextStep.Description)) {
                        $nextStepLabel = [string]$nextStep.Description
                    }
                    elseif ($nextStep.PSObject.Properties.Name -contains 'Text' -and -not [string]::IsNullOrWhiteSpace($nextStep.Text)) {
                        $nextStepLabel = [string]$nextStep.Text
                    }
                }

                if ([string]::IsNullOrWhiteSpace($nextStepUrl)) {
                    continue
                }

                if ([string]::IsNullOrWhiteSpace($nextStepLabel)) {
                    $nextStepLabel = $nextStepUrl
                }

                $nextStepNumber++
                $nextStepMarker = if ($NextStepLinks.Count -gt 1) { "$nextStepNumber." } else { '-' }
                "$nextStepMarker [link=$nextStepUrl]$(ConvertTo-SpectreMarkupLiteral -Text $nextStepLabel)[/]"
                $nextStepDetail = Get-SetupNextStepDetail -NextStep $nextStep
                if (-not [string]::IsNullOrWhiteSpace($nextStepDetail)) { "   [grey]$(ConvertTo-SpectreMarkupLiteral -Text $nextStepDetail)[/]" }
            }
        ) -join [Environment]::NewLine

        try {
            [Spectre.Console.AnsiConsole]::Write((New-SpectrePanel -Content ([Spectre.Console.Markup]::new($linkMarkup)) -Header 'Next steps' -BorderColor 'yellow3' -Expand))
            [Spectre.Console.AnsiConsole]::WriteLine()
        }
        catch {
            # A provider-supplied label or URL can contain markup delimiters. Setup
            # has already completed, so fall back to plain links instead of failing.
            Write-Warning "The next-step links could not be rendered: $($_.Exception.Message)"
            foreach ($nextStep in $NextStepLinks) {
                $url = if ($nextStep -is [System.Collections.IDictionary]) { [string]$nextStep['Url'] } elseif ($nextStep -is [pscustomobject]) { [string]$nextStep.Url } else { [string]$nextStep }
                $label = if ($nextStep -is [System.Collections.IDictionary] -and $nextStep.Contains('Label')) { [string]$nextStep['Label'] } elseif ($nextStep -is [pscustomobject]) { [string]$nextStep.Label } else { $url }
                if (-not [string]::IsNullOrWhiteSpace($url)) {
                    Write-Host "- ${label}: $url"
                }
            }
        }
    }
}
