# ALM-102: npm project has no ESLint configuration

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

An npm project has no flat ESLint configuration file at its root, so ESLint cannot load the recommended preset for the project.

## Potential impact

ESLint cannot analyse the project with the Dataverse baseline, so linting fails or is skipped and code issues are not caught before deployment.

## Solution

In guided setup, open **Advanced > Static analysis** and review the accepted ESLint config file names, or exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Guided setup and `alm4d scaffold` npm starters create this file. For an existing project, create one of the accepted flat config files, normally `eslint.config.mjs`, beside `package.json` and import the recommended preset from `@alm4dataverse/dataverse-analyzers` (or the configured `staticAnalysis.ecosystems.npm.presetImport`). Edit `staticAnalysis.ecosystems.npm.eslintConfigFiles` to accept a different file name.

**Verify the fix.** Start ESLint from the same working directory used by the build. Check the resolved configuration for a representative source file.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
