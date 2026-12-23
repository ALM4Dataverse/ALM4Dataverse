# ALM-014: Solution managed identity has no configuration entry

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The checked-in solution source contains a managed identity record that has no matching `managedIdentities` entry in `alm-config.psd1`. Deployment would leave the development application ID in the imported solution for that record.

## Potential impact

The identity keeps its development application ID in every environment, so target environments may authenticate as the wrong application or fail their permission checks. The identity is not managed consistently per environment.

## Solution

In guided setup, open **Configure solutions**, edit the solution and add a managed identities entry for the record, including its component and per-environment application ID. Alternatively add the entry to `managedIdentities` in `alm-config.psd1`. If the record is stale, remove it from the development solution and export the solution again.

BUILD reads the configuration and unpacked solution XML files only. See [managed identities](../../usage/managed-identities.md) for the configuration shape.

**Verify the fix.** A second identity can appear after a component is added. Compare every exported record with the solution configuration and verify the new mapping in a test deployment.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
