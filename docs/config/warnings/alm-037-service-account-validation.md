# ALM-037: Service account eligibility was not confirmed

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

Guided setup checks the Dataverse service account against Microsoft Entra ID, licensing and the environment security group before using it. It warns when the account is disabled, has no eligible Dynamics 365 or Power Platform licence (unless a per-app plan applies), is not a direct member of the environment security group, or cannot be checked with the signed-in account's permissions.

## Potential impact

Deployment or import may fail when the pipeline tries to enable the application user, or the deployed application may run without access to Dataverse. If eligibility could not be checked, a problem may only appear during a later deployment.

## Solution

In guided setup, open **Choose branches and environments** and confirm the service account is enabled, holds an eligible licence or per-app plan and, when the environment has a security group, is a direct member. Alternatively fix those settings in Microsoft Entra ID and the environment. Continue if the finding does not apply, for example when a per-app plan is allocated to the environment.

**Why BUILD cannot assess this offline:** the check reads live Microsoft Entra ID user, role, licence and group membership data from Microsoft Graph and environment metadata from the Power Platform API. BUILD has no tenant connection and marks the rule unassessed.

See [authentication options](../../setup/authentication-options.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an accepted warning.

**Verify the fix.** Run a representative flow as the intended service account. A successful application-user import does not establish that the account can activate or run the application.
