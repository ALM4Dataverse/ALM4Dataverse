# ALM-111: Static analysis .NET analysis mode missing

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project does not set an analysis mode that the recommended baseline accepts.

## Why it appears

An SDK-style project has neither a configured `AnalysisMode` nor an accepted compound
`AnalysisLevel`, so its analyzer breadth is not controlled by the baseline. A legacy
non-SDK .NET Framework project has no `AnalysisMode`; `AnalysisLevel` is not an
accepted substitute for legacy projects.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Set `AnalysisMode` to `Recommended`, `All`, or `AllEnabledByDefault`.

- In an SDK-style project you can instead set `AnalysisLevel` to a compound value
  ending in one of those modes, for example `latest-Recommended`.
- A legacy .NET Framework project must set `AnalysisMode`; setting `AnalysisLevel`
  alone does not clear this warning.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-111` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Check whether a shared props file supplies the analysis mode. Compare what the build evaluates with what the repository check can read.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
