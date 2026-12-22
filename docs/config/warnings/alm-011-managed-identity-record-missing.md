# ALM-011: Managed identity record missing from solution source

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A configured managed identity entry names a record that is not present in the checked-in
solution source under `solutions/<name>/managedidentities`. BUILD cannot patch a
managed identity that is not in the solution package.

Create the managed identity record in the DEV environment, bind it to the intended
component, and export the solution source again. Alternatively correct the entry name in
guided setup or `alm-config.psd1`.

BUILD reads the configuration and unpacked solution XML files only. See
[managed identities](../../usage/managed-identities.md) for the record and binding
contract.

**Verify the fix.** Compare the configured name with the identity in the selected branch's export. Re-export a missing component from development and inspect the diff before rebuilding.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
