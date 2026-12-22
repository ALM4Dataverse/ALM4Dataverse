# ALM-024: Playwright test project has no package.json

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The configured Playwright test folder exists, but it has no `package.json` file. The UI
test installer and runner need that project manifest to restore dependencies and run the
tests.

Choose **Scaffold Playwright project** in guided setup to add the starter files, or add
`package.json` to the configured folder.

BUILD evaluates this from `alm-config.psd1` and the checked-in test folder only. See
[Playwright UI tests](../alm-config.md) for the project layout.

**Verify the fix.** Select the directory containing the test project's `package.json`, not its parent. Restore dependencies in a clean checkout and list the tests.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
