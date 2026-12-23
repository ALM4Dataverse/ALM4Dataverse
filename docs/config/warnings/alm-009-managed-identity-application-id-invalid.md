# ALM-009: Managed identity application ID is invalid

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A managed identity entry has an `applicationId` that is neither a GUID nor a single `$(VARIABLE_NAME)` placeholder. Deployment replaces only a single placeholder token, so the configured value cannot be applied reliably.

## Potential impact

Deployment cannot replace the value with the target environment's application ID. Validation may fail, or the solution may keep an invalid or development value, so the managed identity does not work in the target environment.

## Solution

In guided setup, open **Configure solutions**, edit the solution and set `applicationId` to a GUID for one environment or to a single `$(VARIABLE_NAME)` placeholder for per-environment values. Alternatively edit `applicationId` in `alm-config.psd1`. Supply placeholder values in **Choose branches and environments** or the configured environment value source. `tenantId` values must use the same shape when placeholders are configured.

BUILD evaluates this from `alm-config.psd1` without calling Microsoft Entra ID or Dataverse. See [managed identities](../../usage/managed-identities.md) for details.

**Verify the fix.** Check for a partial placeholder or a display name in place of the ID. Validate the configuration and confirm the selected target supplies a valid value.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
