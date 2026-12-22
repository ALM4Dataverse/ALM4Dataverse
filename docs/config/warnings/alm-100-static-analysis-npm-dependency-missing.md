# ALM-100: Static analysis npm dependency missing

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

An npm project does not declare packages required by the recommended static analysis preset.

## Why it appears

The project or one of its workspace ancestors does not list every package in `staticAnalysis.ecosystems.npm.requiredPackages`. By default those packages are `@alm4dataverse/dataverse-analyzers`, `eslint` and `typescript`, so the published ESLint preset cannot run reliably without them.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Add the missing packages to `devDependencies` in the project `package.json` or the workspace root `package.json`, for example by running `npm install --save-dev eslint typescript @alm4dataverse/dataverse-analyzers`, then commit the updated lock file.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-100` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Restore from the committed lockfile in a clean checkout. Verify the expected package is installed, then run the project's lint command.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
