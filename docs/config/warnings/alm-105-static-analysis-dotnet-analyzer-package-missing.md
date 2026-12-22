# ALM-105: Static analysis .NET analyzer package missing

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project does not reference a required analyzer package.

## Why it appears

The project and its ancestor `Directory.Build.props` files do not reference every package in `staticAnalysis.ecosystems.dotnet.requiredAnalyzerPackages` through `PackageReference`, an `Analyzer` item, or `packages.config`. By default the required package is `ALM4Dataverse.DataverseAnalyzers`, the ALM4Dataverse Roslyn analyzer package for Dataverse plug-ins, workflows and .NET clients.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Add `ALM4Dataverse.DataverseAnalyzers` (for example with `PackageReference Include="ALM4Dataverse.DataverseAnalyzers" Version="0.2.0" PrivateAssets="all"`) to the project or shared props file. Legacy `packages.config` projects can install the package from NuGet, whose install script registers its analyzer.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-105` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Restore packages and check the compiler actually loads the analyzer. A package reference doesn't prove a rule executes.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
