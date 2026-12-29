function Test-SetupGeneratedFileContentUnchanged {
    <#
    .SYNOPSIS
        Treats generated text as unchanged when only representation differs.
    .DESCRIPTION
        Line-ending differences are ignored for every text file. For alm-config.psd1
        the complete data is compared semantically, so reordered keys, different
        quoting and comments do not count as a configuration change. A file that
        cannot be imported is compared as text so a broken or newly replaced
        configuration is still reported.
    .PARAMETER RelativePath
        Repository-relative path that selects the comparison rules.
    .PARAMETER BeforeContent
        Existing file text.
    .PARAMETER AfterContent
        Generated file text.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter()][AllowNull()][string]$BeforeContent,
        [Parameter()][AllowNull()][string]$AfterContent
    )

    $normalizeLineEnding = { param($Text) [regex]::Replace([string]$Text, "`r`n|`n|`r", "`n") }
    $normalizedBefore = & $normalizeLineEnding $BeforeContent
    $normalizedAfter = & $normalizeLineEnding $AfterContent
    if ([string]::Equals($normalizedBefore, $normalizedAfter, [System.StringComparison]::Ordinal)) {
        return $true
    }

    if ([System.IO.Path]::GetFileName($RelativePath) -ine 'alm-config.psd1') {
        return $false
    }

    try {
        $beforeConfiguration = ConvertFrom-AlmConfigContentForSetup -ConfigContent $BeforeContent
        $afterConfiguration = ConvertFrom-AlmConfigContentForSetup -ConfigContent $AfterContent
    }
    catch {
        Write-Verbose "Comparing '$RelativePath' as text because it could not be imported: $($_.Exception.Message)"
        return $false
    }

    return Test-SetupConfigurationDataEqual -Left $beforeConfiguration -Right $afterConfiguration
}

function Set-SetupGeneratedTextFile {
    <#
    .SYNOPSIS
        Writes generated text only when the existing content really differs.
    .DESCRIPTION
        Preview ignores line-ending-only differences, so Apply must do the same.
        When the existing file already matches after line-ending normalization, its
        bytes are left untouched and no change is staged. Returns true when the file
        was written and false when it already matched.
    .PARAMETER Path
        Destination file path. The caller owns directory creation and ShouldProcess.
    .PARAMETER Content
        Generated text to write.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Callers own the approved setup mutation and this helper only skips representation-only writes.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Content
    )

    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $existingContent = [System.IO.File]::ReadAllText($Path)
        if (Test-SetupGeneratedFileContentUnchanged `
                -RelativePath ([System.IO.Path]::GetFileName($Path)) `
                -BeforeContent $existingContent `
                -AfterContent $Content) {
            return $false
        }
    }

    Set-Content -LiteralPath $Path -Value $Content -NoNewline
    return $true
}

function Get-SetupRepositoryFileChange {
    <#
    .SYNOPSIS
        Compares generated setup files with the selected repository tree.
    .DESCRIPTION
        Only inspects the supplied relative paths and returns added, modified, and
        deleted text files with their before and after contents. Line-ending-only
        differences and an alm-config.psd1 that only reorders or requotes the same
        data are not reported as changes.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$PreviewRoot,
        [Parameter(Mandatory)][string[]]$RelativePaths
    )

    foreach ($root in @($RepositoryRoot, $PreviewRoot)) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) {
            throw "Setup comparison root not found: $root"
        }
    }

    $repositoryPrefix = [System.IO.Path]::GetFullPath($RepositoryRoot).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
    $previewPrefix = [System.IO.Path]::GetFullPath($PreviewRoot).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
    $repositoryFiles = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
    $previewFiles = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)

    foreach ($relativeRoot in $RelativePaths) {
        if ([string]::IsNullOrWhiteSpace($relativeRoot) -or
            [System.IO.Path]::IsPathRooted($relativeRoot) -or
            $relativeRoot -match '(^|[\\/])\.\.([\\/]|$)') {
            throw "Invalid setup comparison path: '$relativeRoot'"
        }

        foreach ($rootDefinition in @(
                [pscustomobject]@{ BasePath = $RepositoryRoot; Prefix = $repositoryPrefix; Files = $repositoryFiles }
                [pscustomobject]@{ BasePath = $PreviewRoot; Prefix = $previewPrefix; Files = $previewFiles }
            )) {
            $path = Join-Path $rootDefinition.BasePath $relativeRoot
            $items = if (Test-Path -LiteralPath $path -PathType Leaf) {
                @(Get-Item -LiteralPath $path -ErrorAction Stop)
            }
            elseif (Test-Path -LiteralPath $path -PathType Container) {
                @(Get-ChildItem -LiteralPath $path -Recurse -File -Force -ErrorAction Stop)
            }
            else {
                @()
            }

            foreach ($item in $items) {
                $relativePath = $item.FullName.Substring($rootDefinition.Prefix.Length).Replace('\', '/')
                $rootDefinition.Files[$relativePath] = $item.FullName
            }
        }
    }

    $allPaths = @($repositoryFiles.Keys) + @($previewFiles.Keys)
    $changes = [System.Collections.Generic.List[object]]::new()
    foreach ($relativePath in @($allPaths | Sort-Object -Unique -CaseSensitive)) {
        $hasBefore = $repositoryFiles.ContainsKey($relativePath)
        $hasAfter = $previewFiles.ContainsKey($relativePath)
        $beforePath = if ($hasBefore) { $repositoryFiles[$relativePath] } else { $null }
        $afterPath = if ($hasAfter) { $previewFiles[$relativePath] } else { $null }
        $status = if (-not $hasBefore) {
            'Added'
        }
        elseif (-not $hasAfter) {
            'Deleted'
        }
        else {
            $beforeHash = (Get-FileHash -LiteralPath $beforePath -Algorithm SHA256 -ErrorAction Stop).Hash
            $afterHash = (Get-FileHash -LiteralPath $afterPath -Algorithm SHA256 -ErrorAction Stop).Hash
            if ($beforeHash -ceq $afterHash) {
                continue
            }
            'Modified'
        }

        $beforeContent = if ($hasBefore) { [System.IO.File]::ReadAllText($beforePath) } else { $null }
        $afterContent = if ($hasAfter) { [System.IO.File]::ReadAllText($afterPath) } else { $null }
        # Git may check out text with different line endings than the generator emits,
        # and a reordered alm-config.psd1 still describes the same configuration. Neither
        # is a real change, so do not plan or display it as one.
        if ($status -eq 'Modified' -and
            (Test-SetupGeneratedFileContentUnchanged `
                -RelativePath $relativePath `
                -BeforeContent $beforeContent `
                -AfterContent $afterContent)) {
            continue
        }
        $changes.Add([pscustomobject]@{
                Path          = $relativePath
                Status        = $status
                BeforeContent = $beforeContent
                AfterContent  = $afterContent
            })
    }

    return $changes.ToArray()
}

function Add-SetupSideBySideChangeBlock {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Rows,
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$DeletedLines,
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$AddedLines
    )

    $pairedCount = [Math]::Min($DeletedLines.Count, $AddedLines.Count)
    for ($index = 0; $index -lt $pairedCount; $index++) {
        $Rows.Add([pscustomobject]@{
                Type      = 'Modified'
                LeftText  = $DeletedLines[$index]
                RightText = $AddedLines[$index]
            })
    }

    for ($index = $pairedCount; $index -lt $DeletedLines.Count; $index++) {
        $Rows.Add([pscustomobject]@{
                Type      = 'Deleted'
                LeftText  = $DeletedLines[$index]
                RightText = ''
            })
    }

    for ($index = $pairedCount; $index -lt $AddedLines.Count; $index++) {
        $Rows.Add([pscustomobject]@{
                Type      = 'Added'
                LeftText  = ''
                RightText = $AddedLines[$index]
            })
    }
}

function Get-SetupSideBySideDiffRow {
    <#
    .SYNOPSIS
        Aligns two file contents into side-by-side context and change rows.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][string]$BeforeContent,
        [Parameter()][AllowNull()][string]$AfterContent
    )

    $beforeLines = [string[]]@()
    if ($null -ne $BeforeContent -and $BeforeContent.Length -gt 0) {
        $beforeLines = [System.Text.RegularExpressions.Regex]::Split($BeforeContent, '\r\n|\n|\r')
    }
    $afterLines = [string[]]@()
    if ($null -ne $AfterContent -and $AfterContent.Length -gt 0) {
        $afterLines = [System.Text.RegularExpressions.Regex]::Split($AfterContent, '\r\n|\n|\r')
    }

    $rows = [System.Collections.Generic.List[object]]::new()
    $prefixCount = 0
    while (
        $prefixCount -lt $beforeLines.Count -and
        $prefixCount -lt $afterLines.Count -and
        [string]::Equals($beforeLines[$prefixCount], $afterLines[$prefixCount], [StringComparison]::Ordinal)
    ) {
        $rows.Add([pscustomobject]@{
                Type      = 'Context'
                LeftText  = $beforeLines[$prefixCount]
                RightText = $afterLines[$prefixCount]
            })
        $prefixCount++
    }

    $suffixCount = 0
    while (
        $suffixCount -lt ($beforeLines.Count - $prefixCount) -and
        $suffixCount -lt ($afterLines.Count - $prefixCount) -and
        [string]::Equals(
            $beforeLines[$beforeLines.Count - $suffixCount - 1],
            $afterLines[$afterLines.Count - $suffixCount - 1],
            [StringComparison]::Ordinal
        )
    ) {
        $suffixCount++
    }

    $beforeMiddleCount = $beforeLines.Count - $prefixCount - $suffixCount
    $afterMiddleCount = $afterLines.Count - $prefixCount - $suffixCount
    $matrixCellCount = ([long]$beforeMiddleCount + 1) * ([long]$afterMiddleCount + 1)
    if ($matrixCellCount -le 4000000) {
        # Store the matrix in one flat array: Windows PowerShell 5.1 cannot parse a
        # comma index such as $lengths[$row, $column], and the release installer is
        # syntax-checked with that parser even though setup itself requires 7.2+.
        $afterWidth = $afterMiddleCount + 1
        $lengths = [int[]]::new(($beforeMiddleCount + 1) * $afterWidth)
        for ($beforeIndex = $beforeMiddleCount - 1; $beforeIndex -ge 0; $beforeIndex--) {
            for ($afterIndex = $afterMiddleCount - 1; $afterIndex -ge 0; $afterIndex--) {
                $cellIndex = $beforeIndex * $afterWidth + $afterIndex
                $downIndex = ($beforeIndex + 1) * $afterWidth + $afterIndex
                $rightIndex = $cellIndex + 1
                $beforeLine = $beforeLines[$prefixCount + $beforeIndex]
                $afterLine = $afterLines[$prefixCount + $afterIndex]
                if ([string]::Equals($beforeLine, $afterLine, [StringComparison]::Ordinal)) {
                    $lengths[$cellIndex] = $lengths[$downIndex + 1] + 1
                }
                else {
                    $lengths[$cellIndex] = [Math]::Max($lengths[$downIndex], $lengths[$rightIndex])
                }
            }
        }

        $operations = [System.Collections.Generic.List[object]]::new()
        $beforeIndex = 0
        $afterIndex = 0
        while ($beforeIndex -lt $beforeMiddleCount -or $afterIndex -lt $afterMiddleCount) {
            if (
                $beforeIndex -lt $beforeMiddleCount -and
                $afterIndex -lt $afterMiddleCount -and
                [string]::Equals(
                    $beforeLines[$prefixCount + $beforeIndex],
                    $afterLines[$prefixCount + $afterIndex],
                    [StringComparison]::Ordinal
                )
            ) {
                $operations.Add([pscustomobject]@{
                        Type      = 'Context'
                        LeftText  = $beforeLines[$prefixCount + $beforeIndex]
                        RightText = $afterLines[$prefixCount + $afterIndex]
                    })
                $beforeIndex++
                $afterIndex++
            }
            elseif (
                $afterIndex -lt $afterMiddleCount -and
                (
                    $beforeIndex -ge $beforeMiddleCount -or
                    $lengths[$beforeIndex * $afterWidth + $afterIndex + 1] -ge
                    $lengths[($beforeIndex + 1) * $afterWidth + $afterIndex]
                )
            ) {
                $operations.Add([pscustomobject]@{
                        Type      = 'Added'
                        LeftText  = ''
                        RightText = $afterLines[$prefixCount + $afterIndex]
                    })
                $afterIndex++
            }
            else {
                $operations.Add([pscustomobject]@{
                        Type      = 'Deleted'
                        LeftText  = $beforeLines[$prefixCount + $beforeIndex]
                        RightText = ''
                    })
                $beforeIndex++
            }
        }

        $deletedLines = [System.Collections.Generic.List[string]]::new()
        $addedLines = [System.Collections.Generic.List[string]]::new()
        foreach ($operation in $operations) {
            if ($operation.Type -eq 'Context') {
                Add-SetupSideBySideChangeBlock -Rows $rows -DeletedLines $deletedLines.ToArray() -AddedLines $addedLines.ToArray()
                $deletedLines.Clear()
                $addedLines.Clear()
                $rows.Add($operation)
            }
            elseif ($operation.Type -eq 'Deleted') {
                $deletedLines.Add([string]$operation.LeftText)
            }
            else {
                $addedLines.Add([string]$operation.RightText)
            }
        }
        Add-SetupSideBySideChangeBlock -Rows $rows -DeletedLines $deletedLines.ToArray() -AddedLines $addedLines.ToArray()
    }
    else {
        $deletedLines = [string[]]@()
        if ($beforeMiddleCount -gt 0) {
            $deletedLines = $beforeLines[$prefixCount..($prefixCount + $beforeMiddleCount - 1)]
        }
        $addedLines = [string[]]@()
        if ($afterMiddleCount -gt 0) {
            $addedLines = $afterLines[$prefixCount..($prefixCount + $afterMiddleCount - 1)]
        }
        Add-SetupSideBySideChangeBlock -Rows $rows -DeletedLines $deletedLines -AddedLines $addedLines
    }

    for ($suffixIndex = $suffixCount; $suffixIndex -gt 0; $suffixIndex--) {
        $beforeLine = $beforeLines[$beforeLines.Count - $suffixIndex]
        $afterLine = $afterLines[$afterLines.Count - $suffixIndex]
        $rows.Add([pscustomobject]@{
                Type      = 'Context'
                LeftText  = $beforeLine
                RightText = $afterLine
            })
    }

    return $rows.ToArray()
}

function Get-SetupDiffTextSegment {
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowEmptyString()][string]$Text = '',
        [Parameter(Mandatory)][ValidateRange(1, 10000)][int]$Width
    )

    $expandedText = $Text.Replace("`t", '    ')
    $segments = [System.Collections.Generic.List[string]]::new()
    if ($expandedText.Length -eq 0) {
        $segments.Add('')
    }
    else {
        for ($offset = 0; $offset -lt $expandedText.Length; $offset += $Width) {
            $segmentLength = [Math]::Min($Width, $expandedText.Length - $offset)
            $segments.Add($expandedText.Substring($offset, $segmentLength))
        }
    }

    return $segments.ToArray()
}

function Read-SetupDiffViewerKey {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return [string]([Console]::ReadKey($true).Key)
}

function Get-SetupDiffNextStartIndex {
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][int]$CurrentStartIndex,
        [Parameter(Mandatory)][int]$PageSize,
        [Parameter(Mandatory)][int]$RowCount,
        [Parameter(Mandatory)][string]$Key
    )

    $maximumStartIndex = [Math]::Max($RowCount - $PageSize, 0)
    switch ($Key) {
        'UpArrow' { return [Math]::Max($CurrentStartIndex - 1, 0) }
        'DownArrow' { return [Math]::Min($CurrentStartIndex + 1, $maximumStartIndex) }
        'PageUp' { return [Math]::Max($CurrentStartIndex - $PageSize, 0) }
        'PageDown' { return [Math]::Min($CurrentStartIndex + $PageSize, $maximumStartIndex) }
        'Home' { return 0 }
        'End' { return $maximumStartIndex }
        default { return [Math]::Min([Math]::Max($CurrentStartIndex, 0), $maximumStartIndex) }
    }
}

function Show-SetupFileChangeSummary {
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$FileChanges = @()
    )

    Initialize-SpectreConsole
    $addedCount = @($FileChanges | Where-Object { $_.Status -eq 'Added' }).Count
    $modifiedCount = @($FileChanges | Where-Object { $_.Status -eq 'Modified' }).Count
    $deletedCount = @($FileChanges | Where-Object { $_.Status -eq 'Deleted' }).Count
    [Spectre.Console.AnsiConsole]::MarkupLine(
        "[bold]Repository files:[/] [green]$addedCount added[/], [yellow]$modifiedCount modified[/], [red]$deletedCount deleted[/]"
    )

    if ($FileChanges.Count -eq 0) {
        [Spectre.Console.AnsiConsole]::MarkupLine('[green]No repository files need changes.[/]')
        return
    }

    foreach ($change in @($FileChanges | Sort-Object Path -CaseSensitive)) {
        $statusColor = switch ($change.Status) {
            'Added' { 'green' }
            'Modified' { 'yellow' }
            'Deleted' { 'red' }
            default { 'grey' }
        }
        $literalPath = ConvertTo-SpectreMarkupLiteral -Text ([string]$change.Path)
        [Spectre.Console.AnsiConsole]::MarkupLine("[$statusColor]$($change.Status): $literalPath[/]")
    }
}

function Show-SetupResourceChangeSummary {
    <#
    .SYNOPSIS
        Lists the external resource changes deferred until setup is applied.
    .DESCRIPTION
        Details are descriptive plans; sensitive credential values must never be included.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$ResourceChanges = @(),
        [Parameter()][string]$Note = 'Resources already provisioned earlier to support setup are excluded.'
    )

    Initialize-SpectreConsole
    [Spectre.Console.AnsiConsole]::MarkupLine("[bold]Deferred external resource changes: $($ResourceChanges.Count)[/]")
    if ($ResourceChanges.Count -eq 0) {
        [Spectre.Console.AnsiConsole]::MarkupLine('[green]No external resources will be modified by this operation.[/]')
    }

    for ($index = 0; $index -lt $ResourceChanges.Count; $index++) {
        $change = $ResourceChanges[$index]
        foreach ($propertyName in @('Action', 'Resource', 'Target')) {
            if ($change.PSObject.Properties.Name -notcontains $propertyName -or [string]::IsNullOrWhiteSpace([string]$change.$propertyName)) {
                throw "Resource change at index $index is missing required '$propertyName' text."
            }
        }

        $action = ConvertTo-SpectreMarkupLiteral -Text ([string]$change.Action)
        $resource = ConvertTo-SpectreMarkupLiteral -Text ([string]$change.Resource)
        $target = ConvertTo-SpectreMarkupLiteral -Text ([string]$change.Target)
        [Spectre.Console.AnsiConsole]::MarkupLine("[cyan]$action[/] [bold]$resource[/] [grey]($target)[/]")
        if (-not [string]::IsNullOrWhiteSpace([string]$change.Details)) {
            $details = ConvertTo-SpectreMarkupLiteral -Text ([string]$change.Details)
            [Spectre.Console.AnsiConsole]::MarkupLine("  $details")
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Note)) {
        $noteLiteral = ConvertTo-SpectreMarkupLiteral -Text $Note
        [Spectre.Console.AnsiConsole]::MarkupLine("[grey]$noteLiteral[/]")
    }
}

function Show-SetupSideBySideDiff {
    <#
    .SYNOPSIS
        Displays one file as a colored before/after side-by-side diff.
    .DESCRIPTION
        Interactive terminals support arrow keys, Page Up/Down, Home/End and Enter,
        Q or Esc to close. A centered filename heading and distinct BEFORE/AFTER labels
        identify the file and diff sides; the bottom status bar shows the visible row
        range and controls. NoPaging writes the full view once for command-line preview
        output.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$FileChanges = @(),
        [Parameter()][string]$Title = 'Repository file changes',
        [Parameter()][switch]$NoPaging
    )

    if ($FileChanges.Count -gt 1) {
        throw 'The side-by-side diff viewer displays one file at a time.'
    }

    Initialize-SpectreConsole
    if ($FileChanges.Count -eq 0) {
        [Spectre.Console.AnsiConsole]::MarkupLine('[green]No file changes to display.[/]')
        return
    }

    $terminalWidth = 120
    $terminalHeight = 24
    $interactive = $false
    if (-not $NoPaging) {
        try {
            $terminalWidth = [Math]::Max([Console]::WindowWidth, 1)
            $terminalHeight = [Math]::Max([Console]::WindowHeight, 1)
            $interactive = -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected
        }
        catch {
            $interactive = $false
        }
    }
    else {
        try {
            $terminalWidth = [Math]::Max([Console]::WindowWidth, 1)
        }
        catch {
            $terminalWidth = 120
        }
    }

    $columnWidth = [Math]::Max([Math]::Floor(($terminalWidth - 5) / 2), 8)
    $textWidth = [Math]::Max($columnWidth - 2, 1)
    $displayRows = [System.Collections.Generic.List[object]]::new()
    foreach ($change in @($FileChanges | Sort-Object Path -CaseSensitive)) {
        $diffRows = @(Get-SetupSideBySideDiffRow -BeforeContent $change.BeforeContent -AfterContent $change.AfterContent)
        $hasTextChanges = @($diffRows | Where-Object { $_.Type -ne 'Context' }).Count -gt 0
        if (-not $hasTextChanges) {
            $notice = if ($change.Status -eq 'Modified') {
                'Text is unchanged; only file encoding or line endings differ.'
            }
            elseif ($change.Status -eq 'Added') {
                '(empty file)'
            }
            else {
                '(empty file)'
            }
            $diffRows = @([pscustomobject]@{
                    Type      = 'Notice'
                    LeftText  = if ($change.Status -eq 'Deleted') { $notice } else { '' }
                    RightText = if ($change.Status -eq 'Deleted') { '' } else { $notice }
                })
        }

        foreach ($diffRow in $diffRows) {
            $leftSegments = @(Get-SetupDiffTextSegment -Text ([string]$diffRow.LeftText) -Width $textWidth)
            $rightSegments = @(Get-SetupDiffTextSegment -Text ([string]$diffRow.RightText) -Width $textWidth)
            $segmentCount = [Math]::Max($leftSegments.Count, $rightSegments.Count)
            for ($segmentIndex = 0; $segmentIndex -lt $segmentCount; $segmentIndex++) {
                $leftSegment = if ($segmentIndex -lt $leftSegments.Count) { $leftSegments[$segmentIndex] } else { '' }
                $rightSegment = if ($segmentIndex -lt $rightSegments.Count) { $rightSegments[$segmentIndex] } else { '' }
                $displayRows.Add([pscustomobject]@{
                        Kind         = 'Diff'
                        Type         = [string]$diffRow.Type
                        LeftText     = [string]$leftSegment
                        RightText    = [string]$rightSegment
                        IsContinuation = ($segmentIndex -gt 0)
                    })
            }
        }
    }

    $fileChange = $FileChanges[0]
    $headerText = "$($fileChange.Status): $($fileChange.Path)"
    $headerColor = switch ($fileChange.Status) {
        'Added' { 'green' }
        'Modified' { 'yellow' }
        'Deleted' { 'red' }
        default { 'grey' }
    }
    $headerPadding = [Math]::Max([int][Math]::Floor(($terminalWidth - $headerText.Length) / 2), 0)
    $headerLiteral = ConvertTo-SpectreMarkupLiteral -Text $headerText

    $pageSize = if ($interactive) { [Math]::Max($terminalHeight - 6, 1) } else { $displayRows.Count }
    $startIndex = 0
    while ($true) {
        if ($interactive) {
            $script:SetupGuidancePanelVisible = $false
            [Spectre.Console.AnsiConsole]::Clear()
        }
        Write-SetupDashboard -Message $Title -IncludeTrailingSpacer
        [Spectre.Console.AnsiConsole]::MarkupLine((' ' * $headerPadding) + "[$headerColor]$headerLiteral[/]")
        $beforeHeaderPadding = ' ' * [Math]::Max($columnWidth - 6, 0)
        [Spectre.Console.AnsiConsole]::MarkupLine("[bold dodgerblue1]BEFORE[/]$beforeHeaderPadding [grey]|[/] [bold gold1]AFTER[/]")

        $endIndex = [Math]::Min($startIndex + $pageSize, $displayRows.Count)
        for ($rowIndex = $startIndex; $rowIndex -lt $endIndex; $rowIndex++) {
            $displayRow = $displayRows[$rowIndex]
            $leftColor = switch ($displayRow.Type) {
                { $_ -in @('Deleted', 'Modified') } { 'red3_1' }
                'Notice' { 'yellow' }
                'Context' { 'grey' }
                default { 'grey' }
            }
            $rightColor = switch ($displayRow.Type) {
                { $_ -in @('Added', 'Modified') } { 'green3_1' }
                'Notice' { 'yellow' }
                'Context' { 'grey' }
                default { 'grey' }
            }
            $leftPrefix = if ($displayRow.IsContinuation) { '  ' } elseif ($displayRow.Type -in @('Deleted', 'Modified')) { '- ' } else { '  ' }
            $rightPrefix = if ($displayRow.IsContinuation) { '  ' } elseif ($displayRow.Type -in @('Added', 'Modified')) { '+ ' } else { '  ' }
            $leftCell = ($leftPrefix + $displayRow.LeftText).PadRight($columnWidth)
            $rightCell = $rightPrefix + $displayRow.RightText
            $leftLiteral = ConvertTo-SpectreMarkupLiteral -Text $leftCell
            $rightLiteral = ConvertTo-SpectreMarkupLiteral -Text $rightCell
            [Spectre.Console.AnsiConsole]::MarkupLine("[$leftColor]$leftLiteral[/] [grey]|[/] [$rightColor]$rightLiteral[/]")
        }

        if (-not $interactive) {
            break
        }

        $firstVisibleRow = $startIndex + 1
        $lastVisibleRow = $endIndex
        Show-SetupStatusBarAtBottom `
            -PromptKind 'Diff' `
            -StatusDetail "Rows $firstVisibleRow-$lastVisibleRow of $($displayRows.Count)"
        try {
            $key = Read-SetupDiffViewerKey
        }
        finally {
            Clear-SetupStatusBarAtBottom
        }
        if ($key -in @('Q', 'Escape', 'Enter')) {
            break
        }
        $startIndex = Get-SetupDiffNextStartIndex `
            -CurrentStartIndex $startIndex `
            -PageSize $pageSize `
            -RowCount $displayRows.Count `
            -Key $key
    }
}

function Get-SetupReviewPublicationTarget {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter()][string]$RepositoryUrl,
        [Parameter()][string]$ProjectUrl,
        [Parameter()][AllowNull()][object]$PublishPlan
    )

    $mode = [string](Get-OptionalObjectPropertyValue -InputObject $PublishPlan -PropertyName 'Mode')
    $targetBranch = [string](Get-OptionalObjectPropertyValue -InputObject $PublishPlan -PropertyName 'TargetBranch')
    $sourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $PublishPlan -PropertyName 'BranchName')
    $pullRequestTitle = [string](Get-OptionalObjectPropertyValue -InputObject $PublishPlan -PropertyName 'PullRequestTitle')
    $publication = if ($mode -eq 'PullRequest') {
        $sourceDescription = if ([string]::IsNullOrWhiteSpace($sourceBranch)) { 'the setup branch' } else { "'$sourceBranch'" }
        "Commit to $sourceDescription and open or update a pull request into '$targetBranch'."
    }
    elseif ($mode -in @('Direct', 'DirectCommit')) {
        "Commit directly to '$targetBranch'."
    }
    elseif ([string]::IsNullOrWhiteSpace($targetBranch)) {
        'The destination branch is not configured.'
    }
    else {
        "Publication mode '$mode' targets '$targetBranch'."
    }

    return [pscustomobject]@{
        RepositoryName      = $RepositoryName
        RepositoryUrl       = $RepositoryUrl
        ProjectUrl          = $ProjectUrl
        Mode                = $mode
        SourceBranch        = $sourceBranch
        TargetBranch        = $targetBranch
        PullRequestTitle    = $pullRequestTitle
        Publication         = $publication
    }
}

function Get-SetupReviewActionLinks {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns links associated with one review action.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object]$ResourceChange,
        [Parameter()][AllowNull()][object]$PublicationTarget
    )

    $links = [System.Collections.Generic.List[object]]::new()
    foreach ($link in @(Get-OptionalObjectPropertyValue -InputObject $ResourceChange -PropertyName 'Links')) {
        $url = [string](Get-OptionalObjectPropertyValue -InputObject $link -PropertyName 'Url')
        $label = [string](Get-OptionalObjectPropertyValue -InputObject $link -PropertyName 'Label')
        $parsedUrl = $null
        if (
            -not [string]::IsNullOrWhiteSpace($url) -and
            [Uri]::TryCreate($url, [UriKind]::Absolute, [ref]$parsedUrl) -and
            $parsedUrl.Scheme -in @('https', 'http')
        ) {
            $links.Add([pscustomobject]@{
                    Label = if ([string]::IsNullOrWhiteSpace($label)) { 'Open resource' } else { $label }
                    Url   = $parsedUrl.AbsoluteUri
                })
        }
    }

    if ($links.Count -eq 0) {
        $resourceName = [string](Get-OptionalObjectPropertyValue -InputObject $ResourceChange -PropertyName 'Resource')
        $target = [string](Get-OptionalObjectPropertyValue -InputObject $ResourceChange -PropertyName 'Target')
        $repositoryUrl = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'RepositoryUrl')
        $projectUrl = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'ProjectUrl')
        $url = $null
        $label = 'Open repository'

        if ($resourceName -like 'Dataverse*' -and $target -match '(https?://[^)\s]+)') {
            $url = $Matches[1].TrimEnd('/')
            $label = 'Open Dataverse environment'
        }
        elseif ($resourceName -like 'GitHub*' -and -not [string]::IsNullOrWhiteSpace($repositoryUrl)) {
            $url = $repositoryUrl.TrimEnd('/')
            if ($resourceName -like '*environment secret*') {
                $url += '/settings/secrets/actions'
                $label = 'Open repository secrets'
            }
            elseif ($resourceName -like '*environment*') {
                $url += '/settings/environments'
                $label = 'Open repository environments'
            }
            elseif ($resourceName -like '*variable*') {
                $url += '/settings/variables/actions'
                $label = 'Open repository variables'
            }
            elseif ($resourceName -like '*OIDC*' -or $resourceName -like '*pull-request*') {
                $url += '/settings/actions'
                $label = 'Open repository Actions settings'
            }
        }
        elseif ($resourceName -like 'Azure DevOps*' -and -not [string]::IsNullOrWhiteSpace($projectUrl)) {
            $url = $projectUrl.TrimEnd('/')
            if ($resourceName -like '*variable group*') {
                $url += '/_library?itemType=VariableGroups'
                $label = 'Open variable groups'
            }
            elseif ($resourceName -like '*service connection*') {
                $url += '/_settings/adminservices'
                $label = 'Open service connections'
            }
            elseif ($resourceName -like '*environment*') {
                $url += '/_environments'
                $label = 'Open pipeline environments'
            }
            elseif ($resourceName -like '*pipeline*') {
                $url += '/_build'
                $label = 'Open pipelines'
            }
        }
        elseif (-not [string]::IsNullOrWhiteSpace($repositoryUrl)) {
            $url = $repositoryUrl.TrimEnd('/')
        }

        $parsedUrl = $null
        if (
            -not [string]::IsNullOrWhiteSpace([string]$url) -and
            [Uri]::TryCreate([string]$url, [UriKind]::Absolute, [ref]$parsedUrl) -and
            $parsedUrl.Scheme -in @('https', 'http')
        ) {
            $links.Add([pscustomobject]@{
                    Label = $label
                    Url   = $parsedUrl.AbsoluteUri
                })
        }
    }

    return $links.ToArray()
}

function Get-SetupReviewActionPresentation {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][string]$Kind,
        [Parameter()][string]$Resource
    )

    $type = $Resource
    $icon = 'settings'
    if ($Kind -eq 'File') {
        return [pscustomobject]@{ Type = 'File'; Icon = 'file' }
    }

    switch -Wildcard ($Resource) {
        'Dataverse * role*' { $type = 'Dataverse role'; $icon = 'shield'; break }
        '*application user*' { $type = 'Application user'; $icon = 'identity'; break }
        '*service-account user*' { $type = 'Service-account user'; $icon = 'identity'; break }
        '*service account user*' { $type = 'Service-account user'; $icon = 'identity'; break }
        '*app registration*' { $type = 'App registration'; $icon = 'identity'; break }
        '*service principal*' { $type = 'Service principal'; $icon = 'identity'; break }
        '*federated identity credential*' { $type = 'Federated credential'; $icon = 'identity'; break }
        '*secret*' { $type = 'Secret'; $icon = 'key'; break }
        '*variable group variable*' { $type = 'Variable'; $icon = 'settings'; break }
        '*variable group*' { $type = 'Variable group'; $icon = 'settings'; break }
        '*environment variable*' { $type = 'Variable'; $icon = 'settings'; break }
        '*repository variable*' { $type = 'Variable'; $icon = 'settings'; break }
        '*variable*' { $type = 'Variable'; $icon = 'settings'; break }
        '*backup branch*' { $type = 'Backup branch'; $icon = 'branch'; break }
        '*repository history*' { $type = 'Repository history'; $icon = 'repo'; break }
        '*OIDC*' { $type = 'Repository setting'; $icon = 'settings'; break }
        '*policy*' { $type = 'Access policy'; $icon = 'shield'; break }
        '*permission*' { $type = 'Permission'; $icon = 'shield'; break }
        '*pipeline*' { $type = 'Pipeline'; $icon = 'branch'; break }
        '*repository*' { $type = 'Repository'; $icon = 'repo'; break }
        '*environment*' { $type = 'Environment'; $icon = 'environment'; break }
        '*service connection*' { $type = 'Service connection'; $icon = 'key'; break }
        '*project*' { $type = 'Project'; $icon = 'project'; break }
        '*extension*' { $type = 'Extension'; $icon = 'settings'; break }
        '*check*' { $type = 'Pipeline check'; $icon = 'shield'; break }
        '*Dataverse*' { $type = 'Dataverse resource'; $icon = 'data'; break }
    }

    return [pscustomobject]@{
        Type = $type
        Icon = $icon
    }
}

function Get-SetupReviewActionDisplayName {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$Kind,
        [Parameter()][string]$Resource,
        [Parameter()][string]$Target,
        [Parameter()][string]$FilePath
    )

    if ($Kind -eq 'File') {
        return "File $FilePath"
    }

    $targetName = [string]$Target
    $targetName = $targetName -replace '\s*\(https?://[^)]*\)\s*$', ''
    $targetParts = @($targetName -split '\s*/\s*' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($Resource -in @('Entra app registration', 'Entra service principal', 'Entra client secret') -and $targetParts.Count -gt 1) {
        $targetName = $targetParts[0]
    }
    elseif ($targetParts.Count -gt 0) {
        $targetName = $targetParts[-1]
    }

    if ([string]::IsNullOrWhiteSpace($Resource)) {
        return $targetName
    }
    if ([string]::IsNullOrWhiteSpace($targetName) -or $Resource -like "*$targetName*") {
        return $Resource
    }
    return "$Resource $targetName"
}

function Get-SetupReviewActionParent {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][string]$Kind,
        [Parameter()][string]$Resource,
        [Parameter()][string]$Target,
        [Parameter()][string]$DisplayName,
        [Parameter()][string]$Details,
        [Parameter()][string]$BranchName
    )

    if ($Kind -in @('File', 'Publication')) {
        return [pscustomobject]@{
            Name = "Branch: $BranchName (commit to branch)"
            Icon = 'branch'
        }
    }

    # GitLab groups can be nested and environment names can contain slashes, so the
    # target path cannot be split; the details name the environment.
    if ($Resource -like 'GitLab environment*' -and $Details -match "GitLab environment '(?<name>[^']+)'") {
        return [pscustomobject]@{
            Name = "GitLab environment $($Matches.name)"
            Icon = 'environment'
        }
    }

    if ($Resource -like 'GitHub environment*') {
        $targetParts = @($Target -split '\s*/\s*' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $environmentName = if ($targetParts.Count -ge 3) {
            $targetParts[2]
        }
        elseif ($targetParts.Count -gt 0) {
            $targetParts[-1]
        }
        else {
            $DisplayName
        }
        return [pscustomobject]@{
            Name = "GitHub environment $environmentName"
            Icon = 'environment'
        }
    }

    if (
        $Resource -like 'Azure DevOps variable group*' -or
        $Resource -like 'Azure DevOps * variable group permission' -or
        $Resource -like 'Azure DevOps * check'
    ) {
        $targetParts = @($Target -split '\s*/\s*' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $variableGroupName = if ($targetParts.Count -ge 3) {
            $targetParts[1]
        }
        elseif ($targetParts.Count -gt 0) {
            $targetParts[-1]
        }
        else {
            $DisplayName
        }
        return [pscustomobject]@{
            Name = "Azure DevOps variable group $variableGroupName"
            Icon = 'settings'
        }
    }

    if ($Resource -eq 'Azure DevOps pipeline service connection permission') {
        $targetParts = @($Target -split '\s*/\s*' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $serviceConnectionName = if ($targetParts.Count -ge 2) { $targetParts[1] } elseif ($targetParts.Count -gt 0) { $targetParts[-1] } else { $DisplayName }
        return [pscustomobject]@{
            Name = "Azure DevOps service connection $serviceConnectionName"
            Icon = 'key'
        }
    }

    if ($Resource -eq 'Azure DevOps environment' -or $Resource -eq 'Azure DevOps pipeline environment permission') {
        $targetParts = @($Target -split '\s*/\s*' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $environmentName = if ($targetParts.Count -ge 2) {
            $targetParts[1]
        }
        elseif ($targetParts.Count -gt 0) {
            $targetParts[-1]
        }
        else {
            $DisplayName
        }
        return [pscustomobject]@{
            Name = "Azure DevOps environment $environmentName"
            Icon = 'environment'
        }
    }

    if ($Resource -like 'Dataverse*') {
        if (
            $Resource -eq 'Dataverse application user' -and
            $Details -match "Entra application '(?<name>[^']+)'"
        ) {
            return [pscustomobject]@{
                Name = "Dataverse application user $($Matches.name)"
                Icon = 'identity'
            }
        }
        if (
            $Resource -eq 'Dataverse service-account user' -and
            $Target -match '^(?<name>[^/]+)\s*/'
        ) {
            return [pscustomobject]@{
                Name = "Dataverse service-account user $($Matches.name.Trim())"
                Icon = 'identity'
            }
        }
        if ($Details -match "(?:new|existing)\s+(?<principal>application user|service-account user)\s+'(?<name>[^']+)'") {
            $principalType = [string]$Matches.principal
            return [pscustomobject]@{
                Name = "Dataverse $principalType $($Matches.name)"
                Icon = 'identity'
            }
        }
        if ($Details -match "^Create (?<principal>application user|service-account user) '(?<name>[^']+)'") {
            return [pscustomobject]@{
                Name = "Dataverse $($Matches.principal) $($Matches.name)"
                Icon = 'identity'
            }
        }
    }

    $presentation = Get-SetupReviewActionPresentation -Kind $Kind -Resource $Resource
    return [pscustomobject]@{
        Name = $DisplayName
        Icon = $presentation.Icon
    }
}

function Get-SetupReviewActionOperationName {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$Kind,
        [Parameter()][string]$Action,
        [Parameter()][string]$Resource,
        [Parameter()][AllowEmptyString()][string]$Details,
        [Parameter()][string]$FilePath
    )

    if ($Kind -eq 'File') {
        return "$Action $FilePath"
    }
    if ($Kind -eq 'Publication') {
        return 'Open or update pull request'
    }

    $operationType = switch -Exact ($Resource) {
        'GitHub environment' { 'environment' }
        'GitHub environment reviewers' { 'reviewers' }
        'GitHub environment variable' { 'variable' }
        'GitHub environment secret' { 'secret' }
        'GitHub repository variable' { 'repository variable' }
        'GitHub repository secret' { 'repository secret' }
        'GitLab environment variable' { 'variable' }
        'GitLab environment secret' { 'secret' }
        'Azure DevOps variable group' { 'variable group' }
        'Azure DevOps variable group variable' { 'variable' }
        'Azure DevOps variable group secret' { 'secret' }
        'Azure DevOps environment' { 'environment' }
        'Dataverse application user' { 'application user' }
        'Dataverse service-account user' { 'service-account user' }
        'Dataverse System Administrator role' { 'System Administrator role' }
        default { $Resource -replace '^(GitHub|GitLab|Azure DevOps|Dataverse)\s+', '' }
    }
    if ([string]::IsNullOrWhiteSpace($operationType)) {
        return $Action
    }
    if (
        $operationType -in @('variable', 'secret') -and
        $Details -match "(?:variable|secret|value) '(?<name>[^']+)'"
    ) {
        return "$Action $operationType $($Matches.name)"
    }
    return "$Action $operationType"
}

function Get-SetupReviewActionContext {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][string]$Kind,
        [Parameter()][string]$Resource,
        [Parameter()][string]$Target,
        [Parameter()][AllowNull()][object]$PublicationTarget
    )

    $repositoryName = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'RepositoryName')
    $repositoryUrl = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'RepositoryUrl')
    $projectUrl = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'ProjectUrl')
    $repositoryParts = @($repositoryName -split '/' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $isGitHub = $repositoryUrl -match '^https?://(?:www\.)?github\.com/' -or $Resource -like 'GitHub*'
    $isAzureDevOps = -not [string]::IsNullOrWhiteSpace($projectUrl) -or $Resource -like 'Azure DevOps*' -or $Resource -like 'Azure Repos*'

    if ($Resource -like 'Dataverse*' -or $Target -match 'https?://[^)\s]+\.crm\.dynamics\.com') {
        $environmentContext = $Target
        if ($Target -match '(?<environment>[^/()]+)\s+\((?<url>https?://[^)\s]+\.crm\.dynamics\.com)\)') {
            $environmentContext = "$($Matches.environment.Trim()) ($($Matches.url))"
        }
        return [pscustomobject]@{
            Name = "Dataverse environment: $environmentContext"
            Icon = 'data'
        }
    }

    if ($Resource -like 'GitLab*') {
        return [pscustomobject]@{
            Name = "GitLab project: $(if ([string]::IsNullOrWhiteSpace($repositoryName)) { $Target } else { $repositoryName })"
            Icon = 'repo'
        }
    }

    if ($isGitHub) {
        $contextRepository = $repositoryName
        if ($Target -match '^(?<repository>[^/\s]+/[^/\s]+)(?:/|$)') {
            $targetRepository = $Matches.repository
            if (
                $Resource -like '*shared*' -or
                [string]::IsNullOrWhiteSpace($repositoryName) -or
                $targetRepository -eq $repositoryName
            ) {
                $contextRepository = $targetRepository
            }
        }
        if ([string]::IsNullOrWhiteSpace($contextRepository)) {
            $contextRepository = $Target
        }
        return [pscustomobject]@{
            Name = "GitHub repository: $contextRepository"
            Icon = 'repo'
        }
    }

    if ($isAzureDevOps) {
        if ($Resource -like '*organization extension*') {
            return [pscustomobject]@{
                Name = 'Azure DevOps organization'
                Icon = 'project'
            }
        }

        $projectName = if ($repositoryParts.Count -ge 3) {
            $repositoryParts[1]
        }
        elseif ($repositoryParts.Count -ge 2) {
            $repositoryParts[0]
        }
        else {
            $Target
        }
        $repositoryContext = if ($repositoryParts.Count -ge 3) {
            "$($repositoryParts[1])/$($repositoryParts[-1])"
        }
        else {
            $repositoryName
        }
        $isRepositoryScoped = (
            $Kind -eq 'File' -or
            $Resource -like '*application repository*' -or
            $Resource -like '*YAML pipeline*' -or
            $Resource -like '*Build Service permission*' -or
            $Resource -like '*pipeline repository permission*'
        )
        if ($Resource -like '*pipeline repository permission*') {
            $permissionTargetParts = @($Target -split '\s*/\s*' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($permissionTargetParts.Count -ge 2) {
                $projectName = $permissionTargetParts[0]
                $repositoryContext = "$($permissionTargetParts[0])/$($permissionTargetParts[1])"
            }
        }
        elseif ($Resource -like '*shared*repository*') {
            $repositoryContext = if ($Target -match '^[^/\s]+/.+') { $Target } else { "$projectName/$Target" }
            $isRepositoryScoped = $true
        }

        if ($isRepositoryScoped -and -not [string]::IsNullOrWhiteSpace($repositoryContext)) {
            return [pscustomobject]@{
                Name = "Azure DevOps repository: $repositoryContext"
                Icon = 'repo'
            }
        }
        return [pscustomobject]@{
            Name = "Azure DevOps project: $projectName"
            Icon = 'project'
        }
    }

    $contextName = if ([string]::IsNullOrWhiteSpace($Target)) { 'Setup resources' } else { $Target }
    return [pscustomobject]@{
        Name = $contextName
        Icon = 'settings'
    }
}

function Get-SetupReviewActionPlan {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$FileChanges = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$ResourceChanges = @(),
        [Parameter()][AllowNull()][object]$PublicationTarget
    )

    $allItems = [System.Collections.Generic.List[object]]::new()
    foreach ($change in $ResourceChanges) {
        $action = [string](Get-OptionalObjectPropertyValue -InputObject $change -PropertyName 'Action')
        $resource = [string](Get-OptionalObjectPropertyValue -InputObject $change -PropertyName 'Resource')
        $target = [string](Get-OptionalObjectPropertyValue -InputObject $change -PropertyName 'Target')
        $details = [string](Get-OptionalObjectPropertyValue -InputObject $change -PropertyName 'Details')
        $summary = [string](Get-OptionalObjectPropertyValue -InputObject $change -PropertyName 'Summary')
        if ([string]::IsNullOrWhiteSpace($summary)) {
            $summary = if (-not [string]::IsNullOrWhiteSpace($details)) { $details } else { "$action $resource." }
        }
        $presentation = Get-SetupReviewActionPresentation -Kind 'Resource' -Resource $resource
        $displayName = Get-SetupReviewActionDisplayName -Kind 'Resource' -Resource $resource -Target $target
        $context = Get-SetupReviewActionContext `
            -Kind 'Resource' `
            -Resource $resource `
            -Target $target `
            -PublicationTarget $PublicationTarget
        $parent = Get-SetupReviewActionParent `
            -Kind 'Resource' `
            -Resource $resource `
            -Target $target `
            -DisplayName $displayName `
            -Details $details
        $operationName = Get-SetupReviewActionOperationName `
            -Kind 'Resource' `
            -Action $action `
            -Resource $resource `
            -Details $details
        $allItems.Add([pscustomobject]@{
                Kind          = 'Resource'
                Action        = $action
                Resource      = $resource
                Type          = $presentation.Type
                Icon          = $presentation.Icon
                DisplayName   = $displayName
                ParentName    = $parent.Name
                ParentIcon    = $parent.Icon
                OperationName = $operationName
                GroupName     = $context.Name
                GroupIcon     = $context.Icon
                Target        = $target
                Label         = "$action $resource"
                Summary       = $summary
                Details       = $details
                IsAlreadyApplied = ($action -eq 'Already applied')
                IsReviewOnly    = ($action -eq 'Review')
                IsOptionalAction = ($action -eq 'Optional')
                Links         = @(Get-SetupReviewActionLinks -ResourceChange $change -PublicationTarget $PublicationTarget)
                FileChange    = $null
            })
    }

    $repositoryName = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'RepositoryName')
    $targetBranch = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'TargetBranch')
    $publicationMode = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'Mode')
    $sourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'SourceBranch')
    $fileBranch = if ($publicationMode -eq 'PullRequest' -and -not [string]::IsNullOrWhiteSpace($sourceBranch)) {
        $sourceBranch
    }
    else {
        $targetBranch
    }
    $repositoryUrl = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'RepositoryUrl')
    $fileTarget = if ([string]::IsNullOrWhiteSpace($fileBranch)) { $repositoryName } else { "$repositoryName / $fileBranch" }
    $fileBranchLabel = if ([string]::IsNullOrWhiteSpace($fileBranch)) { '<not configured>' } else { $fileBranch }
    $fileDetails = @(
        "Repository: $repositoryName"
        "Branch: $fileBranchLabel"
        "Commit file changes to branch '$fileBranchLabel'."
    ) -join [Environment]::NewLine

    foreach ($change in @($FileChanges | Sort-Object Path -CaseSensitive)) {
        $action = switch ([string]$change.Status) {
            'Added' { 'Add' }
            'Modified' { 'Update' }
            'Deleted' { 'Delete' }
            default { throw "Unrecognized repository file change status '$($change.Status)'." }
        }
        $summary = switch ($action) {
            'Add' { "Commit this new file to branch '$fileBranchLabel'. Select to inspect the exact diff." }
            'Update' { "Commit this file update to branch '$fileBranchLabel'. Select to inspect the exact diff." }
            'Delete' { "Commit this file deletion to branch '$fileBranchLabel'. Select to inspect the exact diff." }
        }
        $links = @()
        $parsedUrl = $null
        if (
            -not [string]::IsNullOrWhiteSpace($repositoryUrl) -and
            [Uri]::TryCreate($repositoryUrl, [UriKind]::Absolute, [ref]$parsedUrl) -and
            $parsedUrl.Scheme -in @('https', 'http')
        ) {
            $links = @([pscustomobject]@{
                    Label = 'Open destination repository'
                    Url   = $parsedUrl.AbsoluteUri
                })
        }
        $presentation = Get-SetupReviewActionPresentation -Kind 'File' -Resource 'Repository file'
        $displayName = Get-SetupReviewActionDisplayName `
            -Kind 'File' `
            -Resource 'Repository file' `
            -Target $fileTarget `
            -FilePath ([string]$change.Path)
        $context = Get-SetupReviewActionContext `
            -Kind 'File' `
            -Resource 'Repository file' `
            -Target $fileTarget `
            -PublicationTarget $PublicationTarget
        $parent = Get-SetupReviewActionParent `
            -Kind 'File' `
            -Resource 'Repository file' `
            -Target $fileTarget `
            -DisplayName $displayName `
            -BranchName $(if ([string]::IsNullOrWhiteSpace($fileBranch)) { '<not configured>' } else { $fileBranch })
        $operationName = Get-SetupReviewActionOperationName `
            -Kind 'File' `
            -Action $action `
            -FilePath ([string]$change.Path)
        $allItems.Add([pscustomobject]@{
                Kind          = 'File'
                Action        = $action
                Resource      = 'Repository file'
                Type          = $presentation.Type
                Icon          = $presentation.Icon
                DisplayName   = $displayName
                ParentName    = $parent.Name
                ParentIcon    = $parent.Icon
                OperationName = $operationName
                GroupName     = $context.Name
                GroupIcon     = $context.Icon
                Target        = $fileTarget
                Label         = "$action $($change.Path)"
                Summary       = $summary
                Details       = $fileDetails
                IsAlreadyApplied = $false
                IsReviewOnly    = $false
                IsOptionalAction = $false
                Links         = $links
                FileChange    = $change
            })
    }

    if ($publicationMode -eq 'PullRequest' -and @($FileChanges).Count -gt 0) {
        $sourceBranchName = if ([string]::IsNullOrWhiteSpace($sourceBranch)) { 'the setup branch' } else { $sourceBranch }
        $pullRequestTarget = if ([string]::IsNullOrWhiteSpace($targetBranch)) { '<not configured>' } else { $targetBranch }
        $publicationContext = Get-SetupReviewActionContext `
            -Kind 'File' `
            -Resource 'Repository file' `
            -Target "$repositoryName / $sourceBranchName" `
            -PublicationTarget $PublicationTarget
        $publicationParent = Get-SetupReviewActionParent `
            -Kind 'Publication' `
            -Resource 'Pull request' `
            -Target "$repositoryName / $sourceBranchName" `
            -DisplayName "Pull request from $sourceBranchName" `
            -BranchName $sourceBranchName
        $pullRequestTitle = [string](Get-OptionalObjectPropertyValue -InputObject $PublicationTarget -PropertyName 'PullRequestTitle')
        $pullRequestSummary = "Open or update a pull request from '$sourceBranchName' into '$pullRequestTarget'."
        $pullRequestDetails = if ([string]::IsNullOrWhiteSpace($pullRequestTitle)) {
            $pullRequestSummary
        }
        else {
            "$pullRequestSummary Title: $pullRequestTitle"
        }
        $pullRequestResourceName = if ([string]::IsNullOrWhiteSpace($repositoryUrl)) {
            'Azure DevOps pull request'
        }
        else {
            'GitHub pull-request'
        }
        $allItems.Add([pscustomobject]@{
                Kind          = 'Publication'
                Action        = 'Open or update'
                Resource      = 'Pull request'
                Type          = 'Pull request'
                Icon          = 'branch'
                DisplayName   = 'Pull request'
                ParentName    = $publicationParent.Name
                ParentIcon    = $publicationParent.Icon
                OperationName = Get-SetupReviewActionOperationName -Kind 'Publication'
                GroupName     = $publicationContext.Name
                GroupIcon     = $publicationContext.Icon
                Target        = "$sourceBranchName -> $pullRequestTarget"
                Label         = 'Open or update pull request'
                Summary       = $pullRequestSummary
                Details       = $pullRequestDetails
                IsAlreadyApplied = $false
                IsReviewOnly    = $false
                IsOptionalAction = $false
                Links         = @(Get-SetupReviewActionLinks `
                        -ResourceChange ([pscustomobject]@{ Resource = $pullRequestResourceName; Target = $repositoryName }) `
                        -PublicationTarget $PublicationTarget)
                FileChange    = $null
            })
    }

    $alreadyAppliedItems = @($allItems | Where-Object { $_.IsAlreadyApplied })
    $items = @($allItems | Where-Object { -not $_.IsAlreadyApplied })
    $groups = [System.Collections.Generic.List[object]]::new()
    foreach ($item in $items) {
        $matchingGroups = @($groups | Where-Object { $_.Name -eq $item.GroupName })
        if ($matchingGroups.Count -eq 0) {
            $group = [pscustomobject]@{
                Name    = [string]$item.GroupName
                Icon    = [string]$item.GroupIcon
                Targets = [System.Collections.Generic.List[object]]::new()
            }
            $groups.Add($group)
        }
        else {
            $group = $matchingGroups[0]
        }
        $matchingTargets = @($group.Targets | Where-Object { $_.Name -eq $item.ParentName })
        if ($matchingTargets.Count -eq 0) {
            $targetGroup = [pscustomobject]@{
                Name  = [string]$item.ParentName
                Icon  = [string]$item.ParentIcon
                Items = [System.Collections.Generic.List[object]]::new()
            }
            $group.Targets.Add($targetGroup)
        }
        else {
            $targetGroup = $matchingTargets[0]
        }
        $targetGroup.Items.Add($item)
    }

    $actionCount = @($items | Where-Object { -not $_.IsOptionalAction -and -not $_.IsReviewOnly }).Count
    $optionalActionCount = @($items | Where-Object { $_.IsOptionalAction }).Count
    $reviewOnlyCount = @($items | Where-Object { $_.IsReviewOnly }).Count
    $unassessedDataverseAccessTargets = @($items | Where-Object {
            $_.IsReviewOnly -and $_.Resource -eq 'Dataverse environment access'
        } | ForEach-Object { [string]$_.Target } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    return [pscustomobject]@{
        PublicationTarget                  = $PublicationTarget
        Items                              = $items
        AllItems                           = $allItems.ToArray()
        Groups                             = $groups.ToArray()
        ActionCount                        = $actionCount
        OptionalActionCount                = $optionalActionCount
        AlreadyAppliedItems                = $alreadyAppliedItems
        ReviewOnlyCount                    = $reviewOnlyCount
        UnassessedDataverseAccessCount     = $unassessedDataverseAccessTargets.Count
        UnassessedDataverseAccessTargets   = $unassessedDataverseAccessTargets
    }
}

function Set-SetupReviewOutcomePlan {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stores only in-memory review state for the completion screen.')]
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$ActionPlan
    )

    $script:SetupReviewOutcomePlan = $ActionPlan
    $script:SetupReviewOutcomeFallback = @()
    $script:SetupReviewOutcomePublicationResults = @()
    $script:SetupReviewOutcomeState = 'NotRun'
    $script:SetupReviewOutcomeFailure = ''
}

function Set-SetupReviewOutcomeFallback {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stores only in-memory review state for the completion screen.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$Steps,
        [Parameter(Mandatory)][AllowEmptyCollection()][bool[]]$CompletedSteps
    )

    $script:SetupReviewOutcomeFallback = @(
        for ($index = 0; $index -lt $Steps.Count; $index++) {
            $stepName = [string](Get-OptionalObjectPropertyValue -InputObject $Steps[$index] -PropertyName 'Name')
            [pscustomobject]@{
                Action   = 'Complete'
                Resource = 'Setup step'
                Type     = 'Setup step'
                Icon     = 'settings'
                DisplayName = "Setup step $stepName"
                ParentName = "Setup step $stepName"
                ParentIcon = 'settings'
                OperationName = 'Complete step'
                GroupName = 'Setup steps'
                GroupIcon = 'settings'
                Target   = $stepName
                Label    = $stepName
                Summary  = ''
                Details  = ''
                Outcome  = if ($CompletedSteps[$index]) { 'Completed step' } else { 'Not run' }
                Links    = @()
            }
        }
    )
}

function Set-SetupReviewOutcomeState {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stores only in-memory review state for the completion screen.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('NotRun', 'Succeeded', 'Failed')][string]$State,
        [Parameter()][AllowEmptyString()][string]$FailureMessage = ''
    )

    $script:SetupReviewOutcomeState = $State
    $script:SetupReviewOutcomeFailure = $FailureMessage
}

function Set-SetupReviewOutcomePublicationResult {
    <#
    .SYNOPSIS
        Records repository publication results for the completion action list.
    .DESCRIPTION
        Lets the completion screen link the open pull request and mark merging it as
        an outstanding todo for the user.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stores only in-memory completion state.')]
    [CmdletBinding()]
    param([Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$PublishResults)

    $script:SetupReviewOutcomePublicationResults = @(
        foreach ($result in @($PublishResults)) {
            if ($null -eq $result) { continue }
            [pscustomobject]@{
                Mode           = [string](Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'Mode')
                TargetBranch   = [string](Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'TargetBranch')
                BranchName     = [string](Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'BranchName')
                PullRequestUrl = [string](Get-OptionalObjectPropertyValue -InputObject $result -PropertyName 'PullRequestUrl')
            }
        }
    )
}

function Get-SetupReviewOutcomeReport {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $actionPlan = Get-Variable -Name 'SetupReviewOutcomePlan' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -eq $actionPlan) {
        $fallbackVariable = Get-Variable -Name 'SetupReviewOutcomeFallback' -Scope Script -ErrorAction SilentlyContinue
        # Preview can fail before Set-SetupReviewOutcomePlan or
        # Set-SetupReviewOutcomeFallback initializes this state. Treat that as an empty
        # fallback list so the actionable failure message remains visible.
        $fallbackItems = @()
        if ($null -ne $fallbackVariable) {
            $fallbackItems = @($fallbackVariable.Value)
        }
        if ($fallbackItems.Count -gt 0) {
            return [pscustomobject]@{
                Items   = $fallbackItems
                Message = 'Preview was not completed. Completed setup steps are shown; any changes they made are not rolled back.'
            }
        }
        return [pscustomobject]@{
            Items   = @()
            Message = 'Preview was not completed, so the detailed action list is unavailable. Changes completed during setup are not rolled back.'
        }
    }

    $state = [string](Get-Variable -Name 'SetupReviewOutcomeState' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    $failureMessage = [string](Get-Variable -Name 'SetupReviewOutcomeFailure' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    $publicationResults = @(Get-Variable -Name 'SetupReviewOutcomePublicationResults' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    $items = @(
        foreach ($item in $actionPlan.AllItems) {
            $kind = [string](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'Kind')
            $summaryText = [string]$item.Summary
            $detailsText = [string]$item.Details
            $links = @($item.Links)
            $outcome = if ($item.IsAlreadyApplied) {
                'Completed during setup'
            }
            elseif ($item.IsReviewOnly) {
                'Review only'
            }
            elseif ($item.IsOptionalAction) {
                'Optional; verify selection'
            }
            elseif ($state -eq 'Succeeded') {
                if ($kind -eq 'Publication') {
                    $pullRequestResult = @($publicationResults | Where-Object { $_.Mode -eq 'PullRequest' -and -not [string]::IsNullOrWhiteSpace($_.TargetBranch) } | Select-Object -First 1)
                    if ($pullRequestResult.Count -gt 0) { 'Todo for you' } else { 'Completed' }
                }
                else { 'Completed' }
            }
            elseif ($state -eq 'Failed') {
                'Outcome not confirmed'
            }
            else {
                'Not run'
            }
            if ($kind -eq 'Publication' -and $outcome -eq 'Todo for you') {
                $publicationResult = @($publicationResults | Where-Object { $_.Mode -eq 'PullRequest' -and -not [string]::IsNullOrWhiteSpace($_.TargetBranch) } | Select-Object -First 1)
                if ($publicationResult.Count -gt 0) {
                    $prUrl = [string]$publicationResult[0].PullRequestUrl
                    $target = [string]$publicationResult[0].TargetBranch
                    $summaryText = "TODO: Merge the open pull request into '$target' so the setup changes take effect."
                    if (-not [string]::IsNullOrWhiteSpace($prUrl)) {
                        $existingLinks = @($links | Where-Object { [string]$_.Url -eq $prUrl })
                        if ($existingLinks.Count -eq 0) {
                            $links = @($links) + @([pscustomobject]@{ Label = 'Open pull request to merge'; Url = $prUrl })
                        }
                    }
                }
                else {
                    $summaryText = 'TODO: Review and merge the open pull request so the setup changes take effect.'
                }
            }

            [pscustomobject]@{
                Kind     = $kind
                Action   = [string]$item.Action
                Resource = [string]$item.Resource
                Type     = [string]$item.Type
                Icon     = [string]$item.Icon
                DisplayName = [string]$item.DisplayName
                ParentName = [string]$item.ParentName
                ParentIcon = [string]$item.ParentIcon
                OperationName = [string]$item.OperationName
                GroupName = [string]$item.GroupName
                GroupIcon = [string]$item.GroupIcon
                Target   = [string]$item.Target
                Label    = [string]$item.Label
                Summary  = $summaryText
                Details  = $detailsText
                Outcome  = $outcome
                Links    = $links
            }
        }
    )

    $message = switch ($state) {
        'Succeeded' { 'The setup action sequence completed. Optional actions are identified separately.' }
        'Failed' {
            $failureNotice = 'Setup stopped during execution. Some changes may have completed and others may not have run; verify the affected resources before retrying.'
            if (-not [string]::IsNullOrWhiteSpace($failureMessage)) {
                "$failureNotice Failure: $failureMessage"
            }
            else {
                $failureNotice
            }
        }
        default { 'Actions marked Not run were not started. Changes completed during setup remain in place.' }
    }

    return [pscustomobject]@{
        Items   = $items
        Message = $message
    }
}

function Show-SetupReviewActionDetails {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Displays the details of one review action.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$ActionItem
    )

    Write-Host ''
    Write-Host "Context: $($ActionItem.GroupName)"
    Write-Host $ActionItem.ParentName -ForegroundColor Cyan
    Write-Host $ActionItem.OperationName
    if (-not [string]::IsNullOrWhiteSpace([string]$ActionItem.Summary)) {
        Write-Host $ActionItem.Summary
    }
    if (
        -not [string]::IsNullOrWhiteSpace([string]$ActionItem.Details) -and
        [string]$ActionItem.Details -ne [string]$ActionItem.Summary
    ) {
        Write-Host ([string]$ActionItem.Details)
    }
    Write-Host "Target: $($ActionItem.Target)"
    foreach ($link in @($ActionItem.Links)) {
        Write-Host "$($link.Label): $($link.Url)" -ForegroundColor Blue
    }
}

function Show-SetupChangeReview {
    <#
    .SYNOPSIS
        Shows a unified action list with selectable details for resource and file changes.
    .DESCRIPTION
        Resource changes must not contain secrets. Every resource and file action is
        selectable; file actions open a diff and resource actions open their details.
        The detail view remains open until the user returns to the complete plan.
        SkipReview prints the complete action list for unattended ApplyConfig previews.
        SummaryAction runs synchronously in the caller's scope so it can resolve setup
        helpers and access the current setup-step state.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$FileChanges = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$ResourceChanges = @(),
        [Parameter()][string]$ResourceChangeNote = 'The list shows only changes that remain to be made.',
        [Parameter()][AllowNull()][object]$PublicationTarget,
        [Parameter(Mandatory)][scriptblock]$SummaryAction,
        [Parameter()][switch]$PreviewOnly,
        [Parameter()][switch]$SkipReview
    )

    $actionPlan = Get-SetupReviewActionPlan `
        -FileChanges $FileChanges `
        -ResourceChanges $ResourceChanges `
        -PublicationTarget $PublicationTarget
    Set-SetupReviewOutcomePlan -ActionPlan $actionPlan

    while ($true) {
        & $SummaryAction
        if (-not [string]::IsNullOrWhiteSpace($ResourceChangeNote)) {
            Write-Host $ResourceChangeNote -ForegroundColor DarkGray
        }
        $actionUnit = if ($actionPlan.ActionCount -eq 1) { 'action' } else { 'actions' }
        Write-Host "Review plan: $($actionPlan.ActionCount) $actionUnit; $($actionPlan.OptionalActionCount) optional; $($actionPlan.ReviewOnlyCount) requiring review only."
        if ($SkipReview) {
            foreach ($item in $actionPlan.Items) {
                Show-SetupReviewActionDetails -ActionItem $item
            }
            return
        }

        $reviewMenuItems = [System.Collections.Generic.List[string]]::new()
        foreach ($item in $actionPlan.Items) {
            $reviewMenuItems.Add("$($item.GroupName) > $($item.ParentName) > $($item.OperationName)")
        }
        $reviewMenuItems.Add('Done reviewing')
        $reviewTitle = "Preview setup changes ($($actionPlan.ActionCount) $actionUnit)"
        if ($actionPlan.OptionalActionCount -gt 0) {
            $reviewTitle += ", $($actionPlan.OptionalActionCount) optional"
        }
        $selection = Select-FromMenu `
            -Title $reviewTitle `
            -Items $reviewMenuItems.ToArray() `
            -ActionItems @('Done reviewing') `
            -ActionSectionTitle '---' `
            -PromptGuidanceLines @(
                'Select any action to inspect its details and affected resources.',
                'File actions include a before/after diff, destination repository, branch, and pull-request outcome.',
                'Choose Done reviewing after reviewing the complete plan.'
            )

        if ($null -eq $selection) {
            throw 'Setup change review was cancelled.'
        }

        if ($selection -eq $actionPlan.Items.Count) {
            return
        }
        if ($selection -lt 0 -or $selection -ge $actionPlan.Items.Count) {
            throw "Unrecognized setup change review selection: $selection"
        }

        $selectedItem = $actionPlan.Items[$selection]
        Show-SetupReviewActionDetails -ActionItem $selectedItem
        if ($selectedItem.Kind -eq 'File') {
            Show-SetupSideBySideDiff `
                -Title 'Repository file changes' `
                -FileChanges @($selectedItem.FileChange) `
                -NoPaging:$PreviewOnly
        }

        $detailSelection = Select-FromMenu `
            -Title 'Action details' `
            -Items @('Back to setup changes') `
            -ActionItems @('Back to setup changes') `
            -PromptGuidanceLines @('Review the details above, then return to the complete plan.') `
            -PreserveExistingContent

        if ($null -eq $detailSelection) {
            throw 'Action detail review was cancelled.'
        }
        if ($detailSelection -ne 0) {
            throw "Unrecognized action detail selection: $detailSelection"
        }
    }
}

function New-SetupPreviewRoot {
    <#
    .SYNOPSIS
        Creates a temporary tree containing only inputs needed for artifact preview.
    .DESCRIPTION
        Copies the listed existing repository paths while excluding Git metadata.
        The caller owns cleanup of the uniquely named temporary directory.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates a disposable preview tree outside the repository and removes it after display.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$BaseRoot,
        [Parameter(Mandatory)][string[]]$RelativePaths
    )

    if (-not (Test-Path -LiteralPath $BaseRoot -PathType Container)) {
        throw "Setup preview source directory not found: $BaseRoot"
    }

    $previewRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm-setup-preview-" + [guid]::NewGuid().ToString('n'))
    New-Item -ItemType Directory -Path $previewRoot -Force | Out-Null
    foreach ($relativePath in $RelativePaths) {
        $sourcePath = Join-Path $BaseRoot $relativePath
        if (-not (Test-Path -LiteralPath $sourcePath)) {
            continue
        }

        $destinationPath = Join-Path $previewRoot $relativePath
        $destinationDirectory = Split-Path -Parent $destinationPath
        if (-not (Test-Path -LiteralPath $destinationDirectory)) {
            New-Item -ItemType Directory -Path $destinationDirectory -Force | Out-Null
        }
        Copy-Item -LiteralPath $sourcePath -Destination $destinationPath -Recurse -Force
    }

    return $previewRoot
}
