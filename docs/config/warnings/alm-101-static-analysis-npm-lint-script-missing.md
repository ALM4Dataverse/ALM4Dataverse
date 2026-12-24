# ALM-101: npm project has no lint script

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

An npm project does not define a usable lint script in `package.json` for the configured `staticAnalysis.ecosystems.npm.lintScriptName` and `lintScriptPattern`.

## Potential impact

Developers and pipelines have no standard `npm run lint` command for the project, so the recommended ESLint check is not attached to the project and lint problems may go unnoticed.

## Solution

In guided setup, open **Advanced > Static analysis** and review the npm lint script name and pattern, or exclude the project folder if it should not be checked. Alternatively edit the matching `staticAnalysis` settings in `alm-config.psd1`.

Guided setup and `alm4d scaffold` npm starters include a lint script and analyzer preset. For an existing project, add a script such as `"lint": "eslint ."` to `package.json`, or edit `staticAnalysis.ecosystems.npm.lintScriptName` and `lintScriptPattern` to match the project's existing lint command.

**Verify the fix.** Run the configured lint script directly. A matching script name alone does not prove the script runs ESLint against your source.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
