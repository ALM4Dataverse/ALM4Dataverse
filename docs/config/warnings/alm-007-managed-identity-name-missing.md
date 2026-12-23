# ALM-007: Managed identity entry has no name

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A `managedIdentities` entry in a solution configuration has no `name`. The name links the entry to its managed identity record in the exported solution source, so the entry cannot be matched or updated for each environment.

## Potential impact

Deployment cannot find the exported identity record to update, so the configured application ID is not applied or validation fails. The solution may keep the development identity in every environment.

## Solution

In guided setup, open **Configure solutions**, edit the solution and set the managed identity entry's `name` to the name of the matching record under `solutions/<name>/managedidentities` in the exported solution. Alternatively set `name` in `alm-config.psd1`. Use the record name, not the display name of the app registration.

BUILD evaluates this from `alm-config.psd1` alone. See [managed identities](../../usage/managed-identities.md) for the configuration shape.

**Verify the fix.** Confirm the configured name matches the exported identity record exactly, rebuild and check that the record is recognised.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
