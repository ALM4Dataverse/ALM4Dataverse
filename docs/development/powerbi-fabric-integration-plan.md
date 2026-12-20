# Power BI and Fabric integration: implementation notes

Status: implemented for workspace-scoped Power BI and Microsoft Fabric items. Solution-bound
Power BI components inside Dataverse solutions are intentionally out of scope.

This change adds a first-class `fabric` configuration section and a pinned Fabric CLI
dependency so ALM4Dataverse can validate, package and deploy Fabric Git-format item
folders alongside Dataverse solutions. It reuses the existing configuration, setup, CLI,
authentication and Environment Analysis frameworks instead of reimplementing Fabric
deployment logic in PowerShell.

## Configuration and platform model

`fabric.workspaces` declares workspace labels, repository paths, item-type scopes,
optional parameter files and opt-in orphan removal. Target-specific values stay in
GitHub or Azure DevOps:

- `workspaceIdEnvironmentVariable` names a GitHub or Azure DevOps variable containing the
  target workspace GUID.
- `parameterFile` may contain fabric-cicd `$ENV:NAME` tokens; deployment enables
  `enable_environment_variable_replacement` so values come from GitHub or Azure DevOps
  variables or secrets for that target.
- `ALM_ENVIRONMENT_NAME` is passed as `--target_env` and selects `parameter.yml` keys.

The shared default pins `fabricCliVersion` to `1.9.0` and defines an empty
`fabric = @{ workspaces = @() }` block. The application template documents the shape
and platform contract without containing workspace GUIDs or other environment values.

## Implemented building blocks

| Area | Implementation |
| --- | --- |
| Runtime config | `pipelines/scripts/fabric.ps1` validates workspaces, resolves paths, item types, parameter files and workspace GUIDs, generates fabric-cicd YAML, and invokes `fab deploy` authenticated as the existing pipeline identity (client secret, federated token file, GitHub OIDC exchange or Azure CLI sign-in fallback). Federated credentials are resolved again before each workspace deployment. |
| Dependencies | `installdependencies.ps1` installs pinned `ms-fabric-cli` in an isolated Python virtual environment under `HOME/.alm4dataverse/tools`, validates exact cached versions, reinstalls floating selectors, and records `fabricCliVersion` in `scriptDependencies.lock.json`. |
| BUILD | `build.ps1` validates configured workspace folders and packages them automatically without duplicating them in `assets`, in both Dataverse and Dataverse-independent paths. |
| DEPLOY / IMPORT | `deploy.ps1` validates Fabric configuration before changing the target and deploys workspaces after data, SharePoint, Power Pages and CMR apps, before `postDeploy`. Works with `requiresDataverse = $false`. |
| EXPORT | `export.ps1` validates Fabric configuration but does not export items; commit Git-format folders with Fabric Git integration or an explicit export step. |
| Environment Analysis | `environment-analysis/fabric.ps1` and `report/fabric-impact.ps1` list packaged item folders and report workspaces as **Not compared** with a reason; they also appear under **Other configured items**. |
| Guided setup | `setup/common/fabric-configuration.ps1` adds a table/form editor, validation, runtime value requirements for workspace GUID and `$ENV:` variables, ownership classification, and both platform flows. |
| CLI | `alm4d fabric add/list/show/set/remove` and `alm4d runtime set --kind fabric` manage the configuration with plans, change sets and capability gating. |
| Docs and screenshots | Configuration reference, setup guide, usage guide, CLI reference and seeded screenshot capture scenes cover the new surfaces. |

## Operational boundaries

- Deployment publishes definitions, not lakehouse, warehouse or SQL data; connections,
  shortcuts, schedules, refresh, row-level security and some permissions remain separate.
- `unpublish` defaults to `$false`; enabling it requires an explicit `itemTypes` scope.
- Fabric tenant settings must allow service principals to call Fabric public APIs, and
  the deployment identity needs Contributor access to each target workspace.
- Only the public cloud has a verified Fabric endpoint and scope in this release; other
  clouds fail clearly before invoking the CLI.
- Automatic workspace export and live Fabric workspace comparison are not implemented.
