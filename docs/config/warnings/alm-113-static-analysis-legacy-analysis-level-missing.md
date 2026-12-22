# ALM-113: Static analysis legacy .NET analysis level missing

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A legacy .NET Framework project does not set EffectiveAnalysisLevel.

## Why it appears

Legacy non-SDK .NET Framework projects require the configured `EffectiveAnalysisLevel` property (normally `9`) so the analyzer package runs at the expected level.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Add `<EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>` to the project or its shared props file.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-113` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Check the legacy project's effective analysis level in a clean build. Don't assume an SDK-style project's defaults apply to it.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
