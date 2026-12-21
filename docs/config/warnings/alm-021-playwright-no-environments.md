# ALM-021: Playwright UI tests without selected environments

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

Playwright UI tests are enabled with `environmentMode = 'OptIn'`, but the
`playwright.environments` list is empty. No environment will run the tests during EXPORT
or DEPLOY.

Select at least one environment in guided setup or `alm-config.psd1`, switch
`environmentMode` to `All`, or disable Playwright UI tests.

BUILD evaluates this from `alm-config.psd1` alone. See
[Playwright UI tests](../alm-config.md) for environment selection.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
