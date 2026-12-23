<#
.SYNOPSIS
    Deploy Dataverse solutions and configured CMR apps.
.DESCRIPTION
    This script deploys the Dataverse solutions and configured CMR app build outputs found
    in the specified artifacts path to the connected environment. It supports both
    managed and unmanaged solutions based on the provided parameter.

    It also sets connection references and environment variables based on environment
    variables prefixed with "DataverseConnRef_" and "DataverseEnvVar_" respectively.
    Connection-reference values may also be supplied as a JSON object in
    DATAVERSE_CONNECTION_REFS (or its legacy DATAVERSE_CONN_REFS alias); JSON values
    override same-named DataverseConnRef_* variables.

    Configured organization-table, OrgDbOrgSettings, and Power Platform environment
    settings are applied before the preDeploy hook and again after the postDeploy
    hook when post-deployment maps are configured. Power Platform API settings use
    the authenticated Azure identity and require tenant-scoped Power Platform RBAC.
    Configured d365Apps minimum versions are checked before deployment changes; missing
    or older apps are installed or upgraded before settings, hooks, infrastructure,
    and solutions. Package installation is irreversible.

    Declarative data entries from alm-config.psd1 are upserted in configured order
    after customizations are published, then deletion markers are processed in
    reverse order; the postDeploy hook runs afterward. A data folder missing from
    the artifact is skipped.

    Configured Power BI and Fabric workspaces are validated before deployment
    changes begin, then deployed with the pinned Fabric CLI after data, SharePoint,
    Power Pages and CMR deployment and before the postDeploy hook. Workspace target
    GUIDs come from provider environment variables, and ALM_ENVIRONMENT_NAME selects
    parameter.yml values. Deployment publishes item definitions, not data, and is not
    transactional across workspaces.

    Declarative securityAssignments run after the postDeploy hook and before
    post-deployment settings. Rules for one principal run sequentially in
    configuration order; distinct principals can run in parallel. Environments
    matching securityAssignments.excludeEnvironments are skipped without resolving
    or writing anything.

    Hooks defined in alm-config.psd1 are invoked at various stages of the deployment
    process to allow for custom pre- and post-deployment actions.
.PARAMETER ArtifactsPath
    The path to the artifacts containing the solutions to deploy.
    When unmanaged solutions are imported, stale components are planned before
    staging, then cleaned after imports and dataMigrations. Remove (default) only
    unlinks solution membership; Delete also executes a resolved live record or
    metadata primitive for unshared, unblocked components. Components shared with
    another solution are never deleted. Outcomes are verified after execution and
    written to unmanaged-cleanup-report.json in the artifact; failed operations or
    verification fail the run after the report is saved.
.PARAMETER UseUnmanagedSolutions
    Forces unmanaged packages for every solution, overriding per-solution preferences.
.PARAMETER Operation
    Selects the deployment operation context for assurance receipts and verification
    hooks: DEPLOY (default), IMPORT or BUILD_VALIDATION. Backup checkpoints run only
    for DEPLOY; IMPORT and BUILD validation callers force unmanaged packages with
    UseUnmanagedSolutions as appropriate.
.NOTES
    Requires installed dependencies and a default Dataverse connection. Reads
    alm-config.psd1 from the artifacts root. Solutions must be listed in dependency
    order. Stages packages, runs migrations, applies managed upgrades in reverse
    order, then assigns/activates processes and publishes all customizations.
    When d365Apps is configured, the identity needs Power Platform
    EnvironmentManagement.Environments.Read, AppManagement.ApplicationPackages.Read,
    and AppManagement.ApplicationPackages.Install access, plus permission to
    administer apps in the target environment.
    Service-account UPN comes from the configured environment-variable key (default
    DataverseServiceAccountUpn); missing or syntactically invalid UPNs and malformed
    runtime-value maps fail before any solution staging or upgrade, even when full
    deployment preflight is disabled. Target user lookup and process activation
    happen after staging unless full preflight is enabled. Deployment is not
    transactional and does not roll back earlier side effects.
    Code apps are patched into existing solution components by default before imports.
    Setting codeAppPublishMethod to 'pac' retains the PAC push path and its Power
    Platform API RBAC requirements.
    Power Pages code sites (solution codeSites) and classicPowerPagesSites are uploaded
    with PAC after customizations are published. A classic site uses the deployment
    profile that deploymentProfiles maps to ALM_ENVIRONMENT_NAME (then '*', then a
    profile named after the lower-cased environment). The artifact holds no
    environment manifest, so PAC uploads everything and applies .portalconfig/manifest.yml
    deletions to the target. Deployment-time inputs: DATAVERSE_URL (set by connect.ps1)
    and the optional ALM_ENVIRONMENT_NAME.

    CMR artifact deployment provisions a no-repository app and target-environment
    Dataverse SSO connections; the target environment must allow external artifact
    deployment. Source deployment uses a platform-managed Git app and requires Git
    push access instead.
.EXAMPLE
    .\pipelines\scripts\deploy.ps1 -ArtifactsPath .\artifacts
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$ArtifactsPath,

    # This switch indicates whether to deploy unmanaged solutions.
    # Used for the IMPORT scenario.
    [switch]$UseUnmanagedSolutions,

    [Parameter()]
    [ValidateSet('DEPLOY', 'IMPORT', 'BUILD_VALIDATION')]
    [string]$Operation = 'DEPLOY'
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'unmanaged-cleanup.ps1')
. (Join-Path $PSScriptRoot 'd365-apps.ps1')
. (Join-Path $PSScriptRoot 'deployment-assurance.ps1')
. (Join-Path $PSScriptRoot 'deployment-preflight.ps1')
. (Join-Path $PSScriptRoot 'deployment-verification.ps1')
. (Join-Path $PSScriptRoot 'cmr-apps.ps1')
. (Join-Path $PSScriptRoot 'fabric.ps1')
. (Join-Path $PSScriptRoot 'security-assignments.ps1')
. (Join-Path $PSScriptRoot 'playwright-tests.ps1')
. (Join-Path $PSScriptRoot 'solution-workarounds.ps1')

$insidePackageDeployer = $false
if (-not [string]::IsNullOrWhiteSpace($env:ALM4DATAVERSE_IN_PACKAGE_DEPLOY)) {
    $insidePackageDeployer = @('1', 'true', 'yes', 'on') -contains $env:ALM4DATAVERSE_IN_PACKAGE_DEPLOY.Trim().ToLowerInvariant()
}
if ($insidePackageDeployer -and
    [string]::IsNullOrWhiteSpace([string]$env:ALM_ENVIRONMENT_NAME) -and
    -not [string]::IsNullOrWhiteSpace([string]$env:DATAVERSE_URL)) {
    try {
        $env:ALM_ENVIRONMENT_NAME = ([System.Uri][string]$env:DATAVERSE_URL).Host
    }
    catch {
        # A malformed URL is reported by the connection and deployment validation.
        Write-AlmCiDebug "Could not derive a target name from DATAVERSE_URL: $($_.Exception.Message)"
    }
}

$deploymentTargetLabel = if (-not [string]::IsNullOrWhiteSpace([string]$env:ALM_ENVIRONMENT_NAME)) { [string]$env:ALM_ENVIRONMENT_NAME } elseif (-not [string]::IsNullOrWhiteSpace([string]$env:DATAVERSE_URL)) { [string]$env:DATAVERSE_URL } else { 'the connected environment' }
Write-AlmCiSection "Deploying to $deploymentTargetLabel"

# Read solution configuration
# Simplified logic: alm-config.psd1 should be in the artifacts root
$solutionsConfig = Get-AlmConfig -BaseDirectory $ArtifactsPath
$workaroundSettings = Get-AlmWorkaroundSetting -Config $solutionsConfig
$packageDeployerEnabled = Get-AlmUsePackageDeployer -Config $solutionsConfig
$configuredSolutions = if ($solutionsConfig.Contains('solutions') -and $null -ne $solutionsConfig.solutions) { @($solutionsConfig.solutions) } else { @() }
$hasUnmanagedSolution = @($configuredSolutions | Where-Object {
        $_ -is [System.Collections.IDictionary] -and $_.Contains('deployUnmanaged') -and $_.deployUnmanaged -eq $true
    }).Count -gt 0
$packagePath = Join-Path $ArtifactsPath 'ALM4Dataverse.PackageDeployer.pdpkg.zip'
$usePackageDeployment = $packageDeployerEnabled -and
    -not $UseUnmanagedSolutions -and
    -not $hasUnmanagedSolution -and
    -not $insidePackageDeployer
$assuranceContext = New-AlmDeploymentAssuranceContext -ArtifactsPath $ArtifactsPath -Config $solutionsConfig -Operation $Operation
$assuranceContext['UseUnmanagedSolutions'] = [bool]$UseUnmanagedSolutions
$startTargetMutation = {
    # Mark conservatively once mutation work begins: hooks and service calls can
    # partially change the target before they throw. Pre-mutation validation runs
    # before this callback so it can still record changesApplied as false.
    $assuranceContext.ChangesApplied = $true
    $mutationStage = @($assuranceContext.Stages | Where-Object { $_.Name -eq 'Mutate target' } | Select-Object -Last 1)
    if ($mutationStage.Count -eq 0) {
        Set-AlmDeploymentStage -Context $assuranceContext -Name 'Mutate target' -Status 'Running'
    }
}
$powerPlatformEnvironmentContext = @{}

function Invoke-DeploymentHookPhase {
    <#
    .SYNOPSIS
        Invokes one optional deployment hook stage as the start of its plan phase.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$HookType,
        [hashtable]$AdditionalContext = @{}
    )

    $hookEntries = @(Get-AlmHookEntries -Config $solutionsConfig -HookType $HookType)
    if ($hookEntries.Count -eq 0) { return }
    & $startTargetMutation
    Invoke-Hook -HookType $HookType -BaseDirectory $ArtifactsPath -Config $solutionsConfig -AdditionalContext $AdditionalContext
}

function Initialize-DeploymentDataDeleteState {
    <#
    .SYNOPSIS
        Collects normalized data entries in plan order for the one global deletion pass.
    .DESCRIPTION
        Upserts run at each data batch's resolved plan position, so deletion cannot run
        with a batch: a parent marker could otherwise run before a dependent child in
        another batch or phase was upserted. This state keeps every data entry in plan
        order and records the phase holding the last one. Each entry keeps the
        planner's resolved data dependencies so the existing reverse scheduler orders
        deletion markers across the whole plan. Data is blocked when requiresDataverse
        is false, so that branch initializes empty state instead.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]$Plan,
        [Parameter(Mandatory)][System.Collections.IDictionary]$PlanObjectById
    )

    $entries = [System.Collections.Generic.List[object]]::new()
    $lastPhase = ''
    foreach ($phase in @($Plan.ItemsByPhase.Keys)) {
        foreach ($node in @($Plan.ItemsByPhase[$phase])) {
            if ($node.Kind -ne 'data') { continue }
            $entry = $PlanObjectById[$node.Id]
            if ($null -eq $entry) {
                throw "Resolved deployment plan item '$($node.Id)' has no matching normalized data entry."
            }
            $dataDependencies = @($node.ResolvedDependsOn | Where-Object { $_ -match '^(?i)data:' } | ForEach-Object { $_ -replace '^(?i)data:', '' })
            $entry.DependsOn = @($dataDependencies)
            $entries.Add($entry)
            $lastPhase = [string]$phase
        }
    }
    return @{
        Entries   = @($entries.ToArray())
        LastPhase = $lastPhase
        Completed = $false
    }
}

function Invoke-DeploymentDataDeletion {
    <#
    .SYNOPSIS
        Runs the single configuration-data deletion pass for a deployment plan.
    .DESCRIPTION
        Requires every planned data upsert to have completed. Entries are passed in
        plan order so the existing reverse-dependency scheduler processes deletion
        markers in global reverse resolved-dependency order. A failure propagates and
        fails the deployment after its timing entry records the failure.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$State)

    $entries = @($State.Entries)
    if ($entries.Count -eq 0) { return }
    & $startTargetMutation
    $additionalContext = @{
        ArtifactsPath         = $ArtifactsPath
        UseUnmanagedSolutions = $UseUnmanagedSolutions
    }
    $dataDeleteTiming = Start-AlmCiTimingPhase -Name 'Process configuration data deletions' -Category 'Deployment' -Path $timingPath -Scope $timingScope
    try {
        Invoke-AlmDataDeploy -Config $solutionsConfig -BaseDirectory $ArtifactsPath -AdditionalContext $additionalContext -Entries $entries -Operation Delete
    }
    finally {
        $dataDeleteSucceeded = $?
        Stop-AlmCiTimingPhase -Timer $dataDeleteTiming -Status $(if ($dataDeleteSucceeded) { 'Succeeded' } else { 'Failed' })
    }
}

function Invoke-DeploymentPlanItem {
    <#
    .SYNOPSIS
        Runs resolved deployment plan items assigned to one phase.
    .DESCRIPTION
        Executes items in planner order. Consecutive data items run as one upsert batch
        so dataJobs.maxParallel still applies while cross-kind dependencies keep their
        resolved order. One deletion pass runs after the last data item in the whole
        plan, before leaving the phase that contains it.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Runs all configured items assigned to one deployment phase.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Phase)

    $nodes = @($deploymentPlan.ItemsByPhase[$Phase])
    if ($nodes.Count -eq 0) { return }
    & $startTargetMutation
    $additionalContext = @{
        ArtifactsPath = $ArtifactsPath
        UseUnmanagedSolutions = $UseUnmanagedSolutions
    }
    $nodeIndex = 0
    while ($nodeIndex -lt $nodes.Count) {
        $node = $nodes[$nodeIndex]
        if ($node.Kind -eq 'data') {
            $dataBatch = [System.Collections.Generic.List[object]]::new()
            while ($nodeIndex -lt $nodes.Count -and $nodes[$nodeIndex].Kind -eq 'data') {
                $dataNode = $nodes[$nodeIndex]
                $entry = $planObjectById[$dataNode.Id]
                if ($null -eq $entry) {
                    throw "Resolved deployment plan item '$($dataNode.Id)' has no matching normalized data entry."
                }
                $dataBatch.Add($entry)
                $nodeIndex++
            }
            if ($dataBatch.Count -gt 0) {
                $dataDeployTiming = Start-AlmCiTimingPhase -Name 'Deploy configuration data' -Category 'Deployment' -Path $timingPath -Scope $timingScope
                try {
                    Invoke-AlmDataDeploy -Config $solutionsConfig -BaseDirectory $ArtifactsPath -AdditionalContext $additionalContext -Entries @($dataBatch.ToArray()) -Operation Upsert
                }
                finally {
                    $dataDeploySucceeded = $?
                    Stop-AlmCiTimingPhase -Timer $dataDeployTiming -Status $(if ($dataDeploySucceeded) { 'Succeeded' } else { 'Failed' })
                }
            }
            continue
        }
        switch ($node.Kind) {
            'module' {
                $module = $planObjectById[$node.Id]
                if ($null -eq $module) {
                    throw "Resolved deployment plan item '$($node.Id)' has no matching infrastructure module."
                }
                $itemTiming = Start-AlmCiTimingPhase -Name 'Deploy infrastructure modules' -Category 'Deployment' -Path $timingPath -Scope $timingScope
                try {
                    Write-AlmCiSection "Deploying infrastructure module: $($module.Source)"
                    Invoke-AlmInfrastructureModule -Modules @($module) -BaseDirectory $ArtifactsPath
                }
                finally {
                    $itemSucceeded = $?
                    Stop-AlmCiTimingPhase -Timer $itemTiming -Status $(if ($itemSucceeded) { 'Succeeded' } else { 'Failed' })
                }
            }
            'sharepoint' {
                $set = $planObjectById[$node.Id]
                if ($null -eq $set) {
                    throw "Resolved deployment plan item '$($node.Id)' has no matching SharePoint PnP set."
                }
                $itemTiming = Start-AlmCiTimingPhase -Name 'Deploy SharePoint PnP templates' -Category 'Deployment' -Path $timingPath -Scope $timingScope
                try {
                    Invoke-AlmSharePointPnpDeploy -Sets @($set) -BaseDirectory $ArtifactsPath
                }
                finally {
                    $itemSucceeded = $?
                    Stop-AlmCiTimingPhase -Timer $itemTiming -Status $(if ($itemSucceeded) { 'Succeeded' } else { 'Failed' })
                }
            }
            'codeSite' {
                $codeSitePath = $planObjectById[$node.Id]
                if ([string]::IsNullOrWhiteSpace([string]$codeSitePath)) {
                    throw "Resolved deployment plan item '$($node.Id)' has no matching Power Pages code site."
                }
                $relativeCodeSitePath = [System.IO.Path]::GetRelativePath([System.IO.Path]::GetFullPath($ArtifactsPath), [System.IO.Path]::GetFullPath($codeSitePath))
                $itemTiming = Start-AlmCiTimingPhase -Name "Upload Power Pages code site: $relativeCodeSitePath" -Category 'Power Pages' -Detail 'pac pages upload-code-site' -Path $timingPath -Scope $timingScope
                Start-AlmCiGroup "Uploading Power Pages code site from '$codeSitePath'"
                try {
                    Publish-CodeSite -CodeSitePath $codeSitePath
                }
                finally {
                    $itemSucceeded = $?
                    Stop-AlmCiGroup
                    Stop-AlmCiTimingPhase -Timer $itemTiming -Status $(if ($itemSucceeded) { 'Succeeded' } else { 'Failed' })
                }
            }
            'classicSite' {
                $classicPlan = $planObjectById[$node.Id]
                if ($null -eq $classicPlan) {
                    throw "Resolved deployment plan item '$($node.Id)' has no matching classic Power Pages site."
                }
                $profileText = if ($classicPlan.ProfileName) { "deployment profile '$($classicPlan.ProfileName)'" } else { 'the PAC default deployment profile' }
                $itemTiming = Start-AlmCiTimingPhase -Name "Upload classic Power Pages site: $($classicPlan.Site.Name)" -Category 'Power Pages' -Detail "pac pages upload ($profileText)" -Path $timingPath -Scope $timingScope
                Start-AlmCiGroup "Uploading classic Power Pages site '$($classicPlan.Site.Name)'"
                try {
                    Write-Host "Using $profileText. Records listed in .portalconfig/manifest.yml are deleted from this environment."
                    Publish-ClassicPowerPagesSite -Site $classicPlan.Site -SiteRoot $classicPlan.SiteRoot -EnvironmentUrl $env:DATAVERSE_URL -ProfileName $classicPlan.ProfileName
                }
                finally {
                    $itemSucceeded = $?
                    Stop-AlmCiGroup
                    Stop-AlmCiTimingPhase -Timer $itemTiming -Status $(if ($itemSucceeded) { 'Succeeded' } else { 'Failed' })
                }
            }
            'cmrApp' {
                $itemTiming = Start-AlmCiTimingPhase -Name 'Deploy CMR apps' -Category 'Deployment' -Path $timingPath -Scope $timingScope
                try {
                    $environmentContext = if ($null -ne $powerPlatformEnvironmentContext) { $powerPlatformEnvironmentContext } else { @{} }
                    Deploy-CmrApp -Config $solutionsConfig -ArtifactsPath $ArtifactsPath -EnvironmentContext $environmentContext -AppKeys @([string]$node.Metadata)
                }
                finally {
                    $itemSucceeded = $?
                    Stop-AlmCiTimingPhase -Timer $itemTiming -Status $(if ($itemSucceeded) { 'Succeeded' } else { 'Failed' })
                }
            }
        }
        $nodeIndex++
    }
    if (-not $deploymentDataDeleteState.Completed -and $deploymentDataDeleteState.LastPhase -eq $Phase) {
        # Mark completed before running so a failed deletion pass cannot be retried
        # and the deployment fails once, as it did when deletes ran inside the batch.
        $deploymentDataDeleteState.Completed = $true
        Invoke-DeploymentDataDeletion -State $deploymentDataDeleteState
    }
}

$timingPath = Get-AlmCiTimingPath -DefaultPath (Join-Path $ArtifactsPath 'deployment-timings.json')
$timingScope = if (-not [string]::IsNullOrWhiteSpace($env:ALM_TIMING_SCOPE)) { [string]$env:ALM_TIMING_SCOPE } else { "Deploy ($Operation)" }
$deploymentTiming = Start-AlmCiTimingPhase -Name 'Deployment' -Category 'Deployment' -Path $timingPath -Scope $timingScope
$deploymentStatus = 'Succeeded'
try {
# Repositories with requiresDataverse false deploy configured Dataverse-independent apps without requiring a Dataverse
# connection or any Dataverse-dependent settings.
if (Assert-AlmDataverseIndependentConfiguration -Config $solutionsConfig -Operation 'DEPLOY') {
    $sharePointPnpSets = @(Get-AlmSharePointPnpConfiguration -Config $solutionsConfig -BaseDirectory $ArtifactsPath -RequireSiteUrls -RequirePaths -RequireTemplates)
    if ($sharePointPnpSets.Count -gt 0) {
        Assert-AlmSharePointPnpPrerequisite
        $null = Resolve-AlmSharePointPnpAuthenticationContext
    }
    $fabricWorkspaces = @(Get-AlmFabricConfiguration -Config $solutionsConfig -BaseDirectory $ArtifactsPath -RequirePaths -RequireWorkspaceIds -RequireParameterFiles)
    if ($fabricWorkspaces.Count -gt 0) {
        $null = Assert-AlmFabricPrerequisite
        if ([string]::IsNullOrWhiteSpace([string]$env:ALM_ENVIRONMENT_NAME)) {
            throw 'ALM_ENVIRONMENT_NAME is required to deploy Fabric workspaces so parameter.yml and fabric-cicd can select the target environment.'
        }
        Assert-AlmFabricParameterEnvironmentVariables -Workspaces $fabricWorkspaces -EnvironmentName ([string]$env:ALM_ENVIRONMENT_NAME)
    }
    Assert-CmrAppUniqueTargetDisplayNames -Config $solutionsConfig -ArtifactsPath $ArtifactsPath
    $null = @(Get-AlmDataEntry -Config $solutionsConfig)
    $deploymentPlan = Assert-AlmDeploymentPlan -Config $solutionsConfig
    $independentPreflight = Invoke-AlmDeploymentPreflight -Context $assuranceContext -Config $solutionsConfig -ArtifactsPath $ArtifactsPath -Solutions @() -EnvironmentContext @{}
    foreach ($finding in @($independentPreflight.Findings | Where-Object Status -ne 'Passed')) {
        Write-Host (Get-AlmDeploymentFindingLine -Finding $finding)
    }
    if (@($independentPreflight.Findings | Where-Object Status -eq 'Blocked').Count -gt 0) {
        $assuranceContext.Outcome = 'failed_preflight'
        $assuranceContext.ErrorMessage = 'Deployment preflight failed before changes were applied.'
        $null = Write-AlmDeploymentReceipt -Context $assuranceContext
        Assert-AlmDeploymentFinding -Findings $independentPreflight.Findings -Phase 'Preflight' -EnvironmentName $assuranceContext.TargetEnvironment.Name -ReceiptPath $assuranceContext.ReceiptPath
    }
    $independentBackup = Invoke-AlmDeploymentBackup -Context $assuranceContext -Config $solutionsConfig
    if ($independentBackup.Status -eq 'Blocked') {
        $assuranceContext.Backup = [ordered]@{ Status = 'Blocked'; Reference = ''; CreatedAt = ''; BackupUrl = ''; Findings = @($independentBackup.Finding) }
        $assuranceContext.Outcome = 'failed_preflight'
        $assuranceContext.ErrorMessage = 'Backup checkpoint failed before changes were applied.'
        $null = Write-AlmDeploymentReceipt -Context $assuranceContext
        Assert-AlmDeploymentFinding -Findings @($independentBackup.Finding) -Phase 'Backup' -EnvironmentName $assuranceContext.TargetEnvironment.Name -ReceiptPath $assuranceContext.ReceiptPath
    }
    if ($independentBackup.Status -eq 'Succeeded') {
        $assuranceContext.Backup = [ordered]@{ Status = 'Succeeded'; Reference = $independentBackup.Reference; CreatedAt = $independentBackup.CreatedAt; BackupUrl = $independentBackup.BackupUrl; Findings = @($independentBackup.Finding) }
    }
    $planObjectById = @{}
    foreach ($set in @($sharePointPnpSets)) { $planObjectById["sharepoint:$($set.Name)"] = $set }
    # Declarative data is blocked in this branch, so no deletion pass is scheduled.
    $deploymentDataDeleteState = @{ Entries = @(); LastPhase = ''; Completed = $false }
    $deploymentHookContext = @{
        ArtifactsPath = $ArtifactsPath
        UseUnmanagedSolutions = $UseUnmanagedSolutions
    }
    Invoke-DeploymentHookPhase -HookType 'preDeploy' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'preDeploy'
    Invoke-DeploymentHookPhase -HookType 'preImport' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'preImport'
    Invoke-DeploymentHookPhase -HookType 'postImport' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'postImport'
    Invoke-DeploymentHookPhase -HookType 'dataMigrations' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'dataMigrations'
    Invoke-DeploymentHookPhase -HookType 'afterUpgrade' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'afterUpgrade'
    Invoke-DeploymentHookPhase -HookType 'afterActivation' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'afterActivation'
    Invoke-DeploymentHookPhase -HookType 'afterPublish' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'afterPublish'
    Invoke-DeploymentHookPhase -HookType 'beforeData' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'beforeData'
    Invoke-DeploymentHookPhase -HookType 'afterData' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'afterData'
    Invoke-DeploymentHookPhase -HookType 'afterSharePoint' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'afterSharePoint'
    Invoke-DeploymentPlanItem -Phase 'afterCmrApps'
    if ($fabricWorkspaces.Count -gt 0) {
        & $startTargetMutation
        Invoke-AlmFabricDeploy -Config $solutionsConfig -BaseDirectory $ArtifactsPath
    }
    Invoke-DeploymentHookPhase -HookType 'postDeploy' -AdditionalContext $deploymentHookContext
    Invoke-DeploymentPlanItem -Phase 'postDeploy'
    Invoke-DeploymentPlanItem -Phase 'postDeploySettings'
    $mutationStage = @($assuranceContext.Stages | Where-Object { $_.Name -eq 'Mutate target' } | Select-Object -Last 1)
    if ($mutationStage.Count -gt 0) {
        Set-AlmDeploymentStage -Context $assuranceContext -Name 'Mutate target' -Status 'Succeeded'
    }
    $independentVerification = @(Invoke-AlmDeploymentVerification -Context $assuranceContext -Config $solutionsConfig -ArtifactsPath $ArtifactsPath -Solutions @() -ServiceAccountUsers $independentPreflight.ServiceAccountUsers -ConnectionReferences $independentPreflight.ConnectionReferences -EnvironmentVariables $independentPreflight.EnvironmentVariables -EnvironmentVariableDefinitions $independentPreflight.EnvironmentVariableDefinitions)
    foreach ($finding in @($independentVerification | Where-Object Status -ne 'Passed')) {
        Write-Host (Get-AlmDeploymentFindingLine -Finding $finding)
    }
    if (@($independentVerification | Where-Object Status -eq 'Blocked').Count -gt 0) {
        $assuranceContext.Outcome = 'verification_failed'
        $assuranceContext.ErrorMessage = 'Changes were applied but post-deployment verification failed.'
        $null = Write-AlmDeploymentReceipt -Context $assuranceContext
        Assert-AlmDeploymentFinding -Findings $independentVerification -Phase 'Verification' -EnvironmentName $assuranceContext.TargetEnvironment.Name -ReceiptPath $assuranceContext.ReceiptPath
    }
    $assuranceContext.Outcome = 'succeeded'
    $null = Write-AlmDeploymentReceipt -Context $assuranceContext
    Write-AlmCiSection "Deployment completed successfully."
    return
}

if ($usePackageDeployment) {
    if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) {
        throw "Package Deployer deployment is enabled (usePackageDeployer = `$true), but package '$packagePath' was not found in build artifacts. Ensure build.ps1 generated it before deployment."
    }

    $pac = Get-Command pac -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $pac) {
        throw 'Power Apps CLI (pac) was not found on PATH.'
    }

    $targetEnvironment = [string]$env:DATAVERSE_URL
    if ([string]::IsNullOrWhiteSpace($targetEnvironment)) {
        throw 'DATAVERSE_URL is required for package deployment. pac package deploy needs an explicit --environment value instead of relying on profile defaults.'
    }
    $targetEnvironment = $targetEnvironment.Trim()

    $settingsEntries = [System.Collections.Generic.List[string]]::new()
    $seenSettingNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($Operation -in @('DEPLOY', 'BUILD_VALIDATION')) {
        $settingsEntries.Add("ALM4DATAVERSE_PACKAGE_OPERATION=$Operation")
        $null = $seenSettingNames.Add('ALM4DATAVERSE_PACKAGE_OPERATION')
    }
    foreach ($environmentVariable in @(Get-ChildItem Env:)) {
        if ($environmentVariable.Name -like 'DataverseConnRef_*' -or $environmentVariable.Name -like 'DataverseEnvVar_*') {
            if (-not [string]::IsNullOrWhiteSpace([string]$environmentVariable.Value) -and $seenSettingNames.Add([string]$environmentVariable.Name)) {
                $settingsEntries.Add("$($environmentVariable.Name)=$($environmentVariable.Value)")
            }
        }
    }

    $serviceAccountKeys = [System.Collections.Generic.List[string]]::new()
    $null = $seenSettingNames.Add('DataverseServiceAccountUpn')
    $serviceAccountKeys.Add('DataverseServiceAccountUpn')
    foreach ($solutionConfig in $configuredSolutions) {
        if ($solutionConfig -is [System.Collections.IDictionary] -and $solutionConfig.Contains('serviceAccountUpnConfigKey') -and -not [string]::IsNullOrWhiteSpace([string]$solutionConfig.serviceAccountUpnConfigKey)) {
            $configuredKey = [string]$solutionConfig.serviceAccountUpnConfigKey
            if ($seenSettingNames.Add($configuredKey)) {
                $serviceAccountKeys.Add($configuredKey)
            }
        }
    }
    foreach ($serviceAccountKey in $serviceAccountKeys) {
        # Deployment reads the upper-cased environment variable name on every platform;
        # the runtime setting keeps the configuration key spelling used by the package.
        $serviceAccountValue = [System.Environment]::GetEnvironmentVariable($serviceAccountKey.ToUpperInvariant())
        if (-not [string]::IsNullOrWhiteSpace($serviceAccountValue)) {
            $settingsEntries.Add("$serviceAccountKey=$serviceAccountValue")
        }
    }

    $pacArguments = @('package', 'deploy', '--package', $packagePath, '--environment', $targetEnvironment, '--logConsole')
    if ($settingsEntries.Count -gt 0) {
        $pacArguments += @('--settings', ($settingsEntries -join '|'))
    }

    Write-AlmCiSection "Deploying via Package Deployer package: $packagePath"
    Write-AlmCiDebug "Package deploy environment: $targetEnvironment"
    $savedOuterArtifactsPath = $env:ALM4DATAVERSE_OUTER_ARTIFACTS_PATH
    $env:ALM4DATAVERSE_OUTER_ARTIFACTS_PATH = [System.IO.Path]::GetFullPath($ArtifactsPath)
    try {
        $packageDeployOutput = @(& $pac.Source @pacArguments 2>&1)
        $packageDeployExitCode = $LASTEXITCODE
    }
    finally {
        if ($null -eq $savedOuterArtifactsPath) {
            Remove-Item Env:ALM4DATAVERSE_OUTER_ARTIFACTS_PATH -ErrorAction SilentlyContinue
        }
        else {
            $env:ALM4DATAVERSE_OUTER_ARTIFACTS_PATH = $savedOuterArtifactsPath
        }
    }
    foreach ($line in $packageDeployOutput) {
        Write-Host ([string]$line)
    }
    $packageDeployText = ($packageDeployOutput | ForEach-Object { [string]$_ }) -join "`n"
    if ($packageDeployExitCode -ne 0) {
        throw "pac package deploy failed with exit code $packageDeployExitCode`n$packageDeployText"
    }
    if ($packageDeployText -match '(?im)^\s*error\s*:') {
        throw "pac package deploy reported an error in output despite zero exit code.`n$packageDeployText"
    }

    Write-AlmCiSection "Deployment completed successfully via Package Deployer package."
    return
}

if ($packageDeployerEnabled -and ($UseUnmanagedSolutions -or $hasUnmanagedSolution)) {
    Write-Host '##[section]Package Deployer deployment is enabled, but unmanaged deployment was requested. Falling back to script-based deployment.'
}
if ($packageDeployerEnabled -and $insidePackageDeployer) {
    Write-AlmCiDebug 'Detected in-package deployment context. Running script-based deployment steps inside the Package Deployer package.'
}

$configValidationTiming = Start-AlmCiTimingPhase -Name 'Resolve deployment configuration and Power Pages' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
# Validate declarative data and security assignments before staging or importing
# any solution. Security rules are resolved later, after data and the postDeploy
# hook can create the teams and users they reference.
$null = @(Get-AlmDataEntry -Config $solutionsConfig)
$deploymentPlan = Assert-AlmDeploymentPlan -Config $solutionsConfig
$securityAssignmentConfiguration = Get-AlmSecurityAssignmentConfiguration -Config $solutionsConfig
$d365Apps = @(Get-AlmD365AppConfiguration -Config $solutionsConfig -RequireMinimumVersion)
$sharePointPnpSets = @(Get-AlmSharePointPnpConfiguration -Config $solutionsConfig -BaseDirectory $ArtifactsPath -RequireSiteUrls -RequirePaths -RequireTemplates)
if ($sharePointPnpSets.Count -gt 0) {
    Assert-AlmSharePointPnpPrerequisite
    $null = Resolve-AlmSharePointPnpAuthenticationContext
}
$fabricWorkspaces = @(Get-AlmFabricConfiguration -Config $solutionsConfig -BaseDirectory $ArtifactsPath -RequirePaths -RequireWorkspaceIds -RequireParameterFiles)
if ($fabricWorkspaces.Count -gt 0) {
    $null = Assert-AlmFabricPrerequisite
    if ([string]::IsNullOrWhiteSpace([string]$env:ALM_ENVIRONMENT_NAME)) {
        throw 'ALM_ENVIRONMENT_NAME is required to deploy Fabric workspaces so parameter.yml and fabric-cicd can select the target environment.'
    }
    Assert-AlmFabricParameterEnvironmentVariables -Workspaces $fabricWorkspaces -EnvironmentName ([string]$env:ALM_ENVIRONMENT_NAME)
}
# CMR display names may resolve from settings or Liquid templates, so validate
# cross-app uniqueness before any item or hook mutation starts.
Assert-CmrAppUniqueTargetDisplayNames -Config $solutionsConfig -ArtifactsPath $ArtifactsPath
# Resolve module parameters for this deployment only. Hooks receive the merged
# configuration with unresolved module declarations and environment-variable names,
# so resolved values (which may include secrets) never enter Context.Config or logs.
$resolvedModules = @(Get-AlmModuleConfiguration -Config $solutionsConfig)
Write-AlmCiDebug "Loaded configuration"

# Resolve Power Pages content and its deployment profile before any environment change
# (settings, hooks, infrastructure, imports) so a missing profile or site fails the
# deployment while the target is still untouched.
$codeSitePaths = @()
foreach ($solutionConfig in $solutionsConfig.solutions) {
    $codeSitePaths += @(Get-SolutionCodeSitePath -Solution $solutionConfig -BaseDirectory $ArtifactsPath)
}
$codeSitePaths = @($codeSitePaths | Select-Object -Unique)
$deployEnvironmentName = [string]$env:ALM_ENVIRONMENT_NAME
$classicSitePlans = @()
foreach ($classicSite in @(Get-AlmClassicPowerPagesSite -Config $solutionsConfig -BaseDirectory $ArtifactsPath)) {
    if ($classicSite.DeploymentProfiles.Count -gt 0 -and [string]::IsNullOrWhiteSpace($deployEnvironmentName)) {
        Write-AlmCiWarning "ALM_ENVIRONMENT_NAME is not set, so only the '*' deployment profile entry applies to Power Pages site '$($classicSite.Name)'."
    }
    $classicSitePlans += [pscustomobject]@{
        Site        = $classicSite
        SiteRoot    = $classicSite.Path
        ProfileName = Resolve-ClassicPowerPagesDeploymentProfile -Site $classicSite -EnvironmentName $deployEnvironmentName -SiteRoot $classicSite.Path
    }
}
if (($codeSitePaths.Count + $classicSitePlans.Count) -gt 0 -and [string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
    throw 'DATAVERSE_URL is required to upload Power Pages sites. Connect to the target environment before deployment.'
}
}
finally {
    $configValidationSucceeded = $?
    Stop-AlmCiTimingPhase -Timer $configValidationTiming -Status $(if ($configValidationSucceeded) { 'Succeeded' } else { 'Failed' })
}

$normalizedDataEntries = @(Get-AlmDataEntry -Config $solutionsConfig)
$planObjectById = @{}
foreach ($module in @($resolvedModules)) {
    $id = ConvertTo-AlmDeploymentStepReference -Reference "module:$($module.Source)"
    $planObjectById[$id] = $module
}
foreach ($entry in $normalizedDataEntries) { $planObjectById["data:$($entry.Name)"] = $entry }
foreach ($set in @($sharePointPnpSets)) { $planObjectById["sharepoint:$($set.Name)"] = $set }
foreach ($plan in @($classicSitePlans)) { $planObjectById["classicSite:$($plan.Site.Name)"] = $plan }
foreach ($solutionConfig in @($solutionsConfig.solutions)) {
    $solutionCodeSites = $solutionConfig['codeSites']
    if ($solutionCodeSites -is [string]) { $solutionCodeSites = @($solutionCodeSites) }
    foreach ($configuredCodeSite in @($solutionCodeSites)) {
        if ($null -eq $configuredCodeSite) { continue }
        $relative = if ($configuredCodeSite -is [System.Collections.IDictionary]) { [string]$configuredCodeSite['path'] } else { [string]$configuredCodeSite }
        if ([string]::IsNullOrWhiteSpace($relative)) { continue }
        $resolvedPaths = @(Get-SolutionCodeSitePath -Solution @{ name = [string]$solutionConfig.name; codeSites = @($configuredCodeSite) } -BaseDirectory $ArtifactsPath)
        if ($resolvedPaths.Count -gt 0) {
            $planObjectById[(ConvertTo-AlmDeploymentStepReference -Reference "codeSite:$relative")] = $resolvedPaths[0]
        }
    }
}
# Deletion markers must wait for every data upsert, including entries in later
# phases, so build the one global deletion pass before any phase runs.
$deploymentDataDeleteState = Initialize-DeploymentDataDeleteState -Plan $deploymentPlan -PlanObjectById $planObjectById

$prepareSolutionsTiming = Start-AlmCiTimingPhase -Name 'Prepare solution packages' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
# Define solutions to deploy before preflight so package selection and
# service-account requirements can be validated before any mutation.
$solutions = @()
foreach ($solutionConfig in $solutionsConfig.solutions) {
    $solutionPackage = Get-AlmSolutionPackageSelection -SolutionConfig $solutionConfig -UseUnmanagedSolutions:$UseUnmanagedSolutions
    $deployUnmanaged = $solutionPackage.DeployUnmanaged
    $fileName = $solutionPackage.FileName

    $serviceAccountUpnKey = 'DataverseServiceAccountUpn'
    if ($solutionConfig.ContainsKey('serviceAccountUpnConfigKey') -and -not [string]::IsNullOrWhiteSpace($solutionConfig.serviceAccountUpnConfigKey)) {
        $serviceAccountUpnKey = $solutionConfig.serviceAccountUpnConfigKey
    }

    $codeAppPublishMethod = 'solution'
    if ($solutionConfig.ContainsKey('codeAppPublishMethod') -and
        -not [string]::IsNullOrWhiteSpace([string]$solutionConfig.codeAppPublishMethod)) {
        $codeAppPublishMethod = ([string]$solutionConfig.codeAppPublishMethod).Trim().ToLowerInvariant()
    }
    if ($codeAppPublishMethod -notin @('solution', 'pac')) {
        throw "Solution '$($solutionConfig.name)' codeAppPublishMethod '$codeAppPublishMethod' is invalid. Use 'solution' or 'pac'."
    }

    $unmanagedCleanupMode = Get-AlmUnmanagedCleanupMode -SolutionConfig $solutionConfig
    $solutions += @{
        Name = $solutionPackage.Name
        SolutionIndex = $solutions.Count + 1
        File = Join-Path -Path $ArtifactsPath -ChildPath solutions -AdditionalChildPath $fileName
        DeployUnmanaged = $deployUnmanaged
        UnmanagedCleanupMode = $unmanagedCleanupMode
        CleanupPlan = $null
        ServiceAccountUpnConfigKey = $serviceAccountUpnKey
        CodeApps = @(Get-SolutionCodeAppPath -Solution $solutionConfig -BaseDirectory $ArtifactsPath)
        CodeAppPublishMethod = $codeAppPublishMethod
    }
}

# Repair agent attachment entry names in already-built packages before preflight
# or any target mutation, so a malformed package or collision fails while the
# target is still untouched and an artifact created before this workaround still
# imports successfully.
if ($workaroundSettings['agentFileAttachmentPaths']) {
    foreach ($solution in $solutions) {
        if (-not (Test-Path -LiteralPath $solution.File -PathType Leaf)) {
            continue
        }
        foreach ($repair in @(Repair-AlmAgentFileAttachmentPackage -PackagePath $solution.File)) {
            Write-Host "Normalized agent file attachment path '$($repair.OldPath)' to '$($repair.NewPath)' in solution '$($solution.Name)'."
        }
    }
}
}
finally {
    $prepareSolutionsSucceeded = $?
    Stop-AlmCiTimingPhase -Timer $prepareSolutionsTiming -Status $(if ($prepareSolutionsSucceeded) { 'Succeeded' } else { 'Failed' })
}

$preflightTiming = Start-AlmCiTimingPhase -Name 'Deployment preflight' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
$preflightResult = Invoke-AlmDeploymentPreflight -Context $assuranceContext -Config $solutionsConfig -ArtifactsPath $ArtifactsPath -Solutions $solutions -EnvironmentContext @{}
foreach ($finding in @($preflightResult.Findings | Where-Object Status -ne 'Passed')) {
    Write-Host (Get-AlmDeploymentFindingLine -Finding $finding)
}
if (@($preflightResult.Findings | Where-Object Status -eq 'Blocked').Count -gt 0) {
    $assuranceContext.Outcome = 'failed_preflight'
    $assuranceContext.ErrorMessage = 'Deployment preflight failed before changes were applied.'
    $null = Write-AlmDeploymentReceipt -Context $assuranceContext
    Assert-AlmDeploymentFinding -Findings $preflightResult.Findings -Phase 'Preflight' -EnvironmentName $assuranceContext.TargetEnvironment.Name -ReceiptPath $assuranceContext.ReceiptPath
}
}
finally {
    $preflightSucceeded = $?
    Stop-AlmCiTimingPhase -Timer $preflightTiming -Status $(if ($preflightSucceeded) { 'Succeeded' } else { 'Failed' })
}

$backupTiming = Start-AlmCiTimingPhase -Name 'Deployment backup' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
$backupResult = Invoke-AlmDeploymentBackup -Context $assuranceContext -Config $solutionsConfig
if ($backupResult.Status -eq 'Blocked') {
    $assuranceContext.Backup = [ordered]@{ Status = 'Blocked'; Reference = ''; CreatedAt = ''; BackupUrl = ''; Findings = @($backupResult.Finding) }
    $assuranceContext.Outcome = 'failed_preflight'
    $assuranceContext.ErrorMessage = 'Backup checkpoint failed before changes were applied.'
    $null = Write-AlmDeploymentReceipt -Context $assuranceContext
    Assert-AlmDeploymentFinding -Findings @($backupResult.Finding) -Phase 'Backup' -EnvironmentName $assuranceContext.TargetEnvironment.Name -ReceiptPath $assuranceContext.ReceiptPath
}
if ($backupResult.Status -eq 'Succeeded') {
    $assuranceContext.Backup = [ordered]@{ Status = 'Succeeded'; Reference = $backupResult.Reference; CreatedAt = $backupResult.CreatedAt; BackupUrl = $backupResult.BackupUrl; Findings = @($backupResult.Finding) }
}
}
finally {
    $backupSucceeded = $?
    Stop-AlmCiTimingPhase -Timer $backupTiming -Status $(if ($backupSucceeded) { 'Succeeded' } else { 'Failed' })
}

# App installs are irreversible, so resolve every requirement and upgrade the
# required packages before settings, hooks, infrastructure, or solution imports run.
# Resolve the Dynamics 365 app environment before marking any target change so a
# validation or authentication failure records changesApplied as false.
if ($d365Apps.Count -gt 0) {
    $d365AppTiming = Start-AlmCiTimingPhase -Name 'Install Dynamics 365 apps' -Category 'Deployment' -Path $timingPath -Scope $timingScope
    try {
        $d365AppEnvironment = Get-AlmD365AppEnvironmentContext
        & $startTargetMutation
        Invoke-AlmD365AppDeployment `
            -Applications $d365Apps `
            -EnvironmentId $d365AppEnvironment.EnvironmentId `
            -AccessToken $d365AppEnvironment.AccessToken `
            -TimeoutSeconds ([int]$solutionsConfig.importTimeoutSeconds)
    }
    finally {
        $d365AppSucceeded = $?
        Stop-AlmCiTimingPhase -Timer $d365AppTiming -Status $(if ($d365AppSucceeded) { 'Succeeded' } else { 'Failed' })
    }
}

$organizationSettingsContext = @{
    HookType = 'preDeploy'
    BaseDirectory = $ArtifactsPath
    Config = $solutionsConfig
    ArtifactsPath = $ArtifactsPath
    UseUnmanagedSolutions = $UseUnmanagedSolutions
}

$preDeploySettingsConfigured = (
    ($solutionsConfig.Contains('organizationSettings') -and $solutionsConfig['organizationSettings'] -is [System.Collections.IDictionary] -and $solutionsConfig['organizationSettings'].Count -gt 0) -or
    ($solutionsConfig.Contains('orgDbOrgSettings') -and $solutionsConfig['orgDbOrgSettings'] -is [System.Collections.IDictionary] -and $solutionsConfig['orgDbOrgSettings'].Count -gt 0) -or
    ($solutionsConfig.Contains('powerPlatformSettings') -and $solutionsConfig['powerPlatformSettings'] -is [System.Collections.IDictionary] -and $solutionsConfig['powerPlatformSettings'].Count -gt 0)
)
$powerPlatformEnvironmentContext = @{}
if ($preDeploySettingsConfigured) {
    $preDeploySettingsTiming = Start-AlmCiTimingPhase -Name 'Apply pre-deploy settings' -Category 'Deployment' -Path $timingPath -Scope $timingScope
    try {
        & $startTargetMutation
        Invoke-ConfiguredOrganizationSettingMap -Settings $solutionsConfig.organizationSettings -SettingMapName 'organizationSettings' -Context $organizationSettingsContext
        Invoke-ConfiguredOrganizationSettingMap -Settings $solutionsConfig.orgDbOrgSettings -SettingMapName 'orgDbOrgSettings' -Context $organizationSettingsContext -OrgDbOrgSettings
        Invoke-PowerPlatformSettingMap -Settings $solutionsConfig.powerPlatformSettings -SettingMapName 'powerPlatformSettings' -Context $organizationSettingsContext -EnvironmentContext $powerPlatformEnvironmentContext
    }
    finally {
        $preDeploySettingsSucceeded = $?
        Stop-AlmCiTimingPhase -Timer $preDeploySettingsTiming -Status $(if ($preDeploySettingsSucceeded) { 'Succeeded' } else { 'Failed' })
    }
}

$preDeployHookEntries = @(Get-AlmHookEntries -Config $solutionsConfig -HookType 'preDeploy')
if ($preDeployHookEntries.Count -gt 0) {
    $preDeployHookTiming = Start-AlmCiTimingPhase -Name 'Pre-deploy hook' -Category 'Hooks' -Path $timingPath -Scope $timingScope
    try {
        & $startTargetMutation
        Invoke-Hook -HookType "preDeploy" -BaseDirectory $ArtifactsPath -Config $solutionsConfig -AdditionalContext @{
            ArtifactsPath = $ArtifactsPath
            UseUnmanagedSolutions = $UseUnmanagedSolutions
        }
    }
    finally {
        $preDeployHookSucceeded = $?
        Stop-AlmCiTimingPhase -Timer $preDeployHookTiming -Status $(if ($preDeployHookSucceeded) { 'Succeeded' } else { 'Failed' })
    }
}

# Pre-deploy UI tests gate the target before any solution import. The test project
# and its lock file are packaged with the artifact, so the tested code matches the
# build being promoted rather than the deployment job's checkout.
$null = Invoke-AlmPlaywrightTestRun `
    -BaseDirectory $ArtifactsPath `
    -Stage preDeploy `
    -EnvironmentName $deployEnvironmentName `
    -BaseUrl ([string]$env:DATAVERSE_URL) `
    -Config $solutionsConfig `
    -TimingPath $timingPath `
    -TimingScope $timingScope

Invoke-DeploymentPlanItem -Phase 'preDeploy'

$prepareCodeAppsTiming = Start-AlmCiTimingPhase -Name 'Prepare Code App solution packages' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
Write-AlmCiSection "Preparing Code App solution packages"
foreach ($solution in $solutions) {
    if ($solution.CodeAppPublishMethod -ne 'solution') {
        continue
    }
    foreach ($codeAppPath in $solution.CodeApps) {
        Update-SolutionCodeAppPackage `
            -SolutionFile $solution.File `
            -CodeAppPath $codeAppPath `
            -SolutionName $solution.Name
    }
}
}
finally {
    $prepareCodeAppsSucceeded = $?
    Stop-AlmCiTimingPhase -Timer $prepareCodeAppsTiming -Status $(if ($prepareCodeAppsSucceeded) { 'Succeeded' } else { 'Failed' })
}

$managedIdentityTiming = Start-AlmCiTimingPhase -Name 'Prepare managed identities' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
# Managed identities are solution components. Replace the development application
# and tenant IDs in place before staging so the import keeps a managed layer.
$managedIdentityState = Invoke-AlmManagedIdentityDeployment -Config $solutionsConfig -ArtifactsPath $ArtifactsPath -Solutions $solutions
}
finally {
    $managedIdentitySucceeded = $?
    Stop-AlmCiTimingPhase -Timer $managedIdentityTiming -Status $(if ($managedIdentitySucceeded) { 'Succeeded' } else { 'Failed' })
}

$connectionReferences = $preflightResult.ConnectionReferences
$environmentVariables = $preflightResult.EnvironmentVariables

# Unmanaged cleanup is planned before staging so operators see stale components
# and their planned actions before any import mutates the environment.
Write-Host "##[section]Preflighting stale unmanaged solution components"
foreach ($solution in $solutions) {
    if (-not $solution.DeployUnmanaged) {
        continue
    }
    Write-Host "##[group]Preflighting unmanaged solution: $($solution.Name)"
    $solution.CleanupPlan = Get-AlmUnmanagedCleanupPlan `
        -SolutionName $solution.Name `
        -SolutionFile $solution.File `
        -Mode $solution.UnmanagedCleanupMode
    if (@($solution.CleanupPlan.Items).Count -eq 0) {
        Write-Host "No stale components found for unmanaged solution '$($solution.Name)'."
    }
    else {
        foreach ($item in $solution.CleanupPlan.Items) {
            $itemName = if ([string]::IsNullOrWhiteSpace([string]$item.ComponentName)) { $item.ObjectId } else { "$($item.ComponentName) [$($item.ObjectId)]" }
            Write-Host "  Stale type $($item.ComponentType) $itemName -> $($item.Action)$(if ($item.Reason) { " ($($item.Reason))" })"
        }
    }
    Write-Host "##[endgroup]"
}

$deploymentHookContext = @{
    ArtifactsPath = $ArtifactsPath
    UseUnmanagedSolutions = $UseUnmanagedSolutions
}
Invoke-DeploymentHookPhase -HookType 'preImport' -AdditionalContext $deploymentHookContext
Invoke-DeploymentPlanItem -Phase 'preImport'

Write-AlmCiSection "Staging solutions"
$importTimeoutSeconds = if ($null -ne $solutionsConfig.importTimeoutSeconds) { $solutionsConfig.importTimeoutSeconds } else { 10800 }
$connectionReferences.GetEnumerator() | ForEach-Object {
    Write-AlmCiDebug "Using connection reference override '$($_.Key)'."
}
$environmentVariables.GetEnumerator() | ForEach-Object {
    Write-AlmCiDebug "Using environment variable override '$($_.Key)'."
}
if (@($solutions).Count -gt 0) { & $startTargetMutation }
foreach ($solution in $solutions) {
    $solutionContext = @{
        ArtifactsPath = $ArtifactsPath
        UseUnmanagedSolutions = $UseUnmanagedSolutions
        SolutionName = $solution.Name
        SolutionIndex = $solution.SolutionIndex
    }
    Invoke-DeploymentHookPhase -HookType 'preSolutionImport' -AdditionalContext $solutionContext
    Start-AlmCiGroup "Staging solution: $($solution.Name) from file: $($solution.File)"

    $mode = if ($solution.DeployUnmanaged) {
        "NoUpgrade"
    }
    elseif ($solutions.Count -eq 1) {
        # Optimisation: if only one solution, can do "Auto" mode
        "Auto"
    }
    else {
        "HoldingSolution"
    }

    $importTiming = Start-AlmCiTimingPhase -Name "Import solution: $($solution.Name)" -Category 'Deployment' -Detail "Mode: $mode" -Path $timingPath -Scope $timingScope
    try {
        Import-DataverseSolution `
            -Verbose `
            -InFile $solution.File `
            -Mode $mode `
            -TimeoutSeconds $importTimeoutSeconds `
            -EnvironmentVariables $environmentVariables `
            -ConnectionReferences $connectionReferences `
            -OverwriteUnmanagedCustomizations:(-not $solution.DeployUnmanaged) `
            -SkipIfSameVersion `
            -UseUpdateIfVersionMajorMinorMatches:(-not $solution.DeployUnmanaged)
    }
    finally {
        $importSucceeded = $?
        Stop-AlmCiGroup
        Stop-AlmCiTimingPhase -Timer $importTiming -Status $(if ($importSucceeded) { 'Succeeded' } else { 'Failed' })
    }
    Invoke-DeploymentHookPhase -HookType 'postSolutionImport' -AdditionalContext $solutionContext
}

Invoke-DeploymentHookPhase -HookType 'postImport' -AdditionalContext $deploymentHookContext
Invoke-DeploymentPlanItem -Phase 'postImport'

$dataMigrationHookEntries = @(Get-AlmHookEntries -Config $solutionsConfig -HookType 'dataMigrations')
if ($dataMigrationHookEntries.Count -gt 0) {
    $dataMigrationsHookTiming = Start-AlmCiTimingPhase -Name 'Data migrations hook' -Category 'Hooks' -Path $timingPath -Scope $timingScope
    try {
        & $startTargetMutation
        Invoke-Hook -HookType "dataMigrations" -BaseDirectory $ArtifactsPath -Config $solutionsConfig -AdditionalContext @{
            ArtifactsPath = $ArtifactsPath
            UseUnmanagedSolutions = $UseUnmanagedSolutions
        }
    }
    finally {
        $dataMigrationsHookSucceeded = $?
        Stop-AlmCiTimingPhase -Timer $dataMigrationsHookTiming -Status $(if ($dataMigrationsHookSucceeded) { 'Succeeded' } else { 'Failed' })
    }
}
Invoke-DeploymentPlanItem -Phase 'dataMigrations'

# Unmanaged imports are additive. Remove obsolete solution memberships (or delete
# only components proven safe in Delete mode) after imports and data migrations so
# the source package and its data migration could still rely on old components.
Write-Host "##[section]Cleaning stale unmanaged solution components"
$unmanagedCleanupReports = [System.Collections.Generic.List[object]]::new()
$unmanagedCleanupFailures = [System.Collections.Generic.List[object]]::new()
foreach ($solution in $solutions) {
    if (-not $solution.DeployUnmanaged) {
        continue
    }
    Write-Host "##[group]Cleaning unmanaged solution: $($solution.Name)"
    $cleanupReport = $null
    try {
        $cleanupReport = Invoke-AlmUnmanagedCleanup `
            -SolutionName $solution.Name `
            -SolutionFile $solution.File `
            -Mode $solution.UnmanagedCleanupMode `
            -Plan $solution.CleanupPlan
    }
    catch {
        $unmanagedCleanupFailures.Add($_)
        if ($_.TargetObject -is [pscustomobject] -and $_.TargetObject.PSObject.Properties['Verification']) {
            $cleanupReport = $_.TargetObject
        }
        else {
            $cleanupReport = [pscustomobject]@{
                SchemaVersion  = 1
                GeneratedAtUtc = [DateTime]::UtcNow.ToString('o')
                SolutionName   = $solution.Name
                Mode           = $solution.UnmanagedCleanupMode
                Error          = [string]$_.Exception.Message
                Summary        = [pscustomobject]@{ Total = 0; Removed = 0; Deleted = 0; Unlinked = 0; Skipped = 0; Failed = 1 }
                Items          = @()
                Verification   = [pscustomobject]@{ Status = 'Failed'; RemainingStaleCount = -1; RemainingRemovableCount = -1; Items = @(); Error = [string]$_.Exception.Message }
            }
        }
    }
    finally {
        Write-Host "##[endgroup]"
    }
    if ($null -ne $cleanupReport) {
        $unmanagedCleanupReports.Add($cleanupReport)
    }
}
$aggregateCleanupReportError = $null
if ($unmanagedCleanupReports.Count -gt 0) {
    $aggregateCleanupReport = [pscustomobject]@{
        SchemaVersion  = 1
        GeneratedAtUtc = [DateTime]::UtcNow.ToString('o')
        Solutions      = @($unmanagedCleanupReports.ToArray())
    }
    $cleanupReportPath = Join-Path $ArtifactsPath 'unmanaged-cleanup-report.json'
    try {
        Write-AlmUnmanagedCleanupReport -Path $cleanupReportPath -Report $aggregateCleanupReport
        Write-Host "##[debug]Unmanaged cleanup report: $cleanupReportPath"
    }
    catch {
        $aggregateCleanupReportError = $_
        Write-AlmCiError "Could not write unmanaged cleanup report '$cleanupReportPath': $($_.Exception.Message)"
    }
}
if ($unmanagedCleanupFailures.Count -gt 0) {
    $firstFailure = $unmanagedCleanupFailures[0]
    if ($firstFailure.Exception -is [System.Management.Automation.MethodInvocationException] -and $null -ne $firstFailure.Exception.InnerException) {
        throw $firstFailure.Exception.InnerException
    }
    throw $firstFailure
}
if ($null -ne $aggregateCleanupReportError) {
    throw $aggregateCleanupReportError
}

# Apply upgrades in reverse order (most dependent first)
$solutionUpgradeTiming = Start-AlmCiTimingPhase -Name 'Apply solution upgrades' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
Write-AlmCiSection "Applying solution upgrades"
[array]::Reverse($solutions)
foreach ($solution in $solutions) {
    if ($solution.DeployUnmanaged) {
        continue
    }
    Start-AlmCiGroup "Apply solution upgrade (if required): $($solution.Name)"
    Invoke-DataverseSolutionUpgrade -Verbose -SolutionName $solution.Name -IfExists
    Stop-AlmCiGroup
    Invoke-DeploymentHookPhase -HookType 'postSolutionUpgrade' -AdditionalContext @{
        ArtifactsPath = $ArtifactsPath
        UseUnmanagedSolutions = $UseUnmanagedSolutions
        SolutionName = $solution.Name
        SolutionIndex = $solution.SolutionIndex
    }
}
}
finally {
    $solutionUpgradeSucceeded = $?
    Stop-AlmCiTimingPhase -Timer $solutionUpgradeTiming -Status $(if ($solutionUpgradeSucceeded) { 'Succeeded' } else { 'Failed' })
}
Invoke-DeploymentHookPhase -HookType 'afterUpgrade' -AdditionalContext $deploymentHookContext
Invoke-DeploymentPlanItem -Phase 'afterUpgrade'

# Activate workflows/flows
[array]::Reverse($solutions)
$activateProcessesTiming = Start-AlmCiTimingPhase -Name 'Activate processes' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
Write-AlmCiSection "Activating Processes"

foreach ($solution in $solutions) {
    Start-AlmCiGroup "Activating processes for solution: $($solution.Name)"

    $serviceAccountUpnKey = $solution.ServiceAccountUpnConfigKey.ToUpperInvariant()
    $serviceAccountUser = if ($preflightResult.ServiceAccountUsers.ContainsKey([string]$solution.Name)) { $preflightResult.ServiceAccountUsers[[string]$solution.Name] } else { $null }
    if ($null -eq $serviceAccountUser) {
        [string] $serviceAccountUpn = [System.Environment]::GetEnvironmentVariable($serviceAccountUpnKey)
        if ([string]::IsNullOrEmpty($serviceAccountUpn)) {
            Write-AlmCiError "Service account UPN not specified in environment variable '$serviceAccountUpnKey'."
            throw "Service account UPN not specified."
        } else {
            Write-AlmCiDebug "Using service account UPN from environment variable '$serviceAccountUpnKey'."
        }

        $serviceAccountUser = Get-DataverseRecord -tablename systemuser -filtervalues @{domainname = $serviceAccountUpn}
        if ($null -eq $serviceAccountUser) {
            Write-AlmCiError "Service account user with UPN '$serviceAccountUpn' not found in Dataverse."
            throw "Service account user not found."
        }
    }
    $preflightResult.ServiceAccountUsers[[string]$solution.Name] = $serviceAccountUser
    Write-AlmCiDebug "Found service account user '$($serviceAccountUser.fullname)'."

    $processes = @(Get-DataverseRecord -TableName workflow `
        -FilterValues @{"and" = @(
                @{"solution.uniquename" = "$($solution.Name)"}
                @{"or" = @(
                    @{ "statecode:NotEqual" = 1 } # Not Activated
                    @{ "ownerid:NotEqual" = $serviceAccountUser.Id } # Ownership also requires correction
                )}
             )
        } `
        -Links @{"workflow.solutionid" = "solution.solutionid" } `
        -Columns name, workflowid)

    if ($processes.Count -gt 0) {
        foreach ($process in $processes) {
            if ($process.ownerid -ne $serviceAccountUser.Id) {
                # Deactivate before changing owner, then activate under the service account.
                Write-Host "Reassigning process: $($process.name) to service account user: $($serviceAccountUser.fullname)"

                Set-DataverseRecord `
                    -TableName workflow `
                    -Id $process.workflowid `
                    -InputObject @{statecode = 0; statuscode = 1; }

                Set-DataverseRecord `
                    -TableName workflow `
                    -Id $process.workflowid `
                    -InputObject @{ownerid = $serviceAccountUser.Id}
            }

            Write-Host "Activating process: $($process.name)"
            Set-DataverseRecord `
                -TableName workflow `
                -Id $process.workflowid `
                -InputObject @{statecode = 1; statuscode = 2; }
        }
    }
    else {
        Write-AlmCiDebug "No draft processes found to activate for solution: $($solution.Name)"
    }
    Stop-AlmCiGroup
}
}
finally {
    $activateProcessesSucceeded = $?
    Stop-AlmCiTimingPhase -Timer $activateProcessesTiming -Status $(if ($activateProcessesSucceeded) { 'Succeeded' } else { 'Failed' })
}
Invoke-DeploymentHookPhase -HookType 'afterActivation' -AdditionalContext $deploymentHookContext
Invoke-DeploymentPlanItem -Phase 'afterActivation'

# Publish all customizations
$publishTiming = Start-AlmCiTimingPhase -Name 'Publish customizations' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
Write-AlmCiSection "Publishing Customizations"
Publish-DataverseCustomizations
}
finally {
    $publishSucceeded = $?
    Stop-AlmCiTimingPhase -Timer $publishTiming -Status $(if ($publishSucceeded) { 'Succeeded' } else { 'Failed' })
}

# Power Pages content is uploaded after the solutions it depends on are imported and
# published, and before data and postDeploy hooks run. Independent sites still mutate
# the same target environment through shared PAC state, so uploads remain sequential.
Invoke-DeploymentHookPhase -HookType 'afterPublish' -AdditionalContext $deploymentHookContext
Invoke-DeploymentPlanItem -Phase 'afterPublish'

$codeAppPushTiming = Start-AlmCiTimingPhase -Name 'Push Code Apps (PAC)' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
foreach ($solution in $solutions) {
    if ($solution.CodeAppPublishMethod -ne 'pac' -or $solution.CodeApps.Count -eq 0) {
        continue
    }
    foreach ($codeAppPath in $solution.CodeApps) {
        if ([string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
            throw "DATAVERSE_URL is required to push code apps for solution '$($solution.Name)'. Connect to the target environment before deployment."
        }

        $pac = Get-Command pac -ErrorAction SilentlyContinue
        if (-not $pac) {
            throw 'Power Apps CLI (pac) was not found on PATH.'
        }

        Start-AlmCiGroup "Pushing code app for solution '$($solution.Name)' from '$codeAppPath'"
        & $startTargetMutation
        $pacArgs = @('code', 'push', '--environment', $env:DATAVERSE_URL, '--solutionName', $solution.Name)
        Push-Location -LiteralPath $codeAppPath
        try {
            $pacOutput = @(& $pac.Source @pacArgs 2>&1)
            $pacExitCode = $LASTEXITCODE
            $pacOutputText = ($pacOutput | ForEach-Object { [string]$_ }) -join "`n"
            $apiRequestFailed = $pacOutputText -match '(?im)HTTP error status:\s*[45]\d{2}\s+for\s+(GET|POST|PUT|PATCH|DELETE)\s+https?://\S*/powerapps/'
            if ($pacExitCode -ne 0 -or $apiRequestFailed) {
                $failureMessage = "PAC code push failed for solution '$($solution.Name)' with exit code $pacExitCode."
                if ($apiRequestFailed -and $pacExitCode -eq 0) {
                    $failureMessage += ' PAC reported an API request failure despite returning success.'
                }
                $failureMessage += "`nPAC output:`n$pacOutputText"
                throw $failureMessage
            }
            foreach ($line in $pacOutput) {
                Write-Host ([string]$line)
            }
        }
        finally {
            Pop-Location
            Stop-AlmCiGroup
        }
    }
}
}
finally {
    $codeAppPushSucceeded = $?
    Stop-AlmCiTimingPhase -Timer $codeAppPushTiming -Status $(if ($codeAppPushSucceeded) { 'Succeeded' } else { 'Failed' })
}

# Declarative data, SharePoint PnP and CMR apps run in their resolved phases so
# optional dependsOn entries keep the historical order by default and hooks run
# before items in the same phase.
Invoke-DeploymentHookPhase -HookType 'beforeData' -AdditionalContext $deploymentHookContext
Invoke-DeploymentPlanItem -Phase 'beforeData'
Invoke-DeploymentHookPhase -HookType 'afterData' -AdditionalContext $deploymentHookContext
Invoke-DeploymentPlanItem -Phase 'afterData'
Invoke-DeploymentHookPhase -HookType 'afterSharePoint' -AdditionalContext $deploymentHookContext
Invoke-DeploymentPlanItem -Phase 'afterSharePoint'
Invoke-DeploymentPlanItem -Phase 'afterCmrApps'

if ($fabricWorkspaces.Count -gt 0) {
    $fabricDeployTiming = Start-AlmCiTimingPhase -Name 'Deploy Fabric workspaces' -Category 'Deployment' -Path $timingPath -Scope $timingScope
    try {
        & $startTargetMutation
        Invoke-AlmFabricDeploy -Config $solutionsConfig -BaseDirectory $ArtifactsPath
    }
    finally {
        $fabricDeploySucceeded = $?
        Stop-AlmCiTimingPhase -Timer $fabricDeployTiming -Status $(if ($fabricDeploySucceeded) { 'Succeeded' } else { 'Failed' })
    }
}

$postDeployHookEntries = @(Get-AlmHookEntries -Config $solutionsConfig -HookType 'postDeploy')
if ($postDeployHookEntries.Count -gt 0) {
    $postDeployHookTiming = Start-AlmCiTimingPhase -Name 'Post-deploy hook' -Category 'Hooks' -Path $timingPath -Scope $timingScope
    try {
        & $startTargetMutation
        Invoke-Hook -HookType "postDeploy" -BaseDirectory $ArtifactsPath -Config $solutionsConfig -AdditionalContext @{
            ArtifactsPath = $ArtifactsPath
            UseUnmanagedSolutions = $UseUnmanagedSolutions
        }
    }
    finally {
        $postDeployHookSucceeded = $?
        Stop-AlmCiTimingPhase -Timer $postDeployHookTiming -Status $(if ($postDeployHookSucceeded) { 'Succeeded' } else { 'Failed' })
    }
}
Invoke-DeploymentPlanItem -Phase 'postDeploy'

if ($securityAssignmentConfiguration.RuleCount -gt 0) {
    $securityAssignmentsTiming = Start-AlmCiTimingPhase -Name 'Apply security assignments' -Category 'Deployment' -Path $timingPath -Scope $timingScope
    try {
        $securityAssignmentExclusion = Test-AlmSecurityAssignmentEnvironmentExcluded `
            -ExcludeEnvironments $securityAssignmentConfiguration.ExcludeEnvironments `
            -EnvironmentName ([string]$env:ALM_ENVIRONMENT_NAME)
        $securityConnection = if ($securityAssignmentExclusion.Excluded) {
            $null
        }
        else {
            $defaultConnection = Get-DataverseConnection -GetDefault
            if ($null -eq $defaultConnection) {
                throw 'Security assignments require a default Dataverse connection.'
            }
            $defaultConnection
        }
        $securityAssignmentPlan = Get-AlmSecurityAssignmentPlan `
            -Config $solutionsConfig `
            -Connection $securityConnection `
            -EnvironmentName ([string]$env:ALM_ENVIRONMENT_NAME)
        & $startTargetMutation
        Invoke-AlmSecurityAssignmentPlan -Plan $securityAssignmentPlan -Connection $securityConnection
    }
    finally {
        $securityAssignmentsSucceeded = $?
        Stop-AlmCiTimingPhase -Timer $securityAssignmentsTiming -Status $(if ($securityAssignmentsSucceeded) { 'Succeeded' } else { 'Failed' })
    }
}

$organizationSettingsContext.HookType = 'postDeploy'
$postDeploySettingsConfigured = (
    ($solutionsConfig.Contains('postDeployOrganizationSettings') -and $solutionsConfig['postDeployOrganizationSettings'] -is [System.Collections.IDictionary] -and $solutionsConfig['postDeployOrganizationSettings'].Count -gt 0) -or
    ($solutionsConfig.Contains('postDeployOrgDbOrgSettings') -and $solutionsConfig['postDeployOrgDbOrgSettings'] -is [System.Collections.IDictionary] -and $solutionsConfig['postDeployOrgDbOrgSettings'].Count -gt 0) -or
    ($solutionsConfig.Contains('postDeployPowerPlatformSettings') -and $solutionsConfig['postDeployPowerPlatformSettings'] -is [System.Collections.IDictionary] -and $solutionsConfig['postDeployPowerPlatformSettings'].Count -gt 0)
)
if ($postDeploySettingsConfigured) {
    $postDeploySettingsTiming = Start-AlmCiTimingPhase -Name 'Apply post-deploy settings' -Category 'Deployment' -Path $timingPath -Scope $timingScope
    try {
        & $startTargetMutation
        Invoke-ConfiguredOrganizationSettingMap -Settings $solutionsConfig.postDeployOrganizationSettings -SettingMapName 'postDeployOrganizationSettings' -Context $organizationSettingsContext
        Invoke-ConfiguredOrganizationSettingMap -Settings $solutionsConfig.postDeployOrgDbOrgSettings -SettingMapName 'postDeployOrgDbOrgSettings' -Context $organizationSettingsContext -OrgDbOrgSettings
        Invoke-PowerPlatformSettingMap -Settings $solutionsConfig.postDeployPowerPlatformSettings -SettingMapName 'postDeployPowerPlatformSettings' -Context $organizationSettingsContext -EnvironmentContext $powerPlatformEnvironmentContext
    }
    finally {
        $postDeploySettingsSucceeded = $?
        Stop-AlmCiTimingPhase -Timer $postDeploySettingsTiming -Status $(if ($postDeploySettingsSucceeded) { 'Succeeded' } else { 'Failed' })
    }
}
Invoke-DeploymentPlanItem -Phase 'postDeploySettings'

# Mutations are complete before post-deployment checks and verification run.
$mutationStage = @($assuranceContext.Stages | Where-Object { $_.Name -eq 'Mutate target' } | Select-Object -Last 1)
if ($mutationStage.Count -gt 0) {
    Set-AlmDeploymentStage -Context $assuranceContext -Name 'Mutate target' -Status 'Succeeded'
}

# Verify after hooks and post-deployment settings so an unmanaged layer or a hook
# change is visible before the deployment is reported as successful. This mandatory
# managed-identity assertion is independent of deploymentAssurance.verification;
# when verification is enabled, a failure is recorded as verification failure.
$managedIdentityVerifyTiming = Start-AlmCiTimingPhase -Name 'Verify managed identities' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
    Assert-AlmManagedIdentityDeployment -State $managedIdentityState -UseUnmanagedSolutions:$UseUnmanagedSolutions
}
catch {
    $identityMessage = ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message)
    if ($assuranceContext.Settings.Verification) {
        $identityFinding = New-AlmDeploymentFinding -Id 'verification.managedIdentities' -Category 'Managed identities' -Status 'Blocked' -Message $identityMessage -Remediation 'Correct the managed identity configuration or target record, then redeploy.'
        $assuranceContext.Verification = [ordered]@{
            Status   = 'Failed'
            Findings = @($identityFinding)
            Hooks    = @()
        }
        $assuranceContext.Outcome = 'verification_failed'
        $assuranceContext.ErrorMessage = "Changes were applied but post-deployment verification failed: $identityMessage"
        try { $null = Write-AlmDeploymentReceipt -Context $assuranceContext } catch { Write-AlmCiWarning "Could not write deployment receipt: $($_.Exception.Message)" }
    }
    throw
}
finally {
    $managedIdentityVerifySucceeded = $?
    Stop-AlmCiTimingPhase -Timer $managedIdentityVerifyTiming -Status $(if ($managedIdentityVerifySucceeded) { 'Succeeded' } else { 'Failed' })
}

# Optional post-deploy UI tests validate the newly imported application version.
$null = Invoke-AlmPlaywrightTestRun `
    -BaseDirectory $ArtifactsPath `
    -Stage postDeploy `
    -EnvironmentName $deployEnvironmentName `
    -BaseUrl ([string]$env:DATAVERSE_URL) `
    -Config $solutionsConfig `
    -TimingPath $timingPath `
    -TimingScope $timingScope
$verificationTiming = Start-AlmCiTimingPhase -Name 'Deployment verification' -Category 'Deployment' -Path $timingPath -Scope $timingScope
try {
$verificationFindings = @(Invoke-AlmDeploymentVerification -Context $assuranceContext -Config $solutionsConfig -ArtifactsPath $ArtifactsPath -Solutions $solutions -ServiceAccountUsers $preflightResult.ServiceAccountUsers -ConnectionReferences $preflightResult.ConnectionReferences -EnvironmentVariables $preflightResult.EnvironmentVariables -EnvironmentVariableDefinitions $preflightResult.EnvironmentVariableDefinitions)
}
finally {
    $verificationSucceeded = $?
    Stop-AlmCiTimingPhase -Timer $verificationTiming -Status $(if ($verificationSucceeded) { 'Succeeded' } else { 'Failed' })
}
foreach ($finding in @($verificationFindings | Where-Object Status -ne 'Passed')) {
    Write-Host (Get-AlmDeploymentFindingLine -Finding $finding)
}
if (@($verificationFindings | Where-Object Status -eq 'Blocked').Count -gt 0) {
    $assuranceContext.Outcome = 'verification_failed'
    $assuranceContext.ErrorMessage = 'Changes were applied but post-deployment verification failed.'
    $null = Write-AlmDeploymentReceipt -Context $assuranceContext
    Assert-AlmDeploymentFinding -Findings $verificationFindings -Phase 'Verification' -EnvironmentName $assuranceContext.TargetEnvironment.Name -ReceiptPath $assuranceContext.ReceiptPath
}

$assuranceContext.Outcome = 'succeeded'
$null = Write-AlmDeploymentReceipt -Context $assuranceContext

Write-AlmCiSection "Deployment completed successfully."
}
catch {
    $deploymentStatus = 'Failed'
    $assuranceContext.ErrorMessage = ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message)
    if ($assuranceContext.Outcome -eq 'in_progress') {
        $assuranceContext.Outcome = if ($assuranceContext.Preflight.Status -eq 'Blocked') { 'failed_preflight' } else { 'failed_deployment' }
        $mutationStage = @($assuranceContext.Stages | Where-Object { $_.Name -eq 'Mutate target' } | Select-Object -Last 1)
        if ($mutationStage.Count -gt 0 -and $mutationStage[0].Status -eq 'Running') {
            Set-AlmDeploymentStage -Context $assuranceContext -Name 'Mutate target' -Status 'Failed' -Message 'Deployment failed; previous side effects may remain.'
        }
        try { $null = Write-AlmDeploymentReceipt -Context $assuranceContext } catch { Write-AlmCiWarning "Could not write deployment receipt: $($_.Exception.Message)" }
    }
    throw
}
finally {
    Stop-AlmCiTimingPhase -Timer $deploymentTiming -Status $deploymentStatus
    Write-AlmCiTimingSummary -Path $timingPath -Title 'Deployment phase timings'
}
