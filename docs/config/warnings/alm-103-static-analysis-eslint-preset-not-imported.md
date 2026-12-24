# ALM-103: ESLint configuration does not use the recommended preset

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

An npm project has an ESLint configuration, but it does not reference the configured recommended preset from `staticAnalysis.ecosystems.npm.presetImport`.

## Potential impact

The project does not use the shared Dataverse lint baseline. Rules that catch common issues can be missing or overridden, so lint results differ from other repositories.

## Solution

In guided setup, open **Advanced > Static analysis** and review the preset import setting, or exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Guided setup and `alm4d scaffold` npm starters create an `eslint.config.mjs` that imports and spreads the preset. For an existing project, import `@alm4dataverse/dataverse-analyzers` (or the configured `staticAnalysis.ecosystems.npm.presetImport`) in `eslint.config.mjs` and spread it into the exported configuration before any project overrides. Edit `staticAnalysis.ecosystems.npm.presetImport` to point at a different preset.

**Verify the fix.** Inspect ESLint's effective configuration for a file covered by the preset. Installing the package alone does not enable its rules.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
