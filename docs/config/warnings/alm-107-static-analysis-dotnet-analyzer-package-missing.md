# ALM-107: Static analysis .NET analyzer package missing

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project does not reference a required analyzer package.

## Why it appears

The project and its ancestor `Directory.Build.props` files do not reference every package in `staticAnalysis.ecosystems.dotnet.requiredAnalyzerPackages` through `PackageReference`, an `Analyzer` item, or `packages.config`.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Add the missing analyzer package to the project or shared props file as a private analyzer reference. Legacy `packages.config` projects can list the package in `packages.config` when its installer supports analyzer registration.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-107` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
