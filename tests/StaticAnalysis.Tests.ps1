BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/static-analysis.ps1')
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    $script:defaultConfig = Import-PowerShellDataFile -LiteralPath (Join-Path $repoRoot 'alm-config-defaults.psd1')
    $script:defaultNpmRules = $script:defaultConfig.staticAnalysis.ecosystems.npm
    $script:defaultDotnetRules = $script:defaultConfig.staticAnalysis.ecosystems.dotnet
    $script:defaultFiles = @($script:defaultNpmRules.presetFiles | ForEach-Object { $_.repositoryPath })
    $script:requiredPackages = @($script:defaultNpmRules.requiredPackages)
    $script:requiredDotnetAnalyzerPackages = @($script:defaultDotnetRules.requiredAnalyzerPackages)

    function Get-StaticAnalysisTestConfig {
        param([Parameter()][hashtable]$Override = @{})

        return Merge-AlmConfigValue `
            -DefaultValue @{ staticAnalysis = $script:defaultConfig.staticAnalysis } `
            -OverrideValue @{ staticAnalysis = $Override }
    }

    function Initialize-StaticAnalysisFixture {
        param(
            [Parameter()][string]$Name = ([guid]::NewGuid().ToString('N')),
            [Parameter()][switch]$SkipDefaults
        )

        $root = Join-Path $TestDrive $Name
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        if (-not $SkipDefaults) {
            foreach ($presetFile in @($script:defaultNpmRules.presetFiles)) {
                $destinationPath = Join-Path $root $presetFile.repositoryPath
                New-Item -ItemType Directory -Path (Split-Path -Parent $destinationPath) -Force | Out-Null
                Copy-Item -LiteralPath (Join-Path $repoRoot $presetFile.defaultPath) -Destination $destinationPath -Force
            }
        }
        return $root
    }

    function Add-StaticAnalysisNpmProject {
        param(
            [Parameter(Mandatory)][string]$SourceDirectory,
            [Parameter()][string]$RelativePath = '.',
            [Parameter()][string[]]$Dependencies = $script:requiredPackages,
            [Parameter()][switch]$SkipDependencies,
            [Parameter()][switch]$SkipLintScript,
            [Parameter()][switch]$SkipConfig,
            [Parameter()][string]$ConfigText,
            [Parameter()][string]$PackageText
        )

        $projectDirectory = if ($RelativePath -eq '.') { $SourceDirectory } else { Join-Path $SourceDirectory $RelativePath }
        New-Item -ItemType Directory -Path $projectDirectory -Force | Out-Null
        if ($PSBoundParameters.ContainsKey('PackageText')) {
            Set-Content -LiteralPath (Join-Path $projectDirectory 'package.json') -Value $PackageText -Encoding utf8
        }
        else {
            $dependencyMap = @{}
            if (-not $SkipDependencies) {
                foreach ($dependency in $Dependencies) { $dependencyMap[$dependency] = '1.0.0' }
            }
            $package = [ordered]@{
                name = 'fixture'
                private = $true
                version = '0.0.0'
                scripts = @{}
                devDependencies = $dependencyMap
            }
            if (-not $SkipLintScript) { $package.scripts['lint'] = 'eslint .' }
            $package | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $projectDirectory 'package.json') -Encoding utf8
        }
        if (-not $SkipConfig) {
            $depth = @($RelativePath -split '[\\/]' | Where-Object { $_ -and $_ -ne '.' }).Count
            $importPrefix = if ($depth -eq 0) { './' } else { ('../' * $depth) }
            $config = if ($PSBoundParameters.ContainsKey('ConfigText')) {
                $ConfigText
            }
            else {
                "import recommended from '${importPrefix}static-analysis/eslint/recommended.mjs'`nexport default [...recommended]`n"
            }
            Set-Content -LiteralPath (Join-Path $projectDirectory 'eslint.config.mjs') -Value $config -Encoding utf8
        }
        return $projectDirectory
    }

    function Add-StaticAnalysisDotnetProject {
        param(
            [Parameter(Mandatory)][string]$SourceDirectory,
            [Parameter()][string]$RelativePath = 'src/App/App.csproj',
            [Parameter()][string]$ProjectXml,
            [Parameter()][string]$BuildPropsXml,
            [Parameter()][string]$PackagesConfigXml,
            [Parameter()][switch]$SkipAnalyzerPackages
        )

        $projectPath = Join-Path $SourceDirectory $RelativePath
        $projectDirectory = Split-Path -Parent $projectPath
        New-Item -ItemType Directory -Path $projectDirectory -Force | Out-Null
        if (-not $PSBoundParameters.ContainsKey('ProjectXml')) {
            $ProjectXml = @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
</Project>
'@
        }
        if (-not $SkipAnalyzerPackages -and $ProjectXml -match '</Project>') {
            $packageReferences = @($script:requiredDotnetAnalyzerPackages | ForEach-Object { "<PackageReference Include=`"$_`" Version=`"1.0.0`" />" }) -join ''
            $ProjectXml = $ProjectXml -replace '</Project>', "<ItemGroup>$packageReferences</ItemGroup></Project>"
        }
        Set-Content -LiteralPath $projectPath -Value $ProjectXml -Encoding utf8
        if ($PSBoundParameters.ContainsKey('BuildPropsXml')) {
            Set-Content -LiteralPath (Join-Path $SourceDirectory 'Directory.Build.props') -Value $BuildPropsXml -Encoding utf8
        }
        if ($PSBoundParameters.ContainsKey('PackagesConfigXml')) {
            Set-Content -LiteralPath (Join-Path $projectDirectory 'packages.config') -Value $PackagesConfigXml -Encoding utf8
        }
        return $projectPath
    }
}

Describe 'Static analysis settings validation' {
    It 'defaults to no exclusions' {
        $settings = Get-AlmStaticAnalysisSettings -Config @{}
        $settings.exclude.Count | Should -Be 0

        $empty = Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = '' }
        $empty.exclude.Count | Should -Be 0
        $nullSettings = Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = $null }
        $nullSettings.exclude.Count | Should -Be 0
    }

    It 'accepts string or array exclusions' {
        $single = Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ exclude = ' legacy/* ' } }
        $single.exclude | Should -Be @('legacy/*')

        $multiple = Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ exclude = @('legacy/*', 'tools/old') } }
        $multiple.exclude | Should -Be @('legacy/*', 'tools/old')
    }

    It 'rejects invalid static analysis settings' {
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = 'invalid' } } | Should -Throw '*staticAnalysis must be a hashtable*'
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ exclude = @{ key = 'value' } } } } | Should -Throw '*staticAnalysis.exclude*'
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ exclude = @('ok', '') } } } | Should -Throw '*only non-blank strings*'
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ exclude = @('   ') } } } | Should -Throw '*only non-blank strings*'
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ exclude = @(1) } } } | Should -Throw '*only non-blank strings*'
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ exclude = 42 } } } | Should -Throw '*staticAnalysis.exclude*'
    }
}

Describe 'Static analysis project discovery' {
    It 'discovers root and nested npm projects while skipping dependency and output folders' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        Add-StaticAnalysisNpmProject -SourceDirectory $root | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'apps/portal' | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'node_modules/ignored' | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'dist/generated-app' | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'build/generated-app' | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'out/generated-app' | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'bin/generated-app' | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'obj/generated-app' | Out-Null

        $projects = @(Get-AlmStaticAnalysisProject -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root)

        ($projects | ForEach-Object RelativePath) | Should -Be @('.', 'apps/portal')
        @($projects | Where-Object Type -ne 'npm').Count | Should -Be 0
    }

    It 'applies repository-relative exclude patterns to project directories' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        Add-StaticAnalysisNpmProject -SourceDirectory $root | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'legacy/web' | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'apps/current' | Out-Null

        $config = Get-StaticAnalysisTestConfig -Override @{ exclude = @('legacy/*', 'apps/current') }
        $projects = @(Get-AlmStaticAnalysisProject -Config $config -SourceDirectory $root)

        ($projects | ForEach-Object RelativePath) | Should -Be @('.')
        { Get-AlmStaticAnalysisProject -Config (Get-StaticAnalysisTestConfig) -SourceDirectory (Join-Path $TestDrive 'missing-directory') } | Should -Throw '*was not found*'
    }
}

Describe 'Static analysis compliance checks' {
    It 'passes compliant root and nested projects using workspace dependencies' {
        $root = Initialize-StaticAnalysisFixture
        $rootProject = Add-StaticAnalysisNpmProject -SourceDirectory $root
        # The nested project inherits required packages from the root package.json.
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'apps/nested' -SkipDependencies | Out-Null
        Set-Content -LiteralPath (Join-Path $rootProject 'eslint.config.mjs') -Encoding utf8 -Value "import recommended from './static-analysis/eslint/recommended.mjs'`nexport default [...recommended]`n"
        Set-Content -LiteralPath (Join-Path $root 'apps/nested/eslint.config.mjs') -Encoding utf8 -Value "import recommended from '../../static-analysis/eslint/recommended.mjs'`nexport default [...recommended]`n"

        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root

        $result.IsCompliant | Should -BeTrue
        @($result.Projects).Count | Should -Be 2
        @($result.Issues).Count | Should -Be 0
    }

    It 'reports every missing project requirement with actionable issue codes' {
        $root = Initialize-StaticAnalysisFixture
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'ALM-102' -Dependencies @('eslint') | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'missing-lint' -SkipLintScript | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'missing-config' -SkipConfig | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'missing-import' -ConfigText "export default []`n" | Out-Null
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'invalid-package' -PackageText '{ not json' | Out-Null

        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root

        $result.IsCompliant | Should -BeFalse
        $codes = @($result.Issues | ForEach-Object Code)
        $codes | Should -Contain 'ALM-102'
        $codes | Should -Contain 'ALM-103'
        $codes | Should -Contain 'ALM-104'
        $codes | Should -Contain 'ALM-105'
        $codes | Should -Contain 'ALM-106'
        @($result.Projects | Where-Object Compliant).Count | Should -Be 0
    }

    It 'accepts supported flat config file names and rejects non-object package json' {
        $root = Initialize-StaticAnalysisFixture
        $directory = Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'typed' -SkipConfig
        Set-Content -LiteralPath (Join-Path $directory 'eslint.config.ts') -Encoding utf8 -Value "import recommended from '../static-analysis/eslint/recommended.mjs'`nexport default recommended`n"
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'not-object' -PackageText '[]' | Out-Null

        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root

        # 'not-object' is valid JSON but not an object, so it remains noncompliant; 'typed' passes.
        ($result.Projects | Where-Object Name -eq 'typed').Compliant | Should -BeTrue
        ($result.Projects | Where-Object Name -eq 'not-object').Compliant | Should -BeFalse
    }

    It 'requires matching repository copies of the shipped default files' {
        $root = Initialize-StaticAnalysisFixture
        Add-StaticAnalysisNpmProject -SourceDirectory $root | Out-Null

        Set-Content -LiteralPath (Join-Path $root 'static-analysis/eslint/recommended.mjs') -Value "# modified`n" -Encoding utf8
        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root
        $result.IsCompliant | Should -BeFalse
        @($result.Issues | Where-Object Code -eq 'ALM-101').Count | Should -Be 1

        $missingRoot = Initialize-StaticAnalysisFixture -SkipDefaults
        Add-StaticAnalysisNpmProject -SourceDirectory $missingRoot | Out-Null
        $missing = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $missingRoot
        $missing.IsCompliant | Should -BeFalse
        @($missing.Issues | Where-Object Code -eq 'ALM-100').Count | Should -Be 2
    }

    It 'ignores trailing newline differences when comparing preset file copies' {
        $root = Initialize-StaticAnalysisFixture
        Add-StaticAnalysisNpmProject -SourceDirectory $root | Out-Null
        $presetPath = Join-Path $root 'static-analysis/eslint/recommended.mjs'
        $text = [System.IO.File]::ReadAllText($presetPath)
        [System.IO.File]::WriteAllText($presetPath, $text.TrimEnd("`r", "`n"))

        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root

        $result.IsCompliant | Should -BeTrue
        @($result.Issues | Where-Object Code -eq 'ALM-101').Count | Should -Be 0
    }

    It 'throws when the shipped ALM4Dataverse defaults are unavailable' {
        $root = Initialize-StaticAnalysisFixture
        Add-StaticAnalysisNpmProject -SourceDirectory $root | Out-Null
        { Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root -AlmRepositoryRoot (Join-Path $TestDrive 'ALM-100s') } |
            Should -Throw '*static analysis default*was not found*'
    }

    It 'passes without requiring defaults when no npm projects exist' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root
        $result.IsCompliant | Should -BeTrue
        @($result.Projects).Count | Should -Be 0
    }
}

Describe 'Static analysis dotnet compliance' {
    It 'discovers SDK-style and legacy project files and honors ecosystem toggles' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        Add-StaticAnalysisNpmProject -SourceDirectory $root | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'Root.csproj' | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'src/Legacy/Legacy.csproj' -ProjectXml '<Project ToolsVersion="15.0"><PropertyGroup><TargetFrameworkVersion>v4.8</TargetFrameworkVersion></PropertyGroup></Project>' | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'node_modules/ignored/Ignored.csproj' | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'dist/generated/Generated.csproj' | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'src/Other/NotAProject.csproj.txt' | Out-Null

        $projects = @(Get-AlmStaticAnalysisProject -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root)

        ($projects | ForEach-Object RelativePath) | Should -Be @('.', 'Root.csproj', 'src/Legacy/Legacy.csproj')
        ($projects | Where-Object Type -eq 'npm').Count | Should -Be 1
        ($projects | Where-Object Type -eq 'dotnet').Count | Should -Be 2
        ($projects | Where-Object RelativePath -eq 'Root.csproj').Path | Should -BeLike '*.csproj'

        $dotnetDisabled = @(Get-AlmStaticAnalysisProject -Config (Get-StaticAnalysisTestConfig -Override @{ ecosystems = @{ dotnet = @{ enabled = $false } } }) -SourceDirectory $root)
        ($dotnetDisabled | ForEach-Object Type) | Should -Be @('npm')
        $bothDisabled = @(Get-AlmStaticAnalysisProject -Config (Get-StaticAnalysisTestConfig -Override @{ ecosystems = @{ dotnet = @{ enabled = $false }; npm = @{ enabled = $false } } }) -SourceDirectory $root)
        $bothDisabled.Count | Should -Be 0
    }

    It 'requires configured Dataverse analyzer packages for every dotnet project' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'NoAnalyzers/NoAnalyzers.csproj' -SkipAnalyzerPackages | Out-Null

        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root

        $result.IsCompliant | Should -BeFalse
        $missing = @($result.Issues | Where-Object Code -eq 'ALM-107')
        $missing.Count | Should -Be 2
        @($missing | Where-Object { $_.Message -match 'DynamicsCrm\.DevKit\.Analyzers' }).Count | Should -Be 1
        @($missing | Where-Object { $_.Message -match 'DataverseAnalyzer' }).Count | Should -Be 1
    }

    It 'passes recommended SDK-style analyzer configurations' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'Modern/Modern.csproj' | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'NetStandard/NetStandard.csproj' -ProjectXml @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>netstandard2.0</TargetFramework>
    <EnableNETAnalyzers>true</EnableNETAnalyzers>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'Framework/Framework.csproj' -ProjectXml @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net48</TargetFramework>
    <EnableNETAnalyzers>true</EnableNETAnalyzers>
    <AnalysisLevel>latest-Recommended</AnalysisLevel>
  </PropertyGroup>
</Project>
'@ | Out-Null

        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root

        $result.IsCompliant | Should -BeTrue
        @($result.Projects).Count | Should -Be 3
        @($result.Projects | Where-Object Type -ne 'dotnet').Count | Should -Be 0
    }

    It 'reports missing and insufficient SDK-style analyzer settings' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'MissingEnable/MissingEnable.csproj' -ProjectXml @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>netstandard2.0</TargetFramework>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'Disabled/Disabled.csproj' -ProjectXml @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
    <EnableNETAnalyzers>false</EnableNETAnalyzers>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'BadMode/BadMode.csproj' -ProjectXml @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
    <AnalysisMode>Default</AnalysisMode>
  </PropertyGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'BadLevel/BadLevel.csproj' -ProjectXml @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
    <AnalysisLevel>latest</AnalysisLevel>
  </PropertyGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'MissingMode/MissingMode.csproj' -ProjectXml @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
  </PropertyGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'Invalid/Invalid.csproj' -ProjectXml '<NotAProject />' | Out-Null

        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root

        $result.IsCompliant | Should -BeFalse
        $codes = @($result.Issues | ForEach-Object Code)
        $codes | Should -Contain 'ALM-111'
        $codes | Should -Contain 'ALM-110'
        $codes | Should -Contain 'ALM-112'
        $codes | Should -Contain 'ALM-114'
        $codes | Should -Contain 'ALM-113'
        $codes | Should -Contain 'ALM-108'
        ($result.Projects | Where-Object Name -like '*MissingEnable.csproj').Compliant | Should -BeFalse
    }

    It 'supports legacy .NET Framework PackageReference, packages.config and Analyzer items' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'PackageReference/PackageReference.csproj' -ProjectXml @'
<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.CodeAnalysis.NetAnalyzers" Version="9.0.0" />
  </ItemGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'PackagesConfig/PackagesConfig.csproj' -ProjectXml @'
<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>
    <AnalysisMode>All</AnalysisMode>
  </PropertyGroup>
</Project>
'@ -PackagesConfigXml @'
<?xml version="1.0" encoding="utf-8"?>
<packages>
  <package id="Microsoft.CodeAnalysis.NetAnalyzers" version="9.0.0" targetFramework="net48" />
</packages>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'Analyzer/Analyzer.csproj' -ProjectXml @'
<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
  <ItemGroup>
    <Analyzer Include="..\packages\Microsoft.CodeAnalysis.NetAnalyzers.9.0.0\analyzers\dotnet\cs\*.dll" />
  </ItemGroup>
</Project>
'@ | Out-Null

        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root

        $result.IsCompliant | Should -BeTrue
        @($result.Projects).Count | Should -Be 3
    }

    It 'reports missing legacy .NET Framework analyzer requirements' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'MissingPackage/MissingPackage.csproj' -ProjectXml @'
<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'MissingLevel/MissingLevel.csproj' -ProjectXml @'
<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.CodeAnalysis.NetAnalyzers" Version="9.0.0" />
  </ItemGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'MissingMode/MissingMode.csproj' -ProjectXml @'
<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.CodeAnalysis.NetAnalyzers" Version="9.0.0" />
  </ItemGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'BadMode/BadMode.csproj' -ProjectXml @'
<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>
    <AnalysisMode>Default</AnalysisMode>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.CodeAnalysis.NetAnalyzers" Version="9.0.0" />
  </ItemGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'BadPackages/BadPackages.csproj' -ProjectXml @'
<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
</Project>
'@ -PackagesConfigXml '<packages>' | Out-Null

        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root

        $result.IsCompliant | Should -BeFalse
        $codes = @($result.Issues | ForEach-Object Code)
        $codes | Should -Contain 'ALM-116'
        $codes | Should -Contain 'ALM-115'
        $codes | Should -Contain 'ALM-113'
        $codes | Should -Contain 'ALM-112'
        $codes | Should -Contain 'ALM-109'
    }

    It 'inherits Directory.Build.props and lets project properties override it' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        Set-Content -LiteralPath (Join-Path $root 'Directory.Build.props') -Value @'
<Project>
  <PropertyGroup>
    <EnableNETAnalyzers>true</EnableNETAnalyzers>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
</Project>
'@ -Encoding utf8
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'Inherited/Inherited.csproj' -ProjectXml @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net48</TargetFramework>
  </PropertyGroup>
</Project>
'@ | Out-Null
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'Overridden/Overridden.csproj' -ProjectXml @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net48</TargetFramework>
    <AnalysisMode>Default</AnalysisMode>
  </PropertyGroup>
</Project>
'@ | Out-Null

        $result = Get-AlmStaticAnalysisCompliance -Config (Get-StaticAnalysisTestConfig) -SourceDirectory $root

        $result.IsCompliant | Should -BeFalse
        ($result.Projects | Where-Object Name -eq 'Inherited/Inherited.csproj').Compliant | Should -BeTrue
        ($result.Projects | Where-Object Name -eq 'Overridden/Overridden.csproj').Compliant | Should -BeFalse
        @($result.Issues | Where-Object { $_.Project -eq 'Overridden/Overridden.csproj' -and $_.Code -eq 'ALM-112' }).Count | Should -BeGreaterThan 0
    }

    It 'honors dotnet rule overrides' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        Set-Content -LiteralPath (Join-Path $root 'Repo.props') -Value @'
<Project>
  <PropertyGroup>
    <UseAnalyzers>true</UseAnalyzers>
    <Mode>All</Mode>
  </PropertyGroup>
</Project>
'@ -Encoding utf8
        Add-StaticAnalysisDotnetProject -SourceDirectory $root -RelativePath 'Custom/Custom.proj' -ProjectXml '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net48</TargetFramework></PropertyGroup><ItemGroup><PackageReference Include="Custom.Analyzers" Version="1.0.0" /></ItemGroup></Project>' | Out-Null
        $config = @{
            staticAnalysis = @{
                ecosystems = @{
                    dotnet = @{
                        enabled = $true
                        projectFilePattern = '*.proj'
                        buildPropsFile = 'Repo.props'
                        enableAnalyzersProperty = 'UseAnalyzers'
                        analysisModeProperty = 'Mode'
                        analysisLevelProperty = 'Level'
                        legacyAnalysisLevelProperty = 'LegacyLevel'
                        acceptedAnalysisModes = @('All')
                        legacyAnalyzerPackage = 'Custom.Analyzers'
                        legacyPackageConfigFile = 'custom-packages.config'
                        requiredAnalyzerPackages = @('Custom.Analyzers')
                    }
                }
            }
        }

        $result = Get-AlmStaticAnalysisCompliance -Config $config -SourceDirectory $root

        $result.IsCompliant | Should -BeTrue
        @($result.Projects).Count | Should -Be 1
        $result.Settings.ecosystems.dotnet.projectFilePattern | Should -Be '*.proj'
    }
}

Describe 'Static analysis ownership and defaults' {
    It 'classifies staticAnalysis as managed because Advanced setup edits it' {
        $ownership = @(Get-SetupConfigurationOwnership -Configuration @{ staticAnalysis = @{} })
        ($ownership | Where-Object Path -eq 'staticAnalysis').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'staticAnalysis').Ownership | Should -Be 'Setup-managed'
        ($ownership | Where-Object Path -eq 'staticAnalysis').Description | Should -Match 'Guided setup edits static analysis checks'
    }

    It 'ships recommended preset syntax and custom rule references' {
        $preset = Get-Content -LiteralPath (Join-Path $repoRoot 'copy-to-your-repo/static-analysis/eslint/recommended.mjs') -Raw
        $preset | Should -Match '@microsoft/eslint-plugin-power-apps'
        $preset | Should -Match 'no-unsafe-fetchxml'
        $preset | Should -Match 'no-unsafe-odata-query'
        $preset | Should -Match 'eslint-plugin-react-hooks'
        $configTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'copy-to-your-repo/alm-config.psd1') -Raw
        $configTemplate | Should -Match 'staticAnalysis = @\{'
        $defaults = Import-PowerShellDataFile -LiteralPath (Join-Path $repoRoot 'alm-config-defaults.psd1')
        $defaults.staticAnalysis.ContainsKey('enforce') | Should -BeFalse
        $defaults.staticAnalysis.exclude.Count | Should -Be 0
        $defaults.staticAnalysis.ecosystems.npm.enabled | Should -BeTrue
        $defaults.staticAnalysis.ecosystems.npm.requiredPackages | Should -Contain 'eslint'
        $defaults.staticAnalysis.ecosystems.npm.requiredPackages | Should -Contain '@microsoft/eslint-plugin-power-apps'
        @($defaults.staticAnalysis.ecosystems.npm.presetFiles).Count | Should -Be 2
        $defaults.staticAnalysis.ecosystems.npm.presetImport | Should -Be 'static-analysis/eslint/recommended.mjs'
        $defaults.staticAnalysis.ecosystems.npm.lintScriptName | Should -Be 'lint'
        $defaults.staticAnalysis.ecosystems.dotnet.enabled | Should -BeTrue
        $defaults.staticAnalysis.ecosystems.dotnet.projectFilePattern | Should -Be '*.csproj'
        $defaults.staticAnalysis.ecosystems.dotnet.acceptedAnalysisModes | Should -Contain 'Recommended'
        $defaults.staticAnalysis.ecosystems.dotnet.legacyAnalyzerPackage | Should -Be 'Microsoft.CodeAnalysis.NetAnalyzers'
        $defaults.staticAnalysis.ecosystems.dotnet.requiredAnalyzerPackages | Should -Contain 'DynamicsCrm.DevKit.Analyzers'
        $defaults.staticAnalysis.ecosystems.dotnet.requiredAnalyzerPackages | Should -Contain 'DataverseAnalyzer'
    }

    It 'allows rule defaults to be overridden for forks and applications' {
        $root = Initialize-StaticAnalysisFixture -SkipDefaults
        $customDefault = Join-Path $root 'custom/preset.mjs'
        New-Item -ItemType Directory -Path (Split-Path -Parent $customDefault) -Force | Out-Null
        Set-Content -LiteralPath $customDefault -Value "export default []`n" -Encoding utf8
        Add-StaticAnalysisNpmProject -SourceDirectory $root -RelativePath 'app' -Dependencies @('custom-lint') -SkipLintScript -SkipConfig | Out-Null
        $packagePath = Join-Path $root 'app/package.json'
        $package = Get-Content -LiteralPath $packagePath -Raw | ConvertFrom-Json -AsHashtable
        $package['scripts'] = @{ check = 'custom-lint .' }
        $package | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $packagePath -Encoding utf8
        Set-Content -LiteralPath (Join-Path $root 'app/eslint.config.mjs') -Value "import preset from '../custom/preset.mjs'`nexport default [...preset]`n" -Encoding utf8
        $config = @{
            staticAnalysis = @{
                ecosystems = @{
                    npm = @{
                        enabled = $true
                        requiredPackages = @('custom-lint')
                        presetFiles = @(@{ repositoryPath = 'custom/preset.mjs'; defaultPath = 'custom/preset.mjs' })
                        presetImport = 'custom/preset.mjs'
                        eslintConfigFiles = @('eslint.config.mjs')
                        lintScriptName = 'check'
                        lintScriptPattern = 'custom-lint'
                    }
                }
            }
        }

        $result = Get-AlmStaticAnalysisCompliance -Config $config -SourceDirectory $root -AlmRepositoryRoot $root

        $result.IsCompliant | Should -BeTrue
        @($result.Projects).Count | Should -Be 1
        ($result.Settings.ecosystems.npm.lintScriptName) | Should -Be 'check'
    }

    It 'validates overridden rule settings' {
        $validNpm = $script:defaultNpmRules
        $valid = Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ npm = $validNpm } } }
        $valid.ecosystems.npm.requiredPackages[0] | Should -Be '@eslint/js'

        $missingPackages = $validNpm.Clone()
        $missingPackages.Remove('requiredPackages')
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ npm = $missingPackages } } } } | Should -Throw '*requiredPackages*'
        $badPresetFiles = $validNpm.Clone()
        $badPresetFiles['presetFiles'] = @(@{ repositoryPath = 'preset.mjs' })
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ npm = $badPresetFiles } } } } | Should -Throw '*defaultPath*'
        $badPattern = $validNpm.Clone()
        $badPattern['lintScriptPattern'] = '['
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ npm = $badPattern } } } } | Should -Throw '*valid regular expression*'
        $badPackageList = $validNpm.Clone()
        $badPackageList['requiredPackages'] = @()
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ npm = $badPackageList } } } } | Should -Throw '*at least one entry*'
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ npm = 'invalid' } } } } | Should -Throw '*ecosystems.npm must be a hashtable*'
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ ruby = @{} } } } } | Should -Throw '*Unknown staticAnalysis.ecosystems entry*'

        $validDotnet = $script:defaultConfig.staticAnalysis.ecosystems.dotnet
        $dotnetSettings = Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ dotnet = $validDotnet } } }
        $dotnetSettings.ecosystems.dotnet.projectFilePattern | Should -Be '*.csproj'
        $badDotnet = $validDotnet.Clone()
        $badDotnet.Remove('legacyAnalyzerPackage')
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ dotnet = $badDotnet } } } } | Should -Throw '*legacyAnalyzerPackage*'
        $badDotnetModes = $validDotnet.Clone()
        $badDotnetModes['acceptedAnalysisModes'] = @()
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ dotnet = $badDotnetModes } } } } | Should -Throw '*at least one entry*'
        $badDotnetEnabled = $validDotnet.Clone()
        $badDotnetEnabled['enabled'] = 'yes'
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ dotnet = $badDotnetEnabled } } } } | Should -Throw '*ecosystems.dotnet.enabled must be*'
        $badDotnetRequired = $validDotnet.Clone()
        $badDotnetRequired.Remove('requiredAnalyzerPackages')
        { Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ dotnet = $badDotnetRequired } } } } | Should -Throw '*requiredAnalyzerPackages*'
        $emptyDotnetRequired = $validDotnet.Clone()
        $emptyDotnetRequired['requiredAnalyzerPackages'] = @()
        $emptySettings = Get-AlmStaticAnalysisSettings -Config @{ staticAnalysis = @{ ecosystems = @{ dotnet = $emptyDotnetRequired } } }
        $emptySettings.ecosystems.dotnet.requiredAnalyzerPackages.Count | Should -Be 0
    }

    It 'runs the custom rule tests and syntax-checks the shipped preset files' {
        $node = Get-Command node -ErrorAction SilentlyContinue
        if (-not $node) {
            Set-ItResult -Skipped -Because 'Node.js is required to run the JavaScript static analysis rule tests.'
            return
        }
        foreach ($presetFile in @($script:defaultNpmRules.presetFiles)) {
            & $node.Source --check (Join-Path $repoRoot $presetFile.defaultPath)
            $LASTEXITCODE | Should -Be 0
        }
        $testFile = Join-Path $PSScriptRoot 'static-analysis/eslint-plugin.test.mjs'
        $output = @(& $node.Source --test $testFile 2>&1)
        $LASTEXITCODE | Should -Be 0 -Because ($output -join "`n")
    }
}
