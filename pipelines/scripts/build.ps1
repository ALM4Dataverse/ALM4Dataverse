<#
.SYNOPSIS
    Builds the artifacts that can be used to deploy to a Dataverse environment.

.DESCRIPTION
    This script packs the solutions from the source directory into managed and unmanaged
    zip files in the artifact staging directory. It also builds configured Code Apps,
    code sites and CMR apps, validates and copies configured Power BI and Fabric
    workspace folders, copies additional assets, and creates a lock file for script
    dependencies. Module dependencies outside their configured paths must be listed as
    assets. Assets are staged before infrastructure validation and refreshed after
    packing. Folders configured under data in alm-config.psd1 are packaged
    automatically; a folder that has not been exported yet is skipped.

    Hooks defined in alm-config.psd1 are invoked at various stages of the build process
    to allow for custom pre- and post-build actions. BUILD also checks that detected
    package projects use the recommended static analysis configuration and reports
    mismatches as configuration warnings.

    Inline mapping buildCommand entries run after preBuild and before packing,
    allowing commands to produce mapped source files before their existence is
    checked. Mapping XML is generated for the pack cmdlet and removed in finally;
    mapped solutions require a cmdlet version supporting MappingFile.
.PARAMETER SourceDirectory
    The root directory containing the solution folders and alm-config.psd1 file.
.PARAMETER ArtifactStagingDirectory
    The directory where the built artifacts will be placed.
.PARAMETER SkipVersionCollisionGuard
    Skips the remote package-content claim for temporary packages, such as the
    unmanaged package created by IMPORT. Normal BUILD runs should not use this.
.PARAMETER SkipPackageDeployer
    Skips Package Deployer package generation, bundled module staging and recipient
    files even when usePackageDeployer is enabled. IMPORT uses this because IMPORT
    always uses script-based deployment and never uses Package Deployer.
.NOTES
    Run installdependencies.ps1 first in this process. Requires PowerShell 7 for
    parallel packing/checks. Checker failures write reports before throwing;
    missing assets or unresolved installed dependency versions also fail the build.
    Invalid data configuration fails before packing starts. Configured solutions with
    no exported files fail after the preBuild hook with an instruction to run EXPORT
    or remove the solution from the configuration.
    Artifact contents include deployment scripts, configuration, exact dependency
    versions and the pinned Fabric CLI version when Fabric workspaces are configured.
    The shared runtime copy excludes `.git` metadata, maintainer-only docs, setup,
    tests, tools and the CLI, and (in Git checkouts) Git-ignored files.
    Artifacts also include CMR client build output and deployment metadata;
    source-mode CMR artifacts include filtered project source while excluding CMR
    configuration, installed dependencies and unsafe files. When
    build.versionCollisionGuard is enabled, each solution package
    version is claimed against its content using a remote annotated Git tag; the
    build identity then needs permission to create tags. IMPORT skips this claim
    because its temporary package is deployed directly rather than published.
.EXAMPLE
    .\pipelines\scripts\build.ps1 -SourceDirectory . -ArtifactStagingDirectory .\artifacts
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$SourceDirectory,

    [Parameter(Mandatory=$true)]
    [string]$ArtifactStagingDirectory,

    [switch]$SkipVersionCollisionGuard,

    [switch]$SkipPackageDeployer
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'configuration-diagnostics.ps1')
. (Join-Path $PSScriptRoot 'd365-apps.ps1')
. (Join-Path $PSScriptRoot 'cmr-apps.ps1')
. (Join-Path $PSScriptRoot 'fabric.ps1')
. (Join-Path $PSScriptRoot 'solution-workarounds.ps1')
. (Join-Path $PSScriptRoot 'static-analysis.ps1')
. (Join-Path $PSScriptRoot 'package-deployment-context.ps1')

Write-AlmCiSection "Building Artifacts"

function Write-AlmRepositoryConfigurationDiagnostic {
    # Repository diagnostics are advisory and isolated so malformed solution files
    # cannot fail a build that would otherwise succeed. Suppressed findings stay
    # visible as an informational line with their scope and justification.
    param(
        [Parameter(Mandatory)][hashtable]$Configuration,
        [Parameter(Mandatory)][string]$BaseDirectory
    )

    $findings = @()
    try {
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $Configuration -RepositoryRoot $BaseDirectory
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $Configuration -RepositoryRoot $BaseDirectory -Facts $facts -IncludeSuppressed)
    }
    catch {
        Write-AlmCiDebug "Repository configuration diagnostics could not run: $($_.Exception.Message)"
        return
    }
    $errorCodes = [System.Collections.Generic.List[string]]::new()
    foreach ($finding in $findings) {
        if ([bool]$finding.Suppressed) {
            Write-AlmCiInfo "Suppressed configuration warning [$($finding.Code)] $($finding.Message) Scope: $($finding.SuppressionScope). Reason: $($finding.SuppressionReason)"
            continue
        }
        $details = if (-not [string]::IsNullOrWhiteSpace([string]$finding.DocumentationUrl)) { " Details: $($finding.DocumentationUrl)" } else { '' }
        if ([string]$finding.Severity -eq 'Error') {
            Write-AlmCiError "[$($finding.Code)] $($finding.Message) $($finding.Fix)$details"
            if (-not $errorCodes.Contains([string]$finding.Code)) { $errorCodes.Add([string]$finding.Code) }
            continue
        }
        Write-AlmCiWarning "[$($finding.Code)] $($finding.Message) $($finding.Fix)$details"
    }
    if ($errorCodes.Count -gt 0) {
        throw "Repository configuration produced $($errorCodes.Count) error-level warning rule(s) configured by warningErrors: $($errorCodes -join ', ')."
    }
}

function Get-PacCliInstalledPackageVersion {
    # Prefer the dotnet tool manifest for the .NET installation, then query the
    # Windows MSI launcher. Absence or unrecognized output returns '' for the
    # caller to reject; NuGet build metadata after '+' is not part of the pin.
    param(
        [string]$PacToolPath,
        [string]$PacPath
    )

    if (-not [string]::IsNullOrWhiteSpace($PacToolPath) -and (Test-Path $PacToolPath)) {
        $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
        if ($dotnet) {
            $toolListOutput = @(& $dotnet.Source tool list --tool-path $PacToolPath 2>&1)
            $toolListExitCode = $LASTEXITCODE
            if ($toolListExitCode -eq 0) {
                foreach ($line in $toolListOutput) {
                    if ([string]$line -match '^\s*microsoft\.powerapps\.cli\.tool\s+(\S+)\s+') {
                        return $Matches[1].Split('+')[0]
                    }
                }
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($PacPath) -or -not (Test-Path $PacPath)) {
        return ''
    }

    $versionOutput = @(& $PacPath --version 2>&1)
    if ($LASTEXITCODE -eq 0) {
        foreach ($line in $versionOutput) {
            $lineText = [string]$line
            if ($lineText -match '(?i)^\s*Version\s*:\s*(\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?)(?:\+[0-9A-Za-z\.-]+)?(?:\s|$)') {
                return $Matches[1]
            }
        }
    }

    $helpOutput = @(& $PacPath 2>&1)
    foreach ($line in $helpOutput) {
        $lineText = [string]$line
        if ($lineText -match '(?i)^\s*Version\s*:\s*(\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?)(?:\+[0-9A-Za-z\.-]+)?(?:\s|$)') {
            return $Matches[1]
        }
    }

    return ''
}

function Get-AlmBuildSetting {
    <#
    .SYNOPSIS
        Returns validated packing settings without mutating Config.
    .DESCRIPTION
        Defaults to parallel=true, maxParallel=2 and versionCollisionGuard=true.
        Null or empty-string entries retain defaults; explicit false is honored.
        Both Boolean settings must be Boolean and maxParallel an integer from 1 to 8.
    #>
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][hashtable]$Config)

    $settings = @{ parallel = $true; maxParallel = 2; versionCollisionGuard = $true }
    if ($Config.ContainsKey('build') -and $null -ne $Config.build) {
        if ($Config.build -isnot [hashtable]) { throw 'build must be a hashtable.' }
        foreach ($name in @('parallel', 'maxParallel', 'versionCollisionGuard')) {
            if ($Config.build.ContainsKey($name)) {
                $value = $Config.build[$name]
                if ($null -ne $value -and -not ($value -is [string] -and $value -eq '')) { $settings[$name] = $value }
            }
        }
    }
    if ($settings.parallel -isnot [bool]) { throw 'build.parallel must be $true or $false.' }
    if ($settings.versionCollisionGuard -isnot [bool]) { throw 'build.versionCollisionGuard must be $true or $false.' }
    if ($settings.maxParallel -isnot [int] -or $settings.maxParallel -lt 1 -or $settings.maxParallel -gt 8) {
        throw 'build.maxParallel must be an integer between 1 and 8.'
    }
    return $settings
}

function Assert-AlmSolutionSourceExported {
    <#
    .SYNOPSIS
        Fails when configured solutions have no exported files in the repository.
    .DESCRIPTION
        Setup commits alm-config.psd1 before the first EXPORT, and that push starts
        BUILD. Without this check, packing fails with a tool error that does not say
        what to do. Reports every solution whose solutions/<name> folder is absent or
        contains no files. A folder with files is left to the pack step, so this does
        not assume a particular unpacked layout.
    #>
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][string]$SourceDirectory
    )

    $missing = @(
        foreach ($solution in $Config.solutions) {
            $solutionPath = Join-Path $SourceDirectory "solutions/$($solution.name)"
            $hasFiles = (Test-Path -LiteralPath $solutionPath -PathType Container) -and
                $null -ne (Get-ChildItem -LiteralPath $solutionPath -File -Recurse -Force | Select-Object -First 1)
            if (-not $hasFiles) { [string]$solution.name }
        }
    )
    if ($missing.Count -eq 0) { return }

    $message = "No exported files were found for these configured solutions: $($missing -join ', '). " +
        'This is expected if you have just run setup or added a solution. ' +
        'Run EXPORT on this branch to add the files; BUILD then starts automatically. ' +
        "If you don't want to include a solution, remove it from 'solutions' in alm-config.psd1 or in the Configure solutions step of guided setup."
    Write-AlmCiError $message
    throw $message
}

function Get-SolutionBuildCommandPlan {
    <#
    .SYNOPSIS
        Validates mapping build commands and emits their ordered execution plans.
    .DESCRIPTION
        MappingPlans supplies SolutionIndex, SolutionName and normalized Entries.
        Entries without BuildCommand are skipped. Commands require a nonblank
        executable; arguments must be a string array and parallel a Boolean
        (default true). WorkingDirectory defaults to SourceDirectory or resolves
        a relative override to an existing directory; this is not a containment
        check against '..'. Invalid command configuration throws before execution.
        Plans retain solution/mapping indexes, display name, executable, arguments,
        working directory and Parallel. GroupIndex changes when the next actual
        command's parallel flag changes, so sequential runs form ordering barriers.
        An empty MappingPlans collection produces no plans.
    #>
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$MappingPlans,
        [Parameter(Mandatory)][string]$SourceDirectory
    )

    $plans = [System.Collections.Generic.List[object]]::new()
    $groupIndex = -1
    $previousParallel = $null
    foreach ($mappingPlan in $MappingPlans) {
        for ($mappingIndex = 0; $mappingIndex -lt $mappingPlan.Entries.Count; $mappingIndex++) {
            $command = $mappingPlan.Entries[$mappingIndex].BuildCommand
            if ($null -eq $command) {
                continue
            }
            if (-not $command.ContainsKey('executable') -or $command.executable -isnot [string] -or [string]::IsNullOrWhiteSpace($command.executable)) {
                throw "buildCommand for mapping $($mappingIndex + 1) in solution '$($mappingPlan.SolutionName)' must have a non-empty executable string."
            }

            $arguments = @()
            if ($command.ContainsKey('arguments') -and $null -ne $command.arguments) {
                if ($command.arguments -isnot [array] -or @($command.arguments | Where-Object { $_ -isnot [string] }).Count -gt 0) {
                    throw "buildCommand arguments for mapping $($mappingIndex + 1) in solution '$($mappingPlan.SolutionName)' must be an array of strings."
                }
                $arguments = @($command.arguments)
            }

            $parallel = $true
            if ($command.ContainsKey('parallel') -and $null -ne $command.parallel) {
                $parallel = $command.parallel
            }
            if ($parallel -isnot [bool]) {
                throw "buildCommand parallel for mapping $($mappingIndex + 1) in solution '$($mappingPlan.SolutionName)' must be `$true or `$false."
            }
            if ($null -eq $previousParallel -or $previousParallel -ne $parallel) {
                $groupIndex++
                $previousParallel = $parallel
            }

            $workingDirectory = $SourceDirectory
            if ($command.ContainsKey('workingDirectory') -and $null -ne $command.workingDirectory) {
                if ($command.workingDirectory -isnot [string]) {
                    throw "buildCommand workingDirectory for mapping $($mappingIndex + 1) in solution '$($mappingPlan.SolutionName)' must be a relative path string."
                }
                if (-not [string]::IsNullOrWhiteSpace($command.workingDirectory)) {
                    if ([System.IO.Path]::IsPathRooted($command.workingDirectory)) {
                        throw "buildCommand workingDirectory for mapping $($mappingIndex + 1) in solution '$($mappingPlan.SolutionName)' must be relative to the repository root."
                    }
                    $workingDirectory = [System.IO.Path]::GetFullPath((Join-Path $SourceDirectory $command.workingDirectory))
                }
            }
            if (-not (Test-Path -LiteralPath $workingDirectory -PathType Container)) {
                throw "buildCommand workingDirectory for mapping $($mappingIndex + 1) in solution '$($mappingPlan.SolutionName)' was not found: $workingDirectory"
            }

            $commandName = "mapping $($mappingIndex + 1)"
            if ($command.ContainsKey('name') -and $command.name -is [string] -and -not [string]::IsNullOrWhiteSpace($command.name)) {
                $commandName = $command.name
            }
            $plans.Add([pscustomobject]@{
                SolutionIndex    = $mappingPlan.SolutionIndex
                SolutionName     = $mappingPlan.SolutionName
                CommandIndex     = $mappingIndex
                CommandName      = $commandName
                Executable       = $command.executable
                Arguments        = [string[]]$arguments
                WorkingDirectory = $workingDirectory
                Parallel         = $parallel
                GroupIndex       = $groupIndex
            })
        }
    }
    return $plans.ToArray()
}

function Invoke-SolutionBuildCommand {
    <#
    .SYNOPSIS
        Runs one planned build command and returns captured output and error text.
    .DESCRIPTION
        Uses the plan's working directory, restoring the prior location in finally.
        Captures stdout/stderr as strings and reports invocation exceptions, native
        commands that do not report an exit code or exit nonzero, and PowerShell
        scripts or cmdlets that fail through error records, $? or a nonzero exit code
        through ErrorMessage rather than throwing from the command body. Location-entry
        failures can still throw. Returns SolutionName, CommandName, Output and
        ErrorMessage for the caller's grouped logging/failure gate; no command effects
        roll back.
    #>
    param([Parameter(Mandatory)][pscustomobject]$Plan)

    $output = @()
    $errorMessage = ''
    Push-Location -LiteralPath $Plan.WorkingDirectory
    try {
        $arguments = [string[]]$Plan.Arguments
        $resolvedCommand = Get-Command -Name $Plan.Executable -ErrorAction SilentlyContinue | Select-Object -First 1
        while ($null -ne $resolvedCommand -and $resolvedCommand.CommandType -eq 'Alias' -and $null -ne $resolvedCommand.ResolvedCommand) {
            $resolvedCommand = $resolvedCommand.ResolvedCommand
        }
        $isNativeCommand = $null -ne $resolvedCommand -and $resolvedCommand.CommandType -eq 'Application'
        # Clear any earlier exit code so a missing native result or a PowerShell
        # failure cannot inherit success from a previous command.
        $global:LASTEXITCODE = $null
        $rawOutput = & $Plan.Executable @arguments 2>&1
        $invocationSucceeded = $?
        $exitCode = $LASTEXITCODE
        $output = @($rawOutput | ForEach-Object { [string]$_ })
        if ($isNativeCommand) {
            if ($null -eq $exitCode) {
                $errorMessage = "Command '$($Plan.Executable)' did not report a native exit code."
            }
            elseif ($exitCode -ne 0) {
                $errorMessage = "Command exited with code $exitCode."
            }
        }
        else {
            $commandError = @($rawOutput | Where-Object {
                    $_ -is [System.Management.Automation.ErrorRecord] -and
                    $_.FullyQualifiedErrorId -notlike 'NativeCommandError*'
                }) | Select-Object -First 1
            if ($null -ne $commandError) {
                $errorMessage = $commandError.ToString()
            }
            elseif ($null -ne $exitCode -and $exitCode -ne 0) {
                $errorMessage = "Command exited with code $exitCode."
            }
            elseif (-not $invocationSucceeded) {
                $errorMessage = "Command '$($Plan.Executable)' failed."
            }
        }
    }
    catch {
        $errorMessage = ($_ | Out-String).TrimEnd()
    }
    finally {
        Pop-Location
    }

    return [pscustomobject]@{
        SolutionName = $Plan.SolutionName
        CommandName  = $Plan.CommandName
        Output       = $output
        ErrorMessage = $errorMessage
    }
}

function Test-AlmCodeProjectPathOverlap {
    <#
    .SYNOPSIS
        Tests whether two project or output directories share files.
    .DESCRIPTION
        Equal paths and one path nested inside the other overlap. Comparison uses
        the host filesystem case rules so Windows junctions/casing cannot hide a
        shared project directory.
    #>
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$FirstPath,
        [Parameter(Mandatory)][string]$SecondPath
    )

    $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
    $separator = [System.IO.Path]::DirectorySeparatorChar
    $alternateSeparator = [System.IO.Path]::AltDirectorySeparatorChar
    $first = [System.IO.Path]::GetFullPath($FirstPath).TrimEnd($separator, $alternateSeparator)
    $second = [System.IO.Path]::GetFullPath($SecondPath).TrimEnd($separator, $alternateSeparator)
    if ($first.Equals($second, $comparison)) { return $true }
    return $first.StartsWith($second + $separator, $comparison) -or $second.StartsWith($first + $separator, $comparison)
}

function Get-AlmCodeProjectPackageInfo {
    <#
    .SYNOPSIS
        Reads package name, dependency specs and workspaces for build scheduling.
    .DESCRIPTION
        Malformed package.json is left for npm/build validation to report; this
        helper only extracts metadata for dependency and shared-workspace safety
        checks and returns empty values when it cannot parse the file.
    #>
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$PackageJsonPath)

    $name = ''
    $dependencies = [ordered]@{}
    $workspaces = [System.Collections.Generic.List[string]]::new()
    try {
        $package = Get-Content -LiteralPath $PackageJsonPath -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($package -is [System.Collections.IDictionary]) {
            if ($package.Contains('name') -and $null -ne $package['name']) {
                $name = [string]$package['name']
            }
            foreach ($dependencyKind in @('dependencies', 'devDependencies', 'optionalDependencies', 'peerDependencies')) {
                if ($package.Contains($dependencyKind) -and $package[$dependencyKind] -is [System.Collections.IDictionary]) {
                    foreach ($dependencyName in $package[$dependencyKind].Keys) {
                        $dependencies[[string]$dependencyName] = [string]$package[$dependencyKind][$dependencyName]
                    }
                }
            }
            if ($package.Contains('workspaces') -and $null -ne $package['workspaces']) {
                $configuredWorkspaces = $package['workspaces']
                if ($configuredWorkspaces -is [System.Collections.IDictionary] -and $configuredWorkspaces.Contains('packages')) {
                    $configuredWorkspaces = $configuredWorkspaces['packages']
                }
                foreach ($workspace in @($configuredWorkspaces)) {
                    if ($workspace -is [string] -and -not [string]::IsNullOrWhiteSpace($workspace)) {
                        $workspaces.Add($workspace)
                    }
                }
            }
        }
    }
    catch {
        return [pscustomobject]@{ Name = ''; Dependencies = [ordered]@{}; Workspaces = @() }
    }

    return [pscustomobject]@{
        Name         = $name
        Dependencies = $dependencies
        Workspaces   = @($workspaces.ToArray())
    }
}

function Test-AlmCodeProjectDependsOn {
    <#
    .SYNOPSIS
        Detects a declared npm dependency or workspace relationship between projects.
    .DESCRIPTION
        Matches another configured project by package name in dependencies, by a
        file/link/workspace dependency target that resolves inside that project,
        or by a workspace glob covering the other project's repository-relative
        path. Dynamic dependency expressions are intentionally ignored.
    #>
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][pscustomobject]$From,
        [Parameter(Mandatory)][pscustomobject]$To
    )

    if (-not [string]::IsNullOrWhiteSpace([string]$To.PackageName) -and
        $From.Dependencies.Contains([string]$To.PackageName)) {
        return $true
    }

    foreach ($dependencySpec in @($From.Dependencies.Values)) {
        $specText = [string]$dependencySpec
        if ($specText -notmatch '^(?i)(file|link|workspace):(.+)$') { continue }
        if ($Matches[1] -ieq 'workspace') { continue }
        $target = $Matches[2].Trim()
        if ([string]::IsNullOrWhiteSpace($target)) { continue }
        if (-not [System.IO.Path]::IsPathRooted($target)) {
            $target = Join-Path $From.Path $target
        }
        # A local dependency can point at the project folder or a child file; both
        # resolve inside the other configured project.
        if (Test-AlmCodeProjectPathOverlap -FirstPath $target -SecondPath $To.Path) {
            return $true
        }
    }
    if ([string]::IsNullOrWhiteSpace($To.PackageName)) { return $false }

    $relativePath = [System.IO.Path]::GetRelativePath($From.Path, $To.Path).Replace('\', '/')
    foreach ($workspace in @($From.Workspaces)) {
        $pattern = ([string]$workspace).Replace('\', '/').Trim()
        if ([string]::IsNullOrWhiteSpace($pattern) -or $pattern.StartsWith('!')) { continue }
        $wildcard = [System.Management.Automation.WildcardPattern]::new($pattern.TrimEnd('/'), [System.Management.Automation.WildcardOptions]::IgnoreCase)
        if ($wildcard.IsMatch($relativePath)) { return $true }
        if (Test-AlmCodeProjectPathOverlap -FirstPath (Join-Path $From.Path $pattern) -SecondPath $To.Path) { return $true }
    }
    return $false
}

function Get-AlmCodeProjectBuildPlan {
    <#
    .SYNOPSIS
        Validates code app and code site projects and builds their ordered plan.
    .DESCRIPTION
        Returns one plan per distinct project in configuration order (code app and
        code site entries for the same solution in solution order, all apps before
        sites to preserve previous execution order). Each plan pre-validates the
        metadata, lock file, build path and npm executable before any npm command
        runs. Plans that share a project/output path or declare an npm/workspace
        relationship with another plan are marked Parallel = $false so they remain
        sequential in configured order.
    #>
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][string]$SourceDirectory
    )

    $plans = [System.Collections.Generic.List[object]]::new()
    $seenApps = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($solution in $Config.solutions) {
        foreach ($codeAppPath in (Get-SolutionCodeAppPath -Solution $solution -BaseDirectory $SourceDirectory)) {
            if (-not $seenApps.Add($codeAppPath)) { continue }

            $packageJsonPath = Join-Path $codeAppPath 'package.json'
            if (-not (Test-Path -LiteralPath $packageJsonPath -PathType Leaf)) {
                throw "Code app '$codeAppPath' must contain package.json to run its build."
            }
            $powerConfigPath = Join-Path $codeAppPath 'power.config.json'
            if (-not (Test-Path -LiteralPath $powerConfigPath -PathType Leaf)) {
                throw "Code app '$codeAppPath' must contain power.config.json before its build can run."
            }
            try {
                $powerConfig = Get-Content -LiteralPath $powerConfigPath -Raw | ConvertFrom-Json -AsHashtable
            }
            catch {
                throw "Code app '$codeAppPath' power.config.json is invalid JSON. $($_.Exception.Message)"
            }
            $configuredBuildPath = if ($powerConfig.ContainsKey('buildPath') -and
                -not [string]::IsNullOrWhiteSpace([string]$powerConfig.buildPath)) {
                [string]$powerConfig.buildPath
            } else {
                'dist'
            }
            $buildRoot = Get-CodeAppBuildRoot -CodeAppPath $codeAppPath -BuildPath $configuredBuildPath -AllowMissing
            if (-not (Test-Path -LiteralPath (Join-Path $codeAppPath 'package-lock.json') -PathType Leaf) -and
                -not (Test-Path -LiteralPath (Join-Path $codeAppPath 'npm-shrinkwrap.json') -PathType Leaf)) {
                throw "Code app '$codeAppPath' must contain package-lock.json or npm-shrinkwrap.json so its dependencies can be installed reproducibly."
            }
            $npm = Get-Command npm -ErrorAction SilentlyContinue
            if (-not $npm) {
                throw "npm is required to build code app '$codeAppPath'. Run installdependencies.ps1 -ForBuild to install the configured Node.js version."
            }
            $metadata = Get-AlmCodeProjectPackageInfo -PackageJsonPath $packageJsonPath
            $plans.Add([pscustomobject]@{
                Index            = $plans.Count
                Kind             = 'CodeApp'
                SolutionName     = [string]$solution.name
                Path             = [System.IO.Path]::GetFullPath($codeAppPath)
                RelativePath     = [System.IO.Path]::GetRelativePath([System.IO.Path]::GetFullPath($SourceDirectory), [System.IO.Path]::GetFullPath($codeAppPath))
                OutputPath       = [System.IO.Path]::GetFullPath($buildRoot)
                NpmPath          = [string]$npm.Source
                PackageName      = [string]$metadata.Name
                Dependencies     = $metadata.Dependencies
                Workspaces       = @($metadata.Workspaces)
                Parallel         = $true
                SequentialReason = ''
                FailureSentinelPath = ''
            })
        }
    }

    $seenSites = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($solution in $Config.solutions) {
        foreach ($codeSitePath in (Get-SolutionCodeSitePath -Solution $solution -BaseDirectory $SourceDirectory)) {
            if (-not $seenSites.Add($codeSitePath)) { continue }

            $packageJsonPath = Join-Path $codeSitePath 'package.json'
            if (-not (Test-Path -LiteralPath $packageJsonPath -PathType Leaf)) {
                throw "Code site '$codeSitePath' must contain package.json to run its build."
            }
            if (-not (Test-Path -LiteralPath (Join-Path $codeSitePath 'package-lock.json') -PathType Leaf) -and
                -not (Test-Path -LiteralPath (Join-Path $codeSitePath 'npm-shrinkwrap.json') -PathType Leaf)) {
                throw "Code site '$codeSitePath' must contain package-lock.json or npm-shrinkwrap.json so its dependencies can be installed reproducibly."
            }
            $siteManifest = Get-CodeSiteRuntimeManifest -CodeSitePath $codeSitePath -AllowMissingOutput
            $npm = Get-Command npm -ErrorAction SilentlyContinue
            if (-not $npm) {
                throw "npm is required to build code site '$codeSitePath'. Run installdependencies.ps1 -ForBuild to install the configured Node.js version."
            }
            $metadata = Get-AlmCodeProjectPackageInfo -PackageJsonPath $packageJsonPath
            $plans.Add([pscustomobject]@{
                Index            = $plans.Count
                Kind             = 'CodeSite'
                SolutionName     = [string]$solution.name
                Path             = [System.IO.Path]::GetFullPath($codeSitePath)
                RelativePath     = [System.IO.Path]::GetRelativePath([System.IO.Path]::GetFullPath($SourceDirectory), [System.IO.Path]::GetFullPath($codeSitePath))
                OutputPath       = [System.IO.Path]::GetFullPath($siteManifest.CompiledRoot)
                NpmPath          = [string]$npm.Source
                PackageName      = [string]$metadata.Name
                Dependencies     = $metadata.Dependencies
                Workspaces       = @($metadata.Workspaces)
                Parallel         = $true
                SequentialReason = ''
                FailureSentinelPath = ''
            })
        }
    }

    for ($index = 0; $index -lt $plans.Count; $index++) {
        for ($otherIndex = $index + 1; $otherIndex -lt $plans.Count; $otherIndex++) {
            $first = $plans[$index]
            $second = $plans[$otherIndex]
            $overlaps = (Test-AlmCodeProjectPathOverlap -FirstPath $first.Path -SecondPath $second.Path) -or
                (Test-AlmCodeProjectPathOverlap -FirstPath $first.Path -SecondPath $second.OutputPath) -or
                (Test-AlmCodeProjectPathOverlap -FirstPath $first.OutputPath -SecondPath $second.Path) -or
                (Test-AlmCodeProjectPathOverlap -FirstPath $first.OutputPath -SecondPath $second.OutputPath)
            $related = $false
            if (-not $overlaps) {
                $related = (Test-AlmCodeProjectDependsOn -From $first -To $second) -or (Test-AlmCodeProjectDependsOn -From $second -To $first)
            }
            if ($overlaps -or $related) {
                $reason = if ($overlaps) { 'shared project or output path' } else { 'declared npm or workspace dependency' }
                if ($first.Parallel) {
                    $first.Parallel = $false
                    $first.SequentialReason = "$reason with '$($second.RelativePath)'"
                }
                if ($second.Parallel) {
                    $second.Parallel = $false
                    $second.SequentialReason = "$reason with '$($first.RelativePath)'"
                }
            }
        }
    }

    return $plans.ToArray()
}

function Invoke-AlmCodeProjectBuild {
    <#
    .SYNOPSIS
        Runs npm ci and npm run build for one sequential code project plan.
    .DESCRIPTION
        Mirrors the parallel worker contract so sequential and parallel builds
        validate and log the same result shape. Captured output is replayed by the
        caller in plan order.
    #>
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Plan)

    $output = [System.Collections.Generic.List[string]]::new()
    $errorMessage = ''
    $installSeconds = 0.0
    $buildSeconds = 0.0
    $totalWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $npmCommand = [string]$Plan.NpmPath
    try {
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            Push-Location -LiteralPath $Plan.Path
            try {
                $installWatch = [System.Diagnostics.Stopwatch]::StartNew()
                $installLines = @(& $npmCommand ci 2>&1 | ForEach-Object { [string]$_ })
                $installExitCode = $LASTEXITCODE
                $installWatch.Stop()
                $installSeconds = $installWatch.Elapsed.TotalSeconds
                foreach ($line in $installLines) { $output.Add($line) }
                if ($null -ne $installExitCode -and $installExitCode -ne 0) {
                    throw "Native command '$($Plan.NpmPath)' failed with exit code $installExitCode."
                }

                $buildWatch = [System.Diagnostics.Stopwatch]::StartNew()
                $buildLines = @(& $npmCommand run build 2>&1 | ForEach-Object { [string]$_ })
                $buildExitCode = $LASTEXITCODE
                $buildWatch.Stop()
                $buildSeconds = $buildWatch.Elapsed.TotalSeconds
                foreach ($line in $buildLines) { $output.Add($line) }
                if ($null -ne $buildExitCode -and $buildExitCode -ne 0) {
                    throw "Native command '$($Plan.NpmPath)' failed with exit code $buildExitCode."
                }
            }
            finally {
                Pop-Location
                $ErrorActionPreference = $previousErrorActionPreference
            }
        }
        finally {
            if ($ErrorActionPreference -ne $previousErrorActionPreference) { $ErrorActionPreference = $previousErrorActionPreference }
        }
    }
    catch {
        $errorMessage = [string]$_.Exception.Message
    }
    finally {
        $totalWatch.Stop()
        if (-not [string]::IsNullOrWhiteSpace($errorMessage) -and -not [string]::IsNullOrWhiteSpace($Plan.FailureSentinelPath)) {
            try { [System.IO.File]::WriteAllText($Plan.FailureSentinelPath, $Plan.RelativePath) } catch { $null = $_ }
        }
    }

    return [pscustomobject]@{
        Index          = $Plan.Index
        Kind           = $Plan.Kind
        Path           = $Plan.Path
        Output         = @($output.ToArray())
        ErrorMessage   = $errorMessage
        InstallSeconds = $installSeconds
        BuildSeconds   = $buildSeconds
        TotalSeconds   = $totalWatch.Elapsed.TotalSeconds
        Skipped        = $false
    }
}

function New-SolutionCheckSeverityCount {
    return [ordered]@{
        Critical      = 0
        High          = 0
        Medium        = 0
        Low           = 0
        Informational = 0
    }
}

function Convert-SolutionCheckSeverityToRank {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Severity
    )

    switch ($Severity.Trim().ToLowerInvariant()) {
        'critical'      { return 5 }
        'high'          { return 4 }
        'medium'        { return 3 }
        'low'           { return 2 }
        'informational' { return 1 }
        default         { throw "Unknown solution check severity '$Severity'. Supported values: Critical, High, Medium, Low, Informational." }
    }
}

function Convert-SolutionCheckRankToSeverity {
    # Unknown ranks represent no findings; unlike severity-to-rank, this does not throw.
    param(
        [Parameter(Mandatory = $true)]
        [int]$Rank
    )

    switch ($Rank) {
        5 { return 'Critical' }
        4 { return 'High' }
        3 { return 'Medium' }
        2 { return 'Low' }
        1 { return 'Informational' }
        default { return 'None' }
    }
}

function Get-SolutionCheckHighestSeverity {
    # Missing or zero counts do not count as findings; return the 'None' sentinel.
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$SeverityCounts
    )

    foreach ($severity in @('Critical', 'High', 'Medium', 'Low', 'Informational')) {
        if ($SeverityCounts[$severity] -gt 0) {
            return $severity
        }
    }

    return 'None'
}

function ConvertFrom-SolutionCheckSeverityText {
    # Parse PAC's textual summaries, not SARIF: repeated "Severity[:=] count" entries
    # accumulate, and unmatched categories remain zero. Keep the worker parser aligned.
    param(
        [Parameter(Mandatory = $true)]
        [string]$ConsoleText
    )

    $counts = New-SolutionCheckSeverityCount

    foreach ($severity in @('Critical', 'High', 'Medium', 'Low', 'Informational')) {
        $escaped = [regex]::Escape($severity)
        $severityMatches = [regex]::Matches($ConsoleText, "(?im)\b$escaped\b(?:\s+issues?)?\s*[:=]\s*(\d+)\b")
        foreach ($match in $severityMatches) {
            $counts[$severity] += [int]$match.Groups[1].Value
        }
    }

    return $counts
}

function Resolve-SolutionCheckExcludedFile {
    <#
    .SYNOPSIS
        Expands exclusion patterns to unique absolute file paths for PAC.
    .DESCRIPTION
        Relative patterns resolve under solutions/SolutionName; rooted patterns
        remain rooted. Null/blank entries are ignored and unmatched entries warn
        rather than failing the check. Patterns may match recursively.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourceDirectory,

        [Parameter(Mandatory = $true)]
        [string]$SolutionName,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [array]$Patterns
    )

    $solutionRoot = Join-Path $SourceDirectory "solutions/$SolutionName"
    $resolvedFiles = New-Object System.Collections.Generic.List[string]

    foreach ($pattern in $Patterns) {
        if ($null -eq $pattern) {
            continue
        }

        $patternText = [string]$pattern
        if ([string]::IsNullOrWhiteSpace($patternText)) {
            continue
        }

        $patternText = $patternText.Trim()
        $searchPath = if ([System.IO.Path]::IsPathRooted($patternText)) {
            $patternText
        }
        else {
            Join-Path $solutionRoot $patternText
        }

        $matchedFiles = @(Get-ChildItem -Path $searchPath -File -Recurse -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
        if ($matchedFiles.Count -eq 0 -and (Test-Path $searchPath -PathType Leaf)) {
            $matchedFiles = @((Resolve-Path $searchPath | Select-Object -ExpandProperty Path))
        }

        if ($matchedFiles.Count -eq 0) {
            Write-AlmCiWarning "No files matched excludedFiles pattern '$patternText' for solution '$SolutionName'."
            continue
        }

        foreach ($match in $matchedFiles) {
            if (-not $resolvedFiles.Contains($match)) {
                $resolvedFiles.Add($match)
            }
        }
    }

    return @($resolvedFiles.ToArray())
}

function ConvertTo-SolutionCheckRuleOverrideFile {
    <#
    .SYNOPSIS
        Resolves an override path or writes structured overrides as JSON.
    .DESCRIPTION
        Null/blank returns ''; a nonblank string is passed through without path
        validation. Hashtable/array inputs overwrite a solution-named JSON file in
        the existing ReportRoot and return its path. Other types throw.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$ReportRoot,

        [Parameter(Mandatory = $true)]
        [string]$SolutionName,

        $RuleLevelOverride
    )

    if ($null -eq $RuleLevelOverride) {
        return ''
    }

    if ($RuleLevelOverride -is [string]) {
        $candidate = [string]$RuleLevelOverride
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            return ''
        }

        return $candidate
    }

    $safeSolutionName = $SolutionName -replace '[^a-zA-Z0-9._-]', '_'
    $overridePath = Join-Path $ReportRoot "$safeSolutionName-ruleLevelOverride.json"

    if ($RuleLevelOverride -is [hashtable]) {
        @($RuleLevelOverride) | ConvertTo-Json -Depth 20 | Out-File -FilePath $overridePath -Encoding UTF8
        return $overridePath
    }

    if ($RuleLevelOverride -is [array]) {
        @($RuleLevelOverride) | ConvertTo-Json -Depth 20 | Out-File -FilePath $overridePath -Encoding UTF8
        return $overridePath
    }

    throw "solutionCheck.ruleLevelOverride for solution '$SolutionName' must be a JSON file path string, hashtable, or array."
}

function Write-SolutionCheckSummary {
    <#
    .SYNOPSIS
        Writes Markdown/JSON checker results and publishes available CI summaries.
    .DESCRIPTION
        Results require SolutionName, Error, ThresholdBreached, FailThreshold,
        HighestSeverity and SeverityCounts. Overwrites both requested files, appends
        Markdown to GITHUB_STEP_SUMMARY when set and emits an Azure summary attachment.
        Error takes display precedence over threshold failure.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [array]$Results,

        [Parameter(Mandatory = $true)]
        [string]$SummaryPath,

        [Parameter(Mandatory = $true)]
        [string]$SummaryJsonPath
    )

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Solution Check Summary')
    $lines.Add('')
    $lines.Add('| Solution | Status | Threshold | Highest | Critical | High | Medium | Low | Informational | Details |')
    $lines.Add('|---|---:|---:|---:|---:|---:|---:|---:|---:|---|')

    foreach ($result in $Results) {
        $status = if ($result.Error) {
            'Error'
        }
        elseif ($result.ThresholdBreached) {
            'Failed'
        }
        else {
            'Passed'
        }
        $details = if ($result.Error) {
            if ($result.PSObject.Properties['ErrorMessage']) { [string]$result.ErrorMessage } else { '' }
        }
        elseif ($result.ThresholdBreached) {
            "Highest severity '$($result.HighestSeverity)' met threshold '$($result.FailThreshold)'."
        }
        else {
            ''
        }
        $details = ($details -replace '\r?\n', ' ').Replace('|', '\|')
        $solutionLabel = ([string]$result.SolutionName).Replace('|', '\|')

        $lines.Add("| $solutionLabel | $status | $($result.FailThreshold) | $($result.HighestSeverity) | $($result.SeverityCounts.Critical) | $($result.SeverityCounts.High) | $($result.SeverityCounts.Medium) | $($result.SeverityCounts.Low) | $($result.SeverityCounts.Informational) | $details |")
    }

    $lines.Add('')
    $lines.Add('Per-solution PAC logs are under each solution folder inside `solution-check/`.')
    $summaryText = $lines -join "`r`n"
    $summaryText | Out-File -FilePath $SummaryPath -Encoding UTF8

    $jsonSummary = @{
        generatedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
        results = $Results
    }
    $jsonSummary | ConvertTo-Json -Depth 30 | Out-File -FilePath $SummaryJsonPath -Encoding UTF8

    Write-AlmCiSummaryFile -Path $SummaryPath
}

function Invoke-SolutionCheck {
    <#
    .SYNOPSIS
        Checks enabled packed solutions and fails after collecting their reports.
    .DESCRIPTION
        Merges global and per-solution settings with Merge-AlmConfigValue. Uses
        global maxParallel (default 4, clamped to at least 1), not packing limits.
        Disabled solutions are skipped. Worker exceptions/nonzero PAC exits fail,
        as do findings at or above failThreshold (default Critical). Reports live
        under ArtifactStagingDirectory/solution-check; no result objects are returned.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config,

        [Parameter(Mandatory = $true)]
        [string]$SourceDirectory,

        [Parameter(Mandatory = $true)]
        [string]$ArtifactStagingDirectory
    )

    $globalSolutionCheck = @{}
    if ($Config.solutionCheck -is [hashtable]) {
        $globalSolutionCheck = $Config.solutionCheck
    }

    $solutionCheckEnabled = $false
    foreach ($solution in $Config.solutions) {
        $solutionLevel = if ($solution.ContainsKey('solutionCheck') -and $solution.solutionCheck -is [hashtable]) { $solution.solutionCheck } else { @{} }
        $merged = Merge-AlmConfigValue -DefaultValue $globalSolutionCheck -OverrideValue $solutionLevel
        if ($merged -is [hashtable] -and $merged.ContainsKey('enabled') -and [bool]$merged.enabled) {
            $solutionCheckEnabled = $true
            break
        }
    }

    if (-not $solutionCheckEnabled) {
        Write-AlmCiSection "Solution check skipped (solutionCheck.enabled is false for all solutions)."
        return
    }

    $solutionCheckRoot = Join-Path $ArtifactStagingDirectory 'solution-check'
    if (-not (Test-Path $solutionCheckRoot)) {
        New-Item -ItemType Directory -Path $solutionCheckRoot -Force | Out-Null
    }

    $maxParallel = 4
    if ($globalSolutionCheck.ContainsKey('maxParallel') -and $null -ne $globalSolutionCheck.maxParallel) {
        $maxParallel = [int]$globalSolutionCheck.maxParallel
    }
    if ($maxParallel -lt 1) {
        $maxParallel = 1
    }

    $plans = New-Object System.Collections.Generic.List[object]
    foreach ($solution in $Config.solutions) {
        $solutionName = [string]$solution.name
        $solutionLevel = if ($solution.ContainsKey('solutionCheck') -and $solution.solutionCheck -is [hashtable]) { $solution.solutionCheck } else { @{} }
        $settings = Merge-AlmConfigValue -DefaultValue $globalSolutionCheck -OverrideValue $solutionLevel
        if (-not ($settings -is [hashtable])) {
            continue
        }

        $enabled = $settings.ContainsKey('enabled') -and [bool]$settings.enabled
        if (-not $enabled) {
            continue
        }

        $geo = if ($settings.ContainsKey('geo') -and -not [string]::IsNullOrWhiteSpace([string]$settings.geo)) {
            [string]$settings.geo
        }
        else {
            'Europe'
        }

        $ruleSetRaw = if ($settings.ContainsKey('ruleSet')) { [string]$settings.ruleSet } else { '' }
        $ruleSetValue = if ([string]::IsNullOrWhiteSpace($ruleSetRaw) -or $ruleSetRaw.Trim().ToLowerInvariant() -eq 'none') {
            ''
        }
        else {
            $ruleSetRaw.Trim()
        }

        $failThreshold = if ($settings.ContainsKey('failThreshold') -and -not [string]::IsNullOrWhiteSpace([string]$settings.failThreshold)) {
            [string]$settings.failThreshold
        }
        else {
            'Critical'
        }

        $excludedFilesRaw = @()
        if ($settings.ContainsKey('excludedFiles') -and $null -ne $settings.excludedFiles) {
            if ($settings.excludedFiles -is [string]) {
                $excludedFilesRaw = @([string]$settings.excludedFiles)
            }
            elseif ($settings.excludedFiles -is [array]) {
                $excludedFilesRaw = @($settings.excludedFiles)
            }
            else {
                throw "solutionCheck.excludedFiles for solution '$solutionName' must be a string or array of strings."
            }
        }

        $resolvedExcludedFiles = @()
        if (@($excludedFilesRaw).Count -gt 0) {
            $resolvedExcludedFiles = Resolve-SolutionCheckExcludedFile -SourceDirectory $SourceDirectory -SolutionName $solutionName -Patterns $excludedFilesRaw
        }
        $ruleOverrideFile = ConvertTo-SolutionCheckRuleOverrideFile -ReportRoot $solutionCheckRoot -SolutionName $solutionName -RuleLevelOverride $settings.ruleLevelOverride

        $plans.Add([pscustomobject]@{
            SolutionName   = $solutionName
            SolutionZip    = Join-Path $ArtifactStagingDirectory "solutions/$solutionName.zip"
            Geo            = $geo
            RuleSet        = $ruleSetValue
            ExcludedFiles  = @($resolvedExcludedFiles)
            RuleLevelFile  = $ruleOverrideFile
            FailThreshold  = $failThreshold
            ReportRoot     = $solutionCheckRoot
        })
    }

    if ($plans.Count -eq 0) {
        Write-AlmCiSection "Solution check skipped (no enabled solutions)."
        return
    }

    # `pac solution check` needs an active auth profile even though BUILD never
    # connects to an environment. Initialize the same provider-aware PAC identity
    # used by connect.ps1 before the parallel checks start.
    Initialize-PacAuthentication -Quiet

    Write-AlmCiSection "Running PAC solution checks for $($plans.Count) solution(s) with max parallelism $maxParallel"

    # Parallel runspaces do not inherit these helper definitions. Keep the local
    # count/parser/highest helpers self-contained and equivalent to the outer helpers.
    $results = @($plans | ForEach-Object -ThrottleLimit $maxParallel -Parallel {
        $plan = $_
        $ErrorActionPreference = 'Stop'

        function New-Count {
            return [ordered]@{ Critical = 0; High = 0; Medium = 0; Low = 0; Informational = 0 }
        }

        function ConvertFrom-CountText {
            param([string]$Text)

            $counts = New-Count
            foreach ($severity in @('Critical', 'High', 'Medium', 'Low', 'Informational')) {
                $escaped = [regex]::Escape($severity)
                $severityMatches = [regex]::Matches($Text, "(?im)\b$escaped\b(?:\s+issues?)?\s*[:=]\s*(\d+)\b")
                foreach ($match in $severityMatches) {
                    $counts[$severity] += [int]$match.Groups[1].Value
                }
            }
            return $counts
        }

        function Get-Highest {
            param([hashtable]$Counts)
            foreach ($severity in @('Critical', 'High', 'Medium', 'Low', 'Informational')) {
                if ($Counts[$severity] -gt 0) { return $severity }
            }
            return 'None'
        }

        $safeName = $plan.SolutionName -replace '[^a-zA-Z0-9._-]', '_'
        $reportDirectory = Join-Path $plan.ReportRoot $safeName
        if (-not (Test-Path $reportDirectory)) {
            New-Item -ItemType Directory -Path $reportDirectory -Force | Out-Null
        }

        try {
            if (-not (Test-Path $plan.SolutionZip)) {
                throw "Packed solution zip not found: $($plan.SolutionZip)"
            }

            $pac = Get-Command pac -ErrorAction SilentlyContinue
            if (-not $pac) {
                throw 'Power Apps CLI (pac) was not found on PATH.'
            }

            $pacArgs = @('solution', 'check', '--path', $plan.SolutionZip, '--outputDirectory', $reportDirectory, '--geo', $plan.Geo)

            if (-not [string]::IsNullOrWhiteSpace($plan.RuleSet)) {
                $pacArgs += @('--ruleSet', $plan.RuleSet)
            }

            if ($plan.ExcludedFiles -and $plan.ExcludedFiles.Count -gt 0) {
                $pacArgs += @('--excludedFiles', ($plan.ExcludedFiles -join ','))
            }

            if (-not [string]::IsNullOrWhiteSpace($plan.RuleLevelFile)) {
                $pacArgs += @('--ruleLevelOverride', $plan.RuleLevelFile)
            }

            $output = @(& $pac.Source @pacArgs 2>&1)
            $exitCode = $LASTEXITCODE
            $outputText = ($output | ForEach-Object { [string]$_ }) -join "`r`n"
            $outputText | Out-File -FilePath (Join-Path $reportDirectory 'pac-solution-check.log') -Encoding UTF8

            $counts = ConvertFrom-CountText -Text $outputText
            $highest = Get-Highest -Counts $counts

            return [pscustomobject]@{
                SolutionName      = $plan.SolutionName
                ExitCode          = $exitCode
                Error             = $exitCode -ne 0
                ErrorMessage      = if ($exitCode -ne 0) { "PAC exited with code $exitCode" } else { '' }
                ReportDirectory   = $reportDirectory
                SeverityCounts    = $counts
                HighestSeverity   = $highest
                FailThreshold     = $plan.FailThreshold
                ThresholdBreached = $false
            }
        }
        catch {
            $message = $_.Exception.Message
            $message | Out-File -FilePath (Join-Path $reportDirectory 'pac-solution-check.error.log') -Encoding UTF8

            return [pscustomobject]@{
                SolutionName      = $plan.SolutionName
                ExitCode          = -1
                Error             = $true
                ErrorMessage      = $message
                ReportDirectory   = $reportDirectory
                SeverityCounts    = (New-Count)
                HighestSeverity   = 'None'
                FailThreshold     = $plan.FailThreshold
                ThresholdBreached = $false
            }
        }
    })

    # Workers return failures as data so all per-solution logs and the aggregate
    # summary survive a failed check instead of aborting at the first PAC error.
    $hasFailures = $false
    foreach ($result in $results) {
        if ($result.Error) {
            $hasFailures = $true
            continue
        }

        $highestRank = if ($result.HighestSeverity -eq 'None') { 0 } else { Convert-SolutionCheckSeverityToRank -Severity $result.HighestSeverity }
        $thresholdRank = Convert-SolutionCheckSeverityToRank -Severity $result.FailThreshold

        if ($highestRank -ge $thresholdRank -and $highestRank -gt 0) {
            $result.ThresholdBreached = $true
            $hasFailures = $true
        }
    }

    $summaryMarkdownPath = Join-Path $solutionCheckRoot 'summary.md'
    $summaryJsonPath = Join-Path $solutionCheckRoot 'solution-check-summary.json'
    Write-SolutionCheckSummary -Results $results -SummaryPath $summaryMarkdownPath -SummaryJsonPath $summaryJsonPath

    foreach ($result in $results) {
        if ($result.Error) {
            Write-AlmCiError "Solution check failed for '$($result.SolutionName)': $($result.ErrorMessage)"
            continue
        }

        if ($result.ThresholdBreached) {
            $message = "Solution '$($result.SolutionName)' exceeded threshold '$($result.FailThreshold)' with highest severity '$($result.HighestSeverity)'."
            Write-AlmCiError $message
        }
        else {
            Write-AlmCiSection "Solution '$($result.SolutionName)' passed solution check (highest severity: $($result.HighestSeverity), threshold: $($result.FailThreshold))."
        }
    }

    if ($hasFailures) {
        throw "One or more solution checks failed. See '$summaryMarkdownPath' and the per-solution logs under '$solutionCheckRoot'."
    }
}

function Copy-AlmBuildTree {
    <#
    .SYNOPSIS
        Merges one repository-relative file or directory into another tree.
    .DESCRIPTION
        Rejects linked paths and preserves directory layout on repeated or overlapping
        copies. Terraform builds omit state and .terraform from copied assets.
        Infrastructure validation also omits common credential and runtime files;
        assets overlapping Terraform module paths cannot restore those files there.
        ExcludedNames omits directories or files by name at every copied level.
        ExcludedRelativePaths omits exact repository-relative paths so overlapping
        asset copies can leave a subtree to a more specific guarded copier.
        Filename filtering does not replace careful curation of asset contents.
    #>
    param(
        [Parameter(Mandatory)][string]$SourceRoot,
        [Parameter(Mandatory)][string]$DestinationRoot,
        [Parameter(Mandatory)][string]$RelativePath,
        [switch]$ExcludeTerraformState,
        [switch]$ExcludeInfrastructureSecrets,
        [string[]]$TerraformModulePaths = @(),
        [string[]]$ExcludedNames = @(),
        [string[]]$ExcludedRelativePaths = @()
    )

    if ([System.IO.Path]::IsPathRooted($RelativePath)) { throw "Path '$RelativePath' must be relative to the repository." }
    $source = [System.IO.Path]::GetFullPath((Join-Path $SourceRoot $RelativePath))
    $root = [System.IO.Path]::GetFullPath($SourceRoot).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
    if (-not $source.StartsWith($root, $comparison)) { throw "Path '$RelativePath' must remain inside the repository." }
    if (-not (Test-Path -LiteralPath $source)) { throw "Asset path not found: $source" }
    $relative = [System.IO.Path]::GetRelativePath([System.IO.Path]::GetFullPath($SourceRoot), $source)
    foreach ($modulePath in $TerraformModulePaths) {
        $moduleRoot = [System.IO.Path]::GetFullPath((Join-Path $SourceRoot $modulePath))
        if ($source.Equals($moduleRoot, $comparison) -or
            $source.StartsWith($moduleRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar, $comparison)) {
            $ExcludeInfrastructureSecrets = $true
            break
        }
    }
    if ($ExcludeTerraformState -or $ExcludeInfrastructureSecrets) {
        foreach ($component in ($relative -split '[/\\]')) {
            if ($component -ieq '.terraform' -or
                ($ExcludeInfrastructureSecrets -and $component -in @('.git', '.aws', '.azure'))) { return }
        }
    }
    $destination = Join-Path $DestinationRoot $relative
    $null = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $SourceRoot -Path $source
    $null = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $DestinationRoot -Path $destination

    $item = Get-Item -LiteralPath $source -Force
    $destinationRootPath = [System.IO.Path]::GetFullPath($DestinationRoot)
    if ($item.PSIsContainer -and ($destinationRootPath.Equals($source, $comparison) -or
        $destinationRootPath.StartsWith($source.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar, $comparison))) {
        throw "Cannot copy '$source' into its own directory tree."
    }
    if (($ExcludeTerraformState -or $ExcludeInfrastructureSecrets) -and
        -not $item.PSIsContainer -and $item.Name -imatch '(^|\.)tfstate(\.|$)') { return }
    if ($ExcludeInfrastructureSecrets) {
        if (-not $item.PSIsContainer -and (
            $item.Name -imatch '(^|\.)(tfstate|tfvars)(\.|$)|(^|\.)(tfplan|plan)(\.|$)' -or
            $item.Name -imatch '^(\.env(\..*)?|\.npmrc|\.terraformrc|terraform\.rc|credentials(\..*)?|serviceaccount\.json|.*(private[-_]?key|client[-_]?secret).*)$' -or
            $item.Name -imatch '\.(pem|key|pfx|p12|p8|jks|crt|cer|der|cert)$' -or
            $item.Name -imatch '^id_(rsa|ecdsa|ed25519)([._-].*)?$'
        )) { return }
    }

    if ($item.PSIsContainer) {
        if (Test-Path -LiteralPath $destination -PathType Leaf) { throw "Cannot merge directory '$source' into file '$destination'." }
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        $excludedNameList = @($ExcludedNames)
        $excludedRelativePathList = @($ExcludedRelativePaths)
        foreach ($child in @(Get-ChildItem -LiteralPath $source -Force)) {
            if ($excludedNameList.Count -gt 0 -and $child.Name -in $excludedNameList) { continue }
            if ($excludedRelativePathList.Count -gt 0) {
                $childFullPath = [System.IO.Path]::GetFullPath($child.FullName)
                $skipChild = $false
                foreach ($excludedRelativePath in $excludedRelativePathList) {
                    $excludedFullPath = [System.IO.Path]::GetFullPath((Join-Path $SourceRoot $excludedRelativePath))
                    if ($childFullPath.Equals($excludedFullPath, $comparison)) {
                        $skipChild = $true
                        break
                    }
                }
                if ($skipChild) { continue }
            }
            $childRelative = [System.IO.Path]::GetRelativePath([System.IO.Path]::GetFullPath($SourceRoot), $child.FullName)
            Copy-AlmBuildTree -SourceRoot $SourceRoot -DestinationRoot $DestinationRoot -RelativePath $childRelative -ExcludeTerraformState:$ExcludeTerraformState -ExcludeInfrastructureSecrets:$ExcludeInfrastructureSecrets -TerraformModulePaths @($TerraformModulePaths) -ExcludedNames $excludedNameList -ExcludedRelativePaths $excludedRelativePathList
        }
    }
    else {
        if (Test-Path -LiteralPath $destination -PathType Container) { throw "Cannot merge file '$source' into directory '$destination'." }
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath $source -Destination $destination -Force
    }
}

function Copy-AlmPlaywrightTestProject {
    # Playwright dependencies, auth state and reports are runner-local. The guarded
    # build copier rejects linked paths and omits credential-like files so a BUILD
    # artifact contains only reproducible test sources and configuration.
    param([string]$SourceRoot, [string]$DestinationRoot, [string]$RelativePath)
    $excluded = @('node_modules', '.auth', 'playwright-report', 'playwright-results', 'test-results', '.git')
    Copy-AlmBuildTree -SourceRoot $SourceRoot -DestinationRoot $DestinationRoot -RelativePath $RelativePath -ExcludeInfrastructureSecrets -ExcludedNames $excluded
}

function New-AlmPackageDeployerPackage {
    <#
    .SYNOPSIS
        Builds or updates the Package Deployer package in BUILD artifacts.
    .DESCRIPTION
        Saves the locked PowerShell modules beside alm-config.psd1, creates the
        Package Deployer archive with dotnet publish when it is not already staged,
        overlays the staged deployment inputs under PkgAssets so script deployment
        behaves as it does from the artifact, and preserves PowerShell module
        assemblies as .dll.bin because Package Deployer cleanup removes unknown DLLs.
        Existing package archives are reused and updated with the current artifact.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds the Package Deployer package inside BUILD; the BUILD operation itself is the state-changing action.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ArtifactStagingDirectory,
        [Parameter()][AllowEmptyString()][string]$SourceDirectory = ''
    )

    $artifactRoot = [System.IO.Path]::GetFullPath($ArtifactStagingDirectory)
    $pdProjectDirectory = [System.IO.Path]::GetFullPath((Join-Path (Join-Path $PSScriptRoot '..') '..'))
    $pdProjectDirectory = Join-Path $pdProjectDirectory 'ALM4Dataverse.PackageDeployer'
    $packageArchivePath = Join-Path $artifactRoot 'ALM4Dataverse.PackageDeployer.pdpkg.zip'
    $lockPath = Join-Path $artifactRoot 'scriptDependencies.lock.json'
    $lockedDependencies = @{}
    if (Test-Path -LiteralPath $lockPath -PathType Leaf) {
        $lockData = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json -AsHashtable
        if ($lockData -is [System.Collections.IDictionary] -and $lockData.ContainsKey('scriptDependencies') -and $lockData['scriptDependencies'] -is [System.Collections.IDictionary]) {
            $lockedDependencies = $lockData['scriptDependencies']
        }
    }
    if ($lockedDependencies.Count -eq 0) {
        throw "Package Deployer build requires locked PowerShell module versions in '$lockPath'."
    }

    $modulesDirectory = Join-Path $artifactRoot 'modules'
    New-Item -ItemType Directory -Path $modulesDirectory -Force | Out-Null
    foreach ($moduleName in @($lockedDependencies.Keys | Sort-Object)) {
        $moduleVersion = [string]$lockedDependencies[$moduleName]
        Write-Host "Saving PowerShell module $moduleName $moduleVersion for Package Deployer deployment"
        Save-Module -Name ([string]$moduleName) -RequiredVersion $moduleVersion -Path $modulesDirectory -Force -AllowPrerelease:($moduleVersion.Contains('-')) | Out-Null
    }
    # installdependencies.ps1 loads these modules only when this marker is present, so a
    # normal repository with its own modules directory keeps installing from the gallery.
    Set-Content -LiteralPath (Join-Path $modulesDirectory 'alm4dataverse-bundled.json') -Value '{"formatVersion":1}' -Encoding utf8

    $generatedPackage = $false
    if (Test-Path -LiteralPath $packageArchivePath -PathType Leaf) {
        Write-Host "##[section]Package Deployer package already exists: $packageArchivePath"
    }
    else {
        Write-Host "##[section]Building Package Deployer package"
        $pdProjectPath = Join-Path $pdProjectDirectory 'ALM4Dataverse.PackageDeployer.csproj'
        if (-not (Test-Path -LiteralPath $pdProjectPath -PathType Leaf)) {
            throw "Package Deployer build is enabled (usePackageDeployer = `$true), but the project was not found at '$pdProjectPath'."
        }
        $pdProjectPath = (Resolve-Path -LiteralPath $pdProjectPath).Path
        $pdProjectDirectory = Split-Path -Parent $pdProjectPath
        $legacyPublishDirectory = Join-Path $artifactRoot 'packagedeployer'
        if (Test-Path -LiteralPath $legacyPublishDirectory) {
            Remove-Item -LiteralPath $legacyPublishDirectory -Recurse -Force
        }

        $pdPublishDirectory = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4dataverse-packagedeployer-" + [guid]::NewGuid().ToString('N'))
        try {
            Get-ChildItem -LiteralPath (Join-Path $pdProjectDirectory 'bin') -Filter '*.pdpkg.zip' -Recurse -File -ErrorAction SilentlyContinue | Remove-Item -Force
            $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $dotnet) {
                throw 'dotnet is required to build the Package Deployer package. Install the .NET SDK or run on a Windows runner.'
            }
            & $dotnet.Source publish $pdProjectPath -c Release -o $pdPublishDirectory "-p:BuildArtifactsPath=$artifactRoot"
            if ($LASTEXITCODE -ne 0) {
                throw "dotnet publish for Package Deployer failed with exit code $LASTEXITCODE."
            }
            $publishedPackage = @(Get-ChildItem -LiteralPath (Join-Path $pdProjectDirectory 'bin') -Filter '*.pdpkg.zip' -Recurse -File -ErrorAction SilentlyContinue |
                    Sort-Object LastWriteTime -Descending |
                    Select-Object -First 1)
            if ($publishedPackage.Count -eq 0) {
                throw "dotnet publish completed, but no Package Deployer .pdpkg.zip was found under '$pdProjectDirectory\bin'."
            }
            Copy-Item -LiteralPath $publishedPackage[0].FullName -Destination $packageArchivePath -Force
            $generatedPackage = $true
        }
        finally {
            if (Test-Path -LiteralPath $pdPublishDirectory) {
                Remove-Item -LiteralPath $pdPublishDirectory -Recurse -Force
            }
        }
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $sourceEntryNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $sourceEntryNames.Add('PkgAssets/ImportConfig.xml')
    $packageArchive = [System.IO.Compression.ZipFile]::Open($packageArchivePath, [System.IO.Compression.ZipArchiveMode]::Update)
    try {
        if ($generatedPackage) {
            foreach ($requiredEntry in @('[Content_Types].xml', 'PkgAssets/ImportConfig.xml', 'PkgAssets/manifest.ppkg.json')) {
                if ($null -eq $packageArchive.GetEntry($requiredEntry)) {
                    throw "Package Deployer package '$packageArchivePath' is missing '$requiredEntry'."
                }
            }
        }
        else {
            foreach ($requiredEntry in @('PkgAssets/ImportConfig.xml', 'PkgAssets/manifest.ppkg.json')) {
                if ($null -eq $packageArchive.GetEntry($requiredEntry)) {
                    throw "Package Deployer package '$packageArchivePath' is missing '$requiredEntry' and cannot be reused. Remove it so BUILD can generate a complete package."
                }
            }
        }

        # Remove previous overlay content so a reused archive cannot keep stale assets or
        # collide with preserved module assemblies from an earlier run. Keep the static
        # package manifest and ImportConfig, and refresh the solution files below.
        foreach ($staleEntry in @($packageArchive.Entries | Where-Object {
                    $_.FullName.StartsWith('PkgAssets/', [System.StringComparison]::OrdinalIgnoreCase) -and
                    $_.FullName -ine 'PkgAssets/ImportConfig.xml' -and
                    $_.FullName -ine 'PkgAssets/manifest.ppkg.json'
                })) {
            $staleEntry.Delete()
        }

        # The package evaluator needs every artifact input deploy.ps1 reads: runtime,
        # config, solutions, assets, data, code apps/sites, templates, tests and hooks.
        $skippedTopLevelDirectories = @('solution-check', 'deployment-receipts', 'playwright-report', 'playwright-results', 'packagedeployer', 'deployment-output')
        $skippedTopLevelFiles = @('build-timings.json', 'unmanaged-cleanup-report.json', 'Deploy-Package.ps1', 'deployment-context.example.json', 'DEPLOY.md')
        $createArchiveEntry = {
            param([string]$EntryName, [string]$SourcePath)
            $packageEntry = $packageArchive.CreateEntry($EntryName, [System.IO.Compression.CompressionLevel]::Optimal)
            $sourceStream = [System.IO.File]::OpenRead($SourcePath)
            $packageEntryStream = $packageEntry.Open()
            try {
                $sourceStream.CopyTo($packageEntryStream)
            }
            finally {
                $sourceStream.Dispose()
                $packageEntryStream.Dispose()
            }
        }
        foreach ($artifactFile in @(Get-ChildItem -LiteralPath $artifactRoot -File -Recurse -Force)) {
            if ($artifactFile.FullName -ieq $packageArchivePath) { continue }
            $relativeArtifactPath = [System.IO.Path]::GetRelativePath($artifactRoot, $artifactFile.FullName).Replace('\', '/')
            $segments = $relativeArtifactPath -split '/'
            if ($segments.Count -gt 1 -and $segments[0] -in $skippedTopLevelDirectories) { continue }
            if ($segments.Count -eq 1 -and $segments[0] -in $skippedTopLevelFiles) { continue }
            & $createArchiveEntry "PkgAssets/$relativeArtifactPath" $artifactFile.FullName
        }

        # Package Deployer resolves the solution files listed in ImportConfig from the
        # PkgAssets root. Keep those entries aligned with the current managed build.
        $managedSolutionNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $managedSolutionDirectory = Join-Path $artifactRoot 'solutions'
        if (Test-Path -LiteralPath $managedSolutionDirectory -PathType Container) {
            foreach ($managedSolutionFile in @(Get-ChildItem -LiteralPath $managedSolutionDirectory -Filter '*_managed.zip' -File)) {
                $null = $managedSolutionNames.Add($managedSolutionFile.Name)
                & $createArchiveEntry "PkgAssets/$($managedSolutionFile.Name)" $managedSolutionFile.FullName
            }
        }
        if ($managedSolutionNames.Count -eq 0) {
            throw "Package Deployer package '$packageArchivePath' has no managed solution packages under '$managedSolutionDirectory'."
        }

        $importConfigEntry = $packageArchive.GetEntry('PkgAssets/ImportConfig.xml')
        $importConfigReader = [System.IO.StreamReader]::new($importConfigEntry.Open())
        try {
            [xml]$importConfigDocument = $importConfigReader.ReadToEnd()
        }
        finally {
            $importConfigReader.Dispose()
        }
        $solutionsNode = $importConfigDocument.DocumentElement.SelectSingleNode('solutions')
        if ($null -eq $solutionsNode) {
            $solutionsNode = $importConfigDocument.CreateElement('solutions')
            $null = $importConfigDocument.DocumentElement.PrependChild($solutionsNode)
        }
        $existingSolutionElements = @($solutionsNode.SelectNodes('configsolutionfile'))
        $existingSolutionNames = @($existingSolutionElements | ForEach-Object { [string]$_.GetAttribute('solutionpackagefilename') })
        $solutionListMatches = $existingSolutionNames.Count -eq $managedSolutionNames.Count -and
            @($existingSolutionNames | Where-Object { -not $managedSolutionNames.Contains($_) }).Count -eq 0
        if (-not $solutionListMatches) {
            foreach ($existingSolutionElement in $existingSolutionElements) {
                $solutionsNode.RemoveChild($existingSolutionElement) | Out-Null
            }
            foreach ($managedSolutionName in @($managedSolutionNames | Sort-Object)) {
                $solutionElement = $importConfigDocument.CreateElement('configsolutionfile')
                $solutionElement.SetAttribute('solutionpackagefilename', $managedSolutionName)
                $null = $solutionsNode.AppendChild($solutionElement)
            }
        }
        foreach ($importConfigName in @('PkgAssets/ImportConfig.xml', 'ImportConfig.xml')) {
            $existingImportConfigEntry = $packageArchive.GetEntry($importConfigName)
            if ($null -ne $existingImportConfigEntry) {
                $existingImportConfigEntry.Delete()
            }
            $importConfigEntry = $packageArchive.CreateEntry($importConfigName, [System.IO.Compression.CompressionLevel]::Optimal)
            $importConfigStream = $importConfigEntry.Open()
            $importConfigWriter = [System.IO.StreamWriter]::new($importConfigStream, [System.Text.UTF8Encoding]::new($false))
            try {
                $importConfigDocument.Save($importConfigWriter)
            }
            finally {
                $importConfigWriter.Dispose()
            }
        }
        $rootImportConfigReader = [System.IO.StreamReader]::new($packageArchive.GetEntry('ImportConfig.xml').Open())
        try {
            [xml]$rootImportConfigDocument = $rootImportConfigReader.ReadToEnd()
        }
        finally {
            $rootImportConfigReader.Dispose()
        }
        if ($rootImportConfigDocument.DocumentElement.SelectNodes('solutions/configsolutionfile').Count -eq 0) {
            throw "Package Deployer package '$packageArchivePath' does not define any managed solution imports in root ImportConfig.xml."
        }

        $moduleAssemblyEntries = @($packageArchive.Entries | Where-Object {
                $_.FullName.StartsWith('PkgAssets/modules/', [System.StringComparison]::OrdinalIgnoreCase) -and
                $_.FullName.EndsWith('.dll', [System.StringComparison]::OrdinalIgnoreCase)
            })
        foreach ($moduleAssemblyEntry in $moduleAssemblyEntries) {
            $preservedEntryName = "$($moduleAssemblyEntry.FullName).bin"
            $preservedEntry = $packageArchive.CreateEntry($preservedEntryName, [System.IO.Compression.CompressionLevel]::Optimal)
            $moduleAssemblyStream = $moduleAssemblyEntry.Open()
            $preservedAssemblyStream = $preservedEntry.Open()
            try {
                $moduleAssemblyStream.CopyTo($preservedAssemblyStream)
            }
            finally {
                $moduleAssemblyStream.Dispose()
                $preservedAssemblyStream.Dispose()
            }
            $moduleAssemblyEntry.Delete()
        }
        if ($moduleAssemblyEntries.Count -gt 0) {
            Write-Host "Preserved $($moduleAssemblyEntries.Count) PowerShell module assemblies from Package Deployer cleanup."
            $contentTypesEntry = $packageArchive.GetEntry('[Content_Types].xml')
            if ($null -eq $contentTypesEntry) {
                throw "Package Deployer package '$packageArchivePath' is missing [Content_Types].xml and cannot preserve module assemblies."
            }
            $contentTypesReader = [System.IO.StreamReader]::new($contentTypesEntry.Open())
            try {
                [xml]$contentTypesDocument = $contentTypesReader.ReadToEnd()
            }
            finally {
                $contentTypesReader.Dispose()
            }
            $preservedAssetContentType = $contentTypesDocument.DocumentElement.ChildNodes |
                Where-Object { $_.LocalName -eq 'Default' -and $_.Extension -ieq 'bin' } |
                Select-Object -First 1
            if ($null -eq $preservedAssetContentType) {
                $preservedAssetContentType = $contentTypesDocument.CreateElement('Default', $contentTypesDocument.DocumentElement.NamespaceURI)
                $preservedAssetContentType.SetAttribute('Extension', 'bin')
                $preservedAssetContentType.SetAttribute('ContentType', 'application/octet-stream')
                $null = $contentTypesDocument.DocumentElement.AppendChild($preservedAssetContentType)
                $contentTypesEntry.Delete()
                $contentTypesEntry = $packageArchive.CreateEntry('[Content_Types].xml')
                $contentTypesStream = $contentTypesEntry.Open()
                $contentTypesWriter = [System.IO.StreamWriter]::new($contentTypesStream, [System.Text.UTF8Encoding]::new($false))
                try {
                    $contentTypesDocument.Save($contentTypesWriter)
                }
                finally {
                    $contentTypesWriter.Dispose()
                }
            }
        }
    }
    finally {
        $packageArchive.Dispose()
    }

    $customerConfig = Get-AlmConfig -BaseDirectory $artifactRoot -LogConfig:$false
    $null = Write-AlmPackageDeployerCustomerFiles `
        -Config $customerConfig `
        -ArtifactRoot $artifactRoot `
        -SourceDirectory $SourceDirectory `
        -TemplateDirectory $pdProjectDirectory

    Write-Host "Package Deployer package ready: $packageArchivePath"
    Write-Host 'Package Deployer mode retains script-based deployment assets for unmanaged IMPORT and per-solution unmanaged fallbacks.'
}

function Test-AlmBuildAssetCopyRequired {
    # Assets need staging when an explicit asset path exists or when the Playwright
    # project is enabled, because its files are copied even with assets = @().
    param([hashtable]$Config)
    if ($Config.ContainsKey('assets') -and $null -ne $Config.assets -and @($Config.assets).Count -gt 0) {
        return $true
    }
    if ($Config.ContainsKey('playwright') -and $null -ne $Config.playwright) {
        return [bool](Get-AlmPlaywrightTestConfiguration -Config $Config).Enabled
    }
    return $false
}

function Copy-AlmBuildAsset {
    param([hashtable]$Config, [string]$SourceRoot, [string]$DestinationRoot, [object[]]$Modules = $null, [switch]$AllowMissing)
    $assetModules = @(
        if ($PSBoundParameters.ContainsKey('Modules') -and $null -ne $Modules) {
            $Modules
        }
        elseif ($Config.ContainsKey('modules') -and $null -ne $Config.modules) {
            $Config.modules
        }
    )
    $assetPaths = @()
    if ($Config.ContainsKey('assets') -and $Config.assets) {
        $assetPaths = @($Config.assets)
    }
    # Pre-deploy UI tests run from the artifact, so the Playwright project and its
    # lock file must match the BUILD being promoted even when the team did not also
    # list the folder in assets.
    $playwrightSettings = $null
    $playwrightPath = ''
    if ($Config.ContainsKey('playwright')) {
        $playwrightSettings = Get-AlmPlaywrightTestConfiguration -Config $Config
        if ($playwrightSettings.Enabled) {
            $playwrightPath = ([string]$playwrightSettings.Path).Replace('\', '/').TrimEnd('/')
            if (-not ($assetPaths | Where-Object { ([string]$_).Replace('\', '/').TrimEnd('/') -ieq $playwrightPath })) {
                $assetPaths += $playwrightSettings.Path
            }
        }
    }
    if ($assetPaths.Count -gt 0) {
        $hasModules = $assetModules.Count -gt 0
        $terraformPaths = [System.Collections.Generic.List[string]]::new()
        if ($hasModules) {
            foreach ($module in @($assetModules | Where-Object { $_.Type -eq 'terraform' })) {
                $terraformPaths.Add([string]$module.Source)
            }
        }
        $pathComparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
        $pathSeparator = [System.IO.Path]::DirectorySeparatorChar
        $playwrightFullPath = if ([string]::IsNullOrEmpty($playwrightPath)) { '' } else { [System.IO.Path]::GetFullPath((Join-Path $SourceRoot $playwrightPath)).TrimEnd($pathSeparator) }
        foreach ($asset in $assetPaths) {
            if ($AllowMissing -and -not (Test-Path -LiteralPath (Join-Path $SourceRoot $asset))) { continue }
            $isPlaywrightPath = [string]::IsNullOrEmpty($playwrightPath) -eq $false -and (([string]$asset).Replace('\', '/').TrimEnd('/') -ieq $playwrightPath)
            $overlapsPlaywrightParent = $false
            if (-not [string]::IsNullOrEmpty($playwrightFullPath)) {
                $assetFullPath = [System.IO.Path]::GetFullPath((Join-Path $SourceRoot ([string]$asset))).TrimEnd($pathSeparator)
                if ($assetFullPath.Equals($playwrightFullPath, $pathComparison)) {
                    $isPlaywrightPath = $true
                }
                elseif ($assetFullPath.StartsWith($playwrightFullPath + $pathSeparator, $pathComparison)) {
                    # The guarded Playwright copier already covers this subtree.
                    continue
                }
                elseif ($playwrightFullPath.StartsWith($assetFullPath + $pathSeparator, $pathComparison)) {
                    # Copy the parent but leave the Playwright subtree to the guarded copier.
                    $overlapsPlaywrightParent = $true
                }
            }
            if ($isPlaywrightPath) {
                Copy-AlmPlaywrightTestProject -SourceRoot $SourceRoot -DestinationRoot $DestinationRoot -RelativePath $asset
                continue
            }
            if ($hasModules) {
                Copy-AlmBuildTree -SourceRoot $SourceRoot -DestinationRoot $DestinationRoot -RelativePath ([string]$asset) -ExcludeTerraformState:($terraformPaths.Count -gt 0) -TerraformModulePaths $terraformPaths -ExcludedRelativePaths $(if ($overlapsPlaywrightParent) { @($playwrightPath) } else { @() })
            }
            elseif ($overlapsPlaywrightParent) {
                Copy-AlmBuildTree -SourceRoot $SourceRoot -DestinationRoot $DestinationRoot -RelativePath ([string]$asset) -ExcludedRelativePaths @($playwrightPath)
            }
            else {
                $sourcePath = Join-Path $SourceRoot $asset
                if (-not (Test-Path $sourcePath)) { throw "Asset path not found: $sourcePath" }
                Copy-Item $sourcePath -Destination (Join-Path $DestinationRoot $asset) -Recurse -Force -Verbose
            }
        }
    }
}

function Invoke-AlmInfrastructureValidation {
    <#
    .SYNOPSIS
        Validates staged modules, isolating Terraform's generated files.
    .DESCRIPTION
        Terraform gets a filtered temporary copy of configured module and asset paths,
        retaining repository-relative layout for local dependencies. Assets in the
        published artifact omit Terraform state but otherwise require user curation.
    #>
    param([object[]]$Modules, [hashtable]$Config, [string]$ArtifactStagingDirectory)

    foreach ($module in $Modules) {
        $modulePath = Join-Path $ArtifactStagingDirectory $module.Source
        if ($module.Type -eq 'bicep') {
            $moduleItem = Get-Item -LiteralPath $modulePath -ErrorAction Stop
            $templatePath = if (-not $moduleItem.PSIsContainer) {
                $moduleItem.FullName
            } else {
                $candidates = @(Get-ChildItem -LiteralPath $modulePath -Filter '*.bicep' -File | Where-Object BaseName -eq 'main')
                if ($candidates.Count -ne 1) { throw "Bicep module '$($module.Source)' must be a .bicep file or contain exactly one main.bicep file." }
                $candidates[0].FullName
            }
            & bicep build $templatePath --stdout | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "Bicep module '$($module.Source)' failed validation." }
        }
        elseif ($module.Type -eq 'terraform') {
            if (-not (Test-Path -LiteralPath $modulePath -PathType Container)) {
                throw "Terraform module '$($module.Source)' must be a repository path to a root module directory."
            }
            $validationRoot = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-terraform-validation-$([guid]::NewGuid().ToString('N'))"
            $pushed = $false
            $created = $false
            try {
                New-Item -ItemType Directory -Path $validationRoot -ErrorAction Stop | Out-Null
                $created = $true
                if (-not $IsWindows) {
                    [System.IO.File]::SetUnixFileMode($validationRoot, [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite -bor [System.IO.UnixFileMode]::UserExecute)
                }
                foreach ($path in @($Modules | ForEach-Object { $_.Source }) + @($Config.assets)) {
                    if (-not [string]::IsNullOrWhiteSpace([string]$path) -and
                        (Test-Path -LiteralPath (Join-Path $ArtifactStagingDirectory $path))) {
                        Copy-AlmBuildTree -SourceRoot $ArtifactStagingDirectory -DestinationRoot $validationRoot -RelativePath ([string]$path) -ExcludeInfrastructureSecrets
                    }
                }
                $validationPath = Join-Path $validationRoot $module.Source
                Push-Location -LiteralPath $validationPath
                $pushed = $true
                & terraform init -backend=false -input=false
                if ($LASTEXITCODE -ne 0) { throw "Terraform module '$($module.Source)' failed validation." }
                & terraform validate
                if ($LASTEXITCODE -ne 0) { throw "Terraform module '$($module.Source)' failed validation." }
            }
            finally {
                if ($pushed) { Pop-Location }
                if ($created -and (Test-Path -LiteralPath $validationRoot)) { Remove-Item -LiteralPath $validationRoot -Recurse -Force }
            }
        }
    }
}

$timingPath = Get-AlmCiTimingPath -DefaultPath (Join-Path $ArtifactStagingDirectory 'build-timings.json')
$timingScope = if (-not [string]::IsNullOrWhiteSpace($env:ALM_TIMING_SCOPE)) { [string]$env:ALM_TIMING_SCOPE } else { 'Build' }
$buildTiming = Start-AlmCiTimingPhase -Name 'Build' -Category 'Build' -Path $timingPath -Scope $timingScope
$buildStatus = 'Succeeded'
try {
# Read solutions configuration
$config = Get-AlmConfig -BaseDirectory $SourceDirectory
$usePackageDeployer = Get-AlmUsePackageDeployer -Config $config
if ($SkipPackageDeployer) {
    $usePackageDeployer = $false
}
elseif ($usePackageDeployer) {
    Assert-AlmPackageDeployerWindows
}
# Report configuration warnings before rejecting incompatible Dataverse-dependent settings in
# a Dataverse-independent build, so the warning names the settings alongside the error.
if (-not (Test-AlmRequiresDataverse -Config $config)) {
    Write-AlmRepositoryConfigurationDiagnostic -Configuration $config -BaseDirectory $SourceDirectory
}
# Repositories with requiresDataverse false build Dataverse-independent apps and package deployment scripts without
# Dataverse solutions, PAC, or Dataverse-dependent configuration.
if (Assert-AlmDataverseIndependentConfiguration -Config $config -Operation 'BUILD') {
    $null = @(Get-AlmDataEntry -Config $config)
    Assert-AlmHookConfiguration -Config $config -Operation Build
    $null = Assert-AlmDeploymentPlan -Config $config
    $sharePointPnpSets = @(Get-AlmSharePointPnpConfiguration -Config $config -BaseDirectory $SourceDirectory -RequirePaths -RequireTemplates)
    $fabricWorkspaces = @(Get-AlmFabricConfiguration -Config $config -BaseDirectory $SourceDirectory -RequirePaths -RequireParameterFiles)
    New-Item -ItemType Directory -Path $ArtifactStagingDirectory -Force | Out-Null
    Invoke-Hook -HookType "preBuild" -BaseDirectory $SourceDirectory -Config $config -AdditionalContext @{
        SourceDirectory = $SourceDirectory
        ArtifactStagingDirectory = $ArtifactStagingDirectory
    }
    Build-CmrApp -Config $config -SourceDirectory $SourceDirectory -ArtifactStagingDirectory $ArtifactStagingDirectory
    if (Test-AlmBuildAssetCopyRequired -Config $config) {
        Start-AlmCiGroup "Copying extra asset files"
        Copy-AlmBuildAsset -Config $config -Modules @() -SourceRoot $SourceDirectory -DestinationRoot $ArtifactStagingDirectory
        Stop-AlmCiGroup
    }
    if ($sharePointPnpSets.Count -gt 0) {
        Start-AlmCiGroup "Copying SharePoint PnP template sets"
        foreach ($set in $sharePointPnpSets) {
            Copy-AlmBuildTree -SourceRoot $SourceDirectory -DestinationRoot $ArtifactStagingDirectory -RelativePath $set.Path
        }
        Stop-AlmCiGroup
    }
    if ($fabricWorkspaces.Count -gt 0) {
        Start-AlmCiGroup "Copying Fabric workspace item files"
        foreach ($workspace in $fabricWorkspaces) {
            Copy-AlmBuildTree -SourceRoot $SourceDirectory -DestinationRoot $ArtifactStagingDirectory -RelativePath $workspace.Path
        }
        Stop-AlmCiGroup
    }
    Start-AlmCiGroup "Copying deployment scripts"
    Copy-AlmSharedRuntime -SourcePath (Join-Path $PSScriptRoot '../..') -DestinationPath (Join-Path $ArtifactStagingDirectory 'alm')
    Copy-Item (Join-Path $SourceDirectory 'alm-config.psd1') -Destination (Join-Path $ArtifactStagingDirectory 'alm-config.psd1') -Force -Verbose
    $lockConfig = @{
        scriptDependencies = if ($config.scriptDependencies -is [hashtable]) { $config.scriptDependencies.Clone() } else { @{} }
        nugetDependencies  = if ($config.ContainsKey('nugetDependencies') -and $config.nugetDependencies -is [hashtable]) { $config.nugetDependencies.Clone() } else { @{} }
        pacCliVersion      = [string]$config.pacCliVersion
        azureCliVersion    = [string]$config.azureCliVersion
        bicepCliVersion    = [string]$config.bicepCliVersion
        terraformCliVersion = [string]$config.terraformCliVersion
        cmrCliVersion      = [string]$config['cmrCliVersion']
        cmrNodeVersion     = [string]$config['cmrNodeVersion']
        fabricCliVersion   = [string]$config['fabricCliVersion']
        cloud              = [string]$config['cloud']
    }
    if ($fabricWorkspaces.Count -gt 0) {
        $resolvedFabricVersion = Get-AlmFabricCliInstalledVersion -Selector ([string]$config['fabricCliVersion'])
        if ([string]::IsNullOrWhiteSpace($resolvedFabricVersion)) {
            throw 'Unable to resolve the installed Fabric CLI version from the isolated virtual environment. Ensure installdependencies.ps1 has installed ms-fabric-cli before build.ps1 runs.'
        }
        $lockConfig.fabricCliVersion = $resolvedFabricVersion
    }
    $lockConfig | ConvertTo-Json | Out-File (Join-Path $ArtifactStagingDirectory 'scriptDependencies.lock.json') -Encoding UTF8
    Stop-AlmCiGroup
    Write-AlmCiSection "Build completed successfully!"
    Invoke-Hook -HookType "postBuild" -BaseDirectory $SourceDirectory -Config $config -AdditionalContext @{
        SourceDirectory = $SourceDirectory
        ArtifactStagingDirectory = $ArtifactStagingDirectory
    }
    return
}
$buildSettings = Get-AlmBuildSetting -Config $config
$workaroundSettings = Get-AlmWorkaroundSetting -Config $config
# BUILD artifacts require the minimum versions that EXPORT records from development.
$null = @(Get-AlmD365AppConfiguration -Config $config -RequireMinimumVersion)
# Validate declarative data and hook dependencies before packing so configuration mistakes fail early.
$dataEntries = @(Get-AlmDataEntry -Config $config)
# Resolved module parameters stay local to build validation. Build hooks receive the
# merged configuration with unresolved module declarations and environment-variable
# names, so secrets resolved from the environment never enter Context.Config or logs.
$resolvedModules = @(Get-AlmModuleConfiguration -Config $config)
Assert-AlmHookConfiguration -Config $config -Operation Build
$null = Assert-AlmDeploymentPlan -Config $config
$sharePointPnpSets = @(Get-AlmSharePointPnpConfiguration -Config $config -BaseDirectory $SourceDirectory -RequirePaths -RequireTemplates)
$fabricWorkspaces = @(Get-AlmFabricConfiguration -Config $config -BaseDirectory $SourceDirectory -RequirePaths -RequireParameterFiles)
New-Item -ItemType Directory -Path $ArtifactStagingDirectory -Force | Out-Null
$moduleIndex = 0
foreach ($module in @($resolvedModules)) {
    $moduleIndex++
    if ($module.IsPath) {
        if ([System.IO.Path]::IsPathRooted($module.Source)) {
            throw "Module $moduleIndex path '$($module.Source)' must be relative to the source directory."
        }
        $sourceRoot = [System.IO.Path]::GetFullPath($SourceDirectory).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
        $modulePath = [System.IO.Path]::GetFullPath((Join-Path $SourceDirectory $module.Source))
        if (-not $modulePath.StartsWith($sourceRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Module $moduleIndex path '$($module.Source)' must remain inside the source directory."
        }
        if (-not (Test-Path -LiteralPath $modulePath)) {
            throw "Module $moduleIndex path '$($module.Source)' was not found."
        }
        Copy-AlmBuildTree -SourceRoot $SourceDirectory -DestinationRoot $ArtifactStagingDirectory -RelativePath $module.Source -ExcludeTerraformState:($module.Type -eq 'terraform') -ExcludeInfrastructureSecrets:($module.Type -eq 'terraform')
    }
}
$solutionNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($solution in $config.solutions) {
    if (-not $solutionNames.Add([string]$solution.name)) {
        throw "Duplicate solution in build configuration: $($solution.name)"
    }
}
Write-AlmCiDebug "Loaded configuration from alm-config.psd1"

$preBuildTiming = Start-AlmCiTimingPhase -Name 'Pre-build hook' -Category 'Hooks' -Path $timingPath -Scope $timingScope
$preBuildTimingStatus = 'Succeeded'
try {
    Invoke-Hook -HookType "preBuild" -BaseDirectory $SourceDirectory -Config $config -AdditionalContext @{
        SourceDirectory = $SourceDirectory
        ArtifactStagingDirectory = $ArtifactStagingDirectory
    }
}
catch {
    $preBuildTimingStatus = 'Failed'
    throw
}
finally {
    Stop-AlmCiTimingPhase -Timer $preBuildTiming -Status $preBuildTimingStatus
}

# A preBuild hook can generate solution source, so check only after it has run.
Assert-AlmSolutionSourceExported -Config $config -SourceDirectory $SourceDirectory

# Resolve the command first to trigger module autoload before capturing its path
# for isolated packing runspaces and checking optional MappingFile support.
$packCommand = Get-Command -Name 'Compress-DataverseSolutionFile' -ErrorAction Stop
$packModule = Get-Module -Name 'Rnwood.Dataverse.Data.PowerShell' | Select-Object -First 1
if ($null -eq $packModule) {
    Write-AlmCiError "Module Rnwood.Dataverse.Data.PowerShell not found in loaded modules."
    throw "Module Rnwood.Dataverse.Data.PowerShell not found in loaded modules."
}
$mappingPlans = @(
    for ($index = 0; $index -lt $config.solutions.Count; $index++) {
        [pscustomobject]@{
            SolutionIndex = $index
            SolutionName = [string]$config.solutions[$index].name
            Entries      = @(Get-SolutionPackagerMappingEntry -Solution $config.solutions[$index])
        }
    }
)
$packSupportsMappingFile = $null -ne $packCommand.PSObject.Properties['Parameters'] -and $packCommand.Parameters.ContainsKey('MappingFile')
$mappedSolutions = @($mappingPlans | Where-Object { $_.Entries.Count -gt 0 })
if ($mappedSolutions.Count -gt 0 -and -not $packSupportsMappingFile) {
    throw "Solution mappings require a version of Rnwood.Dataverse.Data.PowerShell that supports -MappingFile. Update scriptDependencies in alm-config.psd1 to the compatible module version."
}

Write-AlmRepositoryConfigurationDiagnostic -Configuration $config -BaseDirectory $SourceDirectory

$codeBuildPlans = @(Get-AlmCodeProjectBuildPlan -Config $config -SourceDirectory $SourceDirectory)
$codeBuildBatches = [System.Collections.Generic.List[object]]::new()
if ($codeBuildPlans.Count -gt 0) {
    if (-not $buildSettings.parallel) {
        # Each sequential batch is replayed and checked before the next starts so
        # a failed project stops remaining work immediately.
        foreach ($codePlan in $codeBuildPlans) {
            $codeBuildBatches.Add([pscustomobject]@{ Parallel = $false; Plans = @($codePlan) })
        }
    }
    else {
        $currentBatch = [System.Collections.Generic.List[object]]::new()
        foreach ($codePlan in $codeBuildPlans) {
            if ($codePlan.Parallel) {
                $currentBatch.Add($codePlan)
                continue
            }
            if ($currentBatch.Count -gt 0) {
                $codeBuildBatches.Add([pscustomobject]@{ Parallel = $true; Plans = @($currentBatch.ToArray()) })
                $currentBatch.Clear()
            }
            $codeBuildBatches.Add([pscustomobject]@{ Parallel = $false; Plans = @($codePlan) })
        }
        if ($currentBatch.Count -gt 0) {
            $codeBuildBatches.Add([pscustomobject]@{ Parallel = $true; Plans = @($currentBatch.ToArray()) })
        }
    }
}
$codePlansByIndex = @{}
foreach ($codePlan in $codeBuildPlans) { $codePlansByIndex[[int]$codePlan.Index] = $codePlan }
$codeBuildPhase = Start-AlmCiTimingPhase -Name 'Code app and code site builds' -Category 'Code build' -Path $timingPath -Scope $timingScope
$codeBuildPhaseStatus = 'Succeeded'
try {
    foreach ($codeBatch in $codeBuildBatches) {
        $batchPlans = @($codeBatch.Plans)
        if (-not $codeBatch.Parallel -or $batchPlans.Count -le 1) {
            $batchResults = @(
                foreach ($singlePlan in $batchPlans) {
                    Invoke-AlmCodeProjectBuild -Plan $singlePlan
                }
            )
        }
        else {
            $failureSentinelPath = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-code-build-$([guid]::NewGuid().ToString('N')).failed"
            foreach ($parallelPlan in $batchPlans) {
                $parallelPlan.FailureSentinelPath = $failureSentinelPath
            }
            Write-AlmCiSection "Building $($batchPlans.Count) independent code projects with max parallelism $($buildSettings.maxParallel)"
            try {
                # Parallel runspaces cannot call local helpers or stream host output
                # without interleaving. Capture output and timings, check a shared
                # failure marker so queued work stops after the first failure, and
                # replay log groups in configuration order below.
                $batchResults = @($batchPlans | ForEach-Object -ThrottleLimit $buildSettings.maxParallel -Parallel {
                    $plan = $_
                    $output = [System.Collections.Generic.List[string]]::new()
                    $errorMessage = ''
                    $installSeconds = 0.0
                    $buildSeconds = 0.0
                    $totalWatch = [System.Diagnostics.Stopwatch]::StartNew()
                    $npmCommand = [string]$plan.NpmPath
                    $skipped = Test-Path -LiteralPath $plan.FailureSentinelPath
                    if (-not $skipped) {
                        try {
                            $previousErrorActionPreference = $ErrorActionPreference
                            try {
                                $ErrorActionPreference = 'Continue'
                                Push-Location -LiteralPath $plan.Path
                                try {
                                    $installWatch = [System.Diagnostics.Stopwatch]::StartNew()
                                    $installLines = @(& $npmCommand ci 2>&1 | ForEach-Object { [string]$_ })
                                    $installExitCode = $LASTEXITCODE
                                    $installWatch.Stop()
                                    $installSeconds = $installWatch.Elapsed.TotalSeconds
                                    foreach ($line in $installLines) { $output.Add($line) }
                                    if ($null -ne $installExitCode -and $installExitCode -ne 0) {
                                        throw "Native command '$($plan.NpmPath)' failed with exit code $installExitCode."
                                    }

                                    $buildWatch = [System.Diagnostics.Stopwatch]::StartNew()
                                    $buildLines = @(& $npmCommand run build 2>&1 | ForEach-Object { [string]$_ })
                                    $buildExitCode = $LASTEXITCODE
                                    $buildWatch.Stop()
                                    $buildSeconds = $buildWatch.Elapsed.TotalSeconds
                                    foreach ($line in $buildLines) { $output.Add($line) }
                                    if ($null -ne $buildExitCode -and $buildExitCode -ne 0) {
                                        throw "Native command '$($plan.NpmPath)' failed with exit code $buildExitCode."
                                    }
                                }
                                finally {
                                    Pop-Location
                                    $ErrorActionPreference = $previousErrorActionPreference
                                }
                            }
                            finally {
                                if ($ErrorActionPreference -ne $previousErrorActionPreference) { $ErrorActionPreference = $previousErrorActionPreference }
                            }
                        }
                        catch {
                            $errorMessage = [string]$_.Exception.Message
                        }
                        finally {
                            $totalWatch.Stop()
                            if (-not [string]::IsNullOrWhiteSpace($errorMessage) -and -not [string]::IsNullOrWhiteSpace($plan.FailureSentinelPath)) {
                                try { [System.IO.File]::WriteAllText($plan.FailureSentinelPath, $plan.RelativePath) } catch { $null = $_ }
                            }
                        }
                    }
                    else {
                        $totalWatch.Stop()
                    }
                    [pscustomobject]@{
                        Index          = $plan.Index
                        Kind           = $plan.Kind
                        Path           = $plan.Path
                        Output         = @($output.ToArray())
                        ErrorMessage   = $errorMessage
                        InstallSeconds = $installSeconds
                        BuildSeconds   = $buildSeconds
                        TotalSeconds   = $totalWatch.Elapsed.TotalSeconds
                        Skipped        = $skipped
                    }
                } | Sort-Object Index)
            }
            finally {
                if (Test-Path -LiteralPath $failureSentinelPath -PathType Leaf) {
                    Remove-Item -LiteralPath $failureSentinelPath -Force -ErrorAction SilentlyContinue
                }
            }
        }

        foreach ($codeResult in $batchResults) {
            if ([bool]$codeResult.Skipped) { continue }
            $codePlan = $codePlansByIndex[[int]$codeResult.Index]
            $kindLabel = if ($codePlan.Kind -eq 'CodeApp') { 'Code app' } else { 'Code site' }
            $groupTitle = if ($codePlan.Kind -eq 'CodeApp') { "Building code app: $($codePlan.Path)" } else { "Building Power Pages code site: $($codePlan.Path)" }
            $failureMessage = [string]$codeResult.ErrorMessage
            Start-AlmCiGroup $groupTitle
            try {
                foreach ($line in @($codeResult.Output)) { Write-Host $line }
                if (-not [string]::IsNullOrWhiteSpace($failureMessage)) {
                    Write-AlmCiError $failureMessage
                }
                else {
                    try {
                        if ($codePlan.Kind -eq 'CodeApp') {
                            $null = Get-CodeAppRuntimeManifest -CodeAppPath $codePlan.Path
                        }
                        else {
                            $null = Get-CodeSiteRuntimeManifest -CodeSitePath $codePlan.Path
                        }
                    }
                    catch {
                        $failureMessage = [string]$_.Exception.Message
                        Write-AlmCiError $failureMessage
                    }
                }
            }
            finally {
                Stop-AlmCiGroup
                $durationDetail = "npm ci $(Format-AlmCiDuration -Seconds ([double]$codeResult.InstallSeconds)); npm run build $(Format-AlmCiDuration -Seconds ([double]$codeResult.BuildSeconds))"
                if (-not [string]::IsNullOrWhiteSpace([string]$codePlan.SequentialReason)) {
                    $durationDetail += "; sequential: $($codePlan.SequentialReason)"
                }
                Add-AlmCiTimingEntry -Path $timingPath -Name "$kindLabel build: $($codePlan.RelativePath)" -Category 'Code build' -Scope $timingScope `
                    -Status $(if ([string]::IsNullOrWhiteSpace($failureMessage)) { 'Succeeded' } else { 'Failed' }) `
                    -Seconds ([double]$codeResult.TotalSeconds) -Detail $durationDetail
            }
            if (-not [string]::IsNullOrWhiteSpace($failureMessage)) {
                $kindDescription = if ($codePlan.Kind -eq 'CodeApp') { 'code app' } else { 'code site' }
                throw "Failed to build $kindDescription '$($codePlan.Path)': $failureMessage"
            }
        }
    }
}
catch {
    $codeBuildPhaseStatus = 'Failed'
    throw
}
finally {
    Stop-AlmCiTimingPhase -Timer $codeBuildPhase -Status $codeBuildPhaseStatus
}


$validationAndCommandsTiming = Start-AlmCiTimingPhase -Name 'Validation, infrastructure and build commands' -Category 'Build' -Path $timingPath -Scope $timingScope
$validationAndCommandsStatus = 'Succeeded'
try {
# Fail before packing when a classic site folder or deployment profile mapping is invalid.
foreach ($classicSite in @(Get-AlmClassicPowerPagesSite -Config $config -BaseDirectory $SourceDirectory)) {
    foreach ($mappedProfile in $classicSite.DeploymentProfiles.Values) {
        $profileFile = Join-Path (Join-Path $classicSite.Path 'deployment-profiles') "$mappedProfile.deployment.yml"
        if (-not (Test-Path -LiteralPath $profileFile -PathType Leaf)) {
            throw "classicPowerPagesSites '$($classicSite.Name)' maps to deployment profile '$mappedProfile', but $($classicSite.RelativePath)/deployment-profiles/$mappedProfile.deployment.yml was not found."
        }
    }
}

if (@($resolvedModules).Count -gt 0) {
    Write-AlmCiSection "Validating infrastructure modules"
    Copy-AlmBuildAsset -Config $config -Modules $resolvedModules -SourceRoot $SourceDirectory -DestinationRoot $ArtifactStagingDirectory -AllowMissing
    Invoke-AlmInfrastructureValidation -Modules @($resolvedModules) -Config $config -ArtifactStagingDirectory $ArtifactStagingDirectory
}
Build-CmrApp -Config $config -SourceDirectory $SourceDirectory -ArtifactStagingDirectory $ArtifactStagingDirectory

$buildCommandPlans = @(Get-SolutionBuildCommandPlan -MappingPlans $mappingPlans -SourceDirectory $SourceDirectory)
if ($buildCommandPlans.Count -gt 0) {
    # Consecutive flag groups, rather than a global parallel/sequential partition,
    # preserve barriers in mapping order across solutions. Global sequential mode
    # overrides per-command parallel opt-in without moving commands between groups.
    $lastGroupIndex = ($buildCommandPlans | Measure-Object -Property GroupIndex -Maximum).Maximum
    for ($groupIndex = 0; $groupIndex -le $lastGroupIndex; $groupIndex++) {
        $groupPlans = @($buildCommandPlans | Where-Object { $_.GroupIndex -eq $groupIndex } | Sort-Object SolutionIndex, CommandIndex)
        $parallelPlans = @($groupPlans | Where-Object { $_.Parallel })
        $sequentialPlans = @($groupPlans | Where-Object { -not $_.Parallel })
        $groupResults = @()

        if (-not $buildSettings.parallel) {
            $parallelPlans = @()
            $sequentialPlans = $groupPlans
        }

        if ($parallelPlans.Count -gt 0) {
            Write-AlmCiSection "Running $($parallelPlans.Count) parallel build command(s) with max parallelism $($buildSettings.maxParallel)"
            if ($parallelPlans.Count -eq 1) {
                $groupResults += Invoke-SolutionBuildCommand -Plan $parallelPlans[0]
            }
            else {
                # Parallel runspaces cannot call the local helper directly, and
                # ForEach-Object -Parallel rejects passing a scriptblock through
                # $using:, so keep this capture/exit-code/location-restoration path
                # aligned with it; wait for the group before replaying ordered logs
                # or aborting later groups.
                $groupResults += @($parallelPlans | ForEach-Object -ThrottleLimit $buildSettings.maxParallel -Parallel {
                    $plan = $_
                    $ErrorActionPreference = 'Stop'
                    $output = @()
                    $errorMessage = ''
                    Push-Location -LiteralPath $plan.WorkingDirectory
                    try {
                        $arguments = [string[]]$plan.Arguments
                        $resolvedCommand = Get-Command -Name $plan.Executable -ErrorAction SilentlyContinue | Select-Object -First 1
                        while ($null -ne $resolvedCommand -and $resolvedCommand.CommandType -eq 'Alias' -and $null -ne $resolvedCommand.ResolvedCommand) {
                            $resolvedCommand = $resolvedCommand.ResolvedCommand
                        }
                        $isNativeCommand = $null -ne $resolvedCommand -and $resolvedCommand.CommandType -eq 'Application'
                        # Clear earlier exit state so a missing native code or PowerShell
                        # failure cannot inherit success from a previous command.
                        $global:LASTEXITCODE = $null
                        $rawOutput = & $plan.Executable @arguments 2>&1
                        $invocationSucceeded = $?
                        $exitCode = $LASTEXITCODE
                        $output = @($rawOutput | ForEach-Object { [string]$_ })
                        if ($isNativeCommand) {
                            if ($null -eq $exitCode) {
                                $errorMessage = "Command '$($plan.Executable)' did not report a native exit code."
                            }
                            elseif ($exitCode -ne 0) {
                                $errorMessage = "Command exited with code $exitCode."
                            }
                        }
                        else {
                            $commandError = @($rawOutput | Where-Object {
                                    $_ -is [System.Management.Automation.ErrorRecord] -and
                                    $_.FullyQualifiedErrorId -notlike 'NativeCommandError*'
                                }) | Select-Object -First 1
                            if ($null -ne $commandError) {
                                $errorMessage = $commandError.ToString()
                            }
                            elseif ($null -ne $exitCode -and $exitCode -ne 0) {
                                $errorMessage = "Command exited with code $exitCode."
                            }
                            elseif (-not $invocationSucceeded) {
                                $errorMessage = "Command '$($plan.Executable)' failed."
                            }
                        }
                    }
                    catch {
                        $errorMessage = ($_ | Out-String).TrimEnd()
                    }
                    finally {
                        Pop-Location
                    }
                    [pscustomobject]@{
                        SolutionIndex = $plan.SolutionIndex
                        CommandIndex  = $plan.CommandIndex
                        SolutionName  = $plan.SolutionName
                        CommandName   = $plan.CommandName
                        Output        = $output
                        ErrorMessage  = $errorMessage
                    }
                } | Sort-Object SolutionIndex, CommandIndex)
            }
        }

        foreach ($plan in $sequentialPlans) {
            $groupResults += Invoke-SolutionBuildCommand -Plan $plan
        }

        foreach ($result in $groupResults) {
            Start-AlmCiGroup "Build command: $($result.SolutionName) / $($result.CommandName)"
            foreach ($line in $result.Output) {
                Write-Host "[$($result.SolutionName)][Build:$($result.CommandName)] $line"
            }
            if (-not [string]::IsNullOrWhiteSpace($result.ErrorMessage)) {
                Write-AlmCiError "[$($result.SolutionName)][Build:$($result.CommandName)] $($result.ErrorMessage)"
                Stop-AlmCiGroup
                throw "Build command '$($result.CommandName)' failed for solution '$($result.SolutionName)': $($result.ErrorMessage)"
            }
            Stop-AlmCiGroup
        }
    }
}
}
catch {
    $validationAndCommandsStatus = 'Failed'
    throw
}
finally {
    Stop-AlmCiTimingPhase -Timer $validationAndCommandsTiming -Status $validationAndCommandsStatus
}

$generatedMappingFiles = [System.Collections.Generic.List[string]]::new()
$packTiming = Start-AlmCiTimingPhase -Name 'Packing solution packages' -Category 'Build' -Path $timingPath -Scope $timingScope
try {
    # Commands have finished producing mapped sources before XML validation. Keep the
    # generated files alive until all pack workers finish; they pass paths, not XML text.
    $packPlans = @(
    for ($index = 0; $index -lt $config.solutions.Count; $index++) {
        $solutionName = [string]$config.solutions[$index].name
        $solutionPath = Join-Path $SourceDirectory "solutions/$solutionName"
        $mappingFile = ''
        $mappingEntries = $mappingPlans[$index].Entries
        if ($mappingEntries.Count -gt 0) {
            $mappingXml = ConvertTo-SolutionPackagerMappingXml `
                -Entries $mappingEntries `
                -SourceDirectory $SourceDirectory `
                -SolutionPath $solutionPath `
                -SolutionName $solutionName
            $mappingFile = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-mapping-$([guid]::NewGuid().ToString('N')).xml"
            $generatedMappingFiles.Add($mappingFile)
            [System.IO.File]::WriteAllText($mappingFile, $mappingXml, [System.Text.UTF8Encoding]::new($false))
        }
        [pscustomobject]@{
            Index        = $index
            SolutionName = $solutionName
            Path         = $solutionPath
            OutputPath   = Join-Path $ArtifactStagingDirectory "solutions/$solutionName.zip"
            MappingFile  = $mappingFile
        }
    }
)

# Repair legacy decoded agent attachment paths in source before packing. Some
# decoded names, including hashes, make PAC CLI packing fail before the post-pack
# archive repair can run; repaired source also keeps the package entry correct.
if ($workaroundSettings['agentFileAttachmentPaths']) {
    foreach ($plan in $packPlans) {
        if (-not (Test-Path -LiteralPath $plan.Path -PathType Container)) {
            continue
        }
        foreach ($repair in @(Repair-AlmAgentFileAttachmentSource -SolutionPath $plan.Path)) {
            Write-Host "[$($plan.SolutionName)][Pack] Normalized agent file attachment path '$($repair.OldPath)' to '$($repair.NewPath)' in solution source."
        }
    }
}

if ($buildSettings.parallel) {
    $buildModulePath = if ($packModule.PSObject.Properties['Path']) { [string]$packModule.Path } else { '' }
    foreach ($plan in $packPlans) {
        $plan | Add-Member -NotePropertyName ModulePath -NotePropertyValue $buildModulePath
    }
    Write-AlmCiSection "Packing $($packPlans.Count) solution(s) with max parallelism $($buildSettings.maxParallel)"
    # Capture each worker's streams as data, then replay in configuration order;
    # parallel completion order must not interleave solution log groups.
    $packResults = @($packPlans | ForEach-Object -ThrottleLimit $buildSettings.maxParallel -Parallel {
        $plan = $_
        $ErrorActionPreference = 'Stop'
        try {
            if (-not [string]::IsNullOrWhiteSpace($plan.ModulePath)) {
                Import-Module -Name $plan.ModulePath -ErrorAction Stop
            }
            $output = @(
                & {
                    if ([string]::IsNullOrWhiteSpace($plan.MappingFile)) {
                        Compress-DataverseSolutionFile -Verbose `
                            -Path $plan.Path `
                            -OutputPath $plan.OutputPath `
                            -PackageType Both
                    }
                    else {
                        Compress-DataverseSolutionFile -Verbose `
                            -Path $plan.Path `
                            -OutputPath $plan.OutputPath `
                            -PackageType Both `
                            -MappingFile $plan.MappingFile
                    }
                } *>&1 | ForEach-Object { [string]$_ }
            )
            [pscustomobject]@{
                Index        = $plan.Index
                SolutionName = $plan.SolutionName
                Output       = $output
                ErrorMessage = ''
            }
        }
        catch {
            [pscustomobject]@{
                Index        = $plan.Index
                SolutionName = $plan.SolutionName
                Output       = @()
                ErrorMessage = ($_ | Out-String).TrimEnd()
            }
        }
    } | Sort-Object Index)

    foreach ($result in $packResults) {
        Start-AlmCiGroup "Building solution: $($result.SolutionName)"
        foreach ($line in $result.Output) {
            Write-Host "[$($result.SolutionName)][Pack] $line"
        }
        if (-not [string]::IsNullOrWhiteSpace($result.ErrorMessage)) {
            Write-AlmCiError "[$($result.SolutionName)][Pack] $($result.ErrorMessage)"
            Stop-AlmCiGroup
            throw "Failed to pack solution '$($result.SolutionName)': $($result.ErrorMessage)"
        }
        Stop-AlmCiGroup
    }
}
else {
    Write-AlmCiSection "Packing $($packPlans.Count) solution(s) sequentially"
    foreach ($plan in $packPlans) {
        Start-AlmCiGroup "Building solution: $($plan.SolutionName)"
        Write-Host "Packing solution: $($plan.SolutionName) (Managed)"
        if ([string]::IsNullOrWhiteSpace($plan.MappingFile)) {
            Compress-DataverseSolutionFile -Verbose `
                -Path $plan.Path `
                -OutputPath $plan.OutputPath `
                -PackageType Both
        }
        else {
            Compress-DataverseSolutionFile -Verbose `
                -Path $plan.Path `
                -OutputPath $plan.OutputPath `
                -PackageType Both `
                -MappingFile $plan.MappingFile
        }
        Stop-AlmCiGroup
    }
}
}
finally {
    $packSucceeded = $?
    # Mapping files are build scratch, not deployment assets, even on packing failure.
    foreach ($mappingFile in $generatedMappingFiles) {
        if (Test-Path -LiteralPath $mappingFile) {
            Remove-Item -LiteralPath $mappingFile -Force
        }
    }
    Stop-AlmCiTimingPhase -Timer $packTiming -Status $(if ($packSucceeded) { 'Succeeded' } else { 'Failed' })
}

$postPackTiming = Start-AlmCiTimingPhase -Name 'Post-pack repair and package checks' -Category 'Build' -Path $timingPath -Scope $timingScope
$postPackStatus = 'Succeeded'
try {
# PAC CLI unpack decodes %2F in botcomponent attachment names into folders.
# Restore the encoded entry names in both package variants before checks and
# fingerprinting so Dataverse can resolve the attachment during import.
if ($workaroundSettings['agentFileAttachmentPaths']) {
    foreach ($solution in $config.solutions) {
        $solutionName = [string]$solution.name
        foreach ($packageName in @("$solutionName.zip", "${solutionName}_managed.zip")) {
            $packagePath = Join-Path $ArtifactStagingDirectory "solutions/$packageName"
            if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) {
                continue
            }
            foreach ($repair in @(Repair-AlmAgentFileAttachmentPackage -PackagePath $packagePath)) {
                Write-Host "[$solutionName][Pack] Normalized agent file attachment path '$($repair.OldPath)' to '$($repair.NewPath)'."
            }
        }
    }
}
else {
    Write-Warning 'Agent file attachment path workaround is disabled. Solutions with agent file attachments exported by PAC CLI may fail to import.'
}

# Solution-published Code Apps are part of the solution package content. Patch
# both package variants before checking or claiming their fingerprints; PAC mode
# intentionally leaves the solution ZIP unchanged for the post-import push.
foreach ($solution in $config.solutions) {
    if ((Get-SolutionCodeAppPublishMethod -Solution $solution) -ne 'solution') {
        continue
    }
    $solutionName = [string]$solution.name
    foreach ($codeAppPath in (Get-SolutionCodeAppPath -Solution $solution -BaseDirectory $SourceDirectory)) {
        foreach ($packageName in @("$solutionName.zip", "${solutionName}_managed.zip")) {
            $packagePath = Join-Path $ArtifactStagingDirectory "solutions/$packageName"
            if (Test-Path -LiteralPath $packagePath -PathType Leaf) {
                Update-SolutionCodeAppPackage `
                    -SolutionFile $packagePath `
                    -CodeAppPath $codeAppPath `
                    -SolutionName $solutionName
            }
        }
    }
}

# Validate managed identity solution components before checking or claiming
# package fingerprints. The manifest carries certificate hash material to deployment.
$null = Assert-AlmManagedIdentityBuild -Config $config -SourceDirectory $SourceDirectory -ArtifactStagingDirectory $ArtifactStagingDirectory
}
catch {
    $postPackStatus = 'Failed'
    throw
}
finally {
    Stop-AlmCiTimingPhase -Timer $postPackTiming -Status $postPackStatus
}

$solutionCheckTiming = Start-AlmCiTimingPhase -Name 'Solution check' -Category 'Validation' -Path $timingPath -Scope $timingScope
$solutionCheckStatus = 'Succeeded'
try {
    Invoke-SolutionCheck -Config $config -SourceDirectory $SourceDirectory -ArtifactStagingDirectory $ArtifactStagingDirectory
}
catch {
    $solutionCheckStatus = 'Failed'
    throw
}
finally {
    Stop-AlmCiTimingPhase -Timer $solutionCheckTiming -Status $solutionCheckStatus
}

$collisionGuardTiming = Start-AlmCiTimingPhase -Name 'Solution version collision guard' -Category 'Validation' -Path $timingPath -Scope $timingScope
$collisionGuardStatus = 'Succeeded'
try {
# A solution version may be reused only when every package with that solution
# unique name has identical normalized ZIP contents. Claim after checks pass and
# before publishing any artifact so parallel builds cannot publish conflicting
# content under the same version.
if ($buildSettings.versionCollisionGuard -and -not $SkipVersionCollisionGuard) {
    foreach ($solution in $config.solutions) {
        $solutionName = [string]$solution.name
        $solutionXmlPath = Join-Path $SourceDirectory "solutions/$solutionName/Other/Solution.xml"
        if (-not (Test-Path -LiteralPath $solutionXmlPath -PathType Leaf)) {
            throw "Solution '$solutionName' has no Solution.xml for the BUILD version collision check: $solutionXmlPath"
        }
        [xml]$solutionXml = Get-Content -LiteralPath $solutionXmlPath
        $solutionVersionText = [string]$solutionXml.ImportExportXml.SolutionManifest.Version
        if ($solutionVersionText -notmatch '^\d+\.\d+\.\d+\.\d+$') {
            throw "Solution '$solutionName' has an invalid four-part version '$solutionVersionText'; BUILD cannot check for version collisions."
        }
        $solutionVersion = [version]$solutionVersionText

        $packageDirectory = Join-Path $ArtifactStagingDirectory 'solutions'
        $packagePaths = @(
            @(
                (Join-Path $packageDirectory "$solutionName.zip"),
                (Join-Path $packageDirectory "${solutionName}_managed.zip")
            ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }
        )
        if ($packagePaths.Count -eq 0) {
            throw "BUILD produced no solution package for '$solutionName'; the version collision check cannot continue."
        }

        $fingerprint = Get-AlmSolutionPackageFingerprint -PackagePaths $packagePaths
        Register-AlmSolutionContent `
            -RepositoryPath $SourceDirectory `
            -SolutionName $solutionName `
            -Version $solutionVersion `
            -Fingerprint $fingerprint
    }
}
elseif (-not $SkipVersionCollisionGuard) {
    Write-AlmCiWarning 'BUILD solution version collision guard is disabled. Different package content may be published under the same solution version.'
}
}
catch {
    $collisionGuardStatus = 'Failed'
    throw
}
finally {
    Stop-AlmCiTimingPhase -Timer $collisionGuardTiming -Status $collisionGuardStatus
}

$stageArtifactsTiming = Start-AlmCiTimingPhase -Name 'Stage artifact content and deployment scripts' -Category 'Artifacts' -Path $timingPath -Scope $timingScope
$stageArtifactsStatus = 'Succeeded'
try {
if (Test-AlmBuildAssetCopyRequired -Config $config) {
    Start-AlmCiGroup "Copying extra asset files"
    Copy-AlmBuildAsset -Config $config -Modules $resolvedModules -SourceRoot $SourceDirectory -DestinationRoot $ArtifactStagingDirectory
    Stop-AlmCiGroup
}

if ($sharePointPnpSets.Count -gt 0) {
    Start-AlmCiGroup "Copying SharePoint PnP template sets"
    $terraformPaths = @($resolvedModules | Where-Object { $_.Type -eq 'terraform' } | ForEach-Object { $_.Source })
    foreach ($set in $sharePointPnpSets) {
        Copy-AlmBuildTree `
            -SourceRoot $SourceDirectory `
            -DestinationRoot $ArtifactStagingDirectory `
            -RelativePath $set.Path `
            -ExcludeTerraformState:($terraformPaths.Count -gt 0) `
            -TerraformModulePaths $terraformPaths
    }
    Stop-AlmCiGroup
}

if ($fabricWorkspaces.Count -gt 0) {
    Start-AlmCiGroup "Copying Fabric workspace item files"
    $terraformPaths = @($resolvedModules | Where-Object { $_.Type -eq 'terraform' } | ForEach-Object { $_.Source })
    foreach ($workspace in $fabricWorkspaces) {
        Copy-AlmBuildTree `
            -SourceRoot $SourceDirectory `
            -DestinationRoot $ArtifactStagingDirectory `
            -RelativePath $workspace.Path `
            -ExcludeTerraformState:($terraformPaths.Count -gt 0) `
            -TerraformModulePaths $terraformPaths
    }
    Stop-AlmCiGroup
}

if ($dataEntries.Count -gt 0) {
    Start-AlmCiGroup "Copying configuration data"
    # Skip a data folder already covered by an asset, and merge folder contents
    # so an asset nested inside a data folder is not replaced. Terraform builds
    # also exclude state when an asset covers configuration data.
    $assetPaths = @()
    if ($config.ContainsKey('assets') -and $config.assets -and $config.assets.Count -gt 0) {
        $assetPaths = @($config.assets | ForEach-Object { ([string]$_).Trim().Replace('\', '/').TrimEnd('/') } | Where-Object { $_ })
    }
    foreach ($entry in $dataEntries) {
        $coveringAsset = @($assetPaths | Where-Object {
            $_ -eq $entry.Path -or $entry.Path.StartsWith("$_/", [System.StringComparison]::OrdinalIgnoreCase)
        })
        if ($coveringAsset.Count -gt 0) {
            Write-AlmCiDebug "Configuration data '$($entry.Path)' is already packaged by asset '$($coveringAsset[0])'."
            continue
        }

        $sourcePath = Join-Path $SourceDirectory $entry.Path
        if (-not (Test-Path -LiteralPath $sourcePath)) {
            Write-AlmCiDebug "Configuration data folder not found and not packaged: $sourcePath"
            continue
        }
        if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) {
            throw "Configuration data '$($entry.Path)' must be a folder: $sourcePath"
        }

        $terraformPaths = @($resolvedModules | Where-Object { $_.Type -eq 'terraform' } | ForEach-Object { $_.Source })
        if ($terraformPaths.Count -gt 0) {
            Copy-AlmBuildTree -SourceRoot $SourceDirectory -DestinationRoot $ArtifactStagingDirectory -RelativePath $entry.Path -ExcludeTerraformState -TerraformModulePaths $terraformPaths
        }
        else {
            $destinationPath = Join-Path $ArtifactStagingDirectory $entry.Path
            New-Item -ItemType Directory -Path $destinationPath -Force | Out-Null
            if (@(Get-ChildItem -LiteralPath $sourcePath -Force).Count -gt 0) {
                Copy-Item -Path (Join-Path $sourcePath '*') -Destination $destinationPath -Recurse -Force
            }
        }
    }
    Stop-AlmCiGroup
}

Start-AlmCiGroup "Copying code apps"
foreach ($solution in $config.solutions) {
    foreach ($codeAppPath in (Get-SolutionCodeAppPath -Solution $solution -BaseDirectory $SourceDirectory)) {
        $relativePath = [System.IO.Path]::GetRelativePath([System.IO.Path]::GetFullPath($SourceDirectory), $codeAppPath)
        $destinationPath = Join-Path $ArtifactStagingDirectory $relativePath
        $runtimeManifest = Get-CodeAppRuntimeManifest -CodeAppPath $codeAppPath
        Write-Host "Copying Code App runtime for solution '$($solution.name)': $relativePath"
        if (Test-Path -LiteralPath $destinationPath) {
            Remove-Item -LiteralPath $destinationPath -Recurse -Force
        }
        New-Item -ItemType Directory -Path $destinationPath -Force | Out-Null
        Copy-Item -LiteralPath $runtimeManifest.PowerConfigPath `
            -Destination (Join-Path $destinationPath 'power.config.json') -Force
        foreach ($file in $runtimeManifest.BuildFiles) {
            $fileRelativePath = Join-Path $runtimeManifest.BuildPath $file.RelativePath
            $artifactFilePath = Join-Path $destinationPath $fileRelativePath
            $artifactFileDirectory = Split-Path -Parent $artifactFilePath
            New-Item -ItemType Directory -Path $artifactFileDirectory -Force | Out-Null
            Copy-Item -LiteralPath $file.FilePath -Destination $artifactFilePath -Force
        }
    }
}
Stop-AlmCiGroup

Start-AlmCiGroup "Copying Power Pages code sites"
foreach ($solution in $config.solutions) {
    foreach ($codeSitePath in (Get-SolutionCodeSitePath -Solution $solution -BaseDirectory $SourceDirectory)) {
        $relativePath = [System.IO.Path]::GetRelativePath([System.IO.Path]::GetFullPath($SourceDirectory), $codeSitePath)
        $destinationPath = Join-Path $ArtifactStagingDirectory $relativePath
        $siteManifest = Get-CodeSiteRuntimeManifest -CodeSitePath $codeSitePath
        Write-Host "Copying code site '$($siteManifest.SiteName)' for solution '$($solution.name)': $relativePath"
        if (Test-Path -LiteralPath $destinationPath) {
            Remove-Item -LiteralPath $destinationPath -Recurse -Force
        }
        New-Item -ItemType Directory -Path $destinationPath -Force | Out-Null
        Copy-Item -LiteralPath $siteManifest.ConfigPath -Destination (Join-Path $destinationPath 'powerpages.config.json') -Force
        foreach ($file in $siteManifest.CompiledFiles) {
            $artifactFilePath = Join-Path (Join-Path $destinationPath $siteManifest.CompiledPath) $file.RelativePath
            New-Item -ItemType Directory -Path (Split-Path -Parent $artifactFilePath) -Force | Out-Null
            Copy-Item -LiteralPath $file.FilePath -Destination $artifactFilePath -Force
        }
    }
}
Stop-AlmCiGroup

Start-AlmCiGroup "Copying classic Power Pages sites"
foreach ($classicSite in @(Get-AlmClassicPowerPagesSite -Config $config -BaseDirectory $SourceDirectory)) {
    Write-Host "Copying classic Power Pages site '$($classicSite.Name)': $($classicSite.RelativePath)"
    Copy-ClassicPowerPagesSiteContent -SourcePath $classicSite.Path -DestinationPath (Join-Path $ArtifactStagingDirectory $classicSite.RelativePath)
}
Stop-AlmCiGroup

Start-AlmCiGroup "Copying deployment scripts"
Copy-AlmSharedRuntime -SourcePath (Join-Path $PSScriptRoot '../..') -DestinationPath (Join-Path $ArtifactStagingDirectory 'alm')
Copy-Item (Join-Path $SourceDirectory 'alm-config.psd1') -Destination (Join-Path $ArtifactStagingDirectory 'alm-config.psd1') -Force -Verbose
}
catch {
    $stageArtifactsStatus = 'Failed'
    throw
}
finally {
    Stop-AlmCiTimingPhase -Timer $stageArtifactsTiming -Status $stageArtifactsStatus
}

# Pin what this process actually loaded/installed, not the requested floating
# selectors, so deployments can reproduce the build's dependency selection.
$lockConfig = @{
    scriptDependencies = $config.scriptDependencies.Clone()
    nugetDependencies = if ($config.ContainsKey('nugetDependencies') -and $config.nugetDependencies -is [hashtable]) { $config.nugetDependencies.Clone() } else { @{} }
    pacCliVersion = [string]$config.pacCliVersion
    azureCliVersion = [string]$config.azureCliVersion
    bicepCliVersion = [string]$config.bicepCliVersion
    terraformCliVersion = [string]$config.terraformCliVersion
    cmrCliVersion = [string]$config['cmrCliVersion']
    cmrNodeVersion = [string]$config['cmrNodeVersion']
    fabricCliVersion = [string]$config['fabricCliVersion']
    cloud = [string]$config['cloud']
}
if ($fabricWorkspaces.Count -gt 0) {
    $resolvedFabricVersion = Get-AlmFabricCliInstalledVersion -Selector ([string]$config['fabricCliVersion'])
    if ([string]::IsNullOrWhiteSpace($resolvedFabricVersion)) {
        throw 'Unable to resolve the installed Fabric CLI version from the isolated virtual environment. Ensure installdependencies.ps1 has installed ms-fabric-cli before build.ps1 runs.'
    }
    $lockConfig.fabricCliVersion = $resolvedFabricVersion
}
foreach ($moduleName in ([string[]] $lockConfig.scriptDependencies.Keys)) {
    $module = Get-Module -Name $moduleName
    if ($module) {
        $version = $module.Version.ToString()
        # Stable module manifests may omit PSData.Prerelease; use dictionary lookup under strict mode.
        $modulePSData = if ($module.PrivateData -is [System.Collections.IDictionary]) {
            $module.PrivateData['PSData']
        }
        $prerelease = if ($modulePSData -is [System.Collections.IDictionary]) {
            $modulePSData['Prerelease']
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$prerelease)) {
            $version += "-$prerelease"
        }
        $lockConfig.scriptDependencies[$moduleName] = $version
    } else {
        Write-AlmCiError "Module $moduleName not found in loaded modules."
        throw "Module $moduleName not found in loaded modules."
    }
}

$pacToolPath = Join-Path (Join-Path $HOME '.alm4dataverse') 'tools'
$pacCommand = Get-Command pac -ErrorAction SilentlyContinue
$resolvedPacVersion = ''
if ($usePackageDeployer -and $pacCommand) {
    # Package Deployer runs on Windows with the PAC MSI launcher. Prefer the active
    # pac executable over a stale dotnet-tool PAC that may remain in the tool cache.
    $resolvedPacVersion = Get-PacCliInstalledPackageVersion -PacPath $pacCommand.Source
}
if ([string]::IsNullOrWhiteSpace($resolvedPacVersion)) {
    $resolvedPacVersion = Get-PacCliInstalledPackageVersion -PacToolPath $pacToolPath
}
if ([string]::IsNullOrWhiteSpace($resolvedPacVersion) -and $pacCommand) {
    $resolvedPacVersion = Get-PacCliInstalledPackageVersion -PacPath $pacCommand.Source
}

if ([string]::IsNullOrWhiteSpace($resolvedPacVersion)) {
    throw "Unable to resolve installed PAC CLI package version from the .NET tool list or pac output. Ensure installdependencies.ps1 has installed PAC before build.ps1 runs."
}

$lockConfig.pacCliVersion = $resolvedPacVersion

if (@($resolvedModules).Count -gt 0) {
foreach ($tool in @(
        @{ Key = 'azureCliVersion'; Command = 'az'; Arguments = @('version', '--output', 'json'); Pattern = '"azure-cli"\s*:\s*"([^"]+)"' }
        @{ Key = 'bicepCliVersion'; Command = 'bicep'; Arguments = @('--version'); Pattern = 'Bicep CLI version\s+v?(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)' }
        @{ Key = 'terraformCliVersion'; Command = 'terraform'; Arguments = @('version'); Pattern = 'Terraform v?(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)' }
    )) {
    $command = Get-Command $tool.Command -ErrorAction SilentlyContinue
    if (-not $command) { throw "Unable to resolve $($tool.Key): '$($tool.Command)' was not found in PATH." }
    $output = @(& $command.Source @($tool.Arguments) 2>&1)
    $toolExitCode = $LASTEXITCODE
    if ($toolExitCode -ne 0) { throw "Unable to resolve installed $($tool.Key) version (exit code $toolExitCode)." }
    $resolved = ''
    foreach ($line in $output) {
        if ($line -match $tool.Pattern) { $resolved = $Matches[1]; break }
    }
    if ([string]::IsNullOrWhiteSpace($resolved)) { throw "Unable to resolve installed $($tool.Key) version." }
    $lockConfig[$tool.Key] = $resolved -replace '^v', ''
}
}

$lockPath = Join-Path $ArtifactStagingDirectory 'scriptDependencies.lock.json'
$lockConfig | ConvertTo-Json | Out-File $lockPath -Encoding UTF8

Stop-AlmCiGroup

$postBuildTiming = Start-AlmCiTimingPhase -Name 'Post-build hook' -Category 'Hooks' -Path $timingPath -Scope $timingScope
$postBuildTimingStatus = 'Succeeded'
try {
    Invoke-Hook -HookType "postBuild" -BaseDirectory $SourceDirectory -Config $config -AdditionalContext @{
        SourceDirectory = $SourceDirectory
        ArtifactStagingDirectory = $ArtifactStagingDirectory
    }
}
catch {
    $postBuildTimingStatus = 'Failed'
    throw
}
finally {
    Stop-AlmCiTimingPhase -Timer $postBuildTiming -Status $postBuildTimingStatus
}

if ($usePackageDeployer) {
    $packageDeployerTiming = Start-AlmCiTimingPhase -Name 'Package Deployer package' -Category 'Artifacts' -Path $timingPath -Scope $timingScope
    $packageDeployerStatus = 'Succeeded'
    try {
        New-AlmPackageDeployerPackage -ArtifactStagingDirectory $ArtifactStagingDirectory -SourceDirectory $SourceDirectory
    }
    catch {
        $packageDeployerStatus = 'Failed'
        throw
    }
    finally {
        Stop-AlmCiTimingPhase -Timer $packageDeployerTiming -Status $packageDeployerStatus
    }
}
else {
    Write-AlmCiDebug 'Package Deployer build skipped (usePackageDeployer is false or disabled for this build).'
}

Write-AlmCiSection "Build completed successfully!"
}
catch {
    $buildStatus = 'Failed'
    throw
}
finally {
    Stop-AlmCiTimingPhase -Timer $buildTiming -Status $buildStatus
    Write-AlmCiTimingSummary -Path $timingPath -Title 'Build phase timings'
}
