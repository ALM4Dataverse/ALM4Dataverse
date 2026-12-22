# ALM-006: Managed identity assertion failed

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The solution entry sets `managedIdentities = @()` to assert that the solution contains
no managed identities, but the checked-in solution source still contains one or more
managed identity records. BUILD will fail later while validating the managed identity
manifest, so setup warns before publication.

Configure a `managedIdentities` entry for each record in guided setup or
`alm-config.psd1`, or remove the stale managed identity record from the exported DEV
solution and export it again.

BUILD reads the configuration and checked-in solution files without calling Dataverse
or Entra. See [managed identities](../../usage/managed-identities.md) for details.

**Verify the fix.** An empty list asserts that no identity exists. If a new plug-in now needs one, declare the actual identity rather than deleting its source record. Verify the binding in test.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
