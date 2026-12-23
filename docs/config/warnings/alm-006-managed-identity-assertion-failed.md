# ALM-006: Managed identities in the solution are excluded by configuration

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The solution entry sets `managedIdentities = @()` to say the solution contains no managed identities, but the checked-in solution source still contains one or more managed identity records.

## Potential impact

Configuration and the solution package disagree. BUILD or deployment can fail while validating the managed identity configuration, or a stale identity can remain packaged in the solution. A new plug-in that needs an identity may not work until its record and configuration entry are both present.

## Solution

In guided setup, open **Configure solutions**, edit the solution and add a managed identities entry for each listed record. Alternatively update `managedIdentities` in `alm-config.psd1`. If the records are no longer needed, remove the stale managed identity records from the development solution and export the solution again so the source matches the empty list.

BUILD reads the configuration and checked-in solution files without calling Dataverse or Microsoft Entra ID. See [managed identities](../../usage/managed-identities.md) for details.

**Verify the fix.** An empty list asserts that no identity exists. If a new plug-in now needs one, declare the actual identity rather than deleting its source record, and verify the binding in a test deployment.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
