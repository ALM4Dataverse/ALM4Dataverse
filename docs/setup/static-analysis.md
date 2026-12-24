# Recommended Static Analysis

ALM4Dataverse ships a recommended baseline for npm JavaScript, TypeScript and
React projects and checks Microsoft's recommended .NET analyzer settings for
SDK-style and legacy .NET Framework project files. Projects own their analyzer
configuration and install the ALM4Dataverse analyzer packages directly from npm and
NuGet. BUILD checks that every detected project uses the recommended configuration
and reports gaps as configuration warnings, without injecting or rewriting project
files.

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
files remain project-owned and are never modified by setup. Check [what BUILD does and
doesn't prove](#scope-and-limits) before relying on it.

> **Concepts first:** Decide [which faults tests catch and which rules catch](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/unit-testing-and-static-analysis/).

## npm: JavaScript, TypeScript and React

The npm baseline is the published `@alm4dataverse/dataverse-analyzers` ESLint
flat-config preset (version 0.2.1). It composes ESLint's recommended rules,
`typescript-eslint` recommended rules, React Hooks recommended rules, the Power Apps
checker rules from `@microsoft/eslint-plugin-power-apps`, and Dataverse-specific
rules that flag unsafe FetchXML and OData queries, queries in loops, leading wildcard
filters, missing column selection, unguarded form context access and hard-coded
GUIDs.

The preset requires Node.js 20.19 or newer, ESLint 10, and TypeScript 5.9 or newer
below 6.1.

### Configure each npm project

Install the preset and its peer dependencies in each `package.json` project (for
example a PCF component or a bundled web-resource project):

```powershell
npm install --save-dev eslint typescript @alm4dataverse/dataverse-analyzers
```

Add a lint script:

```json
{
  "scripts": {
    "lint": "eslint ."
  }
}
```

Add an `eslint.config.mjs` beside the project's `package.json`:

```javascript
import dataverse from '@alm4dataverse/dataverse-analyzers'

export default [
    ...dataverse,
    {
        rules: {
            // Optional project-specific overrides go after the recommended preset.
        },
    },
]
```

The preset ignores `node_modules`, `dist`, `build`, `out`, `bin`, `obj` and
`generated` folders and `*.min.js` files by default. It applies to `.js`, `.mjs`,
`.cjs`, `.jsx`, `.ts` and `.tsx` files and recognizes the `Xrm` and
`ComponentFramework` globals used by Dataverse client scripts.

The preset includes these Dataverse-specific rules:

- `@alm4dataverse/no-unsafe-fetchxml` (error) - unescaped dynamic values in FetchXML.
- `@alm4dataverse/no-unsafe-odata-query` (error) - unescaped dynamic values in OData
  query strings and API URLs.
- `@alm4dataverse/no-query-in-loop` (warning) - `Xrm.WebApi` calls inside loops or
  iteration callbacks.
- `@alm4dataverse/no-leading-wildcard-filter` (warning) - leading wildcard filters in
  FetchXML and OData strings.
- `@alm4dataverse/require-query-select` (warning) - retrieve calls without `$select`
  or explicit FetchXML attributes.
- `@alm4dataverse/require-form-context-guard` (warning) - unguarded
  `formContext.getAttribute` and `getControl` results.
- `@alm4dataverse/no-hardcoded-guid` (warning) - hard-coded GUID literals outside test
  files.

The default FetchXML escaping helper names are `escapeFetchXml`,
`escapeFetchXmlValue`, `escapeXml` and `encodeXml`. The default OData helper names
are `escapeOData`, `escapeODataString`, `escapeODataValue` and `encodeOData`.
`Number`, `parseInt`, `parseFloat` and `Boolean` coercions are accepted as safe
values. Configure different helper names or reviewed GUIDs after spreading the
preset, for example:

```javascript
'@alm4dataverse/no-unsafe-odata-query': [
    'error',
    { sanitizers: ['escapeODataValue', 'myODataEscaper'] },
],
'@alm4dataverse/no-hardcoded-guid': [
    'warn',
    { allowed: ['11111111-2222-3333-4444-555555555555'] },
],
```

`encodeURIComponent` alone is not treated as a sanitizer because it leaves the single
quote `'` unescaped for OData string literals and does not XML-escape FetchXML
attribute values. See the
[`@alm4dataverse/dataverse-analyzers` documentation](https://alm4dataverse.github.io/dataverse-analyzers/stable/javascript/)
for the full rule reference and options.

Run `npm run lint` locally and in any project-specific workflow to apply the rules.
BUILD checks the package declaration, lint script, ESLint config file and preset
import; it does not run ESLint or modify project files.

## dotnet: .NET Core and .NET Framework

The dotnet baseline uses the .NET analyzers (`CAxxxx` code quality rules) included
with the .NET SDK or the `Microsoft.CodeAnalysis.NetAnalyzers` package for legacy
project files, together with the ALM4Dataverse
`ALM4Dataverse.DataverseAnalyzers` NuGet package (version 0.2.0) for Dataverse-specific
Roslyn rules. BUILD checks every `.csproj` matching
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
  <ItemGroup>
    <PackageReference Include="ALM4Dataverse.DataverseAnalyzers" Version="0.2.0" PrivateAssets="all" />
  </ItemGroup>
</Project>
```

Or install the analyzer package from the command line:

```powershell
dotnet add package ALM4Dataverse.DataverseAnalyzers
```

`EnableNETAnalyzers` may be omitted when every target framework is .NET 5 or
later because analysis is enabled by default there. Set it to `true` when
targeting .NET Framework, .NET Standard, older .NET Core, or multiple frameworks;
BUILD reports `ALM-109` when it is needed. Setting it to `false`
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
the old ToolsVersion project format) must reference the analyzer NuGet packages and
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
    <PackageReference Include="ALM4Dataverse.DataverseAnalyzers" Version="0.2.0">
      <PrivateAssets>all</PrivateAssets>
    </PackageReference>
  </ItemGroup>
</Project>
```

If the project uses `packages.config`, add the packages there instead and keep the
`EffectiveAnalysisLevel` and `AnalysisMode` properties. The
`ALM4Dataverse.DataverseAnalyzers` NuGet package includes an install script that
registers its analyzer when installed from the NuGet Package Manager. BUILD accepts
package evidence from a `PackageReference`, an `Analyzer` item, or a
`packages.config` entry. It does not require `EnableNETAnalyzers` for legacy project
files because the analyzer package supplies the analyzers; Microsoft recommends not
combining the package with `EnableNETAnalyzers=true`.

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
    <PackageReference Include="ALM4Dataverse.DataverseAnalyzers" Version="0.2.0">
      <PrivateAssets>all</PrivateAssets>
    </PackageReference>
  </ItemGroup>
</Project>
```

Legacy projects still need their own `EffectiveAnalysisLevel` and
`Microsoft.CodeAnalysis.NetAnalyzers` package reference. For a fork or application
that standardizes on different property names or modes, override the
`staticAnalysis.ecosystems.dotnet` defaults in `alm-config-defaults.psd1` (fork) or
`alm-config.psd1` (application).

### Recommended Dataverse analyzer package

The shipped `dotnet.requiredAnalyzerPackages` default is the ALM4Dataverse Roslyn
analyzer package for Dataverse plug-ins, custom workflow activities and .NET clients
that use `Microsoft.Xrm.Sdk` or `Microsoft.PowerPlatform.Dataverse.Client`:

- **`ALM4Dataverse.DataverseAnalyzers`** (0.2.0) provides `DV` diagnostics for query
  performance and security (`DV0001`-`DV0015`, such as `ColumnSet(true)`, secrets in
  connection strings, hard-coded environment URLs and GUIDs, dynamic FetchXML/OData,
  queries inside loops and `ServiceClient` disposal) and for plug-in and workflow
  reliability (`DV0101`-`DV0120`, such as stateless plug-ins, parallel execution,
  file and console I/O, `InvalidPluginExecutionException`, `ITracingService`,
  filtering attributes, blocking async calls, AppDomain events, swallowed exceptions,
  updating the triggering record and calling the Dataverse Web API from a plug-in).
- The analyzer targets `netstandard2.0` and requires Visual Studio 2022 17.8 or newer
  or the .NET SDK 8 or newer. It supports SDK-style projects and legacy packages.config
  projects through its NuGet install script.

Configure rule severities in `.editorconfig` when a project needs a different
severity:

```ini
[*.cs]
dotnet_diagnostic.DV0001.severity = warning
dotnet_diagnostic.DV0003.severity = error
dotnet_diagnostic.DV0107.severity = none
```

Rules can also be configured by category such as `Dataverse.Performance`,
`Dataverse.Design`, `Dataverse.Security`, `Dataverse.Reliability` and
`Dataverse.Usage`. See the
[ALM4Dataverse.DataverseAnalyzers documentation](https://alm4dataverse.github.io/dataverse-analyzers/stable/)
for the full rule reference, examples and configuration guidance.

`Microsoft.CodeAnalysis.NetAnalyzers` remains the legacy framework code-quality
analyzer required by `legacyAnalyzerPackage`. Forks can change
`requiredAnalyzerPackages` in `alm-config-defaults.psd1`; an empty array requires no
additional analyzer packages.

## What the shared defaults expect

- **npm** projects, or a workspace ancestor, declare
  `@alm4dataverse/dataverse-analyzers`, `eslint` and `typescript`; provide one of the
  accepted flat ESLint config files; import `@alm4dataverse/dataverse-analyzers`; and
  define a `lint` script whose command matches `eslint`.
- **.NET** projects reference `ALM4Dataverse.DataverseAnalyzers`; SDK-style projects
  enable analyzers when required and use an accepted analysis mode or compound analysis
  level; legacy projects set `EffectiveAnalysisLevel` and reference
  `Microsoft.CodeAnalysis.NetAnalyzers` and `ALM4Dataverse.DataverseAnalyzers`.

Array overrides append to the shared list rather than replacing it.

## Configure checks and exclusions

Use **Advanced > Static analysis** in guided setup (browser or console) to edit the
checks. The editor uses a form for effective on/off states, tables with row actions for
excluded project folders and list overrides, and nested JavaScript and TypeScript (npm)
and .NET analyzer editors. It preserves unknown configuration members and never edits
project ESLint or MSBuild files.

![Static analysis editor showing check states, excluded project folders and actions](./screenshots/static-analysis-editor.png)

The main menu shows effective npm and .NET check status and a table of excluded project
folders with Remove actions. Select **Configure JavaScript and TypeScript checks** to
toggle npm checks, edit the preset import and lint script settings, and add, edit or
remove required npm packages and ESLint config files in tables with Remove actions.
Select **Configure .NET analyzer checks** for the .NET project pattern, MSBuild property
names, analyzer packages and accepted analysis modes. Scalar values show their
effective value and can be reset to the shared default; additional list entries append
to the shared defaults.

![JavaScript and TypeScript static analysis editor with form settings and list tables](./screenshots/static-analysis-npm-editor.png)

The CLI exposes `alm4d static-analysis show` for effective settings and
`alm4d static-analysis set` for `--npm`, `--dotnet`, `--exclude`, `--clear-exclude` and
`--reset`. Advanced scalar and list overrides can still be edited directly under
`staticAnalysis` in `alm-config.psd1`.

BUILD evaluates the checks and reports each gap as an advisory configuration
warning with an `ALM-100` to `ALM-114` ID. The same project discovery and excluded
project folders also apply to the `ALM-115` to `ALM-117` repository diagnostics for
missing project tests and dependency update configuration. Warnings link to their
documentation page and can be suppressed or escalated to BUILD errors when a project
intentionally uses a different setup. See
[configuration warnings](../config/configuration-warnings.md) for the warning
catalogue, suppression syntax and error escalation.

See [Recommended Static Analysis](../config/alm-config.md#recommended-static-analysis)
for the full setting reference and exact checks.

## Scope and limits

The recommendations complement, rather than replace, a project's compiler and lint
tooling, Solution Checker and application tests:

- BUILD checks that the recommended packages and configuration are declared. It does not
  run ESLint or compile projects to collect analyzer diagnostics; those diagnostics
  appear when the project builds and lints with its own toolchain.
- The analyzer packages do not download Dataverse metadata or inspect environment
  configuration. Their rule documentation explains each rule's scope, default severity,
  configuration options and limits.
- Suppressing a configuration warning hides the configuration advisory, not the
  analyzer diagnostics that running ESLint or compiling the project may still report.
- Setup changes only `staticAnalysis` in `alm-config.psd1`; edits to `package.json`,
  ESLint config, `.csproj`, `Directory.Build.props` and `.editorconfig` remain project
  work reviewed in the application repository.
