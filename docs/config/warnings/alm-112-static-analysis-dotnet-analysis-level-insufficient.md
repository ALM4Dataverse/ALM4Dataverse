# ALM-112: .NET analysis level is too low

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project sets `AnalysisLevel` without setting `AnalysisMode`, and the level does not end with an accepted mode suffix such as `-Recommended`.

## Potential impact

The analysis level selects an analyzer set below the recommended baseline, so fewer warnings and findings are produced than expected.

## Solution

In guided setup, open **Advanced > Static analysis** and review the accepted analysis modes, or exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Change `AnalysisLevel` in the project or a shared props file to a compound value ending in `-Recommended`, `-All` or `-AllEnabledByDefault`, or set `AnalysisMode` directly. Edit `staticAnalysis.ecosystems.dotnet.acceptedAnalysisModes` to change the accepted modes.

**Verify the fix.** Compare the effective analysis level with the required level for the selected SDK. Rebuild and inspect newly enabled findings.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
