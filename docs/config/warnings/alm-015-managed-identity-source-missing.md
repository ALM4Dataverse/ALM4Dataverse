# ALM-015: Managed identity solution source is missing

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The solution configuration contains `managedIdentities` entries, but the checked-in solution source folder `solutions/<name>` does not exist. BUILD cannot inspect the managed identity records or component links.

## Potential impact

BUILD cannot read the solution source, so validation and packaging fail. The deployment pipeline cannot produce or deploy the solution until the source is present in the branch.

## Solution

Export the solution from the development environment so its source is committed under `solutions/<name>` in this repository. If the configuration entry is stale, rename or remove it in guided setup (**Configure solutions**) or in `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` and repository folders without connecting to Dataverse or Microsoft Entra ID. See [managed identities](../../usage/managed-identities.md) for the solution export workflow.

**Verify the fix.** Check the solution's unique name and branch. After export, confirm the expected unpacked solution is in that branch before rerunning BUILD.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
