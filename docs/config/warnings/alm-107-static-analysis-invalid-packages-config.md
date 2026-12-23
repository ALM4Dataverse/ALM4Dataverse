# ALM-107: Legacy packages.config cannot be read

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A legacy NuGet `packages.config` file is not valid XML, so analyzer package references in it cannot be read.

## Potential impact

Legacy analyzer package evidence is unavailable for the project, and package restore may fail. The project may be reported as missing analyzers even when they are intended.

## Solution

In guided setup, open **Advanced > Static analysis** and exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Fix the XML in `packages.config`, or remove the malformed file if the project no longer uses legacy NuGet packages. Edit `staticAnalysis.exclude` to skip a folder that should not be analysed.

**Verify the fix.** Parse `packages.config` and restore the legacy project from a clean checkout. Check the resolved analyzer package version.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
