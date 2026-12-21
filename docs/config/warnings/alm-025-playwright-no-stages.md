# ALM-025: Playwright UI tests without stages

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

Playwright UI tests are enabled, but `playwright.runOn` selects no test stages, so the
tests will not run during EXPORT or DEPLOY.

Select at least one stage (`preExport`, `preDeploy` or `postDeploy`) in guided setup or
`alm-config.psd1`, or disable Playwright UI tests.

BUILD evaluates this from `alm-config.psd1` alone. See
[Playwright UI tests](../alm-config.md) for the stage contract.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
