<#
.SYNOPSIS
    Exports Dataverse solutions and configured CMR app source into the repository.
.DESCRIPTION
    This script exports the Dataverse solutions defined in alm-config.psd1 from the connected
    Dataverse environment. Configured platform-managed CMR apps are cloned from their managed
    repositories into the configured source paths. Parallel mode exports managed and unmanaged
    packages to a working directory under TempDirectory before unpacking into the source tree.
    ArtifactStagingDirectory receives export diagnostics, not deployment packages.
    Configured Dynamics 365 app packages with no minimumVersion are read from the connected
    development environment and written to alm-config.psd1 before the solution export.
    The export pipeline commits these configuration changes with the other exported files.

    After exporting, it unpacks each solution into the source directory's solution folders.
    If any changes are detected in the unpacked solutions or configured repository-relative
    Code App source projects compared to the existing source, it increments the solution
    version in both the source and the environment.

    Hooks defined in alm-config.psd1 are invoked at various stages of the export process
    to allow for custom pre- and post-export actions. Declarative data entries are
    exported after solutions are unpacked and versioned, before the postExport hook.
    SharePoint PnP templates are exported after the preExport hook so it can prepare
    source-site state or refreshable federation credentials. Fabric workspace
    configuration is validated, but Fabric item folders are not exported by this
    script; commit them with Fabric Git integration or export them separately.

    Each classicPowerPagesSites entry is downloaded with pac pages download after the
    solutions. The download updates .portalconfig/manifest.yml (the record of deleted site
    content) and the per-environment .portalconfig/<host>-manifest.yml; commit both so
    later exports detect deletions, and keep the deployment-profiles folder, which PAC
    does not write.
    Inline mappings redirect unpacked components to their configured source paths
    without running buildCommand entries. Old/new comparison packages use the same
    mappings; Git change detection includes mapped source paths inside the repository.
.PARAMETER SourceDirectory
    Git working tree containing alm-config.psd1 and solutions. Run from that root
    when hooks use repository-relative paths.
.PARAMETER ArtifactStagingDirectory
    Root for export-logs; diagnostics are retained after worker cleanup.
.PARAMETER TempDirectory
    Scratch root for comparison packages and parallel export work. When omitted, a
    unique directory is created under the operating system temp path and removed
    when export finishes. Supply an existing usable path explicitly to override the
    default and retain that directory after export.
.PARAMETER EnvironmentName
    Diagnostic label and hook context value, not the connection target.
.PARAMETER BranchName
    Branch used to resolve buildVersion MAJOR.MINOR into solution Major.Build.
.PARAMETER DefaultBranchName
    Optional default branch for warnings; otherwise origin's symbolic HEAD is queried.
.PARAMETER PassThru
    Emits Parallel, TotalSeconds and WorkerTimings after successful completion.
.NOTES
    Requires installed dependencies, a default Dataverse connection and Git access
    to push reservation tags to origin. CMR app export also requires CMR API permissions
    and Git Credential Manager. The default connection is captured before
    package workers start and restored after workers finish so main-runspace hooks
    and Dataverse commands can continue using it.
    When d365Apps entries omit minimumVersion, the identity also needs Power Platform
    EnvironmentManagement.Environments.Read and AppManagement.ApplicationPackages.Read
    access to resolve the connected environment and read its installed packages.
    Changed solutions reserve a version before updating source XML and Dataverse.
    Failures do not roll back tags or source changes.
    Parallel worker resources are released in finally; diagnostics describe overall
    run status, not a per-solution transaction outcome.
.EXAMPLE
    .\pipelines\scripts\export.ps1 -SourceDirectory . -ArtifactStagingDirectory .\staging -TempDirectory .\export-work -BranchName main -DefaultBranchName main
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$SourceDirectory,

    [Parameter(Mandatory=$true)]
    [string]$ArtifactStagingDirectory,

    [string]$TempDirectory = [System.IO.Directory]::CreateDirectory([System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "alm4dataverse-export-$([guid]::NewGuid().ToString('N'))")).FullName,

    [Parameter(Mandatory=$false)]
    [string]$EnvironmentName = "Unknown",

    [Parameter(Mandatory=$true)]
    [string]$BranchName,

    [string]$DefaultBranchName,

    [switch]$PassThru
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'd365-apps.ps1')
. (Join-Path $PSScriptRoot 'cmr-apps.ps1')
. (Join-Path $PSScriptRoot 'fabric.ps1')
. (Join-Path $PSScriptRoot 'parallel-export.ps1')
. (Join-Path $PSScriptRoot 'playwright-tests.ps1')
. (Join-Path $PSScriptRoot 'solution-workarounds.ps1')

$removeDefaultTempDirectory = -not $PSBoundParameters.ContainsKey('TempDirectory')
try {
$exportClock = [System.Diagnostics.Stopwatch]::StartNew()
Write-AlmCiSection "Exporting Solutions from $EnvironmentName"

# Read solutions configuration
$solutionsConfig = Get-AlmConfig -BaseDirectory $SourceDirectory -LogConfig:$false
# Validate Fabric workspace declarations even though EXPORT does not write Fabric
# items; workspace source is committed by Fabric Git integration or fab export.
$null = @(Get-AlmFabricConfiguration -Config $solutionsConfig -BaseDirectory $SourceDirectory)
# Repositories with requiresDataverse false support EXPORT without a Dataverse connection and reject
# Dataverse-dependent settings before any API or filesystem work starts.
if (Assert-AlmDataverseIndependentConfiguration -Config $solutionsConfig -Operation 'EXPORT') {
    $null = @(Get-AlmDataEntry -Config $solutionsConfig)
    Assert-AlmHookConfiguration -Config $solutionsConfig -Operation Export
    $sharePointPnpSets = @(Get-AlmSharePointPnpConfiguration -Config $solutionsConfig -BaseDirectory $SourceDirectory)
    $exportableSharePointPnpSets = @($sharePointPnpSets | Where-Object Export)
    foreach ($set in $exportableSharePointPnpSets) {
        $siteUrl = [Environment]::GetEnvironmentVariable($set.SiteUrlEnvironmentVariable)
        if ([string]::IsNullOrWhiteSpace($siteUrl)) {
            throw "SharePoint PnP set '$($set.Name)' requires non-empty environment variable '$($set.SiteUrlEnvironmentVariable)' for EXPORT."
        }
    }
    if ($exportableSharePointPnpSets.Count -gt 0) {
        Assert-AlmSharePointPnpPrerequisite -ForExport
    }
    $exportHookContext = @{
        SourceDirectory = $SourceDirectory
        ArtifactStagingDirectory = $ArtifactStagingDirectory
        TempDirectory = $TempDirectory
        EnvironmentName = $EnvironmentName
    }
    Invoke-Hook -HookType "preExport" -BaseDirectory $SourceDirectory -Config $solutionsConfig -LogContext:$false -AdditionalContext $exportHookContext
    if ($exportableSharePointPnpSets.Count -gt 0) {
        Invoke-AlmSharePointPnpExport -Sets $sharePointPnpSets -SourceDirectory $SourceDirectory
    }
    Export-CmrApp -Config $solutionsConfig -SourceDirectory $SourceDirectory
    Invoke-Hook -HookType "postExport" -BaseDirectory $SourceDirectory -Config $solutionsConfig -LogContext:$false -AdditionalContext ($exportHookContext + @{
        SolutionHookResults = @{}
        ParallelExportSolutionHookResults = @{}
    })
    Write-AlmCiSection "Export completed successfully!"
    $exportClock.Stop()
    if ($PassThru) {
        [pscustomobject]@{
            Parallel      = $false
            TotalSeconds  = $exportClock.Elapsed.TotalSeconds
            WorkerTimings = @()
        }
    }
    return
}
# Validate declarative data before exporting solutions.
$null = @(Get-AlmDataEntry -Config $solutionsConfig)
Assert-AlmHookConfiguration -Config $solutionsConfig -Operation Export
$null = Export-AlmD365AppMinimumVersion -Config $solutionsConfig -SourceDirectory $SourceDirectory
$sharePointPnpSets = @(Get-AlmSharePointPnpConfiguration -Config $solutionsConfig -BaseDirectory $SourceDirectory)
$exportableSharePointPnpSets = @($sharePointPnpSets | Where-Object Export)
foreach ($set in $exportableSharePointPnpSets) {
    $siteUrl = [Environment]::GetEnvironmentVariable($set.SiteUrlEnvironmentVariable)
    if ([string]::IsNullOrWhiteSpace($siteUrl)) {
        throw "SharePoint PnP set '$($set.Name)' requires non-empty environment variable '$($set.SiteUrlEnvironmentVariable)' for EXPORT."
    }
}
if ($exportableSharePointPnpSets.Count -gt 0) {
    Assert-AlmSharePointPnpPrerequisite -ForExport
}
$exportSettings = Get-AlmExportSetting -Config $solutionsConfig
$workaroundSettings = Get-AlmWorkaroundSetting -Config $solutionsConfig
$exportConnection = Get-DataverseConnection -GetDefault
$solutionNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($solution in $solutionsConfig.solutions) {
    $solutionName = [string]$solution.name
    if (-not $solutionNames.Add($solutionName)) {
        throw "Duplicate solution in export configuration: $solutionName"
    }
}

$branchBaseVersion = Resolve-AlmBranchBaseVersion -Config $solutionsConfig -BranchName $BranchName
if (-not $branchBaseVersion.HasBranchOverride) {
    $defaultBranch = Resolve-AlmDefaultBranchName -RepositoryPath $SourceDirectory -DefaultBranchName $DefaultBranchName
    if ($branchBaseVersion.BranchName -cne $defaultBranch) {
        Write-AlmCiWarning "EXPORT is using buildVersion.default '$($branchBaseVersion.MajorMinor)' on non-default branch '$($branchBaseVersion.BranchName)' (default branch '$defaultBranch'). Configure buildVersion.branches for this branch to select an explicit base version."
    }
}

$exportHookContext = @{
    SourceDirectory = $SourceDirectory
    ArtifactStagingDirectory = $ArtifactStagingDirectory
    TempDirectory = $TempDirectory
    EnvironmentName = $EnvironmentName
}
$hasPreExportSolutionHooks = $solutionsConfig.ContainsKey('hooks') -and
    $solutionsConfig['hooks'] -is [hashtable] -and
    $solutionsConfig['hooks'].ContainsKey('preExportSolution') -and
    $solutionsConfig['hooks']['preExportSolution']
$hasParallelExportSolutionHooks = $solutionsConfig.ContainsKey('hooks') -and
    $solutionsConfig['hooks'] -is [hashtable] -and
    $solutionsConfig['hooks'].ContainsKey('parallelExportSolution') -and
    $solutionsConfig['hooks']['parallelExportSolution']
$hasPostExportSolutionHooks = $solutionsConfig.ContainsKey('hooks') -and
    $solutionsConfig['hooks'] -is [hashtable] -and
    $solutionsConfig['hooks'].ContainsKey('postExportSolution') -and
    $solutionsConfig['hooks']['postExportSolution']
Invoke-Hook -HookType "preExport" -BaseDirectory $SourceDirectory -Config $solutionsConfig -LogContext:$false -AdditionalContext $exportHookContext
# UI tests run after pre-export hooks so they can validate seeded data, and before
# solutions are captured so a failing gate never versions a broken environment.
$null = Invoke-AlmPlaywrightTestRun `
    -BaseDirectory $SourceDirectory `
    -Stage preExport `
    -EnvironmentName $EnvironmentName `
    -BaseUrl ([string]$env:DATAVERSE_URL) `
    -Config $solutionsConfig
if ($exportableSharePointPnpSets.Count -gt 0) {
    Invoke-AlmSharePointPnpExport -Sets $sharePointPnpSets -SourceDirectory $SourceDirectory
}

$exportPipeline = $null
$exportStatus = 'Failed'
$solutionHookResults = @{}
$parallelExportSolutionHookResults = @{}
$exportLogDirectory = Join-Path $ArtifactStagingDirectory 'export-logs'
$generatedMappingFiles = [System.Collections.Generic.List[string]]::new()
try {
$mappingEntriesBySolution = @{}
$mappingFilesBySolution = @{}
# Unpacking may create mapped sources on first export, so defer existence checks.
# Export validates mapping structure but never executes attached build commands.
foreach ($solution in $solutionsConfig.solutions) {
    $solutionName = [string]$solution.name
    $entries = @(Get-SolutionPackagerMappingEntry -Solution $solution)
    $mappingEntriesBySolution[$solutionName] = $entries
    if ($entries.Count -eq 0) { continue }

    $mappingXml = ConvertTo-SolutionPackagerMappingXml `
        -Entries $entries `
        -SourceDirectory $SourceDirectory `
        -SolutionPath (Join-Path $SourceDirectory "solutions/$solutionName") `
        -SolutionName $solutionName `
        -AllowMissingSource
    $mappingFile = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-mapping-$([guid]::NewGuid().ToString('N')).xml"
    $generatedMappingFiles.Add($mappingFile)
    [System.IO.File]::WriteAllText($mappingFile, $mappingXml, [System.Text.UTF8Encoding]::new($false))
    $mappingFilesBySolution[$solutionName] = $mappingFile
}

$mappedSolutions = @($mappingEntriesBySolution.GetEnumerator() | Where-Object { $_.Value.Count -gt 0 })
if ($mappedSolutions.Count -gt 0) {
    # Parallel workers only download packages; mappings apply during main-thread
    # expansion. Both modes also need mapped compression for old/new comparisons.
    $exportCommandName = if ($exportSettings.parallel) { 'Expand-DataverseSolutionFile' } else { 'Export-DataverseSolution' }
    $exportCommand = Get-Command -Name $exportCommandName -ErrorAction Stop
    $packCommand = Get-Command -Name 'Compress-DataverseSolutionFile' -ErrorAction Stop
    foreach ($command in @($exportCommand, $packCommand)) {
        if ($null -eq $command.Parameters -or -not $command.Parameters.ContainsKey('MappingFile')) {
            throw "Solution mappings in EXPORT require '$($command.Name)' to support -MappingFile. Update scriptDependencies in alm-config.psd1 to a compatible module version."
        }
    }
}

if ($exportSettings.parallel) {
    $exportPipeline = Start-AlmExportPipeline -Config $solutionsConfig -TempDirectory $TempDirectory -MaxParallel $exportSettings.maxParallel -BaseDirectory $SourceDirectory -AdditionalHookContext $exportHookContext
    $exportPipeline.LogDirectory = $exportLogDirectory
    Start-AlmQueuedExport -State $exportPipeline
}
for ($solutionIndex = 0; $solutionIndex -lt $solutionsConfig.solutions.Count; $solutionIndex++) {
    $solution = $solutionsConfig.solutions[$solutionIndex]
    $solutionName = $solution.name
    $exportZipPath = $null
    if ($null -ne $exportPipeline) {
        $exportZipPath = Wait-AlmSolutionExport -State $exportPipeline -SolutionName $solutionName
        if ($null -ne $exportConnection) { Set-DataverseConnectionAsDefault -Connection $exportConnection }
        else { Set-DataverseConnectionAsDefault -Clear }
    }
    elseif ($hasPreExportSolutionHooks -or $hasParallelExportSolutionHooks) {
        $preExportSolutionContext = $exportHookContext.Clone()
        $preExportSolutionContext.SolutionName = $solutionName
        $preExportSolutionContext.SolutionConfig = $solution
        $preExportSolutionContext.SolutionIndex = $solutionIndex
        $preExportSolutionContext.Connection = $exportConnection
        if ($hasPreExportSolutionHooks) {
            $null = Invoke-Hook -HookType preExportSolution -BaseDirectory $SourceDirectory -Config $solutionsConfig -AdditionalContext $preExportSolutionContext -LogContext:$false
        }
        if ($hasParallelExportSolutionHooks) {
            $parallelExportSolutionHookResults[$solutionName] = @(Invoke-Hook -HookType parallelExportSolution -BaseDirectory $SourceDirectory -Config $solutionsConfig -AdditionalContext $preExportSolutionContext -LogContext:$false)
        }
    }

    Write-Host "[$solutionName][Unpack] Started (managed and unmanaged)"

    if (-not (Test-Path "$SourceDirectory/solutions")) {
        New-Item -ItemType Directory -Path "$SourceDirectory/solutions" | Out-Null
    }

    if ((Test-Path $SourceDirectory/solutions/$solutionName)) {
        if ($workaroundSettings['agentFileAttachmentPaths']) {
            foreach ($repair in @(Repair-AlmAgentFileAttachmentSource -SolutionPath "$SourceDirectory/solutions/$solutionName")) {
                Format-AlmLogLine -SolutionName $solutionName -Phase Compare -Text "Normalized agent file attachment path '$($repair.OldPath)' to '$($repair.NewPath)' in existing source." | ForEach-Object { Write-Host $_ }
            }
        }
        $mappingFile = $mappingFilesBySolution[$solutionName]
        if (-not [string]::IsNullOrWhiteSpace($mappingFile)) {
            # An existing solution needs its old mapped sources for a meaningful
            # baseline package; validate before deleting the solution directory.
            $null = ConvertTo-SolutionPackagerMappingXml `
                -Entries $mappingEntriesBySolution[$solutionName] `
                -SourceDirectory $SourceDirectory `
                -SolutionPath "$SourceDirectory/solutions/$solutionName" `
                -SolutionName $solutionName
            Compress-DataverseSolutionFile -PackageType Managed -OutputPath "$TempDirectory/$solutionName-managed.old.zip" -Path "$SourceDirectory/solutions/$solutionName" -MappingFile $mappingFile
        } else {
            Compress-DataverseSolutionFile -PackageType Managed -OutputPath "$TempDirectory/$solutionName-managed.old.zip" -Path "$SourceDirectory/solutions/$solutionName"
        }
        Remove-Item -Recurse -Force "$SourceDirectory/solutions/$solutionName"
    }

    if ($null -ne $exportPipeline) {
        $mappingFile = $mappingFilesBySolution[$solutionName]
        if ([string]::IsNullOrWhiteSpace($mappingFile)) {
            & { $ProgressPreference = 'SilentlyContinue'; Expand-AlmExportSolution -ZipPath $exportZipPath -OutputPath "$SourceDirectory/solutions/$solutionName" } *>&1 |
                ForEach-Object { if ($_ -is [System.Management.Automation.ErrorRecord]) { throw $_ }; Format-AlmLogLine -SolutionName $solutionName -Phase Unpack -Text ([string]$_) | ForEach-Object { Write-Host $_ } }
        } else {
            & { $ProgressPreference = 'SilentlyContinue'; Expand-AlmExportSolution -ZipPath $exportZipPath -OutputPath "$SourceDirectory/solutions/$solutionName" -MappingFile $mappingFile } *>&1 |
                ForEach-Object { if ($_ -is [System.Management.Automation.ErrorRecord]) { throw $_ }; Format-AlmLogLine -SolutionName $solutionName -Phase Unpack -Text ([string]$_) | ForEach-Object { Write-Host $_ } }
        }
    } else {
        $mappingFile = $mappingFilesBySolution[$solutionName]
        if ([string]::IsNullOrWhiteSpace($mappingFile)) {
            & { $ProgressPreference = 'SilentlyContinue'; Export-DataverseSolution -Verbose -SolutionName $solutionName -OutFolder "$SourceDirectory/solutions/$solutionName" -UnpackMsApp } *>&1 |
                ForEach-Object { if ($_ -is [System.Management.Automation.ErrorRecord]) { throw $_ }; Format-AlmLogLine -SolutionName $solutionName -Phase ExportUnpack -Text ([string]$_) | ForEach-Object { Write-Host $_ } }
        } else {
            & { $ProgressPreference = 'SilentlyContinue'; Export-DataverseSolution -Verbose -SolutionName $solutionName -OutFolder "$SourceDirectory/solutions/$solutionName" -UnpackMsApp -MappingFile $mappingFile } *>&1 |
                ForEach-Object { if ($_ -is [System.Management.Automation.ErrorRecord]) { throw $_ }; Format-AlmLogLine -SolutionName $solutionName -Phase ExportUnpack -Text ([string]$_) | ForEach-Object { Write-Host $_ } }
        }
    }

    if ($workaroundSettings['agentFileAttachmentPaths']) {
        foreach ($repair in @(Repair-AlmAgentFileAttachmentSource -SolutionPath "$SourceDirectory/solutions/$solutionName")) {
            Format-AlmLogLine -SolutionName $solutionName -Phase Unpack -Text "Normalized agent file attachment path '$($repair.OldPath)' to '$($repair.NewPath)'." | ForEach-Object { Write-Host $_ }
        }
    }

    Write-Host "[$solutionName][Unpack] Completed"

    Write-Host "[$solutionName][Compare] Checking for changes"

    # This ensures that when we compare, the file is normalized compared to what we will generate
    # Indentation etc is different in the initial export.
    $solutionXmlPath = "$SourceDirectory/solutions/$solutionName/Other/Solution.xml"
    [xml]$solutionXml = Get-Content -Path $solutionXmlPath
    $solutionXml.Save($solutionXmlPath)

    # Mapped files can change outside solutions/<name>. Include only resolved paths
    # inside this repository (not its whole root), skipping unresolved placeholders,
    # so unrelated files and external mapping locations do not trigger version bumps.
    $gitStatusPathspecs = [System.Collections.Generic.List[string]]::new()
    $gitStatusPathspecs.Add("solutions/$solutionName")
    $repositoryRoot = [System.IO.Path]::GetFullPath($SourceDirectory)
    foreach ($mappingEntry in $mappingEntriesBySolution[$solutionName]) {
        $sourcePath = [string]$mappingEntry.Source
        if ($sourcePath -match '%[^%]+%') {
            $sourcePath = [System.Environment]::ExpandEnvironmentVariables($sourcePath)
            if ($sourcePath -match '%[^%]+%') { continue }
        }
        if (-not [System.IO.Path]::IsPathRooted($sourcePath)) {
            $sourcePath = Join-Path $SourceDirectory $sourcePath
        }
        $fullSourcePath = [System.IO.Path]::GetFullPath($sourcePath)
        $repositoryRelativePath = [System.IO.Path]::GetRelativePath($repositoryRoot, $fullSourcePath)
        $outsideRepository = [System.IO.Path]::IsPathRooted($repositoryRelativePath) -or
            $repositoryRelativePath -eq '..' -or
            $repositoryRelativePath.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [System.StringComparison]::Ordinal)
        if (-not $outsideRepository -and $repositoryRelativePath -ne '.') {
            $gitStatusPathspecs.Add($repositoryRelativePath.Replace('\', '/'))
        }
    }
    # Code App projects are configured source inputs even though their built
    # output is not unpacked into solutions/<name>. Include only repository-
    # relative projects; Get-SolutionCodeAppPath rejects external paths.
    foreach ($codeAppPath in (Get-SolutionCodeAppPath -Solution $solution -BaseDirectory $SourceDirectory)) {
        $codeAppRelativePath = [System.IO.Path]::GetRelativePath($repositoryRoot, $codeAppPath)
        if (-not [System.IO.Path]::IsPathRooted($codeAppRelativePath) -and
            $codeAppRelativePath -ne '.' -and
            $codeAppRelativePath -ne '..' -and
            -not $codeAppRelativePath.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [System.StringComparison]::Ordinal)) {
            $gitStatusPathspecs.Add($codeAppRelativePath.Replace('\', '/'))
        }
    }
    $gitStatusArguments = @('-C', $SourceDirectory, 'status', '--porcelain', '--') + $gitStatusPathspecs.ToArray()
    # Keep stderr out of the porcelain output stream: a successful git status
    # warning must not look like changed files, while failure context still
    # includes the captured stderr text. Restore the caller's preference so a
    # failing native command reaches the explicit exit-code check.
    $gitStatusErrorFile = Join-Path $TempDirectory "alm4dataverse-git-status-$([guid]::NewGuid().ToString('N')).stderr"
    $gitStatusExitCode = $null
    $gitStatus = @()
    $gitStatusErrorText = ''
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $global:LASTEXITCODE = $null
        $gitStatus = @(& git @gitStatusArguments 2>$gitStatusErrorFile)
        $gitStatusExitCode = $LASTEXITCODE
        if (Test-Path -LiteralPath $gitStatusErrorFile -PathType Leaf) {
            $gitStatusErrorText = (@(Get-Content -LiteralPath $gitStatusErrorFile) -join "`n").Trim()
        }
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
        if (Test-Path -LiteralPath $gitStatusErrorFile -PathType Leaf) {
            Remove-Item -LiteralPath $gitStatusErrorFile -Force -ErrorAction SilentlyContinue
        }
    }
    if ($null -eq $gitStatusExitCode -or ($gitStatusExitCode -isnot [int] -and $gitStatusExitCode -isnot [long])) {
        throw "Failed to check Git changes for solution '$solutionName': git status did not report an integer exit code."
    }
    if ($gitStatusExitCode -ne 0) {
        $gitStatusFailure = "Failed to check Git changes for solution '$solutionName': git status exited with code $gitStatusExitCode."
        if (-not [string]::IsNullOrWhiteSpace($gitStatusErrorText)) {
            $gitStatusFailure += " $gitStatusErrorText"
        }
        throw $gitStatusFailure
    }
    $gitStatusText = ($gitStatus | ForEach-Object { [string]$_ }) -join "`n"
    if ([string]::IsNullOrEmpty($gitStatusText)) {
        Write-AlmCiDebug "[$solutionName][Compare] No changes"
    } else {
        Write-AlmCiDebug "[$solutionName][Compare] Changes detected`n$gitStatusText"

        if ((Test-Path "$TempDirectory/$solutionName-managed.old.zip")) {
            $mappingFile = $mappingFilesBySolution[$solutionName]
            if ([string]::IsNullOrWhiteSpace($mappingFile)) {
                Compress-DataverseSolutionFile -PackageType Managed -OutputPath "$TempDirectory/$solutionName-managed.new.zip" -Path "$SourceDirectory/solutions/$solutionName"
            } else {
                Compress-DataverseSolutionFile -PackageType Managed -OutputPath "$TempDirectory/$solutionName-managed.new.zip" -Path "$SourceDirectory/solutions/$solutionName" -MappingFile $mappingFile
            }

            $changesareadditive = (Compare-DataverseSolutionComponents -FileToFile -SolutionFile "$TempDirectory/$solutionName-managed.new.zip" -TargetSolutionFile "$TempDirectory/$solutionName-managed.old.zip" -TestIfAdditive -Verbose)
            if ($changesareadditive) {
                Write-AlmCiDebug "[$solutionName][Compare] Changes are additive only."
            } else {
                Write-AlmCiDebug "[$solutionName][Compare] Changes include non-additive changes."
            }

            Remove-Item -Path "$TempDirectory/$solutionName-managed.old.zip","$TempDirectory/$solutionName-managed.new.zip"
        } else {
            $changesareadditive = $true
        }

        $solutionXmlPath = "$SourceDirectory/solutions/$solutionName/Other/Solution.xml"
        [xml]$solutionXml = Get-Content -Path $solutionXmlPath
        $currentVersion = [version] $solutionXml.ImportExportXml.SolutionManifest.Version

        # Branch bases occupy Major.Build. Minor/Revision are change counters and
        # reset when that base changes, before the additive/non-additive increment.
        $baseMatches = $currentVersion.Major -eq $branchBaseVersion.Major -and
            [Math]::Max(0, $currentVersion.Build) -eq $branchBaseVersion.Build
        if ($baseMatches) {
            $versionBeforeIncrement = [version]::new(
                $branchBaseVersion.Major,
                [Math]::Max(0, $currentVersion.Minor),
                $branchBaseVersion.Build,
                [Math]::Max(0, $currentVersion.Revision)
            )
        }
        else {
            Write-AlmCiDebug "[$solutionName][Version] Resetting solution version to branch base $($branchBaseVersion.Major).$($branchBaseVersion.Build)"
            $versionBeforeIncrement = [version]::new(
                $branchBaseVersion.Major,
                0,
                $branchBaseVersion.Build,
                0
            )
        }

        $newversion = Get-NextAlmSolutionVersion -Version $versionBeforeIncrement -IsAdditive $changesareadditive
        $newversion = Register-AlmSolutionVersion `
            -RepositoryPath $SourceDirectory `
            -SolutionName $solutionName `
            -Version $newversion `
            -IsAdditive $changesareadditive

        $solutionXml.ImportExportXml.SolutionManifest.Version = $newversion.ToString()
        $solutionXml.Save($solutionXmlPath)

        Write-AlmCiDebug "[$solutionName][Version] Reserved and updated solution folder to $newversion"

        if ($null -ne $exportPipeline) {
            # Version writes compete with package exports for the same Dataverse
            # operation budget, not just with other version writes.
            Wait-AlmOperationBudget `
                -Budget $exportPipeline.OperationBudget `
                -Cancellation $exportPipeline.Cancellation.Token `
                -TimeoutSeconds $exportPipeline.WaitTimeoutSeconds `
                -OperationLabel "[$solutionName][Version] environment version update"
            try { Set-DataverseSolution -UniqueName $solutionName -Version $newversion.ToString() }
            finally { $exportPipeline.OperationBudget.Release() | Out-Null }
        } else { Set-DataverseSolution -UniqueName $solutionName -Version $newversion.ToString() }
        Write-AlmCiDebug "[$solutionName][Version] Updated environment to $newversion"
    }

    Write-Host "[$solutionName][Compare] Completed"

    $postExportSolutionContext = $exportHookContext.Clone()
    $postExportSolutionContext.SolutionName = $solutionName
    $postExportSolutionContext.SolutionConfig = $solution
    $postExportSolutionContext.SolutionIndex = $solutionIndex
    if ($null -ne $exportPipeline) {
        Add-AlmPostExportSolutionHook -State $exportPipeline -SolutionConfig $solution -SolutionIndex $solutionIndex
    } elseif ($hasPostExportSolutionHooks) {
        $postExportSolutionContext.Connection = $exportConnection
        $solutionHookResults[$solutionName] = @(Invoke-Hook -HookType postExportSolution -BaseDirectory $SourceDirectory -Config $solutionsConfig -AdditionalContext $postExportSolutionContext -LogContext:$false)
    } else {
        $solutionHookResults[$solutionName] = @()
    }
}

if ($null -ne $exportPipeline) {
    Complete-AlmSolutionHook -State $exportPipeline
    if ($null -ne $exportConnection) { Set-DataverseConnectionAsDefault -Connection $exportConnection }
    else { Set-DataverseConnectionAsDefault -Clear }
    $solutionHookResults = $exportPipeline.SolutionHookResults
    $parallelExportSolutionHookResults = $exportPipeline.ParallelExportSolutionHookResults
}
# Classic Power Pages sites are downloaded after the solutions so the site content
# matches the customizations just exported, and before data and postExport so hooks
# can review the downloaded files.
$classicPowerPagesSites = @(Get-AlmClassicPowerPagesSite -Config $solutionsConfig -BaseDirectory $SourceDirectory -AllowMissingPath)
foreach ($classicSite in $classicPowerPagesSites) {
    Start-AlmCiGroup "Downloading classic Power Pages site '$($classicSite.Name)'"
    Export-ClassicPowerPagesSite -Site $classicSite -EnvironmentUrl $env:DATAVERSE_URL
    Stop-AlmCiGroup
}
# Declarative configuration data runs before postExport so hooks can review or
# post-process the generated JSON folders in the same EXPORT run.
Invoke-AlmDataExport -Config $solutionsConfig -BaseDirectory $SourceDirectory -AdditionalContext $exportHookContext -Connection $exportConnection
Export-CmrApp -Config $solutionsConfig -SourceDirectory $SourceDirectory
Invoke-Hook -HookType "postExport" -BaseDirectory $SourceDirectory -Config $solutionsConfig -LogContext:$false -AdditionalContext ($exportHookContext + @{
        SolutionHookResults = $solutionHookResults
        ParallelExportSolutionHookResults = $parallelExportSolutionHookResults
    })
$exportStatus = 'Succeeded'
} finally {
    foreach ($mappingFile in $generatedMappingFiles) {
        if (Test-Path -LiteralPath $mappingFile) { Remove-Item -LiteralPath $mappingFile -Force }
    }
    # Mapping XML is consumed on the main thread, not by package-export workers.
    # Stop workers before summarizing so teardown can contribute terminal timings.
    if ($null -ne $exportPipeline) {
        try { Stop-AlmExportPipeline -State $exportPipeline }
        finally {
            if ($null -ne $exportConnection) { Set-DataverseConnectionAsDefault -Connection $exportConnection }
            else { Set-DataverseConnectionAsDefault -Clear }
        }
    }
    New-Item -ItemType Directory -Path $exportLogDirectory -Force | Out-Null
    $summary = @(foreach ($solution in $solutionsConfig.solutions) {
        $name = $solution.name
        $timings = @()
        if ($null -ne $exportPipeline) { $timings = @($exportPipeline.Timings | Where-Object SolutionName -eq $name) }
        $row = [pscustomobject]@{
            Solution = $name
            RunStatus = $exportStatus
            PackagesCompleted = $(if ($null -ne $exportPipeline) { $timings.Count } else { $null })
            ExportSpanSeconds = $(if ($timings.Count) { (($timings.Finished | Sort-Object | Select-Object -Last 1) - ($timings.Started | Sort-Object | Select-Object -First 1)).TotalSeconds } else { $null })
        }
        Write-Host "[$name][Summary] Run=$exportStatus; packages=$($row.PackagesCompleted); export span=$($row.ExportSpanSeconds)s"
        $row
    })
    ConvertTo-Json -InputObject $summary -Depth 8 | Set-Content -LiteralPath (Join-Path $exportLogDirectory 'summary.json') -Encoding utf8
    if ($null -ne $exportPipeline) {
        ConvertTo-Json -InputObject $exportPipeline.Timings.ToArray() -Depth 8 | Set-Content -LiteralPath (Join-Path $exportLogDirectory 'timings.json') -Encoding utf8
    }
    if ($env:TF_BUILD) { Write-Host "##vso[artifact.upload containerfolder=export-logs;artifactname=export-logs]$exportLogDirectory" }
    Write-Host "[Export][Summary] Detailed logs: $exportLogDirectory"
}

Write-AlmCiSection "Export completed successfully!"
$exportClock.Stop()
if ($PassThru) {
    $workerTimings = @()
    if ($null -ne $exportPipeline) { $workerTimings = $exportPipeline.Timings.ToArray() }
    [pscustomobject]@{ Parallel = $exportSettings.parallel; TotalSeconds = $exportClock.Elapsed.TotalSeconds; WorkerTimings = $workerTimings }
}
}
finally {
    if ($removeDefaultTempDirectory -and (Test-Path -LiteralPath $TempDirectory -PathType Container)) {
        Remove-Item -LiteralPath $TempDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}
