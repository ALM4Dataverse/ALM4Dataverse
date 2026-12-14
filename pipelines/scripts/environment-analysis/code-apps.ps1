function Get-AnalysisCodeAppPackageImpact {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$SolutionName,
        $BaselineSnapshot,
        $CandidateSnapshot,
        $LiveSnapshot,
        [switch]$LivePackageAvailable
    )

    $operations = [System.Collections.Generic.List[object]]::new()
    $unsupported = [System.Collections.Generic.List[object]]::new()
    $configuredSolutions = @($Config['solutions'] | Where-Object {
            $_ -is [System.Collections.IDictionary] -and [string]$_['name'] -ieq $SolutionName
        })
    if ($configuredSolutions.Count -eq 0 -or -not $configuredSolutions[0].Contains('codeApps')) {
        return [pscustomobject]@{ Status = 'NotConfigured'; Operations = @(); UnsupportedItems = @() }
    }

    $configuredPaths = @($configuredSolutions[0]['codeApps'] |
            ForEach-Object { [string]$_ } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($configuredPaths.Count -eq 0) {
        return [pscustomobject]@{ Status = 'NotConfigured'; Operations = @(); UnsupportedItems = @() }
    }
    if ($null -eq $CandidateSnapshot) {
        foreach ($path in $configuredPaths) {
            $unsupported.Add([pscustomobject]@{
                    Type = 'CodeApp'; ConfigPath = "solutions.$SolutionName.codeApps"; Name = $path
                    Reason = 'The proposed solution package is unavailable, so its Code App files cannot be compared.'
                })
        }
        return [pscustomobject]@{ Status = 'NotAssessed'; Operations = @(); UnsupportedItems = @($unsupported.ToArray()) }
    }

    if ([string]$configuredSolutions[0]['codeAppPublishMethod'] -ieq 'pac') {
        foreach ($path in $configuredPaths) {
            $unsupported.Add([pscustomobject]@{
                    Type = 'CodeApp'; ConfigPath = "solutions.$SolutionName.codeApps"; Name = $path
                    Reason = 'PAC Code App publishing deploys the built project files separately from the solution package. The analysis cannot yet compare those PAC push inputs with the target.'
                })
        }
        return [pscustomobject]@{ Status = 'NotAssessed'; Operations = @(); UnsupportedItems = @($unsupported.ToArray()) }
    }

    $candidateFiles = @($CandidateSnapshot.EntryHashes.Keys | Where-Object { $_ -match '^CanvasApps/[^/]+_CodeAppPackages/' })
    if ($candidateFiles.Count -eq 0) {
        foreach ($path in $configuredPaths) {
            $unsupported.Add([pscustomobject]@{
                    Type = 'CodeApp'; ConfigPath = "solutions.$SolutionName.codeApps"; Name = $path
                    Reason = 'The proposed package contains no Code App files for the configured project.'
                })
        }
        return [pscustomobject]@{ Status = 'NotAssessed'; Operations = @(); UnsupportedItems = @($unsupported.ToArray()) }
    }

    $expectedSnapshot = if ($LivePackageAvailable -and $null -ne $LiveSnapshot) { $LiveSnapshot } else { $BaselineSnapshot }
    $comparisonBasis = if ($LivePackageAvailable -and $null -ne $LiveSnapshot) { 'Live target package' } else { 'Last deployed BUILD package' }
    if ($null -eq $expectedSnapshot) {
        foreach ($path in $configuredPaths) {
            $unsupported.Add([pscustomobject]@{
                    Type = 'CodeApp'; ConfigPath = "solutions.$SolutionName.codeApps"; Name = $path
                    Reason = 'No package from the current environment or last deployed build is available for comparison.'
                })
        }
        return [pscustomobject]@{ Status = 'NotAssessed'; Operations = @(); UnsupportedItems = @($unsupported.ToArray()) }
    }

    $packageChanges = @(
        Compare-AnalysisPackageEntry -Expected $expectedSnapshot.EntryHashes -Actual $CandidateSnapshot.EntryHashes |
            Where-Object Path -match '^CanvasApps/[^/]+_CodeAppPackages/'
    )
    foreach ($change in $packageChanges) {
        $operation = switch ($change.Change) { 'Added' { 'Create' } 'Changed' { 'Update' } 'Removed' { 'Delete' } }
        $operations.Add([pscustomobject]@{
                Type = 'CodeApp'
                Solution = $SolutionName
                Name = [string]$change.Path
                Operation = $operation
                Path = [string]$change.Path
                ComparisonBasis = $comparisonBasis
                Reason = 'This Code App file differs from the comparison package.'
            })
    }
    if (-not ($LivePackageAvailable -and $null -ne $LiveSnapshot)) {
        foreach ($path in $configuredPaths) {
            $unsupported.Add([pscustomobject]@{
                    Type = 'CodeApp'; ConfigPath = "solutions.$SolutionName.codeApps"; Name = $path
                    Reason = 'The current environment Code App package cannot be read through Dataverse. Listed file changes compare the proposed build with the last deployed build.'
                })
        }
    }
    [pscustomobject]@{
        Status = if ($unsupported.Count -gt 0) { 'PartiallyAssessed' } else { 'Assessed' }
        Operations = @($operations.ToArray())
        UnsupportedItems = @($unsupported.ToArray())
    }
}
