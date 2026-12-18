function Get-AnalysisDeploymentPreflight {
    <#
    .SYNOPSIS
        Assesses deployment preflight findings for the candidate build without changing the target.
    .DESCRIPTION
        Runs the shared deployment preflight checks in read-only mode against the
        candidate artifact and target environment. Findings are included in the
        comparison report; compare never creates a backup checkpoint, deployment
        receipt, tag or target change.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$CandidateArtifactsPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter()][switch]$UseUnmanagedSolutions
    )

    $findings = [System.Collections.Generic.List[object]]::new()
    $backupConfigured = $false
    try {
        $settings = Get-AlmDeploymentAssuranceConfiguration -Config $Config
        $backupConfigured = Test-AlmDeploymentAssuranceBackupEnabled -Configuration $settings -EnvironmentName $EnvironmentName
        if (-not $settings.Preflight) {
            $findings.Add((New-AlmDeploymentFinding -Id 'preflight.disabled' -Category 'Preflight' -Status 'Skipped' -Message 'Deployment preflight is disabled in deploymentAssurance.preflight.'))
            return [pscustomobject]@{
                Status           = 'NotConfigured'
                Findings         = @($findings.ToArray())
                BackupConfigured = $backupConfigured
            }
        }
        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $CandidateArtifactsPath -Config $Config -Operation 'DEPLOY' -EnvironmentName $EnvironmentName -DataverseUrl $env:DATAVERSE_URL
        $solutions = [System.Collections.Generic.List[object]]::new()
        if ($Config.Contains('solutions') -and $null -ne $Config['solutions']) {
            foreach ($solutionConfig in @($Config['solutions'])) {
                if ($solutionConfig -isnot [System.Collections.IDictionary]) { continue }
                $selection = Get-AlmSolutionPackageSelection -SolutionConfig $solutionConfig -UseUnmanagedSolutions:$UseUnmanagedSolutions
                $serviceAccountKey = 'DataverseServiceAccountUpn'
                if ($solutionConfig.Contains('serviceAccountUpnConfigKey') -and -not [string]::IsNullOrWhiteSpace([string]$solutionConfig['serviceAccountUpnConfigKey'])) {
                    $serviceAccountKey = [string]$solutionConfig['serviceAccountUpnConfigKey']
                }
                $solutions.Add(@{
                        Name                        = $selection.Name
                        File                        = Join-Path -Path $CandidateArtifactsPath -ChildPath solutions -AdditionalChildPath $selection.FileName
                        DeployUnmanaged             = $selection.DeployUnmanaged
                        ServiceAccountUpnConfigKey  = $serviceAccountKey
                    })
            }
        }
        $result = Invoke-AlmDeploymentPreflight -Context $context -Config $Config -ArtifactsPath $CandidateArtifactsPath -Solutions @($solutions.ToArray()) -EnvironmentContext @{}
        foreach ($finding in @($result.Findings)) { $findings.Add($finding) }
        if ($findings.Count -eq 0) {
            $findings.Add((New-AlmDeploymentFinding -Id 'preflight.none' -Category 'Preflight' -Status 'Passed' -Message 'No deployment preflight findings were reported.'))
        }
    }
    catch {
        $message = if (Get-Command ConvertTo-CmrSafeMessage -ErrorAction SilentlyContinue) { ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message) } else { ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message) }
        $findings.Add((New-AlmDeploymentFinding -Id 'preflight.assessment' -Category 'Preflight' -Status 'Unassessable' -Message "Deployment preflight assessment could not be completed: $message" -Remediation 'Run the same comparison with the target credentials and environment values available, or review the finding during deployment.'))
    }
    $blocked = @($findings | Where-Object Status -eq 'Blocked').Count -gt 0
    $unassessable = @($findings | Where-Object Status -eq 'Unassessable').Count -gt 0
    $status = if ($blocked) { 'Blocked' } elseif ($unassessable) { 'PartiallyAssessed' } else { 'Passed' }
    return [pscustomobject]@{
        Status           = $status
        Findings         = @($findings.ToArray())
        BackupConfigured = $backupConfigured
    }
}
