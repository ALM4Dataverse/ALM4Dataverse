# ALM-009: Managed identity application ID invalid

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A managed identity entry has an `applicationId` that is neither a GUID nor a single
`$(VARIABLE_NAME)` placeholder. Deployment replaces only a single placeholder token, so
the configured value cannot be applied reliably.

Set `applicationId` to a GUID for one environment or to one `$(VARIABLE_NAME)`
placeholder for per-environment values. Check `tenantId` values use the same shape when
placeholders are configured.

BUILD evaluates this from `alm-config.psd1` without calling Entra or Dataverse. See
[managed identities](../../usage/managed-identities.md) for details.

**Verify the fix.** Check for a partial placeholder or a display name in place of the ID. Validate the declaration and then confirm that the selected target supplies a valid value.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
