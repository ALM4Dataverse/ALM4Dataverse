# ALM-020: Playwright UI tests without account slots

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

`playwright.enabled` is `$true`, but no `playwright.accounts` slots are configured. UI
tests cannot sign in to any environment, so the configured test stages will fail when
they try to run.

Add at least one account slot in guided setup or `alm-config.psd1` and fill its
environment values, or disable Playwright UI tests.

BUILD evaluates this from `alm-config.psd1` alone. See
[Playwright UI tests](../alm-config.md) for the account slot contract.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
