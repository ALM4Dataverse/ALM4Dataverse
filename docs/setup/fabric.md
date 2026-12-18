# Power BI and Fabric workspaces

Both provider choices include an optional **Configure Power BI and Fabric
workspaces** step. Use it to version and deploy workspace-scoped Microsoft Fabric
and Power BI items, such as semantic models, reports, notebooks, lakehouses and data
pipelines, without storing workspace GUIDs or connection values in the repository.

See the [configuration reference](../config/alm-config.md#power-bi-and-fabric-workspaces)
for the full contract and the [Power BI and Fabric usage guide](../usage/powerbi-fabric.md)
for the repository layout and deployment behavior.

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
`$ENV:VARIABLE_NAME` tokens for values supplied by the provider.

## Open the step

Select **Configure Power BI and Fabric workspaces** on the setup map. The step summary
shows the number of configured workspaces and the effective Fabric CLI version.

![Configure Power BI and Fabric workspaces step](./screenshots/fabric-step.png)

The editor shows a **Fabric settings** form and a **Configured Fabric workspaces**
table. Select a row to edit its fields, or use its **Remove** action. Use **Done** to
return to setup and keep the changes.

![Power BI and Fabric workspaces editor](./screenshots/fabric-editor.png)

- **Fabric CLI version** sets `fabricCliVersion`. Enter an exact version such as
  `1.9.0`, `prerelease`, or empty for the latest stable release. Enter `--reset--`
  to inherit the shared default.
- **Add Fabric workspace** adds a row with a name, repository path, workspace ID
  environment variable, optional item types, optional parameter file and unpublish
  setting.

The setup editor rejects duplicate or unsafe workspace names, paths that escape the
repository, duplicate or overlapping workspace paths, invalid environment-variable
names, invalid or duplicate item types, and `unpublish = $true` without an explicit
item-type scope. Closing the step without changes leaves the committed values in
place; nothing is written until you preview and apply the repository change.

## Configure provider values per environment

Every configured workspace needs its workspace ID variable in each environment that
deploys it. If `parameter.yml` contains `$ENV:NAME` tokens, those variables are also
required. Add them to each GitHub environment's variables/secrets or each Azure DevOps
`Environment-<name>` variable group; the normal **Environment values** editor lists
missing names and can store them for you.

For example, with workspace variable `FABRIC_WORKSPACE_SALES`:

| Target | Provider value |
| --- | --- |
| Development | `FABRIC_WORKSPACE_SALES=<development workspace GUID>` |
| Test | `FABRIC_WORKSPACE_SALES=<test workspace GUID>` |
| Production | `FABRIC_WORKSPACE_SALES=<production workspace GUID>` |
| BUILD validation (if Fabric deploys there) | `FABRIC_WORKSPACE_SALES=<validation workspace GUID>` |

Environment-specific values are never written to `alm-config.psd1`. When deployment
runs, `ALM_ENVIRONMENT_NAME` is passed to the Fabric CLI and must match the keys used
in `parameter.yml`.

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
- Remember that deployment publishes item definitions, not data. Connections,
  shortcuts, schedules, refresh, row-level security and data loads remain separate.

## Validation and apply

Preview and apply validate the same rules as BUILD and DEPLOY. Both providers write the
same `fabric` and `fabricCliVersion` values while preserving unrelated keys, comments
and unknown properties inside the Fabric block.

See [GitHub variables and secrets](../config/github-secrets.md) and
[Azure DevOps variable groups](../config/azdo-environment-variable-group.md) for
provider value storage.
