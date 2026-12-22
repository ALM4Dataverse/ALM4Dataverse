# ALM-106: Invalid static analysis .NET project file

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A .NET project file could not be read as MSBuild XML.

## Why it appears

BUILD could not parse the project as XML or the document does not have a `Project` root element. Analyzer configuration cannot be inspected.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Fix the malformed MSBuild XML in the project file, or remove the file if it is not a real project.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-106` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Load the project with the same SDK used by the build. Repair malformed XML before deciding whether the analyzer is missing.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
