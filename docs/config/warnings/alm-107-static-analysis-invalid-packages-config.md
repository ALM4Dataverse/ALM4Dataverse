# ALM-107: Invalid static analysis packages.config

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A legacy NuGet packages.config file is not valid XML.

## Why it appears

BUILD could not parse the project `packages.config` file, so legacy analyzer package evidence is unavailable for the project.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Fix the XML syntax in `packages.config`, or remove the malformed file if the project no longer uses legacy NuGet packages.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-107` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Parse `packages.config` and restore the legacy project from a clean checkout. Check the resolved analyzer package version.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
