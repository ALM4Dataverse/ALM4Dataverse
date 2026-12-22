# ALM-012: Managed identity component not bound

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A managed identity entry names a component that is not bound to the identity in the
checked-in solution source, or the identity is not bound to any plug-in package or
assembly. Deployment uses the binding in the solution package to decide where the
per-environment application ID is patched.

Bind the managed identity to the configured plug-in package or assembly in DEV and
export the solution again, or correct `component.type` and `component.name` in guided
setup or `alm-config.psd1`.

BUILD reads only the configuration and unpacked solution XML files. See
[managed identities](../../usage/managed-identities.md) for the component binding shape.

**Verify the fix.** Inspect the binding in development, export again and check the component is associated with the intended identity in the new source.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
