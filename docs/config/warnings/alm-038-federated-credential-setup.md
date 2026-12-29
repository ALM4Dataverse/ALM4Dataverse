# ALM-038: Federated credential could not be added or verified

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

Guided setup could not add or verify a Microsoft Entra ID federated credential for a deployment identity. Typical causes are an unresolved application object ID, a lookup failure in the GitHub environment or GitLab project, or an Azure DevOps service connection that does not expose its workload identity issuer and subject. The deployment identity then needs its federated credential added manually.

## Potential impact

Workload identity federation sign-in fails for the deployment identity, so deployment or import cannot authenticate until the credential exists. The required issuer and subject must match the platform exactly, or sign-in is rejected.

## Solution

In guided setup, open **Choose branches and environments** (GitHub and Azure DevOps) or the **Configured branches** table (GitLab) and verify the Entra ID application object ID. Add the federated credential using the issuer and subject for the repository branch, environment, GitLab project and branch or service connection, or ask a Microsoft Entra administrator to add it. Alternatively configure the federated credential directly in Microsoft Entra ID.

**Why BUILD cannot assess this offline:** adding or verifying the credential requires live Microsoft Graph access to the application object and live GitHub, Azure DevOps or GitLab issuer and subject properties. None of those live identities are stored in the repository, so BUILD marks the rule unassessed.

See [GitHub federated credential setup](../github-secrets.md#entra-id-federated-credential-setup),
[GitLab federated credentials](../gitlab-variables.md#workload-identity-federation-recommended) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an accepted warning.

**Verify the fix.** Compare issuer, subject and audience with the intended platform configuration. Verify sign-in from the intended job and confirm it selects the correct environment.
