function Get-SetupDeploymentAssuranceConfiguration {
    <#
    .SYNOPSIS
        Reads deployment assurance settings for guided setup.
    .DESCRIPTION
        Returns defaults when the optional deploymentAssurance block is missing and
        preserves unknown nested members so editing one field does not drop future
        configuration.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $preflight = $false
    $verification = $false
    $backupEnvironments = [System.Collections.Generic.List[string]]::new()
    $additional = [ordered]@{}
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
                foreach ($value in @($values)) {
                    if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$value)) {
                        throw 'deploymentAssurance.backup.environments entries must be non-empty environment names.'
                    }
                    $backupEnvironments.Add(([string]$value).Trim())
                }
            }
            foreach ($key in $backup.Keys) {
                if ([string]$key -ine 'environments') {
                    $additional["backup.$([string]$key)"] = Copy-SetupDataValue -Value $backup[$key]
                }
            }
        }
        foreach ($key in $block.Keys) {
            if ([string]$key -notin @('preflight', 'verification', 'backup')) {
                $additional[[string]$key] = Copy-SetupDataValue -Value $block[$key]
            }
        }
    }
    return [pscustomobject]@{
        Preflight                  = $preflight
        Verification               = $verification
        BackupEnvironments         = @($backupEnvironments.ToArray())
        AdditionalAssuranceSettings = $additional
    }
}

function Get-SetupDeploymentAssuranceKnownEnvironmentName {
    <#
    .SYNOPSIS
        Lists provider environment names configured on branch setup state.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter()][AllowNull()][object[]]$BranchStates = @())

    $names = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($branchState in @($BranchStates)) {
        if ($null -eq $branchState) { continue }
        $candidates = [System.Collections.Generic.List[object]]::new()
        foreach ($propertyName in @('DevEnvironmentConfiguration', 'BuildValidationEnvironmentConfiguration')) {
            $value = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName $propertyName
            if ($null -ne $value) { $candidates.Add($value) }
        }
        foreach ($value in @(Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'DeploymentEnvironments')) {
            if ($null -ne $value) { $candidates.Add($value) }
        }
        foreach ($candidate in $candidates) {
            $shortName = [string](Get-OptionalObjectPropertyValue -InputObject $candidate -PropertyName 'ShortName')
            if (-not [string]::IsNullOrWhiteSpace($shortName) -and $seen.Add($shortName.Trim())) {
                $names.Add($shortName.Trim())
            }
        }
    }
    return [string[]]@($names.ToArray())
}

function Get-SetupDeploymentAssuranceKnownEnvironmentNameFromConfig {
    <#
    .SYNOPSIS
        Lists configured environment names from a merged alm-config.psd1.
    .DESCRIPTION
        Matches the runtime deployment assurance validator by reading development,
        deployment, scheduled analysis and BUILD validation environment names from
        branches. CLI validation uses it so unknown backup environments fail before
        configuration is written.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $names = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($null -eq $Config -or -not $Config.Contains('branches') -or $Config['branches'] -isnot [System.Collections.IDictionary]) {
        return [string[]]@()
    }
    foreach ($branch in $Config['branches'].Values) {
        if ($branch -isnot [System.Collections.IDictionary]) { continue }
        foreach ($key in @('developmentEnvironment', 'environmentName')) {
            if ($branch.Contains($key) -and -not [string]::IsNullOrWhiteSpace([string]$branch[$key])) {
                $name = ([string]$branch[$key]).Trim()
                if ($seen.Add($name)) { $names.Add($name) }
            }
        }
        foreach ($key in @('deploymentEnvironments', 'scheduledAnalysisEnvironments')) {
            if (-not $branch.Contains($key) -or $null -eq $branch[$key]) { continue }
            foreach ($environment in @($branch[$key])) {
                if (-not [string]::IsNullOrWhiteSpace([string]$environment)) {
                    $name = ([string]$environment).Trim()
                    if ($seen.Add($name)) { $names.Add($name) }
                }
            }
        }
        if ($branch.Contains('buildValidation') -and $branch['buildValidation'] -is [System.Collections.IDictionary]) {
            $buildValidation = $branch['buildValidation']
            if ($buildValidation.Contains('environmentName') -and -not [string]::IsNullOrWhiteSpace([string]$buildValidation['environmentName'])) {
                $name = ([string]$buildValidation['environmentName']).Trim()
                if ($seen.Add($name)) { $names.Add($name) }
            }
        }
    }
    return [string[]]@($names.ToArray())
}

function Test-SetupDeploymentAssuranceConfiguration {
    <#
    .SYNOPSIS
        Validates deployment assurance setup values before preview or apply.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowEmptyCollection()][string[]]$KnownEnvironments = @()
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    $preflight = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Preflight'
    if ($null -ne $preflight -and $preflight -isnot [bool]) {
        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = 'deploymentAssurance.preflight must be $true or $false.' })
    }
    $verification = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Verification'
    if ($null -ne $verification -and $verification -isnot [bool]) {
        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = 'deploymentAssurance.verification must be $true or $false.' })
    }
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $known = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($knownName in @($KnownEnvironments)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$knownName)) { $null = $known.Add(([string]$knownName).Trim()) }
    }
    foreach ($name in @(Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'BackupEnvironments')) {
        if ([string]::IsNullOrWhiteSpace([string]$name)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = 'deploymentAssurance.backup.environments cannot contain an empty environment name.' })
        }
        elseif (-not $seen.Add(([string]$name).Trim())) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "deploymentAssurance.backup.environments contains duplicate environment '$name'." })
        }
        elseif ($known.Count -gt 0 -and -not $known.Contains(([string]$name).Trim())) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Backup environment '$name' is not a configured deployment environment." })
        }
    }
    return @($issues.ToArray())
}

function Assert-SetupDeploymentAssuranceConfiguration {
    <#
    .SYNOPSIS
        Throws when deployment assurance setup values are invalid.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowEmptyCollection()][string[]]$KnownEnvironments = @()
    )
    $errors = @(Test-SetupDeploymentAssuranceConfiguration -Configuration $Configuration -KnownEnvironments $KnownEnvironments | Where-Object Severity -eq 'Error')
    if ($errors.Count -gt 0) {
        throw "Deployment assurance configuration is invalid: $($errors[0].Message)"
    }
}

function ConvertTo-SetupDeploymentAssuranceConfigurationData {
    <#
    .SYNOPSIS
        Converts the assurance editor state into alm-config.psd1 root values.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)

    $preflight = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Preflight'
    if ($null -eq $preflight) { $preflight = $false }
    $verification = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Verification'
    if ($null -eq $verification) { $verification = $false }
    $backupEnvironmentValue = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'BackupEnvironments'
    $block = [ordered]@{
        preflight    = [bool]$preflight
        verification = [bool]$verification
        backup       = [ordered]@{
            environments = @(@($backupEnvironmentValue) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
        }
    }
    $additional = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'AdditionalAssuranceSettings'
    if ($additional -is [System.Collections.IDictionary]) {
        foreach ($key in $additional.Keys) {
            $name = [string]$key
            if ($name -like 'backup.*') {
                $backupKey = $name.Substring(7)
                if ($backupKey -ine 'environments') {
                    $block.backup[$backupKey] = Copy-SetupDataValue -Value $additional[$key]
                }
            }
            elseif ($name -notin @('preflight', 'verification', 'backup')) {
                $block[$name] = Copy-SetupDataValue -Value $additional[$key]
            }
        }
    }
    return [ordered]@{ deploymentAssurance = $block }
}

function Set-SetupDeploymentAssuranceConfigurationSetting {
    <#
    .SYNOPSIS
        Copies edited assurance settings into the setup settings map.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates an in-memory setup settings map only; repository writes happen after preview.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )
    $data = ConvertTo-SetupDeploymentAssuranceConfigurationData -Configuration $Configuration
    foreach ($existing in @($Settings.Keys)) {
        if ([string]$existing -ieq 'deploymentAssurance') { $Settings.Remove($existing) }
    }
    $Settings['deploymentAssurance'] = $data['deploymentAssurance']
}

function Get-SetupDeploymentAssuranceSummary {
    <#
    .SYNOPSIS
        Returns a short setup-map summary for deployment assurance settings.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)

    $preflight = if ($Configuration.Preflight) { 'preflight on' } else { 'preflight off' }
    $verification = if ($Configuration.Verification) { 'verification on' } else { 'verification off' }
    $backup = @($Configuration.BackupEnvironments)
    $backupDisplay = if ($backup.Count -eq 0) { 'backup opt-in off' } else { "backup: $($backup -join ', ')" }
    return "$preflight; $verification; $backupDisplay"
}

function Invoke-SetupDeploymentAssuranceEditor {
    <#
    .SYNOPSIS
        Edits preflight, post-deployment verification and backup environments.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowEmptyCollection()][string[]]$KnownEnvironments = @(),
        [Parameter()][AllowNull()][object]$InitialEditTarget,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $current = [pscustomobject]@{
        Preflight                  = [bool]$Configuration.Preflight
        Verification               = [bool]$Configuration.Verification
        BackupEnvironments         = @($Configuration.BackupEnvironments)
        AdditionalAssuranceSettings = $Configuration.AdditionalAssuranceSettings
    }
    $original = ConvertTo-Json $current -Depth 20 -Compress
    $target = $InitialEditTarget
    while ($true) {
        $issues = @(Test-SetupDeploymentAssuranceConfiguration -Configuration $current -KnownEnvironments $KnownEnvironments)
        Write-Section -Message 'Configure deployment assurance' -GuidanceLines @(
            'Preflight checks inputs before any target change. Post-deployment verification checks the applied result and records a receipt.',
            'Backup checkpoints are opt-in per deployment environment and require the Power Platform environment backup permission.'
        ) -GuidanceDocRelativePath $HelpDocRelativePath -GuidanceRef $HelpRef
        foreach ($issue in $issues) { Write-Host $issue.Message -ForegroundColor Red }
        if ($null -ne $target) {
            $kind = [string](Get-OptionalObjectPropertyValue -InputObject $target -PropertyName 'Kind')
            $target = $null
            switch ($kind) {
                'Preflight' { $current.Preflight = Read-YesNo -Prompt 'Run deployment preflight checks before changing the target?' -DefaultNo:(-not $current.Preflight) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef }
                'Verification' { $current.Verification = Read-YesNo -Prompt 'Run post-deployment verification and verification hooks?' -DefaultNo:(-not $current.Verification) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef }
                'BackupEnvironments' {
                    $currentText = @($current.BackupEnvironments) -join ', '
                    $prompt = if ($KnownEnvironments.Count -gt 0) { "Backup environments (comma-separated from: $($KnownEnvironments -join ', '); leave empty for none)" } else { 'Backup environments (comma-separated; leave empty for none)' }
                    $value = Read-TextWithDefault -Prompt $prompt -DefaultValue $currentText -AllowEmpty -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                    if ($null -ne $value) {
                        $current.BackupEnvironments = @($value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                    }
                }
            }
            continue
        }
        $preflightDisplay = if ($current.Preflight) { 'Yes' } else { 'No' }
        $verificationDisplay = if ($current.Verification) { 'Yes' } else { 'No' }
        $backupDisplay = if (@($current.BackupEnvironments).Count -eq 0) { '(none)' } else { @($current.BackupEnvironments) -join ', ' }
        $items = @(
            "Preflight checks: $preflightDisplay"
            "Post-deployment verification: $verificationDisplay"
            "Backup environments: $backupDisplay"
            'Done'
        )
        $selection = Select-FromMenu `
            -Title 'Deployment assurance' `
            -Items $items `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Assurance settings'
                    StartIndex = 0
                    ItemCount = 3
                    Layout = 'Form'
                    Columns = @('Setting', 'Value')
                    Rows = @(
                        [pscustomobject]@{ Cells = @('Preflight checks', $preflightDisplay) }
                        [pscustomobject]@{ Cells = @('Post-deployment verification', $verificationDisplay) }
                        [pscustomobject]@{ Cells = @('Backup environments', $backupDisplay) }
                    )
                }
                [pscustomobject]@{ Title = 'More options'; StartIndex = 3; ItemCount = 1; IsAction = $true }
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection -or $selection -eq 3) { break }
        $target = [pscustomobject]@{ Kind = @('Preflight', 'Verification', 'BackupEnvironments')[$selection] }
    }
    return [pscustomobject]@{
        Configuration = $current
        Changed       = ([string]$original -ne [string](ConvertTo-Json $current -Depth 20 -Compress))
        Issues        = @(Test-SetupDeploymentAssuranceConfiguration -Configuration $current -KnownEnvironments $KnownEnvironments)
    }
}
