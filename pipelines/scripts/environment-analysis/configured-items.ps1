function Get-AnalysisUnsupportedConfiguredComponent {
    [OutputType([object[]])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][object[]]$DataUnsupportedItems = @()
    )

    $items = [System.Collections.Generic.List[object]]::new()
    $addItem = {
        param($Type, $ConfigPath, $Name, $Reason)
        $items.Add([pscustomobject]@{
                Type       = [string]$Type
                ConfigPath = [string]$ConfigPath
                Name       = [string]$Name
                Status     = 'NotCompared'
                Reason     = [string]$Reason
            })
    }

    $dataPaths = @()
    if ($Config.Contains('data')) {
        $dataPaths = @(Get-AlmDataEntry -Config $Config | ForEach-Object { ([string]$_.Path -replace '\\', '/').Trim('/') })
    }
    $solutions = @()
    if ($Config.Contains('solutions') -and $null -ne $Config['solutions']) {
        $solutions = @($Config['solutions'])
    }
    if ($Config.Contains('assets')) {
        $assetIndex = 0
        foreach ($asset in @($Config['assets'])) {
            $assetIndex++
            $assetPath = ([string]$asset -replace '\\', '/').Trim('/')
            if ([string]::IsNullOrWhiteSpace($assetPath)) { continue }
            $isDataPath = @($dataPaths | Where-Object { $assetPath -ieq $_ -or $assetPath.StartsWith("$_/", [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
            if (-not $isDataPath) {
                & $addItem 'Asset' "assets[$($assetIndex - 1)]" $assetPath 'These files are copied separately; the report cannot determine what they will change.'
            }
        }
    }
    if ($Config.Contains('hooks') -and $Config['hooks'] -is [System.Collections.IDictionary]) {
        foreach ($hookType in @(
                'preDeploy', 'preImport', 'preSolutionImport', 'postSolutionImport', 'postImport',
                'dataMigrations', 'postSolutionUpgrade', 'afterUpgrade', 'afterActivation',
                'afterPublish', 'beforeData', 'afterData', 'afterSharePoint', 'postDeploy',
                'postDeployVerification'
            )) {
            foreach ($hookEntry in @(Get-AlmHookEntries -Config $Config -HookType $hookType)) {
                & $addItem 'DeploymentHook' "hooks.$hookType[$([int]$hookEntry.ConfigIndex)]" $hookEntry.Path 'The report compares configured hook files between builds but does not run hooks or assess their effects. Hooks marked skipWhenDataverseDisabled are skipped when requiresDataverse is $false.'
            }
        }
    }
    $hasDeploymentDependencies = $false
    foreach ($sectionName in @('modules', 'data', 'classicPowerPagesSites', 'cmrApps')) {
        if ($Config.Contains($sectionName) -and $null -ne $Config[$sectionName]) {
            foreach ($configuredEntry in @($Config[$sectionName])) {
                if ($configuredEntry -is [System.Collections.IDictionary] -and $configuredEntry.Contains('dependsOn')) {
                    $hasDeploymentDependencies = $true
                }
            }
        }
    }
    if ($Config.Contains('sharepointpnp') -and $Config['sharepointpnp'] -is [System.Collections.IDictionary] -and
        $Config['sharepointpnp'].Contains('sets') -and $null -ne $Config['sharepointpnp']['sets']) {
        foreach ($configuredSet in @($Config['sharepointpnp']['sets'])) {
            if ($configuredSet -is [System.Collections.IDictionary] -and $configuredSet.Contains('dependsOn')) {
                $hasDeploymentDependencies = $true
            }
        }
    }
    foreach ($configuredSolution in @($solutions)) {
        if ($configuredSolution -isnot [System.Collections.IDictionary] -or -not $configuredSolution.Contains('codeSites')) { continue }
        foreach ($configuredCodeSite in @($configuredSolution['codeSites'])) {
            if ($configuredCodeSite -is [System.Collections.IDictionary] -and $configuredCodeSite.Contains('dependsOn')) {
                $hasDeploymentDependencies = $true
            }
        }
    }
    if ($Config.Contains('hooks') -and $Config['hooks'] -is [System.Collections.IDictionary]) {
        foreach ($stageValue in @($Config['hooks'].Values)) {
            foreach ($configuredHook in @($stageValue)) {
                if ($configuredHook -is [System.Collections.IDictionary] -and ($configuredHook.Contains('dependsOn') -or $configuredHook.Contains('name'))) {
                    $hasDeploymentDependencies = $true
                }
            }
        }
    }
    if ($hasDeploymentDependencies) {
        & $addItem 'DeploymentOrder' 'dependsOn' 'Deployment dependency ordering' 'Deployment resolves dependsOn references, phase anchors and named hook ordering at run time. The report does not simulate phase placement or compare the side effects of changed execution order.'
    }
    if ($Config.Contains('cmrApps') -and $null -ne $Config['cmrApps']) {
        $cmrApps = @($Config['cmrApps'])
        for ($cmrIndex = 0; $cmrIndex -lt $cmrApps.Count; $cmrIndex++) {
            $cmrApp = $cmrApps[$cmrIndex]
            $appKey = ''
            $displayName = ''
            if ($cmrApp -is [System.Collections.IDictionary]) {
                $appKey = [string]$cmrApp['key']
                $displayName = [string]$cmrApp['displayName']
            }
            else {
                $appKey = [string]$cmrApp
            }
            $name = if ([string]::IsNullOrWhiteSpace($displayName)) { $appKey } else { $displayName }
            & $addItem 'CmrApp' "cmrApps[$cmrIndex]" $name 'CMR apps are provisioned and deployed outside Dataverse. The report does not inspect the target app or compare its built files, metadata overrides, app settings or resolved configuration files with the environment.'
        }
    }
    for ($solutionIndex = 0; $solutionIndex -lt $solutions.Count; $solutionIndex++) {
        $solution = $solutions[$solutionIndex]
        if ($solution -isnot [System.Collections.IDictionary]) { continue }
        $solutionName = [string]$solution['name']
        $solutionPath = if ([string]::IsNullOrWhiteSpace($solutionName)) { "solutions[$solutionIndex]" } else { "solutions.$solutionName" }
        $solutionLabel = if ([string]::IsNullOrWhiteSpace($solutionName)) { "Solution $($solutionIndex + 1)" } else { $solutionName }
        & $addItem 'ProcessOwnership' "$solutionPath.serviceAccountUpnConfigKey" $solutionLabel 'Deployment assigns the processes in this solution to the configured service account and activates them. The report does not compare process ownership or activation state.'
        if ($solution.Contains('managedIdentities') -and
            $null -ne $solution['managedIdentities'] -and
            @($solution['managedIdentities']).Count -gt 0) {
            & $addItem 'ManagedIdentity' "$solutionPath.managedIdentities" $solutionLabel 'Deployment replaces managed identity application and tenant IDs and verifies the managed layer. The report does not compare those target-specific values.'
        }
    }
    if ($solutions.Count -gt 0) {
        & $addItem 'PublishCustomizations' 'solutions' 'Publish all customizations' 'Deployment publishes customizations after imports and process activation. Publishing can surface components and cascade changes; the report does not simulate it.'
        & $addItem 'SolutionImportMode' 'solutions' 'Import, upgrade and same-version skip' 'Deployment chooses import, update, staged upgrade or skip based on the installed solution. The report compares package contents but does not simulate these decisions or holding solutions.'
    }
    if ($Config.Contains('modules') -and $null -ne $Config['modules']) {
        $modules = @($Config['modules'])
        for ($moduleIndex = 0; $moduleIndex -lt $modules.Count; $moduleIndex++) {
            $module = $modules[$moduleIndex]
            $moduleName = if ($module -is [System.Collections.IDictionary] -and -not [string]::IsNullOrWhiteSpace([string]$module['name'])) { [string]$module['name'] } else { "Module $($moduleIndex + 1)" }
            & $addItem 'InfrastructureParameter' "modules[$moduleIndex]" $moduleName 'Analysis runs a plan-only check. It does not compare or show the configured module parameter values.'
        }
    }
    if ($dataPaths.Count -gt 0) {
        & $addItem 'DataBaseline' 'data' 'Changes since last deployment' 'Configured data is compared with the current environment, not with the last deployed build, so data drift since that deployment is not checked.'
    }
    if ($Config.Contains('usePackageDeployer') -and $Config['usePackageDeployer'] -eq $true) {
        & $addItem 'PackageDeployerDeployment' 'usePackageDeployer' 'Package Deployer package deployment' 'Package Deployer is a preview deployment host. DEPLOY deploys managed solutions through pac package deploy and the package lifecycle instead of the script-based solution import pipeline. The report compares solution packages but does not simulate Package Deployer lifecycle callbacks, native solution skip decisions or package deployment side effects.'
    }
    if ($Config.Contains('playwright') -and $Config['playwright'] -is [System.Collections.IDictionary]) {
        $playwright = $Config['playwright']
        if ($playwright.Contains('enabled') -and [bool]$playwright.enabled) {
            $accounts = if ($playwright.Contains('accounts')) { @($playwright.accounts) } else { @() }
            & $addItem 'PlaywrightUITests' 'playwright' ([string]$playwright.path) "UI tests run Playwright against the deployed application with $(@($accounts).Count) account slot(s). The report compares the settings but does not run tests or compare provider secret values."
        }
    }
    foreach ($unsupported in @($DataUnsupportedItems)) {
        & $addItem $unsupported.Type $unsupported.ConfigPath $unsupported.Name $unsupported.Reason
    }

    return @($items.ToArray())
}
