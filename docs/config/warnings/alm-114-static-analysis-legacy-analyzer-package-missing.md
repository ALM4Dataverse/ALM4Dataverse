# ALM-114: Legacy .NET project is missing analyzer packages

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A legacy .NET Framework project does not reference the legacy analyzer package configured by `staticAnalysis.ecosystems.dotnet.legacyAnalyzerPackage`, normally `Microsoft.CodeAnalysis.NetAnalyzers`, in addition to `ALM4Dataverse.DataverseAnalyzers`.

## Potential impact

The built-in .NET analyzers are not available in the legacy framework project, so quality and security findings the baseline expects are not produced.

## Solution

In guided setup, open **Advanced > Static analysis** and review the legacy analyzer package setting, or exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Add the `Microsoft.CodeAnalysis.NetAnalyzers` analyzer package reference to the legacy project through `PackageReference`, an explicit `Analyzer` item or `packages.config`. Edit `staticAnalysis.ecosystems.dotnet.legacyAnalyzerPackage` to use a different package.

**Verify the fix.** Restore the legacy project's packages and confirm the compiler loads the analyzer from the expected location. Recheck after clearing local build output.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
