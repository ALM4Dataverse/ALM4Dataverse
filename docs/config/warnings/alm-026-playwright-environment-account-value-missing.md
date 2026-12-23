# ALM-026: UI test environment is missing account values

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

A selected UI test environment does not have one of the account values required for a configured account slot. Password sign-in needs `username` and `password`; certificate sign-in needs `username` and `certificate`. The warning names the environment, the missing value and the account slot.

## Potential impact

UI tests cannot sign in to the affected environment, so the test stage fails before checking the application. A pipeline may block unexpectedly on the missing value, or the slot cannot be used until it is filled in.

## Solution

In guided setup, open **Configure UI tests** or **Choose branches and environments**, select the affected environment and fill in its account values. Alternatively set the values in the configured environment value source (for example `ALM_TEST_<SLOT>_USERNAME`, `ALM_TEST_<SLOT>_PASSWORD` or `ALM_TEST_<SLOT>_CERTIFICATE` in GitHub or Azure DevOps storage), or edit `playwright.accounts` in `alm-config.psd1`.

**Why BUILD cannot assess this offline:** UI test account values and secrets are stored in GitHub environments, Azure DevOps variable groups or another configured live value source, not in `alm-config.psd1` or the repository. BUILD cannot tell which values a target environment already has, so it marks the rule unassessed.

**Verify the fix.** Test the missing account slot against the named environment. A successful sign-in with the same slot in development does not verify test credentials.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
