# ALM-015: Managed identity solution source missing

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The solution configuration contains `managedIdentities` entries, but the checked-in
solution source folder `solutions/<name>` does not exist. BUILD cannot inspect the
managed identity records or component bindings and will fail when it needs the exported
source.

Export the solution from DEV so its source is present in the repository.

BUILD evaluates this from `alm-config.psd1` and the repository folders without connecting
to Dataverse or Entra. See [managed identities](../../usage/managed-identities.md) for
the solution export workflow.

**Verify the fix.** Check the solution's unique name and branch. After EXPORT, confirm the expected unpacked solution is in that branch before rerunning BUILD.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
