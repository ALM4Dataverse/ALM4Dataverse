function Get-AlmConfigForSetup {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath
    )

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        return @{}
    }

    try {
        return (Import-PowerShellDataFile -LiteralPath $ConfigPath -ErrorAction Stop)
    }
    catch {
        throw "Could not import ALM setup configuration '$ConfigPath': $($_.Exception.Message)"
    }
}

function Assert-AlmConfiguredSetupSource {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$Provider,
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Reference
    )

    if ($Configuration['provider'] -ne $Provider -or $Configuration['repository'] -ne $Repository -or $Configuration['ref'] -cne $Reference) {
        throw "Setup was started for '$Repository' at '$Reference', but alm-config.psd1 on the application default branch specifies '$($Configuration['repository'])' at '$($Configuration['ref'])'. Merge any local change to alm-config.psd1 into the default branch, then run alm4d again."
    }
}

function Get-OptionalAlmConfigForSetup {
    <#
    .SYNOPSIS
        Reads an existing configuration for artifact generation without blocking on parse errors.
    .DESCRIPTION
        Preview can run against a scaffold, and setup can regenerate a configuration
        that does not parse yet. An unreadable file is treated as empty so generation
        can replace it; unknown-key preservation applies only when the file parses.
    .PARAMETER ConfigPath
        Path to the existing alm-config.psd1 file.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath
    )

    try {
        return Get-AlmConfigForSetup -ConfigPath $ConfigPath
    }
    catch {
        Write-Verbose "Ignoring unreadable configuration '$ConfigPath' while generating setup artifacts: $($_.Exception.Message)"
        return @{}
    }
}

function ConvertFrom-AlmConfigContentForSetup {
    <#
    .SYNOPSIS
        Imports a committed alm-config.psd1 value without changing the repository.
    .DESCRIPTION
        Writes the supplied data-file text to a uniquely named temporary PSD1,
        imports it with Import-PowerShellDataFile, and removes the temporary file.
        Invalid data or filesystem failures throw with setup context.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter()][AllowEmptyString()][string]$ConfigContent = ''
    )

    if ([string]::IsNullOrWhiteSpace($ConfigContent)) {
        return @{}
    }

    $temporaryPath = Join-Path ([System.IO.Path]::GetTempPath()) ("alm-config-setup-" + [guid]::NewGuid().ToString('n') + '.psd1')
    try {
        Set-Content -LiteralPath $temporaryPath -Value $ConfigContent -NoNewline
        $configuration = Import-PowerShellDataFile -LiteralPath $temporaryPath -ErrorAction Stop
        if ($configuration -isnot [System.Collections.IDictionary]) {
            throw 'The root value must be a hashtable.'
        }
        return $configuration
    }
    catch {
        throw "Could not import committed alm-config.psd1 content: $($_.Exception.Message)"
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath) {
            Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction Stop
        }
    }
}

function ConvertFrom-AlmSetupPowerShellDataValue {
    <#
    .SYNOPSIS
        Parses one typed PowerShell data value without executing it.
    .DESCRIPTION
        Wraps the text in a temporary alm-config.psd1-shaped file so
        Import-PowerShellDataFile supplies hashtables, arrays, scriptblocks, Booleans
        and numbers. Scriptblocks are returned as data and are never invoked. Invalid
        text throws with setup context.
    .PARAMETER Text
        PowerShell data expression, for example '$true', '@(1, 2)', or '{ param() 1 }'.
    .OUTPUTS
        The parsed value, or $null for blank input.
    #>
    [CmdletBinding()]
    [OutputType([object], [object[]])]
    param([Parameter()][AllowEmptyString()][string]$Text = '')

    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $parsed = ConvertFrom-AlmConfigContentForSetup -ConfigContent "@{ value = $Text }"
    # The unary comma keeps a single-element array as an array when PowerShell
    # enumerates the function output.
    return , $parsed.value
}

function Format-AlmSetupPowerShellDataValue {
    <#
    .SYNOPSIS
        Formats an imported configuration value for a prompt or menu row.
    .DESCRIPTION
        Scriptblocks render as their data-file source rather than their bare body so a
        reviewer sees the braces. Arrays and maps render as data literals; scalars use
        their text form.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Value)

    if ($null -eq $Value) { return '' }
    if ($Value -is [scriptblock]) {
        $text = $Value.ToString().Trim()
        if ($text.StartsWith('{') -and $text.EndsWith('}')) { return $text }
        return "{$text}"
    }
    if ($Value -is [System.Collections.IDictionary] -or ($Value -is [System.Collections.IList] -and $Value -isnot [string])) {
        return ConvertTo-SetupPowerShellDataLiteral -Value $Value
    }
    return [string]$Value
}

function Test-SetupConfigurationDataEqual {
    <#
    .SYNOPSIS
        Compares imported configuration data without considering key order or quoting.
    .DESCRIPTION
        Dictionaries compare by key (ignoring case) and value, arrays compare by item
        order, scriptblocks compare by source text, and scalars compare by value. This
        lets setup recognize a committed alm-config.psd1 whose keys were reordered as
        unchanged instead of rewriting or staging it.
    .PARAMETER Left
        First value to compare.
    .PARAMETER Right
        Second value to compare.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][object]$Left,
        [Parameter()][AllowNull()][object]$Right
    )

    if ($null -eq $Left -or $null -eq $Right) {
        return ($null -eq $Left -and $null -eq $Right)
    }

    if ($Left -is [System.Collections.IDictionary] -or $Right -is [System.Collections.IDictionary]) {
        if ($Left -isnot [System.Collections.IDictionary] -or $Right -isnot [System.Collections.IDictionary]) {
            return $false
        }
        if ($Left.Count -ne $Right.Count) {
            return $false
        }

        foreach ($leftKey in @($Left.Keys)) {
            $matchingRightKey = $null
            $foundRightKey = $false
            foreach ($rightKey in @($Right.Keys)) {
                if ([string]::Equals([string]$leftKey, [string]$rightKey, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $matchingRightKey = $rightKey
                    $foundRightKey = $true
                    break
                }
            }
            if (-not $foundRightKey -or
                -not (Test-SetupConfigurationDataEqual -Left $Left[$leftKey] -Right $Right[$matchingRightKey])) {
                return $false
            }
        }
        return $true
    }

    if ($Left -is [System.Array] -or $Left -is [System.Collections.IList]) {
        if ($Right -isnot [System.Array] -and $Right -isnot [System.Collections.IList]) {
            return $false
        }
        $leftItems = @($Left)
        $rightItems = @($Right)
        if ($leftItems.Count -ne $rightItems.Count) {
            return $false
        }
        for ($index = 0; $index -lt $leftItems.Count; $index++) {
            if (-not (Test-SetupConfigurationDataEqual -Left $leftItems[$index] -Right $rightItems[$index])) {
                return $false
            }
        }
        return $true
    }

    if ($Left -is [scriptblock] -or $Right -is [scriptblock]) {
        return (
            $Left -is [scriptblock] -and
            $Right -is [scriptblock] -and
            [string]::Equals($Left.ToString(), $Right.ToString(), [System.StringComparison]::Ordinal)
        )
    }

    if ($Left -is [string] -or $Right -is [string]) {
        return (
            $Left -is [string] -and
            $Right -is [string] -and
            [string]::Equals($Left, $Right, [System.StringComparison]::Ordinal)
        )
    }

    if ($Left -is [bool] -or $Right -is [bool]) {
        return (
            $Left -is [bool] -and
            $Right -is [bool] -and
            $Left -eq $Right
        )
    }

    if ($Left -is [ValueType] -and $Right -is [ValueType]) {
        try {
            return ([decimal]$Left -eq [decimal]$Right)
        }
        catch {
            return $Left.Equals($Right)
        }
    }

    return $Left.Equals($Right)
}

function Restore-SetupAlmConfigIfUnchanged {
    <#
    .SYNOPSIS
        Restores alm-config.psd1 when writers only changed its representation.
    .DESCRIPTION
        Writers edit values through parsed data, which can reorder or requote entries
        without changing their meaning. Restoring the original text keeps a no-edit
        apply byte-identical and prevents ordering-only commits. Returns true when the
        original text was restored, false when the generated configuration differs.
    .PARAMETER ConfigPath
        Path to the generated alm-config.psd1.
    .PARAMETER OriginalContent
        Text read before generation, or null when the file did not exist.
    .PARAMETER OriginalBytes
        Raw bytes read before generation, so a restored file keeps its exact encoding.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter()][AllowNull()][string]$OriginalContent,
        [Parameter()][AllowNull()][byte[]]$OriginalBytes
    )

    if ($null -eq $OriginalContent -or -not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        return $false
    }

    $generatedContent = [System.IO.File]::ReadAllText($ConfigPath)
    if (-not (Test-SetupGeneratedFileContentUnchanged `
            -RelativePath 'alm-config.psd1' `
            -BeforeContent $OriginalContent `
            -AfterContent $generatedContent)) {
        return $false
    }

    if ($generatedContent -cne $OriginalContent) {
        if ($null -ne $OriginalBytes) {
            [System.IO.File]::WriteAllBytes($ConfigPath, $OriginalBytes)
        }
        else {
            [System.IO.File]::WriteAllText($ConfigPath, $OriginalContent)
        }
    }
    return $true
}

function ConvertTo-AlmLegacyBranchConfiguration {
    <#
    .SYNOPSIS
        Builds a branches map from facts discovered in a repository configured before branch settings were committed.
    .DESCRIPTION
        Each discovered branch becomes an entry, even when it has no settings, so its name is retained.
        Only non-empty settings are written. buildValidation is written only when BUILD names an
        environment, and it carries the legacy global baselineRelease when one is set. Providers decide
        which discovered facts count as evidence.
    .PARAMETER BranchFacts
        Objects with BranchName, DevEnvironmentName, DeploymentEnvironmentNames and BuildEnvironmentName.
    .PARAMETER LegacyBaselineRelease
        Global buildValidation.baselineRelease from the legacy file, or empty.
    .OUTPUTS
        System.Collections.Hashtable keyed by branch name.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$BranchFacts,
        [Parameter()][string]$LegacyBaselineRelease = ''
    )

    $branches = @{}
    foreach ($fact in $BranchFacts) {
        $branchEntry = @{}
        if (-not [string]::IsNullOrWhiteSpace([string]$fact.DevEnvironmentName)) {
            $branchEntry['developmentEnvironment'] = [string]$fact.DevEnvironmentName
        }

        $deploymentEnvironments = @($fact.DeploymentEnvironmentNames | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        if ($deploymentEnvironments.Count -gt 0) {
            $branchEntry['deploymentEnvironments'] = $deploymentEnvironments
        }

        if (-not [string]::IsNullOrWhiteSpace([string]$fact.BuildEnvironmentName)) {
            $buildValidation = @{ environmentName = [string]$fact.BuildEnvironmentName }
            if (-not [string]::IsNullOrWhiteSpace($LegacyBaselineRelease)) {
                $buildValidation['baselineRelease'] = $LegacyBaselineRelease
            }
            $branchEntry['buildValidation'] = $buildValidation
        }

        $branches[[string]$fact.BranchName] = $branchEntry
    }

    return $branches
}

function Get-AlmSetupBranchConfiguration {
    <#
    .SYNOPSIS
        Returns one branch's setup settings by case-insensitive branch name.
    .DESCRIPTION
        A missing branches map or branch returns an empty hashtable. Malformed branch
        maps and branch values throw rather than silently reverting to workflow discovery.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary], [System.Collections.Hashtable])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$BranchName
    )

    if (-not $Config.Contains('branches') -or $null -eq $Config.branches) {
        return @{}
    }
    if ($Config.branches -isnot [System.Collections.IDictionary]) {
        throw 'The branches setting in alm-config.psd1 must be a hashtable keyed by branch name.'
    }

    foreach ($configuredBranchName in $Config.branches.Keys) {
        if ([string]$configuredBranchName -ieq $BranchName) {
            $branchConfiguration = $Config.branches[$configuredBranchName]
            if ($branchConfiguration -isnot [System.Collections.IDictionary]) {
                throw "Configuration for branch '$BranchName' in alm-config.psd1 must be a hashtable."
            }
            return $branchConfiguration
        }
    }

    return @{}
}

function Assert-AlmSetupConfigurationForApply {
    <#
    .SYNOPSIS
        Validates the minimum setup metadata required to generate repository artifacts.
    .DESCRIPTION
        ApplyConfig requires an explicit provider, shared repository/ref, and at least
        one branch. It never infers missing values from existing caller files.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][ValidateSet('GitHub', 'azDO', 'GitLab')][string]$Provider
    )

    if ([string](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'provider') -ine $Provider) {
        throw "ApplyConfig requires alm-config.psd1 to declare provider = '$Provider'."
    }

    foreach ($propertyName in @('repository', 'ref')) {
        if (
            -not $Configuration.Contains($propertyName) -or
            $Configuration[$propertyName] -isnot [string] -or
            [string]::IsNullOrWhiteSpace($Configuration[$propertyName])
        ) {
            throw "ApplyConfig requires a non-empty '$propertyName' string in alm-config.psd1."
        }
    }

    if (-not $Configuration.Contains('branches') -or $Configuration.branches -isnot [System.Collections.IDictionary] -or $Configuration.branches.Count -eq 0) {
        throw 'ApplyConfig requires a non-empty branches map in alm-config.psd1.'
    }

    foreach ($branchName in $Configuration.branches.Keys) {
        if ([string]::IsNullOrWhiteSpace([string]$branchName)) {
            throw 'ApplyConfig requires every branches map key to be a non-empty branch name.'
        }
        if ($Configuration.branches[$branchName] -isnot [System.Collections.IDictionary]) {
            throw "Configuration for branch '$branchName' in alm-config.psd1 must be a hashtable."
        }
    }

    return $Configuration
}

function Get-AlmSetupBuildValidationEnvironmentMap {
    <#
    .SYNOPSIS
        Builds a branch-to-environment map for generated BUILD callers.
    .DESCRIPTION
        Includes only enabled branches and throws when an enabled branch lacks a
        branch name or validation environment. Keys are normalized to plain branch
        names: a refs/heads/ key is stripped, while tag and other ref keys are
        rejected because the map selects branch runs at runtime. Keys that cannot
        become an Azure Pipelines job identifier are rejected here, so setup never
        generates a pipeline that fails to compile for every branch.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][array]$BranchStates
    )

    # The shared template maps these printable branch punctuation characters to
    # safe identifier fragments. Azure Pipelines job identifiers allow only
    # letters, digits, '-' and '_', so any other character (including non-ASCII
    # branch names, which the template cannot escape) would break compilation.
    $escapedBranchCharacters = 'A-Za-z0-9_!"#$%&''()*+,\-./:;<=>?@\[\]\\^`{|}~'

    $environments = [ordered]@{}
    $seenBranchNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($branchState in $BranchStates) {
        if (-not [bool](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnabled')) {
            continue
        }

        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BranchName')
        $environmentConfiguration = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnvironmentConfiguration'
        $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'ShortName')
        if ([string]::IsNullOrWhiteSpace($environmentName)) {
            $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnvironmentName')
        }

        # Accept a ref-form branch key, which older setup state and hand-edited
        # configuration can contain, but never treat a tag or other ref as a branch.
        $branchName = $branchName.Trim()
        if ($branchName -match '^refs/heads/(?<name>.+)$') {
            $branchName = $Matches.name
        }
        elseif ($branchName -match '^refs/tags/') {
            throw "BUILD validation cannot map '$branchName' because it is a tag, not a branch. Use the branch name without a ref prefix."
        }
        elseif ($branchName -match '^refs/') {
            throw "BUILD validation cannot map '$branchName' because it is not a refs/heads branch. Use the branch name without a ref prefix."
        }

        if ([string]::IsNullOrWhiteSpace($branchName) -or [string]::IsNullOrWhiteSpace($environmentName)) {
            throw 'Enabled BUILD validation state must include a branch name and environment name.'
        }

        if ($branchName -notmatch "^[$escapedBranchCharacters]+$") {
            $invalidCharacter = [regex]::Match($branchName, "[^$escapedBranchCharacters]").Value
            throw "BUILD validation cannot map branch '$branchName' because '$invalidCharacter' cannot be used in a generated CI job name. Rename the branch using letters, digits and standard branch punctuation such as '/', '-' or '_'."
        }

        if (-not $seenBranchNames.Add($branchName)) {
            throw "BUILD validation maps branch '$branchName' more than once. Remove the duplicate branch entry, including any refs/heads/ prefix that resolves to the same name."
        }

        $environments[$branchName] = $environmentName
    }

    return $environments
}

function Get-AlmSetupScheduledAnalysisEnvironmentName {
    <#
    .SYNOPSIS
        Validates and returns the environments opted in to scheduled COMPARE runs.
    .DESCRIPTION
        An omitted or null list disables scheduled analysis. Every name must match a
        configured deployment environment, ignoring case, and duplicates are rejected.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$BranchConfiguration,
        [Parameter(Mandatory)][string]$BranchName,
        [Parameter()][AllowEmptyCollection()][string[]]$DeploymentEnvironmentNames = @()
    )

    if (-not $BranchConfiguration.Contains('scheduledAnalysisEnvironments') -or
        $null -eq $BranchConfiguration.scheduledAnalysisEnvironments) {
        return [string[]]@()
    }

    $configuredNames = $BranchConfiguration.scheduledAnalysisEnvironments
    if ($configuredNames -isnot [array]) {
        throw "The scheduledAnalysisEnvironments setting for branch '$BranchName' must be an array of environment names."
    }

    $deploymentNameSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($environmentName in $DeploymentEnvironmentNames) {
        [void]$deploymentNameSet.Add([string]$environmentName)
    }

    $seenNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $scheduledNames = [System.Collections.Generic.List[string]]::new()
    foreach ($environmentName in $configuredNames) {
        if ($environmentName -isnot [string] -or [string]::IsNullOrWhiteSpace($environmentName)) {
            throw "The scheduledAnalysisEnvironments setting for branch '$BranchName' must contain non-empty environment names."
        }
        if (-not $deploymentNameSet.Contains($environmentName)) {
            throw "Scheduled analysis for branch '$BranchName' names environment '$environmentName', which is not in deploymentEnvironments."
        }
        if (-not $seenNames.Add($environmentName)) {
            throw "The scheduledAnalysisEnvironments setting for branch '$BranchName' contains duplicate environment '$environmentName'."
        }
        $scheduledNames.Add($environmentName)
    }

    return [string[]]@($scheduledNames.ToArray())
}

function Get-AlmSetupConfiguration {
    <#
    .SYNOPSIS
        Builds the provider-neutral setup portion of alm-config.psd1.
    .DESCRIPTION
        Serializes shared provider/repository/ref keys, flat provider-specific options,
        and each branch's development, deployment, scheduled analysis and BUILD validation settings.
        Only DevEnvironmentConfiguration marks a DEV environment; ExistingDevEnvironment
        is used just when the caller omits that property, so a saved decision to have no
        DEV environment is preserved.
        Disabled BUILD validation is written explicitly to prevent legacy global
        selectors from being inherited by that branch. Unknown properties on an
        existing branch entry and inside its buildValidation block are copied into the
        generated entry, so a later setup write does not drop supported settings that
        the guided editors do not own.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][ValidateSet('GitHub', 'azDO', 'GitLab')][string]$Provider,
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Ref,
        [Parameter(Mandatory)][array]$BranchStates,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter()][AllowNull()][System.Collections.IDictionary]$RunnerConfiguration,
        [Parameter()][System.Collections.IDictionary]$ConfigurationSettings = @{},
        [Parameter()][AllowNull()][System.Collections.IDictionary]$ExistingConfiguration
    )

    $settings = [ordered]@{
        provider = $Provider
        repository = $Repository
        ref = $Ref
    }
    foreach ($option in $ProviderOptions.GetEnumerator()) {
        $settings[[string]$option.Key] = $option.Value
    }
    if ($PSBoundParameters.ContainsKey('RunnerConfiguration')) {
        [void](Assert-SetupRunnerConfiguration -Configuration $RunnerConfiguration)
        $settings.runner = $RunnerConfiguration
    }
    elseif ($ProviderOptions.Contains('runner')) {
        [void](Assert-SetupRunnerConfiguration -Configuration $ProviderOptions.runner)
        $settings.runner = $ProviderOptions.runner
    }
    elseif ($null -ne $ExistingConfiguration -and $ExistingConfiguration.Contains('runner')) {
        $settings.runner = Get-SetupRunnerConfiguration -Configuration $ExistingConfiguration
    }
    foreach ($settingMap in $ConfigurationSettings.GetEnumerator()) {
        if ([string]$settingMap.Key -eq 'environmentValueSources') {
            $settings['environmentValueSources'] = Get-SetupNormalizedEnvironmentValueSources -Sources $settingMap.Value
            continue
        }
        $settings[[string]$settingMap.Key] = $settingMap.Value
    }

    $branches = [ordered]@{}
    foreach ($branchState in $BranchStates) {
        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BranchName')
        if ([string]::IsNullOrWhiteSpace($branchName)) {
            throw 'Branch setup state must include a non-empty BranchName.'
        }

        $devEnvironment = Get-BranchSetupDevEnvironment -BranchState $branchState
        $developmentEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $devEnvironment -PropertyName 'ShortName')
        $deploymentEnvironmentNames = @(
            Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'DeploymentEnvironments' |
                ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName') } |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        )
        $scheduledAnalysisEnvironmentNames = @(
            Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'DeploymentEnvironments' |
                Where-Object { [bool](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ScheduledAnalysisEnabled') } |
                ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName') } |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        )

        $buildValidationEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnabled')
        $buildEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnvironmentConfiguration'
        $buildEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $buildEnvironment -PropertyName 'ShortName')
        if ([string]::IsNullOrWhiteSpace($buildEnvironmentName)) {
            $buildEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnvironmentName')
        }
        if ($buildValidationEnabled -and [string]::IsNullOrWhiteSpace($buildEnvironmentName)) {
            throw "BUILD validation for branch '$branchName' is enabled but has no environment name."
        }

        $branchEntry = [ordered]@{
            developmentEnvironment        = $developmentEnvironmentName
            deploymentEnvironments        = $deploymentEnvironmentNames
            scheduledAnalysisEnvironments = $scheduledAnalysisEnvironmentNames
            buildValidation               = [ordered]@{
                environmentName = $(if ($buildValidationEnabled) { $buildEnvironmentName } else { '' })
                baselineRelease = $(if ($buildValidationEnabled) { [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationBaselineRelease') } else { '' })
            }
        }

        $existingBranch = $null
        if ($null -ne $ExistingConfiguration -and
            $ExistingConfiguration.Contains('branches') -and
            $ExistingConfiguration.branches -is [System.Collections.IDictionary]) {
            foreach ($existingBranchName in $ExistingConfiguration.branches.Keys) {
                if ([string]$existingBranchName -ieq $branchName) {
                    $existingBranch = $ExistingConfiguration.branches[$existingBranchName]
                    break
                }
            }
        }
        if ($existingBranch -is [System.Collections.IDictionary]) {
            foreach ($existingProperty in @($existingBranch.Keys)) {
                if ([string]$existingProperty -in @('developmentEnvironment', 'deploymentEnvironments', 'scheduledAnalysisEnvironments', 'buildValidation')) { continue }
                $branchEntry[[string]$existingProperty] = $existingBranch[$existingProperty]
            }
            if ($existingBranch.Contains('buildValidation') -and $existingBranch.buildValidation -is [System.Collections.IDictionary]) {
                foreach ($existingProperty in @($existingBranch.buildValidation.Keys)) {
                    if ([string]$existingProperty -in @('environmentName', 'baselineRelease')) { continue }
                    $branchEntry.buildValidation[[string]$existingProperty] = $existingBranch.buildValidation[$existingProperty]
                }
            }
        }

        $branches[$branchName] = $branchEntry
    }
    $settings.branches = $branches
    return $settings
}

function Set-AlmConfigSetupSettingsInFile {
    <#
    .SYNOPSIS
        Updates selected top-level setup settings while preserving unrelated source.
    .PARAMETER Settings
        A hashtable of provider, repository, ref, provider options and branch settings.
        Values must be PowerShell data types; scriptblocks and arbitrary objects fail.
    .PARAMETER RemoveSetting
        Root setting names to delete so an omitted value can inherit a shared default.
        A name cannot appear in both Settings and RemoveSetting. Missing names are
        ignored, and an attached trailing comment and line ending are removed with the
        entry.
    .DESCRIPTION
        Replaces only the selected root values, inserts missing keys or removes selected
        keys. A value whose parsed data already matches is left byte-for-byte untouched
        so key order and quoting cannot cause ordering-only changes. Existing comments
        and unrelated configuration remain untouched. Missing files require
        CreateIfMissing. Parse, shape and unsupported-value errors throw; writes are not
        transactional. Returns whether the file text changed.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter()][AllowEmptyCollection()][string[]]$RemoveSetting = @(),
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update ALM setup settings')) {
        return $false
    }

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        if (-not $CreateIfMissing) {
            throw "alm-config.psd1 not found: $ConfigPath"
        }

        if (-not [string]::IsNullOrWhiteSpace($TemplatePath) -and (Test-Path -LiteralPath $TemplatePath)) {
            Copy-Item -LiteralPath $TemplatePath -Destination $ConfigPath -Force
        }
        else {
            Set-Content -LiteralPath $ConfigPath -Value "@{`n}`n" -NoNewline
        }
    }

    $configContent = Get-Content -LiteralPath $ConfigPath -Raw
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($configContent, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        throw "Could not parse existing alm-config.psd1 '$ConfigPath': $($parseErrors[0].Message)"
    }

    $rootHashtable = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.HashtableAst]
    }, $false)
    if (-not $rootHashtable) {
        throw "Could not find the root hashtable in '$ConfigPath'."
    }

    $lineEnding = if ($configContent -match "`r`n") { "`r`n" } else { "`n" }
    $existingSettings = $null
    $replacements = @()
    $insertions = @()
    $removeSettings = [System.Collections.Generic.List[string]]::new()
    $automaticRemoveSettings = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($removeKeyName in @($RemoveSetting)) {
        if (-not [string]::IsNullOrWhiteSpace($removeKeyName)) {
            $removeSettings.Add($removeKeyName)
        }
    }
    foreach ($setting in $Settings.GetEnumerator()) {
        $keyName = [string]$setting.Key
        if ([string]::IsNullOrWhiteSpace($keyName)) {
            throw 'ALM setup setting names cannot be empty.'
        }
        # An empty staticAnalysis map means every override was cleared or reset.
        # Remove the root key so the shared defaults apply with no application block.
        if ($keyName -ieq 'staticAnalysis' -and
            $setting.Value -is [System.Collections.IDictionary] -and
            $setting.Value.Count -eq 0) {
            $removeSettings.Add($keyName)
            [void]$automaticRemoveSettings.Add($keyName)
            continue
        }

        $settingEntry = $rootHashtable.KeyValuePairs | Where-Object {
            $keyText = $_.Item1.Extent.Text.Trim()
            $keyText.Trim("'").Trim('"') -ieq $keyName
        } | Select-Object -First 1

        if ($settingEntry) {
            # Replacing a value whose meaning did not change rewrites key order and
            # quoting, which would create a commit on every setup run. Imported data
            # loses source order, so compare the data instead of the serialized text.
            if ($null -eq $existingSettings) {
                try {
                    $existingSettings = Import-PowerShellDataFile -LiteralPath $ConfigPath -ErrorAction Stop
                }
                catch {
                    Write-Verbose "Could not import '$ConfigPath' for an unchanged-value check: $($_.Exception.Message)"
                }
            }
            if ($existingSettings -is [System.Collections.IDictionary] -and
                $existingSettings.Contains($keyName) -and
                (Test-SetupConfigurationDataEqual -Left $existingSettings[$keyName] -Right $setting.Value)) {
                continue
            }
        }

        # Root entries are indented four spaces, so nested maps and arrays must use the
        # same base indentation instead of starting every continuation line at column zero.
        $serializedValue = ConvertTo-SetupPowerShellDataLiteral -Value $setting.Value -Indent 4

        if ($settingEntry) {
            $valueExtent = $settingEntry.Item2.Extent
            $replacements += [pscustomobject]@{
                StartOffset = $valueExtent.StartOffset
                EndOffset   = $valueExtent.EndOffset
                Value       = $serializedValue
            }
        }
        else {
            # Match the generated template: simple names stay unquoted and only names
            # that would not parse as bare keys are quoted.
            $keyText = if ($keyName -match '^[A-Za-z_][A-Za-z0-9_]*$') { $keyName } else { "'" + $keyName.Replace("'", "''") + "'" }
            $insertions += "    $keyText = $serializedValue"
        }
    }

    foreach ($removeKeyName in $removeSettings) {
        if ([string]::IsNullOrWhiteSpace($removeKeyName)) {
            continue
        }
        if ($Settings.Contains($removeKeyName) -and -not $automaticRemoveSettings.Contains($removeKeyName)) {
            throw "ALM setup setting '$removeKeyName' cannot be written and removed in one update."
        }

        $settingEntry = $rootHashtable.KeyValuePairs | Where-Object {
            $keyText = $_.Item1.Extent.Text.Trim()
            $keyText.Trim("'").Trim('"') -ieq $removeKeyName
        } | Select-Object -First 1
        if (-not $settingEntry) {
            continue
        }

        # Include the entry's indentation and line ending so removing a key does not
        # leave a blank line or trailing spaces behind. A comment on the same line
        # belongs to the removed value.
        $removalStart = $settingEntry.Item1.Extent.StartOffset
        $lineStart = 0
        $previousLineEnd = $configContent.LastIndexOf("`n", [Math]::Max(0, $removalStart - 1))
        if ($previousLineEnd -ge 0) {
            $lineStart = $previousLineEnd + 1
        }
        $prefixText = $configContent.Substring($lineStart, $removalStart - $lineStart)
        if ($prefixText -match '^[ \t]*$') {
            $removalStart = $lineStart
        }

        $removalEnd = $settingEntry.Item2.Extent.EndOffset
        while ($removalEnd -lt $configContent.Length -and ($configContent[$removalEnd] -eq ' ' -or $configContent[$removalEnd] -eq "`t")) {
            $removalEnd++
        }
        if ($removalEnd -lt $configContent.Length -and $configContent[$removalEnd] -eq '#') {
            $commentEnd = $configContent.IndexOf("`n", $removalEnd)
            $removalEnd = if ($commentEnd -lt 0) { $configContent.Length } else { $commentEnd }
        }
        if ($removalEnd -lt $configContent.Length -and ($configContent[$removalEnd] -eq ',' -or $configContent[$removalEnd] -eq ';')) {
            $removalEnd++
        }
        while ($removalEnd -lt $configContent.Length -and ($configContent[$removalEnd] -eq ' ' -or $configContent[$removalEnd] -eq "`t")) {
            $removalEnd++
        }
        if ($removalEnd -lt $configContent.Length -and $configContent[$removalEnd] -eq "`r") {
            $removalEnd++
        }
        if ($removalEnd -lt $configContent.Length -and $configContent[$removalEnd] -eq "`n") {
            $removalEnd++
        }

        $replacements += [pscustomobject]@{
            StartOffset = $removalStart
            EndOffset   = $removalEnd
            Value       = ''
        }
    }

    $updatedContent = $configContent
    if ($insertions.Count -gt 0) {
        $insertOffset = $rootHashtable.Extent.EndOffset - 1
        $prefix = if ($insertOffset -gt 0 -and $configContent.Substring(0, $insertOffset).EndsWith($lineEnding)) { '' } else { $lineEnding }
        $insertText = $prefix + ($insertions -join $lineEnding) + $lineEnding
        $replacements += [pscustomobject]@{
            StartOffset = $insertOffset
            EndOffset   = $insertOffset
            Value       = $insertText
        }
    }

    foreach ($replacement in @($replacements | Sort-Object StartOffset -Descending)) {
        $updatedContent = $updatedContent.Substring(0, $replacement.StartOffset) +
            $replacement.Value +
            $updatedContent.Substring($replacement.EndOffset)
    }

    $hasChanges = ($updatedContent -ne $configContent)
    if ($hasChanges) {
        Set-Content -LiteralPath $ConfigPath -Value $updatedContent -NoNewline
    }

    return $hasChanges
}
