<#
.SYNOPSIS
    Compares Dataverse solution packages with an environment without changing it.
.DESCRIPTION
    Compares the baseline BUILD artifact, candidate BUILD artifact and live
    environment for each configured solution. It reads installed solutions,
    solution components and component layers. Unmanaged solutions are exported
    for local package comparison. Managed solutions cannot be exported, so root
    component membership is compared by identity; package-content changes and
    roots without identities remain unassessed. Component types are cataloged
    from Dataverse metadata and manifest values, with table/name enrichment when
    summary records are available. Package-content differences are reported as
    possible drift because exports can contain environment-specific metadata.
    It also compares configured settings, supplied environment-variable and
    connection-reference values, supported site and Code App content, and
    Dynamics 365 app versions configured in alm-config.psd1. The report includes a
    read-only preview of stale unmanaged component cleanup using the candidate
    solution package and live target components; it never removes or deletes
    components. Runtime values are never written to reports. The script never
    imports, publishes, updates or deletes Dataverse data.
.PARAMETER BaselineArtifactsPath
    Optional BUILD artifact directory representing the last successful deployment.
    Empty when no successful deployment pointer exists.
.PARAMETER CandidateArtifactsPath
    BUILD artifact directory being considered for deployment.
.PARAMETER EnvironmentName
    Short name used to identify the target in the report. When
    ALM_ENVIRONMENT_NAME is set, it must match.
.PARAMETER BaselineBuildId
    Optional BUILD run that was last deployed to this environment.
.PARAMETER CandidateBuildId
    Optional latest successful BUILD run being analyzed.
.PARAMETER BaselineState
    Baseline resolution state. Defaults to Available when a baseline artifact
    path is supplied, otherwise NoDeploymentRecorded.
.PARAMETER ReportPath
    JSON report output path. A Markdown job-summary report is written beside it.
    Defaults to environment-analysis-report.json.
.PARAMETER UseUnmanagedSolutions
    Forces the unmanaged package for every analyzed solution, overriding per-solution
    deployUnmanaged settings. The compared artifacts are otherwise selected like
    DEPLOY: default managed name_managed.zip, or name.zip when deployUnmanaged is
    true. Generated COMPARE workflows do not set this switch because they compare
    DEPLOY outputs; use it only for a direct comparison that matches an unmanaged
    deployment selection.
.NOTES
    Requires a connected default Dataverse connection with read access to
    solution, solutioncomponent, component type/entity metadata and
    msdyn_componentlayer. When available, solutioncomponentdefinition and the
    optional msdyn summary tables provide type and instance enrichment.
    Entity metadata also maps component types whose label and ObjectTypeCode
    match an entity table. Unmanaged solutions require export permission.
    Manifest identities use type plus object ID, or type plus schema name when
    the ID is absent. Managed live comparison requires object IDs; roots
    without IDs are listed as not compared against the target. Roots without
    either identity are listed as unassessed. When declarative data is
    configured, the connection also needs read access to those tables. The
    analyzer never writes solution or data records. Power Platform settings
    require EnvironmentManagement.Settings.Read permission. Configured Dynamics 365
    app versions require EnvironmentManagement.Environments.Read and
    AppManagement.ApplicationPackages.Read to resolve and read the target environment.
    Candidate and baseline configurations are loaded through the same merged
    configuration path as DEPLOY, including fork defaults and inherited hooks.
    Candidate runtime values must be supplied as DataverseEnvVar_* or
    DataverseConnRef_* process environment variables, or as DATAVERSE_CONNECTION_REFS
    (or legacy DATAVERSE_CONN_REFS) JSON; connection-reference resolution matches
    DEPLOY, with JSON values overriding same-named prefixed variables.
    Solution-package defaults are not treated as target-specific runtime values.
.EXAMPLE
    .\analyze-environment.ps1 -BaselineArtifactsPath .\baseline -CandidateArtifactsPath .\candidate -EnvironmentName TEST
#>
[CmdletBinding()]
param(
    [Parameter()][AllowEmptyString()][string]$BaselineArtifactsPath = '',
    [Parameter(Mandatory)][string]$CandidateArtifactsPath,
    [Parameter(Mandatory)][string]$EnvironmentName,
    [Parameter()][AllowEmptyString()][string]$BaselineBuildId = '',
    [Parameter()][AllowEmptyString()][string]$CandidateBuildId = '',
    [Parameter()][ValidateSet('', 'Available', 'NoDeploymentRecorded')][string]$BaselineState = '',
    [Parameter()][string]$ReportPath = (Join-Path (Get-Location).Path 'environment-analysis-report.json'),
    [Parameter()][switch]$UseUnmanagedSolutions
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'unmanaged-cleanup.ps1')
. (Join-Path $PSScriptRoot 'd365-apps.ps1')
. (Join-Path $PSScriptRoot 'fabric.ps1')
. (Join-Path $PSScriptRoot 'security-assignments.ps1')
. (Join-Path $PSScriptRoot 'deployment-assurance.ps1')
. (Join-Path $PSScriptRoot 'deployment-preflight.ps1')
. (Join-Path $PSScriptRoot 'cmr-apps.ps1')
$analysisModuleRoot = Join-Path $PSScriptRoot 'environment-analysis'
. (Join-Path $analysisModuleRoot 'shared.ps1')
. (Join-Path $analysisModuleRoot 'security-assignments.ps1')
. (Join-Path $analysisModuleRoot 'preflight.ps1')
. (Join-Path $analysisModuleRoot 'data.ps1')
. (Join-Path $analysisModuleRoot 'environment-settings.ps1')
. (Join-Path $analysisModuleRoot 'runtime-values.ps1')
. (Join-Path $analysisModuleRoot 'power-pages.ps1')
. (Join-Path $analysisModuleRoot 'code-apps.ps1')
. (Join-Path $analysisModuleRoot 'deployment-hooks.ps1')
. (Join-Path $analysisModuleRoot 'solutions.ps1')
. (Join-Path $analysisModuleRoot 'configured-items.ps1')
. (Join-Path $analysisModuleRoot 'infrastructure.ps1')
. (Join-Path $analysisModuleRoot 'sharepoint-pnp.ps1')
. (Join-Path $analysisModuleRoot 'fabric.ps1')
. (Join-Path $analysisModuleRoot 'd365-apps.ps1')
. (Join-Path $analysisModuleRoot 'report\common.ps1')
. (Join-Path $analysisModuleRoot 'report\solution-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\data-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\settings-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\runtime-value-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\power-pages-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\code-app-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\deployment-hook-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\solution-component-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\unmanaged-cleanup-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\configured-items-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\infrastructure-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\sharepoint-pnp-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\fabric-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\d365-apps-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\security-assignment-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\preflight-impact.ps1')
. (Join-Path $analysisModuleRoot 'report\summary.ps1')






































































$artifactDirectories = @($CandidateArtifactsPath)
if (-not [string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
    $artifactDirectories += $BaselineArtifactsPath
}
foreach ($directory in $artifactDirectories) {
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        throw "BUILD artifact directory was not found: $directory"
    }
}
if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
    throw 'EnvironmentName must not be empty.'
}
if (-not [string]::IsNullOrWhiteSpace($env:ALM_ENVIRONMENT_NAME) -and $env:ALM_ENVIRONMENT_NAME -cne $EnvironmentName) {
    throw "EnvironmentName '$EnvironmentName' does not match ALM_ENVIRONMENT_NAME '$($env:ALM_ENVIRONMENT_NAME)'."
}

$baselineConfiguration = if ([string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
    $null
}
else {
    Get-AnalysisArtifactConfiguration -ArtifactsPath $BaselineArtifactsPath
}
$candidateConfiguration = Get-AnalysisArtifactConfiguration -ArtifactsPath $CandidateArtifactsPath
$requiresDataverse = Test-AlmRequiresDataverse -Config $candidateConfiguration
# Get-AlmConfig updates the process-wide configured cloud; the candidate is the
# deployment target, so keep its cloud active after loading the baseline.
$script:AlmCloudConfiguration = Get-AlmConfiguredCloud -Config $candidateConfiguration
if ($requiresDataverse -and [string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
    throw 'DATAVERSE_URL is not set. Connect to the intended Dataverse environment before running environment analysis.'
}
$baselineSolutions = @(if (-not $requiresDataverse -or [string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
        @()
    }
    else {
        Get-AnalysisSolutionName -ArtifactsPath $BaselineArtifactsPath -Config $baselineConfiguration
    })
$resolvedBaselineState = if (-not [string]::IsNullOrWhiteSpace($BaselineState)) {
    $BaselineState
}
elseif (-not [string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
    'Available'
}
else {
    'NoDeploymentRecorded'
}
$candidateSolutions = @(if (-not $requiresDataverse) { @() } else { Get-AnalysisSolutionName -ArtifactsPath $CandidateArtifactsPath -Config $candidateConfiguration })
$solutionNames = @(
    @($baselineSolutions) + @($candidateSolutions) |
        Sort-Object -Unique |
        ForEach-Object { [string]$_ }
)
Write-AlmCiSection "Analyzing environment '$EnvironmentName' (read-only)"
Write-AlmCiInfo "Candidate artifacts: $CandidateArtifactsPath"
if (-not [string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
    Write-AlmCiInfo "Baseline artifacts: $BaselineArtifactsPath (state: $resolvedBaselineState)"
}
else {
    Write-AlmCiInfo "Baseline: no deployed build recorded (state: $resolvedBaselineState)"
}
$connection = $null
if ($requiresDataverse) {
    $connection = Get-DataverseConnection -GetDefault
    if ($null -eq $connection) {
        throw 'No default Dataverse connection is available. Connect to the target before running environment analysis.'
    }
}
$unmanagedCleanupPreview = if (-not $requiresDataverse) {
    [pscustomobject]@{ Preview = $true; Status = 'NotConfigured'; Solutions = @() }
}
else {
    Get-AlmUnmanagedCleanupPreview `
        -SolutionNames $candidateSolutions `
        -CandidateArtifactsPath $CandidateArtifactsPath `
        -CandidateConfiguration $candidateConfiguration
}
$script:analysisComponentTypeCatalog = @{}
$entityMetadata = @()
$availableEntityNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$componentTypeCountRows = @()
$componentDefinitionRows = @()
if ($requiresDataverse) {
    Write-AlmCiInfo 'Reading Dataverse metadata and solution inventory...'
    $componentTypeMetadata = Get-DataverseAttributeMetadata `
        -EntityName 'solutioncomponent' `
        -AttributeName 'componenttype' `
        -Connection $connection
    $componentTypeOptions = @($componentTypeMetadata.OptionSet.Options)
    if ($componentTypeOptions.Count -eq 0) {
        throw 'Dataverse returned no component type options for solutioncomponent.componenttype.'
    }
    foreach ($option in $componentTypeOptions) {
        Register-AnalysisComponentType `
            -TypeId ([string]$option.Value) `
            -Name ([string]$option.Label.UserLocalizedLabel.Label) `
            -Source 'solutioncomponent.componenttype metadata' `
            -KnownToDataverse
    }
    $entityMetadata = @(
        Get-DataverseEntityMetadata `
            -Connection $connection `
            -ExcludeAttributes `
            -ExcludeRelationships `
            -ExcludePrivileges
    )
    foreach ($entity in $entityMetadata) {
        if (-not [string]::IsNullOrWhiteSpace([string]$entity.LogicalName)) {
            [void]$availableEntityNames.Add([string]$entity.LogicalName)
        }
    }
    if ($availableEntityNames.Contains('solutioncomponentdefinition')) {
        $componentDefinitionRows = @(
            Get-AnalysisComponentDefinitionRow -Connection $connection
        )
        foreach ($row in $componentDefinitionRows) {
            Register-AnalysisComponentType `
                -TypeId ([string]$row.solutioncomponenttype) `
                -Source 'solutioncomponentdefinition' `
                -Name ([string]$row.name)
        }
    }
    if ($availableEntityNames.Contains('msdyn_solutioncomponentcountsummary')) {
        $componentTypeCountRows = @(
            Get-AnalysisOptionalMsdynComponentRow -Connection $connection -TableName 'msdyn_solutioncomponentcountsummary'
        )
        foreach ($row in $componentTypeCountRows) {
            Register-AnalysisComponentType `
                -TypeId ([string]$row.msdyn_componenttype) `
                -Source 'msdyn_solutioncomponentcountsummary'
        }
    }
}
$securityAssignmentConfiguration = $candidateConfiguration
Write-AlmCiInfo 'Comparing configured data, settings, runtime values, sites and apps...'
$dataImpact = if ($requiresDataverse) {
    Get-AnalysisDataImpact -ArtifactsPath $CandidateArtifactsPath -Connection $connection -Config $candidateConfiguration
}
else {
    [pscustomobject]@{
        Status               = 'NotConfigured'
        ConfiguredEntryCount = 0
        ConfiguredPaths      = @()
        Counts               = [pscustomobject]@{ Create = 0; Update = 0; Delete = 0; Deactivate = 0; Unassessed = 0 }
        Operations           = @()
        UnsupportedItems     = @()
    }
}
$securityAssignmentImpact = if ($requiresDataverse) {
    Get-AnalysisSecurityAssignmentImpact `
        -Config $securityAssignmentConfiguration `
        -Connection $connection `
        -EnvironmentName $EnvironmentName
}
else {
    $securityAssignmentConfigurationInfo = Get-AlmSecurityAssignmentConfiguration -Config $candidateConfiguration
    if ($securityAssignmentConfigurationInfo.RuleCount -eq 0) {
        Get-AnalysisSecurityAssignmentImpact `
            -Config $securityAssignmentConfiguration `
            -Connection $null `
            -EnvironmentName $EnvironmentName
    }
    else {
        $offlinePlan = [pscustomobject]@{
            EnvironmentName = $EnvironmentName
            Excluded        = $false
            ExcludedBy      = ''
            Status          = 'NotAssessed'
            RuleCount       = $securityAssignmentConfigurationInfo.RuleCount
            MaxParallel     = $securityAssignmentConfigurationInfo.MaxParallel
            Rules           = @()
            Groups          = @()
            ChangeCounts    = [pscustomobject]@{ Add = 0; Remove = 0; NoChange = 0 }
        }
        [pscustomobject]@{
            Plan             = $offlinePlan
            UnsupportedItems = @(
                [pscustomobject]@{
                    Type       = 'SecurityAssignment'
                    ConfigPath = 'securityAssignments'
                    Name       = 'Security assignment rules'
                    Status     = 'NotCompared'
                    Reason     = 'requiresDataverse is false, so Dataverse security assignments cannot be compared.'
                }
            )
        }
    }
}
$securityAssignmentPlan = $securityAssignmentImpact.Plan
$candidateD365Apps = @(Get-AlmD365AppConfiguration -Config $candidateConfiguration -RequireMinimumVersion)
$hasD365AppBaseline = $null -ne $baselineConfiguration
$baselineD365Apps = @()
if ($null -ne $baselineConfiguration) {
    $baselineD365Apps = @(Get-AlmD365AppConfiguration -Config $baselineConfiguration -RequireMinimumVersion)
}
$d365AppsAnalysis = Get-AnalysisD365AppsImpact `
    -CandidateApplications $candidateD365Apps `
    -BaselineApplications $baselineD365Apps `
    -HasBaseline $hasD365AppBaseline
$hookImpact = Get-AnalysisDeploymentHookImpact `
    -BaselineArtifactsPath $BaselineArtifactsPath `
    -CandidateArtifactsPath $CandidateArtifactsPath `
    -BaselineConfig $baselineConfiguration `
    -CandidateConfig $candidateConfiguration
$deploymentPreflight = Get-AnalysisDeploymentPreflight `
    -CandidateArtifactsPath $CandidateArtifactsPath `
    -Config $candidateConfiguration `
    -EnvironmentName $EnvironmentName `
    -UseUnmanagedSolutions:$UseUnmanagedSolutions
$configuredSettingImpact = if ($requiresDataverse) {
    Get-AnalysisConfiguredSettingImpact -Config $candidateConfiguration -Connection $connection
}
else {
    [pscustomobject]@{ Status = 'NotConfigured'; Operations = @(); UnsupportedItems = @() }
}
$runtimeValueImpact = if ($requiresDataverse) {
    $candidateEnvironmentVariableDefinitions = @()
    $candidateUnreadableEnvironmentVariablePackages = @()
    $candidateEnvironmentVariableMetadataReadError = ''
    try {
        $candidateEnvironmentVariableMetadata = Get-AlmArtifactEnvironmentVariableDefinition -ArtifactsPath $CandidateArtifactsPath -Config $candidateConfiguration -UseUnmanagedSolutions:$UseUnmanagedSolutions
        $candidateEnvironmentVariableDefinitions = @($candidateEnvironmentVariableMetadata.Definitions)
        $candidateUnreadableEnvironmentVariablePackages = @($candidateEnvironmentVariableMetadata.UnreadablePackages)
    }
    catch {
        $candidateEnvironmentVariableMetadataReadError = [string]$_.Exception.Message
        Write-AlmCiWarning "Environment-variable definitions could not be read from candidate solution packages: $($_.Exception.Message)"
    }
    $runtimeImpactResult = Get-AnalysisRuntimeValueImpact -Connection $connection -EnvironmentVariableDefinitions $candidateEnvironmentVariableDefinitions
    $runtimeValueUnsupportedItems = [System.Collections.Generic.List[object]]::new()
    foreach ($unsupportedItem in @($runtimeImpactResult.UnsupportedItems)) {
        if ($null -ne $unsupportedItem) { $runtimeValueUnsupportedItems.Add($unsupportedItem) }
    }
    foreach ($unreadablePackage in @($candidateUnreadableEnvironmentVariablePackages)) {
        $unreadableName = [string](Get-AlmEnvironmentVariableMetadataValue -InputObject $unreadablePackage -Name @('SolutionName'))
        $unreadableFile = [string](Get-AlmEnvironmentVariableMetadataValue -InputObject $unreadablePackage -Name @('FileName'))
        $unreadableReason = [string](Get-AlmEnvironmentVariableMetadataValue -InputObject $unreadablePackage -Name @('ErrorMessage'))
        $label = if ([string]::IsNullOrWhiteSpace($unreadableName) -and [string]::IsNullOrWhiteSpace($unreadableFile)) { 'a candidate solution package' } elseif ([string]::IsNullOrWhiteSpace($unreadableName)) { "candidate solution package '$unreadableFile'" } else { "candidate solution '$unreadableName'" }
        $itemName = if ([string]::IsNullOrWhiteSpace($unreadableName)) { $unreadableFile } else { $unreadableName }
        $runtimeValueUnsupportedItems.Add([pscustomobject]@{
                Type       = 'EnvironmentVariablePackage'
                ConfigPath = "runtime.EnvironmentVariablePackage.$itemName"
                Name       = $itemName
                Reason     = "Environment-variable definitions could not be read from $label`: $unreadableReason"
            })
    }
    if (-not [string]::IsNullOrWhiteSpace($candidateEnvironmentVariableMetadataReadError)) {
        $runtimeValueUnsupportedItems.Add([pscustomobject]@{
                Type       = 'EnvironmentVariablePackage'
                ConfigPath = 'runtime.EnvironmentVariablePackages'
                Name       = ''
                Reason     = "Environment-variable definitions could not be read from candidate solution packages: $candidateEnvironmentVariableMetadataReadError"
            })
    }
    if ($runtimeValueUnsupportedItems.Count -gt @($runtimeImpactResult.UnsupportedItems).Count) {
        $runtimeValueStatus = if ($runtimeImpactResult.Status -in @('NotConfigured', 'Assessed')) { 'PartiallyAssessed' } else { [string]$runtimeImpactResult.Status }
        $runtimeImpactResult = [pscustomobject]@{
            Status           = $runtimeValueStatus
            Operations       = @($runtimeImpactResult.Operations)
            UnsupportedItems = @($runtimeValueUnsupportedItems.ToArray())
        }
    }
    $runtimeImpactResult
}
else {
    [pscustomobject]@{ Status = 'NotConfigured'; Operations = @(); UnsupportedItems = @() }
}
$unsupportedConfiguredComponents = [System.Collections.Generic.List[object]]::new()
$unsupportedConfiguredComponents.AddRange([object[]]@(
        Get-AnalysisUnsupportedConfiguredComponent -Config $candidateConfiguration -DataUnsupportedItems $dataImpact.UnsupportedItems
    ))
$unsupportedConfiguredComponents.AddRange([object[]]$configuredSettingImpact.UnsupportedItems)
$unsupportedConfiguredComponents.AddRange([object[]]$runtimeValueImpact.UnsupportedItems)
$infrastructureImpact = Get-AnalysisInfrastructureImpact -Config $candidateConfiguration -ArtifactsPath $CandidateArtifactsPath
$sharePointPnpImpact = Get-AnalysisSharePointPnpImpact -Config $candidateConfiguration -ArtifactsPath $CandidateArtifactsPath
$fabricImpact = Get-AnalysisFabricImpact -Config $candidateConfiguration -ArtifactsPath $CandidateArtifactsPath
$unsupportedConfiguredComponents.AddRange([object[]]$infrastructureImpact.UnsupportedItems)
$unsupportedConfiguredComponents.AddRange([object[]]$sharePointPnpImpact.UnsupportedItems)
$unsupportedConfiguredComponents.AddRange([object[]]$fabricImpact.UnsupportedItems)
$unsupportedConfiguredComponents.AddRange([object[]]$securityAssignmentImpact.UnsupportedItems)

$temporaryDirectory = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-analysis-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $temporaryDirectory -Force | Out-Null
try {
    if ($requiresDataverse) {
        Write-AlmCiInfo 'Comparing solution packages and the live environment...'
        $solutionImpact = Get-AnalysisSolutionImpact `
            -BaselineArtifactsPath $BaselineArtifactsPath `
            -CandidateArtifactsPath $CandidateArtifactsPath `
            -SolutionNames $solutionNames `
            -Connection $connection `
            -TemporaryDirectory $temporaryDirectory `
            -CandidateConfiguration $candidateConfiguration `
            -BaselineConfiguration $baselineConfiguration `
            -UseUnmanagedSolutions:$UseUnmanagedSolutions `
            -AvailableEntityNames $availableEntityNames `
            -EntityMetadata $entityMetadata `
            -ComponentTypeCountRows $componentTypeCountRows `
            -ComponentDefinitionRows $componentDefinitionRows
    }
    else {
        $offlineSolutionUnsupportedItems = [System.Collections.Generic.List[object]]::new()
        if ($candidateConfiguration.Contains('solutions') -and $null -ne $candidateConfiguration['solutions']) {
            foreach ($solutionEntry in @($candidateConfiguration['solutions'])) {
                if ($solutionEntry -isnot [System.Collections.IDictionary]) { continue }
                $offlineSolutionUnsupportedItems.Add([pscustomobject]@{
                        Type       = 'Solutions'
                        ConfigPath = 'solutions'
                        Name       = [string]$solutionEntry['name']
                        Status     = 'NotCompared'
                        Reason     = 'requiresDataverse is false, so Dataverse solution packages and environment drift cannot be compared.'
                    })
            }
        }
        $solutionImpact = [pscustomobject]@{
            Solutions                      = @()
            CodeApps                       = @()
            CodeAppStatus                  = 'NotConfigured'
            UnsupportedItems               = @($offlineSolutionUnsupportedItems.ToArray())
            DriftSolutions                 = @()
            ImpactSolutions                = @()
            DriftStatus                    = 'NotAssessed'
            HasUnassessedSolutionImpact    = $false
            DriftFindingCount              = 0
            DriftRiskCount                 = 0
            ImpactRiskCount                = 0
            ManifestMappings               = @()
            ComparableManifestComponentCount = 0
            IdentityCoveragePercent        = 100.0
            TargetComparedCount            = 0
            TargetComparisonCoveragePercent = 100.0
            ComponentSummaryRowCount       = 0
        }
    }
    $solutionReports = $solutionImpact.Solutions
    $codeAppImpacts = $solutionImpact.CodeApps
    $codeAppStatus = $solutionImpact.CodeAppStatus
    $unsupportedConfiguredComponents.AddRange([object[]]$solutionImpact.UnsupportedItems)
    $driftSolutionReports = $solutionImpact.DriftSolutions
    $impactSolutionReports = $solutionImpact.ImpactSolutions
    $driftStatus = if ($solutionImpact.DriftStatus -ne 'NotAssessed' -and
        $d365AppsAnalysis.Drift.Status -eq 'PartiallyAssessed') {
        'PartiallyAssessed'
    } else {
        $solutionImpact.DriftStatus
    }
    $hasUnassessedSolutionImpact = $solutionImpact.HasUnassessedSolutionImpact
    $driftFindingCount = $solutionImpact.DriftFindingCount + @($d365AppsAnalysis.Drift.Findings).Count
    $driftRiskCount = $solutionImpact.DriftRiskCount
    $impactRiskCount = $solutionImpact.ImpactRiskCount
    $allManifestComponentMappings = $solutionImpact.ManifestMappings
    $allComparableManifestComponentCount = $solutionImpact.ComparableManifestComponentCount
    $overallIdentityCoveragePercent = $solutionImpact.IdentityCoveragePercent
    $allTargetComparedCount = $solutionImpact.TargetComparedCount
    $overallTargetComparisonCoveragePercent = $solutionImpact.TargetComparisonCoveragePercent
    $allComponentSummaryRowCount = $solutionImpact.ComponentSummaryRowCount
    $siteImpact = if ($requiresDataverse) {
        Get-AnalysisConfiguredSiteImpact `
            -Config $candidateConfiguration `
            -ArtifactsPath $CandidateArtifactsPath `
            -Connection $connection `
            -EnvironmentName $EnvironmentName `
            -TemporaryDirectory $temporaryDirectory
    }
    else {
        [pscustomobject]@{ Status = 'NotConfigured'; Operations = @(); UnsupportedItems = @() }
    }
    $unsupportedConfiguredComponents.AddRange([object[]]$siteImpact.UnsupportedItems)

    $hasDeploymentImpactInput = $candidateSolutions.Count -gt 0 -or
        $dataImpact.ConfiguredEntryCount -gt 0 -or
        $candidateD365Apps.Count -gt 0 -or
        $configuredSettingImpact.Status -ne 'NotConfigured' -or
        $runtimeValueImpact.Status -ne 'NotConfigured' -or
        $infrastructureImpact.Status -ne 'NotConfigured' -or
        $sharePointPnpImpact.Status -ne 'NotConfigured' -or
        $fabricImpact.Status -ne 'NotConfigured' -or
        $hookImpact.Status -ne 'NotConfigured' -or
        ($candidateConfiguration.Contains('cmrApps') -and $null -ne $candidateConfiguration['cmrApps'] -and @($candidateConfiguration['cmrApps']).Count -gt 0)
    $impactStatus = if (-not $hasDeploymentImpactInput) {
        'NotAssessed'
    }
    elseif ($dataImpact.Status -eq 'PartiallyAssessed' -or
        $configuredSettingImpact.Status -eq 'PartiallyAssessed' -or
        $runtimeValueImpact.Status -eq 'PartiallyAssessed' -or
        $d365AppsAnalysis.DeploymentImpact.Status -eq 'PartiallyAssessed' -or
        $siteImpact.Status -eq 'PartiallyAssessed' -or
        $hookImpact.Status -ne 'NotConfigured' -or
        $infrastructureImpact.Status -eq 'PartiallyAssessed' -or
        $sharePointPnpImpact.Status -ne 'NotConfigured' -or
        $fabricImpact.Status -ne 'NotConfigured' -or
        $securityAssignmentPlan.Status -in @('PartiallyAssessed', 'NotAssessed') -or
        $unmanagedCleanupPreview.Status -eq 'PartiallyAssessed' -or
        $unsupportedConfiguredComponents.Count -gt 0 -or
        $hasUnassessedSolutionImpact) {
        'PartiallyAssessed'
    }
    else {
        'Assessed'
    }
    $report = [pscustomobject]@{
        SchemaVersion = 1
        GeneratedAtUtc = [DateTime]::UtcNow.ToString('o')
        EnvironmentName = $EnvironmentName
        ReadOnly = $true
        DeploymentPreflight = $deploymentPreflight
        Builds = [pscustomobject]@{
            Baseline = [pscustomobject]@{
                State = $resolvedBaselineState
                Id    = $BaselineBuildId
            }
            Candidate = [pscustomobject]@{
                State = 'Available'
                Id    = $CandidateBuildId
            }
        }
        Drift = [pscustomobject]@{
            Status = $driftStatus
            ConfirmedFindingCount = $driftFindingCount
            PossibleRiskCount = $driftRiskCount
            Solutions = $driftSolutionReports
            D365Apps = $d365AppsAnalysis.Drift
        }
        DeploymentImpact = [pscustomobject]@{
            Status = $impactStatus
            PossibleRiskCount = $impactRiskCount
            Solutions = $impactSolutionReports
            Data = $dataImpact
            Settings = $configuredSettingImpact
            RuntimeValues = $runtimeValueImpact
            D365Apps = $d365AppsAnalysis.DeploymentImpact
            Sites = $siteImpact
            Infrastructure = $infrastructureImpact
            SharePointPnP = $sharePointPnpImpact
            Fabric = $fabricImpact
            UnmanagedCleanup = $unmanagedCleanupPreview
            SecurityAssignments = $securityAssignmentPlan
            CodeApps = [pscustomobject]@{
                Status = $codeAppStatus
                Operations = @($codeAppImpacts)
            }
            Hooks = $hookImpact
            ComponentUpdates = @(
                foreach ($solutionReport in $solutionReports) {
                    foreach ($update in (@($solutionReport.MappedComponentUpdates) + @($solutionReport.UnassessedComponentUpdates))) {
                        [pscustomobject]@{
                            Solution    = $solutionReport.Name
                            TypeId      = $update.TypeId
                            Name        = $update.Name
                            Count       = $update.Count
                            Components  = $update.Components
                            Files       = $update.Files
                            Sources     = @('Live', 'Candidate')
                            Status      = $update.Status
                            Comparison  = $update.Comparison
                            Reason      = $update.Reason
                        }
                    }
                }
            )
        }
        ConfirmedFindingCount = @($solutionReports | ForEach-Object { $_.ConfirmedFindings }).Count
        PossibleRiskCount = @($solutionReports | ForEach-Object { $_.PossibleRisks }).Count
        UnsupportedComponentTypes = @(
            foreach ($solutionReport in $solutionReports) {
                foreach ($componentType in $solutionReport.UnsupportedComponentTypes) {
                    [pscustomobject]@{
                        Solution = $solutionReport.Name
                        TypeId   = $componentType.TypeId
                        Name     = $componentType.Name
                        Count    = $componentType.Count
                        Sources  = $componentType.Sources
                        Status   = $componentType.Status
                        Comparison = $componentType.Comparison
                        Reason   = $componentType.Reason
                    }
                }
                foreach ($componentUpdate in $solutionReport.UnassessedComponentUpdates) {
                    if ([string]::IsNullOrWhiteSpace([string]$componentUpdate.TypeId)) { continue }
                    [pscustomobject]@{
                        Solution    = $solutionReport.Name
                        TypeId      = $componentUpdate.TypeId
                        Name        = $componentUpdate.Name
                        Count       = $componentUpdate.Count
                        Sources     = @('Live', 'Candidate')
                        Status      = $componentUpdate.Status
                        Comparison  = $componentUpdate.Comparison
                        Reason      = $componentUpdate.Reason
                    }
                }
            }
        )
        UnsupportedConfiguredComponents = @($unsupportedConfiguredComponents.ToArray())
        ComponentTypeCatalog = @(
            $script:analysisComponentTypeCatalog.Values |
                Sort-Object { [int]$_.TypeId }
        )
        ComponentTypeCoverage = [pscustomobject]@{
            KnownTypeCount = @($script:analysisComponentTypeCatalog.Values | Where-Object KnownToDataverse).Count
            ObservedTypeCount = $script:analysisComponentTypeCatalog.Count
            CountSummaryRows = $componentTypeCountRows.Count
            DefinitionRows = $componentDefinitionRows.Count
            InstanceSummaryRows = $allComponentSummaryRowCount
            ManifestRootComponentCount = $allManifestComponentMappings.Count
            IdentityComparableCount = $allComparableManifestComponentCount
            MissingIdentityCount = $allManifestComponentMappings.Count - $allComparableManifestComponentCount
            IdentityCoveragePercent = $overallIdentityCoveragePercent
            TargetComparedCount = $allTargetComparedCount
            TargetUncomparedCount = $allManifestComponentMappings.Count - $allTargetComparedCount
            TargetComparisonCoveragePercent = $overallTargetComparisonCoveragePercent
            IdentityRule = 'Package identities use type plus object ID, or type plus schema name when the ID is absent. Managed live comparison requires object IDs. Components lacking both identities are listed as unassessed.'
        }
        ComponentMappings = @(
            foreach ($solutionReport in $solutionReports) {
                foreach ($mapping in $solutionReport.ComponentMappings) {
                    [pscustomobject]@{
                        Solution             = $solutionReport.Name
                        Source               = $mapping.Source
                        TypeId               = $mapping.TypeId
                        TypeName             = $mapping.TypeName
                        ComponentName        = $mapping.ComponentName
                        RecordUrl             = $mapping.RecordUrl
                        DataverseTable       = $mapping.DataverseTable
                        PrimaryNameAttribute = $mapping.PrimaryNameAttribute
                        PrimaryIdAttribute   = $mapping.PrimaryIdAttribute
                        MappingSource        = $mapping.MappingSource
                        MappingStatus        = $mapping.MappingStatus
                        IdentityStatus       = $mapping.IdentityStatus
                        TargetComparisonStatus = $mapping.TargetComparisonStatus
                    }
                }
            }
        )
        Solutions = @($solutionReports)
    }

    Write-AlmCiInfo 'Writing environment analysis reports...'
    $reportFullPath = [System.IO.Path]::GetFullPath($ReportPath)
    $reportDirectory = Split-Path -Parent $reportFullPath
    if (-not [string]::IsNullOrWhiteSpace($reportDirectory) -and -not (Test-Path -LiteralPath $reportDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $reportDirectory -Force | Out-Null
    }
    $json = ConvertTo-Json -InputObject $report -Depth 12
    [System.IO.File]::WriteAllText($reportFullPath, $json, [System.Text.UTF8Encoding]::new($false))
    $summaryFullPath = [System.IO.Path]::ChangeExtension($reportFullPath, '.md')
    $summary = Get-AnalysisMarkdownSummary -Report $report
    [System.IO.File]::WriteAllText($summaryFullPath, $summary, [System.Text.UTF8Encoding]::new($false))

    Write-Information "Environment analysis completed for '$EnvironmentName'." -InformationAction Continue
    Write-Information "Confirmed findings: $($report.ConfirmedFindingCount)" -InformationAction Continue
    Write-Information "Possible risks: $($report.PossibleRiskCount)" -InformationAction Continue
    Write-Information "JSON report: $reportFullPath" -InformationAction Continue
    Write-Information "Markdown job summary: $summaryFullPath" -InformationAction Continue
}
finally {
    if (Test-Path -LiteralPath $temporaryDirectory -PathType Container) {
        Remove-Item -LiteralPath $temporaryDirectory -Recurse -Force
    }
}
