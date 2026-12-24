# ALM-100: npm project is missing required analysis packages

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

An npm project does not declare the packages required by the recommended static analysis preset in its `package.json` or a workspace ancestor.

## Potential impact

The recommended ESLint preset and TypeScript analysis cannot run reliably, so lint and code-quality problems can reach deployment without being flagged.

## Solution

In guided setup, open **Advanced > Static analysis** and review the required npm packages, or exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Guided setup's component-mapping and Playwright scaffold actions add these packages and the matching flat ESLint config to new projects. For an existing project, add the missing packages to `devDependencies` in the project or workspace root `package.json`, for example with `npm install --save-dev @alm4dataverse/dataverse-analyzers eslint typescript`, then commit the updated lock file. The default required packages are `@alm4dataverse/dataverse-analyzers`, `eslint` and `typescript`; edit `staticAnalysis.ecosystems.npm.requiredPackages` to change that baseline.

**Verify the fix.** Restore from the committed lock file in a clean checkout. Confirm the expected package is installed, then run the project lint command.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
