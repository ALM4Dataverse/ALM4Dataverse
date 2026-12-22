# ALM-108: Static analysis .NET analyzers disabled

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project explicitly disables .NET analyzers.

## Why it appears

The SDK-style project or an ancestor props file sets `EnableNETAnalyzers` to `false`, which turns off the Microsoft .NET analyzers that the recommended baseline expects.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Remove the `EnableNETAnalyzers=false` setting or change it to `true` in the project or the relevant `Directory.Build.props` file.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-108` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Inspect the effective build properties in the CI configuration. Check that an intentional violation in a temporary test change produces a diagnostic.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
