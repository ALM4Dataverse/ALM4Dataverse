. (Join-Path $PSScriptRoot 'ci-output.ps1')
. (Join-Path $PSScriptRoot 'rest.ps1')

function Get-AlmD365AppPropertyValue {
    <#
    .SYNOPSIS
        Reads a property from a dictionary or a PowerShell response object.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$InputObject,
        [Parameter(Mandatory)][string[]]$Name
    )

    if ($null -eq $InputObject) { return $null }
    foreach ($candidateName in $Name) {
        if ($InputObject -is [System.Collections.IDictionary]) {
            if ($InputObject.Contains($candidateName)) { return $InputObject[$candidateName] }
            continue
        }
        $property = $InputObject.PSObject.Properties[$candidateName]
        if ($null -ne $property) { return $property.Value }
    }
    return $null
}

function ConvertTo-AlmD365AppVersion {
    <#
    .SYNOPSIS
        Validates and parses a numeric Dynamics 365 app package version.
    .PARAMETER Version
        A two-to-four-part numeric version such as 1.0.0.4.
    .PARAMETER Context
        Description used in validation errors.
    #>
    [CmdletBinding()]
    [OutputType([version])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Version,
        [Parameter()][string]$Context = 'Dynamics 365 app version'
    )

    $parsedVersion = $null
    if ($Version -notmatch '^\d+(?:\.\d+){1,3}$' -or
        -not [version]::TryParse($Version, [ref]$parsedVersion)) {
        throw "$Context '$Version' is invalid. Use a numeric version with two to four parts, for example '1.0.0.4'."
    }
    return $parsedVersion
}

function Compare-AlmD365AppVersion {
    <#
    .SYNOPSIS
        Compares two numeric Dynamics 365 app package versions.
    .OUTPUTS
        A negative number when Left is older, zero when equal, or a positive number when newer.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][string]$Left,
        [Parameter(Mandatory)][string]$Right
    )

    $leftVersion = ConvertTo-AlmD365AppVersion -Version $Left -Context 'Left Dynamics 365 app version'
    $rightVersion = ConvertTo-AlmD365AppVersion -Version $Right -Context 'Right Dynamics 365 app version'
    return $leftVersion.CompareTo($rightVersion)
}

function Get-AlmD365AppConfiguration {
    <#
    .SYNOPSIS
        Reads and validates configured Dynamics 365 app minimum versions.
    .DESCRIPTION
        Minimum versions may be omitted before EXPORT, which fills them from the
        connected development environment. BUILD, DEPLOY and analysis require each
        configured app to have a minimum version.
    .PARAMETER Config
        Merged ALM configuration.
    .PARAMETER RequireMinimumVersion
        Fails when an app has no minimum version.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][switch]$RequireMinimumVersion
    )

    if ($Config.Contains('d365Apps')) {
        $value = $Config['d365Apps']
    }
    else {
        $value = @()
    }
    if ($null -eq $value) { return @() }
    if ($value -is [System.Collections.IDictionary] -or
        $value -is [string] -or
        $value -isnot [System.Collections.IEnumerable]) {
        throw 'd365Apps must be an array of hashtables.'
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $apps = [System.Collections.Generic.List[object]]::new()
    $index = 0
    foreach ($entry in $value) {
        $index++
        if ($entry -isnot [System.Collections.IDictionary]) {
            throw "d365Apps entry $index must be a hashtable."
        }
        foreach ($key in $entry.Keys) {
            if ([string]$key -notin @('uniqueName', 'minimumVersion')) {
                throw "d365Apps entry $index has unsupported property '$key'. Supported properties are uniqueName and minimumVersion."
            }
        }

        $uniqueName = [string](Get-AlmD365AppPropertyValue -InputObject $entry -Name @('uniqueName'))
        if ([string]::IsNullOrWhiteSpace($uniqueName) -or $uniqueName -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]*$') {
            throw "d365Apps entry $index must have a package uniqueName containing only letters, numbers, '.', '_' or '-'."
        }
        if (-not $seen.Add($uniqueName)) {
            throw "d365Apps contains duplicate package uniqueName '$uniqueName'."
        }

        $minimumVersion = [string](Get-AlmD365AppPropertyValue -InputObject $entry -Name @('minimumVersion'))
        if ([string]::IsNullOrWhiteSpace($minimumVersion)) {
            if ($RequireMinimumVersion) {
                throw "d365Apps package '$uniqueName' has no minimumVersion. Run EXPORT from its development environment or set minimumVersion explicitly."
            }
            $minimumVersion = $null
        }
        else {
            $minimumVersion = $minimumVersion.Trim()
            $null = ConvertTo-AlmD365AppVersion -Version $minimumVersion -Context "d365Apps package '$uniqueName' minimumVersion"
        }

        $apps.Add([pscustomobject]@{
            UniqueName     = $uniqueName
            MinimumVersion = $minimumVersion
        })
    }

    return $apps.ToArray()
}

function Get-AlmD365AppApiUrl {
    <#
    .SYNOPSIS
        Returns the Power Platform API base URL for the cloud that owns this run.
    .DESCRIPTION
        Prefers the cloud resolved when the pipeline connected so app package calls
        reach the same sovereign endpoint as Get-PowerPlatformApiAccessToken. Falls
        back to the configured or public cloud, and removes a trailing slash so
        callers can append an absolute path. The result is data-only so package
        helpers stay testable without network access.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
    return ([string]$cloud.PowerPlatformApiUrl).TrimEnd('/')
}

function Get-AlmD365AppPackageList {
    <#
    .SYNOPSIS
        Reads the installed or available Dynamics 365 app packages for an environment.
    .PARAMETER State
        Installed returns current packages; NotInstalled returns installable packages and updates.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][ValidateSet('Installed', 'NotInstalled')][string]$State,
        [Parameter(Mandatory)][string]$AccessToken
    )

    $escapedEnvironmentId = [System.Uri]::EscapeDataString($EnvironmentId)
    $apiUrl = Get-AlmD365AppApiUrl
    $uri = "$apiUrl/appmanagement/environments/$escapedEnvironmentId/applicationPackages?appInstallState=$State&api-version=2024-10-01"
    $response = Invoke-AlmRestMethod -Uri $uri -Method Get -Headers @{
        Authorization = "Bearer $AccessToken"
    } -TimeoutSec 30
    $rows = Get-AlmD365AppPropertyValue -InputObject $response -Name @('value')
    if ($null -eq $rows) {
        throw "The Power Platform app-management API returned no '$State' package list for environment '$EnvironmentId'."
    }

    $packages = [System.Collections.Generic.List[object]]::new()
    foreach ($row in @($rows)) {
        $uniqueName = [string](Get-AlmD365AppPropertyValue -InputObject $row -Name @('uniqueName', 'packageUniqueName', 'applicationUniqueName'))
        if ([string]::IsNullOrWhiteSpace($uniqueName)) {
            Write-AlmCiWarning "Ignoring a Dynamics 365 app package without a unique name in state '$State'."
            continue
        }
        $lastOperation = Get-AlmD365AppPropertyValue -InputObject $row -Name @('lastOperation')
        $packageState = [string](Get-AlmD365AppPropertyValue -InputObject $row -Name @('state'))
        if ([string]::IsNullOrWhiteSpace($packageState)) {
            $packageState = [string](Get-AlmD365AppPropertyValue -InputObject $lastOperation -Name @('state'))
        }
        $packages.Add([pscustomobject]@{
            UniqueName          = $uniqueName
            Version             = [string](Get-AlmD365AppPropertyValue -InputObject $row -Name @('version', 'packageVersion'))
            State               = $packageState
            CustomHandleUpgrade = [bool](Get-AlmD365AppPropertyValue -InputObject $row -Name @('customHandleUpgrade'))
            Error               = [string](Get-AlmD365AppPropertyValue -InputObject (Get-AlmD365AppPropertyValue -InputObject $row -Name @('errorDetails', 'lastError')) -Name @('message'))
        })
    }
    return $packages.ToArray()
}

function Get-AlmD365AppPackageInventory {
    <#
    .SYNOPSIS
        Reads installed and installable Dynamics 365 app package versions.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][string]$AccessToken
    )

    return [pscustomobject]@{
        Installed = @(Get-AlmD365AppPackageList -EnvironmentId $EnvironmentId -State Installed -AccessToken $AccessToken)
        Available = @(Get-AlmD365AppPackageList -EnvironmentId $EnvironmentId -State NotInstalled -AccessToken $AccessToken)
    }
}

function Get-AlmD365AppEnvironmentContext {
    <#
    .SYNOPSIS
        Resolves the Power Platform API token and environment ID for the connected Dataverse organization.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $accessToken = Get-PowerPlatformApiAccessToken
    $whoAmI = Get-DataverseWhoAmI
    $organizationId = [string]$whoAmI.OrganizationId
    if ([string]::IsNullOrWhiteSpace($organizationId)) {
        throw 'Dataverse WhoAmI returned no organization ID; cannot resolve the Dynamics 365 app environment.'
    }
    $environmentId = Resolve-PowerPlatformEnvironmentId `
        -OrganizationId $organizationId `
        -AccessToken $accessToken `
        -DataverseUrl $env:DATAVERSE_URL
    return [pscustomobject]@{
        EnvironmentId = $environmentId
        AccessToken   = $accessToken
    }
}

function Get-AlmD365AppDeploymentPlan {
    <#
    .SYNOPSIS
        Compares configured minimum versions with installed and installable packages.
    .DESCRIPTION
        Returns Satisfied, Ready, or a blocking status for every required app.
        This function is read-only and performs no installation.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][object[]]$Applications,
        [Parameter()][object[]]$Installed = @(),
        [Parameter()][object[]]$Available = @()
    )

    $plan = [System.Collections.Generic.List[object]]::new()
    foreach ($app in $Applications) {
        $uniqueName = [string]$app.UniqueName
        $minimumVersion = [string]$app.MinimumVersion
        if ([string]::IsNullOrWhiteSpace($minimumVersion)) {
            throw "d365Apps package '$uniqueName' has no minimumVersion."
        }
        $null = ConvertTo-AlmD365AppVersion -Version $minimumVersion -Context "d365Apps package '$uniqueName' minimumVersion"
        $currentPackage = @($Installed | Where-Object { [string]$_.UniqueName -ieq $uniqueName } | Select-Object -First 1)
        $availablePackages = @($Available | Where-Object { [string]$_.UniqueName -ieq $uniqueName })
        $current = if ($currentPackage.Count -gt 0) { $currentPackage[0] } else { $null }
        $target = $null
        foreach ($package in $availablePackages) {
            $packageVersion = [string](Get-AlmD365AppPropertyValue -InputObject $package -Name @('Version'))
            if ([string]::IsNullOrWhiteSpace($packageVersion)) { continue }
            $null = ConvertTo-AlmD365AppVersion -Version $packageVersion -Context "Available version for D365 app '$uniqueName'"
            $targetVersionForCompare = [string](Get-AlmD365AppPropertyValue -InputObject $target -Name @('Version'))
            if ($null -eq $target -or (Compare-AlmD365AppVersion -Left $packageVersion -Right $targetVersionForCompare) -gt 0) {
                $target = $package
            }
        }

        $currentVersion = [string](Get-AlmD365AppPropertyValue -InputObject $current -Name @('Version'))
        if ([string]::IsNullOrWhiteSpace($currentVersion)) {
            $currentVersion = $null
        }
        $targetVersion = [string](Get-AlmD365AppPropertyValue -InputObject $target -Name @('Version'))
        if ([string]::IsNullOrWhiteSpace($targetVersion)) {
            $targetVersion = $null
        }
        $currentState = [string](Get-AlmD365AppPropertyValue -InputObject $current -Name @('State'))
        $currentCustomUpgrade = [bool](Get-AlmD365AppPropertyValue -InputObject $current -Name @('CustomHandleUpgrade'))
        $targetCustomUpgrade = [bool](Get-AlmD365AppPropertyValue -InputObject $target -Name @('CustomHandleUpgrade'))
        if ($null -eq $current) {
            $currentVersion = $null
            $currentCustomUpgrade = $false
        }
        if ($null -eq $target) {
            $targetVersion = $null
            $targetCustomUpgrade = $false
        }
        $operation = 'None'
        $status = 'Satisfied'
        $reason = ''
        if ($null -ne $current -and $null -eq $currentVersion) {
            $status = 'Unassessed'
            $reason = 'The installed package has no readable version.'
        }
        elseif ($null -ne $currentVersion -and (Compare-AlmD365AppVersion -Left $currentVersion -Right $minimumVersion) -ge 0) {
            $reason = "Installed version $currentVersion meets the minimum."
        }
        elseif ($null -ne $current -and $currentState -match '^(InstallRequested|InstallScheduled|Installing|InstallRetrying|Uninstalling)$') {
            $status = 'Busy'
            $reason = "The package is currently in state '$currentState'."
        }
        elseif ($null -eq $target) {
            $status = 'Unavailable'
            $reason = 'No installable version of this app is available in the target environment.'
        }
        elseif ((Compare-AlmD365AppVersion -Left $targetVersion -Right $minimumVersion) -lt 0) {
            $status = 'Unavailable'
            $reason = "The newest available version $targetVersion is below the required minimum $minimumVersion."
        }
        elseif ($null -ne $currentVersion -and (Compare-AlmD365AppVersion -Left $targetVersion -Right $currentVersion) -le 0) {
            $status = 'Unavailable'
            $reason = "The available version $targetVersion cannot raise the installed version $currentVersion to the required minimum."
        }
        elseif ($null -ne $current -and ($currentCustomUpgrade -or $targetCustomUpgrade)) {
            $status = 'CustomUpgradeRequired'
            $reason = 'This app uses a custom upgrade path and will not be upgraded automatically.'
        }
        else {
            $status = 'Ready'
            $operation = if ($null -eq $current) { 'Install' } else { 'Upgrade' }
            $reason = if ($null -eq $current) {
                "Install version $targetVersion to meet the minimum $minimumVersion."
            } else {
                "Upgrade from $currentVersion to $targetVersion to meet the minimum $minimumVersion."
            }
        }

        $plan.Add([pscustomobject]@{
            UniqueName     = $uniqueName
            MinimumVersion = $minimumVersion
            CurrentVersion = $currentVersion
            AvailableVersion = $targetVersion
            Operation      = $operation
            Status         = $status
            Reason         = $reason
        })
    }
    return $plan.ToArray()
}

function Invoke-AlmD365AppPackageInstall {
    <#
    .SYNOPSIS
        Installs or upgrades one Dynamics 365 app and verifies its installed version.
    .DESCRIPTION
        The Power Platform API installs the newest version available for the app.
        This function polls the operation and verifies that the installed version
        meets the requested minimum before returning.
    .PARAMETER TimeoutSeconds
        Maximum time to wait for this app operation.
    .PARAMETER PollIntervalSeconds
        Delay between status reads.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][string]$UniqueName,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter()][ValidateRange(1, 2147483647)][int]$TimeoutSeconds = 10800,
        [Parameter()][ValidateRange(0, 3600)][int]$PollIntervalSeconds = 15
    )

    $escapedEnvironmentId = [System.Uri]::EscapeDataString($EnvironmentId)
    $escapedUniqueName = [System.Uri]::EscapeDataString($UniqueName)
    $baseUri = "$(Get-AlmD365AppApiUrl)/appmanagement/environments/$escapedEnvironmentId"
    $headers = @{ Authorization = "Bearer $AccessToken" }
    $installResponse = Invoke-AlmRestMethod `
        -Uri "$baseUri/applicationPackages/$escapedUniqueName/install?api-version=2024-10-01" `
        -Method Post `
        -Headers $headers `
        -ContentType 'application/json' `
        -Body '{}' `
        -TimeoutSec 30
    $lastOperation = Get-AlmD365AppPropertyValue -InputObject $installResponse -Name @('lastOperation')
    $operationId = [string](Get-AlmD365AppPropertyValue -InputObject $lastOperation -Name @('operationId'))
    if ([string]::IsNullOrWhiteSpace($operationId)) {
        $operationId = [string](Get-AlmD365AppPropertyValue -InputObject $installResponse -Name @('operationId'))
    }

    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ($true) {
        $operationStatus = ''
        $operationMessage = ''
        if (-not [string]::IsNullOrWhiteSpace($operationId)) {
            $escapedOperationId = [System.Uri]::EscapeDataString($operationId)
            $operation = Invoke-AlmRestMethod `
                -Uri "$baseUri/operations/$escapedOperationId`?api-version=2024-10-01" `
                -Method Get `
                -Headers $headers `
                -TimeoutSec 30
            $operationStatus = [string](Get-AlmD365AppPropertyValue -InputObject $operation -Name @('status', 'state'))
            $operationError = Get-AlmD365AppPropertyValue -InputObject $operation -Name @('error')
            $operationMessage = [string](Get-AlmD365AppPropertyValue -InputObject $operationError -Name @('message'))
            if ([string]::IsNullOrWhiteSpace($operationMessage)) {
                $operationMessage = [string](Get-AlmD365AppPropertyValue -InputObject $operation -Name @('statusMessage'))
            }
            if ($operationStatus -ieq 'Failed' -or $operationStatus -ieq 'Canceled') {
                throw "Installing Dynamics 365 app '$UniqueName' failed with status '$operationStatus'. $operationMessage"
            }
            if ($operationStatus -ieq 'Succeeded') { break }
        }
        else {
            $installed = @(Get-AlmD365AppPackageList -EnvironmentId $EnvironmentId -State Installed -AccessToken $AccessToken)
            $package = $installed | Where-Object { $_.UniqueName -ieq $UniqueName } | Select-Object -First 1
            if ($null -ne $package) {
                # Surface a terminal failure even when the package reports no version;
                # otherwise an unreadable failed install waits for the full timeout.
                if ([string]$package.State -match 'Failed$') {
                    throw "Installing Dynamics 365 app '$UniqueName' failed in state '$($package.State)': $($package.Error)"
                }
                if (-not [string]::IsNullOrWhiteSpace([string]$package.Version)) {
                    $versionComparison = Compare-AlmD365AppVersion -Left ([string]$package.Version) -Right $MinimumVersion
                    if ($versionComparison -ge 0) { return $package }
                }
            }
        }

        if ([DateTime]::UtcNow -ge $deadline) {
            throw "Timed out after $TimeoutSeconds seconds waiting for Dynamics 365 app '$UniqueName' to reach minimum version '$MinimumVersion'."
        }
        if ($PollIntervalSeconds -gt 0) {
            Start-Sleep -Seconds $PollIntervalSeconds
        }
    }

    $installedPackages = @(Get-AlmD365AppPackageList -EnvironmentId $EnvironmentId -State Installed -AccessToken $AccessToken)
    $installedPackage = $installedPackages | Where-Object { $_.UniqueName -ieq $UniqueName } | Select-Object -First 1
    if ($null -eq $installedPackage -or [string]::IsNullOrWhiteSpace([string]$installedPackage.Version)) {
        throw "The install operation for Dynamics 365 app '$UniqueName' succeeded, but its installed version could not be read."
    }
    if ((Compare-AlmD365AppVersion -Left ([string]$installedPackage.Version) -Right $MinimumVersion) -lt 0) {
        throw "The install operation for Dynamics 365 app '$UniqueName' completed at version '$($installedPackage.Version)', below the required minimum '$MinimumVersion'."
    }
    return $installedPackage
}

function Invoke-AlmD365AppDeployment {
    <#
    .SYNOPSIS
        Applies configured Dynamics 365 app minimum versions before solution deployment.
    .DESCRIPTION
        Resolves every required app before making any app changes. If one requirement
        cannot be met, deployment stops before installing any app package.
    .PARAMETER TimeoutSeconds
        Maximum wait time for each app package installation.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Applications,
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter()][ValidateRange(1, 2147483647)][int]$TimeoutSeconds = 10800
    )

    if ($Applications.Count -eq 0) { return }
    $inventory = Get-AlmD365AppPackageInventory -EnvironmentId $EnvironmentId -AccessToken $AccessToken
    $plan = @(Get-AlmD365AppDeploymentPlan -Applications $Applications -Installed $inventory.Installed -Available $inventory.Available)
    $blocked = @($plan | Where-Object Status -notin @('Satisfied', 'Ready'))
    if ($blocked.Count -gt 0) {
        $details = @($blocked | ForEach-Object { "$($_.UniqueName): $($_.Reason)" }) -join '; '
        throw "Dynamics 365 app minimum versions cannot be met; no app packages were installed. $details"
    }

    foreach ($item in $plan | Where-Object Status -eq 'Ready') {
        Write-AlmCiSection "$($item.Operation) Dynamics 365 app '$($item.UniqueName)' ($($item.Reason))"
        $null = Invoke-AlmD365AppPackageInstall `
            -EnvironmentId $EnvironmentId `
            -UniqueName $item.UniqueName `
            -MinimumVersion $item.MinimumVersion `
            -AccessToken $AccessToken `
            -TimeoutSeconds $TimeoutSeconds
    }
}

function ConvertTo-AlmD365AppConfigurationLiteral {
    <#
    .SYNOPSIS
        Serializes Dynamics 365 app declarations as PowerShell data syntax.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object[]]$Applications,
        [Parameter(Mandatory)][string]$LineEnding
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('@(')
    foreach ($app in $Applications) {
        $lines.Add('        @{')
        $uniqueName = ([string]$app.UniqueName).Replace("'", "''")
        $lines.Add("            uniqueName = '$uniqueName'")
        if (-not [string]::IsNullOrWhiteSpace([string]$app.MinimumVersion)) {
            $minimumVersion = ([string]$app.MinimumVersion).Replace("'", "''")
            $lines.Add("            minimumVersion = '$minimumVersion'")
        }
        $lines.Add('        }')
    }
    $lines.Add('    )')
    return $lines -join $LineEnding
}

function Set-AlmD365AppConfigurationInFile {
    <#
    .SYNOPSIS
        Writes Dynamics 365 app declarations into alm-config.psd1.
    .DESCRIPTION
        Replaces only the d365Apps value or inserts it at the root, preserving other
        configuration values and comments.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][object[]]$Applications
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update Dynamics 365 app minimum versions')) {
        return $false
    }
    $configContent = Get-Content -LiteralPath $ConfigPath -Raw -ErrorAction Stop
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($configContent, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        throw "Could not parse alm-config.psd1 '$ConfigPath': $($parseErrors[0].Message)"
    }
    $rootHashtable = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.HashtableAst]
        }, $false)
    if ($null -eq $rootHashtable) {
        throw "Could not find the root hashtable in '$ConfigPath'."
    }

    $lineEnding = if ($configContent -match "`r`n") { "`r`n" } else { "`n" }
    $literal = ConvertTo-AlmD365AppConfigurationLiteral -Applications $Applications -LineEnding $lineEnding
    $entry = $rootHashtable.KeyValuePairs | Where-Object {
        $keyText = $_.Item1.Extent.Text.Trim().Trim("'").Trim('"')
        $keyText -ieq 'd365Apps'
    } | Select-Object -First 1
    if ($null -ne $entry) {
        $start = $entry.Item2.Extent.StartOffset
        $updatedContent = $configContent.Substring(0, $start) + $literal + $configContent.Substring($entry.Item2.Extent.EndOffset)
    }
    else {
        $insertAt = $rootHashtable.Extent.EndOffset - 1
        $prefix = if ($insertAt -gt 0 -and $configContent[$insertAt - 1] -ne "`n") { $lineEnding } else { '' }
        $insert = "${prefix}    d365Apps = $literal$lineEnding"
        $updatedContent = $configContent.Insert($insertAt, $insert)
    }
    if ($updatedContent -ceq $configContent) { return $false }
    [System.IO.File]::WriteAllText($ConfigPath, $updatedContent, [System.Text.UTF8Encoding]::new($false))
    return $true
}

function Export-AlmD365AppMinimumVersion {
    <#
    .SYNOPSIS
        Fills omitted Dynamics 365 app minimum versions from the connected development environment.
    .DESCRIPTION
        Existing explicit minimum versions remain unchanged. Missing versions are read
        from installed development packages and persisted into the application config
        so BUILD artifacts carry the exported values.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$SourceDirectory
    )

    $applications = @(Get-AlmD365AppConfiguration -Config $Config)
    $toDiscover = @($applications | Where-Object { [string]::IsNullOrWhiteSpace([string]$_.MinimumVersion) })
    if ($toDiscover.Count -eq 0) { return $applications }

    $context = Get-AlmD365AppEnvironmentContext
    $inventory = Get-AlmD365AppPackageInventory -EnvironmentId $context.EnvironmentId -AccessToken $context.AccessToken
    foreach ($app in $toDiscover) {
        $installed = $inventory.Installed | Where-Object { $_.UniqueName -ieq $app.UniqueName } | Select-Object -First 1
        if ($null -eq $installed) {
            throw "Cannot export a minimum version for Dynamics 365 app '$($app.UniqueName)': it is not installed in the connected development environment."
        }
        if ([string]::IsNullOrWhiteSpace([string]$installed.Version)) {
            throw "Cannot export a minimum version for Dynamics 365 app '$($app.UniqueName)': the development environment returned no installed version."
        }
        $null = ConvertTo-AlmD365AppVersion -Version ([string]$installed.Version) -Context "Development version for D365 app '$($app.UniqueName)'"
        $app.MinimumVersion = [string]$installed.Version
        Write-Host "Exported Dynamics 365 app '$($app.UniqueName)' minimum version $($app.MinimumVersion) from development."
    }

    $configPath = Join-Path $SourceDirectory 'alm-config.psd1'
    $null = Set-AlmD365AppConfigurationInFile -ConfigPath $configPath -Applications $applications
    $Config['d365Apps'] = @(
        foreach ($app in $applications) {
            [ordered]@{
                uniqueName = [string]$app.UniqueName
                minimumVersion = [string]$app.MinimumVersion
            }
        }
    )
    return $applications
}
