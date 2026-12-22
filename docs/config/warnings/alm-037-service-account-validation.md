# ALM-037: Service account eligibility could not be confirmed

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

Guided setup checks the Dataverse service account against Microsoft Entra ID, licensing
and the environment security group before using it. It warns when the account is
disabled, has no eligible Dynamics 365 or Power Platform licence (unless a per-app plan
allocation applies), is not a direct member of the environment security group, or cannot
be verified with the signed-in account's Microsoft Graph or Power Platform permissions.

Confirm the account can sign in and be enabled in the environment, or continue with the
account if a finding does not apply (for example when a Power Apps per-app plan is
allocated to the environment). Ask an Entra administrator to add missing group
membership or licensing.

**Why BUILD cannot assess this offline:** the check reads live Microsoft Entra ID user,
role, licence and group membership data from Microsoft Graph and environment metadata
from the Power Platform API. Treating "could not verify" as a warning also depends on
having a live connection; BUILD has no tenant connection and marks the rule unassessed.

See [authentication options](../../setup/authentication-options.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an
accepted warning.

**Verify the fix.** Run a representative flow under the intended owner. A successful application-user import doesn't establish that the owner can activate or run it.
