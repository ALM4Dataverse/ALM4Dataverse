function Get-SetupGitHubDeploymentStrategySummary {
    <#
    .SYNOPSIS
        Describes the credential storage and DEPLOY promotion choices in one line.
    .PARAMETER ProviderOptions
        Provider option dictionary shared with the setup wizard.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions)

    $useEnvironments = [bool]$ProviderOptions['GitHubUseEnvironments']
    $promotionMode = [string]$ProviderOptions['GitHubDeploymentPromotionMode']
    $prefix = [bool]$ProviderOptions['GitHubUseRepositoryVariablePrefix']
    $storage = if ($useEnvironments) { 'GitHub environments' } else { 'Repository variables' }
    $prefixText = if ($useEnvironments) { '' } else { if ($prefix) { ', prefixed' } else { ', unprefixed' } }
    return "$storage$prefixText; $promotionMode"
}

function Assert-SetupGitHubDeploymentStrategy {
    <#
    .SYNOPSIS
        Rejects provider option combinations that cannot generate valid workflows.
    .DESCRIPTION
        environment-approval relies on environment required reviewers, so it requires
        GitHub environments. The generated DEPLOY workflow selects one of the two
        documented promotion modes; anything else is a hand-edited configuration error.
    .PARAMETER ProviderOptions
        Provider option dictionary shared with the setup wizard.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions)

    if ($ProviderOptions.Contains('GitHubUseEnvironments') -and $ProviderOptions['GitHubUseEnvironments'] -isnot [bool]) {
        throw 'GitHubUseEnvironments in alm-config.psd1 must be a Boolean.'
    }
    if ($ProviderOptions.Contains('GitHubUseRepositoryVariablePrefix') -and $ProviderOptions['GitHubUseRepositoryVariablePrefix'] -isnot [bool]) {
        throw 'GitHubUseRepositoryVariablePrefix in alm-config.psd1 must be a Boolean.'
    }

    $promotionMode = [string]$ProviderOptions['GitHubDeploymentPromotionMode']
    if ($promotionMode -notin @('manual-gate-tag', 'environment-approval')) {
        throw "Unsupported GitHubDeploymentPromotionMode '$promotionMode' in alm-config.psd1."
    }
    if ($promotionMode -eq 'environment-approval' -and -not [bool]$ProviderOptions['GitHubUseEnvironments']) {
        throw 'GitHubDeploymentPromotionMode selects environment-approval, but GitHubUseEnvironments is false.'
    }
}

function Invoke-SetupGitHubDeploymentStrategyEditor {
    <#
    .SYNOPSIS
        Edits how GitHub stores credentials and promotes DEPLOY stages.
    .DESCRIPTION
        The choices generate the caller workflows and decide whether post-apply writes
        environment secrets and approval gates or repository variables. Environment
        approval requires environment storage, so switching to repository variables
        falls back to tag promotion. Required reviewers are needed only for
        environment-approval; when GitHub reports them unavailable, that mode is not
        offered. ApplyConfig locks the editor because the values come from the committed
        configuration. Returns whether any value changed.
    .PARAMETER ProviderOptions
        Provider option dictionary shared with the setup wizard.
    .PARAMETER ApprovalsAvailable
        Whether the repository supports environment required reviewers.
    .PARAMETER ApplyConfig
        Reads the committed values without offering edits.
    .PARAMETER BranchCredentialsConfigured
        Whether branch environment credentials were already collected in this run.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions,
        [Parameter()][bool]$ApprovalsAvailable = $false,
        [Parameter()][switch]$ApplyConfig,
        [Parameter()][bool]$BranchCredentialsConfigured = $false,
        [Parameter()][string]$RepositoryDisplayName = 'this repository'
    )

    if ($ApplyConfig) {
        Write-Host "Deployment strategy from alm-config.psd1: $(Get-SetupGitHubDeploymentStrategySummary -ProviderOptions $ProviderOptions)" -ForegroundColor DarkGray
        return $false
    }

    $initialStrategy = Get-SetupGitHubDeploymentStrategySummary -ProviderOptions $ProviderOptions
    $changed = $false
    while ($true) {
        $useEnvironments = [bool]$ProviderOptions['GitHubUseEnvironments']
        $promotionMode = [string]$ProviderOptions['GitHubDeploymentPromotionMode']
        $prefix = [bool]$ProviderOptions['GitHubUseRepositoryVariablePrefix']
        $storageLabel = if ($useEnvironments) { 'GitHub environments' } else { 'Repository variables' }
        $prefixLabel = if ($prefix) { 'Enabled' } else { 'Disabled' }
        $items = @(
            "Credential storage: $storageLabel"
            "DEPLOY promotion mode: $promotionMode"
            "Repository variable prefix: $prefixLabel$(if ($useEnvironments) { ' (ignored while environments are enabled)' } else { '' })"
            'Done'
        )
        $selection = Select-FromMenu `
            -Title 'GitHub deployment strategy' `
            -Items $items `
            -ActionItems @('Done') `
            -ActionSectionTitle '---' `
            -PromptGuidanceLines @(
                'GitHub environments scope credentials and can require reviewers before a deployment job starts.'
                'Repository variables store non-sensitive values; client secrets still use environment secrets.'
                'Changing storage after configuring branches does not move existing credentials; review the branch environments before applying.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/github-manual-setup.md#deployment-configuration' `
            -PromptGuidanceRef (Get-Variable -Name 'ALM4DataverseRef' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        if ($null -eq $selection) { return $changed }

        switch ($selection) {
            0 {
                $storageItems = @(
                    'GitHub environments - store credentials per environment and allow required reviewers'
                    'Repository variables - store non-sensitive values at repository level'
                )
                if (-not $ApprovalsAvailable) {
                    $storageItems[0] = 'GitHub environments - store credentials per environment'
                }
                $storageSelection = Select-FromMenu `
                    -Title "Credential storage for '$RepositoryDisplayName'" `
                    -Items $storageItems `
                    -PromptGuidanceLines @('Environment storage requires a plan that supports environments for this repository.') `
                    -PromptGuidanceDocRelativePath 'docs/config/github-secrets.md#approach-comparison' `
                    -PromptGuidanceRef (Get-Variable -Name 'ALM4DataverseRef' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                if ($null -eq $storageSelection) { continue }
                $newUseEnvironments = ($storageSelection -eq 0)
                if ($newUseEnvironments -ne $useEnvironments) {
                    $ProviderOptions['GitHubUseEnvironments'] = $newUseEnvironments
                    $changed = $true
                    if (-not $newUseEnvironments -and $promotionMode -eq 'environment-approval') {
                        $ProviderOptions['GitHubDeploymentPromotionMode'] = 'manual-gate-tag'
                        Write-Host 'Environment approval needs GitHub environments, so DEPLOY promotion fell back to manual-gate-tag.' -ForegroundColor Yellow
                    }
                    if ($BranchCredentialsConfigured) {
                        Write-Host 'Review branch environment credentials because the storage mode changed.' -ForegroundColor Yellow
                    }
                }
            }
            1 {
                $useEnvironments = [bool]$ProviderOptions['GitHubUseEnvironments']
                $modeItems = @('manual-gate-tag - promote each stage with a manual run')
                if ($useEnvironments -and $ApprovalsAvailable) {
                    $modeItems += 'environment-approval - BUILD dispatches deployment and reviewers gate each environment'
                }
                $modeSelection = Select-FromMenu `
                    -Title "DEPLOY promotion mode (current: $promotionMode)" `
                    -Items $modeItems `
                    -PromptGuidanceLines @(
                        'manual-gate-tag requires no protection rules and works when reviewers are unavailable.'
                        'environment-approval requires GitHub environments with required reviewers; without protection rules it can deploy through every stage automatically.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/setup/github-manual-setup.md#deployment-configuration' `
                    -PromptGuidanceRef (Get-Variable -Name 'ALM4DataverseRef' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                if ($null -eq $modeSelection) { continue }
                $newMode = if ($modeSelection -eq 1) { 'environment-approval' } else { 'manual-gate-tag' }
                if ($newMode -ne $promotionMode) {
                    $ProviderOptions['GitHubDeploymentPromotionMode'] = $newMode
                    $changed = $true
                }
            }
            2 {
                $prefixSelection = Select-FromMenu `
                    -Title 'Repository variable names' `
                    -Items @(
                        'Prefix variable names with the environment name (for example TEST_)'
                        'Use one unprefixed set of repository variables for every environment'
                    ) `
                    -PromptGuidanceLines @(
                        'Prefixes matter only without GitHub environments.'
                        'Unprefixed variables share one value across every target environment.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/config/github-secrets.md#approach-comparison' `
                    -PromptGuidanceRef (Get-Variable -Name 'ALM4DataverseRef' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                if ($null -eq $prefixSelection) { continue }
                $newPrefix = ($prefixSelection -eq 0)
                if ($newPrefix -ne $prefix) {
                    $ProviderOptions['GitHubUseRepositoryVariablePrefix'] = $newPrefix
                    $changed = $true
                }
            }
            3 {
                Assert-SetupGitHubDeploymentStrategy -ProviderOptions $ProviderOptions
                if ($changed) {
                    Write-Host "Deployment strategy changed: $(Get-SetupGitHubDeploymentStrategySummary -ProviderOptions $ProviderOptions)." -ForegroundColor Green
                }
                else {
                    Write-Host "Deployment strategy unchanged: $initialStrategy." -ForegroundColor DarkGray
                }
                return $changed
            }
        }
    }
}
