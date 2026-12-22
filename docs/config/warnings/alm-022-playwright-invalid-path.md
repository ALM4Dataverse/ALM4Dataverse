# ALM-022: Playwright test path invalid

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

Playwright UI tests are enabled, but `playwright.path` is an absolute path or contains a
`.` or `..` segment. The test project must be a repository-relative folder so BUILD can
package it and tests run from the artifact.

Set `playwright.path` to a repository-relative folder inside the application repository,
such as `tests/playwright`, in guided setup or `alm-config.psd1`. Absolute paths and
parent-directory segments are rejected by the runtime configuration contract as well.

BUILD evaluates this from configuration alone without accessing the network. See
[Playwright UI tests](../alm-config.md) for the setting.

**Verify the fix.** Resolve the project path from the repository root on a clean agent. The project should be inside the checkout without parent-directory traversal.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
