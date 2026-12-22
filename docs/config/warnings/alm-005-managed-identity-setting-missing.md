# ALM-005: Managed identity setting missing

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The checked-in solution source under `solutions/<name>` contains managed identity
records, but the solution entry in `alm-config.psd1` has no `managedIdentities` setting.
Guided setup and BUILD warn so deployment does not silently omit the identity
configuration.

Add a `managedIdentities` entry for each record from the solution source in guided setup
or `alm-config.psd1`. If the solution should contain no managed identities, set
`managedIdentities = @()` to assert that intention.

BUILD reads the configuration and unpacked solution XML files only. See
[managed identities](../../usage/managed-identities.md) for the full configuration
contract.

**Verify the fix.** Compare the identity records in the last export with the solution entry. Each expected record needs a matching declaration. Rerun BUILD after committing the change.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
