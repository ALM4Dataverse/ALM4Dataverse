function Get-SetupBuildExportTuningDefinition {
    <#
    .SYNOPSIS
        Returns the supported build, export and deployment tuning settings.
    .DESCRIPTION
        One entry per alm-config.psd1 setting that guided setup can edit. Scope groups
        the settings into Advanced submenu editors. Path is the dotted location in
        alm-config.psd1 and is also the editor's dictionary key. Kind selects value
        validation and editing. The order matches the shared defaults file so generated
        configuration keeps a familiar sequence.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the supported settings collection as one value.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

    return @(
        [pscustomobject]@{
            Path        = 'buildVersion.default'
            Scope       = 'Version'
            Label       = 'Default version base'
            Kind        = 'Version'
            Description = 'MAJOR.MINOR release base used by BUILD and EXPORT on branches without an override.'
        }
        [pscustomobject]@{
            Path        = 'buildVersion.branches'
            Scope       = 'Version'
            Label       = 'Branch version overrides'
            Kind        = 'BranchVersions'
            Description = 'Full branch names mapped to MAJOR.MINOR release bases.'
        }
        [pscustomobject]@{
            Path        = 'export.parallel'
            Scope       = 'Export'
            Label       = 'Export in parallel'
            Kind        = 'Boolean'
            Description = 'Exports managed and unmanaged packages concurrently.'
        }
        [pscustomobject]@{
            Path        = 'export.maxParallel'
            Scope       = 'Export'
            Label       = 'Maximum parallel exports'
            Kind        = 'Integer'
            Minimum     = 1
            Maximum     = 8
            Description = 'Maximum simultaneous package exports, including both packages of one solution.'
        }
        [pscustomobject]@{
            Path        = 'export.maxConcurrentOperations'
            Scope       = 'Export'
            Label       = 'Maximum concurrent export operations'
            Kind        = 'Integer'
            Minimum     = 1
            Maximum     = 8
            Description = 'Shared limit for package exports and environment version updates.'
        }
        [pscustomobject]@{
            Path        = 'build.parallel'
            Scope       = 'Build'
            Label       = 'Build in parallel'
            Kind        = 'Boolean'
            Description = 'Runs eligible code project builds, build commands and solution packing concurrently.'
        }
        [pscustomobject]@{
            Path        = 'build.maxParallel'
            Scope       = 'Build'
            Label       = 'Maximum parallel build tasks'
            Kind        = 'Integer'
            Minimum     = 1
            Maximum     = 8
            Description = 'Maximum concurrent code project builds, build commands or solution packs within each stage.'
        }
        [pscustomobject]@{
            Path        = 'build.versionCollisionGuard'
            Scope       = 'Build'
            Label       = 'Version collision guard'
            Kind        = 'Boolean'
            Description = 'Rejects different solution content that shares one solution version.'
        }
        [pscustomobject]@{
            Path        = 'usePackageDeployer'
            Scope       = 'Build'
            Label       = 'Build and deploy through Package Deployer (PREVIEW)'
            Kind        = 'Boolean'
            Description = 'Builds ALM4Dataverse.PackageDeployer.pdpkg.zip during BUILD and deploys managed solutions through pac package deploy. Requires Windows runners, PAC''s Windows installer and at least one managed solution; unmanaged imports still use the script deployment path.'
        }
        [pscustomobject]@{
            Path        = 'workarounds.agentFileAttachmentPaths'
            Scope       = 'Build'
            Label       = 'Agent file attachment path workaround'
            Kind        = 'Boolean'
            Description = 'Repairs PAC CLI decoded file attachment names, including encoded paths, spaces, commas and hashes, during EXPORT, BUILD and deployment.'
        }
        [pscustomobject]@{
            Path        = 'importTimeoutSeconds'
            Scope       = 'Import'
            Label       = 'Import timeout (seconds)'
            Kind        = 'Integer'
            Minimum     = 1
            Maximum     = 2147483647
            Description = 'Timeout for each solution import and Dynamics 365 app installation; also bounds parallel export, hook, operation-budget and configuration-data worker waits.'
        }
        [pscustomobject]@{
            Path        = 'buildValidation.baselineRelease'
            Scope       = 'Version'
            Label       = 'Legacy BUILD baseline fallback'
            Kind        = 'Baseline'
            Description = 'Baseline selector used only by branches without their own buildValidation.baselineRelease.'
        }
    )
}

function Test-SetupBuildExportTuningDefinitionSupported {
    <#
    .SYNOPSIS
        Reports whether the active version profile supports a tuning setting.
    .DESCRIPTION
        Tuning definitions remain in the shared catalog so validation, ownership and
        writers stay stable, while editors and summaries hide settings that an older
        ALM4Dataverse version cannot apply.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Definition
    )

    if ([string]$Definition.Path -like 'workarounds.*') {
        return (Test-SetupVersionCapabilitySupported -Capability 'workarounds')
    }
    if ([string]$Definition.Path -eq 'usePackageDeployer') {
        return (Test-SetupVersionCapabilitySupported -Capability 'package-deployer')
    }
    return $true
}

function Get-SetupBuildExportTuningDefaultSettings {
    <#
    .SYNOPSIS
        Returns the shipped values for the supported tuning settings.
    .DESCRIPTION
        Mirrors alm-config-defaults.psd1, whose values are merged into every application
        configuration. Each call returns a new ordered dictionary and a new branch map so
        an editor cannot mutate another caller's defaults. A test asserts the mirror stays
        in sync with the defaults file.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete default settings set as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    return [ordered]@{
        'buildVersion.default'            = '1.0'
        'buildVersion.branches'           = [ordered]@{}
        'export.parallel'                 = $true
        'export.maxParallel'              = 2
        'export.maxConcurrentOperations'  = 4
        'build.parallel'                  = $true
        'build.maxParallel'               = 2
        'build.versionCollisionGuard'     = $true
        'usePackageDeployer'            = $false
        'workarounds.agentFileAttachmentPaths' = $true
        'importTimeoutSeconds'            = 10800
    }
}

function Get-SetupBuildExportTuningBlockDefinition {
    <#
    .SYNOPSIS
        Returns the alm-config.psd1 block layout that the writer edits.
    .DESCRIPTION
        Block entries map a root hashtable to the supported keys it owns. The import
        timeout is a root scalar, so the layout keeps Root entries alongside Block
        entries in shared-default order.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the configuration block layout as one value.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

    return @(
        [pscustomobject]@{ Kind = 'Block'; Name = 'buildVersion'; Keys = @('default', 'branches') }
        [pscustomobject]@{ Kind = 'Block'; Name = 'export'; Keys = @('parallel', 'maxParallel', 'maxConcurrentOperations') }
        [pscustomobject]@{ Kind = 'Block'; Name = 'build'; Keys = @('parallel', 'maxParallel', 'versionCollisionGuard') }
        [pscustomobject]@{ Kind = 'Root'; Name = 'usePackageDeployer'; Keys = @() }
        [pscustomobject]@{ Kind = 'Block'; Name = 'workarounds'; Keys = @('agentFileAttachmentPaths') }
        [pscustomobject]@{ Kind = 'Root'; Name = 'importTimeoutSeconds'; Keys = @() }
        [pscustomobject]@{ Kind = 'Block'; Name = 'buildValidation'; Keys = @('baselineRelease') }
    )
}

function Get-SetupBuildExportTuningVersionError {
    <#
    .SYNOPSIS
        Returns why a MAJOR.MINOR release base is invalid, or nothing.
    .DESCRIPTION
        Matches the runtime parser in pipelines/scripts/common.ps1: two non-negative
        SemVer integers without leading zeroes, each fitting a 32-bit integer because
        the components become Dataverse solution Major.Build values.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter()][string]$Context = 'The version base'
    )

    if ($Value -isnot [string]) {
        return "$Context must be text in MAJOR.MINOR form, for example '1.0'."
    }
    if ($Value -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') {
        return "$Context '$Value' is invalid. Use two non-negative integers without leading zeroes, for example '1.4'."
    }

    foreach ($part in $Value.Split('.')) {
        $parsedPart = 0L
        if (-not [long]::TryParse($part, [ref]$parsedPart) -or $parsedPart -gt [int]::MaxValue) {
            return "$Context '$Value' is invalid. Each component must fit a 32-bit integer."
        }
    }
    return $null
}

function Get-SetupBuildExportTuningBranchNameError {
    <#
    .SYNOPSIS
        Returns why a branch key is invalid, or nothing.
    .DESCRIPTION
        Branch overrides are matched case-sensitively against the full branch name that
        BUILD and EXPORT report. Rejects ref-qualified names and the patterns Git
        disallows in a branch name, so a typo cannot create an override that never
        matches.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$BranchName)

    if ($BranchName -isnot [string] -or [string]::IsNullOrWhiteSpace($BranchName)) {
        return 'Each branch override needs a non-empty branch name.'
    }
    if ($BranchName -cne $BranchName.Trim()) {
        return "Branch override '$BranchName' must not start or end with whitespace."
    }
    if ($BranchName -match '\s') {
        return "Branch override '$BranchName' must not contain whitespace."
    }
    if ($BranchName.StartsWith('refs/', [System.StringComparison]::OrdinalIgnoreCase)) {
        return "Branch override '$BranchName' must be a branch name such as 'main' or 'release/1.x', not a ref."
    }
    if ($BranchName -eq '@') {
        return "Branch override '@' is not a valid branch name."
    }
    if ($BranchName.StartsWith('-')) {
        return "Branch override '$BranchName' must not start with '-'."
    }
    if ($BranchName.StartsWith('/') -or $BranchName.EndsWith('/') -or $BranchName.Contains('//')) {
        return "Branch override '$BranchName' must not have an empty path segment."
    }
    if ($BranchName -match '(^|/)\.' -or $BranchName.Contains('..') -or $BranchName.EndsWith('.')) {
        return "Branch override '$BranchName' must not contain '.' path segments or end with '.'."
    }
    if ($BranchName.EndsWith('.lock', [System.StringComparison]::OrdinalIgnoreCase)) {
        return "Branch override '$BranchName' must not end with '.lock'."
    }
    if ($BranchName -match '[\x00-\x20\x7f~^:?*\[\\]') {
        return "Branch override '$BranchName' contains a character that Git disallows in a branch name."
    }
    return $null
}

function Get-SetupBuildExportTuningSettingError {
    <#
    .SYNOPSIS
        Returns why one tuning value is invalid, or nothing.
    .DESCRIPTION
        Validates a single value against its definition so an editor can reject one
        typed entry without discarding the others. Integer limits mirror the runtime
        checks in pipelines/scripts; branch overrides validate every key and value.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Definition,
        [Parameter()][AllowNull()][object]$Value
    )

    switch ($Definition.Kind) {
        'Boolean' {
            if ($Value -isnot [bool]) {
                return "Setting '$($Definition.Path)' must be `$true or `$false."
            }
            return $null
        }
        'Integer' {
            if ($Value -isnot [int]) {
                return "Setting '$($Definition.Path)' must be an integer from $($Definition.Minimum) through $($Definition.Maximum)."
            }
            if ([int]$Value -lt $Definition.Minimum -or [int]$Value -gt $Definition.Maximum) {
                return "Setting '$($Definition.Path)' must be an integer from $($Definition.Minimum) through $($Definition.Maximum)."
            }
            return $null
        }
        'Version' {
            return Get-SetupBuildExportTuningVersionError -Value $Value -Context "Setting '$($Definition.Path)'"
        }
        'Baseline' {
            if ($Value -isnot [string]) {
                return "Setting '$($Definition.Path)' must be text: an empty value, '@environment-name', a BUILD run ID or build number, or a release tag."
            }
            if ($Value -match '\s') {
                return "Setting '$($Definition.Path)' must not contain whitespace."
            }
            return $null
        }
        'BranchVersions' {
            if ($Value -isnot [System.Collections.IDictionary]) {
                return "Setting '$($Definition.Path)' must be a hashtable of full branch names to MAJOR.MINOR values."
            }
            foreach ($branchName in $Value.Keys) {
                $branchNameError = Get-SetupBuildExportTuningBranchNameError -BranchName $branchName
                if ($branchNameError) {
                    return $branchNameError
                }
                $versionError = Get-SetupBuildExportTuningVersionError `
                    -Value $Value[$branchName] `
                    -Context "Setting '$($Definition.Path)' version for branch '$branchName'"
                if ($versionError) {
                    return $versionError
                }
            }
            return $null
        }
        default {
            return "Setting '$($Definition.Path)' has an unsupported value kind '$($Definition.Kind)'."
        }
    }
}

function Copy-SetupBuildExportTuningValue {
    # Maps and arrays are deep-copied so editor changes cannot mutate imported
    # configuration or cached wizard state. Scalars pass through unchanged, so the
    # return type follows the input.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Deep-copies a value whose type follows the input: scalar, map or array.')]
    [CmdletBinding()]
    param([Parameter()][AllowNull()][object]$Value)

    if ($null -eq $Value) {
        return $null
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($key in $Value.Keys) {
            $copy[[string]$key] = Copy-SetupBuildExportTuningValue -Value $Value[$key]
        }
        return $copy
    }
    if ($Value -is [System.Array] -or $Value -is [System.Collections.IList]) {
        return , @(foreach ($item in $Value) { Copy-SetupBuildExportTuningValue -Value $item })
    }
    return $Value
}

function Copy-SetupBuildExportTuningSettings {
    <#
    .SYNOPSIS
        Copies a tuning settings dictionary without sharing mutable values.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Copies the settings collection as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $copy = [ordered]@{}
    if ($null -eq $Settings) {
        return $copy
    }
    foreach ($path in $Settings.Keys) {
        $copy[[string]$path] = Copy-SetupBuildExportTuningValue -Value $Settings[$path]
    }
    return $copy
}

function Get-SetupBuildExportTuningSettings {
    <#
    .SYNOPSIS
        Reads the explicit tuning values from an imported alm-config.psd1 hashtable.
    .DESCRIPTION
        Returns only supported settings the application file declares. A missing key
        inherits the shared default, which is how reset is represented. Null values and
        blank concurrency values also mean inherit, matching the runtime parsers that
        treat them as absent. Malformed block shapes are ignored here; the writer
        replaces them when the user sets or resets their settings.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the explicit settings collection as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $settings = [ordered]@{}
    if ($null -eq $Config) {
        return $settings
    }

    foreach ($definition in Get-SetupBuildExportTuningDefinition) {
        $value = $Config
        $isPresent = $true
        foreach ($segment in $definition.Path.Split('.')) {
            if ($value -is [System.Collections.IDictionary] -and $value.Contains($segment)) {
                $value = $value[$segment]
            }
            else {
                $isPresent = $false
                break
            }
        }
        if (-not $isPresent -or $null -eq $value) {
            continue
        }
        # The runtime's Boolean and integer readers treat a blank string as absent.
        if ($value -is [string] -and $value -eq '' -and $definition.Kind -in @('Boolean', 'Integer')) {
            continue
        }
        $settings[$definition.Path] = Copy-SetupBuildExportTuningValue -Value $value
    }
    return $settings
}

function Get-SetupBuildExportTuningIssue {
    <#
    .SYNOPSIS
        Validates tuning overrides and returns one issue per problem.
    .DESCRIPTION
        Errors mean the value or shape would be rejected by the runtime or cannot be
        written safely. A supported setting that is invalid is still listed so the
        editor can show the raw value and let the user replace or reset it.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns issues for the settings collection as one value.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $issues = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $Settings) {
        return $issues.ToArray()
    }

    $definitions = @(Get-SetupBuildExportTuningDefinition)
    $supportedPaths = @($definitions | ForEach-Object { $_.Path })
    foreach ($path in $Settings.Keys) {
        if ([string]$path -notin $supportedPaths) {
            $issues.Add([pscustomobject]@{
                    Severity = 'Error'
                    Path     = [string]$path
                    Message  = "Setting '$path' is not a supported build, export or deployment tuning value."
                })
        }
    }
    foreach ($definition in $definitions) {
        if (-not $Settings.Contains($definition.Path)) {
            continue
        }
        $errorMessage = Get-SetupBuildExportTuningSettingError -Definition $definition -Value $Settings[$definition.Path]
        if ($errorMessage) {
            $issues.Add([pscustomobject]@{
                    Severity = 'Error'
                    Path     = $definition.Path
                    Message  = $errorMessage
                })
        }
    }
    return $issues.ToArray()
}

function Test-SetupBuildExportTuningSettings {
    <#
    .SYNOPSIS
        Validates supported tuning overrides.
    .DESCRIPTION
        Accepts a partial application override; only present keys are validated.
        Throws on the first problem because callers cannot persist an invalid value.
        Returns true when every present key is valid.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Validates the settings collection as one value.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $issues = @(Get-SetupBuildExportTuningIssue -Settings $Settings)
    if ($issues.Count -gt 0) {
        throw $issues[0].Message
    }
    return $true
}

function Merge-SetupBuildExportTuningSettings {
    <#
    .SYNOPSIS
        Merges shipped defaults with explicit application overrides.
    .DESCRIPTION
        Overrides win per path. Branch overrides replace the default map rather than
        merging per branch because the default map is empty and the editor presents the
        complete override set. No validation runs here so an editor can render an
        invalid hand-edited value instead of failing before the user can fix it.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the effective settings set as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $effective = Get-SetupBuildExportTuningDefaultSettings
    if ($null -eq $Settings) {
        return $effective
    }
    foreach ($path in $Settings.Keys) {
        if ($effective.Contains([string]$path)) {
            $effective[[string]$path] = Copy-SetupBuildExportTuningValue -Value $Settings[$path]
        }
    }
    return $effective
}

function Get-SetupBuildExportTuningEffectiveSettings {
    <#
    .SYNOPSIS
        Returns validated effective tuning settings.
    .DESCRIPTION
        Merges defaults with application overrides, then validates both the override
        shape and the merged result. Throws on an unsupported path or invalid value so
        summaries and the writer cannot display or persist a configuration that BUILD,
        EXPORT or DEPLOY would reject.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the effective settings set as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    [void](Test-SetupBuildExportTuningSettings -Settings $Settings)
    $effective = Merge-SetupBuildExportTuningSettings -Settings $Settings
    [void](Test-SetupBuildExportTuningSettings -Settings $effective)
    return $effective
}

function Test-SetupBuildExportTuningValueEqual {
    # Compares scalars by type and maps by their entries so a no-op editor visit
    # does not rewrite configuration text.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][object]$Left,
        [Parameter()][AllowNull()][object]$Right
    )

    if ($null -eq $Left -or $null -eq $Right) {
        return ($null -eq $Left) -and ($null -eq $Right)
    }
    if ($Left -is [System.Collections.IDictionary] -or $Right -is [System.Collections.IDictionary]) {
        if ($Left -isnot [System.Collections.IDictionary] -or $Right -isnot [System.Collections.IDictionary]) {
            return $false
        }
        if ($Left.Count -ne $Right.Count) {
            return $false
        }
        foreach ($key in $Left.Keys) {
            if (-not $Right.Contains($key)) {
                return $false
            }
            if (-not (Test-SetupBuildExportTuningValueEqual -Left $Left[$key] -Right $Right[$key])) {
                return $false
            }
        }
        return $true
    }
    if ($Left -is [bool] -or $Right -is [bool]) {
        return ($Left -is [bool]) -and ($Right -is [bool]) -and ($Left -eq $Right)
    }
    if ($Left -is [int] -or $Right -is [int]) {
        return ($Left -is [int]) -and ($Right -is [int]) -and ($Left -eq $Right)
    }
    return ([string]$Left) -ceq ([string]$Right)
}

function Test-SetupBuildExportTuningSettingsEqual {
    <#
    .SYNOPSIS
        Compares two explicit tuning dictionaries by value.
    .DESCRIPTION
        Missing keys differ from present keys, including when a present value equals the
        shipped default, because reset writes the missing state. Map order is ignored.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Compares the settings collections as one value.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Left,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Right
    )

    $leftSettings = if ($null -eq $Left) { [ordered]@{} } else { $Left }
    $rightSettings = if ($null -eq $Right) { [ordered]@{} } else { $Right }
    if ($leftSettings.Count -ne $rightSettings.Count) {
        return $false
    }
    foreach ($path in $leftSettings.Keys) {
        if (-not $rightSettings.Contains($path)) {
            return $false
        }
        if (-not (Test-SetupBuildExportTuningValueEqual -Left $leftSettings[$path] -Right $rightSettings[$path])) {
            return $false
        }
    }
    return $true
}

function Format-SetupBuildExportTuningValue {
    <#
    .SYNOPSIS
        Formats one tuning value for a menu label or summary.
    .DESCRIPTION
        Branch overrides render as name=value pairs so a menu row shows exactly which
        branches are configured. Boolean values use PowerShell text to match the
        configuration file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Definition,
        [Parameter()][AllowNull()][object]$Value
    )

    switch ($Definition.Kind) {
        'Boolean' { return $(if ([bool]$Value) { '$true' } else { '$false' }) }
        'Baseline' {
            if ([string]::IsNullOrWhiteSpace([string]$Value)) { return 'none' }
            return [string]$Value
        }
        'BranchVersions' {
            if ($Value -isnot [System.Collections.IDictionary] -or $Value.Count -eq 0) {
                return 'none'
            }
            return (@($Value.Keys | ForEach-Object { "$_=$($Value[$_])" }) -join ', ')
        }
        default { return [string]$Value }
    }
}

function Get-SetupBuildExportTuningScopeSummary {
    <#
    .SYNOPSIS
        Summarizes one Advanced tuning editor scope for its setup-map row.
    .DESCRIPTION
        Reports effective values, so the row reflects shared defaults and overrides
        together. An invalid hand-edited value renders as an error instead of stopping
        the setup map from loading; the editor and apply still reject it with details.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Summarizes the settings scope as one value.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][ValidateSet('Version', 'Export', 'Build', 'Import')][string]$Scope
    )

    $scopePaths = @(Get-SetupBuildExportTuningDefinition | Where-Object { $_.Scope -eq $Scope -and (Test-SetupBuildExportTuningDefinitionSupported -Definition $_) } | ForEach-Object { $_.Path })
    $issues = @(Get-SetupBuildExportTuningIssue -Settings $Settings | Where-Object { $_.Path -in $scopePaths })
    if ($issues.Count -gt 0) {
        return "Invalid: $($issues[0].Message)"
    }

    $effective = Merge-SetupBuildExportTuningSettings -Settings $Settings
    switch ($Scope) {
        'Version' {
            $branchCount = @($effective['buildVersion.branches'].Keys).Count
            $parts = @("$($effective['buildVersion.default'])")
            if ($branchCount -gt 0) {
                $parts += (@($effective['buildVersion.branches'].Keys | ForEach-Object { "$_=$($effective['buildVersion.branches'][$_])" }) -join ', ')
            }
            else {
                $parts += 'no branch overrides'
            }
            return ($parts -join '; ')
        }
        'Export' {
            $mode = if ([bool]$effective['export.parallel']) { 'Parallel' } else { 'Sequential' }
            return "$mode; max parallel $($effective['export.maxParallel']); $($effective['export.maxConcurrentOperations']) concurrent operations"
        }
        'Build' {
            $mode = if ([bool]$effective['build.parallel']) { 'Parallel' } else { 'Sequential' }
            $guard = if ([bool]$effective['build.versionCollisionGuard']) { 'collision guard on' } else { 'collision guard off' }
            $parts = @($mode, "max parallel $($effective['build.maxParallel'])", $guard)
            if (Test-SetupVersionCapabilitySupported -Capability 'package-deployer') {
                $parts += "Package Deployer $(if ([bool]$effective['usePackageDeployer']) { 'on' } else { 'off' })"
            }
            if (Test-SetupVersionCapabilitySupported -Capability 'workarounds') {
                $parts += if ([bool]$effective['workarounds.agentFileAttachmentPaths']) { 'agent attachment paths on' } else { 'agent attachment paths off' }
            }
            return ($parts -join '; ')
        }
        'Import' {
            return "Import timeout $($effective['importTimeoutSeconds'])s"
        }
    }
}

function Get-SetupBuildExportTuningSummary {
    <#
    .SYNOPSIS
        Summarizes the effective tuning settings for the setup preview.
    .DESCRIPTION
        Combines every scope into one line for the setup change summary. An invalid
        hand-edited value returns an explanatory error instead of throwing, because the
        preview summary is display-only; Apply and Preview validate it separately.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $issues = @(Get-SetupBuildExportTuningIssue -Settings $Settings)
    if ($issues.Count -gt 0) {
        return "Invalid build, export or deployment tuning: $($issues[0].Message)"
    }
    $effective = Merge-SetupBuildExportTuningSettings -Settings $Settings
    $branchCount = @($effective['buildVersion.branches'].Keys).Count
    $versionText = "Version $($effective['buildVersion.default'])$(if ($branchCount -gt 0) { " ($branchCount branch override(s))" } else { '' })"
    $exportText = "export $(if ([bool]$effective['export.parallel']) { 'parallel' } else { 'sequential' }) (max $($effective['export.maxParallel'])/$($effective['export.maxConcurrentOperations']))"
    $buildParts = @("max $($effective['build.maxParallel'])", "collision guard $(if ([bool]$effective['build.versionCollisionGuard']) { 'on' } else { 'off' })")
    if (Test-SetupVersionCapabilitySupported -Capability 'package-deployer') {
        $buildParts += "Package Deployer $(if ([bool]$effective['usePackageDeployer']) { 'on' } else { 'off' })"
    }
    if (Test-SetupVersionCapabilitySupported -Capability 'workarounds') {
        $buildParts += "agent attachment paths $(if ([bool]$effective['workarounds.agentFileAttachmentPaths']) { 'on' } else { 'off' })"
    }
    $buildText = "build $(if ([bool]$effective['build.parallel']) { 'parallel' } else { 'sequential' }) ($($buildParts -join ', '))"
    return "$versionText; $exportText; $buildText; import timeout $($effective['importTimeoutSeconds'])s"
}

function Get-SetupBuildExportTuningWarning {
    <#
    .SYNOPSIS
        Returns the setup-map warning for invalid tuning settings.
    .DESCRIPTION
        Returns an empty string when every setting is valid. The message names the
        first problem so the row is actionable without opening the editor.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $errors = @(Get-SetupBuildExportTuningIssue -Settings $Settings | Where-Object { $_.Severity -eq 'Error' })
    if ($errors.Count -eq 0) {
        return ''
    }
    return "Fix $($errors.Count) build, export or deployment setting(s) before applying: $($errors[0].Message)"
}

function Get-SetupPackageDeployerConfigurationIssue {
    <#
    .SYNOPSIS
        Validates settings that Package Deployer requires across setup editors.
    .DESCRIPTION
        Returns an error message when usePackageDeployer is enabled while Dataverse
        requirement setup disables Dataverse, because BUILD, DEPLOY and the shared
        configuration validation reject that combination. Returns an empty string
        when the settings are compatible.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BuildExportTuning,
        [Parameter()][AllowNull()][object]$DataverseRequirement
    )

    $enabled = $false
    if ($null -ne $BuildExportTuning -and $BuildExportTuning.Contains('usePackageDeployer')) {
        $configured = $BuildExportTuning['usePackageDeployer']
        if ($configured -is [bool]) { $enabled = [bool]$configured }
    }
    if (-not $enabled) { return '' }

    $requiresDataverse = Get-OptionalObjectPropertyValue -InputObject $DataverseRequirement -PropertyName 'RequiresDataverse'
    if ($requiresDataverse -is [bool] -and -not $requiresDataverse) {
        return 'Package Deployer requires Dataverse, but Requires Dataverse is set to No. Set Requires Dataverse to Yes or turn off Package Deployer.'
    }
    return ''
}

function Get-SetupPackageDeployerWarning {
    <#
    .SYNOPSIS
        Returns setup warnings for Package Deployer runner and feature limits.
    .DESCRIPTION
        Builds the current editable configuration from the wizard state and evaluates
        the shared ALM-118 and ALM-119 rules so guided setup and BUILD agree. Callers
        that only edit one area can filter to one rule ID. Returns an empty string when
        Package Deployer is disabled or every applicable check passes.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BuildExportTuning,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$RunnerConfiguration,
        [Parameter()][AllowNull()][object]$RuntimeDependencies,
        [Parameter()][AllowNull()][object]$Solutions = @(),
        [Parameter()][AllowNull()][object]$RequiresDataverse = $true,
        [Parameter()][AllowEmptyString()][string]$Provider = '',
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$Code = @()
    )

    $enabled = $false
    if ($null -ne $BuildExportTuning -and $BuildExportTuning.Contains('usePackageDeployer')) {
        $configured = $BuildExportTuning['usePackageDeployer']
        if ($configured -is [bool]) { $enabled = [bool]$configured }
    }
    if (-not $enabled) { return '' }

    $application = [ordered]@{ usePackageDeployer = $true }
    if ($null -ne $RunnerConfiguration -and $RunnerConfiguration.Count -gt 0) { $application['runner'] = $RunnerConfiguration }
    if (-not [string]::IsNullOrWhiteSpace($Provider)) { $application['provider'] = $Provider.Trim() }
    if ($RequiresDataverse -is [bool]) { $application['requiresDataverse'] = $RequiresDataverse }
    $pacCliVersion = Get-OptionalObjectPropertyValue -InputObject $RuntimeDependencies -PropertyName 'PacCliVersion'
    if ($null -ne $pacCliVersion) { $application['pacCliVersion'] = [string]$pacCliVersion }

    $solutionEntries = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in @($Solutions)) {
        if ($null -eq $solution) { continue }
        $entry = [ordered]@{}
        $solutionName = Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'name'
        if ($null -eq $solutionName) { $solutionName = Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'Name' }
        if ($null -ne $solutionName) { $entry['name'] = [string]$solutionName }
        $deployUnmanaged = Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'deployUnmanaged'
        if ($null -eq $deployUnmanaged) { $deployUnmanaged = Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'DeployUnmanaged' }
        if ($null -ne $deployUnmanaged) { $entry['deployUnmanaged'] = $deployUnmanaged }
        $solutionEntries.Add($entry)
    }
    $application['solutions'] = @($solutionEntries.ToArray())
    if (@($Suppressions).Count -gt 0) { $application['warningSuppressions'] = @($Suppressions) }

    $findings = @(Get-AlmConfigurationDiagnostic `
            -Configuration $application `
            -RepositoryRoot '.' `
            -Facts @{ ApplicationConfiguration = $application } |
            Where-Object { $_.Code -in @('ALM-118', 'ALM-119') })
    if (@($Code).Count -gt 0) {
        $findings = @($findings | Where-Object { [string]$_.Code -in @($Code) })
    }
    if ($findings.Count -eq 0) { return '' }
    $suffix = if ($findings.Count -gt 1) { " (+$($findings.Count - 1) more)" } else { '' }
    return "Review $($findings.Count) Package Deployer warning(s): [$($findings[0].Code)] $($findings[0].Message)$suffix"
}

function Get-SetupWizardPackageDeployerWarning {
    <#
    .SYNOPSIS
        Evaluates Package Deployer warnings against current branch-aware wizard state.
    .DESCRIPTION
        Extracts the tuning, runner, runtime dependency, solution and Dataverse
        settings from either provider's wizard state so the Advanced menu and its
        affected sub-steps show the same warning before configuration is applied.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$WizardState,
        [Parameter()][AllowEmptyString()][string]$Provider = '',
        [Parameter()][AllowEmptyCollection()][string[]]$Code = @()
    )

    if ($null -eq $WizardState) { return '' }
    $tuning = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'BuildExportTuning'
    $runner = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RunnerConfiguration'
    $runtime = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RuntimeDependencies'
    $solutionData = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SolutionData'
    if ($null -eq $solutionData) {
        $solutionData = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SolutionResult'
    }
    $solutions = @(Get-OptionalObjectPropertyValue -InputObject $solutionData -PropertyName 'Solutions')
    $requiresDataverse = $true
    $dataverseRequirement = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataverseRequirement'
    $requirementValue = Get-OptionalObjectPropertyValue -InputObject $dataverseRequirement -PropertyName 'RequiresDataverse'
    if ($requirementValue -is [bool]) { $requiresDataverse = [bool]$requirementValue }
    $configurationSettings = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ConfigurationSettings'
    $suppressions = @()
    if ($configurationSettings -is [System.Collections.IDictionary] -and $configurationSettings.Contains('warningSuppressions')) {
        $suppressions = @($configurationSettings['warningSuppressions'])
    }

    return Get-SetupPackageDeployerWarning `
        -BuildExportTuning $tuning `
        -RunnerConfiguration $runner `
        -RuntimeDependencies $runtime `
        -Solutions $solutions `
        -RequiresDataverse $requiresDataverse `
        -Provider $Provider `
        -Suppressions $suppressions `
        -Code $Code
}

function Show-SetupBuildExportTuningTable {
    <#
    .SYNOPSIS
        Displays effective tuning settings and where each value comes from.
    .DESCRIPTION
        Used by the setup preview summary so reviewers see every effective value before
        applying, including values inherited from alm-config-defaults.psd1. The browser
        host receives a table block; the console renders the same rows through Spectre.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Renders the effective settings collection as one table.')]
    [CmdletBinding()]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $effective = Merge-SetupBuildExportTuningSettings -Settings $Settings
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($definition in @(Get-SetupBuildExportTuningDefinition | Where-Object { Test-SetupBuildExportTuningDefinitionSupported -Definition $_ })) {
        $source = if ($null -ne $Settings -and $Settings.Contains($definition.Path)) { 'override' } else { 'default' }
        $rows.Add(@($definition.Path, (Format-SetupBuildExportTuningValue -Definition $definition -Value $effective[$definition.Path]), $source))
    }

    $heading = 'Effective build, export and deployment tuning'
    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = $heading
                columns = @('Setting', 'Effective value', 'Source')
                rows    = @($rows)
            })
        Write-Host $heading -ForegroundColor Green
        foreach ($row in $rows) { Write-Host ("  {0} | {1} | {2}" -f $row[0], $row[1], $row[2]) }
        return
    }

    Initialize-SpectreConsole
    [Spectre.Console.AnsiConsole]::MarkupLine("[bold green]$heading[/]")
    $table = New-SpectreTable -Columns @('Setting', 'Effective value', 'Source')
    foreach ($row in $rows) { Add-SpectreTableRow -Table $table -Cells $row }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Set-SetupBuildExportTuningSetting {
    <#
    .SYNOPSIS
        Validates and stores one explicit tuning setting.
    .DESCRIPTION
        Tests the modified dictionary before mutating the caller's dictionary, so an
        invalid typed value leaves the previous setting intact. Remove restores
        inheritance by deleting the key. The dictionary identity is preserved because
        callers hold it in wizard state.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Mutates only the in-memory editor map that the caller owns.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][string]$Path,
        [Parameter()][AllowNull()][object]$Value,
        [Parameter()][switch]$Remove
    )

    $candidate = Copy-SetupBuildExportTuningSettings -Settings $Settings
    if ($Remove) {
        $candidate.Remove($Path)
    }
    else {
        $candidate[$Path] = Copy-SetupBuildExportTuningValue -Value $Value
    }
    try {
        [void](Test-SetupBuildExportTuningSettings -Settings $candidate)
    }
    catch {
        Write-Host "$($_.Exception.Message) The setting was not changed." -ForegroundColor Yellow
        return $false
    }

    if ($Remove) {
        $Settings.Remove($Path)
    }
    else {
        $Settings[$Path] = Copy-SetupBuildExportTuningValue -Value $Value
    }
    return $true
}

function Invoke-SetupBuildExportTuningBranchesMenu {
    <#
    .SYNOPSIS
        Adds, updates, removes or clears the buildVersion.branches map.
    .DESCRIPTION
        Branch overrides are edited as a complete map because the runtime replaces the
        shared default map per branch. Each addition validates the branch name and
        MAJOR.MINOR value before storing it. Clearing the last entry removes the key so
        the shared default applies again. Returns when the user selects Back; Escape
        propagates the wizard navigation marker.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Edits the branch override collection as one value.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $defaultVersion = (Get-SetupBuildExportTuningDefaultSettings)['buildVersion.default']
    while ($true) {
        $branches = if ($Settings.Contains('buildVersion.branches')) {
            Copy-SetupBuildExportTuningValue -Value $Settings['buildVersion.branches']
        }
        else {
            [ordered]@{}
        }
        $branchCount = @($branches.Keys).Count

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $branchRows = [System.Collections.Generic.List[object]]::new()
        $items.Add('Add or update a branch override'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $menuSections.Add([pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true })
        $branchStartIndex = $items.Count
        $branchNames = @($branches.Keys | ForEach-Object { [string]$_ })
        foreach ($branchName in $branchNames) {
            $items.Add("$branchName = $($branches[$branchName])")
            $actions.Add([pscustomobject]@{ Kind = 'Branch'; Name = $branchName })
            $branchRows.Add([pscustomobject]@{
                    Cells   = @($branchName, [string]$branches[$branchName])
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($branchRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Branch version overrides'
                    StartIndex = $branchStartIndex
                    ItemCount  = $branchRows.Count
                    Columns    = @('Branch', 'Version base')
                    Rows       = $branchRows.ToArray()
                })
        }
        $moreOptionsStartIndex = $items.Count
        if ($branchCount -gt 0) {
            $items.Add('Clear all branch overrides'); $actions.Add([pscustomobject]@{ Kind = 'Clear' })
        }
        $items.Add('Back to version settings'); $actions.Add([pscustomobject]@{ Kind = 'Back' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount  = $items.Count - $moreOptionsStartIndex
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title "Branch version overrides ($branchCount configured)" `
            -Items $items.ToArray() `
            -MenuSections $menuSections.ToArray() `
            -PromptGuidanceLines @(
                'Branch keys are full branch names, for example main or release/1.x. They must match the branch BUILD and EXPORT report.'
                'Values are MAJOR.MINOR release bases without leading zeroes; BUILD uses the CI run number for PATCH.'
                'Branches without an override use the default version base.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) {
            return
        }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        $branchToEdit = ''
        if ($null -ne $rowAction) {
            $selectedAction = $actions[$rowAction.Index]
            if ($selectedAction.Kind -ne 'Branch' -or $rowAction.Action -ne 'Remove') {
                throw 'A branch version table action did not target a configured override.'
            }
            $branchToEdit = [string]$selectedAction.Name
            $selectedAction = [pscustomobject]@{ Kind = 'Remove' }
        }
        else {
            $selectedAction = $actions[$selection]
            if ($selectedAction.Kind -eq 'Branch') {
                $branchToEdit = [string]$selectedAction.Name
                $branchMenuItems = @('Edit version base', 'Remove branch override', 'Done')
                $branchMenuSelection = Select-FromMenu `
                    -Title "Manage branch override '$branchToEdit'" `
                    -Items $branchMenuItems `
                    -ActionItems @('Done') `
                    -PromptGuidanceLines @('Update this branch version base or remove the override to use the default.')
                if ($null -eq $branchMenuSelection) { continue }
                $selectedAction = [pscustomobject]@{
                    Kind = switch ($branchMenuItems[$branchMenuSelection]) {
                        'Edit version base' { 'Edit' }
                        'Remove branch override' { 'Remove' }
                        default { 'Done' }
                    }
                }
            }
        }

        switch ($selectedAction.Kind) {
            'Add' {
                $branchName = $null
                while ($true) {
                    $candidateName = Read-TextWithDefault `
                        -Prompt 'Branch name (full name, for example main or release/1.x)' `
                        -PromptGuidanceLines @(
                            'Enter the branch name without refs/heads/ or other ref prefixes.'
                        ) `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $candidateName) {
                        break
                    }
                    $nameError = Get-SetupBuildExportTuningBranchNameError -BranchName $candidateName
                    if ($nameError) {
                        Write-Host $nameError -ForegroundColor Yellow
                        continue
                    }
                    $branchName = $candidateName.Trim()
                    break
                }
                if ($null -eq $branchName) {
                    continue
                }

                $existingVersion = if ($branches.Contains($branchName)) { [string]$branches[$branchName] } else { [string]$defaultVersion }
                $version = Read-TextWithDefault `
                    -Prompt "MAJOR.MINOR version base for '$branchName'" `
                    -DefaultValue $existingVersion `
                    -PromptGuidanceLines @(
                        'Use two non-negative integers without leading zeroes, for example 1.4.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $version) {
                    continue
                }

                $branches[$branchName] = $version.Trim()
                [void](Set-SetupBuildExportTuningSetting -Settings $Settings -Path 'buildVersion.branches' -Value $branches)
            }
            'Edit' {
                $version = Read-TextWithDefault `
                    -Prompt "MAJOR.MINOR version base for '$branchToEdit'" `
                    -DefaultValue ([string]$branches[$branchToEdit]) `
                    -PromptGuidanceLines @('Use two non-negative integers without leading zeroes, for example 1.4.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $version) { continue }
                $branches[$branchToEdit] = $version.Trim()
                [void](Set-SetupBuildExportTuningSetting -Settings $Settings -Path 'buildVersion.branches' -Value $branches)
            }
            'Remove' {
                if (-not (Read-YesNo -Prompt "Remove the version override for branch '$branchToEdit'?" -DefaultNo)) { continue }
                $branches.Remove($branchToEdit)
                if (@($branches.Keys).Count -eq 0) {
                    [void](Set-SetupBuildExportTuningSetting -Settings $Settings -Path 'buildVersion.branches' -Remove)
                }
                else {
                    [void](Set-SetupBuildExportTuningSetting -Settings $Settings -Path 'buildVersion.branches' -Value $branches)
                }
            }
            'Clear' {
                if (Read-YesNo -Prompt 'Remove every branch version override and use the default version base?' -DefaultNo) {
                    [void](Set-SetupBuildExportTuningSetting -Settings $Settings -Path 'buildVersion.branches' -Remove)
                }
            }
            'Back' { return }
        }
    }
}

function Invoke-SetupBuildExportTuningEditor {
    <#
    .SYNOPSIS
        Edits one scope of build, export and deployment tuning settings.
    .DESCRIPTION
        Every form field shows the effective value and marks inherited keys. Selecting a
        numeric or version setting prompts
        for a value; empty input restores the shipped default. Booleans offer true,
        false and, when overridden, the shipped default. Branch overrides open a nested
        map editor. A reset action clears every override in the scope. Typed values are
        validated before they replace a value, so an invalid entry leaves the previous
        setting intact.

        Returns a new explicit settings dictionary. The input dictionary is not mutated,
        so the caller can compare the result with its original state and decide whether
        to persist it. Escape from the main menu returns the current draft, which matches
        the Solution Checker editor; the enclosing wizard still uses its own back marker.
    .PARAMETER Settings
        Explicit application overrides only. A missing path means the shared default
        applies.
    .PARAMETER Scope
        Version edits buildVersion. Export edits export. Build edits build.
        Import edits the shared operation timeout (importTimeoutSeconds), which
        applies to solution imports, Dynamics 365 app installations and parallel
        export, hook, operation-budget and configuration-data worker waits.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Edits the settings scope as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][ValidateSet('Version', 'Export', 'Build', 'Import')][string]$Scope,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $current = Copy-SetupBuildExportTuningSettings -Settings $Settings
    $definitions = @(Get-SetupBuildExportTuningDefinition | Where-Object { $_.Scope -eq $Scope -and (Test-SetupBuildExportTuningDefinitionSupported -Definition $_) })
    $scopePaths = @($definitions | ForEach-Object { $_.Path })
    $title = switch ($Scope) {
        'Version' { 'Version base and branch overrides' }
        'Export' { 'Export concurrency' }
        'Build' { 'Build concurrency, workarounds and version collision guard' }
        'Import' { 'Import timeout' }
    }
    $resetLabel = switch ($Scope) {
        'Version' { 'Reset version settings to shared defaults' }
        'Export' { 'Reset export settings to shared defaults' }
        'Build' { 'Reset build settings to shared defaults' }
        'Import' { 'Reset import timeout to the shared default' }
    }
    $guidanceLines = switch ($Scope) {
        'Version' {
            @(
                'The version base maps to the Dataverse solution Major.Build components; the CI run number supplies PATCH.'
                'Branch overrides use full branch names and must match the branch BUILD and EXPORT report.'
                'The legacy BUILD baseline fallback applies only to branches without their own buildValidation.baselineRelease.'
                'BUILD and EXPORT fail early when a selected value is invalid.'
            )
        }
        'Export' {
            @(
                'Parallel export can shorten runs but increases concurrent Dataverse calls and agent load.'
                'maxConcurrentOperations caps package exports and environment version updates together; hooks are not counted.'
                'Lower these limits when exports time out, and raise them only after confirming the environment and agents can sustain the load.'
            )
        }
        'Build' {
            @(
                'Independent code app and code site projects, build commands and solution packing each use maxParallel in their own stage; all code projects and build commands finish before packing starts.'
                'Projects that share a project or output path or declare an npm or workspace dependency remain sequential.'
                'The version collision guard rejects different solution content that shares one solution version.'
                'Disabling the guard saves a content comparison but permits silent overwrites in the build artifact.'
                'Package Deployer is a preview: it packages the same build for pac package deploy and requires Windows runners, PAC''s Windows installer and at least one managed solution; unmanaged imports still use the script deployment path.'
                'The agent file attachment workaround restores encoded botcomponent file attachment names during export, build and deployment.'
            )
        }
        'Import' {
            @(
                'importTimeoutSeconds applies to each solution import and Dynamics 365 app installation, and bounds parallel export, hook, operation-budget and configuration-data worker waits.'
                'A client-side timeout does not stop the server-side operation. Increase it for large or complex environments; the default suits most projects.'
            )
        }
    }

    while ($true) {
        $issues = @(Get-SetupBuildExportTuningIssue -Settings $current | Where-Object { $_.Path -in $scopePaths })
        foreach ($issue in $issues) {
            Write-Host "Error: $($issue.Message)" -ForegroundColor Red
        }
        if ($issues.Count -gt 0) {
            Write-Host 'Fix the invalid values above before applying; setup does not publish them.' -ForegroundColor Yellow
        }
        $effective = Merge-SetupBuildExportTuningSettings -Settings $current

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $formRows = [System.Collections.Generic.List[object]]::new()
        foreach ($definition in $definitions) {
            $display = Format-SetupBuildExportTuningValue -Definition $definition -Value $effective[$definition.Path]
            $suffix = if ($current.Contains($definition.Path)) { '' } else { ' (default)' }
            $items.Add("$($definition.Label): $display$suffix")
            $actions.Add([pscustomobject]@{ Kind = 'Setting'; Definition = $definition })
            $formRows.Add([pscustomobject]@{ Cells = @($definition.Label, "$display$suffix") })
        }
        $fieldCount = $items.Count
        $items.Add($resetLabel); $actions.Add([pscustomobject]@{ Kind = 'Reset' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })

        $selection = Select-FromMenu `
            -Title $title `
            -Items $items.ToArray() `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Settings'
                    StartIndex = 0
                    ItemCount = $fieldCount
                    IsAction = $false
                    Layout = 'Form'
                    Columns = @('Setting', 'Value')
                    Rows = @($formRows.ToArray())
                }
                [pscustomobject]@{ Title = 'More options'; StartIndex = $fieldCount; ItemCount = 2; IsAction = $true }
            ) `
            -PromptGuidanceLines $guidanceLines `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) {
            return $current
        }

        $action = $actions[$selection]
        switch ($action.Kind) {
            'Setting' {
                $definition = $action.Definition
                $effectiveValue = $effective[$definition.Path]
                $currentDisplay = Format-SetupBuildExportTuningValue -Definition $definition -Value $effectiveValue
                switch ($definition.Kind) {
                    'Boolean' {
                        $booleanItems = [System.Collections.Generic.List[string]]::new()
                        $booleanValues = [System.Collections.Generic.List[object]]::new()
                        if ($current.Contains($definition.Path)) {
                            $booleanItems.Add('Use shipped default'); $booleanValues.Add('Default')
                        }
                        $booleanItems.Add('$true'); $booleanValues.Add($true)
                        $booleanItems.Add('$false'); $booleanValues.Add($false)
                        $booleanSelection = Select-FromMenu `
                            -Title "$($definition.Label) (current: $currentDisplay)" `
                            -Items $booleanItems.ToArray() `
                            -PromptGuidanceLines @(
                                $definition.Description
                                'Choose Use shipped default to remove the application override.'
                            ) `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $booleanSelection) {
                            continue
                        }
                        $booleanValue = $booleanValues[$booleanSelection]
                        # Compare with the string sentinel on the left; a Boolean on the left
                        # would coerce 'Default' to $true and treat selecting $true as a reset.
                        if ('Default' -eq $booleanValue) {
                            [void](Set-SetupBuildExportTuningSetting -Settings $current -Path $definition.Path -Remove)
                        }
                        else {
                            [void](Set-SetupBuildExportTuningSetting -Settings $current -Path $definition.Path -Value ([bool]$booleanValue))
                        }
                    }
                    'Integer' {
                        $value = Read-TextWithDefault `
                            -Prompt "$($definition.Label) (current: $currentDisplay)" `
                            -AllowEmpty `
                            -PromptGuidanceLines @(
                                $definition.Description
                                "Enter a whole number from $($definition.Minimum) through $($definition.Maximum). Leave empty to use the shipped default."
                            ) `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $value) {
                            continue
                        }
                        if ([string]::IsNullOrWhiteSpace($value)) {
                            [void](Set-SetupBuildExportTuningSetting -Settings $current -Path $definition.Path -Remove)
                            continue
                        }
                        $parsedValue = 0
                        if (-not [int]::TryParse($value.Trim(), [ref]$parsedValue)) {
                            Write-Host "'$value' is not a whole number. The setting was not changed." -ForegroundColor Yellow
                            continue
                        }
                        [void](Set-SetupBuildExportTuningSetting -Settings $current -Path $definition.Path -Value $parsedValue)
                    }
                    'Version' {
                        $value = Read-TextWithDefault `
                            -Prompt "$($definition.Label) (current: $currentDisplay)" `
                            -AllowEmpty `
                            -PromptGuidanceLines @(
                                $definition.Description
                                'Use two non-negative integers without leading zeroes, for example 1.4. Leave empty to use the shipped default.'
                            ) `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $value) {
                            continue
                        }
                        if ([string]::IsNullOrWhiteSpace($value)) {
                            [void](Set-SetupBuildExportTuningSetting -Settings $current -Path $definition.Path -Remove)
                            continue
                        }
                        [void](Set-SetupBuildExportTuningSetting -Settings $current -Path $definition.Path -Value $value.Trim())
                    }
                    'Baseline' {
                        $value = Read-TextWithDefault `
                            -Prompt "$($definition.Label) (current: $currentDisplay)" `
                            -AllowEmpty `
                            -PromptGuidanceLines @(
                                $definition.Description
                                'Leave empty to remove the override. Use @environment-name, a BUILD run ID or build number, or a release tag.'
                                'Branches with their own buildValidation.baselineRelease ignore this fallback.'
                            ) `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $value) {
                            continue
                        }
                        if ([string]::IsNullOrWhiteSpace($value)) {
                            [void](Set-SetupBuildExportTuningSetting -Settings $current -Path $definition.Path -Remove)
                            continue
                        }
                        [void](Set-SetupBuildExportTuningSetting -Settings $current -Path $definition.Path -Value $value.Trim())
                    }
                    'BranchVersions' {
                        Invoke-SetupBuildExportTuningBranchesMenu `
                            -Settings $current `
                            -HelpDocRelativePath $HelpDocRelativePath `
                            -HelpRef $HelpRef
                    }
                }
            }
            'Reset' {
                foreach ($path in $scopePaths) {
                    $current.Remove($path)
                }
            }
            'Done' {
                return $current
            }
        }
    }
}

function New-SetupBuildExportTuningWizardStep {
    <#
    .SYNOPSIS
        Creates one Advanced submenu step for a tuning scope.
    .DESCRIPTION
        The step is already complete because its row shows the current values and only
        changes them when selected. The closures read WizardState each time they run, so
        an edit is reflected in the Advanced menu summary and a later preview. Create
        the step in the provider function scope so the closures capture the mutable
        wizard state.
    .PARAMETER Scope
        Scope passed to the editor and used by the step summary.
    .PARAMETER WizardState
        Provider wizard state that holds BuildExportTuning and
        BuildExportTuningChanged.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory wizard step; it changes state only when its Action runs.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'WizardState', Justification = 'Captured by the nested Summary and Action closures.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HelpDocRelativePath', Justification = 'Captured by the nested Action closure.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HelpRef', Justification = 'Captured by the nested Action closure.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Provider', Justification = 'Captured by the nested Package Deployer warning closure.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateSet('Version', 'Export', 'Build', 'Import')][string]$Scope,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][pscustomobject]$WizardState,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/build-export-tuning.md',
        [Parameter()][string]$HelpRef,
        [Parameter()][AllowEmptyString()][string]$Provider = ''
    )

    # A closure can only resolve commands from its captured session state, so bind the
    # helpers before creating the Summary and Action scriptblocks.
    $summaryCommand = Get-SetupCommandBinding -Name Get-SetupBuildExportTuningScopeSummary
    $copyCommand = Get-SetupCommandBinding -Name Copy-SetupBuildExportTuningSettings
    $editorCommand = Get-SetupCommandBinding -Name Invoke-SetupBuildExportTuningEditor
    $equalCommand = Get-SetupCommandBinding -Name Test-SetupBuildExportTuningSettingsEqual
    $packageDeployerWarningCommand = Get-SetupCommandBinding -Name Get-SetupWizardPackageDeployerWarning

    $step = [pscustomobject]@{
        Name       = $Name
        IsComplete = $true
        IsOptional = $true
        Summary    = {
            & $summaryCommand -Settings $WizardState.BuildExportTuning -Scope $Scope
        }.GetNewClosure()
        Action     = {
            $originalTuning = & $copyCommand -Settings $WizardState.BuildExportTuning
            try {
                $WizardState.BuildExportTuning = & $editorCommand `
                    -Settings $WizardState.BuildExportTuning `
                    -Scope $Scope `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
            }
            finally {
                # Escape and the wizard back marker unwind the nested editor without
                # returning, so compare the in-place state before leaving the step.
                if (-not (& $equalCommand -Left $originalTuning -Right $WizardState.BuildExportTuning)) {
                    $WizardState.BuildExportTuningChanged = $true
                }
            }
        }.GetNewClosure()
    }
    if ($Scope -eq 'Build') {
        $step | Add-Member -NotePropertyName Warning -NotePropertyValue {
            & $packageDeployerWarningCommand -WizardState $WizardState -Provider $Provider -Code 'ALM-119'
        }.GetNewClosure() -Force
    }
    return $step
}

function Get-SetupAlmConfigEntry {
    # Finds a root or block key/value pair by name without evaluating the file.
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowNull()][object]$Hashtable,
        [Parameter(Mandatory)][string]$Name
    )

    if ($null -eq $Hashtable) {
        return $null
    }
    foreach ($pair in $Hashtable.KeyValuePairs) {
        $keyText = $pair.Item1.Extent.Text.Trim()
        if ($keyText.Trim("'").Trim('"') -ieq $Name) {
            return $pair
        }
    }
    return $null
}

function Get-SetupAlmConfigHashtableNode {
    # Returns the hashtable value of an entry, or null for a scalar or null value.
    [CmdletBinding()]
    [OutputType([object])]
    param([Parameter()][AllowNull()][object]$Entry)

    if ($null -eq $Entry) {
        return $null
    }
    return $Entry.Item2.Find({
            param($node)
            $node -is [System.Management.Automation.Language.HashtableAst]
        }, $false)
}

function Get-SetupAlmConfigEntryRemoval {
    <#
    .SYNOPSIS
        Computes the text range that removes one hashtable entry.
    .DESCRIPTION
        Includes the entry's indentation, a trailing same-line comment, a separating
        semicolon or comma, and its line ending, so removal does not leave a blank line
        or a dangling separator. A comment on its own line above the entry is preserved.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Content,
        [Parameter(Mandatory)][object]$Entry
    )

    $start = $Entry.Item1.Extent.StartOffset
    $lineStart = 0
    $previousLineEnd = $Content.LastIndexOf("`n", [Math]::Max(0, $start - 1))
    if ($previousLineEnd -ge 0) {
        $lineStart = $previousLineEnd + 1
    }
    $prefixText = $Content.Substring($lineStart, $start - $lineStart)
    if ($prefixText -match '^[ \t]*$') {
        $start = $lineStart
    }

    $end = $Entry.Item2.Extent.EndOffset
    while ($end -lt $Content.Length -and ($Content[$end] -eq ' ' -or $Content[$end] -eq "`t")) {
        $end++
    }
    if ($end -lt $Content.Length -and $Content[$end] -eq '#') {
        $commentEnd = $Content.IndexOf("`n", $end)
        $end = if ($commentEnd -lt 0) { $Content.Length } else { $commentEnd }
    }
    if ($end -lt $Content.Length -and ($Content[$end] -eq ',' -or $Content[$end] -eq ';')) {
        $end++
    }
    while ($end -lt $Content.Length -and ($Content[$end] -eq ' ' -or $Content[$end] -eq "`t")) {
        $end++
    }
    if ($end -lt $Content.Length -and $Content[$end] -eq "`r") {
        $end++
    }
    if ($end -lt $Content.Length -and $Content[$end] -eq "`n") {
        $end++
    }

    return [pscustomobject]@{
        Start = $start
        End   = $end
    }
}

function Get-SetupBuildExportTuningLiteral {
    # Serializes a settings value with the target file's line ending so a generated
    # nested map does not mix CRLF and LF in one file.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][int]$Indent,
        [Parameter(Mandatory)][string]$LineEnding
    )

    $literal = ConvertTo-SetupPowerShellDataLiteral -Value $Value -Indent $Indent
    return $literal.Replace([Environment]::NewLine, $LineEnding)
}

function Set-AlmConfigBuildExportTuningInFile {
    <#
    .SYNOPSIS
        Writes explicit build, export and deployment tuning overrides to alm-config.psd1.
    .DESCRIPTION
        Writes only paths whose effective file state differs from the proposed explicit
        settings, so an unrelated edit does not reformat untouched values. A key present
        in the file but absent from Settings is removed so the shared default applies
        again. Supported keys inside buildVersion, export and build, the root
        operation timeout (importTimeoutSeconds) and the
        root Package Deployer preview switch (usePackageDeployer, added or removed in
        the alternate layout entry) are edited
        through AST extents, which keeps unknown sibling keys, unrelated root
        configuration and comments outside an edited value. A malformed or
        non-hashtable block value is replaced when a
        value is proposed and removed when the caller resets it. A missing file requires
        CreateIfMissing and uses TemplatePath when supplied. Values are validated before
        any write. ShouldProcess rejection returns false first; parse and value errors
        throw. Returns whether the file text changed.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update build, export and deployment tuning')) {
        return $false
    }

    $definitions = @(Get-SetupBuildExportTuningDefinition)
    $supportedPaths = @($definitions | ForEach-Object { $_.Path })
    foreach ($path in @($Settings.Keys)) {
        if ([string]$path -notin $supportedPaths) {
            throw "Unsupported build, export or deployment tuning setting '$path'."
        }
    }
    [void](Test-SetupBuildExportTuningSettings -Settings $Settings)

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

    $currentSettings = Get-SetupBuildExportTuningSettings -Config (Get-AlmConfigForSetup -ConfigPath $ConfigPath)
    $changedPaths = [System.Collections.Generic.List[string]]::new()
    foreach ($definition in $definitions) {
        $hasCurrent = $currentSettings.Contains($definition.Path)
        $hasProposed = $Settings.Contains($definition.Path)
        if ($hasCurrent -ne $hasProposed) {
            $changedPaths.Add($definition.Path)
        }
        elseif ($hasCurrent -and -not (Test-SetupBuildExportTuningValueEqual -Left $currentSettings[$definition.Path] -Right $Settings[$definition.Path])) {
            $changedPaths.Add($definition.Path)
        }
    }

    $configContent = Get-Content -LiteralPath $ConfigPath -Raw
    if ($null -eq $configContent) {
        $configContent = ''
    }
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
    $replacements = [System.Collections.Generic.List[object]]::new()
    $rootInsertLines = [System.Collections.Generic.List[string]]::new()

    foreach ($layoutEntry in Get-SetupBuildExportTuningBlockDefinition) {
        $layoutPaths = if ($layoutEntry.Kind -eq 'Root') {
            @($layoutEntry.Name)
        }
        else {
            @($layoutEntry.Keys | ForEach-Object { "$($layoutEntry.Name).$_" })
        }
        $layoutChangedPaths = @($layoutPaths | Where-Object { $_ -in $changedPaths })
        $entry = Get-SetupAlmConfigEntry -Hashtable $rootHashtable -Name $layoutEntry.Name

        if ($layoutEntry.Kind -eq 'Root') {
            $path = $layoutEntry.Name
            if ($path -notin $changedPaths) {
                continue
            }
            if ($Settings.Contains($path)) {
                $literal = Get-SetupBuildExportTuningLiteral -Value $Settings[$path] -Indent 4 -LineEnding $lineEnding
                if ($null -ne $entry) {
                    $replacements.Add([pscustomobject]@{
                            Start = $entry.Item2.Extent.StartOffset
                            End   = $entry.Item2.Extent.EndOffset
                            Text  = $literal
                        })
                }
                else {
                    $rootInsertLines.Add("    $path = $literal")
                }
            }
            elseif ($null -ne $entry) {
                $removal = Get-SetupAlmConfigEntryRemoval -Content $configContent -Entry $entry
                $replacements.Add([pscustomobject]@{ Start = $removal.Start; End = $removal.End; Text = '' })
            }
            continue
        }

        $proposedKeys = @($layoutEntry.Keys | Where-Object { $Settings.Contains("$($layoutEntry.Name).$_") })
        $blockHashtable = Get-SetupAlmConfigHashtableNode -Entry $entry
        $valueIsNull = $null -ne $entry -and $entry.Item2.Extent.Text.Trim() -eq '$null'

        if ($null -eq $entry) {
            if ($layoutChangedPaths.Count -eq 0 -or $proposedKeys.Count -eq 0) {
                continue
            }
            $rootInsertLines.Add("    $($layoutEntry.Name) = @{")
            foreach ($key in $layoutEntry.Keys) {
                $path = "$($layoutEntry.Name).$key"
                if ($Settings.Contains($path)) {
                    $literal = Get-SetupBuildExportTuningLiteral -Value $Settings[$path] -Indent 8 -LineEnding $lineEnding
                    $rootInsertLines.Add("        $key = $literal")
                }
            }
            $rootInsertLines.Add('    }')
            continue
        }

        if ($null -eq $blockHashtable) {
            # A null value already means "use the default". Any other non-hashtable
            # value is a configuration error that this writer replaces or removes.
            if ($proposedKeys.Count -eq 0) {
                if (-not $valueIsNull) {
                    $removal = Get-SetupAlmConfigEntryRemoval -Content $configContent -Entry $entry
                    $replacements.Add([pscustomobject]@{ Start = $removal.Start; End = $removal.End; Text = '' })
                }
            }
            else {
                $blockLines = [System.Collections.Generic.List[string]]::new()
                $blockLines.Add('@{')
                foreach ($key in $layoutEntry.Keys) {
                    $path = "$($layoutEntry.Name).$key"
                    if ($Settings.Contains($path)) {
                        $literal = Get-SetupBuildExportTuningLiteral -Value $Settings[$path] -Indent 8 -LineEnding $lineEnding
                        $blockLines.Add("        $key = $literal")
                    }
                }
                $blockLines.Add('    }')
                $replacements.Add([pscustomobject]@{
                        Start = $entry.Item2.Extent.StartOffset
                        End   = $entry.Item2.Extent.EndOffset
                        Text  = ($blockLines -join $lineEnding)
                    })
            }
            continue
        }

        if ($layoutChangedPaths.Count -eq 0) {
            continue
        }

        $existingEntries = @{}
        $unknownKeys = [System.Collections.Generic.List[string]]::new()
        foreach ($pair in $blockHashtable.KeyValuePairs) {
            $pairName = [string]$pair.Item1.SafeGetValue()
            if ($pairName -in $layoutEntry.Keys) {
                if (-not $existingEntries.ContainsKey($pairName)) {
                    $existingEntries[$pairName] = $pair
                }
            }
            elseif (-not $unknownKeys.Contains($pairName)) {
                $unknownKeys.Add($pairName)
            }
        }

        if ($proposedKeys.Count -eq 0 -and $unknownKeys.Count -eq 0) {
            $removal = Get-SetupAlmConfigEntryRemoval -Content $configContent -Entry $entry
            $replacements.Add([pscustomobject]@{ Start = $removal.Start; End = $removal.End; Text = '' })
            continue
        }

        $insertLines = [System.Collections.Generic.List[string]]::new()
        foreach ($key in $layoutEntry.Keys) {
            $path = "$($layoutEntry.Name).$key"
            $hasExisting = $existingEntries.ContainsKey($key)
            if ($Settings.Contains($path)) {
                if (-not $hasExisting) {
                    $literal = Get-SetupBuildExportTuningLiteral -Value $Settings[$path] -Indent 8 -LineEnding $lineEnding
                    $insertLines.Add("$key = $literal")
                }
                elseif ($path -in $changedPaths) {
                    $literal = Get-SetupBuildExportTuningLiteral -Value $Settings[$path] -Indent 8 -LineEnding $lineEnding
                    $replacements.Add([pscustomobject]@{
                            Start = $existingEntries[$key].Item2.Extent.StartOffset
                            End   = $existingEntries[$key].Item2.Extent.EndOffset
                            Text  = $literal
                        })
                }
            }
            elseif ($hasExisting -and $path -in $changedPaths) {
                $removal = Get-SetupAlmConfigEntryRemoval -Content $configContent -Entry $existingEntries[$key]
                $replacements.Add([pscustomobject]@{ Start = $removal.Start; End = $removal.End; Text = '' })
            }
        }

        if ($insertLines.Count -gt 0) {
            if (-not $blockHashtable.Extent.Text.Contains("`n")) {
                # A single-line block becomes multiline so the closing brace keeps its
                # own line; the root-level block body is indented one level from it.
                $insertOffset = $blockHashtable.Extent.EndOffset - 1
                $insertText = $lineEnding + (@($insertLines | ForEach-Object { "        $_" }) -join $lineEnding) + $lineEnding + '    '
                $replacements.Add([pscustomobject]@{ Start = $insertOffset; End = $insertOffset; Text = $insertText })
            }
            else {
                # Anchor after the last existing supported key so new keys stay with
                # the values while any template comments below them remain intact.
                $anchorEnd = -1
                foreach ($key in $existingEntries.Keys) {
                    $keyEnd = $existingEntries[$key].Item2.Extent.EndOffset
                    if ($keyEnd -gt $anchorEnd) {
                        $anchorEnd = $keyEnd
                    }
                }
                $insertOffset = if ($anchorEnd -ge 0) { $anchorEnd } else { $blockHashtable.Extent.StartOffset + 2 }
                $insertText = (@($insertLines | ForEach-Object { "$lineEnding        $_" }) -join '')
                $replacements.Add([pscustomobject]@{ Start = $insertOffset; End = $insertOffset; Text = $insertText })
            }
        }
    }

    if ($rootInsertLines.Count -gt 0) {
        $insertOffset = $rootHashtable.Extent.EndOffset - 1
        $prefix = if ($insertOffset -gt 0 -and $configContent.Substring(0, $insertOffset).EndsWith($lineEnding)) { '' } else { $lineEnding }
        $insertText = $prefix + ($rootInsertLines -join $lineEnding) + $lineEnding
        $replacements.Add([pscustomobject]@{ Start = $insertOffset; End = $insertOffset; Text = $insertText })
    }

    $updatedContent = $configContent
    foreach ($replacement in @($replacements | Sort-Object { $_.Start } -Descending)) {
        $updatedContent = $updatedContent.Substring(0, $replacement.Start) +
            $replacement.Text +
            $updatedContent.Substring($replacement.End)
    }

    if ($updatedContent -ne $configContent) {
        Set-Content -LiteralPath $ConfigPath -Value $updatedContent -NoNewline
        return $true
    }
    return $false
}
