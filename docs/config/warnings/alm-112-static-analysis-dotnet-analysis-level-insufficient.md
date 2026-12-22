# ALM-112: Static analysis .NET analysis level insufficient

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project uses an analysis level outside the accepted baseline.

## Why it appears

The project sets `AnalysisLevel` without setting `AnalysisMode`, and the level does not end with an accepted mode suffix such as `-Recommended`.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Change `AnalysisLevel` to a compound value ending in `-Recommended`, `-All`, or `-AllEnabledByDefault`, or set `AnalysisMode` directly.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-112` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Compare the effective analysis level with the required level for the selected SDK. Rebuild and inspect newly enabled findings.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
