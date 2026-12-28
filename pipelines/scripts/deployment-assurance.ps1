function Get-AlmDeploymentAssuranceConfiguration {
    <#
    .SYNOPSIS
        Reads and validates deployment assurance settings.
    .DESCRIPTION
        Returns the effective preflight, verification and backup settings from the
        optional deploymentAssurance configuration block. Missing values use the
        opt-in defaults: preflight and verification off, and no backup environments.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $preflight = $false
    $verification = $false
    $backupEnvironments = [System.Collections.Generic.List[string]]::new()
    if ($null -ne $Config -and $Config.Contains('deploymentAssurance') -and $null -ne $Config['deploymentAssurance']) {
        $block = $Config['deploymentAssurance']
        if ($block -isnot [System.Collections.IDictionary]) {
            throw 'deploymentAssurance must be a hashtable.'
        }
        if ($block.Contains('preflight') -and $null -ne $block['preflight']) {
            if ($block['preflight'] -isnot [bool]) {
                throw 'deploymentAssurance.preflight must be $true or $false.'
            }
            $preflight = [bool]$block['preflight']
        }
        if ($block.Contains('verification') -and $null -ne $block['verification']) {
            if ($block['verification'] -isnot [bool]) {
                throw 'deploymentAssurance.verification must be $true or $false.'
            }
            $verification = [bool]$block['verification']
        }
        if ($block.Contains('backup') -and $null -ne $block['backup']) {
            $backup = $block['backup']
            if ($backup -isnot [System.Collections.IDictionary]) {
                throw 'deploymentAssurance.backup must be a hashtable.'
            }
            if ($backup.Contains('environments') -and $null -ne $backup['environments']) {
                $values = $backup['environments']
                if ($values -is [string] -or $values -isnot [System.Collections.IEnumerable]) {
                    throw 'deploymentAssurance.backup.environments must be an array of environment names.'
                }
                $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                foreach ($value in @($values)) {
                    if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$value)) {
                        throw 'deploymentAssurance.backup.environments entries must be non-empty environment names.'
                    }
                    $name = ([string]$value).Trim()
                    if (-not $seen.Add($name)) {
                        throw "deploymentAssurance.backup.environments contains duplicate environment '$name'."
                    }
                    $backupEnvironments.Add($name)
                }
            }
        }
    }

    if ($null -ne $Config -and $backupEnvironments.Count -gt 0) {
        $known = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        if ($Config.Contains('branches') -and $Config['branches'] -is [System.Collections.IDictionary]) {
            foreach ($branch in $Config['branches'].Values) {
                if ($branch -isnot [System.Collections.IDictionary]) { continue }
                foreach ($key in @('developmentEnvironment', 'environmentName')) {
                    if ($branch.Contains($key) -and -not [string]::IsNullOrWhiteSpace([string]$branch[$key])) {
                        $null = $known.Add(([string]$branch[$key]).Trim())
                    }
                }
                foreach ($key in @('deploymentEnvironments', 'scheduledAnalysisEnvironments')) {
                    if ($branch.Contains($key) -and $null -ne $branch[$key]) {
                        foreach ($environment in @($branch[$key])) {
                            if (-not [string]::IsNullOrWhiteSpace([string]$environment)) {
                                $null = $known.Add(([string]$environment).Trim())
                            }
                        }
                    }
                }
                if ($branch.Contains('buildValidation') -and $branch['buildValidation'] -is [System.Collections.IDictionary]) {
                    $buildValidation = $branch['buildValidation']
                    if ($buildValidation.Contains('environmentName') -and -not [string]::IsNullOrWhiteSpace([string]$buildValidation['environmentName'])) {
                        $null = $known.Add(([string]$buildValidation['environmentName']).Trim())
                    }
                }
            }
        }
        if ($known.Count -gt 0) {
            foreach ($environmentName in $backupEnvironments) {
                if (-not $known.Contains($environmentName)) {
                    throw "deploymentAssurance.backup.environments names '$environmentName', which is not a configured branch or deployment environment."
                }
            }
        }
    }

    return [pscustomobject]@{
        Preflight          = $preflight
        Verification       = $verification
        BackupEnvironments = @($backupEnvironments.ToArray())
    }
}

function Test-AlmDeploymentAssuranceBackupEnabled {
    <#
    .SYNOPSIS
        Returns whether a backup checkpoint is configured for an environment.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$EnvironmentName
    )

    if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
        return $false
    }
    return @($Configuration.BackupEnvironments | Where-Object { [string]::Equals([string]$_, $EnvironmentName.Trim(), [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
}

function New-AlmDeploymentFinding {
    <#
    .SYNOPSIS
        Creates one normalized preflight, backup or verification finding.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Constructs an in-memory finding object without changing state.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Category,
        [Parameter(Mandatory)][ValidateSet('Passed', 'Warning', 'Blocked', 'Unassessable', 'Skipped')][string]$Status,
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][AllowEmptyString()][string]$Remediation = '',
        [Parameter()][AllowEmptyString()][string]$TargetUrl = ''
    )

    return [pscustomobject]@{
        Id          = $Id
        Category    = $Category
        Status      = $Status
        Message     = $Message
        Remediation = $Remediation
        TargetUrl   = $TargetUrl
    }
}

function ConvertTo-AlmDeploymentSafeText {
    <#
    .SYNOPSIS
        Removes known secret values and credential-shaped text from diagnostics.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Text,
        [Parameter()][AllowNull()][string[]]$Secrets = @()
    )

    $safe = [string]$Text
    foreach ($secret in @($Secrets)) {
        if (-not [string]::IsNullOrEmpty([string]$secret) -and ([string]$secret).Length -ge 4) {
            $safe = $safe.Replace([string]$secret, '[REDACTED]')
        }
    }
    $safe = $safe -replace '(?i)(bearer\s+)[^\s,;"]+', '$1[REDACTED]'
    $safe = $safe -replace '(?i)((?:client_secret|password|token|secret)\s*[=:]\s*)[^\s,;"]+', '$1[REDACTED]'
    $safe = $safe -replace '\b[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}\b', '<GUID>'
    $safe = $safe -replace '\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b', '<EMAIL>'
    return $safe
}

function Get-AlmDeploymentFindingLine {
    <#
    .SYNOPSIS
        Formats one finding for logs and deployment errors.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Finding)

    $line = "[$($Finding.Status)] $($Finding.Id): $($Finding.Message)"
    if (-not [string]::IsNullOrWhiteSpace([string]$Finding.Remediation)) {
        $line += " Remediation: $($Finding.Remediation)"
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Finding.TargetUrl)) {
        $line += " Target: $($Finding.TargetUrl)"
    }
    return $line
}

function Assert-AlmDeploymentFinding {
    <#
    .SYNOPSIS
        Throws one clear error when any finding blocks the current phase.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Findings = @(),
        [Parameter(Mandatory)][string]$Phase,
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = '',
        [Parameter()][AllowEmptyString()][string]$ReceiptPath = ''
    )

    $blocked = @($Findings | Where-Object { $_.Status -eq 'Blocked' })
    if ($blocked.Count -eq 0) {
        return
    }
    $target = if ([string]::IsNullOrWhiteSpace($EnvironmentName)) { 'the target environment' } else { "'$EnvironmentName'" }
    $prefix = switch ($Phase) {
        'Preflight' { "Deployment preflight failed; no changes were applied to $target." }
        'Backup' { "Deployment backup preflight failed; no changes were applied to $target." }
        'Verification' { "Deployment changes were applied to $target, but verification failed." }
        default { "Deployment $Phase failed for $target." }
    }
    $message = $prefix + [Environment]::NewLine + (($blocked | ForEach-Object { Get-AlmDeploymentFindingLine -Finding $_ }) -join [Environment]::NewLine)
    if (-not [string]::IsNullOrWhiteSpace($ReceiptPath)) {
        $message += [Environment]::NewLine + "Deployment receipt: $ReceiptPath"
    }
    throw $message
}

function Get-AlmDeploymentBuildIdentity {
    <#
    .SYNOPSIS
        Reads the BUILD identity used by deployment verification and hooks.
    .DESCRIPTION
        Uses build-version.json when it exists and falls back to CI environment
        variables for local or metadata-free runs. Missing values are empty strings.
    #>
    [CmdletBinding()]
    [OutputType([ordered])]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath
    )

    $identity = [ordered]@{
        Provider     = ''
        RunId        = ''
        RunNumber    = ''
        Version      = ''
        Tag          = ''
        Branch       = ''
        SourceCommit = ''
    }
    $metadataPath = Join-Path $ArtifactsPath 'build-version.json'
    if (Test-Path -LiteralPath $metadataPath -PathType Leaf) {
        try {
            $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        }
        catch {
            throw "Deployment build metadata '$metadataPath' is invalid JSON: $($_.Exception.Message)"
        }
        if ($metadata -isnot [System.Collections.IDictionary]) {
            throw "Deployment build metadata '$metadataPath' must be a JSON object."
        }
        $keys = @($identity.Keys)
        foreach ($key in $keys) {
            foreach ($metadataKey in @($metadata.Keys)) {
                if ([string]$metadataKey -ieq $key -and $null -ne $metadata[$metadataKey]) {
                    $identity[$key] = [string]$metadata[$metadataKey]
                    break
                }
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($identity.Provider)) {
        $identity.Provider = if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_ACTIONS)) { 'github' } elseif (-not [string]::IsNullOrWhiteSpace($env:TF_BUILD)) { 'azdo' } elseif (-not [string]::IsNullOrWhiteSpace($env:GITLAB_CI)) { 'gitlab' } else { '' }
    }
    if ([string]::IsNullOrWhiteSpace($identity.RunId)) {
        $identity.RunId = if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_RUN_ID)) { $env:GITHUB_RUN_ID } elseif (-not [string]::IsNullOrWhiteSpace($env:BUILD_BUILDID)) { $env:BUILD_BUILDID } elseif (-not [string]::IsNullOrWhiteSpace($env:CI_PIPELINE_ID)) { $env:CI_PIPELINE_ID } elseif (-not [string]::IsNullOrWhiteSpace($env:CI_JOB_ID)) { $env:CI_JOB_ID } else { '' }
    }
    if ([string]::IsNullOrWhiteSpace($identity.RunNumber)) {
        $identity.RunNumber = if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_RUN_NUMBER)) { $env:GITHUB_RUN_NUMBER } elseif (-not [string]::IsNullOrWhiteSpace($env:BUILD_BUILDNUMBER)) { $env:BUILD_BUILDNUMBER } elseif (-not [string]::IsNullOrWhiteSpace($env:CI_PIPELINE_IID)) { $env:CI_PIPELINE_IID } else { '' }
    }
    if ([string]::IsNullOrWhiteSpace($identity.Branch)) {
        $identity.Branch = if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_REF_NAME)) { $env:GITHUB_REF_NAME } elseif (-not [string]::IsNullOrWhiteSpace($env:BUILD_SOURCEBRANCH)) { $env:BUILD_SOURCEBRANCH } elseif (-not [string]::IsNullOrWhiteSpace($env:CI_COMMIT_REF_NAME)) { $env:CI_COMMIT_REF_NAME } else { '' }
    }
    if ([string]::IsNullOrWhiteSpace($identity.SourceCommit)) {
        $identity.SourceCommit = if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_SHA)) { $env:GITHUB_SHA } elseif (-not [string]::IsNullOrWhiteSpace($env:BUILD_SOURCEVERSION)) { $env:BUILD_SOURCEVERSION } elseif (-not [string]::IsNullOrWhiteSpace($env:CI_COMMIT_SHA)) { $env:CI_COMMIT_SHA } else { '' }
    }
    return $identity
}

function New-AlmDeploymentAssuranceContext {
    <#
    .SYNOPSIS
        Creates the deployment attempt context and receipt location.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Constructs an in-memory context and returns the planned receipt path; the caller writes the receipt.')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][string]$Operation = 'DEPLOY',
        [Parameter()][AllowNull()][AllowEmptyString()][string]$EnvironmentName = $env:ALM_ENVIRONMENT_NAME,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$DataverseUrl = $env:DATAVERSE_URL
    )

    if ($Operation -notin @('DEPLOY', 'IMPORT', 'BUILD_VALIDATION')) {
        throw "Deployment operation '$Operation' is invalid. Use DEPLOY, IMPORT or BUILD_VALIDATION."
    }
    $settings = Get-AlmDeploymentAssuranceConfiguration -Config $Config
    $deploymentId = [guid]::NewGuid().ToString()
    $receiptDirectory = Join-Path $ArtifactsPath 'deployment-receipts'
    $context = @{
        SchemaVersion    = 1
        DeploymentId     = $deploymentId
        Operation        = $Operation
        StartedAt        = [DateTime]::UtcNow.ToString('o')
        CompletedAt      = ''
        Outcome          = 'in_progress'
        ChangesApplied   = $false
        TargetEnvironment = [ordered]@{
            Name         = if ($null -ne $EnvironmentName) { $EnvironmentName.Trim() } else { '' }
            DataverseUrl = if ($null -ne $DataverseUrl) { $DataverseUrl.Trim() } else { '' }
            Cloud        = if ($Config.Contains('cloud')) { [string]$Config['cloud'] } else { 'public' }
        }
        BuildIdentity    = Get-AlmDeploymentBuildIdentity -ArtifactsPath $ArtifactsPath
        ArtifactsPath    = $ArtifactsPath
        ReceiptPath      = Join-Path $receiptDirectory "$deploymentId.json"
        Settings         = $settings
        Preflight        = [ordered]@{ Status = 'NotRun'; Findings = @() }
        Backup           = [ordered]@{ Status = 'NotConfigured'; Reference = ''; CreatedAt = ''; BackupUrl = '' }
        Verification     = [ordered]@{ Status = 'NotRun'; Findings = @(); Hooks = @() }
        Stages           = [System.Collections.Generic.List[object]]::new()
        ErrorMessage     = ''
    }
    return $context
}

function Set-AlmDeploymentStage {
    <#
    .SYNOPSIS
        Records or updates one ordered deployment stage outcome.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates the in-memory deployment receipt context only; it does not change the target environment.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][ValidateSet('Running', 'Succeeded', 'Failed', 'Skipped')][string]$Status,
        [Parameter()][AllowEmptyString()][string]$Message = ''
    )

    $existing = @($Context.Stages | Where-Object { $_.Name -eq $Name } | Select-Object -First 1)
    $timestamp = [DateTime]::UtcNow.ToString('o')
    if ($existing.Count -eq 0) {
        $Context.Stages.Add([ordered]@{
                Name        = $Name
                Status      = $Status
                StartedAt   = $timestamp
                CompletedAt = if ($Status -eq 'Running') { '' } else { $timestamp }
                Message     = $Message
            })
    }
    else {
        $existing[0].Status = $Status
        $existing[0].Message = $Message
        if ($Status -ne 'Running') {
            $existing[0].CompletedAt = $timestamp
        }
    }
}

function Write-AlmDeploymentReceipt {
    <#
    .SYNOPSIS
        Writes the JSON receipt and Markdown summary for one deployment attempt.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][hashtable]$Context
    )

    if ([string]::IsNullOrWhiteSpace([string]$Context.CompletedAt) -and $Context.Outcome -ne 'in_progress') {
        $Context.CompletedAt = [DateTime]::UtcNow.ToString('o')
    }
    $directory = Split-Path -Parent $Context.ReceiptPath
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
    $receipt = [ordered]@{
        schemaVersion     = 1
        deploymentId      = $Context.DeploymentId
        operation         = $Context.Operation
        outcome           = $Context.Outcome
        changesApplied    = [bool]$Context.ChangesApplied
        startedAt         = $Context.StartedAt
        completedAt       = $Context.CompletedAt
        targetEnvironment = $Context.TargetEnvironment
        buildIdentity     = $Context.BuildIdentity
        preflight         = $Context.Preflight
        backup            = $Context.Backup
        verification      = $Context.Verification
        stages            = @($Context.Stages.ToArray())
        errorMessage      = ConvertTo-AlmDeploymentSafeText -Text ([string]$Context.ErrorMessage)
    }
    $json = $receipt | ConvertTo-Json -Depth 20
    $tempPath = "$($Context.ReceiptPath).tmp"
    [System.IO.File]::WriteAllText($tempPath, $json, [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::Move($tempPath, $Context.ReceiptPath, $true)
    $markdownPath = [System.IO.Path]::ChangeExtension($Context.ReceiptPath, '.md')
    $summaryLines = @(Get-AlmDeploymentMarkdownSummary -Receipt $receipt | ForEach-Object { [string]$_ })
    $summaryText = ($summaryLines -join [Environment]::NewLine) + [Environment]::NewLine
    [System.IO.File]::WriteAllText($markdownPath, $summaryText, [System.Text.UTF8Encoding]::new($false))
    return $Context.ReceiptPath
}

function Get-AlmDeploymentMarkdownSummary {
    <#
    .SYNOPSIS
        Renders a readable deployment run summary from receipt data.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Receipt
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    $targetName = [string]$Receipt['targetEnvironment']['Name']
    if ([string]::IsNullOrWhiteSpace($targetName)) { $targetName = '(not specified)' }
    $lines.Add("# Deployment $($Receipt['outcome']) - $targetName")
    $lines.Add('')
    $lines.Add("- Operation: $($Receipt['operation'])")
    $lines.Add("- Deployment id: $($Receipt['deploymentId'])")
    $lines.Add("- Changes applied: $([bool]$Receipt['changesApplied'])")
    if (-not [string]::IsNullOrWhiteSpace([string]$Receipt['buildIdentity']['Version'])) {
        $lines.Add("- Build: $($Receipt['buildIdentity']['Version'])")
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Receipt['errorMessage'])) {
        $lines.Add('')
        $lines.Add("> $($Receipt['errorMessage'])")
    }
    foreach ($section in @('preflight', 'backup', 'verification')) {
        $value = $Receipt[$section]
        if ($value -is [System.Collections.IDictionary] -and $value.Contains('Status')) {
            $lines.Add('')
            $lines.Add("## $section")
            $lines.Add('')
            $lines.Add("Status: $($value['Status'])")
            if ($section -eq 'backup' -and -not [string]::IsNullOrWhiteSpace([string]$value['Reference'])) {
                $lines.Add("- Backup reference: $($value['Reference'])")
                if (-not [string]::IsNullOrWhiteSpace([string]$value['BackupUrl'])) {
                    $lines.Add("- Backup resource: $($value['BackupUrl'])")
                }
            }
            foreach ($finding in @($value['Findings'])) {
                if ($null -ne $finding) {
                    $lines.Add("- $(Get-AlmDeploymentFindingLine -Finding $finding)")
                }
            }
        }
    }
    return @($lines.ToArray())
}

function Invoke-AlmDeploymentBackup {
    <#
    .SYNOPSIS
        Creates an optional environment backup checkpoint before deployment mutation.
    .DESCRIPTION
        Returns a backup result containing Status (Skipped, Succeeded or Blocked),
        Reference, CreatedAt, BackupUrl and a finding. It calls the Power Platform
        admin backup endpoint using the deployment identity. Callers must stop before
        target changes when the returned status is Blocked.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$EnvironmentId = '',
        [Parameter()][switch]$SkipApi
    )

    $environmentName = [string]$Context.TargetEnvironment.Name
    $settings = if ($Context.Settings) { $Context.Settings } else { Get-AlmDeploymentAssuranceConfiguration -Config $Config }
    if ($Context.Operation -ne 'DEPLOY') {
        return [pscustomobject]@{
            Status     = 'Skipped'
            Reference  = ''
            CreatedAt  = ''
            BackupUrl = ''
            Finding    = New-AlmDeploymentFinding -Id 'backup.notApplicable' -Category 'Backup' -Status 'Skipped' -Message "Backup checkpoints are not taken for $($Context.Operation)."
        }
    }
    if (@($settings.BackupEnvironments).Count -eq 0) {
        return [pscustomobject]@{
            Status     = 'Skipped'
            Reference  = ''
            CreatedAt  = ''
            BackupUrl = ''
            Finding    = New-AlmDeploymentFinding -Id 'backup.notConfigured' -Category 'Backup' -Status 'Skipped' -Message "No backup checkpoint is configured for environment '$environmentName'."
        }
    }
    if ([string]::IsNullOrWhiteSpace($environmentName)) {
        return [pscustomobject]@{
            Status     = 'Blocked'
            Reference  = ''
            CreatedAt  = ''
            BackupUrl = ''
            Finding    = New-AlmDeploymentFinding -Id 'backup.environmentName' -Category 'Backup' -Status 'Blocked' -Message 'A backup checkpoint requires ALM_ENVIRONMENT_NAME so the configured environment can be matched.' -Remediation 'Set ALM_ENVIRONMENT_NAME to the deployment environment name.'
        }
    }
    if (-not (Test-AlmDeploymentAssuranceBackupEnabled -Configuration $settings -EnvironmentName $environmentName)) {
        return [pscustomobject]@{
            Status     = 'Skipped'
            Reference  = ''
            CreatedAt  = ''
            BackupUrl = ''
            Finding    = New-AlmDeploymentFinding -Id 'backup.notConfigured' -Category 'Backup' -Status 'Skipped' -Message "No backup checkpoint is configured for environment '$environmentName'."
        }
    }
    if ($SkipApi) {
        return [pscustomobject]@{
            Status     = 'Succeeded'
            Reference  = "backup-$($Context.DeploymentId)"
            CreatedAt  = [DateTime]::UtcNow.ToString('o')
            BackupUrl = ''
            Finding    = New-AlmDeploymentFinding -Id 'backup.created' -Category 'Backup' -Status 'Passed' -Message "Backup checkpoint created for '$environmentName'."
        }
    }
    $resolvedEnvironmentId = $EnvironmentId
    if ([string]::IsNullOrWhiteSpace($resolvedEnvironmentId)) {
        $resolvedEnvironmentId = [string](Get-AlmDeploymentPowerPlatformEnvironmentId -Context $Context)
    }
    if ([string]::IsNullOrWhiteSpace($resolvedEnvironmentId)) {
        return [pscustomobject]@{
            Status     = 'Blocked'
            Reference  = ''
            CreatedAt  = ''
            BackupUrl = ''
            Finding    = New-AlmDeploymentFinding -Id 'backup.environmentId' -Category 'Backup' -Status 'Blocked' -Message 'A backup checkpoint requires the target Power Platform environment id.' -Remediation 'Ensure the deployment identity can resolve the target environment.'
        }
    }
    if ($SkipApi) {
        return [pscustomobject]@{
            Status     = 'Succeeded'
            Reference  = "backup-$($Context.DeploymentId)"
            CreatedAt  = [DateTime]::UtcNow.ToString('o')
            BackupUrl = ''
            Finding    = New-AlmDeploymentFinding -Id 'backup.created' -Category 'Backup' -Status 'Passed' -Message "Backup checkpoint created for '$environmentName'."
        }
    }
    $cloud = Get-AlmCloudConfiguration -Cloud ([string]$Context.TargetEnvironment.Cloud)
    $uri = "$($cloud.PowerPlatformApiUrl)/environmentmanagement/environments/$resolvedEnvironmentId/backups?api-version=2024-10-01"
    try {
        $accessToken = Get-PowerPlatformApiAccessToken
        $response = Invoke-AlmRestMethod -Method POST -Uri $uri -Headers @{ Authorization = "Bearer $accessToken" } -ContentType 'application/json' -Body (@{ label = "alm4d-$($Context.DeploymentId)" } | ConvertTo-Json -Compress) -TimeoutSec 30
    }
    catch {
        $safeError = ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message)
        return [pscustomobject]@{
            Status     = 'Blocked'
            Reference  = ''
            CreatedAt  = ''
            BackupUrl = ''
            Finding    = New-AlmDeploymentFinding -Id 'backup.create' -Category 'Backup' -Status 'Blocked' -Message "Could not create the backup checkpoint for '$environmentName': $safeError" -Remediation 'Grant the deployment identity the Power Platform environment backup permission and retry.'
        }
    }
    $reference = ''
    foreach ($candidate in @('name', 'id', 'backupId')) {
        $value = $null
        if ($response -is [System.Collections.IDictionary] -and $response.Contains($candidate)) {
            $value = $response[$candidate]
        }
        elseif ($null -ne $response) {
            $property = $response.PSObject.Properties[$candidate]
            if ($null -ne $property) { $value = $property.Value }
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$value)) {
            $reference = [string]$value
            break
        }
    }
    if ([string]::IsNullOrWhiteSpace($reference)) {
        $reference = "backup-$($Context.DeploymentId)"
    }
    $backupUrl = "$($cloud.PowerPlatformApiUrl)/environmentmanagement/environments/$resolvedEnvironmentId/backups/$reference"
    return [pscustomobject]@{
        Status     = 'Succeeded'
        Reference  = $reference
        CreatedAt  = [DateTime]::UtcNow.ToString('o')
        BackupUrl  = $backupUrl
        Finding    = New-AlmDeploymentFinding -Id 'backup.created' -Category 'Backup' -Status 'Passed' -Message "Backup checkpoint created for '$environmentName'."
    }
}

function Get-AlmDeploymentPowerPlatformEnvironmentId {
    <#
    .SYNOPSIS
        Resolves the Power Platform environment id needed by deployment assurance.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$EnvironmentContext = @{}
    )

    if ($null -ne $EnvironmentContext -and -not [string]::IsNullOrWhiteSpace([string]$EnvironmentContext['EnvironmentId'])) {
        return [string]$EnvironmentContext['EnvironmentId']
    }
    if ([string]::IsNullOrWhiteSpace($Context.TargetEnvironment.DataverseUrl)) {
        return [string]$env:POWER_PLATFORM_ENVIRONMENT_ID
    }
    $whoAmI = Get-DataverseWhoAmI
    $organizationId = [string]$whoAmI.OrganizationId
    if ([string]::IsNullOrWhiteSpace($organizationId)) {
        return ''
    }
    $accessToken = Get-PowerPlatformApiAccessToken
    return [string](Resolve-PowerPlatformEnvironmentId -OrganizationId $organizationId -AccessToken $accessToken -DataverseUrl $Context.TargetEnvironment.DataverseUrl)
}

function Invoke-AlmDeploymentVerificationHook {
    <#
    .SYNOPSIS
        Runs the safe verification hook contract and records each hook outcome.
    .DESCRIPTION
        Adapters supply the safe context values. This helper does not log full hook
        context and does not pass Config or resolved runtime values. It records only
        a pass summary or a generic failure message so arbitrary hook output or
        exception text cannot leak secrets into the receipt, and applies the shared
        hook path and skip rules.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config
    )

    $results = [System.Collections.Generic.List[object]]::new()
    $entries = @(Get-AlmHookEntries -Config $Config -HookType 'postDeployVerification')
    $skipDataverseHooks = -not (Test-AlmRequiresDataverse -Config $Config)
    foreach ($entry in $entries) {
        if ($entry.SkipWhenDataverseDisabled -and $skipDataverseHooks) {
            Write-Host "Skipping postDeployVerification hook '$($entry.Path)' because requiresDataverse is `$false and the hook is marked skipWhenDataverseDisabled."
            continue
        }
        $hookPath = Resolve-AlmHookPath -Path $entry.Path
        $safeContext = @{
            HookType              = 'postDeployVerification'
            BaseDirectory         = $Context.ArtifactsPath
            Operation             = $Context.Operation
            TargetEnvironment     = $Context.TargetEnvironment
            BuildIdentity         = $Context.BuildIdentity
            DeploymentId          = $Context.DeploymentId
            ReceiptPath           = $Context.ReceiptPath
            ArtifactsPath         = $Context.ArtifactsPath
            UseUnmanagedSolutions = [bool]($Context.ContainsKey('UseUnmanagedSolutions') -and $Context.UseUnmanagedSolutions)
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$entry.Name)) {
            $safeContext['StepName'] = [string]$entry.Name
        }
        $message = "Verification hook '$($entry.Path)' passed."
        $status = 'Passed'
        try {
            if (-not (Test-Path $hookPath)) {
                throw 'Hook script not found.'
            }
            # Capture output so hooks cannot write arbitrary content into the receipt.
            $null = @(& $hookPath -Context $safeContext 2>&1)
            if (-not $?) {
                throw 'Verification hook returned a non-success status.'
            }
        }
        catch {
            $status = 'Blocked'
            # Never copy arbitrary hook output or exception text into the receipt.
            $message = "Verification hook '$($entry.Path)' failed. Review the deployment log and hook script for details."
        }
        $results.Add([ordered]@{
                Path    = $entry.Path
                Status  = $status
                Message = $message
            })
        $Context.Verification.Hooks = @($results.ToArray())
    }
    return @($results.ToArray())
}
