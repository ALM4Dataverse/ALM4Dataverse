# ALM-032: Required environment value is missing

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

One or more environments are missing required environment variable values or connection reference values that selected solutions or Copilot Managed Runtime apps need. The warning lists each environment and the missing names; values may be non-sensitive variables or secrets stored in platform storage rather than `alm-config.psd1`.

## Potential impact

Deployment preflight or import fails for the affected environment, or the deployed application cannot connect to its data sources. Missing values only appear when that environment deploys, which can block a release late.

## Solution

In guided setup, open **Choose branches and environments** and select each environment's values item to enter the missing values (GitHub and Azure DevOps), or use **Advanced settings > Environment value sources** in GitLab. Alternatively configure the values in **Advanced > Configure environment value sources** or the platform environment storage (GitHub environment variables and secrets, Azure DevOps variable groups, GitLab environment-scoped project variables, repository variables file or Azure Key Vault), or edit `environmentValueSources` in `alm-config.psd1`. For GitLab, guided setup does not expose the environment values editor; use GitLab project variables or `alm4d value set`.

**Why BUILD cannot assess this offline:** GitHub, Azure DevOps and GitLab environment variables, connection reference values and secrets live in platform storage or another live value source, not in the application repository. Checking whether each target environment has the required names needs a live platform connection and the live Dataverse discovery result, so BUILD marks the rule unassessed.

See [Dataverse runtime values](../../setup/dataverse-runtime-values.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an accepted warning.

**Verify the fix.** Test one missing connection reference and one required variable in the affected target. Confirm both resolve before import without logging their values.
