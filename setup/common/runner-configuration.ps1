function Get-SetupRunnerConfiguration {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration
    )

    $runner = if ($Configuration -and $Configuration.Contains('runner')) { $Configuration['runner'] } else { @{} }
    if ($runner -isnot [System.Collections.IDictionary]) {
        throw 'The runner setting in alm-config.psd1 must be a hashtable.'
    }

    $copy = [ordered]@{}
    foreach ($provider in @('GitHub', 'azDO', 'GitLab')) {
        if (-not $runner.Contains($provider)) { continue }
        $providerConfiguration = $runner[$provider]
        if ($providerConfiguration -isnot [System.Collections.IDictionary]) {
            throw "runner.$provider in alm-config.psd1 must be a hashtable."
        }
        $copy[$provider] = [ordered]@{}
        foreach ($key in $providerConfiguration.Keys) {
            $copy[$provider][[string]$key] = $providerConfiguration[$key]
        }
    }

    foreach ($key in $runner.Keys) {
        if ([string]$key -notin @('GitHub', 'azDO', 'GitLab')) {
            throw "Unsupported runner provider '$key' in alm-config.psd1. Supported providers are GitHub, azDO and GitLab."
        }
    }

    return $copy
}

function Get-SetupActiveRunnerConfiguration {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    $variable = Get-Variable -Name SetupRunnerConfiguration -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $variable -or $variable.Value -isnot [System.Collections.IDictionary]) {
        return [ordered]@{}
    }
    return $variable.Value
}

function Assert-SetupRunnerConfiguration {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration = @{}
    )

    if ($null -eq $Configuration) {
        $Configuration = @{}
    }

    $knownScopes = @('build', 'export', 'import', 'deployment')
    foreach ($provider in @('GitHub', 'azDO', 'GitLab')) {
        if (-not $Configuration.Contains($provider)) { continue }
        $providerConfiguration = $Configuration[$provider]
        if ($providerConfiguration -isnot [System.Collections.IDictionary]) {
            throw "runner.$provider must be a hashtable."
        }
        foreach ($containerName in @('default', 'jobs')) {
            if (-not $providerConfiguration.Contains($containerName)) { continue }
            if ($providerConfiguration[$containerName] -isnot [System.Collections.IDictionary]) {
                throw "runner.$provider.$containerName must be a hashtable."
            }
        }
        if ($providerConfiguration.Contains('jobs')) {
            foreach ($scope in $providerConfiguration['jobs'].Keys) {
                if ([string]$scope -notin $knownScopes) {
                    throw "Unsupported runner scope '$scope' in runner.$provider.jobs. Supported scopes are: $($knownScopes -join ', ')."
                }
                if ($providerConfiguration['jobs'][$scope] -isnot [System.Collections.IDictionary]) {
                    throw "runner.$provider.jobs.$scope must be a hashtable."
                }
            }
        }
        if ($provider -eq 'GitHub') {
            $containers = @()
            if ($providerConfiguration.Contains('default')) { $containers += @($providerConfiguration['default']) }
            if ($providerConfiguration.Contains('jobs')) { $containers += @($providerConfiguration['jobs'].Values) }
            foreach ($container in $containers) {
                if ($null -eq $container) { continue }
                if ($container.Contains('runsOn')) {
                    $runsOn = @($container.runsOn)
                    if ($runsOn.Count -eq 0 -or @($runsOn | Where-Object { [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0) {
                        throw 'GitHub runner runsOn must contain at least one non-empty label.'
                    }
                }
            }
        }
        elseif ($provider -eq 'GitLab') {
            $containers = @()
            if ($providerConfiguration.Contains('default')) { $containers += @($providerConfiguration['default']) }
            if ($providerConfiguration.Contains('jobs')) { $containers += @($providerConfiguration['jobs'].Values) }
            foreach ($container in $containers) {
                if ($null -eq $container) { continue }
                if ($container.Contains('tags')) {
                    $tags = @($container.tags)
                    if ($tags.Count -eq 0 -or @($tags | Where-Object { [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0) {
                        throw 'GitLab runner tags must contain at least one non-empty tag.'
                    }
                }
                if ($container.Contains('image') -and [string]::IsNullOrWhiteSpace([string]$container.image)) {
                    throw 'GitLab runner image must be a non-empty string when specified.'
                }
            }
        }
        else {
            $containers = @()
            if ($providerConfiguration.Contains('default')) { $containers += @($providerConfiguration['default']) }
            if ($providerConfiguration.Contains('jobs')) { $containers += @($providerConfiguration['jobs'].Values) }
            foreach ($container in $containers) {
                if ($null -eq $container -or -not $container.Contains('pool')) { continue }
                if ($container.pool -isnot [System.Collections.IDictionary]) {
                    throw 'Azure DevOps runner pool must be a hashtable.'
                }
                if (-not $container.pool.Contains('name') -and -not $container.pool.Contains('vmImage')) {
                    throw 'Azure DevOps runner pool must specify name or vmImage.'
                }
                if ($container.pool.Contains('name') -and $container.pool.Contains('vmImage')) {
                    throw 'Azure DevOps runner pool cannot specify both name and vmImage.'
                }
                if ($container.pool.Contains('demands') -and @($container.pool.demands | Where-Object { [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0) {
                    throw 'Azure DevOps runner pool demands must be non-empty strings.'
                }
            }
        }
    }

    return $true
}

function Get-SetupEffectiveRunner {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][ValidateSet('GitHub', 'azDO', 'GitLab')][string]$Provider,
        [Parameter(Mandatory)][ValidateSet('build', 'export', 'import', 'deployment')][string]$Scope,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration = @{}
    )

    if ($null -eq $Configuration) {
        $Configuration = @{}
    }

    [void](Assert-SetupRunnerConfiguration -Configuration $Configuration)
    $providerConfiguration = if ($Configuration.Contains($Provider)) { $Configuration[$Provider] } else { @{} }
    $defaults = if ($providerConfiguration.Contains('default')) { $providerConfiguration.default } else { @{} }
    $override = if ($providerConfiguration.Contains('jobs') -and $providerConfiguration['jobs'].Contains($Scope)) {
        $providerConfiguration['jobs'][$Scope]
    }
    else {
        @{}
    }

    $effective = [ordered]@{}
    if ($Provider -eq 'azDO') {
        $effective['pool'] = [ordered]@{ vmImage = 'windows-2022' }
    }
    elseif ($Provider -eq 'GitLab') {
        $effective['tags'] = @('windows')
    }
    foreach ($source in @($defaults, $override)) {
        foreach ($key in $source.Keys) {
            $effective[[string]$key] = $source[$key]
        }
    }
    return $effective
}

function Get-SetupRunnerConfigurationSummary {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration = @{})

    if (-not $Configuration -or $Configuration.Count -eq 0) {
        return 'Provider defaults'
    }

    $providers = @($Configuration.Keys) -join ', '
    $overrideCount = 0
    foreach ($provider in $Configuration.Values) {
        if ($provider -is [System.Collections.IDictionary] -and $provider.Contains('jobs')) {
            $overrideCount += @($provider.jobs.Keys).Count
        }
    }
    return "$providers configured; $overrideCount job override(s)"
}

function Get-SetupGitHubRunsOnValue {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('build', 'export', 'import', 'deployment')][string]$Scope,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration = @{},
        [Parameter()][AllowNull()][AllowEmptyCollection()][string[]]$DefaultRunsOn = @('ubuntu-latest')
    )

    $effective = Get-SetupEffectiveRunner -Provider GitHub -Scope $Scope -Configuration $Configuration
    $labels = if ($effective.Contains('runsOn')) { @($effective.runsOn) } elseif ($null -ne $DefaultRunsOn -and @($DefaultRunsOn).Count -gt 0) { @($DefaultRunsOn) } else { @('ubuntu-latest') }
    $quoted = @($labels | ForEach-Object { "'" + ([string]$_).Replace("'", "''") + "'" })
    if ($quoted.Count -eq 1) { return "runs-on: $($quoted[0])" }
    return "runs-on: [$($quoted -join ', ')]"
}

function Get-SetupGitHubContainerYaml {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('build', 'export', 'import', 'deployment')][string]$Scope,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration = @{}
    )

    $effective = Get-SetupEffectiveRunner -Provider GitHub -Scope $Scope -Configuration $Configuration
    if (-not $effective.Contains('container') -or $effective.container -isnot [System.Collections.IDictionary]) {
        return ''
    }
    $image = [string](Get-OptionalObjectPropertyValue -InputObject $effective.container -PropertyName 'image')
    if ([string]::IsNullOrWhiteSpace($image)) { return '' }
    return "container:`n            image: '$($image.Replace("'", "''"))'"
}

function Get-SetupGitLabTagsYaml {
    <#
    .SYNOPSIS
        Formats GitLab runner tags as a YAML list for generated pipelines.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('build', 'export', 'import', 'deployment')][string]$Scope,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration = @{},
        [Parameter()][AllowNull()][AllowEmptyCollection()][string[]]$DefaultTags = @('windows')
    )

    $effective = Get-SetupEffectiveRunner -Provider GitLab -Scope $Scope -Configuration $Configuration
    $tags = if ($effective.Contains('tags')) { @($effective.tags) } elseif ($null -ne $DefaultTags -and @($DefaultTags).Count -gt 0) { @($DefaultTags) } else { @('windows') }
    $quoted = @($tags | ForEach-Object { "'" + ([string]$_).Replace("'", "''") + "'" })
    return "tags: [$($quoted -join ', ')]"
}

function Get-SetupGitLabImageYaml {
    <#
    .SYNOPSIS
        Returns the GitLab job image line for the selected runner scope, or an empty string.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('build', 'export', 'import', 'deployment')][string]$Scope,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration = @{}
    )

    $effective = Get-SetupEffectiveRunner -Provider GitLab -Scope $Scope -Configuration $Configuration
    if (-not $effective.Contains('image') -or [string]::IsNullOrWhiteSpace([string]$effective.image)) { return '' }
    return "image: '$(([string]$effective.image).Replace("'", "''"))'"
}

function Invoke-SetupRunnerConfigurationEditor {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][ValidateSet('GitHub', 'azDO', 'GitLab')][string]$Provider,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$InitialConfiguration = @{},
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/advanced-settings.md#job-runners',
        [Parameter()][string]$HelpRef = 'main'
    )

    function Copy-RunnerValue {
        param($Value)
        if ($Value -is [System.Collections.IDictionary]) {
            $copy = [ordered]@{}
            foreach ($key in $Value.Keys) {
                $copy[[string]$key] = Copy-RunnerValue -Value $Value[$key]
            }
            return $copy
        }
        if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
            return @($Value | ForEach-Object { Copy-RunnerValue -Value $_ })
        }
        return $Value
    }

    function ConvertTo-RunnerList {
        param([string]$Value)
        return @($Value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }

    $configuration = [ordered]@{}
    foreach ($initialProvider in @('GitHub', 'azDO', 'GitLab')) {
        if ($InitialConfiguration.Contains($initialProvider)) {
            $configuration[$initialProvider] = [ordered]@{}
            foreach ($key in $InitialConfiguration[$initialProvider].Keys) {
                $configuration[$initialProvider][$key] = Copy-RunnerValue -Value $InitialConfiguration[$initialProvider][$key]
            }
        }
    }

    function Get-RunnerContainerImage {
        param([System.Collections.IDictionary]$Runner)
        if ($Runner -and $Runner.Contains('container') -and $Runner.container -is [System.Collections.IDictionary]) {
            return [string](Get-OptionalObjectPropertyValue -InputObject $Runner.container -PropertyName 'image')
        }
        return ''
    }

    function Edit-RunnerContainerImage {
        param([System.Collections.IDictionary]$Runner, [string]$ExistingImage)
        if (-not [string]::IsNullOrWhiteSpace($ExistingImage)) {
            $imageAction = Select-FromMenu `
                -Title 'Container image' `
                -Items @('Keep current image', 'Change image', 'Remove image') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if ($imageAction -eq 0) {
                $Runner['container'] = [ordered]@{ image = $ExistingImage }
                return
            }
            if ($imageAction -eq 2) {
                $Runner['container'] = [ordered]@{ image = '' }
                return
            }
        }
        $image = Read-TextWithDefault `
            -Prompt 'Container image (optional; leave blank for no container)' `
            -AllowEmpty `
            -PromptGuidanceLines @('Use a fully qualified image reference, for example ghcr.io/example/runner:1.0.') `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ([string]::IsNullOrWhiteSpace($image)) {
            if ([string]::IsNullOrWhiteSpace($ExistingImage)) {
                $Runner.Remove('container')
            }
            else {
                $Runner['container'] = [ordered]@{ image = '' }
            }
        }
        else {
            $Runner['container'] = [ordered]@{ image = $image }
        }
    }

    function Edit-GitHubRunner {
        param([System.Collections.IDictionary]$Existing)
        $runner = [ordered]@{}
        $existingLabels = if ($Existing -and $Existing.Contains('runsOn')) { @($Existing.runsOn) -join ', ' } else { 'ubuntu-latest' }
        while ($true) {
            $labelsText = Read-TextWithDefault `
                -Prompt 'GitHub runner labels (comma-separated)' `
                -DefaultValue $existingLabels `
                -PromptGuidanceLines @(
                    'Use one or more labels. Self-hosted runners normally include self-hosted, operating system and architecture labels.'
                ) `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            $labels = @(ConvertTo-RunnerList -Value $labelsText)
            if ($labels.Count -gt 0) {
                $runner['runsOn'] = $labels
                break
            }
            Write-Host 'Enter at least one runner label.' -ForegroundColor Yellow
        }
        Edit-RunnerContainerImage -Runner $runner -ExistingImage (Get-RunnerContainerImage -Runner $Existing)
        return $runner
    }

    function Edit-AzureRunner {
        param([System.Collections.IDictionary]$Existing)
        $runner = [ordered]@{}
        $existingPool = if ($Existing -and $Existing.Contains('pool')) { $Existing.pool } else { @{} }
        $poolType = Select-FromMenu `
            -Title 'Azure DevOps runner type' `
            -Items @('Microsoft-hosted image', 'Self-hosted agent pool') `
            -PromptGuidanceLines @(
                'Choose a Microsoft-hosted image or a self-hosted agent pool.',
                'Self-hosted pools can also use demands to select a matching agent.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($poolType -eq 0) {
            $vmImage = Read-TextWithDefault `
                -Prompt 'Microsoft-hosted image' `
                -DefaultValue $(if ($existingPool.Contains('vmImage')) { [string]$existingPool.vmImage } else { 'windows-2022' }) `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            $runner['pool'] = [ordered]@{ vmImage = $vmImage }
        }
        else {
            $poolName = Read-TextWithDefault `
                -Prompt 'Self-hosted agent pool name' `
                -DefaultValue $(if ($existingPool.Contains('name')) { [string]$existingPool.name } else { '' }) `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            $demandsText = if ($existingPool.Contains('demands')) { @($existingPool.demands) -join ', ' } else { '' }
            $runner['pool'] = [ordered]@{ name = $poolName }
            $demandList = @()
            if (-not [string]::IsNullOrWhiteSpace($demandsText)) {
                $demandAction = Select-FromMenu `
                    -Title 'Agent demands' `
                    -Items @('Keep current demands', 'Change demands', 'Remove demands') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($demandAction -eq 0) {
                    $demandList = @(ConvertTo-RunnerList -Value $demandsText)
                }
                elseif ($demandAction -eq 1) {
                    $demands = Read-TextWithDefault `
                        -Prompt 'Agent demands (comma-separated)' `
                        -PromptGuidanceLines @('For example: Agent.OS -equals Linux, npm -equals true.') `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    $demandList = @(ConvertTo-RunnerList -Value $demands)
                }
            }
            else {
                $demands = Read-TextWithDefault `
                    -Prompt 'Agent demands (comma-separated, optional)' `
                    -AllowEmpty `
                    -PromptGuidanceLines @('For example: Agent.OS -equals Linux, npm -equals true.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                $demandList = @(ConvertTo-RunnerList -Value $demands)
            }
            if ($demandList.Count -gt 0) { $runner.pool['demands'] = $demandList }
        }
        Edit-RunnerContainerImage -Runner $runner -ExistingImage (Get-RunnerContainerImage -Runner $Existing)
        return $runner
    }

    function Edit-GitLabRunner {
        param([System.Collections.IDictionary]$Existing)
        $runner = [ordered]@{}
        $existingTags = if ($Existing -and $Existing.Contains('tags')) { @($Existing.tags) -join ', ' } else { 'windows' }
        while ($true) {
            $tagsText = Read-TextWithDefault `
                -Prompt 'GitLab runner tags (comma-separated)' `
                -DefaultValue $existingTags `
                -PromptGuidanceLines @(
                    'Use tags that match a runner available to this project, for example windows or saas-windows-medium-amd64.',
                    'Package Deployer requires a Windows runner.'
                ) `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            $tags = @(ConvertTo-RunnerList -Value $tagsText)
            if ($tags.Count -gt 0) {
                $runner['tags'] = $tags
                break
            }
            Write-Host 'Enter at least one runner tag.' -ForegroundColor Yellow
        }
        $existingImage = if ($Existing -and $Existing.Contains('image')) { [string]$Existing.image } else { '' }
        $image = Read-TextWithDefault `
            -Prompt 'GitLab job image (optional; leave blank for the runner default)' `
            -DefaultValue $existingImage `
            -AllowEmpty `
            -PromptGuidanceLines @('Use a fully qualified image reference, for example mcr.microsoft.com/powershell:latest.') `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if (-not [string]::IsNullOrWhiteSpace($image)) { $runner['image'] = $image }
        return $runner
    }

    $providerName = $Provider
    if (-not $configuration.Contains($providerName)) {
        $configuration[$providerName] = [ordered]@{}
    }
    $providerSettings = $configuration[$providerName]
    $editRunner = if ($providerName -eq 'GitHub') { ${function:Edit-GitHubRunner} } elseif ($providerName -eq 'GitLab') { ${function:Edit-GitLabRunner} } else { ${function:Edit-AzureRunner} }
    $providerSettings['default'] = & $editRunner $(if ($providerSettings.Contains('default')) { $providerSettings.default } else { @{} })

    while ($true) {
            $scopeItems = @('Build', 'Export', 'Import', 'Deployment', 'Done')
            $scopeSelection = Select-FromMenu `
                -Title "$Provider job overrides" `
                -Items $scopeItems `
                -PromptGuidanceLines @('Overrides replace the matching provider default for only the selected job scope.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if ($scopeSelection -eq 4 -or $null -eq $scopeSelection) { break }

            $scope = $scopeItems[$scopeSelection].ToLowerInvariant()
            $existingOverride = if ($providerSettings.Contains('jobs') -and $providerSettings.jobs.Contains($scope)) { $providerSettings.jobs[$scope] } else { @{} }
            $overrideAction = Select-FromMenu `
                -Title "Configure $scope runner override" `
                -Items @('Configure override', 'Remove override', 'Back') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if ($overrideAction -eq 0) {
                if (-not $providerSettings.Contains('jobs')) { $providerSettings['jobs'] = [ordered]@{} }
                $providerSettings.jobs[$scope] = & $editRunner $existingOverride
            }
            elseif ($overrideAction -eq 1 -and $providerSettings.Contains('jobs')) {
                $providerSettings.jobs.Remove($scope)
                if ($providerSettings.jobs.Count -eq 0) { $providerSettings.Remove('jobs') }
        }
    }

    [void](Assert-SetupRunnerConfiguration -Configuration $configuration)
    return $configuration
}
