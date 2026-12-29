# ALM-016: Managed identity variable is not set for an environment

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

A managed identity entry uses a `$(VARIABLE_NAME)` placeholder for its application or tenant ID. The listed environment does not yet have that variable set. Guided setup shows the variable name and the environments that need it.

## Potential impact

Deployment or the plug-in fails to resolve the placeholder in that environment, so the managed identity cannot authenticate. If a placeholder resolves to the wrong or missing value, the deployment or app may fail at run time.

## Solution

In guided setup, open **Choose branches and environments**, select each listed environment and add the missing variable. Alternatively set the variable in the configured environment value source (for example GitHub environment variables, Azure DevOps variable groups, a repository variables file or Azure Key Vault), or add the variable to the target environment's platform values. See [managed identities](../../usage/managed-identities.md) for per-environment setup.

**Why BUILD cannot assess this offline:** the value is stored in GitHub environment variables, Azure DevOps variable groups, GitLab environment-scoped project variables or another configured live value source, not in the application repository. Whether a target environment already contains the variable cannot be determined from checked-in files, so BUILD marks the rule unassessed instead of guessing.

**Verify the fix.** Check the variable in the affected environment, not only in development. Confirm the resolved application or tenant matches that target without printing the value.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
