# ALM Configuration (alm-config.psd1)

The `alm-config.psd1` file in your application repository configures both Azure DevOps and GitHub Actions. It defines solutions, configuration data, deployment assets, hooks, dependencies, import timeouts, build validation, and Solution Checker settings. Keep credentials out of this file. Reference [target value sources](../usage/environment-value-sources.md) for each environment.

> [!TIP]
> **Edit with setup, not by hand.** The easiest way to change this file is to run
> `./alm4d.ps1 setup` in a clone of your application repository. The launcher opens
> guided setup from the shared ALM4Dataverse version the file already uses, writes
> supported settings with validation, reports which keys setup preserves, and
> regenerates the workflow and pipeline files.
> See [Re-Running Setup](../setup/automated-setup.md#re-running-setup) for prerequisites
> and cautions, and [Apply a Committed Configuration](../setup/apply-committed-config.md)
> to regenerate files from configuration you already committed with
> `./alm4d.ps1 setup --apply-config` (add `--preview` to review the changes first).

## Find a setting

Start with the editor for the task. The setting link takes you to its behavior, allowed values and defaults. The command links show what you can automate. From an application checkout use `./alm4d.ps1 config show --effective` to inspect merged settings and `./alm4d.ps1 version status` to check the selected release. The template, shared defaults and values saved by setup can differ.

| Task and editor | Key or source | CLI group | What to check |
| --- | --- | --- | --- |
| [Shared repository](../setup/shared-repository-updates.md) | [`repository`, `ref`](#setup-metadata-and-branch-environments) | [shared](../cli/shared.md), [version](../cli/version.md) | Verify the application pin after updating a copy. |
| [Choose branches and environments](../setup/automated-setup.md#2-configure-branches-and-environments) | [`branches`](#setup-metadata-and-branch-environments) | [branch](../cli/branch.md), [environment](../cli/environment.md) | Confirm where EXPORT writes and DEPLOY promotes. See ALM-034. |
| [Deployment strategy](github-secrets.md#approach-comparison) | [`GitHubDeploymentPromotionMode`](#settings-at-a-glance) | [deployment](../cli/deployment.md) | Check actual reviewers separately from stage ordering. |
| [Authentication](../setup/authentication-options.md) | [Target credentials and roles](../concepts/responsibilities.md#access-and-approval) | [identity](../cli/identity.md) | Validate deployment and process-owner access separately. See ALM-035 to ALM-038. |
| [Environment values](../setup/dataverse-runtime-values.md) | [Target variables or secrets](../usage/environment-value-sources.md) | [value](../cli/value.md), [value-source](../cli/value-source.md) | Resolve connection IDs and environment variables before import. See ALM-030 to ALM-033. |
| [Organization settings](../setup/configuration-settings.md) | [`organizationSettings` and related maps](#organization-and-power-platform-settings) | [setting](../cli/setting.md) | Check whether the change runs before or after deployment. |
| [Solutions](../setup/solutions-and-solution-checker.md) | [`solutions`](#solutions) | [solution](../cli/solution.md) | Check the order, package type and unmanaged cleanup mode. |
| [Component mappings](../setup/component-mappings.md) | [`mappings`, `codeApps`, `codeSites`](#guided-component-mappings) | [solution mapping](../cli/solution.md), [scaffold](../cli/scaffold.md) | Inspect packaged output. See ALM-001, ALM-040 and ALM-041. |
| [Plug-in managed identities](../usage/managed-identities.md) | [`managedIdentities`](#solutions) | [solution options](../cli/solution.md) | Verify binding and federation after import. See ALM-005 to ALM-016. |
| [Solution Checker](../setup/solutions-and-solution-checker.md) | [`solutionCheck`](#solution-check-pac-solution-check) | [solution-check](../cli/solution-check.md) | Check the optional package analysis result and severity threshold. |
| [Build validation](../usage/building-releases.md#build-validation) | [Branch `buildValidation`](#build-validation-baseline) | [branch](../cli/branch.md) | Confirm the validation target and retained baseline before BUILD writes. |
| [Static analysis](../setup/static-analysis.md) | [`staticAnalysis.ecosystems`](#recommended-static-analysis) | [static-analysis](../cli/static-analysis.md) | BUILD checks declarations. Run the analyzers in your project. See ALM-100 to ALM-114. |
| [Warnings](../setup/advanced-settings.md#warning-suppressions-and-error-level-warnings) | [`warningSuppressions`, `warningErrors`](configuration-warnings.md) | [warning](../cli/warning.md) | Errors override suppressions. Review the ID and scope. |
| [Browser tests](../setup/playwright-tests.md) | [`playwright`](#playwright-ui-tests) | [playwright](../cli/playwright.md) | Check selected accounts, targets and stages. See ALM-020 to ALM-026. |
| [Deployment assurance (PREVIEW)](../setup/deployment-assurance.md) | [`deploymentAssurance`](#deployment-assurance) | [assurance](../cli/assurance.md) | Preflight, verification and backup are separate opt-ins. |
| [Configuration data](../setup/data-configuration.md) | [`data`, `dataJobs`](#configuration-data) | [data](../cli/data.md) | Verify keys, dependencies and removal behavior. |
| [Assets and hooks](../setup/assets-and-hooks.md) | [`assets`](#assets), [`hooks`](#hooks) | [asset](../cli/asset.md), [hook](../cli/hook.md) | Include the script in the build. Check retry behavior. |
| [Deployment order](../setup/deployment-ordering.md) | [`dependsOn`](#deployment-dependencies) | [Inspect configuration](../cli/config.md) | Check the effective plan in setup. A deployment strategy is not an item dependency. |
| [Security assignments](../setup/security-assignments.md) | [`securityAssignments`](#security-assignments) | [Inspect configuration](../cli/config.md) | Verify principals and removals after deployment. See ALM-027 to ALM-029. |
| [Dynamics 365 apps](../setup/d365-apps.md) | [`d365Apps`](#dynamics-365-apps) | [d365-app](../cli/d365-app.md) | Check required versions and installation time. |
| [Power Pages](../setup/classic-power-pages.md) | [`classicPowerPagesSites`](#classic-power-pages-sites) or [solution code sites](#power-pages-code-sites) | [classic-pages](../cli/classic-pages.md), [solution](../cli/solution.md) | Identify the site model before choosing an upload route. |
| [Dataverse requirement](../setup/dataverse-requirement.md) | [`requiresDataverse`](#dataverse-requirement) | [dataverse-requirement](../cli/dataverse-requirement.md) | Confirm whether every Power Platform environment includes Dataverse. See ALM-044 when dependent settings remain configured. |
| [Copilot Managed Runtime (experimental)](../setup/cmr.md) | [`cmrApps`](#copilot-managed-runtime-apps) | [cmr](../cli/cmr.md) | Check source metadata and target connections. See ALM-017 to ALM-019. |
| [Azure resources](../setup/infrastructure-modules.md) | [`modules`](#bicep-and-terraform-modules) | [infrastructure-module](../cli/infrastructure-module.md) | Verify scope and Terraform state before automatic apply. |
| [SharePoint](../setup/sharepoint-pnp.md) | [`sharepointpnp`](#sharepoint-pnp-template-sets) | [sharepoint](../cli/sharepoint.md) | Confirm the site grant and which content can change. |
| [Fabric and Power BI](../setup/fabric.md) | [`fabric.workspaces`](#power-bi-and-fabric-workspaces) | [fabric](../cli/fabric.md) | Check workspace, parameters and removal scope. |
| [Runners](../setup/advanced-settings.md#job-runners) and [dependencies](../setup/runtime-dependencies.md) | [`runner`](#job-runners), [tool versions](#runtime-and-dependency-versions) | [runner](../cli/runner.md), [runtime](../cli/runtime.md) | Check resolved versions, time limits and ALM-003 or ALM-039. |
| [Build and export tuning](../setup/build-export-tuning.md) | [`build`, `export`, `buildVersion`](#settings-at-a-glance) | [tuning](../cli/tuning.md) | Check parallelism and version rules before changing them. |
| [Package Deployer preview](../setup/build-export-tuning.md#package-deployer-preview) | [`usePackageDeployer`](#package-deployer-preview) | [tuning](../cli/tuning.md) | Preview only. Resolve ALM-118 and ALM-119 warnings before enabling it. |
| [Build workarounds](../setup/build-export-tuning.md#build-concurrency-workarounds-and-version-collision-guard) | [`workarounds`](#workarounds) | [workaround](../cli/workaround.md) | Confirm the PAC CLI issue and compare the workaround's effect before changing it. |
| [Cloud selection](../setup/platform-limitations.md) | [`cloud`](#cloud-selection) | [cloud](../cli/cloud.md) | Check endpoint selection and tested support separately. |

For a finding, use the [warning catalog](configuration-warnings.md#warning-catalogue). To change generated files after editing the configuration directly, [apply the committed change](../setup/apply-committed-config.md).

## Location

Place the file at the application repository root; unpacked solutions live in `solutions/<unique-name>/`. Start with the [supplied configuration](../../copy-to-your-repo/alm-config.psd1).

ALM4Dataverse loads [shared defaults](../../alm-config-defaults.psd1), then merges your application configuration into them:

| Value type | Merge behavior |
| --- | --- |
| Hashtable | Merge recursively; application values override matching defaults. |
| Array | Append application items after default items; no deduplication. An empty array does not clear defaults. |
| Scalar | The application value wins, including `$false` and an empty string. |
| `$null` | Keep the default value. |

The same rules merge global and per-solution checker settings. Defaults are versioned
with ALM4Dataverse, so review them when upgrading.

> [!NOTE]
> **Advanced: loaded configuration.** `_main` and `_defaults` in a hook's configuration
> are internal snapshots, not settings to put in your file.

## Minimal Configuration

```powershell
@{
    solutions = @(
        @{ name = 'ContosoCore' }
    )
    data = @()
    assets = @()
    hooks = @{}
}
```

An empty `solutions = @()` is supported for data-only or hook-only projects. The
template's `data` entries are commented examples; uncomment and edit them for the tables
you want to version.

### Bicep and Terraform modules

Declare infrastructure modules in the top-level `modules` array. BUILD validates
them and DEPLOY deploys them automatically. Each entry must contain:

- `type`: `bicep` or `terraform`.
- `path`, identifying a repository-local file or folder.
- `scope`, describing the Azure deployment scope.
- Built-in deployment requires `path` to a repository-local Bicep template or
  Terraform root configuration.
- Source or registry references are not supported because deployment uses the
  module files packaged by BUILD.
- Optional `parameters`: a map whose keys are the parameter names exposed by the
  module. Values may be environment-variable names or descriptors with `env` and
  `optional = $true`.
- Optional `dependsOn`: dependencies on deployment steps, phase anchors or collection
  wildcards; see [Deployment dependencies](#deployment-dependencies).

BUILD and deployment resolve parameters from the process environment. Required
variables must be present; optional variables may be absent and are omitted so
the module default applies. An explicitly present empty value is passed through,
but may not be valid for the module's parameter type.
This keeps secrets and target-specific values out of `alm-config.psd1`. BUILD
validates the module declarations before packing and fails early when a type,
path, parameter map, scope, or environment variable is invalid. Guided setup edits
the declaration and validates its shape, but does not read environment-variable
values.

For Bicep, DEPLOY reads parameter types from the compiled template. Environment
values for `string` and `secureString` are literal, including values such as
`true` or `123`. Use JSON for other types: for example, `42` for `int`, `true`
or `false` for `bool`, `[1,2]` for `array`, and `{"name":"example"}` for
`object` or `secureObject`. Nullable non-string parameters also accept JSON
`null`. Invalid values, undeclared parameters, and missing template-required
parameters fail deployment without reporting their values. Secret-bearing
parameter files are access-restricted and removed after deployment. Resolved module
scope and parameter values stay local to deployment or plan-only analysis; hooks receive
the merged configuration with unresolved module declarations and environment-variable
names, and default hook diagnostics redact resolved module values.

When infrastructure modules are configured, Bicep and Terraform archives are downloaded
only after their vendor-published SHA-256 digests have been checked. The verified tools
are cached under the runner user's `.alm4dataverse/tools` directory.

Local module paths are packaged automatically, but dependencies outside those
paths must be listed explicitly in [`assets`](#assets), using their repository
paths. For example, list `infrastructure/shared.bicep` for a Bicep file that
references that sibling, or `infrastructure/shared` for a Terraform root at
`infrastructure/app` using `../shared`. Assets are staged before validation.
Terraform validation uses a filtered temporary copy of the staged module and
asset paths, preserving their relative layout; its generated files are removed
after validation.

For `resourceGroup` and `subscription` scopes, `subscriptionId` and
`resourceGroup` contain environment-variable names, not Azure values. BUILD and
DEPLOY resolve them for the target environment at runtime. The variables must be
present and non-empty because they identify the deployment target.

Terraform modules receive the resolved scope through the reserved
`TF_VAR_alm_scope_type`, `TF_VAR_alm_subscription_id`,
`TF_VAR_alm_resource_group`, `TF_VAR_alm_location`, and
`TF_VAR_alm_management_group_id` inputs. Use the corresponding Terraform
variables when the module needs the declared target; `ARM_SUBSCRIPTION_ID` and
the authenticated `ARM_TENANT_ID` are also set for Azure.
The names `alm_scope_type`, `alm_subscription_id`, `alm_resource_group`,
`alm_location`, and `alm_management_group_id` are reserved and cannot be used
as module parameter names.

```powershell
modules = @(
    @{
        type = 'bicep'
        path = 'infrastructure/main.bicep'
        scope = @{
            type = 'resourceGroup'
            subscriptionId = 'AZURE_SUBSCRIPTION_ID'
            resourceGroup = 'AZURE_RESOURCE_GROUP'
        }
        parameters = @{
            location = @{ env = 'AZURE_LOCATION'; optional = $true }
            environmentName = 'TARGET_ENVIRONMENT'
        }
    }
)
```

## Settings At A Glance

| Setting | Type | Default or template value |
| --- | --- | --- |
| `solutions` | Array of hashtables | Empty in the template; list solutions in dependency order. Each entry can set `mappings`, `codeApps`, `codeSites`, `managedIdentities`, `deployUnmanaged` and other per-solution options. |
| `classicPowerPagesSites` | Array of hashtables | Absent in the template; Power Pages sites exchanged with `pac pages`. See [Classic Power Pages sites](#classic-power-pages-sites). |
| `modules` | Array of hashtables | Empty; optional Bicep/Terraform modules whose parameters are populated from environment variables during BUILD and deployment. Modules accept optional `dependsOn`. |
| `d365Apps` | Array of hashtables | Empty; optional Dynamics 365 app minimum versions, exported from DEV and enforced before deployment. |
| `buildVersion` | Hashtable | Shared default is `'1.0'`; optional MAJOR.MINOR override and full-branch overrides. |
| `export` | Hashtable | Up to two concurrent package exports; a shared limit of four operations with version updates. |
| `build` | Hashtable | Parallel code app/site builds, build commands and packing (two at a time); version collision guard enabled. |
| `usePackageDeployer` | Boolean | `$false`; preview opt-in that adds a Package Deployer package to BUILD artifacts and deploys managed solutions with `pac package deploy`. |
| `workarounds` | Hashtable | Upstream-defect workarounds enabled by default; `agentFileAttachmentPaths = $true` repairs PAC CLI decoded agent attachment names. |
| `data` | Array of table-name strings or hashtables | Empty in the template; configuration data entries. See [Version configuration data](../usage/versioning-configuration-data.md). |
| `dataJobs` | Hashtable | `@{ maxParallel = 2 }`; maximum concurrent data jobs when entries declare `dependsOn`. |
| `securityAssignments` | Hashtable | Absent in the template; optional role, column security profile, and owner-team membership rules applied after data and the `postDeploy` hook. See [Security assignments](#security-assignments). |
| `assets` | Array of paths | `@()` in the template; configured `data` folders are packaged automatically. The configured Playwright test folder is packaged automatically too. |
| `playwright` | Hashtable | Disabled by default; opt-in Playwright UI tests with per-environment account slots. See [Playwright UI tests](#playwright-ui-tests). |
| `deploymentAssurance` | Hashtable | `preflight = $false`, `verification = $false`, `backup.environments = @()`; opt-in preview preflight checks (also shown in COMPARE), built-in post-deployment verification and per-environment backup checkpoints. See [Deployment assurance](#deployment-assurance). |
| `hooks` | Hashtable of hook-entry arrays | Empty in the template. Each entry is a script path string or a hashtable with `path` and optional `skipWhenDataverseDisabled`. |
| `organizationSettings`, `orgDbOrgSettings` | Hashtable of setting names to values | Empty; applied before deployment. |
| `postDeployOrganizationSettings`, `postDeployOrgDbOrgSettings` | Hashtable of setting names to values | Empty; applied after the `postDeploy` hook. |
| `powerPlatformSettings` | Hashtable of setting names to values | Empty; patched before deployment through the Power Platform API. |
| `postDeployPowerPlatformSettings` | Hashtable of setting names to values | Empty; patched after the `postDeploy` hook. |
| `scriptDependencies` | Hashtable of module names and versions | `Az.Accounts = '5.5.5'` (pinned to avoid Azure assembly conflicts with Dataverse PowerShell); `Rnwood.Dataverse.Data.PowerShell = '4.1.1'`. |
| `nugetDependencies` | Hashtable of NuGet package identifiers and exact versions | `DotLiquid = '2.3.260'`; downloaded from nuget.org and cached under `HOME/.alm4dataverse/tools/nuget`. |
| `pacCliVersion` | String | `'2.17.1'`. |
| `nodeVersion` | String | `'26'`; used only by BUILD/IMPORT when at least one solution configures `codeApps` or `codeSites`. |
| `azureCliVersion` | String | `'2.94.1'`; exact Azure CLI version required by infrastructure tooling. |
| `bicepCliVersion` | String | `'0.50.24'`; exact Bicep CLI version required by infrastructure tooling. |
| `terraformCliVersion` | String | `'1.17.3'`; exact Terraform CLI version required by infrastructure tooling. |
| `cloud` | String | `'public'`; selects the Power Platform, Dataverse discovery, Microsoft Graph, CMR and authentication cloud. Valid values: `public`, `test`, `preprod`, `usgov`, `usgovhigh`, `usgovdod`, `china`. |
| `requiresDataverse` | Boolean | `$true`; set to `$false` for repositories whose Power Platform environments do not include Dataverse. See [Dataverse requirement](#dataverse-requirement). |
| `dataverseDependentModules` | Array of setting names | Shared default only; lists the configuration modules rejected when `requiresDataverse` is `$false`. See [Dataverse requirement](#dataverse-requirement). |
| `dataverseDependentPowerShellModules` | Array of module names | Shared default only; lists the `scriptDependencies` modules skipped when `requiresDataverse` is `$false`. See [PowerShell modules](../setup/runtime-dependencies.md#powershell-modules). |
| `cmrApps` | Array of app keys or hashtables | Empty; opt-in CMR apps to export, build and deploy. |
| `cmrCliVersion` | String | `'1.2.0'`; exact npm version, `''`/`'latest'` for latest stable, or `'prerelease'`. Floating selections resolve to an exact version in the BUILD lock file. |
| `cmrNodeVersion` | Major or exact version string | `'24.24.0'`; Node.js runtime for the CMR CLI, independent of `nodeVersion`. |
| `fabricCliVersion` | String | `'1.9.0'`; exact Fabric CLI (`ms-fabric-cli`) version, `''` for latest stable, or `'prerelease'`. Exact pins are recommended. |
| `fabric` | Hashtable | `@{ workspaces = @() }`; workspace-scoped Power BI and Fabric items. See [Power BI and Fabric workspaces](#power-bi-and-fabric-workspaces). |
| `importTimeoutSeconds` | Number of seconds | `10800` per solution import and D365 app installation operation, and for bounded parallel export, hook, operation-budget and configuration-data worker waits. |
| `provider` | String | Empty until setup; `GitHub` or `azDO`. |
| `repository`, `ref` | Strings | Shared ALM4Dataverse repository and source ref used by generated workflows and pipelines. |
| `GitHubUseEnvironments` | Boolean | `$true`; use GitHub environments for credential scoping. |
| `GitHubDeploymentPromotionMode` | String | `'manual-gate-tag'`; or `'environment-approval'`. |
| `GitHubUseRepositoryVariablePrefix` | Boolean | `$true`; prefix repository-level variables by environment. |
| `GitHubUseImmutableWifSubject` | Boolean | `$false`; use immutable owner/repository IDs in GitHub OIDC subjects. |
| `azDOUseAlm4DataverseExtension` | Boolean | `$true`; use the ALM4Dataverse Azure DevOps extension. |
| `runner` | Hashtable | Optional platform defaults and per-job overrides; omitted settings retain current hosted-runner defaults. |
| `branches` | Hashtable keyed by branch name | Per-branch development, deployment, and BUILD-validation environment names. |
| `environmentValueSources` | Hashtable | Optional global and per-environment variable and secret sources. GitHub or Azure DevOps storage is the default. |
| `branches.<branch>.buildValidation.baselineRelease` | String | `''`; no baseline for that branch. |
| `buildValidation.baselineRelease` | String | Legacy fallback for configurations without a branch-specific baseline. |
| `solutionCheck` | Hashtable | `enabled = $false` in the template; full settings below. |
| `warningSuppressions` | Array of hashtables | Optional scoped or global suppressions with a required justification; see [configuration warnings](configuration-warnings.md#suppressing-warnings). |
| `warningErrors` | Array of warning IDs | Optional documented warning IDs that fail BUILD as full errors instead of advisory warnings; see [configuration warnings](configuration-warnings.md#escalating-warnings-to-errors). |
| `staticAnalysis` | Hashtable | Editable in **Advanced > Static analysis** in guided setup; controls recommended static analysis checks and reports `ALM-100` to `ALM-114` configuration warnings when detected npm or dotnet projects do not use the defaults. |
| `sharepointpnp` | Hashtable | Optional SharePoint PnP template sets; site URLs are resolved from CI environment variables. |

## Configuration Sections

### Dataverse requirement

`requiresDataverse` defaults to `$true`, so every configured Power Platform environment
must include Dataverse. Set it to `$false` for repositories whose Power Platform
environments do not include Dataverse. In guided setup, see
[Configure the Dataverse requirement](../setup/dataverse-requirement.md). With
`requiresDataverse = $false`:

- EXPORT, BUILD and DEPLOY allow Dataverse-independent features: CMR apps,
  SharePoint PnP template sets, assets, and hooks that run around build, export or
  deployment. The shared `dataverseDependentModules` list in
  [`alm-config-defaults.psd1`](../../alm-config-defaults.psd1) names every module that
  requires Dataverse: `solutions`, `d365Apps`, `data`, `classicPowerPagesSites`,
  `modules`, `securityAssignments`, `usePackageDeployer` and the organization/Power
  Platform setting maps. Any non-empty value for a listed module is reported as warning
  [`ALM-044`](warnings/alm-044-dataverse-dependent-settings-with-dataverse-disabled.md)
  in guided setup and BUILD and fails EXPORT, BUILD and DEPLOY with an error naming the
  incompatible settings. Empty `securityAssignments` defaults written by guided setup
  (empty rule and exclusion arrays and `maxParallel = 1`) do not count as configured. Add new
  Dataverse-dependent framework modules to that default list so validation stays
  complete.
- Hooks run without Dataverse unless an individual hook entry sets
  `skipWhenDataverseDisabled = $true`; marked entries are skipped with a log message
  when `requiresDataverse` is `$false`. Unmarked hooks run in both modes. Hook entries
  are either a script path string or a hashtable with `path` and the optional Boolean
  marker. In Dataverse-independent mode hooks do not receive a default Dataverse
  connection or `DATAVERSE_URL`; mark hooks that need that connection context so they
  skip, or pass the values they need through target environment variables. Hook stages
  that run per solution only execute when Dataverse solutions are exported or deployed.
  Environment Analysis reports a hook file or `skipWhenDataverseDisabled` marker change
  as changed and marks hooks that the proposed Dataverse-independent deployment skips.
- `dataverseDependentModules` and `dataverseDependentPowerShellModules` are
  shared-default contracts rather than application settings. Guided setup preserves
  them if manually present and reports them as preserved keys, because repositories
  should not override the shared lists.
- The dependency installer skips only the PowerShell modules listed in
  `dataverseDependentPowerShellModules` (by default `Rnwood.Dataverse.Data.PowerShell`)
  when `requiresDataverse` is `$false`. Other configured `scriptDependencies` modules,
  such as `PnP.PowerShell` for SharePoint templates or hook dependencies, are still
  installed and loaded. `Az.Accounts` stays enabled because Dataverse-independent
  workload identity token acquisition and hooks can use it. PAC CLI, infrastructure
  tools and Power Apps code app Node.js installation remain Dataverse-only.
- The default Dataverse connection and `DATAVERSE_URL` are skipped. Target environment
  ID resolution uses `POWER_PLATFORM_ENVIRONMENT_ID` (GitHub environment variable or
  repository variable, or Azure DevOps variable group variable) instead of WhoAmI.
- Repositories with `requiresDataverse = $false` support Dataverse-independent
  features such as `cmrApps` for EXPORT, BUILD, DEPLOY, IMPORT and Environment Analysis
  without Dataverse. Environment Analysis compares build artifacts and reports
  Dataverse-backed surfaces that it cannot compare without a Dataverse environment.
  Azure DevOps pipelines for these repositories skip the Power Platform service
  connection and PAC installation; they authenticate from client-secret
  `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_CLIENT_SECRET` values stored in the
  environment variable group.
- Guided setup manages `requiresDataverse` in its **Configure Dataverse requirement**
  step above **Choose branches and environments**; see
  [Configure the Dataverse requirement](../setup/dataverse-requirement.md). The same
  setting can be inspected or changed with the
  [`alm4d dataverse-requirement show` and `set` commands](../cli/dataverse-requirement.md).
  Guided setup also manages
  `cmrApps` (including deployment mode, target name and role assignment rules) and the
  CMR CLI/Node.js versions in its separate CMR settings step. When
  `requiresDataverse = $false`, each environment editor lists Power Platform
  environments from the Power Platform admin API, including environments without
  Dataverse, and also accepts a manually entered environment ID. Setup stores the
  selected or entered ID as `POWER_PLATFORM_ENVIRONMENT_ID` directly in the GitHub or
  Azure DevOps environment configuration, skips service-account and Dataverse role
  steps, and keeps CMR role-assignment placeholder variables in platform variables or
  secrets.

### Job runners

The optional `runner` setting controls where generated build, export, import,
deployment jobs run. It is platform-specific because GitHub
Actions uses runner labels while Azure DevOps uses agent pools and demands.

Each platform can define a `default`, then override only selected job scopes in
`jobs`. Supported scopes are `build`, `export`, `import`, and `deployment`. A
missing setting preserves the existing hosted-runner defaults.

```powershell
runner = @{
    GitHub = @{
        default = @{
            runsOn = @('ubuntu-latest')
        }
        jobs = @{
            deployment = @{
                runsOn = @('self-hosted', 'linux', 'x64', 'dataverse-deployment')
            }
        }
    }
    azDO = @{
        default = @{
            pool = @{
                vmImage = 'windows-2022'
            }
        }
        jobs = @{
            deployment = @{
                pool = @{
                    name = 'Contoso-Production'
                    demands = @('Agent.OS -equals Linux')
                }
            }
        }
    }
}
```

GitHub `runsOn` labels must all match the selected self-hosted runner. Azure
DevOps uses either `pool.vmImage` for a Microsoft-hosted agent or `pool.name`
for a self-hosted pool; do not specify both. `pool.demands` restricts which
agents in a self-hosted pool may run the job.

Both platforms also accept an optional `container.image` in a default or job
override. This selects a job container; it does not replace the host runner or
agent pool. The image must be available to the selected platform and runner,
and must include the tools required by the jobs it runs, such as PowerShell,
Git, .NET, Azure CLI, and PAC CLI for the standard ALM4Dataverse workflows.

### Environment Value Sources

GitHub or Azure DevOps variables and secrets remain the default and recommended storage for
every environment. The optional top-level `environmentValueSources` map configures
non-sensitive **variables** and **secrets** separately, either as global defaults or with
per-environment overrides:

```powershell
environmentValueSources = @{
    variables = @{
        mode = 'provider' # default; or 'repository'
    }
    secrets = @{
        mode = 'provider' # default; or 'keyVault'
    }
}
```

Global defaults apply to every configured environment. The optional
`environments.<environment-name>` map overrides only the keys it sets for that environment
(for example `variables = @{ mode = 'provider' }` while the global variables mode is
`repository`).

#### Repository variables file

```powershell
variables = @{
    mode = 'repository'
    file = @{
        path = 'environments/{environment}.values.json'
        branch = 'main'
    }
}
```

- `path` is required for repository mode and must be a repository-relative JSON file in
  the application repository containing a flat object of runtime variable names to
  string, number, or boolean values. Do not store secrets in it.
- `path` and `branch` support `{environment}` (raw name) and `{environmentPrefix}`
  (uppercased with hyphens, for example `TEST-MAIN`).
- `branch` names the branch in the application repository that holds the values file.
  Keep deployment values on a branch separate from the branches that build artifacts so a
  value change does not change artifact versions or labels. A blank branch uses the
  current running branch; that is not recommended and triggers a warning in setup and at
  runtime.
- JSON keys may include the environment prefix (`TEST_MAIN_DATAVERSE_URL` for
  `TEST-main`); prefixed keys take precedence over unprefixed keys. Shared files receive
  environment-prefixed keys for each environment during Apply. Reserved pipeline
  credential and control names (including `ALM_*`, `AZURE_*`, `ARM_*`, `GITHUB_*` and
  `RUNNER_*`) are rejected.

#### Azure Key Vault secrets

```powershell
secrets = @{
    mode = 'keyVault'
    keyVault = @{
        name = 'contoso-{environmentPrefix}-kv'
        convention = @{
            enabled = $true
            template = '{environmentPrefix}-{name}'
            unprefixedFallback = $true
        }
        secrets = @{
            'DataverseEnvVar_contoso_ApiKey' = '{environmentPrefix}-custom-api-key'
            'UnwantedSecret' = $false
        }
    }
}
```

- `name` is required for Key Vault mode and supports `{environment}` and
  `{environmentPrefix}` placeholders. The expanded name must be a valid vault name.
- `convention.enabled` defaults to `$true`. When enabled, `convention.template` must
  contain `{name}` exactly once and may also use `{environment}` and `{environmentPrefix}`.
  `{name}` expands to the runtime variable name with underscores replaced by hyphens.
  `convention.unprefixedFallback` defaults to `$true` and also matches the plain `{name}`
  convention as a lower-priority fallback.
- `secrets` is optional. Each key is a runtime variable name and each value is a secret
  name template (supporting `{environment}`, `{environmentPrefix}`, and `{name}`) or
  `$false` to exclude that runtime variable from convention loading. Explicit mappings
  take precedence over convention matches. Reserved pipeline credential and control
  variable names are rejected; with the convention disabled, setup requires an explicit
  mapping before writing a sensitive value.
- By default the convention template is `{environmentPrefix}-{name}`, so `TEST-main`
  resolves `DataverseEnvVar_contoso_ApiKey` from
  `TEST-MAIN-DataverseEnvVar-contoso-ApiKey`. Setup writes sensitive values it manages
  using the configured convention and explicit mappings.
- The pipeline identity needs **Key Vault Secrets User** (or equivalent data-plane read
  access) on the vault. Authentication credentials stay in GitHub or Azure DevOps storage so
  Azure login can run before Key Vault secrets are read.
- Guided setup offers this under **Advanced** > **Configure environment value sources**,
  recommends GitHub or Azure DevOps storage, offers accessible vaults and secrets as selectable lists
  with manual entry when needed, and writes repository file changes through the normal
  direct-commit or pull-request publication choice. See
  [Environment value sources](../setup/environment-value-sources.md).

### Setup Metadata and Branch Environments

The setup scripts store platform and repository-generation settings in
`alm-config.psd1`. They use these values to seed future edits and generate the
GitHub Actions workflow and Azure DevOps pipeline files. GitHub and Azure DevOps share `provider`, `repository`, and
`ref`; platform-specific options remain flat and use the `GitHub` or `azDO` prefix.

`repository` identifies the shared ALM4Dataverse source repository, not the
application repository. For GitHub it is an `owner/repository` name; for Azure
DevOps it is the shared repository name. `ref` is the shared source branch/ref.
The exact branch names under `branches` identify application branches and must
match the branches used by the platform. Use plain branch names such as `main`
or `feature/customer-import`, without a `refs/heads/` prefix. On Azure DevOps,
a branch that configures `buildValidation.environmentName` becomes part of a
pipeline job identifier, so its name may use letters, digits and standard branch
punctuation such as `/`, `-` and `_`, but not spaces or non-ASCII characters.

Each `branches.<branch>` entry can set:

| Key | Type | Meaning |
| --- | --- | --- |
| `developmentEnvironment` | String | Platform environment used by DEV/EXPORT for that branch; `''` disables it. |
| `deploymentEnvironments` | Array of strings | Ordered deployment stages for that branch; `@()` means no DEPLOY workflow/pipeline. |
| `scheduledAnalysisEnvironments` | Array of strings | Subset of deployment environments checked by scheduled COMPARE runs; omitted or `@()` disables scheduled analysis. Manual COMPARE runs can still select any deployment environment. |
| `buildValidation.environmentName` | String | BUILD validation environment for that branch; `''` disables validation there. |
| `buildValidation.baselineRelease` | String | Optional baseline selector used by BUILD for that branch. |

For example:

```powershell
@{
    provider = 'GitHub'
    repository = 'contoso/ALM4Dataverse'
    ref = 'main'
    GitHubUseEnvironments = $true
    GitHubDeploymentPromotionMode = 'environment-approval'
    GitHubUseRepositoryVariablePrefix = $true
    GitHubUseImmutableWifSubject = $false
    branches = @{
        main = @{
            developmentEnvironment = 'Dev-main'
            deploymentEnvironments = @('TEST', 'PROD')
            scheduledAnalysisEnvironments = @('TEST')
            buildValidation = @{
                environmentName = 'Build-main'
                baselineRelease = '@TEST'
            }
        }
        release = @{
            developmentEnvironment = 'Dev-release'
            deploymentEnvironments = @('PROD')
            buildValidation = @{
                environmentName = ''
                baselineRelease = ''
            }
        }
    }
}
```

For Azure DevOps, set `provider = 'azDO'`, use the shared Azure DevOps repository
name in `repository`, set its branch in `ref`, and use
`azDOUseAlm4DataverseExtension` instead of the GitHub-specific options. Do not put
credentials, tenant IDs, or environment URLs in this metadata; setup stores
credential values in the platform's environment configuration.

Setup uses `alm-config.psd1` as the source for shared-source settings, platform options,
branches, and environment mappings. It does not infer missing settings from existing
workflow or pipeline files. An existing repository without configured branches starts
with its default branch and empty environment mappings; configure those values in the
guided editor and commit the config before applying it.

Run `setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig` to regenerate and
publish workflow and pipeline files from the config committed on the repository's default branch. This
mode requires `provider`, non-empty `repository` and `ref` strings, and a non-empty
`branches` map. It skips settings editors and platform-resource provisioning; it still
previews the config and generated files and asks how to publish each branch. Its
external-resource plan is empty by design: this mode only applies repository files.
Branches, deployment environments, solutions, BUILD validation and OIDC settings can be
changed only by editing and committing `alm-config.psd1`, then running `-ApplyConfig`
again; this mode offers no editor for them.
Normal guided setup also previews the serialized config and generated workflow/pipeline
files and lists deferred platform, Entra ID, and Dataverse operations before
**Apply changes**. That list is a plan based on the selected setup, not a live
before/after resource diff; prerequisites already created to let setup proceed are
excluded, and secret values are never displayed. Previewing writes only to a temporary
directory. If applying changes fails, setup returns to the menu with selections
retained; branch publications that already succeeded are not rolled back.

The legacy top-level `buildValidation.baselineRelease` remains a fallback for
older configurations. New setup writes the baseline under each branch's
`buildValidation` entry. The legacy fallback is edited by the Advanced
[build, export and deployment tuning](../setup/build-export-tuning.md) editor, and
apply no longer resets it. `solutionCheck.enabled` remains the global switch for
running Solution Checker; setup enables it when BUILD validation is enabled for at
least one branch unless you review and save the guided Solution Checker step.

#### Configuration ownership

Setup classifies every key present in `alm-config.psd1` before preview and Apply:

- **Setup-managed**: a guided editor writes the value, including the GitHub
  deployment strategy, branches, solutions (with `codeApps` and `codeSites`),
  `classicPowerPagesSites`, data, assets, hooks, settings maps, static analysis
  checks and runtime tuning.
- **Preserved-but-not-editable**: supported runtime configuration that setup does
  not rewrite, such as an extra property beside a managed block or a branch,
  mapping or data-entry member that has no guided editor.
- **Unsupported**: a root key that neither guided setup nor the automation recognizes,
  or a hook stage the runtime never invokes.

The Preview step and the Advanced **Configuration ownership** item list every
preserved and unsupported entry, and the setup-map summary warns when unsupported
keys exist. Setup reports the status but never executes scriptblocks or rewrites a
preserved value. Unknown properties on an existing branch entry and inside its
`buildValidation` block are copied into the regenerated branches block, so a later
setup edit cannot silently drop them.

<a id="organization-settings"></a>

### Organization and Power Platform settings

Guided setup can manage organization-table columns, `OrgDbOrgSettings` and Power
Platform environment-management settings through six top-level setting maps. Use these
maps to configure environment-wide switches that are not solution components. Deployment
applies them at two points so a setting can be relaxed during import and restored or
tightened afterward. See the
[organization and Power Platform settings setup guide](../setup/configuration-settings.md)
for the guided editors.

| Key | Setting type | When applied |
| --- | --- | --- |
| `organizationSettings` | Organization-table columns | At the start of deployment, before the `preDeploy` hook. |
| `orgDbOrgSettings` | OrgDbOrgSettings entries | At the start of deployment, before the `preDeploy` hook. |
| `postDeployOrganizationSettings` | Organization-table columns | After the `postDeploy` hook, as the last deployment work. |
| `postDeployOrgDbOrgSettings` | OrgDbOrgSettings entries | After the `postDeploy` hook, as the last deployment work. |
| `powerPlatformSettings` | Power Platform environment-management settings | At the start of deployment, before the `preDeploy` hook. |
| `postDeployPowerPlatformSettings` | Power Platform environment-management settings | After the `postDeploy` hook, as the last deployment work. |

The unprefixed maps are the pre-deployment defaults. Each is optional; an omitted or
empty map does nothing. Values can be static PowerShell values, strings containing
`$(ENV_VAR)` or `$(ENV_VAR | filter)` placeholders, or scriptblocks that accept a
`$Context` argument and emit exactly one value. Placeholders may be embedded in a
larger value. The simple `$(ENV_VAR)` form inserts the variable unchanged and fails when
it is missing. The filtered form renders the variable with
[DotLiquid](https://github.com/dotliquid/dotliquid) filters, for example
`$(YAMMER_LINK | url_encode)` or `$(NAME | strip | downcase)`. Filter arguments can
contain nested `$(OTHER)` placeholders or Liquid `env.OTHER` references. A missing
variable still fails unless the filter chain contains `default`, such as
`$(OPTIONAL | default: 'fallback')`. An existing empty variable is accepted by the simple
form and is replaced by `default` in the filtered form.

Scriptblocks receive a hashtable with this shape:

```powershell
@{
    HookType = 'preDeploy' # 'postDeploy' for post-deployment maps
    BaseDirectory = $ArtifactsPath
    Config = $solutionsConfig
    ArtifactsPath = $ArtifactsPath
    UseUnmanagedSolutions = $UseUnmanagedSolutions
}
```

`BaseDirectory` and `ArtifactsPath` are the artifact directory paths; `Config` is
the merged configuration hashtable; `UseUnmanagedSolutions` is a Boolean. Power
Platform setting scriptblocks additionally receive `EnvironmentId`, the resolved
environment ID as a string.
Scriptblocks are trusted PowerShell executed in the deployment process; use them to
compute setting values, not as a security boundary. A scriptblock error or invalid
number of output values fails deployment. Updates already applied aren't rolled back.

When `AZURE_CLIENT_SECRET` is configured, that service-principal credential is used;
otherwise the Dataverse module's `DefaultAzureCredential` supports workload identity
federation, managed identity, Azure CLI, and other configured Azure identities.

```powershell
organizationSettings = @{
    IsCustomControlsInCanvasAppsEnabled = $true
}

orgDbOrgSettings = @{
    IsLockdownOfUnmanagedCustomizationEnabled = $false
}

postDeployOrgDbOrgSettings = @{
    IsLockdownOfUnmanagedCustomizationEnabled = $true
}

powerPlatformSettings = @{
    PowerApps_AllowCodeApps = $true
}
```

This example enables Power Apps component framework (PCF) controls in canvas apps,
temporarily allows unmanaged customizations during deployment, then blocks them after
successful deployment, and enables Code Apps. The setting keys and types must match the
target feature's documentation.

Organization-table setting keys can use the SchemaName casing shown in Microsoft's
reference; deployment converts them to the lowercase logical names required by Dataverse.
OrgDbOrgSettings names keep their documented casing. Microsoft lists organization-table
columns in the [Organization table reference](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/reference/entities/organization)
and describes supported setting updates in [Read and update environment settings](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/organization-table).
Power Platform environment-management settings are sent to the Power Platform API using
the pipeline's authenticated Azure identity.

For OrgDbOrgSettings, setup uses the [community-maintained settings XML](https://github.com/seanmcne/OrgDbOrgSettings/blob/master/mspfedyn_/OrgDbOrgSettings/Solution/WebResources/mspfedyn_/OrgDbOrgSettings/Settings.xml)
as its maintained catalog, maps its organization-attribute entries to
`organizationSettings`, adds newer settings validated against current
environments, and excludes entries that current environments reject. Setup also
supplements the catalog with the writable property set from the DEV environment
at runtime. Use Microsoft's [environment database settings guidance](https://learn.microsoft.com/en-us/power-platform/admin/environment-database-settings)
as an additional reference. The third-party list may not include newer settings;
verify each name and its type against current feature guidance before using it.

Setup reads the current Power Platform environment-management settings from the
DEV environment at runtime; unavailable or unsupported settings are therefore
not fabricated by setup. To discover a name that is not currently returned by
DEV, change the setting manually in the Power Platform admin center (PPAC) and
inspect the request and payload in your browser's developer tools Network tab. See
Microsoft's
[Environment Management Settings API](https://learn.microsoft.com/en-us/rest/api/power-platform/environmentmanagement/environment-management-settings)
and [EnvironmentManagementSetting model reference](https://learn.microsoft.com/en-us/dotnet/api/microsoft.powerplatform.management.models.environmentmanagementsetting?view=power-platform-latest)
and [Power Platform API authentication guidance](https://learn.microsoft.com/en-us/power-platform/admin/programmability-authentication-v2).
Power Platform settings use the Power Platform API and require a tenant-scoped
Power Platform RBAC role for the deployment identity. See the
[service-principal RBAC tutorial](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment).

Organization settings are applied by `DEPLOY`, `IMPORT`, and BUILD deployment
validation because all three use the standard deployment script. This can change the
validation environment and must be considered when choosing settings and targets.
The configuration examples above show the setting-map shapes and the scope of each
setting type.

#### Placeholder filters

Filtered placeholders keep the simple token as their first value and add a Liquid
filter chain:

```powershell
organizationSettings = @{
    yammernetworkpermalink = '$(YAMMER_LINK | url_encode)'
    maxuploadfilesize = '$(MAX_UPLOAD_SIZE)'
    customValue = 'prefix-$(NAME | strip | downcase)'
}
```

The standard DotLiquid filters include `url_encode`, `url_decode`, `upcase`,
`downcase`, `strip`, `replace`, `append`, `prepend`, `default` and `base64_encode`.
Filter arguments can use a nested placeholder or an `env.` variable:

```powershell
organizationSettings = @{
    value = '$(NAME | replace: ''-'', ''_'')'
    valueWithSuffix = '$(NAME | append: env.SUFFIX)'
    optionalValue = '$(OPTIONAL | default: ''fallback'')'
}
```

A nested `$(...)` token is expanded before the filter runs. Values are data: an
environment variable whose value contains `$(...)` or `{{ ... }}` is inserted
literally and is not expanded or rendered again. DotLiquid's `replace`,
`replace_first` and `remove` filters treat their first argument as a .NET regular
expression; escape regular-expression metacharacters or use `env.NAME` for such
values. When a nested value is placed inside quotes in the filter chain, it must
not contain the surrounding quote character; prefer `env.NAME` for such values.

The simple form fails deployment when the variable is missing. The filtered form
also fails unless the chain contains `default`, which makes the variable optional
and replaces a missing or empty value. Only standard DotLiquid filters are
accepted; an unknown filter name fails deployment instead of silently doing
nothing. DotLiquid is configured through `nugetDependencies`; the default
downloads version `2.3.260` from nuget.org.

### BUILD SemVer

`buildVersion` assigns a MAJOR.MINOR version line to each branch. Set a shared
default and, when needed, full branch-name overrides:

```powershell
buildVersion = @{
    default = '1.0'
    branches = @{
        main          = '2.0'
        develop       = '1.5'
        'release/1.x' = '1.4'
    }
}
```

The shared configuration defaults `buildVersion.default` to `'1.0'`. Set
`default` to override the base for unlisted branches, and add entries under
`branches` for branch-specific release lines. The guided setup **Advanced** step edits both
values and validates branch names and version formats before Apply; see
[configure build, export and deployment tuning](../setup/build-export-tuning.md).

> [!NOTE]
> **Advanced: version derivation.** Branch keys are full branch names, including
> any slash-separated prefix. Values must be two non-negative SemVer integers
> without leading zeroes, such as `'2.1'`; BUILD and EXPORT fail early if the
> selected value is invalid.
>
> The CI run number supplies PATCH, and the normalized branch name is the
> SemVer prerelease identifier. For example, `main` might produce
> `2.1.42-main`, while `feat/abc` with the default `1.0` base might produce
> `1.0.43-feat-abc`. Slashes and other branch punctuation become hyphens.
> Numeric-only branch slugs with leading zeroes get a `b` prefix to remain
> valid SemVer identifiers (for example, branch `01` becomes `b01`). Every
> build retains this branch suffix in its version and source tag; no stable
> build promotion is provided.
>
> For solution versions, the configured MAJOR.MINOR maps to the Dataverse
> solution's `Major.Build` components. The solution's `Minor` component remains
> the non-additive upgrade counter used by DEPLOY.
>
> `build-version.json` in each artifact records its version, branch, platform,
> source commit, and exact CI run ID. Azure DevOps and GitHub keep the original
> branch-suffixed build identity for deployment and baseline selection.

### Deployment dependencies

Deployment ordering is dependency-based and lives directly on configured items. There
is no separate `deployment` root key. Modules, configuration data entries, SharePoint
PnP sets, code sites, classic Power Pages sites, CMR apps and named hook entries can
declare `dependsOn`; items without `dependsOn` keep the historical order.

For diagrams of the default sequence and how overrides fit into it, see
[deployment ordering concepts](../setup/deployment-ordering.md#concepts).

```powershell
@{
    data = @(
        @{
            name      = 'contoso_settings'
            dependsOn = @('phase:solutionsStaged')
        }
        @{
            name      = 'contoso_details'
            dependsOn = @('contoso_settings')   # existing bare data reference still works
        }
    )

    sharepointpnp = @{
        sets = @(
            @{
                name      = 'core-site'
                path      = 'sharepoint/core-site'
                dependsOn = @('data:contoso_settings')
            }
        )
    }

    hooks = @{
        postDeploy = @(
            @{
                name      = 'verify-reference'
                script    = 'hooks/verify.ps1'
                dependsOn = @('data:contoso_details', 'hook:seed-reference')
            }
        )
    }
}
```

Supported item identifiers are case-insensitive:

- `module:<path>` refers to a `modules` entry's repository `path`. Duplicate module
  paths are rejected.
- `data:<name>` refers to a `data` entry's `name` (or default `tableName`).
- `sharepoint:<name>` refers to a `sharepointpnp.sets` entry's `name`.
- `codeSite:<path>` refers to a solution `codeSites` path. The entry can be a string
  shorthand or a hashtable with `path` and optional `dependsOn`.
- `classicSite:<name>` refers to a `classicPowerPagesSites` entry's `name`.
- `cmrApp:<key>` refers to a `cmrApps` entry's `key`; the entry can be a string
  shorthand or a hashtable with `key` and optional `dependsOn`.
- `hook:<name>` refers to a named hook entry. In a hook's own `dependsOn`, the
  `hook:` prefix is optional.
- `solution:<name>` refers to a configured solution; `solution:*` refers to all
  configured solutions.

Collection wildcards such as `module:*`, `data:*`, `sharepoint:*`, `codeSite:*`,
`classicSite:*`, `cmrApp:*` and `hook:*` depend on every configured step of that kind
except the dependent step itself. A wildcard that matches nothing is an error.

`phase:<name>` anchors a step to the fixed deployment lifecycle. The canonical phases
and their friendly aliases are:

| Canonical phase | Friendly alias | Position |
| --- | --- | --- |
| `preDeploy` | `preDeploymentSettings`, `appsInstalled` | After pre-deployment settings and the `preDeploy` hook. |
| `preImport` | — | Before solutions are staged. |
| `postImport` | `solutionsStaged` | After solutions are staged and before `dataMigrations`. |
| `dataMigrations` | — | After staging and before managed upgrades. |
| `afterUpgrade` | `solutionsUpgraded` | After managed upgrades and before activation. |
| `afterActivation` | `processesActivated` | After process activation and before publish. |
| `afterPublish` | `customizationsPublished` | After publish and before uploads/data. |
| `beforeData` | `contentUploaded` | After content uploads and before declarative data. |
| `afterData` | — | After declarative data and before SharePoint PnP. |
| `afterSharePoint` | `sharePointDeployed` | After SharePoint PnP and before CMR apps. |
| `afterCmrApps` | `cmrAppsDeployed` | After CMR apps and before the `postDeploy` hook. |
| `postDeploy` | — | After the `postDeploy` hook and before post-deployment settings. |
| `postDeploySettings` | `postDeploymentSettings` | After post-deployment settings and before verification. |

An item with no `dependsOn` uses its default phase: modules in `preDeploy`,
configuration data in `beforeData`, SharePoint PnP sets in `afterData`, code sites and
classic Power Pages sites in `afterPublish`, and CMR apps in `afterSharePoint`. Data
entries without `dependsOn` keep the serial chain in listed order; their bare
`dependsOn` references keep working. Explicit `dependsOn` replaces an item's default
placement; its phase is the latest phase required by its dependencies. Hooks still run
before items in their phase. Safety constraints remain fixed: apps are installed first,
solutions are staged before migrations and upgrades, upgrades run in reverse dependency
order, activation precedes publish, Power Pages and Code Apps upload after publish,
post-deployment settings run after the `postDeploy` hook and verification runs last.
Code sites, classic sites and CMR apps cannot be moved before `afterPublish`.

Guided setup edits these dependencies under **Advanced > Configure deployment order**;
see [configure deployment order in guided setup](../setup/deployment-ordering.md).
Unknown references, unknown phases, invalid dependency shapes, cycles, cross-operation
hook dependencies, hook dependencies on same/later items and unsafe phase moves fail
before deployment side effects.

#### Named hook entries

Hook array entries can remain legacy script path strings (or legacy hashtables with
`path` and optional `skipWhenDataverseDisabled`) or become named hashtables with
`name`, `script`, optional `dependsOn` and optional `skipWhenDataverseDisabled`:

```powershell
hooks = @{
    preImport = @(
        'hooks/existing.ps1'
        @{
            name   = 'seed-reference-data'
            script = 'hooks/seed.ps1'
        }
    )
    postDeploy = @(
        @{
            name      = 'verify-configuration'
            script    = 'hooks/verify.ps1'
            dependsOn = @('hook:seed-reference-data', 'data:contoso_settings')
        }
    )
}
```

A named entry requires a globally unique name matching the same identifier rules as
configuration data jobs (letters, digits, `_`, `.` and `-`), a non-empty script path,
optional `dependsOn` using the same references, phases and wildcards as items, and
optional Boolean `skipWhenDataverseDisabled` with the same behavior as legacy entries.
Hook-to-hook dependencies must be in the same operation family (deployment, export,
build or verification) and same or earlier hook stage. A deployment hook cannot depend
on an item in the same or a later phase because hooks run before items in their phase.
The per-solution stages `preSolutionImport`, `postSolutionImport` and
`postSolutionUpgrade` run once for each solution, so they cannot depend on a phase or
solution milestone that completes only after all configured solutions reach that point;
for example, `postSolutionImport` cannot depend on `phase:postImport` or `solution:*`,
and `postSolutionUpgrade` cannot depend on `phase:afterUpgrade`.

Within a hook stage:

- legacy string entries run in listed order;
- a named entry without `dependsOn` waits for the preceding entry in that stage;
- a named entry with `dependsOn` waits for its named hook dependencies in the same
  stage (dependencies in earlier stages are already satisfied);
- `hook:*` waits for every other configured deployment hook, including legacy entries
  in the same stage.

Named and legacy hooks run at their configured stage in that resolved order. They
receive the usual hook `-Context`, with `HookType` set to the stage name; named entries
also receive `StepName`. Script paths use the same relative rules, `[alm]` placeholder,
packaging requirements and failure behavior as other hooks. See [Hooks](#hooks).

### Dynamics 365 apps

Declare Dynamics 365 app packages required by the application in `d365Apps`. Use
the package `uniqueName`, not its display name. The minimum version can be omitted
until the first EXPORT; EXPORT reads the installed version from the connected
development environment and writes it into `alm-config.psd1`. Explicit minimum
versions are retained, so teams can require a version higher than the one in DEV.

```powershell
d365Apps = @(
    # EXPORT fills minimumVersion from the connected development environment.
    @{ uniqueName = 'msdyn_SalesApp' }

    # Keep an explicit lower bound instead of following the DEV version.
    @{ uniqueName = 'msdyn_CustomerService'; minimumVersion = '1.0.0.0' }
)
```

Versions must have two to four numeric parts, such as `1.0.0.4`. BUILD requires
every configured app to have a minimum version, so run EXPORT from DEV before
building after adding an entry without `minimumVersion`. The EXPORT pipeline commits
the updated config along with other export changes. Use the
[D365 Apps Matrix](https://github.com/sss-dclemente/sss-pptb/tree/main/tools/d365-apps)
or the [Power Platform app-management API](https://learn.microsoft.com/en-us/rest/api/power-platform/appmanagement/applications/get-environment-application-package)
to find package unique names.

DEPLOY checks all configured apps before making other deployment changes. An app
already at or above its minimum is left alone. If it is missing or below minimum,
DEPLOY installs the newest version the target environment offers, then waits for
the operation and verifies the installed version. The API does not select a
specific version: the available package must meet the configured minimum or
deployment stops before installing any app. Packages requiring a custom upgrade
path are not upgraded automatically. An app package installation cannot be rolled
back; an install failure can leave earlier app installations completed even though
the remaining deployment did not proceed. Installing a package can import or
upgrade its solutions and components. `importTimeoutSeconds` limits each app
installation operation as well as each solution import.

Environment resolution requires the pipeline identity to have the Power Platform API
`EnvironmentManagement.Environments.Read` permission. App package reads require
`AppManagement.ApplicationPackages.Read`. Deployment also requires
`AppManagement.ApplicationPackages.Install` and permission to administer the
target environment. Environment Analysis reads installed and available versions
without changing the target; missing API access is reported as unassessed. For user-context authentication, grant the corresponding delegated Power Platform
API permissions. ALM4Dataverse pipelines use a service principal; register it with
Power Platform and assign an RBAC role that grants the required access, following
Microsoft's [Power Platform API authentication](https://learn.microsoft.com/en-us/power-platform/admin/programmability-authentication-v2)
and [RBAC role assignment](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment)
guidance. The role also needs permission to administer apps in the target environment.

The guided setup manages `d365Apps` in the optional **Configure Dynamics 365 apps**
step. It lists packages installed in a selected branch's DEV environment and lets
you add, remove or pin a minimum version. When no minimum is pinned, EXPORT records
the installed DEV version. See the [Dynamics 365 apps setup guide](../setup/d365-apps.md).
Other properties on app entries are preserved by setup and reported under
Configuration ownership.

### Solutions

Defines the Dataverse solutions to be processed by the pipeline, in dependency order.

```powershell
solutions = @(
    @{
        name                      = 'MySolution'
        deployUnmanaged           = $false  # Optional
        serviceAccountUpnConfigKey = 'MySolutionServiceAccountUpn'  # Optional
        codeApps                  = @('code-apps/customer-portal')  # Optional
        codeAppPublishMethod     = 'solution'  # Optional: 'solution' (default) or 'pac'
    }
)
```

**Properties:**

- `name` (required): Dataverse unique solution name, not display name; must match `solutions/<name>` in source control.
- `deployUnmanaged` (optional, default: false): Boolean indicating whether to deploy the unmanaged version instead of managed. Environment Analysis selects the same package for each solution and reports its kind and path.
- `unmanagedCleanup` (optional, default: `'Remove'`): What unmanaged imports do with target solution components that are absent from the imported package. `'Remove'` unlinks those components from the solution only; `'Delete'` also deletes unshared custom records or unmanaged metadata when a live delete operation is resolved safely. Components that also belong to another solution, system or managed metadata, and anything whose shared membership, layers, dependencies or delete target cannot be verified are never deleted; only solution membership is removed. Deployment prints the stale plan before staging, writes `unmanaged-cleanup-report.json`, verifies removal, and fails if an operation or verification fails. Environment Analysis includes a read-only preview. Requires an ALM4Dataverse version that supports stale unmanaged component cleanup; setup hides the option for older versions.
- `serviceAccountUpnConfigKey` (optional, default: 'DataverseServiceAccountUpn'): Name of the environment configuration key containing the service account UPN to use when activating processes in this solution
- `codeApps` (optional): One or more code app project directories, relative to the repository root, to build and publish with this solution. Each project must contain `package.json`, `package-lock.json` (or `npm-shrinkwrap.json`), and `power.config.json`. BUILD and IMPORT run `npm ci` followed by `npm run build`, then include only `power.config.json` and the configured `buildPath` output in the artifacts. Project metadata, dependencies, `.git`, and linked/reparse paths are not deployment inputs and are never copied. Runtime files are rejected, case-insensitively, when their names are `.env` or `.env.*`, `.npmrc`, `credentials.json` or `serviceAccount.json`; start with `id_rsa`, `id_ecdsa` or `id_ed25519` (alone or followed by `.`, `_` or `-`); have a `private-key`, `private_key`, `privatekey`, `client-secret`, `client_secret` or `clientsecret` base name; or use the `.p8`, `.jks`, `.cert`, `.cer`, `.crt`, `.der`, `.pem`, `.key`, `.pfx` or `.p12` extension. This is a filename policy, not arbitrary secret-content detection. The dependency installer ensures the configured `nodeVersion` and npm are available only when BUILD/IMPORT has at least one code app. Do not also list code app directories in `assets`. An empty list means the solution has no Code Apps; Environment Analysis reports that as not configured.
- `codeAppPublishMethod` (optional, default: `'solution'`): `'solution'` patches each built app's files and package URIs into its existing Code App component in the solution ZIP before any solution is imported. The app must already be present as a root component in that solution, with a matching `appDisplayName` in its `power.config.json`; otherwise deployment fails before importing any solution. `'pac'` retains the `pac code push` method after import.
- `codeSites` (optional): One or more Power Pages single-page-application project directories, relative to the repository root, built and uploaded with `pac pages upload-code-site`. See [Power Pages code sites](#power-pages-code-sites).
- `solutionCheck` (optional): Per-solution PAC checker settings merged with global `solutionCheck` settings (see below). Set `solutionCheck.enabled = $false` to skip checking a specific solution.
- `mappings` (optional): Ordered SolutionPackager mapping entries used during BUILD and EXPORT; each entry may include the build command that produces its source during BUILD; see [Build Processing](#build-processing).

The default `'solution'` method avoids calling the Power Platform API during deployment.
This is useful when the pipeline identity does not have the broader Power Platform API
RBAC assignment required by PAC's push operation. Dataverse application-user roles alone
don't grant access to that API, and the documented RBAC assignment is not scoped to a
single environment. If using `codeAppPublishMethod = 'pac'`, authorize the identity with
an appropriate Power Platform API RBAC role (rather than relying on Entra application
permissions alone), following Microsoft's [authentication guidance](https://learn.microsoft.com/en-us/power-platform/admin/programmability-authentication-v2)
and [RBAC role assignment tutorial](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment).

`BUILD` packs both managed and unmanaged packages. `DEPLOY` selects the package using `deployUnmanaged`; `IMPORT` always selects unmanaged packages for every solution. Environment Analysis selects the same package as DEPLOY and reports the package kind and path in its JSON and Markdown reports; a direct analysis run can also pass `-UseUnmanagedSolutions` to force unmanaged selection like IMPORT. Use managed deployment for controlled downstream environments unless you have a specific reason to retain unmanaged customizations.

BUILD and IMPORT install locked dependencies and run each configured app's
`npm run build` script before packaging it. DEPLOY uses that built output from the
selected artifact. With the default `'solution'` method, it updates the app files and
manifest in the solution package before import. With `'pac'`, deployment runs
`pac code push` after publishing Dataverse customizations, targeting the current
environment and the owning solution. PAC uses the authentication established by the
normal connection step.
Dataverse `canvasapp` row CRUD can update metadata, but the `assets` file column is marked
non-creatable and non-updatable; direct row updates cannot publish or replace the app's
code.

The service account is a real Dataverse user used to own and activate processes, not the
application user used to authenticate.

#### Managed identities

Dataverse plug-ins can authenticate to Azure resources with a
[Power Platform managed identity](https://learn.microsoft.com/en-us/power-platform/admin/managed-identity-overview).
The identity is a `managedidentity` solution component bound to a plug-in package or
assembly. Its application ID is environment-specific, while the federated identity
credential (FIC) is environment- and certificate-specific.

Use `managedIdentities` on a solution to keep that component in the managed solution and
replace its values for the target environment before import:

```powershell
solutions = @(
    @{
        name = 'ContosoPlugins'
        managedIdentities = @(
            @{
                name                      = 'contoso-keyvault'
                applicationId             = '$(CONTOSO_KEYVAULT_APP_ID)'
                tenantId                  = '$(AZURE_TENANT_ID)'
                certificatePath           = 'certs/contoso-plugin-signing.cer'
                certificateType           = 'TrustedIssuer'
                version                   = 2
                component                 = @{
                    type = 'PluginPackage'
                    name = 'contoso_Contoso.Plugins'
                }
                federatedCredentialCheck = 'warn'
            }
        )
    }
)
```

| Property | Required | Meaning |
| --- | --- | --- |
| `name` | Yes | Primary name of the `managedidentity` record in the solution. Names must be unique. |
| `applicationId` | Yes | Target Entra application (client) ID. A literal GUID or one `$(ENV_VAR)` placeholder. |
| `tenantId` | No | Target tenant ID. Defaults to `$(AZURE_TENANT_ID)` at deployment. |
| `certificatePath` | No | Public signing certificate used to compute FIC values. Use a `.cer`, `.crt` or `.der` file; `.pfx`/`.p12` is rejected. |
| `certificateType` | No | `TrustedIssuer` (default) or `SelfSigned` (development only). |
| `version` | No | Patch the record's FIC format version (`0`, `1` or `2`). Omit to keep the exported value. Version 2 is recommended. |
| `component.type` | No | `PluginPackage` or `PluginAssembly`. Omit to verify any bound component. |
| `component.name` | With type | Package `uniquename` or assembly simple name. |
| `federatedCredentialCheck` | No | `warn` (default), `error` or `off`. Controls FIC reporting and the optional PAC verification. |

A present `managedIdentities` array opts the solution into strict validation. Every
`managedidentity` component in the solution must have one entry, and every entry must
match one component. Use `managedIdentities = @()` to assert that a solution contains
none. Omitting the key leaves the feature off. Removing an entry while the solution still
contains the record fails deployment; remove the component from the solution in DEV and
export again. Deployment never deletes identities or bindings.

BUILD checks both the managed and unmanaged packages and writes
`managed-identities.json` with certificate hash material. DEPLOY and IMPORT resolve the
application and tenant IDs in the target environment, patch the matching
`customizations.xml` values in the solution package, import the package, and then verify
the record, its binding and the managed layer. The feature never creates or updates the
record through the Web API after import, so downstream environments keep a managed layer.

The public certificate is not a secret, but it must match the certificate that signs the
plug-in package. Keep the private key (`.pfx`) in the pipeline secret store. The generated
`managed-identities.json` contains only public hash material. Do not also version
`managedidentity` records through `data`; a data upsert creates an unmanaged layer and the
deployment verification reports it.

DEPLOY prints the FIC issuer, audience and subject for each environment. The environment
ID is resolved through the Power Platform API when possible; set
`ALM_DATAVERSE_ENVIRONMENT_ID` to a Power Platform environment GUID to avoid that
permission dependency. `federatedCredentialCheck = 'error'` makes an unverifiable
credential fail the deployment; `warn` reports it and continues. `error` requires
`certificatePath`, a resolvable environment ID, and an available PAC verification command.
Verification uses the preview PAC `managed-identity verify-fic` command and may be
unavailable on Linux or for user-assigned managed identities.

The platform recommends FIC version 2. Version 1 can fail with `AADSTS70050` for
non-ASCII certificate names or `AADSTS700213` for commas in a CN. A plug-in package and an
assembly are separate component types; the identity link does not carry between them. An
existing unsigned assembly update may need a signed-only deployment before the
`ManagedIdentityId` binding is added.

Because strict validation covers every `managedidentity` in the solution, a solution that
also contains a service endpoint or another consumer type should keep the key absent until
those component types are supported. The current component types are `PluginPackage` and
`PluginAssembly`.

See [Deploy plug-in managed identities](../usage/managed-identities.md) for the full
Entra, signing, solution, deployment and troubleshooting walkthrough.

### Guided component mappings

Interactive GitHub and Azure DevOps setup includes an optional **Configure plug-ins,
Code Apps and web resources** step immediately after solution selection. Setup queries
the selected DEV environment for plug-in packages and assemblies, Code Apps, and code
web resources. Web resources that share a path prefix are shown as one bundle so a
folder mapping can cover a built application.

The step is optional and never blocks publication. The main setup menu shows an amber
warning when a discovered component is not represented by a `mappings` or `codeApps`
entry. Select the step to review the component table, map an individual component, add
a custom mapping, edit or remove an existing entry, or refresh discovery. Setup uses the
same diagnostic rules as BUILD, combining live discovery with checked-in solution files.

BUILD reports the repository-verifiable subset of these warnings using only
`alm-config.psd1` and solution files, without connecting to Dataverse. Rule requirements
that need live environment metadata are catalogued as live-only, with dedicated pages
explaining why BUILD marks them unassessed. Each warning has a stable ID and a detailed
explanation in [configuration warnings](configuration-warnings.md). See also
[repository configuration warnings](../usage/building-releases.md#repository-configuration-warnings).

The source-path browser is rooted at the temporary repository working tree used by
setup. It is deliberately live: browser setup shows breadcrumbs, filterable folder and
file tiles with component markers, and a path field; console setup shows a breadcrumb,
the current folder as a table, and a searchable list. **Refresh** (console: **Refresh folder list
from disk**) rescans files added while setup is open, and **Fetch `<branch>` and refresh**
fast-forwards a clean checkout after files were committed and pushed from another window.
Remote refresh refuses to overwrite local changes. A repository path can also be typed,
but it must exist below the repository root before Apply; an absolute or `%VARIABLE%`
source is accepted without browsing because it exists only during BUILD.

The generated configuration uses the following supported format:

```powershell
solutions = @(
    @{
        name = 'ContosoPlugins'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Contoso.Plugin/bin/Release/Contoso.Plugin.dll'
                destination = 'PluginAssemblies\Contoso.Plugin.dll'
                buildCommand = @{
                    executable = 'dotnet'
                    arguments = @('build', 'plugins/Contoso.Plugin/Contoso.Plugin.csproj', '--configuration', 'Release')
                }
            }
        )
    }
    @{
        name = 'ContosoApp'
        codeApps = @('code-apps/customer-portal')
        codeAppPublishMethod = 'solution'
    }
)
```

Use the editor to change individual fields or remove an entry. The setup writer
preserves unrelated root and per-solution properties and replaces only the selected
solution component settings. The runtime still validates mapping paths during BUILD
and EXPORT, and validates Code App metadata and safe build output during BUILD/IMPORT.

> [!NOTE]
> **Advanced: per-solution process owners.** Supply the selected key in the runner
> environment; deployment uppercases it before reading it. For example,
> `serviceAccountUpnConfigKey = 'ContosoFlowOwner'` requires `CONTOSOFLOWOWNER`. This matters
> on Linux, where environment variables are case-sensitive. See the
> [Azure DevOps variable reference](azdo-environment-variable-group.md) or
> [GitHub variable reference](github-secrets.md).

### Cloud selection

`cloud` selects the Microsoft cloud used by the pipeline scripts and guided setup. It
applies to the Power Platform API, the Power Platform admin API, Dynamics 365 app
package inventory and installation, CMR commands and managed
Git URLs, Dataverse environment discovery, Microsoft Graph identity provisioning, Azure
CLI and Az PowerShell authentication, PAC authentication and the `AZURE_AUTHORITY_HOST`
used by workload identity.

| Value | Power Platform API | Dataverse discovery | Microsoft Graph | Authentication cloud |
| --- | --- | --- | --- | --- |
| `public` | `https://api.powerplatform.com` | `https://globaldisco.crm.dynamics.com` | `https://graph.microsoft.com` | Azure public |
| `test` | `https://api.test.powerplatform.com` | `https://globaldisco.crm.dynamics.com` | `https://graph.microsoft.com` | Azure public |
| `preprod` | `https://api.preprod.powerplatform.com` | `https://globaldisco.crm.dynamics.com` | `https://graph.microsoft.com` | Azure public |
| `usgov` | `https://api.gov.powerplatform.microsoft.us` | `https://globaldisco.crm9.dynamics.com` | `https://graph.microsoft.us` | Azure Government |
| `usgovhigh` | `https://api.high.powerplatform.microsoft.us` | `https://globaldisco.crm.microsoftdynamics.us` | `https://graph.microsoft.us` | Azure Government |
| `usgovdod` | `https://api.appsplatform.us` | `https://globaldisco.crm.appsplatform.us` | `https://graph.microsoft.us` | Azure Government |
| `china` | `https://api.powerplatform.partner.microsoftonline.cn` | `https://globaldisco.crm.dynamics.cn` | `https://microsoftgraph.chinacloudapi.cn` | Azure China |

CMR platform-managed Git URLs use the environment API host derived from the Power
Platform API, for example `environment.api.powerplatform.com` for the public cloud.

The default is `public`. The value must match the environments and identities used by the
repository; signing in to a Microsoft Entra tenant from a different cloud fails rather
than falling back to public. Guided setup shows **Select cloud** before the shared
repository and branch steps and writes a changed choice to `alm-config.psd1` when you
apply. An existing repository starts from its committed `cloud` value. Unattended runs
and the initial sign-in of a new repository read `ALM_CLOUD` when no configuration value
exists, so set it before the first run when that tenant belongs to another cloud.

> [!IMPORTANT]
> Only the **public** cloud has been tested so far. The `test`, `preprod`, `usgov`,
> `usgovhigh`, `usgovdod` and `china` mappings use Microsoft's documented endpoints but
> have not been validated against live tenants. Please report results or corrections by
> [opening an issue](https://github.com/ALM4Dataverse/ALM4Dataverse/issues).

Cloud-aware Dataverse environment discovery needs `Rnwood.Dataverse.Data.PowerShell`
`4.1.0` or later, which supports the `Get-DataverseEnvironment -DiscoveryServiceUrl`
parameter. The shared defaults pin `4.1.1`; the public cloud keeps working with earlier
versions.

### Copilot Managed Runtime Apps

> [!NOTE]
> CMR app automation is experimental and its platform API is still in preview.
> The repository [Dataverse requirement](#dataverse-requirement) is a separate setting
> that applies to all features, not only CMR apps. Configure it in the
> [Configure Dataverse requirement step](../setup/dataverse-requirement.md).
> EXPORT, BUILD and DEPLOY use the Power Platform API with the pipeline identity, so
> both client-secret and workload identity federation (WIF) credentials work.

Configure each CMR app independently of `solutions`. Each entry uses a stable,
repository-owned key; CMR app IDs are platform-generated per environment and are not
configuration keys. Source code is stored at `cmr-apps/<key>`:

```powershell
cloud = 'public'
cmrApps = @(
    @{
        key = 'customer-contacts'
        sourceNamePattern = '^Customer Contacts(?: \(Legacy\))?$'
        displayName = 'Customer Contacts - $(ALM_ENVIRONMENT_NAME)'
        deploymentMode = 'artifact' # or 'source'
    }
)
```

Each item is a key string or a hashtable:

- **Key** (`key`, required): a stable name using letters, digits, `.`, `_` or `-`
  and starting with a letter or digit. It names `cmr-apps/<key>` and the app's
  `CMR_CONNECTION_REF_<key>` platform variable. Keys must be unique. A string item is
  shorthand for a key whose `sourceNamePattern` matches that key exactly.
- **Source name pattern** (`sourceNamePattern`, optional): a case-insensitive
  regular expression matched against app `displayName` values in the currently
  connected DEV environment. EXPORT requires exactly one match, so an older app
  display name can still be matched. Defaults to an exact match for `key`.
- **Display name** (`displayName`, optional): the target app display name, supporting
  `$(ENV_VAR)` and filtered `$(ENV_VAR | filter)` placeholders resolved per target
  environment at DEPLOY. For example, `'Customer Contacts - $(ALM_ENVIRONMENT_NAME)'`
  names the target app per environment. Omitted uses the matched source app display
  name plus `(ALM4Dataverse)`.
- **Deployment mode** (`deploymentMode`, optional): `artifact` (default) uploads
  built output to an externally provided build target app, while `source` pushes
  source into a platform-managed target Git repository and supports repository role
  assignments.
- **Dependencies** (`dependsOn`, optional): deployment steps, phases or wildcards this
  app waits for; see [Deployment dependencies](#deployment-dependencies).
- **Role assignment rules** (`roleAssignments`, optional): desired-state assignments
  described under [Role assignments](#role-assignments).
- **Connection reference overrides** (`connectionReferenceOverrides`, optional):
  per-environment metadata overrides keyed by source connection reference name,
  described under [Per-environment metadata overrides](#per-environment-metadata-overrides).
- **App settings** (`appSettings`, optional): CMR `ms.config.json` `appSettings`
  overrides merged over the exported source defaults, with `$(ENV_VAR)` placeholders
  resolved at DEPLOY.
- **Configuration files** (`configurationFiles`, optional): source and build-output
  relative paths for app configuration files whose `$(ENV_VAR)` and filtered
  placeholders are resolved per target environment at DEPLOY, described under
  [Configuration files](#configuration-files).

CMR uses the global `cloud` setting for every API and Git operation. The value must
also match the source app's `ms.config.json` cloud and the target environment's cloud.
Create the source app in the same cloud. The public cloud has been validated with a
service principal and WIF; other clouds use the endpoint mapping in
[Cloud selection](#cloud-selection). Guided setup manages `requiresDataverse` in the
[Configure Dataverse requirement step](../setup/dataverse-requirement.md) and manages
CMR app entries, role assignment rules, connection reference overrides, app settings,
configuration files and the CMR CLI and Node.js versions in the
[Copilot Managed Runtime apps step](../setup/cmr.md); choose the matching cloud with
**Select cloud**.

Each item can be a key string or a hashtable with `key`, optional
`sourceNamePattern`, optional `displayName`, `deploymentMode` and optional
`roleAssignments` rules. The source app must use a platform-managed Git repository
(`repoType = 'native'`). EXPORT lists apps in the currently connected DEV environment,
matches `sourceNamePattern` against each `displayName` (case-insensitively), requires
exactly one match, reads the app metadata from the CMR API, and clones the app into
`cmr-apps/<key>`, then removes the nested `.git` directory so the source belongs to the
application repository. The platform `appId` and `environmentId` remain in
`ms.config.json` as metadata, so different DEV environments may host different source
app IDs for the same key.

When `displayName` is omitted, the matched source app display name plus
`(ALM4Dataverse)` is used. When `displayName` contains placeholders, DEPLOY resolves
them from the target environment's platform variables or secrets before matching or
creating the target app. BUILD records the display-name template and deployment mode
in the artifact manifest, so target configuration does not need to repeat them.

BUILD stores the resolved `cloud` value in the build manifest and passes it to every
CMR operation. DEPLOY rejects an artifact whose recorded cloud differs from the current
`cloud`, so rebuild after changing it.

`deploymentMode = 'artifact'` is the default. BUILD runs `npm ci` and `ms app pack`,
then stages the configured client build output and deployment metadata. DEPLOY reuses
the target app with the resolved display name, or creates an externally provided build
app (`repoType = 'none'`) when the identity can create one. It uploads the ZIP through
the CMR API `uploadBuild` endpoint and then calls the `deploy` endpoint with the
returned commit. On the public cloud, creating an externally provided build app with a
service principal currently fails with HTTP 502 `The project service is unavailable`.
Create that target app in advance (for example with `ms app create --repo none` using
an interactive user), grant the pipeline identity Contributor access on the app, and
set `displayName` to its display name so DEPLOY reuses it. Where `displayName` resolves
differently per target environment, the same artifact can deploy to each target with
that target's resolved name; changing the configured template requires a rebuild.

`deploymentMode = 'source'` also runs the local build during BUILD, and includes a
filtered source tree in the build artifact. During DEPLOY, ALM4Dataverse creates or
reuses a target app with a platform-managed Git repository, applies target-specific
configuration and connection references, commits and pushes the source, then starts a
CMR build for that commit and waits for it to succeed before calling deploy. This mode
does not require external artifact deployment to be enabled. It does require Git push
access to the target app's managed repository. CMR performs a remote build, so
deployment takes longer and depends on the platform builder and its package-registry
access. The source artifact excludes `ms.config.json`, Git metadata, `node_modules`,
the local build output, and files whose names indicate secrets or credentials; those
unsafe filenames fail the build. Do not rely on local `.npmrc` credentials or local
environment files in a remote build.

DEPLOY creates a separate target app when needed and supported, or reuses the app with
the resolved target display name in the connected environment. Names must be unique
within the target environment. Artifact mode requires an externally provided build
target app; source mode uses a platform-managed Git-backed target app.

#### Connection references

Automated target configuration works with any connector and dataset shape supported by
CMR. The source app's `ms.config.json` exported from the development environment is the
authoritative default definition of what the app needs: connector, display name, data
sources, authentication type, datasets, table names, `allowedActions`, `appSettings`
and `iconPath`. BUILD copies that metadata into the build artifact and does not copy
the development environment's `sharedConnectionId`. DEPLOY writes the target
`ms.config.json` directly without using the CMR CLI or a client secret. This works with
WIF for all connectors.

Each app whose source metadata uses shared connections has one non-sensitive platform
variable named:

```text
CMR_CONNECTION_REF_<app-key>
```

Its value is a JSON object mapping connection reference names to target connection IDs:

```text
CMR_CONNECTION_REF_customer_contacts = {"shared-ref":"<target-connection-id>"}
```

Characters other than letters, digits and underscores in the app key are replaced with
underscores, so app key `customer-contacts` becomes `CMR_CONNECTION_REF_customer_contacts`.
GitHub actions accept the unprefixed variable or an environment-prefixed variable such
as `TEST_MAIN_CMR_CONNECTION_REF_customer_contacts`; Azure DevOps variable groups expose
the runtime name directly.

The key is the repository-owned `key` from `cmrApps`, not the source app ID or target
app ID. It is one stable logical key used by every target environment even when DEV
environments use different platform app IDs; target apps are matched by the resolved
display name in each target environment.

- Every source connection reference that had a `sharedConnectionId` in the development
  environment must have a target connection ID. If it is missing, DEPLOY fails with an
  error naming the reference.
- Supplying an ID for a reference that does not use a shared connection is also
  rejected so configuration drift is visible.
- References with no `sharedConnectionId` in the source app keep their credential-less
  SSO metadata unchanged. Source `allowedActions` and all other connection metadata
  are reused as defaults unless a configured override changes an overridable field.
- Connections must already exist and be authenticated in the target environment.
  Supply the connection ID from the target environment, not a connection-reference
  record ID. The pipeline writes the binding into the CMR app configuration; it does
  not create connections or grant permissions on them.

CMR uses its own `CMR_CONNECTION_REF_<app-key>` variables instead of the solution
`DataverseConnRef_*` or `DATAVERSE_CONNECTION_REFS` variables.

#### Per-environment metadata overrides

Use `connectionReferenceOverrides` and `appSettings` to vary CMR metadata per target
environment while keeping the exported source `ms.config.json` authoritative for
defaults. Override values may contain `$(ENV_VAR)` and filtered
`$(ENV_VAR | filter)` placeholders resolved from the target environment's platform
variables or secrets at DEPLOY. BUILD validates the override shape against the
exported source metadata and records it in the artifact manifest; changing an override
requires a rebuild. DEPLOY resolves and validates the values before creating or
updating the target app.

```powershell
cmrApps = @(
    @{
        key = 'customer-contacts'
        sourceNamePattern = '^Customer Contacts$'
        deploymentMode = 'source'
        connectionReferenceOverrides = @{
            'shared-ref' = @{
                authenticationType = '$(CMR_AUTH_TYPE)'
                allowedActions = @('$(CMR_CONNECTION_ACTION)')
                dataSets = @{
                    current = @{
                        datasetName = '$(CMR_DATASET_NAME)'
                        dataSources = @{
                            contact = @{ tableName = '$(CMR_CONTACT_TABLE)' }
                        }
                    }
                }
            }
        }
        appSettings = @{
            showHeader = '$(CMR_SHOW_HEADER)'
        }
    }
)
```

The following table defines which `ms.config.json` metadata is fixed, overridable or
unsupported. Supported overrides can change only fields that already exist in the
exported source metadata except `allowedActions`, which may add or replace the
connector-level action list. Adding or removing connection references, datasets or
data sources is not supported by overrides.

| Metadata | Behavior |
| --- | --- |
| `appId`, `environmentId`, `repoType`, `cloud`, `version`, `buildCommand`, `buildPath`, `buildEntryPoint` | Fixed. EXPORT and BUILD manage these fields; `targetDisplayName` uses the `displayName` setting. |
| `appDisplayName` | Set from `displayName` or the source app name plus `(ALM4Dataverse)` at DEPLOY. |
| `iconPath` | Fixed. Copied from the exported source metadata. |
| `connectionReferences.<name>` names and `id`, `displayName`, `dataSources` | Fixed. Overrides that change connector identity or add or remove references are rejected. |
| `connectionReferences.<name>.sharedConnectionId` | Set only by `CMR_CONNECTION_REF_<app-key>`, never by metadata overrides. |
| `connectionReferences.<name>.authenticationType` | Overridable with a non-empty string or placeholder. |
| `connectionReferences.<name>.allowedActions` | Overridable with a non-empty array of action names or placeholders. Required by CMR for shared connections. |
| `connectionReferences.<name>.dataSets.<dataset>.datasetName` | Overridable reserved control field that renames the target dataset key. Supports placeholders. |
| `connectionReferences.<name>.dataSets.<dataset>.dataSources.<table>.<field>` | Overridable for existing metadata fields such as `tableName`, `allowedActions` or connector settings. Supports placeholders. Unknown data sources or fields are rejected. |
| `appSettings` | Overridable and deep-merged over source `appSettings`. Supports placeholders; when the source setting is Boolean or numeric, the resolved string must match its type. |
| Other top-level fields or unknown override fields | Unsupported. BUILD and DEPLOY fail clearly instead of passing them through. |

#### Configuration files

`configurationFiles` declares app configuration files whose text contains
`$(ENV_VAR)` or filtered `$(ENV_VAR | filter)` placeholders that must be resolved per
target environment at DEPLOY. This keeps environment-specific values out of the
artifact and source commits.

```powershell
cmrApps = @(
    @{
        key = 'customer-contacts'
        deploymentMode = 'source'
        configurationFiles = @(
            'public/appsettings.json'
            @{ path = 'public/runtime.json'; buildPath = 'runtime.json' }
        )
    }
)
```

Each entry is either a relative path string or a hashtable with `path` (required
source-relative path used by source deployment) and optional `buildPath`
(build-output-relative path used by artifact deployment; defaults to `path`). Paths
must stay inside the CMR app project or build output and cannot point at
`ms.config.json`. In source deployment, `path` cannot be inside the app's `buildPath`
because source artifacts exclude build output. BUILD validates that each declared file
exists for the configured deployment mode and records the declarations in the artifact
manifest. DEPLOY reads
the file from the artifact, resolves placeholders from the target environment's
platform variables or secrets, and writes the resolved file into the deployment
payload before packaging or pushing. Missing variables, missing files or changes to
the declarations after BUILD fail clearly. Files are not changed by EXPORT; add or
update them in the CMR source repository so the next export keeps them.

#### Role assignments

Configure optional per-app role assignment rules in `cmrApps` using the actual platform role
names. EXPORT does not copy development environment role assignments; the rules are
the desired role assignment state for the target app. Each rule supplies a static principal
value, a list of values, or values containing `$(ENV_VAR)` placeholders:

```powershell
cmrApps = @(
    @{
        key = 'customer-contacts'
        sourceNamePattern = '^Customer Contacts$'
        displayName = 'Customer Contacts - $(ALM_ENVIRONMENT_NAME)'
        deploymentMode = 'source'
        roleAssignments = @(
            @{
                role = 'MicrosoftAppReader'
                principals = @('alice@contoso.com', '$(CONTOSO_CMR_READERS)')
            }
            @{
                role = 'MicrosoftAppContributor'
                principals = @('$(CONTOSO_CMR_ADMINS)')
            }
            @{
                role = 'RepositoryContributor'
                principals = @('$(CONTOSO_CMR_ADMINS)')
            }
        )
    }
)
```

- Each rule has `role`, an actual platform role name, and `principals`, a string or
  array of strings. App roles apply to the target app: `MicrosoftAppReader`,
  `MicrosoftAppContributor` and `MicrosoftAppTestOperator`. Repository roles apply
  to the app's platform-managed Git repository: `RepositoryContributor` and
  `RepositoryOwner`. A principal is an email address or Microsoft Entra object ID.
  Use an object ID for groups, teams, and service principals.
- `$(ENV_VAR)` placeholders use the same configuration placeholder rules as other
  settings. DEPLOY fails with an error when a referenced platform variable or secret is
  missing. An existing empty variable is valid and contributes no principals. A
  placeholder may also expand to several principals separated by commas, semicolons,
  or newlines (surrounding whitespace is ignored).
- Omit `roleAssignments` or a role rule to leave that role untouched. Rules are optional; any
  role you list is applied as desired state.
- Repository roles apply only to `deploymentMode = 'source'`; an artifact target has no
  source repository and rejects repository rules.
- Place the placeholder variables or secrets in each target environment using the
  normal platform variable and secret configuration. Do not store real principal IDs in
  committed configuration when they vary by environment.
- Each configured role is managed as desired state after deployment: missing assignments
  are added and existing assignments for that role that are not in the target list are
  removed. Other roles are untouched.
- A target app must be accessible to the pipeline identity for role management. Apps
  created by DEPLOY are owned by the pipeline identity. For a pre-created artifact
  target, grant the identity ownership or sufficient role assignment permissions.

For artifact mode, enable **AllowExternalArtifactDeployment** (the Copilot governance
setting key is `ManagedApps_AllowExternalArtifactDeploy`) on every target environment.
Creating source or target apps through the CMR API also requires the
`ManagedApps_AppCreationFromCLI` setting in that environment. In Dataverse-enabled
environments, the pipeline identity must be an application user with the **System Administrator** and **System Customizer** roles.
Guided setup assigns both roles to setup-created service principals in each configured
environment; manually selected identities need the roles assigned separately. The
identity also needs access to each CMR app it exports or deploys, such as Contributor
access on a pre-created artifact target. Power Platform API delegated OAuth scopes are
not service-principal permissions: Microsoft documents delegated scopes for
user-context applications and RBAC for service-principal access.

EXPORT, BUILD and DEPLOY call the Power Platform API with the pipeline identity. The
identity is `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and either `AZURE_CLIENT_SECRET` or
workload identity federation (WIF). This supports WIF pipelines for CMR operations.
BUILD runs the local `ms app pack` command without credentials: the CLI otherwise
treats `CI=true` as requiring service-principal credentials even for this local
operation, so ALM4Dataverse disables that implicit mode only for the pack subprocess.
EXPORT and source mode also require Git and Git Credential Manager on the runner.
See Microsoft's [CMR deployment prerequisites and permissions](https://learn.microsoft.com/microsoft-365/copilot-managed-runtime/developer/apps/deploy-managed-apps-github-actions?view=o365-worldwide)
and [Power Platform API authentication and service-principal RBAC](https://learn.microsoft.com/power-platform/admin/programmability-authentication-v2).

`cmrCliVersion` accepts `''` or `'latest'` to select the npm `latest` tag,
`'prerelease'` to select the newest published prerelease, or an exact version such as
`'1.2.0'`. BUILD resolves floating selections and records the exact version in
`scriptDependencies.lock.json`. `cmrNodeVersion` accepts a major version or an exact
release; the installed runtime must be Node.js 24.11 or newer. CMR uses its own Node
runtime so it does not change `nodeVersion` for existing Code Apps.

### Node.js for Code Apps

`nodeVersion` accepts a major version such as `'26'` or an exact release such as
`'26.0.0'`. For a major version, the installer reuses an already available compatible
Node.js version or downloads the latest stable patch from nodejs.org. Exact versions
are pinned. Downloads are checksum-verified and cached under the runner user's
`.alm4dataverse/tools/node` directory. This setup runs only when the dependency installer
is invoked with its build flag by BUILD or IMPORT and at least one `codeApps` or
`codeSites` path is configured; EXPORT and deployment-only jobs do not install Node.js.
Configured CMR apps install their separate `cmrNodeVersion` for EXPORT, BUILD, DEPLOY
and IMPORT.

### Classic Power Pages sites

`classicPowerPagesSites` lists Power Pages sites that are exchanged with the
[`pac pages`](https://learn.microsoft.com/en-us/power-platform/developer/cli/reference/pages)
download and upload commands, using the folder layout described in
[Power Pages in source control](https://learn.microsoft.com/en-us/power-pages/configure/power-platform-cli).
"Classic" here means the site's content is managed as a folder of files rather than
as a solution component or a built code site; it works with the standard (`1`) and
enhanced (`2`) data models. Sites that are already solution components, such as
enhanced data model sites you move with solutions, need no entry. Use
`codeSites` on a solution for single-page-application code sites.

Entries accept optional `dependsOn`; see
[Deployment dependencies](#deployment-dependencies).

```powershell
classicPowerPagesSites = @(
    @{
        name = 'ContosoPortal'                       # Unique label used in logs
        path = 'power-pages/contoso-portal'          # Repository-relative site folder
        websiteId = '00000000-0000-0000-0000-000000000000'  # Site in the development environment
        modelVersion = 1                              # Optional: 1 (default) or 2
        deploymentProfiles = @{                       # Optional per-environment profiles
            '*'  = 'default'
            PROD = 'prod'
        }
    }
)
```

- `name` (required): Unique, case-insensitive label.
- `path` (required): Repository-relative folder for the site. It must not contain `..`,
  be absolute, or pass through a linked folder, and two sites cannot share a folder.
- `websiteId` (required): The GUID of the site in the development environment. EXPORT
  passes it to `pac pages download`. Find it with `pac pages list`.
- `modelVersion` (optional, default `1`): `1` for the standard data model or `2` for
  the enhanced data model. It is passed to both download and upload.
- `deploymentProfiles` (optional): A hashtable of environment name to PAC deployment
  profile name. See below.

**Export.** EXPORT runs `pac pages download --overwrite` for each site after the
solutions have been exported and before configuration data and the `postExport` hook.
PAC downloads into a folder named after the site, so EXPORT downloads into a temporary
folder and copies the result into `path`. When `path` already has content, EXPORT first
downloads a copy of it, so PAC sees the previous environment manifest and can record
deletions. The deployment profile folder is not produced by PAC, so EXPORT keeps it. The
downloaded files are committed with the other exported changes.

**Build and deploy.** BUILD copies each site folder into the artifact, including
`deployment-profiles` and `.portalconfig/manifest.yml`, but without the per-environment
`.portalconfig/*-manifest.yml` file. GitHub BUILD keeps the deletion manifest and PAC's language
metadata in both its workflow artifact and release archive without including other hidden files. DEPLOY runs
`pac pages upload` against the target environment
after solutions are imported and published, and before configuration data and the
`postDeploy` hook. Deployment does not pass `--forceUploadAll`: without an environment
manifest PAC already uploads everything. PAC uploads records in concurrent batches
internally; ALM4Dataverse still uploads configured sites one at a time because uploads
share the target environment and PAC profile. Deployment phase timings record each
classic and code site upload separately.

**Per-environment values.** PAC [deployment profiles](https://learn.microsoft.com/en-us/power-pages/configure/power-platform-cli)
are files named `<site folder>/deployment-profiles/<name>.deployment.yml` that override
column values for chosen records. Profiles can read runner environment variables with
`${OS.VARIABLE_NAME}`, so secrets and URLs stay in the environment's variable group or
secrets rather than in the repository. DEPLOY selects the profile in this order:

1. the `deploymentProfiles` key that equals the deployment environment name
   (case-insensitive; this is the environment name from the `branches` configuration,
   passed to the deploy step as `ALM_ENVIRONMENT_NAME`);
2. the `'*'` key;
3. a profile named after the lower-cased environment name, when its file exists;
4. otherwise no profile is passed and PAC uses `default`.

A mapped profile whose file is missing fails BUILD and DEPLOY before the environment is
changed (DEPLOY checks it before settings, hooks, infrastructure and imports), so a site is never uploaded with values meant for another environment.

**Deletions.** PAC tracks removed content with two manifest files in the `.portalconfig`
folder of the site folder:

- `.portalconfig/manifest.yml` records the records and files deleted in the development
  environment. Commit it. It applies to every upload, so each environment removes the
  same content.
- `.portalconfig/<environment-host>-manifest.yml` records what PAC last downloaded from or
  uploaded to that environment. Microsoft suggests keeping it out of source control. ALM4Dataverse
  EXPORT runs in a fresh checkout, so it needs the development environment's file from
  the previous export to detect what you deleted since. Commit that one file, and do not
  add `*-manifest.yml` to `.gitignore`. BUILD never copies the per-environment manifest
  into the artifact, so every deployment is a complete upload plus the deletions listed in
  `.portalconfig/manifest.yml`.

To delete content: run EXPORT first so the repository is current, delete the content in
the development environment, then run EXPORT again so `.portalconfig/manifest.yml` records the
deletion. The next BUILD and DEPLOY remove it from the other environments.

> [!NOTE]
> Deployment uses the PAC profile established by the connection step and the `--environment`
> URL of the target. The identity needs permission to write website content in the
> target environment.

### Power Pages code sites

A solution's `codeSites` entry lists one or more repository-relative single-page-application
projects to build and upload with `pac pages upload-code-site`. Each project needs
`package.json`, `package-lock.json` (or `npm-shrinkwrap.json`) and `powerpages.config.json`
with `siteName` and `compiledPath`. BUILD and IMPORT run `npm ci` and `npm run build`,
then copy only `powerpages.config.json` and the `compiledPath` output into the artifact
after the same secret-file name checks as code apps. DEPLOY uploads the compiled site after
the solutions are published. Code sites support no deployment profiles, so keep
environment-specific values out of the compiled bundle and read them at run time. Code sites
need PAC CLI 1.44 or later, and the repository's pinned PAC version already satisfies it.
Do not also list the project in `assets`. A `codeSites` entry can be a path string or a
hashtable with `path` and optional `dependsOn`; see
[Deployment dependencies](#deployment-dependencies).

The first upload creates an inactive site in the target environment. Activate it before
the next upload to that environment: PAC updates the active site by name, but repeated
uploads before activation can create additional inactive sites. This also applies when
BUILD validation uploads to the same environment as DEPLOY. See Microsoft's
[activation instructions](https://learn.microsoft.com/en-us/power-pages/configure/create-code-sites#activate-and-test-your-site).

### Export Processing

```powershell
export = @{
    parallel = $true
    maxParallel = 2
    maxConcurrentOperations = 4
}
```

| Setting | Type | Default | Behavior |
| --- | --- | --- | --- |
| `export.parallel` | Boolean | `$true` | Export managed and unmanaged packages concurrently; `$false` retains sequential export. |
| `export.maxParallel` | Integer, `1` to `8` | `2` | Maximum simultaneous package exports, including both packages of the same solution. |
| `export.maxConcurrentOperations` | Integer, `1` to `8` | `4` | Shared limit for package exports and environment version updates. Per-solution parallel hooks can use their provided `OperationBudget` to share this limit. |

The guided setup **Advanced** step edits these values and explains their effect on
throughput and environment load; see
[configure build, export and deployment tuning](../setup/build-export-tuning.md).

Missing, null, or empty optional settings use the defaults; an explicit `$false`
is preserved. Invalid types or out-of-range limits fail with a configuration error.
Unpacking, change detection, and version updates run in configured solution order.
Pre-export and post-export hooks keep their existing order and context.
When mappings are configured, EXPORT generates the mapping XML from the same
entries and uses it to unpack both packages and compare managed solution
packages. `buildCommand` is BUILD-only and is not run during EXPORT. If an
existing solution is being compared, mapped source paths must already exist so
the previous package can be reconstructed; the first export has no previous
package to compare.

See [Export Logs](../usage/exporting-changes.md#export-logs) for progress messages,
per-solution summaries and retained diagnostics.

### Build Processing

```powershell
build = @{
    parallel = $true
    maxParallel = 2
    versionCollisionGuard = $true
}
```

| Setting | Type | Default | Behavior |
| --- | --- | --- | --- |
| `build.parallel` | Boolean | `$true` | Run eligible code app/site builds, build commands and solution packs in parallel within their respective stages; `$false` runs each stage sequentially. |
| `build.maxParallel` | Integer, `1` to `8` | `2` | Maximum concurrent code project builds, build commands or solution packs within each stage. |
| `build.versionCollisionGuard` | Boolean | `$true` | Rejects different solution package content sharing the same solution version. Set to `$false` to disable the check. |

The guided setup **Advanced** step edits these values, including the collision guard; see
[configure build, export and deployment tuning](../setup/build-export-tuning.md).

Missing, null, or empty optional settings use the defaults; an explicit `$false`
is preserved. Invalid types or out-of-range limits fail with a configuration error.
The version collision guard prevents solutions that share the same version number
but contain different content. Disabling it permits that risk.

`mappings` is an ordered array of entries. Each entry directly represents one
SolutionPackager directive and may include a `buildCommand` to produce its
source before packing. This example builds a plugin DLL, maps a web-resource
folder, and maps matching files from another folder:

```powershell
solutions = @(
    @{
        name = 'ContosoCore'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Contoso.Plugin/bin/Release/Contoso.Plugin.dll'
                destination = 'PluginAssemblies\Contoso.Plugin.dll'
                buildCommand = @{
                    name = 'Build plugin'
                    executable = 'dotnet'
                    arguments = @('build', 'plugins/Contoso.Plugin/Contoso.Plugin.csproj', '--configuration', 'Release')
                    workingDirectory = '.'
                }
            }
            @{
                type = 'Folder'
                source = 'webresources'
                destination = 'WebResources'
            }
            @{
                type = 'FileToPath'
                source = 'other-resources'
                destination = 'Other\*.json'
            }
        )
    }
)
```

Each entry has these properties:

- `type` (required): `Folder`, `FileToFile`, or `FileToPath`, matching the
  SolutionPackager directive.
- `source` (required): Path to the source file or folder. Relative paths are
  resolved from the repository root; absolute paths and `%variable%`
  environment-variable references are also supported. The guided source picker can
  browse repository paths or accept an absolute path or `%VARIABLE%` reference that
  only exists in the build environment.
- `destination` (required): Path or pattern in the solution package. Relative
  paths are resolved from that solution's folder; absolute paths and
  `%variable%` references are also supported.
- `buildCommand` (optional): Command to run before packing this mapping's
  source during BUILD. EXPORT does not run build commands. It uses `executable`,
  an `arguments` array, optional `workingDirectory`, optional `parallel`
  (default `$true`), and an optional `name` used in build logs. Guided setup edits
  all five fields and preserves any other keys in the existing command.

Source paths are checked after build commands run. The mapping array's order is
preserved in the generated mapping XML and therefore determines precedence
when rules overlap.

The directives follow the [official SolutionPackager mapping specification](https://learn.microsoft.com/en-us/power-platform/alm/solution-packager-tool):

- `Folder` maps folder hierarchies and does not support wildcards or file names.
- `FileToFile` requires a filename in both `map` and `to`; filename wildcards
  are not supported, although the folder wildcard `\**` is.
- `FileToPath` requires a filename or filename pattern in `map` (for example,
  `*.ext` or `*.*`); `to` must be a folder path without a filename.
- Earlier directives take precedence. A matched file must exist in at least
  one alternative location or SolutionPackager reports an error.

ALM4Dataverse generates the XML mapping file from `mappings` in a temporary
location for packing and unpacking and removes it afterward; users do not
maintain a separate mapping file. The former `mappingFile` and solution-level
`buildCommands` settings are not accepted. BUILD and export package comparison
require a version of `Rnwood.Dataverse.Data.PowerShell` that supports mapping-aware
packaging and unpacking; the pipeline fails early with an instruction to update the
module dependency if that support is unavailable. The mapping-aware unpack operations
retain automatic `.msapp` folder preprocessing.

Build commands use an executable and an argument array (not a shell command
string); each argument is passed as a distinct process argument.
`workingDirectory` is optional and defaults to the repository root; relative
working directories are resolved from that root. Commands are grouped by
consecutive `parallel` values in mapping order. Parallel commands run
concurrently, limited by `build.maxParallel`; set an individual command's
`parallel = $false` to run it sequentially. Groups execute in order, and all
commands finish before solution packing begins. When `build.parallel = $false`,
all commands run sequentially in solution and mapping order.

Configured `codeApps` and `codeSites` projects are validated before any npm work and
then built with `npm ci` and `npm run build` using the same `build.parallel` and
`build.maxParallel` settings. Independent code app and code site projects run
concurrently, with output and per-project log groups replayed in configuration order
and queued work stopped after the first failure. Projects that share a project or
output path, or that declare an npm dependency or workspace relationship with
another configured project, stay sequential so they cannot race on shared files.
Each code project's timing entry records its npm install and build durations
separately.

After packing and solution checks, BUILD fingerprints the resulting managed and
unmanaged package contents. A previously claimed version is accepted only when
the package fingerprint matches, so generated mapped output is covered even when
it is ignored or otherwise invisible to EXPORT's Git-based source-change check.
IMPORT skips the claim for its temporary unmanaged package because it deploys that
package directly rather than publishing a release artifact.
On a mismatch, increment the solution version and rebuild. EXPORT does not run
mapping `buildCommand` entries, so make sure version changes for generated
solution content are made in source or are otherwise visible to EXPORT.

### Package Deployer preview

> [!WARNING]
> Package Deployer integration is a **PREVIEW** feature. Some ALM4Dataverse features or
> deployment scenarios may not work with it or may behave differently. Test the workflows,
> hooks, settings and target data you depend on in a non-production environment before
> enabling it for production deployments.

`usePackageDeployer` is a top-level Boolean that opts into the Package Deployer preview.
It defaults to `$false`. Set it in the application repository's root `alm-config.psd1`
or under **Advanced > Build concurrency, workarounds and version collision guard** in
guided setup:

```powershell
@{
    usePackageDeployer = $true
}
```

When enabled, BUILD saves the locked PowerShell modules beside `alm-config.psd1` and
ensures `ALM4Dataverse.PackageDeployer.pdpkg.zip` exists in the artifact staging
directory:

- If the package zip exists, it is reused and updated with the current artifact files.
- If it is missing, it is generated with `dotnet publish` from
  `ALM4Dataverse.PackageDeployer/ALM4Dataverse.PackageDeployer.csproj` in the shared
  repository. A missing project fails BUILD with a clear error.
- The package includes the shared PowerShell runtime, `alm-config.psd1`,
  `scriptDependencies.lock.json`, solutions, configuration data, assets, modules,
  code apps/sites, site and workspace folders, Playwright projects, and configured
  deployment hooks at their artifact paths under `PkgAssets`. Bundled PowerShell module
  assemblies are preserved as `.dll.bin` inside the package and restored before the
  deployment scripts run with PowerShell 7 (`pwsh.exe`).
- Package Deployer's native solution-import decisions are skipped when they would
  otherwise run; the packaged deployment script performs imports using the configured
  solution order. Existing Package Deployer skip decisions are preserved.
- BUILD requires at least one solution entry so it can package a managed solution.
  A repository with no solutions cannot complete the preview package build.

When enabled, DEPLOY uses `pac package deploy` with the generated package for the
standard managed deployment path. The package runs `installdependencies.ps1` once, then
the packaged `deploy.ps1` performs the normal script-based deployment inside the package,
so settings, hooks, data, assets, code apps, Power Pages, security assignments, CMR,
SharePoint PnP, Fabric, assurance and verification behavior stay consistent. Deployment
outputs written inside the package (deployment receipts, Playwright reports and results)
are copied back to the outer artifact directory when it is available.

- Package Deployer BUILD and DEPLOY require a Windows runner: the package project
  targets .NET Framework 4.7.2, and PAC's `package deploy` command requires the Windows
  MSI launcher. BUILD templates install the .NET SDK; deployment requires PowerShell 7
  (`pwsh.exe`) on `PATH`. On Linux or macOS, BUILD and managed DEPLOY stop with a clear
  Windows requirement before packing or changing the environment. IMPORT never uses
  Package Deployer and keeps the script-based deployment path.
- Guided setup and BUILD report runner settings that are not Windows or that cannot be
  confirmed as Windows as [ALM-118](../config/warnings/alm-118-package-deployer-runner.md).
  They report unmanaged fallback, a missing solution, the unsupported `'prerelease'`
  PAC selector and BUILD/DEPLOY job containers as
  [ALM-119](../config/warnings/alm-119-package-deployer-limitation.md). Resolve the
  warnings or suppress an accepted one in `warningSuppressions`.
- On Windows with `usePackageDeployer = $true`, `installdependencies.ps1` uses the
  official Power Platform CLI MSI launcher and its `pac install` command instead of the
  .NET tool package, because `pac package deploy` is unavailable in the .NET tool build.
  Pin a version accepted by the Windows launcher, or use `''` for the latest stable
  version; `'prerelease'` is not supported by the Windows MSI path. Repositories without
  Package Deployer keep the .NET tool path on Windows.
- `setup-github.ps1` generates GitHub BUILD and DEPLOY jobs on `windows-latest` when
  `usePackageDeployer` is enabled and no explicit runner override is configured. Rerun
  setup after enabling the setting to regenerate existing workflows and pipelines.
  Manually maintained GitHub workflows and Azure DevOps pipelines must use Windows agents
  for both stages. IMPORT does not use Package Deployer, so its runner is unaffected.
- Package Deployer deployment applies to `DEPLOY` and BUILD validation operations.
  `UseUnmanagedSolutions` (IMPORT) and any solution that sets `deployUnmanaged = $true`
  use the script-based deployment path; IMPORT also skips Package Deployer package
  generation even when `usePackageDeployer` is enabled. Inside the Package Deployer
  package itself, script-based deployment steps run without recursively invoking package
  deploy. A configured `deployUnmanaged = $true` solution emits ALM-119 in guided setup
  and BUILD.
- Job containers are not validated for the Windows .NET Framework, PowerShell 7 and PAC
  MSI requirements, and GitHub-hosted Windows runners do not support container jobs.
  Remove `container.image` from BUILD and DEPLOY runners or validate a self-hosted
  container; setup and BUILD emit ALM-119 when one is configured.
- `requiresDataverse = $false` is rejected as a validation error when
  `usePackageDeployer` is enabled. BUILD needs at least one solution entry so it can
  package a managed solution.
- Build artifacts retain their solution archives, assets and code apps for IMPORT and
  per-solution unmanaged fallbacks.
- Environment Analysis compares packaged files but marks Package Deployer lifecycle
  callbacks, native skip decisions and package deployment side effects **not assessed**
  in **Other configured items**.

BUILD writes `Deploy-Package.ps1`, `deployment-context.example.json` and `DEPLOY.md`
beside the package for customer or external-recipient deployments, listing the exact
connection references and environment variables found in the packaged solutions and
configured features. The recipient wrapper uses `DefaultAzureCredential` for the Azure
identity (for example an Azure CLI sign-in, environment credentials or managed identity)
and shows the detected Azure login. In interactive sessions it falls back to the Azure
CLI `az login` prompt when no non-interactive credential is available; CI and
`-NonInteractive` runs use only non-interactive credential types and fail clearly when
none are available. It creates a temporary PAC profile for the target environment, runs
`pac package deploy`, and restores the original PAC auth and token state afterwards. See
[deploying a package as a customer or external recipient](../usage/deploying.md#deploy-a-package-as-a-customer-or-external-recipient)
and the advanced
[standard PAC command reference](../usage/deploying.md#advanced-deploy-a-downloaded-package-with-the-standard-pac-command).

Default: `$false`.

### Security assignments

`securityAssignments` applies environment-specific Dataverse security after configured
data and the `postDeploy` hook, and before post-deployment organization and Power Platform
settings. It never creates users, teams, roles, or profiles. Those must already exist in
the target.

```powershell
securityAssignments = @{
    maxParallel = 2
    excludeEnvironments = @('BUILD-*', 'DEV-*')
    securityRoles = @(
        @{
            mode             = 'Add'
            roleBusinessUnit = 'Contoso'
            roles            = @('Contoso App User')
            principal        = @{ type = 'Team'; name = 'Contoso App Team' }
        }
        @{
            mode             = 'Replace'
            roleBusinessUnit = 'Contoso'
            roles            = @('Contoso App User', 'Contoso Reader', 'Basic User')
            principal        = @{ type = 'User'; name = 'maker@contoso.com' }
        }
    )
    columnSecurityProfiles = @(
        @{
            name      = 'Contoso Field Security'
            principal = @{ type = 'Team'; name = 'Contoso App Team' }
        }
    )
    teamMemberships = @(
        @{
            team      = @{ name = 'Contoso App Team'; businessUnit = 'Contoso' }
            principal = @{ type = 'User'; name = 'maker@contoso.com' }
        }
    )
}
```

| Setting | Type | Meaning |
| --- | --- | --- |
| `maxParallel` | Integer 1 to 8 | Maximum principals changed at once. Default `1`. Rules for one principal always run sequentially. |
| `excludeEnvironments` | Array of wildcard strings | Case-insensitive `-like` patterns matched against `ALM_ENVIRONMENT_NAME`. Matching environments skip assignment planning and writes. Default `@()`. |
| `securityRoles` | Array of rule hashtables | Role rules. Each rule targets exactly one principal. |
| `securityRoles[].mode` | `Add`, `Replace`, or `Remove` | `Add` grants; `Remove` removes listed direct roles; `Replace` makes the listed roles the only direct roles in `roleBusinessUnit`. Default `Add`. |
| `securityRoles[].roleBusinessUnit` | String | The business unit whose role copy is managed. Required for `Replace` and `Remove` with a user principal. Optional for `Add` (root unit) and for team principals (the team's unit). |
| `securityRoles[].roles` | Array of role names | Non-empty. Names resolve in the selected business unit. |
| `securityRoles[].principal` | Principal object | The user or team to change. |
| `columnSecurityProfiles` | Array of rule hashtables | Additive column security profile assignments. |
| `columnSecurityProfiles[].name` | String | Profile name, resolved in each target. |
| `columnSecurityProfiles[].principal` | Principal object | The user or team to change. |
| `teamMemberships` | Array of rule hashtables | Additive owner-team membership rules. |
| `teamMemberships[].team` | String or hashtable | Owner team name, optionally with `businessUnit`. |
| `teamMemberships[].principal` | Principal object | One user. `type` must be `User`. |

The configuration shape is validated before exclusions are evaluated, so a malformed
rule fails in every environment, including an excluded one.

A principal is exactly one user or team:

```powershell
principal = @{ type = 'User'; name = 'maker@contoso.com' }
principal = @{ type = 'Team'; name = 'Contoso App Team' }
principal = @{ type = 'Team'; name = 'Contoso'; businessUnit = 'Contoso'; systemManaged = $true }
```

- A team name must identify one team. Use `businessUnit` when names repeat.
- A system-managed/default team requires `systemManaged = $true`. A plain name that
  resolves to a default team fails rather than granting broad access by accident.
- Access teams cannot receive roles or profiles. Owner-team membership allows only a
  regular owner team; default, access, and Microsoft Entra group teams are rejected.

`Add`, `Replace`, and `Remove` run in listed order for one principal. The last rule that
mentions a role in the same business unit decides its final state. `Replace` is scoped to
one business unit: it leaves roles from other business units and roles inherited through
team membership untouched.

`Replace` removes `Basic User` unless it is listed in `roles`. Include it when it should
stay. A warning is logged when a rule removes an auto-assigned role.

`excludeEnvironments` is how a shared BUILD validation environment or developer
environment is skipped. If exclusions are configured and `ALM_ENVIRONMENT_NAME` is
missing, deployment fails instead of guessing. Set the pattern to `*` only to disable
assignments everywhere. When no exclusions are configured, the environment name is
optional and a direct deployment runs without it.

Assignments run in DEPLOY, IMPORT, and BUILD validation when the target is not excluded.
The deployment identity needs permission to assign roles, column security profiles, and
owner-team membership. Setup's application user normally has System Administrator, but
manually selected identities need the roles assigned separately.

Teams created by `data` are visible to these rules because data runs first. Do not manage
the same team membership in both `data` and `securityAssignments`. See
[Security assignments](../usage/security-assignments.md) for the operating guide and
[Configure security assignments in guided setup](../setup/security-assignments.md).

### Workarounds

```powershell
workarounds = @{
    agentFileAttachmentPaths = $true
}
```

| Setting | Type | Default | Behavior |
| --- | --- | --- | --- |
| `workarounds.agentFileAttachmentPaths` | Boolean | `$true` | Repairs agent file attachment names decoded by PAC CLI during EXPORT, BUILD and deployment. |

PAC CLI currently URL-decodes botcomponent file attachment names when it unpacks a
solution zip. For example, `references%2FREFERENCE-doc.md` becomes a `references`
folder and a name with spaces, a comma or a hash such as
`Orders%2C%20Subscriptions%20%231.md` becomes `Orders, Subscriptions #1.md`. Packing
that source again produces a path Dataverse cannot resolve during solution import, and
some names (including hashes) can even stop PAC CLI packing. With this workaround
enabled, EXPORT restores the encoded file name in the unpacked solution source, BUILD
repairs legacy decoded source before packing and restores the encoded entry name in both
packed solution packages before checks and fingerprinting, and DEPLOY repairs any
remaining package before import. The helpers read the expected name from the component's
`botcomponent.xml`, so encoded path separators, spaces, commas, hashes and other escaped
characters are restored exactly. Set it to `$false` only when the upstream
[PAC CLI issues](https://github.com/microsoft/powerplatform-build-tools/issues/1528)
and [filename decoding issue](https://github.com/microsoft/powerplatform-build-tools/issues/1253)
are fixed or your solutions do not contain agent file attachments. The guided setup
**Advanced** step can edit this value; see
[configure build, export and deployment tuning](../setup/build-export-tuning.md).
From the command line, use `alm4d workaround show` or
`alm4d workaround set --agent-file-attachment-paths on|off`; see
[workaround commands](../cli/workaround.md).

### Configuration Data

Use `data` to version small, intentional sets of configuration or reference records
with your solutions. Each entry is a table logical name string or a hashtable.
EXPORT writes each entry to a folder of JSON files, BUILD packages those folders, and
DEPLOY, IMPORT and BUILD validation create or update them after solutions are imported.
The underlying Dataverse cmdlets provide commands for reading and writing the folder
format, so folders remain compatible with existing hook scripts.

For organization-table, OrgDbOrgSettings and Power Platform environment-management
settings, use the [setting maps](#organization-and-power-platform-settings) instead.

Guided setup can also convert an existing Configuration Migration Tool schema XML file
into `data` entries without touching record files. See
[Convert from a CMT schema](../usage/versioning-configuration-data.md#convert-from-a-cmt-schema).

Guided setup edits the common `data` fields and provides a typed **Advanced query,
matching and deletion fields** submenu for filters, ordering, matching, lookup, write
behavior, deletion state and cmdlet parameter overrides. The per-entry **Advanced
editing** option remains available for the complete PowerShell expression, including
FetchXML.

For a task-focused guide, including migration from hooks, see
[Version configuration data](../usage/versioning-configuration-data.md).

> [!CAUTION]
> This is not an environment backup or a general-purpose production data migration
> service. Exported records become repository content. Choose tables and columns
> explicitly, review privacy requirements, and never export passwords, tokens, or
> customer data unintentionally.

```powershell
@{
    data = @(
        # Minimal entry: every non-system column, folder 'data/contoso_category',
        # files named by primary Id, and deletion tracking enabled.
        @{ tableName = 'contoso_category' }

        @{
            tableName       = 'contoso_setting'
            path            = 'data/settings'
            columns         = @('contoso_name', 'contoso_value', 'contoso_categoryid')
            filterValues    = @(@{ 'contoso_name:Like' = 'App.%' })
            activeOnly      = $true
            idProperties    = @('contoso_name')
            matchOn         = @('contoso_name')
            noUpdateColumns = @('contoso_value')
        }
    )
}
```

Each entry is a table logical name string or a hashtable. Entries deploy in the listed
order, which must be dependency order: create or update referenced tables before the tables that
look them up. Deletion markers are processed in reverse order.

| Property | Phase | Behavior |
| --- | --- | --- |
| `name` | Both | Dependency identifier for this job. Defaults to `tableName`. Must be unique across entries; set it when multiple entries use the same table. |
| `dependsOn` | Both | Names of other entries or [deployment dependency](#deployment-dependencies) references this job waits for. When omitted, the job waits for every entry listed before it, preserving fully serial execution. `@()` makes the job independent. Deployment-only references such as `phase:` and `hook:` affect DEPLOY only; EXPORT waits only for data entries. |
| `tableName` | Both | Table logical name. Required unless `fetchXml` supplies a single entity. |
| `path` | Both | Folder relative to the repository or artifact root. Defaults to `data/<tableName>`. Must be unique and must not contain `..` segments. |
| `columns`, `excludeColumns` | Export | Columns to export or exclude. Defaults to all non-system columns. Do not set both. |
| `filterValues`, `excludeFilterValues`, `excludeFilterOr`, `activeOnly` | Export | Passed to `Get-DataverseRecord`. Filters accept the cmdlet's `field:Operator` syntax and grouped `and`/`or`/`not` hashtables. |
| `orderBy`, `top` | Export | Passed to `Get-DataverseRecord`. |
| `fetchXml` | Export | Complete FetchXML query; see [FetchXML](#fetchxml). Cannot be combined with the simple query properties above. |
| `idProperties` | Export | Column or columns used to name JSON files. Defaults to `@('Id')`. Use a natural key when IDs differ between environments, for example `@('contoso_name')` or `@('firstname', 'lastname')`. These columns must be exported: include them in `columns` or keep them out of `excludeColumns`. |
| `matchOn` | Deploy | Identifies existing target records. A flat list (`@('contoso_name')`) is one match set; nested lists (`@(@('emailaddress1'), @('firstname', 'lastname'))`) are fallbacks tried in order. Defaults to `Id`, or to the configured `idProperties` when `idProperties` is not `Id`. The columns must be exported. |
| `lookupColumns`, `ignoreProperties`, `noUpdateColumns` | Deploy | Passed to `Set-DataverseRecord`. Use `ignoreProperties` to break circular lookup assignments, then set them in a later entry. |
| `noCreate`, `noUpdate`, `createOnly`, `upsert` | Deploy | Passed to `Set-DataverseRecord`. `upsert` requires a single `matchOn` set that is an alternate key. |
| `onDelete` | Both | `'delete'` (default), `'deactivate'`, `'none'`, or a scriptblock. See [Removed records](#removed-records). |
| `deleteState` | Deploy | State/status applied by `onDelete = 'deactivate'`; defaults to `@{ statecode = 1 }`. |
| `exportParameters`, `deployParameters`, `deleteParameters` | Both | Extra cmdlet parameters; see [Advanced cmdlet parameters](#advanced-cmdlet-parameters). |

EXPORT runs the entries after all solutions are exported, unpacked and versioned, and
before the `postExport` hook. BUILD validates the entries and copies every existing
folder into the artifact even when it is not listed in `assets`; a folder that does not
exist yet is skipped, so you can commit the configuration before the first export.
DEPLOY, IMPORT and BUILD validation create or update the entries after customizations are
published, then process deletion markers, and finally run the `postDeploy` hook. A
missing folder is skipped at deployment, so an older artifact still deploys.

> [!WARNING]
> **PREVIEW:** Environment Analysis is a preview feature. Results could be incomplete
> or incorrect. Verify
> important findings in the target environment; see the
> [deployment guide](../usage/deploying.md#review-the-environment-analysis-report).

Read-only environment analysis compares proposed JSON records with the target using
the configured `matchOn` rules and reports exact create, update, delete and deactivate
operations by record identity. It shows identity keys and changed column names, but
not other record values, and honors `noCreate`, `noUpdate`, `createOnly`,
`ignoreProperties` and `noUpdateColumns`.
Ambiguous matches, lookup resolution, file-column attachments, custom cmdlet parameters
and scriptblocks are listed as unassessed; analysis never executes deletion scripts or
writes records.

#### Dependencies And Parallel Jobs

The scheduler applies the same dependency graph to export, upsert and deletion phases
for data-entry dependencies. Deployment-only references such as `phase:`, `hook:` or
item IDs do not schedule EXPORT jobs; EXPORT waits only for configured data entries:

- Without `dependsOn`, an entry waits for every entry listed before it. This is the
  historical serial order and needs no connection cloning.
- With `dependsOn`, an entry waits only for the named jobs (or `data:<name>`
  references). Independent entries can run concurrently up to `dataJobs.maxParallel`
  (1 to 8; default 2). `maxParallel = 1` forces sequential execution. Guided setup edits
  this value under the data step's **Advanced settings** subitem and preserves other
  `dataJobs` keys; `alm4d data parallel set --max-parallel <1-8>` does the same from the
  CLI.
- Deletion inverts the graph: an entry is processed only after every entry that depends
  on it. The default chain therefore deletes in reverse listed order.
- Entries with a custom `onDelete` scriptblock disable parallel execution for the
  deletion phase so the scriptblock can use the shared setup context.
- `name` defaults to `tableName`; duplicate names must be resolved with explicit `name`
  values. Dependency names are case-insensitive, and cycles fail before any work starts.

```powershell
@{
    data = @(
        @{ name = 'categories'; tableName = 'contoso_category'; dependsOn = @() }
        @{ name = 'products'; tableName = 'contoso_product'; dependsOn = @() }
        @{ tableName = 'contoso_setting'; dependsOn = @('categories', 'products') }
    )
}
```

`contoso_category` and `contoso_product` can export/upsert concurrently;
`contoso_setting` runs after both. Deletion removes `contoso_setting` first, then the
two independent tables. Parallel jobs use cloned Dataverse connections and require the
`Rnwood.Dataverse.Data.PowerShell` module to support cloning.

A `files` subfolder produced for file columns is uploaded
automatically during deployment through file-column upload support. Keep credentials and
environment-specific values out of every configured folder.

#### FetchXML

Use `fetchXml` when you need linked entities, complex filter groups, or sorting that the
simple query properties cannot express. Advanced Find and FetchXML Builder both produce
compatible queries.

```powershell
@{
    data = @(
        @{
            path     = 'data/contoso-queues'
            fetchXml = @'
<fetch>
  <entity name="queue">
    <attribute name="queueid" />
    <attribute name="name" />
    <attribute name="description" />
    <filter type="and">
      <condition attribute="statecode" operator="eq" value="0" />
      <condition attribute="name" operator="like" value="Contoso%" />
    </filter>
    <order attribute="name" />
  </entity>
</fetch>
'@
        }
    )
}
```

- The `<entity>`, `<attribute>`, `<filter>`, `<link-entity>` and `<order>` elements define
  the exported data. Request every column you reference in `idProperties`, `matchOn` or
  `noUpdateColumns`.
- `tableName` is inferred from the single top-level `<entity name="...">`. Set it as well
  only if you want EXPORT to verify the value; a mismatch fails.
- Exactly one top-level `<entity>` is supported. Use separate entries for different
  tables.
- Do not combine `fetchXml` with `columns`, `excludeColumns`, `filterValues`,
  `excludeFilterValues`, `excludeFilterOr`, `activeOnly`, `orderBy` or `top`. EXPORT
  rejects the combination rather than silently ignoring those properties.
- Deployment does not parse the FetchXML again. It reads the exported JSON folders and
  uses the same `matchOn`, `idProperties` and deletion rules as simple entries.

#### Removed records

When a record that was previously exported is no longer returned by the source query, it
is written to the entry's `deletions` subfolder unless `onDelete = 'none'`. Deployment
processes deletion markers in reverse entry order:

| `onDelete` | Behavior |
| --- | --- |
| `'delete'` (default) | `Remove-DataverseRecord -IfExists` deletes matching target records. |
| `'deactivate'` | `Set-DataverseRecord -NoCreate` applies `deleteState` to matching target records. |
| `'none'` | No deletion markers are written or processed. |
| Scriptblock | Receives `($Records, $Entry, $Context)` and performs custom work. `$Records` is the deletion record array and `$Context` is the deployment hook context. |

Deletes may need the reverse of the upsert dependency order, which is why they run from
the last entry to the first. Test deletion markers, repeated runs, and deactivation
state/status combinations in a non-production environment before enabling them in
production. Replayable operations such as `-IfExists` keep later releases safe.

#### Advanced cmdlet parameters

`exportParameters`, `deployParameters` and `deleteParameters` pass additional parameters
to the underlying Dataverse data operations. Values can be scriptblocks that receive the
operation context and emit exactly one value. The context contains `HookType`,
`BaseDirectory`, `Config`, and the matching hook context: export scriptblocks receive
`SourceDirectory`, `ArtifactStagingDirectory`, `TempDirectory` and `EnvironmentName`;
deployment scriptblocks receive `ArtifactsPath` and `UseUnmanagedSolutions`.

```powershell
@{
    tableName        = 'team'
    idProperties     = @('name')
    ignoreProperties = @('administratorid')
    exportParameters = @{
        Links = { param($Context) Get-ContosoTeamLink -Environment $Context.EnvironmentName }
    }
    deployParameters = @{
        BypassBusinessLogicExecution = @('CustomSync', 'CustomAsync')
        Retries                      = 3
    }
}
```

`TableName`, `Connection` and `FetchXml` are reserved in `exportParameters`;
`TableName`, `Connection`, `InputObject` and `Id` are reserved in `deployParameters`;
and `TableName`, `Connection`, `InputObject`, `Id` and `IfExists` are reserved in
`deleteParameters`. The pipeline supplies those values. Scriptblocks are trusted
PowerShell, not a security boundary.

For an end-to-end guide, see
[Version configuration data](../usage/versioning-configuration-data.md). For custom data
moves that configuration data cannot express, see
[Writing hooks](../usage/writing-hooks.md) and
[Advanced data import and export with hooks](example-hooks/data-import-export.md).

### Assets

Extra folders or files to include in build artifacts. Without Terraform modules,
assets are copied verbatim. With Terraform modules configured, BUILD excludes
Terraform state files and `.terraform` directories from assets and automatically
packaged `data` folders. Assets inside a Terraform module path also omit `.git`, `.aws`
and `.azure` directories and files that look like Terraform variables or saved plans
(`*.tfvars`, `*.tfvars.json`, `tfplan`, `*.tfplan`), environment files (`.env`,
`.env.*`, `.npmrc`, `.terraformrc`, `terraform.rc`), credentials or service-account
files (`credentials*`, `serviceaccount.json`, names containing `privatekey`,
`clientsecret` or their separator variants), key and certificate extensions (`.pem`,
`.key`, `.pfx`, `.p12`, `.p8`, `.jks`, `.crt`, `.cer`, `.der`, `.cert`) and SSH private
keys (`id_rsa`, `id_ecdsa`, `id_ed25519` with an optional suffix). State files match
names containing `tfstate` such as `terraform.tfstate` and backups. Other asset contents
are copied as-is. This filename filtering is not secret-content detection; never place
secrets in assets.

```powershell
assets = @(
    'config',
    'documentation'
)
```

Paths are relative to the repository root and retain that layout inside the artifact.
Every listed path must exist or the build fails. Folders configured in
[`data`](#configuration-data) are packaged automatically and do not need an `assets`
entry; listing a parent folder such as `data` still works and is not copied twice.

> [!IMPORTANT]
> Include every application-owned deployment hook and its supporting files in `assets`.
> Listing a hook does not automatically package its script. Do not include credentials
> or environment-specific secrets in assets. Also exclude Terraform variable
> files and saved plans. When Terraform modules are configured, BUILD omits files whose
> names contain `tfstate` and `.terraform` directories, even if explicitly
> listed as assets or found in automatically packaged data folders. Without
> Terraform modules, assets and data folders are not filtered. This filename filtering is
> not secret-content detection; keep sensitive files out of all packaged paths.

Guided setup can edit assets and hooks with the
[assets and hooks step](../setup/assets-and-hooks.md).

### SharePoint PnP template sets

`sharepointpnp` declares one or more ordered SharePoint PnP template sets. The
repository configuration contains paths and environment-variable names only;
it never contains a site URL or other environment-specific value. Each set accepts
optional `dependsOn`; see [Deployment dependencies](#deployment-dependencies).

```powershell
sharepointpnp = @{
    siteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
    sets = @(
        @{
            name = 'core-site'
            path = 'sharepoint/core-site'
        }
        @{
            name = 'intranet-site'
            path = 'sharepoint/intranet-site'
            siteUrlEnvironmentVariable = 'SHAREPOINT_INTRANET_SITE_URL'
            export = $false
        }
    )
}
```

Each set requires a unique `name` and repository-relative `path`. EXPORT and
DEPLOY resolve the site URL from the set's `siteUrlEnvironmentVariable`, or from
the top-level `siteUrlEnvironmentVariable` when no per-set override is present.
The default variable name is `SHAREPOINT_SITE_URL`. Export is enabled unless a
set explicitly sets `export = $false`. BUILD packages configured PnP paths
automatically, so they do not need to be repeated in `assets`.
EXPORT writes `<folder-name>.xml` in each set folder, where `folder-name` is
the final path component; renaming the set does not rename its exported file.
EXPORT runs the `preExport` hook before retrieving PnP templates, so the hook can
prepare source-site state or refreshable federation credentials.
BUILD and DEPLOY require each configured folder to contain at least one
top-level XML file. Before changing the target or running deployment hooks,
DEPLOY checks every set, the PnP.PowerShell module and commands, and the selected
federation context. Configure the required identity variables and refreshable
token file in the pipeline environment rather than creating them in a deployment hook.

The platform environment must define the selected variable for each EXPORT or
DEPLOY target. Azure DevOps values belong in the target variable group; GitHub
values belong in the target environment or repository variable configuration.
GitHub Actions must allow the workflow to request an ID token (`id-token:
write`) and provide `AZURE_CLIENT_ID` and `AZURE_TENANT_ID`. PnP PowerShell
requests fresh GitHub federation assertions as needed. Azure DevOps can use its
native federation context when available; the workload-identity file
fallback requires `AZURE_FEDERATED_TOKEN_FILE`, `AZURE_CLIENT_ID`,
`AZURE_TENANT_ID`, and `AZURE_AUTHORITY_HOST`. For Azure public cloud, set
`AZURE_AUTHORITY_HOST` to `https://login.microsoftonline.com/`. Any token-file
producer must refresh the assertion during long-running provisioning.

The Entra application also needs SharePoint permissions; Dataverse access
alone is not sufficient. For templates using all handlers, grant the SharePoint
application permission `Sites.FullControl.All` and admin consent. If using
`Sites.Selected`, grant the permission and separately assign the application
appropriate access (normally `FullControl`) on every target site. Handlers that
use Microsoft Graph may need additional Graph application permissions; grant
only the permissions required by the handlers in use.

The workflow also needs `PnP.PowerShell` 3.4.0 or later for renewable,
platform-native federation. Add a pinned `'PnP.PowerShell'` entry to
`scriptDependencies` so BUILD records and later EXPORT, DEPLOY, and IMPORT runs
install the same version.

Guided setup can edit these settings with the
[SharePoint PnP templates step](../setup/sharepoint-pnp.md).

### Power BI and Fabric workspaces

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

#### Per-environment platform values

Keep target-specific values in the platform environment for each configured target:

- `workspaceIdEnvironmentVariable` names a platform variable or secret holding the
  target workspace GUID (GitHub environment variables/secrets or Azure DevOps
  `Environment-<name>` variable groups).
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

#### Authentication and prerequisites

Fabric deployment reuses the existing pipeline identity. The child Fabric CLI process
receives the configured service-principal credentials (client secret, federated token
file, or a GitHub Actions OIDC token exchange) in an isolated Fabric CLI home directory,
or uses its Azure CLI sign-in mode when only a local `az login` session is available.
Federated assertions are resolved again before each workspace deployment so multi-workspace
runs use fresh short-lived tokens. Credentials and tokens are never written to repository
configuration or logs. Only the public cloud is supported in this release; other clouds
are rejected until their Fabric endpoints are verified.

The Fabric tenant administrator must allow service principals to call Fabric APIs
(**Service principals can call Fabric public APIs**, formerly **Allow service
principals to use Power BI APIs**) and include the deployment application in the
allowed security group when the setting is scoped. The deployment identity needs at
least Contributor access to each target workspace. Connect the development workspace
to Git separately if you want Fabric's own Git integration to commit item files into
the repository; the first release does not export Fabric items automatically.

Fabric deployment publishes item definitions, not data. Lakehouse, warehouse and SQL
data, connections, shortcuts, schedules, refresh, row-level security members and some
permissions are not deployed and must be managed separately. See the
[Power BI and Fabric workspaces guide](../setup/fabric.md) for setup and operational
guidance.

### Playwright UI tests

Playwright tests can validate the deployed application as part of EXPORT and DEPLOY,
or run manually against a development environment. Tests are disabled by default.
Environments are **opt-in**: only names listed in `environments` run unless
`environmentMode = 'All'` is selected.

```powershell
playwright = @{
    enabled              = $true
    path                 = 'tests/playwright'
    runOn                = @('preExport', 'preDeploy')
    failOperation        = $true
    timeoutMinutes       = 30
    accounts             = @('maker', 'approver')
    accountAuthentication = 'Password'
    environmentMode      = 'OptIn'
    environments         = @('Dev-main', 'TEST')
    excludedEnvironments = @()
    devWorkflow          = $true
}
```

| Key | Type | Default | Meaning |
| --- | --- | --- | --- |
| `enabled` | Boolean | `$false` | Turns UI tests on. |
| `path` | String | `'tests/playwright'` | Repository-relative Playwright project containing `package.json`. BUILD packages source and lock files into the artifact for pre-deploy tests; `node_modules`, `.auth`, reports and test results are excluded. |
| `runOn` | Array | `@('preExport', 'preDeploy')` | Stages: `preExport`, `preDeploy`, `postDeploy`. `preExport` runs after the pre-export hook and before solutions are captured. `preDeploy` runs after the pre-deploy hook and before imports. `postDeploy` runs after post-deploy hooks and settings, so it validates the newly imported version. |
| `failOperation` | Boolean | `$true` | Stops EXPORT or DEPLOY when tests fail. When `$false`, reports are still produced and the operation continues with a warning. |
| `timeoutMinutes` | Number | `30` | Passed to Playwright as `globalTimeout`. Pipeline job limits still apply. |
| `accounts` | Array of slot names | `@()` | Named test accounts. Each slot becomes `ALM_TEST_<SLOT>_USERNAME` plus the credential names for the selected method. |
| `accountAuthentication` | String | `'Password'` | `Password` signs in with a password and, when available, a TOTP seed. `Certificate` uses Microsoft Entra ID certificate-based authentication with a Base64 PFX certificate. Both methods need a username. See [Set up test accounts](#set-up-test-accounts). |
| `environmentMode` | String | `'OptIn'` | `OptIn` runs only `environments`. `All` runs every environment except `excludedEnvironments`. |
| `environments` | Array | `@()` | Platform environment names included in `OptIn` mode. Matching is case-insensitive. DEV names are `Dev-<branch>`. |
| `excludedEnvironments` | Array | `@()` | Platform environment names skipped in `All` mode. |
| `devWorkflow` | Boolean | `$true` | Generates the manual DEV test workflow or pipeline. Requires at least one account slot. |

Setup fills the account values per environment. Usernames are platform variables;
credentials are platform secrets and are never written to `alm-config.psd1` or logs.
The scaffolded `alm/auth.setup.ts` signs in each slot, saves token state under
`.auth/<slot>.json`, and reuses it for the test projects.

Password authentication stores `ALM_TEST_<SLOT>_PASSWORD` and an optional
`ALM_TEST_<SLOT>_TOTP_SECRET`. A slot without a TOTP seed is supported only for
accounts without MFA and is **strongly discouraged**: password-only accounts remove
the second factor and leave a reusable password in CI storage. Enable MFA and use an
authenticator app TOTP seed, or use certificate authentication. If the tenant prompts
for a code when no TOTP seed is configured, that slot fails with a clear sign-in error.
See [OATH/TOTP tokens](https://learn.microsoft.com/en-us/entra/identity/authentication/concept-authentication-oath-tokens)
and
[certificate-based authentication](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-certificate-based-authentication).
Certificate authentication stores `ALM_TEST_<SLOT>_CERTIFICATE` (the Base64
PFX) and an optional `ALM_TEST_<SLOT>_CERTIFICATE_PASSWORD`, and presents the
certificate through Playwright's Chromium `clientCertificates` support.

Each stage writes `playwright-report/<stage>` and
`playwright-results/<stage>/results.xml` beside the test project. CI uploads the HTML
report as the `playwright-report` artifact and publishes JUnit results; see
[Reports and failure behavior](../usage/adding-ui-tests.md#reports-and-failure-behavior).

> [!WARNING]
> **Strongly prefer MFA with TOTP or certificate authentication rather than
> password-only.** A password-only test account has no second factor and keeps a
> reusable password in CI secret storage. Automated password sign-in supports an
> authenticator app TOTP seed. Push notifications, number matching, FIDO keys and
> other interactive MFA methods cannot run unattended. Certificate sign-in needs a
> certificate that Microsoft Entra ID accepts for the account and a tenant policy
> that allows certificate-based authentication. See
> [OATH/TOTP token setup](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-mfa-manage-oath-tokens)
> and
> [certificate-based authentication setup](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-certificate-based-authentication).
> Use dedicated non-production test accounts, keep their secrets in platform secret
> storage, and exclude production with `environmentMode = 'OptIn'` or
> `excludedEnvironments` unless you deliberately accept the risk.

#### Set up test accounts

Create dedicated test accounts in the same Microsoft Entra tenant as the
environments under test, with only the access the tests need. Set
`accountAuthentication` once for all slots, then fill every slot in each environment.

**Password and TOTP**

1. Create or choose a dedicated account and keep interactive access restricted to
   test use. Do not reuse a daily administrator account.
2. Enable MFA for the account. The recommended approach is a Conditional Access
   policy; per-user MFA also works. See
   [Enable per-user Microsoft Entra multifactor authentication](https://learn.microsoft.com/en-us/entra/identity/authentication/howto-mfa-userstates).
3. Register an authenticator app TOTP method for the account and capture the Base32
   setup key. Store that key as `ALM_TEST_<SLOT>_TOTP_SECRET`. Prefer this over a
   password-only account; password-only authentication is strongly discouraged. See
   [How to manage OATH tokens in Microsoft Entra ID](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-mfa-manage-oath-tokens),
   [OATH token concepts](https://learn.microsoft.com/en-us/entra/identity/authentication/concept-authentication-oath-tokens)
   and
   [Manage user authentication methods](https://learn.microsoft.com/en-us/entra/identity/authentication/howto-mfa-userdevicesettings).
4. Store the account password as `ALM_TEST_<SLOT>_PASSWORD` and avoid methods that
   need a human, such as push approval or number matching.

**Certificate**

1. Configure Microsoft Entra ID certificate-based authentication: trusted certificate
   authorities, username binding and the authentication policy that allows (or
   requires) certificates for the test account. Follow
   [Set up Microsoft Entra certificate-based authentication](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-certificate-based-authentication)
   and
   [Configure certificate authorities](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-configure-certificate-authorities).
   The [CBA overview](https://learn.microsoft.com/en-us/entra/identity/authentication/concept-certificate-based-authentication)
   explains the supported certificate fields and user bindings.
2. Issue a user certificate from a trusted authority and bind it to the test account,
   for example through the certificate's UPN subject alternative name or a configured
   `certificateUserIds` value.
3. Export the certificate and private key as a PFX file, then encode it as Base64:

   ```powershell
   $pfxBase64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes('C:\certs\test-account.pfx'))
   ```

4. Store the Base64 text as `ALM_TEST_<SLOT>_CERTIFICATE`. If the PFX has a password,
   store it as `ALM_TEST_<SLOT>_CERTIFICATE_PASSWORD`.
5. Keep the account's username available as `ALM_TEST_<SLOT>_USERNAME`. The helper uses
   it for diagnostics and for tenants that show the username page before the
   certificate option.

The scaffold presents the certificate to the public-cloud
`https://login.microsoftonline.com` and `https://certauth.login.microsoftonline.com`
origins. A sovereign-cloud tenant needs those origins adjusted in
`alm/auth.setup.ts`.

Some tenants still display a password option when CBA is enabled; that is a Microsoft
limitation, not an ALM4Dataverse requirement. See
[CBA limitations](https://learn.microsoft.com/en-us/entra/identity/authentication/concept-certificate-based-authentication-limitations).

Guided setup adds **Configure UI tests** to the setup map. It edits these settings,
prompts for each environment's slot values, writes platform variables and secrets,
and can scaffold a working Playwright project. See
[Playwright UI tests](../setup/playwright-tests.md). The same settings are available
from the CLI with `alm4d playwright show` and `alm4d playwright set`; see
[Playwright commands](../cli/playwright.md).

### Deployment assurance

Deployment assurance controls read-only preflight checks, built-in post-deployment
verification and optional backup checkpoints:

```powershell
deploymentAssurance = @{
    preflight    = $false
    verification = $false
    backup       = @{
        environments = @()
    }
}
```

Deployment assurance is an opt-in preview capability aligned with COMPARE/drift
analysis. `preflight` defaults to `$false`. When enabled, DEPLOY runs read-only checks
before any target or package change and fails with no changes applied when a check is
blocked. COMPARE shows the same checks for the proposed build in its report without
creating a deployment attempt or changing the target; when disabled, COMPARE omits the
preflight section. Independently of `preflight`, deployment always validates required
authentication inputs, configured service-account UPNs and runtime-value maps before
connecting or staging solutions.

`verification` also defaults to `$false`. When enabled, DEPLOY checks installed
solution versions, applied environment-variable and connection-reference values,
process activation and ownership, and configured configuration data where feasible
after deployment work completes. A failure reports that changes were applied but
verification failed. Managed-identity deployment assertions always run after
post-deployment hooks as a mandatory gate, independent of `verification`; a failure
is reported as verification failure when `verification` is enabled and as a failed
deployment otherwise.

`backup.environments` is empty by default. List exact deployment environment names to
opt into a backup checkpoint before DEPLOY changes the target. Backup requires the
Power Platform environment backup permission, does not run for IMPORT or BUILD
validation, and is not assessed or created by COMPARE. A failed or denied backup stops
before target changes.

Every deployment attempt writes a JSON receipt and Markdown summary under
`deployment-receipts/` in the artifact root. They record the outcome,
`changesApplied`, preflight and verification findings, backup reference/resource URL and
stage outcomes without secret values, connection IDs or principal identifiers. DEPLOY
publishes the summary and receipt artifact even when deployment or verification
fails. Guided setup edits this block in the **Configure deployment assurance** step;
`alm4d assurance show` and `alm4d assurance set` provide the matching CLI commands.

`hooks.postDeployVerification` is a supported verification hook stage. It runs
after built-in checks and after the mandatory managed-identity assertion. The
restricted hook context contains `HookType`, `BaseDirectory`, `Operation`,
`TargetEnvironment`, `BuildIdentity`, `DeploymentId`, `ReceiptPath`,
`ArtifactsPath` and `UseUnmanagedSolutions`; it does not receive `Config` or
resolved runtime values. Hook console output and exception text are not copied into
receipts; the receipt records hook pass/fail status and a generic failure message
only. See
[Deployment assurance setup](../setup/deployment-assurance.md) and
[Writing hooks](../usage/writing-hooks.md).

### Hooks

Hook scripts are executed at various stages of the build, export, and deployment processes and can be used to add custom steps. Each hook stage is an ordered array of script paths relative to the repository root (or hook-entry hashtables) executed at one stage of the standard process. 'Pre' hooks occur before the standard steps and 'post' hooks occur after.

A hook entry is a script path string, a legacy hashtable with a non-empty `path` and optional Boolean `skipWhenDataverseDisabled`, or a named hashtable with `name`, `script`, optional `dependsOn` and optional `skipWhenDataverseDisabled`. Unsupported properties and non-Boolean markers fail before any hook runs. Named entries and their dependency rules are described under [Deployment dependencies](#deployment-dependencies).

By default every hook runs in both Dataverse-enabled and Dataverse-independent repositories. Mark a hook that depends on a Dataverse connection or solution context so it is skipped when `requiresDataverse = $false`:

```powershell
hooks = @{
    postDeploy = @(
        'scripts/lint.ps1'
        @{ path = 'scripts/sync-dataverse.ps1'; skipWhenDataverseDisabled = $true }
    )
}
```

Marked hooks still run normally when `requiresDataverse` is `$true`. When `requiresDataverse` is `$false`, no default Dataverse connection or `DATAVERSE_URL` is available to hooks; use target environment variables for Dataverse-independent hooks that need configuration values. Per-solution hook stages only run while Dataverse solutions are being exported or deployed.

Scripts can use the built-in `Rnwood.Dataverse.Data.PowerShell` PowerShell module to complete a wide range of activities. [See the project site](https://github.com/ALM4Dataverse/Rnwood.Dataverse.Data.PowerShell) for full documentation. The current environment is automatically set to the target environment.

You can also include any other PowerShell module from the [PowerShell Gallery](https://powershellgallery.com) by including it in the `scriptDependencies` section. See below.

For configuration or reference records, prefer the
[`data`](#configuration-data) setting over a hook; see
[Version configuration data](../usage/versioning-configuration-data.md). Example hooks:

- [Advanced data import and export with hooks](example-hooks/data-import-export.md) (hook-driven data moves for cases the `data` setting cannot express)

```powershell
hooks = @{
    preExport              = @()
    preExportSolution      = @()
    parallelExportSolution = @()
    postExportSolution     = @()
    postExport             = @()
    preDeploy                    = @()
    preImport                    = @()
    preSolutionImport            = @()
    postSolutionImport           = @()
    postImport                   = @()
    dataMigrations               = @()
    postSolutionUpgrade          = @()
    afterUpgrade                 = @()
    afterActivation              = @()
    afterPublish                 = @()
    beforeData                   = @()
    afterData                    = @()
    afterSharePoint              = @()
    postDeploy                   = @()
    postDeployVerification       = @()
    preBuild                     = @()
    postBuild                    = @()
}
```

**Available Hooks:**

| Hook | Run by | When |
| --- | --- | --- |
| `preExport` | EXPORT | Before any solution is exported. |
| `preExportSolution` | EXPORT | Before each solution's package exports begin. |
| `parallelExportSolution` | EXPORT | Started alongside each solution's package exports. EXPORT waits for it before unpacking and comparing that solution. With sequential export, it runs synchronously before the solution is exported. |
| `postExportSolution` | EXPORT | After each solution is unpacked and compared. With parallel export, hooks for different solutions can run concurrently with remaining exports. |
| `postExport` | EXPORT | After all solutions are exported, unpacked and versioned, and after configured `data` entries are exported. |
| `preBuild` | BUILD, IMPORT | Before solutions are packed. |
| `postBuild` | BUILD, IMPORT | After solutions are packed and assets copied. |
| `preDeploy` | DEPLOY, IMPORT, BUILD validation | Before solutions are staged or imported. |
| `preImport` | DEPLOY, IMPORT, BUILD validation | After package preparation and before solutions are staged. |
| `preSolutionImport` | DEPLOY, IMPORT, BUILD validation | Before each solution is staged. Receives `SolutionName` and `SolutionIndex`. |
| `postSolutionImport` | DEPLOY, IMPORT, BUILD validation | After each solution is staged. Receives `SolutionName` and `SolutionIndex`. |
| `postImport` | DEPLOY, IMPORT, BUILD validation | After all solutions are staged and before `dataMigrations`. |
| `dataMigrations` | DEPLOY, IMPORT, BUILD validation | After solutions are staged, before upgrades are applied. Use it to relocate data before columns are removed. |
| `postSolutionUpgrade` | DEPLOY, IMPORT, BUILD validation | After each managed solution upgrade. Receives `SolutionName` and `SolutionIndex`. |
| `afterUpgrade` | DEPLOY, IMPORT, BUILD validation | After managed solution upgrades and before process activation. |
| `afterActivation` | DEPLOY, IMPORT, BUILD validation | After processes are activated and before publishing customizations. |
| `afterPublish` | DEPLOY, IMPORT, BUILD validation | After customizations are published and before Power Pages/code app uploads. |
| `beforeData` | DEPLOY, IMPORT, BUILD validation | After Power Pages/code app uploads and before declarative `data` deployment. |
| `afterData` | DEPLOY, IMPORT, BUILD validation | After declarative `data` upserts/deletions and before SharePoint PnP deployment. |
| `afterSharePoint` | DEPLOY, IMPORT, BUILD validation | After SharePoint PnP deployment and before CMR app deployment. |
| `postDeploy` | DEPLOY, IMPORT, BUILD validation | After customizations are published, processes activated, configured `data`/SharePoint PnP/CMR work completed, and before post-deployment settings. |
| `postDeployVerification` | DEPLOY, IMPORT, BUILD validation | After built-in verification checks and the mandatory managed-identity assertion. A failing verification hook fails deployment verification. |

Deployment hooks run at their configured stages together with configured items; see [Deployment dependencies](#deployment-dependencies).

Hooks run in their resolved order, and a missing or failing hook fails the operation. `IMPORT` runs the build hooks and then the deployment hooks; it does not run export hooks. BUILD validation runs the selected package's deployment hooks, including data migrations, and also runs the baseline package's hooks when a baseline is configured.

For a step-by-step guide to writing, testing and packaging a hook, including the
authentication context available to it, see [Writing hooks](../usage/writing-hooks.md).

> [!CAUTION]
> **Advanced: migration timing.** Multi-solution managed deployments stage imports in
> dependency order and apply upgrades in reverse order after `dataMigrations`. A single
> solution uses `Auto` mode, which may complete its upgrade before this hook. Do not
> assume removed components remain available; design and test a staged migration release
> when the migration requires them.

#### Hook Context

When `requiresDataverse = $false`, hooks run without a default Dataverse connection, a
per-solution `Connection` or `DATAVERSE_URL`. Provide Dataverse-independent hooks with
target configuration through platform environment variables. Mark hooks that need the
Dataverse connection with `skipWhenDataverseDisabled = $true` as described above.

Each hook script receives a `$Context` parameter containing:

- `HookType`: The type of hook being executed
- `BaseDirectory`: The base directory for the hook (source or artifacts root)
- `Config`: The merged alm-config.psd1 configuration, including shared/fork defaults. Module entries stay unresolved (scope and parameter environment-variable names) so resolved infrastructure values and secrets are not placed in hook context or default hook diagnostic logs.
- Additional context specific to the hook type:
  - **preBuild, postBuild**: `SourceDirectory`, `ArtifactStagingDirectory`
  - **preExport, postExport**: `SourceDirectory`, `ArtifactStagingDirectory`, `TempDirectory`, `EnvironmentName`
  - **preExportSolution, parallelExportSolution, postExportSolution**: the export context above, plus `SolutionName`, `SolutionConfig`, and `SolutionIndex`
  - Per-solution hooks also receive a cloned `Connection`. In parallel export mode, the hook worker sets that clone as its default connection for the duration of the hook, so existing Dataverse commands resolve to the right client. Hooks can also pass `$Context.Connection` explicitly. Parallel hooks receive the shared `OperationBudget` and `CancellationToken`.
  - `postExportSolution` hook output is collected by solution in `SolutionHookResults` and passed to the `postExport` hook.
  - `parallelExportSolution` hook output is collected by solution in `ParallelExportSolutionHookResults` and passed to the `postExport` hook.
  - **preDeploy, preImport, preSolutionImport, postSolutionImport, postImport, dataMigrations, postSolutionUpgrade, afterUpgrade, afterActivation, afterPublish, beforeData, afterData, afterSharePoint, postDeploy**: `ArtifactsPath`, `UseUnmanagedSolutions`. The switch is true for IMPORT, which forces unmanaged packages; DEPLOY and BUILD validation leave it false, even when a solution is configured with `deployUnmanaged`.
  - **preSolutionImport, postSolutionImport, postSolutionUpgrade** additionally receive `SolutionName` and `SolutionIndex` (one-based configured solution order).
  - **postDeployVerification**: the restricted deployment context `HookType`, `BaseDirectory`, `Operation`, `TargetEnvironment`, `BuildIdentity`, `DeploymentId`, `ReceiptPath`, `ArtifactsPath` and `UseUnmanagedSolutions` (plus `StepName` for a named entry). It does not include `Config`, resolved runtime values, connection maps or secrets, and receipts store only a generic failure message rather than hook exception text.
  - Named hashtable hook entries additionally receive `StepName` with their configured `name`. `HookType` remains the stage name for both legacy and named entries.

The context does not name the target environment or say whether a deployment hook is
running for DEPLOY or BUILD validation. If a hook must behave differently per target,
read a value you supply for that target, such as a `DataverseEnvVar_*` or custom variable;
see [Writing hooks](../usage/writing-hooks.md#identify-the-target).

Per-solution hooks for different solutions may run concurrently when `export.parallel` is enabled. `parallelExportSolution` also runs concurrently with package exports for the same solution; EXPORT waits for it before unpacking. Keep hook side effects solution-scoped and use the provided `OperationBudget` for Dataverse operations. Hooks listed for a single phase run in their configured order; solution-to-solution completion order is not guaranteed. With sequential exports, all per-solution hooks run synchronously.

Start a hook with a parameter block. Resolve application-owned files from `$PSScriptRoot` or `$Context.BaseDirectory`, not from assumptions about the runner's working directory. Guard optional configuration keys when using strict mode:

```powershell
param([hashtable]$Context)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($Context.Config.ContainsKey('customSettings')) {
    $settings = $Context.Config.customSettings
    Write-Host "Loaded $($settings.Count) custom settings."
}
```

> [!IMPORTANT]
> Throw on failures and check `$LASTEXITCODE` after native commands. Do not log secrets.
> Make hooks safe to retry: skipping an unchanged solution import does not skip the
> surrounding hooks.

#### Hook Script Path Placeholder

Hook script paths can use the `[alm]` placeholder to reference the ALM4Dataverse repository root:

```powershell
hooks = @{
    postExport = @('[alm]/custom-hooks/myScript.ps1')
}
```

The placeholder is replaced with the absolute path before execution, allowing you to use custom hook scripts provided by the ALM4Dataverse fork. Keep shared hook scripts and their supporting files outside the maintainer-only entries omitted from build artifacts (`.devcontainer`, `.github`, `cli`, `copy-to-your-repo`, `docs`, `scripts`, `setup`, `tests`, `tools`, and root documentation, logo, setup and release files). See [shared runtime artifact contents](../maintainers.md#shared-runtime-artifact-contents).

### Runtime and dependency versions

`pacCliVersion`, `nodeVersion`, `fabricCliVersion`, `scriptDependencies` and `nugetDependencies` are merged
over [`alm-config-defaults.psd1`](../../alm-config-defaults.psd1). Omit a key to inherit
the shared default. The guided setup **Advanced** step edits application overrides, shows
the shared value, and resets an item by removing its key. See
[configure runtime and dependency versions in guided setup](../setup/runtime-dependencies.md).

| Setting | Resolved by | Notes |
| --- | --- | --- |
| `pacCliVersion` | BUILD, EXPORT, DEPLOY, IMPORT | BUILD records the installed version in `scriptDependencies.lock.json`. |
| `fabricCliVersion` | BUILD, DEPLOY, IMPORT, Environment Analysis | Installed only when Fabric workspaces are configured; BUILD records the concrete installed package version in `scriptDependencies.lock.json` even when a floating selector is configured. Exact cached versions are reused; floating selectors are reinstalled so cached tools cannot stay stale. |
| `nodeVersion` | BUILD, IMPORT | Installed only when a solution configures `codeApps` or `codeSites`. |
| `scriptDependencies` | BUILD, EXPORT, DEPLOY, IMPORT | BUILD records the exact loaded versions in the lock file. |
| `nugetDependencies` | BUILD, EXPORT, DEPLOY, IMPORT | Exact versions; DEPLOY and IMPORT load the assemblies for filtered placeholders. |

### Script Dependencies

PowerShell modules required by the scripts, with optional version pinning.

```powershell
scriptDependencies = @{
    'PnP.PowerShell' = '3.4.0'      # Minimum for renewable platform-native federation
    'PSFramework'    = ''           # Latest stable
    'MyModule'       = 'prerelease' # Latest prerelease
}
```

**Version Specifications:**

- Empty string (`''`): Installs the latest stable version
- `'prerelease'`: Installs the latest prerelease version
- Specific version (e.g., `'3.4.0'` or `'1.0.0-beta.1'`): Installs that exact version

The build writes the exact loaded module versions, installed PAC version and, when Fabric workspaces are configured, the installed Fabric CLI package version to `scriptDependencies.lock.json` in the artifact. Deployment's dependency installer reads this lock instead of resolving floating versions again. The application configuration itself is copied unchanged, alongside a snapshot of the shared ALM4Dataverse repository.

> [!NOTE]
> **Advanced: reproducibility and caching.** Packages must still be obtainable from their
> feeds. The lock does not freeze the hosted runner image or all external services/tools.
> GitHub actions cache modules and the tools directory (PAC and NuGet libraries) by
> operating system and version specifications; cache hits are an optimization, not a
> substitute for the lock or installation step.

### NuGet Dependencies

Libraries used by deployment runtime helpers are declared as exact NuGet package
versions:

```powershell
nugetDependencies = @{
    DotLiquid = '2.3.260'
}
```

The dependency installer downloads each package from the NuGet flat container and
extracts its same-named assembly from the first compatible `lib` folder
(`netstandard2.0` for PowerShell 7, `net45` for Windows PowerShell) under
`HOME/.alm4dataverse/tools/nuget`. The cache and the `scriptDependencies.lock.json`
artifact record these exact versions, and the tools cache key includes them.
`DotLiquid` is installed by the dependency step for filtered placeholders; the
resolver can also download it on demand when a local run has not installed it.
Because the default map includes `DotLiquid`, dependency installation prepares it
even when a repository does not use a filtered placeholder.

Versions must be exact; floating selectors and wildcards are rejected. The
downloaded assembly is loaded by the deployment process, so only add packages you
trust and keep the versions pinned. A package must contain an assembly named after
its package identifier.

### PAC CLI Version

The pipeline scripts require Power Apps CLI (`pac`) for solution operations (for example export/unpack). By default, the installer uses the .NET tool package `Microsoft.PowerApps.CLI.Tool` and installs it automatically using the configured version. On Windows, when `usePackageDeployer = $true`, it uses the official Power Platform CLI MSI launcher and `pac install` so `pac package deploy` is available for the [Package Deployer preview](#package-deployer-preview). Repositories without Package Deployer keep the .NET tool path on Windows, including the `prerelease` selector.

```powershell
pacCliVersion = '2.17.1'
```

**Version Specifications:**

- Empty string (`''`): Installs the latest stable version
- `'prerelease'`: Installs the latest prerelease version with the .NET tool path. The Windows MSI path used when `usePackageDeployer = $true` does not support this selector and reports [ALM-119](warnings/alm-119-package-deployer-limitation.md)
- Specific version (for example `'2.17.1'`): Installs that exact version

For reproducible builds/deployments, pin an explicit version. On Windows with `usePackageDeployer = $true`, confirm the exact version is accepted by the Windows MSI launcher; use `''` for the latest stable release when a different full-framework CLI version is required.

The selector is chosen in this order:

1. Start with `pacCliVersion` from the application configuration merged with
   [the shared defaults](../../alm-config-defaults.psd1). The default is
   `'2.17.1'`.
2. During dependency installation, the installer installs or updates PAC using that
   selector. An empty value means the latest stable release, `'prerelease'` means the
   latest prerelease (Linux and macOS), and an explicit version means that exact version.
3. BUILD reads the installed CLI version and writes the exact value to
   `scriptDependencies.lock.json` in the artifact.
4. Later dependency-installation and cache-resolution steps use
   `scriptDependencies.lock.json` when it is present, so its `pacCliVersion`
   overrides the merged configuration and prevents floating selectors from
   being resolved again.

> [!NOTE]
> **Advanced: PAC on Azure DevOps.**
> Azure DevOps templates intentionally set `PowerPlatformToolInstaller@2` with `AddToolsToPath: false`.
> This prevents the Power Platform Build Tools `pac` from being added to `PATH` and ensures
> the pinned `pacCliVersion` installed by the dependency installer is the one used.

### Import Timeout

The `importTimeoutSeconds` setting is passed to `Import-DataverseSolution` for each individual solution import. The default is 10800 seconds (3 hours). A client-side timeout does not establish that the server-side Dataverse operation has stopped.

The same setting bounds parallel EXPORT waits: a package worker waiting for a shared
operation slot, the scheduler waiting for a worker to finish and export hook workers
all fail at operation level with the active worker details after this many seconds.
Configuration-data worker phases use the same bound, resetting it after each normal
completion so one hung worker cannot wait for the whole job timeout. Direct helper calls
can pass `WaitTimeoutSeconds` to override it.

```powershell
importTimeoutSeconds = 10800
```

Increase this value if solution imports time out in large or complex environments. The
guided setup **Advanced** step edits it; see
[configure build, export and deployment tuning](../setup/build-export-tuning.md).

The CI job also has a timeout covering installation, all imports, and hooks. Shipped jobs request 360 minutes, but your platform's lower limit still applies. Token and API REST requests use an explicit per-request timeout (30 seconds for normal API calls; 120 seconds for file downloads and all CMR API calls) with a small bounded retry for idempotent GET/HEAD calls and token requests so a stalled connection fails before the job timeout. Mutating calls are not retried automatically.

| Platform | Job timeout configuration | Capacity considerations |
| --- | --- | --- |
| Azure DevOps | `timeoutInMinutes`; exposed as a parameter by each generated template (`build`, `export`, `import`, `deploy`, `compare` and `test`) | Free private Microsoft-hosted jobs allow 60 minutes; paid hosted jobs allow 360. Check your organization's entitlement for other grants. |
| GitHub Actions | `jobs.<job-id>.timeout-minutes` in the workflow | GitHub-hosted jobs allow 6 hours. Self-hosted jobs also have platform limits; they are not unlimited. |

For Azure DevOps, set these fields within the existing deployment-stage entry:

```yaml
template: pipelines/templates/stages/deploy-environment.yml@ALM4Dataverse
parameters:
    environmentName: TEST-main
    timeoutInMinutes: 120
```

For GitHub, set `timeout-minutes` beside `runs-on` on a manual workflow job, **not** under the composite action's `with`. Generated workflows are regenerated from setup and restore their generated timeouts; change the shared generator for a permanent change. See [GitHub limits](https://docs.github.com/en/actions/reference/limits) and [Microsoft-hosted agent limits](https://learn.microsoft.com/en-us/azure/devops/pipelines/agents/hosted#capabilities-and-limitations) before changing runner or timeout settings.

#### What to do after a timeout

> [!WARNING]
> After a job timeout, the solution import may still be running inside Dataverse.
> **Do not immediately retry**: a concurrent import of the same solution can cause conflicts.

1. Open the target Dataverse environment.
2. Navigate to **Settings → Solutions → Solution history** (or go to **make.powerapps.com → Solutions → See history** for the relevant solution).
3. Wait until the import operation shown there reaches a terminal state (**Succeeded** or **Failed**).
4. Inspect the final result and any pending upgrade, correct the cause, then retry the same selected build. Consider whether hooks partially ran and whether repeating them is safe.

### BUILD validation baseline

`branches.<branch>.buildValidation.baselineRelease` optionally configures a release
that BUILD deploys to the Dataverse validation environment before deploying the
candidate artifacts. Leave it empty to deploy only the candidate. The top-level
`buildValidation.baselineRelease` is a legacy fallback used only for branches whose
entry has no `baselineRelease` key.

```powershell
branches = @{
    main = @{
        buildValidation = @{
            environmentName = 'Build-main'
            baselineRelease = '@TEST'
        }
    }
}
```

Accepted values:

- `''` — no baseline; deploy only the candidate build.
- `@<environment-name>` — use the most recently successfully deployed BUILD
  run recorded by the `deployed/<environment-name>` pointer. If the pointer
  does not yet exist, BUILD warns and deploys only the candidate. This
  environment is separate from the BUILD validation target.
- A fixed successful build identifier. Azure DevOps accepts the numeric BUILD
  run ID or exact build number. GitHub Actions accepts a numeric BUILD run ID
  or the corresponding GitHub Release tag. A GitHub run ID is resolved to its
  Release tag, and the baseline is downloaded from that Release's
  `artifacts.zip` asset rather than the expiring Actions artifact.

The baseline and candidate each use the deployment script and configuration
packaged with their own build. If resolving, downloading, or deploying the
baseline fails, BUILD fails and does not deploy the candidate.

### Solution Check (PAC `solution check`)

`BUILD` can run `pac solution check` against packed solution zip files and fail the build based on a configurable severity threshold.

Configuration supports **global** defaults and **per-solution** overrides:

- Global settings are defined in top-level `solutionCheck`.
- Per-solution settings are defined in `solutions[].solutionCheck`.
- They are merged, so you can set shared defaults globally and only override what differs per solution.
- Arrays (`excludedFiles`, `ruleLevelOverride`) are merged by concatenation.
- `ruleSet = 'none'` means `--ruleSet` is omitted.

Guided setup exposes the global settings in **Configure Solution Checker** and the
per-solution override in each solution's **Advanced settings**, for both GitHub and
Azure DevOps. Global rows show the effective value and mark shipped defaults; solution
rows mark inherited values. The editors validate severities, arrays, rule overrides and
the `maxParallel` range, and support resetting global settings or clearing a per-solution
override back to inheritance. Existing mappings and unrelated solution properties are
preserved; mappings are not edited by these editors. The setup preview reports the
effective checker configuration for the global settings and every selected solution.

#### Global example

```powershell
solutionCheck = @{
    enabled = $true
    geo = 'Europe'
    failThreshold = 'Critical'
    ruleSet = 'Solution Checker'
    excludedFiles = @(
        'CanvasApps/**/*.msapp'
    )
    ruleLevelOverride = @(
        @{ Id = 'meta-remove-dup-reg'; OverrideLevel = 'Medium' }
    )
    maxParallel = 4
}
```

#### Per-solution override example

```powershell
solutions = @(
    @{
        name = 'ContosoCore'
        solutionCheck = @{
            enabled = $true
            failThreshold = 'High'
            ruleSet = 'none'
        }
    },
    @{
        name = 'LegacySolution'
        solutionCheck = @{
            enabled = $false
        }
    }
)
```

#### Settings reference

| Setting | Scope | Description |
| --- | --- | --- |
| `enabled` | Global + Solution | Enables/disables checker. Build runs checks only for solutions where merged `enabled` is `$true`. |
| `geo` | Global + Solution | PAC checker geography, e.g. `Europe`, `UnitedStates`, `Japan`. |
| `failThreshold` | Global + Solution | Build fails when findings include this severity or higher. Values: `Critical`, `High`, `Medium`, `Low`, `Informational`. Default: `Critical`. |
| `ruleSet` | Global + Solution | PAC rule set (for example `Solution Checker`, `AppSource Certification`, or GUID). Use `none` to omit `--ruleSet`. |
| `excludedFiles` | Global + Solution | One or more glob patterns. Patterns are expanded to concrete file paths before calling PAC `--excludedFiles`. |
| `ruleLevelOverride` | Global + Solution | Rule override definitions. Supported formats: JSON file path, hashtable, or array of rule override objects. |
| `maxParallel` | Global | Maximum number of solutions checked in parallel. Default: `4`. |

The other shipped defaults are `enabled = $false`, `geo = 'Europe'`, `ruleSet = 'Solution Checker'`, `excludedFiles = @()`, and `ruleLevelOverride = @()`. Severities are ordered `Critical`, `High`, `Medium`, `Low`, `Informational`. `maxParallel` is a global setting, even when a per-solution hashtable includes that key.

Relative exclusion patterns are resolved from `solutions/<name>` using PowerShell file
matching; unmatched patterns produce warnings.

> [!TIP]
> Prefer inline rule-override objects when portability matters. A JSON override path is
> passed to PAC as supplied, so it must be valid from the build's working directory.

#### Authentication behavior for solution check

BUILD initializes one PAC profile before running enabled checks. The sign-in mode
matches the pipeline identity:

- A configured `AZURE_CLIENT_SECRET` uses the client ID and tenant service principal.
- GitHub Actions OIDC uses `--githubFederated` with the client ID and tenant.
- Azure DevOps federation without a federated-token file uses `--azureDevOpsFederated`.
- Otherwise PAC uses `--managedIdentity`, which reads Default Azure Credential
  (for example Azure CLI sign-in, managed identity, or a workload identity token file).

If no non-interactive Azure identity context is available, solution check fails with a
clear error. BUILD validation is the usual way a GitHub Actions run receives the
environment-scoped identity.

> [!NOTE]
> The connection step also initializes PAC auth unconditionally so future PAC-based operations can reuse the same behavior.

#### Reports and failure visibility

When solution checks run, build output includes `solution-check/` artifacts:

- `solution-check/summary.md`
- `solution-check/solution-check-summary.json`
- per-solution logs and PAC output folders

Azure DevOps and GitHub build templates upload a dedicated `solution-check-report` artifact for easy viewing.

### Recommended Static Analysis

`BUILD` checks that each detected project is configured with the recommended
static analysis for its ecosystem. Settings are grouped under
`staticAnalysis.ecosystems` so the contract makes clear which ecosystem each rule
belongs to. The check **does not inject, generate or modify analyzer
configuration**. Projects own their ESLint or MSBuild configuration: npm projects
install the published
[`@alm4dataverse/dataverse-analyzers`](https://alm4dataverse.github.io/dataverse-analyzers/stable/javascript/)
ESLint preset, and .NET projects reference the published
[`ALM4Dataverse.DataverseAnalyzers`](https://alm4dataverse.github.io/dataverse-analyzers/stable/getting-started/)
Roslyn analyzer package alongside the standard .NET analyzer settings. Guided setup
edits static analysis checks from **Advanced > Static analysis**: it can enable or
disable the npm and .NET checks, maintain excluded project folders, edit scalar
overrides and manage additional packages, config files and accepted analysis modes in
tables with row actions. Setup never edits project ESLint or MSBuild files. See the
[static analysis concept](../concepts/static-analysis.md) for the ownership model and
the [static analysis setup guide](../setup/static-analysis.md) for project examples.

The shared defaults in
[`alm-config-defaults.psd1`](../../alm-config-defaults.psd1) enable both ecosystems:

- **npm** requires `@alm4dataverse/dataverse-analyzers`, `eslint` and `typescript`
  in each project or a workspace ancestor, a flat ESLint config that imports
  `@alm4dataverse/dataverse-analyzers`, and a `lint` script matching `eslint`.
- **.NET** requires `ALM4Dataverse.DataverseAnalyzers` in every project, requires
  `Microsoft.CodeAnalysis.NetAnalyzers` and `EffectiveAnalysisLevel` in legacy
  projects, and checks `EnableNETAnalyzers` and `AnalysisMode` or `AnalysisLevel`
  against the standard .NET analyzer baseline.

The analyzer packages document their installation, rules, options and default
severities:

- [JavaScript and TypeScript preset](https://alm4dataverse.github.io/dataverse-analyzers/stable/javascript/)
- [JavaScript and TypeScript rule reference](https://alm4dataverse.github.io/dataverse-analyzers/stable/javascript-rules/)
- [.NET analyzers](https://alm4dataverse.github.io/dataverse-analyzers/stable/getting-started/)
- [.NET rule reference](https://alm4dataverse.github.io/dataverse-analyzers/stable/rules/)
- [.NET analyzer configuration](https://alm4dataverse.github.io/dataverse-analyzers/stable/configuration/)

BUILD reports static analysis gaps as advisory
[configuration warnings](configuration-warnings.md) with IDs `ALM-100` to
`ALM-114`; those warnings can be suppressed with
[`warningSuppressions`](configuration-warnings.md#suppressing-warnings) or
escalated with
[`warningErrors`](configuration-warnings.md#escalating-warnings-to-errors).

```powershell
staticAnalysis = @{
    exclude = @(
        'legacy/*'
    )
    ecosystems = @{
        npm = @{
            enabled = $true
        }
        dotnet = @{
            enabled = $true
        }
    }
}
```

| Setting | Type | Default | Behavior |
| --- | --- | --- | --- |
| `staticAnalysis.exclude` | String or array of strings | `@()` | Repository-relative project directory wildcard patterns to skip in static analysis and project diagnostics. `*` matches across folder separators, for example `'legacy/*'`. |
| `staticAnalysis.ecosystems.npm.enabled` | Boolean | `$true` | Enables the npm JavaScript, TypeScript and React checks. |
| `staticAnalysis.ecosystems.npm.requiredPackages` | String or array of strings | [`@alm4dataverse/dataverse-analyzers`](https://alm4dataverse.github.io/dataverse-analyzers/stable/javascript/), `eslint`, `typescript` | npm package names each project, or a workspace ancestor, must declare. |
| `staticAnalysis.ecosystems.npm.presetImport` | String | `'@alm4dataverse/dataverse-analyzers'` | Package or path the project's ESLint config must import. |
| `staticAnalysis.ecosystems.npm.eslintConfigFiles` | String or array of strings | `eslint.config.mjs`, `.js`, `.cjs`, `.mts`, `.cts`, `.ts` | Flat ESLint config file names accepted at the project root. |
| `staticAnalysis.ecosystems.npm.lintScriptName` | String | `'lint'` | `package.json` script name checked for the lint command. |
| `staticAnalysis.ecosystems.npm.lintScriptPattern` | String (regular expression) | `'eslint'` | Pattern the configured lint script command must match, for example `eslint` in `eslint .`. |
| `staticAnalysis.ecosystems.dotnet.enabled` | Boolean | `$true` | Enables the .NET analyzer checks for SDK-style and legacy project files. |
| `staticAnalysis.ecosystems.dotnet.projectFilePattern` | String | `'*.csproj'` | File name wildcard used to find .NET projects. |
| `staticAnalysis.ecosystems.dotnet.buildPropsFile` | String | `'Directory.Build.props'` | MSBuild props file name read from repository ancestors and the project directory before the project file. |
| `staticAnalysis.ecosystems.dotnet.enableAnalyzersProperty` | String | `'EnableNETAnalyzers'` | MSBuild property that must not be false; must be true when the project does not target only .NET 5 or later. |
| `staticAnalysis.ecosystems.dotnet.analysisModeProperty` | String | `'AnalysisMode'` | MSBuild property checked against `acceptedAnalysisModes`. |
| `staticAnalysis.ecosystems.dotnet.analysisLevelProperty` | String | `'AnalysisLevel'` | SDK-style compound analysis level alternative, such as `latest-Recommended`. |
| `staticAnalysis.ecosystems.dotnet.legacyAnalysisLevelProperty` | String | `'EffectiveAnalysisLevel'` | Required non-blank property for legacy non-SDK project files, for example `9`. |
| `staticAnalysis.ecosystems.dotnet.acceptedAnalysisModes` | String or array of strings | `Recommended`, `All`, `AllEnabledByDefault` | Accepted `AnalysisMode` values and compound `AnalysisLevel` suffixes. |
| `staticAnalysis.ecosystems.dotnet.legacyAnalyzerPackage` | String | `'Microsoft.CodeAnalysis.NetAnalyzers'` | Analyzer NuGet package required for legacy project files through `PackageReference`, an `Analyzer` item or `packages.config`. |
| `staticAnalysis.ecosystems.dotnet.legacyPackageConfigFile` | String | `'packages.config'` | Legacy NuGet package file read from the project directory for analyzer package evidence. |
| `staticAnalysis.ecosystems.dotnet.requiredAnalyzerPackages` | String or array of strings | [`ALM4Dataverse.DataverseAnalyzers`](https://alm4dataverse.github.io/dataverse-analyzers/stable/getting-started/) | Dataverse analyzer packages every dotnet project must reference. Application entries append to the shared defaults; change the shared list in `alm-config-defaults.psd1` to alter the required packages. |

The shipped ecosystem defaults live in `alm-config-defaults.psd1` so forks can
change required packages, project patterns, MSBuild property names,
accepted analysis modes and analyzer package names for all applications, or disable one
ecosystem. Applications inherit those shared values; adding keys under
`staticAnalysis.ecosystems` in `alm-config.psd1` overrides scalar values and
appends array values. `staticAnalysis` is edited from **Advanced > Static analysis**
in guided setup and is reported as setup-managed. The CLI exposes `alm4d static-analysis show`
and `alm4d static-analysis set` for checks and exclusions; scalar overrides and
additional list entries can also be edited directly in `alm-config.psd1`.

#### What the BUILD check verifies

The check discovers `package.json` projects and files matching the dotnet
`projectFilePattern` while skipping dependency and output folders such as
`node_modules`, `dist`, `build`, `out`, `bin` and `obj`. Excluded patterns match
the repository-relative project directory (`'.'` for a root project).

For every detected npm project, all of these conditions must hold:

- `package.json` is a valid JSON object.
- The project, or a workspace ancestor `package.json` inside the repository,
  declares every `ecosystems.npm.requiredPackages` package.
- `package.json` defines the `ecosystems.npm.lintScriptName` script whose command
  matches `ecosystems.npm.lintScriptPattern`.
- The project has one of the `ecosystems.npm.eslintConfigFiles` files.
- The ESLint config imports `ecosystems.npm.presetImport`, which defaults to
  `@alm4dataverse/dataverse-analyzers`.

For every detected .NET project, BUILD combines MSBuild properties and package
references from ancestor `buildPropsFile` files (repository root down to the
project directory) and then the project file itself:

- Every required package in `ecosystems.dotnet.requiredAnalyzerPackages` must be
  referenced through `PackageReference`, an `Analyzer` item or `packages.config`.
  The shipped default is `ALM4Dataverse.DataverseAnalyzers`.
- **SDK-style projects** (a `Project` `Sdk` attribute, an `Sdk` element, or an
  `Import` with `Sdk`):
  - `EnableNETAnalyzers` must not be `false`. It must be `true` unless every
    configured `TargetFramework`/`TargetFrameworks` value is .NET 5 or later.
  - `AnalysisMode` must be one of `acceptedAnalysisModes`, or `AnalysisLevel` must
    end with `-Recommended`, `-All` or another accepted mode suffix.
- **Legacy non-SDK project files**, typically .NET Framework projects using the
  old project format:
  - `EffectiveAnalysisLevel` must be set to a non-blank value such as `9`.
  - `AnalysisMode` must be one of `acceptedAnalysisModes`.
  - `Microsoft.CodeAnalysis.NetAnalyzers` must be referenced through
    `PackageReference`, an `Analyzer` item, or `legacyPackageConfigFile`.

Install the npm preset in each npm project with
`npm install --save-dev eslint typescript @alm4dataverse/dataverse-analyzers` and
import it in the project's own `eslint.config.mjs` before any project-specific
overrides. Add `ALM4Dataverse.DataverseAnalyzers` to each .NET project or shared
`Directory.Build.props` as a private analyzer package reference.

When the check runs, BUILD reports each gap as an `ALM-100` to `ALM-114`
[configuration warning](configuration-warnings.md). Warnings link to their
documentation page and can be suppressed or escalated with the shared warning
controls.

The same project discovery and `staticAnalysis.exclude` patterns feed two
repository diagnostics reported by BUILD and guided setup: `ALM-115` and `ALM-116`
warn when detected npm or .NET projects do not appear to have tests, and `ALM-117`
warns when detected technologies have no enabled Dependabot or Renovate update
configuration. See [configuration warnings](configuration-warnings.md) for their
documentation links and suppression controls.

## Advanced - Fork Configuration

To customize this configuration in a custom fork, you can edit the `alm-config-defaults.psd1` file in the ALM4Dataverse repository root.

Fork configuration is merged with `alm-config.psd1` as follows:

- **Hashtables**: Merged recursively; the application repository's values override your fork defaults.
- **Arrays**: Default items first, followed by application items.
- **Other values**: The application value wins, including `$false`, `0` and empty strings, and when the two types differ.
- **`$null`**: A `$null` or missing value on either side keeps the other side's value, so an application can't clear a default by setting it to `$null`.
- There is no separately loaded `fork-almconfig.psd1` file.

This allows forks to add custom defaults that contribute custom config to each repo using the pipelines and without needing to make edits in each of those repos. For example, standard hook scripts can be added to extend ALM4Dataverse across every consuming repo. See the note above about `[alm]` placeholder allowing you to put the scripts in your fork of this repo.
