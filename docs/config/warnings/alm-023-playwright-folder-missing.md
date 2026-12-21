# ALM-023: Playwright test folder missing

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

Playwright UI tests are enabled, but the configured `playwright.path` folder does not
exist in the repository. The test stages will not have a project to run.

Choose **Scaffold Playwright project** in guided setup to create a starter, or set
`playwright.path` to an existing project folder in the repository.

BUILD evaluates this from `alm-config.psd1` and the repository folders only. See
[Playwright UI tests](../alm-config.md) for the project layout.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
