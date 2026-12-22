# ALM-109: Static analysis .NET EnableNETAnalyzers missing

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project targets an older framework without enabling analyzers.

## Why it appears

The project targets .NET Framework, .NET Standard, older .NET Core, or multiple frameworks and does not set `EnableNETAnalyzers` to `true`. Analyzers are not enabled by default in those target configurations.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Set `<EnableNETAnalyzers>true</EnableNETAnalyzers>` in the project or its shared `Directory.Build.props` file.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-109` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Verify the effective `EnableNETAnalyzers` value for the target framework and build configuration. Check an actual compiler diagnostic as well as the declaration.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
