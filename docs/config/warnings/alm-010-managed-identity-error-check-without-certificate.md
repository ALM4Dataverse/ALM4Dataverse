# ALM-010: Managed identity credential check requires a certificate

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A managed identity entry sets `federatedCredentialCheck = 'error'` but has no `certificatePath`. Error mode makes deployment fail when the federated identity credential cannot be computed or verified, and without the public certificate it always fails.

## Potential impact

Deployment stops at the managed identity check in every environment. Even with a valid federated credential, the check cannot compute or verify it without the certificate, so the solution cannot be deployed until this is corrected.

## Solution

In guided setup, open **Configure solutions**, edit the solution and add the public certificate path under `certificatePath`, or change `federatedCredentialCheck` to `warn` or `off`. Alternatively make the same change in `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` without calling Microsoft Entra ID. See [managed identities](../../usage/managed-identities.md) for certificate and federated credential check details.

**Verify the fix.** On a clean runner, verify the public certificate can be read at the configured path. Do not package the private signing key.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
