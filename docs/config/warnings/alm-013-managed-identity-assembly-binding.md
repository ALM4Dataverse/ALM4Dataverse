# ALM-013: Managed identity is also linked to a plug-in assembly

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A managed identity configured for a plug-in package is also linked to a plug-in assembly with the same name in the exported solution source. Links do not carry between component types, so only the package link is effective during deployment.

## Potential impact

The unintended assembly link is misleading and can cause confusion when reviewing or re-exporting the solution. The package link is the effective one, so the package receives the environment's identity while the extra assembly link remains in source.

## Solution

In the development environment, keep the managed identity link on the plug-in package, remove the unintended plug-in assembly link and export the solution again. No guided setup or `alm-config.psd1` change is normally needed. If the configured component type in **Configure solutions** or `managedIdentities` points to the wrong component, correct it there.

BUILD reads the configuration and unpacked solution XML files without connecting to Dataverse. See [managed identities](../../usage/managed-identities.md) for component linking guidance.

**Verify the fix.** Check package and assembly links separately. After resolving the duplicate in development, export and verify that only the intended link remains.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
