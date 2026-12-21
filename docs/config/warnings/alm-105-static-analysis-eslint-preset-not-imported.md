# ALM-105: Static analysis ESLint preset not imported

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

An npm project ESLint config does not reference the recommended preset.

## Why it appears

The project has an ESLint config, but it does not reference the configured `staticAnalysis.ecosystems.npm.presetImport` path, so it does not use the shared Dataverse baseline.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Import `static-analysis/eslint/recommended.mjs` with the correct relative path (for example `../static-analysis/eslint/recommended.mjs` or deeper nesting) and spread it into the exported config before project overrides.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-105` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
