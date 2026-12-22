# ALM-110: Static analysis .NET analysis mode insufficient

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project uses an analysis mode outside the accepted baseline.

## Why it appears

The project sets `AnalysisMode` to a value that is not listed in `staticAnalysis.ecosystems.dotnet.acceptedAnalysisModes`, so it does not use the recommended analyzer set.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Set `AnalysisMode` to `Recommended`, `All`, or `AllEnabledByDefault`, or use a compound `AnalysisLevel` such as `latest-Recommended`.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-110` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Check the effective analysis mode in the release build. Review newly enabled findings before making them blocking.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
