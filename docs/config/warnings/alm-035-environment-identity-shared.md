# ALM-035: One deployment identity is shared across environments

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

Two or more environments use the same deployment service principal (application ID and tenant) or the same service account UPN. Best practice is a separate deployment service principal and a separate service account for every environment.

## Potential impact

A compromised or misconfigured credential or account in one environment can affect every environment that shares it, including production. A licence or account change in one environment can also break another, and permissions cannot be limited to a single environment.

## Solution

In guided setup, open **Choose branches and environments** (GitHub and Azure DevOps) or the **Configured branches** table (GitLab) and give each environment its own deployment service principal and service account. Update the GitHub environment, Azure DevOps service connection or GitLab environment-scoped project variables, and grant each identity only the access its environment needs. Alternatively update the platform credentials and Microsoft Entra ID configuration directly.

**Why BUILD cannot assess this offline:** which service principal and service account each environment uses comes from the live GitHub environment, Azure DevOps service connection or GitLab project variables, not from `alm-config.psd1` or another repository file. BUILD cannot see those platform credentials and marks the rule unassessed.

See [authentication options](../../setup/authentication-options.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an accepted warning.

**Verify the fix.** Check the application identity and service account separately for each environment. Confirm that development credentials cannot write to production.
