BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/parallel-export.ps1')
    function Expand-DataverseSolutionFile {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($Path, $OutputPath, $PackageType, [switch]$UnpackMsapp, $MappingFile)
    }
}

Describe 'Parallel export configuration' {
    It 'uses defaults for missing and empty settings under strict mode' -ForEach @(
        @{ Config = @{} }
        @{ Config = @{ export = $null } }
        @{ Config = @{ export = @{} } }
        @{ Config = @{ export = @{ parallel = $null; maxParallel = ''; maxConcurrentOperations = '' } } }
    ) {
        Set-StrictMode -Version Latest
        $settings = Get-AlmExportSetting -Config $Config
        $settings.parallel | Should -BeTrue
        $settings.maxParallel | Should -Be 2
        $settings.maxConcurrentOperations | Should -Be 4
    }

    It 'preserves explicit sequential opt-out' {
        (Get-AlmExportSetting -Config @{ export = @{ parallel = $false } }).parallel | Should -BeFalse
    }

    It 'rejects invalid export settings' -ForEach @(
        @{ Config = @{ export = 'invalid' } }
        @{ Config = @{ export = @{ parallel = 'false' } } }
        @{ Config = @{ export = @{ maxParallel = 0 } } }
        @{ Config = @{ export = @{ maxParallel = 9 } } }
        @{ Config = @{ export = @{ maxConcurrentOperations = 0 } } }
        @{ Config = @{ export = @{ maxConcurrentOperations = 9 } } }
    ) {
        { Get-AlmExportSetting -Config $Config } | Should -Throw '*export*'
    }

    It 'accepts configured concurrency limits' {
        $settings = Get-AlmExportSetting -Config @{ export = @{ maxParallel = 8; maxConcurrentOperations = 1 } }
        $settings.maxParallel | Should -Be 8
        $settings.maxConcurrentOperations | Should -Be 1
    }
}

Describe 'Parallel export logging' {
    It 'prefixes every line with the solution and phase' {
        $lines = @(Format-AlmLogLine -SolutionName Example -Phase Export -Text "First`nSecond")
        $lines | Should -Be @('[Example][Export] First', '[Example][Export] Second')
    }

    It 'ignores a disposed event signal while a stopped worker unwinds' {
        $signal = [System.Threading.AutoResetEvent]::new($false)
        $signal.Dispose()
        $events = @{
            Queue  = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
            Signal = $signal
        }
        { Send-AlmExportEvent -Events $events -SolutionName Example -Phase Export -Message 'late' } | Should -Not -Throw
        $events.Queue.Count | Should -Be 1
    }

    It 'preserves CI directives before the log prefix' -ForEach @(
        @{ Text = '##vso[task.logissue type=warning]Detail'; Expected = '##vso[task.logissue type=warning][Example][Export] Detail' }
        @{ Text = '##[warning]Detail'; Expected = '##[warning][Example][Export] Detail' }
        @{ Text = '::error::Detail'; Expected = '::error::[Example][Export] Detail' }
    ) {
        Format-AlmLogLine -SolutionName Example -Phase Export -Text $Text | Should -Be $Expected
    }
}

Describe 'Parallel export mappings' {
    It 'passes generated mapping files to the solution unpack cmdlet' {
        Mock Expand-DataverseSolutionFile {}

        Expand-AlmExportSolution -ZipPath 'solution.zip' -OutputPath 'solutions/Example' -MappingFile 'mapping.xml'

        Should -Invoke Expand-DataverseSolutionFile -Times 1 -Exactly -ParameterFilter { $MappingFile -eq 'mapping.xml' }
    }
}

Describe 'Parallel export runtime' {
    BeforeAll {
        . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
        # This process-wide type coordinates separate runspaces. OrganizationDetail rejects a
        # clone's first lazy read unless the parent primed it, exposing the SDK warm-up contract.
        if (-not ('AlmExportTestClient' -as [type])) {
            Add-Type -TypeDefinition @'
public sealed class AlmExportTestClient : System.IDisposable
{
    private bool isCloning;
    private bool isClone;
    private static int started;
    private static int expectedStarts;
    private static int active;
    public static AlmExportTestClient Default { get; set; }
    public static int Peak { get; private set; }
    public static int Active { get { return active; } }
    public static int VersionUpdates { get; set; }
    public static bool HookDefaultCleared { get; set; }
    public static bool HookDefaultRestored { get; set; }
    public static bool ExportDefaultMatched { get; set; }
    public static bool ExportDefaultCleared { get; set; }
    public static bool ExportDefaultRestored { get; set; }
    public static System.Threading.CountdownEvent Started { get; private set; }
    public static System.Threading.ManualResetEventSlim Release { get; private set; }
    public bool DetailsRead { get; private set; }
    public bool Disposed { get; private set; }
    public object OrganizationDetail
    {
        get
        {
            if (!isCloning && !DetailsRead)
            {
                if (isClone) throw new System.InvalidOperationException("RefreshInstanceDetails");
                DetailsRead = true;
            }
            return this;
        }
    }
    public AlmExportTestClient Clone(object logger)
    {
        isCloning = true;
        try { _ = OrganizationDetail; return new AlmExportTestClient { DetailsRead = DetailsRead, isClone = true }; }
        finally { isCloning = false; }
    }
    public static void Reset(int count)
    {
        Started?.Dispose();
        Release?.Dispose();
        started = 0; active = 0; Peak = 0; VersionUpdates = 0; HookDefaultCleared = false; HookDefaultRestored = false; ExportDefaultMatched = false; ExportDefaultCleared = false; ExportDefaultRestored = false; expectedStarts = count;
        Started = new System.Threading.CountdownEvent(count);
        Release = new System.Threading.ManualResetEventSlim(false);
        Default = new AlmExportTestClient();
    }
    public void BeginExport()
    {
        _ = OrganizationDetail;
        int current = System.Threading.Interlocked.Increment(ref active);
        lock (typeof(AlmExportTestClient)) { if (current > Peak) Peak = current; }
        if (System.Threading.Interlocked.Increment(ref started) <= expectedStarts) Started.Signal();
    }
    public void AwaitRelease()
    {
        if (!Release.Wait(System.TimeSpan.FromSeconds(15))) throw new System.TimeoutException("Test export was not released");
    }
    public void EndExport() { System.Threading.Interlocked.Decrement(ref active); }
    public void Dispose() { Disposed = true; }
}
'@
        }
        # Workers import this real fixture module because Pester mocks do not cross runspaces.
        # Its export waits on the shared client barrier; pack/unpack only create comparison inputs.
        $script:exportModuleSource = @'
$script:DefaultConnection = $null
function Set-DataverseConnectionAsDefault { param($Connection, [switch]$Clear); if ($Clear) { [AlmExportTestClient]::HookDefaultCleared = ($null -ne $script:DefaultConnection); [AlmExportTestClient]::ExportDefaultCleared = ($null -ne $script:DefaultConnection) -or [AlmExportTestClient]::ExportDefaultCleared; $script:DefaultConnection = $null } else { $script:DefaultConnection = $Connection; if ([object]::ReferenceEquals($Connection, [AlmExportTestClient]::Default)) { [AlmExportTestClient]::HookDefaultRestored = $true; [AlmExportTestClient]::ExportDefaultRestored = $true } } }
function Get-DataverseConnection { param([switch]$GetDefault); if ($null -ne $script:DefaultConnection) { return $script:DefaultConnection }; [AlmExportTestClient]::Default }
function Write-TestSolution {
    param($OutputPath)
    New-Item -ItemType Directory -Path "$OutputPath/Other" -Force | Out-Null
    [xml]$document = '<ImportExportXml><SolutionManifest><Version>1.0.0.0</Version></SolutionManifest></ImportExportXml>'
    $document.Save("$OutputPath/Other/Solution.xml")
}
function Export-DataverseSolution {
    [CmdletBinding()]
    param($SolutionName, [switch]$Managed, $OutFile, $OutFolder, [switch]$UnpackMsApp, $Connection)
    if ($null -eq $Connection) { $Connection = [AlmExportTestClient]::Default }
    if ((Get-DataverseConnection -GetDefault) -ne $Connection) { throw 'The export worker did not initialize its default connection.' }
    [AlmExportTestClient]::ExportDefaultMatched = $true
    $Connection.BeginExport()
    try {
        if ($SolutionName -eq 'Hang') {
            if (-not $Managed) {
                $Connection.AwaitRelease()
                return
            }
            Start-Sleep -Milliseconds 200
            if ($OutFile) { Set-Content -LiteralPath $OutFile -Value $SolutionName }
            else { Write-TestSolution $OutFolder }
            return
        }
        if ($SolutionName -like 'Wave*') {
            Start-Sleep -Milliseconds 250
            if ($OutFile) { Set-Content -LiteralPath $OutFile -Value $SolutionName }
            else { Write-TestSolution $OutFolder }
            return
        }
        $Connection.AwaitRelease()
        Write-Verbose 'Export detail'
        if ($SolutionName -eq 'Failure') { throw "First failure detail`nSecond failure detail" }
        if ($OutFile) { Set-Content -LiteralPath $OutFile -Value $SolutionName }
        else { Write-TestSolution $OutFolder }
    } finally { $Connection.EndExport() }
}
function Expand-DataverseSolutionFile { param($Path, $OutputPath, $PackageType, [switch]$UnpackMsapp, $MappingFile); Write-TestSolution $OutputPath }
function Compress-DataverseSolutionFile { param($PackageType, $OutputPath, $Path); Set-Content -LiteralPath $OutputPath -Value 'baseline' }
function Set-DataverseSolution { param($UniqueName, $Version); [AlmExportTestClient]::VersionUpdates++ }
function Invoke-DataverseSQL { param($Connection, $Sql); if ($null -eq $Connection) { $Connection = $script:DefaultConnection }; if ($null -eq $Connection) { throw 'A connection is required.' }; [pscustomobject]@{ Connection = $Connection; Sql = $Sql } }
'@
    }

    BeforeEach {
        $script:savedExportModules = @(Get-Module Rnwood.Dataverse.Data.PowerShell)
        $exitCodeVariable = Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
        $script:savedExportExitCode = @{
            Exists = $null -ne $exitCodeVariable
            Value = $(if ($null -ne $exitCodeVariable) { $exitCodeVariable.Value } else { $null })
        }
        $script:workerRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:workerState = $null
        New-Item -ItemType Directory -Path $script:workerRoot -Force | Out-Null
        $modulePath = Join-Path $script:workerRoot 'Rnwood.Dataverse.Data.PowerShell.psm1'
        Set-Content -LiteralPath $modulePath -Value $script:exportModuleSource
        foreach ($module in $script:savedExportModules) { Remove-Module $module }
        Import-Module $modulePath -Global -Force
        # The outer mapping-propagation seam also handles parent-runspace unpacking;
        # worker runspaces use the importable module's separate implementation.
        Mock Expand-DataverseSolutionFile { Write-TestSolution $OutputPath }
        [AlmExportTestClient]::Reset(1)
    }

    AfterEach {
        # Unblock workers even after a failed assertion before stopping jobs and restoring modules.
        [AlmExportTestClient]::Release.Set()
        try {
            if ($null -ne $script:workerState) { Stop-AlmExportPipeline -State $script:workerState }
        }
        finally {
            Remove-Module Rnwood.Dataverse.Data.PowerShell -ErrorAction SilentlyContinue
            foreach ($module in $script:savedExportModules) { Import-Module $module.Path -Global }
            if ($script:savedExportExitCode.Exists) { $global:LASTEXITCODE = $script:savedExportExitCode.Value }
            else { Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue }
        }
    }

    AfterAll {
        [AlmExportTestClient]::Started.Dispose()
        [AlmExportTestClient]::Release.Dispose()
    }

    It 'bounds simultaneous operations to <Limit> and cleans up independent clients' -ForEach @(
        @{ Limit = 1 }
        @{ Limit = 2 }
    ) {
        [AlmExportTestClient]::Reset($Limit)
        $config = @{ solutions = @(@{ name = 'First' }, @{ name = 'Second' }); export = @{ maxConcurrentOperations = $Limit } }
        $script:workerState = Start-AlmExportPipeline -Config $config -TempDirectory $script:workerRoot -MaxParallel 2
        $state = $script:workerState
        $state.LogDirectory = Join-Path $script:workerRoot 'logs'
        $state.Connection.DetailsRead | Should -BeTrue
        Test-Path $state.HelpersPath | Should -BeTrue
        Start-AlmQueuedExport -State $state
        # Measure occupancy while workers are held, not elapsed wall time on a busy runner.
        [AlmExportTestClient]::Started.Wait([TimeSpan]::FromSeconds(10)) | Should -BeTrue
        [AlmExportTestClient]::Peak | Should -Be $Limit
        [AlmExportTestClient]::Release.Set()
        foreach ($name in @('First', 'Second')) {
            $zip = Wait-AlmSolutionExport -State $state -SolutionName $name
            Test-Path $zip | Should -BeTrue
            $state.CompletedExports[$name].Count | Should -Be 2
        }
        $state.Timings.Count | Should -Be 4
        $state.Clients.Count | Should -Be 4
        $state.OperationBudget.CurrentCount | Should -Be $Limit
        Stop-AlmExportPipeline -State $state
        $script:workerState = $null
        Test-Path $state.WorkDirectory | Should -BeFalse
        $state.Connection.Disposed | Should -BeFalse
        @($state.Clients | Where-Object { -not $_.Disposed }).Count | Should -Be 0
        @(Get-ChildItem $state.LogDirectory -Filter '*.log').Count | Should -Be 4
    }

    It 'sets the cloned connection as the export worker default and restores the original' {
        $script:workerState = Start-AlmExportPipeline -Config @{ solutions = @(@{ name = 'First' }) } -TempDirectory $script:workerRoot -MaxParallel 1
        [AlmExportTestClient]::Release.Set()

        Wait-AlmSolutionExport -State $script:workerState -SolutionName First | Should -Exist

        [AlmExportTestClient]::ExportDefaultMatched | Should -BeTrue
        [AlmExportTestClient]::ExportDefaultRestored | Should -BeTrue
        [AlmExportTestClient]::ExportDefaultCleared | Should -BeFalse
    }

    It 'propagates worker failure and preserves details without leaking operation slots' {
        $script:workerState = Start-AlmExportPipeline -Config @{ solutions = @(@{ name = 'Failure' }) } -TempDirectory $script:workerRoot -MaxParallel 1
        $script:workerState.LogDirectory = Join-Path $script:workerRoot 'failure-logs'
        [AlmExportTestClient]::Release.Set()
        { Wait-AlmSolutionExport -State $script:workerState -SolutionName Failure } | Should -Throw '*Failure*Worker failed*'
        $script:workerState.OperationBudget.CurrentCount | Should -Be 4
        $failureText = Get-Content (Join-Path $script:workerState.LogDirectory 'Failure-Export-Unmanaged.log') -Raw
        $failureText | Should -Match 'First failure detail'
        $failureText | Should -Match 'Second failure detail'
    }

    It 'sets the cloned connection as the hook default while later exports are still running' {
        [AlmExportTestClient]::Reset(2)
        $hookPath = Join-Path $script:workerRoot 'post-solution.ps1'
        Set-Content -LiteralPath $hookPath -Value 'param($Context); $query = Invoke-DataverseSQL -Sql ''SELECT 1''; $default = Get-DataverseConnection -GetDefault; [pscustomobject]@{ SolutionName = $Context.SolutionName; ActiveExports = [AlmExportTestClient]::Peak; HasConnection = ($null -ne $Context.Connection); QueryUsedContextConnection = ($query.Connection -eq $Context.Connection); DefaultMatchesContext = ($default -eq $Context.Connection) }'
        $config = @{
            solutions = @(@{ name = 'First' }, @{ name = 'Second' })
            hooks = @{ postExportSolution = $hookPath }
        }
        $script:workerState = Start-AlmExportPipeline -Config $config -TempDirectory $script:workerRoot -MaxParallel 2 -BaseDirectory $script:workerRoot
        Start-AlmQueuedExport -State $script:workerState
        [AlmExportTestClient]::Started.Wait([TimeSpan]::FromSeconds(10)) | Should -BeTrue

        Add-AlmPostExportSolutionHook -State $script:workerState -SolutionConfig $config.solutions[0] -SolutionIndex 0
        Complete-AlmPostExportSolutionHook -State $script:workerState

        $result = $script:workerState.SolutionHookResults.First[0]
        $result.ActiveExports | Should -Be 2
        $result.HasConnection | Should -BeTrue
        $result.QueryUsedContextConnection | Should -BeTrue
        $result.DefaultMatchesContext | Should -BeTrue
        [AlmExportTestClient]::HookDefaultRestored | Should -BeTrue
        [AlmExportTestClient]::HookDefaultCleared | Should -BeFalse
        [AlmExportTestClient]::Release.Set()
        Wait-AlmSolutionExport -State $script:workerState -SolutionName First | Should -Exist
        Wait-AlmSolutionExport -State $script:workerState -SolutionName Second | Should -Exist
    }

    It 'fails promptly with operation context when a worker wait exceeds importTimeoutSeconds' {
        $script:workerState = Start-AlmExportPipeline -Config @{ solutions = @(@{ name = 'Hang' }); importTimeoutSeconds = 1 } -TempDirectory $script:workerRoot -MaxParallel 1
        [AlmExportTestClient]::Release.Reset()
        Start-AlmQueuedExport -State $script:workerState
        [AlmExportTestClient]::Started.Wait([TimeSpan]::FromSeconds(10)) | Should -BeTrue
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        { Wait-AlmSolutionExport -State $script:workerState -SolutionName Hang } |
            Should -Throw '*Timed out after 1 seconds waiting for export workers*'
        $stopwatch.Elapsed.TotalSeconds | Should -BeLessThan 10
    }

    It 'keeps a hung worker deadline fixed while other workers emit start and completion events' {
        [AlmExportTestClient]::Reset(1)
        $solutions = @(@{ name = 'Hang' }) + @(1..8 | ForEach-Object { @{ name = "Wave$_" } })
        $script:workerState = Start-AlmExportPipeline -Config @{
            solutions            = $solutions
            export               = @{ maxParallel = 2; maxConcurrentOperations = 2 }
            importTimeoutSeconds = 1
        } -TempDirectory $script:workerRoot -MaxParallel 2
        [AlmExportTestClient]::Release.Reset()
        Start-AlmQueuedExport -State $script:workerState
        [AlmExportTestClient]::Started.Wait([TimeSpan]::FromSeconds(10)) | Should -BeTrue
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        { Wait-AlmSolutionExport -State $script:workerState -SolutionName Hang } |
            Should -Throw '*Timed out after 1 seconds waiting for export workers*'
        # The queued Wave workers keep producing start/completion events for
        # several seconds; they must not extend the hung worker's own deadline.
        $stopwatch.Elapsed.TotalSeconds | Should -BeLessThan 3
    }

    It 'defers disposal and keeps resources writable when stopped while a worker is blocked' {
        $script:workerState = Start-AlmExportPipeline -Config @{ solutions = @(@{ name = 'Hang' }) } -TempDirectory $script:workerRoot -MaxParallel 1
        [AlmExportTestClient]::Release.Reset()
        Start-AlmQueuedExport -State $script:workerState
        [AlmExportTestClient]::Started.Wait([TimeSpan]::FromSeconds(10)) | Should -BeTrue
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        { Stop-AlmExportPipeline -State $script:workerState } | Should -Not -Throw
        $stopwatch.Elapsed.TotalSeconds | Should -BeLessThan 10
        $script:workerState.CleanupDeferred | Should -BeTrue
        Test-Path -LiteralPath $script:workerState.WorkDirectory | Should -BeTrue
        $script:workerState.Connection.Disposed | Should -BeFalse

        $job = @($script:workerState.Jobs)[0]
        [AlmExportTestClient]::Release.Set()
        $deadline = [DateTime]::UtcNow.AddSeconds(10)
        while ($job.State -notin @('Completed', 'Failed', 'Stopped') -and [DateTime]::UtcNow -lt $deadline) {
            Start-Sleep -Milliseconds 20
        }
        $job.State | Should -BeIn @('Completed', 'Stopped')
        # A later teardown now completes disposal once the worker is terminal.
        { Stop-AlmExportPipeline -State $script:workerState } | Should -Not -Throw
        $script:workerState.Connection.Disposed | Should -BeFalse
        Test-Path -LiteralPath $script:workerState.WorkDirectory | Should -BeFalse
        $script:workerState = $null
    }

    It 'fails with the timed-out worker detail when a semaphore wait exceeds importTimeoutSeconds' {
        [AlmExportTestClient]::Reset(1)
        $script:workerState = Start-AlmExportPipeline -Config @{
            solutions     = @(@{ name = 'Hang' })
            export        = @{ maxConcurrentOperations = 1 }
            importTimeoutSeconds = 1
        } -TempDirectory $script:workerRoot -MaxParallel 2
        [AlmExportTestClient]::Release.Reset()
        Start-AlmQueuedExport -State $script:workerState
        [AlmExportTestClient]::Started.Wait([TimeSpan]::FromSeconds(10)) | Should -BeTrue
        # Keep the observer's own deadline longer so the worker's slot timeout
        # surfaces through Receive-AlmExportJob at operation level. Deadlines
        # were assigned when each worker started, so move existing workers out.
        $script:workerState.WaitTimeoutSeconds = 5
        foreach ($activeJob in @($script:workerState.ActiveExports)) {
            $activeJob.AlmWaitDeadline = [DateTime]::UtcNow.AddSeconds(5)
        }
        { Wait-AlmSolutionExport -State $script:workerState -SolutionName Hang } |
            Should -Throw '*Timed out after 1 seconds waiting for a Dataverse operation slot*'
    }

    It 'bounds hook waits with the configured operation timeout' {
        $hookPath = Join-Path $script:workerRoot 'hang-post-solution.ps1'
        Set-Content -LiteralPath $hookPath -Value @'
param($Context)
[AlmExportTestClient]::Release.Wait()
[pscustomobject]@{ SolutionName = $Context.SolutionName }
'@
        $config = @{
            solutions            = @(@{ name = 'First' })
            importTimeoutSeconds = 1
            hooks                = @{ postExportSolution = $hookPath }
        }
        $script:workerState = Start-AlmExportPipeline -Config $config -TempDirectory $script:workerRoot -BaseDirectory $script:workerRoot
        [AlmExportTestClient]::Release.Reset()
        Add-AlmPostExportSolutionHook -State $script:workerState -SolutionConfig $config.solutions[0] -SolutionIndex 0
        { Complete-AlmPostExportSolutionHook -State $script:workerState } |
            Should -Throw '*Timed out after 1 seconds waiting for export hook workers*'
    }

    It 'bounds operation budget waits and reports the blocked operation' {
        $budget = [System.Threading.SemaphoreSlim]::new(1, 1)
        $cancellation = [System.Threading.CancellationTokenSource]::new()
        try {
            $budget.Wait()
            { Wait-AlmOperationBudget -Budget $budget -Cancellation $cancellation.Token -TimeoutSeconds 1 -OperationLabel '[Example][Version] environment version update' } |
                Should -Throw '*Timed out after 1 seconds waiting for a Dataverse operation slot*'
        }
        finally {
            $cancellation.Dispose()
            $budget.Dispose()
        }
    }

    It 'clamps operation budget timeouts above the semaphore millisecond limit' {
        $budget = [System.Threading.SemaphoreSlim]::new(1, 1)
        $cancellation = [System.Threading.CancellationTokenSource]::new()
        try {
            { Wait-AlmOperationBudget -Budget $budget -Cancellation $cancellation.Token -TimeoutSeconds 2147483647 -OperationLabel '[Example][Version] environment version update' } |
                Should -Not -Throw
            $budget.CurrentCount | Should -Be 0
        }
        finally {
            $cancellation.Dispose()
            $budget.Dispose()
        }
    }

    It 'bounds explicit worker timeout overrides' {
        $script:workerState = Start-AlmExportPipeline -Config @{ solutions = @(@{ name = 'Hang' }) } -TempDirectory $script:workerRoot -MaxParallel 1 -WaitTimeoutSeconds 1
        [AlmExportTestClient]::Release.Reset()
        Start-AlmQueuedExport -State $script:workerState
        [AlmExportTestClient]::Started.Wait([TimeSpan]::FromSeconds(10)) | Should -BeTrue
        { Wait-AlmSolutionExport -State $script:workerState -SolutionName Hang } |
            Should -Throw '*Timed out after 1 seconds waiting for export workers*'
    }

    It 'propagates post-solution hook failures' {
        $hookPath = Join-Path $script:workerRoot 'failing-post-solution.ps1'
        Set-Content -LiteralPath $hookPath -Value "param(`$Context); throw 'Post-solution hook failed'"
        $config = @{
            solutions = @(@{ name = 'First' })
            hooks = @{ postExportSolution = $hookPath }
        }
        $script:workerState = Start-AlmExportPipeline -Config $config -TempDirectory $script:workerRoot -BaseDirectory $script:workerRoot
        Add-AlmPostExportSolutionHook -State $script:workerState -SolutionConfig $config.solutions[0] -SolutionIndex 0
        { Complete-AlmPostExportSolutionHook -State $script:workerState } | Should -Throw '*Worker failed*'
    }

    It 'runs parallel solution hooks alongside their own exports' {
        [AlmExportTestClient]::Reset(1)
        $hookPath = Join-Path $script:workerRoot 'parallel-solution.ps1'
        Set-Content -LiteralPath $hookPath -Value @'
param($Context)
if (-not [AlmExportTestClient]::Started.Wait([TimeSpan]::FromSeconds(10))) {
    throw 'The solution export did not start while the hook was running.'
}
[pscustomobject]@{
    SolutionName = $Context.SolutionName
    SolutionIndex = $Context.SolutionIndex
    ConfigMarker = $Context.Config.export.marker
    ActiveExports = [AlmExportTestClient]::Active
}
'@
        $config = @{
            solutions = @(@{ name = 'First' })
            export = @{ parallel = $true; marker = 'full-config' }
            hooks = @{ parallelExportSolution = $hookPath }
        }
        $script:workerState = Start-AlmExportPipeline -Config $config -TempDirectory $script:workerRoot -MaxParallel 2 -BaseDirectory $script:workerRoot
        Start-AlmQueuedExport -State $script:workerState
        [AlmExportTestClient]::Started.Wait([TimeSpan]::FromSeconds(10)) | Should -BeTrue

        $hookJob = @($script:workerState.ActiveSolutionHooks | Where-Object AlmPhase -eq 'parallelExportSolution')[0]
        $hookJob.Finished.WaitOne([TimeSpan]::FromSeconds(10)) | Should -BeTrue
        Invoke-AlmSolutionHookQueue -State $script:workerState

        $result = $script:workerState.ParallelExportSolutionHookResults.First[0]
        $result.SolutionIndex | Should -Be 0
        $result.ConfigMarker | Should -Be 'full-config'
        $result.ActiveExports | Should -BeGreaterThan 0

        [AlmExportTestClient]::Release.Set()
        Wait-AlmSolutionExport -State $script:workerState -SolutionName First | Should -Exist
    }

    It 'preserves hooks, unchanged versions and summaries with parallel=<Parallel>' -ForEach @(
        @{ Parallel = $false }
        @{ Parallel = $true }
    ) {
        [AlmExportTestClient]::Release.Set()
        $source = Join-Path $script:workerRoot 'source'
        $staging = Join-Path $script:workerRoot 'staging'
        $temp = Join-Path $script:workerRoot 'temp'
        New-Item -ItemType Directory -Path "$source/hooks", $staging, $temp -Force | Out-Null
        $preSolutionPath = Join-Path $source 'hooks/pre-solution.ps1'
        $parallelSolutionPath = Join-Path $source 'hooks/parallel-solution.ps1'
        $postSolutionPath = Join-Path $source 'hooks/post-solution.ps1'
        Set-Content "$source/hooks/pre.ps1" -Value "param(`$Context) Add-Content (Join-Path `$Context.SourceDirectory 'hook-order.log') 'pre'"
        Set-Content "$source/hooks/pre-solution.ps1" -Value @'
param($Context)
if ($null -eq $Context.Connection) { throw 'Missing per-solution connection.' }
Add-Content (Join-Path $Context.SourceDirectory 'hook-order.log') "preSolution-$($Context.SolutionName)"
'@
        Set-Content "$source/hooks/parallel-solution.ps1" -Value @'
param($Context)
[pscustomobject]@{
    SolutionName = $Context.SolutionName
    SolutionIndex = $Context.SolutionIndex
    ConfigParallel = [bool]$Context.Config.export.parallel
}
'@
        Set-Content "$source/hooks/post-solution.ps1" -Value @'
param($Context)
if ($null -eq $Context.Connection) { throw 'Missing per-solution connection.' }
[pscustomobject]@{ SolutionName = $Context.SolutionName; SolutionIndex = $Context.SolutionIndex }
'@
        Set-Content "$source/hooks/post.ps1" -Value @'
param($Context)
Add-Content (Join-Path $Context.SourceDirectory 'hook-order.log') 'post'
$summary = foreach ($name in ($Context.SolutionHookResults.Keys | Sort-Object)) {
    "${name}:$($Context.SolutionHookResults[$name][0].SolutionIndex)"
}
Set-Content (Join-Path $Context.SourceDirectory 'solution-hook-results.log') $summary
$parallelSummary = foreach ($name in ($Context.ParallelExportSolutionHookResults.Keys | Sort-Object)) {
    "${name}:$($Context.ParallelExportSolutionHookResults[$name][0].ConfigParallel)"
}
Set-Content (Join-Path $Context.SourceDirectory 'parallel-export-solution-hook-results.log') $parallelSummary
'@
        $preSolutionLiteral = "'" + $preSolutionPath.Replace("'", "''") + "'"
        $postSolutionLiteral = "'" + $postSolutionPath.Replace("'", "''") + "'"
        $parallelSolutionLiteral = "'" + $parallelSolutionPath.Replace("'", "''") + "'"
        Set-Content "$source/alm-config.psd1" -Value "@{ solutions = @(@{ name = 'First' }, @{ name = 'Second' }); export = @{ parallel = `$$Parallel }; buildVersion = @{ default = '1.0'; branches = @{} }; hooks = @{ preExport = 'hooks/pre.ps1'; preExportSolution = @($preSolutionLiteral); parallelExportSolution = @($parallelSolutionLiteral); postExportSolution = @($postSolutionLiteral); postExport = 'hooks/post.ps1' } }"
        foreach ($name in @('First', 'Second')) { Write-TestSolution "$source/solutions/$name" }
        Invoke-CheckedNativeCommand -Command git -Arguments @('-C', $source, 'init', '--quiet')
        Invoke-CheckedNativeCommand -Command git -Arguments @('-C', $source, 'add', '.')
        Invoke-CheckedNativeCommand -Command git -Arguments @('-C', $source, '-c', 'user.name=ExportTest', '-c', 'user.email=export-test@example.invalid', 'commit', '--quiet', '-m', 'Test baseline')
        Mock Get-AlmConfig { Import-PowerShellDataFile -Path (Join-Path $BaseDirectory 'alm-config.psd1') }
        Push-Location $source
        try {
            $result = & (Join-Path $repoRoot 'pipelines/scripts/export.ps1') -SourceDirectory $source -ArtifactStagingDirectory $staging -TempDirectory $temp -BranchName main -DefaultBranchName main -PassThru
        }
        finally { Pop-Location }
        $result.Parallel | Should -Be $Parallel
        $result.TotalSeconds | Should -BeGreaterOrEqual 0
        [AlmExportTestClient]::VersionUpdates | Should -Be 0
        @(Get-Content "$source/hook-order.log") | Should -Be @('pre', 'preSolution-First', 'preSolution-Second', 'post')
        @(Get-Content "$source/solution-hook-results.log") | Should -Be @('First:0', 'Second:1')
        @(Get-Content "$source/parallel-export-solution-hook-results.log") | Should -Be @("First:$Parallel", "Second:$Parallel")
        $summary = @(Get-Content "$staging/export-logs/summary.json" -Raw | ConvertFrom-Json)
        $summary.Count | Should -Be 2
        @($summary | Where-Object RunStatus -ne 'Succeeded').Count | Should -Be 0
        if ($Parallel) { $result.WorkerTimings.Count | Should -Be 4 }
        else { $result.WorkerTimings.Count | Should -Be 0 }
    }

    It 'does not initialize connections or temporary files under WhatIf' {
        $state = Start-AlmExportPipeline -Config @{ solutions = @(@{ name = 'First' }) } -TempDirectory $script:workerRoot -WhatIf
        $state | Should -BeNullOrEmpty
        [AlmExportTestClient]::Default.DetailsRead | Should -BeFalse
        @(Get-ChildItem $script:workerRoot -Directory).Count | Should -Be 0
    }

    It 'does not dequeue exports or clone clients under WhatIf' {
        $script:workerState = Start-AlmExportPipeline -Config @{ solutions = @(@{ name = 'First' }) } -TempDirectory $script:workerRoot
        Start-AlmQueuedExport -State $script:workerState -WhatIf
        $script:workerState.PendingExports.Count | Should -Be 2
        $script:workerState.Jobs.Count | Should -Be 0
        $script:workerState.Clients.Count | Should -Be 0
    }

    It 'cleans up owned resources even when ambient WhatIf is enabled' {
        $state = Start-AlmExportPipeline -Config @{ solutions = @(@{ name = 'First' }) } -TempDirectory $script:workerRoot
        $script:workerState = $state
        $savedWhatIfPreference = $WhatIfPreference
        try {
            $WhatIfPreference = $true
            Stop-AlmExportPipeline -State $state
            $script:workerState = $null
            Test-Path $state.WorkDirectory | Should -BeFalse
            $state.Connection.Disposed | Should -BeFalse
        }
        finally { $WhatIfPreference = $savedWhatIfPreference }
    }

    It 'fails promptly rather than waiting when worker startup is declined' {
        $script:workerState = Start-AlmExportPipeline -Config @{ solutions = @(@{ name = 'First' }) } -TempDirectory $script:workerRoot
        $savedWhatIfPreference = $WhatIfPreference
        try {
            $WhatIfPreference = $true
            { Wait-AlmSolutionExport -State $script:workerState -SolutionName First } | Should -Throw '*No active export workers*'
            $script:workerState.PendingExports.Count | Should -Be 2
            $script:workerState.Jobs.Count | Should -Be 0
        }
        finally { $WhatIfPreference = $savedWhatIfPreference }
    }
}