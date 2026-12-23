# ALM-005: Solution managed identities are not configured

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The checked-in solution source under `solutions/<name>` contains managed identity records, but the solution entry in `alm-config.psd1` has no `managedIdentities` setting. Deployment cannot tell which identities the solution should use in each environment.

## Potential impact

Deployment and BUILD may treat the configuration and the solution source as disagreeing. A managed identity in the package may keep its development application ID in another environment, or validation may fail before import. The identity's per-environment configuration is not applied.

## Solution

In guided setup, open **Configure solutions**, edit the solution and add a managed identities entry for each exported record. Alternatively add a `managedIdentities` entry for each record in `alm-config.psd1`. If the solution should contain no managed identities, set `managedIdentities = @()` to assert that intention; otherwise add the entries.

BUILD reads the configuration and unpacked solution XML files only. See [managed identities](../../usage/managed-identities.md) for the full configuration contract.

**Verify the fix.** Compare the identity records in the last export with the solution entry. Each expected record needs a matching declaration. Rerun BUILD after committing the change.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
