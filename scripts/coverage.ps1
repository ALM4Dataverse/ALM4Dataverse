function Test-CoverageEnforcementRequired {
    <#
    .SYNOPSIS
        Decides whether a validation run enforces changed-file command coverage.
    .DESCRIPTION
        Coverage is enforced for GitHub pull request events only. Pull requests labeled
        upstream-release are automated upstream updates and skip coverage. The event
        payload is read from GitHub Actions' event path so the routing decision does not
        depend on workflow expression parsing. Non-pull-request events skip coverage.
    .PARAMETER EventName
        GitHub event name such as pull_request, push or workflow_dispatch.
    .PARAMETER EventPath
        Path to the JSON event payload. Required for pull_request events.
    .OUTPUTS
        System.Boolean. True when the run should enforce command coverage.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$EventName,
        [string]$EventPath = ''
    )

    if ($EventName -ne 'pull_request') { return $false }
    if ([string]::IsNullOrWhiteSpace($EventPath) -or -not (Test-Path -LiteralPath $EventPath -PathType Leaf)) {
        throw 'The GitHub pull_request event payload is missing, so coverage routing cannot tell whether this is an upstream release update.'
    }
    $payload = Get-Content -LiteralPath $EventPath -Raw | ConvertFrom-Json
    $pullRequest = if ($null -ne $payload.PSObject.Properties['pull_request']) { $payload.pull_request } else { $null }
    # The branch-name fallback covers the brief interval before the automation label is
    # applied, but only for a same-repository branch; fork contributors choose branch names.
    $baseRepository = if ($null -ne $payload.PSObject.Properties['repository'] -and $null -ne $payload.repository -and
        $null -ne $payload.repository.PSObject.Properties['full_name']) { [string]$payload.repository.full_name } else { '' }
    $headRef = ''
    $headRepository = ''
    if ($null -ne $pullRequest -and $null -ne $pullRequest.PSObject.Properties['head'] -and $null -ne $pullRequest.head) {
        if ($null -ne $pullRequest.head.PSObject.Properties['ref']) { $headRef = [string]$pullRequest.head.ref }
        if ($null -ne $pullRequest.head.PSObject.Properties['repo'] -and $null -ne $pullRequest.head.repo -and
            $null -ne $pullRequest.head.repo.PSObject.Properties['full_name']) {
            $headRepository = [string]$pullRequest.head.repo.full_name
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($baseRepository) -and $headRepository -eq $baseRepository -and
        $headRef.StartsWith('update/upstream-release/', [StringComparison]::Ordinal)) {
        return $false
    }
    $labels = @()
    if ($null -ne $pullRequest -and $null -ne $pullRequest.PSObject.Properties['labels'] -and $null -ne $pullRequest.labels) {
        $labels = @($pullRequest.labels | ForEach-Object { [string]$_.name })
    }
    return ($labels -notcontains 'upstream-release')
}

function Get-StalePowerShellCoverageReportPath {
    <#
    .SYNOPSIS
        Lists coverage reports left in TestResults by earlier validation runs.
    .DESCRIPTION
        TestResults can persist between local runs and reused CI workspaces. Skipped
        coverage runs remove merged reports, sharded coverage outputs and the sharded
        instrumented-path list; ShardOnly searches only sharded outputs and that list.
        Unrelated test results and logs are not returned.
    .PARAMETER RepositoryRoot
        Repository whose TestResults directory is inspected.
    .PARAMETER ShardOnly
        Returns only shard coverage outputs and the sharded instrumented-path list.
    .OUTPUTS
        System.String. Full paths of stale coverage reports to remove.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [switch]$ShardOnly
    )

    $testResultsRoot = Join-Path $RepositoryRoot 'TestResults'
    if (-not (Test-Path -LiteralPath $testResultsRoot -PathType Container)) { return }
    $mergedNames = @('coverage.xml', 'coverage-files.json', 'coverage-all-files.json', 'coverage-summary.md', 'shard-instrumented.txt')
    Get-ChildItem -LiteralPath $testResultsRoot -File | Where-Object {
        $_.Name -match '^shard-\d+-coverage\.(json|xml)$' -or
        $_.Name -eq 'shard-instrumented.txt' -or
        (-not $ShardOnly -and $_.Name -in $mergedNames)
    } | ForEach-Object FullName
}

function Get-ModifiedPowerShellFile {
    <#
    .SYNOPSIS
        Lists existing executable PowerShell source paths affected by a comparison.
    .DESCRIPTION
        With HeadRef, compares committed revisions; an all-zero base selects the
        complete head tree, and an omitted base uses the head's first parent.
        Without HeadRef, includes staged, unstaged and non-ignored untracked files.
        Tests and deleted paths are excluded. Git failures terminate validation.
    .OUTPUTS
        System.String. Unique repository-relative paths with forward slashes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [string]$BaseRef = '',
        [string]$HeadRef = ''
    )

    if (-not [string]::IsNullOrWhiteSpace($HeadRef)) {
        if ([string]::IsNullOrWhiteSpace($BaseRef)) {
            $commitInfo = @(& git -C $RepositoryRoot rev-list --parents -n 1 $HeadRef)
            if ($LASTEXITCODE -ne 0) {
                throw 'Could not resolve the coverage comparison commit.'
            }
            $commitParts = ($commitInfo -join ' ').Split(' ', [StringSplitOptions]::RemoveEmptyEntries)
            $BaseRef = if ($commitParts.Count -gt 1) { $commitParts[1] } else { '0000000000000000000000000000000000000000' }
        }
        # A new branch/root commit has no prior tree; do not silently skip its files.
        if ($BaseRef -match '^0+$') {
            $output = @(& git -c core.quotepath=false -C $RepositoryRoot ls-tree -r --name-only -z $HeadRef)
        }
        else {
            $output = @(& git -c core.quotepath=false -C $RepositoryRoot diff --name-only -z --find-renames --diff-filter=ACMR "$BaseRef..$HeadRef" --)
        }
    }
    else {
        $comparisonRef = if ([string]::IsNullOrWhiteSpace($BaseRef)) { 'HEAD' } else { $BaseRef }
        $output = @(& git -c core.quotepath=false -C $RepositoryRoot diff --name-only -z --find-renames --diff-filter=ACMR $comparisonRef --)
        if ($LASTEXITCODE -ne 0) {
            throw 'Could not determine modified PowerShell files.'
        }
        $output += @(& git -c core.quotepath=false -C $RepositoryRoot ls-files --others --exclude-standard -z)
    }
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not determine modified PowerShell files.'
    }

    # git terminates every -z path with NUL, so join with NUL as well. Joining with a
    # newline would merge it into the first path of the next command's output and drop
    # that path from the gate.
    $paths = ($output -join ([char]0)).Split([char]0, [StringSplitOptions]::RemoveEmptyEntries)
    foreach ($path in @($paths | Sort-Object -Unique)) {
        $normalizedPath = $path.Replace('\', '/')
        if ($normalizedPath -match '\.(ps1|psm1)$' -and $normalizedPath -notmatch '(^|/)tests/|\.Tests\.(ps1|psm1)$' -and
            (Test-Path -LiteralPath (Join-Path $RepositoryRoot $path) -PathType Leaf)) {
            $normalizedPath
        }
    }
}

function Get-PowerShellFileCoverage {
    <#
    .SYNOPSIS
        Returns whole-file command coverage decisions for the supplied source paths.
    .DESCRIPTION
        Matches Pester's executed and missed commands by absolute path. Files with
        no commands are not applicable and pass; other files use the unrounded
        percentage, so display rounding cannot turn a failing result into a pass.
    .PARAMETER Coverage
        Pester CodeCoverage data containing CommandsExecuted and CommandsMissed.
    .PARAMETER MinimumPercent
        Inclusive per-file threshold, from 0 to 100; defaults to 65.
    .OUTPUTS
        PSCustomObject with Path, command counts, Percent, MinimumPercent, Passed
        and a human-readable Status for each requested file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ModifiedFiles,
        [Parameter(Mandatory)]$Coverage,
        [ValidateRange(0, 100)][double]$MinimumPercent = 65
    )

    foreach ($relativePath in $ModifiedFiles) {
        $fullPath = [IO.Path]::GetFullPath((Join-Path $RepositoryRoot $relativePath))
        $executedCount = @($Coverage.CommandsExecuted | Where-Object { $_.File -eq $fullPath }).Count
        $missedCount = @($Coverage.CommandsMissed | Where-Object { $_.File -eq $fullPath }).Count
        $totalCount = $executedCount + $missedCount
        $percent = if ($totalCount -eq 0) { 100.0 } else { 100.0 * $executedCount / $totalCount }
        [pscustomobject]@{
            Path = $relativePath
            ExecutedCommands = $executedCount
            TotalCommands = $totalCount
            Percent = $percent
            MinimumPercent = $MinimumPercent
            Passed = $percent -ge $MinimumPercent
            Status = if ($totalCount -eq 0) { 'No executable commands' } elseif ($percent -ge $MinimumPercent) { 'Passed' } else { 'Failed' }
        }
    }
}
function Merge-PowerShellCoverage {
    <#
    .SYNOPSIS
        Unions the coverage measured by separate validation shard processes.
    .DESCRIPTION
        Every shard instruments the same files, so a command is executed overall when
        any shard executed it, and missed overall only when every shard missed it.
        Commands are identified by file, start position and text so the same command
        reported by two shards is counted once. Accepts the Pester coverage object, its
        JSON projection, or a mix, so the validator can merge child results without
        reconstructing Pester types.
    .PARAMETER Coverage
        Coverage objects from each shard, in any order.
    .OUTPUTS
        PSCustomObject with CommandsExecuted and CommandsMissed arrays, which
        Get-PowerShellFileCoverage consumes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Coverage
    )

    $executed = [System.Collections.Generic.Dictionary[string, object]]::new()
    $missed = [System.Collections.Generic.Dictionary[string, object]]::new()
    foreach ($shard in $Coverage) {
        if ($null -eq $shard) {
            continue
        }
        foreach ($record in @($shard.CommandsExecuted)) {
            if ($null -eq $record) {
                continue
            }
            $executed[(Get-CoverageCommandKey -Record $record)] = $record
        }
        foreach ($record in @($shard.CommandsMissed)) {
            if ($null -eq $record) {
                continue
            }
            $missed[(Get-CoverageCommandKey -Record $record)] = $record
        }
    }
    [pscustomobject]@{
        CommandsExecuted = @($executed.Values)
        CommandsMissed   = @($missed.GetEnumerator() | Where-Object { -not $executed.ContainsKey($_.Key) } | ForEach-Object { $_.Value })
    }
}

function Get-CoverageCommandKey {
    <#
    .SYNOPSIS
        Builds the identity used to union shard coverage records.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Record
    )

    '{0}|{1}|{2}|{3}' -f $Record.File, $Record.StartLine, $Record.StartColumn, $Record.Command
}
