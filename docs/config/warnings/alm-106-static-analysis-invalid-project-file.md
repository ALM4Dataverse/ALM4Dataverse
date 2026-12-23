# ALM-106: Project file cannot be read

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A detected .NET project file could not be read as MSBuild XML, or it does not have a `Project` root element.

## Potential impact

The project cannot be built or checked for analyzer settings until the file is repaired. Static analysis and BUILD fail or skip the project, so its analyzer configuration is unknown.

## Solution

In guided setup, open **Advanced > Static analysis** and exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Fix the malformed MSBuild XML in the project file so it has a `Project` root element, or remove the file if it is not a real project. Edit `staticAnalysis.exclude` to skip a folder that should not be analysed.

**Verify the fix.** Load the project with the same SDK used by the build. Repair malformed XML before deciding whether the analyzer is missing.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
