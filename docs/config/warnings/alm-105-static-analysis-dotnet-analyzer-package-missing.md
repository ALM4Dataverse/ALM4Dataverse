# ALM-105: .NET project is missing required analyzer packages

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project does not reference a package listed in `staticAnalysis.ecosystems.dotnet.requiredAnalyzerPackages`, by default `ALM4Dataverse.DataverseAnalyzers`.

## Potential impact

The recommended Dataverse Roslyn analyzers do not run for the project, so plug-in, workflow and client issues they detect can reach deployment. Analyzer behavior also differs from other repositories.

## Solution

In guided setup, open **Advanced > Static analysis** and review the required analyzer packages, or exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Guided setup's plug-in scaffold and `alm4d scaffold plugin` add a `Directory.Build.props` file with the analyzer package and recommended analyzer settings for new plug-in and test projects. For an existing project, add `ALM4Dataverse.DataverseAnalyzers` (for example with `PackageReference Include="ALM4Dataverse.DataverseAnalyzers" Version="0.2.0" PrivateAssets="all"`) to the project or a shared props file. Legacy `packages.config` projects can install the package from NuGet, whose install script registers its analyzer. Edit `staticAnalysis.ecosystems.dotnet.requiredAnalyzerPackages` to change the required packages.

**Verify the fix.** Restore packages and check the compiler actually loads the analyzer. A package reference does not prove a rule executes.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
