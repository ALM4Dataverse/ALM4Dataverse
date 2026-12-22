# ALM-032: Required runtime value missing

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

One or more environments are missing required environment variable values or connection
reference values that selected solutions or CMR apps need. The warning lists each
environment and the missing runtime names; values may be non-sensitive variables or
secrets stored in GitHub or Azure DevOps storage rather than `alm-config.psd1`.

Select each environment's values item in guided setup to enter the missing values, or set
them in the configured environment value source (GitHub environment variables and
secrets, Azure DevOps variable groups, repository variables file or Key Vault).

**Why BUILD cannot assess this offline:** GitHub and Azure DevOps environment variables,
connection reference values and secrets live in platform storage (or the configured
external value source), not in the application repository. Checking whether each target
environment has the required names needs a live platform connection and the live
Dataverse discovery result; BUILD does not guess when those facts are unavailable and
marks the rule unassessed.

See [Dataverse runtime values](../../setup/dataverse-runtime-values.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an
accepted warning.

**Verify the fix.** Test one missing connection reference and one required variable in the affected target. Confirm both resolve before import without logging their values.
