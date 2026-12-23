# ALM-104: package.json cannot be read

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A detected npm project has a `package.json` that cannot be read as a JSON object, or its root value is not a JSON object.

## Potential impact

The project cannot be checked for required packages, lint scripts or other npm configuration, and dependency restore or the project build may fail until the file is fixed.

## Solution

In guided setup, open **Advanced > Static analysis** and exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Fix the JSON syntax or root object shape in `package.json`. Look for merge markers or comments and run `npm pkg get name` or a JSON parser locally to confirm the file is valid. Edit `staticAnalysis.exclude` to skip a folder that should not be analysed.

**Verify the fix.** Validate `package.json` and restore dependencies again. Check for merge markers or comments in the JSON before changing analyzer settings.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
