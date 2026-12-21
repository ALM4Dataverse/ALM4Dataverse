# Recommended Static Analysis

ALM4Dataverse ships a recommended baseline for npm JavaScript, TypeScript and
React projects and checks Microsoft's recommended .NET analyzer settings for
SDK-style and legacy .NET Framework project files. Projects consume and own the
configuration. BUILD checks that every detected project uses it and reports gaps as
configuration warnings, without injecting or rewriting project files.

The setting is grouped by ecosystem so each rule has a clear owner:

```powershell
staticAnalysis = @{
    exclude = @(
        'legacy/*'
    )
    ecosystems = @{
        npm = @{
            enabled = $true
        }
        dotnet = @{
            enabled = $true
        }
    }
}
```

Disable an ecosystem with `enabled = $false`. All ecosystem rule defaults live
in `alm-config-defaults.psd1` under `staticAnalysis.ecosystems`, so forks can
override or disable them. Applications can override scalar values or append to
arrays in `alm-config.psd1`. Guided setup edits `staticAnalysis` from
**Advanced > Static analysis** in browser and console setup, and reports it as
setup-managed in the **Configuration ownership** view. Project ESLint and MSBuild
files remain project-owned and are never modified by setup.

## npm: JavaScript, TypeScript and React

The npm baseline includes ESLint recommended rules, `typescript-eslint`
recommended rules, React Hooks recommended rules, the Power Apps checker rules
from `@microsoft/eslint-plugin-power-apps`, and custom ALM4Dataverse rules that
flag unescaped dynamic values concatenated into FetchXML and OData queries.

The baseline requires Node.js 20.19 or newer because it uses ESLint 10.

### Add the defaults to your repository

Copy this folder from the ALM4Dataverse repository into your application
repository at the same path:

`static-analysis/eslint/`

The folder contains two files:

- `recommended.mjs` — the shared flat ESLint preset.
- `eslint-plugin-alm4dataverse.mjs` — the custom FetchXML and OData injection rules.

BUILD checks that these two repository files match the current ALM4Dataverse
defaults. Replace them when you update the ALM4Dataverse ref so you keep the
current rules.

### Configure each npm project

Each `package.json` project (for example a PCF component or a bundled web-resource
project) installs the preset's packages. A recommended starting point:

```json
{
  "scripts": {
    "lint": "eslint ."
  },
  "devDependencies": {
    "@eslint/js": "^10.0.1",
    "@microsoft/eslint-plugin-power-apps": "^0.6.0",
    "eslint": "^10.17.0",
    "eslint-plugin-react-hooks": "^7.1.1",
    "globals": "^17.15.0",
    "typescript": "^5.9.3",
    "typescript-eslint": "^8.76.0"
  }
}
```

Add an `eslint.config.mjs` beside the project's `package.json`. Adjust the
relative path to reach the repository-level preset:

```javascript
import recommended from '../static-analysis/eslint/recommended.mjs'

export default [
    ...recommended,
    {
        rules: {
            // Optional project-specific overrides go after the recommended preset.
            // For example, trust a project escaping helper:
            // '@alm4dataverse/no-unsafe-odata-query': [
            //     'error',
            //     { sanitizers: ['escapeODataValue'] },
            // ],
        },
    },
]
```

Projects nested deeper use the matching `../../` prefix. The check accepts any
relative import whose path ends with `static-analysis/eslint/recommended.mjs`.
The default escaping helper names are `escapeFetchXml`, `escapeFetchXmlValue`,
`escapeXml` and `encodeXml` for FetchXML, and `escapeOData`, `escapeODataString`,
`escapeODataValue` and `encodeOData` for OData. `Number`, `parseInt`,
`parseFloat` and `Boolean` coercions are treated as safe values. Override the
`@alm4dataverse/no-unsafe-fetchxml` or `@alm4dataverse/no-unsafe-odata-query` rule
options in the project config when you use a different helper name.
`encodeURIComponent` alone is not treated as a sanitizer because it leaves the
single quote `'` unescaped, so it cannot protect OData string literals, and it does
not XML-escape FetchXML attribute values.

Run `npm run lint` locally and in any project-specific workflow to apply the
rules. BUILD checks this configuration; it does not run ESLint or modify project
files.

## dotnet: .NET Core and .NET Framework

The dotnet baseline uses the .NET analyzers (`CAxxxx` code quality rules) included
with the .NET SDK and the `Microsoft.CodeAnalysis.NetAnalyzers` package for legacy
project files. BUILD checks every `.csproj` matching
`staticAnalysis.ecosystems.dotnet.projectFilePattern`. It reads MSBuild properties
and package references from ancestor `Directory.Build.props` files (repository
root down to the project directory) and then the project file, so a repository can
configure shared defaults once.

### SDK-style projects (.NET 5+ and older targets)

SDK-style projects target modern .NET or older .NET Framework/.NET Standard with
an SDK-style project file. Recommended configuration in the project file or
`Directory.Build.props`:

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
    <EnableNETAnalyzers>true</EnableNETAnalyzers>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
</Project>
```

`EnableNETAnalyzers` may be omitted when every target framework is .NET 5 or
later because analysis is enabled by default there. Set it to `true` when
targeting .NET Framework, .NET Standard, older .NET Core, or multiple frameworks;
BUILD reports `ALM-111` when it is needed. Setting it to `false`
always fails. `AnalysisMode` must be `Recommended`, `All` or
`AllEnabledByDefault`, or the project can set a compound `AnalysisLevel` such as
`latest-Recommended` instead.

Example for a .NET Framework or .NET Standard SDK-style project:

```xml
<PropertyGroup>
  <TargetFramework>net48</TargetFramework>
  <EnableNETAnalyzers>true</EnableNETAnalyzers>
  <AnalysisMode>Recommended</AnalysisMode>
</PropertyGroup>
```

### Legacy .NET Framework project files

Legacy non-SDK project files (for example .NET Framework plug-in projects using
the old ToolsVersion project format) must reference the analyzer NuGet package and
set the legacy analysis properties:

```xml
<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.CodeAnalysis.NetAnalyzers" Version="9.0.0">
      <PrivateAssets>all</PrivateAssets>
      <IncludeAssets>runtime; build; native; contentfiles; analyzers; buildtransitive</IncludeAssets>
    </PackageReference>
    <PackageReference Include="DynamicsCrm.DevKit.Analyzers" Version="4.12.34.56">
      <PrivateAssets>all</PrivateAssets>
    </PackageReference>
    <PackageReference Include="DataverseAnalyzer" Version="1.0.12">
      <PrivateAssets>all</PrivateAssets>
    </PackageReference>
  </ItemGroup>
</Project>
```

If the project uses `packages.config`, add the packages there instead and keep the
`EffectiveAnalysisLevel` and `AnalysisMode` properties. BUILD accepts package
evidence from a `PackageReference`, an `Analyzer` item, or a `packages.config`
entry. It does not require `EnableNETAnalyzers` for legacy project files because
the analyzer package supplies the analyzers; Microsoft recommends not combining
the package with `EnableNETAnalyzers=true`.

### Shared repository configuration

A repository can place the common analyzer properties and analyzer package
references in `Directory.Build.props` at the repository root or another ancestor
directory:

```xml
<Project>
  <PropertyGroup>
    <EnableNETAnalyzers>true</EnableNETAnalyzers>
    <AnalysisMode>Recommended</AnalysisMode>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="DynamicsCrm.DevKit.Analyzers" Version="4.12.34.56">
      <PrivateAssets>all</PrivateAssets>
    </PackageReference>
    <PackageReference Include="DataverseAnalyzer" Version="1.0.12">
      <PrivateAssets>all</PrivateAssets>
    </PackageReference>
  </ItemGroup>
</Project>
```

Legacy projects still need their own `EffectiveAnalysisLevel` and analyzer
package reference. For a fork or application that standardizes on different
property names or modes, override the `staticAnalysis.ecosystems.dotnet` defaults
in `alm-config-defaults.psd1` (fork) or `alm-config.psd1` (application).

### Recommended Dataverse analyzer packages

The shipped `dotnet.requiredAnalyzerPackages` combination is the two community
analyzer packages with the broadest useful coverage for plugins and Dataverse SDK
consumer code:

- **`DynamicsCrm.DevKit.Analyzers`** — 21 `DEVKIT` diagnostics for plugin,
  workflow and sandbox anti-patterns: filtering attributes, `ColumnSet(true)`,
  plugin images, deprecated SDK requests, null `EntityReference`, batch requests
  in plugins, stateless `IPlugin` classes, parallel execution, HTTP keep-alive and
  timeout, `InvalidPluginExecutionException`, `ITracingService`, high-impact
  Retrieve/RetrieveMultiple registrations, AppDomain events, blocking async,
  unpublished metadata, console/file I/O, `context.Depth` recursion checks and
  data source registration.
- **`DataverseAnalyzer`** — `CT` diagnostics covering `Entity.ContainsAttributes`,
  Create/Delete plugin step restrictions, QueryExpression column names with
  generated early-bound helpers, duplicate DI parameter types, plugin XML
  documentation and related style checks. Its style rules `CT0001`, `CT0003` and
  `CT0004` default to error; tune them in `.editorconfig` if the repository does
  not want brace-style enforcement.

Add both as private analyzer references in SDK-style projects and in legacy
projects that use `PackageReference`:

```xml
<ItemGroup>
  <PackageReference Include="DynamicsCrm.DevKit.Analyzers" Version="4.12.34.56">
    <PrivateAssets>all</PrivateAssets>
  </PackageReference>
  <PackageReference Include="DataverseAnalyzer" Version="1.0.12">
    <PrivateAssets>all</PrivateAssets>
  </PackageReference>
</ItemGroup>
```

`DynamicsCrm.DevKit.Analyzers` also installs its analyzer for legacy
`packages.config` projects. `DataverseAnalyzer`'s `packages.config` install script
only prints a message and does not register its analyzer assembly; use
`PackageReference` for `DataverseAnalyzer` in legacy project files, or add its
analyzer DLL with an explicit `Analyzer` item. `Microsoft.CodeAnalysis.NetAnalyzers`
remains the legacy framework code-quality analyzer required by
`legacyAnalyzerPackage`.

An optional `.editorconfig` snippet for tuning rule severities:

```ini
[*.cs]
dotnet_diagnostic.DEVKIT1012.severity = suggestion
dotnet_diagnostic.CT0001.severity = warning
dotnet_diagnostic.CT0003.severity = warning
dotnet_diagnostic.CT0004.severity = warning
```

Forks can change `requiredAnalyzerPackages` in `alm-config-defaults.psd1`; an
empty array requires no additional analyzer packages.

## Configure checks and exclusions

Use **Advanced > Static analysis** in guided setup (browser or console) to edit the
checks. The editor uses a form for effective on/off states, tables with row actions for
excluded project folders and list overrides, and nested JavaScript and TypeScript (npm)
and .NET analyzer editors. It preserves unknown configuration members and never edits
project ESLint or MSBuild files.

![Static analysis editor showing check states, excluded project folders and actions](./screenshots/static-analysis-editor.png)

The main menu shows effective npm and .NET check status and a table of excluded project
folders with Remove actions. Select **Configure JavaScript and TypeScript checks** to
toggle npm checks, edit the preset import path and lint script settings, and add, edit
or remove required npm packages, preset files and ESLint config files in tables with
Remove actions. Select **Configure .NET analyzer checks** for the .NET project pattern,
MSBuild property names, analyzer packages and accepted analysis modes. Scalar values
show their effective value and can be reset to the shared default; additional list
entries append to the shared defaults.

![JavaScript and TypeScript static analysis editor with form settings and list tables](./screenshots/static-analysis-npm-editor.png)

The CLI exposes `alm4d static-analysis show` for effective settings and
`alm4d static-analysis set` for `--npm`, `--dotnet`, `--exclude`, `--clear-exclude` and
`--reset`. Advanced scalar and list overrides can still be edited directly under
`staticAnalysis` in `alm-config.psd1`.

BUILD evaluates the checks and reports each gap as an advisory configuration
warning with an `ALM-100` to `ALM-116` ID. Warnings link to their documentation
page and can be suppressed or escalated to BUILD errors when a project
intentionally uses a different setup. See
[configuration warnings](../config/configuration-warnings.md) for the warning
catalogue, suppression syntax and error escalation.

See [Recommended Static Analysis](../config/alm-config.md#recommended-static-analysis)
for the full setting reference and exact checks.
