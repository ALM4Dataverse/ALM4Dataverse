# ALM-111: .NET analysis mode is not set

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project does not set an analysis mode that the recommended baseline accepts. An SDK-style project has neither a configured `AnalysisMode` nor an accepted compound `AnalysisLevel`; a legacy non-SDK .NET Framework project has no `AnalysisMode`.

## Potential impact

The project's analyzer breadth is not controlled by the recommended baseline, so analyzer rules may not run or may differ from other projects.

## Solution

In guided setup, open **Advanced > Static analysis** and review the accepted analysis modes, or exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Guided setup's plug-in scaffold and `alm4d scaffold plugin` write a shared `Directory.Build.props` file with `AnalysisMode` set to `Recommended`. For an existing project:

- In an SDK-style project, set `AnalysisMode` to `Recommended`, `All` or `AllEnabledByDefault`, or set `AnalysisLevel` to a compound value ending in one of those modes, for example `latest-Recommended`, in the project or a shared props file.
- A legacy .NET Framework project must set `AnalysisMode` in the project or a shared props file; setting `AnalysisLevel` alone does not satisfy the baseline.

Edit `staticAnalysis.ecosystems.dotnet` in `alm-config.psd1` to change the defaults.

**Verify the fix.** Check whether a shared props file supplies the analysis mode. Compare what the build evaluates with what the repository check can read.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
