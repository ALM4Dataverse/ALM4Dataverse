# ALM-106: Invalid static analysis package.json

[Configuration warnings](../configuration-warnings.md) | [Recommended static analysis](../../setup/static-analysis.md)

A detected npm project has invalid package.json content.

## Why it appears

BUILD could not parse the project `package.json` as JSON, or its root value is not a JSON object. The project cannot be checked for required packages or scripts.

This advisory configuration warning is reported by BUILD when a detected project does not meet the recommended static analysis baseline.

## How to fix it

Fix the JSON syntax or root object shape in `package.json`. Run `npm pkg get name` or a JSON parser locally to confirm the file is valid.

If the condition is intentional, suppress this warning globally by adding a `warningSuppressions` entry with id `ALM-106` and a justification, or adjust the matching `staticAnalysis` setting in `alm-config.psd1`.

## Related pages

- [Recommended static analysis](../../setup/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Configuration warnings](../configuration-warnings.md)
