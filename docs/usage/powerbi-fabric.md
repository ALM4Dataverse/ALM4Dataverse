# Deploying Power BI and Fabric Workspaces

Use the `fabric` configuration section to version and deploy workspace-scoped Power BI
and Microsoft Fabric items alongside your Dataverse solutions. This covers Fabric
Git-format item folders such as semantic models, reports, notebooks, lakehouses and
data pipelines. It does not manage solution-bound Power BI components stored inside
Dataverse solutions.

> **Concepts first:** [Verify the report as a restricted user](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/adjacent/fabric-and-power-bi/). Publishing a definition alone cannot prove the right data is visible.

## How it fits the lifecycle

1. Author Power BI projects as PBIP folders or save Fabric workspace items to a
   Git-connected repository in `<item-name>.<ItemType>` folders.
2. Add each workspace to `fabric.workspaces` in `alm-config.psd1`, or use **Configure
   Power BI and Fabric workspaces** in guided setup or `alm4d fabric`.
3. EXPORT still handles Dataverse solutions and configured data. Fabric item folders
   are committed to Git by Fabric Git integration or by uploading exported items; the
   first release does not export Fabric workspaces automatically.
4. BUILD validates and packages every configured workspace folder and writes the pinned
   Fabric CLI version to `scriptDependencies.lock.json`.
5. DEPLOY, IMPORT and BUILD validation run `fab deploy` for each configured workspace
   after solutions, customizations, data, Power Pages and CMR apps, and before the
   `postDeploy` hook.

## Per-environment configuration

Store target-specific values in GitHub or Azure DevOps for each target:

- `workspaceIdEnvironmentVariable` names a GitHub or Azure DevOps variable containing the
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

## Example configuration

```powershell
fabric = @{
    workspaces = @(
        @{
            name = 'sales'
            path = 'fabric/sales'
            workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'
            itemTypes = @('SemanticModel', 'Report', 'Notebook', 'DataPipeline', 'Lakehouse')
            parameterFile = 'parameter.yml'
            unpublish = $false
        }
    )
}
```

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
