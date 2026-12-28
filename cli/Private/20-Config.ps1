function Copy-Alm4dValue {
    [CmdletBinding()]
    [OutputType([hashtable], [object[]])]
    param([Parameter()][AllowNull()][object]$Value)

    if ($null -eq $Value) { return $null }
    if ($Value -is [scriptblock]) { return $Value }
    if ($Value -is [string] -or $Value -is [ValueType]) { return $Value }
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = @{}
        foreach ($key in @($Value.Keys)) { $copy[$key] = Copy-Alm4dValue -Value $Value[$key] }
        return $copy
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $list = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $Value) { $list.Add((Copy-Alm4dValue -Value $item)) }
        return , $list.ToArray()
    }
    return $Value
}

function Merge-Alm4dConfigValue {
    param([AllowNull()][object]$Default, [AllowNull()][object]$Override)

    if ($null -eq $Override) { return Copy-Alm4dValue -Value $Default }
    if ($Default -is [System.Collections.IDictionary] -and $Override -is [System.Collections.IDictionary]) {
        $merged = @{}
        foreach ($key in @($Default.Keys)) { $merged[$key] = Copy-Alm4dValue -Value $Default[$key] }
        foreach ($key in @($Override.Keys)) {
            if ($merged.ContainsKey($key)) { $merged[$key] = Merge-Alm4dConfigValue -Default $merged[$key] -Override $Override[$key] }
            else { $merged[$key] = Copy-Alm4dValue -Value $Override[$key] }
        }
        return $merged
    }
    if ($Default -is [System.Collections.IList] -and $Default -isnot [string] -and $Override -is [System.Collections.IList] -and $Override -isnot [string]) {
        return @(@($Default) + @($Override))
    }
    return Copy-Alm4dValue -Value $Override
}

function Get-Alm4dSharedDefaults {
    [CmdletBinding()]
    [OutputType([hashtable])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete shared defaults map.')]
    param()
    $path = Join-Path $script:Alm4dRepoRoot 'alm-config-defaults.psd1'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @{} }
    return Import-PowerShellDataFile -LiteralPath $path
}

function Get-Alm4dEffectiveConfig {
    [CmdletBinding()]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)
    $defaults = Get-Alm4dSharedDefaults
    if ($null -eq $Config) { return $defaults }
    return Merge-Alm4dConfigValue -Default $defaults -Override $Config
}

function ConvertTo-Alm4dConfigText {
    <#
    .SYNOPSIS
        Updates selected root keys of an alm-config.psd1 document without touching unrelated text.
    .DESCRIPTION
        Replaces only root values named in Settings and removes root keys in RemoveKeys.
        Comments and formatting outside those values are preserved, matching the writers
        used by guided setup.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyString()][string]$OriginalText = '',
        [Parameter()][System.Collections.IDictionary]$Settings = @{},
        [AllowEmptyCollection()][string[]]$RemoveKeys = @()
    )

    if ([string]::IsNullOrWhiteSpace($OriginalText)) { $OriginalText = "@{`n}`n" }
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($OriginalText, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        Stop-Alm4d -ExitCode 2 -Code 'config_invalid' -Message "Could not parse existing alm-config.psd1: $($parseErrors[0].Message)"
    }
    $root = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $false)
    if (-not $root) {
        Stop-Alm4d -ExitCode 2 -Code 'config_invalid' -Message 'Could not find the root hashtable in alm-config.psd1.'
    }

    $lineEnding = if ($OriginalText -match "`r`n") { "`r`n" } else { "`n" }
    $replacements = [System.Collections.Generic.List[object]]::new()
    $insertions = [System.Collections.Generic.List[string]]::new()

    foreach ($setting in @($Settings.GetEnumerator() | Sort-Object { [string]$_.Key })) {
        $keyName = [string]$setting.Key
        $serialized = ConvertTo-SetupPowerShellDataLiteral -Value $setting.Value -Indent 4
        $entry = $root.KeyValuePairs | Where-Object {
            $text = $_.Item1.Extent.Text.Trim().Trim("'").Trim('"')
            $text -ieq $keyName
        } | Select-Object -First 1
        if ($entry) {
            $replacements.Add([pscustomobject]@{ Start = $entry.Item2.Extent.StartOffset; End = $entry.Item2.Extent.EndOffset; Value = $serialized })
        }
        else {
            $keyText = if ($keyName -match '^[A-Za-z_][A-Za-z0-9_]*$') { $keyName } else { "'" + $keyName.Replace("'", "''") + "'" }
            $insertions.Add("    $keyText = $serialized")
        }
    }

    foreach ($removeName in @($RemoveKeys)) {
        $entry = $root.KeyValuePairs | Where-Object {
            $text = $_.Item1.Extent.Text.Trim().Trim("'").Trim('"')
            $text -ieq [string]$removeName
        } | Select-Object -First 1
        if (-not $entry) { continue }
        $start = $entry.Item1.Extent.StartOffset
        $previousLineEnd = $OriginalText.LastIndexOf("`n", [Math]::Max(0, $start - 1))
        $lineStart = if ($previousLineEnd -ge 0) { $previousLineEnd + 1 } else { 0 }
        if ($OriginalText.Substring($lineStart, $start - $lineStart) -match '^[ \t]*$') { $start = $lineStart }
        $end = $entry.Item2.Extent.EndOffset
        while ($end -lt $OriginalText.Length -and $OriginalText[$end] -in @(' ', "`t")) { $end++ }
        if ($end -lt $OriginalText.Length -and $OriginalText[$end] -eq '#') {
            $commentEnd = $OriginalText.IndexOf("`n", $end)
            $end = if ($commentEnd -lt 0) { $OriginalText.Length } else { $commentEnd }
        }
        if ($end -lt $OriginalText.Length -and $OriginalText[$end] -in @(',', ';')) { $end++ }
        while ($end -lt $OriginalText.Length -and $OriginalText[$end] -in @(' ', "`t")) { $end++ }
        if ($end -lt $OriginalText.Length -and $OriginalText[$end] -eq "`r") { $end++ }
        if ($end -lt $OriginalText.Length -and $OriginalText[$end] -eq "`n") { $end++ }
        $replacements.Add([pscustomobject]@{ Start = $start; End = $end; Value = '' })
    }

    $updated = $OriginalText
    if ($insertions.Count -gt 0) {
        $insertOffset = $root.Extent.EndOffset - 1
        $prefix = if ($insertOffset -gt 0 -and $updated.Substring(0, $insertOffset).EndsWith($lineEnding)) { '' } else { $lineEnding }
        $text = $prefix + ($insertions -join $lineEnding) + $lineEnding
        $replacements.Add([pscustomobject]@{ Start = $insertOffset; End = $insertOffset; Value = $text })
    }
    foreach ($replacement in @($replacements | Sort-Object Start -Descending)) {
        $updated = $updated.Substring(0, $replacement.Start) + $replacement.Value + $updated.Substring($replacement.End)
    }
    return $updated
}

function Get-Alm4dDeploymentOrderIssue {
    <#
    .SYNOPSIS
        Validates deployment ordering and hook dependencies in a configuration.
    .DESCRIPTION
        Reads dependsOn values with the runtime reader so empty and unsupported
        entries fail before deployment, then asks the runtime planner to resolve
        every reference. The planner reports unknown references, self-dependencies
        and cycles for data, modules, SharePoint PnP sets, classic Power Pages sites,
        CMR apps, solution code sites and named hook entries.
    .PARAMETER Config
        Imported alm-config.psd1 data.
    .OUTPUTS
        Error issues with a configuration path and an actionable message.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    $issues = [System.Collections.Generic.List[object]]::new()
    $targets = [System.Collections.Generic.List[object]]::new()

    if ($Config.Contains('data') -and $Config['data'] -isnot [string] -and $Config['data'] -isnot [System.Collections.IDictionary]) {
        $index = 0
        foreach ($entry in @($Config['data'])) {
            $index++
            if ($entry -is [System.Collections.IDictionary]) {
                $targets.Add([pscustomobject]@{ Path = "data[$index].dependsOn"; Entry = $entry; Label = "Configuration data entry $index" })
            }
        }
    }
    if ($Config.Contains('modules') -and $Config['modules'] -isnot [string] -and $Config['modules'] -isnot [System.Collections.IDictionary]) {
        $index = 0
        foreach ($entry in @($Config['modules'])) {
            $index++
            if ($entry -is [System.Collections.IDictionary]) {
                $path = [string]$entry['path']
                $targets.Add([pscustomobject]@{ Path = "modules[$index].dependsOn"; Entry = $entry; Label = "Module '$path'" })
            }
        }
    }
    if ($Config.Contains('sharepointpnp') -and $Config['sharepointpnp'] -is [System.Collections.IDictionary] -and
        $Config['sharepointpnp'].Contains('sets') -and $null -ne $Config['sharepointpnp']['sets']) {
        $index = 0
        foreach ($entry in @($Config['sharepointpnp']['sets'])) {
            $index++
            if ($entry -is [System.Collections.IDictionary]) {
                $name = [string]$entry['name']
                $targets.Add([pscustomobject]@{ Path = "sharepointpnp.sets[$index].dependsOn"; Entry = $entry; Label = "SharePoint PnP set '$name'" })
            }
        }
    }
    if ($Config.Contains('classicPowerPagesSites') -and $Config['classicPowerPagesSites'] -isnot [string] -and $Config['classicPowerPagesSites'] -isnot [System.Collections.IDictionary]) {
        $index = 0
        foreach ($entry in @($Config['classicPowerPagesSites'])) {
            $index++
            if ($entry -is [System.Collections.IDictionary]) {
                $name = [string]$entry['name']
                $targets.Add([pscustomobject]@{ Path = "classicPowerPagesSites[$index].dependsOn"; Entry = $entry; Label = "Classic Power Pages site '$name'" })
            }
        }
    }
    if ($Config.Contains('cmrApps') -and $Config['cmrApps'] -isnot [string] -and $Config['cmrApps'] -isnot [System.Collections.IDictionary]) {
        $index = 0
        foreach ($entry in @($Config['cmrApps'])) {
            $index++
            if ($entry -is [System.Collections.IDictionary]) {
                $key = [string]$entry['key']
                $targets.Add([pscustomobject]@{ Path = "cmrApps[$index].dependsOn"; Entry = $entry; Label = "CMR app '$key'" })
            }
        }
    }
    if ($Config.Contains('solutions') -and $Config['solutions'] -isnot [string] -and $Config['solutions'] -isnot [System.Collections.IDictionary]) {
        $solutionIndex = 0
        foreach ($solution in @($Config['solutions'])) {
            $solutionIndex++
            if ($solution -isnot [System.Collections.IDictionary]) { continue }
            $codeSites = $solution['codeSites']
            if ($codeSites -is [string]) { $codeSites = @($codeSites) }
            $codeSiteIndex = 0
            foreach ($codeSite in @($codeSites)) {
                $codeSiteIndex++
                if ($codeSite -is [System.Collections.IDictionary]) {
                    $path = [string]$codeSite['path']
                    $targets.Add([pscustomobject]@{ Path = "solutions[$solutionIndex].codeSites[$codeSiteIndex].dependsOn"; Entry = $codeSite; Label = "Code site '$path'" })
                }
            }
        }
    }

    foreach ($target in @($targets)) {
        try {
            $null = Get-AlmDeploymentDependencyList -Entry $target.Entry -Label $target.Label
        }
        catch {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = $target.Path; Message = $_.Exception.Message })
        }
    }
    if ($issues.Count -gt 0) {
        # The planner cannot resolve entries with invalid dependsOn shapes, so report
        # those first and avoid repeating the same failure under a generic path.
        return @($issues)
    }

    # Run the planner only when deployment ordering is configured. Otherwise its
    # unrelated entry validation (for example Upsert without matchOn) would turn a
    # dependency check into a broader data validation change.
    $orderingConfigured = @($targets | Where-Object { $_.Entry.Contains('dependsOn') -and $null -ne $_.Entry['dependsOn'] }).Count -gt 0
    if (-not $orderingConfigured -and $Config.Contains('hooks') -and $Config['hooks'] -is [System.Collections.IDictionary]) {
        foreach ($stageValue in @($Config['hooks'].Values)) {
            foreach ($entry in @($stageValue)) {
                if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('dependsOn') -and $null -ne $entry['dependsOn']) {
                    $orderingConfigured = $true
                    break
                }
            }
            if ($orderingConfigured) { break }
        }
    }
    if (-not $orderingConfigured) { return @($issues) }

    try {
        $null = Get-AlmDeploymentPlan -Config $Config
    }
    catch {
        $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'deploymentOrder'; Message = $_.Exception.Message })
    }
    return @($issues)
}

function Test-Alm4dConfigData {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config,
        [Parameter()][hashtable]$VersionProfile = $null
    )
    $issues = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $Config) {
        $issues.Add([pscustomobject]@{ Severity = 'error'; Path = '$'; Message = 'Configuration is empty or missing.' })
        return @($issues)
    }
    if ($null -ne $VersionProfile) {
        if ($VersionProfile.Supported) {
            foreach ($unsupportedKey in @(Get-AlmUnsupportedConfigKey -Config $Config -VersionProfile $VersionProfile)) {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = [string]$unsupportedKey.Key; Message = "Setting '$($unsupportedKey.Key)' is not supported by ALM4Dataverse $($VersionProfile.Label). Upgrade the shared version to use it, or remove the setting." })
            }
        }
        else {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = '$version'; Message = "The configured ALM4Dataverse version '$($VersionProfile.Ref)' is not supported." })
        }
    }
    $provider = [string]$Config['provider']
    if ($provider -and $provider -notin @('GitHub', 'azDO', 'GitLab')) {
        $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'provider'; Message = "Provider must be 'GitHub', 'azDO' or 'GitLab'." })
    }
    if ($provider -and [string]::IsNullOrWhiteSpace([string]$Config['repository'])) {
        $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'repository'; Message = 'A shared repository is required when provider is set.' })
    }
    if ($provider -and [string]::IsNullOrWhiteSpace([string]$Config['ref'])) {
        $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'ref'; Message = 'A shared source ref is required when provider is set.' })
    }
    if ($Config.Contains('cloud') -and [string]$Config['cloud']) {
        $allowedClouds = @('public', 'test', 'preprod', 'usgov', 'usgovhigh', 'usgovdod', 'china')
        if ([string]$Config['cloud'] -notin $allowedClouds) {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'cloud'; Message = "Cloud '$($Config['cloud'])' is not supported." })
        }
    }
    if ($Config.Contains('branches') -and $null -ne $Config['branches'] -and $Config['branches'] -isnot [System.Collections.IDictionary]) {
        $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'branches'; Message = 'branches must be a hashtable keyed by branch name.' })
    }
    elseif ($Config.Contains('branches') -and $Config['branches'] -is [System.Collections.IDictionary]) {
        $owners = @{}
        foreach ($branchName in @($Config['branches'].Keys)) {
            $branch = $Config['branches'][$branchName]
            if ($branch -isnot [System.Collections.IDictionary]) {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = "branches.$branchName"; Message = 'Branch configuration must be a hashtable.' })
                continue
            }
            if ($branch.Contains('deploymentEnvironments') -and $null -ne $branch['deploymentEnvironments']) {
                if ($branch['deploymentEnvironments'] -isnot [System.Collections.IList] -or $branch['deploymentEnvironments'] -is [string]) {
                    $issues.Add([pscustomobject]@{ Severity = 'error'; Path = "branches.$branchName.deploymentEnvironments"; Message = 'deploymentEnvironments must be an array.' })
                }
                else {
                    foreach ($environmentName in @($branch['deploymentEnvironments'])) {
                        $name = [string]$environmentName
                        if ([string]::IsNullOrWhiteSpace($name)) {
                            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = "branches.$branchName.deploymentEnvironments"; Message = 'Deployment environment names cannot be empty.' })
                        }
                        elseif ($owners.ContainsKey($name) -and $owners[$name] -ine [string]$branchName) {
                            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = "branches.$branchName.deploymentEnvironments"; Message = "Deployment environment '$name' is already assigned to branch '$($owners[$name])'." })
                        }
                        else { $owners[$name] = [string]$branchName }
                    }
                }
            }
        }
    }
    if ($Config.Contains('solutions') -and $null -ne $Config['solutions']) {
        if ($Config['solutions'] -isnot [System.Collections.IList] -or $Config['solutions'] -is [string]) {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'solutions'; Message = 'solutions must be an array.' })
        }
        else {
            $seen = @{}
            $index = 0
            foreach ($solution in @($Config['solutions'])) {
                $index++
                if ($solution -isnot [System.Collections.IDictionary]) {
                    $issues.Add([pscustomobject]@{ Severity = 'error'; Path = "solutions[$index]"; Message = 'Each solution must be a hashtable.' })
                    continue
                }
                $name = [string]$solution['name']
                if ([string]::IsNullOrWhiteSpace($name)) {
                    $issues.Add([pscustomobject]@{ Severity = 'error'; Path = "solutions[$index].name"; Message = 'Each solution needs a unique name.' })
                }
                elseif ($seen.ContainsKey($name)) {
                    $issues.Add([pscustomobject]@{ Severity = 'error'; Path = "solutions[$index].name"; Message = "Solution '$name' is listed more than once." })
                }
                else { $seen[$name] = $true }
            }
        }
    }
    if ($Config.Contains('d365Apps') -and $null -ne $Config['d365Apps']) {
        $seen = @{}
        foreach ($app in @($Config['d365Apps'])) {
            $name = if ($app -is [System.Collections.IDictionary]) { [string]$app['uniqueName'] } else { '' }
            if ([string]::IsNullOrWhiteSpace($name)) {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'd365Apps'; Message = 'Each Dynamics 365 app entry needs uniqueName.' })
            }
            elseif ($seen.ContainsKey($name)) {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'd365Apps'; Message = "Dynamics 365 app '$name' is listed more than once." })
            }
            else { $seen[$name] = $true }
        }
    }
    if ($Config.Contains('requiresDataverse') -and $null -ne $Config['requiresDataverse']) {
        try {
            $dataverseRequirement = Get-SetupDataverseRequirementConfiguration -Config $Config
            foreach ($issue in @(Test-SetupDataverseRequirementConfiguration -Configuration $dataverseRequirement)) {
                $issues.Add([pscustomobject]@{
                        Severity = if ([string]$issue.Severity -eq 'Error') { 'error' } else { 'warning' }
                        Path     = 'requiresDataverse'
                        Message  = [string]$issue.Message
                    })
            }
        }
        catch {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'requiresDataverse'; Message = $_.Exception.Message })
        }
    }
    if ($Config.Contains('cmrApps') -and $null -ne $Config['cmrApps']) {
        try {
            $cmrConfiguration = Get-SetupCmrConfiguration -Config $Config
            foreach ($issue in @(Test-SetupCmrConfiguration -Configuration $cmrConfiguration)) {
                $issues.Add([pscustomobject]@{
                        Severity = if ([string]$issue.Severity -eq 'Error') { 'error' } else { 'warning' }
                        Path     = 'cmrApps'
                        Message  = [string]$issue.Message
                    })
            }
        }
        catch {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'cmrApps'; Message = $_.Exception.Message })
        }
    }
    if ($Config.Contains('modules') -and $null -ne $Config['modules']) {
        $seen = @{}
        foreach ($module in @($Config['modules'])) {
            if ($module -isnot [System.Collections.IDictionary]) {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'modules'; Message = 'Each infrastructure module must be a hashtable.' })
                continue
            }
            $type = [string]$module['type']
            if ($type -and $type -notin @('bicep', 'terraform')) {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'modules'; Message = "Infrastructure module type '$type' must be bicep or terraform." })
            }
            $path = [string]$module['path']
            if ([string]::IsNullOrWhiteSpace($path)) {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'modules'; Message = 'Each infrastructure module needs a path.' })
            }
            elseif ($seen.ContainsKey($path)) {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'modules'; Message = "Infrastructure module path '$path' is listed more than once." })
            }
            else { $seen[$path] = $true }
        }
    }
    if ($Config.Contains('usePackageDeployer') -and $null -ne $Config['usePackageDeployer']) {
        $packageDeployerValue = $Config['usePackageDeployer']
        if (-not ($packageDeployerValue -is [string] -and [string]::IsNullOrWhiteSpace($packageDeployerValue)) -and $packageDeployerValue -isnot [bool]) {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'usePackageDeployer'; Message = 'usePackageDeployer must be $true or $false.' })
        }
        elseif ($packageDeployerValue -eq $true -and $Config.Contains('requiresDataverse') -and $Config['requiresDataverse'] -eq $false) {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'usePackageDeployer'; Message = 'usePackageDeployer requires Dataverse; remove it or set requiresDataverse to $true.' })
        }
    }
    if ($Config.Contains('solutionCheck') -and $Config['solutionCheck'] -is [System.Collections.IDictionary] -and $Config['solutionCheck'].Contains('failThreshold')) {
        $threshold = [string]$Config['solutionCheck']['failThreshold']
        if ($threshold -and $threshold -notin @('Critical', 'High', 'Medium', 'Low', 'Informational')) {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'solutionCheck.failThreshold'; Message = "Unknown Solution Checker threshold '$threshold'." })
        }
    }
    if ($Config.Contains('workarounds') -and $null -ne $Config['workarounds']) {
        $workarounds = $Config['workarounds']
        if ($workarounds -isnot [System.Collections.IDictionary]) {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'workarounds'; Message = 'workarounds must be a hashtable.' })
        }
        elseif ($workarounds.Contains('agentFileAttachmentPaths')) {
            $workaroundValue = $workarounds['agentFileAttachmentPaths']
            if ($null -ne $workaroundValue -and -not ($workaroundValue -is [string] -and $workaroundValue -eq '') -and $workaroundValue -isnot [bool]) {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'workarounds.agentFileAttachmentPaths'; Message = 'workarounds.agentFileAttachmentPaths must be $true or $false.' })
            }
        }
    }
    if ($Config.Contains('hooks') -and $null -ne $Config['hooks']) {
        if ($Config['hooks'] -isnot [System.Collections.IDictionary]) {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'hooks'; Message = 'hooks must be a hashtable of stage names to script lists.' })
        }
        else {
            # Use the runtime stage catalogue so a stage accepted by deployment is
            # never reported as unknown here.
            foreach ($stage in @($Config['hooks'].Keys)) {
                if (-not (Get-AlmHookStageOperation -Stage ([string]$stage))) {
                    $issues.Add([pscustomobject]@{ Severity = 'warning'; Path = "hooks.$stage"; Message = "Hook stage '$stage' is not recognized by the runtime and is preserved." })
                }
            }
            try {
                $null = Get-AlmNormalizedHookEntry -Config $Config
            }
            catch {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'hooks'; Message = $_.Exception.Message })
            }
        }
    }
    if ($Config.Contains('dataJobs') -and $null -ne $Config['dataJobs']) {
        $dataJobs = $Config['dataJobs']
        if ($dataJobs -isnot [System.Collections.IDictionary]) {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'dataJobs'; Message = 'dataJobs must be a hashtable.' })
        }
        elseif ($dataJobs.Contains('maxParallel') -and $null -ne $dataJobs['maxParallel']) {
            $maxParallel = $dataJobs['maxParallel']
            if ($maxParallel -isnot [int] -or $maxParallel -lt 1 -or $maxParallel -gt 8) {
                $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'dataJobs.maxParallel'; Message = 'dataJobs.maxParallel must be an integer between 1 and 8.' })
            }
        }
    }
    foreach ($deploymentOrderIssue in @(Get-Alm4dDeploymentOrderIssue -Config $Config)) {
        $issues.Add($deploymentOrderIssue)
    }
    if ($Config.Contains('fabric') -or $Config.Contains('fabricCliVersion')) {
        try {
            $fabricConfiguration = Get-SetupFabricConfiguration -Config $Config
            foreach ($issue in @(Test-SetupFabricConfiguration -Configuration $fabricConfiguration)) {
                $issues.Add([pscustomobject]@{ Severity = ([string]$issue.Severity).ToLowerInvariant(); Path = 'fabric'; Message = [string]$issue.Message })
            }
        }
        catch {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'fabric'; Message = $_.Exception.Message })
        }
    }
    if ($Config.Contains('warningSuppressions') -and $null -ne $Config['warningSuppressions']) {
        foreach ($warningSuppressionIssue in @(Get-AlmWarningSuppressionIssue -Configuration $Config)) {
            $issues.Add([pscustomobject]@{
                    Severity = [string]$warningSuppressionIssue.Severity
                    Path     = [string]$warningSuppressionIssue.Path
                    Message  = [string]$warningSuppressionIssue.Message
                })
        }
    }
    if ($Config.Contains('warningErrors') -and $null -ne $Config['warningErrors']) {
        foreach ($warningErrorIssue in @(Get-AlmWarningErrorIssue -Configuration $Config)) {
            $issues.Add([pscustomobject]@{
                    Severity = [string]$warningErrorIssue.Severity
                    Path     = [string]$warningErrorIssue.Path
                    Message  = [string]$warningErrorIssue.Message
                })
        }
    }
    if ($Config.Contains('staticAnalysis') -and $null -ne $Config['staticAnalysis']) {
        try {
            # Validate the merged settings so a partial application override still inherits
            # the shared ecosystem requirements from alm-config-defaults.psd1.
            $effectiveConfig = Get-Alm4dEffectiveConfig -Config $Config
            $null = Get-AlmStaticAnalysisSettings -Config $effectiveConfig
        }
        catch {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'staticAnalysis'; Message = $_.Exception.Message })
        }
    }
    if ($Config.Contains('playwright') -and $null -ne $Config['playwright']) {
        try {
            $playwrightConfiguration = Get-AlmPlaywrightTestConfiguration -Config $Config
            if ($playwrightConfiguration.Enabled -and @($playwrightConfiguration.Accounts).Count -eq 0) {
                $issues.Add([pscustomobject]@{ Severity = 'warning'; Path = 'playwright.accounts'; Message = 'Playwright UI tests are enabled but no account slots are configured.' })
            }
            if ($playwrightConfiguration.Enabled -and $playwrightConfiguration.EnvironmentMode -eq 'OptIn' -and @($playwrightConfiguration.Environments).Count -eq 0) {
                $issues.Add([pscustomobject]@{ Severity = 'warning'; Path = 'playwright.environments'; Message = 'Playwright UI tests are enabled in OptIn mode but no environments are selected.' })
            }
        }
        catch {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'playwright'; Message = $_.Exception.Message })
        }
    }
    if ($Config.Contains('deploymentAssurance')) {
        try {
            $assuranceConfiguration = Get-SetupDeploymentAssuranceConfiguration -Config $Config
            $knownAssuranceEnvironments = @(Get-SetupDeploymentAssuranceKnownEnvironmentNameFromConfig -Config $Config)
            foreach ($issue in @(Test-SetupDeploymentAssuranceConfiguration -Configuration $assuranceConfiguration -KnownEnvironments $knownAssuranceEnvironments)) {
                $issues.Add([pscustomobject]@{ Severity = ([string]$issue.Severity).ToLowerInvariant(); Path = 'deploymentAssurance'; Message = [string]$issue.Message })
            }
        }
        catch {
            $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'deploymentAssurance'; Message = $_.Exception.Message })
        }
    }
    if ($Config.Contains('environmentValueSources') -and $null -ne $Config['environmentValueSources']) {
        foreach ($issue in @(Get-SetupEnvironmentValueSourceIssue -Sources $Config['environmentValueSources'])) {
            $issues.Add([pscustomobject]@{
                    Severity = if ([string]$issue.Severity -eq 'Error') { 'error' } else { 'warning' }
                    Path     = 'environmentValueSources'
                    Message  = [string]$issue.Message
                })
        }
    }
    return @($issues)
}

function Get-Alm4dConfigFileHash {
    param([AllowEmptyString()][string]$Text)
    $bytes = [System.Text.Encoding]::UTF8.GetBytes([string]$Text)
    $hash = [System.Security.Cryptography.SHA256]::HashData($bytes)
    return [Convert]::ToHexString($hash).ToLowerInvariant()
}

function Read-Alm4dConfigValue {
    param([Parameter(Mandatory)][string]$Path, [object]$Default = $null)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $Default }
    $target = @{ Path = Split-Path -Parent $Path; ConfigPath = $Path; ConfigText = (Get-Content -LiteralPath $Path -Raw); Config = (Get-AlmConfigForSetup -ConfigPath $Path) }
    return $target.Config
}
