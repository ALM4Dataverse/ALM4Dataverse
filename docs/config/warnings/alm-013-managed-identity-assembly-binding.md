# ALM-013: Managed identity also bound to plug-in assembly

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A managed identity configured for a plug-in package is also linked to a plug-in assembly
with the same name in the exported solution source. The binding does not carry between
component types, so the package binding is the effective one during deployment.

Keep the managed identity binding on the plug-in package and remove the unintended
plug-in assembly binding in DEV, then export the solution again.

BUILD reads the configuration and unpacked solution XML files without connecting to
Dataverse. See [managed identities](../../usage/managed-identities.md) for component
binding guidance.

**Verify the fix.** Check package and assembly bindings separately. After resolving the duplicate in development, export and verify that only the intended binding remains.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
