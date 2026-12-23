# ALM-011: Configured managed identity is not in the solution

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A configured managed identity entry names a record that is not present in the checked-in solution source under `solutions/<name>/managedidentities`. Deployment cannot update an identity that is not in the solution package.

## Potential impact

The configured per-environment application ID cannot be applied because the matching identity record is missing. Validation or deployment may fail, or the solution may not contain the identity that the components expect.

## Solution

In guided setup, open **Configure solutions** and correct the entry name if it is a typo. Otherwise create the managed identity record in the development environment, link it to the intended component and export the solution again so the record is committed under `solutions/<name>/managedidentities`. Alternatively edit the entry name in `alm-config.psd1`.

BUILD reads the configuration and unpacked solution XML files only. See [managed identities](../../usage/managed-identities.md) for the record and linking contract.

**Verify the fix.** Compare the configured name with the identity in the selected branch's export. Re-export a missing component from development and inspect the diff before rebuilding.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
