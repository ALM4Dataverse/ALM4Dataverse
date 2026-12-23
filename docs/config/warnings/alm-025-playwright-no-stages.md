# ALM-025: UI tests have no stages selected

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

Playwright UI tests are enabled, but the configuration declares no stages in `playwright.runOn`. An empty list is not a reliable way to turn testing off: the runtime falls back to `preExport` and `preDeploy`, which do not test the newly imported version.

## Potential impact

You may think UI tests are disabled or that they verify the deployed version, while they run before export and before deployment against the previous version. Problems introduced by the new build can reach the next environment without a UI test covering them.

## Solution

In guided setup, open **Configure UI tests** and select at least one stage (`preExport`, `preDeploy` or `postDeploy`). Select `postDeploy` when the tests should check the newly imported version. Alternatively edit `playwright.runOn` in `alm-config.psd1`, or disable UI tests with `playwright.enabled = $false`.

BUILD evaluates this from `alm-config.psd1` alone. See [Playwright UI tests](../alm-config.md) for the stage settings.

**Verify the fix.** For a test of the new release, select `postDeploy` and verify the report is in the `postDeploy` stage folder.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
