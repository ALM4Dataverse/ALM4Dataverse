# ALM-113: Legacy .NET project analysis level is not set

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A legacy .NET Framework project does not set the configured analysis level property, normally `EffectiveAnalysisLevel`, so the analyzer package may not run at the expected level.

## Potential impact

The legacy project may produce fewer analyzer findings or run at a different analysis level than the recommended baseline expects.

## Solution

In guided setup, open **Advanced > Static analysis** and exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Add `<EffectiveAnalysisLevel>9</EffectiveAnalysisLevel>` to the project or a shared props file. Edit `staticAnalysis.ecosystems.dotnet.legacyAnalysisLevelProperty` to check a different property, or edit `staticAnalysis.exclude` to skip the project.

**Verify the fix.** Check the legacy project's effective analysis level in a clean build. Do not assume an SDK-style project's defaults apply to it.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
