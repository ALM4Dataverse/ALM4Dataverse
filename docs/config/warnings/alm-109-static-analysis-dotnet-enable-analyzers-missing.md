# ALM-109: .NET analyzers are not enabled

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project targets .NET Framework, .NET Standard, older .NET Core or multiple frameworks without setting `EnableNETAnalyzers` to `true`. Analyzers are not enabled by default in those target configurations.

## Potential impact

The recommended .NET analyzers do not run for the project, so code-quality and security findings are missing from the build output.

## Solution

In guided setup, open **Advanced > Static analysis** and exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Guided setup's plug-in scaffold and `alm4d scaffold plugin` write a `Directory.Build.props` file with `<EnableNETAnalyzers>true</EnableNETAnalyzers>`. For an existing project, set that property in the project or an ancestor `Directory.Build.props` file. Edit `staticAnalysis.ecosystems.dotnet.enableAnalyzersProperty` to check a different property, or edit `staticAnalysis.exclude` to skip the project.

**Verify the fix.** Verify the effective `EnableNETAnalyzers` value for the target framework and build configuration. Check an actual compiler diagnostic as well as the declaration.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
