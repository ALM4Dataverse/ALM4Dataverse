# ALM-020: UI tests have no test account slots

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

Playwright UI tests are enabled (`playwright.enabled` is `$true`), but no `playwright.accounts` slots are configured. The tests have no account to sign in with when their stages run.

## Potential impact

UI tests cannot sign in to any environment, so the configured test stages fail instead of testing the application. Because the setting looks enabled, the gap may only surface when an export or deployment reaches the test stage.

## Solution

In guided setup, open **Configure UI tests** and add at least one account slot with its sign-in environment values. Alternatively add `playwright.accounts` in `alm-config.psd1`, or set `playwright.enabled` to `$false` if UI tests are not wanted.

BUILD evaluates this from `alm-config.psd1` alone. See [Playwright UI tests](../alm-config.md) for the account slot settings.

**Verify the fix.** Add a named slot for the first test persona. Test its sign-in in a non-production environment and check that the intended test can open that account.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
