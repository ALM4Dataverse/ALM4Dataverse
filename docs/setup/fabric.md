# Power BI and Fabric workspaces

Both platform choices include an optional **Configure Power BI and Fabric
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
`$ENV:VARIABLE_NAME` tokens for values supplied by the platform.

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
  setting. **Scaffold Fabric workspace** creates a new workspace folder and README
  starter, then adds the row with a suggested workspace ID variable.

The setup editor rejects duplicate or unsafe workspace names, paths that escape the
repository, duplicate or overlapping workspace paths, invalid environment-variable
names, invalid or duplicate item types, and `unpublish = $true` without an explicit
item-type scope. Closing the step without changes leaves the committed values in
place; nothing is written until you preview and apply the repository change.

## Configure platform values per environment

Every configured workspace needs its workspace ID variable in each environment that
deploys it, plus any `$ENV:NAME` variables used by `parameter.yml`. The normal
**Environment values** editor lists missing names and can store them. Values and the
per-environment table are in
[Per-environment configuration](../usage/powerbi-fabric.md#per-environment-configuration);
prerequisites (tenant setting, Contributor access, pinned CLI) are in
[Prerequisites](../usage/powerbi-fabric.md#prerequisites).

## Validation and apply

Preview and apply validate the same rules as BUILD and DEPLOY. GitHub and Azure DevOps both write the
same `fabric` and `fabricCliVersion` values while preserving unrelated keys, comments
and unknown properties inside the Fabric block.

See [GitHub variables and secrets](../config/github-secrets.md) and
[Azure DevOps variable groups](../config/azdo-environment-variable-group.md) for
platform value storage.
