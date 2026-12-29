function Get-SetupRuntimeDependencyVersionError {
    <#
    .SYNOPSIS
        Returns why one runtime dependency version selector is invalid, or nothing.
    .DESCRIPTION
        Mirrors the selectors the pipeline dependency installer accepts. PAC CLI and
        PowerShell module versions also accept '' for the latest stable release and
        'prerelease' for the latest prerelease. Node.js accepts a major version or an
        exact major.minor.patch release. NuGet packages and module pins must be exact
        versions; wildcards and ranges are rejected before setup writes them.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('PacCliVersion', 'NodeVersion', 'AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion', 'ScriptDependency', 'NuGetDependency')][string]$Kind,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Value
    )

    $trimmed = if ($null -eq $Value) { '' } else { $Value.Trim() }
    switch ($Kind) {
        'PacCliVersion' {
            if ($trimmed -eq '' -or $trimmed -eq 'prerelease') { return $null }
            if ($trimmed -match '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?$') { return $null }
            return "PAC CLI version '$Value' is invalid. Use '' for the latest stable release, 'prerelease', or an exact version such as '2.17.1'."
        }
        'NodeVersion' {
            # The installer strips a leading v, so an existing hand-edited value with
            # one remains valid even though the editor writes the normalized form.
            $normalized = $trimmed -replace '^[vV]', ''
            if ($normalized -match '^\d+$' -or $normalized -match '^\d+\.\d+\.\d+$') { return $null }
            return "Node.js version '$Value' is invalid. Use a major version such as '26' or an exact version such as '26.0.0'."
        }
        { $_ -in @('AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion') } {
            if ($trimmed -match '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?$') { return $null }
            return "$Kind '$Value' is invalid. Use an exact semantic version such as '1.2.3'."
        }
        'ScriptDependency' {
            if ($trimmed -eq '' -or $trimmed -eq 'prerelease') { return $null }
            if ($trimmed -match '^\d+(?:\.\d+){1,3}(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?$') { return $null }
            return "PowerShell module version '$Value' is invalid. Use '' for the latest stable release, 'prerelease', or an exact version such as '2.12.1' or '1.0.0-beta.1'."
        }
        'NuGetDependency' {
            if ($trimmed -match '^\d+(?:\.\d+){1,3}(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?(?:\+[0-9A-Za-z][0-9A-Za-z\.-]*)?$') { return $null }
            return "NuGet package version '$Value' is invalid. Use an exact version such as '2.3.260'."
        }
    }
}

function ConvertTo-SetupRuntimeDependencyNumericVersion {
    # Returns the numeric part of an exact version for shared-default compatibility
    # checks. Selectors such as '' and 'prerelease' have no comparable numeric value.
    [CmdletBinding()]
    [OutputType([version])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    $numericPart = ($Value.Trim() -split '-', 2)[0]
    try {
        return [version]$numericPart
    }
    catch {
        return $null
    }
}

function ConvertTo-SetupRuntimeDependencyMap {
    <#
    .SYNOPSIS
        Reads one configured dependency map and records an invalid shape.
    .DESCRIPTION
        Keeps entry order and converts values to text because the runtime stringifies
        them. A non-hashtable value cannot be edited entry-by-entry, so it is replaced
        by an empty map and the error is reported until the editor writes a valid map.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()]$Value,
        [Parameter(Mandatory)][string]$Name
    )

    if ($null -eq $Value) {
        return [pscustomobject]@{ Entries = [ordered]@{}; ShapeError = '' }
    }
    if ($Value -isnot [System.Collections.IDictionary]) {
        return [pscustomobject]@{
            Entries    = [ordered]@{}
            ShapeError = "$Name must be a hashtable of names and exact versions."
        }
    }

    $entries = [ordered]@{}
    foreach ($key in $Value.Keys) {
        $entries[[string]$key] = if ($null -eq $Value[$key]) { '' } else { [string]$Value[$key] }
    }
    return [pscustomobject]@{ Entries = $entries; ShapeError = '' }
}

# Shared defaults already read in this setup session, by repository and reference.
$script:SetupSharedRuntimeDependencyDefaultsCache = @{}

function Get-SetupRuntimeDependencyDefaults {
    <#
    .SYNOPSIS
        Reads the shared runtime versions that an omitted application override inherits.
    .DESCRIPTION
        Parses the supplied text of alm-config-defaults.psd1, or loads the file from Path
        or the setup checkout. Guided setup supplies the text it read from the selected
        shared repository, because that version decides what the pipelines inherit. Setup
        treats a missing key in the application configuration as an inheritance; the
        defaults keep the effective values and power the reset actions. A missing file is
        reported through IsAvailable instead of failing the setup menu.
    .PARAMETER Path
        Explicit defaults file. Defaults to the setup checkout's file.
    .PARAMETER Content
        Text of alm-config-defaults.psd1. It is parsed as data and never executed; text
        that is not one valid data hashtable throws.
    .PARAMETER Source
        Where Content came from, for messages.
    .OUTPUTS
        The defaults. IsSourceSelected is always true here; it is false only while guided
        setup has no shared repository to read from.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete shared defaults set as one value.')]
    [CmdletBinding(DefaultParameterSetName = 'Path')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ParameterSetName = 'Path')][string]$Path,
        [Parameter(Mandatory, ParameterSetName = 'Content')][AllowEmptyString()][string]$Content,
        [Parameter(ParameterSetName = 'Content')][string]$Source = ''
    )

    $defaultsPath = if ($PSCmdlet.ParameterSetName -eq 'Content') {
        $Source
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Path)) {
        $Path
    }
    elseif ($script:SetupRepositoryRoot) {
        Join-Path $script:SetupRepositoryRoot 'alm-config-defaults.psd1'
    }
    else {
        $null
    }

    $defaults = [pscustomobject]@{
        SourcePath        = [string]$defaultsPath
        IsAvailable       = $false
        IsSourceSelected  = $true
        PacCliVersion     = ''
        NodeVersion       = ''
        AzureCliVersion   = ''
        BicepCliVersion   = ''
        TerraformCliVersion = ''
        CmrCliVersion      = ''
        CmrNodeVersion     = ''
        FabricCliVersion   = ''
        DataverseDependentModules = @()
        DataverseDependentPowerShellModules = @()
        ScriptDependencies = [ordered]@{}
        NuGetDependencies = [ordered]@{}
    }
    if ($PSCmdlet.ParameterSetName -eq 'Content') {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($Content.TrimStart([char]0xFEFF), [ref]$tokens, [ref]$parseErrors)
        $data = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $false)
        if (@($parseErrors).Count -gt 0 -or $null -eq $data) {
            throw 'alm-config-defaults.psd1 is not a valid PowerShell data file.'
        }
        # SafeGetValue rejects commands and expressions, so repository text cannot run code here.
        $config = $data.SafeGetValue()
    }
    elseif ([string]::IsNullOrWhiteSpace($defaultsPath) -or -not (Test-Path -LiteralPath $defaultsPath -PathType Leaf)) {
        return $defaults
    }
    else {
        $config = Import-PowerShellDataFile -LiteralPath $defaultsPath
    }

    if ($config.ContainsKey('pacCliVersion') -and $null -ne $config.pacCliVersion) {
        $defaults.PacCliVersion = [string]$config.pacCliVersion
    }
    if ($config.ContainsKey('nodeVersion') -and $null -ne $config.nodeVersion) {
        $defaults.NodeVersion = [string]$config.nodeVersion
    }
    if ($config.ContainsKey('cmrCliVersion') -and $null -ne $config.cmrCliVersion) {
        $defaults.CmrCliVersion = [string]$config.cmrCliVersion
    }
    if ($config.ContainsKey('cmrNodeVersion') -and $null -ne $config.cmrNodeVersion) {
        $defaults.CmrNodeVersion = [string]$config.cmrNodeVersion
    }
    if ($config.ContainsKey('fabricCliVersion') -and $null -ne $config.fabricCliVersion) {
        $defaults.FabricCliVersion = [string]$config.fabricCliVersion
    }
    if ($config.ContainsKey('dataverseDependentModules') -and $null -ne $config.dataverseDependentModules) {
        $defaults.DataverseDependentModules = @($config.dataverseDependentModules | ForEach-Object { [string]$_ })
    }
    if ($config.ContainsKey('dataverseDependentPowerShellModules') -and $null -ne $config.dataverseDependentPowerShellModules) {
        $defaults.DataverseDependentPowerShellModules = @($config.dataverseDependentPowerShellModules | ForEach-Object { [string]$_ })
    }
    foreach ($toolKey in @('azureCliVersion', 'bicepCliVersion', 'terraformCliVersion')) {
        if ($config.ContainsKey($toolKey) -and $null -ne $config[$toolKey]) {
            $propertyName = switch ($toolKey) {
                'azureCliVersion' { 'AzureCliVersion' }
                'bicepCliVersion' { 'BicepCliVersion' }
                'terraformCliVersion' { 'TerraformCliVersion' }
            }
            $defaults.$propertyName = [string]$config[$toolKey]
        }
    }
    if ($config.ContainsKey('scriptDependencies')) {
        $defaults.ScriptDependencies = (ConvertTo-SetupRuntimeDependencyMap -Value $config.scriptDependencies -Name 'scriptDependencies').Entries
    }
    if ($config.ContainsKey('nugetDependencies')) {
        $defaults.NuGetDependencies = (ConvertTo-SetupRuntimeDependencyMap -Value $config.nugetDependencies -Name 'nugetDependencies').Entries
    }
    $defaults.IsAvailable = $true
    return $defaults
}

function Get-SetupSharedRuntimeDependencyDefaults {
    <#
    .SYNOPSIS
        Reads the shared runtime versions from the selected shared repository and reference.
    .DESCRIPTION
        Menus ask for the defaults on every refresh, so a result is kept until CacheKey
        changes. A failed read is retried after a minute, which lets a corrected
        permission or reference clear the warning without restarting setup, and does not
        repeat a failing request for every menu row.
    .PARAMETER Source
        Repository and reference shown in the warning. Leave it empty while no shared
        repository is selected; there is nothing to read yet, so no warning is due.
    .PARAMETER CacheKey
        Identifies the repository, reference and anything else that changes the content.
    .PARAMETER ReadContent
        Returns the text of alm-config-defaults.psd1. An error or empty result means that
        the file is unavailable.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete shared defaults set as one value.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowEmptyString()][string]$Source = '',
        [Parameter()][AllowEmptyString()][string]$CacheKey = '',
        [Parameter()][AllowNull()][scriptblock]$ReadContent
    )

    if ([string]::IsNullOrWhiteSpace($Source)) {
        $unselected = Get-SetupRuntimeDependencyDefaults -Content '@{}'
        $unselected.IsAvailable = $false
        $unselected.IsSourceSelected = $false
        return $unselected
    }

    $cached = $script:SetupSharedRuntimeDependencyDefaultsCache[$CacheKey]
    if ($null -ne $cached -and ($cached.Defaults.IsAvailable -or $cached.ReadAt.AddMinutes(1) -gt [datetime]::UtcNow)) {
        return $cached.Defaults
    }

    try {
        $content = [string](& $ReadContent)
        if ([string]::IsNullOrWhiteSpace($content)) { throw 'The file was not found or is empty.' }
        $defaults = Get-SetupRuntimeDependencyDefaults -Content $content -Source $Source
    }
    catch {
        Write-Verbose "Could not read alm-config-defaults.psd1 from ${Source}: $($_.Exception.Message)"
        $defaults = Get-SetupRuntimeDependencyDefaults -Content '@{}' -Source $Source
        $defaults.IsAvailable = $false
    }
    $script:SetupSharedRuntimeDependencyDefaultsCache[$CacheKey] = [pscustomobject]@{
        Defaults = $defaults
        ReadAt   = [datetime]::UtcNow
    }
    return $defaults
}

function Get-SetupTemplateSourceDefaultsContent {
    <#
    .SYNOPSIS
        Reads alm-config-defaults.psd1 from the source that will seed an empty shared repository.
    .DESCRIPTION
        An empty shared repository has no files until Apply seeds it. TemplateRoot is the
        local copy of the seed source. Reference is read from its Git history when it
        exists there; otherwise the checked-out file is used.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$TemplateRoot,
        [Parameter()][AllowEmptyString()][string]$Reference = ''
    )

    if (-not [string]::IsNullOrWhiteSpace($Reference)) {
        $name = $Reference -replace '^refs/(heads|tags)/', ''
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            # A ref that is absent makes git write to stderr; the exit code decides what happens.
            $ErrorActionPreference = 'Continue'
            foreach ($candidate in @("refs/remotes/origin/$name", "refs/tags/$name", $name)) {
                $lines = @(& git -C $TemplateRoot show "${candidate}:alm-config-defaults.psd1" 2>$null)
                if ($LASTEXITCODE -eq 0) { return ($lines -join "`n") }
            }
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
    }
    return [System.IO.File]::ReadAllText((Join-Path $TemplateRoot 'alm-config-defaults.psd1'))
}

function Set-SetupRuntimeDependencyDefaultsReader {
    <#
    .SYNOPSIS
        Makes a wizard state's RuntimeDependencyDefaults follow the selected shared repository.
    .DESCRIPTION
        The shared repository and reference can change at any point in the wizard. A computed
        property means every menu, preview and publication reads the current selection, and no
        step has to remember to refresh a stored copy. Reader must return without throwing.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only the in-memory wizard state.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$WizardState,
        [Parameter(Mandatory)][scriptblock]$Reader
    )

    $WizardState | Add-Member -MemberType ScriptProperty -Name 'RuntimeDependencyDefaults' -Value $Reader -Force
}

function Get-SetupRuntimeDependencyConfiguration {
    <#
    .SYNOPSIS
        Reads the runtime dependency values from an imported alm-config.psd1 hashtable.
    .DESCRIPTION
        Returns explicit application values only. Null or missing scalar values mean
        the shared default applies; the reset actions restore that state. Every
        configured map entry is retained with its original text so an unrelated setup
        change never rewrites a hand-edited version.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $pacCliVersion = $null
    $nodeVersion = $null
    $toolVersions = @{}
    if ($Config) {
        if ($Config.Contains('pacCliVersion') -and $null -ne $Config['pacCliVersion']) {
            $pacCliVersion = [string]$Config['pacCliVersion']
        }
        if ($Config.Contains('nodeVersion') -and $null -ne $Config['nodeVersion']) {
            $nodeVersion = [string]$Config['nodeVersion']
        }
        foreach ($toolKey in @('azureCliVersion', 'bicepCliVersion', 'terraformCliVersion')) {
            if ($Config.Contains($toolKey) -and $null -ne $Config[$toolKey]) {
                $toolVersions[$toolKey.Substring(0,1).ToUpperInvariant() + $toolKey.Substring(1)] = [string]$Config[$toolKey]
            }
        }
    }

    $scriptDependencies = [ordered]@{}
    $scriptDependencyShapeError = ''
    $nugetDependencies = [ordered]@{}
    $nugetDependencyShapeError = ''
    if ($Config) {
        if ($Config.Contains('scriptDependencies')) {
            $scriptMap = ConvertTo-SetupRuntimeDependencyMap -Value $Config['scriptDependencies'] -Name 'scriptDependencies'
            $scriptDependencies = $scriptMap.Entries
            $scriptDependencyShapeError = $scriptMap.ShapeError
        }
        if ($Config.Contains('nugetDependencies')) {
            $nugetMap = ConvertTo-SetupRuntimeDependencyMap -Value $Config['nugetDependencies'] -Name 'nugetDependencies'
            $nugetDependencies = $nugetMap.Entries
            $nugetDependencyShapeError = $nugetMap.ShapeError
        }
    }

    return [pscustomobject]@{
        PacCliVersion                 = $pacCliVersion
        NodeVersion                   = $nodeVersion
        AzureCliVersion               = if ($toolVersions.ContainsKey('AzureCliVersion')) { $toolVersions['AzureCliVersion'] } else { $null }
        BicepCliVersion               = if ($toolVersions.ContainsKey('BicepCliVersion')) { $toolVersions['BicepCliVersion'] } else { $null }
        TerraformCliVersion           = if ($toolVersions.ContainsKey('TerraformCliVersion')) { $toolVersions['TerraformCliVersion'] } else { $null }
        ScriptDependencies            = $scriptDependencies
        NuGetDependencies             = $nugetDependencies
        ScriptDependenciesShapeError  = $scriptDependencyShapeError
        NuGetDependenciesShapeError   = $nugetDependencyShapeError
    }
}

function Copy-SetupRuntimeDependencyConfiguration {
    <#
    .SYNOPSIS
        Copies a dependency configuration so an editor can be compared with its input.
    .DESCRIPTION
        Scalars and map entries are copied into fresh ordered maps; the returned object
        shares no mutable state with the source.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)

    $scriptDependencies = [ordered]@{}
    foreach ($moduleName in $Configuration.ScriptDependencies.Keys) {
        $scriptDependencies[[string]$moduleName] = [string]$Configuration.ScriptDependencies[$moduleName]
    }
    $nugetDependencies = [ordered]@{}
    foreach ($packageId in $Configuration.NuGetDependencies.Keys) {
        $nugetDependencies[[string]$packageId] = [string]$Configuration.NuGetDependencies[$packageId]
    }
    return [pscustomobject]@{
        PacCliVersion                = $Configuration.PacCliVersion
        NodeVersion                  = $Configuration.NodeVersion
        AzureCliVersion              = $Configuration.AzureCliVersion
        BicepCliVersion              = $Configuration.BicepCliVersion
        TerraformCliVersion           = $Configuration.TerraformCliVersion
        ScriptDependencies           = $scriptDependencies
        NuGetDependencies            = $nugetDependencies
        ScriptDependenciesShapeError = [string]$Configuration.ScriptDependenciesShapeError
        NuGetDependenciesShapeError  = [string]$Configuration.NuGetDependenciesShapeError
    }
}

function Get-SetupRuntimeDependencyDefaultValue {
    # Case-insensitive lookup because module and package identifiers are compared
    # without regard to case by their installers.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Map,
        [Parameter(Mandatory)][string]$Name
    )

    foreach ($configuredName in $Map.Keys) {
        if ([string]$configuredName -ieq $Name) {
            return [string]$Map[$configuredName]
        }
    }
    return $null
}

function Get-SetupRuntimeDependencyIssue {
    <#
    .SYNOPSIS
        Validates runtime dependency selections and reports compatibility risks.
    .DESCRIPTION
        Errors stop setup because the pipeline installer rejects the same shape or
        selector. Lowering a shared module below its bundled minimum is an error
        because dependency installation fails that job. Compatibility advisories
        come from the shared ALM-003 rule in the configuration diagnostics
        catalogue so setup and BUILD apply the same rules and suppressions.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][pscustomobject]$Defaults,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    $defaultsAvailable = $null -ne $Defaults -and [bool]$Defaults.IsAvailable

    if (-not [string]::IsNullOrWhiteSpace([string]$Configuration.ScriptDependenciesShapeError)) {
        $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'scriptDependencies'; Message = [string]$Configuration.ScriptDependenciesShapeError })
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Configuration.NuGetDependenciesShapeError)) {
        $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'nugetDependencies'; Message = [string]$Configuration.NuGetDependenciesShapeError })
    }

    if ($null -ne $Configuration.PacCliVersion) {
        $versionError = Get-SetupRuntimeDependencyVersionError -Kind PacCliVersion -Value $Configuration.PacCliVersion
        if ($versionError) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'pacCliVersion'; Message = $versionError })
        }
    }

    if ($null -ne $Configuration.NodeVersion) {
        $versionError = Get-SetupRuntimeDependencyVersionError -Kind NodeVersion -Value $Configuration.NodeVersion
        if ($versionError) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'nodeVersion'; Message = $versionError })
        }
    }

    foreach ($tool in @(
            @{ Property = 'AzureCliVersion'; Key = 'azureCliVersion' }
            @{ Property = 'BicepCliVersion'; Key = 'bicepCliVersion' }
            @{ Property = 'TerraformCliVersion'; Key = 'terraformCliVersion' }
        )) {
        $value = $Configuration.($tool.Property)
        if ($null -ne $value) {
            $versionError = Get-SetupRuntimeDependencyVersionError -Kind $tool.Property -Value $value
            if ($versionError) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = $tool.Key; Message = $versionError })
            }
        }
    }

    $scriptDependencyNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($moduleName in $Configuration.ScriptDependencies.Keys) {
        $version = [string]$Configuration.ScriptDependencies[$moduleName]
        if ([string]::IsNullOrWhiteSpace([string]$moduleName)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'scriptDependencies'; Message = 'A PowerShell module dependency has an empty module name.' })
            continue
        }
        if (-not $scriptDependencyNames.Add([string]$moduleName)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'scriptDependencies'; Message = "PowerShell module '$moduleName' is listed more than once with different casing." })
            continue
        }

        $versionError = Get-SetupRuntimeDependencyVersionError -Kind ScriptDependency -Value $version
        if ($versionError) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'scriptDependencies'; Message = "Module '$moduleName': $versionError" })
            continue
        }
        if (-not $defaultsAvailable) { continue }

        $sharedVersion = Get-SetupRuntimeDependencyDefaultValue -Map $Defaults.ScriptDependencies -Name $moduleName
        if ($null -eq $sharedVersion) { continue }

        $sharedNumericVersion = ConvertTo-SetupRuntimeDependencyNumericVersion -Value $sharedVersion
        $configuredNumericVersion = ConvertTo-SetupRuntimeDependencyNumericVersion -Value $version
        if ($null -ne $sharedNumericVersion -and $null -ne $configuredNumericVersion -and $configuredNumericVersion -lt $sharedNumericVersion) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'scriptDependencies'; Message = "Module '$moduleName' is pinned to '$version', which is lower than the shared minimum '$sharedVersion'. Dependency installation fails when the installed version is below the shared default." })
        }
    }

    $nugetDependencyNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($packageId in $Configuration.NuGetDependencies.Keys) {
        $version = [string]$Configuration.NuGetDependencies[$packageId]
        if ([string]::IsNullOrWhiteSpace([string]$packageId)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'nugetDependencies'; Message = 'A NuGet dependency has an empty package identifier.' })
            continue
        }
        if ([string]$packageId -notmatch '^[A-Za-z0-9][A-Za-z0-9\._-]*$') {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'nugetDependencies'; Message = "NuGet package identifier '$packageId' must start with a letter or digit and contain only letters, digits, dots, underscores or hyphens." })
            continue
        }
        if (-not $nugetDependencyNames.Add([string]$packageId)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'nugetDependencies'; Message = "NuGet package '$packageId' is listed more than once with different casing." })
            continue
        }

        $versionError = Get-SetupRuntimeDependencyVersionError -Kind NuGetDependency -Value $version
        if ($versionError) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Key = 'nugetDependencies'; Message = "NuGet package '$packageId': $versionError" })
        }
    }

    if ($null -ne $Defaults -and (Get-OptionalObjectPropertyValue -InputObject $Defaults -PropertyName 'IsSourceSelected') -eq $false) {
        # No shared repository is selected yet, so there is nothing to compare or warn about.
    }
    elseif (-not $defaultsAvailable) {
        $diagnosticConfiguration = [ordered]@{ warningSuppressions = @($Suppressions) }
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $diagnosticConfiguration -RepositoryRoot '.' -Facts @{
                SharedDefaultsAvailable = $false
                SharedDefaultsSource    = [string](Get-OptionalObjectPropertyValue -InputObject $Defaults -PropertyName 'SourcePath')
            } |
                Where-Object { $_.Code -eq 'ALM-039' })
        foreach ($finding in $findings) {
            $issues.Add([pscustomobject]@{
                    Severity = 'Warning'
                    Code     = [string]$finding.Code
                    Key      = 'sharedDefaults'
                    Message  = [string]$finding.Message
                })
        }
    }
    else {
        $application = [ordered]@{}
        if ($null -ne $Configuration.PacCliVersion) { $application['pacCliVersion'] = [string]$Configuration.PacCliVersion }
        if ($null -ne $Configuration.NodeVersion) { $application['nodeVersion'] = [string]$Configuration.NodeVersion }
        foreach ($tool in @(
                @{ Property = 'AzureCliVersion'; Key = 'azureCliVersion' }
                @{ Property = 'BicepCliVersion'; Key = 'bicepCliVersion' }
                @{ Property = 'TerraformCliVersion'; Key = 'terraformCliVersion' }
            )) {
            if ($null -ne $Configuration.($tool.Property)) { $application[$tool.Key] = [string]$Configuration.($tool.Property) }
        }
        if (@($Configuration.ScriptDependencies.Keys).Count -gt 0) { $application['scriptDependencies'] = $Configuration.ScriptDependencies }
        if (@($Configuration.NuGetDependencies.Keys).Count -gt 0) { $application['nugetDependencies'] = $Configuration.NuGetDependencies }

        $defaultsConfig = [ordered]@{
            pacCliVersion       = if ($null -ne $Defaults.PacCliVersion) { [string]$Defaults.PacCliVersion } else { '' }
            nodeVersion         = if ($null -ne $Defaults.NodeVersion) { [string]$Defaults.NodeVersion } else { '' }
            azureCliVersion     = [string]$Defaults.AzureCliVersion
            bicepCliVersion     = [string]$Defaults.BicepCliVersion
            terraformCliVersion = [string]$Defaults.TerraformCliVersion
            scriptDependencies  = $Defaults.ScriptDependencies
            nugetDependencies   = $Defaults.NuGetDependencies
        }
        $diagnosticConfiguration = [ordered]@{ solutions = @() }
        foreach ($key in $application.Keys) { $diagnosticConfiguration[[string]$key] = $application[$key] }
        if (@($Suppressions).Count -gt 0) { $diagnosticConfiguration['warningSuppressions'] = @($Suppressions) }
        $findings = @(Get-AlmConfigurationDiagnostic `
                -Configuration $diagnosticConfiguration `
                -RepositoryRoot '.' `
                -Facts @{
                    ComponentCandidates      = @()
                    ApplicationConfiguration = $application
                    SharedDefaults           = $defaultsConfig
                    HookStages               = @(Get-AlmConfigurationHookStageName)
                } | Where-Object { $_.Code -eq 'ALM-003' })
        foreach ($finding in $findings) {
            $issues.Add([pscustomobject]@{
                    Severity = 'Warning'
                    Code     = [string]$finding.Code
                    Key      = [string]$finding.ComponentName
                    Message  = [string]$finding.Message
                })
        }
    }

    return $issues.ToArray()
}

function Get-SetupRuntimeDependencyWarning {
    <#
    .SYNOPSIS
        Returns the setup-map warning for runtime dependency errors or shared advisories.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][pscustomobject]$Defaults,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $issues = @(Get-SetupRuntimeDependencyIssue -Configuration $Configuration -Defaults $Defaults -Suppressions $Suppressions)
    $errors = @($issues | Where-Object { $_.Severity -eq 'Error' })
    if ($errors.Count -gt 0) {
        return "Fix $($errors.Count) runtime dependency issue(s) before applying: $($errors[0].Message)"
    }
    $warnings = @($issues | Where-Object { $_.Severity -eq 'Warning' })
    if ($warnings.Count -eq 0) {
        return ''
    }
    return "Review $($warnings.Count) runtime dependency warning(s): $($warnings[0].Message) [$($warnings[0].Code)]"
}

function Assert-SetupRuntimeDependencyConfiguration {
    <#
    .SYNOPSIS
        Throws when a runtime dependency configuration would fail the pipeline installer.
    .DESCRIPTION
        Preview and apply call this before writing so a hand-edited invalid value cannot
        reach the repository. It returns true for a valid configuration.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][pscustomobject]$Defaults
    )

    $errors = @(Get-SetupRuntimeDependencyIssue -Configuration $Configuration -Defaults $Defaults | Where-Object { $_.Severity -eq 'Error' })
    if ($errors.Count -gt 0) {
        throw "Runtime dependencies have $($errors.Count) invalid value(s); fix them before applying: $($errors[0].Message)"
    }
    return $true
}

function Get-SetupRuntimeDependencyDisplayValue {
    # Scalars need selector names rather than an empty menu row.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Value
    )

    if ($null -eq $Value) { return 'not set' }
    if ([string]::IsNullOrWhiteSpace($Value)) { return 'latest stable' }
    if ($Value.Trim() -eq 'prerelease') { return 'prerelease' }
    return $Value.Trim()
}

function Get-SetupRuntimeDependencyStepSummary {
    <#
    .SYNOPSIS
        Summarizes one runtime dependency item for the Advanced submenu.
    .DESCRIPTION
        Explicit values are shown with the shared default they replace, so a revisited
        submenu identifies which choices belong to the repository.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('PacCliVersion', 'NodeVersion', 'AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion', 'ScriptDependencies', 'NuGetDependencies')][string]$Item,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][pscustomobject]$Defaults
    )

    $defaultsAvailable = $null -ne $Defaults -and [bool]$Defaults.IsAvailable
    switch ($Item) {
        'PacCliVersion' {
            if ($null -eq $Configuration.PacCliVersion) {
                if ($defaultsAvailable) { return "Shared default ($(Get-SetupRuntimeDependencyDisplayValue -Value $Defaults.PacCliVersion))" }
                return 'Not set'
            }
            return Get-SetupRuntimeDependencyDisplayValue -Value $Configuration.PacCliVersion
        }
        'NodeVersion' {
            if ($null -eq $Configuration.NodeVersion) {
                if ($defaultsAvailable) { return "Shared default ($(Get-SetupRuntimeDependencyDisplayValue -Value $Defaults.NodeVersion))" }
                return 'Not set'
            }
            return Get-SetupRuntimeDependencyDisplayValue -Value $Configuration.NodeVersion
        }
        { $_ -in @('AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion') } {
            $value = $Configuration.$Item
            if ($null -eq $value) {
                if ($defaultsAvailable) { return "Shared default ($(Get-SetupRuntimeDependencyDisplayValue -Value $Defaults.$Item))" }
                return 'Not set'
            }
            return Get-SetupRuntimeDependencyDisplayValue -Value $value
        }
        'ScriptDependencies' {
            $entries = @($Configuration.ScriptDependencies.Keys)
            if ($entries.Count -eq 0) {
                $sharedCount = if ($defaultsAvailable) { @($Defaults.ScriptDependencies.Keys).Count } else { 0 }
                if ($sharedCount -gt 0) { return "$sharedCount shared module(s)" }
                return 'No modules'
            }
            return (@($entries | ForEach-Object { "$_ = $($Configuration.ScriptDependencies[$_])" }) -join '; ')
        }
        'NuGetDependencies' {
            $entries = @($Configuration.NuGetDependencies.Keys)
            if ($entries.Count -eq 0) {
                $sharedCount = if ($defaultsAvailable) { @($Defaults.NuGetDependencies.Keys).Count } else { 0 }
                if ($sharedCount -gt 0) { return "$sharedCount shared package(s)" }
                return 'No packages'
            }
            return (@($entries | ForEach-Object { "$_ = $($Configuration.NuGetDependencies[$_])" }) -join '; ')
        }
    }
}

function Get-SetupRuntimeDependencySummary {
    <#
    .SYNOPSIS
        Summarizes effective runtime dependency choices for setup menus and preview.
    .PARAMETER Compact
        Omits the per-value detail used by the preview summary.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][pscustomobject]$Defaults,
        [Parameter()][switch]$Compact
    )

    $defaultsAvailable = $null -ne $Defaults -and [bool]$Defaults.IsAvailable
    $parts = [System.Collections.Generic.List[string]]::new()

    $pacValue = if ($null -ne $Configuration.PacCliVersion) {
        Get-SetupRuntimeDependencyDisplayValue -Value $Configuration.PacCliVersion
    }
    elseif ($defaultsAvailable) { 'shared default' }
    else { 'not set' }
    $parts.Add("PAC CLI: $pacValue")

    $nodeValue = if ($null -ne $Configuration.NodeVersion) {
        Get-SetupRuntimeDependencyDisplayValue -Value $Configuration.NodeVersion
    }
    elseif ($defaultsAvailable) { 'shared default' }
    else { 'not set' }
    $parts.Add("Node.js: $nodeValue")

    foreach ($tool in @(
            @{ Property = 'AzureCliVersion'; Label = 'Azure CLI' }
            @{ Property = 'BicepCliVersion'; Label = 'Bicep CLI' }
            @{ Property = 'TerraformCliVersion'; Label = 'Terraform CLI' }
        )) {
        $value = if ($null -ne $Configuration.($tool.Property)) {
            Get-SetupRuntimeDependencyDisplayValue -Value $Configuration.($tool.Property)
        } elseif ($defaultsAvailable) { 'shared default' } else { 'not set' }
        $parts.Add("$($tool.Label): $value")
    }

    $moduleCount = @($Configuration.ScriptDependencies.Keys).Count
    $moduleText = if ($moduleCount -eq 0) { 'shared defaults' } elseif ($moduleCount -eq 1) { '1 override' } else { "$moduleCount overrides" }
    $parts.Add("Modules: $moduleText")

    $packageCount = @($Configuration.NuGetDependencies.Keys).Count
    $packageText = if ($packageCount -eq 0) { 'shared defaults' } elseif ($packageCount -eq 1) { '1 override' } else { "$packageCount overrides" }
    $parts.Add("NuGet: $packageText")

    if (-not $Compact) {
        $details = [System.Collections.Generic.List[string]]::new()
        foreach ($moduleName in $Configuration.ScriptDependencies.Keys) {
            $details.Add("$moduleName=$($Configuration.ScriptDependencies[$moduleName])")
        }
        foreach ($packageId in $Configuration.NuGetDependencies.Keys) {
            $details.Add("$packageId=$($Configuration.NuGetDependencies[$packageId])")
        }
        if ($details.Count -gt 0) {
            $parts.Add($details -join ', ')
        }
    }

    return $parts -join '; '
}

function Test-SetupRuntimeDependencyMapEqual {
    # Compares entries in order and with case-sensitive names, matching how the
    # serializer writes them. The installer's own lookups are case-insensitive.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Original,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Proposed
    )

    $originalKeys = @($Original.Keys | ForEach-Object { [string]$_ })
    $proposedKeys = @($Proposed.Keys | ForEach-Object { [string]$_ })
    if ($originalKeys.Count -ne $proposedKeys.Count) { return $false }
    for ($index = 0; $index -lt $originalKeys.Count; $index++) {
        if ($originalKeys[$index] -cne $proposedKeys[$index]) { return $false }
        if ([string]$Original[$originalKeys[$index]] -cne [string]$Proposed[$proposedKeys[$index]]) { return $false }
    }
    return $true
}

function Test-SetupRuntimeDependencyEqual {
    <#
    .SYNOPSIS
        Compares two dependency configurations, including map order and naming case.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Original,
        [Parameter(Mandatory)][pscustomobject]$Proposed
    )

    # Null means inherit and an explicit empty string means latest stable; casting
    # both to string would lose that distinction and skip the write.
    if (($null -eq $Original.PacCliVersion) -ne ($null -eq $Proposed.PacCliVersion)) { return $false }
    if ($null -ne $Original.PacCliVersion -and $Original.PacCliVersion -cne $Proposed.PacCliVersion) { return $false }
    if (($null -eq $Original.NodeVersion) -ne ($null -eq $Proposed.NodeVersion)) { return $false }
    if ($null -ne $Original.NodeVersion -and $Original.NodeVersion -cne $Proposed.NodeVersion) { return $false }
    foreach ($toolProperty in @('AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion')) {
        if (($null -eq $Original.$toolProperty) -ne ($null -eq $Proposed.$toolProperty)) { return $false }
        if ($null -ne $Original.$toolProperty -and $Original.$toolProperty -cne $Proposed.$toolProperty) { return $false }
    }
    if ([string]$Original.ScriptDependenciesShapeError -cne [string]$Proposed.ScriptDependenciesShapeError) { return $false }
    if ([string]$Original.NuGetDependenciesShapeError -cne [string]$Proposed.NuGetDependenciesShapeError) { return $false }

    if (-not (Test-SetupRuntimeDependencyMapEqual -Original $Original.ScriptDependencies -Proposed $Proposed.ScriptDependencies)) { return $false }
    if (-not (Test-SetupRuntimeDependencyMapEqual -Original $Original.NuGetDependencies -Proposed $Proposed.NuGetDependencies)) { return $false }
    return $true
}

function Get-SetupRuntimeDependencyGuidance {
    <#
    .SYNOPSIS
        Returns the editor guidance for one runtime dependency item.
    .DESCRIPTION
        States which jobs consume the value, how the lock file and caches change the
        effect of an edit, and the compatibility limits that remain after validation.
    #>
    [CmdletBinding()]
    # Single-string paths unroll to Object[], so both return shapes must be declared
    # for PSUseOutputTypeCorrectly to accept every switch branch.
    [OutputType([string[]])]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][ValidateSet('PacCliVersion', 'NodeVersion', 'AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion', 'ScriptDependencies', 'NuGetDependencies')][string]$Item
    )

    switch ($Item) {
        'PacCliVersion' {
            return @(
                'BUILD, EXPORT, DEPLOY and IMPORT run installdependencies.ps1 and use this PAC CLI version.'
                'BUILD records the installed version in scriptDependencies.lock.json; later jobs use the lock from the build artifact, so rebuild before deploying a changed version.'
                'PAC is cached under HOME/.alm4dataverse/tools. A version change downloads it again on the first job that misses the cache.'
                'Empty means the latest stable release and prerelease means the latest prerelease; pin an exact version for reproducible pipelines.'
            )
        }
        'NodeVersion' {
            return @(
                'Only BUILD and IMPORT install Node.js, and only when at least one solution configures codeApps.'
                'A major version such as 26 accepts an installed compatible release or downloads the latest stable patch. An exact version pins the release.'
                'Node.js is cached under HOME/.alm4dataverse/tools. A version change downloads it again on the first BUILD or IMPORT job that misses the cache.'
                'Reset to the shared default so changes to alm-config-defaults.psd1 also apply here.'
            )
        }
        'ScriptDependencies' {
            return @(
                'BUILD, EXPORT, DEPLOY and IMPORT install these PowerShell modules before running pipeline scripts.'
                'BUILD writes the exact loaded versions to scriptDependencies.lock.json; later jobs use the lock instead of resolving floating selectors again.'
                'A module that is also a shared default must be at least the shared version. Lower versions fail dependency installation.'
                'New or changed modules are downloaded on the first job that misses the module cache. Prerelease selectors can resolve differently over time.'
                'Removing an override restores the shared default for that module; resetting removes every override.'
            )
        }
        'NuGetDependencies' {
            return @(
                'BUILD, EXPORT, DEPLOY and IMPORT download these NuGet libraries before running pipeline scripts.'
                'Versions must be exact. BUILD records them in scriptDependencies.lock.json and the tools cache is keyed by version.'
                'Libraries are cached under HOME/.alm4dataverse/tools/nuget. A new version downloads on the first job that misses the cache.'
                'The package must contain an assembly named after its identifier. Only add packages you trust because deployment loads the assembly.'
                'Removing an override restores the shared default for that package; resetting removes every override.'
            )
        }
    }
}

function Show-SetupRuntimeDependencyTable {
    <#
    .SYNOPSIS
        Displays configured runtime versions with their shared defaults and consumers.
    .DESCRIPTION
        The browser host receives a table block and the console renders the same rows,
        so the editor and preview identify which jobs each dependency affects.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Renders the runtime dependency collection as one table.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][pscustomobject]$Defaults
    )

    $defaultsAvailable = $null -ne $Defaults -and [bool]$Defaults.IsAvailable
    $rows = [System.Collections.Generic.List[object]]::new()

    $pacConfigured = if ($null -ne $Configuration.PacCliVersion) { Get-SetupRuntimeDependencyDisplayValue -Value $Configuration.PacCliVersion } else { 'No override' }
    $pacDefault = if ($defaultsAvailable) { Get-SetupRuntimeDependencyDisplayValue -Value $Defaults.PacCliVersion } else { 'Unavailable' }
    $rows.Add(@('PAC CLI version', $pacConfigured, $pacDefault, 'BUILD, EXPORT, DEPLOY, IMPORT'))

    $nodeConfigured = if ($null -ne $Configuration.NodeVersion) { Get-SetupRuntimeDependencyDisplayValue -Value $Configuration.NodeVersion } else { 'No override' }
    $nodeDefault = if ($defaultsAvailable) { Get-SetupRuntimeDependencyDisplayValue -Value $Defaults.NodeVersion } else { 'Unavailable' }
    $rows.Add(@('Node.js version', $nodeConfigured, $nodeDefault, 'BUILD, IMPORT (code apps only)'))

    $moduleConfigured = if (@($Configuration.ScriptDependencies.Keys).Count -eq 0) {
        'No override'
    }
    else {
        @($Configuration.ScriptDependencies.Keys | ForEach-Object { "$_=$($Configuration.ScriptDependencies[$_])" }) -join ', '
    }
    $moduleDefault = if ($defaultsAvailable -and @($Defaults.ScriptDependencies.Keys).Count -gt 0) {
        @($Defaults.ScriptDependencies.Keys | ForEach-Object { "$_=$($Defaults.ScriptDependencies[$_])" }) -join ', '
    }
    else {
        'None'
    }
    $rows.Add(@('PowerShell modules', $moduleConfigured, $moduleDefault, 'BUILD, EXPORT, DEPLOY, IMPORT'))

    $nugetConfigured = if (@($Configuration.NuGetDependencies.Keys).Count -eq 0) {
        'No override'
    }
    else {
        @($Configuration.NuGetDependencies.Keys | ForEach-Object { "$_=$($Configuration.NuGetDependencies[$_])" }) -join ', '
    }
    $nugetDefault = if ($defaultsAvailable -and @($Defaults.NuGetDependencies.Keys).Count -gt 0) {
        @($Defaults.NuGetDependencies.Keys | ForEach-Object { "$_=$($Defaults.NuGetDependencies[$_])" }) -join ', '
    }
    else {
        'None'
    }
    $rows.Add(@('NuGet packages', $nugetConfigured, $nugetDefault, 'BUILD, EXPORT, DEPLOY, IMPORT'))

    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = 'Runtime and dependency versions'
                columns = @('Setting', 'Repository override', 'Shared default', 'Used by')
                rows    = @($rows)
            })
        return
    }

    Initialize-SpectreConsole
    $table = New-SpectreTable -Columns @('Setting', 'Repository override', 'Shared default', 'Used by')
    foreach ($row in $rows) {
        Add-SpectreTableRow -Table $table -Cells $row
    }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Invoke-SetupRuntimeDependencyEditor {
    <#
    .SYNOPSIS
        Edits one runtime dependency choice without changing unrelated configuration.
    .DESCRIPTION
        Scalar items accept exact versions and the selectors the dependency installer
        supports. Map items add, update or remove individual entries and can reset every
        override. Values are validated before they replace the current state, so a typo
        leaves the previous choice intact. A null scalar or an empty map means the shared
        default applies and is written by removing the application key. The input object
        is updated in place and returned; the caller decides whether to persist it.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateSet('PacCliVersion', 'NodeVersion', 'AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion', 'ScriptDependencies', 'NuGetDependencies')][string]$Item,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][pscustomobject]$Defaults,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/runtime-dependencies.md',
        [Parameter()][string]$HelpRef
    )

    $guidanceLines = @(Get-SetupRuntimeDependencyGuidance -Item $Item)
    $defaultsAvailable = $null -ne $Defaults -and [bool]$Defaults.IsAvailable

    switch ($Item) {
        'PacCliVersion' {
            while ($true) {
                Write-Section `
                    -Message 'PAC CLI version' `
                    -GuidanceLines $guidanceLines `
                    -GuidanceDocRelativePath $HelpDocRelativePath `
                    -GuidanceRef $HelpRef
                $currentText = if ($null -ne $Configuration.PacCliVersion) { Get-SetupRuntimeDependencyDisplayValue -Value $Configuration.PacCliVersion } else { 'not set' }
                $sharedText = if ($defaultsAvailable) { Get-SetupRuntimeDependencyDisplayValue -Value $Defaults.PacCliVersion } else { 'unavailable' }
                $items = [System.Collections.Generic.List[string]]::new()
                $actions = [System.Collections.Generic.List[string]]::new()
                $items.Add('Set exact version'); $actions.Add('Exact')
                $items.Add('Use latest stable (empty)'); $actions.Add('Stable')
                $items.Add('Use latest prerelease'); $actions.Add('Prerelease')
                if ($null -ne $Configuration.PacCliVersion) {
                    $items.Add('Reset to shared default'); $actions.Add('Reset')
                }
                $items.Add('Back to advanced settings'); $actions.Add('Back')

                $selection = Select-FromMenu `
                    -Title "PAC CLI version (current: $currentText; shared default: $sharedText)" `
                    -Items $items.ToArray() `
                    -ActionItems @('Back to advanced settings') `
                    -PromptGuidanceLines $guidanceLines `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $selection) { return $Configuration }

                switch ($actions[$selection]) {
                    'Exact' {
                        $defaultValue = if ($null -ne $Configuration.PacCliVersion -and $Configuration.PacCliVersion.Trim() -match '^\d+\.\d+\.\d+') { $Configuration.PacCliVersion.Trim() } else { '' }
                        $value = Read-TextWithDefault `
                            -Prompt 'Exact PAC CLI version' `
                            -DefaultValue $defaultValue `
                            -PromptGuidanceLines @('Enter an exact NuGet version such as 2.17.1 or 2.17.1-preview.1.', 'Use the latest stable or prerelease actions for a floating selector.') `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $value) { continue }
                        $versionError = Get-SetupRuntimeDependencyVersionError -Kind PacCliVersion -Value $value
                        if ($versionError -or [string]::IsNullOrWhiteSpace($value)) {
                            Write-Host $(if ($versionError) { $versionError } else { 'Enter an exact PAC CLI version.' }) -ForegroundColor Yellow
                            continue
                        }
                        $Configuration.PacCliVersion = ([string]$value).Trim()
                    }
                    'Stable' { $Configuration.PacCliVersion = '' }
                    'Prerelease' { $Configuration.PacCliVersion = 'prerelease' }
                    'Reset' { $Configuration.PacCliVersion = $null }
                    'Back' { return $Configuration }
                }
            }
        }
        'NodeVersion' {
            while ($true) {
                Write-Section `
                    -Message 'Node.js version' `
                    -GuidanceLines $guidanceLines `
                    -GuidanceDocRelativePath $HelpDocRelativePath `
                    -GuidanceRef $HelpRef
                $currentText = if ($null -ne $Configuration.NodeVersion) { Get-SetupRuntimeDependencyDisplayValue -Value $Configuration.NodeVersion } else { 'not set' }
                $sharedText = if ($defaultsAvailable) { Get-SetupRuntimeDependencyDisplayValue -Value $Defaults.NodeVersion } else { 'unavailable' }
                $items = [System.Collections.Generic.List[string]]::new()
                $actions = [System.Collections.Generic.List[string]]::new()
                $items.Add('Set version'); $actions.Add('Set')
                if ($null -ne $Configuration.NodeVersion) {
                    $items.Add('Reset to shared default'); $actions.Add('Reset')
                }
                $items.Add('Back to advanced settings'); $actions.Add('Back')

                $selection = Select-FromMenu `
                    -Title "Node.js version (current: $currentText; shared default: $sharedText)" `
                    -Items $items.ToArray() `
                    -ActionItems @('Back to advanced settings') `
                    -PromptGuidanceLines $guidanceLines `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $selection) { return $Configuration }

                switch ($actions[$selection]) {
                    'Set' {
                        $defaultValue = if ($null -ne $Configuration.NodeVersion) { [string]$Configuration.NodeVersion } else { [string]$Defaults.NodeVersion }
                        $value = Read-TextWithDefault `
                            -Prompt 'Node.js major or exact version' `
                            -DefaultValue $defaultValue `
                            -PromptGuidanceLines @('Enter a major version such as 26 or an exact version such as 26.0.0.', 'A leading v is accepted and removed.') `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $value) { continue }
                        $normalizedValue = ([string]$value).Trim() -replace '^[vV]', ''
                        $versionError = Get-SetupRuntimeDependencyVersionError -Kind NodeVersion -Value $normalizedValue
                        if ($versionError) {
                            Write-Host $versionError -ForegroundColor Yellow
                            continue
                        }
                        $Configuration.NodeVersion = $normalizedValue
                    }
                    'Reset' { $Configuration.NodeVersion = $null }
                    'Back' { return $Configuration }
                }
            }
        }
        { $_ -in @('AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion') } {
            $propertyName = $Item
            $displayName = switch ($Item) {
                'AzureCliVersion' { 'Azure CLI version' }
                'BicepCliVersion' { 'Bicep CLI version' }
                default { 'Terraform CLI version' }
            }
            while ($true) {
                Write-Section -Message $displayName -GuidanceLines $guidanceLines -GuidanceDocRelativePath $HelpDocRelativePath -GuidanceRef $HelpRef
                $current = $Configuration.$propertyName
                $shared = if ($defaultsAvailable) { $Defaults.$propertyName } else { 'unavailable' }
                $items = @('Set exact version') + $(if ($null -ne $current) { @('Reset to shared default') } else { @() }) + @('Back to advanced settings')
                $selection = Select-FromMenu -Title "$displayName (current: $(if ($null -eq $current) { 'not set' } else { $current }); shared default: $shared)" -Items $items -ActionItems @('Back to advanced settings') -PromptGuidanceLines $guidanceLines -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -eq $selection) { return $Configuration }
                switch ($items[$selection]) {
                    'Set exact version' {
                        $value = Read-TextWithDefault -Prompt "Exact $displayName" -DefaultValue ([string]$(if ($null -ne $current) { $current } else { $shared })) -PromptGuidanceLines @('Enter an exact semantic version such as 1.2.3.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                        if ($null -ne $value) {
                            $errorText = Get-SetupRuntimeDependencyVersionError -Kind $Item -Value $value
                            if ($errorText) { Write-Host $errorText -ForegroundColor Yellow } else { $Configuration.$propertyName = ([string]$value).Trim() }
                        }
                    }
                    'Reset to shared default' { $Configuration.$propertyName = $null }
                    'Back to advanced settings' { return $Configuration }
                }
            }
        }
        'ScriptDependencies' {
            while ($true) {
                Write-Section `
                    -Message 'PowerShell module dependencies' `
                    -GuidanceLines $guidanceLines `
                    -GuidanceDocRelativePath $HelpDocRelativePath `
                    -GuidanceRef $HelpRef
                $items = [System.Collections.Generic.List[string]]::new()
                $actions = [System.Collections.Generic.List[object]]::new()
                $menuSections = [System.Collections.Generic.List[object]]::new()
                $moduleRows = [System.Collections.Generic.List[object]]::new()
                $items.Add('Add or update a module'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
                $menuSections.Add([pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true })
                $moduleStartIndex = $items.Count
                foreach ($moduleName in @($Configuration.ScriptDependencies.Keys | ForEach-Object { [string]$_ })) {
                    $overrideVersion = [string]$Configuration.ScriptDependencies[$moduleName]
                    $sharedVersion = if ($defaultsAvailable) {
                        Get-SetupRuntimeDependencyDefaultValue -Map $Defaults.ScriptDependencies -Name $moduleName
                    }
                    else { $null }
                    $sharedText = if ($null -eq $sharedVersion) { 'None' } else { Get-SetupRuntimeDependencyDisplayValue -Value $sharedVersion }
                    $items.Add("$moduleName = $overrideVersion")
                    $actions.Add([pscustomobject]@{ Kind = 'Entry'; Name = $moduleName })
                    $moduleRows.Add([pscustomobject]@{
                            Cells   = @($moduleName, (Get-SetupRuntimeDependencyDisplayValue -Value $overrideVersion), $sharedText)
                            Actions = @([pscustomobject]@{ Name = 'Remove' })
                        })
                }
                if ($moduleRows.Count -gt 0) {
                    $menuSections.Add([pscustomobject]@{
                            Title      = 'Configured module overrides'
                            StartIndex = $moduleStartIndex
                            ItemCount  = $moduleRows.Count
                            Columns    = @('Module', 'Override', 'Shared default')
                            Rows       = $moduleRows.ToArray()
                        })
                }
                $moreOptionsStartIndex = $items.Count
                if ($moduleRows.Count -gt 0) {
                    $items.Add('Reset module overrides to shared defaults'); $actions.Add([pscustomobject]@{ Kind = 'Reset' })
                }
                $items.Add('Back to advanced settings'); $actions.Add([pscustomobject]@{ Kind = 'Back' })
                $menuSections.Add([pscustomobject]@{
                        Title      = 'More options'
                        StartIndex = $moreOptionsStartIndex
                        ItemCount  = $items.Count - $moreOptionsStartIndex
                        IsAction   = $true
                    })

                $selection = Select-FromMenu `
                    -Title 'PowerShell module dependencies' `
                    -Items $items.ToArray() `
                    -MenuSections $menuSections.ToArray() `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef `
                    -PreserveExistingContent `
                    -SkipPromptGuidance
                if ($null -eq $selection) { return $Configuration }

                $rowAction = Get-SetupMenuRowAction -Selection $selection
                $entryName = ''
                if ($null -ne $rowAction) {
                    $selectedAction = $actions[$rowAction.Index]
                    if ($selectedAction.Kind -ne 'Entry' -or $rowAction.Action -ne 'Remove') {
                        throw 'A PowerShell module table action did not target a configured override.'
                    }
                    $entryName = [string]$selectedAction.Name
                    $selectedAction = [pscustomobject]@{ Kind = 'Remove' }
                }
                else {
                    $selectedAction = $actions[$selection]
                    if ($selectedAction.Kind -eq 'Entry') {
                        $entryName = [string]$selectedAction.Name
                        $entryMenuItems = @('Edit version', 'Remove module override', 'Done')
                        $entryMenuSelection = Select-FromMenu `
                            -Title "Manage module override '$entryName'" `
                            -Items $entryMenuItems `
                            -ActionItems @('Done') `
                            -PromptGuidanceLines @('Change the configured version or remove the override to restore the shared default.')
                        if ($null -eq $entryMenuSelection) { continue }
                        $selectedAction = [pscustomobject]@{
                            Kind = switch ($entryMenuItems[$entryMenuSelection]) {
                                'Edit version' { 'Edit' }
                                'Remove module override' { 'Remove' }
                                default { 'Done' }
                            }
                        }
                    }
                }

                switch ($selectedAction.Kind) {
                    { $_ -in @('Add', 'Edit') } {
                        if ($selectedAction.Kind -eq 'Add') {
                            $moduleName = Read-TextWithDefault `
                                -Prompt 'Module name' `
                                -PromptGuidanceLines @('Enter the PowerShell Gallery module name, for example PnP.PowerShell.', 'Entries with the same name override their shared version.') `
                                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                                -PromptGuidanceRef $HelpRef
                            if ($null -eq $moduleName) { continue }
                            $moduleName = ([string]$moduleName).Trim()
                        }
                        else {
                            $moduleName = $entryName
                        }
                        if ([string]::IsNullOrWhiteSpace($moduleName)) {
                            Write-Host 'A module name is required.' -ForegroundColor Yellow
                            continue
                        }

                        $existingVersion = Get-SetupRuntimeDependencyDefaultValue -Map $Configuration.ScriptDependencies -Name $moduleName
                        $sharedVersion = if ($defaultsAvailable) { Get-SetupRuntimeDependencyDefaultValue -Map $Defaults.ScriptDependencies -Name $moduleName } else { $null }
                        $defaultVersion = if ($null -ne $existingVersion) { $existingVersion } elseif ($null -ne $sharedVersion) { $sharedVersion } else { '' }
                        $version = Read-TextWithDefault `
                            -Prompt "Version for module '$moduleName'" `
                            -DefaultValue $defaultVersion `
                            -AllowEmpty `
                            -PromptGuidanceLines @(
                                'Enter an exact version such as 2.12.1 or 1.0.0-beta.1.'
                                "Leave empty for the latest stable release, or type prerelease for the latest prerelease."
                            ) `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $version) { continue }
                        $version = ([string]$version).Trim()

                        $candidate = [ordered]@{}
                        foreach ($configuredName in $Configuration.ScriptDependencies.Keys) {
                            $candidate[[string]$configuredName] = [string]$Configuration.ScriptDependencies[$configuredName]
                        }
                        $candidate[$moduleName] = $version
                        $candidateConfiguration = [pscustomobject]@{
                            PacCliVersion                 = $Configuration.PacCliVersion
                            NodeVersion                   = $Configuration.NodeVersion
                            AzureCliVersion               = $Configuration.AzureCliVersion
                            BicepCliVersion               = $Configuration.BicepCliVersion
                            TerraformCliVersion           = $Configuration.TerraformCliVersion
                            ScriptDependencies            = $candidate
                            NuGetDependencies             = $Configuration.NuGetDependencies
                            ScriptDependenciesShapeError  = ''
                            NuGetDependenciesShapeError   = $Configuration.NuGetDependenciesShapeError
                        }
                        $candidateErrors = @(Get-SetupRuntimeDependencyIssue -Configuration $candidateConfiguration -Defaults $Defaults | Where-Object { $_.Severity -eq 'Error' })
                        if ($candidateErrors.Count -gt 0) {
                            Write-Host "$($candidateErrors[0].Message) The module was not changed." -ForegroundColor Yellow
                            continue
                        }
                        $Configuration.ScriptDependencies = $candidate
                        $Configuration.ScriptDependenciesShapeError = ''
                    }
                    'Remove' {
                        if (Read-YesNo -Prompt "Remove the version override for module '$entryName'?" -DefaultNo) {
                            $Configuration.ScriptDependencies.Remove($entryName)
                        }
                    }
                    'Reset' {
                        if (Read-YesNo -Prompt 'Remove every module override and use the shared defaults?' -DefaultNo) {
                            $Configuration.ScriptDependencies = [ordered]@{}
                            $Configuration.ScriptDependenciesShapeError = ''
                        }
                    }
                    'Back' { return $Configuration }
                }
            }
        }
        'NuGetDependencies' {
            while ($true) {
                Write-Section `
                    -Message 'NuGet dependencies' `
                    -GuidanceLines $guidanceLines `
                    -GuidanceDocRelativePath $HelpDocRelativePath `
                    -GuidanceRef $HelpRef
                $items = [System.Collections.Generic.List[string]]::new()
                $actions = [System.Collections.Generic.List[object]]::new()
                $menuSections = [System.Collections.Generic.List[object]]::new()
                $packageRows = [System.Collections.Generic.List[object]]::new()
                $items.Add('Add or update a package'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
                $menuSections.Add([pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true })
                $packageStartIndex = $items.Count
                foreach ($packageId in @($Configuration.NuGetDependencies.Keys | ForEach-Object { [string]$_ })) {
                    $overrideVersion = [string]$Configuration.NuGetDependencies[$packageId]
                    $sharedVersion = if ($defaultsAvailable) {
                        Get-SetupRuntimeDependencyDefaultValue -Map $Defaults.NuGetDependencies -Name $packageId
                    }
                    else { $null }
                    $sharedText = if ($null -eq $sharedVersion) { 'None' } else { Get-SetupRuntimeDependencyDisplayValue -Value $sharedVersion }
                    $items.Add("$packageId = $overrideVersion")
                    $actions.Add([pscustomobject]@{ Kind = 'Entry'; Name = $packageId })
                    $packageRows.Add([pscustomobject]@{
                            Cells   = @($packageId, (Get-SetupRuntimeDependencyDisplayValue -Value $overrideVersion), $sharedText)
                            Actions = @([pscustomobject]@{ Name = 'Remove' })
                        })
                }
                if ($packageRows.Count -gt 0) {
                    $menuSections.Add([pscustomobject]@{
                            Title      = 'Configured NuGet overrides'
                            StartIndex = $packageStartIndex
                            ItemCount  = $packageRows.Count
                            Columns    = @('Package', 'Override', 'Shared default')
                            Rows       = $packageRows.ToArray()
                        })
                }
                $moreOptionsStartIndex = $items.Count
                if ($packageRows.Count -gt 0) {
                    $items.Add('Reset NuGet overrides to shared defaults'); $actions.Add([pscustomobject]@{ Kind = 'Reset' })
                }
                $items.Add('Back to advanced settings'); $actions.Add([pscustomobject]@{ Kind = 'Back' })
                $menuSections.Add([pscustomobject]@{
                        Title      = 'More options'
                        StartIndex = $moreOptionsStartIndex
                        ItemCount  = $items.Count - $moreOptionsStartIndex
                        IsAction   = $true
                    })

                $selection = Select-FromMenu `
                    -Title 'NuGet dependencies' `
                    -Items $items.ToArray() `
                    -MenuSections $menuSections.ToArray() `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef `
                    -PreserveExistingContent `
                    -SkipPromptGuidance
                if ($null -eq $selection) { return $Configuration }

                $rowAction = Get-SetupMenuRowAction -Selection $selection
                $entryName = ''
                if ($null -ne $rowAction) {
                    $selectedAction = $actions[$rowAction.Index]
                    if ($selectedAction.Kind -ne 'Entry' -or $rowAction.Action -ne 'Remove') {
                        throw 'A NuGet package table action did not target a configured override.'
                    }
                    $entryName = [string]$selectedAction.Name
                    $selectedAction = [pscustomobject]@{ Kind = 'Remove' }
                }
                else {
                    $selectedAction = $actions[$selection]
                    if ($selectedAction.Kind -eq 'Entry') {
                        $entryName = [string]$selectedAction.Name
                        $entryMenuItems = @('Edit version', 'Remove package override', 'Done')
                        $entryMenuSelection = Select-FromMenu `
                            -Title "Manage package override '$entryName'" `
                            -Items $entryMenuItems `
                            -ActionItems @('Done') `
                            -PromptGuidanceLines @('Change the configured version or remove the override to restore the shared default.')
                        if ($null -eq $entryMenuSelection) { continue }
                        $selectedAction = [pscustomobject]@{
                            Kind = switch ($entryMenuItems[$entryMenuSelection]) {
                                'Edit version' { 'Edit' }
                                'Remove package override' { 'Remove' }
                                default { 'Done' }
                            }
                        }
                    }
                }

                switch ($selectedAction.Kind) {
                    { $_ -in @('Add', 'Edit') } {
                        if ($selectedAction.Kind -eq 'Add') {
                            $packageId = Read-TextWithDefault `
                                -Prompt 'NuGet package identifier' `
                                -PromptGuidanceLines @('Enter the package identifier from nuget.org, for example DotLiquid.', 'The package must contain an assembly named after the identifier.') `
                                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                                -PromptGuidanceRef $HelpRef
                            if ($null -eq $packageId) { continue }
                            $packageId = ([string]$packageId).Trim()
                        }
                        else {
                            $packageId = $entryName
                        }
                        if ([string]::IsNullOrWhiteSpace($packageId)) {
                            Write-Host 'A NuGet package identifier is required.' -ForegroundColor Yellow
                            continue
                        }

                        $existingVersion = Get-SetupRuntimeDependencyDefaultValue -Map $Configuration.NuGetDependencies -Name $packageId
                        $sharedVersion = if ($defaultsAvailable) { Get-SetupRuntimeDependencyDefaultValue -Map $Defaults.NuGetDependencies -Name $packageId } else { $null }
                        $defaultVersion = if ($null -ne $existingVersion) { $existingVersion } elseif ($null -ne $sharedVersion) { $sharedVersion } else { '' }
                        $version = Read-TextWithDefault `
                            -Prompt "Version for package '$packageId'" `
                            -DefaultValue $defaultVersion `
                            -PromptGuidanceLines @('Enter an exact version such as 2.3.260. Wildcards and ranges are rejected.') `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $version) { continue }
                        $version = ([string]$version).Trim()

                        $candidate = [ordered]@{}
                        foreach ($configuredId in $Configuration.NuGetDependencies.Keys) {
                            $candidate[[string]$configuredId] = [string]$Configuration.NuGetDependencies[$configuredId]
                        }
                        $candidate[$packageId] = $version
                        $candidateConfiguration = [pscustomobject]@{
                            PacCliVersion                 = $Configuration.PacCliVersion
                            NodeVersion                   = $Configuration.NodeVersion
                            AzureCliVersion               = $Configuration.AzureCliVersion
                            BicepCliVersion               = $Configuration.BicepCliVersion
                            TerraformCliVersion           = $Configuration.TerraformCliVersion
                            ScriptDependencies            = $Configuration.ScriptDependencies
                            NuGetDependencies             = $candidate
                            ScriptDependenciesShapeError  = $Configuration.ScriptDependenciesShapeError
                            NuGetDependenciesShapeError   = ''
                        }
                        $candidateErrors = @(Get-SetupRuntimeDependencyIssue -Configuration $candidateConfiguration -Defaults $Defaults | Where-Object { $_.Severity -eq 'Error' })
                        if ($candidateErrors.Count -gt 0) {
                            Write-Host "$($candidateErrors[0].Message) The package was not changed." -ForegroundColor Yellow
                            continue
                        }
                        $Configuration.NuGetDependencies = $candidate
                        $Configuration.NuGetDependenciesShapeError = ''
                    }
                    'Remove' {
                        if (Read-YesNo -Prompt "Remove the version override for package '$entryName'?" -DefaultNo) {
                            $Configuration.NuGetDependencies.Remove($entryName)
                        }
                    }
                    'Reset' {
                        if (Read-YesNo -Prompt 'Remove every NuGet override and use the shared defaults?' -DefaultNo) {
                            $Configuration.NuGetDependencies = [ordered]@{}
                            $Configuration.NuGetDependenciesShapeError = ''
                        }
                    }
                    'Back' { return $Configuration }
                }
            }
        }
    }
}

function New-SetupRuntimeDependencyWizardStep {
    <#
    .SYNOPSIS
        Creates one Advanced submenu step for a runtime dependency item.
    .DESCRIPTION
        The step is already complete because it shows the current value and only changes
        it when selected. The closures read WizardState each time they run, so an edit is
        reflected in the summary and later preview. Create the step in the provider
        function scope so the closure captures the mutable wizard state.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory wizard step; it changes state only when its Action runs.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Item', Justification = 'Captured by the nested Summary and Action closures.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'WizardState', Justification = 'Captured by the nested Summary and Action closures.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HelpDocRelativePath', Justification = 'Captured by the nested Action closure.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HelpRef', Justification = 'Captured by the nested Action closure.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateSet('PacCliVersion', 'NodeVersion', 'AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion', 'ScriptDependencies', 'NuGetDependencies')][string]$Item,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][pscustomobject]$WizardState,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/runtime-dependencies.md',
        [Parameter()][string]$HelpRef
    )

    # A closure can only resolve commands from its captured session state, so bind the
    # helpers before creating the Summary and Action scriptblocks.
    $summaryCommand = Get-SetupCommandBinding -Name Get-SetupRuntimeDependencyStepSummary
    $copyCommand = Get-SetupCommandBinding -Name Copy-SetupRuntimeDependencyConfiguration
    $editorCommand = Get-SetupCommandBinding -Name Invoke-SetupRuntimeDependencyEditor
    $equalCommand = Get-SetupCommandBinding -Name Test-SetupRuntimeDependencyEqual

    return [pscustomobject]@{
        Name       = $Name
        IsComplete = $true
        IsOptional = $true
        Summary    = {
            & $summaryCommand `
                -Item $Item `
                -Configuration $WizardState.RuntimeDependencies `
                -Defaults $WizardState.RuntimeDependencyDefaults
        }.GetNewClosure()
        Action     = {
            $originalDependencies = & $copyCommand -Configuration $WizardState.RuntimeDependencies
            try {
                [void](& $editorCommand `
                        -Item $Item `
                        -Configuration $WizardState.RuntimeDependencies `
                        -Defaults $WizardState.RuntimeDependencyDefaults `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef)
            }
            finally {
                # Escape and the wizard back marker unwind the nested editor without
                # returning, so compare the in-place state before leaving the step.
                if (-not (& $equalCommand -Original $originalDependencies -Proposed $WizardState.RuntimeDependencies)) {
                    $WizardState.RuntimeDependenciesChanged = $true
                }
            }
        }.GetNewClosure()
    }
}

function Set-AlmConfigRuntimeDependenciesInFile {
    <#
    .SYNOPSIS
        Writes runtime dependency overrides and removes reset values from alm-config.psd1.
    .DESCRIPTION
        Only items that differ from the file's current value are written or removed, so
        an unrelated dependency edit does not rewrite a map's comments or remove an
        existing empty map. Explicit scalars and non-empty maps are written through
        Set-AlmConfigSetupSettingsInFile, which preserves unrelated configuration and
        comments. A null scalar or empty map removes that application key so the shared
        default applies again. Values are validated first. Returns whether the file text
        changed; Setup does not write when ShouldProcess declines.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][pscustomobject]$Defaults,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update runtime dependency versions')) {
        return $false
    }

    [void](Assert-SetupRuntimeDependencyConfiguration -Configuration $Configuration -Defaults $Defaults)

    $currentConfiguration = Get-SetupRuntimeDependencyConfiguration -Config $(if (Test-Path -LiteralPath $ConfigPath -PathType Leaf) {
            Get-AlmConfigForSetup -ConfigPath $ConfigPath
        }
        else {
            @{}
        })

    $settings = @{}
    $removeSettings = [System.Collections.Generic.List[string]]::new()

    $pacChanged = (($null -eq $currentConfiguration.PacCliVersion) -ne ($null -eq $Configuration.PacCliVersion)) -or
        ($null -ne $Configuration.PacCliVersion -and $currentConfiguration.PacCliVersion -cne $Configuration.PacCliVersion)
    if ($pacChanged) {
        if ($null -ne $Configuration.PacCliVersion) { $settings['pacCliVersion'] = [string]$Configuration.PacCliVersion }
        else { $removeSettings.Add('pacCliVersion') }
    }

    $nodeChanged = (($null -eq $currentConfiguration.NodeVersion) -ne ($null -eq $Configuration.NodeVersion)) -or
        ($null -ne $Configuration.NodeVersion -and $currentConfiguration.NodeVersion -cne $Configuration.NodeVersion)
    if ($nodeChanged) {
        if ($null -ne $Configuration.NodeVersion) { $settings['nodeVersion'] = [string]$Configuration.NodeVersion }
        else { $removeSettings.Add('nodeVersion') }
    }

    foreach ($tool in @(
            @{ Property = 'AzureCliVersion'; Key = 'azureCliVersion' }
            @{ Property = 'BicepCliVersion'; Key = 'bicepCliVersion' }
            @{ Property = 'TerraformCliVersion'; Key = 'terraformCliVersion' }
        )) {
        $oldValue = $currentConfiguration.($tool.Property)
        $newValue = $Configuration.($tool.Property)
        $changed = (($null -eq $oldValue) -ne ($null -eq $newValue)) -or
            ($null -ne $newValue -and $oldValue -cne $newValue)
        if ($changed) {
            if ($null -ne $newValue) { $settings[$tool.Key] = [string]$newValue }
            else { $removeSettings.Add($tool.Key) }
        }
    }

    $scriptMapChanged = -not (Test-SetupRuntimeDependencyMapEqual -Original $currentConfiguration.ScriptDependencies -Proposed $Configuration.ScriptDependencies)
    if (-not [string]::IsNullOrWhiteSpace([string]$currentConfiguration.ScriptDependenciesShapeError)) {
        $scriptMapChanged = $true
    }
    if ($scriptMapChanged) {
        if (@($Configuration.ScriptDependencies.Keys).Count -gt 0) { $settings['scriptDependencies'] = $Configuration.ScriptDependencies }
        else { $removeSettings.Add('scriptDependencies') }
    }

    $nugetMapChanged = -not (Test-SetupRuntimeDependencyMapEqual -Original $currentConfiguration.NuGetDependencies -Proposed $Configuration.NuGetDependencies)
    if (-not [string]::IsNullOrWhiteSpace([string]$currentConfiguration.NuGetDependenciesShapeError)) {
        $nugetMapChanged = $true
    }
    if ($nugetMapChanged) {
        if (@($Configuration.NuGetDependencies.Keys).Count -gt 0) { $settings['nugetDependencies'] = $Configuration.NuGetDependencies }
        else { $removeSettings.Add('nugetDependencies') }
    }

    return Set-AlmConfigSetupSettingsInFile `
        -ConfigPath $ConfigPath `
        -Settings $settings `
        -RemoveSetting $removeSettings.ToArray() `
        -CreateIfMissing:$CreateIfMissing `
        -TemplatePath $TemplatePath
}
