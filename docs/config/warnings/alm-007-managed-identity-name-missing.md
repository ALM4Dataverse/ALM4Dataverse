# ALM-007: Managed identity name missing

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A `managedIdentities` entry in a solution configuration has no `name`. The name links the
entry to its `managedidentity` record in the exported solution source, so the entry
cannot be matched or patched per environment.

Give the entry the name of its managed identity record from
`solutions/<name>/managedidentities` in guided setup or `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` alone. See
[managed identities](../../usage/managed-identities.md) for the configuration shape.

**Verify the fix.** Copy the name from the exported identity record, not the display name of the Entra app. Rebuild and check that the record matches.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
