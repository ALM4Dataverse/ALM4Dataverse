# Environment Values for Dataverse and CMR

Guided setup discovers connection references and environment-variable definitions in
the solutions you select. It does not read existing Dataverse values. You provide the
target-specific values for each configured environment, including DEV, BUILD validation,
and deployment targets.

Configured CMR apps also contribute environment prerequisites to the same list: each
`$(ENV_VAR)` placeholder used by CMR display names, role assignments, connection
reference overrides, app settings or declared configuration files, and one
`CMR_CONNECTION_REF_<app-key>` JSON variable per app when the exported source app
metadata uses shared connections. Setup checks platform variables and secrets where it
can and warns when any prerequisite is missing.

The target Power Platform environment ID for repositories with
`requiresDataverse = $false` (set in [Configure Dataverse requirement](dataverse-requirement.md))
is not an environment value item. Guided setup selects or accepts manual entry for it in
the branch environment editor and stores it directly as
`POWER_PLATFORM_ENVIRONMENT_ID` in the platform environment configuration.

Setup doesn't create or share connections. [Prepare each target
connection](../concepts/settings-and-connections.md#prepare-the-target-connection) before you supply
its ID, and share it with the deployment application user, because
[DEPLOY turns flows on](../components/flows.md#what-deploy-turns-on) as that identity. If a value turns
a feature on or off, decide [who owns the flag and when it goes](../concepts/approvals-and-releases.md).

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | A solution has connection references or environment variables, so each environment needs its own values. |
| Where is it in setup? | **Choose branches and environments**, then **Environment values** under each environment |
| Which setting is it? | Values are stored in GitHub or Azure DevOps, or in environment-scoped GitLab project variables, not in `alm-config.psd1` |
| Which command? | [`value`](../cli/value.md) |
| What should you know first? | It doesn't create or share connections. Do that first, in each environment. |

## Find And Edit Values

Open **Choose branches and environments**. Each configured environment has an indented
**Environment values** item beneath it. GitHub and Azure DevOps guided setup includes this
editor; GitLab guided setup does not expose it, so use `alm4d value set` or GitLab
environment-scoped project variables for GitLab targets. The item shows how many required values are
missing. If any are missing, the item shows an amber warning icon and says **action
needed**. Before applying changes, setup lists each warning and lets you return to
review it or continue anyway. The warning remains until the required values are saved by
the platform. Select the item to view or edit the connection references, environment
variables and CMR prerequisites required by the selected solutions and CMR apps. Missing
values are reported as the live-only warning `ALM-032`; see
[configuration warnings](../config/configuration-warnings.md).

Connection references always need a target connection ID. An environment variable with
a default value is optional; setup still lets you override it for a target. Values are
independent for each environment. When you change the selected solutions or CMR apps,
setup refreshes the list of values to manage. Values for deselected solutions are
removed from platform storage when you apply. Clear a non-sensitive override to remove
it from platform storage and use the solution default.

Setup also reads the environment variable definition's Required setting, hint text,
Learn more URL, input control type and validation rules. The editor shows the hint,
Learn more URL and rule summary, and it rejects a non-sensitive value that breaks a
length, regular expression or numeric rule before saving it. If a definition has
malformed validation metadata, setup warns you and DEPLOY validates it again before
importing.

BUILD and guided setup also warn when checked-in solution source has an environment
variable definition with none of the newer metadata (`ALM-042`) or includes a current
environment variable value (`ALM-043`). Re-export definitions from a maker portal that
supports the options, and keep current values in target storage rather than the
solution.

CMR prerequisites can be stored as normal platform variables or as platform
secrets; setup detects either. Each app with shared source connections has one
`CMR_CONNECTION_REF_<app-key>` JSON variable mapping connection reference names to target
connection IDs. Placeholders used by connection reference metadata overrides, app
settings and configuration files are stored the same way and resolved per target
environment at DEPLOY.

![Environment menu with a missing required value](screenshots/dataverse-runtime-values-menu.png)

![Selected solution and CMR environment values](screenshots/dataverse-runtime-values-editor.png)

### When A Changed Value Reaches The Target

Saving a value in setup changes GitHub, Azure DevOps or your configured source, not Dataverse. The
target changes when DEPLOY next runs.

If the target already has the same solution version, DEPLOY skips the import. It still writes changed
environment-variable values, but a flow that's already on can keep using the old value until you save it
or turn it off and on again. Check changed connection references in the target after a skipped import,
and [follow the setting to the running flow](../concepts/settings-and-connections.md#follow-a-setting-to-the-running-flow).

## Where Values Are Stored

Setup writes non-sensitive values to platform variables and sensitive environment-variable
values to platform secrets. Values are never written to `alm-config.psd1` or generated
pipeline files.

You can instead configure selected environments in **Advanced** >
**Configure environment value sources** to read non-sensitive values from a repository
JSON file (optionally on a branch) and secrets from Azure Key Vault; platform storage
remains the recommended default. See
[Environment value sources](../usage/environment-value-sources.md).

- **GitHub environments (normal case):** values are saved as variables and secrets on the
  target GitHub environment. GitHub Actions does not pass secrets to workflows
  automatically, so setup adds the explicit secret mappings the shared actions need. See
  the [mapping example](../config/github-secrets.md#per-solution-environment-variable-values)
  for exact names and mapping syntax.
- **Azure DevOps:** values are saved to the target `Environment-<name>` variable group.
  Setup adds selected sensitive variable names to the generated pipelines so Azure DevOps
  exposes them to the deployment tasks. See the
  [variable-group reference](../config/azdo-environment-variable-group.md) for manual
  configuration.
- **GitLab CI:** values are saved as project variables scoped to the GitLab environment.
  Non-sensitive values are normal variables; secrets are masked where the value meets
  GitLab masking rules and stored without masking otherwise. They are not marked protected
  by default because protected GitLab variables are unavailable on non-protected branches.
  See [GitLab variables and secrets](../config/gitlab-variables.md) for names and manual setup.

Sensitive values are entered with masked input. Setup can confirm that a platform secret
exists, but it cannot display its contents. Choose to keep an existing secret or replace
it.

> [!NOTE]
> **Advanced: GitHub repository-variable storage.** If you configure GitHub without
> environments (repository-variable storage), the repository-variable prefix setting
> controls whether non-sensitive Dataverse values are target-specific or shared across
> targets. Enable the prefix when targets need independent values. Sensitive repository
> secrets still need an explicit mapping to runtime names; see
> [repository variables and secrets](../config/github-secrets.md#approach-3-repository-variables-and-secrets).

## Connection IDs And Record IDs

Connection references need the **connection ID** of the connection in the target Power
Platform environment. In [Power Apps](https://make.powerapps.com), select the target environment, open **Connections**
and open the connection. [Copy the ID from the address
bar](https://learn.microsoft.com/en-us/power-platform/alm/conn-ref-env-variables-build-tools): it's the part after the connector's name and before `/details`. Do
not use the ID of the **connection reference record** stored in the solution (the
`connectionreference` table row in Dataverse), which is a different identifier. Likewise,
Dataverse environment-variable values are identified by their schema name and supplied as
the value the target should use, not by a record ID. Confirm each value belongs to the
intended target before applying setup.
