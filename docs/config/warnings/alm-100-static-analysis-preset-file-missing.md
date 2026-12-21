# ALM-100: Static analysis preset file missing

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A configured recommended static analysis preset file is missing from the application repository.

## Why it appears

A path in `staticAnalysis.ecosystems.npm.presetFiles` does not exist in the repository. Projects that rely on the shared ESLint preset cannot load it until the file is checked in.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Copy the matching file from the ALM4Dataverse `copy-to-your-repo/` folder to the configured `repositoryPath`, then commit it. For example copy `copy-to-your-repo/static-analysis/eslint/recommended.mjs` to `static-analysis/eslint/recommended.mjs`.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-100` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
