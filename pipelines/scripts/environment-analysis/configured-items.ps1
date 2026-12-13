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
        foreach ($hookType in @('preDeploy', 'dataMigrations', 'postDeploy')) {
            if (-not $Config['hooks'].Contains($hookType)) { continue }
            $hookIndex = 0
            foreach ($hook in @($Config['hooks'][$hookType])) {
                $hookIndex++
                if ([string]::IsNullOrWhiteSpace([string]$hook)) { continue }
                & $addItem 'DeploymentHook' "hooks.$hookType[$($hookIndex - 1)]" ([string]$hook) 'Hooks can run custom actions. The report does not run or simulate them.'
            }
        }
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
