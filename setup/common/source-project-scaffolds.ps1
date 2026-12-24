function Set-SetupScaffoldPackageJson {
    <#
    .SYNOPSIS
        Updates a generated npm package.json with scaffold scripts and dependencies.
    .DESCRIPTION
        Reads the JSON object, applies script and dependency additions, preserves
        unrelated package metadata, and writes UTF-8 JSON without a byte-order mark.
        Generated project package.json files are owned by the scaffold, not edited
        by hand during creation.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates a newly generated scaffold package.json as part of the confirmed scaffold action.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter()][System.Collections.IDictionary]$Scripts = @{},
        [Parameter()][System.Collections.IDictionary]$Dependencies = @{},
        [Parameter()][System.Collections.IDictionary]$DevDependencies = @{}
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Generated project package file '$Path' was not found."
    }
    $package = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable -Depth 100
    if ($package -isnot [System.Collections.IDictionary]) {
        throw "Generated project package file '$Path' must contain a JSON object."
    }
    foreach ($sectionName in @('scripts', 'dependencies', 'devDependencies')) {
        if (-not $package.Contains($sectionName) -or $package[$sectionName] -isnot [System.Collections.IDictionary]) {
            $package[$sectionName] = [ordered]@{}
        }
    }
    foreach ($key in @($Scripts.Keys)) { $package.scripts[[string]$key] = [string]$Scripts[$key] }
    foreach ($key in @($Dependencies.Keys)) { $package.dependencies[[string]$key] = [string]$Dependencies[$key] }
    foreach ($key in @($DevDependencies.Keys)) { $package.devDependencies[[string]$key] = [string]$DevDependencies[$key] }
    $json = ConvertTo-Json -InputObject $package -Depth 50
    [System.IO.File]::WriteAllText($Path, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
}

function Get-SetupScaffoldProjectFiles {
    <#
    .SYNOPSIS
        Returns scaffold-project-relative file paths currently present below a scaffold root.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the collection of files below a scaffold path.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RootPath
    )

    if (-not (Test-Path -LiteralPath $RootPath -PathType Container)) { return [string[]]@() }
    $repositoryFull = [System.IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $rootFull = [System.IO.Path]::GetFullPath($RootPath).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
    if (-not $rootFull.StartsWith($repositoryFull + [System.IO.Path]::DirectorySeparatorChar, $comparison)) {
        throw "Scaffold root path '$RootPath' must remain inside repository '$RepositoryRoot'."
    }
    return [string[]]@(
        Get-ChildItem -LiteralPath $RootPath -Recurse -File -Force |
            ForEach-Object { [System.IO.Path]::GetRelativePath($rootFull, $_.FullName).Replace('\', '/') } |
            Sort-Object
    )
}

function Test-SetupScaffoldEmptyOrMissingPath {
    # Rejects a non-empty target folder so tool-generated scaffolds never overwrite an existing project.
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) { return $true }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    return (@(Get-ChildItem -LiteralPath $Path -Force | Select-Object -First 1).Count -eq 0)
}

function New-SetupPluginSourceScaffold {
    <#
    .SYNOPSIS
        Creates a Dataverse plug-in package or assembly starter project with PAC CLI.
    .DESCRIPTION
        Uses the published `pac plugin init` command, then adds the recommended .NET
        analyzer configuration, a test project that references the plug-in project and
        pinned analyzer package references so the new project satisfies ALM-105,
        ALM-109, ALM-111 and ALM-116. Returns mapping metadata for the component
        mapping editor to add to the selected solution.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter()][ValidateSet('Package', 'Assembly')][string]$Kind = 'Package',
        [Parameter()][string]$Author = 'ALM4Dataverse',
        [Parameter()][switch]$SkipSigning
    )

    $normalizedPath = Resolve-SetupScaffoldTargetPath -RepositoryRoot $RepositoryRoot -RelativePath $ProjectPath -Label 'Plug-in project'
    $name = Split-Path -Leaf $normalizedPath
    if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)*$') {
        throw "Plug-in project name '$name' must be a valid C# namespace name."
    }
    $targetRoot = Join-Path $RepositoryRoot ($normalizedPath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    if (-not (Test-SetupScaffoldEmptyOrMissingPath -Path $targetRoot)) {
        throw "Plug-in project path '$normalizedPath' already contains files. Choose a new path so setup does not overwrite existing work."
    }
    if (-not $PSCmdlet.ShouldProcess($normalizedPath, 'Create Dataverse plug-in starter project')) {
        return New-SetupScaffoldProjectResult -Kind 'Plugin' -ProjectPath $normalizedPath
    }

    $parentDirectory = Split-Path -Parent $targetRoot
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $parentDirectory -Force | Out-Null
    }
    $pacArguments = @('plugin', 'init', '-o', $name, '--author', $Author)
    if ($SkipSigning) { $pacArguments += '--skip-signing' }
    $null = Invoke-SetupScaffoldTool -FilePath 'pac' -Arguments $pacArguments -WorkingDirectory $parentDirectory
    if (-not (Test-Path -LiteralPath $targetRoot -PathType Container)) {
        throw "PAC CLI completed but project folder '$normalizedPath' was not created."
    }

    $files = [ordered]@{
        'Directory.Build.props' = @'
<Project>
  <PropertyGroup>
    <EnableNETAnalyzers>true</EnableNETAnalyzers>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="ALM4Dataverse.DataverseAnalyzers" Version="0.2.0" PrivateAssets="All" />
  </ItemGroup>
</Project>
'@
        'Directory.Build.targets' = @'
<Project>
  <ItemGroup>
    <Compile Remove="tests/**/*.cs" />
  </ItemGroup>
</Project>
'@
        "tests/$name.Tests/$name.Tests.csproj" = @"
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net48</TargetFramework>
    <IsTestProject>true</IsTestProject>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.14.1" />
    <PackageReference Include="xunit" Version="2.9.3" />
    <PackageReference Include="xunit.runner.visualstudio" Version="3.1.4" />
  </ItemGroup>
  <ItemGroup>
    <ProjectReference Include="../../$name.csproj" />
  </ItemGroup>
</Project>
"@
        "tests/$name.Tests/PluginTests.cs" = @"
using Xunit;

namespace $name.Tests
{
    public class PluginTests
    {
        [Fact]
        public void PluginCanBeConstructed()
        {
            var plugin = new global::$name.Plugin1(string.Empty, string.Empty);
            Assert.NotNull(plugin);
        }
    }
}
"@
        'README.md' = @"
# $name

Generated with ``pac plugin init``. Build with ``dotnet build $normalizedPath/$name.csproj --configuration Release``.

Register and test the plug-in in a development environment, then add the built output to the solution mapping in ``alm-config.psd1``.
"@
    }
    $result = New-SetupScaffoldFileSet -RootPath $targetRoot -Files $files
    $created = @(Get-SetupScaffoldProjectFiles -RepositoryRoot $RepositoryRoot -RootPath $targetRoot)
    $dependencyConfig = Add-SetupScaffoldDependencyUpdateConfig -RepositoryRoot $RepositoryRoot
    $warnings = @($dependencyConfig.Warnings)

    $buildCommand = [ordered]@{
        name             = "Build $name plug-in"
        executable       = 'dotnet'
        arguments        = @('build', "$normalizedPath/$name.csproj", '--configuration', 'Release')
        workingDirectory = '.'
    }
    $mapping = if ($Kind -eq 'Package') {
        [ordered]@{
            type         = 'FileToFile'
            source       = "$normalizedPath/bin/Release/$name.1.0.0.nupkg"
            destination  = "pluginpackages\$name\package\$name.nupkg"
            buildCommand = $buildCommand
        }
    }
    else {
        [ordered]@{
            type         = 'FileToFile'
            source       = "$normalizedPath/bin/Release/net48/$name.dll"
            destination  = "PluginAssemblies\$name.dll"
            buildCommand = $buildCommand
        }
    }
    return New-SetupScaffoldProjectResult -Kind 'Plugin' -ProjectPath $normalizedPath -Created $created -Skipped @($result.Skipped) -Warnings $warnings -Mapping $mapping -DependencyUpdateConfig $dependencyConfig
}

function New-SetupWebResourceScaffold {
    <#
    .SYNOPSIS
        Creates a static or Vite-bundled Dataverse web resource starter project.
    .DESCRIPTION
        Uses create-vite for bundled projects and creates a small static file set for
        simple projects. Generated npm projects include the recommended analyzer preset,
        ESLint configuration, lint script, starter test and lockfile. Returns the mapping
        metadata for the selected solution.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$Name,
        [Parameter()][ValidateSet('Static', 'Bundled')][string]$Kind = 'Bundled',
        [Parameter()][ValidateSet('vanilla-ts', 'react-ts', 'vue-ts')][string]$Template = 'vanilla-ts'
    )

    $normalizedPath = Resolve-SetupScaffoldTargetPath -RepositoryRoot $RepositoryRoot -RelativePath $ProjectPath -Label 'Web resource project'
    $Name = Assert-SetupScaffoldDisplayName -Name $Name -Label 'Web resource name'
    if ($Name -notmatch '^[A-Za-z0-9_.-]+$') {
        throw "Web resource name '$Name' may contain only letters, digits, underscores, periods and hyphens."
    }
    $targetRoot = Join-Path $RepositoryRoot ($normalizedPath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    if (-not (Test-SetupScaffoldEmptyOrMissingPath -Path $targetRoot)) {
        throw "Web resource project path '$normalizedPath' already contains files. Choose a new path so setup does not overwrite existing work."
    }
    if (-not $PSCmdlet.ShouldProcess($normalizedPath, 'Create web resource starter project')) {
        return New-SetupScaffoldProjectResult -Kind 'WebResource' -ProjectPath $normalizedPath
    }

    $metadata = Get-SetupScaffoldNpmAnalyzerPackageJson
    if ($Kind -eq 'Static') {
        $files = [ordered]@{
            'index.html' = @"
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>$Name</title>
  <link rel="stylesheet" href="main.css">
</head>
<body>
  <main id="app">
    <h1>$Name</h1>
  </main>
  <script src="main.js"></script>
</body>
</html>
"@
            'main.js' = "// Starter web resource: replace with application logic.`nwindow.addEventListener('DOMContentLoaded', () => console.log('$Name loaded.'));`n"
            'main.css' = ":root { font-family: system-ui, sans-serif; }`nbody { margin: 2rem; }`n"
            'README.md' = "# $Name`n`nStatic Dataverse web resource starter. Map this folder with a Folder mapping to the solution web resource destination.`n"
        }
        $result = New-SetupScaffoldFileSet -RootPath $targetRoot -Files $files
        $dependencyConfig = Add-SetupScaffoldDependencyUpdateConfig -RepositoryRoot $RepositoryRoot
        $mapping = [ordered]@{ type = 'Folder'; source = $normalizedPath; destination = "WebResources\$Name" }
        return New-SetupScaffoldProjectResult -Kind 'WebResource' -ProjectPath $normalizedPath -Created @($result.Created) -Skipped @($result.Skipped) -Warnings @($dependencyConfig.Warnings) -Mapping $mapping -DependencyUpdateConfig $dependencyConfig
    }

    $parentDirectory = Split-Path -Parent $targetRoot
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $parentDirectory -Force | Out-Null
    }
    $leaf = Split-Path -Leaf $targetRoot
    $null = Invoke-SetupScaffoldTool -FilePath 'npm' -Arguments (Get-SetupScaffoldCreateViteArguments -Leaf $leaf -Template $Template) -WorkingDirectory $parentDirectory
    $packagePath = Join-Path $targetRoot 'package.json'
    if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) {
        throw "create-vite completed but '$normalizedPath/package.json' was not created."
    }
    Set-SetupScaffoldPackageJson -Path $packagePath -Scripts @{ lint = 'eslint .'; test = 'vitest run' } -DevDependencies @{
        $metadata.AnalyzerPackage = $metadata.AnalyzerVersion
        eslint                    = $metadata.EslintVersion
        typescript                = $metadata.TypeScriptVersion
        vitest                    = $metadata.VitestVersion
    }
    foreach ($templateFile in @('eslint.config.js', 'README.md')) {
        $templateFilePath = Join-Path $targetRoot $templateFile
        if (Test-Path -LiteralPath $templateFilePath -PathType Leaf) { Remove-Item -LiteralPath $templateFilePath -Force }
    }
    $testFile = if (Test-Path -LiteralPath (Join-Path $targetRoot 'src') -PathType Container) { 'src/scaffold.test.ts' } else { 'scaffold.test.ts' }
    $extra = New-SetupScaffoldFileSet -RootPath $targetRoot -Files ([ordered]@{
            'eslint.config.mjs' = $metadata.EslintConfig
            $testFile           = $metadata.TestFile
            'README.md'         = "# $Name`n`nBundled Dataverse web resource starter. Run ``npm install`` then ``npm run build``; map the ``dist`` folder to the solution web resource destination.`n"
        })
    $null = Invoke-SetupScaffoldTool -FilePath 'npm' -Arguments @('install', '--package-lock-only', '--ignore-scripts') -WorkingDirectory $targetRoot
    $dependencyConfig = Add-SetupScaffoldDependencyUpdateConfig -RepositoryRoot $RepositoryRoot
    $created = @(Get-SetupScaffoldProjectFiles -RepositoryRoot $RepositoryRoot -RootPath $targetRoot)
    $mapping = [ordered]@{
        type         = 'Folder'
        source       = "$normalizedPath/dist"
        destination  = "WebResources\$Name"
        buildCommand = [ordered]@{
            name             = "Build $Name web resources"
            executable       = 'npm'
            arguments        = @('run', 'build')
            workingDirectory = $normalizedPath
        }
    }
    return New-SetupScaffoldProjectResult -Kind 'WebResource' -ProjectPath $normalizedPath -Created $created -Skipped @($extra.Skipped) -Warnings @($dependencyConfig.Warnings) -Mapping $mapping -DependencyUpdateConfig $dependencyConfig
}

function New-SetupCodeSiteScaffold {
    <#
    .SYNOPSIS
        Creates a Power Pages SPA code site starter project.
    .DESCRIPTION
        Uses create-vite with the selected front-end template, adds the
        powerpages.config.json schema fields and post-build bundle cleanup documented by
        Microsoft, then adds analyzer, lint and test configuration compatible with the
        shared configuration warnings. Returns the project path for solution codeSites.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$SiteName,
        [Parameter()][ValidateSet('react-ts', 'vue-ts', 'vanilla-ts')][string]$Template = 'react-ts'
    )

    $normalizedPath = Resolve-SetupScaffoldTargetPath -RepositoryRoot $RepositoryRoot -RelativePath $ProjectPath -Label 'Code site project'
    $SiteName = Assert-SetupScaffoldDisplayName -Name $SiteName -Label 'Power Pages site name'
    $targetRoot = Join-Path $RepositoryRoot ($normalizedPath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    if (-not (Test-SetupScaffoldEmptyOrMissingPath -Path $targetRoot)) {
        throw "Code site project path '$normalizedPath' already contains files. Choose a new path so setup does not overwrite existing work."
    }
    if (-not $PSCmdlet.ShouldProcess($normalizedPath, 'Create Power Pages code site starter project')) {
        return New-SetupScaffoldProjectResult -Kind 'CodeSite' -ProjectPath $normalizedPath
    }

    $parentDirectory = Split-Path -Parent $targetRoot
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $parentDirectory -Force | Out-Null
    }
    $leaf = Split-Path -Leaf $targetRoot
    $null = Invoke-SetupScaffoldTool -FilePath 'npm' -Arguments (Get-SetupScaffoldCreateViteArguments -Leaf $leaf -Template $Template) -WorkingDirectory $parentDirectory
    $packagePath = Join-Path $targetRoot 'package.json'
    if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) {
        throw "create-vite completed but '$normalizedPath/package.json' was not created."
    }
    $metadata = Get-SetupScaffoldNpmAnalyzerPackageJson
    foreach ($templateFile in @('eslint.config.js', 'README.md')) {
        $templateFilePath = Join-Path $targetRoot $templateFile
        if (Test-Path -LiteralPath $templateFilePath -PathType Leaf) { Remove-Item -LiteralPath $templateFilePath -Force }
    }
    Set-SetupScaffoldPackageJson -Path $packagePath -Scripts @{
        postbuild = 'node scripts/postbuild.js'
        lint      = 'eslint .'
        test      = 'vitest run'
    } -DevDependencies @{
        $metadata.AnalyzerPackage = $metadata.AnalyzerVersion
        eslint                    = $metadata.EslintVersion
        typescript                = $metadata.TypeScriptVersion
        vitest                    = $metadata.VitestVersion
    }
    $config = [ordered]@{
        '$schema'                = 'https://www.schemastore.org/powerpages.config.json'
        siteName                 = $SiteName
        compiledPath             = 'dist'
        defaultLandingPage       = 'index.html'
        bundleFilePatterns       = @('index-*.js', 'index-*.css')
    } | ConvertTo-Json -Depth 10
    $postbuild = @'
#!/usr/bin/env node
import { readdirSync, readFileSync, writeFileSync } from 'fs'
import { join } from 'path'

const ROOT = join(import.meta.dirname, '..')
const DIST_ASSETS = join(ROOT, 'dist', 'assets')
const CONFIG_PATH = join(ROOT, 'powerpages.config.json')
const HASH_PATTERN = /^(.+)-[A-Za-z0-9_-]{6,12}\.(js|css)$/
const files = readdirSync(DIST_ASSETS)
const patterns = [...new Set(files.map((file) => file.match(HASH_PATTERN)).filter(Boolean).map((match) => `${match[1]}-*.${match[2]}`))].sort()
if (patterns.length > 0) {
    const config = JSON.parse(readFileSync(CONFIG_PATH, 'utf-8'))
    config.bundleFilePatterns = patterns
    writeFileSync(CONFIG_PATH, JSON.stringify(config, null, 2) + '\n', 'utf-8')
}
'@
    $testFile = if (Test-Path -LiteralPath (Join-Path $targetRoot 'src') -PathType Container) { 'src/scaffold.test.ts' } else { 'scaffold.test.ts' }
    $extra = New-SetupScaffoldFileSet -RootPath $targetRoot -Files ([ordered]@{
            'powerpages.config.json' = $config + [Environment]::NewLine
            'scripts/postbuild.js'   = $postbuild + [Environment]::NewLine
            'eslint.config.mjs'      = $metadata.EslintConfig
            $testFile                = $metadata.TestFile
            'README.md'              = "# $SiteName`n`nPower Pages code site starter. Run ``npm install`` and ``npm run build``, then use ``pac pages upload-code-site --rootPath .``.`n"
        })
    $null = Invoke-SetupScaffoldTool -FilePath 'npm' -Arguments @('install', '--package-lock-only', '--ignore-scripts') -WorkingDirectory $targetRoot
    $dependencyConfig = Add-SetupScaffoldDependencyUpdateConfig -RepositoryRoot $RepositoryRoot
    $created = @(Get-SetupScaffoldProjectFiles -RepositoryRoot $RepositoryRoot -RootPath $targetRoot)
    return New-SetupScaffoldProjectResult -Kind 'CodeSite' -ProjectPath $normalizedPath -Created $created -Skipped @($extra.Skipped) -Warnings @($dependencyConfig.Warnings) -CodeSitePath $normalizedPath -DependencyUpdateConfig $dependencyConfig
}

function New-SetupCodeAppScaffold {
    <#
    .SYNOPSIS
        Creates a Power Apps Code App starter project from Microsoft's published template.
    .DESCRIPTION
        Fetches the official Microsoft Vite Code App template with degit, adds analyzer,
        lint and test configuration and installs the lockfile. When an environment ID is
        supplied, runs the published `pa app init` command; otherwise returns a warning
        with the exact command to finish initialization and does not add an invalid
        codeApps mapping.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$DisplayName,
        [Parameter()][AllowEmptyString()][string]$EnvironmentId = '',
        [Parameter()][string]$Description = ''
    )

    $normalizedPath = Resolve-SetupScaffoldTargetPath -RepositoryRoot $RepositoryRoot -RelativePath $ProjectPath -Label 'Code App project'
    $DisplayName = Assert-SetupScaffoldDisplayName -Name $DisplayName -Label 'Code App display name'
    $targetRoot = Join-Path $RepositoryRoot ($normalizedPath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    if (-not (Test-SetupScaffoldEmptyOrMissingPath -Path $targetRoot)) {
        throw "Code App project path '$normalizedPath' already contains files. Choose a new path so setup does not overwrite existing work."
    }
    if (-not $PSCmdlet.ShouldProcess($normalizedPath, 'Create Power Apps Code App starter project')) {
        return New-SetupScaffoldProjectResult -Kind 'CodeApp' -ProjectPath $normalizedPath
    }

    $parentDirectory = Split-Path -Parent $targetRoot
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $parentDirectory -Force | Out-Null
    }
    $leaf = Split-Path -Leaf $targetRoot
    $null = Invoke-SetupScaffoldTool -FilePath 'npx' -Arguments @('--yes', 'degit@3.10.1', 'github:microsoft/PowerAppsCodeApps/templates/vite', $leaf) -WorkingDirectory $parentDirectory
    $packagePath = Join-Path $targetRoot 'package.json'
    if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) {
        throw "Microsoft Code App template was not created under '$normalizedPath'."
    }
    $metadata = Get-SetupScaffoldNpmAnalyzerPackageJson
    Set-SetupScaffoldPackageJson -Path $packagePath -Scripts @{ lint = 'eslint .'; test = 'vitest run' } -DevDependencies @{
        $metadata.AnalyzerPackage = $metadata.AnalyzerVersion
        '@microsoft/power-apps-cli' = '^1.6.0'
        eslint                    = $metadata.EslintVersion
        typescript                = $metadata.TypeScriptVersion
        vitest                    = $metadata.VitestVersion
    }
    foreach ($templateFile in @('eslint.config.js', 'README.md')) {
        $templateFilePath = Join-Path $targetRoot $templateFile
        if (Test-Path -LiteralPath $templateFilePath -PathType Leaf) { Remove-Item -LiteralPath $templateFilePath -Force }
    }
    $testFile = if (Test-Path -LiteralPath (Join-Path $targetRoot 'src') -PathType Container) { 'src/scaffold.test.ts' } else { 'scaffold.test.ts' }
    $extra = New-SetupScaffoldFileSet -RootPath $targetRoot -Files ([ordered]@{
            'eslint.config.mjs' = $metadata.EslintConfig
            $testFile           = $metadata.TestFile
            'README.md'         = "# $DisplayName`n`nPower Apps Code App starter from Microsoft's Vite template. Run ``npm install``, then ``npx pa app init`` before building locally.`n"
        })
    $null = Invoke-SetupScaffoldTool -FilePath 'npm' -Arguments @('install', '--package-lock-only', '--ignore-scripts') -WorkingDirectory $targetRoot
    $dependencyConfig = Add-SetupScaffoldDependencyUpdateConfig -RepositoryRoot $RepositoryRoot
    $warnings = [System.Collections.Generic.List[string]]::new()
    foreach ($dependencyWarning in @($dependencyConfig.Warnings)) { $warnings.Add([string]$dependencyWarning) }
    $mapping = $null
    if (-not [string]::IsNullOrWhiteSpace($EnvironmentId)) {
        $initArguments = @('--yes', '--package', '@microsoft/power-apps-cli@1.6.0', 'pa', 'app', 'init', '--non-interactive', '--display-name', $DisplayName, '--environment-id', $EnvironmentId, '--build-path', './dist')
        if (-not [string]::IsNullOrWhiteSpace($Description)) { $initArguments += @('--description', $Description) }
        try {
            $null = Invoke-SetupScaffoldTool -FilePath 'npx' -Arguments $initArguments -WorkingDirectory $targetRoot
        }
        catch {
            $warnings.Add("Code App initialization did not complete: $($_.Exception.Message) Run 'npx pa app init --display-name `"$DisplayName`" --environment-id $EnvironmentId' from '$normalizedPath' before mapping the app.")
        }
    }
    else {
        $warnings.Add("Run 'npx pa app init --display-name `"$DisplayName`" --environment-id <environment-id>' from '$normalizedPath' before mapping the Code App.")
    }
    if (Test-Path -LiteralPath (Join-Path $targetRoot 'power.config.json') -PathType Leaf) {
        $mapping = [ordered]@{ Kind = 'CodeApp'; Path = $normalizedPath; PublishMethod = 'solution' }
    }
    $created = @(Get-SetupScaffoldProjectFiles -RepositoryRoot $RepositoryRoot -RootPath $targetRoot)
    return New-SetupScaffoldProjectResult -Kind 'CodeApp' -ProjectPath $normalizedPath -Created $created -Skipped @($extra.Skipped) -Warnings @($warnings.ToArray()) -Mapping $mapping -DependencyUpdateConfig $dependencyConfig
}

function New-SetupModuleSourceScaffold {
    <#
    .SYNOPSIS
        Creates a starter Bicep or Terraform infrastructure module.
    .DESCRIPTION
        No published project generator exists for a repository-local IaC module, so this
        writes a minimal valid starter with scope guidance and a README. Existing files
        are preserved through the shared file set helper.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter()][ValidateSet('bicep', 'terraform')][string]$Type = 'bicep',
        [Parameter()][ValidateSet('resourceGroup', 'subscription', 'managementGroup', 'tenant')][string]$ScopeType = 'resourceGroup',
        [Parameter()][string]$Name = ''
    )

    $normalizedPath = Resolve-SetupScaffoldTargetPath -RepositoryRoot $RepositoryRoot -RelativePath $ProjectPath -Label 'Infrastructure module'
    $targetRoot = Join-Path $RepositoryRoot ($normalizedPath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    $moduleName = if ([string]::IsNullOrWhiteSpace($Name)) { Split-Path -Leaf $normalizedPath } else { $Name }
    if ($moduleName -notmatch '^[A-Za-z][A-Za-z0-9_-]*$') { throw "Module name '$moduleName' is invalid." }
    if (-not (Test-SetupScaffoldEmptyOrMissingPath -Path $targetRoot)) {
        throw "Infrastructure module path '$normalizedPath' already contains files. Choose a new path so setup does not overwrite existing work."
    }
    if (-not $PSCmdlet.ShouldProcess($normalizedPath, "Create $Type infrastructure module starter")) {
        return New-SetupScaffoldProjectResult -Kind 'Module' -ProjectPath $normalizedPath
    }
    if ($Type -eq 'bicep') {
        $files = [ordered]@{
            'main.bicep' = @"
targetScope = '$ScopeType'

@description('Deployment location.')
param location string = deployment().location

// TODO: add resources for this module.
output moduleName string = '$moduleName'
"@
            'README.md' = "# $moduleName`n`nBicep starter module using '$ScopeType' scope. Configure its parameters as environment-variable names in the Bicep and Terraform modules setup step.`n"
        }
        $modulePath = "$normalizedPath/main.bicep"
    }
    else {
        $files = [ordered]@{
            'main.tf' = @"
terraform {
  required_version = ">= 1.5.0"

  # Configure a protected remote backend with locking and separate state per target.
}

variable "alm_scope_type" {
  type = string
}

# TODO: add resources for this module.

output "module_name" {
  value = "$moduleName"
}
"@
            'README.md' = "# $moduleName`n`nTerraform starter module. Configure a protected remote backend before deploying; see docs/usage/adding-azure-resources.md.`n"
        }
        $modulePath = "$normalizedPath/main.tf"
    }
    $result = New-SetupScaffoldFileSet -RootPath $targetRoot -Files $files
    $dependencyConfig = Add-SetupScaffoldDependencyUpdateConfig -RepositoryRoot $RepositoryRoot
    $module = [ordered]@{ type = $Type; path = $modulePath; scopeType = $ScopeType }
    return New-SetupScaffoldProjectResult -Kind 'Module' -ProjectPath $normalizedPath -Created @($result.Created) -Skipped @($result.Skipped) -Warnings @($dependencyConfig.Warnings) -Module $module -DependencyUpdateConfig $dependencyConfig
}

function New-SetupSharePointTemplateScaffold {
    <#
    .SYNOPSIS
        Creates a minimal SharePoint PnP template set folder.
    .DESCRIPTION
        No local template-project generator is published by PnP PowerShell; this creates
        the folder layout and a valid top-level XML template so BUILD and DEPLOY can
        package it. Teams can replace it with an exported PnP template.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$Name
    )

    $normalizedPath = Resolve-SetupScaffoldTargetPath -RepositoryRoot $RepositoryRoot -RelativePath $ProjectPath -Label 'SharePoint template set'
    $Name = Assert-SetupScaffoldDisplayName -Name $Name -Label 'SharePoint template set name'
    $targetRoot = Join-Path $RepositoryRoot ($normalizedPath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    if (-not (Test-SetupScaffoldEmptyOrMissingPath -Path $targetRoot)) {
        throw "SharePoint template set path '$normalizedPath' already contains files. Choose a new path so setup does not overwrite existing work."
    }
    if (-not $PSCmdlet.ShouldProcess($normalizedPath, 'Create SharePoint PnP template set starter')) {
        return New-SetupScaffoldProjectResult -Kind 'SharePoint' -ProjectPath $normalizedPath
    }
    $templateFileName = "$(Split-Path -Leaf $normalizedPath).xml"
    $files = [ordered]@{
        $templateFileName = @'
<?xml version="1.0" encoding="utf-8"?>
<pnp:Provisioning xmlns:pnp="http://schemas.dev.office.com/PnP/21/01/ProvisioningSchema">
  <pnp:Preferences />
  <pnp:Templates ID="CONTAINER-TEMPLATE">
    <pnp:ProvisioningTemplate ID="TEMPLATE" Version="1" />
  </pnp:Templates>
</pnp:Provisioning>
'@
        'README.md'       = "# $Name`n`nSharePoint PnP starter template set. Replace $templateFileName with the template exported or authored with PnP PowerShell.`n"
    }
    $result = New-SetupScaffoldFileSet -RootPath $targetRoot -Files $files
    $set = [ordered]@{ name = $Name; path = $normalizedPath; siteUrlEnvironmentVariable = ''; export = $true }
    return New-SetupScaffoldProjectResult -Kind 'SharePoint' -ProjectPath $normalizedPath -Created @($result.Created) -Skipped @($result.Skipped) -SharePointSet $set
}

function New-SetupFabricWorkspaceScaffold {
    <#
    .SYNOPSIS
        Creates a Power BI and Fabric workspace folder starter.
    .DESCRIPTION
        Fabric item folders are normally authored in Power BI Desktop or committed from
        Fabric Git integration. This creates the configured workspace folder and a README
        with the expected item-folder layout so the workspace editor can reference it.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$Name
    )

    $normalizedPath = Resolve-SetupScaffoldTargetPath -RepositoryRoot $RepositoryRoot -RelativePath $ProjectPath -Label 'Fabric workspace'
    $Name = Assert-SetupScaffoldDisplayName -Name $Name -Label 'Fabric workspace name'
    $targetRoot = Join-Path $RepositoryRoot ($normalizedPath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    if (-not (Test-SetupScaffoldEmptyOrMissingPath -Path $targetRoot)) {
        throw "Fabric workspace path '$normalizedPath' already contains files. Choose a new path so setup does not overwrite existing work."
    }
    if (-not $PSCmdlet.ShouldProcess($normalizedPath, 'Create Fabric workspace starter folder')) {
        return New-SetupScaffoldProjectResult -Kind 'Fabric' -ProjectPath $normalizedPath
    }
    $files = [ordered]@{
        'README.md' = @"
# $Name

Fabric workspace starter folder. Add each item as ``<item-name>.<ItemType>`` from Fabric Git integration or Power BI Desktop ``.pbip`` output, and add ``parameter.yml`` when values differ between environments.
"@
    }
    $result = New-SetupScaffoldFileSet -RootPath $targetRoot -Files $files
    $workspace = [ordered]@{ name = $Name; path = $normalizedPath; workspaceIdEnvironmentVariable = "FABRIC_WORKSPACE_$((($Name -replace '[^A-Za-z0-9]+', '_').Trim('_')).ToUpperInvariant())"; itemTypes = @(); parameterFile = ''; unpublish = $false }
    return New-SetupScaffoldProjectResult -Kind 'Fabric' -ProjectPath $normalizedPath -Created @($result.Created) -Skipped @($result.Skipped) -FabricWorkspace $workspace
}

function New-SetupHookScriptScaffold {
    <#
    .SYNOPSIS
        Creates a starter deployment hook PowerShell script.
    .DESCRIPTION
        Writes a minimal hook script for the selected lifecycle stage and returns the
        script and asset paths. The caller adds the script to the hook stage and the asset
        list so setup does not report an unpackaged hook.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ScriptPath,
        [Parameter(Mandatory)][string]$Stage
    )

    $normalizedPath = Resolve-SetupScaffoldTargetPath -RepositoryRoot $RepositoryRoot -RelativePath $ScriptPath -Label 'Hook script'
    if ($normalizedPath -notmatch '\.(ps1|pwsh)$') { throw "Hook script '$normalizedPath' must use a .ps1 or .pwsh extension." }
    if ([string]::IsNullOrWhiteSpace($Stage)) { throw 'Hook stage is required.' }
    $knownStages = @(Get-AlmConfigurationHookStageName)
    if ($Stage -notin $knownStages) {
        throw "Unknown hook stage '$Stage'. Supported stages are: $($knownStages -join ', ')."
    }
    $targetPath = Join-Path $RepositoryRoot ($normalizedPath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    if (Test-Path -LiteralPath $targetPath) {
        throw "Hook script '$normalizedPath' already exists. Choose a new path so setup does not overwrite existing work."
    }
    if (-not $PSCmdlet.ShouldProcess($normalizedPath, "Create $Stage hook starter script")) {
        return New-SetupScaffoldProjectResult -Kind 'Hook' -ProjectPath $normalizedPath
    }
    $parent = Split-Path -Parent $targetPath
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    $result = New-SetupScaffoldFileSet -RootPath $RepositoryRoot -Files ([ordered]@{
            $normalizedPath = @"
# Starter hook for the $Stage stage.
# Read the hook context supplied by ALM4Dataverse, keep secrets out of logs and scripts,
# and review the hook trust boundary before committing.
Write-Host "ALM4Dataverse $Stage hook starter completed."
"@
        })
    $hook = [ordered]@{ Stage = $Stage; ScriptPath = $normalizedPath; AssetPath = $normalizedPath }
    return New-SetupScaffoldProjectResult -Kind 'Hook' -ProjectPath $normalizedPath -Created @($result.Created) -Skipped @($result.Skipped) -Hook $hook
}
