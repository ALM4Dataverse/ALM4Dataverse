# ALM-038: Entra federated credential setup warning

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

Guided setup could not add or verify an Entra ID federated credential for a deployment
identity. Typical causes are an unresolved application object ID, a GitHub environment
credential lookup failure, or an Azure DevOps service connection that does not expose its
workload identity issuer and subject. The deployment identity then needs its federated
credential added manually.

Verify the application object ID and add the federated credential with the issuer and
subject from the repository environment or service connection, or ask an Entra
administrator to add it.

**Why BUILD cannot assess this offline:** adding or verifying the credential requires
live Microsoft Graph access to the application object and live GitHub or Azure DevOps
service connection properties for the issuer and subject. None of those live identities
are stored in the repository, so BUILD marks the rule unassessed.

See [GitHub federated credential setup](../github-secrets.md#entra-id-federated-credential-setup)
and [suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an
accepted warning.

**Verify the fix.** Compare issuer, subject and audience with the intended platform configuration. Verify sign-in from the intended job and confirm it selects the correct environment.
