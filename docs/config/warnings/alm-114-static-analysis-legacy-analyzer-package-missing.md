# ALM-114: Static analysis legacy .NET analyzer package missing

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A legacy .NET Framework project does not reference the legacy analyzer package.

## Why it appears

In addition to `ALM4Dataverse.DataverseAnalyzers` (reported by `ALM-105`), the legacy project does not reference `staticAnalysis.ecosystems.dotnet.legacyAnalyzerPackage` (by default `Microsoft.CodeAnalysis.NetAnalyzers`) through `PackageReference`, an `Analyzer` item, or `packages.config`. The built-in .NET analyzers are not available in the legacy framework project type.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Add the `Microsoft.CodeAnalysis.NetAnalyzers` analyzer package reference to the legacy project. If it uses `packages.config`, ensure the package appears there; otherwise add a private `PackageReference` or explicit `Analyzer` item.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-114` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Restore the legacy project's packages and confirm the compiler loads the analyzer from the expected location. Recheck after clearing local build output.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
