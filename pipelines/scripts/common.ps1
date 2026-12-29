<#
.SYNOPSIS
    Common functions for pipelines scripts.
.DESCRIPTION
    This script contains common functions used across various pipeline scripts
    such as build.ps1, deploy.ps1, and export.ps1.
#>

. (Join-Path $PSScriptRoot 'ci-output.ps1')
. (Join-Path $PSScriptRoot 'cloud-configuration.ps1')
. (Join-Path $PSScriptRoot 'environment-variable-validation.ps1')
. (Join-Path $PSScriptRoot 'managed-identity.ps1')
. (Join-Path $PSScriptRoot 'rest.ps1')
. (Join-Path $PSScriptRoot 'deployment-order.ps1')

function Get-SolutionPackagerMappingEntry {
    <#
    .SYNOPSIS
        Validates inline solution mappings and returns ordered normalized entries.
    .DESCRIPTION
        Missing/null mappings emits no entries. Otherwise requires an array of
        hashtables with Folder, FileToFile or FileToPath type and nonblank source/
        destination strings; unknown mapping/build-command keys throw. Rejects the
        removed mappingFile and solution-level buildCommands keys even if empty.
        Normalizes type casing and returns Type, Source, Destination and BuildCommand.
        BuildCommand is the original optional hashtable, not a copy: its executable,
        argument and working-directory values are validated later by the build planner.
        This helper neither resolves paths nor executes commands.
    #>
    [OutputType([object[]])]
    param([Parameter(Mandatory)][hashtable]$Solution)

    $solutionName = [string]$Solution.name
    if ($Solution.ContainsKey('mappingFile')) {
        throw "mappingFile for solution '$solutionName' is no longer supported. Define mappings directly in the solution configuration."
    }
    if ($Solution.ContainsKey('buildCommands')) {
        throw "buildCommands for solution '$solutionName' are no longer supported as a separate setting. Put buildCommand on each mapping entry instead."
    }
    if (-not $Solution.ContainsKey('mappings') -or $null -eq $Solution.mappings) {
        return @()
    }
    if ($Solution.mappings -isnot [array]) {
        throw "mappings for solution '$solutionName' must be an array of mapping entries."
    }

    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($mapping in $Solution.mappings) {
        if ($mapping -isnot [hashtable]) {
            throw "Each mappings entry for solution '$solutionName' must be a hashtable."
        }

        $unknownProperties = @($mapping.Keys | Where-Object { $_ -notin @('type', 'source', 'destination', 'buildCommand') })
        if ($unknownProperties.Count -gt 0) {
            throw "Unknown property in mappings entry for solution '$solutionName': $($unknownProperties -join ', ')."
        }
        if ($mapping.type -isnot [string] -or [string]::IsNullOrWhiteSpace($mapping.type)) {
            throw "Each mappings entry for solution '$solutionName' must have a type of Folder, FileToFile, or FileToPath."
        }
        $type = switch ($mapping.type.ToLowerInvariant()) {
            'folder' { 'Folder' }
            'filetofile' { 'FileToFile' }
            'filetopath' { 'FileToPath' }
            default { throw "Unsupported mappings type '$($mapping.type)' for solution '$solutionName'. Use Folder, FileToFile, or FileToPath." }
        }
        foreach ($propertyName in @('source', 'destination')) {
            if (-not $mapping.ContainsKey($propertyName) -or $mapping[$propertyName] -isnot [string] -or [string]::IsNullOrWhiteSpace($mapping[$propertyName])) {
                throw "Each mappings entry for solution '$solutionName' must have a non-empty $propertyName string."
            }
        }
        if ($mapping.ContainsKey('buildCommand') -and $null -ne $mapping.buildCommand) {
            if ($mapping.buildCommand -isnot [hashtable]) {
                throw "buildCommand for a mappings entry in solution '$solutionName' must be a hashtable."
            }
            $unknownBuildCommandProperties = @($mapping.buildCommand.Keys | Where-Object { $_ -notin @('name', 'executable', 'arguments', 'workingDirectory', 'parallel') })
            if ($unknownBuildCommandProperties.Count -gt 0) {
                throw "Unknown property in buildCommand for solution '$solutionName': $($unknownBuildCommandProperties -join ', ')."
            }
        }

        $entries.Add([pscustomobject]@{
            Type         = $type
            Source       = $mapping.source
            Destination  = $mapping.destination
            BuildCommand = if ($mapping.ContainsKey('buildCommand')) { $mapping.buildCommand } else { $null }
        })
    }

    return $entries.ToArray()
}

function ConvertTo-SolutionPackagerMappingXml {
    <#
    .SYNOPSIS
        Serializes normalized entries to SolutionPackager mapping XML without writing a file.
    .DESCRIPTION
        Expects Get-SolutionPackagerMappingEntry output. Source is the external path
        written as 'to'; Destination is the solution-tree path written as 'map'.
        Relative sources resolve under SourceDirectory and ordinary relative
        destinations under SolutionPath, preserving entry order and XML escaping.
        Paths containing %NAME% are left for the packager to expand, without source
        existence checks. Rooted destinations are preserved.
    .PARAMETER AllowMissingSource
        Skips ordinary source existence checks for export, where unpacking can create
        them. Otherwise FileToFile needs a file and Folder/FileToPath need a directory.
        Validation throws before returning XML; no buildCommand is run here.
    #>
    param(
        [Parameter(Mandatory)][object[]]$Entries,
        [Parameter(Mandatory)][string]$SourceDirectory,
        [Parameter(Mandatory)][string]$SolutionPath,
        [Parameter(Mandatory)][string]$SolutionName,
        [switch]$AllowMissingSource
    )

    $document = [System.Xml.XmlDocument]::new()
    $declaration = $document.CreateXmlDeclaration('1.0', 'utf-8', $null)
    [void]$document.AppendChild($declaration)
    $root = $document.CreateElement('Mapping')
    [void]$document.AppendChild($root)

    foreach ($entry in $Entries) {
        # Packager environment placeholders must survive serialization; resolving them
        # here would change the mapping contract and prematurely require export targets.
        $sourcePath = [string]$entry.Source
        if ($sourcePath -notmatch '%[^%]+%') {
            if (-not [System.IO.Path]::IsPathRooted($sourcePath)) {
                $sourcePath = Join-Path $SourceDirectory $sourcePath
            }
            $sourcePath = [System.IO.Path]::GetFullPath($sourcePath)
            if (-not $AllowMissingSource) {
                $expectedPathType = if ($entry.Type -eq 'FileToFile') { 'Leaf' } else { 'Container' }
                if (-not (Test-Path -LiteralPath $sourcePath -PathType $expectedPathType)) {
                    $expectedDescription = if ($expectedPathType -eq 'Leaf') { 'file' } else { 'folder' }
                    throw "Mapping source $expectedDescription not found for solution '$SolutionName': $sourcePath"
                }
            }
        }

        $destination = [string]$entry.Destination
        if (-not [System.IO.Path]::IsPathRooted($destination) -and $destination -notmatch '%[^%]+%') {
        $destination = Join-Path $SolutionPath ($destination.Replace('\', [string][System.IO.Path]::DirectorySeparatorChar))
        }

        $element = $document.CreateElement([string]$entry.Type)
        $element.SetAttribute('map', $destination)
        $element.SetAttribute('to', $sourcePath)
        [void]$root.AppendChild($element)
    }

    return $document.OuterXml
}

function Invoke-CheckedNativeCommand {
    <#
    .SYNOPSIS
        Captures native stdout/stderr as strings and rejects nonzero exit codes.
    .PARAMETER AllowFailure
        Returns captured output even on failure; the caller must interpret LASTEXITCODE.
    .NOTES
        Temporarily relaxes ErrorActionPreference so native stderr can be captured,
        then restores the caller's preference even if invocation throws.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Command,
        [string[]]$Arguments = @(),
        [switch]$AllowFailure
    )

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& $Command @Arguments 2>&1)
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    if ($exitCode -ne 0 -and -not $AllowFailure) {
        throw "Native command '$Command' failed with exit code $exitCode."
    }
    foreach ($entry in $output) {
        [string]$entry
    }
}

function Merge-AlmConfigValue {
    <#
    .SYNOPSIS
        Recursively merges configuration without treating false or zero as missing.
    .DESCRIPTION
        Null on either side selects the other value. Two arrays concatenate defaults
        first; two hashtables merge by key into a new table. All other pairs select
        the override, including empty strings and mismatched types.
    #>
    param(
        $DefaultValue,
        $OverrideValue
    )

    if ($null -eq $DefaultValue) {
        return $OverrideValue
    }

    if ($null -eq $OverrideValue) {
        return $DefaultValue
    }

    if ($DefaultValue -is [array] -and $OverrideValue -is [array]) {
        return ,@(@($DefaultValue) + @($OverrideValue))
    }

    if ($DefaultValue -is [hashtable] -and $OverrideValue -is [hashtable]) {
        $merged = @{}
        foreach ($key in ($DefaultValue.Keys + $OverrideValue.Keys | Select-Object -Unique)) {
            $merged[$key] = Merge-AlmConfigValue -DefaultValue $DefaultValue[$key] -OverrideValue $OverrideValue[$key]
        }

        return $merged
    }

    return $OverrideValue
}

function Get-AlmRedactedLogMap {
    <#
    .SYNOPSIS
        Replaces sensitive map values with markers for diagnostic output.
    .DESCRIPTION
        Used only for resolved infrastructure module scopes and parameter maps.
        Keeps map keys so diagnostics still show which values were configured, and
        optionally retains a scope type while redacting every resolved value.
    #>
    param(
        [AllowNull()]$Value,
        [switch]$PreserveType
    )

    if ($Value -is [System.Collections.IDictionary]) {
        $redacted = @{}
        foreach ($key in $Value.Keys) {
            $redacted[[string]$key] = if ($PreserveType -and [string]$key -ieq 'type') { $Value[$key] } else { '[REDACTED]' }
        }
        return ,$redacted
    }
    if ($null -ne $Value -and $Value -isnot [string] -and $Value -isnot [ValueType]) {
        $properties = @($Value.PSObject.Properties | Where-Object { $_.MemberType -in @('NoteProperty', 'Property') })
        if ($properties.Count -gt 0) {
            $redacted = @{}
            foreach ($property in $properties) {
                $redacted[[string]$property.Name] = if ($PreserveType -and [string]$property.Name -ieq 'type') { $property.Value } else { '[REDACTED]' }
            }
            return ,$redacted
        }
    }

    return '[REDACTED]'
}

function Test-AlmResolvedModuleLogValue {
    <#
    .SYNOPSIS
        Identifies resolved infrastructure module objects in diagnostic payloads.
    .DESCRIPTION
        Get-AlmModuleConfiguration emits objects with Type, Source, IsPath, Scope and
        Parameters. Configuration files use lowercase module definitions and do not
        carry resolved parameter values, so the IsPath marker distinguishes them.
    #>
    param([AllowNull()]$Value)

    if ($null -eq $Value) { return $false }
    $names = @(
        if ($Value -is [System.Collections.IDictionary]) {
            $Value.Keys | ForEach-Object { [string]$_ }
        }
        elseif ($Value -isnot [string] -and $Value -isnot [ValueType] -and $Value -isnot [scriptblock]) {
            $Value.PSObject.Properties | Where-Object { $_.MemberType -in @('NoteProperty', 'Property') } | ForEach-Object { [string]$_.Name }
        }
    )
    return ($names -contains 'Type') -and ($names -contains 'Source') -and
        ($names -contains 'IsPath') -and ($names -contains 'Scope') -and ($names -contains 'Parameters')
}

function ConvertTo-AlmConfigLogValue {
    <#
    .SYNOPSIS
        Replaces executable and resolved-secret configuration values before diagnostic serialization.
    .DESCRIPTION
        Recursively preserves hashtable, object and array structure while rendering
        scriptblocks as markers and redacting resolved infrastructure module scopes
        and parameter values. This prevents script internals and secrets resolved
        from environment variables from reaching default hook diagnostics.
    #>
    param($Value)

    if ($Value -is [scriptblock]) {
        return '[ScriptBlock]'
    }
    $isResolvedModule = Test-AlmResolvedModuleLogValue -Value $Value
    if ($Value -is [System.Collections.IDictionary]) {
        $sanitized = @{}
        foreach ($key in $Value.Keys) {
            if ($isResolvedModule -and [string]$key -ieq 'Parameters') {
                $sanitized[$key] = Get-AlmRedactedLogMap -Value $Value[$key]
            }
            elseif ($isResolvedModule -and [string]$key -ieq 'Scope') {
                $sanitized[$key] = Get-AlmRedactedLogMap -Value $Value[$key] -PreserveType
            }
            else {
                $sanitized[$key] = ConvertTo-AlmConfigLogValue -Value $Value[$key]
            }
        }
        return ,$sanitized
    }
    if ($Value -is [array]) {
        $sanitized = @(
            foreach ($item in $Value) {
                ConvertTo-AlmConfigLogValue -Value $item
            }
        )
        return ,$sanitized
    }
    if ($isResolvedModule) {
        $sanitized = @{}
        foreach ($property in @($Value.PSObject.Properties | Where-Object { $_.MemberType -in @('NoteProperty', 'Property') })) {
            if ([string]$property.Name -ieq 'Parameters') {
                $sanitized[[string]$property.Name] = Get-AlmRedactedLogMap -Value $property.Value
            }
            elseif ([string]$property.Name -ieq 'Scope') {
                $sanitized[[string]$property.Name] = Get-AlmRedactedLogMap -Value $property.Value -PreserveType
            }
            else {
                $sanitized[[string]$property.Name] = ConvertTo-AlmConfigLogValue -Value $property.Value
            }
        }
        return ,$sanitized
    }
    if ($null -ne $Value -and $Value -isnot [string] -and $Value -isnot [ValueType] -and $Value -isnot [System.Management.Automation.PSCustomObject]) {
        return $Value
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $sanitized = @{}
        foreach ($property in @($Value.PSObject.Properties | Where-Object { $_.MemberType -in @('NoteProperty', 'Property') })) {
            $sanitized[[string]$property.Name] = ConvertTo-AlmConfigLogValue -Value $property.Value
        }
        return ,$sanitized
    }

    return $Value
}

function Get-AlmConnectionReferenceMap {
    <#
    .SYNOPSIS
        Resolves deployment connection-reference values from process environment variables.
    .DESCRIPTION
        Starts with case-insensitive DataverseConnRef_* variables, then applies the
        JSON object from DATAVERSE_CONNECTION_REFS or its legacy DATAVERSE_CONN_REFS
        alias. JSON values override same-named prefixed variables; the canonical
        DATAVERSE_CONNECTION_REFS name wins over the alias when both are non-empty.
        Invalid JSON throws without including supplied values. DEPLOY and Environment
        Analysis both use this function so they apply the same target connection IDs.
    .OUTPUTS
        Case-insensitive hashtable of connection-reference names to connection IDs.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $connectionReferences = @{}
    foreach ($item in Get-ChildItem Env:) {
        if ($item.Name -match '^DataverseConnRef_(?<Name>.+)$') {
            $connectionReferences[$Matches.Name] = [string]$item.Value
        }
    }

    $referencesJson = $env:DATAVERSE_CONNECTION_REFS
    $referencesVariable = 'DATAVERSE_CONNECTION_REFS'
    if ([string]::IsNullOrWhiteSpace($referencesJson)) {
        $referencesJson = $env:DATAVERSE_CONN_REFS
        $referencesVariable = 'DATAVERSE_CONN_REFS'
    }
    if (-not [string]::IsNullOrWhiteSpace($referencesJson)) {
        try {
            $jsonReferences = ConvertFrom-Json -InputObject $referencesJson -AsHashtable -ErrorAction Stop
        }
        catch {
            throw "$referencesVariable is not valid JSON; supplied values were not logged."
        }
        if ($jsonReferences -isnot [System.Collections.IDictionary]) {
            throw "$referencesVariable must be a JSON object; supplied values were not logged."
        }
        foreach ($name in $jsonReferences.Keys) {
            $connectionReferences[[string]$name] = [string]$jsonReferences[$name]
        }
    }

    return $connectionReferences
}

function Get-AlmSolutionPackageSelection {
    <#
    .SYNOPSIS
        Selects the solution package DEPLOY imports for one configured solution.
    .DESCRIPTION
        The switch forces unmanaged packages for every solution. Otherwise a solution
        entry with deployUnmanaged = $true selects <name>.zip; default, false, null and
        absent values select the managed <name>_managed.zip package. Shared by DEPLOY
        and Environment Analysis so analyzed packages match imported packages.
    .OUTPUTS
        Object with Name, DeployUnmanaged, Kind (Managed or Unmanaged) and FileName.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$SolutionConfig,
        [Parameter()][switch]$UseUnmanagedSolutions
    )

    $name = [string]$SolutionConfig['name']
    if ([string]::IsNullOrWhiteSpace($name)) {
        throw 'Solution configuration must contain a non-empty name.'
    }
    $deployUnmanaged = [bool]$UseUnmanagedSolutions -or
        ($SolutionConfig.Contains('deployUnmanaged') -and $SolutionConfig['deployUnmanaged'] -eq $true)
    return [pscustomobject]@{
        Name            = $name
        DeployUnmanaged = $deployUnmanaged
        Kind            = if ($deployUnmanaged) { 'Unmanaged' } else { 'Managed' }
        FileName        = if ($deployUnmanaged) { "$name.zip" } else { "${name}_managed.zip" }
    }
}

function Get-AlmConfig {
    <#
    .SYNOPSIS
        Loads required repository configuration over the bundled defaults.
    .PARAMETER BaseDirectory
        Directory containing alm-config.psd1; absence of that file is an error.
    .PARAMETER LogConfig
        Writes the complete merged configuration to provider-native debug diagnostics
        in a collapsible group when true. Disabled by default to keep run logs concise
        and avoid serializing configuration values; enable only for trusted diagnostics.
    .PARAMETER DefaultsPath
        Optional shared defaults file to merge under the repository configuration.
        Defaults to alm-config-defaults.psd1 beside the shared scripts.
    .OUTPUTS
        Hashtable with merged keys plus _main and _defaults holding the imported
        tables before merging. Relative configuration paths are not rebased here.
    #>
    param(
        [string]$BaseDirectory = ".",
        [bool]$LogConfig = $false,
        [string]$DefaultsPath = ''
    )

    $defaultConfigPath = if ([string]::IsNullOrWhiteSpace($DefaultsPath)) {
        Join-Path -Path $PSScriptRoot -ChildPath ".." -AdditionalChildPath "..", "alm-config-defaults.psd1" | Resolve-Path | Select-Object -ExpandProperty Path
    }
    else {
        (Resolve-Path -LiteralPath $DefaultsPath -ErrorAction Stop).Path
    }

    $config = @{}

    $defaultConfig = Import-PowerShellDataFile -Path $defaultConfigPath

    # Load main config and merge
    $configPath = Join-Path $BaseDirectory "alm-config.psd1"
    if (-not [System.IO.File]::Exists($configPath)) {
        Write-AlmCiError "Configuration file not found: $configPath"
        throw "alm-config.psd1 not found at $configPath"
    }

    $mainConfig = Import-PowerShellDataFile -Path $configPath

    # Merge configs: mainConfig overrides defaultConfig, arrays are concatenated
    foreach ($key in $mainConfig.Keys) {
        if ($defaultConfig.ContainsKey($key)) {
            $config[$key] = Merge-AlmConfigValue -DefaultValue $defaultConfig[$key] -OverrideValue $mainConfig[$key]
        }
        else {
            $config[$key] = $mainConfig[$key]
        }
    }

    # Preserve any keys from default config that are not in main config
    foreach ($key in $defaultConfig.Keys) {
        if (-not $mainConfig.ContainsKey($key)) {
            $config[$key] = $defaultConfig[$key]
        }
    }

    $config["_main"] = $mainConfig
    $config["_defaults"] = $defaultConfig
    $script:AlmCloudConfiguration = Get-AlmConfiguredCloud -Config $config

    if ($LogConfig) {
        $sanitizedConfig = ConvertTo-AlmConfigLogValue -Value $config
        $configJson = $sanitizedConfig | ConvertTo-Json -Depth 20 -Compress
        Start-AlmCiGroup -Title "Loaded merged $configPath"
        try {
            Write-AlmCiDebug "Loaded configuration: $configJson"
        }
        finally {
            Stop-AlmCiGroup
        }
    }

    return $config
}

function Test-AlmOperatingSystemWindows {
    # Uses the runtime OS probe rather than $IsWindows so Linux tests can mock
    # Windows-only installer paths without changing the host session variable.
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    return [System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform([System.Runtime.InteropServices.OSPlatform]::Windows)
}

function Assert-AlmPackageDeployerWindows {
    <#
    .SYNOPSIS
        Stops Package Deployer work on a non-Windows host.
    .DESCRIPTION
        Package Deployer targets .NET Framework 4.7.2 and deploys through the Power
        Platform CLI Windows MSI launcher. Fail before build or deployment side effects
        so Linux and macOS hosts receive an actionable runner requirement instead of a
        later platform, package or missing-tool error.
    #>
    [CmdletBinding()]
    param()

    if (Test-AlmOperatingSystemWindows) {
        return
    }

    throw 'Package Deployer is enabled (usePackageDeployer = $true) and requires Windows because ALM4Dataverse.PackageDeployer targets .NET Framework 4.7.2 and uses the Power Platform CLI Windows MSI launcher. Run Package Deployer BUILD, BUILD validation and DEPLOY on Windows runners (for GitHub, set the build and deployment runners to windows-latest), or set usePackageDeployer to $false.'
}

function Get-AlmUsePackageDeployer {
    <#
    .SYNOPSIS
        Returns whether the Package Deployer preview is enabled.
    .DESCRIPTION
        Reads usePackageDeployer from the merged configuration. Missing, null and
        empty values keep the preview disabled; any other non-Boolean value fails so
        a typo cannot silently change the deployment path.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config
    )

    if (-not $Config.Contains('usePackageDeployer')) {
        return $false
    }
    $value = $Config['usePackageDeployer']
    if ($null -eq $value -or ($value -is [string] -and [string]::IsNullOrWhiteSpace($value))) {
        return $false
    }
    if ($value -isnot [bool]) {
        throw 'usePackageDeployer must be $true or $false.'
    }
    return [bool]$value
}

function Test-AlmRequiresDataverse {
    <#
    .SYNOPSIS
        Returns whether configured environments must include Dataverse.
    .DESCRIPTION
        Reads requiresDataverse from the merged configuration. Missing or null
        values default to true; non-Boolean values fail so typos cannot silently
        disable Dataverse integration.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config
    )

    if (-not $Config.Contains('requiresDataverse') -or $null -eq $Config['requiresDataverse']) {
        return $true
    }
    if ($Config['requiresDataverse'] -isnot [bool]) {
        throw 'requiresDataverse must be $true or $false.'
    }
    return [bool]$Config['requiresDataverse']
}

function Get-AlmDataverseDependentSettingList {
    <#
    .SYNOPSIS
        Reads and validates one shared list of Dataverse-dependent names.
    .DESCRIPTION
        Shared defaults declare the settings and PowerShell modules that are skipped
        or rejected when requiresDataverse is $false. Validating the list as unique
        non-empty names keeps typos from silently leaving a dependency unguarded.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config,

        [Parameter(Mandatory)]
        [string]$Name
    )

    if (-not $Config.Contains($Name) -or $null -eq $Config[$Name]) {
        throw "$Name is missing from the merged configuration. Restore alm-config-defaults.psd1 or rebuild the artifact with the current shared scripts."
    }
    $configured = $Config[$Name]
    if ($configured -is [string] -or $configured -is [System.Collections.IDictionary] -or $configured -isnot [System.Collections.IEnumerable]) {
        throw "$Name must be an array of names."
    }

    $values = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in @($configured)) {
        if ($entry -isnot [string] -or [string]::IsNullOrWhiteSpace($entry)) {
            throw "$Name entries must be non-empty names."
        }
        $value = $entry.Trim()
        if (-not $seen.Add($value)) {
            throw "$Name lists '$value' more than once."
        }
        $values.Add($value)
    }
    return [string[]]@($values.ToArray())
}

function Get-AlmDataverseDependentModules {
    <#
    .SYNOPSIS
        Returns the configuration modules that require Dataverse.
    .DESCRIPTION
        Reads dataverseDependentModules from the merged configuration. The shared
        defaults define the list so non-Dataverse validation rejects every
        Dataverse-dependent module without duplicating the list in pipeline scripts.
    .OUTPUTS
        System.String[] Configuration property names in declaration order.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the configured Dataverse-dependent module names as one collection.')]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config
    )

    return [string[]]@(Get-AlmDataverseDependentSettingList -Config $Config -Name 'dataverseDependentModules')
}

function Get-AlmDataverseDependentPowerShellModules {
    <#
    .SYNOPSIS
        Returns the scriptDependencies modules skipped when Dataverse is disabled.
    .DESCRIPTION
        Reads dataverseDependentPowerShellModules from the merged configuration.
        installdependencies.ps1 skips these modules when requiresDataverse is $false
        while still installing other configured modules such as PnP.PowerShell.
    .OUTPUTS
        System.String[] PowerShell module names in declaration order.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the configured Dataverse-dependent PowerShell module names as one collection.')]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config
    )

    return [string[]]@(Get-AlmDataverseDependentSettingList -Config $Config -Name 'dataverseDependentPowerShellModules')
}

function Test-AlmDataverseDependentSettingConfiguredValue {
    <#
    .SYNOPSIS
        Tests whether a Dataverse-dependent setting contains a configured value.
    .DESCRIPTION
        Empty strings, empty collections and empty dictionaries do not count as
        configured. Guided setup writes a normalized securityAssignments map whose
        empty collections and default maxParallel = 1 have no Dataverse effect, so
        those defaults are ignored while configured rules, exclusions, overrides and
        preserved extra properties still count as configured. Mirrors the ALM-044
        diagnostic helper so BUILD warnings and rejection agree.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$SettingName,
        [Parameter()][AllowNull()]$Value
    )

    if ($null -eq $Value) { return $false }
    if ($SettingName -ieq 'securityAssignments' -and $Value -is [System.Collections.IDictionary]) {
        foreach ($key in @($Value.Keys)) {
            $name = [string]$key
            $entry = $Value[$key]
            if ($name -in @('securityRoles', 'columnSecurityProfiles', 'teamMemberships', 'excludeEnvironments')) {
                if ($null -ne $entry -and @($entry).Count -gt 0) { return $true }
                continue
            }
            if ($name -ieq 'maxParallel') {
                $parallel = 0
                if ($null -ne $entry -and [int]::TryParse([string]$entry, [ref]$parallel) -and $parallel -eq 1) {
                    continue
                }
                return $true
            }
            return $true
        }
        return $false
    }
    if ($Value -is [string]) { return -not [string]::IsNullOrWhiteSpace($Value) }
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [System.Collections.IDictionary]) { return $Value.Count -gt 0 }
    if ($Value -is [System.Collections.IEnumerable]) { return @($Value).Count -gt 0 }
    return $true
}

function Assert-AlmDataverseIndependentConfiguration {
    <#
    .SYNOPSIS
        Rejects Dataverse-dependent modules when requiresDataverse is false.
    .DESCRIPTION
        EXPORT, BUILD and DEPLOY support Dataverse-independent features in this mode. Any non-empty
        setting named by the shared dataverseDependentModules default fails with a clear list so a
        partial Dataverse-independent deployment cannot silently skip solutions or data. Normalized
        empty securityAssignments defaults written by guided setup do not count as configured.
        Hooks run normally unless an individual hook entry sets skipWhenDataverseDisabled = $true.
        Returns true when Dataverse-independent handling should be used, false for the normal
        Dataverse path.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config,

        [Parameter(Mandatory)]
        [string]$Operation
    )

    if (Test-AlmRequiresDataverse -Config $Config) {
        return $false
    }

    $dependentKeys = [System.Collections.Generic.List[string]]::new()
    foreach ($key in @(Get-AlmDataverseDependentModules -Config $Config)) {
        if (-not $Config.Contains($key) -or $null -eq $Config[$key]) {
            continue
        }
        if (Test-AlmDataverseDependentSettingConfiguredValue -SettingName $key -Value $Config[$key]) {
            $dependentKeys.Add($key)
        }
    }
    if ($dependentKeys.Count -gt 0) {
        throw "requiresDataverse is `$false, so $Operation supports only Dataverse-independent features. Remove or move these Dataverse-dependent settings before retrying: $($dependentKeys -join ', ')."
    }
    return $true
}

function Assert-AlmRequiresDataverse {
    <#
    .SYNOPSIS
        Fails with a clear error when an operation requires Dataverse but it is disabled.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config,

        [Parameter(Mandatory)]
        [string]$Operation
    )

    if (-not (Test-AlmRequiresDataverse -Config $Config)) {
        throw "requiresDataverse is `$false, so $Operation requires Dataverse and is not available. Use Dataverse-independent operations or set requiresDataverse to `$true."
    }
}

function Get-AlmPlaywrightTestConfiguration {
    <#
    .SYNOPSIS
        Validates and normalizes the playwright UI test configuration.
    .DESCRIPTION
        Reads the root playwright hashtable from merged configuration. An absent
        setting keeps the feature disabled. Enabled settings must name a
        repository-relative path, a known run stage, unique account slots and a
        valid environment selection mode. Empty runOn uses preExport and preDeploy.
        Environments are opt-in by default; environmentMode All runs everywhere
        except excludedEnvironments. Account slot names lower-case to provider
        variable names, so values are unique case-insensitively.
    .PARAMETER Config
        Merged configuration returned by Get-AlmConfig.
    .OUTPUTS
        PSCustomObject with Enabled, Path, RunOn, FailOperation, TimeoutMinutes,
        Accounts, EnvironmentMode, Environments, ExcludedEnvironments and DevWorkflow.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config
    )

    $raw = @{}
    if ($Config.Contains('playwright') -and $null -ne $Config['playwright']) {
        if ($Config['playwright'] -isnot [System.Collections.IDictionary]) {
            throw 'playwright must be a hashtable.'
        }
        $raw = $Config['playwright']
    }

    $enabled = if ($raw.Contains('enabled')) { $raw['enabled'] } else { $false }
    if ($enabled -isnot [bool]) {
        throw 'playwright.enabled must be a Boolean.'
    }

    $path = if ($raw.Contains('path') -and -not [string]::IsNullOrWhiteSpace([string]$raw['path'])) {
        ([string]$raw['path']).Trim().Replace('\', '/').TrimEnd('/')
    }
    else {
        'tests/playwright'
    }
    if ([System.IO.Path]::IsPathRooted($path) -or
        @($path.Split('/') | Where-Object { $_ -in @('.', '..') }).Count -gt 0) {
        throw "playwright.path must be a repository-relative path without '.' or '..' segments: '$path'."
    }

    $runOn = @()
    $rawRunOn = if ($raw.Contains('runOn') -and $null -ne $raw['runOn']) { @($raw['runOn']) } else { @() }
    foreach ($stageValue in $rawRunOn) {
        $stage = [string]$stageValue
        if ($stage -notin @('preExport', 'preDeploy', 'postDeploy')) {
            throw "playwright.runOn contains unsupported stage '$stage'. Use preExport, preDeploy or postDeploy."
        }
        $canonical = @('preExport', 'preDeploy', 'postDeploy') | Where-Object { $_ -eq $stage } | Select-Object -First 1
        if (-not ($runOn -contains $canonical)) {
            $runOn += $canonical
        }
    }
    if ($runOn.Count -eq 0) {
        $runOn = @('preExport', 'preDeploy')
    }

    $failOperation = if ($raw.Contains('failOperation')) { $raw['failOperation'] } else { $true }
    if ($failOperation -isnot [bool]) {
        throw 'playwright.failOperation must be a Boolean.'
    }

    $timeoutMinutes = if ($raw.Contains('timeoutMinutes') -and $null -ne $raw['timeoutMinutes']) {
        [int]$raw['timeoutMinutes']
    }
    else {
        30
    }
    if ($timeoutMinutes -lt 1 -or $timeoutMinutes -gt 240) {
        throw 'playwright.timeoutMinutes must be between 1 and 240.'
    }

    $accounts = [System.Collections.Generic.List[string]]::new()
    $seenAccounts = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($accountValue in @(if ($raw.Contains('accounts') -and $null -ne $raw['accounts']) { @($raw['accounts']) } else { @() })) {
        $account = ([string]$accountValue).Trim().ToLowerInvariant()
        if ($account -notmatch '^[a-z][a-z0-9_]{0,31}$') {
            throw "playwright.accounts contains invalid slot '$accountValue'. Use a lower-case letter followed by up to 31 lower-case letters, digits or underscores."
        }
        if (-not $seenAccounts.Add($account)) {
            throw "playwright.accounts contains duplicate slot '$account'."
        }
        $accounts.Add($account)
    }

    $accountAuthentication = if ($raw.Contains('accountAuthentication') -and -not [string]::IsNullOrWhiteSpace([string]$raw['accountAuthentication'])) {
        [string]$raw['accountAuthentication']
    }
    else {
        'Password'
    }
    $accountAuthentication = @('Password', 'Certificate') | Where-Object { $_ -eq $accountAuthentication } | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($accountAuthentication)) {
        throw "playwright.accountAuthentication must be 'Password' or 'Certificate'."
    }

    $environmentMode = if ($raw.Contains('environmentMode') -and -not [string]::IsNullOrWhiteSpace([string]$raw['environmentMode'])) {
        [string]$raw['environmentMode']
    }
    else {
        'OptIn'
    }
    if ($environmentMode -notin @('OptIn', 'All')) {
        throw "playwright.environmentMode must be 'OptIn' or 'All'."
    }

    $environments = [System.Collections.Generic.List[string]]::new()
    foreach ($environmentValue in @(if ($raw.Contains('environments') -and $null -ne $raw['environments']) { @($raw['environments']) } else { @() })) {
        $environmentName = ([string]$environmentValue).Trim()
        if ([string]::IsNullOrWhiteSpace($environmentName)) {
            throw 'playwright.environments cannot contain an empty name.'
        }
        if (-not ($environments | Where-Object { $_ -ieq $environmentName })) {
            $environments.Add($environmentName)
        }
    }
    $excludedEnvironments = [System.Collections.Generic.List[string]]::new()
    foreach ($environmentValue in @(if ($raw.Contains('excludedEnvironments') -and $null -ne $raw['excludedEnvironments']) { @($raw['excludedEnvironments']) } else { @() })) {
        $environmentName = ([string]$environmentValue).Trim()
        if ([string]::IsNullOrWhiteSpace($environmentName)) {
            throw 'playwright.excludedEnvironments cannot contain an empty name.'
        }
        if (-not ($excludedEnvironments | Where-Object { $_ -ieq $environmentName })) {
            $excludedEnvironments.Add($environmentName)
        }
    }

    $devWorkflow = if ($raw.Contains('devWorkflow')) { $raw['devWorkflow'] } else { $true }
    if ($devWorkflow -isnot [bool]) {
        throw 'playwright.devWorkflow must be a Boolean.'
    }

    return [pscustomobject]@{
        Enabled              = [bool]$enabled
        Path                 = $path
        RunOn                = [string[]]$runOn
        FailOperation        = [bool]$failOperation
        TimeoutMinutes       = [int]$timeoutMinutes
        Accounts             = [string[]]$accounts.ToArray()
        AccountAuthentication = [string]$accountAuthentication
        EnvironmentMode      = [string]$environmentMode
        Environments         = [string[]]$environments.ToArray()
        ExcludedEnvironments = [string[]]$excludedEnvironments.ToArray()
        DevWorkflow          = [bool]$devWorkflow
    }
}

function Test-AlmPlaywrightEnvironmentSelected {
    <#
    .SYNOPSIS
        Reports whether UI tests should run for one provider environment.
    .DESCRIPTION
        OptIn selects only listed environments. All selects every non-excluded
        environment. Matching is case-insensitive. A blank environment name is
        never selected.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][object]$Settings,
        [Parameter()][AllowEmptyString()][string]$EnvironmentName
    )

    if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
        return $false
    }
    if ([string]$Settings.EnvironmentMode -eq 'All') {
        return -not ($Settings.ExcludedEnvironments | Where-Object { $_ -ieq $EnvironmentName })
    }

    return [bool]($Settings.Environments | Where-Object { $_ -ieq $EnvironmentName })
}

function Get-AlmPlaywrightAccountVariableName {
    <#
    .SYNOPSIS
        Returns the provider variable or secret name for one account slot field.
    .DESCRIPTION
        Slot names are already validated and lower-case. Kind is username,
        password, totpSecret, certificate or certificatePassword. The ALM_TEST_
        prefix separates UI test accounts from target configuration values.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Account,
        [Parameter(Mandatory)][ValidateSet('username', 'password', 'totpSecret', 'certificate', 'certificatePassword')][string]$Kind
    )

    $suffix = switch ($Kind) {
        'username' { 'USERNAME' }
        'password' { 'PASSWORD' }
        'totpSecret' { 'TOTP_SECRET' }
        'certificate' { 'CERTIFICATE' }
        'certificatePassword' { 'CERTIFICATE_PASSWORD' }
    }
    return "ALM_TEST_$($Account.ToUpperInvariant())_$suffix"
}

function Get-AlmPlaywrightAccountManifest {
    <#
    .SYNOPSIS
        Resolves account slots from process variables and returns a secret-free manifest.
    .DESCRIPTION
        Every slot requires a username. Password authentication additionally requires
        a password; a TOTP seed is optional so accounts without MFA remain usable.
        Certificate authentication requires a Base64 PFX certificate; the PFX
        password is optional. Missing values produce one error naming the environment
        and every provider setting required, without reading or printing any secret
        value. Storage states are relative to the test project and must not be
        committed.
    .PARAMETER Settings
        Normalized playwright settings.
    .PARAMETER EnvironmentName
        Provider environment being tested.
    .PARAMETER Stage
        Stage name used only in diagnostics.
    .OUTPUTS
        PSCustomObject with Id, Username, Authentication, credential environment
        variable names and StorageState.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][object]$Settings,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter(Mandatory)][string]$Stage
    )

    $authentication = if ([string]$Settings.AccountAuthentication -eq 'Certificate') { 'Certificate' } else { 'Password' }
    $manifest = [System.Collections.Generic.List[object]]::new()
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($account in @($Settings.Accounts)) {
        $usernameVariable = Get-AlmPlaywrightAccountVariableName -Account $account -Kind username
        $username = [Environment]::GetEnvironmentVariable($usernameVariable)
        if ([string]::IsNullOrWhiteSpace($username)) { $missing.Add($usernameVariable) }

        if ($authentication -eq 'Certificate') {
            $certificateVariable = Get-AlmPlaywrightAccountVariableName -Account $account -Kind certificate
            $certificatePasswordVariable = Get-AlmPlaywrightAccountVariableName -Account $account -Kind certificatePassword
            $certificate = [Environment]::GetEnvironmentVariable($certificateVariable)
            $certificatePassword = [Environment]::GetEnvironmentVariable($certificatePasswordVariable)
            if ([string]::IsNullOrWhiteSpace($certificate)) { $missing.Add($certificateVariable) }

            $manifest.Add([pscustomobject]@{
                    Id                                  = [string]$account
                    Username                            = [string]$username
                    Authentication                     = 'Certificate'
                    CertificateEnvironmentVariable     = $certificateVariable
                    CertificatePasswordEnvironmentVariable = if ([string]::IsNullOrWhiteSpace($certificatePassword)) { '' } else { $certificatePasswordVariable }
                    StorageState                       = ".auth/$account.json"
                })
            continue
        }

        $passwordVariable = Get-AlmPlaywrightAccountVariableName -Account $account -Kind password
        $totpVariable = Get-AlmPlaywrightAccountVariableName -Account $account -Kind totpSecret
        $password = [Environment]::GetEnvironmentVariable($passwordVariable)
        $totp = [Environment]::GetEnvironmentVariable($totpVariable)
        if ([string]::IsNullOrWhiteSpace($password)) { $missing.Add($passwordVariable) }

        $manifest.Add([pscustomobject]@{
                Id                          = [string]$account
                Username                    = [string]$username
                Authentication              = 'Password'
                PasswordEnvironmentVariable = $passwordVariable
                TotpEnvironmentVariable     = if ([string]::IsNullOrWhiteSpace($totp)) { '' } else { $totpVariable }
                StorageState                = ".auth/$account.json"
            })
    }

    if ($missing.Count -gt 0) {
        throw "Playwright UI tests for environment '$EnvironmentName' at stage '$Stage' need these provider values: $($missing -join ', '). Set them in the target environment's variables and secrets."
    }

    return @($manifest)
}

function Get-AlmPlaywrightSecretVariableNames {
    <#
    .SYNOPSIS
        Returns the provider secret names for configured account slots.
    .DESCRIPTION
        Used by setup and pipeline generators to map only the secrets that the
        configured authentication method needs. Password authentication uses the
        password and optional TOTP seed; certificate authentication uses the Base64
        PFX certificate and optional PFX password. Names are deterministic and
        contain no values.
    .PARAMETER Accounts
        Configured account slot names.
    .PARAMETER Authentication
        Password or Certificate.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the collection of secret names consumed by provider generators.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowEmptyCollection()][string[]]$Accounts = @(),
        [Parameter()][ValidateSet('Password', 'Certificate')][string]$Authentication = 'Password'
    )

    return [string[]]@(
        foreach ($account in @($Accounts)) {
            if ($Authentication -eq 'Certificate') {
                Get-AlmPlaywrightAccountVariableName -Account $account -Kind certificate
                Get-AlmPlaywrightAccountVariableName -Account $account -Kind certificatePassword
            }
            else {
                Get-AlmPlaywrightAccountVariableName -Account $account -Kind password
                Get-AlmPlaywrightAccountVariableName -Account $account -Kind totpSecret
            }
        }
    )
}

function Get-AlmSharePointPnpConfiguration {
    <#
    .SYNOPSIS
        Validates SharePoint PnP template sets and optionally resolves target URLs.
    .PARAMETER RequireTemplates
        Requires every set path to contain at least one top-level XML template file.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$BaseDirectory,
        [Parameter()][switch]$RequireSiteUrls,
        [Parameter()][switch]$RequirePaths,
        [Parameter()][switch]$RequireTemplates
    )

    if (-not $Config.Contains('sharepointpnp') -or $null -eq $Config.sharepointpnp) {
        return @()
    }
    $definition = $Config.sharepointpnp
    if ($definition -isnot [System.Collections.IDictionary]) {
        throw 'sharepointpnp must be a hashtable.'
    }
    $defaultVariable = if ($definition.Contains('siteUrlEnvironmentVariable') -and -not [string]::IsNullOrWhiteSpace([string]$definition.siteUrlEnvironmentVariable)) {
        [string]$definition.siteUrlEnvironmentVariable
    } else { 'SHAREPOINT_SITE_URL' }
    if ($defaultVariable -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
        throw 'sharepointpnp.siteUrlEnvironmentVariable must be a valid process environment variable name.'
    }
    $sets = @()
    if ($definition.Contains('sets')) {
        $sets = @($definition.sets)
    }
    if ($sets -is [System.Collections.IDictionary] -or $sets -isnot [System.Collections.IEnumerable] -or $sets -is [string]) {
        throw 'sharepointpnp.sets must be an array of hashtables.'
    }
    $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $exportPaths = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $result = [System.Collections.Generic.List[object]]::new()
    $index = 0
    foreach ($set in @($sets)) {
        $index++
        if ($set -isnot [System.Collections.IDictionary]) { throw "sharepointpnp.sets[$index] must be a hashtable." }
        $name = ([string]$set['name']).Trim()
        $path = [string]$set['path']
        if ([string]::IsNullOrWhiteSpace($name) -or $name -in @('.', '..') -or $name -match '[\\/:*?"<>|]' -or -not $names.Add($name)) { throw "sharepointpnp.sets[$index] must have a unique, safe filename-compatible name." }
        if ([string]::IsNullOrWhiteSpace($path) -or [System.IO.Path]::IsPathRooted($path)) { throw "SharePoint PnP set '$name' path must be a non-empty repository-relative path." }
        $variable = if ($set.Contains('siteUrlEnvironmentVariable') -and -not [string]::IsNullOrWhiteSpace([string]$set.siteUrlEnvironmentVariable)) { [string]$set.siteUrlEnvironmentVariable } else { $defaultVariable }
        if ($variable -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { throw "SharePoint PnP set '$name' has an invalid site URL environment variable name." }
        $export = if ($set.Contains('export')) { $set.export } else { $true }
        if ($export -isnot [bool]) { throw "SharePoint PnP set '$name' export must be a Boolean." }
        $basePath = [System.IO.Path]::GetFullPath($BaseDirectory)
        $fullPath = [System.IO.Path]::GetFullPath((Join-Path $basePath $path))
        $normalizedPath = [System.IO.Path]::TrimEndingDirectorySeparator($fullPath)
        $relativePath = [System.IO.Path]::GetRelativePath($basePath, $fullPath)
        if ([System.IO.Path]::IsPathRooted($relativePath) -or $relativePath -eq '..' -or $relativePath.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)) { throw "SharePoint PnP set '$name' path must remain inside the repository." }
        if ($export -and -not $exportPaths.Add($normalizedPath)) { throw "SharePoint PnP export-enabled sets must use unique paths; set '$name' shares a normalized path with another export-enabled set." }
        if (($RequirePaths -or $RequireTemplates) -and -not (Test-Path -LiteralPath $fullPath -PathType Container)) { throw "SharePoint PnP set '$name' path was not found: $fullPath" }
        if ($RequireTemplates) {
            $templateFile = Get-ChildItem -LiteralPath $fullPath -Filter '*.xml' -File -ErrorAction Stop | Select-Object -First 1
            if ($null -eq $templateFile) { throw "SharePoint PnP set '$name' contains no top-level XML template files at '$fullPath'." }
        }
        $siteUrl = $null
        if ($RequireSiteUrls) {
            $siteUrl = [Environment]::GetEnvironmentVariable($variable)
            if ([string]::IsNullOrWhiteSpace($siteUrl)) { throw "SharePoint PnP set '$name' requires non-empty environment variable '$variable'." }
            $parsedUrl = $null
            if (-not [Uri]::TryCreate($siteUrl, [UriKind]::Absolute, [ref]$parsedUrl) -or $parsedUrl.Scheme -ne 'https') { throw "SharePoint PnP set '$name' environment variable '$variable' must contain an absolute https URL." }
        }
        $result.Add([pscustomobject]@{ Name = $name; Path = $path; SiteUrlEnvironmentVariable = $variable; SiteUrl = $siteUrl; Export = [bool]$export })
    }
    return @($result)
}

function Assert-AlmSharePointPnpPrerequisite {
    <#
    .SYNOPSIS
        Validates the installed PnP.PowerShell version and commands.
    .PARAMETER ForExport
        Also requires the site-template export command.
    #>
    [CmdletBinding()]
    param([Parameter()][switch]$ForExport)

    $module = Get-Module -Name 'PnP.PowerShell' | Sort-Object Version -Descending | Select-Object -First 1
    if ($null -eq $module) {
        $module = Get-Module -Name 'PnP.PowerShell' -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1
    }
    if ($null -eq $module) {
        throw "PnP.PowerShell 3.4.0 or later is required for SharePoint PnP templates. Add a pinned 'PnP.PowerShell' entry to scriptDependencies and rebuild the artifact."
    }
    if ($module.Version -lt [version]'3.4.0') {
        throw "PnP.PowerShell $($module.Version) is installed, but version 3.4.0 or later is required for renewable federated identity. Update scriptDependencies and rebuild the artifact."
    }

    $requiredCommands = @('Connect-PnPOnline', 'Invoke-PnPSiteTemplate')
    if ($ForExport) { $requiredCommands += 'Get-PnPSiteTemplate' }
    foreach ($commandName in $requiredCommands) {
        if ($null -eq (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            throw "PnP.PowerShell 3.4.0 or later is required for SharePoint PnP templates; command '$commandName' is unavailable. Check scriptDependencies and rebuild the artifact."
        }
    }
}

function Connect-AlmSharePointPnpSite {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$SiteUrl)

    Assert-AlmSharePointPnpPrerequisite
    $authentication = Resolve-AlmSharePointPnpAuthenticationContext
    switch ($authentication.Mode) {
        'GitHubFederated' {
            Connect-PnPOnline -Url $SiteUrl -ClientId $authentication.ClientId -Tenant $authentication.TenantId -FederatedIdentity
        }
        'AzureDevOpsFederated' {
            Connect-PnPOnline -Url $SiteUrl -ClientId $authentication.ClientId -Tenant $authentication.TenantId -FederatedIdentity
        }
        'WorkloadIdentity' {
            Connect-PnPOnline -Url $SiteUrl -AzureADWorkloadIdentity
        }
    }
}

function Resolve-AlmSharePointPnpAuthenticationContext {
    <#
    .SYNOPSIS
        Validates the available federation context before connecting to SharePoint.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $gitLabToken = Get-AlmGitLabOidcToken
    if (-not [string]::IsNullOrWhiteSpace($gitLabToken)) {
        if ([string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_ID) -or [string]::IsNullOrWhiteSpace($env:AZURE_TENANT_ID)) {
            throw 'SharePoint PnP GitLab CI federation requires AZURE_CLIENT_ID and AZURE_TENANT_ID.'
        }
        $tokenFile = Initialize-AlmGitLabFederatedTokenFile
        $authorityHost = [Environment]::GetEnvironmentVariable('AZURE_AUTHORITY_HOST')
        if ([string]::IsNullOrWhiteSpace($authorityHost)) { $authorityHost = 'https://login.microsoftonline.com/' }
        $authentication = [pscustomobject]@{
            Mode = 'WorkloadIdentity'
            ClientId = $env:AZURE_CLIENT_ID
            TenantId = $env:AZURE_TENANT_ID
            TokenFile = $tokenFile
            AuthorityHost = $authorityHost
        }
    }
    else {
    $actionsTokenUrl = [Environment]::GetEnvironmentVariable('ACTIONS_ID_TOKEN_REQUEST_URL')
    $actionsToken = [Environment]::GetEnvironmentVariable('ACTIONS_ID_TOKEN_REQUEST_TOKEN')
    if (-not [string]::IsNullOrWhiteSpace($actionsTokenUrl) -and -not [string]::IsNullOrWhiteSpace($actionsToken)) {
        if ([string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_ID) -or [string]::IsNullOrWhiteSpace($env:AZURE_TENANT_ID)) {
            throw 'SharePoint PnP GitHub Actions federation requires AZURE_CLIENT_ID and AZURE_TENANT_ID.'
        }
        $authentication = [pscustomobject]@{
            Mode = 'GitHubFederated'
            ClientId = $env:AZURE_CLIENT_ID
            TenantId = $env:AZURE_TENANT_ID
        }
    } else {
        $azureDevOpsServiceConnectionId = [Environment]::GetEnvironmentVariable('AZURESUBSCRIPTION_SERVICE_CONNECTION_ID')
        $azureDevOpsClientId = [Environment]::GetEnvironmentVariable('AZURESUBSCRIPTION_CLIENT_ID')
        $azureDevOpsTenantId = [Environment]::GetEnvironmentVariable('AZURESUBSCRIPTION_TENANT_ID')
        if (-not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable('SYSTEM_OIDCREQUESTURI')) -and
            -not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable('SYSTEM_ACCESSTOKEN')) -and
            -not [string]::IsNullOrWhiteSpace($azureDevOpsServiceConnectionId) -and
            -not [string]::IsNullOrWhiteSpace($azureDevOpsClientId) -and
            -not [string]::IsNullOrWhiteSpace($azureDevOpsTenantId)) {
            $authentication = [pscustomobject]@{
                Mode = 'AzureDevOpsFederated'
                ClientId = $azureDevOpsClientId
                TenantId = $azureDevOpsTenantId
            }
        } else {
            $federatedTokenFile = [Environment]::GetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE')
            if ([string]::IsNullOrWhiteSpace($federatedTokenFile) -or -not (Test-Path -LiteralPath $federatedTokenFile -PathType Leaf)) {
                throw 'SharePoint PnP requires GitHub, Azure DevOps or GitLab federation or a refreshable AZURE_FEDERATED_TOKEN_FILE together with AZURE_CLIENT_ID and AZURE_TENANT_ID.'
            }
            if ([string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_ID) -or [string]::IsNullOrWhiteSpace($env:AZURE_TENANT_ID)) {
                throw 'SharePoint PnP workload identity requires AZURE_CLIENT_ID and AZURE_TENANT_ID.'
            }
            $authorityHost = [Environment]::GetEnvironmentVariable('AZURE_AUTHORITY_HOST')
            if ([string]::IsNullOrWhiteSpace($authorityHost)) {
                throw 'SharePoint PnP workload identity requires AZURE_AUTHORITY_HOST. Use the authority host for the configured cloud, for example https://login.microsoftonline.com/ for Azure public cloud.'
            }
            $authentication = [pscustomobject]@{
                Mode = 'WorkloadIdentity'
                ClientId = $env:AZURE_CLIENT_ID
                TenantId = $env:AZURE_TENANT_ID
                TokenFile = $federatedTokenFile
                AuthorityHost = $authorityHost
            }
        }
    }
    }

    $connectCommand = Get-Command Connect-PnPOnline -ErrorAction SilentlyContinue
    if ($null -eq $connectCommand) {
        throw "PnP.PowerShell 3.4.0 or later is required for SharePoint PnP templates; command 'Connect-PnPOnline' is unavailable. Check scriptDependencies and rebuild the artifact."
    }
    if ($authentication.Mode -in @('GitHubFederated', 'AzureDevOpsFederated') -and
        -not $connectCommand.Parameters.ContainsKey('FederatedIdentity')) {
        if ($authentication.Mode -eq 'GitHubFederated') {
            throw 'SharePoint PnP GitHub Actions federation requires PnP.PowerShell 3.4.0 or later.'
        }
        throw 'SharePoint PnP Azure DevOps federation requires PnP.PowerShell 3.4.0 or later.'
    }
    if ($authentication.Mode -eq 'WorkloadIdentity' -and
        -not $connectCommand.Parameters.ContainsKey('AzureADWorkloadIdentity')) {
        throw 'SharePoint PnP workload identity requires PnP.PowerShell with AzureADWorkloadIdentity support.'
    }
    return $authentication
}

function Invoke-AlmSharePointPnpExport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Sets,
        [Parameter(Mandatory)][string]$SourceDirectory
    )

    foreach ($set in @($Sets | Where-Object Export)) {
        $sourceRoot = [System.IO.Path]::GetFullPath($SourceDirectory)
        $setPath = [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath((Join-Path $sourceRoot $set.Path)))
        $setPathLabel = "SharePoint PnP set '$($set.Name)' path"
        $null = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $sourceRoot -Path $setPath -PathLabel $setPathLabel
        New-Item -ItemType Directory -Path $setPath -Force | Out-Null
        $null = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $sourceRoot -Path $setPath -PathLabel $setPathLabel
        $outputFileName = [System.IO.Path]::GetFileName($setPath)
        if ([string]::IsNullOrWhiteSpace($outputFileName)) { $outputFileName = 'sharepointpnp' }
        $outputPath = Join-Path $setPath "$outputFileName.xml"
        $null = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $sourceRoot -Path $outputPath -PathLabel "SharePoint PnP set '$($set.Name)' output path"
        Connect-AlmSharePointPnpSite -SiteUrl ([Environment]::GetEnvironmentVariable($set.SiteUrlEnvironmentVariable))
        Write-Host "Exporting SharePoint PnP template set '$($set.Name)'"
        Get-PnPSiteTemplate -Out $outputPath -Handlers All -Force
    }
}

function Invoke-AlmSharePointPnpDeploy {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Sets,
        [Parameter(Mandatory)][string]$BaseDirectory
    )

    $setPlans = [System.Collections.Generic.List[object]]::new()
    foreach ($set in @($Sets)) {
        $templates = @(Get-ChildItem -LiteralPath (Join-Path $BaseDirectory $set.Path) -Filter '*.xml' -File -ErrorAction Stop | Sort-Object Name)
        if ($templates.Count -eq 0) {
            throw "SharePoint PnP template set '$($set.Name)' contains no XML template files at '$(Join-Path $BaseDirectory $set.Path)'."
        }
        $setPlans.Add([pscustomobject]@{ Set = $set; Templates = $templates })
    }

    foreach ($plan in $setPlans) {
        $set = $plan.Set
        Connect-AlmSharePointPnpSite -SiteUrl $set.SiteUrl
        foreach ($template in $plan.Templates) {
            Write-Host "Applying SharePoint PnP template '$($template.Name)' from set '$($set.Name)'"
            Invoke-PnPSiteTemplate -Path $template.FullName
        }
    }
}

function Get-AlmModuleConfiguration {
    <#
    .SYNOPSIS
        Validates module declarations and resolves their parameters from environment variables.
    .DESCRIPTION
        Each module declares a Bicep or Terraform type, a source or path, a deployment
        scope, and an optional parameters hashtable. Parameter values are process
        environment-variable names. Optional parameter descriptors may set optional = $true;
        a missing optional variable is omitted so the module default applies.
    .PARAMETER Config
        Merged alm-config.psd1 configuration.
    .OUTPUTS
        Array of module objects with resolved parameter values.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config
    )

    if (-not $Config.Contains('modules') -or $null -eq $Config.modules) {
        return @()
    }
    if ($Config.modules -is [System.Collections.IDictionary] -or
        $Config.modules -isnot [System.Collections.IEnumerable] -or
        $Config.modules -is [string]) {
        throw 'The modules setting must be an array of hashtables.'
    }

    $resolvedModules = [System.Collections.Generic.List[object]]::new()
    $moduleIndex = 0
    foreach ($module in @($Config.modules)) {
        $moduleIndex++
        if ($module -isnot [System.Collections.IDictionary]) {
            throw "Module $moduleIndex must be a hashtable."
        }

        $type = [string]$module['type']
        if ($type -notin @('bicep', 'terraform')) {
            throw "Module $moduleIndex type must be 'bicep' or 'terraform'."
        }

        $sourceKey = if ($module.Contains('source')) { 'source' } elseif ($module.Contains('path')) { 'path' } else { $null }
        if ($null -eq $sourceKey -or [string]::IsNullOrWhiteSpace([string]$module[$sourceKey])) {
            throw "Module $moduleIndex must define a non-empty source or path."
        }
        if ($module.Contains('source') -and $module.Contains('path')) {
            throw "Module $moduleIndex must define only one of source or path."
        }
        if ($sourceKey -eq 'source') {
            throw "Module $moduleIndex must use a repository path for built-in deployment; source modules are not deployable."
        }

        $scope = if ($module.Contains('scope')) { $module['scope'] } else { $null }
        if ($scope -isnot [System.Collections.IDictionary]) {
            throw "Module $moduleIndex must define a scope hashtable."
        }
        $scopeType = [string]$scope['type']
        if ($scopeType -notin @('resourceGroup', 'subscription', 'managementGroup', 'tenant')) {
            throw "Module $moduleIndex scope type must be resourceGroup, subscription, managementGroup, or tenant."
        }
        foreach ($scopeKey in @('subscriptionId', 'resourceGroup', 'managementGroupId', 'location')) {
            if ($scope.Contains($scopeKey) -and [string]::IsNullOrWhiteSpace([string]$scope[$scopeKey])) {
                throw "Module $moduleIndex scope '$scopeKey' must not be empty."
            }
        }
        if ($scopeType -eq 'resourceGroup' -and (-not $scope.Contains('resourceGroup') -or -not $scope.Contains('subscriptionId'))) {
            throw "Module $moduleIndex resourceGroup scope requires subscriptionId and resourceGroup."
        }
        if ($scopeType -in @('subscription', 'managementGroup', 'tenant') -and -not $scope.Contains('location')) {
            throw "Module $moduleIndex $scopeType scope requires location."
        }
        if ($scopeType -eq 'subscription' -and -not $scope.Contains('subscriptionId')) {
            throw "Module $moduleIndex subscription scope requires subscriptionId."
        }
        if ($scopeType -eq 'managementGroup' -and -not $scope.Contains('managementGroupId')) {
            throw "Module $moduleIndex managementGroup scope requires managementGroupId."
        }

        $resolvedScope = [ordered]@{}
        foreach ($scopeKey in $scope.Keys) {
            $resolvedScope[[string]$scopeKey] = $scope[$scopeKey]
        }
        foreach ($scopeKey in @('subscriptionId', 'resourceGroup')) {
            if (-not $scope.Contains($scopeKey)) { continue }
            $scopeDefinition = $scope[$scopeKey]
            $environmentVariableName = if ($scopeDefinition -is [System.Collections.IDictionary]) {
                [string]$scopeDefinition['env']
            } else {
                [string]$scopeDefinition
            }
            if ([string]::IsNullOrWhiteSpace($environmentVariableName)) {
                throw "Module $moduleIndex scope '$scopeKey' must name an environment variable."
            }
            $processEnvironment = [Environment]::GetEnvironmentVariables('Process')
            if (-not $processEnvironment.Contains($environmentVariableName)) {
                throw "Module $moduleIndex scope '$scopeKey' requires missing environment variable '$environmentVariableName'."
            }
            if ([string]::IsNullOrWhiteSpace([string]$processEnvironment[$environmentVariableName])) {
                throw "Module $moduleIndex scope '$scopeKey' environment variable '$environmentVariableName' must not be empty."
            }
            $resolvedScope[$scopeKey] = [string]$processEnvironment[$environmentVariableName]
        }

        $parameters = [ordered]@{}
        if ($module.Contains('parameters') -and $null -ne $module.parameters) {
            if ($module.parameters -isnot [System.Collections.IDictionary]) {
                throw "Module $moduleIndex parameters must be a hashtable."
            }
            foreach ($parameterName in $module.parameters.Keys) {
                if ([string]$parameterName -in @(
                    'alm_scope_type',
                    'alm_subscription_id',
                    'alm_resource_group',
                    'alm_location',
                    'alm_management_group_id'
                )) {
                    throw "Module $moduleIndex parameter '$parameterName' is reserved for the deployment scope."
                }
                $parameterDefinition = $module.parameters[$parameterName]
                $optional = $false
                if ($parameterDefinition -is [System.Collections.IDictionary]) {
                    $environmentVariableName = [string]$parameterDefinition['env']
                    $optional = $parameterDefinition.Contains('optional') -and [bool]$parameterDefinition['optional']
                }
                else {
                    $environmentVariableName = [string]$parameterDefinition
                }
                if ([string]::IsNullOrWhiteSpace($environmentVariableName)) {
                    throw "Module $moduleIndex parameter '$parameterName' must name an environment variable."
                }
                $processEnvironment = [Environment]::GetEnvironmentVariables('Process')
                if (-not $processEnvironment.Contains($environmentVariableName)) {
                    if ($optional) { continue }
                    throw "Module $moduleIndex parameter '$parameterName' requires missing environment variable '$environmentVariableName'."
                }
                $parameters[[string]$parameterName] = [string]$processEnvironment[$environmentVariableName]
            }
        }

        $resolvedModules.Add([pscustomobject]@{
                Type        = $type
                Source      = [string]$module[$sourceKey]
                IsPath      = ($sourceKey -eq 'path')
                ModuleIndex = $moduleIndex
                Scope       = $resolvedScope
                Parameters  = $parameters
            })
    }

    return @($resolvedModules.ToArray())
}

function Invoke-AlmInfrastructureModule {
    <#
    .SYNOPSIS
        Deploys configured infrastructure modules or captures a read-only plan.
    .DESCRIPTION
        Bicep parameter types come from the compiled ARM template. String and secureString
        values remain literal; other types must be JSON values of the declared type
        (or JSON null when nullable). Omitted parameters are left to ARM defaults.
        Plan output is captured for analysis and is not written to the pipeline log.
        Deployment errors are deliberately not echoed because CLI diagnostics can
        contain parameter values.
    .PARAMETER PlanOnly
        Captures a Bicep What-If result or Terraform plan without applying changes.
        Returned command output may contain sensitive values and must not be logged
        or written to analysis reports.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Modules,
        [Parameter(Mandatory)][string]$BaseDirectory,
        [Parameter()][switch]$PlanOnly
    )

    $positionIndex = 0
    foreach ($module in @($Modules)) {
        $positionIndex++
        $moduleIndex = if ($module.PSObject.Properties['ModuleIndex'] -and [int]$module.ModuleIndex -gt 0) { [int]$module.ModuleIndex } else { $positionIndex }
        if (-not $module.IsPath) {
            throw "Module $moduleIndex uses source '$($module.Source)'. Built-in deployment requires a repository path to a deployable Bicep template or Terraform root module."
        }
        $source = [string]$module.Source
        if ($module.Type -eq 'bicep') {
            $modulePath = Join-Path $BaseDirectory $source
            $template = if (Test-Path -LiteralPath $modulePath -PathType Leaf) {
                $modulePath
            } elseif (Test-Path -LiteralPath $modulePath -PathType Container) {
                $candidates = @(Get-ChildItem -LiteralPath $modulePath -Filter '*.bicep' -File | Where-Object BaseName -eq 'main')
                if ($candidates.Count -ne 1) { throw "Bicep module $moduleIndex must be a .bicep file or contain exactly one main.bicep file." }
                $candidates[0].FullName
            } else { $source }
            if (-not (Test-Path -LiteralPath $template -PathType Leaf)) {
                throw "Bicep module $moduleIndex template '$source' was not found in '$BaseDirectory'."
            }
            $scope = $module.Scope
            $deploymentCommand = switch ($scope.type) {
                'resourceGroup' { 'group' }
                'subscription' { 'sub' }
                'managementGroup' { 'mg' }
                'tenant' { 'tenant' }
            }
            # ARM fixes the deployment location for a name at non-resource-group scopes.
            $deploymentName = "alm4dataverse-$moduleIndex"
            if ($scope.type -ne 'resourceGroup') {
                $locationBytes = [System.Text.Encoding]::UTF8.GetBytes(([string]$scope.location).Trim().ToLowerInvariant())
                $locationHash = [System.Security.Cryptography.SHA256]::HashData($locationBytes)
                $deploymentName += '-' + [Convert]::ToHexString($locationHash).Substring(0, 16).ToLowerInvariant()
            }
            $deploymentAction = if ($PlanOnly) { 'what-if' } else { 'create' }
            $arguments = @('deployment', $deploymentCommand, $deploymentAction, '--name', $deploymentName)
            switch ($scope.type) {
                'resourceGroup' { $arguments += @('--subscription', $scope.subscriptionId, '--resource-group', $scope.resourceGroup) }
                'subscription' { $arguments += @('--subscription', $scope.subscriptionId, '--location', $scope.location) }
                'managementGroup' { $arguments += @('--management-group-id', $scope.managementGroupId, '--location', $scope.location) }
                'tenant' { $arguments += @('--location', $scope.location) }
            }
            $parameterFile = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-bicep-$([guid]::NewGuid().ToString('N')).json"
            $compiledFile = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-arm-$([guid]::NewGuid().ToString('N')).json"
            $ownsParameterFile = $false
            $ownsCompiledFile = $false
            try {
                $PSNativeCommandUseErrorActionPreference = $false
                try { $compiledText = & bicep build $template --stdout 2>$null }
                catch { throw "Bicep module $moduleIndex compilation could not be started." }
                if ($LASTEXITCODE -ne 0) { throw "Bicep module $moduleIndex compilation failed with exit code $LASTEXITCODE." }
                try {
                    $compiledJson = $compiledText -join "`n"
                    $compiled = ConvertFrom-Json -InputObject $compiledJson -AsHashtable -ErrorAction Stop
                    if ($compiled -isnot [System.Collections.IDictionary]) { throw 'Invalid template.' }
                    if (-not $compiled.Contains('parameters') -or $null -eq $compiled['parameters']) { $compiled['parameters'] = @{} }
                    if ($compiled.parameters -isnot [System.Collections.IDictionary]) { throw 'Invalid parameters.' }
                }
                catch { throw "Bicep module $moduleIndex produced an invalid ARM template." }

                $parameterTypes = [ordered]@{}
                foreach ($parameter in $module.Parameters.GetEnumerator()) {
                    $name = [string]$parameter.Key
                    $matchingNames = @($compiled.parameters.Keys | Where-Object { $_ -ieq $name })
                    if ($matchingNames.Count -ne 1) { throw "Bicep module $moduleIndex parameter '$name' is not uniquely declared in the compiled template." }
                    $definition = $compiled.parameters[$matchingNames[0]]
                    $nullable = $false
                    $visited = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                    while ($definition -is [System.Collections.IDictionary] -and $definition.Contains('$ref')) {
                        if ($definition.Contains('nullable') -and $definition['nullable'] -eq $true) { $nullable = $true }
                        $reference = [string]$definition['$ref']
                        if (-not $reference.StartsWith('#/definitions/', [StringComparison]::Ordinal) -or -not $visited.Add($reference)) {
                            throw "Bicep module $moduleIndex parameter '$name' has an unsupported type reference."
                        }
                        $definition = $compiled
                        foreach ($part in $reference.Substring(2).Split('/')) {
                            $key = $part.Replace('~1', '/').Replace('~0', '~')
                            if ($definition -isnot [System.Collections.IDictionary] -or -not $definition.Contains($key)) {
                                throw "Bicep module $moduleIndex parameter '$name' has an unresolved type reference."
                            }
                            $definition = $definition[$key]
                        }
                    }
                    if ($definition -isnot [System.Collections.IDictionary] -or -not $definition.Contains('type') -or [string]$definition['type'] -notin @('string', 'secureString', 'int', 'bool', 'array', 'object', 'secureObject')) {
                        throw "Bicep module $moduleIndex parameter '$name' has an unsupported ARM type."
                    }
                    if ($definition.Contains('nullable') -and $definition['nullable'] -eq $true) { $nullable = $true }
                    $parameterTypes[$name] = @{ Type = [string]$definition['type']; Nullable = $nullable }
                }
                foreach ($name in $compiled.parameters.Keys) {
                    if ($compiled.parameters[$name] -isnot [System.Collections.IDictionary]) {
                        throw "Bicep module $moduleIndex parameter '$name' has an invalid declaration."
                    }
                    if (-not @($module.Parameters.Keys | Where-Object { $_ -ieq $name }).Count -and
                        -not $compiled.parameters[$name].Contains('defaultValue')) {
                        throw "Bicep module $moduleIndex required parameter '$name' was not supplied."
                    }
                }

                # Create the secret-bearing file atomically with access limited to the current user.
                $options = [System.IO.FileStreamOptions]::new()
                $options.Mode = [System.IO.FileMode]::CreateNew
                $options.Access = [System.IO.FileAccess]::Write
                $options.Share = [System.IO.FileShare]::None
                if ($IsWindows) {
                    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
                    try {
                        $security = [System.Security.AccessControl.FileSecurity]::new()
                        $security.SetAccessRuleProtection($true, $false)
                        $security.SetOwner($identity.User)
                        $security.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new(
                            $identity.User, [System.Security.AccessControl.FileSystemRights]::FullControl,
                            [System.Security.AccessControl.AccessControlType]::Allow))
                        $stream = [System.IO.FileSystemAclExtensions]::Create(
                            [System.IO.FileInfo]::new($parameterFile), [System.IO.FileMode]::CreateNew,
                            [System.Security.AccessControl.FileSystemRights]::Write, [System.IO.FileShare]::None,
                            4096, [System.IO.FileOptions]::None, $security)
                    }
                    finally { $identity.Dispose() }
                }
                else {
                    $options.UnixCreateMode = [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite
                    $stream = [System.IO.FileStream]::new($parameterFile, $options)
                }
                $ownsParameterFile = $true
                $writer = $null
                try {
                    $writer = [System.Text.Json.Utf8JsonWriter]::new($stream)
                    $writer.WriteStartObject()
                    $writer.WriteString('$schema', 'https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#')
                    $writer.WriteString('contentVersion', '1.0.0')
                    $writer.WriteStartObject('parameters')
                    foreach ($parameter in $module.Parameters.GetEnumerator()) {
                        $name = [string]$parameter.Key
                        $type = $parameterTypes[$name].Type
                        $value = [string]$parameter.Value
                        $writer.WriteStartObject($name)
                        $writer.WritePropertyName('value')
                        if ($type -in @('string', 'secureString')) {
                            $writer.WriteStringValue($value)
                        }
                        else {
                            try {
                                $document = [System.Text.Json.JsonDocument]::Parse($value)
                                try {
                                    $element = $document.RootElement
                                    $valid = if ($element.ValueKind -eq [System.Text.Json.JsonValueKind]::Null) {
                                        $parameterTypes[$name].Nullable
                                    } else {
                                        switch ($type) {
                                            'int' { $number = [long]0; $element.ValueKind -eq [System.Text.Json.JsonValueKind]::Number -and $element.TryGetInt64([ref]$number) }
                                            'bool' { $element.ValueKind -in @([System.Text.Json.JsonValueKind]::True, [System.Text.Json.JsonValueKind]::False) }
                                            'array' { $element.ValueKind -eq [System.Text.Json.JsonValueKind]::Array }
                                            default { $element.ValueKind -eq [System.Text.Json.JsonValueKind]::Object }
                                        }
                                    }
                                    if (-not $valid) { throw 'Invalid type.' }
                                    $element.WriteTo($writer)
                                }
                                finally { $document.Dispose() }
                            }
                            catch { throw "Bicep module $moduleIndex parameter '$name' must be a valid JSON $type value." }
                        }
                        $writer.WriteEndObject()
                    }
                    $writer.WriteEndObject()
                    $writer.WriteEndObject()
                    $writer.Flush()
                }
                finally { if ($null -ne $writer) { $writer.Dispose() }; $stream.Dispose() }
                $compiledStream = if ($IsWindows) {
                    [System.IO.FileSystemAclExtensions]::Create(
                        [System.IO.FileInfo]::new($compiledFile), [System.IO.FileMode]::CreateNew,
                        [System.Security.AccessControl.FileSystemRights]::Write, [System.IO.FileShare]::None,
                        4096, [System.IO.FileOptions]::None, $security)
                } else {
                    [System.IO.FileStream]::new($compiledFile, $options)
                }
                $ownsCompiledFile = $true
                try {
                    $compiledBytes = [System.Text.Encoding]::UTF8.GetBytes($compiledJson)
                    $compiledStream.Write($compiledBytes, 0, $compiledBytes.Length)
                }
                finally { $compiledStream.Dispose() }
                $outputFormat = if ($PlanOnly) { 'json' } else { 'none' }
                $arguments += @('--template-file', $compiledFile, '--parameters', "@$parameterFile", '--output', $outputFormat, '--only-show-errors')
                if ($PlanOnly) {
                    $arguments += @('--result-format', 'ResourceIdOnly', '--no-pretty-print')
                    try { $commandOutput = @(& az @arguments 2>$null) }
                    catch { throw "Bicep module $moduleIndex What-If could not be started." }
                    $exitCode = $LASTEXITCODE
                    if ($exitCode -ne 0) { throw "Bicep module $moduleIndex What-If failed with exit code $exitCode." }
                    [pscustomobject]@{
                        Type       = 'bicep'
                        ModuleIndex = $moduleIndex
                        ExitCode   = $exitCode
                        Output     = $commandOutput
                    }
                }
                else {
                    try { & az @arguments 2>$null | Out-Null }
                    catch { throw "Bicep module $moduleIndex deployment could not be started." }
                    if ($LASTEXITCODE -ne 0) { throw "Bicep module $moduleIndex deployment failed with exit code $LASTEXITCODE." }
                }
            }
            finally {
                if ($ownsParameterFile -and (Test-Path -LiteralPath $parameterFile)) { Remove-Item -LiteralPath $parameterFile -Force }
                if ($ownsCompiledFile -and (Test-Path -LiteralPath $compiledFile)) { Remove-Item -LiteralPath $compiledFile -Force }
                if ($PlanOnly) { $global:LASTEXITCODE = 0 }
            }
        }
        else {
            $workingDirectory = Join-Path $BaseDirectory $source
            if (-not (Test-Path -LiteralPath $workingDirectory -PathType Container)) {
                throw "Terraform module $moduleIndex root directory '$source' was not found in '$BaseDirectory'."
            }
            Push-Location $workingDirectory
            $savedAzureVariables = @{
                ARM_SUBSCRIPTION_ID = $env:ARM_SUBSCRIPTION_ID
                ARM_RESOURCE_GROUP = $env:ARM_RESOURCE_GROUP
                ARM_LOCATION = $env:ARM_LOCATION
                ARM_MANAGEMENT_GROUP_ID = $env:ARM_MANAGEMENT_GROUP_ID
                ARM_TENANT_ID = $env:ARM_TENANT_ID
            }
            $savedTerraformVariables = @{}
            $savedTerraformDataDirectory = [Environment]::GetEnvironmentVariable('TF_DATA_DIR', 'Process')
            $temporaryTerraformDataDirectory = $null
            try {
                $env:ARM_TENANT_ID = [Environment]::GetEnvironmentVariable('AZURE_TENANT_ID', 'Process')
                $env:ARM_SUBSCRIPTION_ID = if ($module.Scope.Contains('subscriptionId')) { [string]$module.Scope.subscriptionId } else { $null }
                $terraformScopeValues = @{
                    TF_VAR_alm_scope_type = [string]$module.Scope.type
                    TF_VAR_alm_subscription_id = if ($module.Scope.Contains('subscriptionId')) { [string]$module.Scope.subscriptionId } else { '' }
                    TF_VAR_alm_resource_group = if ($module.Scope.Contains('resourceGroup')) { [string]$module.Scope.resourceGroup } else { '' }
                    TF_VAR_alm_location = if ($module.Scope.Contains('location')) { [string]$module.Scope.location } else { '' }
                    TF_VAR_alm_management_group_id = if ($module.Scope.Contains('managementGroupId')) { [string]$module.Scope.managementGroupId } else { '' }
                }
                foreach ($scopeVariable in $terraformScopeValues.GetEnumerator()) {
                    $savedTerraformVariables[$scopeVariable.Key] = [Environment]::GetEnvironmentVariable($scopeVariable.Key, 'Process')
                    [Environment]::SetEnvironmentVariable($scopeVariable.Key, $scopeVariable.Value, 'Process')
                }
                foreach ($parameter in $module.Parameters.GetEnumerator()) {
                    $variableName = "TF_VAR_$($parameter.Key)"
                    $savedTerraformVariables[$variableName] = [Environment]::GetEnvironmentVariable($variableName, 'Process')
                    [Environment]::SetEnvironmentVariable($variableName, [string]$parameter.Value, 'Process')
                }
                if ($PlanOnly) {
                    $temporaryTerraformDataDirectory = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-terraform-analysis-$([guid]::NewGuid().ToString('N'))"
                    New-Item -ItemType Directory -Path $temporaryTerraformDataDirectory -Force | Out-Null
                    [Environment]::SetEnvironmentVariable('TF_DATA_DIR', $temporaryTerraformDataDirectory, 'Process')
                    $PSNativeCommandUseErrorActionPreference = $false
                    try { & terraform init -input=false -upgrade=false -lockfile=readonly 2>$null | Out-Null }
                    catch { throw "Terraform module $moduleIndex initialization could not be started." }
                    if ($LASTEXITCODE -ne 0) { throw "Terraform module $moduleIndex initialization failed with exit code $LASTEXITCODE." }
                    try { $planOutput = @(& terraform plan -input=false -detailed-exitcode -no-color -json -lock-timeout=0s 2>$null) }
                    catch { throw "Terraform module $moduleIndex plan could not be started." }
                    $exitCode = $LASTEXITCODE
                    if ($exitCode -notin @(0, 2)) { throw "Terraform module $moduleIndex plan failed with exit code $exitCode." }
                    [pscustomobject]@{
                        Type       = 'terraform'
                        ModuleIndex = $moduleIndex
                        ExitCode   = $exitCode
                        Output     = $planOutput
                    }
                }
                else {
                    & terraform init -input=false -upgrade=false
                    if ($LASTEXITCODE -ne 0) { throw "Terraform module $moduleIndex initialization failed with exit code $LASTEXITCODE." }
                    & terraform apply -input=false -auto-approve
                    if ($LASTEXITCODE -ne 0) { throw "Terraform module $moduleIndex apply failed with exit code $LASTEXITCODE." }
                }
            }
            finally {
                foreach ($name in $savedAzureVariables.Keys) {
                    if ($null -eq $savedAzureVariables[$name]) { Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue }
                    else { Set-Item -Path "Env:$name" -Value $savedAzureVariables[$name] }
                }
                foreach ($name in $savedTerraformVariables.Keys) {
                    if ($null -eq $savedTerraformVariables[$name]) { Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue }
                    else { Set-Item -Path "Env:$name" -Value $savedTerraformVariables[$name] }
                }
                [Environment]::SetEnvironmentVariable('TF_DATA_DIR', $savedTerraformDataDirectory, 'Process')
                if ($null -ne $temporaryTerraformDataDirectory -and (Test-Path -LiteralPath $temporaryTerraformDataDirectory -PathType Container)) {
                    Remove-Item -LiteralPath $temporaryTerraformDataDirectory -Recurse -Force
                }
                Pop-Location
                if ($PlanOnly) { $global:LASTEXITCODE = 0 }
            }
        }
    }
}

function Get-AlmBuildValidationConfiguration {
    <#
    .SYNOPSIS
        Resolves BUILD validation settings for one source branch.
    .DESCRIPTION
        Branch settings override the legacy global baseline selector. A missing
        branch setting inherits that selector; an explicitly empty selector clears it.
        Validation is enabled only when the selected branch has an environment name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][AllowEmptyString()][string]$BranchName
    )

    $baselineRelease = ''
    if ($Config.Contains('buildValidation') -and $Config.buildValidation) {
        if ($Config.buildValidation -isnot [System.Collections.IDictionary]) {
            throw 'The buildValidation setting must be a hashtable.'
        }
        if ($Config.buildValidation.Contains('baselineRelease')) {
            $baselineRelease = [string]$Config.buildValidation.baselineRelease
        }
    }

    $branchNameToMatch = $BranchName.Trim()
    if ($branchNameToMatch -match '^refs/heads/(?<name>.+)$') {
        $branchNameToMatch = $Matches.name
    }

    $environmentName = ''
    if (-not [string]::IsNullOrWhiteSpace($branchNameToMatch) -and $Config.Contains('branches') -and $null -ne $Config.branches) {
        if ($Config.branches -isnot [System.Collections.IDictionary]) {
            throw 'The branches setting must be a hashtable keyed by branch name.'
        }

        $configuredBranchName = $null
        foreach ($candidateBranchName in $Config.branches.Keys) {
            if ([string]$candidateBranchName -ieq $branchNameToMatch) {
                $configuredBranchName = [string]$candidateBranchName
                break
            }
        }

        if ($configuredBranchName) {
            $branchConfiguration = $Config.branches[$configuredBranchName]
            if ($branchConfiguration -isnot [System.Collections.IDictionary]) {
                throw "Configuration for branch '$branchNameToMatch' must be a hashtable."
            }

            if ($branchConfiguration.Contains('buildValidation') -and $null -ne $branchConfiguration.buildValidation) {
                $branchBuildValidation = $branchConfiguration.buildValidation
                if ($branchBuildValidation -isnot [System.Collections.IDictionary]) {
                    throw "BUILD validation configuration for branch '$branchNameToMatch' must be a hashtable."
                }
                if ($branchBuildValidation.Contains('environmentName')) {
                    $environmentName = [string]$branchBuildValidation.environmentName
                }
                if ($branchBuildValidation.Contains('baselineRelease')) {
                    $baselineRelease = [string]$branchBuildValidation.baselineRelease
                }
            }
        }
    }

    return [pscustomobject]@{
        Enabled = -not [string]::IsNullOrWhiteSpace($environmentName)
        EnvironmentName = $environmentName.Trim()
        BaselineRelease = $baselineRelease.Trim()
    }
}

function Get-AlmNuGetCacheRoot {
    <#
    .SYNOPSIS
        Returns the cache directory for downloaded NuGet libraries.
    .DESCRIPTION
        Uses ALM4DATAVERSE_NUGET_CACHE when set, otherwise
        HOME/.alm4dataverse/tools/nuget. The tools directory is already cached by
        the pipeline actions.
    #>
    if (-not [string]::IsNullOrWhiteSpace($env:ALM4DATAVERSE_NUGET_CACHE)) {
        return $env:ALM4DATAVERSE_NUGET_CACHE
    }

    return (Join-Path (Join-Path $HOME '.alm4dataverse/tools') 'nuget')
}

function Get-AlmNuGetDependencySpec {
    <#
    .SYNOPSIS
        Validates one NuGet package identifier and exact version.
    .DESCRIPTION
        Rejects identifiers and versions that could escape the per-package cache
        directory. Floating selectors are intentionally unsupported so the
        configuration and lock file always identify the downloaded bytes.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$PackageId,
        [Parameter(Mandatory = $true)][string]$Version
    )

    $trimmedPackageId = $PackageId.Trim()
    if ($trimmedPackageId -notmatch '^[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?$') {
        throw "NuGet dependency '$PackageId' is invalid. Use a package identifier containing only letters, digits, '.', '_' and '-'."
    }

    $trimmedVersion = $Version.Trim()
    if ($trimmedVersion -notmatch '^\d+\.\d+\.\d+(?:\.\d+)?(?:-[0-9A-Za-z][0-9A-Za-z.-]*)?$') {
        throw "NuGet dependency '$trimmedPackageId' version '$Version' is invalid. Use an exact three-part version such as '2.3.260' or '1.0.0-beta.1'."
    }

    return [pscustomobject]@{
        PackageId = $trimmedPackageId
        Version = $trimmedVersion
    }
}

function Get-AlmNuGetTargetFramework {
    <#
    .SYNOPSIS
        Returns the NuGet lib target frameworks to try, in preference order.
    .DESCRIPTION
        Windows PowerShell loads .NET Framework assemblies; PowerShell 7 loads
        netstandard2.0 or a modern .NET assembly. A package must contain the same
        assembly name as its identifier in one of these folders.
    #>
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        return @('net45', 'net461')
    }

    return @('netstandard2.0', 'net6.0', 'net8.0')
}

function Get-AlmNuGetLibraryPath {
    <#
    .SYNOPSIS
        Returns the cached assembly path for a NuGet package, or $null.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$PackageId,
        [Parameter(Mandatory = $true)][string]$Version
    )

    $spec = Get-AlmNuGetDependencySpec -PackageId $PackageId -Version $Version
    $cacheRoot = Get-AlmNuGetCacheRoot
    $packageRoot = Join-Path $cacheRoot $spec.PackageId
    if (-not (Test-Path -LiteralPath $packageRoot -PathType Container)) {
        $matchingPackageRoot = Get-ChildItem -LiteralPath $cacheRoot -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -ieq $spec.PackageId } |
            Select-Object -First 1
        if ($matchingPackageRoot) {
            $packageRoot = $matchingPackageRoot.FullName
        }
    }

    $versionRoot = Join-Path $packageRoot $spec.Version
    if (-not (Test-Path -LiteralPath $versionRoot -PathType Container)) {
        $matchingVersionRoot = Get-ChildItem -LiteralPath $packageRoot -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -ieq $spec.Version } |
            Select-Object -First 1
        if ($matchingVersionRoot) {
            $versionRoot = $matchingVersionRoot.FullName
        }
    }

    foreach ($framework in Get-AlmNuGetTargetFramework) {
        $frameworkDirectory = Join-Path $versionRoot "lib/$framework"
        if (-not (Test-Path -LiteralPath $frameworkDirectory -PathType Container)) {
            continue
        }
        $matchingAssembly = Get-ChildItem -LiteralPath $frameworkDirectory -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -ieq "$($spec.PackageId).dll" } |
            Select-Object -First 1
        if ($matchingAssembly) {
            return $matchingAssembly.FullName
        }
    }

    return $null
}

function Install-AlmNuGetDependency {
    <#
    .SYNOPSIS
        Downloads and extracts one NuGet library into the shared tool cache.
    .DESCRIPTION
        Downloads the flat-container package from nuget.org, extracts only the
        package's own assembly from the first compatible lib folder, and writes it
        atomically under the cache. Returns the cached assembly path. Existing
        cache entries are reused without contacting nuget.org.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$PackageId,
        [Parameter(Mandatory = $true)][string]$Version
    )

    $spec = Get-AlmNuGetDependencySpec -PackageId $PackageId -Version $Version
    $existing = Get-AlmNuGetLibraryPath -PackageId $spec.PackageId -Version $spec.Version
    if ($existing) {
        Write-Host "Using cached NuGet library $($spec.PackageId) $($spec.Version) from $existing"
        return $existing
    }

    $cacheRoot = Join-Path (Get-AlmNuGetCacheRoot) (Join-Path $spec.PackageId $spec.Version)
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm-nuget-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null

    $lowerPackageId = $spec.PackageId.ToLowerInvariant()
    $lowerVersion = $spec.Version.ToLowerInvariant()
    $packageUrl = "https://api.nuget.org/v3-flatcontainer/$lowerPackageId/$lowerVersion/$lowerPackageId.$lowerVersion.nupkg"
    $nupkgPath = Join-Path $tempRoot "$lowerPackageId.$lowerVersion.nupkg"

    try {
        Write-Host "Downloading NuGet library $($spec.PackageId) $($spec.Version) from $packageUrl"
        try {
            Invoke-WebRequest -Uri $packageUrl -OutFile $nupkgPath -UseBasicParsing -TimeoutSec 120
        }
        catch {
            throw "Failed to download NuGet library '$($spec.PackageId)' version '$($spec.Version)' from '$packageUrl': $($_.Exception.Message)"
        }

        if (-not ('System.IO.Compression.ZipFile' -as [type])) {
            Add-Type -AssemblyName System.IO.Compression.FileSystem
        }

        $archive = [System.IO.Compression.ZipFile]::OpenRead($nupkgPath)
        try {
            $frameworks = @(Get-AlmNuGetTargetFramework)
            $selectedEntry = $null
            $selectedFramework = $null
            foreach ($framework in $frameworks) {
                $entryPath = "lib/$framework/$($spec.PackageId).dll"
                $selectedEntry = $archive.Entries | Where-Object { $_.FullName -ieq $entryPath } | Select-Object -First 1
                if ($selectedEntry) {
                    $selectedFramework = $framework
                    break
                }
            }

            if (-not $selectedEntry) {
                $availableFrameworks = @(
                    $archive.Entries | ForEach-Object {
                        if ($_.FullName -match '^lib/(?<framework>[^/]+)/') {
                            $Matches['framework']
                        }
                    } | Sort-Object -Unique
                )
                throw "NuGet package '$($spec.PackageId)' version '$($spec.Version)' does not contain '$($spec.PackageId).dll' in a supported framework ($($frameworks -join ', ')). Available lib frameworks: $($availableFrameworks -join ', ')."
            }

            $destinationDirectory = Join-Path $cacheRoot "lib/$selectedFramework"
            New-Item -ItemType Directory -Path $destinationDirectory -Force | Out-Null
            $destinationPath = Join-Path $destinationDirectory "$($spec.PackageId).dll"
            $temporaryPath = "$destinationPath.$([guid]::NewGuid().ToString('N')).tmp"

            $entryStream = $selectedEntry.Open()
            try {
                $fileStream = [System.IO.File]::Open($temporaryPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
                try {
                    $entryStream.CopyTo($fileStream)
                }
                finally {
                    $fileStream.Dispose()
                }
            }
            finally {
                $entryStream.Dispose()
            }

            try {
                Move-Item -LiteralPath $temporaryPath -Destination $destinationPath -Force
            }
            finally {
                Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
            }
            Write-Host "Installed NuGet library $($spec.PackageId) $($spec.Version) to $destinationPath"
            return $destinationPath
        }
        finally {
            $archive.Dispose()
        }
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Install-AlmConfiguredNuGetDependency {
    <#
    .SYNOPSIS
        Installs every NuGet library declared in nugetDependencies.
    .DESCRIPTION
        Values must be exact versions. An absent or empty map does nothing. A
        non-hashtable value or blank version fails installation.
    #>
    param(
        [Parameter(Mandatory = $false)]$Config
    )

    if ($null -eq $Config -or $Config -isnot [System.Collections.IDictionary] -or -not $Config.Contains('nugetDependencies')) {
        return
    }

    $dependencies = $Config['nugetDependencies']
    if ($null -eq $dependencies) {
        return
    }
    if ($dependencies -isnot [System.Collections.IDictionary]) {
        throw "nugetDependencies must be a hashtable of package identifiers and exact versions."
    }

    foreach ($packageId in ($dependencies.Keys | Sort-Object)) {
        $version = [string]$dependencies[$packageId]
        if ([string]::IsNullOrWhiteSpace($version)) {
            throw "nugetDependencies['$packageId'] must specify an exact version."
        }
        Install-AlmNuGetDependency -PackageId ([string]$packageId) -Version $version | Out-Null
    }
}

function Get-AlmNuGetDependencyVersion {
    <#
    .SYNOPSIS
        Returns the configured version of one NuGet library, or a fallback.
    #>
    param(
        [Parameter(Mandatory = $false)]$Config,
        [Parameter(Mandatory = $true)][string]$PackageId,
        [Parameter(Mandatory = $true)][string]$DefaultVersion
    )

    if ($null -ne $Config -and $Config -is [System.Collections.IDictionary] -and $Config.Contains('nugetDependencies')) {
        $dependencies = $Config['nugetDependencies']
        if ($null -ne $dependencies -and $dependencies -is [System.Collections.IDictionary] -and $dependencies.Contains($PackageId)) {
            $version = [string]$dependencies[$PackageId]
            if (-not [string]::IsNullOrWhiteSpace($version)) {
                return $version.Trim()
            }
        }
    }

    return $DefaultVersion
}

function Import-AlmLiquidLibrary {
    <#
    .SYNOPSIS
        Loads the DotLiquid assembly used to render filtered placeholders.
    .DESCRIPTION
        Reuses the already loaded assembly when present. Otherwise loads the
        configured NuGet cache entry, downloading it on demand so local hook runs
        and tests do not need a separate installation step.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Version
    )

    if ('DotLiquid.Template' -as [type]) {
        return
    }

    $assemblyPath = Get-AlmNuGetLibraryPath -PackageId 'DotLiquid' -Version $Version
    if (-not $assemblyPath) {
        $assemblyPath = Install-AlmNuGetDependency -PackageId 'DotLiquid' -Version $Version
    }

    Add-Type -Path $assemblyPath
}

function Split-AlmLiquidFilterChain {
    <#
    .SYNOPSIS
        Splits a Liquid filter chain on unquoted pipe characters.
    .DESCRIPTION
        Returns the expression part before the first pipe followed by one entry
        per filter. Quoted pipes and backslash-escaped characters stay inside
        their segment, so a filter argument can contain a literal pipe.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$FilterChain
    )

    $segments = [System.Collections.Generic.List[string]]::new()
    $segment = [System.Text.StringBuilder]::new()
    $quote = [char]0
    for ($index = 0; $index -lt $FilterChain.Length; $index++) {
        $character = $FilterChain[$index]
        if ($quote -ne [char]0) {
            [void]$segment.Append($character)
            if ($character -eq '\' -and $index + 1 -lt $FilterChain.Length) {
                $index++
                [void]$segment.Append($FilterChain[$index])
                continue
            }
            if ($character -eq $quote) {
                $quote = [char]0
            }
            continue
        }

        if ($character -eq "'" -or $character -eq '"') {
            $quote = $character
            [void]$segment.Append($character)
            continue
        }
        if ($character -eq '|') {
            $segments.Add($segment.ToString())
            [void]$segment.Clear()
            continue
        }

        [void]$segment.Append($character)
    }

    $segments.Add($segment.ToString())
    return $segments
}

function Resolve-AlmLiquidFilterExpression {
    <#
    .SYNOPSIS
        Renders one filtered placeholder with DotLiquid.
    .DESCRIPTION
        The main variable and only the environment variables referenced as
        env.NAME or env['NAME'] in the filter chain are added to the Liquid
        context, so a filter expression cannot enumerate the process environment.
        Values are Liquid data; text inside them is never parsed as another
        placeholder or template. A missing or malformed filter name is rejected
        instead of silently rendering the unfiltered value.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$MainVariableName,
        [Parameter(Mandatory = $true)][string]$FilterChain,
        [Parameter(Mandatory = $false)]$EnvironmentValue,
        [Parameter(Mandatory = $true)][string]$OriginalContent,
        [Parameter(Mandatory = $true)][string]$SettingMapName,
        [Parameter(Mandatory = $true)][string]$SettingName,
        [Parameter(Mandatory = $true)][string]$LiquidVersion
    )

    $filterSegments = @(Split-AlmLiquidFilterChain -FilterChain $FilterChain)
    $filterNames = [System.Collections.Generic.List[string]]::new()
    for ($segmentIndex = 1; $segmentIndex -lt $filterSegments.Count; $segmentIndex++) {
        if ($filterSegments[$segmentIndex] -notmatch '^\s*(?<name>[A-Za-z_][A-Za-z0-9_]*)\b') {
            throw "Liquid placeholder '$($OriginalContent.Trim())' for setting '$SettingName' in '$SettingMapName' has an invalid filter chain. Each filter must start with a filter name after '|'."
        }
        $filterNames.Add($Matches['name'])
    }

    if ($null -eq $EnvironmentValue -and -not $filterNames.Contains('default')) {
        throw "Environment variable '$MainVariableName' required by setting '$SettingName' in '$SettingMapName' is missing. Add a default filter to make it optional."
    }

    $environment = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
    if ($null -ne $EnvironmentValue) {
        $environment[$MainVariableName] = $EnvironmentValue
    }

    $environmentVariablePattern = '\benv(?:\.(?<dot>[A-Za-z_][A-Za-z0-9_]*)|\[\s*(?<quote>[''"])(?<bracket>[A-Za-z_][A-Za-z0-9_]*)\k<quote>\s*\])'
    foreach ($match in [regex]::Matches($FilterChain, $environmentVariablePattern)) {
        $name = if ($match.Groups['dot'].Success) { $match.Groups['dot'].Value } else { $match.Groups['bracket'].Value }
        if (-not $environment.ContainsKey($name)) {
            $referencedValue = [Environment]::GetEnvironmentVariable($name)
            if ($null -ne $referencedValue) {
                $environment[$name] = $referencedValue
            }
        }
    }

    Import-AlmLiquidLibrary -Version $LiquidVersion

    foreach ($filterName in $filterNames) {
        $methodName = ($filterName -split '_' | ForEach-Object {
                if ($_.Length -gt 0) {
                    $_.Substring(0, 1).ToUpperInvariant() + $_.Substring(1)
                }
            }) -join ''
        $filterMethod = [DotLiquid.StandardFilters].GetMethods() | Where-Object { $_.Name -ceq $methodName } | Select-Object -First 1
        if (-not $filterMethod) {
            throw "Liquid placeholder '$($OriginalContent.Trim())' for setting '$SettingName' in '$SettingMapName' uses unsupported filter '$filterName'. Use a standard DotLiquid filter such as url_encode, upcase, replace, append or default."
        }
    }

    $expression = "{{ env.$MainVariableName $FilterChain }}"
    try {
        $template = [DotLiquid.Template]::Parse($expression)
        $root = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
        $root['env'] = [DotLiquid.Hash]::FromDictionary($environment)
        $renderParameters = [DotLiquid.RenderParameters]::new([System.Globalization.CultureInfo]::InvariantCulture)
        $renderParameters.LocalVariables = [DotLiquid.Hash]::FromDictionary($root)
        $renderParameters.RethrowErrors = $true
        return $template.Render($renderParameters)
    }
    catch {
        throw "Liquid placeholder '$($OriginalContent.Trim())' for setting '$SettingName' in '$SettingMapName' is invalid: $($_.Exception.Message)"
    }
}

function Resolve-AlmEnvironmentPlaceholder {
    <#
    .SYNOPSIS
        Expands simple and filtered environment placeholders in one string.
    .DESCRIPTION
        Scans balanced $(...) tokens so quoted filter arguments can contain
        parentheses and nested $(...) tokens. $(NAME) keeps the original strict
        behavior: the variable must exist and its value is inserted unchanged.
        $(NAME | filters) renders env.NAME through DotLiquid; a missing variable
        is allowed only when the filter chain contains default. Nested $(...)
        tokens inside the filter chain are expanded before rendering. Content
        that is not a placeholder is left literal.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory = $true)][string]$SettingMapName,
        [Parameter(Mandatory = $true)][string]$SettingName,
        [Parameter(Mandatory = $true)][string]$LiquidVersion
    )

    $builder = [System.Text.StringBuilder]::new()
    $index = 0
    while ($index -lt $Value.Length) {
        $tokenStart = $Value.IndexOf('$(', $index, [System.StringComparison]::Ordinal)
        if ($tokenStart -lt 0) {
            [void]$builder.Append($Value, $index, $Value.Length - $index)
            break
        }

        [void]$builder.Append($Value, $index, $tokenStart - $index)
        $contentStart = $tokenStart + 2
        $quote = [char]0
        $parenthesisDepth = 0
        $closeIndex = -1

        for ($characterIndex = $contentStart; $characterIndex -lt $Value.Length; $characterIndex++) {
            $character = $Value[$characterIndex]
            if ($quote -ne [char]0) {
                if ($character -eq '\') {
                    $characterIndex++
                    continue
                }
                if ($character -eq $quote) {
                    $quote = [char]0
                }
                continue
            }

            if ($character -eq "'" -or $character -eq '"') {
                $quote = $character
                continue
            }
            if ($character -eq '(') {
                $parenthesisDepth++
                continue
            }
            if ($character -eq ')') {
                if ($parenthesisDepth -eq 0) {
                    $closeIndex = $characterIndex
                    break
                }
                $parenthesisDepth--
            }
        }

        if ($closeIndex -lt 0) {
            [void]$builder.Append($Value, $tokenStart, $Value.Length - $tokenStart)
            break
        }

        $content = $Value.Substring($contentStart, $closeIndex - $contentStart)
        $placeholderMatch = [regex]::Match($content, '^\s*(?<name>[A-Za-z_][A-Za-z0-9_]*)\s*(?<filter>\|.*)?$', [System.Text.RegularExpressions.RegexOptions]::Singleline)
        if (-not $placeholderMatch.Success) {
            # Preserve behavior for text that only resembles a placeholder and
            # still allow a nested valid token inside it to resolve.
            [void]$builder.Append('$(')
            $index = $contentStart
            continue
        }

        $name = $placeholderMatch.Groups['name'].Value
        $environmentValue = [Environment]::GetEnvironmentVariable($name)
        if (-not $placeholderMatch.Groups['filter'].Success) {
            if ($null -eq $environmentValue) {
                throw "Environment variable '$name' required by setting '$SettingName' in '$SettingMapName' is missing."
            }
            [void]$builder.Append($environmentValue)
        }
        else {
            $filterChain = $placeholderMatch.Groups['filter'].Value
            $resolvedFilterChain = Resolve-AlmEnvironmentPlaceholder -Value $filterChain -SettingMapName $SettingMapName -SettingName $SettingName -LiquidVersion $LiquidVersion
            [void]$builder.Append((Resolve-AlmLiquidFilterExpression `
                        -MainVariableName $name `
                        -FilterChain $resolvedFilterChain `
                        -EnvironmentValue $environmentValue `
                        -OriginalContent $content `
                        -SettingMapName $SettingMapName `
                        -SettingName $SettingName `
                        -LiquidVersion $LiquidVersion))
        }

        $index = $closeIndex + 1
    }

    return $builder.ToString()
}

function Resolve-ConfiguredSettingValue {
    <#
    .SYNOPSIS
        Expands environment-variable placeholders in one configured setting value.
    .DESCRIPTION
        Supports strings, arrays and nested dictionaries. $(NAME) keeps the
        original strict behavior. $(NAME | filter) renders Liquid filters such as
        url_encode or default; nested $(...) tokens and env.NAME references can
        supply filter arguments. Missing variables throw with the setting map/name;
        empty variables are intentionally preserved.
    .PARAMETER LiquidVersion
        DotLiquid version used for filtered placeholders. Defaults to the bundled
        configuration version; callers with a merged configuration should resolve
        it with Get-AlmNuGetDependencyVersion.
    #>
    param(
        $Value,
        [Parameter(Mandatory = $true)][string]$SettingMapName,
        [Parameter(Mandatory = $true)][string]$SettingName,
        [Parameter(Mandatory = $false)][string]$LiquidVersion = '2.3.260'
    )

    if ($Value -is [string]) {
        return Resolve-AlmEnvironmentPlaceholder -Value $Value -SettingMapName $SettingMapName -SettingName $SettingName -LiquidVersion $LiquidVersion
    }

    if ($Value -is [System.Collections.IDictionary]) {
        $resolved = [ordered]@{}
        foreach ($key in $Value.Keys) {
            $resolved[$key] = Resolve-ConfiguredSettingValue -Value $Value[$key] -SettingMapName $SettingMapName -SettingName "$SettingName.$key" -LiquidVersion $LiquidVersion
        }
        return $resolved
    }

    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        return @($Value | ForEach-Object {
                Resolve-ConfiguredSettingValue -Value $_ -SettingMapName $SettingMapName -SettingName $SettingName -LiquidVersion $LiquidVersion
            })
    }

    return $Value
}

function Resolve-ConfiguredSettingMap {
    <#
    .SYNOPSIS
        Resolves one configured setting map into a PowerShell object.
    .DESCRIPTION
        Scriptblock values receive the deployment context and must emit one value.
        String values may contain $(ENV_VAR) placeholders or $(ENV_VAR | filter)
        Liquid filters. The simple token is replaced with the process environment
        value; a missing environment variable is an error, while an explicitly
        empty value is valid. The filtered form uses the DotLiquid version from
        Context.Config.nugetDependencies, or the bundled default when no
        configuration is supplied.
        Imported PSD1 scriptblocks are unwrapped once before their body is evaluated.
        Invalid maps or scriptblock output stop deployment.
    .PARAMETER Settings
        Hashtable mapping setting names to static values or scriptblocks.
    .PARAMETER SettingMapName
        Configuration key used to identify scriptblock failures.
    .PARAMETER Context
        Deployment context supplied as the scriptblock's positional argument.
        Its Config entry supplies the configured DotLiquid version.
    #>
    param(
        $Settings,
        [Parameter(Mandatory = $true)]
        [string]$SettingMapName,
        [Parameter(Mandatory = $true)]
        [hashtable]$Context
    )

    if ($null -eq $Settings) {
        return
    }
    if ($Settings -isnot [hashtable]) {
        $settingType = $Settings.GetType().FullName
        throw "Setting map '$SettingMapName' must be a hashtable; received '$settingType'."
    }
    if ($Settings.Count -eq 0) {
        return
    }

    $resolvedSettings = [ordered]@{}
    $liquidVersion = '2.3.260'
    if ($Context.ContainsKey('Config')) {
        $liquidVersion = Get-AlmNuGetDependencyVersion -Config $Context['Config'] -PackageId 'DotLiquid' -DefaultVersion $liquidVersion
    }

    foreach ($settingName in $Settings.Keys) {
        $value = $Settings[$settingName]
        if ($value -is [scriptblock]) {
            $output = @(& $value $Context)
            if ($output.Count -eq 1 -and $output[0] -is [scriptblock]) {
                $output = @(& $output[0] $Context)
            }
            if ($output.Count -ne 1) {
                throw "Scriptblock for setting '$settingName' in '$SettingMapName' must emit exactly one value; emitted $($output.Count)."
            }
            $value = $output[0]
        }

        $resolvedSettings[$settingName] = Resolve-ConfiguredSettingValue `
            -Value $value `
            -SettingMapName $SettingMapName `
            -SettingName ([string]$settingName) `
            -LiquidVersion $liquidVersion
    }

    return [PSCustomObject]$resolvedSettings
}

function Invoke-ConfiguredOrganizationSettingMap {
    <#
    .SYNOPSIS
        Resolves and applies one configured organization-settings map.
    .DESCRIPTION
        OrgDbOrgSettings maps use the dedicated cmdlet parameter; all other maps
        update organization-table columns. Cmdlet errors stop deployment without
        rolling back any earlier setting updates.
    .PARAMETER Settings
        Hashtable mapping organization setting names to static values or scriptblocks.
    .PARAMETER SettingMapName
        Configuration key identifying this map and any resolution errors.
    .PARAMETER Context
        Deployment context supplied to configured scriptblocks.
    .PARAMETER OrgDbOrgSettings
        Applies the map as OrgDbOrgSettings rather than organization-table columns.
    #>
    param(
        $Settings,
        [Parameter(Mandatory = $true)]
        [string]$SettingMapName,
        [Parameter(Mandatory = $true)]
        [hashtable]$Context,
        [switch]$OrgDbOrgSettings
    )

    $inputObject = Resolve-ConfiguredSettingMap -Settings $Settings -SettingMapName $SettingMapName -Context $Context
    if ($null -eq $inputObject) {
        return
    }

    if ($OrgDbOrgSettings) {
        Set-DataverseOrganizationSettings -OrgDbOrgSettings -Verbose -Confirm:$false -InputObject $inputObject
    }
    else {
        # The cmdlet resolves organization attributes by case-sensitive logical name.
        $logicalSettings = [ordered]@{}
        foreach ($setting in $inputObject.PSObject.Properties) {
            $logicalSettings[$setting.Name.ToLowerInvariant()] = $setting.Value
        }
        $logicalInputObject = [PSCustomObject]$logicalSettings
        Set-DataverseOrganizationSettings -Verbose -Confirm:$false -InputObject $logicalInputObject
    }
}

function Get-DefaultAzureCredentialAccessToken {
    <#
    .SYNOPSIS
        Gets an access token through the Dataverse module's DefaultAzureCredential.
    .DESCRIPTION
        Loads the Azure.Identity dependencies shipped with the Dataverse PowerShell
        module when it is available, falling back to Az.Accounts for
        Dataverse-independent operations. This uses the same default credential chain
        as Get-DataverseConnection and supports workload identity federation as well
        as other configured Azure identities. The scope selects the target API; tokens
        are not written to logs.
    .PARAMETER Scope
        OAuth scope such as https://api.powerplatform.com/.default. Empty uses the
        configured cloud's Power Platform API scope.
    #>
    param(
        [Parameter(Mandatory = $false)]
        [string]$Scope
    )

    if ($null -eq ('Azure.Identity.DefaultAzureCredential' -as [type])) {
        $assemblyDirectory = $null
        # When the Dataverse module is loaded, use its Azure.Identity assemblies so they
        # match the Microsoft.Identity.Client version loaded alongside it. Az.Accounts is
        # used only as the Dataverse-independent fallback.
        $dataverseCommand = Get-Command -Name 'Get-DataverseConnection' -ErrorAction SilentlyContinue
        if ($null -ne $dataverseCommand) {
            $candidateDirectory = Split-Path -Parent $dataverseCommand.ImplementingType.Assembly.Location
            if ((Test-Path -LiteralPath (Join-Path $candidateDirectory 'Azure.Identity.dll') -PathType Leaf) -and
                (Test-Path -LiteralPath (Join-Path $candidateDirectory 'Azure.Core.dll') -PathType Leaf)) {
                $assemblyDirectory = $candidateDirectory
            }
        }
        if ($null -eq $assemblyDirectory) {
            $azAccountModules = @(
                @(Get-Module -Name 'Az.Accounts') + @(Get-Module -Name 'Az.Accounts' -ListAvailable) |
                    Where-Object { $null -ne $_ } |
                    Sort-Object Version -Descending
            )
            foreach ($azAccountModule in $azAccountModules) {
                $moduleBase = if ($azAccountModule.PSObject.Properties['ModuleBase']) { [string]$azAccountModule.ModuleBase } else { '' }
                if ([string]::IsNullOrWhiteSpace($moduleBase)) { continue }
                $identityFile = Get-ChildItem -LiteralPath $moduleBase -Filter 'Azure.Identity.dll' -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($null -ne $identityFile -and (Test-Path -LiteralPath (Join-Path $identityFile.DirectoryName 'Azure.Core.dll') -PathType Leaf)) {
                    $assemblyDirectory = $identityFile.DirectoryName
                    break
                }
            }
        }
        if ($null -eq $assemblyDirectory) {
            throw 'Azure.Identity dependencies were not found. Install Az.Accounts (included in the shared defaults) or Rnwood.Dataverse.Data.PowerShell, then retry.'
        }
        if ($null -eq ('Azure.Core.TokenRequestContext' -as [type])) {
            Add-Type -Path (Join-Path $assemblyDirectory 'Azure.Core.dll') -ErrorAction Stop
        }
        Add-Type -Path (Join-Path $assemblyDirectory 'Azure.Identity.dll') -ErrorAction Stop
    }

    $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
    if ([string]::IsNullOrWhiteSpace($Scope)) {
        $Scope = $cloud.PowerPlatformApiScope
    }

    # Azure.Identity reads the authority host when the credential is created.
    # The pipeline scripts set this from the configured cloud before connecting.
    $env:AZURE_AUTHORITY_HOST = $cloud.AuthorityHostWithSlash

    $credential = [Azure.Identity.DefaultAzureCredential]::new()
    try {
        $context = [Azure.Core.TokenRequestContext]::new([string[]]@($Scope))
        $token = $credential.GetToken($context, [System.Threading.CancellationToken]::None)
        if ([string]::IsNullOrWhiteSpace([string]$token.Token)) {
            throw "DefaultAzureCredential returned no access token for scope '$Scope'."
        }

        # Log the non-secret caller identity. The default chain can fall back to a
        # developer credential; the app ID makes that distinction visible in CI logs.
        try {
            $tokenPayload = ([string]$token.Token).Split('.')[1].Replace('-', '+').Replace('_', '/')
            switch ($tokenPayload.Length % 4) {
                2 { $tokenPayload += '==' }
                3 { $tokenPayload += '=' }
            }
            $tokenClaims = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($tokenPayload)) | ConvertFrom-Json
            # GitHub masks the raw app ID when it matches an environment secret.
            # Log comparisons instead so the caller remains diagnosable in CI logs.
            $callerIsDeploymentApp = [string]$tokenClaims.appid -eq $env:AZURE_CLIENT_ID
            $callerIsAzureCli = [string]$tokenClaims.appid -eq '04b07795-8ddb-461a-bbee-02f9e1bf7b46'
            $callerIsAzurePowerShell = [string]$tokenClaims.appid -eq '1950a258-227b-4e31-a9cf-717495945fc2'
            Write-Host "API token caller: deployment app=$callerIsDeploymentApp; Azure CLI=$callerIsAzureCli; Azure PowerShell=$callerIsAzurePowerShell; audience='$($tokenClaims.aud)'."
        }
        catch {
            Write-Verbose "Unable to read API token claims: $($_.Exception.Message)"
        }

        return [string]$token.Token
    }
    finally {
        # Azure.Identity versions differ in whether DefaultAzureCredential exposes
        # IDisposable; call Dispose only when the loaded type implements it.
        $disposableCredential = $credential -as [System.IDisposable]
        if ($null -ne $disposableCredential) {
            $disposableCredential.Dispose()
        }
    }
}

function Get-ConfiguredIdentityAccessToken {
    <#
    .SYNOPSIS
        Gets a bearer token for the configured pipeline identity.
    .DESCRIPTION
        Uses AZURE_CLIENT_SECRET when configured; otherwise uses the Dataverse
        module's DefaultAzureCredential chain, including workload identity federation.
        The scope selects the target API; tokens are not written to logs.
    .PARAMETER Scope
        OAuth scope for the target API.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$Scope
    )

    $clientId = [System.Environment]::GetEnvironmentVariable('AZURE_CLIENT_ID')
    $tenantId = [System.Environment]::GetEnvironmentVariable('AZURE_TENANT_ID')
    $clientSecret = [System.Environment]::GetEnvironmentVariable('AZURE_CLIENT_SECRET')

    if (-not [string]::IsNullOrWhiteSpace($clientSecret)) {
        if ([string]::IsNullOrWhiteSpace($clientId) -or [string]::IsNullOrWhiteSpace($tenantId)) {
            throw 'AZURE_CLIENT_ID and AZURE_TENANT_ID are required when AZURE_CLIENT_SECRET is set.'
        }

        $tenant = [System.Uri]::EscapeDataString($tenantId)
        $authorityHost = if ($null -ne $script:AlmCloudConfiguration) {
            $script:AlmCloudConfiguration.AuthorityHost
        }
        elseif (-not [string]::IsNullOrWhiteSpace($env:AZURE_AUTHORITY_HOST)) {
            $env:AZURE_AUTHORITY_HOST.TrimEnd('/')
        }
        else {
            (Get-AlmCloudConfiguration).AuthorityHost
        }
        $tokenResponse = Invoke-AlmRestMethod `
            -Uri "$authorityHost/$tenant/oauth2/v2.0/token" `
            -Method Post `
            -ContentType 'application/x-www-form-urlencoded' `
            -Body @{
                client_id     = $clientId
                client_secret = $clientSecret
                grant_type    = 'client_credentials'
                scope         = $Scope
            } `
            -TimeoutSec 30 `
            -MaximumAttempts 3
    }
    else {
        return Get-DefaultAzureCredentialAccessToken -Scope $Scope
    }

    if ([string]::IsNullOrWhiteSpace([string]$tokenResponse.access_token)) {
        throw "The identity provider returned no access token for scope '$Scope'."
    }

    return [string]$tokenResponse.access_token
}

function Get-PowerPlatformApiAccessToken {
    <#
    .SYNOPSIS
        Gets a Power Platform API bearer token for the active pipeline identity.
    .DESCRIPTION
        Uses the configured service-principal secret when available; otherwise uses
        the Dataverse module's DefaultAzureCredential chain, including workload
        identity federation. Tokens are requested for the Power Platform API and
        are not written to logs.
    #>
    param()

    $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
    return Get-ConfiguredIdentityAccessToken -Scope $cloud.PowerPlatformApiScope
}

function Get-BapApiAccessToken {
    <#
    .SYNOPSIS
        Gets a Power Platform admin API bearer token for the active pipeline identity.
    .DESCRIPTION
        The admin API is used to resolve an environment ID when the tenant-scoped
        Power Platform environment list rejects a service principal. Uses the same
        identity selection as Get-PowerPlatformApiAccessToken.
    #>
    param()

    $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
    return Get-ConfiguredIdentityAccessToken -Scope $cloud.BapApiScope
}

function Resolve-PowerPlatformEnvironmentIdFromBap {
    <#
    .SYNOPSIS
        Resolves a Power Platform environment ID from the admin API.
    .DESCRIPTION
        Lists tenant environments and matches linkedEnvironmentMetadata.resourceId
        to the Dataverse organization ID, or the linked instance URL to the
        Dataverse URL. Exactly one environment must match.
    .PARAMETER OrganizationId
        Dataverse organization ID returned by WhoAmI.
    .PARAMETER AccessToken
        Bearer token for the Power Platform admin API.
    .PARAMETER DataverseUrl
        Optional Dataverse environment URL used as a secondary match.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$OrganizationId,
        [Parameter(Mandatory = $true)]
        [string]$AccessToken,
        [Parameter(Mandatory = $false)]
        [string]$DataverseUrl
    )

    $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
    $uri = "$($cloud.BapApiUrl)/providers/Microsoft.BusinessAppPlatform/scopes/admin/environments?api-version=2020-10-01"
    $response = Invoke-AlmRestMethod -Uri $uri -Method Get -Headers @{
        Authorization = "Bearer $AccessToken"
    } -TimeoutSec 30

    if ($null -eq $response -or $null -eq $response.value) {
        throw "The Power Platform admin API returned no environment list for Dataverse organization '$OrganizationId'."
    }

    $dataverseHost = $null
    if (-not [string]::IsNullOrWhiteSpace($DataverseUrl)) {
        $dataverseHost = ([uri]$DataverseUrl).Host
    }

    $matchingEnvironments = @($response.value | Where-Object {
            $linkedEnvironment = $_.properties.linkedEnvironmentMetadata
            if ($null -eq $linkedEnvironment) {
                return $false
            }
            if ([string]$linkedEnvironment.resourceId -ieq $OrganizationId) {
                return $true
            }
            if ($null -ne $dataverseHost -and -not [string]::IsNullOrWhiteSpace([string]$linkedEnvironment.instanceUrl)) {
                try {
                    return ([uri]$linkedEnvironment.instanceUrl).Host -ieq $dataverseHost
                }
                catch {
                    return $false
                }
            }
            return $false
        })

    if ($matchingEnvironments.Count -ne 1 -or [string]::IsNullOrWhiteSpace([string]$matchingEnvironments[0].name)) {
        throw "Expected one Power Platform environment for Dataverse organization '$OrganizationId' in the admin API; found $($matchingEnvironments.Count)."
    }

    return [string]$matchingEnvironments[0].name
}

function Resolve-PowerPlatformEnvironmentId {
    <#
    .SYNOPSIS
        Resolves the Power Platform environment ID for a Dataverse organization.
    .DESCRIPTION
        Queries the Power Platform environment list by Dataverse organization ID.
        Some tenants reject a service principal from the tenant environment-list
        endpoint even when it can update environment settings, so a failed request
        falls back to the Power Platform admin API list matched by Dataverse
        organization ID or instance URL.
    .PARAMETER OrganizationId
        Organization ID returned by Dataverse WhoAmI.
    .PARAMETER AccessToken
        Bearer token for the Power Platform API.
    .PARAMETER DataverseUrl
        Optional Dataverse environment URL used to match the admin API environment.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$OrganizationId,
        [Parameter(Mandatory = $true)]
        [string]$AccessToken,
        [Parameter(Mandatory = $false)]
        [string]$DataverseUrl = $env:DATAVERSE_URL
    )

    $powerPlatformError = $null
    try {
        $encodedFilter = [System.Uri]::EscapeDataString("dataverseId eq '$OrganizationId'")
        $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
        $uri = "$($cloud.PowerPlatformApiUrl)/environmentmanagement/environments?%24filter=$encodedFilter&%24select=id,dataverseId&%24top=2&api-version=2024-10-01"
        $response = Invoke-AlmRestMethod -Uri $uri -Method Get -Headers @{
            Authorization = "Bearer $AccessToken"
        } -TimeoutSec 30

        if ($null -eq $response -or $null -eq $response.value) {
            throw "The Power Platform API returned no environment list for Dataverse organization '$OrganizationId'."
        }

        $matchingEnvironments = @($response.value | Where-Object { $_.dataverseId -eq $OrganizationId })
        if ($matchingEnvironments.Count -eq 1 -and -not [string]::IsNullOrWhiteSpace([string]$matchingEnvironments[0].id)) {
            return [string]$matchingEnvironments[0].id
        }
        throw "Expected one Power Platform environment for Dataverse organization '$OrganizationId'; found $($matchingEnvironments.Count)."
    }
    catch {
        $powerPlatformError = $_.Exception.Message
        Write-Verbose "Power Platform environment list failed: $powerPlatformError. Trying the Power Platform admin API."
    }

    try {
        $adminToken = Get-BapApiAccessToken
        return Resolve-PowerPlatformEnvironmentIdFromBap -OrganizationId $OrganizationId -AccessToken $adminToken -DataverseUrl $DataverseUrl
    }
    catch {
        throw "Unable to resolve a Power Platform environment for Dataverse organization '$OrganizationId'. Power Platform API: $powerPlatformError. Admin API: $($_.Exception.Message)"
    }
}

function Invoke-PowerPlatformSettingMap {
    <#
    .SYNOPSIS
        Resolves and patches one Power Platform environment-settings map.
    .DESCRIPTION
        Resolves the target environment ID from the connected Dataverse organization
        once and reuses it across deployment phases. Acquires a fresh API token for
        each patch. API, authentication, and setting errors stop deployment.
    .PARAMETER Settings
        Hashtable mapping Power Platform setting names to values or scriptblocks.
    .PARAMETER Context
        Deployment context supplied to configured scriptblocks.
    .PARAMETER SettingMapName
        Configuration key used to identify scriptblock failures.
    .PARAMETER EnvironmentContext
        Mutable hashtable used to cache the resolved environment ID across phases.
    #>
    param(
        $Settings,
        [Parameter(Mandatory = $true)]
        [string]$SettingMapName,
        [Parameter(Mandatory = $true)]
        [hashtable]$Context,
        [Parameter(Mandatory = $true)]
        [hashtable]$EnvironmentContext
    )

    if ($null -eq $Settings) {
        return
    }
    if ($Settings -isnot [hashtable]) {
        $settingType = $Settings.GetType().FullName
        throw "Setting map '$SettingMapName' must be a hashtable; received '$settingType'."
    }
    if ($Settings.Count -eq 0) {
        return
    }

    $accessToken = Get-PowerPlatformApiAccessToken
    if (-not $EnvironmentContext.ContainsKey('EnvironmentId')) {
        $whoAmI = Get-DataverseWhoAmI
        $organizationId = [string]$whoAmI.OrganizationId
        if ([string]::IsNullOrWhiteSpace($organizationId)) {
            throw 'Dataverse WhoAmI returned no organization ID; cannot resolve the Power Platform environment.'
        }
        $EnvironmentContext.EnvironmentId = Resolve-PowerPlatformEnvironmentId -OrganizationId $organizationId -AccessToken $accessToken -DataverseUrl $env:DATAVERSE_URL
    }

    $scriptContext = @{}
    foreach ($key in $Context.Keys) {
        $scriptContext[$key] = $Context[$key]
    }
    $scriptContext.EnvironmentId = $EnvironmentContext.EnvironmentId
    $inputObject = Resolve-ConfiguredSettingMap -Settings $Settings -SettingMapName $SettingMapName -Context $scriptContext
    if ($null -eq $inputObject) {
        return
    }

    $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
    $uri = "$($cloud.PowerPlatformApiUrl)/environmentmanagement/environments/$($EnvironmentContext.EnvironmentId)/settings?api-version=2024-10-01"
    $body = $inputObject | ConvertTo-Json -Depth 10 -Compress
    $null = Invoke-AlmRestMethod -Uri $uri -Method Patch -Headers @{
        Authorization = "Bearer $accessToken"
    } -ContentType 'application/json' -Body $body -TimeoutSec 30
}

function Assert-CodeAppPathHasNoReparsePoint {
    <#
    .SYNOPSIS
        Rejects reparse points between a repository root and a code app path.
    .DESCRIPTION
        Checks every existing path component instead of only the final directory.
        This prevents an intermediate junction or symbolic link from redirecting
        BUILD or DEPLOY outside the configured repository tree.
    .PARAMETER BaseDirectory
        Trusted repository or code app root.
    .PARAMETER Path
        Existing path that must remain on ordinary filesystem directories.
    .PARAMETER PathLabel
        Human-readable path description used in validation errors.
    .OUTPUTS
        The normalized path when no reparse point is found.
    #>
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$BaseDirectory,
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter()][string]$PathLabel = 'Code app path'
    )

    $basePath = [System.IO.Path]::GetFullPath($BaseDirectory)
    $targetPath = [System.IO.Path]::GetFullPath($Path)
    $basePrefix = $basePath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) +
        [System.IO.Path]::DirectorySeparatorChar
    if (-not $targetPath.StartsWith($basePrefix, [System.StringComparison]::OrdinalIgnoreCase) -and
        -not $targetPath.Equals($basePath, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "$PathLabel '$Path' must stay within '$BaseDirectory'."
    }

    $baseItem = Get-Item -LiteralPath $basePath -Force -ErrorAction Stop
    if (($baseItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "$PathLabel '$Path' uses a linked or reparse base directory '$basePath'."
    }

    $relativePath = [System.IO.Path]::GetRelativePath($basePath, $targetPath)
    $currentPath = $basePath
    foreach ($component in ($relativePath -split '[/\\]' | Where-Object { $_ -and $_ -ne '.' })) {
        $currentPath = Join-Path $currentPath $component
        if (Test-Path -LiteralPath $currentPath) {
            $item = Get-Item -LiteralPath $currentPath -Force -ErrorAction Stop
            if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "$PathLabel '$Path' contains a linked or reparse path component '$currentPath'."
            }
        }
    }

    return $targetPath
}

function Get-CodeAppBuildRoot {
    <#
    .SYNOPSIS
        Resolves and validates a code app build output directory.
    .DESCRIPTION
        Enforces lexical containment and rejects reparse points before BUILD
        invokes npm or before runtime files are enumerated and packaged. Use
        -AllowMissing during the pre-build check when the build tool is expected
        to create the output directory.
    .PARAMETER CodeAppPath
        Code app project directory.
    .PARAMETER BuildPath
        Relative build output path from the project directory.
    .PARAMETER AllowMissing
        Allows the output directory to be absent while still validating its
        lexical location and all existing path components.
    #>
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CodeAppPath,
        [Parameter(Mandatory = $true)]
        [string]$BuildPath,
        [switch]$AllowMissing
    )

    $codeAppRoot = [System.IO.Path]::GetFullPath($CodeAppPath)
    if ([System.IO.Path]::IsPathRooted($BuildPath) -or $BuildPath -split '[/\\]' -contains '..') {
        throw "Code app buildPath '$BuildPath' must stay within its project directory."
    }
    $buildRoot = [System.IO.Path]::GetFullPath((Join-Path $codeAppRoot $BuildPath))
    $codeAppPrefix = $codeAppRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) +
        [System.IO.Path]::DirectorySeparatorChar
    if (-not $buildRoot.StartsWith($codeAppPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Code app buildPath '$BuildPath' does not resolve to a directory inside the project."
    }
    $validatedBuildRoot = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $codeAppRoot -Path $buildRoot
    if (-not (Test-Path -LiteralPath $buildRoot)) {
        if ($AllowMissing) {
            return $validatedBuildRoot
        }
        throw "Code app buildPath '$BuildPath' does not resolve to a directory inside the project."
    }
    if (-not (Test-Path -LiteralPath $buildRoot -PathType Container)) {
        throw "Code app buildPath '$BuildPath' does not resolve to a directory inside the project."
    }
    return $validatedBuildRoot
}

function Test-CodeAppRuntimeFileName {
    <#
    .SYNOPSIS
        Tests whether a runtime filename is excluded from Code App artifacts.
    .DESCRIPTION
        This is a filename policy only. It does not inspect arbitrary file
        contents for secrets and therefore is not a substitute for secret scanning.
    #>
    [OutputType([bool])]
    param([Parameter(Mandatory = $true)][string]$Name)

    $leafName = [System.IO.Path]::GetFileName($Name).ToLowerInvariant()
    $stem = [System.IO.Path]::GetFileNameWithoutExtension($leafName)
    $extension = [System.IO.Path]::GetExtension($leafName)
    if ($leafName -eq '.env' -or $leafName -like '.env.*' -or $leafName -eq '.npmrc' -or
        $leafName -in @('credentials.json', 'serviceaccount.json')) {
        return $true
    }
    if ($leafName -match '^id_(?:rsa|ecdsa|ed25519)(?:[._-].*)?$' -or
        $stem -in @('private-key', 'private_key', 'privatekey', 'client-secret', 'client_secret', 'clientsecret')) {
        return $true
    }
    return $extension -in @('.p8', '.jks', '.cert', '.cer', '.crt', '.der', '.pem', '.key', '.pfx', '.p12')
}

function Get-CodeAppRuntimeManifest {
    <#
    .SYNOPSIS
        Resolves the safe runtime files for a built Code App.
    .DESCRIPTION
        Only power.config.json and files below the configured buildPath are
        runtime inputs for BUILD/DEPLOY. Project metadata, dependencies and
        linked files are deliberately excluded. Unsafe files inside buildPath
        fail explicitly so a build cannot publish an incomplete package.
    .PARAMETER CodeAppPath
        Code App project directory containing power.config.json.
    .OUTPUTS
        Object containing the parsed configuration, build directory and file list.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CodeAppPath
    )

    $codeAppRoot = [System.IO.Path]::GetFullPath($CodeAppPath)
    if (-not (Test-Path -LiteralPath $codeAppRoot -PathType Container)) {
        throw "Code app directory '$CodeAppPath' was not found."
    }
    $rootItem = Get-Item -LiteralPath $codeAppRoot -Force
    if (($rootItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Code app '$CodeAppPath' cannot be a linked or reparse directory."
    }

    $powerConfigPath = Join-Path $codeAppRoot 'power.config.json'
    if (-not (Test-Path -LiteralPath $powerConfigPath -PathType Leaf)) {
        throw "Code app '$CodeAppPath' must contain power.config.json."
    }
    $powerConfigItem = Get-Item -LiteralPath $powerConfigPath -Force
    if (($powerConfigItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Code app '$CodeAppPath' power.config.json cannot be a linked or reparse file."
    }

    try {
        $powerConfig = Get-Content -LiteralPath $powerConfigPath -Raw | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "Code app '$CodeAppPath' power.config.json is invalid JSON. $($_.Exception.Message)"
    }
    $appDisplayName = [string]$powerConfig.appDisplayName
    if ([string]::IsNullOrWhiteSpace($appDisplayName)) {
        throw "Code app '$CodeAppPath' must define appDisplayName in power.config.json."
    }

    $buildPath = 'dist'
    if ($powerConfig.ContainsKey('buildPath') -and
        -not [string]::IsNullOrWhiteSpace([string]$powerConfig.buildPath)) {
        $buildPath = [string]$powerConfig.buildPath
    }
    if ([System.IO.Path]::IsPathRooted($buildPath) -or $buildPath -split '[/\\]' -contains '..') {
        throw "Code app '$appDisplayName' buildPath '$buildPath' must stay within its project directory."
    }

    $buildRoot = Get-CodeAppBuildRoot -CodeAppPath $codeAppRoot -BuildPath $buildPath

    $buildItems = @(Get-ChildItem -LiteralPath $buildRoot -Recurse -Force)
    foreach ($item in $buildItems) {
        if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Code app '$appDisplayName' build output contains a linked or reparse path '$($item.FullName)'."
        }
    }
    $buildFiles = @(
        foreach ($file in ($buildItems | Where-Object { $_.PSIsContainer -eq $false })) {
            $relativePath = [System.IO.Path]::GetRelativePath($buildRoot, $file.FullName)
            $segments = $relativePath -split '[/\\]'
            $leafName = [System.IO.Path]::GetFileName($relativePath).ToLowerInvariant()
            if ($segments -contains 'node_modules' -or $segments -contains '.git') {
                throw "Code app '$appDisplayName' build output contains a dependency or Git path '$relativePath'."
            }
            if (Test-CodeAppRuntimeFileName -Name $leafName) {
                throw "Code app '$appDisplayName' build output contains an unsafe runtime file '$relativePath'."
            }
            [pscustomobject]@{ FilePath = $file.FullName; RelativePath = $relativePath }
        }
    )
    if ($buildFiles.Count -eq 0) {
        throw "Code app '$appDisplayName' build output '$buildRoot' contains no files."
    }

    $buildEntryPoint = 'index.html'
    if ($powerConfig.ContainsKey('buildEntryPoint') -and
        -not [string]::IsNullOrWhiteSpace([string]$powerConfig.buildEntryPoint)) {
        $buildEntryPoint = [string]$powerConfig.buildEntryPoint
    }
    if ([System.IO.Path]::IsPathRooted($buildEntryPoint) -or $buildEntryPoint -split '[/\\]' -contains '..') {
        throw "Code app '$appDisplayName' buildEntryPoint '$buildEntryPoint' must stay within buildPath."
    }
    $buildEntryPointPath = [System.IO.Path]::GetFullPath((Join-Path $buildRoot $buildEntryPoint))
    $buildRootPrefix = $buildRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) +
        [System.IO.Path]::DirectorySeparatorChar
    $entryPointRelativePath = ([System.IO.Path]::GetRelativePath($buildRoot, $buildEntryPointPath) -replace '\\', '/')
    if (-not $buildEntryPointPath.StartsWith($buildRootPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or
        -not ($buildFiles.RelativePath -replace '\\', '/' -contains $entryPointRelativePath)) {
        throw "Code app '$appDisplayName' buildEntryPoint '$buildEntryPoint' was not found under '$buildRoot'."
    }

    return [pscustomobject]@{
        CodeAppRoot       = $codeAppRoot
        PowerConfigPath   = $powerConfigPath
        PowerConfig       = $powerConfig
        AppDisplayName    = $appDisplayName
        BuildPath         = [System.IO.Path]::GetRelativePath($codeAppRoot, $buildRoot)
        BuildRoot         = $buildRoot
        BuildEntryPoint   = $buildEntryPoint
        BuildFiles        = $buildFiles
    }
}

function Resolve-SolutionProjectPath {
    <#
    .SYNOPSIS
        Resolves a solution's repository-relative project directories.
    .DESCRIPTION
        Shared by codeApps and codeSites. The setting accepts one path or an array,
        and every path must be a relative, existing directory that stays inside the
        repository without linked or reparse components.
    .PARAMETER PropertyName
        Solution setting being resolved; used in error messages.
    .PARAMETER Description
        Human-readable project kind used when a directory is missing.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Solution,

        [Parameter(Mandatory = $true)]
        [string]$BaseDirectory,

        [Parameter(Mandatory = $true)]
        [string]$PropertyName,

        [Parameter(Mandatory = $true)]
        [string]$Description,

        [Parameter()]
        [switch]$AllowDependsOn
    )

    if (-not $Solution.ContainsKey($PropertyName) -or $null -eq $Solution[$PropertyName]) {
        return @()
    }

    $configuredPaths = $Solution[$PropertyName]
    if ($configuredPaths -is [string]) {
        $configuredPaths = @($configuredPaths)
    }
    elseif ($configuredPaths -isnot [array]) {
        throw "Solution '$($Solution.name)' $PropertyName must be a path or an array of paths."
    }

    $basePath = [System.IO.Path]::GetFullPath($BaseDirectory)
    $basePrefix = $basePath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    $resolvedPaths = @()

    foreach ($configuredPath in $configuredPaths) {
        if ($configuredPath -is [System.Collections.IDictionary]) {
            $allowedProperties = if ($AllowDependsOn) { @('path', 'dependsOn') } else { @('path') }
            $unknown = @($configuredPath.Keys | Where-Object { [string]$_ -notin $allowedProperties })
            if ($unknown.Count -gt 0) {
                throw "Solution '$($Solution.name)' $PropertyName entry has unknown properties: $($unknown -join ', '). Supported properties: $($allowedProperties -join ', ')."
            }
            $configuredPath = [string]$configuredPath['path']
        }
        if ($configuredPath -isnot [string] -or [string]::IsNullOrWhiteSpace($configuredPath)) {
            throw "Solution '$($Solution.name)' $PropertyName entries must be non-empty relative paths."
        }
        if ([System.IO.Path]::IsPathRooted($configuredPath) -or $configuredPath -split '[/\\]' -contains '..') {
            throw "Solution '$($Solution.name)' $PropertyName path '$configuredPath' must stay within the repository."
        }

        $resolvedPath = [System.IO.Path]::GetFullPath((Join-Path $basePath $configuredPath))
        if (-not $resolvedPath.StartsWith($basePrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Solution '$($Solution.name)' $PropertyName path '$configuredPath' must stay within the repository."
        }
        if (-not (Test-Path -LiteralPath $resolvedPath -PathType Container)) {
            throw "$Description directory '$configuredPath' for solution '$($Solution.name)' does not exist under '$basePath'."
        }

        $resolvedPaths += Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $basePath -Path $resolvedPath
    }

    return $resolvedPaths
}

function Get-SolutionCodeAppPath {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Solution,

        [Parameter(Mandatory = $true)]
        [string]$BaseDirectory
    )

    return @(Resolve-SolutionProjectPath -Solution $Solution -BaseDirectory $BaseDirectory -PropertyName 'codeApps' -Description 'Code app')
}

function Get-SolutionCodeSitePath {
    <#
    .SYNOPSIS
        Resolves a solution's Power Pages code site project directories.
    .DESCRIPTION
        Same path rules as codeApps. Each project is validated further by
        Get-CodeSiteRuntimeManifest when BUILD or DEPLOY needs its content.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Solution,

        [Parameter(Mandatory = $true)]
        [string]$BaseDirectory
    )

    return @(Resolve-SolutionProjectPath -Solution $Solution -BaseDirectory $BaseDirectory -PropertyName 'codeSites' -Description 'Code site' -AllowDependsOn)
}

function Get-CodeSiteRuntimeManifest {
    <#
    .SYNOPSIS
        Resolves the safe deployment inputs of a Power Pages SPA code site.
    .DESCRIPTION
        Reads powerpages.config.json for siteName and compiledPath, then lists the
        compiled files that BUILD copies to the artifact and DEPLOY uploads with
        pac pages upload-code-site. Source, dependencies and linked paths are not
        deployment inputs; secret-like file names in the compiled output fail
        the same way as for Code Apps. Set -AllowMissingOutput before BUILD runs
        the project's build, when the output folder may not exist yet.
    .PARAMETER CodeSitePath
        Code site project directory containing powerpages.config.json.
    .OUTPUTS
        Object with the parsed configuration, SiteName, CompiledPath (relative),
        CompiledRoot and CompiledFiles.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CodeSitePath,
        [switch]$AllowMissingOutput
    )

    $projectRoot = [System.IO.Path]::GetFullPath($CodeSitePath)
    if (-not (Test-Path -LiteralPath $projectRoot -PathType Container)) {
        throw "Code site directory '$CodeSitePath' was not found."
    }
    $rootItem = Get-Item -LiteralPath $projectRoot -Force
    if (($rootItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Code site '$CodeSitePath' cannot be a linked or reparse directory."
    }

    $configPath = Join-Path $projectRoot 'powerpages.config.json'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "Code site '$CodeSitePath' must contain powerpages.config.json."
    }
    $configItem = Get-Item -LiteralPath $configPath -Force
    if (($configItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Code site '$CodeSitePath' powerpages.config.json cannot be a linked or reparse file."
    }
    try {
        $siteConfig = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "Code site '$CodeSitePath' powerpages.config.json is invalid JSON. $($_.Exception.Message)"
    }

    $siteName = [string]$siteConfig.siteName
    if ([string]::IsNullOrWhiteSpace($siteName)) {
        throw "Code site '$CodeSitePath' must define siteName in powerpages.config.json."
    }
    $compiledPath = [string]$siteConfig.compiledPath
    if ([string]::IsNullOrWhiteSpace($compiledPath)) {
        throw "Code site '$siteName' must define compiledPath in powerpages.config.json."
    }
    if ([System.IO.Path]::IsPathRooted($compiledPath) -or $compiledPath -split '[/\\]' -contains '..') {
        throw "Code site '$siteName' compiledPath '$compiledPath' must stay within its project directory."
    }

    $compiledRoot = [System.IO.Path]::GetFullPath((Join-Path $projectRoot $compiledPath))
    $projectPrefix = $projectRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) +
        [System.IO.Path]::DirectorySeparatorChar
    if (-not $compiledRoot.StartsWith($projectPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Code site '$siteName' compiledPath '$compiledPath' does not resolve to a directory inside the project."
    }
    $null = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $projectRoot -Path $compiledRoot

    $compiledFiles = @()
    if (-not (Test-Path -LiteralPath $compiledRoot -PathType Container)) {
        if (-not $AllowMissingOutput) {
            throw "Code site '$siteName' compiled output '$compiledPath' was not found. Run the project's build first."
        }
    }
    else {
        $items = @(Get-ChildItem -LiteralPath $compiledRoot -Recurse -Force)
        foreach ($item in $items) {
            if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "Code site '$siteName' compiled output contains a linked or reparse path '$($item.FullName)'."
            }
        }
        $compiledFiles = @(
            foreach ($file in ($items | Where-Object { -not $_.PSIsContainer })) {
                $relativePath = [System.IO.Path]::GetRelativePath($compiledRoot, $file.FullName)
                $segments = $relativePath -split '[/\\]'
                if ($segments -contains 'node_modules' -or $segments -contains '.git') {
                    throw "Code site '$siteName' compiled output contains a dependency or Git path '$relativePath'."
                }
                if (Test-CodeAppRuntimeFileName -Name $relativePath) {
                    throw "Code site '$siteName' compiled output contains an unsafe runtime file '$relativePath'."
                }
                [pscustomobject]@{ FilePath = $file.FullName; RelativePath = $relativePath }
            }
        )
        if (-not $AllowMissingOutput -and $compiledFiles.Count -eq 0) {
            throw "Code site '$siteName' compiled output '$compiledPath' contains no files."
        }
    }

    return [pscustomobject]@{
        ProjectRoot    = $projectRoot
        ConfigPath     = $configPath
        SiteConfig     = $siteConfig
        SiteName       = $siteName
        CompiledPath   = [System.IO.Path]::GetRelativePath($projectRoot, $compiledRoot)
        CompiledRoot   = $compiledRoot
        CompiledFiles  = $compiledFiles
    }
}

function Get-AlmClassicPowerPagesSite {
    <#
    .SYNOPSIS
        Validates classicPowerPagesSites and returns normalized site definitions.
    .DESCRIPTION
        Classic sites are Power Pages sites whose content is exchanged with
        pac pages download and pac pages upload (standard data model by default).
        Names are unique case-insensitively. Each path is repository-relative and
        must not cross a linked or reparse component. EXPORT passes -AllowMissingPath
        because the first download creates the folder; BUILD and DEPLOY require it.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    .PARAMETER BaseDirectory
        Repository root (SourceDirectory) or artifact root that contains the site folders.
    .OUTPUTS
        Objects with Name, RelativePath, Path, WebsiteId, ModelVersion and
        DeploymentProfiles (environment name to profile name).
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$Config,
        [Parameter(Mandatory = $true)]
        [string]$BaseDirectory,
        [switch]$AllowMissingPath
    )

    if (-not $Config.Contains('classicPowerPagesSites') -or $null -eq $Config['classicPowerPagesSites']) {
        return @()
    }
    $entries = $Config['classicPowerPagesSites']
    if ($entries -isnot [array]) {
        throw 'classicPowerPagesSites must be an array of hashtables.'
    }

    $basePath = [System.IO.Path]::GetFullPath($BaseDirectory)
    $basePrefix = $basePath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) +
        [System.IO.Path]::DirectorySeparatorChar
    $names = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $paths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $sites = @()

    foreach ($entry in $entries) {
        if ($entry -isnot [System.Collections.IDictionary]) {
            throw 'classicPowerPagesSites entries must be hashtables.'
        }
        $name = ([string]$entry['name']).Trim()
        if ([string]::IsNullOrWhiteSpace($name)) {
            throw 'classicPowerPagesSites entries must define a non-empty name.'
        }
        if (-not $names.Add($name)) {
            throw "classicPowerPagesSites contains duplicate name '$name'."
        }

        $configuredPath = [string]$entry['path']
        if ([string]::IsNullOrWhiteSpace($configuredPath)) {
            throw "classicPowerPagesSites '$name' must define a repository-relative path."
        }
        if ([System.IO.Path]::IsPathRooted($configuredPath) -or $configuredPath -split '[/\\]' -contains '..') {
            throw "classicPowerPagesSites '$name' path '$configuredPath' must stay within the repository."
        }
        $resolvedPath = [System.IO.Path]::GetFullPath((Join-Path $basePath $configuredPath))
        if (-not $resolvedPath.StartsWith($basePrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "classicPowerPagesSites '$name' path '$configuredPath' must stay within the repository."
        }
        # Two sites sharing a folder would overwrite each other's downloads.
        if (-not $paths.Add($resolvedPath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar))) {
            throw "classicPowerPagesSites '$name' path '$configuredPath' is already used by another site."
        }
        if (-not (Test-Path -LiteralPath $resolvedPath -PathType Container) -and -not $AllowMissingPath) {
            throw "Power Pages site folder '$configuredPath' for classicPowerPagesSites '$name' does not exist under '$basePath'. Run EXPORT to download it."
        }
        $null = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $basePath -Path $resolvedPath

        $websiteId = [guid]::Empty
        $websiteIdText = [string]$entry['websiteId']
        if (-not [guid]::TryParse($websiteIdText, [ref]$websiteId) -or $websiteId -eq [guid]::Empty) {
            throw "classicPowerPagesSites '$name' websiteId must be the GUID of the site in the development environment."
        }

        $modelVersion = 1
        if ($entry.Contains('modelVersion') -and $null -ne $entry['modelVersion'] -and
            -not [string]::IsNullOrWhiteSpace([string]$entry['modelVersion'])) {
            if (-not [int]::TryParse([string]$entry['modelVersion'], [ref]$modelVersion) -or $modelVersion -notin @(1, 2)) {
                throw "classicPowerPagesSites '$name' modelVersion must be 1 (standard data model) or 2 (enhanced data model)."
            }
        }

        $profiles = @{}
        if ($entry.Contains('deploymentProfiles') -and $null -ne $entry['deploymentProfiles']) {
            if ($entry['deploymentProfiles'] -isnot [System.Collections.IDictionary]) {
                throw "classicPowerPagesSites '$name' deploymentProfiles must be a hashtable of environment names to profile names."
            }
            foreach ($environmentKey in $entry['deploymentProfiles'].Keys) {
                $profileName = ([string]$entry['deploymentProfiles'][$environmentKey]).Trim()
                # The profile name becomes <name>.deployment.yml, so it must be a plain file stem.
                if ([string]::IsNullOrWhiteSpace([string]$environmentKey) -or $profileName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
                    throw "classicPowerPagesSites '$name' deploymentProfiles must map an environment name to a profile name made of letters, digits, '.', '_' or '-'."
                }
                $profiles[([string]$environmentKey).Trim()] = $profileName
            }
        }

        $sites += [pscustomobject]@{
            Name               = $name
            RelativePath       = $configuredPath.Replace('\', '/').TrimEnd('/')
            Path               = $resolvedPath
            WebsiteId          = $websiteId.ToString()
            ModelVersion       = $modelVersion
            DeploymentProfiles = $profiles
        }
    }

    return $sites
}

function Resolve-ClassicPowerPagesDeploymentProfile {
    <#
    .SYNOPSIS
        Chooses the PAC deployment profile for one site and target environment.
    .DESCRIPTION
        Precedence: an exact environment key in deploymentProfiles (case-insensitive),
        the '*' key, then a profile named after the lower-cased environment when
        deployment-profiles/<name>.deployment.yml exists. A configured profile whose
        file is missing is an error, so production never silently receives values
        meant for another environment. Returns $null to use PAC's default profile.
    .PARAMETER Site
        Site object from Get-AlmClassicPowerPagesSite.
    .PARAMETER EnvironmentName
        Target deployment environment name (ALM_ENVIRONMENT_NAME at deploy time).
    .PARAMETER SiteRoot
        Folder holding the site content for the profile file checks.
    #>
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Site,
        [AllowEmptyString()]
        [string]$EnvironmentName = '',
        [Parameter(Mandatory = $true)]
        [string]$SiteRoot
    )

    $profileName = $null
    foreach ($key in $Site.DeploymentProfiles.Keys) {
        if (-not [string]::IsNullOrWhiteSpace($EnvironmentName) -and $key -ieq $EnvironmentName.Trim()) {
            $profileName = $Site.DeploymentProfiles[$key]
            break
        }
    }
    if ($null -eq $profileName -and $Site.DeploymentProfiles.ContainsKey('*')) {
        $profileName = $Site.DeploymentProfiles['*']
    }

    if ($null -ne $profileName) {
        $profileFile = Join-Path (Join-Path $SiteRoot 'deployment-profiles') "$profileName.deployment.yml"
        if (-not (Test-Path -LiteralPath $profileFile -PathType Leaf)) {
            throw "Power Pages site '$($Site.Name)' maps environment '$EnvironmentName' to deployment profile '$profileName', but deployment-profiles/$profileName.deployment.yml was not found in the site folder."
        }
        return $profileName
    }

    $conventionName = ($EnvironmentName.Trim().ToLowerInvariant() -replace '[^a-z0-9._-]+', '-').Trim('-', '.', '_')
    if (-not [string]::IsNullOrWhiteSpace($conventionName) -and
        (Test-Path -LiteralPath (Join-Path (Join-Path $SiteRoot 'deployment-profiles') "$conventionName.deployment.yml") -PathType Leaf)) {
        return $conventionName
    }
    return $null
}

function Copy-ClassicPowerPagesSiteContent {
    <#
    .SYNOPSIS
        Copies a downloaded Power Pages site into a BUILD artifact.
    .DESCRIPTION
        Keeps everything PAC needs to apply the site to any environment, including
        deployment-profiles and the delete-tracking .portalconfig/manifest.yml. PAC keeps
        its manifests in the .portalconfig folder of the site root. The per-environment
        .portalconfig/<org-host>-manifest.yml is not copied: it describes the export
        environment's state and would make uploads to that environment skip changed
        content. Files with the same suffix elsewhere in the site are real content and are kept.
        Linked or reparse paths fail instead of being followed out of the repository.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,
        [Parameter(Mandatory = $true)]
        [string]$DestinationPath
    )

    $sourceRoot = [System.IO.Path]::GetFullPath($SourcePath)
    if (Test-Path -LiteralPath $DestinationPath) {
        Remove-Item -LiteralPath $DestinationPath -Recurse -Force
    }
    New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null

    $portalConfigPath = Join-Path $sourceRoot '.portalconfig'
    foreach ($item in @(Get-ChildItem -LiteralPath $sourceRoot -Recurse -Force)) {
        if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Power Pages site content contains a linked or reparse path '$($item.FullName)'."
        }
        $relativePath = [System.IO.Path]::GetRelativePath($sourceRoot, $item.FullName)
        if (($relativePath -split '[/\\]') -contains '.git') {
            continue
        }
        if (-not $item.PSIsContainer -and
            $item.Name -like '*-manifest.yml' -and
            $item.Name -ne 'manifest.yml' -and
            $item.DirectoryName -eq $portalConfigPath) {
            continue
        }
        $target = Join-Path $DestinationPath $relativePath
        if ($item.PSIsContainer) {
            New-Item -ItemType Directory -Path $target -Force | Out-Null
            continue
        }
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
        Copy-Item -LiteralPath $item.FullName -Destination $target -Force
    }
}

function Get-AlmSharedRuntimeExclusion {
    <#
    .SYNOPSIS
        Lists the paths Copy-AlmSharedRuntime leaves out of a BUILD artifact.
    .DESCRIPTION
        TopLevelEntries are repository-root files and folders that maintainers use but
        deployments, validation, environment analysis and shared `[alm]` hooks do not.
        RelativePaths exclude nested maintainer-only folders whose parent must stay in
        the artifact, such as the upstream release tracking pipeline under `pipelines`.
        A relative path excludes the folder itself and everything below it.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all top-level and nested exclusions used by the shared runtime copy.')]
    param()

    return @{
        TopLevelEntries = @(
            '.agents'
            '.devcontainer'
            'ALM4Dataverse.PackageDeployer'
            '.github'
            '.gitleaks.toml'
            '.gitignore'
            'AGENTS.md'
            'cli'
            'CONTRIBUTING.md'
            'README.md'
            'SECURITY.md'
            'copy-to-your-repo'
            'docs'
            'icon.png'
            'logo.png'
            'logo.svg'
            'prepare-release.ps1'
            'scripts'
            'setup'
            'setup-azdo.ps1'
            'setup-github.ps1'
            'setup-gitlab.ps1'
            'tests'
            'tools'
        )
        RelativePaths   = @(
            'pipelines/maintenance'
        )
    }
}

function Copy-AlmSharedRuntime {
    <#
    .SYNOPSIS
        Copies the shared ALM4Dataverse tree into a BUILD artifact without Git metadata or ignored files.
    .DESCRIPTION
        When SourcePath is the root of a Git working tree, copies the files reported by
        `git ls-files --cached --others --exclude-standard` from the working tree. That
        preserves local edits and untracked non-ignored files while excluding `.git`,
        ignored files and internal Git directories. When SourcePath has no `.git` entry,
        as in a GitHub action checkout extracted from an archive, copies the tree
        recursively except entries named `.git`; that checkout already contains only
        files from the action ref, because ignore rules cannot be evaluated without Git.
        Top-level documentation, setup, test, tooling and repository-maintenance paths
        and the nested upstream-release pipeline are omitted from both modes. Shared
        `[alm]` hooks and their supporting files must live outside those maintainer-only
        paths, for example under `custom-hooks/`.
        Linked or reparse paths fail instead of being followed out of the checkout.
        DestinationPath must be new and separate from SourcePath. Missing Git, a failed
        Git query or a non-root Git checkout directory throws instead of falling back
        to a copy that could include ignored files.
    .PARAMETER SourcePath
        Shared ALM4Dataverse working tree root.
    .PARAMETER DestinationPath
        New artifact directory to create, normally `<artifacts>/alm`.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationPath
    )

    # Resolve relative arguments against the PowerShell location, not the process working directory.
    $source = [System.IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SourcePath))
    $destination = [System.IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DestinationPath))
    $comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    $separator = [System.IO.Path]::DirectorySeparatorChar
    if (-not (Test-Path -LiteralPath $source -PathType Container)) {
        throw "Shared runtime source directory does not exist: '$source'."
    }
    if ($destination.Equals($source, $comparison) -or
        $destination.StartsWith($source.TrimEnd($separator) + $separator, $comparison) -or
        $source.StartsWith($destination.TrimEnd($separator) + $separator, $comparison)) {
        throw 'Shared runtime source and destination directories must be separate.'
    }
    if (Test-Path -LiteralPath $destination) {
        throw "Shared runtime destination already exists: '$destination'."
    }

    $exclusions = Get-AlmSharedRuntimeExclusion
    $excludedTopLevelEntries = @($exclusions.TopLevelEntries)
    $excludedRelativePaths = @($exclusions.RelativePaths)
    function Test-ExcludedSharedRuntimeRelativePath {
        param([string]$RelativePath)

        $normalizedRelativePath = $RelativePath -replace '\\', '/'
        $segments = $normalizedRelativePath -split '/'
        if ($excludedTopLevelEntries -contains $segments[0]) { return $true }
        foreach ($excludedRelativePath in $excludedRelativePaths) {
            if ($normalizedRelativePath.Equals($excludedRelativePath, [StringComparison]::OrdinalIgnoreCase) -or
                $normalizedRelativePath.StartsWith($excludedRelativePath + '/', [StringComparison]::OrdinalIgnoreCase)) {
                return $true
            }
        }
        return $false
    }

    $sourceRootItem = Get-Item -LiteralPath $source -Force
    if (($sourceRootItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Shared runtime contains a linked or reparse path '$source'."
    }

    if (Test-Path -LiteralPath (Join-Path $source '.git')) {
        $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $git) {
            throw "Git is required to copy the shared runtime from Git checkout '$source'."
        }
        $utf8 = [System.Text.UTF8Encoding]::new($false)
        function Invoke-SharedRuntimeGit {
            param([string[]]$Arguments)

            $startInfo = [System.Diagnostics.ProcessStartInfo]::new([string]$git.Source)
            $startInfo.UseShellExecute = $false
            $startInfo.RedirectStandardOutput = $true
            $startInfo.RedirectStandardError = $true
            $startInfo.StandardOutputEncoding = $utf8
            $startInfo.StandardErrorEncoding = $utf8
            foreach ($argument in $Arguments) {
                $startInfo.ArgumentList.Add($argument)
            }
            $process = [System.Diagnostics.Process]::new()
            $process.StartInfo = $startInfo
            try {
                $null = $process.Start()
                $stdoutTask = $process.StandardOutput.ReadToEndAsync()
                $stderrTask = $process.StandardError.ReadToEndAsync()
                $process.WaitForExit()
                $output = $stdoutTask.GetAwaiter().GetResult()
                $null = $stderrTask.GetAwaiter().GetResult()
                return [pscustomobject]@{
                    ExitCode = $process.ExitCode
                    Output   = $output
                }
            }
            finally {
                $process.Dispose()
            }
        }

        $insideResult = Invoke-SharedRuntimeGit -Arguments @('-C', $source, 'rev-parse', '--is-inside-work-tree')
        if ($insideResult.ExitCode -ne 0 -or ([string]$insideResult.Output).Trim() -ne 'true') {
            throw "Could not resolve the Git work tree root for shared runtime '$source'."
        }
        $prefixResult = Invoke-SharedRuntimeGit -Arguments @('-C', $source, 'rev-parse', '--show-prefix')
        if ($prefixResult.ExitCode -ne 0 -or -not [string]::IsNullOrEmpty(([string]$prefixResult.Output).Trim())) {
            throw "Shared runtime source '$source' must be the root of its Git work tree."
        }

        $listResult = Invoke-SharedRuntimeGit -Arguments @('-C', $source, '-c', 'core.quotepath=false', 'ls-files', '-z', '--cached', '--others', '--exclude-standard')
        if ($listResult.ExitCode -ne 0) {
            throw "Could not enumerate shared runtime files from '$source'."
        }
        $relativePaths = @(([string]$listResult.Output) -split "`0" | Where-Object { -not [string]::IsNullOrEmpty($_) })
        $directoryComparer = if ($IsWindows) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
        $validatedDirectories = [System.Collections.Generic.HashSet[string]]::new($directoryComparer)
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        foreach ($relativePath in $relativePaths) {
            $segments = $relativePath -split '[/\\]'
            if (@($segments | Where-Object { $_ -ieq '.git' }).Count -gt 0 -or
                (Test-ExcludedSharedRuntimeRelativePath -RelativePath $relativePath)) {
                continue
            }
            $relativeSourcePath = $relativePath -replace '/', $separator
            $sourceFile = Join-Path $source $relativeSourcePath
            $fileItem = Get-Item -LiteralPath $sourceFile -Force -ErrorAction SilentlyContinue
            if ($null -eq $fileItem) {
                continue
            }
            $directoryPath = $source
            for ($index = 0; $index -lt $segments.Count - 1; $index++) {
                $directoryPath = Join-Path $directoryPath $segments[$index]
                if (-not $validatedDirectories.Contains($directoryPath)) {
                    $directoryItem = Get-Item -LiteralPath $directoryPath -Force
                    if (($directoryItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                        throw "Shared runtime contains a linked or reparse path '$directoryPath'."
                    }
                    $null = $validatedDirectories.Add($directoryPath)
                }
            }
            if (($fileItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "Shared runtime contains a linked or reparse path '$sourceFile'."
            }
            if ($fileItem.PSIsContainer) {
                continue
            }
            $destinationFile = Join-Path $destination $relativeSourcePath
            $destinationDirectory = Split-Path -Parent $destinationFile
            if (-not (Test-Path -LiteralPath $destinationDirectory -PathType Container)) {
                New-Item -ItemType Directory -Path $destinationDirectory -Force | Out-Null
            }
            Copy-Item -LiteralPath $sourceFile -Destination $destinationFile -Force
        }
        return
    }

    # GitHub action checkouts are archive extracts without .git; they already omit
    # ignored and untracked files, but still need .git-named entries filtered out.
    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    $pendingDirectories = [System.Collections.Generic.Stack[object]]::new()
    $pendingDirectories.Push([pscustomobject]@{ Source = $source; Destination = $destination })
    while ($pendingDirectories.Count -gt 0) {
        $current = $pendingDirectories.Pop()
        foreach ($child in @(Get-ChildItem -LiteralPath $current.Source -Force)) {
            $relativePath = [System.IO.Path]::GetRelativePath($source, $child.FullName)
            if ($child.Name -ieq '.git' -or
                (Test-ExcludedSharedRuntimeRelativePath -RelativePath $relativePath)) {
                continue
            }
            if (($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "Shared runtime contains a linked or reparse path '$($child.FullName)'."
            }
            $target = Join-Path $current.Destination $child.Name
            if ($child.PSIsContainer) {
                New-Item -ItemType Directory -Path $target -Force | Out-Null
                $pendingDirectories.Push([pscustomobject]@{ Source = $child.FullName; Destination = $target })
            }
            else {
                Copy-Item -LiteralPath $child.FullName -Destination $target -Force
            }
        }
    }
}

function Invoke-PacPagesCommand {
    <#
    .SYNOPSIS
        Runs pac pages with captured output and a descriptive failure.
    .DESCRIPTION
        PAC can report success for some failures only in its text, so a nonzero exit
        code is the failure signal and the output is always included in the error.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,
        [Parameter(Mandatory = $true)]
        [string]$Description,
        [string]$WorkingDirectory
    )

    $pac = Get-Command pac -ErrorAction SilentlyContinue
    if (-not $pac) {
        throw 'Power Apps CLI (pac) was not found on PATH.'
    }

    $previousLocation = $null
    if (-not [string]::IsNullOrWhiteSpace($WorkingDirectory)) {
        $previousLocation = Get-Location
        Set-Location -LiteralPath $WorkingDirectory
    }
    try {
        $output = @(Invoke-CheckedNativeCommand -Command $pac.Source -Arguments (@('pages') + $Arguments) -AllowFailure)
        $exitCode = $LASTEXITCODE
    }
    finally {
        if ($null -ne $previousLocation) {
            Set-Location -LiteralPath $previousLocation.Path
        }
    }

    if ($exitCode -ne 0) {
        throw "$Description failed with exit code $exitCode.`nPAC output:`n$($output -join "`n")"
    }
    foreach ($line in $output) {
        Write-Host $line
    }
}

function Export-ClassicPowerPagesSite {
    <#
    .SYNOPSIS
        Downloads one classic Power Pages site into its repository folder.
    .DESCRIPTION
        pac pages download --path always creates a child folder named after the site
        inside the path it is given, but the repository folder in alm-config.psd1 is
        the site root itself (the folder that holds deployment-profiles and is passed
        to pac pages upload). The download therefore runs in a scratch folder and its
        child folder is copied over the site root.

        PAC owns the delete tracking: .portalconfig/manifest.yml accumulates records
        removed in the environment since the previous download, which relies on the
        committed .portalconfig/<org-host>-manifest.yml from that previous download.
        When the site root already exists, a second download runs over a copy of it so
        PAC sees that history; the first download only reveals the child folder name.
        The deployment-profiles folder is not part of the downloaded content, so it is
        kept if the overwrite removed it.
    .PARAMETER Site
        Site object from Get-AlmClassicPowerPagesSite.
    .PARAMETER EnvironmentUrl
        Dataverse URL of the export environment.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Site,
        [Parameter(Mandatory = $true)]
        [string]$EnvironmentUrl
    )

    $environment = $EnvironmentUrl
    $downloadSite = {
        param([string]$ParentPath)
        $arguments = @(
            'download'
            '--path', $ParentPath
            '--webSiteId', $Site.WebsiteId
            '--modelVersion', [string]$Site.ModelVersion
            '--environment', $environment
            '--overwrite'
        )
        Invoke-PacPagesCommand -Arguments $arguments -Description "PAC pages download for Power Pages site '$($Site.Name)'"
        $generated = @(Get-ChildItem -LiteralPath $ParentPath -Directory -Force)
        if ($generated.Count -ne 1) {
            throw "PAC pages download for Power Pages site '$($Site.Name)' was expected to create one site folder but created $($generated.Count) in '$ParentPath'."
        }
        return $generated[0]
    }

    $scratchRoot = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-pages-$([guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory -Path $scratchRoot -Force | Out-Null
    try {
        $discoveryParent = Join-Path $scratchRoot 'download'
        New-Item -ItemType Directory -Path $discoveryParent -Force | Out-Null
        $downloaded = & $downloadSite $discoveryParent

        $siteHasContent = (Test-Path -LiteralPath $Site.Path -PathType Container) -and
            @(Get-ChildItem -LiteralPath $Site.Path -Force).Count -gt 0
        if ($siteHasContent) {
            $seedParent = Join-Path $scratchRoot 'seeded'
            $seedSite = Join-Path $seedParent $downloaded.Name
            New-Item -ItemType Directory -Path $seedSite -Force | Out-Null
            foreach ($child in @(Get-ChildItem -LiteralPath $Site.Path -Force)) {
                Copy-Item -LiteralPath $child.FullName -Destination $seedSite -Recurse -Force
            }
            $downloaded = & $downloadSite $seedParent
        }

        New-Item -ItemType Directory -Path $Site.Path -Force | Out-Null
        foreach ($existing in @(Get-ChildItem -LiteralPath $Site.Path -Force)) {
            if ($existing.Name -eq 'deployment-profiles') {
                continue
            }
            Remove-Item -LiteralPath $existing.FullName -Recurse -Force
        }
        foreach ($child in @(Get-ChildItem -LiteralPath $downloaded.FullName -Force)) {
            Copy-Item -LiteralPath $child.FullName -Destination $Site.Path -Recurse -Force
        }
    }
    finally {
        Remove-Item -LiteralPath $scratchRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Publish-ClassicPowerPagesSite {
    <#
    .SYNOPSIS
        Uploads one built classic Power Pages site to the connected environment.
    .DESCRIPTION
        Runs pac pages upload with the resolved deployment profile. The artifact has
        no environment manifest, so PAC performs a full upload and applies the
        records listed in .portalconfig/manifest.yml as deletions in this environment.
    .PARAMETER ProfileName
        Deployment profile from Resolve-ClassicPowerPagesDeploymentProfile, or empty
        for PAC's default profile.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Site,
        [Parameter(Mandatory = $true)]
        [string]$SiteRoot,
        [Parameter(Mandatory = $true)]
        [string]$EnvironmentUrl,
        [AllowEmptyString()]
        [string]$ProfileName = ''
    )

    $arguments = @(
        'upload'
        '--path', $SiteRoot
        '--modelVersion', [string]$Site.ModelVersion
        '--environment', $EnvironmentUrl
    )
    if (-not [string]::IsNullOrWhiteSpace($ProfileName)) {
        $arguments += @('--deploymentProfile', $ProfileName)
    }
    Invoke-PacPagesCommand -Arguments $arguments -Description "PAC pages upload for Power Pages site '$($Site.Name)'"
}

function Publish-CodeSite {
    <#
    .SYNOPSIS
        Uploads a built Power Pages SPA code site with pac pages upload-code-site.
    .DESCRIPTION
        upload-code-site has no --environment parameter and uses the PAC profile that
        connect.ps1 selected for the target environment.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$CodeSitePath
    )

    $manifest = Get-CodeSiteRuntimeManifest -CodeSitePath $CodeSitePath
    $arguments = @(
        'upload-code-site'
        '--rootPath', $manifest.ProjectRoot
        '--compiledPath', $manifest.CompiledRoot
        '--siteName', $manifest.SiteName
    )
    Invoke-PacPagesCommand -Arguments $arguments -Description "PAC pages upload-code-site for '$($manifest.SiteName)'"
}

function Get-SolutionCodeAppPublishMethod {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Solution
    )

    $method = 'solution'
    if ($Solution.ContainsKey('codeAppPublishMethod') -and
        -not [string]::IsNullOrWhiteSpace([string]$Solution.codeAppPublishMethod)) {
        $method = ([string]$Solution.codeAppPublishMethod).Trim().ToLowerInvariant()
    }
    if ($method -notin @('solution', 'pac')) {
        throw "Solution '$($Solution.name)' codeAppPublishMethod '$method' is invalid. Use 'solution' or 'pac'."
    }
    return $method
}

function Update-SolutionCodeAppPackage {
    <#
    .SYNOPSIS
        Replaces an existing solution Code App package with the configured build output.
    .DESCRIPTION
        Matches the code app by its configured appDisplayName and requires a matching
        CanvasApp root component in the solution. The solution archive is replaced only
        after the updated archive has been written successfully. Supports -WhatIf; when
        the operation is declined, the solution archive is left unchanged.
    .PARAMETER SolutionFile
        Path to the managed or unmanaged solution ZIP to patch.
    .PARAMETER CodeAppPath
        Path to the built code app project containing power.config.json and build output.
    .PARAMETER SolutionName
        Solution unique name, used to identify the package in errors and logs.
    .OUTPUTS
        None. Updates SolutionFile in place; errors if the app or its build output is missing.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SolutionFile,

        [Parameter(Mandatory = $true)]
        [string]$CodeAppPath,

        [Parameter(Mandatory = $true)]
        [string]$SolutionName
    )

    $solutionFilePath = [System.IO.Path]::GetFullPath($SolutionFile)
    if (-not (Test-Path -LiteralPath $solutionFilePath -PathType Leaf)) {
        throw "Solution package '$solutionFilePath' was not found."
    }

    $runtimeManifest = Get-CodeAppRuntimeManifest -CodeAppPath $CodeAppPath
    $appDisplayName = $runtimeManifest.AppDisplayName
    $buildRoot = $runtimeManifest.BuildRoot
    $buildEntryPoint = $runtimeManifest.BuildEntryPoint
    $buildFiles = @($runtimeManifest.BuildFiles | Sort-Object FilePath)

    $filePlan = @(
        foreach ($file in $buildFiles) {
            $relativePath = $file.RelativePath
            $archiveRelativePath = $relativePath -replace '\\', '/'
            $contentType = switch ([System.IO.Path]::GetExtension($relativePath).ToLowerInvariant()) {
                '.css' { 'text/css' }
                '.eot' { 'application/vnd.ms-fontobject' }
                '.gif' { 'image/gif' }
                '.htm' { 'text/html' }
                '.html' { 'text/html' }
                '.ico' { 'image/vnd.microsoft.icon' }
                '.jpeg' { 'image/jpeg' }
                '.jpg' { 'image/jpeg' }
                '.js' { 'application/javascript' }
                '.json' { 'application/json' }
                '.map' { 'application/json' }
                '.mjs' { 'application/javascript' }
                '.otf' { 'font/otf' }
                '.pdf' { 'application/pdf' }
                '.png' { 'image/png' }
                '.svg' { 'image/svg+xml' }
                '.svgz' { 'image/svg+xml' }
                '.txt' { 'text/plain' }
                '.ttf' { 'font/ttf' }
                '.wasm' { 'application/wasm' }
                '.webp' { 'image/webp' }
                '.woff' { 'font/woff' }
                '.woff2' { 'font/woff2' }
                '.xml' { 'application/xml' }
                default { 'application/octet-stream' }
            }
            [pscustomobject]@{
                FilePath = $file.FilePath
                ArchivePath = $archiveRelativePath
                ContentType = $contentType
            }
        }
    )
    $entryPointRelativePath = ([System.IO.Path]::GetRelativePath($buildRoot, (Join-Path $buildRoot $buildEntryPoint)) -replace '\\', '/')
    if ($filePlan.ArchivePath -notcontains $entryPointRelativePath) {
        throw "Code app '$appDisplayName' buildEntryPoint '$buildEntryPoint' is not included in the build output."
    }

    if (-not $PSCmdlet.ShouldProcess(
        $solutionFilePath,
        "Patch Code App '$appDisplayName' into solution '$SolutionName'"
    )) {
        return
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    $sourceArchive = [System.IO.Compression.ZipFile]::OpenRead($solutionFilePath)
    $temporaryArchivePath = Join-Path (Split-Path -Parent $solutionFilePath) ".$([guid]::NewGuid().ToString('N')).codeapp.zip"
    $outputArchive = $null
    $outputStream = $null
    try {
        $customizationsEntry = $sourceArchive.GetEntry('customizations.xml')
        $solutionEntry = $sourceArchive.GetEntry('solution.xml')
        if ($null -eq $customizationsEntry -or $null -eq $solutionEntry) {
            throw "Solution package '$solutionFilePath' is missing customizations.xml or solution.xml."
        }

        $customizationsStream = $customizationsEntry.Open()
        try {
            $customizationsReader = [System.IO.StreamReader]::new($customizationsStream, [System.Text.Encoding]::UTF8, $true)
            try {
                $customizationsText = $customizationsReader.ReadToEnd()
            }
            finally {
                $customizationsReader.Dispose()
            }
        }
        finally {
            $customizationsStream.Dispose()
        }
        $solutionStream = $solutionEntry.Open()
        try {
            $solutionReader = [System.IO.StreamReader]::new($solutionStream, [System.Text.Encoding]::UTF8, $true)
            try {
                $solutionText = $solutionReader.ReadToEnd()
            }
            finally {
                $solutionReader.Dispose()
            }
        }
        finally {
            $solutionStream.Dispose()
        }

        $customizations = [System.Xml.XmlDocument]::new()
        $customizations.PreserveWhitespace = $true
        $customizations.LoadXml($customizationsText)
        $canvasAppNodes = @($customizations.SelectNodes("//*[local-name()='CanvasApp']"))
        $matchingCanvasApps = @(
            foreach ($canvasAppNode in $canvasAppNodes) {
                $displayNameNode = $canvasAppNode.SelectSingleNode("./*[local-name()='DisplayName']")
                if ($null -ne $displayNameNode -and [string]::Equals(
                    $displayNameNode.InnerText,
                    $appDisplayName,
                    [System.StringComparison]::Ordinal
                )) {
                    $canvasAppNode
                }
            }
        )
        if ($matchingCanvasApps.Count -eq 0) {
            throw "Configured code app '$appDisplayName' is not present in solution '$SolutionName'. Add and export the app into the solution before configuring it in codeApps."
        }
        if ($matchingCanvasApps.Count -ne 1) {
            throw "Configured code app display name '$appDisplayName' matches multiple CanvasApp components in solution '$SolutionName'."
        }

        $canvasAppNode = $matchingCanvasApps[0]
        $nameNode = $canvasAppNode.SelectSingleNode("./*[local-name()='Name']")
        $typeNode = $canvasAppNode.SelectSingleNode("./*[local-name()='CanvasAppType']")
        $packageUrisNode = $canvasAppNode.SelectSingleNode("./*[local-name()='CodeAppPackageUris']")
        if ($null -eq $nameNode -or [string]::IsNullOrWhiteSpace($nameNode.InnerText) -or
            $null -eq $typeNode -or $typeNode.InnerText -ne '4' -or $null -eq $packageUrisNode) {
            throw "CanvasApp '$appDisplayName' in solution '$SolutionName' is not a complete Code App component."
        }

        $componentName = $nameNode.InnerText
        if ([System.IO.Path]::GetFileName($componentName) -ne $componentName -or $componentName -match '[/\\]') {
            throw "CanvasApp '$appDisplayName' in solution '$SolutionName' has an invalid component name '$componentName'."
        }
        [xml]$solutionMetadata = $solutionText
        $hasRootComponent = @(
            $solutionMetadata.SelectNodes("//*[local-name()='RootComponent']") |
                Where-Object {
                    $_.GetAttribute('type') -eq '300' -and
                    [string]::Equals($_.GetAttribute('schemaName'), $componentName, [System.StringComparison]::OrdinalIgnoreCase)
                }
        ).Count -gt 0
        if (-not $hasRootComponent) {
            throw "Code App '$appDisplayName' is not a root component of solution '$SolutionName'."
        }

        $packageDirectory = "CanvasApps/${componentName}_CodeAppPackages"
        $packagePrefix = "$packageDirectory/"
        foreach ($packageUriNode in $packageUrisNode.SelectNodes("./*[local-name()='CodeAppPackageUri']")) {
            if (-not $packageUriNode.InnerText.StartsWith("/$packagePrefix", [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "Code App '$appDisplayName' in solution '$SolutionName' has an unsupported package URI '$($packageUriNode.InnerText)'."
            }
        }

        foreach ($packageUriNode in @($packageUrisNode.SelectNodes("./*[local-name()='CodeAppPackageUri']"))) {
            $null = $packageUrisNode.RemoveChild($packageUriNode)
        }
        $packageUrisPrefix = "/$packagePrefix"
        foreach ($file in $filePlan) {
            $uriNode = $customizations.CreateElement(
                $packageUrisNode.Prefix,
                'CodeAppPackageUri',
                $packageUrisNode.NamespaceURI
            )
            $uriNode.InnerText = "$packageUrisPrefix$($file.ArchivePath)_ContentType_$($file.ContentType)"
            $null = $packageUrisNode.AppendChild($uriNode)
        }

        $manifestStream = [System.IO.MemoryStream]::new()
        try {
            $customizations.Save($manifestStream)
            $manifestBytes = $manifestStream.ToArray()
        }
        finally {
            $manifestStream.Dispose()
        }

        $outputStream = [System.IO.File]::Open(
            $temporaryArchivePath,
            [System.IO.FileMode]::CreateNew,
            [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::None
        )
        $outputArchive = [System.IO.Compression.ZipArchive]::new(
            $outputStream,
            [System.IO.Compression.ZipArchiveMode]::Create,
            $false
        )
        foreach ($entry in $sourceArchive.Entries) {
            $normalizedEntryName = $entry.FullName -replace '\\', '/'
            if ($normalizedEntryName.StartsWith($packagePrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                continue
            }
            $newEntry = $outputArchive.CreateEntry($entry.FullName, [System.IO.Compression.CompressionLevel]::Optimal)
            $newEntry.LastWriteTime = $entry.LastWriteTime
            $newEntry.ExternalAttributes = $entry.ExternalAttributes
            $destinationStream = $newEntry.Open()
            try {
                if ($normalizedEntryName -eq 'customizations.xml') {
                    $destinationStream.Write($manifestBytes, 0, $manifestBytes.Length)
                }
                else {
                    $sourceStream = $entry.Open()
                    try {
                        $sourceStream.CopyTo($destinationStream)
                    }
                    finally {
                        $sourceStream.Dispose()
                    }
                }
            }
            finally {
                $destinationStream.Dispose()
            }
        }

        foreach ($file in $filePlan) {
            $entryPath = "$packagePrefix$($file.ArchivePath)"
            $newEntry = $outputArchive.CreateEntry($entryPath, [System.IO.Compression.CompressionLevel]::Optimal)
            $newEntry.LastWriteTime = (Get-Item -LiteralPath $file.FilePath).LastWriteTime
            $destinationStream = $newEntry.Open()
            try {
                $sourceStream = [System.IO.File]::OpenRead($file.FilePath)
                try {
                    $sourceStream.CopyTo($destinationStream)
                }
                finally {
                    $sourceStream.Dispose()
                }
            }
            finally {
                $destinationStream.Dispose()
            }
        }

        $outputArchive.Dispose()
        $outputArchive = $null
        $outputStream = $null
        $sourceArchive.Dispose()
        $sourceArchive = $null
        [System.IO.File]::Move($temporaryArchivePath, $solutionFilePath, $true)
        Write-Host "Patched Code App '$appDisplayName' into solution '$SolutionName'."
    }
    finally {
        if ($null -ne $outputArchive) {
            $outputArchive.Dispose()
        }
        if ($null -ne $outputStream) {
            $outputStream.Dispose()
        }
        if ($null -ne $sourceArchive) {
            $sourceArchive.Dispose()
        }
        if (Test-Path -LiteralPath $temporaryArchivePath -PathType Leaf) {
            Remove-Item -LiteralPath $temporaryArchivePath -Force
        }
    }
}

function Get-AlmGitLabOidcToken {
    <#
    .SYNOPSIS
        Returns the GitLab CI OIDC token available to the current job.
    .DESCRIPTION
        Reads the token variable named by ALM_OIDC_TOKEN (configured through GitLab
        id_tokens), then the legacy CI_JOB_JWT_V2 and CI_JOB_JWT variables. Returns
        an empty string when no token is available.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    foreach ($name in @('ALM_OIDC_TOKEN', 'CI_JOB_JWT_V2', 'CI_JOB_JWT')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim() }
    }
    return ''
}

function Initialize-AlmGitLabFederatedTokenFile {
    <#
    .SYNOPSIS
        Materializes a GitLab OIDC token into AZURE_FEDERATED_TOKEN_FILE for Azure libraries.
    .DESCRIPTION
        Azure CLI, Az PowerShell, PAC CLI, Fabric CLI and PnP.PowerShell read a
        federated token from AZURE_FEDERATED_TOKEN_FILE. GitLab exposes the token as
        an environment variable, so this helper writes it to a temporary file readable
        only by the current user, sets AZURE_FEDERATED_TOKEN_FILE when no existing
        token file is configured and returns the token file path, or an empty string
        when no GitLab token exists. Clear-AlmGitLabFederatedTokenFile removes the
        materialized token when the job finishes.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $existing = [Environment]::GetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE')
    if (-not [string]::IsNullOrWhiteSpace($existing) -and (Test-Path -LiteralPath $existing -PathType Leaf)) {
        return $existing
    }
    $token = Get-AlmGitLabOidcToken
    if ([string]::IsNullOrWhiteSpace($token)) { return '' }
    $tokenPath = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-gitlab-oidc-$([guid]::NewGuid().ToString('n')).token"
    [System.IO.File]::WriteAllText($tokenPath, $token, [System.Text.UTF8Encoding]::new($false))
    if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
        # chmod works with the PowerShell 7.2 /.NET 6 runtime that pipeline jobs may use.
        $chmod = Get-Command -Name chmod -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $chmod) {
            Remove-Item -LiteralPath $tokenPath -Force -ErrorAction SilentlyContinue
            throw 'The chmod command is required to restrict the temporary GitLab federated token file.'
        }
        & $chmod.Source 600 $tokenPath
        if ($LASTEXITCODE -ne 0) {
            Remove-Item -LiteralPath $tokenPath -Force -ErrorAction SilentlyContinue
            throw "Could not restrict the temporary GitLab federated token file with chmod (exit code $LASTEXITCODE)."
        }
    }
    [Environment]::SetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE', $tokenPath)
    return $tokenPath
}

function Clear-AlmGitLabFederatedTokenFile {
    <#
    .SYNOPSIS
        Removes the temporary federated token file materialized for a GitLab job.
    .DESCRIPTION
        Deletes AZURE_FEDERATED_TOKEN_FILE only when it points at a file created by
        Initialize-AlmGitLabFederatedTokenFile in the current temporary directory, so
        runner-provided token files are left untouched. It also clears the variable.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Removes the current job process temporary credential file and environment variable before the job exits.')]
    param()

    $current = [Environment]::GetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE')
    if ([string]::IsNullOrWhiteSpace($current)) { return }
    $fileName = [System.IO.Path]::GetFileName($current)
    if ($fileName -notmatch '^alm4dataverse-gitlab-oidc-[0-9a-f]{32}\.token$') { return }
    $temporaryRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\', '/')
    $tokenDirectory = [System.IO.Path]::GetFullPath([System.IO.Path]::GetDirectoryName($current)).TrimEnd('\', '/')
    if ($tokenDirectory -ine $temporaryRoot) { return }
    if (Test-Path -LiteralPath $current -PathType Leaf) {
        Remove-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue
    }
    [Environment]::SetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE', $null)
}

function Get-AlmGitLabFederatedSubject {
    <#
    .SYNOPSIS
        Builds the branch-scoped GitLab OIDC subject claim for a project branch.
    .DESCRIPTION
        GitLab ID tokens always use project_path:<group/project>:ref_type:branch:ref:<branch>
        as the default sub claim, even when the job specifies an environment. The
        environment is a separate token claim, so federated credentials must match the
        branch subject while environment-scoped project variables select the identity.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$ProjectPath,
        [Parameter(Mandatory)][AllowEmptyString()][string]$BranchName
    )

    $project = $ProjectPath.Trim().Trim('/')
    if ([string]::IsNullOrWhiteSpace($project)) {
        throw 'A GitLab project path is required to build a federated identity subject.'
    }
    if ([string]::IsNullOrWhiteSpace($BranchName)) {
        throw 'A GitLab branch name is required to build a federated identity subject.'
    }
    return "project_path:${project}:ref_type:branch:ref:$($BranchName.Trim())"
}

function Resolve-AlmBuildBranch {
    <#
    .SYNOPSIS
        Resolves the branch whose settings and version a BUILD run should use.
    .DESCRIPTION
        Azure DevOps branch-policy validation runs check out a synthetic
        refs/pull/<id>/merge ref while the pull request's target branch owns the
        version line, validation map entry and baseline selector. GitLab merge
        request pipelines use refs/merge-requests/<id>/head or /merge with
        CI_MERGE_REQUEST_TARGET_BRANCH_NAME. For those runs this returns the target
        branch as a full refs/heads ref, accepting refs/heads/<name>, a bare <name>
        (GitHub or GitLab) and a merge-request target branch; other runs return the
        source branch unchanged so tag and other non-branch refs keep their existing
        versioning diagnostic. Unresolved $(...) macro text and blank values count as
        unavailable. A pull-request ref without a usable target branch throws because
        neither value then identifies branch settings.
    .OUTPUTS
        A refs/heads ref, or the unchanged source ref so callers can report it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyString()][string]$SourceBranch = '',
        [Parameter()][AllowEmptyString()][string]$TargetBranch = ''
    )

    # A missing Azure DevOps pre-defined variable expands to its literal macro,
    # which is not a value the run actually supplied.
    $source = $SourceBranch.Trim()
    if ($source -match '^\$\(.+\)$') {
        $source = ''
    }
    $target = $TargetBranch.Trim()
    if ($target -match '^\$\(.+\)$') {
        $target = ''
    }

    if ($source -match '^refs/pull/') {
        if ([string]::IsNullOrWhiteSpace($target)) {
            throw "Pull-request BUILD run '$source' has no target branch. Branch settings and versioning need System.PullRequest.TargetBranch to be set for the run."
        }
        if ($target -match '^refs/heads/(?<name>.+)$') {
            return "refs/heads/$($Matches.name)"
        }
        if ($target -match '^refs/') {
            throw "Pull-request BUILD target branch '$target' is not a refs/heads branch, so BUILD cannot select branch settings or a version."
        }

        return "refs/heads/$target"
    }
    if ($source -match '^refs/merge-requests/') {
        if ([string]::IsNullOrWhiteSpace($target)) {
            throw "Merge-request BUILD run '$source' has no target branch. Branch settings and versioning need CI_MERGE_REQUEST_TARGET_BRANCH_NAME to be set for the run."
        }
        if ($target -match '^refs/heads/(?<name>.+)$') {
            return "refs/heads/$($Matches.name)"
        }
        if ($target -match '^refs/') {
            throw "Merge-request BUILD target branch '$target' is not a refs/heads branch, so BUILD cannot select branch settings or a version."
        }

        return "refs/heads/$target"
    }

    return $source
}

function Resolve-AlmBranchBaseVersion {
    <#
    .SYNOPSIS
        Resolves a branch's configured MAJOR.MINOR without changing configuration.
    .DESCRIPTION
        Accepts a short branch name or refs/heads ref, rejecting other refs.
        Overrides match the full branch name case-sensitively; otherwise default
        is used. Invalid SemVer integers or Int32 overflow throw.
    .OUTPUTS
        Object with Major, Build, MajorMinor, BranchName and HasBranchOverride.
        Build deliberately holds the second configured component for Dataverse's
        Major.Minor.Build.Revision layout, not its mutable Minor counter.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config,

        [Parameter(Mandatory = $true)]
        [string]$BranchName
    )

    if (-not $Config.ContainsKey('buildVersion') -or $Config.buildVersion -isnot [hashtable]) {
        throw "BUILD version configuration is missing. Add buildVersion.default and buildVersion.branches to alm-config-defaults.psd1 or alm-config.psd1."
    }

    $versionConfig = $Config.buildVersion
    if (-not $versionConfig.ContainsKey('default')) {
        throw "BUILD version configuration is missing buildVersion.default in alm-config-defaults.psd1 or alm-config.psd1."
    }

    $branch = $BranchName.Trim()
    if ($branch -match '^refs/heads/(?<name>.+)$') {
        $branch = $Matches.name
    }
    elseif ($branch -match '^refs/') {
        throw "BUILD versioning requires a branch ref; '$BranchName' is not a refs/heads branch."
    }
    if ([string]::IsNullOrWhiteSpace($branch)) {
        throw 'BUILD versioning requires a non-empty source branch.'
    }

    $majorMinor = [string]$versionConfig.default
    $hasBranchOverride = $false
    if ($versionConfig.ContainsKey('branches')) {
        if ($versionConfig.branches -isnot [hashtable]) {
            throw 'buildVersion.branches must be a hashtable of full branch names to MAJOR.MINOR values.'
        }

        foreach ($configuredBranch in $versionConfig.branches.Keys) {
            if ([string]$configuredBranch -ceq $branch) {
                $majorMinor = [string]$versionConfig.branches[$configuredBranch]
                $hasBranchOverride = $true
                break
            }
        }
    }

    if ($majorMinor -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') {
        throw "Invalid MAJOR.MINOR value '$majorMinor' for branch '$branch'. Use two non-negative SemVer integers, for example '1.4'."
    }

    $versionParts = $majorMinor.Split('.')
    [int]$major = 0
    [int]$minor = 0
    if (-not [int]::TryParse($versionParts[0], [ref]$major) -or
        -not [int]::TryParse($versionParts[1], [ref]$minor)) {
        throw "Invalid MAJOR.MINOR value '$majorMinor' for branch '$branch'. Dataverse solution version components must fit in a 32-bit integer."
    }

    return [pscustomobject]@{
        Major      = $major
        Build      = $minor
        MajorMinor = $majorMinor
        BranchName = $branch
        HasBranchOverride = $hasBranchOverride
    }
}

function Invoke-AlmGitCommand {
    <#
    .SYNOPSIS
        Runs Git in a repository and returns ExitCode and combined Output text.
    .DESCRIPTION
        Missing Git throws; a nonzero Git exit code is returned rather than thrown
        so reservation callers can distinguish missing refs from command failures.
        Restores ErrorActionPreference after capturing stderr.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepositoryPath,

        [Parameter(Mandatory = $true)]
        [string[]]$Arguments
    )

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw 'Git is required to reserve Dataverse solution versions.'
    }

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& git -C $RepositoryPath @Arguments 2>&1)
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    [pscustomobject]@{
        ExitCode = $exitCode
        Output   = ($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    }
}

function Resolve-AlmDefaultBranchName {
    <#
    .SYNOPSIS
        Uses an explicit branch or queries origin's symbolic HEAD.
    .DESCRIPTION
        Strips refs/heads from explicit names and rejects other refs. Without an
        override, requires remote access and throws on lookup or parsing failure;
        it does not rely on a potentially stale local origin/HEAD.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepositoryPath,

        [string]$DefaultBranchName
    )

    if (-not [string]::IsNullOrWhiteSpace($DefaultBranchName)) {
        $branch = $DefaultBranchName.Trim()
        if ($branch -match '^refs/heads/(?<name>.+)$') {
            return $Matches.name
        }
        if ($branch -match '^refs/') {
            throw "Default branch '$DefaultBranchName' is not a refs/heads branch."
        }
        return $branch
    }

    $result = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('ls-remote', '--symref', 'origin', 'HEAD')
    if ($result.ExitCode -ne 0) {
        throw "Could not determine the repository default branch from origin/HEAD. $($result.Output)"
    }

    # Keep the symref parser line-oriented and accept Git's CRLF output on Windows.
    $match = [regex]::Match($result.Output, '(?m)^ref:[ \t]+refs/heads/(?<name>[^\t\r\n]+)[ \t]+HEAD\r?$')
    if (-not $match.Success) {
        throw "Could not determine the repository default branch from origin/HEAD. Output: $($result.Output)"
    }

    return $match.Groups['name'].Value
}

function Get-NextAlmSolutionVersion {
    <#
    .SYNOPSIS
        Advances a four-part Dataverse version while preserving Major and Build.
    .PARAMETER IsAdditive
        True increments Revision; false increments Minor and resets Revision.
        Incrementing a component beyond Int32.MaxValue throws.
    #>
    [CmdletBinding()]
    [OutputType([version])]
    param(
        [Parameter(Mandatory = $true)]
        [version]$Version,

        [Parameter(Mandatory = $true)]
        [bool]$IsAdditive
    )

    $minor = $Version.Minor
    $revision = $Version.Revision
    if ($IsAdditive) {
        if ($revision -ge [int]::MaxValue) {
            throw "Cannot increment solution revision beyond $([int]::MaxValue)."
        }
        $revision++
    }
    else {
        if ($minor -ge [int]::MaxValue) {
            throw "Cannot increment solution minor beyond $([int]::MaxValue)."
        }
        $minor++
        $revision = 0
    }

    return [version]::new($Version.Major, $minor, $Version.Build, $revision)
}

function Register-AlmSolutionVersion {
    <#
    .SYNOPSIS
        Reserves a solution version by pushing a unique lightweight tag to origin.
    .DESCRIPTION
        Tags point to local HEAD. Existing remote reservations advance the candidate
        using IsAdditive; success returns the reserved Version and keeps its local
        tag. A local-only collision, non-race push failure or exhausted attempts
        throws. This reserves the number before export updates Dataverse; it is not
        a transaction with the later environment update.
    .PARAMETER MaximumAttempts
        Maximum candidate attempts (1-1000), including remote collisions.
    #>
    [CmdletBinding()]
    [OutputType([version])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepositoryPath,

        [Parameter(Mandatory = $true)]
        [string]$SolutionName,

        [Parameter(Mandatory = $true)]
        [version]$Version,

        [Parameter(Mandatory = $true)]
        [bool]$IsAdditive,

        [ValidateRange(1, 1000)]
        [int]$MaximumAttempts = 100
    )

    $candidateVersion = $Version
    for ($attempt = 1; $attempt -le $MaximumAttempts; $attempt++) {
        $tagName = "alm4dv/solution-version/$SolutionName/$candidateVersion"
        $tagRef = "refs/tags/$tagName"
        $formatResult = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('check-ref-format', $tagRef)
        if ($formatResult.ExitCode -ne 0) {
            throw "Solution '$SolutionName' produced an invalid reservation tag '$tagName'. $($formatResult.Output)"
        }

        $remoteTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('ls-remote', '--refs', 'origin', $tagRef)
        if ($remoteTag.ExitCode -ne 0) {
            throw "Failed to check reservation tag '$tagName' on origin. $($remoteTag.Output)"
        }
        if (-not [string]::IsNullOrWhiteSpace($remoteTag.Output)) {
            Write-Host "[$SolutionName][Version] $candidateVersion is already reserved; selecting the next version."
            $candidateVersion = Get-NextAlmSolutionVersion -Version $candidateVersion -IsAdditive $IsAdditive
            continue
        }

        $localTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('show-ref', '--verify', '--quiet', $tagRef)
        if ($localTag.ExitCode -eq 0) {
            throw "Local reservation tag '$tagName' exists but is not present on origin. Remove or reconcile that local tag before exporting."
        }
        if ($localTag.ExitCode -ne 1) {
            throw "Failed to check local reservation tag '$tagName'. $($localTag.Output)"
        }

        $createTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('tag', $tagName, 'HEAD')
        if ($createTag.ExitCode -ne 0) {
            throw "Failed to create local reservation tag '$tagName'. $($createTag.Output)"
        }

        $refSpec = "${tagRef}:$tagRef"
        $pushTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('push', 'origin', $refSpec)
        if ($pushTag.ExitCode -eq 0) {
            return $candidateVersion
        }

        # A rejected push is a race only if the remote now owns the reservation.
        # Remove our local attempt before retrying; do not hide authentication or transport errors.
        $deleteTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('tag', '-d', $tagName)
        if ($deleteTag.ExitCode -ne 0) {
            throw "Failed to remove local reservation tag '$tagName' after a rejected push. Push output: $($pushTag.Output). Cleanup output: $($deleteTag.Output)"
        }

        $remoteTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('ls-remote', '--refs', 'origin', $tagRef)
        if ($remoteTag.ExitCode -ne 0) {
            throw "Failed to verify reservation tag '$tagName' after a rejected push. Push output: $($pushTag.Output). Check output: $($remoteTag.Output)"
        }
        if (-not [string]::IsNullOrWhiteSpace($remoteTag.Output)) {
            Write-Host "[$SolutionName][Version] Another export reserved $candidateVersion concurrently; selecting the next version."
            $candidateVersion = Get-NextAlmSolutionVersion -Version $candidateVersion -IsAdditive $IsAdditive
            continue
        }

        throw "Failed to push reservation tag '$tagName'. $($pushTag.Output)"
    }

    throw "Could not reserve a solution version for '$SolutionName' after $MaximumAttempts attempts."
}

function Get-AlmSolutionPackageFingerprint {
    <#
    .SYNOPSIS
        Computes a stable fingerprint of one or more Dataverse solution ZIPs.
    .DESCRIPTION
        Hashes sorted archive entry paths, lengths and content hashes rather than
        ZIP bytes, which can vary because of container metadata such as timestamps.
        Throws when a package is missing, unreadable or contains duplicate paths.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$PackagePaths
    )

    $records = [System.Collections.Generic.List[string]]::new()
    $sortedPackagePaths = [string[]]$PackagePaths
    [Array]::Sort($sortedPackagePaths, [System.StringComparer]::Ordinal)
    foreach ($packagePath in $sortedPackagePaths) {
        if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) {
            throw "Solution package not found while checking version collisions: $packagePath"
        }

        $packageName = [System.IO.Path]::GetFileName($packagePath)
        $packageType = if ($packageName -match '(?i)_managed\.zip$') { 'Managed' } else { 'Unmanaged' }
        $archive = $null
        try {
            $archive = [System.IO.Compression.ZipFile]::OpenRead($packagePath)
            $entryNames = [System.Collections.Generic.List[string]]::new()
            $entriesByName = [System.Collections.Generic.Dictionary[string, System.IO.Compression.ZipArchiveEntry]]::new([System.StringComparer]::Ordinal)
            foreach ($entry in $archive.Entries) {
                if ($entriesByName.ContainsKey($entry.FullName)) {
                    throw "Solution package '$packagePath' contains duplicate entry '$($entry.FullName)'."
                }
                $entryNames.Add($entry.FullName)
                $entriesByName.Add($entry.FullName, $entry)
            }
            $sortedEntryNames = $entryNames.ToArray()
            [Array]::Sort($sortedEntryNames, [System.StringComparer]::Ordinal)
            foreach ($entryName in $sortedEntryNames) {
                $entry = $entriesByName[$entryName]
                if ($entry.FullName.EndsWith('/')) { continue }

                $entryStream = $null
                try {
                    $entryStream = $entry.Open()
                    $entryHash = [System.Security.Cryptography.SHA256]::HashData($entryStream)
                }
                finally {
                    if ($null -ne $entryStream) { $entryStream.Dispose() }
                }
                $records.Add("$packageType`0$($entry.FullName)`0$($entry.Length)`0$([Convert]::ToHexString($entryHash))")
            }
        }
        catch {
            throw "Could not fingerprint solution package '$packagePath'. $($_.Exception.Message)"
        }
        finally {
            if ($null -ne $archive) { $archive.Dispose() }
        }
    }

    if ($records.Count -eq 0) {
        throw 'Cannot fingerprint an empty set of solution package files.'
    }

    $canonicalContent = ConvertTo-Json -InputObject @($records.ToArray()) -Depth 2 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($canonicalContent)
    return [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
}

function Register-AlmSolutionContent {
    <#
    .SYNOPSIS
        Claims a solution version for a package fingerprint using an annotated Git tag.
    .DESCRIPTION
        A remote tag push atomically records the first package fingerprint for a
        solution/version pair. A later build may reuse that version only when its
        fingerprint matches. Existing unrecognized tags and Git failures throw.
    .PARAMETER MaximumAttempts
        Maximum attempts to publish or verify the content claim (1-1000).
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepositoryPath,

        [Parameter(Mandatory = $true)]
        [string]$SolutionName,

        [Parameter(Mandatory = $true)]
        [version]$Version,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[0-9a-f]{64}$')]
        [string]$Fingerprint,

        [ValidateRange(1, 1000)]
        [int]$MaximumAttempts = 3
    )

    $tagName = "alm4dv/solution-content/$($SolutionName.ToLowerInvariant())/$Version"
    $tagRef = "refs/tags/$tagName"
    $formatResult = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('check-ref-format', $tagRef)
    if ($formatResult.ExitCode -ne 0) {
        throw "Solution '$SolutionName' produced an invalid content-claim tag '$tagName'. $($formatResult.Output)"
    }

    $message = "ALM4Dataverse-Solution-Content-SHA256: $Fingerprint"
    for ($attempt = 1; $attempt -le $MaximumAttempts; $attempt++) {
        $remoteTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('ls-remote', '--refs', 'origin', $tagRef)
        if ($remoteTag.ExitCode -ne 0) {
            throw "Failed to check solution content claim '$tagName' on origin. $($remoteTag.Output)"
        }
        if (-not [string]::IsNullOrWhiteSpace($remoteTag.Output)) {
            $temporaryRef = "refs/alm4dv/content-check/$([guid]::NewGuid().ToString('N'))"
            try {
                $fetchTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('fetch', '--no-tags', 'origin', "${tagRef}:$temporaryRef")
                if ($fetchTag.ExitCode -ne 0) {
                    throw "Failed to fetch existing solution content claim '$tagName'. $($fetchTag.Output)"
                }
                $tagObjectType = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('cat-file', '-t', $temporaryRef)
                if ($tagObjectType.ExitCode -ne 0) {
                    throw "Failed to determine the object type for existing solution content claim '$tagName'. $($tagObjectType.Output)"
                }
                if ($tagObjectType.Output.Trim() -cne 'tag') {
                    throw "Existing solution content claim '$tagName' is not an annotated Git tag. Resolve the tag manually before rebuilding."
                }
                $tagContents = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('cat-file', '-p', $temporaryRef)
                if ($tagContents.ExitCode -ne 0) {
                    throw "Failed to read existing solution content claim '$tagName'. $($tagContents.Output)"
                }
                $existingFingerprint = [regex]::Match($tagContents.Output, '(?m)^ALM4Dataverse-Solution-Content-SHA256: (?<hash>[0-9a-f]{64})$')
                if (-not $existingFingerprint.Success) {
                    throw "Existing tag '$tagName' does not contain a recognized solution content fingerprint. Resolve the tag manually before rebuilding."
                }
                if ($existingFingerprint.Groups['hash'].Value -cne $Fingerprint) {
                    throw "Solution '$SolutionName' version $Version already identifies different package content (existing $($existingFingerprint.Groups['hash'].Value), current $Fingerprint). Increment the solution version before building."
                }
                Write-Host "[$SolutionName][Version] Version $Version is already associated with identical package content."
                return
            }
            finally {
                $deleteTemporaryRef = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('update-ref', '-d', $temporaryRef)
                if ($deleteTemporaryRef.ExitCode -notin @(0, 1)) {
                    throw "Failed to clean up temporary solution content ref '$temporaryRef'. $($deleteTemporaryRef.Output)"
                }
            }
        }

        $localTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('show-ref', '--verify', '--quiet', $tagRef)
        if ($localTag.ExitCode -eq 0) {
            throw "Local solution content tag '$tagName' exists but is not present on origin. Reconcile the local tag before building."
        }
        if ($localTag.ExitCode -ne 1) {
            throw "Failed to check local solution content tag '$tagName'. $($localTag.Output)"
        }

        $createTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @(
            '-c', 'user.name=ALM4Dataverse',
            '-c', 'user.email=alm4dataverse@users.noreply.github.com',
            'tag', '-a', $tagName, 'HEAD', '-m', $message
        )
        if ($createTag.ExitCode -ne 0) {
            throw "Failed to create solution content tag '$tagName'. $($createTag.Output)"
        }

        $pushTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('push', 'origin', "${tagRef}:$tagRef")
        if ($pushTag.ExitCode -eq 0) { return }

        $deleteTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('tag', '-d', $tagName)
        if ($deleteTag.ExitCode -ne 0) {
            throw "Failed to remove local solution content tag '$tagName' after a rejected push. Push output: $($pushTag.Output). Cleanup output: $($deleteTag.Output)"
        }

        $remoteTag = Invoke-AlmGitCommand -RepositoryPath $RepositoryPath -Arguments @('ls-remote', '--refs', 'origin', $tagRef)
        if ($remoteTag.ExitCode -ne 0) {
            throw "Failed to verify solution content tag '$tagName' after a rejected push. Push output: $($pushTag.Output). Check output: $($remoteTag.Output)"
        }
        if ([string]::IsNullOrWhiteSpace($remoteTag.Output)) {
            throw "Failed to push solution content tag '$tagName'. $($pushTag.Output)"
        }
    }

    throw "Could not verify solution content for '$SolutionName' version $Version after $MaximumAttempts attempts."
}

function Resolve-AlmBuildVersion {
    <#
    .SYNOPSIS
        Builds branch-suffixed SemVer and tag metadata from a CI run number.
    .DESCRIPTION
        Uses configured MAJOR.MINOR and a non-negative, unpadded numeric PATCH.
        The branch is lowercased and sanitized for prerelease syntax; the original
        normalized branch name is retained for identity comparisons. Invalid input
        throws. Provider labels the output and does not alter version arithmetic.
    .OUTPUTS
        Object with Version, TagName, BranchName, Provider and RunNumber.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config,

        [Parameter(Mandatory = $true)]
        [string]$BranchName,

        [Parameter(Mandatory = $true)]
        [string]$RunNumber,

        [Parameter(Mandatory = $true)]
        [ValidateSet('github', 'azdo', 'gitlab')]
        [string]$Provider
    )

    $branchBaseVersion = Resolve-AlmBranchBaseVersion -Config $Config -BranchName $BranchName
    $branch = $branchBaseVersion.BranchName
    $majorMinor = $branchBaseVersion.MajorMinor

    if ($RunNumber -notmatch '^(0|[1-9][0-9]*)$') {
        throw "CI run number '$RunNumber' cannot be used as a SemVer PATCH value."
    }

    $branchIdentifier = $branch.ToLowerInvariant() -replace '[^a-z0-9-]+', '-'
    $branchIdentifier = $branchIdentifier -replace '-{2,}', '-'
    $branchIdentifier = $branchIdentifier.Trim('-')
    if ([string]::IsNullOrWhiteSpace($branchIdentifier)) {
        throw "Source branch '$branch' cannot be converted to a SemVer prerelease identifier."
    }
    if ($branchIdentifier -match '^0[0-9]+$') {
        $branchIdentifier = "b$branchIdentifier"
    }

    $version = "$majorMinor.$RunNumber-$branchIdentifier"
    return [pscustomobject]@{
        Version       = $version
        TagName       = "v$version"
        BranchName    = $branch
        Provider      = $Provider
        RunNumber     = $RunNumber
    }
}

function Write-AlmBuildVersionInfo {
    <#
    .SYNOPSIS
        Overwrites build-version.json in an existing artifacts directory.
    .DESCRIPTION
        Consumes Resolve-AlmBuildVersion's result and returns the metadata path.
        Requires a numeric RunId and full 40-hex SourceCommit, stored lowercase;
        invalid identity or a missing artifacts directory throws before writing.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ArtifactsPath,

        [Parameter(Mandatory = $true)]
        [psobject]$BuildVersion,

        [Parameter(Mandatory = $true)]
        [string]$RunId,

        [Parameter(Mandatory = $true)]
        [string]$SourceCommit
    )

    if ($RunId -notmatch '^[0-9]+$') {
        throw "Build run ID '$RunId' must contain only digits."
    }
    if ($SourceCommit -notmatch '^[0-9a-fA-F]{40}$') {
        throw "Source commit '$SourceCommit' must be a 40-character Git SHA."
    }
    if (-not (Test-Path -LiteralPath $ArtifactsPath -PathType Container)) {
        throw "Artifacts directory '$ArtifactsPath' does not exist."
    }

    $metadata = [ordered]@{
        version       = $BuildVersion.Version
        tag            = $BuildVersion.TagName
        branch         = $BuildVersion.BranchName
        provider       = $BuildVersion.Provider
        runNumber      = $BuildVersion.RunNumber
        runId          = $RunId
        sourceCommit   = $SourceCommit.ToLowerInvariant()
    }
    $metadataPath = Join-Path $ArtifactsPath 'build-version.json'
    Set-Content -LiteralPath $metadataPath -Value ($metadata | ConvertTo-Json) -Encoding utf8
    return $metadataPath
}

    function Initialize-PacAuthentication {
        <#
        .SYNOPSIS
            Creates or selects a PAC profile using a non-interactive pipeline identity.
        .DESCRIPTION
            Requires PAC on PATH and a non-interactive Azure identity context.
            Chooses the sign-in mode for the hosting pipeline: an explicit client-secret
            service principal, GitHub OIDC federation, Azure DevOps federation when no
            federated-token file is present, or managed identity / the ambient Default
            Azure Credential. When Url is provided, creates the profile for that
            environment and selects it as active.
            If profile creation fails, tries selection before validating auth who.
            Throws when neither setup path succeeds or identity validation fails.
        .PARAMETER Url
            Optional Dataverse environment URL to associate with and select in the PAC profile.
        .PARAMETER Quiet
            Suppresses auth who output, not group markers or authentication errors.
        #>
        param(
            [string]$ProfileName = 'ALM4Dataverse-SolutionCheck',
            [string]$Url = '',
            [switch]$Quiet
        )

        $pacCommand = Get-Command pac -ErrorAction SilentlyContinue
        if (-not $pacCommand) {
            throw "Power Apps CLI (pac) is not available on PATH. Ensure installdependencies.ps1 has run in this job before calling scripts that require PAC authentication."
        }

        $pacPath = $pacCommand.Source

        # PAC needs a non-interactive sign-in that matches the hosting pipeline.
        # GitHub OIDC has no Azure CLI sign-in or federated-token file in later steps,
        # so use PAC's GitHub federation switch; Azure DevOps without a federated-token
        # file uses its OIDC endpoint; an explicit client secret wins when supplied,
        # and managed identity / the ambient Azure credential is the fallback.
        # Credentials are never written to logs.
        $clientId = [System.Environment]::GetEnvironmentVariable('AZURE_CLIENT_ID')
        $tenantId = [System.Environment]::GetEnvironmentVariable('AZURE_TENANT_ID')
        $clientSecret = [System.Environment]::GetEnvironmentVariable('AZURE_CLIENT_SECRET')
        $gitLabTokenFile = Initialize-AlmGitLabFederatedTokenFile
        $createArgs = @('auth', 'create')
        $authenticationDescription = 'managed identity / Azure identity context'
        if (-not [string]::IsNullOrWhiteSpace($clientId) -and
            -not [string]::IsNullOrWhiteSpace($tenantId) -and
            -not [string]::IsNullOrWhiteSpace($clientSecret)) {
            $createArgs += @('--applicationId', $clientId, '--clientSecret', $clientSecret, '--tenant', $tenantId)
            $authenticationDescription = 'service principal with client secret'
        }
        elseif (-not [string]::IsNullOrWhiteSpace($clientId) -and
            -not [string]::IsNullOrWhiteSpace($tenantId) -and
            $env:GITHUB_ACTIONS -eq 'true') {
            $createArgs += @('--githubFederated', '--applicationId', $clientId, '--tenant', $tenantId)
            $authenticationDescription = 'GitHub federated service principal'
        }
        elseif (-not [string]::IsNullOrWhiteSpace($clientId) -and
            -not [string]::IsNullOrWhiteSpace($tenantId) -and
            $env:TF_BUILD -eq 'True' -and
            [string]::IsNullOrWhiteSpace($env:AZURE_FEDERATED_TOKEN_FILE)) {
            $createArgs += @('--azureDevOpsFederated', '--applicationId', $clientId, '--tenant', $tenantId)
            $authenticationDescription = 'Azure DevOps federated service principal'
        }
        elseif (-not [string]::IsNullOrWhiteSpace($clientId) -and
            -not [string]::IsNullOrWhiteSpace($tenantId) -and
            -not [string]::IsNullOrWhiteSpace($gitLabTokenFile)) {
            # PAC's managed identity mode uses DefaultAzureCredential, which reads
            # AZURE_FEDERATED_TOKEN_FILE materialized from the GitLab id_token.
            $createArgs += '--managedIdentity'
            $authenticationDescription = 'GitLab federated service principal'
        }
        else {
            $createArgs += '--managedIdentity'
        }
        $createArgs += @('--name', $ProfileName)
        $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
        if ($cloud.PacCloud -ne 'Public') {
            $createArgs += @('--cloud', $cloud.PacCloud)
        }
        if (-not [string]::IsNullOrWhiteSpace($Url)) {
            $createArgs += @('--environment', $Url)
        }

        Start-AlmCiGroup "Authenticating Power Apps CLI using $authenticationDescription"
        $createOutput = @(& $pacPath @createArgs 2>&1)
        $createExitCode = $LASTEXITCODE

        if ($createExitCode -ne 0) {
            $selectOutput = @(& $pacPath auth select --name $ProfileName 2>&1)
            $selectExitCode = $LASTEXITCODE

            if ($selectExitCode -ne 0) {
                $createText = ($createOutput | ForEach-Object { [string]$_ }) -join "`n"
                $selectText = ($selectOutput | ForEach-Object { [string]$_ }) -join "`n"
                throw @(
                    "Failed to establish PAC authentication using the existing Azure identity context.",
                    "Expected an existing non-interactive Azure sign-in context (for example Azure CLI, managed identity, or workload identity).",
                    "pac auth create output:",
                    $createText,
                    "pac auth select output:",
                    $selectText
                ) -join "`n"
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($Url)) {
            $environmentOutput = @(& $pacPath env select --environment $Url 2>&1)
            if ($LASTEXITCODE -ne 0) {
                $environmentText = ($environmentOutput | ForEach-Object { [string]$_ }) -join "`n"
                throw "PAC environment selection failed for '$Url'.`n$environmentText"
            }
        }

        $whoOutput = @(& $pacPath auth who 2>&1)
        if ($LASTEXITCODE -ne 0) {
            $whoText = ($whoOutput | ForEach-Object { [string]$_ }) -join "`n"
            throw "PAC authentication validation failed (pac auth who).`n$whoText"
        }

        if (-not $Quiet) {
            foreach ($line in $whoOutput) {
                Write-Host $line
            }
        }

        Stop-AlmCiGroup
    }

function ConvertTo-AlmDataTableName {
    <#
    .SYNOPSIS
        Validates a Dataverse table logical name used by a data entry.
    .DESCRIPTION
        Rejects blank names and characters outside the logical-name shape. The
        validated name becomes a default folder segment, so separators and dot
        segments cannot escape the data path.
    #>
    [OutputType([string])]
    param(
        [AllowEmptyString()][string]$TableName,
        [Parameter(Mandatory)][string]$EntryLabel
    )

    if ([string]::IsNullOrWhiteSpace($TableName)) {
        throw "Configuration data $EntryLabel must specify tableName or a fetchXml containing exactly one top-level <entity name='...'> element."
    }
    $trimmed = $TableName.Trim()
    if ($trimmed -notmatch '^[A-Za-z][A-Za-z0-9_]*$') {
        throw "Configuration data $EntryLabel has invalid tableName '$trimmed'. Use the table logical name, for example 'contoso_setting'."
    }
    return $trimmed
}

function ConvertTo-AlmDataPath {
    <#
    .SYNOPSIS
        Validates and normalizes a repository-relative configuration data folder.
    .DESCRIPTION
        Replaces backslashes with forward slashes and rejects rooted paths plus
        empty, '.' and '..' segments. Returns the normalized relative path used
        for both the source checkout and the build artifact.
    #>
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$EntryLabel
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "Configuration data $EntryLabel must have a non-empty path."
    }
    $normalized = $Path.Trim().Replace('\', '/').TrimEnd('/')
    if ([System.IO.Path]::IsPathRooted($normalized) -or $normalized -match '^[A-Za-z]:') {
        throw "Configuration data $EntryLabel path '$Path' must be relative to the repository or artifact root."
    }
    foreach ($segment in $normalized.Split('/')) {
        if ($segment -eq '' -or $segment -eq '.' -or $segment -eq '..') {
            throw "Configuration data $EntryLabel path '$Path' must not contain empty, '.' or '..' segments."
        }
    }
    return $normalized
}

function ConvertTo-AlmDataStringArray {
    <#
    .SYNOPSIS
        Normalizes a scalar or array property to a non-empty string array.
    .DESCRIPTION
        A single string becomes a one-item array. Null returns an empty array.
        Blank or non-string items fail so cmdlet errors point at configuration
        instead of a later parameter binding failure.
    #>
    [OutputType([string[]])]
    param(
        $Value,
        [Parameter(Mandatory)][string]$PropertyName,
        [Parameter(Mandatory)][string]$EntryLabel
    )

    if ($null -eq $Value) {
        return @()
    }
    if ($Value -is [string]) {
        $items = @($Value)
    }
    elseif ($Value -is [array]) {
        $items = @($Value)
    }
    else {
        throw "Configuration data $EntryLabel property '$PropertyName' must be a string or an array of strings."
    }
    foreach ($item in $items) {
        if ($item -isnot [string] -or [string]::IsNullOrWhiteSpace($item)) {
            throw "Configuration data $EntryLabel property '$PropertyName' must contain only non-empty strings."
        }
    }
    return ,[string[]]$items
}

function ConvertTo-AlmDataMatchOn {
    <#
    .SYNOPSIS
        Normalizes matchOn values to the String[][] shape required by the cmdlets.
    .DESCRIPTION
        A flat list of column names is one match set; nested lists are fallback
        sets tried in order. Explicit null returns null so the caller can omit
        MatchOn, while an empty array disables the idProperties-derived default.
    #>
    param(
        $Value,
        [Parameter(Mandatory)][string]$EntryLabel
    )

    if ($null -eq $Value) {
        return $null
    }
    if ($Value -is [string]) {
        $Value = @($Value)
    }
    if ($Value -isnot [array]) {
        throw "Configuration data $EntryLabel property 'matchOn' must be a column name, an array of column names, or an array of arrays of column names."
    }

    if ($Value.Count -eq 0) {
        return ,@()
    }

    $sets = [System.Collections.Generic.List[string[]]]::new()
    $hasNestedSet = @($Value | Where-Object { $_ -is [array] }).Count -gt 0
    if (-not $hasNestedSet) {
        foreach ($column in $Value) {
            if ($column -isnot [string] -or [string]::IsNullOrWhiteSpace($column)) {
                throw "Configuration data $EntryLabel property 'matchOn' must contain only non-empty column names."
            }
        }
        $sets.Add([string[]]@($Value))
    }
    else {
        foreach ($item in $Value) {
            if ($item -isnot [array]) {
                throw "Configuration data $EntryLabel property 'matchOn' mixes nested and flat match sets. Use either a flat column list or nested lists, not both."
            }
            $set = @($item)
            if ($set.Count -eq 0) {
                throw "Configuration data $EntryLabel property 'matchOn' must not contain an empty match set."
            }
            foreach ($column in $set) {
                if ($column -isnot [string] -or [string]::IsNullOrWhiteSpace($column)) {
                    throw "Configuration data $EntryLabel property 'matchOn' must contain only non-empty column names."
                }
            }
            $sets.Add([string[]]$set)
        }
    }

    return ,$sets.ToArray()
}

function ConvertTo-AlmDataParameterMap {
    <#
    .SYNOPSIS
        Copies a configured pass-through parameter map and rejects reserved keys.
    .DESCRIPTION
        Reserved keys are supplied by the data entry or by the runtime pipeline, so
        allowing them here would produce contradictory or ambiguous cmdlet calls.
        Values are copied without evaluation; scriptblocks resolve at execution.
    #>
    [OutputType([hashtable])]
    param(
        $Value,
        [Parameter(Mandatory)][string]$PropertyName,
        [Parameter(Mandatory)][string]$EntryLabel,
        [Parameter(Mandatory)][string[]]$ReservedKeys
    )

    $parameters = @{}
    if ($null -eq $Value) {
        return $parameters
    }
    if ($Value -isnot [System.Collections.IDictionary]) {
        throw "Configuration data $EntryLabel property '$PropertyName' must be a hashtable of cmdlet parameters."
    }
    foreach ($key in $Value.Keys) {
        $keyText = [string]$key
        $reservedKey = @($ReservedKeys | Where-Object { $_ -ieq $keyText })
        if ($reservedKey.Count -gt 0) {
            throw "Configuration data $EntryLabel property '$PropertyName' must not set the reserved parameter '$($reservedKey[0])'."
        }
        $parameters[$keyText] = $Value[$key]
    }
    return $parameters
}

function Resolve-AlmDataParameterValue {
    <#
    .SYNOPSIS
        Evaluates scriptblocks recursively inside a configured data parameter value.
    .DESCRIPTION
        Scriptblocks receive the deployment or export context and must emit one
        value. Hashtables and arrays keep their shape, and nested scriptblocks
        resolve the same way, so filters and pass-through parameters can compute
        values without a custom hook.
    #>
    param(
        $Value,
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][string]$EntryLabel,
        [Parameter(Mandatory)][string]$MapName
    )

    if ($Value -is [scriptblock]) {
        $output = @(& $Value $Context)
        if ($output.Count -eq 1 -and $output[0] -is [scriptblock]) {
            $output = @(& $output[0] $Context)
        }
        if ($output.Count -ne 1) {
            throw "Scriptblock for '$MapName' in configuration data $EntryLabel must emit exactly one value; emitted $($output.Count)."
        }
        return ,$output[0]
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $resolved = @{}
        foreach ($key in $Value.Keys) {
            $resolved[$key] = Resolve-AlmDataParameterValue -Value $Value[$key] -Context $Context -EntryLabel $EntryLabel -MapName "$MapName.$key"
        }
        return ,$resolved
    }
    if ($Value -is [array]) {
        $resolved = @(
            foreach ($item in $Value) {
                Resolve-AlmDataParameterValue -Value $item -Context $Context -EntryLabel $EntryLabel -MapName $MapName
            }
        )
        return ,$resolved
    }
    return $Value
}

function Resolve-AlmDataParameterMap {
    <#
    .SYNOPSIS
        Resolves every value in a data parameter map with the supplied context.
    #>
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Parameters,
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][string]$EntryLabel,
        [Parameter(Mandatory)][string]$MapName
    )

    $resolved = @{}
    foreach ($key in $Parameters.Keys) {
        $resolved[$key] = Resolve-AlmDataParameterValue -Value $Parameters[$key] -Context $Context -EntryLabel $EntryLabel -MapName "$MapName.$key"
    }
    return $resolved
}

function Get-AlmDataEntry {
    <#
    .SYNOPSIS
        Validates and normalizes the declarative 'data' configuration entries.
    .DESCRIPTION
        A missing or null data setting returns no entries. Each item is a table
        logical name string or a hashtable. Unknown properties fail so typos are
        visible before EXPORT, BUILD or DEPLOY starts. FetchXML entries own the
        entity, attributes, filters, links and order, so combining fetchXml with
        simple query properties fails instead of silently dropping them. tableName
        is inferred from a single top-level FetchXML entity and must match when
        both are supplied. Paths must be relative and unique. Returned entries
        keep export, deploy and delete parameter maps unresolved so scriptblocks
        can see the operation-specific context.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    .OUTPUTS
        Objects with TableName, Path, FetchXml, IdProperties, MatchOn, OnDelete,
        DeleteState, ExportParameters, DeployParameters and DeleteParameters.
    #>
    [OutputType([object[]])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    if (-not $Config.Contains('data') -or $null -eq $Config['data']) {
        return @()
    }
    if ($Config['data'] -isnot [array]) {
        throw 'The data setting must be an array of configuration data entries; wrap a single entry in @().'
    }

    $allowedKeys = @(
        'name', 'dependsOn', 'tableName', 'path', 'fetchXml', 'columns', 'excludeColumns',
        'filterValues', 'excludeFilterValues', 'excludeFilterOr', 'activeOnly', 'orderBy',
        'top', 'idProperties', 'matchOn', 'lookupColumns', 'ignoreProperties',
        'noUpdateColumns', 'noCreate', 'noUpdate', 'createOnly', 'upsert', 'onDelete',
        'deleteState', 'exportParameters', 'deployParameters', 'deleteParameters'
    )
    $fetchXmlConflictKeys = @('columns', 'excludeColumns', 'filterValues', 'excludeFilterValues', 'excludeFilterOr', 'activeOnly', 'orderBy', 'top')

    $entries = [System.Collections.Generic.List[object]]::new()
    $paths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    for ($index = 0; $index -lt $Config['data'].Count; $index++) {
        $item = $Config['data'][$index]
        $entryLabel = "entry $($index + 1)"
        if ($item -is [string]) {
            $item = @{ tableName = $item }
        }
        if ($item -isnot [System.Collections.IDictionary]) {
            throw "Configuration data $entryLabel must be a table name string or a hashtable."
        }

        $unknownKeys = @($item.Keys | Where-Object { [string]$_ -notin $allowedKeys })
        if ($unknownKeys.Count -gt 0) {
            throw "Configuration data $entryLabel has unknown properties: $($unknownKeys -join ', '). Supported properties: $($allowedKeys -join ', ')."
        }

        $fetchXml = ''
        if ($item.Contains('fetchXml') -and $null -ne $item['fetchXml']) {
            if ($item['fetchXml'] -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$item['fetchXml'])) {
                throw "Configuration data $entryLabel property 'fetchXml' must be a non-empty string."
            }
            $fetchXml = [string]$item['fetchXml']
        }

        $configuredTableName = ''
        if ($item.Contains('tableName') -and $null -ne $item['tableName']) {
            if ($item['tableName'] -isnot [string]) {
                throw "Configuration data $entryLabel property 'tableName' must be a string."
            }
            # A blank tableName defers to the FetchXML entity name.
            if (-not [string]::IsNullOrWhiteSpace($item['tableName'])) {
                $configuredTableName = ConvertTo-AlmDataTableName -TableName $item['tableName'] -EntryLabel $entryLabel
            }
        }

        if ($fetchXml) {
            $conflictingKeys = @($fetchXmlConflictKeys | Where-Object { $item.Contains($_) -and $null -ne $item[$_] })
            if ($conflictingKeys.Count -gt 0) {
                throw "Configuration data $entryLabel combines 'fetchXml' with simple query properties that FetchXML controls itself: $($conflictingKeys -join ', '). Express columns, filters and ordering inside the FetchXML."
            }
            try {
                [xml]$fetchDocument = $fetchXml
            }
            catch {
                throw "Configuration data $entryLabel property 'fetchXml' is not valid XML: $($_.Exception.Message)"
            }
            if ($fetchDocument.DocumentElement.LocalName -ne 'fetch') {
                throw "Configuration data $entryLabel property 'fetchXml' must have a <fetch> root element."
            }
            $entityElements = @($fetchDocument.DocumentElement.ChildNodes | Where-Object { $_.NodeType -eq 'Element' -and $_.LocalName -eq 'entity' })
            if ($entityElements.Count -ne 1) {
                throw "Configuration data $entryLabel property 'fetchXml' must contain exactly one top-level <entity> element; found $($entityElements.Count). Split multiple entities into separate data entries."
            }
            $fetchTableName = ConvertTo-AlmDataTableName -TableName ([string]$entityElements[0].GetAttribute('name')) -EntryLabel "$entryLabel fetchXml entity"
            if ($configuredTableName -and $configuredTableName -ine $fetchTableName) {
                throw "Configuration data $entryLabel tableName '$configuredTableName' does not match the fetchXml entity name '$fetchTableName'."
            }
            $configuredTableName = $fetchTableName
        }
        elseif (-not $configuredTableName) {
            throw "Configuration data $entryLabel must specify tableName or fetchXml."
        }

        $entryLabel = "'$configuredTableName' ($entryLabel)"
        $path = if ($item.Contains('path') -and $null -ne $item['path']) {
            if ($item['path'] -isnot [string]) {
                throw "Configuration data $entryLabel property 'path' must be a relative folder path string."
            }
            ConvertTo-AlmDataPath -Path $item['path'] -EntryLabel $entryLabel
        }
        else {
            "data/$configuredTableName"
        }
        if (-not $paths.Add($path)) {
            throw "Configuration data $entryLabel path '$path' is also used by another entry. Each entry needs its own folder."
        }

        $idProperties = @('Id')
        if ($item.Contains('idProperties') -and $null -ne $item['idProperties']) {
            $idProperties = ConvertTo-AlmDataStringArray -Value $item['idProperties'] -PropertyName 'idProperties' -EntryLabel $entryLabel
            if ($idProperties.Count -eq 0) {
                throw "Configuration data $entryLabel property 'idProperties' must contain at least one column name."
            }
        }

        $matchOn = $null
        if ($item.Contains('matchOn') -and $null -ne $item['matchOn']) {
            $matchOn = ConvertTo-AlmDataMatchOn -Value $item['matchOn'] -EntryLabel $entryLabel
        }
        elseif (@($idProperties | Where-Object { $_ -ine 'Id' }).Count -gt 0) {
            # A natural-key file name implies the same key must identify the target
            # record, otherwise re-deployments would create duplicates.
            $matchOn = ,[string[]]$idProperties
        }

        $exportParameters = @{}
        if ($item.Contains('columns') -and $null -ne $item['columns']) {
            $exportParameters['Columns'] = ConvertTo-AlmDataStringArray -Value $item['columns'] -PropertyName 'columns' -EntryLabel $entryLabel
        }
        if ($item.Contains('excludeColumns') -and $null -ne $item['excludeColumns']) {
            $exportParameters['ExcludeColumns'] = ConvertTo-AlmDataStringArray -Value $item['excludeColumns'] -PropertyName 'excludeColumns' -EntryLabel $entryLabel
        }
        if ($exportParameters.ContainsKey('Columns') -and $exportParameters.ContainsKey('ExcludeColumns')) {
            throw "Configuration data $entryLabel must not combine 'columns' with 'excludeColumns'; the export cmdlet ignores ExcludeColumns when Columns is supplied."
        }
        foreach ($filterKey in @('filterValues', 'excludeFilterValues')) {
            if (-not $item.Contains($filterKey) -or $null -eq $item[$filterKey]) {
                continue
            }
            $filterValue = $item[$filterKey]
            if ($filterValue -is [System.Collections.IDictionary]) {
                $filterItems = @($filterValue)
            }
            elseif ($filterValue -is [array]) {
                $filterItems = @($filterValue)
            }
            else {
                throw "Configuration data $entryLabel property '$filterKey' must be a hashtable or an array of hashtables."
            }
            foreach ($filterItem in $filterItems) {
                if ($filterItem -isnot [System.Collections.IDictionary]) {
                    throw "Configuration data $entryLabel property '$filterKey' must contain only hashtables."
                }
            }
            $parameterName = if ($filterKey -eq 'filterValues') { 'FilterValues' } else { 'ExcludeFilterValues' }
            $exportParameters[$parameterName] = $filterItems
        }
        if ($item.Contains('excludeFilterOr') -and $null -ne $item['excludeFilterOr']) {
            if ($item['excludeFilterOr'] -isnot [bool]) {
                throw "Configuration data $entryLabel property 'excludeFilterOr' must be `$true or `$false."
            }
            $exportParameters['ExcludeFilterOr'] = $item['excludeFilterOr']
        }
        if ($item.Contains('activeOnly') -and $null -ne $item['activeOnly']) {
            if ($item['activeOnly'] -isnot [bool]) {
                throw "Configuration data $entryLabel property 'activeOnly' must be `$true or `$false."
            }
            $exportParameters['ActiveOnly'] = $item['activeOnly']
        }
        if ($item.Contains('orderBy') -and $null -ne $item['orderBy']) {
            $exportParameters['OrderBy'] = ConvertTo-AlmDataStringArray -Value $item['orderBy'] -PropertyName 'orderBy' -EntryLabel $entryLabel
        }
        if ($item.Contains('top') -and $null -ne $item['top']) {
            if ($item['top'] -isnot [int] -or $item['top'] -lt 1) {
                throw "Configuration data $entryLabel property 'top' must be a positive integer."
            }
            $exportParameters['Top'] = $item['top']
        }

        $deployParameters = @{}
        foreach ($booleanKey in @('noCreate', 'noUpdate', 'createOnly', 'upsert')) {
            if ($item.Contains($booleanKey) -and $null -ne $item[$booleanKey]) {
                if ($item[$booleanKey] -isnot [bool]) {
                    throw "Configuration data $entryLabel property '$booleanKey' must be `$true or `$false."
                }
                if ($item[$booleanKey]) {
                    $parameterName = @{ noCreate = 'NoCreate'; noUpdate = 'NoUpdate'; createOnly = 'CreateOnly'; upsert = 'Upsert' }[$booleanKey]
                    $deployParameters[$parameterName] = $true
                }
            }
        }
        if ($deployParameters.ContainsKey('Upsert')) {
            if ($deployParameters.ContainsKey('CreateOnly') -or $deployParameters.ContainsKey('NoCreate') -or $deployParameters.ContainsKey('NoUpdate')) {
                throw "Configuration data $entryLabel must not combine 'upsert' with createOnly, noCreate or noUpdate."
            }
            if ($null -eq $matchOn -or @($matchOn).Count -eq 0) {
                throw "Configuration data $entryLabel requires matchOn when 'upsert' is enabled; Upsert needs a table alternate key."
            }
            if (@($matchOn).Count -gt 1) {
                throw "Configuration data $entryLabel property 'matchOn' must be a single match set when 'upsert' is enabled."
            }
        }
        if ($deployParameters.ContainsKey('CreateOnly') -and ($deployParameters.ContainsKey('NoCreate') -or $deployParameters.ContainsKey('NoUpdate'))) {
            throw "Configuration data $entryLabel must not combine 'createOnly' with noCreate or noUpdate."
        }
        if ($item.Contains('lookupColumns') -and $null -ne $item['lookupColumns']) {
            if ($item['lookupColumns'] -isnot [System.Collections.IDictionary]) {
                throw "Configuration data $entryLabel property 'lookupColumns' must be a hashtable."
            }
            $lookupColumns = @{}
            foreach ($key in $item['lookupColumns'].Keys) {
                $lookupColumns[[string]$key] = $item['lookupColumns'][$key]
            }
            $deployParameters['LookupColumns'] = $lookupColumns
        }
        if ($item.Contains('ignoreProperties') -and $null -ne $item['ignoreProperties']) {
            $deployParameters['IgnoreProperties'] = ConvertTo-AlmDataStringArray -Value $item['ignoreProperties'] -PropertyName 'ignoreProperties' -EntryLabel $entryLabel
        }
        if ($item.Contains('noUpdateColumns') -and $null -ne $item['noUpdateColumns']) {
            $deployParameters['NoUpdateColumns'] = ConvertTo-AlmDataStringArray -Value $item['noUpdateColumns'] -PropertyName 'noUpdateColumns' -EntryLabel $entryLabel
        }

        # File names and target matching read exported columns. Validate explicit
        # column lists; scriptblock values are resolved later and are not inspected.
        if (-not $fetchXml) {
            $identifyingColumns = [System.Collections.Generic.List[string]]::new()
            foreach ($column in @($idProperties)) {
                if ($column -ine 'Id' -and -not $identifyingColumns.Contains($column)) { $identifyingColumns.Add($column) }
            }
            if ($null -ne $matchOn) {
                foreach ($matchSet in @($matchOn)) {
                    foreach ($column in @($matchSet)) {
                        if ($column -ine 'Id' -and -not $identifyingColumns.Contains($column)) { $identifyingColumns.Add($column) }
                    }
                }
            }
            foreach ($columnListName in @('Columns', 'ExcludeColumns')) {
                if (-not $exportParameters.ContainsKey($columnListName)) { continue }
                $columnList = $exportParameters[$columnListName]
                if ($columnList -is [string]) { $columnList = @($columnList) }
                if ($columnList -isnot [array] -or @($columnList | Where-Object { $_ -isnot [string] }).Count -gt 0) { continue }
                # Get-DataverseRecord accepts a :Raw or :Display suffix; the
                # exported property keeps the plain logical name.
                $plainColumnList = @($columnList | ForEach-Object { $_ -replace ':(?i)(raw|display)$', '' })
                foreach ($column in $identifyingColumns) {
                    $isMissing = $columnListName -eq 'Columns' -and $column -notin $plainColumnList
                    $isExcluded = $columnListName -eq 'ExcludeColumns' -and $column -in $plainColumnList
                    if ($isMissing) {
                        throw "Configuration data $entryLabel property 'columns' must include column '$column' because idProperties or matchOn needs it."
                    }
                    if ($isExcluded) {
                        throw "Configuration data $entryLabel property 'excludeColumns' must not exclude column '$column' because idProperties or matchOn needs it."
                    }
                }
            }
        }

        $onDelete = 'delete'
        if ($item.Contains('onDelete') -and $null -ne $item['onDelete']) {
            if ($item['onDelete'] -is [scriptblock]) {
                $onDelete = $item['onDelete']
            }
            elseif ($item['onDelete'] -is [string] -and ([string]$item['onDelete']).Trim().ToLowerInvariant() -in @('delete', 'deactivate', 'none')) {
                $onDelete = ([string]$item['onDelete']).Trim().ToLowerInvariant()
            }
            else {
                throw "Configuration data $entryLabel property 'onDelete' must be 'delete', 'deactivate', 'none', or a scriptblock."
            }
        }

        $deleteState = @{ statecode = 1 }
        if ($item.Contains('deleteState') -and $null -ne $item['deleteState']) {
            if ($onDelete -ne 'deactivate') {
                throw "Configuration data $entryLabel property 'deleteState' is only used when 'onDelete' is 'deactivate'."
            }
            if ($item['deleteState'] -isnot [System.Collections.IDictionary]) {
                throw "Configuration data $entryLabel property 'deleteState' must be a hashtable of statecode/statuscode values."
            }
            $deleteState = @{}
            foreach ($key in $item['deleteState'].Keys) {
                $deleteState[[string]$key] = $item['deleteState'][$key]
            }
            if (-not $deleteState.ContainsKey('statecode') -and -not $deleteState.ContainsKey('statuscode')) {
                throw "Configuration data $entryLabel property 'deleteState' must set statecode, statuscode, or both."
            }
        }

        $jobName = $configuredTableName
        if ($item.Contains('name') -and $null -ne $item['name']) {
            if ($item['name'] -isnot [string] -or [string]::IsNullOrWhiteSpace($item['name'])) {
                throw "Configuration data $entryLabel property 'name' must be a non-empty string."
            }
            $jobName = $item['name'].Trim()
            if ($jobName -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]*$') {
                throw "Configuration data $entryLabel property 'name' '$jobName' may contain only letters, digits, '_', '.' and '-'."
            }
        }

        $dependsOnProvided = $false
        $explicitDependsOn = @()
        if ($item.Contains('dependsOn') -and $null -ne $item['dependsOn']) {
            $dependsOnProvided = $true
            $explicitDependsOn = ConvertTo-AlmDataStringArray -Value $item['dependsOn'] -PropertyName 'dependsOn' -EntryLabel $entryLabel
        }

        $entryExportParameters = ConvertTo-AlmDataParameterMap -Value $(if ($item.Contains('exportParameters')) { $item['exportParameters'] } else { $null }) -PropertyName 'exportParameters' -EntryLabel $entryLabel -ReservedKeys @('TableName', 'Connection', 'FetchXml')
        foreach ($key in $entryExportParameters.Keys) {
            $exportParameters[$key] = $entryExportParameters[$key]
        }
        if ($fetchXml) {
            $exportParameters['FetchXml'] = $fetchXml
        }

        $entryDeployParameters = ConvertTo-AlmDataParameterMap -Value $(if ($item.Contains('deployParameters')) { $item['deployParameters'] } else { $null }) -PropertyName 'deployParameters' -EntryLabel $entryLabel -ReservedKeys @('TableName', 'Connection', 'InputObject', 'Id')
        foreach ($key in $entryDeployParameters.Keys) {
            $deployParameters[$key] = $entryDeployParameters[$key]
        }

        $deleteParameters = ConvertTo-AlmDataParameterMap -Value $(if ($item.Contains('deleteParameters')) { $item['deleteParameters'] } else { $null }) -PropertyName 'deleteParameters' -EntryLabel $entryLabel -ReservedKeys @('TableName', 'Connection', 'InputObject', 'Id', 'IfExists')
        if ($null -ne $matchOn -and -not $deleteParameters.ContainsKey('MatchOn') -and -not $deployParameters.ContainsKey('MatchOn')) {
            $deleteParameters['MatchOn'] = $matchOn
        }
        elseif ($deployParameters.ContainsKey('MatchOn') -and -not $deleteParameters.ContainsKey('MatchOn')) {
            $deleteParameters['MatchOn'] = $deployParameters['MatchOn']
        }

        $entries.Add([pscustomobject]@{
            Name              = $jobName
            DependsOn         = @()
            DependsOnProvided = $dependsOnProvided
            PendingDependsOn  = @($explicitDependsOn)
            TableName         = $configuredTableName
            Path             = $path
            FetchXml         = $fetchXml
            IdProperties     = $idProperties
            MatchOn          = $matchOn
            OnDelete         = $onDelete
            DeleteState      = $deleteState
            ExportParameters = $exportParameters
            DeployParameters = $deployParameters
            DeleteParameters = $deleteParameters
        })
    }

    $entriesByName = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $entries) {
        if ($entriesByName.ContainsKey($entry.Name)) {
            throw "Configuration data job name '$($entry.Name)' is used more than once. Set a unique 'name' on entries that share a table."
        }
        $entriesByName[$entry.Name] = $entry
    }

    for ($entryIndex = 0; $entryIndex -lt $entries.Count; $entryIndex++) {
        $entry = $entries[$entryIndex]
        $requestedDependencies = if ($entry.DependsOnProvided) {
            @($entry.PendingDependsOn)
        }
        else {
            # No dependsOn keeps the historical behavior: every entry waits for the
            # entries listed before it, so the default plan remains fully serial.
            $previousNames = [System.Collections.Generic.List[string]]::new()
            for ($previousIndex = 0; $previousIndex -lt $entryIndex; $previousIndex++) {
                $previousNames.Add($entries[$previousIndex].Name)
            }
            $previousNames.ToArray()
        }

        $effectiveDependencies = [System.Collections.Generic.List[string]]::new()
        $seenDependencies = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($dependencyName in @($requestedDependencies)) {
            if ($dependencyName -match '^(?i)data:(.+)$') {
                $dataDependencyName = $Matches[1].Trim()
                if ($dataDependencyName -eq '*') {
                    if ($seenDependencies.Add('data:*')) { $effectiveDependencies.Add('data:*') }
                    continue
                }
                if ($dataDependencyName -ieq $entry.Name) {
                    throw "Configuration data job '$($entry.Name)' must not depend on itself."
                }
                if (-not $entriesByName.ContainsKey($dataDependencyName)) {
                    throw "Configuration data job '$($entry.Name)' depends on unknown job '$dataDependencyName'."
                }
                $canonicalName = $entriesByName[$dataDependencyName].Name
                if ($seenDependencies.Add($canonicalName)) {
                    $effectiveDependencies.Add($canonicalName)
                }
                continue
            }
            if ($dependencyName -match '^(?i)(phase|solution|module|sharepoint|codeSite|classicSite|cmrApp|hook):') {
                if ($seenDependencies.Add([string]$dependencyName)) {
                    $effectiveDependencies.Add([string]$dependencyName)
                }
                continue
            }
            if ($dependencyName -ieq $entry.Name) {
                throw "Configuration data job '$($entry.Name)' must not depend on itself."
            }
            if (-not $entriesByName.ContainsKey($dependencyName)) {
                throw "Configuration data job '$($entry.Name)' depends on unknown job '$dependencyName'. Use another entry's name or tableName."
            }
            if ($seenDependencies.Add($dependencyName)) {
                $effectiveDependencies.Add($entriesByName[$dependencyName].Name)
            }
        }
        $entry.DependsOn = $effectiveDependencies.ToArray()
    }

    # Kahn's algorithm detects cycles without relying on recursion depth. The
    # default chain cannot cycle, but explicit dependsOn can; expand data:* so
    # wildcard dependencies participate in cycle detection for EXPORT too.
    $allDataJobNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $entries) { $null = $allDataJobNames.Add($entry.Name) }
    $remainingNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $entries) { $null = $remainingNames.Add($entry.Name) }
    while ($remainingNames.Count -gt 0) {
        $resolvedAny = $false
        foreach ($entryName in @($remainingNames)) {
            $entry = $entriesByName[$entryName]
            $effectiveDataDependencies = @(Get-AlmDataJobDependencyList -DependsOn @($entry.DependsOn) -EntryName $entry.Name -EntryNames $allDataJobNames)
            $unresolvedDependencies = @($effectiveDataDependencies | Where-Object { $remainingNames.Contains($_) })
            if ($unresolvedDependencies.Count -eq 0) {
                $null = $remainingNames.Remove($entryName)
                $resolvedAny = $true
            }
        }
        if (-not $resolvedAny) {
            throw "Configuration data job dependencies contain a cycle involving: $((@($remainingNames) | Sort-Object) -join ', ')."
        }
    }

    return $entries.ToArray()
}

function Get-AlmDataJobDependencyList {
    <#
    .SYNOPSIS
        Expands data-job dependencies into canonical job names for scheduling.
    .DESCRIPTION
        Keeps dependencies on configured data jobs, expands data:* to every
        other configured data job and ignores deployment-only anchors that
        cannot schedule EXPORT or direct data deployment phases.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowNull()][AllowEmptyCollection()][string[]]$DependsOn = @(),
        [Parameter(Mandatory)][string]$EntryName,
        [Parameter(Mandatory)][System.Collections.Generic.HashSet[string]]$EntryNames
    )

    $result = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($dependency in @($DependsOn)) {
        if ([string]::IsNullOrWhiteSpace([string]$dependency)) { continue }
        $dependencyName = [string]$dependency
        if ($dependencyName -ieq 'data:*') {
            $matched = $false
            foreach ($candidate in $EntryNames) {
                if ($candidate -ieq $EntryName) { continue }
                $matched = $true
                if ($seen.Add($candidate)) { $result.Add($candidate) }
            }
            if (-not $matched) { throw "Dependency 'data:*' matches no configured deployment steps for '$EntryName'." }
            continue
        }
        if ($EntryNames.Contains($dependencyName) -and $seen.Add($dependencyName)) {
            $result.Add($dependencyName)
        }
    }
    return [string[]]@($result.ToArray())
}

function Get-AlmOperationTimeout {
    <#
    .SYNOPSIS
        Reads the shared operation timeout from configuration.
    .DESCRIPTION
        importTimeoutSeconds bounds each solution import and Dynamics 365 app
        installation and is also the bounded wait used by parallel export
        workers, hook workers, operation-budget waits and configuration-data
        workers. Missing, null or
        blank values use 10800 seconds (3 hours). Otherwise the value must be an
        integer from 1 to 2147483647.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    .PARAMETER DefaultSeconds
        Timeout used when the setting is absent or blank; defaults to 10800.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][ValidateRange(1, 2147483647)][int]$DefaultSeconds = 10800
    )

    $timeoutSeconds = $DefaultSeconds
    if ($Config.Contains('importTimeoutSeconds') -and $null -ne $Config['importTimeoutSeconds']) {
        $configured = $Config['importTimeoutSeconds']
        if (-not ($configured -is [string] -and [string]::IsNullOrWhiteSpace($configured))) {
            if ($configured -isnot [int] -or $configured -lt 1 -or $configured -gt 2147483647) {
                throw 'importTimeoutSeconds must be an integer between 1 and 2147483647.'
            }
            $timeoutSeconds = [int]$configured
        }
    }
    return $timeoutSeconds
}

function Get-AlmDataJobSetting {
    <#
    .SYNOPSIS
        Validates the data job scheduler setting.
    .DESCRIPTION
        Missing/null/empty values keep the default of two concurrent jobs. Values
        must be integers from 1 to 8; maxParallel = 1 forces sequential data jobs.
        Jobs only run concurrently when an entry supplies dependsOn; the default
        dependency chain remains serial regardless of this limit.
    #>
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    $settings = @{ maxParallel = 2 }
    if ($Config.Contains('dataJobs') -and $null -ne $Config['dataJobs']) {
        $configured = $Config['dataJobs']
        if ($configured -isnot [System.Collections.IDictionary]) {
            throw 'dataJobs must be a hashtable.'
        }
        if ($configured.Contains('maxParallel') -and $null -ne $configured['maxParallel']) {
            $value = $configured['maxParallel']
            if ($value -is [string] -and [string]::IsNullOrEmpty($value)) {
                # Keep the default for blank values, matching other settings.
            }
            else {
                $settings.maxParallel = $value
            }
        }
    }
    if ($settings.maxParallel -isnot [int] -or $settings.maxParallel -lt 1 -or $settings.maxParallel -gt 8) {
        throw 'dataJobs.maxParallel must be an integer between 1 and 8.'
    }
    return $settings
}

function Get-AlmDataConnectionClone {
    <#
    .SYNOPSIS
        Creates an independent Dataverse client for one parallel data job.
    .DESCRIPTION
        A null connection yields null so sequential or file-only jobs can run
        without one. A non-null connection must expose a one-argument Clone method,
        matching the parallel export scheduler. The caller owns and disposes the clone.
    #>
    param($Connection)

    if ($null -eq $Connection) {
        return $null
    }
    $cloneMethod = $Connection.GetType().GetMethods() | Where-Object {
        $_.Name -eq 'Clone' -and $_.GetParameters().Count -eq 1
    } | Select-Object -First 1
    if (-not $cloneMethod) {
        throw 'Data job parallelism requires a cloneable Dataverse connection. Set dataJobs.maxParallel = 1 to run data jobs sequentially.'
    }
    $clone = $cloneMethod.Invoke($Connection, [object[]]@($null))
    if ($null -eq $clone) {
        throw 'Dataverse connection cloning returned no client for a parallel data job.'
    }
    return ,$clone
}

function Invoke-AlmDataJobPhase {
    <#
    .SYNOPSIS
        Runs one data phase with dependency-aware in-process or parallel execution.
    .DESCRIPTION
        Jobs carry Name, DependsOn, DependsOnProvided, ForceSequential and Action.
        The default dependency chain is evaluated by Get-AlmDataEntry; this helper
        only schedules ready jobs. With explicit dependencies and maxParallel > 1,
        ready jobs run in thread jobs with cloned connections; otherwise every job
        runs in the current runspace in list order. Worker actions are recreated from
        their body in the worker runspace so they never execute against the caller's
        session state from another thread. ReverseDependencies inverts the edges for
        deletion, so dependents are removed before their dependencies.
        A failure stops pending work, removes jobs, disposes clones and throws;
        completed jobs are not rolled back. Teardown requests stop asynchronously
        and waits at most briefly; when a worker is still non-terminal, its cloned
        connection is retained instead of being disposed under the running worker.
    .PARAMETER Jobs
        Normalized job records. Action is called as & Action $Job $Connection.
    .PARAMETER Phase
        Log label: Export, Upsert or Delete.
    .PARAMETER MaxParallel
        Maximum concurrent jobs from dataJobs.maxParallel.
    .PARAMETER Connection
        Main connection or null; parallel jobs receive independent clones.
    .PARAMETER ModulePath
        Dataverse module imported by worker runspaces. Empty skips the import.
    .PARAMETER ReverseDependencies
        Schedules a job only after every job that depends on it (deletion order).
    .PARAMETER WaitTimeoutSeconds
        Maximum seconds to wait for the next active worker to finish before
        failing the phase. The bounded wait resets after each worker completion.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseUsingScopeModifierInNewRunspaces', '', Justification = 'Worker parameters are passed explicitly through Start-ThreadJob ArgumentList; using: would not bind them to the runspace local variables.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Jobs,
        [Parameter(Mandatory)][string]$Phase,
        [Parameter(Mandatory)][int]$MaxParallel,
        [AllowNull()]$Connection,
        [AllowEmptyString()][string]$ModulePath = '',
        [Parameter()][ValidateRange(1, 2147483647)][int]$WaitTimeoutSeconds = 10800,
        [switch]$ReverseDependencies
    )

    if ($Jobs.Count -eq 0) {
        return
    }

    if ($ReverseDependencies) {
        # Do not reuse the switch parameter's name for a local collection: the
        # parameter's [switch] type constraint would coerce the assignment.
        $reverseDependencyMap = @{}
        foreach ($task in $Jobs) {
            $reverseDependencyMap[$task.Name] = [System.Collections.Generic.List[string]]::new()
        }
        foreach ($task in $Jobs) {
            foreach ($dependencyName in @($task.DependsOn)) {
                $reverseDependencyMap[$dependencyName].Add($task.Name)
            }
        }
        foreach ($task in $Jobs) {
            $task | Add-Member -NotePropertyName PhaseDependsOn -NotePropertyValue $reverseDependencyMap[$task.Name].ToArray() -Force
        }
    }
    else {
        foreach ($task in $Jobs) {
            $task | Add-Member -NotePropertyName PhaseDependsOn -NotePropertyValue @($task.DependsOn) -Force
        }
    }

    $useWorkers = (
        $MaxParallel -gt 1 -and
        $Jobs.Count -gt 1 -and
        @($Jobs | Where-Object { $_.DependsOnProvided }).Count -gt 0 -and
        @($Jobs | Where-Object { $_.ForceSequential }).Count -eq 0
    )
    if ($useWorkers) {
        Get-Command Start-ThreadJob -ErrorAction Stop | Out-Null
    }

    $pending = [System.Collections.Generic.List[object]]::new()
    foreach ($task in $Jobs) { $pending.Add($task) }
    $completedNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $active = [System.Collections.Generic.List[object]]::new()
    $clones = [System.Collections.Generic.List[object]]::new()
    $mainConnection = $Connection
    $waitDeadline = $null

    try {
        while ($pending.Count -gt 0 -or $active.Count -gt 0) {
            $readyTasks = @($pending | Where-Object {
                @($_.PhaseDependsOn | Where-Object { -not $completedNames.Contains($_) }).Count -eq 0
            })

            if (-not $useWorkers) {
                if ($readyTasks.Count -eq 0) {
                    throw "Configuration data $Phase jobs have no runnable job; check dependsOn for a cycle."
                }
                $task = $readyTasks[0]
                Start-AlmCiGroup "[Data:$Phase] $($task.Label)"
                & $task.Action $task $Connection
                $pending.Remove($task) | Out-Null
                $null = $completedNames.Add($task.Name)
                Stop-AlmCiGroup
                continue
            }

            while ($active.Count -lt $MaxParallel -and $readyTasks.Count -gt 0) {
                $task = $readyTasks[0]
                $readyTasks = @($readyTasks | Select-Object -Skip 1)
                if ($null -eq $mainConnection) {
                    $mainConnection = Get-DataverseConnection -GetDefault
                }
                if ($null -eq $mainConnection) {
                    throw 'Parallel data jobs require a default Dataverse connection.'
                }
                $client = Get-AlmDataConnectionClone -Connection $mainConnection
                if ($null -ne $client) { $clones.Add($client) }
                $threadJob = Start-ThreadJob -ArgumentList @($ModulePath, $client, $task) -ScriptBlock {
                    param($ModulePath, $Client, $Task)
                    $ErrorActionPreference = 'Stop'
                    if (-not [string]::IsNullOrWhiteSpace($ModulePath)) {
                        Import-Module $ModulePath
                    }
                    # A scriptblock keeps the session state where it was created, so invoking
                    # the caller's Action here would run it against the parent runspace from
                    # this worker thread and race the scheduler's variable scopes. Recreate
                    # the body so the action runs in the worker runspace.
                    $action = [scriptblock]::Create([string]$Task.Action)
                    & $action $Task $Client
                }
                $threadJob | Add-Member -NotePropertyName AlmDataName -NotePropertyValue $task.Name
                $pending.Remove($task) | Out-Null
                $active.Add([pscustomobject]@{ Task = $task; Job = $threadJob })
                Write-Host "[$Phase] Started data job '$($task.Name)' (pid $($threadJob.Id))."
            }

            if ($active.Count -eq 0) {
                throw "Configuration data $Phase jobs have no runnable job; check dependsOn for a cycle."
            }

            if ($null -eq $waitDeadline) {
                $waitDeadline = [DateTime]::UtcNow.AddSeconds($WaitTimeoutSeconds)
            }
            $remainingMilliseconds = ($waitDeadline - [DateTime]::UtcNow).TotalMilliseconds
            if ($remainingMilliseconds -le 0) {
                $activeDescription = (@($active | ForEach-Object { "'$($_.Task.Name)' ($($_.Job.State))" }) -join ', ')
                throw "Configuration data $Phase jobs timed out after $WaitTimeoutSeconds seconds waiting for worker completion. Active jobs: $activeDescription."
            }
            # PowerShell's Wait-Job converts seconds to milliseconds in a 32-bit
            # value, so clamp very large configured timeouts to under 24.8 days
            # and keep waiting in chunks until the real deadline.
            $maxWaitJobSeconds = [int][Math]::Floor([double][int]::MaxValue / 1000)
            $remainingSeconds = [int][Math]::Min([double]$maxWaitJobSeconds, [Math]::Max(1.0, [Math]::Ceiling($remainingMilliseconds / 1000)))
            $finishedJob = Wait-Job -Job @($active | ForEach-Object { $_.Job }) -Any -Timeout $remainingSeconds
            if ($null -eq $finishedJob) {
                if ([DateTime]::UtcNow -lt $waitDeadline) { continue }
                $activeDescription = (@($active | ForEach-Object { "'$($_.Task.Name)' ($($_.Job.State))" }) -join ', ')
                throw "Configuration data $Phase jobs timed out after $WaitTimeoutSeconds seconds waiting for worker completion. Active jobs: $activeDescription."
            }
            $waitDeadline = $null
            $activeEntry = $active | Where-Object { $_.Job.Id -eq $finishedJob.Id } | Select-Object -First 1
            $jobOutput = @(Receive-Job -Job $finishedJob -ErrorAction Continue *>&1)
            $jobError = @($jobOutput | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
            $details = @($jobOutput | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { [string]$_ })
            if ($finishedJob.State -ne 'Completed' -or $jobError.Count -gt 0) {
                $failureDetail = (@($jobError + $details) | ForEach-Object { [string]$_ } | Where-Object { $_ }) -join [Environment]::NewLine
                throw "Configuration data $Phase job '$($activeEntry.Task.Name)' failed.$([Environment]::NewLine)$failureDetail"
            }
            foreach ($line in $details) { Write-Host "[$Phase][$($activeEntry.Task.Name)] $line" }
            Remove-Job -Job $finishedJob -Force -ErrorAction SilentlyContinue
            $active.Remove($activeEntry) | Out-Null
            $null = $completedNames.Add($activeEntry.Task.Name)
            Write-Host "[$Phase] Completed data job '$($activeEntry.Task.Name)'."
        }
    }
    finally {
        try {
            foreach ($activeEntry in @($active)) {
                if ($activeEntry.Job.State -in @('Completed', 'Failed', 'Stopped')) { continue }
                $stopAsyncMethod = $null
                try {
                    $stopAsyncMethod = $activeEntry.Job.GetType().GetMethod('StopJobAsync', [Type[]]@())
                }
                catch {
                    Write-Host "Could not inspect stop support for data job '$($activeEntry.Task.Name)': $([string]$_)"
                }
                if ($null -ne $stopAsyncMethod) {
                    try {
                        # ThreadJob async stop avoids blocking cleanup on a worker
                        # stuck inside a non-interruptible .NET or native wait.
                        $activeEntry.Job.StopJobAsync($true, 'Configuration data phase stopped.')
                    }
                    catch {
                        Write-Host "Could not request stop for data job '$($activeEntry.Task.Name)': $([string]$_)"
                    }
                }
                else {
                    try { Stop-Job -Job $activeEntry.Job -ErrorAction SilentlyContinue }
                    catch { Write-Host "Could not stop data job '$($activeEntry.Task.Name)': $([string]$_)" }
                }
            }
            $runningJobs = @($active | ForEach-Object { $_.Job } | Where-Object { $_.State -notin @('Completed', 'Failed', 'Stopped') })
            if ($runningJobs.Count -gt 0) {
                try { $null = Wait-Job -Job $runningJobs -Timeout 1 -ErrorAction SilentlyContinue }
                catch { Write-Host "Waiting for stopped data jobs failed: $([string]$_)" }
            }
            foreach ($activeEntry in @($active)) {
                if ($activeEntry.Job.State -in @('Completed', 'Failed', 'Stopped')) {
                    try { Remove-Job -Job $activeEntry.Job -Force -ErrorAction SilentlyContinue }
                    catch { Write-Host "Could not remove data job '$($activeEntry.Task.Name)': $([string]$_)" }
                }
            }
        }
        finally {
            # Compute from active jobs in finally so a reflection or stop failure
            # before an earlier assignment cannot dispose a clone still in use.
            $stillRunning = @($active | Where-Object { $_.Job.State -notin @('Completed', 'Failed', 'Stopped') })
            if ($stillRunning.Count -eq 0) {
                foreach ($client in $clones) {
                    try { $client.Dispose() }
                    catch { Write-Host "Could not dispose a configuration data connection clone: $([string]$_)" }
                }
            }
        }
    }
}

function Invoke-AlmDataExport {
    <#
    .SYNOPSIS
        Exports configured configuration data tables to their JSON folders.
    .DESCRIPTION
        Runs before postExport so later hooks can post-process the files. Each
        entry queries with Get-DataverseRecord and writes through
        Set-DataverseRecordsFolder. ExportParameters scriptblocks are resolved
        before scheduling. Deletion markers are written unless onDelete is 'none'.
        Entries without dependsOn keep the historical serial order; explicit
        dependencies allow independent entries to run concurrently up to
        dataJobs.maxParallel. Errors stop EXPORT; folders written earlier are not
        rolled back.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    .PARAMETER BaseDirectory
        Repository checkout that receives the JSON folders.
    .PARAMETER AdditionalContext
        Export hook context merged into scriptblock context.
    .PARAMETER Connection
        Connection used for file-column downloads. Omitted value uses the default
        Dataverse connection.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$BaseDirectory,
        [hashtable]$AdditionalContext = @{},
        $Connection
    )

    $entries = @(Get-AlmDataEntry -Config $Config)
    if ($entries.Count -eq 0) {
        return
    }

    if ($null -eq $Connection) {
        $Connection = Get-DataverseConnection -GetDefault
    }

    $context = @{ HookType = 'postExport'; BaseDirectory = $BaseDirectory; Config = $Config }
    foreach ($key in $AdditionalContext.Keys) {
        $context[$key] = $AdditionalContext[$key]
    }

    $jobSettings = Get-AlmDataJobSetting -Config $Config
    $dataModule = Get-Module -Name 'Rnwood.Dataverse.Data.PowerShell' -ErrorAction SilentlyContinue | Select-Object -First 1
    $modulePath = if ($dataModule) { $dataModule.Path } else { '' }
    if ($jobSettings.maxParallel -gt 1 -and @($entries | Where-Object { $_.DependsOnProvided }).Count -gt 0 -and [string]::IsNullOrWhiteSpace($modulePath)) {
        throw 'Parallel data jobs require the Rnwood.Dataverse.Data.PowerShell module. Run installdependencies.ps1 or set dataJobs.maxParallel = 1.'
    }

    $exportAction = {
        param($Task, $Client)
        $parameters = @{}
        foreach ($key in $Task.Parameters.Keys) { $parameters[$key] = $Task.Parameters[$key] }
        if ($null -ne $Client) { $parameters['Connection'] = $Client }
        Get-DataverseRecord @parameters |
            Set-DataverseRecordsFolder -OutputPath $Task.OutputPath -Connection $Client -withdeletions:$Task.WithDeletions -idproperties $Task.IdProperties
    }

    Write-AlmCiSection 'Exporting configuration data'
    $entryNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $entries) { $null = $entryNames.Add($entry.Name) }
    $jobs = @(foreach ($entry in $entries) {
        $entryLabel = "'$($entry.Name)' ($($entry.Path))"
        $parameters = Resolve-AlmDataParameterMap -Parameters $entry.ExportParameters -Context $context -EntryLabel $entryLabel -MapName 'exportParameters'
        $hasFetchXml = $false
        foreach ($key in @($parameters.Keys)) {
            if ($key -eq 'FetchXml' -and -not [string]::IsNullOrWhiteSpace([string]$parameters[$key])) {
                $hasFetchXml = $true
                break
            }
        }
        if ($hasFetchXml) {
            # Get-DataverseRecord exposes FetchXml in a separate parameter set;
            # TableName is inferred from the query and cannot be supplied with it.
            $parameters.Remove('TableName')
        }
        elseif (-not $parameters.ContainsKey('TableName')) {
            $parameters['TableName'] = $entry.TableName
        }
        [pscustomobject]@{
            Name              = $entry.Name
            Label             = "Export configuration data $entryLabel"
            DependsOn         = @(Get-AlmDataJobDependencyList -DependsOn @($entry.DependsOn) -EntryName $entry.Name -EntryNames $entryNames)
            DependsOnProvided = [bool]$entry.DependsOnProvided
            ForceSequential   = $false
            Parameters        = $parameters
            OutputPath        = Join-Path $BaseDirectory $entry.Path
            WithDeletions     = ($entry.OnDelete -ne 'none')
            IdProperties      = @($entry.IdProperties)
            Action            = $exportAction
        }
    })
    $operationTimeoutSeconds = Get-AlmOperationTimeout -Config $Config
    Invoke-AlmDataJobPhase -Jobs $jobs -Phase 'Export' -MaxParallel $jobSettings.maxParallel -Connection $Connection -ModulePath $modulePath -WaitTimeoutSeconds $operationTimeoutSeconds
}

function Invoke-AlmDataDeploy {
    <#
    .SYNOPSIS
        Deploys configured configuration data folders to the connected environment.
    .DESCRIPTION
        Upserts entries in dependency order, then processes deletion markers with
        the dependency edges reversed so dependents are removed first. Missing
        folders are skipped, allowing a repository to configure data before its
        first export. A files subfolder is passed as FileDirectory so file-column
        attachments round-trip. onDelete selects logged deletion, deactivation or
        no processing; a scriptblock receives the deletion records, normalized
        entry and deployment context and forces that phase to run sequentially.
        Entries without dependsOn remain fully serial. Deployment is not transactional
        and does not roll back completed jobs.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    .PARAMETER BaseDirectory
        Artifact root containing the JSON folders.
    .PARAMETER AdditionalContext
        Deployment hook context merged into scriptblock context.
    .PARAMETER Entries
        Optional normalized data entries to deploy instead of resolving every
        configured entry. Used when the deployment plan has already selected an
        ordered subset for one phase; dependency edges outside this subset are assumed
        to have completed already.
    .PARAMETER Operation
        Selects the passes to run. All (default) upserts and then deletes in one call,
        Upsert runs only the upsert pass, and Delete runs only the deletion pass.
        Deployment uses Upsert at each plan position and one Delete pass with every
        entry in plan order, so deletion reversals apply across the whole plan rather
        than to each contiguous data batch. Direct callers that omit this parameter
        keep the original single-call behavior.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$BaseDirectory,
        [hashtable]$AdditionalContext = @{},
        [AllowNull()][AllowEmptyCollection()][object[]]$Entries = $null,
        [Parameter()][ValidateSet('All', 'Upsert', 'Delete')][string]$Operation = 'All'
    )

    if ($PSBoundParameters.ContainsKey('Entries')) {
        $entries = @($Entries)
    }
    else {
        $entries = @(Get-AlmDataEntry -Config $Config)
    }
    if ($entries.Count -eq 0) {
        return
    }
    $phaseEntryNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $entries) { $null = $phaseEntryNames.Add($entry.Name) }
    $phaseDependenciesByName = @{}
    foreach ($entry in $entries) {
        $phaseDependenciesByName[$entry.Name] = @(Get-AlmDataJobDependencyList -DependsOn @($entry.DependsOn) -EntryName $entry.Name -EntryNames $phaseEntryNames)
    }

    $context = @{ HookType = 'postDeploy'; BaseDirectory = $BaseDirectory; Config = $Config }
    foreach ($key in $AdditionalContext.Keys) {
        $context[$key] = $AdditionalContext[$key]
    }

    $jobSettings = Get-AlmDataJobSetting -Config $Config
    $dataModule = Get-Module -Name 'Rnwood.Dataverse.Data.PowerShell' -ErrorAction SilentlyContinue | Select-Object -First 1
    $modulePath = if ($dataModule) { $dataModule.Path } else { '' }
    if ($jobSettings.maxParallel -gt 1 -and @($entries | Where-Object { $_.DependsOnProvided }).Count -gt 0 -and [string]::IsNullOrWhiteSpace($modulePath)) {
        throw 'Parallel data jobs require the Rnwood.Dataverse.Data.PowerShell module. Run installdependencies.ps1 or set dataJobs.maxParallel = 1.'
    }

    $upsertAction = {
        param($Task, $Client)
        if (-not (Test-Path -LiteralPath $Task.InputPath -PathType Container)) {
            Write-Host "Configuration data folder not found; nothing to deploy: $($Task.InputPath)"
            return
        }
        $parameters = @{}
        foreach ($key in $Task.Parameters.Keys) { $parameters[$key] = $Task.Parameters[$key] }
        if ($null -ne $Client) { $parameters['Connection'] = $Client }
        Get-DataverseRecordsFolder -InputPath $Task.InputPath |
            Set-DataverseRecord @parameters -Verbose
    }

    $deleteAction = {
        param($Task, $Client)
        if ($Task.OnDeleteMode -eq 'none') {
            return
        }
        $deletionsPath = Join-Path $Task.InputPath 'deletions'
        if (-not (Test-Path -LiteralPath $deletionsPath -PathType Container)) {
            return
        }
        $records = @(Get-DataverseRecordsFolder -InputPath $Task.InputPath -deletions)
        if ($records.Count -eq 0) {
            return
        }
        if ($null -ne $Task.OnDeleteScript) {
            Write-Host "Processing $($records.Count) deletion marker(s) with the configured scriptblock."
            $scriptOutput = @(& $Task.OnDeleteScript $records $Task.Entry $Task.Context)
            # Imported PSD1 scriptblocks are wrapped; unwrap once like setting maps.
            if ($scriptOutput.Count -eq 1 -and $scriptOutput[0] -is [scriptblock]) {
                $null = & $scriptOutput[0] $records $Task.Entry $Task.Context
            }
            return
        }
        $parameters = @{}
        foreach ($key in $Task.Parameters.Keys) { $parameters[$key] = $Task.Parameters[$key] }
        if ($null -ne $Client) { $parameters['Connection'] = $Client }
        if ($Task.Deactivate) {
            Write-Host "Deactivating $($records.Count) removed record(s)."
            $parameters['NoCreate'] = $true
            $records | ForEach-Object {
                foreach ($key in $Task.State.Keys) {
                    $_ | Add-Member -NotePropertyName $key -NotePropertyValue $Task.State[$key] -Force
                }
                $_
            } | Set-DataverseRecord @parameters -Verbose
        }
        else {
            Write-Host "Deleting $($records.Count) removed record(s)."
            $records | Remove-DataverseRecord @parameters -IfExists -Verbose
        }
    }

    $operationTimeoutSeconds = Get-AlmOperationTimeout -Config $Config
    if ($Operation -in @('All', 'Upsert')) {
        Write-AlmCiSection 'Deploying configuration data'
        $upsertJobs = @(foreach ($entry in $entries) {
            $entryLabel = "'$($entry.Name)' ($($entry.Path))"
            $inputPath = Join-Path $BaseDirectory $entry.Path
            $parameters = Resolve-AlmDataParameterMap -Parameters $entry.DeployParameters -Context $context -EntryLabel $entryLabel -MapName 'deployParameters'
            if (-not $parameters.ContainsKey('TableName')) {
                $parameters['TableName'] = $entry.TableName
            }
            if ($null -ne $entry.MatchOn -and -not $parameters.ContainsKey('MatchOn')) {
                $parameters['MatchOn'] = $entry.MatchOn
            }
            $filesPath = Join-Path $inputPath 'files'
            if ((Test-Path -LiteralPath $filesPath -PathType Container) -and -not $parameters.ContainsKey('FileDirectory')) {
                $parameters['FileDirectory'] = $filesPath
            }
            [pscustomobject]@{
                Name              = $entry.Name
                Label             = "Upsert configuration data $entryLabel"
                DependsOn         = @($phaseDependenciesByName[$entry.Name])
                DependsOnProvided = [bool]$entry.DependsOnProvided
                ForceSequential   = $false
                InputPath         = $inputPath
                Parameters        = $parameters
                Action            = $upsertAction
            }
        })
        Invoke-AlmDataJobPhase -Jobs $upsertJobs -Phase 'Upsert' -MaxParallel $jobSettings.maxParallel -Connection $null -ModulePath $modulePath -WaitTimeoutSeconds $operationTimeoutSeconds
    }

    if ($Operation -in @('All', 'Delete')) {
        Write-AlmCiSection 'Processing configuration data deletions'
        $deleteJobs = @(foreach ($entry in $entries) {
            $entryLabel = "'$($entry.Name)' ($($entry.Path))"
            $inputPath = Join-Path $BaseDirectory $entry.Path
            $onDeleteScript = if ($entry.OnDelete -is [scriptblock]) { $entry.OnDelete } else { $null }
            $parameters = @{}
            $state = @{}
            if ($entry.OnDelete -in @('delete', 'deactivate')) {
                $parameters = Resolve-AlmDataParameterMap -Parameters $entry.DeleteParameters -Context $context -EntryLabel $entryLabel -MapName 'deleteParameters'
                if (-not $parameters.ContainsKey('TableName')) {
                    $parameters['TableName'] = $entry.TableName
                }
                if ($null -ne $entry.MatchOn -and -not $parameters.ContainsKey('MatchOn')) {
                    $parameters['MatchOn'] = $entry.MatchOn
                }
            }
            if ($entry.OnDelete -eq 'deactivate') {
                $state = Resolve-AlmDataParameterMap -Parameters $entry.DeleteState -Context $context -EntryLabel $entryLabel -MapName 'deleteState'
            }
            [pscustomobject]@{
                Name              = $entry.Name
                Label             = "Process removed records for configuration data $entryLabel"
                DependsOn         = @($phaseDependenciesByName[$entry.Name])
                DependsOnProvided = [bool]$entry.DependsOnProvided
                ForceSequential   = ($null -ne $onDeleteScript)
                InputPath         = $inputPath
                Parameters        = $parameters
                State             = $state
                Deactivate        = ($entry.OnDelete -eq 'deactivate')
                OnDeleteMode      = if ($entry.OnDelete -is [scriptblock]) { 'script' } else { $entry.OnDelete }
                OnDeleteScript    = $onDeleteScript
                Entry             = $entry
                Context           = $context
                Action            = $deleteAction
            }
        })
        Invoke-AlmDataJobPhase -Jobs $deleteJobs -Phase 'Delete' -MaxParallel $jobSettings.maxParallel -Connection $null -ModulePath $modulePath -WaitTimeoutSeconds $operationTimeoutSeconds -ReverseDependencies
    }
}

function Get-AlmHookEntries {
    <#
    .SYNOPSIS
        Normalizes one hook stage into ordered path entries.
    .DESCRIPTION
        Each hook entry is either a script path string, a legacy hashtable with a
        non-empty path and an optional Boolean skipWhenDataverseDisabled marker, or a
        named hashtable with name, script, optional dependsOn and optional
        skipWhenDataverseDisabled. String and legacy entries run in both Dataverse and
        Dataverse-independent modes. An entry marked skipWhenDataverseDisabled = $true
        is skipped when the repository sets requiresDataverse = $false instead of failing
        the run. Unsupported properties and invalid markers fail before a hook executes.
    .OUTPUTS
        System.Management.Automation.PSCustomObject[] with Path, Script, Name, DependsOn,
        ConfigIndex (zero-based original configured position) and SkipWhenDataverseDisabled.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the ordered hook entries for one stage as one collection.')]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$HookType
    )

    if (-not $Config.Contains('hooks') -or $Config['hooks'] -isnot [System.Collections.IDictionary] -or
        -not $Config['hooks'].Contains($HookType) -or $null -eq $Config['hooks'][$HookType]) {
        return @()
    }

    $entries = @(Get-AlmHookStageEntryOrder -Config $Config -HookType $HookType)
    $result = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $entries) {
        $result.Add([pscustomobject]@{
                Path                      = [string]$entry.Script
                Script                    = [string]$entry.Script
                Name                      = [string]$entry.Name
                DependsOn                 = @($entry.DependsOn)
                ConfigIndex               = [int]$entry.Index - 1
                SkipWhenDataverseDisabled = [bool]$entry.SkipWhenDataverseDisabled
            })
    }
    return [object[]]@($result.ToArray())
}

function Resolve-AlmHookPath {
    <#
    .SYNOPSIS
        Resolves one configured hook path using the shared [alm] root rule.
    .DESCRIPTION
        Replaces [alm] with the ALM4Dataverse repository root. Other relative paths
        stay relative to the caller's current location, matching Invoke-Hook and
        post-deployment verification hooks.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Path
    )

    $almRootPath = Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..' | Resolve-Path | Select-Object -ExpandProperty Path
    return $Path -replace '\[alm\]', $almRootPath
}

function Invoke-Hook {
    <#
    .SYNOPSIS
        Invokes a configured hook path or ordered list with a Context hashtable.
    .DESCRIPTION
        Missing/empty hook configuration is a no-op. Replaces [alm] in each path
        with this library's repository root; other relative paths use the caller's
        current location, not BaseDirectory. Hook entries marked
        skipWhenDataverseDisabled are skipped when requiresDataverse is false.
        AdditionalContext overwrites matching standard keys. Hook output flows
        through and missing scripts or failures stop execution; earlier hook side
        effects are not rolled back.
    .PARAMETER LogContext
        Controls diagnostic serialization of Context; disable for sensitive data.
    #>
    param(
        [string]$HookType,
        [string]$BaseDirectory,
        [Parameter(Mandatory = $true)]
        [hashtable]$Config,
        [hashtable]$AdditionalContext = @{},
        [bool]$LogContext = $true
    )

    $skipDataverseHooks = -not (Test-AlmRequiresDataverse -Config $Config)
    $hookEntries = @(Get-AlmHookStageEntryOrder -Config $Config -HookType $HookType)
    if ($hookEntries.Count -gt 0) {
        foreach ($hookEntry in $hookEntries) {
            $hook = [string]$hookEntry.Script
            if ($hookEntry.SkipWhenDataverseDisabled -and $skipDataverseHooks) {
                Write-Host "Skipping $HookType hook '$hook' because requiresDataverse is `$false and the hook is marked skipWhenDataverseDisabled."
                continue
            }
            $hookDisplay = if ([string]::IsNullOrWhiteSpace($hookEntry.Name)) { $hook } else { "$($hookEntry.Name): $hook" }
            Start-AlmCiGroup " Executing $HookType hook: $hookDisplay"

            # Hooks receive the same configuration object, not an isolated copy.
            $context = @{
                HookType      = $HookType
                BaseDirectory = $BaseDirectory
                Config        = $Config
            }
            if (-not [string]::IsNullOrWhiteSpace($hookEntry.Name)) {
                $context['StepName'] = [string]$hookEntry.Name
            }
            # Caller-supplied keys intentionally take precedence over the standard context.
            foreach ($key in $AdditionalContext.Keys) {
                $context[$key] = $AdditionalContext[$key]
            }

            # Replace [alm] placeholder with the absolute path of the ALM repo root
            $hookPath = Resolve-AlmHookPath -Path $hook

            if (Test-Path $hookPath) {

                if ($LogContext) {
                    $sanitizedLogContext = ConvertTo-AlmConfigLogValue -Value $context
                    Write-AlmCiDebug "Executing hook script at path: $hookPath with context: $($sanitizedLogContext | ConvertTo-Json -Depth 10)"
                }

                try {
                    & $hookPath -Context $context
                    if (-not $? ) { throw "Hook $hook failed" }
                } finally {
                    Stop-AlmCiGroup
                }

            }
            else {
                Write-AlmCiError "Hook script not found: $hookPath"
                Stop-AlmCiGroup
                throw "Hook script not found: $hookPath"
            }
        }
    }
}
