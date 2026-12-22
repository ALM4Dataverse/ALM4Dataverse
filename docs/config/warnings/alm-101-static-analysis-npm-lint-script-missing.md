# ALM-101: Static analysis npm lint script missing

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

An npm project does not define the configured lint script.

## Why it appears

The project `package.json` has no script matching `staticAnalysis.ecosystems.npm.lintScriptName` and `lintScriptPattern`, so the recommended lint command is not attached to the project.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Add a script such as `"lint": "eslint ."` to `package.json`, or adjust the configured script name and pattern if the project uses a different lint command.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-101` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

**Verify the fix.** Run the configured lint script directly. A matching script name alone doesn't prove that the script runs ESLint against your source.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
