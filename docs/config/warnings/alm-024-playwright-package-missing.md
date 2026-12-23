# ALM-024: UI test project has no package.json

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The configured Playwright test folder exists, but it has no `package.json` file. The UI test installer and runner need that project manifest to restore dependencies and run tests.

## Potential impact

Dependencies for the UI test project cannot be restored and the test runner has no project to start. Export or deployment stages that should run UI tests fail or cannot run them.

## Solution

In guided setup, open **Configure UI tests** and choose **Scaffold Playwright project** to add the starter files, or add `package.json` to the configured test folder. Alternatively edit `playwright.path` in `alm-config.psd1` to point at the folder that contains `package.json`.

BUILD evaluates this from `alm-config.psd1` and the checked-in test folder only. See [Playwright UI tests](../alm-config.md) for the project layout.

**Verify the fix.** Select the directory containing the test project's `package.json`, not its parent. Restore dependencies in a clean checkout and list the tests.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
