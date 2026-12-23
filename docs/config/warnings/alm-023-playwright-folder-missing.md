# ALM-023: UI test folder does not exist

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

Playwright UI tests are enabled, but the configured `playwright.path` folder does not exist in the repository. The test stages have no project to run.

## Potential impact

UI tests fail or cannot run because the test project is missing from the checkout. A path typo or an uncommitted test project leaves the pipeline without the UI tests it expects.

## Solution

In guided setup, open **Configure UI tests** and choose **Scaffold Playwright project** to create a starter, or set the test folder to an existing project folder. Alternatively edit `playwright.path` in `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` and repository folders only. See [Playwright UI tests](../alm-config.md) for the project layout.

**Verify the fix.** Check the path and case against committed files. Verify the test project reaches the next package without local browser state.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
