# Power BI And Fabric Workspaces

Use the `fabric` configuration section to version and deploy workspace-scoped Power BI
and Microsoft Fabric items alongside your Dataverse solutions. This covers Fabric
Git-format item folders such as semantic models, reports, notebooks, lakehouses and
data pipelines. It does not manage solution-bound Power BI components stored inside
Dataverse solutions.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | Reports, semantic models or other Fabric workspace items must release with your app. |
| Where is it in setup? | **Configure Power BI and Fabric workspaces** |
| Which setting is it? | `fabric.workspaces` |
| Which command? | [`fabric`](../cli/fabric.md) |
| What should you know first? | It deploys definitions, not data. Refresh and row-level security members are set up separately. |

## Check The Report, Not Only The Deployment

DEPLOY publishes definitions. A successful run doesn't show that a report reads the right workspace,
that its data is current or that people see only their own rows. Three mistakes get past a green
deployment:

- **The report still reads development.** Workspace, lakehouse and connection IDs in the item files belong
  to development until `parameter.yml` replaces them.
- **The data is old or missing.** Refresh, schedules and connections are set up separately.
- **Everyone sees everything.** The model carries its row-level security roles, but you add their members in
  each workspace.

Test security with a real, restricted account. Row-level security
[applies only to workspace viewers](https://learn.microsoft.com/en-us/fabric/security/service-admin-row-level-security),
not to admins, members or contributors, so a developer who sees the right total has proved nothing about
it. For a regional sales report:

1. In test, add one order for the North region and refresh the model.
2. Sign in as a North manager with viewer access. The total includes the order.
3. Sign in as a South manager with viewer access. The order isn't there.

Repeat the check when the model's roles, its data source or the workspace's access changes. In production,
use an existing record whose region you know instead of adding a test order.

## How it fits the lifecycle

1. Author Power BI projects as PBIP folders or save Fabric workspace items to a
   Git-connected repository in `<item-name>.<ItemType>` folders.
2. Add each workspace in guided setup's **Configure Power BI and Fabric workspaces** step, or with
   [`alm4d fabric`](../cli/fabric.md).
3. EXPORT still handles Dataverse solutions and configured data. Fabric item folders
   are committed to Git by Fabric Git integration or by uploading exported items; the
   first release does not export Fabric workspaces automatically.
4. BUILD validates and packages every configured workspace folder and writes the pinned
   Fabric CLI version to `scriptDependencies.lock.json`.
5. DEPLOY, IMPORT and BUILD validation run `fab deploy` for each configured workspace
   after solutions, customizations, data, Power Pages and CMR apps, and before the
   `postDeploy` hook.

## Prepare item folders

Save Power BI projects as `.pbip` folders or commit items from a Fabric workspace
connected to Git. Each item appears as a folder named `<item-name>.<ItemType>`, for
example:

```text
fabric/sales/
  Sales.SemanticModel/
  Sales.Report/
  parameter.yml
```

Put each workspace under the repository path you will configure. Add a `parameter.yml`
inside the workspace folder when values differ between environments, and use
`$ENV:VARIABLE_NAME` tokens for values supplied by the platform.

## Configure in guided setup

Select **Configure Power BI and Fabric workspaces** on the setup map. The step summary
shows the number of configured workspaces and the effective Fabric CLI version.

The editor shows a **Fabric settings** form and a **Configured Fabric workspaces**
table. Select a row to edit its fields, or use its **Remove** action. Use **Done** to
return to setup and keep the changes.

![Power BI and Fabric workspaces editor](../setup/screenshots/fabric-editor.png)

- **Fabric CLI version** sets `fabricCliVersion`. Enter an exact version such as
  `1.9.0`, `prerelease`, or empty for the latest stable release. Enter `--reset--`
  to inherit the shared default.
- **Add Fabric workspace** adds a row with a name, repository path, workspace ID
  environment variable, optional item types, optional parameter file and unpublish
  setting. **Scaffold Fabric workspace** creates a new workspace folder and README
  starter, then adds the row with a suggested workspace ID variable.

The setup editor rejects duplicate or unsafe workspace names, paths that escape the
repository, duplicate or overlapping workspace paths, invalid environment-variable
names, invalid or duplicate item types, and `unpublish = $true` without an explicit
item-type scope. Closing the step without changes leaves the committed values in
place; nothing is written until you preview and apply the repository change.

## Workspace settings

`fabric.workspaces` declares workspace-scoped Microsoft Fabric and Power BI content
that is bundled into the BUILD artifact and deployed with the pinned Fabric CLI
(`fab deploy`, backed by `fabric-cicd`). The repository configuration stores only
workspace labels, repository paths, item-type scopes and environment-variable names.
Target workspace GUIDs and environment-specific parameter values belong in each
target's platform environment configuration.

```powershell
fabric = @{
    workspaces = @(
        @{
            name = 'sales'
            path = 'fabric/sales'
            workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'
            itemTypes = @(
                'SemanticModel'
                'Report'
                'Notebook'
                'DataPipeline'
                'Lakehouse'
            )
            parameterFile = 'parameter.yml'
            unpublish = $false
        }
    )
}
```

Each workspace entry supports:

- `name`: a unique safe label used in setup, logs and analysis.
- `path`: a repository-relative folder containing Fabric Git-format item folders such
  as `Sales.SemanticModel` and `Sales.Report`.
- `workspaceIdEnvironmentVariable`: the name of the process environment variable that
  supplies the target workspace GUID. The variable must exist and contain a GUID in
  every environment that deploys the workspace, including the BUILD validation
  environment when validation deploys Fabric content.
- `itemTypes`: optional array of Fabric item types to publish and manage. When omitted,
  all supported item types are in scope. An explicit array is required when
  `unpublish = $true`.
- `parameterFile`: optional path, relative to the workspace folder, to a
  `parameter.yml` file. Relative paths must remain inside the workspace folder.
- `unpublish`: optional Boolean, default `$false`. When `$true`, orphaned workspace
  items of the configured `itemTypes` only are removed during deployment. Keep it
  `$false` unless the workspace is dedicated to this repository and the item-type
  scope is explicit.

BUILD validates every configured workspace folder, requires at least one item folder
matching the configured types, validates any configured parameter file, and packages
the folder automatically, so it does not need to be repeated in `assets`. DEPLOY
requires `ALM_ENVIRONMENT_NAME`, which is passed to `fab deploy --target_env` and must
match the environment keys in `parameter.yml`. Fabric deployment runs after Dataverse
solutions, data, Power Pages and CMR apps, and before `postDeploy` hooks. IMPORT and
BUILD validation also run it, and repositories with `requiresDataverse = $false` can
deploy Fabric workspaces without a Dataverse connection.

## Prerequisites

Before the first deployment:

- Pin a `fabricCliVersion` that you have tested.
- Enable **Service principals can call Fabric public APIs** in Fabric tenant settings
  for the deployment application (or its security group). Creating workspaces,
  connections or deployment pipelines needs the separate tenant setting if you
  automate those operations outside this integration.
- Grant the deployment identity Contributor access to each target workspace.
- Build a new artifact after enabling Fabric workspaces; deployment runs the Fabric
  CLI from the pinned artifact dependencies.

## Per-environment configuration

Store target-specific values in GitHub, Azure DevOps or GitLab for each target:

- `workspaceIdEnvironmentVariable` names a GitHub, Azure DevOps or GitLab variable containing the
  target workspace GUID (for example `FABRIC_WORKSPACE_SALES`).
- `parameter.yml` uses `$ENV:VARIABLE_NAME` tokens for values supplied by the platform.
  ALM4Dataverse enables environment-variable replacement automatically.
- `ALM_ENVIRONMENT_NAME` must match the keys in `parameter.yml` and is passed to the
  Fabric CLI as `--target_env`.

Configure these values for every environment that deploys the workspace, including the
BUILD validation environment when validation deploys Fabric content. Use guided setup
or `alm4d value list/set` with `environmentValueSources` when you want repository files
or Azure Key Vault as the source.

For example, with workspace variable `FABRIC_WORKSPACE_SALES`:

| Target | Platform value |
| --- | --- |
| Development | `FABRIC_WORKSPACE_SALES=<development workspace GUID>` |
| Test | `FABRIC_WORKSPACE_SALES=<test workspace GUID>` |
| Production | `FABRIC_WORKSPACE_SALES=<production workspace GUID>` |
| BUILD validation (if Fabric deploys there) | `FABRIC_WORKSPACE_SALES=<validation workspace GUID>` |

- `workspaceIdEnvironmentVariable` names a platform variable or secret holding the
  target workspace GUID (GitHub environment variables/secrets, Azure DevOps
  `Environment-<name>` variable groups, or GitLab environment-scoped project variables).
- `parameter.yml` supports fabric-cicd `$ENV:NAME` tokens. ALM4Dataverse enables the
  `enable_environment_variable_replacement` feature for you; each `$ENV:NAME` token
  resolves from the plain environment variable `NAME`, which the platform supplies for
  that target environment. Only tokens in mappings for the target environment or an
  `_ALL_` mapping need values in that target. Missing or empty active variables fail
  deployment before any workspace changes. For example:

```yaml
find_replace:
  - find_value: "00000000-0000-0000-0000-000000000000"
    replace_value:
      TEST: "$ENV:FABRIC_SALES_LAKEHOUSE_ID"
      PROD: "$ENV:FABRIC_SALES_LAKEHOUSE_ID"
```

The same `NAME` may be used in each environment mapping when the platform supplies a
different value for each target, or distinct variable names can be used. Guided setup
lists the workspace GUID variables and `$ENV:` variable names as required environment
values for every configured DEV, validation and deployment environment. Variable names
owned by the pipeline or runner (such as `PATH`, `HOME`, `AZURE_*`, `ALM_*`, `ACTIONS_*`
and `FAB_*`) are rejected for both workspace GUID and `$ENV:` parameter names.

## Authentication

Fabric deployment reuses the existing pipeline identity. The child Fabric CLI process
receives the configured service-principal credentials (client secret, federated token
file, a GitHub Actions OIDC token exchange or a GitLab OIDC id token) in an isolated Fabric CLI home directory,
or uses its Azure CLI sign-in mode when only a local `az login` session is available.
Federated assertions are resolved again before each workspace deployment so multi-workspace
runs use fresh short-lived tokens. Credentials and tokens are never written to repository
configuration or logs. Only the public cloud is supported in this release; other clouds
are rejected until their Fabric endpoints are verified.

## Important boundaries

- Deployment publishes item definitions, not data. Load lakehouse, warehouse and SQL
  data separately; connections, shortcuts, schedules, refresh, row-level security and
  some permissions also need separate handling.
- `unpublish` defaults to `$false`. Enabling it deletes orphaned workspace items and
  requires an explicit `itemTypes` scope.
- The deployment identity needs access to the target Fabric workspace with at least
  Contributor access, and a Fabric administrator must enable the tenant setting for
  service principals to call Fabric public APIs. The Fabric CLI authenticates as the
  existing pipeline identity.
- Only the public cloud is verified for Fabric workspace deployment in this release.
- Environment Analysis lists packaged Fabric item folders but does not connect to
  Fabric or compare workspace definitions yet; Fabric workspaces appear as not compared
  in the PREVIEW report.
