# ALM-102: Static analysis ESLint config missing

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

An npm project does not have a flat ESLint configuration file.

## Why it appears

No file from `staticAnalysis.ecosystems.npm.eslintConfigFiles` exists at the project root, so ESLint cannot load the recommended preset for the project.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Create one of the accepted flat config files, normally `eslint.config.mjs`, beside `package.json` and import the recommended preset from `@alm4dataverse/dataverse-analyzers` (or the configured `staticAnalysis.ecosystems.npm.presetImport`).

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-102` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Start ESLint from the same working directory used by the build. Check the resolved configuration for a representative source file.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
