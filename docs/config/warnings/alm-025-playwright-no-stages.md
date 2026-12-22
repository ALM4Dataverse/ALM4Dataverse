# ALM-025: Playwright UI tests without stages

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

Playwright UI tests are enabled but the configuration declares no stages. An empty list is not a reliable way to turn testing off: the runtime falls back to `preExport` and `preDeploy` when no stages are supplied. Neither tests the newly imported version.

Select at least one stage (`preExport`, `preDeploy` or `postDeploy`) in guided setup or
`alm-config.psd1`, or disable Playwright UI tests.

BUILD evaluates this from `alm-config.psd1` alone. See
[Playwright UI tests](../alm-config.md) for the stage contract.

**Verify the fix.** For a test of the new release, select `postDeploy` and verify that the report is in the `postDeploy` stage folder.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
