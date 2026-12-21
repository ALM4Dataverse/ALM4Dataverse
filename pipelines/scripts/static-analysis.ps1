function ConvertTo-AlmStaticAnalysisStringArray {
    <#
    .SYNOPSIS
        Normalizes a required string or string-array static analysis rule value.
    .DESCRIPTION
        Accepts a non-blank string or an array of non-blank strings and trims entries.
        Null, dictionaries, other types and blank entries throw with SettingName in
        the error message.
    .PARAMETER Value
        Raw configured value.
    .PARAMETER SettingName
        Dotted setting name used in validation errors.
    .PARAMETER AllowEmpty
        Accepts an empty collection for optional rule lists that forks may disable.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][string]$SettingName,
        [switch]$AllowEmpty
    )

    if ($null -eq $Value) { throw "$SettingName must be a non-blank string or an array of strings." }
    if ($Value -is [string]) {
        if ([string]::IsNullOrWhiteSpace($Value)) { throw "$SettingName must not contain blank strings." }
        return [string[]]@($Value.Trim())
    }
    if ($Value -is [System.Collections.IDictionary]) { throw "$SettingName must be a string or an array of strings." }
    if ($Value -isnot [System.Collections.IEnumerable]) { throw "$SettingName must be a string or an array of strings." }

    $items = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $Value) {
        if ($item -isnot [string] -or [string]::IsNullOrWhiteSpace($item)) {
            throw "$SettingName must contain only non-blank strings."
        }
        $items.Add($item.Trim())
    }
    if ($items.Count -eq 0 -and -not $AllowEmpty) { throw "$SettingName must contain at least one entry." }
    return [string[]]@($items.ToArray())
}

function Get-AlmStaticAnalysisNpmSetting {
    <#
    .SYNOPSIS
        Validates the npm ecosystem block from staticAnalysis.ecosystems.
    .DESCRIPTION
        Reads enabled, requiredPackages, presetFiles, presetImport, eslintConfigFiles,
        lintScriptName and lintScriptPattern. Missing optional keys throw because the
        shared defaults must supply a complete ecosystem contract.
    .PARAMETER Value
        Raw staticAnalysis.ecosystems.npm value.
    .OUTPUTS
        Hashtable of validated npm ecosystem settings.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Value)

    $settings = @{ enabled = $true }
    if ($Value.Contains('enabled') -and $null -ne $Value['enabled'] -and -not ($Value['enabled'] -is [string] -and [string]::IsNullOrWhiteSpace($Value['enabled']))) {
        if ($Value['enabled'] -isnot [bool]) { throw 'staticAnalysis.ecosystems.npm.enabled must be $true or $false.' }
        $settings.enabled = [bool]$Value['enabled']
    }
    foreach ($arrayName in @('requiredPackages', 'eslintConfigFiles')) {
        if (-not $Value.Contains($arrayName)) {
            throw "staticAnalysis.ecosystems.npm.$arrayName must be configured. Load the shared defaults or define it in alm-config.psd1."
        }
        $settings[$arrayName] = @(ConvertTo-AlmStaticAnalysisStringArray -Value $Value[$arrayName] -SettingName "staticAnalysis.ecosystems.npm.$arrayName")
    }
    foreach ($textName in @('presetImport', 'lintScriptName', 'lintScriptPattern')) {
        if (-not $Value.Contains($textName) -or $Value[$textName] -isnot [string] -or [string]::IsNullOrWhiteSpace($Value[$textName])) {
            throw "staticAnalysis.ecosystems.npm.$textName must be a non-blank string."
        }
        $settings[$textName] = $Value[$textName].Trim()
    }
    try {
        $null = [regex]::new([string]$settings.lintScriptPattern)
    }
    catch {
        throw "staticAnalysis.ecosystems.npm.lintScriptPattern must be a valid regular expression: $($_.Exception.Message)"
    }
    if (-not $Value.Contains('presetFiles') -or $null -eq $Value['presetFiles']) {
        throw 'staticAnalysis.ecosystems.npm.presetFiles must be configured as an array of repositoryPath/defaultPath entries.'
    }
    if ($Value['presetFiles'] -is [System.Collections.IDictionary] -or $Value['presetFiles'] -is [string]) {
        throw 'staticAnalysis.ecosystems.npm.presetFiles must be an array of repositoryPath/defaultPath entries.'
    }
    $presetFiles = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @($Value['presetFiles'])) {
        if ($entry -isnot [System.Collections.IDictionary]) {
            throw 'Each staticAnalysis.ecosystems.npm.presetFiles entry must be a hashtable with repositoryPath and defaultPath.'
        }
        foreach ($propertyName in @('repositoryPath', 'defaultPath')) {
            if (-not $entry.Contains($propertyName) -or $entry[$propertyName] -isnot [string] -or [string]::IsNullOrWhiteSpace($entry[$propertyName])) {
                throw "Each staticAnalysis.ecosystems.npm.presetFiles entry must declare a non-blank $propertyName."
            }
        }
        $presetFiles.Add([pscustomobject]@{
            RepositoryPath = ($entry.repositoryPath.Trim() -replace '\\', '/')
            DefaultPath    = ($entry.defaultPath.Trim() -replace '\\', '/')
        })
    }
    if ($presetFiles.Count -eq 0) {
        throw 'staticAnalysis.ecosystems.npm.presetFiles must contain at least one entry.'
    }
    $settings['presetFiles'] = @($presetFiles.ToArray())
    return $settings
}

function Get-AlmStaticAnalysisDotnetSetting {
    <#
    .SYNOPSIS
        Validates the dotnet ecosystem block from staticAnalysis.ecosystems.
    .DESCRIPTION
        Reads projectFilePattern, buildPropsFile, MSBuild property names,
        acceptedAnalysisModes, legacyAnalyzerPackage and legacyPackageConfigFile.
        These values control checks for SDK-style .NET projects and legacy .NET
        Framework project files.
    .PARAMETER Value
        Raw staticAnalysis.ecosystems.dotnet value.
    .OUTPUTS
        Hashtable of validated dotnet ecosystem settings.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Value)

    $settings = @{ enabled = $true }
    if ($Value.Contains('enabled') -and $null -ne $Value['enabled'] -and -not ($Value['enabled'] -is [string] -and [string]::IsNullOrWhiteSpace($Value['enabled']))) {
        if ($Value['enabled'] -isnot [bool]) { throw 'staticAnalysis.ecosystems.dotnet.enabled must be $true or $false.' }
        $settings.enabled = [bool]$Value['enabled']
    }
    foreach ($textName in @('projectFilePattern', 'buildPropsFile', 'enableAnalyzersProperty', 'analysisModeProperty', 'analysisLevelProperty', 'legacyAnalysisLevelProperty', 'legacyAnalyzerPackage', 'legacyPackageConfigFile')) {
        if (-not $Value.Contains($textName) -or $Value[$textName] -isnot [string] -or [string]::IsNullOrWhiteSpace($Value[$textName])) {
            throw "staticAnalysis.ecosystems.dotnet.$textName must be a non-blank string."
        }
        $settings[$textName] = $Value[$textName].Trim()
    }
    if (-not $Value.Contains('acceptedAnalysisModes')) {
        throw 'staticAnalysis.ecosystems.dotnet.acceptedAnalysisModes must be configured.'
    }
    $settings['acceptedAnalysisModes'] = @(ConvertTo-AlmStaticAnalysisStringArray -Value $Value['acceptedAnalysisModes'] -SettingName 'staticAnalysis.ecosystems.dotnet.acceptedAnalysisModes')
    if (-not $Value.Contains('requiredAnalyzerPackages')) {
        throw 'staticAnalysis.ecosystems.dotnet.requiredAnalyzerPackages must be configured. Use an empty array to require no additional analyzer packages.'
    }
    $settings['requiredAnalyzerPackages'] = @(ConvertTo-AlmStaticAnalysisStringArray -Value $Value['requiredAnalyzerPackages'] -SettingName 'staticAnalysis.ecosystems.dotnet.requiredAnalyzerPackages' -AllowEmpty)
    return $settings
}

function Get-AlmStaticAnalysisSettings {
    <#
    .SYNOPSIS
        Returns validated static analysis check settings without mutating Config.
    .DESCRIPTION
        Reads exclude and ecosystem-specific settings from the merged
        alm-config.psd1 configuration. Each ecosystem (npm and dotnet) has its own
        block under staticAnalysis.ecosystems so forks and applications can disable
        an ecosystem or override its required packages, files, properties and modes.
    .PARAMETER Config
        Merged alm-config.psd1 configuration hashtable.
    .OUTPUTS
        Hashtable with exclude and ecosystems keys.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the static analysis settings map as one value.')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][hashtable]$Config)

    $settings = @{ exclude = @(); ecosystems = @{} }
    if (-not $Config.ContainsKey('staticAnalysis') -or $null -eq $Config.staticAnalysis) {
        return $settings
    }
    if ($Config.staticAnalysis -is [string] -and [string]::IsNullOrWhiteSpace($Config.staticAnalysis)) {
        return $settings
    }
    if ($Config.staticAnalysis -isnot [System.Collections.IDictionary]) {
        throw 'staticAnalysis must be a hashtable.'
    }

    $raw = $Config.staticAnalysis
    if ($raw.Contains('exclude') -and $null -ne $raw.exclude -and -not ($raw.exclude -is [string] -and [string]::IsNullOrWhiteSpace($raw.exclude))) {
        if ($raw.exclude -is [System.Collections.IDictionary]) {
            throw 'staticAnalysis.exclude must be a string or an array of strings.'
        }
        if ($raw.exclude -is [string]) {
            $settings.exclude = @($raw.exclude.Trim())
        }
        elseif ($raw.exclude -is [System.Collections.IEnumerable]) {
            $normalized = [System.Collections.Generic.List[string]]::new()
            foreach ($pattern in $raw.exclude) {
                if ($pattern -isnot [string] -or [string]::IsNullOrWhiteSpace($pattern)) {
                    throw 'staticAnalysis.exclude must contain only non-blank strings.'
                }
                $normalized.Add($pattern.Trim())
            }
            $settings.exclude = @($normalized.ToArray())
        }
        else {
            throw 'staticAnalysis.exclude must be a string or an array of strings.'
        }
    }
    if (-not $raw.Contains('ecosystems') -or $null -eq $raw.ecosystems) {
        return $settings
    }
    if ($raw.ecosystems -isnot [System.Collections.IDictionary]) {
        throw 'staticAnalysis.ecosystems must be a hashtable.'
    }
    $ecosystems = $raw.ecosystems
    foreach ($key in @($ecosystems.Keys)) {
        if ([string]$key -notin @('npm', 'dotnet')) {
            throw "Unknown staticAnalysis.ecosystems entry '$key'. Supported entries are npm and dotnet."
        }
    }
    if ($ecosystems.Contains('npm')) {
        if ($ecosystems['npm'] -isnot [System.Collections.IDictionary]) { throw 'staticAnalysis.ecosystems.npm must be a hashtable.' }
        $settings.ecosystems['npm'] = Get-AlmStaticAnalysisNpmSetting -Value $ecosystems['npm']
    }
    if ($ecosystems.Contains('dotnet')) {
        if ($ecosystems['dotnet'] -isnot [System.Collections.IDictionary]) { throw 'staticAnalysis.ecosystems.dotnet must be a hashtable.' }
        $settings.ecosystems['dotnet'] = Get-AlmStaticAnalysisDotnetSetting -Value $ecosystems['dotnet']
    }
    return $settings
}

function Get-AlmStaticAnalysisProject {
    <#
    .SYNOPSIS
        Discovers npm and dotnet projects in the source tree that static analysis checks cover.
    .DESCRIPTION
        Finds package.json for enabled npm ecosystems and project files matching the
        configured dotnet projectFilePattern for enabled dotnet ecosystems. Skips
        dependencies, output directories, linked directories and configured exclude
        patterns. npm projects report their directory; dotnet projects report the
        project file path.
    .PARAMETER Config
        Merged alm-config.psd1 configuration hashtable.
    .PARAMETER SourceDirectory
        Repository root to inspect.
    .OUTPUTS
        Objects with Name, RelativePath, Path, Directory and Type (npm or dotnet).
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][string]$SourceDirectory
    )

    $settings = Get-AlmStaticAnalysisSettings -Config $Config
    $root = [System.IO.Path]::GetFullPath($SourceDirectory)
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "Static analysis source directory was not found: $root"
    }

    $ignoredDirectories = @(
        '.alm4dataverse', '.git', '.terraform', 'TestResults', 'artifacts',
        'bin', 'build', 'coverage', 'dist', 'node_modules', 'obj', 'out'
    )
    $excludePatterns = @($settings.exclude | ForEach-Object { (([string]$_).Trim() -replace '\\', '/') })
    $npmEnabled = $settings.ecosystems.ContainsKey('npm') -and [bool]$settings.ecosystems.npm.enabled
    $dotnetEnabled = $settings.ecosystems.ContainsKey('dotnet') -and [bool]$settings.ecosystems.dotnet.enabled
    $dotnetPattern = if ($dotnetEnabled) { [string]$settings.ecosystems.dotnet.projectFilePattern } else { '' }
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $stack.Push($root)
    $projects = [System.Collections.Generic.List[object]]::new()

    while ($stack.Count -gt 0) {
        $directory = $stack.Pop()
        $relativeDirectory = [System.IO.Path]::GetRelativePath($root, $directory) -replace '\\', '/'
        if ([string]::IsNullOrWhiteSpace($relativeDirectory) -or $relativeDirectory -eq '.') {
            $relativeDirectory = '.'
        }
        $excluded = $false
        foreach ($pattern in $excludePatterns) {
            if ($relativeDirectory -like $pattern) {
                $excluded = $true
                break
            }
        }

        if (-not $excluded) {
            if ($npmEnabled -and (Test-Path -LiteralPath (Join-Path $directory 'package.json') -PathType Leaf)) {
                $projects.Add([pscustomobject]@{
                    Name         = $relativeDirectory
                    RelativePath = $relativeDirectory
                    Path         = $directory
                    Directory    = $directory
                    Type         = 'npm'
                })
            }
            if ($dotnetEnabled) {
                foreach ($projectFile in @(Get-ChildItem -LiteralPath $directory -File -Filter $dotnetPattern -ErrorAction SilentlyContinue | Sort-Object Name)) {
                    $projectRelativePath = if ($relativeDirectory -eq '.') { $projectFile.Name } else { "$relativeDirectory/$($projectFile.Name)" }
                    $projects.Add([pscustomobject]@{
                        Name         = $projectRelativePath
                        RelativePath = $projectRelativePath
                        Path         = $projectFile.FullName
                        Directory    = $directory
                        Type         = 'dotnet'
                    })
                }
            }
        }

        foreach ($child in @(Get-ChildItem -LiteralPath $directory -Directory -Force -ErrorAction SilentlyContinue)) {
            if (($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            if ($child.Name -in $ignoredDirectories) { continue }
            $stack.Push($child.FullName)
        }
    }

    return @($projects.ToArray() | Sort-Object RelativePath, Type)
}

function Get-AlmStaticAnalysisFileDigest {
    <#
    .SYNOPSIS
        Returns a normalized SHA-256 digest for a text file.
    .DESCRIPTION
        Line endings are normalized to LF so checkouts on Windows and Linux compare
        equal. A leading byte-order mark and trailing newlines are ignored.
    .PARAMETER Path
        File to hash.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)

    $text = [System.IO.File]::ReadAllText($Path)
    $text = ($text.TrimStart([char]0xfeff) -replace "`r`n", "`n") -replace "`n+$", ''
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
    return [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
}

function Get-AlmStaticAnalysisMsBuildModel {
    <#
    .SYNOPSIS
        Reads an MSBuild project and nearest Directory.Build.props properties and references.
    .DESCRIPTION
        Parses the project XML, walks ancestor Directory.Build.props files from the
        repository root to the project directory, applies their properties before the
        project's own properties, and collects PackageReference and Analyzer includes.
        The project root must be a Project element.
    .PARAMETER ProjectPath
        Full path to the .csproj file.
    .PARAMETER SourceDirectory
        Repository root used as the Directory.Build.props walk boundary.
    .PARAMETER BuildPropsFile
        File name searched in each directory, normally Directory.Build.props.
    .OUTPUTS
        Object with Properties, PackageReferences, AnalyzerIncludes and SdkStyle.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$SourceDirectory,
        [Parameter(Mandatory)][string]$BuildPropsFile
    )

    $properties = @{}
    $packageReferences = [System.Collections.Generic.List[string]]::new()
    $analyzerIncludes = [System.Collections.Generic.List[string]]::new()
    $collect = {
        param([System.Xml.XmlDocument]$Document)
        foreach ($element in @($Document.SelectNodes("//*[local-name()='PropertyGroup']/*"))) {
            if (-not [string]::IsNullOrWhiteSpace($element.LocalName)) {
                $properties[$element.LocalName] = [string]$element.InnerText.Trim()
            }
        }
        foreach ($node in @($Document.SelectNodes("//*[local-name()='PackageReference']"))) {
            $include = ''
            foreach ($attribute in @($node.Attributes)) {
                if ($attribute.LocalName -ieq 'Include') { $include = $attribute.Value.Trim(); break }
            }
            if (-not [string]::IsNullOrWhiteSpace($include)) { $packageReferences.Add($include) }
        }
        foreach ($node in @($Document.SelectNodes("//*[local-name()='Analyzer']"))) {
            $include = ''
            foreach ($attribute in @($node.Attributes)) {
                if ($attribute.LocalName -ieq 'Include') { $include = $attribute.Value.Trim(); break }
            }
            if (-not [string]::IsNullOrWhiteSpace($include)) { $analyzerIncludes.Add($include) }
        }
    }

    $projectDirectory = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath($ProjectPath))
    $root = [System.IO.Path]::GetFullPath($SourceDirectory).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $directories = [System.Collections.Generic.List[string]]::new()
    $cursor = $projectDirectory
    while (-not [string]::IsNullOrWhiteSpace($cursor)) {
        $directories.Insert(0, $cursor)
        if ($cursor.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) -ieq $root) { break }
        $parent = Split-Path -Parent $cursor
        if ([string]::IsNullOrWhiteSpace($parent) -or $parent -ieq $cursor) { break }
        $cursor = $parent
    }
    foreach ($directory in $directories) {
        $propsPath = Join-Path $directory $BuildPropsFile
        if (Test-Path -LiteralPath $propsPath -PathType Leaf) {
            $propsDocument = [xml](Get-Content -LiteralPath $propsPath -Raw)
            & $collect $propsDocument
        }
    }

    $projectDocument = [xml](Get-Content -LiteralPath $ProjectPath -Raw)
    if ($null -eq $projectDocument.DocumentElement -or $projectDocument.DocumentElement.LocalName -ine 'Project') {
        throw "Project file '$ProjectPath' must have a Project root element."
    }
    & $collect $projectDocument
    $sdkStyle = $false
    foreach ($attribute in @($projectDocument.DocumentElement.Attributes)) {
        if ($attribute.LocalName -ieq 'Sdk' -and -not [string]::IsNullOrWhiteSpace($attribute.Value)) { $sdkStyle = $true }
    }
    if (-not $sdkStyle -and $null -ne $projectDocument.SelectSingleNode("//*[local-name()='Sdk' or (local-name()='Import' and @Sdk)]")) {
        $sdkStyle = $true
    }

    return [pscustomobject]@{
        Properties       = $properties
        PackageReferences = @($packageReferences.ToArray())
        AnalyzerIncludes = @($analyzerIncludes.ToArray())
        SdkStyle         = $sdkStyle
    }
}

function Test-AlmStaticAnalysisDotnetAnalyzerReference {
    <#
    .SYNOPSIS
        Tests whether an MSBuild project references an analyzer NuGet package.
    .DESCRIPTION
        Matches exact PackageReference includes, packages.config package ids and
        Analyzer item paths containing the package name.
    .PARAMETER Model
        Dotnet project model returned by Get-AlmStaticAnalysisMsBuildModel.
    .PARAMETER PackageName
        Analyzer package identifier to find.
    .PARAMETER PackageConfigIds
        Legacy packages.config package id values already read for the project.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][object]$Model,
        [Parameter(Mandatory)][string]$PackageName,
        [Parameter()][AllowEmptyCollection()][string[]]$PackageConfigIds = @()
    )

    foreach ($reference in @($Model.PackageReferences)) {
        if ($reference -ieq $PackageName) { return $true }
    }
    foreach ($packageId in @($PackageConfigIds)) {
        if ($packageId -ieq $PackageName) { return $true }
    }
    foreach ($analyzer in @($Model.AnalyzerIncludes)) {
        if ($analyzer -match [regex]::Escape($PackageName)) { return $true }
    }
    return $false
}

function Get-AlmStaticAnalysisDotnetCompliance {
    <#
    .SYNOPSIS
        Checks one dotnet project's recommended analyzer configuration.
    .DESCRIPTION
        Checks SDK-style projects and legacy .NET Framework project files. SDK-style
        projects must enable analyzers for pre-.NET 5 targets or explicitly when
        disabled, and configure the accepted analysis mode or compound analysis level.
        Legacy projects must reference the configured analyzer package, set the legacy
        effective analysis level property, and configure an accepted analysis mode.
    .PARAMETER Project
        Dotnet project object returned by Get-AlmStaticAnalysisProject.
    .PARAMETER Rules
        Validated staticAnalysis.ecosystems.dotnet settings.
    .PARAMETER SourceDirectory
        Repository root used for Directory.Build.props discovery.
    .OUTPUTS
        Issue objects with Project, Code and Message properties.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][object]$Project,
        [Parameter(Mandatory)][hashtable]$Rules,
        [Parameter(Mandatory)][string]$SourceDirectory
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    $model = $null
    try {
        $model = Get-AlmStaticAnalysisMsBuildModel -ProjectPath $Project.Path -SourceDirectory $SourceDirectory -BuildPropsFile ([string]$Rules.buildPropsFile)
    }
    catch {
        $issues.Add([pscustomobject]@{
            Project = $Project.Name
            Code    = 'ALM-108'
            Message = "Dotnet project '$($Project.Name)' could not be read as MSBuild XML: $($_.Exception.Message)"
        })
        return @($issues.ToArray())
    }

    $props = $model.Properties
    $acceptedModes = @($Rules.acceptedAnalysisModes)
    $enableProperty = [string]$Rules.enableAnalyzersProperty
    $modeProperty = [string]$Rules.analysisModeProperty
    $levelProperty = [string]$Rules.analysisLevelProperty
    $legacyLevelProperty = [string]$Rules.legacyAnalysisLevelProperty
    $legacyPackage = [string]$Rules.legacyAnalyzerPackage
    $packageConfigIds = [System.Collections.Generic.List[string]]::new()
    $packageConfigPath = Join-Path $Project.Directory ([string]$Rules.legacyPackageConfigFile)
    if (Test-Path -LiteralPath $packageConfigPath -PathType Leaf) {
        try {
            $packageConfig = [xml](Get-Content -LiteralPath $packageConfigPath -Raw)
            foreach ($node in @($packageConfig.SelectNodes("//*[local-name()='package']"))) {
                foreach ($attribute in @($node.Attributes)) {
                    if ($attribute.LocalName -ieq 'id' -and -not [string]::IsNullOrWhiteSpace($attribute.Value)) {
                        $packageConfigIds.Add($attribute.Value.Trim())
                        break
                    }
                }
            }
        }
        catch {
            $issues.Add([pscustomobject]@{
                Project = $Project.Name
                Code    = 'ALM-109'
                Message = "Dotnet project '$($Project.Name)' $($Rules.legacyPackageConfigFile) is not valid XML: $($_.Exception.Message)"
            })
        }
    }
    foreach ($requiredPackage in @($Rules.requiredAnalyzerPackages)) {
        if (-not (Test-AlmStaticAnalysisDotnetAnalyzerReference -Model $model -PackageName $requiredPackage -PackageConfigIds @($packageConfigIds.ToArray()))) {
            $issues.Add([pscustomobject]@{
                Project = $Project.Name
                Code    = 'ALM-107'
                Message = "Dotnet project '$($Project.Name)' must reference required analyzer package '$requiredPackage' through PackageReference, an Analyzer item or $($Rules.legacyPackageConfigFile)."
            })
        }
    }

    if ($model.SdkStyle) {
        $enableValue = if ($props.ContainsKey($enableProperty)) { ([string]$props[$enableProperty]).Trim() } else { '' }
        if ($enableValue -ieq 'false') {
            $issues.Add([pscustomobject]@{
                Project = $Project.Name
                Code    = 'ALM-110'
                Message = "Dotnet project '$($Project.Name)' sets $enableProperty to false. Remove the setting or set it to true."
            })
        }
        elseif ($enableValue -ine 'true') {
            $frameworkValues = [System.Collections.Generic.List[string]]::new()
            foreach ($frameworkProperty in @('TargetFramework', 'TargetFrameworks')) {
                if ($props.ContainsKey($frameworkProperty) -and -not [string]::IsNullOrWhiteSpace([string]$props[$frameworkProperty])) {
                    foreach ($value in ([string]$props[$frameworkProperty] -split ';')) {
                        if (-not [string]::IsNullOrWhiteSpace($value)) { $frameworkValues.Add($value.Trim()) }
                    }
                }
            }
            $allModern = $frameworkValues.Count -gt 0
            foreach ($framework in $frameworkValues) {
                $modern = $false
                if ($framework -match '^net(\d+)\.(\d+)') {
                    $modern = ([int]$Matches[1] -ge 5)
                }
                if (-not $modern -and $framework -notmatch '\$\([^)]+\)') { $allModern = $false }
                elseif ($framework -match '\$\([^)]+\)') { $allModern = $false }
            }
            if (-not $allModern) {
                $issues.Add([pscustomobject]@{
                    Project = $Project.Name
                    Code    = 'ALM-111'
                    Message = "Dotnet project '$($Project.Name)' must set $enableProperty to true for .NET Framework, .NET Standard or multi-target projects so .NET analyzers run."
                })
            }
        }
        if ($props.ContainsKey($modeProperty) -and -not [string]::IsNullOrWhiteSpace([string]$props[$modeProperty])) {
            $modeValue = ([string]$props[$modeProperty]).Trim()
            if ($acceptedModes -notcontains $modeValue) {
                $issues.Add([pscustomobject]@{
                    Project = $Project.Name
                    Code    = 'ALM-112'
                    Message = "Dotnet project '$($Project.Name)' sets $modeProperty to '$modeValue'. Use one of: $($acceptedModes -join ', ')."
                })
            }
        }
        else {
            $levelValue = if ($props.ContainsKey($levelProperty)) { ([string]$props[$levelProperty]).Trim() } else { '' }
            $acceptedLevel = $false
            if (-not [string]::IsNullOrWhiteSpace($levelValue)) {
                foreach ($mode in $acceptedModes) {
                    if ($levelValue -match "(?i)-$([regex]::Escape($mode))$") { $acceptedLevel = $true; break }
                }
            }
            if (-not $acceptedLevel) {
                $code = if ([string]::IsNullOrWhiteSpace($levelValue)) { 'ALM-113' } else { 'ALM-114' }
                $issues.Add([pscustomobject]@{
                    Project = $Project.Name
                    Code    = $code
                    Message = "Dotnet project '$($Project.Name)' must set $modeProperty to one of $($acceptedModes -join ', ') or set $levelProperty to a compound value ending in one of those modes, for example latest-Recommended."
                })
            }
        }
    }
    else {
        $legacyLevelValue = if ($props.ContainsKey($legacyLevelProperty)) { ([string]$props[$legacyLevelProperty]).Trim() } else { '' }
        if ([string]::IsNullOrWhiteSpace($legacyLevelValue)) {
            $issues.Add([pscustomobject]@{
                Project = $Project.Name
                Code    = 'ALM-115'
                Message = "Legacy .NET Framework project '$($Project.Name)' must set $legacyLevelProperty, for example 9."
            })
        }
        if (-not (Test-AlmStaticAnalysisDotnetAnalyzerReference -Model $model -PackageName $legacyPackage -PackageConfigIds @($packageConfigIds.ToArray()))) {
            $issues.Add([pscustomobject]@{
                Project = $Project.Name
                Code    = 'ALM-116'
                Message = "Legacy .NET Framework project '$($Project.Name)' must reference the $legacyPackage NuGet package through PackageReference, an Analyzer item or $($Rules.legacyPackageConfigFile)."
            })
        }
        if (-not $props.ContainsKey($modeProperty) -or [string]::IsNullOrWhiteSpace([string]$props[$modeProperty])) {
            $issues.Add([pscustomobject]@{
                Project = $Project.Name
                Code    = 'ALM-113'
                Message = "Legacy .NET Framework project '$($Project.Name)' must set $modeProperty to one of: $($acceptedModes -join ', ')."
            })
        }
        elseif ($acceptedModes -notcontains ([string]$props[$modeProperty]).Trim()) {
            $issues.Add([pscustomobject]@{
                Project = $Project.Name
                Code    = 'ALM-112'
                Message = "Legacy .NET Framework project '$($Project.Name)' sets $modeProperty to '$(([string]$props[$modeProperty]).Trim())'. Use one of: $($acceptedModes -join ', ')."
            })
        }
    }

    return @($issues.ToArray())
}

function Get-AlmStaticAnalysisCompliance {
    <#
    .SYNOPSIS
        Checks recommended static analysis configuration for detected npm and dotnet projects.
    .DESCRIPTION
        Validates repository preset files for the npm ecosystem, npm project package,
        lint-script and ESLint configuration requirements, and dotnet project analyzer
        configuration for SDK-style and legacy .NET Framework project files. Returns
        all issues so BUILD can report them together.
    .PARAMETER Config
        Merged alm-config.psd1 configuration hashtable.
    .PARAMETER SourceDirectory
        Repository root to inspect.
    .PARAMETER AlmRepositoryRoot
        ALM4Dataverse repository root used to resolve npm presetFiles.defaultPath.
        Defaults to the repository containing this script.
    .OUTPUTS
        Object with Settings, AlmRepositoryRoot, Projects, Issues and IsCompliant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter(Mandatory)][string]$SourceDirectory,
        [Parameter()][string]$AlmRepositoryRoot
    )

    $settings = Get-AlmStaticAnalysisSettings -Config $Config
    if ($settings.ecosystems.Count -eq 0) {
        throw 'staticAnalysis.ecosystems is not configured. Load alm-config.psd1 through Get-AlmConfig with the shared defaults or define the ecosystem settings.'
    }
    $root = [System.IO.Path]::GetFullPath($SourceDirectory)
    if ([string]::IsNullOrWhiteSpace($AlmRepositoryRoot)) {
        $AlmRepositoryRoot = Join-Path $PSScriptRoot '../..'
    }
    $almRoot = [System.IO.Path]::GetFullPath($AlmRepositoryRoot)
    $projects = @(Get-AlmStaticAnalysisProject -Config $Config -SourceDirectory $root)
    $allIssues = [System.Collections.Generic.List[object]]::new()
    $projectResults = [System.Collections.Generic.List[object]]::new()
    $npmProjects = @($projects | Where-Object Type -eq 'npm')
    $npmRules = if ($settings.ecosystems.ContainsKey('npm')) { $settings.ecosystems.npm } else { $null }
    $dotnetRules = if ($settings.ecosystems.ContainsKey('dotnet')) { $settings.ecosystems.dotnet } else { $null }

    if ($npmProjects.Count -gt 0 -and $npmRules.enabled) {
        foreach ($presetFile in @($npmRules.presetFiles)) {
            $defaultPath = if ([System.IO.Path]::IsPathRooted([string]$presetFile.DefaultPath)) {
                [string]$presetFile.DefaultPath
            }
            else {
                Join-Path $almRoot ([string]$presetFile.DefaultPath)
            }
            if (-not (Test-Path -LiteralPath $defaultPath -PathType Leaf)) {
                throw "ALM4Dataverse static analysis default '$($presetFile.DefaultPath)' was not found at '$defaultPath'. Update the ALM4Dataverse checkout or rebuild the BUILD artifact."
            }
            $repositoryPath = Join-Path $root ([string]$presetFile.RepositoryPath)
            if (-not (Test-Path -LiteralPath $repositoryPath -PathType Leaf)) {
                $allIssues.Add([pscustomobject]@{
                    Project = '<repository>'
                    Code    = 'ALM-100'
                    Message = "Repository is missing recommended static analysis file '$($presetFile.RepositoryPath)'. Copy it from ALM4Dataverse '$($presetFile.DefaultPath)'."
                })
                continue
            }
            if ((Get-AlmStaticAnalysisFileDigest -Path $repositoryPath) -ne (Get-AlmStaticAnalysisFileDigest -Path $defaultPath)) {
                $allIssues.Add([pscustomobject]@{
                    Project = '<repository>'
                    Code    = 'ALM-101'
                    Message = "Repository file '$($presetFile.RepositoryPath)' does not match the ALM4Dataverse recommended default. Replace it with the current copy from '$($presetFile.DefaultPath)'."
                })
            }
        }
    }

    $configFileNames = if ($null -ne $npmRules) { @($npmRules.eslintConfigFiles) } else { @() }
    $lintScriptName = if ($null -ne $npmRules) { [string]$npmRules.lintScriptName } else { '' }
    $lintScriptPattern = if ($null -ne $npmRules) { [string]$npmRules.lintScriptPattern } else { '' }
    $presetImportPattern = if ($null -ne $npmRules) { [regex]::Escape([string]$npmRules.presetImport) } else { '' }
    $requiredPackages = if ($null -ne $npmRules) { @($npmRules.requiredPackages) } else { @() }

    foreach ($project in $projects) {
        $projectIssues = [System.Collections.Generic.List[object]]::new()
        if ($project.Type -eq 'dotnet') {
            foreach ($issue in @(Get-AlmStaticAnalysisDotnetCompliance -Project $project -Rules $dotnetRules -SourceDirectory $root)) {
                $projectIssues.Add($issue)
            }
            foreach ($issue in $projectIssues) { $allIssues.Add($issue) }
            $projectResults.Add([pscustomobject]@{
                Name         = $project.Name
                RelativePath = $project.RelativePath
                Path         = $project.Path
                Type         = $project.Type
                ConfigPath   = $null
                Compliant    = ($projectIssues.Count -eq 0)
                Issues       = @($projectIssues.ToArray())
            })
            continue
        }

        $packagePath = Join-Path $project.Path 'package.json'
        $package = $null
        $packageIsValid = $false
        try {
            $packageText = Get-Content -LiteralPath $packagePath -Raw
            $package = $packageText | ConvertFrom-Json -AsHashtable
            if ($package -is [System.Collections.IDictionary]) {
                $packageIsValid = $true
            }
            else {
                $projectIssues.Add([pscustomobject]@{
                    Project = $project.Name
                    Code    = 'ALM-106'
                    Message = "Project '$($project.Name)' package.json must contain a JSON object."
                })
            }
        }
        catch {
            $projectIssues.Add([pscustomobject]@{
                Project = $project.Name
                Code    = 'ALM-106'
                Message = "Project '$($project.Name)' package.json is invalid JSON: $($_.Exception.Message)"
            })
        }

        if ($packageIsValid) {
            $dependencyNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            $ancestorPath = $project.Path
            $stopPath = $root.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
            while ($true) {
                $ancestorPackagePath = Join-Path $ancestorPath 'package.json'
                if (Test-Path -LiteralPath $ancestorPackagePath -PathType Leaf) {
                    $ancestorPackage = $null
                    try {
                        $ancestorPackage = Get-Content -LiteralPath $ancestorPackagePath -Raw | ConvertFrom-Json -AsHashtable
                    }
                    catch {
                        # The project's own package.json error is reported above; an invalid ancestor cannot declare valid dependencies.
                        $ancestorPackage = $null
                    }
                    if ($ancestorPackage -is [System.Collections.IDictionary]) {
                        foreach ($sectionName in @('dependencies', 'devDependencies', 'optionalDependencies')) {
                            if ($ancestorPackage.Contains($sectionName) -and $ancestorPackage[$sectionName] -is [System.Collections.IDictionary]) {
                                foreach ($dependencyName in $ancestorPackage[$sectionName].Keys) {
                                    $null = $dependencyNames.Add([string]$dependencyName)
                                }
                            }
                        }
                    }
                }
                if ($ancestorPath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) -ieq $stopPath) { break }
                $parentPath = Split-Path -Parent $ancestorPath
                if ([string]::IsNullOrWhiteSpace($parentPath) -or $parentPath -ieq $ancestorPath) { break }
                $ancestorPath = $parentPath
            }

            foreach ($dependencyName in $requiredPackages) {
                if (-not $dependencyNames.Contains($dependencyName)) {
                    $projectIssues.Add([pscustomobject]@{
                        Project = $project.Name
                        Code    = 'ALM-102'
                        Message = "Project '$($project.Name)' must declare required static analysis dependency '$dependencyName' in package.json or a workspace ancestor."
                    })
                }
            }

            $lintScript = $null
            if ($package.Contains('scripts') -and $package.scripts -is [System.Collections.IDictionary] -and $package.scripts.Contains($lintScriptName)) {
                $lintScript = [string]$package.scripts[$lintScriptName]
            }
            if ([string]::IsNullOrWhiteSpace($lintScript) -or $lintScript -notmatch $lintScriptPattern) {
                $projectIssues.Add([pscustomobject]@{
                    Project = $project.Name
                    Code    = 'ALM-103'
                    Message = "Project '$($project.Name)' must define package.json scripts.$lintScriptName matching '$lintScriptPattern'."
                })
            }
        }

        $configPath = $null
        foreach ($configFileName in $configFileNames) {
            $candidate = Join-Path $project.Path $configFileName
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                $configPath = $candidate
                break
            }
        }
        if ($null -eq $configPath) {
            $projectIssues.Add([pscustomobject]@{
                Project = $project.Name
                Code    = 'ALM-104'
                Message = "Project '$($project.Name)' needs one of these flat ESLint config files: $($configFileNames -join ', ')."
            })
        }
        else {
            $configText = (Get-Content -LiteralPath $configPath -Raw) -replace '\\', '/'
            if ($configText -notmatch $presetImportPattern) {
                $projectIssues.Add([pscustomobject]@{
                    Project = $project.Name
                    Code    = 'ALM-105'
                    Message = "Project '$($project.Name)' ESLint config '$([System.IO.Path]::GetFileName($configPath))' must import the recommended preset path '$($npmRules.presetImport)'."
                })
            }
        }

        foreach ($issue in $projectIssues) { $allIssues.Add($issue) }
        $projectResults.Add([pscustomobject]@{
            Name         = $project.Name
            RelativePath = $project.RelativePath
            Path         = $project.Path
            Type         = $project.Type
            ConfigPath   = $configPath
            Compliant    = ($projectIssues.Count -eq 0)
            Issues       = @($projectIssues.ToArray())
        })
    }

    return [pscustomobject]@{
        Settings          = $settings
        AlmRepositoryRoot = $almRoot
        Projects          = @($projectResults.ToArray())
        Issues            = @($allIssues.ToArray())
        IsCompliant       = ($allIssues.Count -eq 0)
    }
}
