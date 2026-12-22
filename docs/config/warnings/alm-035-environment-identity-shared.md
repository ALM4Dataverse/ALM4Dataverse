# ALM-035: Deployment identity shared across environments

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

Two or more environments use the same deployment service principal (application ID and
tenant) or the same service account UPN. Best practice is a separate deployment service
principal and a separate service account for every environment so a compromise, change
or licence issue in one environment cannot affect another.

Create distinct deployment identities or service accounts for the affected environments
and update the GitHub environment or Azure DevOps service connection credentials in
guided setup or the platform.

**Why BUILD cannot assess this offline:** which service principal and service account
each environment uses comes from the live GitHub environment or Azure DevOps service
connection credentials, not from `alm-config.psd1` or another repository file. BUILD
cannot see those platform credentials and marks the rule unassessed.

See [authentication options](../../setup/authentication-options.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an
accepted warning.

**Verify the fix.** Check the application identity and process owner separately. Confirm that development credentials cannot write to production.
