# ALM-036: Deployment service principal uses a client secret

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

A deployment service principal authenticates with a client secret instead of workload identity federation (WIF). A stored secret can leak or expire.

## Potential impact

A long-lived client secret adds a credential that can leak, be copied or expire. Deployment can fail unexpectedly when the secret expires, and someone who obtains it can use the deployment identity outside the pipeline.

## Solution

In guided setup, open **Choose branches and environments** (GitHub and Azure DevOps) or the **Configured branches** table (GitLab) and switch the deployment identity credential to workload identity federation, then add the matching Microsoft Entra ID federated credential for the repository environment, Azure DevOps service connection or GitLab project and branch. Alternatively update the platform credential and Microsoft Entra ID configuration directly.

**Why BUILD cannot assess this offline:** the deployment authentication type is stored on the live platform service connection, environment credential or GitLab project variable, not in repository files. BUILD cannot determine whether a client secret is in use and marks the rule unassessed.

See [authentication options](../../setup/authentication-options.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an accepted warning.

**Verify the fix.** Test a federated sign-in on the intended branch and environment before retiring the old secret. Verify a different target cannot use that trust.
