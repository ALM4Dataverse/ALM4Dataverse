# ALM-026: Playwright environment account value missing

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

A selected UI test environment does not have one of the account values required for a
configured account slot. The required names depend on the authentication method:
`username` and `password` for password sign-in, or `username` and `certificate` for
certificate sign-in. The message names the environment, field and account slot.

Fill the missing values for the environment in guided setup, or set the corresponding
GitHub or Azure DevOps variable or secret (`ALM_TEST_<SLOT>_USERNAME`, `ALM_TEST_<SLOT>_PASSWORD`, and
the other values described in [Playwright UI tests](../alm-config.md)).

**Why BUILD cannot assess this offline:** UI test account values and secrets are stored
in GitHub environments or Azure DevOps variable groups, not in `alm-config.psd1` or the
repository. BUILD cannot tell which values a target environment already has, so it does
not guess and marks the rule unassessed. Guided setup checks the live environment value
state it has loaded.

See [suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an
accepted warning.

**Verify the fix.** Test the missing account slot against the named environment. A successful sign-in with the same slot in development doesn't verify test credentials.
