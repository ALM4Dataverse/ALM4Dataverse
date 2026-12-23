# ALM-008: One managed identity is shared across environments

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A managed identity entry uses a fixed GUID for `applicationId`. Every deployment environment therefore updates the solution with the same application ID, so one development identity reaches TEST and PROD.

## Potential impact

All environments authenticate as the same application identity. Permissions or secrets changed for development can affect production, and a problem in one environment can reach another. You cannot give each environment its own application ID or follow least privilege per environment.

## Solution

In guided setup, open **Configure solutions**, edit the solution and replace `applicationId` with a single `$(VARIABLE_NAME)` placeholder. Then supply a different value for each environment in **Choose branches and environments** or the configured environment value source. Alternatively edit `applicationId` in `alm-config.psd1` and provide the variable values. Guided setup lists each required variable as `ALM-016`.

BUILD evaluates this from `alm-config.psd1` without calling Microsoft Entra ID or Dataverse. See [managed identities](../../usage/managed-identities.md) for per-environment setup.

**Verify the fix.** Resolve the placeholder separately for test and production. Confirm each environment points to the intended app without logging credentials.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
