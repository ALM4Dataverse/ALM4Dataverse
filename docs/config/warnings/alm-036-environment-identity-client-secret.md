# ALM-036: Deployment service principal uses a client secret

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

A deployment service principal authenticates with a client secret instead of workload
identity federation (WIF). A stored secret can leak or expire, and WIF avoids keeping a
long-lived credential for deployment.

Switch the deployment identity to workload identity federation and create the matching
Entra ID federated credential for the repository environment or Azure DevOps service
connection.

**Why BUILD cannot assess this offline:** the deployment authentication type is stored on
the live platform service connection or environment credential, not in repository files.
BUILD cannot determine whether a client secret is in use and marks the rule unassessed
when that live fact is unavailable.

See [authentication options](../../setup/authentication-options.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an
accepted warning.

**Verify the fix.** Test a federated sign-in on the intended branch and environment before retiring the old secret. Verify a different target can't use that trust.
