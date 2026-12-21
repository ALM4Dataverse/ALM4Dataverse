function Copy-SetupStaticAnalysisValue {
    # Deep-copies static analysis configuration data so an editor can compare its
    # result with the original without mutating imported configuration or defaults.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Copies a value whose type follows the input: scalar, map or array.')]
    [CmdletBinding()]
    param([Parameter()][AllowNull()][object]$Value)

    if ($null -eq $Value) {
        return $null
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($key in $Value.Keys) {
            $copy[[string]$key] = Copy-SetupStaticAnalysisValue -Value $Value[$key]
        }
        return $copy
    }
    if ($Value -is [System.Collections.IList] -and $Value -isnot [string]) {
        return , @(foreach ($item in $Value) { Copy-SetupStaticAnalysisValue -Value $item })
    }
    return $Value
}

function Get-SetupStaticAnalysisDefaultSettings {
    <#
    .SYNOPSIS
        Returns the shipped staticAnalysis values from alm-config-defaults.psd1.
    .DESCRIPTION
        Mirrors the shared defaults tree so the editor can show effective values and
        reset individual settings or an entire ecosystem. Each call creates fresh
        maps and arrays so one editor cannot mutate another caller's defaults. A test
        asserts this tree stays in sync with alm-config-defaults.psd1.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete default settings tree as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    return [ordered]@{
        exclude    = @()
        ecosystems = [ordered]@{
            npm    = [ordered]@{
                enabled            = $true
                requiredPackages   = @(
                    '@eslint/js'
                    '@microsoft/eslint-plugin-power-apps'
                    'eslint'
                    'eslint-plugin-react-hooks'
                    'globals'
                    'typescript'
                    'typescript-eslint'
                )
                presetFiles        = @(
                    [ordered]@{
                        repositoryPath = 'static-analysis/eslint/recommended.mjs'
                        defaultPath    = 'copy-to-your-repo/static-analysis/eslint/recommended.mjs'
                    }
                    [ordered]@{
                        repositoryPath = 'static-analysis/eslint/eslint-plugin-alm4dataverse.mjs'
                        defaultPath    = 'copy-to-your-repo/static-analysis/eslint/eslint-plugin-alm4dataverse.mjs'
                    }
                )
                presetImport       = 'static-analysis/eslint/recommended.mjs'
                eslintConfigFiles  = @(
                    'eslint.config.mjs'
                    'eslint.config.js'
                    'eslint.config.cjs'
                    'eslint.config.mts'
                    'eslint.config.cts'
                    'eslint.config.ts'
                )
                lintScriptName     = 'lint'
                lintScriptPattern  = 'eslint'
            }
            dotnet = [ordered]@{
                enabled                    = $true
                projectFilePattern         = '*.csproj'
                buildPropsFile             = 'Directory.Build.props'
                enableAnalyzersProperty    = 'EnableNETAnalyzers'
                analysisModeProperty       = 'AnalysisMode'
                analysisLevelProperty      = 'AnalysisLevel'
                legacyAnalysisLevelProperty = 'EffectiveAnalysisLevel'
                acceptedAnalysisModes      = @(
                    'Recommended'
                    'All'
                    'AllEnabledByDefault'
                )
                legacyAnalyzerPackage      = 'Microsoft.CodeAnalysis.NetAnalyzers'
                legacyPackageConfigFile    = 'packages.config'
                requiredAnalyzerPackages   = @(
                    'DynamicsCrm.DevKit.Analyzers'
                    'DataverseAnalyzer'
                )
            }
        }
    }
}

function Get-SetupStaticAnalysisDefinition {
    <#
    .SYNOPSIS
        Lists every staticAnalysis setting that guided setup can edit.
    .DESCRIPTION
        One entry per supported application override. Path is relative to the
        staticAnalysis root. Kind selects validation and editing. Scalar entries
        appear in a form; list entries appear in tables with row actions and an add
        action. Scope groups the settings into the JavaScript and TypeScript (Npm)
        and .NET (Dotnet) sub-editors.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the supported settings collection as one value.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

    return @(
        [pscustomobject]@{
            Scope       = 'General'
            Path        = 'exclude'
            Label       = 'Excluded project folder'
            TableTitle  = 'Excluded project folders'
            AddLabel    = 'Add excluded project folder'
            Kind        = 'StringList'
            AllowEmpty  = $true
            Description = 'Repository-relative project directory wildcard patterns to skip.'
        }
        [pscustomobject]@{
            Scope       = 'Npm'
            Path        = 'ecosystems.npm.enabled'
            Label       = 'JavaScript and TypeScript checks'
            Kind        = 'Boolean'
            Description = 'Run npm project checks for required packages, ESLint configuration and lint scripts.'
        }
        [pscustomobject]@{
            Scope       = 'Npm'
            Path        = 'ecosystems.npm.presetImport'
            Label       = 'Preset import path'
            Kind        = 'String'
            Description = 'Repository-relative path that each project ESLint config must reference.'
        }
        [pscustomobject]@{
            Scope       = 'Npm'
            Path        = 'ecosystems.npm.lintScriptName'
            Label       = 'Lint script name'
            Kind        = 'String'
            Description = 'package.json script name checked for the recommended lint command.'
        }
        [pscustomobject]@{
            Scope       = 'Npm'
            Path        = 'ecosystems.npm.lintScriptPattern'
            Label       = 'Lint script pattern'
            Kind        = 'Pattern'
            Description = 'Regular expression the configured lint script command must match.'
        }
        [pscustomobject]@{
            Scope       = 'Npm'
            Path        = 'ecosystems.npm.requiredPackages'
            Label       = 'Required npm package'
            TableTitle  = 'Additional required npm packages'
            AddLabel    = 'Add required npm package'
            Kind        = 'StringList'
            AllowEmpty  = $false
            Description = 'Extra npm packages appended to the shared required package list.'
        }
        [pscustomobject]@{
            Scope       = 'Npm'
            Path        = 'ecosystems.npm.presetFiles'
            Label       = 'Preset file'
            TableTitle  = 'Additional preset files'
            AddLabel    = 'Add preset file'
            Kind        = 'PresetFiles'
            AllowEmpty  = $false
            Description = 'Extra checked-in preset files appended to the shared expected copies.'
        }
        [pscustomobject]@{
            Scope       = 'Npm'
            Path        = 'ecosystems.npm.eslintConfigFiles'
            Label       = 'ESLint config file'
            TableTitle  = 'Additional ESLint config files'
            AddLabel    = 'Add ESLint config file'
            Kind        = 'StringList'
            AllowEmpty  = $false
            Description = 'Extra accepted flat ESLint configuration file names appended to the shared list.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.enabled'
            Label       = '.NET analyzer checks'
            Kind        = 'Boolean'
            Description = 'Run .NET SDK and legacy analyzer configuration checks for project files.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.projectFilePattern'
            Label       = 'Project file pattern'
            Kind        = 'String'
            Description = 'File name wildcard used to discover .NET projects.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.buildPropsFile'
            Label       = 'Build props file'
            Kind        = 'String'
            Description = 'MSBuild props file read from repository ancestors before the project file.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.enableAnalyzersProperty'
            Label       = 'Enable analyzers property'
            Kind        = 'String'
            Description = 'MSBuild property that enables or disables the .NET analyzers.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.analysisModeProperty'
            Label       = 'Analysis mode property'
            Kind        = 'String'
            Description = 'MSBuild property checked against the accepted analysis modes.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.analysisLevelProperty'
            Label       = 'Analysis level property'
            Kind        = 'String'
            Description = 'Compound analysis level property alternative, such as latest-Recommended.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.legacyAnalysisLevelProperty'
            Label       = 'Legacy analysis level property'
            Kind        = 'String'
            Description = 'Required property name for legacy non-SDK .NET Framework project files.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.legacyAnalyzerPackage'
            Label       = 'Legacy analyzer package'
            Kind        = 'String'
            Description = 'Analyzer NuGet package required for legacy non-SDK project files.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.legacyPackageConfigFile'
            Label       = 'Legacy package config file'
            Kind        = 'String'
            Description = 'Legacy NuGet package file inspected for analyzer package evidence.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.acceptedAnalysisModes'
            Label       = 'Accepted analysis mode'
            TableTitle  = 'Additional accepted analysis modes'
            AddLabel    = 'Add accepted analysis mode'
            Kind        = 'StringList'
            AllowEmpty  = $false
            Description = 'Extra accepted AnalysisMode values and compound AnalysisLevel suffixes.'
        }
        [pscustomobject]@{
            Scope       = 'Dotnet'
            Path        = 'ecosystems.dotnet.requiredAnalyzerPackages'
            Label       = 'Required .NET analyzer package'
            TableTitle  = 'Additional required .NET analyzer packages'
            AddLabel    = 'Add required .NET analyzer package'
            Kind        = 'StringList'
            AllowEmpty  = $true
            Description = 'Extra Dataverse analyzer packages every project must reference.'
        }
    )
}

function Get-SetupStaticAnalysisConfiguration {
    <#
    .SYNOPSIS
        Reads the editable staticAnalysis block from an imported alm-config.psd1.
    .DESCRIPTION
        Returns a deep copy of the application overrides so edits cannot mutate the
        original imported configuration. Unknown members are retained and written back
        when the block changes.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    if ($null -eq $Config -or -not $Config.Contains('staticAnalysis') -or $null -eq $Config['staticAnalysis']) {
        return [ordered]@{}
    }
    $value = $Config['staticAnalysis']
    if ($value -is [string] -and [string]::IsNullOrWhiteSpace($value)) {
        return [ordered]@{}
    }
    if ($value -isnot [System.Collections.IDictionary]) {
        throw 'staticAnalysis must be a hashtable.'
    }
    return Copy-SetupStaticAnalysisValue -Value $value
}

function Merge-SetupStaticAnalysisValue {
    # Matches the runtime alm-config merge: maps merge by key, arrays concatenate
    # defaults first, and any other value is replaced by the override.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Merges a value whose type follows the inputs: scalar, map or array.')]
    [CmdletBinding()]
    param([Parameter()][AllowNull()][object]$DefaultValue, [Parameter()][AllowNull()][object]$OverrideValue)

    if ($null -eq $DefaultValue) { return Copy-SetupStaticAnalysisValue -Value $OverrideValue }
    if ($null -eq $OverrideValue) { return Copy-SetupStaticAnalysisValue -Value $DefaultValue }
    if ($DefaultValue -is [System.Collections.IDictionary] -and $OverrideValue -is [System.Collections.IDictionary]) {
        $merged = [ordered]@{}
        foreach ($key in $DefaultValue.Keys) {
            if ($OverrideValue.Contains($key)) {
                $merged[[string]$key] = Merge-SetupStaticAnalysisValue -DefaultValue $DefaultValue[$key] -OverrideValue $OverrideValue[$key]
            }
            else {
                $merged[[string]$key] = Copy-SetupStaticAnalysisValue -Value $DefaultValue[$key]
            }
        }
        foreach ($key in $OverrideValue.Keys) {
            if (-not $DefaultValue.Contains($key)) {
                $merged[[string]$key] = Copy-SetupStaticAnalysisValue -Value $OverrideValue[$key]
            }
        }
        return $merged
    }
    if ($DefaultValue -is [System.Collections.IList] -and $DefaultValue -isnot [string] -and
        $OverrideValue -is [System.Collections.IList] -and $OverrideValue -isnot [string]) {
        return , @(
            foreach ($item in @($DefaultValue)) { Copy-SetupStaticAnalysisValue -Value $item }
            foreach ($item in @($OverrideValue)) { Copy-SetupStaticAnalysisValue -Value $item }
        )
    }
    return Copy-SetupStaticAnalysisValue -Value $OverrideValue
}

function Get-SetupStaticAnalysisEffectiveConfiguration {
    <#
    .SYNOPSIS
        Merges the shipped staticAnalysis defaults with application overrides.
    .DESCRIPTION
        Arrays concatenate defaults before application additions, matching the runtime
        configuration merge. No validation runs here so invalid hand-edited values can
        still be displayed in the editor for correction.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    $defaults = Get-SetupStaticAnalysisDefaultSettings
    if ($null -eq $Configuration -or $Configuration.Count -eq 0) {
        return $defaults
    }
    return Merge-SetupStaticAnalysisValue -DefaultValue $defaults -OverrideValue $Configuration
}

function Get-SetupStaticAnalysisPathEntry {
    <#
    .SYNOPSIS
        Reports whether one dotted path exists in a staticAnalysis configuration block.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$Path
    )

    $current = $Configuration
    foreach ($segment in $Path.Split('.')) {
        if ($current -isnot [System.Collections.IDictionary] -or -not $current.Contains($segment)) {
            return [pscustomobject]@{ Present = $false; Value = $null }
        }
        $current = $current[$segment]
    }
    return [pscustomobject]@{ Present = $true; Value = $current }
}

function Set-SetupStaticAnalysisPathValue {
    <#
    .SYNOPSIS
        Stores one dotted staticAnalysis override while preserving sibling and unknown keys.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory editor map; repository writes happen after preview.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$Path,
        [Parameter()][AllowNull()][object]$Value
    )

    $segments = @($Path.Split('.'))
    $current = $Configuration
    for ($index = 0; $index -lt $segments.Count - 1; $index++) {
        $segment = $segments[$index]
        if (-not $current.Contains($segment) -or $current[$segment] -isnot [System.Collections.IDictionary]) {
            $current[$segment] = [ordered]@{}
        }
        $current = $current[$segment]
    }
    $current[$segments[-1]] = Copy-SetupStaticAnalysisValue -Value $Value
}

function Remove-SetupStaticAnalysisPathValue {
    <#
    .SYNOPSIS
        Removes one dotted staticAnalysis override and any containers left empty.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory editor map; repository writes happen after preview.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$Path
    )

    $segments = @($Path.Split('.'))
    $chain = [System.Collections.Generic.List[object]]::new()
    $current = $Configuration
    for ($index = 0; $index -lt $segments.Count; $index++) {
        $segment = $segments[$index]
        if ($current -isnot [System.Collections.IDictionary] -or -not $current.Contains($segment)) {
            return
        }
        $chain.Add([pscustomobject]@{ Map = $current; Key = $segment })
        if ($index -lt $segments.Count - 1) {
            $current = $current[$segment]
        }
    }
    $leaf = $chain[$chain.Count - 1]
    $leaf.Map.Remove($leaf.Key)
    for ($index = $chain.Count - 2; $index -ge 0; $index--) {
        $parent = $chain[$index]
        $child = $parent.Map[$parent.Key]
        if ($child -is [System.Collections.IDictionary] -and $child.Count -eq 0) {
            $parent.Map.Remove($parent.Key)
        }
        else {
            break
        }
    }
}

function Get-SetupStaticAnalysisSettingError {
    <#
    .SYNOPSIS
        Validates one explicit staticAnalysis setting value.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Definition,
        [Parameter()][AllowNull()][object]$Value
    )

    $fullPath = "staticAnalysis.$($Definition.Path)"
    switch ($Definition.Kind) {
        'Boolean' {
            if ($Value -isnot [bool]) {
                return "Setting '$fullPath' must be `$true or `$false."
            }
            return $null
        }
        'String' {
            if ($Value -isnot [string] -or [string]::IsNullOrWhiteSpace($Value)) {
                return "Setting '$fullPath' must be non-empty text."
            }
            return $null
        }
        'Pattern' {
            if ($Value -isnot [string] -or [string]::IsNullOrWhiteSpace($Value)) {
                return "Setting '$fullPath' must be a non-empty regular expression."
            }
            try {
                [void][regex]::new($Value)
            }
            catch {
                return "Setting '$fullPath' must be a valid regular expression: $($_.Exception.Message)"
            }
            return $null
        }
        'StringList' {
            if ($null -eq $Value) {
                return "Setting '$fullPath' must be an array of non-empty strings."
            }
            if ($Value -is [System.Collections.IDictionary]) {
                return "Setting '$fullPath' must be an array of non-empty strings."
            }
            if ($Value -is [string]) {
                if ([string]::IsNullOrWhiteSpace($Value)) {
                    return "Setting '$fullPath' must contain only non-empty strings."
                }
                $items = [System.Collections.Generic.List[string]]::new()
                $items.Add($Value.Trim())
                if ($items.Count -eq 0 -and -not [bool]$Definition.AllowEmpty) {
                    return "Setting '$fullPath' must contain at least one entry."
                }
                return $null
            }
            if ($Value -isnot [System.Collections.IEnumerable]) {
                return "Setting '$fullPath' must be an array of non-empty strings."
            }
            $items = [System.Collections.Generic.List[string]]::new()
            $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($item in @($Value)) {
                if ($item -isnot [string] -or [string]::IsNullOrWhiteSpace($item)) {
                    return "Setting '$fullPath' must contain only non-empty strings."
                }
                if (-not $seen.Add($item.Trim())) {
                    return "Setting '$fullPath' contains duplicate entry '$($item.Trim())'."
                }
                $items.Add($item.Trim())
            }
            if ($items.Count -eq 0 -and -not [bool]$Definition.AllowEmpty) {
                return "Setting '$fullPath' must contain at least one entry."
            }
            return $null
        }
        'PresetFiles' {
            if ($Value -is [string] -or $Value -is [System.Collections.IDictionary] -or $Value -isnot [System.Collections.IEnumerable]) {
                return "Setting '$fullPath' must be an array of repositoryPath/defaultPath hashtables."
            }
            $entries = @($Value)
            if ($entries.Count -eq 0) {
                return "Setting '$fullPath' must contain at least one entry."
            }
            $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($entry in $entries) {
                if ($entry -isnot [System.Collections.IDictionary]) {
                    return "Each entry in '$fullPath' must be a hashtable with repositoryPath and defaultPath."
                }
                foreach ($propertyName in @('repositoryPath', 'defaultPath')) {
                    if (-not $entry.Contains($propertyName) -or $entry[$propertyName] -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$entry[$propertyName])) {
                        return "Each entry in '$fullPath' needs a non-empty $propertyName."
                    }
                }
                $repositoryPath = ([string]$entry['repositoryPath']).Trim() -replace '\\', '/'
                if (-not $seen.Add($repositoryPath)) {
                    return "Setting '$fullPath' contains duplicate repositoryPath '$repositoryPath'."
                }
            }
            return $null
        }
        default {
            return "Setting '$fullPath' has an unsupported value kind '$($Definition.Kind)'."
        }
    }
}

function Get-SetupStaticAnalysisIssue {
    <#
    .SYNOPSIS
        Validates staticAnalysis overrides and returns one issue per problem.
    .DESCRIPTION
        Errors block preview and apply. Runtime validation runs against the merged
        defaults so unknown ecosystem entries and malformed override shapes are caught
        with the same rules BUILD uses.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the issues for the configuration as one collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][object]$Configuration)

    $issues = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $Configuration) { return @() }
    if ($Configuration -isnot [System.Collections.IDictionary]) {
        $issues.Add([pscustomobject]@{ Severity = 'Error'; Path = 'staticAnalysis'; Message = 'staticAnalysis must be a hashtable.' })
        return @($issues.ToArray())
    }

    foreach ($definition in @(Get-SetupStaticAnalysisDefinition)) {
        $entry = Get-SetupStaticAnalysisPathEntry -Configuration $Configuration -Path $definition.Path
        if (-not $entry.Present) { continue }
        $errorMessage = Get-SetupStaticAnalysisSettingError -Definition $definition -Value $entry.Value
        if ($errorMessage) {
            $issues.Add([pscustomobject]@{
                    Severity = 'Error'
                    Path     = "staticAnalysis.$($definition.Path)"
                    Message  = $errorMessage
                })
        }
    }

    if ($issues.Count -eq 0 -and (Get-Command -Name 'Get-AlmStaticAnalysisSettings' -ErrorAction SilentlyContinue)) {
        try {
            $effective = Get-SetupStaticAnalysisEffectiveConfiguration -Configuration $Configuration
            $null = Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = $effective }
        }
        catch {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Path = 'staticAnalysis'; Message = $_.Exception.Message })
        }
    }
    return @($issues.ToArray())
}

function Test-SetupStaticAnalysisConfiguration {
    <#
    .SYNOPSIS
        Throws the first validation error when staticAnalysis overrides are invalid.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowNull()][object]$Configuration)

    $issues = @(Get-SetupStaticAnalysisIssue -Configuration $Configuration | Where-Object Severity -eq 'Error')
    if ($issues.Count -gt 0) {
        throw $issues[0].Message
    }
    return $true
}

function Format-SetupStaticAnalysisSettingValue {
    <#
    .SYNOPSIS
        Formats one staticAnalysis setting value for a setup row or prompt.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Definition,
        [Parameter()][AllowNull()][object]$Value
    )

    switch ($Definition.Kind) {
        'Boolean' { return $(if ([bool]$Value) { '$true' } else { '$false' }) }
        'StringList' {
            $items = @($Value)
            if ($items.Count -eq 0) { return '(none)' }
            return ($items -join ', ')
        }
        'PresetFiles' {
            $items = @($Value)
            if ($items.Count -eq 0) { return '(none)' }
            return (@($items | ForEach-Object { [string]$_['repositoryPath'] }) -join ', ')
        }
        default {
            if ([string]::IsNullOrWhiteSpace([string]$Value)) { return '(empty)' }
            return [string]$Value
        }
    }
}

function Get-SetupStaticAnalysisSummary {
    <#
    .SYNOPSIS
        Summarizes effective static analysis checks for the Advanced setup row.
    .DESCRIPTION
        Reports validation errors instead of throwing so the setup map stays usable
        after a hand edit. Preview and Apply still block invalid values with details.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Configuration)

    $errors = @(Get-SetupStaticAnalysisIssue -Configuration $Configuration | Where-Object Severity -eq 'Error')
    if ($errors.Count -gt 0) {
        return "Invalid static analysis configuration: $($errors[0].Message)"
    }
    $effective = Get-SetupStaticAnalysisEffectiveConfiguration -Configuration $(if ($Configuration -is [System.Collections.IDictionary]) { $Configuration } else { [ordered]@{} })
    $npmState = if ([bool]$effective['ecosystems']['npm']['enabled']) { 'on' } else { 'off' }
    $dotnetState = if ([bool]$effective['ecosystems']['dotnet']['enabled']) { 'on' } else { 'off' }
    $excludeCount = @($effective['exclude']).Count
    $overrideCount = 0
    if ($Configuration -is [System.Collections.IDictionary]) {
        foreach ($definition in @(Get-SetupStaticAnalysisDefinition)) {
            if ((Get-SetupStaticAnalysisPathEntry -Configuration $Configuration -Path $definition.Path).Present) { $overrideCount++ }
        }
    }
    $summary = "npm checks $npmState; .NET checks $dotnetState; $excludeCount excluded project folder(s)"
    if ($overrideCount -gt 0) { $summary += "; $overrideCount override(s)" }
    return $summary
}

function Get-SetupStaticAnalysisWarning {
    <#
    .SYNOPSIS
        Returns the setup-map warning for invalid static analysis settings.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Configuration)

    $errors = @(Get-SetupStaticAnalysisIssue -Configuration $Configuration | Where-Object Severity -eq 'Error')
    if ($errors.Count -eq 0) { return '' }
    return "Fix $($errors.Count) static analysis setting(s) before applying: $($errors[0].Message)"
}

function Invoke-SetupStaticAnalysisEcosystemEditor {
    <#
    .SYNOPSIS
        Edits npm or .NET static analysis overrides in a nested Advanced menu.
    .DESCRIPTION
        Shows scalar settings in a form and list overrides in tables with row actions.
        Selecting a form row edits the value; selecting a list value edits it; table
        Remove actions and Add actions maintain explicit additions. Shared defaults
        apply when a setting is removed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][ValidateSet('Npm', 'Dotnet')][string]$Scope,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $current = Copy-SetupStaticAnalysisValue -Value $Configuration
    $changed = $false
    $definitions = @(Get-SetupStaticAnalysisDefinition | Where-Object Scope -eq $Scope)
    $scalarDefinitions = @($definitions | Where-Object { $_.Kind -notin @('StringList', 'PresetFiles') })
    $listDefinitions = @($definitions | Where-Object { $_.Kind -in @('StringList', 'PresetFiles') })
    $scopeTitle = if ($Scope -eq 'Npm') { 'JavaScript and TypeScript (npm) checks' } else { '.NET analyzer checks' }

    while ($true) {
        $effective = Get-SetupStaticAnalysisEffectiveConfiguration -Configuration $current
        $issues = @(Get-SetupStaticAnalysisIssue -Configuration $current)
        foreach ($issue in $issues) { Write-Host "Error: $($issue.Message)" -ForegroundColor Red }

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $formRows = [System.Collections.Generic.List[object]]::new()
        foreach ($definition in $scalarDefinitions) {
            $rawEntry = Get-SetupStaticAnalysisPathEntry -Configuration $current -Path $definition.Path
            $effectiveValue = (Get-SetupStaticAnalysisPathEntry -Configuration $effective -Path $definition.Path).Value
            $display = Format-SetupStaticAnalysisSettingValue -Definition $definition -Value $effectiveValue
            if ($rawEntry.Present -and $null -ne $rawEntry.Value -and -not ($rawEntry.Value -is [string] -and $rawEntry.Value -eq '')) {
                $display += ' (override)'
            }
            else {
                $display += ' (default)'
            }
            $items.Add("$($definition.Label): $display")
            $actions.Add([pscustomobject]@{ Kind = 'Scalar'; Definition = $definition })
            $formRows.Add([pscustomobject]@{ Cells = @($definition.Label, $display) })
        }
        $sections.Add([pscustomobject]@{
                Title      = "Settings for $scopeTitle"
                StartIndex = 0
                ItemCount  = $formRows.Count
                Layout     = 'Form'
                Columns    = @('Setting', 'Value')
                Rows       = @($formRows.ToArray())
            })

        foreach ($definition in $listDefinitions) {
            $rawEntry = Get-SetupStaticAnalysisPathEntry -Configuration $current -Path $definition.Path
            $values = [System.Collections.Generic.List[object]]::new()
            if ($rawEntry.Present -and $rawEntry.Value -is [string]) {
                $values.Add($rawEntry.Value)
            }
            elseif ($rawEntry.Present -and $rawEntry.Value -is [System.Collections.IEnumerable] -and $rawEntry.Value -isnot [string]) {
                foreach ($item in @($rawEntry.Value)) { $values.Add($item) }
            }
            if ($values.Count -eq 0) { continue }
            $startIndex = $items.Count
            $rows = [System.Collections.Generic.List[object]]::new()
            for ($index = 0; $index -lt $values.Count; $index++) {
                $entry = $values[$index]
                if ($definition.Kind -eq 'PresetFiles') {
                    $repositoryPath = if ($entry -is [System.Collections.IDictionary]) { [string]$entry['repositoryPath'] } else { '' }
                    $defaultPath = if ($entry -is [System.Collections.IDictionary]) { [string]$entry['defaultPath'] } else { '' }
                    $items.Add("Preset file: $repositoryPath")
                    $actions.Add([pscustomobject]@{ Kind = 'ListEntry'; Definition = $definition; Index = $index })
                    $rows.Add([pscustomobject]@{
                            Cells   = @([string]($index + 1), $repositoryPath, $defaultPath)
                            Actions = @([pscustomobject]@{ Name = 'Remove' })
                        })
                }
                else {
                    $items.Add("$($definition.Label): $([string]$entry)")
                    $actions.Add([pscustomobject]@{ Kind = 'ListEntry'; Definition = $definition; Index = $index })
                    $rows.Add([pscustomobject]@{
                            Cells   = @([string]($index + 1), [string]$entry)
                            Actions = @([pscustomobject]@{ Name = 'Remove' })
                        })
                }
            }
            $columns = if ($definition.Kind -eq 'PresetFiles') { @('#', 'Repository path', 'Default path') } else { @('#', 'Value') }
            $sections.Add([pscustomobject]@{
                    Title      = $definition.TableTitle
                    StartIndex = $startIndex
                    ItemCount  = $rows.Count
                    Columns    = $columns
                    Rows       = @($rows.ToArray())
                })
        }

        $actionStart = $items.Count
        foreach ($definition in $listDefinitions) {
            $items.Add($definition.AddLabel)
            $actions.Add([pscustomobject]@{ Kind = 'AddList'; Definition = $definition })
        }
        $items.Add("Reset $scopeTitle to shared defaults")
        $actions.Add([pscustomobject]@{ Kind = 'ResetScope' })
        $items.Add('Back to static analysis')
        $actions.Add([pscustomobject]@{ Kind = 'Back' })
        $sections.Add([pscustomobject]@{
                Title      = 'Actions'
                StartIndex = $actionStart
                ItemCount  = $items.Count - $actionStart
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title "Configure $scopeTitle" `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PromptGuidanceLines @(
                'These overrides only control the BUILD checks; guided setup does not edit project ESLint or MSBuild files.'
                'Scalar values show the effective value. Choose the shared default or leave text empty to inherit it again.'
                'Additional list entries append to the shared defaults; remove an entry to stop adding it.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) {
            return [pscustomobject]@{ Configuration = $current; Changed = $changed }
        }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -ne 'ListEntry' -or $rowAction.Action -ne 'Remove') {
                throw 'A static analysis table action did not target an override entry.'
            }
            $definition = $action.Definition
            $rawEntry = Get-SetupStaticAnalysisPathEntry -Configuration $current -Path $definition.Path
            $values = [System.Collections.Generic.List[object]]::new()
            foreach ($entry in @($rawEntry.Value)) { $values.Add((Copy-SetupStaticAnalysisValue -Value $entry)) }
            $target = $values[$action.Index]
            $label = if ($definition.Kind -eq 'PresetFiles') { [string]$target['repositoryPath'] } else { [string]$target }
            if (Read-YesNo -Prompt "Remove static analysis override '$label'?" -DefaultNo) {
                $values.RemoveAt([int]$action.Index)
                if ($values.Count -eq 0) { Remove-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path }
                else { Set-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path -Value @($values.ToArray()) }
                $changed = $true
            }
            continue
        }

        $selectedAction = $actions[[int]$selection]
        switch ($selectedAction.Kind) {
            'Scalar' {
                $definition = $selectedAction.Definition
                $rawEntry = Get-SetupStaticAnalysisPathEntry -Configuration $current -Path $definition.Path
                $effectiveValue = (Get-SetupStaticAnalysisPathEntry -Configuration $effective -Path $definition.Path).Value
                $effectiveDisplay = Format-SetupStaticAnalysisSettingValue -Definition $definition -Value $effectiveValue
                if ($definition.Kind -eq 'Boolean') {
                    $booleanItems = [System.Collections.Generic.List[string]]::new()
                    $booleanValues = [System.Collections.Generic.List[object]]::new()
                    if ($rawEntry.Present) {
                        $booleanItems.Add('Use shared default'); $booleanValues.Add('Default')
                    }
                    $booleanItems.Add('$true'); $booleanValues.Add($true)
                    $booleanItems.Add('$false'); $booleanValues.Add($false)
                    $booleanSelection = Select-FromMenu `
                        -Title "$($definition.Label) (current: $effectiveDisplay)" `
                        -Items $booleanItems.ToArray() `
                        -PromptGuidanceLines @($definition.Description, 'Choose Use shared default to remove the application override.') `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $booleanSelection) { continue }
                    $booleanValue = $booleanValues[$booleanSelection]
                    if ($booleanValue -is [string] -and $booleanValue -eq 'Default') {
                        Remove-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path
                    }
                    else { Set-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path -Value ([bool]$booleanValue) }
                    $changed = $true
                }
                else {
                    $value = Read-TextWithDefault `
                        -Prompt "$($definition.Label) (current: $effectiveDisplay)" `
                        -AllowEmpty `
                        -PromptGuidanceLines @($definition.Description, "Leave empty to use the shared default ($effectiveDisplay).") `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $value) { continue }
                    if ([string]::IsNullOrWhiteSpace($value)) {
                        Remove-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path
                        $changed = $true
                        continue
                    }
                    $candidate = ([string]$value).Trim()
                    $errorMessage = Get-SetupStaticAnalysisSettingError -Definition $definition -Value $candidate
                    if ($errorMessage) {
                        Write-Host "$errorMessage The setting was not changed." -ForegroundColor Yellow
                        continue
                    }
                    Set-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path -Value $candidate
                    $changed = $true
                }
            }
            'AddList' {
                $definition = $selectedAction.Definition
                $rawEntry = Get-SetupStaticAnalysisPathEntry -Configuration $current -Path $definition.Path
                $values = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($rawEntry.Value)) { if ($null -ne $entry) { $values.Add((Copy-SetupStaticAnalysisValue -Value $entry)) } }
                if ($definition.Kind -eq 'PresetFiles') {
                    $repositoryPath = Read-TextWithDefault `
                        -Prompt 'Preset file repository path (relative to the repository root)' `
                        -DefaultValue '' `
                        -PromptGuidanceLines @('For example static-analysis/eslint/custom.mjs.') `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $repositoryPath -or [string]::IsNullOrWhiteSpace($repositoryPath)) { continue }
                    $repositoryPath = $repositoryPath.Trim() -replace '\\', '/'
                    $defaultPath = Read-TextWithDefault `
                        -Prompt 'Expected copy path in the ALM4Dataverse repository' `
                        -DefaultValue '' `
                        -PromptGuidanceLines @('For example copy-to-your-repo/static-analysis/eslint/custom.mjs.') `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $defaultPath -or [string]::IsNullOrWhiteSpace($defaultPath)) { continue }
                    $values.Add([ordered]@{ repositoryPath = $repositoryPath; defaultPath = ($defaultPath.Trim() -replace '\\', '/') })
                }
                else {
                    $value = Read-TextWithDefault `
                        -Prompt $definition.Label `
                        -DefaultValue '' `
                        -PromptGuidanceLines @($definition.Description) `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $value -or [string]::IsNullOrWhiteSpace($value)) { continue }
                    $values.Add($value.Trim())
                }
                $candidateList = @($values.ToArray())
                $errorMessage = Get-SetupStaticAnalysisSettingError -Definition $definition -Value $candidateList
                if ($errorMessage) {
                    Write-Host "$errorMessage The entry was not added." -ForegroundColor Yellow
                    continue
                }
                Set-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path -Value $candidateList
                $changed = $true
            }
            'ListEntry' {
                $definition = $selectedAction.Definition
                $rawEntry = Get-SetupStaticAnalysisPathEntry -Configuration $current -Path $definition.Path
                $values = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($rawEntry.Value)) { $values.Add((Copy-SetupStaticAnalysisValue -Value $entry)) }
                $index = [int]$selectedAction.Index
                if ($definition.Kind -eq 'PresetFiles') {
                    $existing = $values[$index]
                    $repositoryPath = Read-TextWithDefault `
                        -Prompt 'Preset file repository path (relative to the repository root)' `
                        -DefaultValue ([string]$existing['repositoryPath']) `
                        -PromptGuidanceLines @('For example static-analysis/eslint/custom.mjs.') `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $repositoryPath -or [string]::IsNullOrWhiteSpace($repositoryPath)) { continue }
                    $defaultPath = Read-TextWithDefault `
                        -Prompt 'Expected copy path in the ALM4Dataverse repository' `
                        -DefaultValue ([string]$existing['defaultPath']) `
                        -PromptGuidanceLines @('For example copy-to-your-repo/static-analysis/eslint/custom.mjs.') `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $defaultPath -or [string]::IsNullOrWhiteSpace($defaultPath)) { continue }
                    $values[$index] = [ordered]@{
                        repositoryPath = ($repositoryPath.Trim() -replace '\\', '/')
                        defaultPath    = ($defaultPath.Trim() -replace '\\', '/')
                    }
                }
                else {
                    $value = Read-TextWithDefault `
                        -Prompt "$($definition.Label) (current: $([string]$values[$index]))" `
                        -AllowEmpty `
                        -PromptGuidanceLines @('Enter a non-empty replacement value, or leave empty to remove this entry.') `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $value) { continue }
                    if ([string]::IsNullOrWhiteSpace($value)) {
                        $values.RemoveAt($index)
                    }
                    else {
                        $values[$index] = ([string]$value).Trim()
                    }
                }
                if ($values.Count -eq 0) {
                    Remove-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path
                }
                else {
                    $candidateList = @($values.ToArray())
                    $errorMessage = Get-SetupStaticAnalysisSettingError -Definition $definition -Value $candidateList
                    if ($errorMessage) {
                        Write-Host "$errorMessage The setting was not changed." -ForegroundColor Yellow
                        continue
                    }
                    Set-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path -Value $candidateList
                }
                $changed = $true
            }
            'ResetScope' {
                if (Read-YesNo -Prompt "Remove every explicit adjustment for $scopeTitle and use the shared defaults?" -DefaultNo) {
                    foreach ($definition in $definitions) {
                        Remove-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path
                    }
                    $scopeKey = if ($Scope -eq 'Npm') { 'npm' } else { 'dotnet' }
                    foreach ($containerPath in @('ecosystems', "ecosystems.$scopeKey")) {
                        $containerEntry = Get-SetupStaticAnalysisPathEntry -Configuration $current -Path $containerPath
                        if ($containerEntry.Present -and $containerEntry.Value -isnot [System.Collections.IDictionary]) {
                            Remove-SetupStaticAnalysisPathValue -Configuration $current -Path $containerPath
                        }
                    }
                    $changed = $true
                }
            }
            'Back' {
                return [pscustomobject]@{ Configuration = $current; Changed = $changed }
            }
        }
    }
}

function Invoke-SetupStaticAnalysisEditor {
    <#
    .SYNOPSIS
        Edits the staticAnalysis block in guided setup.
    .DESCRIPTION
        Shows effective npm and .NET check status in a form, explicit excluded project
        folders in a table with row actions, and actions to open the ecosystem editors,
        add exclusions, reset all overrides or finish. Returns the edited configuration
        and whether it changed; null means cancel.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Edits the static analysis configuration as one value.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][object]$InitialConfiguration,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/static-analysis.md',
        [Parameter()][string]$HelpRef = ''
    )

    $initialWasInvalid = $null -ne $InitialConfiguration -and
        $InitialConfiguration -isnot [System.Collections.IDictionary] -and
        -not ($InitialConfiguration -is [string] -and [string]::IsNullOrWhiteSpace($InitialConfiguration))
    $current = if ($null -eq $InitialConfiguration -or
        ($InitialConfiguration -is [string] -and [string]::IsNullOrWhiteSpace($InitialConfiguration))) {
        [ordered]@{}
    }
    elseif ($InitialConfiguration -is [System.Collections.IDictionary]) {
        Copy-SetupStaticAnalysisValue -Value $InitialConfiguration
    }
    else {
        [ordered]@{}
    }
    $changed = [bool]$initialWasInvalid
    while ($true) {
        $effective = Get-SetupStaticAnalysisEffectiveConfiguration -Configuration $current
        $issues = @(Get-SetupStaticAnalysisIssue -Configuration $current)
        foreach ($issue in $issues) { Write-Host "Error: $($issue.Message)" -ForegroundColor Red }

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $overviewRows = [System.Collections.Generic.List[object]]::new()
        foreach ($definition in @(
                @(Get-SetupStaticAnalysisDefinition | Where-Object Path -eq 'ecosystems.npm.enabled')
                @(Get-SetupStaticAnalysisDefinition | Where-Object Path -eq 'ecosystems.dotnet.enabled')
            )) {
            $rawEntry = Get-SetupStaticAnalysisPathEntry -Configuration $current -Path $definition.Path
            $effectiveValue = (Get-SetupStaticAnalysisPathEntry -Configuration $effective -Path $definition.Path).Value
            $state = if ([bool]$effectiveValue) { 'Enabled' } else { 'Disabled' }
            if (-not $rawEntry.Present) { $state += ' (default)' }
            $items.Add("$($definition.Label): $state")
            $actions.Add([pscustomobject]@{ Kind = if ($definition.Scope -eq 'Npm') { 'Npm' } else { 'Dotnet' } })
            $overviewRows.Add([pscustomobject]@{ Cells = @($definition.Label, $state) })
        }
        $sections.Add([pscustomobject]@{
                Title      = 'Overview'
                StartIndex = 0
                ItemCount  = $overviewRows.Count
                Layout     = 'Form'
                Columns    = @('Checks', 'State')
                Rows       = @($overviewRows.ToArray())
            })

        $excludeEntry = Get-SetupStaticAnalysisPathEntry -Configuration $current -Path 'exclude'
        $excludePatterns = [System.Collections.Generic.List[string]]::new()
        if ($excludeEntry.Present -and $excludeEntry.Value -is [string]) {
            $excludePatterns.Add([string]$excludeEntry.Value)
        }
        elseif ($excludeEntry.Present -and $excludeEntry.Value -is [System.Collections.IEnumerable]) {
            foreach ($item in @($excludeEntry.Value)) { $excludePatterns.Add([string]$item) }
        }
        if ($excludePatterns.Count -gt 0) {
            $excludeStart = $items.Count
            $excludeRows = [System.Collections.Generic.List[object]]::new()
            for ($index = 0; $index -lt $excludePatterns.Count; $index++) {
                $pattern = [string]$excludePatterns[$index]
                $items.Add("Excluded project folder: $pattern")
                $actions.Add([pscustomobject]@{ Kind = 'ExcludeEntry'; Index = $index })
                $excludeRows.Add([pscustomobject]@{
                        Cells   = @($pattern)
                        Actions = @([pscustomobject]@{ Name = 'Remove' })
                    })
            }
            $sections.Add([pscustomobject]@{
                    Title      = 'Excluded project folders'
                    StartIndex = $excludeStart
                    ItemCount  = $excludeRows.Count
                    Columns    = @('Pattern')
                    Rows       = @($excludeRows.ToArray())
                })
        }

        $actionStart = $items.Count
        $items.Add('Configure JavaScript and TypeScript checks'); $actions.Add([pscustomobject]@{ Kind = 'Npm' })
        $items.Add('Configure .NET analyzer checks'); $actions.Add([pscustomobject]@{ Kind = 'Dotnet' })
        $items.Add('Add excluded project folder'); $actions.Add([pscustomobject]@{ Kind = 'AddExclude' })
        $items.Add('Reset all static analysis overrides'); $actions.Add([pscustomobject]@{ Kind = 'ResetAll' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{
                Title      = 'Actions'
                StartIndex = $actionStart
                ItemCount  = $items.Count - $actionStart
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title $(if (@($issues | Where-Object Severity -eq 'Error').Count -gt 0) { "Configure static analysis ($(@($issues | Where-Object Severity -eq 'Error').Count) error(s))" } else { 'Configure static analysis' }) `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PromptGuidanceLines @(
                'BUILD reports recommended ESLint and .NET analyzer gaps as ALM-100 to ALM-116 configuration warnings.'
                'Guided setup edits alm-config.psd1 checks only; it never edits project ESLint or MSBuild files.'
                'Excluded patterns are repository-relative project directory wildcards such as legacy/*.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) { return $null }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -ne 'ExcludeEntry' -or $rowAction.Action -ne 'Remove') {
                throw 'An excluded project folder table action did not target a configured pattern.'
            }
            $pattern = [string]$excludePatterns[$action.Index]
            if (Read-YesNo -Prompt "Remove excluded project folder pattern '$pattern'?" -DefaultNo) {
                $remaining = [System.Collections.Generic.List[object]]::new()
                for ($index = 0; $index -lt $excludePatterns.Count; $index++) {
                    if ($index -ne [int]$action.Index) { $remaining.Add([string]$excludePatterns[$index]) }
                }
                if ($remaining.Count -eq 0) { Remove-SetupStaticAnalysisPathValue -Configuration $current -Path 'exclude' }
                else { Set-SetupStaticAnalysisPathValue -Configuration $current -Path 'exclude' -Value @($remaining.ToArray()) }
                $changed = $true
            }
            continue
        }

        $selectedAction = $actions[[int]$selection]
        switch ($selectedAction.Kind) {
            'Npm' {
                $result = Invoke-SetupStaticAnalysisEcosystemEditor -Configuration $current -Scope Npm -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                $current = $result.Configuration
                $changed = [bool]$changed -or [bool]$result.Changed
            }
            'Dotnet' {
                $result = Invoke-SetupStaticAnalysisEcosystemEditor -Configuration $current -Scope Dotnet -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                $current = $result.Configuration
                $changed = [bool]$changed -or [bool]$result.Changed
            }
            'AddExclude' {
                $pattern = Read-TextWithDefault `
                    -Prompt 'Excluded project folder pattern (repository-relative, wildcards allowed)' `
                    -DefaultValue '' `
                    -PromptGuidanceLines @('For example legacy/* or tools/old-app. * matches across folder separators.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $pattern -or [string]::IsNullOrWhiteSpace($pattern)) { continue }
                $candidate = $pattern.Trim()
                $existing = [System.Collections.Generic.List[string]]::new()
                foreach ($item in $excludePatterns) { $existing.Add([string]$item) }
                if (@($existing | Where-Object { $_ -ieq $candidate }).Count -gt 0) {
                    Write-Host "Excluded project folder pattern '$candidate' is already configured." -ForegroundColor Yellow
                    continue
                }
                $existing.Add($candidate)
                Set-SetupStaticAnalysisPathValue -Configuration $current -Path 'exclude' -Value @($existing.ToArray())
                $changed = $true
            }
            'ExcludeEntry' {
                $existing = [System.Collections.Generic.List[string]]::new()
                foreach ($item in $excludePatterns) { $existing.Add([string]$item) }
                $index = [int]$selectedAction.Index
                $pattern = Read-TextWithDefault `
                    -Prompt "Excluded project folder pattern (repository-relative, wildcards allowed) (current: $($existing[$index]))" `
                    -AllowEmpty `
                    -PromptGuidanceLines @('Enter a non-empty pattern, or leave empty to remove it.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $pattern) { continue }
                if ([string]::IsNullOrWhiteSpace($pattern)) {
                    $existing.RemoveAt($index)
                }
                else {
                    $candidate = $pattern.Trim()
                    $duplicate = $false
                    for ($candidateIndex = 0; $candidateIndex -lt $existing.Count; $candidateIndex++) {
                        if ($candidateIndex -ne $index -and $existing[$candidateIndex] -ieq $candidate) { $duplicate = $true; break }
                    }
                    if ($duplicate) {
                        Write-Host "Excluded project folder pattern '$candidate' is already configured." -ForegroundColor Yellow
                        continue
                    }
                    $existing[$index] = $candidate
                }
                if ($existing.Count -eq 0) { Remove-SetupStaticAnalysisPathValue -Configuration $current -Path 'exclude' }
                else { Set-SetupStaticAnalysisPathValue -Configuration $current -Path 'exclude' -Value @($existing.ToArray()) }
                $changed = $true
            }
            'ResetAll' {
                if (Read-YesNo -Prompt 'Remove every explicit static analysis override and use the shared defaults?' -DefaultNo) {
                    foreach ($definition in @(Get-SetupStaticAnalysisDefinition)) {
                        Remove-SetupStaticAnalysisPathValue -Configuration $current -Path $definition.Path
                    }
                    foreach ($containerPath in @('ecosystems', 'ecosystems.npm', 'ecosystems.dotnet')) {
                        $containerEntry = Get-SetupStaticAnalysisPathEntry -Configuration $current -Path $containerPath
                        if ($containerEntry.Present -and $containerEntry.Value -isnot [System.Collections.IDictionary]) {
                            Remove-SetupStaticAnalysisPathValue -Configuration $current -Path $containerPath
                        }
                    }
                    $changed = $true
                }
            }
            'Done' {
                return [pscustomobject]@{
                    Configuration = $current
                    Changed       = $changed
                    Issues        = @(Get-SetupStaticAnalysisIssue -Configuration $current)
                }
            }
        }
    }
}

function Get-SetupStaticAnalysisWizardStep {
    <#
    .SYNOPSIS
        Builds the Advanced setup step that edits static analysis checks.
    .DESCRIPTION
        Reads and writes wizardState.ConfigurationSettings at invocation time because
        the environment settings editor can replace that dictionary later in the run.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'WizardState', Justification = 'Captured by the returned Summary and Action closures.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HelpRef', Justification = 'Captured by the returned Action closure.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter(Mandatory)][string]$HelpRef,
        [Parameter()][string]$Name = 'Static analysis'
    )

    $summaryCommand = Get-SetupCommandBinding -Name Get-SetupStaticAnalysisSummary
    $warningCommand = Get-SetupCommandBinding -Name Get-SetupStaticAnalysisWarning
    $editorCommand = Get-SetupCommandBinding -Name Invoke-SetupStaticAnalysisEditor
    return [pscustomobject]@{
        Name                 = $Name
        Help                 = Get-SetupStepHelpText -Name 'Configure static analysis'
        HelpDocRelativePath  = 'docs/setup/static-analysis.md'
        IsComplete           = $true
        IsOptional           = $true
        Summary              = {
            & $summaryCommand -Configuration $WizardState.ConfigurationSettings['staticAnalysis']
        }.GetNewClosure()
        Warning              = {
            & $warningCommand -Configuration $WizardState.ConfigurationSettings['staticAnalysis']
        }.GetNewClosure()
        Action               = {
            $initialConfiguration = if ($WizardState.ConfigurationSettings.Contains('staticAnalysis')) { $WizardState.ConfigurationSettings['staticAnalysis'] } else { $null }
            $result = & $editorCommand `
                -InitialConfiguration $initialConfiguration `
                -HelpDocRelativePath 'docs/setup/static-analysis.md' `
                -HelpRef $HelpRef
            if ($null -eq $result) { return }
            if ([bool]$result.Changed) {
                $WizardState.ConfigurationSettings['staticAnalysis'] = $result.Configuration
            }
        }.GetNewClosure()
    }
}
