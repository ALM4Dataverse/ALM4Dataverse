# ALM-110: .NET analysis mode is too low

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project sets `AnalysisMode` to a value outside the accepted baseline, so it does not use the recommended analyzer set.

## Potential impact

Fewer analyzers run than the recommended baseline expects. Code-quality and security findings that would be reported in other repositories may be missed here.

## Solution

In guided setup, open **Advanced > Static analysis** and review the accepted analysis modes, or exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Set `AnalysisMode` to `Recommended`, `All` or `AllEnabledByDefault`, or use a compound `AnalysisLevel` such as `latest-Recommended` in the project or a shared props file. Edit `staticAnalysis.ecosystems.dotnet.acceptedAnalysisModes` to change the accepted modes.

**Verify the fix.** Check the effective analysis mode in the release build. Review newly enabled findings before making them blocking.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
