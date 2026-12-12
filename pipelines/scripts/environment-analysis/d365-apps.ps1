function Get-AnalysisD365AppDrift {
    <#
    .SYNOPSIS
        Compares installed Dynamics 365 app versions with the last deployed requirements.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][object[]]$Applications = @(),
        [Parameter()][object[]]$Installed = @(),
        [Parameter()][AllowEmptyString()][string]$ReadFailure = ''
    )

    $operations = [System.Collections.Generic.List[object]]::new()
    $findings = [System.Collections.Generic.List[object]]::new()
    foreach ($app in $Applications) {
        $uniqueName = [string](Get-AlmD365AppPropertyValue -InputObject $app -Name @('UniqueName'))
        $current = $Installed | Where-Object {
            [string](Get-AlmD365AppPropertyValue -InputObject $_ -Name @('UniqueName')) -ieq $uniqueName
        } | Select-Object -First 1
        $operation = 'AtOrAboveMinimum'
        $status = 'Assessed'
        $reason = ''
        $currentVersion = if ($null -ne $current) {
            [string](Get-AlmD365AppPropertyValue -InputObject $current -Name @('Version'))
        } else {
            $null
        }

        if (-not [string]::IsNullOrWhiteSpace($ReadFailure)) {
            $operation = 'Unassessed'
            $status = 'Unassessed'
            $reason = $ReadFailure
        }
        elseif ($null -eq $current) {
            $operation = 'Missing'
            $reason = 'The app required by the last deployment is not installed.'
        }
        elseif ([string]::IsNullOrWhiteSpace($currentVersion)) {
            $operation = 'Unassessed'
            $status = 'Unassessed'
            $reason = 'The installed package has no readable version.'
        }
        else {
            try {
                $minimumVersion = [string](Get-AlmD365AppPropertyValue -InputObject $app -Name @('MinimumVersion'))
                if ((Compare-AlmD365AppVersion -Left $currentVersion -Right $minimumVersion) -lt 0) {
                    $operation = 'BelowMinimum'
                    $reason = "Installed version $currentVersion is below the required minimum $minimumVersion."
                }
            }
            catch {
                $operation = 'Unassessed'
                $status = 'Unassessed'
                $reason = $_.Exception.Message
            }
        }

        $record = [pscustomobject]@{
            UniqueName     = [string]$app.UniqueName
            MinimumVersion = [string]$app.MinimumVersion
            CurrentVersion = $currentVersion
            Operation      = $operation
            Status         = $status
            Reason         = $reason
        }
        $operations.Add($record)
        if ($operation -in @('Missing', 'BelowMinimum')) {
            $findings.Add($record)
        }
    }

    $overallStatus = if ($Applications.Count -eq 0) {
        'NotConfigured'
    }
    elseif (@($operations | Where-Object Status -eq 'Unassessed').Count -gt 0) {
        'PartiallyAssessed'
    }
    else {
        'Assessed'
    }
    return [pscustomobject]@{
        Status     = $overallStatus
        Operations = $operations.ToArray()
        Findings   = $findings.ToArray()
    }
}

function Get-AnalysisD365AppsImpact {
    <#
    .SYNOPSIS
        Assesses Dynamics 365 app drift and the app operations needed by a proposed deployment.
    .DESCRIPTION
        Reads the target package inventory once and evaluates the last deployed minimum
        versions for drift and the proposed minimum versions for deployment impact.
        Read failures are retained as explicit unassessed records in the report.
    .PARAMETER HasBaseline
        Indicates that a successful deployment artifact is available for drift comparison.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][object[]]$CandidateApplications = @(),
        [Parameter()][object[]]$BaselineApplications = @(),
        [Parameter()][bool]$HasBaseline
    )

    $drift = if (-not $HasBaseline) {
        [pscustomobject]@{ Status = 'NotAssessed'; Operations = @(); Findings = @(); Reason = 'No last-deployed build is recorded.' }
    }
    elseif ($BaselineApplications.Count -eq 0) {
        [pscustomobject]@{ Status = 'NotConfigured'; Operations = @(); Findings = @(); Reason = '' }
    }
    else {
        $null
    }
    $impact = if ($CandidateApplications.Count -eq 0) {
        [pscustomobject]@{ Status = 'NotConfigured'; Operations = @(); Reason = '' }
    }
    else {
        $null
    }
    if ($null -ne $drift -and $null -ne $impact) {
        return [pscustomobject]@{ Drift = $drift; DeploymentImpact = $impact }
    }

    $inventory = $null
    $readFailure = ''
    try {
        $context = Get-AlmD365AppEnvironmentContext
        $inventory = Get-AlmD365AppPackageInventory -EnvironmentId $context.EnvironmentId -AccessToken $context.AccessToken
    }
    catch {
        $readFailure = "Could not read Dynamics 365 app package versions: $($_.Exception.Message)"
    }

    $installedPackages = @()
    $availablePackages = @()
    if ($null -ne $inventory) {
        $installedPackages = @($inventory.Installed)
        $availablePackages = @($inventory.Available)
    }
    if ($null -eq $drift) {
        $drift = Get-AnalysisD365AppDrift `
            -Applications $BaselineApplications `
            -Installed $installedPackages `
            -ReadFailure $readFailure
        $drift | Add-Member -NotePropertyName Reason -NotePropertyValue $readFailure
    }

    if ($null -eq $impact) {
        $impactOperations = [System.Collections.Generic.List[object]]::new()
        if (-not [string]::IsNullOrWhiteSpace($readFailure)) {
            foreach ($app in $CandidateApplications) {
                $impactOperations.Add([pscustomobject]@{
                    UniqueName       = [string]$app.UniqueName
                    MinimumVersion   = [string]$app.MinimumVersion
                    CurrentVersion   = $null
                    AvailableVersion = $null
                    Operation        = 'Unassessed'
                    Status           = 'Unassessed'
                    Reason           = $readFailure
                })
            }
        }
        else {
            try {
                $plan = @(Get-AlmD365AppDeploymentPlan `
                        -Applications $CandidateApplications `
                        -Installed $installedPackages `
                        -Available $availablePackages)
                foreach ($item in $plan) {
                    $operation = switch ($item.Status) {
                        'Satisfied' { 'NoChange' }
                        'Ready' { [string]$item.Operation }
                        'Unavailable' { 'Unavailable' }
                        'CustomUpgradeRequired' { 'CustomUpgradeRequired' }
                        default { 'Unassessed' }
                    }
                    $assessment = if ($item.Status -in @('Satisfied', 'Ready', 'Unavailable')) { 'Assessed' } else { 'Unassessed' }
                    $impactOperations.Add([pscustomobject]@{
                        UniqueName       = $item.UniqueName
                        MinimumVersion   = $item.MinimumVersion
                        CurrentVersion   = $item.CurrentVersion
                        AvailableVersion = $item.AvailableVersion
                        Operation        = $operation
                        Status           = $assessment
                        Reason           = $item.Reason
                    })
                }
            }
            catch {
                foreach ($app in $CandidateApplications) {
                    $impactOperations.Add([pscustomobject]@{
                        UniqueName       = [string]$app.UniqueName
                        MinimumVersion   = [string]$app.MinimumVersion
                        CurrentVersion   = $null
                        AvailableVersion = $null
                        Operation        = 'Unassessed'
                        Status           = 'Unassessed'
                        Reason           = $_.Exception.Message
                    })
                }
            }
        }
        $impactStatus = if (@($impactOperations | Where-Object Status -eq 'Unassessed').Count -gt 0) {
            'PartiallyAssessed'
        } else {
            'Assessed'
        }
        $impact = [pscustomobject]@{
            Status     = $impactStatus
            Operations = $impactOperations.ToArray()
            Reason     = $readFailure
        }
    }

    return [pscustomobject]@{
        Drift           = $drift
        DeploymentImpact = $impact
    }
}
