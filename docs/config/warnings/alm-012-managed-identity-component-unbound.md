# ALM-012: Managed identity is not linked to its component

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A managed identity entry names a component that is not linked to the identity in the checked-in solution source, or the identity is not linked to any plug-in package or assembly. Deployment uses the link in the solution package to decide where to update the per-environment application ID.

## Potential impact

Deployment cannot tell which plug-in package or assembly should receive the environment's application ID. The component may keep the development identity or deployment validation may fail.

## Solution

In guided setup, open **Configure solutions** and correct the component type or name if it is wrong. Otherwise link the managed identity to its plug-in package or assembly in the development environment and export the solution again. Alternatively edit the `component` entry in `alm-config.psd1`.

BUILD reads only the configuration and unpacked solution XML files. See [managed identities](../../usage/managed-identities.md) for the component linking shape.

**Verify the fix.** Inspect the link in development, export again and check the component is associated with the intended identity in the new source.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
