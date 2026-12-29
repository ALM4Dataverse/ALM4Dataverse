function Get-GitLabDashboardSnapshot {
    <#
    .SYNOPSIS
        Builds a read-only project dashboard snapshot from GitLab APIs.
    .DESCRIPTION
        Reads configured branches from alm-config.psd1 and recent pipelines from the
        GitLab project. Returns the shared dashboard snapshot model. API failures are
        reported as dashboard issues rather than failing the whole view.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $configPath = Join-Path $RepositoryRoot 'alm-config.psd1'
    $configuration = if (Test-Path -LiteralPath $configPath -PathType Leaf) { Get-AlmConfigForSetup -ConfigPath $configPath } else { @{} }
    $branches = [System.Collections.Generic.List[object]]::new()
    $branchMap = if ($configuration.Contains('branches') -and $configuration['branches'] -is [System.Collections.IDictionary]) { $configuration['branches'] } else { @{} }
    foreach ($branchName in @($branchMap.Keys)) {
        $branch = $branchMap[$branchName]
        if ($branch -isnot [System.Collections.IDictionary]) { continue }
        $environments = [System.Collections.Generic.List[object]]::new()
        $devName = [string](Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'developmentEnvironment')
        if ($devName) {
            $environments.Add([pscustomobject]@{ Name = $devName; IsDevelopment = $true; LatestDeployment = $null; SubsequentFailures = @(); PendingApproval = $false; ApprovalId = $null })
        }
        foreach ($deploymentName in @(Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'deploymentEnvironments')) {
            $environments.Add([pscustomobject]@{ Name = [string]$deploymentName; IsDevelopment = $false; LatestDeployment = $null; SubsequentFailures = @(); PendingApproval = $false; ApprovalId = $null })
        }
        $branches.Add([pscustomobject]@{
                Name = [string]$branchName
                Url = "$(Get-GitLabBaseUrl)/$ProjectPath/-/tree/$([uri]::EscapeDataString([string]$branchName))"
                CompareUrl = $null
                AheadBy = 0
                BehindBy = 0
                Commits = @()
                RunningJobs = @()
                Environments = @($environments.ToArray())
            })
    }
    $issues = [System.Collections.Generic.List[object]]::new()
    $pendingApprovals = @()
    try {
        $encoded = [uri]::EscapeDataString($ProjectPath.Trim().Trim('/'))
        $pipelines = @(Invoke-GitLabApi -Path "projects/$encoded/pipelines?per_page=20&order_by=updated_at&sort=desc")
        $running = @($pipelines | Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status') -in @('running', 'pending', 'created') })
        foreach ($branch in $branches) {
            $branchPipelines = @($pipelines | Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ref') -ieq $branch.Name })
            $latest = $branchPipelines | Select-Object -First 1
            if ($null -ne $latest) {
                $branch.Commits = @([pscustomobject]@{
                        Id = [string](Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'sha')
                        Sha = [string](Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'sha')
                        Message = "Pipeline $([string](Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'id'))"
                        CreatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'created_at')
                        Url = [string](Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'web_url')
                        Build = [pscustomobject]@{
                            Status = [string](Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'status')
                            Name = 'BUILD'
                            Tag = ''
                            Url = [string](Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'web_url')
                        }
                    })
            }
            $branch.RunningJobs = @($running | Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ref') -ieq $branch.Name } | ForEach-Object {
                    [pscustomobject]@{ Name = "Pipeline $([string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'id'))"; Status = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status'); Environment = ''; Url = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'web_url') }
                })
        }
    }
    catch {
        $issues.Add([pscustomobject]@{ Severity = 'Warning'; Message = $_.Exception.Message })
    }
    return Get-SetupDashboardSnapshotModel -Provider GitLab -Repository $ProjectPath -Branches @($branches.ToArray()) -PendingApprovals $pendingApprovals -Issues @($issues.ToArray())
}
