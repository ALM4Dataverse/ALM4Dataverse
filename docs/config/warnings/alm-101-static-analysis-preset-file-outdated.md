# ALM-101: Static analysis preset file outdated

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A checked-in recommended static analysis preset file differs from the ALM4Dataverse default.

## Why it appears

The repository copy in `staticAnalysis.ecosystems.npm.presetFiles` does not match the shared default for the ALM4Dataverse version being used. It may miss newer rules or keep obsolete configuration.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Replace the repository preset file with the current copy from the matching `copy-to-your-repo/static-analysis/eslint/` folder and review any project-specific ESLint overrides after the update.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-101` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
