# ALM-010: Managed identity federated credential check without certificate

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A managed identity entry sets `federatedCredentialCheck = 'error'` but has no
`certificatePath`. Error mode makes deployment fail when the federated identity
credential cannot be computed or verified, and without the public certificate it can
never be computed or verified.

Add the public certificate path (`certificatePath`) in guided setup or
`alm-config.psd1`, or change `federatedCredentialCheck` to `warn` or `off`.

BUILD evaluates this from `alm-config.psd1` without calling Entra. See
[managed identities](../../usage/managed-identities.md) for certificate and FIC check
details.

**Verify the fix.** On a clean runner, verify that the public certificate can be read at the configured path. Do not package the private signing key.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
