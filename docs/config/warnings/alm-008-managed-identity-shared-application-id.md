# ALM-008: Managed identity application ID shared across environments

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A managed identity entry uses a literal GUID for `applicationId`. Every deployment
environment therefore patches the solution with the same application ID, so one
development identity reaches TEST and PROD.

Replace `applicationId` with a single `$(VARIABLE_NAME)` placeholder and set a different
application ID for each environment. Guided setup lists the variable required for each
configured environment as `ALM-016`.

BUILD evaluates this from `alm-config.psd1` without calling Entra or Dataverse. See
[managed identities](../../usage/managed-identities.md) for per-environment setup.

**Verify the fix.** Resolve the placeholder in test and production separately. Confirm that each points to the intended app without logging credentials.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
