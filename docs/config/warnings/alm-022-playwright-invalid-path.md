# ALM-022: UI test folder path is invalid

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

Playwright UI tests are enabled, but `playwright.path` is an absolute path or contains a `.` or `..` segment. The test project must be a repository-relative folder so BUILD can package it and tests can run from the artifact.

## Potential impact

BUILD cannot reliably package the test project or run tests against the built output. The path may point outside the repository or resolve differently on an agent than on your machine, so UI tests fail or test the wrong files.

## Solution

In guided setup, open **Configure UI tests** and set the test folder to a repository-relative folder inside the application repository, such as `tests/playwright`. Alternatively edit `playwright.path` in `alm-config.psd1`. Absolute paths and parent-directory segments are rejected by the runtime configuration as well.

BUILD evaluates this from configuration alone without accessing the network. See [Playwright UI tests](../alm-config.md) for the setting.

**Verify the fix.** Resolve the project path from the repository root on a clean agent. The project should be inside the checkout without parent-directory traversal.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
