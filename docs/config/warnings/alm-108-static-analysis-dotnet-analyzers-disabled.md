# ALM-108: .NET analyzers are disabled

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project or an ancestor `Directory.Build.props` file explicitly disables .NET analyzers by setting `EnableNETAnalyzers` to `false`.

## Potential impact

The Microsoft .NET analyzers that the recommended baseline expects are turned off for the project. Compiler warnings and quality findings are not produced, so issues can reach deployment unnoticed.

## Solution

In guided setup, open **Advanced > Static analysis** and exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Remove the `EnableNETAnalyzers=false` setting from the project or the relevant `Directory.Build.props` file, or change it to `true`. Edit `staticAnalysis.ecosystems.dotnet.enableAnalyzersProperty` to check a different property, or edit `staticAnalysis.exclude` to skip the project.

**Verify the fix.** Inspect the effective build properties in the CI configuration. Check that an intentional violation in a temporary test change produces a diagnostic.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
