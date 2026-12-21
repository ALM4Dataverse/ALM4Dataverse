function Get-AnalysisConfiguredSiteImpact {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)]$Connection,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter(Mandatory)][string]$TemporaryDirectory
    )

    $operations = [System.Collections.Generic.List[object]]::new()
    $unsupported = [System.Collections.Generic.List[object]]::new()
    $codeSites = [System.Collections.Generic.List[object]]::new()
    $classicSites = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in @($Config['solutions'])) {
        if ($solution -isnot [System.Collections.IDictionary]) { continue }
        $solutionName = [string]$solution['name']
        foreach ($configuredCodeSite in @($solution['codeSites'])) {
            $relativePath = if ($configuredCodeSite -is [System.Collections.IDictionary]) { [string]$configuredCodeSite['path'] } else { [string]$configuredCodeSite }
            if ([string]::IsNullOrWhiteSpace($relativePath)) { continue }
            try {
                $manifest = Get-CodeSiteRuntimeManifest -CodeSitePath (Join-Path $ArtifactsPath $relativePath)
                $codeSites.Add([pscustomobject]@{
                        Solution = $solutionName
                        ConfigPath = "solutions.$solutionName.codeSites"
                        SiteName = [string]$manifest.SiteName
                        CandidatePath = [string]$manifest.CompiledRoot
                    })
            }
            catch {
                $unsupported.Add([pscustomobject]@{
                        Type = 'CodeSite'
                        ConfigPath = "solutions.$solutionName.codeSites"
                        Name = [string]$relativePath
                        Reason = 'The proposed code site files could not be inspected. Check the pipeline logs for details.'
                    })
            }
        }
    }
    if ($Config.Contains('classicPowerPagesSites')) {
        try {
            foreach ($site in @(Get-AlmClassicPowerPagesSite -Config $Config -BaseDirectory $ArtifactsPath)) {
                $classicSites.Add([pscustomobject]@{
                        ConfigPath = "classicPowerPagesSites.$($site.Name)"
                        SiteName = [string]$site.Name
                        CandidatePath = [string]$site.Path
                        ModelVersion = [int]$site.ModelVersion
                        DeploymentProfiles = $site.DeploymentProfiles
                    })
            }
        }
        catch {
            $unsupported.Add([pscustomobject]@{
                    Type = 'ClassicPowerPagesSite'
                    ConfigPath = 'classicPowerPagesSites'
                    Name = 'Configured site content'
                    Reason = 'The proposed classic Power Pages site files could not be inspected. Check the pipeline logs for details.'
                })
        }
    }

    $targetSiteLookups = @{}
    $failedSiteLookups = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($codeSites.Count -gt 0) {
        try {
            $targetSiteLookups['CodeSite'] = [pscustomobject]@{
                Targets = @(Get-DataverseRecord -Connection $Connection -TableName 'powerpagesite' -Columns @('powerpagesiteid', 'name'))
                NameColumn = 'name'
                IdColumn = 'powerpagesiteid'
            }
        }
        catch {
            [void]$failedSiteLookups.Add('CodeSite')
            Write-AlmCiWarning "Unable to read target Power Pages code sites ($($_.Exception.GetType().Name)); recording them as unassessed."
        }
    }
    foreach ($modelVersion in @($classicSites.ToArray() | ForEach-Object { [int]$_.ModelVersion } | Sort-Object -Unique)) {
        $lookupKey = "ClassicPowerPagesSite:$modelVersion"
        try {
            if ([int]$modelVersion -eq 1) {
                $targets = @(Get-DataverseRecord -Connection $Connection -TableName 'adx_website' -Columns @('adx_websiteid', 'adx_name'))
                $targetSiteLookups[$lookupKey] = [pscustomobject]@{
                    Targets = $targets
                    NameColumn = 'adx_name'
                    IdColumn = 'adx_websiteid'
                }
            }
            elseif ([int]$modelVersion -eq 2) {
                $targets = @(Get-DataverseRecord -Connection $Connection -TableName 'powerpagesite' -Columns @('powerpagesiteid', 'name', 'powerpagesitetype') |
                    Where-Object { [string]$_.powerpagesitetype -ne '2' })
                $targetSiteLookups[$lookupKey] = [pscustomobject]@{
                    Targets = $targets
                    NameColumn = 'name'
                    IdColumn = 'powerpagesiteid'
                }
            }
            else {
                [void]$failedSiteLookups.Add($lookupKey)
                Write-AlmCiWarning "Classic Power Pages model version '$modelVersion' is not supported; recording its sites as unassessed."
            }
        }
        catch {
            [void]$failedSiteLookups.Add($lookupKey)
            Write-AlmCiWarning "Unable to read target classic Power Pages sites for model version '$modelVersion' ($($_.Exception.GetType().Name)); recording them as unassessed."
        }
    }

    $siteIndex = 0
    foreach ($site in (@($codeSites.ToArray()) + @($classicSites.ToArray()))) {
        $siteIndex++
        $isCodeSite = $null -eq $site.PSObject.Properties['ModelVersion']
        $type = if ($isCodeSite) { 'CodeSite' } else { 'ClassicPowerPagesSite' }
        $lookupKey = if ($isCodeSite) { 'CodeSite' } else { "ClassicPowerPagesSite:$([int]$site.ModelVersion)" }
        if ($failedSiteLookups.Contains($lookupKey)) {
            $reason = 'The target Power Pages site table could not be read. Check the pipeline logs for details.'
            $operations.Add([pscustomobject]@{ Type=$type; Name=$site.SiteName; Operation='Unassessed'; Path=''; Reason=$reason })
            $unsupported.Add([pscustomobject]@{ Type=$type; ConfigPath=$site.ConfigPath; Name=$site.SiteName; Reason=$reason })
            continue
        }
        $lookup = $targetSiteLookups[$lookupKey]
        if ($null -eq $lookup) {
            $reason = 'The configured Power Pages site model is not supported for comparison.'
            $operations.Add([pscustomobject]@{ Type=$type; Name=$site.SiteName; Operation='Unassessed'; Path=''; Reason=$reason })
            $unsupported.Add([pscustomobject]@{ Type=$type; ConfigPath=$site.ConfigPath; Name=$site.SiteName; Reason=$reason })
            continue
        }
        $targets = @($lookup.Targets)
        $nameColumn = [string]$lookup.NameColumn
        $idColumn = [string]$lookup.IdColumn
        $matchingSites = @($targets | Where-Object { [string]$_.$nameColumn -ieq [string]$site.SiteName })
        if ($matchingSites.Count -ne 1) {
            $reason = "Could not find exactly one site named '$($site.SiteName)' in the current environment (found $($matchingSites.Count)). The development environment's site ID is not used to identify the target site."
            $operations.Add([pscustomobject]@{ Type=$type; Name=$site.SiteName; Operation='Unassessed'; Path=''; Reason=$reason })
            $unsupported.Add([pscustomobject]@{ Type=$type; ConfigPath=$site.ConfigPath; Name=$site.SiteName; Reason=$reason })
            continue
        }

        if (-not $isCodeSite) {
            $deploymentSite = [pscustomobject]@{
                Name = [string]$site.SiteName
                DeploymentProfiles = $site.DeploymentProfiles
            }
            try {
                $selectedProfile = Resolve-ClassicPowerPagesDeploymentProfile `
                    -Site $deploymentSite `
                    -EnvironmentName $EnvironmentName `
                    -SiteRoot $site.CandidatePath
                if (-not [string]::IsNullOrWhiteSpace([string]$selectedProfile)) {
                    $reason = 'The target-specific deployment profile can change deployment-time values that are not included in the file comparison.'
                    $operations.Add([pscustomobject]@{
                            Type = $type
                            Name = [string]$site.SiteName
                            Operation = 'Unassessed'
                            Path = "deployment-profiles/$selectedProfile.deployment.yml"
                            Reason = $reason
                        })
                    $unsupported.Add([pscustomobject]@{
                            Type = $type
                            ConfigPath = "$($site.ConfigPath).deploymentProfiles"
                            Name = [string]$site.SiteName
                            Reason = $reason
                        })
                }
            }
            catch {
                $exceptionType = $_.Exception.GetType().Name
                $reason = 'The target-specific deployment profile could not be resolved, so its deployment-time effects were not assessed.'
                Write-AlmCiWarning "Unable to resolve the deployment profile for classic Power Pages site '$($site.SiteName)' ($exceptionType); recording it as unassessed."
                $operations.Add([pscustomobject]@{
                        Type = $type
                        Name = [string]$site.SiteName
                        Operation = 'Unassessed'
                        Path = 'deployment-profiles'
                        Reason = $reason
                    })
                $unsupported.Add([pscustomobject]@{
                        Type = $type
                        ConfigPath = "$($site.ConfigPath).deploymentProfiles"
                        Name = [string]$site.SiteName
                        Reason = $reason
                    })
            }
        }

        $livePath = Join-Path $TemporaryDirectory "site-$siteIndex"
        $classicDeletionManifestReported = $false
        try {
            if ($isCodeSite) {
                New-Item -ItemType Directory -Path $livePath -Force | Out-Null
                Invoke-PacPagesCommand -Arguments @(
                    'download-code-site', '--path', $livePath, '--webSiteId', [string]$matchingSites[0].$idColumn,
                    '--environment', $env:DATAVERSE_URL
                ) -Description "Read-only PAC download for Power Pages code site '$($site.SiteName)'"
                $candidateHashes = Get-AnalysisDirectoryHashMap -Path $site.CandidatePath
                $contentRoot = $livePath
                if (@(Get-ChildItem -LiteralPath $livePath -File -Force).Count -eq 0) {
                    $childDirectories = @(Get-ChildItem -LiteralPath $livePath -Directory -Force)
                    if ($childDirectories.Count -eq 1) { $contentRoot = $childDirectories[0].FullName }
                }
                $liveHashes = Get-AnalysisDirectoryHashMap -Path $contentRoot
            }
            else {
                $targetSite = [pscustomobject]@{
                    Name = [string]$site.SiteName
                    Path = $livePath
                    WebsiteId = [string]$matchingSites[0].$idColumn
                    ModelVersion = [int]$site.ModelVersion
                }
                $deleteManifestPath = Join-Path $site.CandidatePath '.portalconfig/manifest.yml'
                if ((Test-Path -LiteralPath $deleteManifestPath -PathType Leaf) -and
                    -not [string]::IsNullOrWhiteSpace((Get-Content -LiteralPath $deleteManifestPath -Raw))) {
                    $reason = 'The classic site lists files to delete, but the report cannot yet identify the affected records.'
                    $operations.Add([pscustomobject]@{ Type=$type; Name=$site.SiteName; Operation='Unassessed'; Path='.portalconfig/manifest.yml'; Reason=$reason })
                    $unsupported.Add([pscustomobject]@{ Type=$type; ConfigPath=$site.ConfigPath; Name=$site.SiteName; Reason=$reason })
                    $classicDeletionManifestReported = $true
                }
                Export-ClassicPowerPagesSite -Site $targetSite -EnvironmentUrl $env:DATAVERSE_URL
                $candidateHashes = Get-AnalysisDirectoryHashMap -Path $site.CandidatePath -ClassicPowerPagesContent
                $liveHashes = Get-AnalysisDirectoryHashMap -Path $livePath -ClassicPowerPagesContent
            }
            foreach ($change in @(Compare-AnalysisPackageEntry -Expected $liveHashes -Actual $candidateHashes)) {
                if (-not $isCodeSite -and $change.Change -eq 'Removed') {
                    $reason = 'A classic Power Pages file missing from the candidate is not necessarily deleted; target deletions are controlled by a manifest that is not yet compared to individual records.'
                    $operations.Add([pscustomobject]@{
                            Type = $type
                            Name = [string]$site.SiteName
                            Operation = 'Unassessed'
                            Path = [string]$change.Path
                            Reason = $reason
                        })
                    if (-not $classicDeletionManifestReported) {
                        $unsupported.Add([pscustomobject]@{
                                Type = $type
                                ConfigPath = [string]$site.ConfigPath
                                Name = [string]$site.SiteName
                                Reason = $reason
                            })
                        $classicDeletionManifestReported = $true
                    }
                    continue
                }
                $operation = switch ($change.Change) { 'Added' { 'Create' } 'Changed' { 'Update' } 'Removed' { 'Delete' } }
                $operations.Add([pscustomobject]@{
                        Type = $type
                        Name = [string]$site.SiteName
                        Operation = $operation
                        Path = [string]$change.Path
                        Reason = 'The proposed site files differ from those in the current environment.'
                    })
            }
        }
        catch {
            $exceptionType = $_.Exception.GetType().Name
            $reason = 'The site could not be downloaded or compared. Check the pipeline logs for details.'
            Write-AlmCiWarning "Unable to compare $type '$($site.SiteName)' ($exceptionType); recording it as unassessed."
            $global:LASTEXITCODE = 0
            $operations.Add([pscustomobject]@{ Type=$type; Name=$site.SiteName; Operation='Unassessed'; Path=''; Reason=$reason })
            $unsupported.Add([pscustomobject]@{ Type=$type; ConfigPath=$site.ConfigPath; Name=$site.SiteName; Reason=$reason })
        }
    }

    $isConfigured = $codeSites.Count -gt 0 -or $classicSites.Count -gt 0 -or $unsupported.Count -gt 0
    [pscustomobject]@{
        Status = if (-not $isConfigured) { 'NotConfigured' } elseif ($unsupported.Count -gt 0 -or @($operations | Where-Object Operation -eq 'Unassessed').Count -gt 0) { 'PartiallyAssessed' } else { 'Assessed' }
        Operations = @($operations.ToArray())
        UnsupportedItems = @($unsupported.ToArray())
    }
}
