# Recommended Static Analysis

ALM4Dataverse recommends a shared static analysis baseline for the source projects in
an application repository. It covers npm JavaScript, TypeScript and React projects and
.NET Framework and modern .NET projects. The goal is to make common Dataverse
performance, reliability and security checks easy to adopt without taking ownership of
project files or tooling.

The feature has three parts:

- **Published analyzer packages** that projects install and configure themselves.
- **Shared defaults** in `alm-config-defaults.psd1` that state which packages and
  settings BUILD expects and that applications can override in `alm-config.psd1`.
- **Checks and warnings** in guided setup, the CLI and BUILD that report missing
  recommendations without modifying project configuration.

Project ESLint and MSBuild files always stay project-owned. ALM4Dataverse checks that
they follow the recommended configuration; it does not inject, generate or rewrite
them.

## Project-Owned Analyzer Packages

The analyzers are distributed as two standalone packages, each usable in any Dataverse
project without ALM4Dataverse.

### npm: JavaScript, TypeScript and React

The npm package is
[`@alm4dataverse/dataverse-analyzers`](https://alm4dataverse.github.io/dataverse-analyzers/stable/javascript/),
an ESLint flat-config preset for Node.js 20.19 or newer, ESLint 10 and TypeScript 5.9.
It combines ESLint recommended rules, `typescript-eslint` recommended rules, React
Hooks rules, the Power Apps checker rules and Dataverse-specific rules for FetchXML and
OData query safety, queries in loops, leading wildcard filters, selected columns, form
context guards and hard-coded GUIDs.

A project declares the preset and its peer dependencies, imports the preset in its flat
ESLint config, and defines a lint script. The preset's rule options and default
severities are documented in the
[JavaScript and TypeScript rule reference](https://alm4dataverse.github.io/dataverse-analyzers/stable/javascript-rules/).

### .NET: Plug-ins, Workflows and Clients

The .NET package is
[`ALM4Dataverse.DataverseAnalyzers`](https://alm4dataverse.github.io/dataverse-analyzers/stable/getting-started/),
a Roslyn analyzer package for plug-ins, custom workflow activities and .NET
applications that use `Microsoft.Xrm.Sdk` or `Microsoft.PowerPlatform.Dataverse.Client`.
It contributes `DV` rules for query performance and security, client lifetime and
secrets, and plug-in reliability. It works with SDK-style projects and legacy .NET
Framework projects and is configured through standard `.editorconfig` severities and
categories. See the [Roslyn rule reference](https://alm4dataverse.github.io/dataverse-analyzers/stable/rules/)
and [configuration guide](https://alm4dataverse.github.io/dataverse-analyzers/stable/configuration/).

Alongside that package, the recommended .NET baseline expects the standard .NET
analyzer settings (`EnableNETAnalyzers`, `AnalysisMode` or `AnalysisLevel`) and, for
legacy non-SDK projects, `Microsoft.CodeAnalysis.NetAnalyzers` and
`EffectiveAnalysisLevel`.

## Shared Defaults And Overrides

The canonical defaults live in
[`alm-config-defaults.psd1`](../../alm-config-defaults.psd1) under
`staticAnalysis.ecosystems`. They enable both ecosystems with these expectations:

- **npm** projects, or a workspace ancestor, declare
  `@alm4dataverse/dataverse-analyzers`, `eslint` and `typescript`; provide one of the
  accepted flat ESLint config files; import `@alm4dataverse/dataverse-analyzers`; and
  define a `lint` script whose command matches `eslint`.
- **.NET** projects reference `ALM4Dataverse.DataverseAnalyzers`; SDK-style projects
  enable analyzers when required and use an accepted analysis mode or compound analysis
  level; legacy projects set `EffectiveAnalysisLevel` and reference
  `Microsoft.CodeAnalysis.NetAnalyzers` and `ALM4Dataverse.DataverseAnalyzers`.

Fork maintainers can change the shared defaults for every application. An application
can disable either ecosystem, exclude project folders, override scalar values and
append packages or accepted config file names in `alm-config.psd1`. Array overrides
append to the shared list rather than replacing it. The
[configuration reference](../config/alm-config.md#recommended-static-analysis) lists
every setting and default.

Guided setup edits these settings from **Advanced > Static analysis** in browser and
console setup. The step is setup-managed in the configuration ownership report and
preserves unknown members in hand-edited configuration. The `alm4d static-analysis show`
and `alm4d static-analysis set` commands expose the same effective settings and common
toggles to scripts and coding agents. See the
[recommended static analysis setup guide](../setup/static-analysis.md) for installation
examples, project configuration and editor workflows.

## How Checks And Warnings Work

During BUILD, the checker discovers npm projects (`package.json`) and .NET project files
matching `staticAnalysis.ecosystems.dotnet.projectFilePattern`, skipping dependency,
generated and excluded directories. For each project it checks the declared packages,
lint script, ESLint configuration, MSBuild properties and analyzer package references
using repository files only; it does not connect to Dataverse or call an external
service.

Each gap is reported through the shared configuration warning catalogue with an
`ALM-100` to `ALM-114` ID and a documentation link:

- `ALM-100` to `ALM-104` cover npm dependencies, the lint script, ESLint config presence
  and preset import, and invalid `package.json` content.
- `ALM-105` to `ALM-114` cover the required .NET analyzer package, malformed project or
  `packages.config` files, disabled or missing analyzer settings, analysis mode or level
  settings, and legacy analyzer requirements.

The warnings are advisory. A repository can keep the recommended baseline, adjust
`staticAnalysis` to match a deliberate choice, suppress individual findings with a
justification, or promote chosen IDs to BUILD errors with `warningErrors`. See the
[configuration warnings reference](../config/configuration-warnings.md) for the full
catalogue and suppression controls.

The same project discovery and `staticAnalysis.exclude` patterns also feed the
project diagnostics `ALM-115` to `ALM-117`, which flag detected npm or .NET projects
without apparent tests and detected technologies without enabled dependency update
configuration. Those checks remain advisory heuristics; they do not replace running
the project's tests or confirming that a dependency update tool is scheduled.

## Scope And Limits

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

## Related Pages

- [Recommended static analysis setup guide](../setup/static-analysis.md)
- [ALM configuration reference](../config/alm-config.md#recommended-static-analysis)
- [Configuration warnings reference](../config/configuration-warnings.md)
- [Quality and validation](../usage/quality-and-validation.md)
- [Application repository layout](application-repository.md)
- [Responsibilities and limits](responsibilities.md)
- [Static analysis CLI commands](../cli/static-analysis.md)
