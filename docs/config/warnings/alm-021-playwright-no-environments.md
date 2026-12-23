# ALM-021: UI tests have no selected environments

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

Playwright UI tests are enabled with `environmentMode = 'OptIn'`, but the `playwright.environments` list is empty. No environment will run the tests during EXPORT or DEPLOY.

## Potential impact

UI tests never run, even though Playwright is enabled. A pipeline can appear to include UI testing while deployments go out without the checks you expect.

## Solution

In guided setup, open **Configure UI tests** and select at least one environment, or choose **All**. Alternatively set `playwright.environments` or `playwright.environmentMode` in `alm-config.psd1`, or disable UI tests with `playwright.enabled = $false`.

BUILD evaluates this from `alm-config.psd1` alone. See [Playwright UI tests](../alm-config.md) for environment selection.

**Verify the fix.** Select one test environment. Check the report for that target and confirm production remains excluded.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
