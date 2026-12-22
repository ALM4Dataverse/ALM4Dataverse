# ALM-014: Managed identity record not configured

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The checked-in solution source contains a managed identity record that has no matching
`managedIdentities` entry in `alm-config.psd1`. Deployment would leave the development
application ID in the imported solution for that record.

Add a `managedIdentities` entry for the record in guided setup or `alm-config.psd1`,
including the component binding and per-environment application ID placeholder. If the
record is stale, remove it from the DEV solution and export again.

BUILD reads the configuration and unpacked solution XML files only. See
[managed identities](../../usage/managed-identities.md) for the configuration shape.

**Verify the fix.** A second identity can appear after a component is added. Compare every exported record with the solution configuration and verify the new mapping in a test deployment.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
