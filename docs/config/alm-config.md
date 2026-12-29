# ALM Configuration (alm-config.psd1)

The `alm-config.psd1` file in your application repository configures Azure DevOps, GitHub Actions and GitLab CI. It defines solutions, configuration data, deployment assets, hooks, dependencies, import timeouts, build validation, and Solution Checker settings. Keep credentials out of this file. Reference [target value sources](../usage/environment-value-sources.md) for each environment.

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
| [Shared repository](../usage/updating.md) | [`repository`, `ref`](#setup-metadata-and-branch-environments) | [shared](../cli/shared.md), [version](../cli/version.md) | Verify the application pin after updating a copy. |
| [Choose branches and environments](../setup/automated-setup.md#2-configure-branches-and-environments) | [`branches`](#setup-metadata-and-branch-environments) | [branch](../cli/branch.md), [environment](../cli/environment.md) | Confirm where EXPORT writes and DEPLOY promotes. See ALM-034. |
| [Deployment strategy](github-secrets.md#approach-comparison) | [`GitHubDeploymentPromotionMode`](#settings-at-a-glance) and [`GitLabDeploymentPromotionMode`](#settings-at-a-glance) | [deployment](../cli/deployment.md) | Check actual reviewers separately from stage ordering. |
| [Authentication](../setup/authentication-options.md) | [Target credentials and roles](../concepts/responsibilities.md#access-and-approval) | [identity](../cli/identity.md) | Validate deployment and process-owner access separately. See ALM-035 to ALM-038. |
| [Environment values](../setup/dataverse-runtime-values.md) | [Target variables or secrets](../usage/environment-value-sources.md) | [value](../cli/value.md), [value-source](../cli/value-source.md) | Resolve connection IDs and environment variables before import. See ALM-030 to ALM-033. |
| [Organization settings](../setup/configuration-settings.md) | [`organizationSettings` and related maps](../setup/configuration-settings.md) | [setting](../cli/setting.md) | Check whether the change runs before or after deployment. |
| [Solutions](../setup/solutions-and-solution-checker.md) | [`solutions`](../setup/solutions-and-solution-checker.md#solution-settings) | [solution](../cli/solution.md) | Check the order, package type and unmanaged cleanup mode. |
| [Component mappings](../setup/component-mappings.md) | [`mappings`, `codeApps`, `codeSites`](../setup/component-mappings.md) | [solution mapping](../cli/solution.md), [scaffold](../cli/scaffold.md) | Inspect packaged output. See ALM-001, ALM-040 and ALM-041. |
| [Plug-in managed identities](../usage/managed-identities.md) | [`managedIdentities`](../setup/solutions-and-solution-checker.md#solution-settings) | [solution options](../cli/solution.md) | Verify binding and federation after import. See ALM-005 to ALM-016. |
| [Solution Checker](../setup/solutions-and-solution-checker.md) | [`solutionCheck`](../setup/solutions-and-solution-checker.md#solution-checker) | [solution-check](../cli/solution-check.md) | Check the optional package analysis result and severity threshold. |
| [Build validation](../usage/building-releases.md#build-validation) | [Branch `buildValidation`](../usage/building-releases.md#optional-baseline-release) | [branch](../cli/branch.md) | Confirm the validation target and retained baseline before BUILD writes. |
| [Static analysis](../setup/static-analysis.md) | [`staticAnalysis.ecosystems`](../setup/static-analysis.md) | [static-analysis](../cli/static-analysis.md) | BUILD checks declarations. Run the analyzers in your project. See ALM-100 to ALM-114. |
| [Warnings](../setup/advanced-settings.md#warning-suppressions-and-error-level-warnings) | [`warningSuppressions`, `warningErrors`](configuration-warnings.md) | [warning](../cli/warning.md) | Errors override suppressions. Review the ID and scope. |
| [Browser tests](../usage/adding-ui-tests.md) | [`playwright`](../usage/adding-ui-tests.md) | [playwright](../cli/playwright.md) | Check selected accounts, targets and stages. See ALM-020 to ALM-026. |
| [Deployment assurance (PREVIEW)](../usage/deployment-assurance.md) | [`deploymentAssurance`](../usage/deployment-assurance.md) | [assurance](../cli/assurance.md) | Preflight, verification and backup are separate opt-ins. |
| [Configuration data](../usage/versioning-configuration-data.md) | [`data`, `dataJobs`](../usage/versioning-configuration-data.md) | [data](../cli/data.md) | Verify keys, dependencies and removal behavior. |
| [Assets and hooks](../usage/writing-hooks.md) | [`assets`](../usage/writing-hooks.md#assets), [`hooks`](../usage/writing-hooks.md#hook-stages) | [asset](../cli/asset.md), [hook](../cli/hook.md) | Include the script in the build. Check retry behavior. |
| [Deployment order](../setup/deployment-ordering.md) | [`dependsOn`](../setup/deployment-ordering.md) | [Inspect configuration](../cli/config.md) | Check the effective plan in setup. A deployment strategy is not an item dependency. |
| [Security assignments](../usage/security-assignments.md) | [`securityAssignments`](../usage/security-assignments.md) | [Inspect configuration](../cli/config.md) | Verify principals and removals after deployment. See ALM-027 to ALM-029. |
| [Dynamics 365 apps](../setup/d365-apps.md) | [`d365Apps`](../setup/d365-apps.md) | [d365-app](../cli/d365-app.md) | Check required versions and installation time. |
| [Power Pages](../setup/classic-power-pages.md) | [`classicPowerPagesSites`](../setup/classic-power-pages.md#classic-power-pages-sites) or [solution code sites](../setup/classic-power-pages.md#power-pages-code-sites) | [classic-pages](../cli/classic-pages.md), [solution](../cli/solution.md) | Identify the site model before choosing an upload route. |
| [Dataverse requirement](../setup/dataverse-requirement.md) | [`requiresDataverse`](../setup/dataverse-requirement.md) | [dataverse-requirement](../cli/dataverse-requirement.md) | Confirm whether every Power Platform environment includes Dataverse. See ALM-044 when dependent settings remain configured. |
| [Copilot Managed Runtime (experimental)](../usage/copilot-managed-runtime-apps.md) | [`cmrApps`](../usage/copilot-managed-runtime-apps.md) | [cmr](../cli/cmr.md) | Check source metadata and target connections. See ALM-017 to ALM-019. |
| [Azure resources](../usage/adding-azure-resources.md) | [`modules`](../usage/adding-azure-resources.md#configure-a-module) | [infrastructure-module](../cli/infrastructure-module.md) | Verify scope and Terraform state before automatic apply. |
| [SharePoint](../usage/sharepoint-pnp-templates.md) | [`sharepointpnp`](../usage/sharepoint-pnp-templates.md) | [sharepoint](../cli/sharepoint.md) | Confirm the site grant and which content can change. |
| [Fabric and Power BI](../usage/powerbi-fabric.md) | [`fabric.workspaces`](../usage/powerbi-fabric.md) | [fabric](../cli/fabric.md) | Check workspace, parameters and removal scope. |
| [Runners](../setup/advanced-settings.md#job-runners) and [dependencies](../setup/runtime-dependencies.md) | [`runner`](../setup/advanced-settings.md#job-runners), [tool versions](../setup/runtime-dependencies.md) | [runner](../cli/runner.md), [runtime](../cli/runtime.md) | Check resolved versions, time limits and ALM-003 or ALM-039. |
| [Build and export tuning](../setup/build-export-tuning.md) | [`build`, `export`, `buildVersion`](#settings-at-a-glance) | [tuning](../cli/tuning.md) | Check parallelism and version rules before changing them. |
| [Package Deployer preview](../setup/build-export-tuning.md#package-deployer-preview) | [`usePackageDeployer`](../setup/build-export-tuning.md#package-deployer-preview) | [tuning](../cli/tuning.md) | Preview only. Resolve ALM-118 and ALM-119 warnings before enabling it. |
| [Build workarounds](../setup/build-export-tuning.md#build-concurrency-workarounds-and-version-collision-guard) | [`workarounds`](../setup/build-export-tuning.md#agent-file-attachment-workaround) | [workaround](../cli/workaround.md) | Confirm the PAC CLI issue and compare the workaround's effect before changing it. |
| [Cloud selection](../setup/platform-limitations.md) | [`cloud`](../setup/platform-limitations.md#cloud-selection) | [cloud](../cli/cloud.md) | Check endpoint selection and tested support separately. |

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

## Settings At A Glance

| Setting | Type | Default or template value |
| --- | --- | --- |
| `solutions` | Array of hashtables | Empty in the template; list solutions in dependency order. Each entry can set `mappings`, `codeApps`, `codeSites`, `managedIdentities`, `deployUnmanaged` and other per-solution options. |
| `classicPowerPagesSites` | Array of hashtables | Absent in the template; Power Pages sites exchanged with `pac pages`. See [Classic Power Pages sites](../setup/classic-power-pages.md#classic-power-pages-sites). |
| `modules` | Array of hashtables | Empty; optional Bicep/Terraform modules whose parameters are populated from environment variables during BUILD and deployment. Modules accept optional `dependsOn`. |
| `d365Apps` | Array of hashtables | Empty; optional Dynamics 365 app minimum versions, exported from DEV and enforced before deployment. |
| `buildVersion` | Hashtable | Shared default is `'1.0'`; optional MAJOR.MINOR override and full-branch overrides. |
| `export` | Hashtable | Up to two concurrent package exports; a shared limit of four operations with version updates. |
| `build` | Hashtable | Parallel code app/site builds, build commands and packing (two at a time); version collision guard enabled. |
| `usePackageDeployer` | Boolean | `$false`; preview opt-in that adds a Package Deployer package to BUILD artifacts and deploys managed solutions with `pac package deploy`. |
| `workarounds` | Hashtable | Upstream-defect workarounds enabled by default; `agentFileAttachmentPaths = $true` repairs PAC CLI decoded agent attachment names. |
| `data` | Array of table-name strings or hashtables | Empty in the template; configuration data entries. See [Version configuration data](../usage/versioning-configuration-data.md). |
| `dataJobs` | Hashtable | `@{ maxParallel = 2 }`; maximum concurrent data jobs when entries declare `dependsOn`. |
| `securityAssignments` | Hashtable | Absent in the template; optional role, column security profile, and owner-team membership rules applied after data and the `postDeploy` hook. See [Security assignments](../usage/security-assignments.md). |
| `assets` | Array of paths | `@()` in the template; configured `data` folders are packaged automatically. The configured Playwright test folder is packaged automatically too. |
| `playwright` | Hashtable | Disabled by default; opt-in Playwright UI tests with per-environment account slots. See [Playwright UI tests](../usage/adding-ui-tests.md). |
| `deploymentAssurance` | Hashtable | `preflight = $false`, `verification = $false`, `backup.environments = @()`; opt-in preview preflight checks (also shown in COMPARE), built-in post-deployment verification and per-environment backup checkpoints. See [Deployment assurance](../usage/deployment-assurance.md). |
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
| `requiresDataverse` | Boolean | `$true`; set to `$false` for repositories whose Power Platform environments do not include Dataverse. See [Dataverse requirement](../setup/dataverse-requirement.md). |
| `dataverseDependentModules` | Array of setting names | Shared default only; lists the configuration modules rejected when `requiresDataverse` is `$false`. See [Dataverse requirement](../setup/dataverse-requirement.md). |
| `dataverseDependentPowerShellModules` | Array of module names | Shared default only; lists the `scriptDependencies` modules skipped when `requiresDataverse` is `$false`. See [PowerShell modules](../setup/runtime-dependencies.md#powershell-modules). |
| `cmrApps` | Array of app keys or hashtables | Empty; opt-in CMR apps to export, build and deploy. |
| `cmrCliVersion` | String | `'1.2.0'`; exact npm version, `''`/`'latest'` for latest stable, or `'prerelease'`. Floating selections resolve to an exact version in the BUILD lock file. |
| `cmrNodeVersion` | Major or exact version string | `'24.24.0'`; Node.js runtime for the CMR CLI, independent of `nodeVersion`. |
| `fabricCliVersion` | String | `'1.9.0'`; exact Fabric CLI (`ms-fabric-cli`) version, `''` for latest stable, or `'prerelease'`. Exact pins are recommended. |
| `fabric` | Hashtable | `@{ workspaces = @() }`; workspace-scoped Power BI and Fabric items. See [Power BI and Fabric workspaces](../usage/powerbi-fabric.md). |
| `importTimeoutSeconds` | Number of seconds | `10800` per solution import and D365 app installation operation, and for bounded parallel export, hook, operation-budget and configuration-data worker waits. |
| `provider` | String | Empty until setup; `GitHub`, `azDO` or `GitLab`. |
| `repository`, `ref` | Strings | Shared ALM4Dataverse repository and source ref used by generated workflows and pipelines. For GitLab, `repository` is the shared project path (`group/project` or nested groups). |
| `GitHubUseEnvironments` | Boolean | `$true`; use GitHub environments for credential scoping. |
| `GitHubDeploymentPromotionMode` | String | `'manual-gate-tag'`; or `'environment-approval'`. |
| `GitHubUseRepositoryVariablePrefix` | Boolean | `$true`; prefix repository-level variables by environment. |
| `GitHubUseImmutableWifSubject` | Boolean | `$false`; use immutable owner/repository IDs in GitHub OIDC subjects. |
| `GitLabDeploymentPromotionMode` | String | `'manual'`; or `'environment-approval'`. |
| `GitLabUseProtectedEnvironments` | Boolean | `$true`; protect GitLab deployment environments. |
| `azDOUseAlm4DataverseExtension` | Boolean | `$true`; use the ALM4Dataverse Azure DevOps extension. |
| `runner` | Hashtable | Optional platform defaults and per-job overrides; omitted settings retain current hosted-runner defaults. |
| `branches` | Hashtable keyed by branch name | Per-branch development, deployment, and BUILD-validation environment names. |
| `environmentValueSources` | Hashtable | Optional global and per-environment variable and secret sources. GitHub, Azure DevOps or GitLab storage is the default. |
| `branches.<branch>.buildValidation.baselineRelease` | String | `''`; no baseline for that branch. |
| `buildValidation.baselineRelease` | String | Legacy fallback for configurations without a branch-specific baseline. |
| `solutionCheck` | Hashtable | `enabled = $false` in the template. See [Solution Checker](../setup/solutions-and-solution-checker.md#solution-checker). |
| `warningSuppressions` | Array of hashtables | Optional scoped or global suppressions with a required justification; see [configuration warnings](configuration-warnings.md#suppressing-warnings). |
| `warningErrors` | Array of warning IDs | Optional documented warning IDs that fail BUILD as full errors instead of advisory warnings; see [configuration warnings](configuration-warnings.md#escalating-warnings-to-errors). |
| `staticAnalysis` | Hashtable | Editable in **Advanced > Static analysis** in guided setup; controls recommended static analysis checks and reports `ALM-100` to `ALM-114` configuration warnings when detected npm or dotnet projects do not use the defaults. |
| `sharepointpnp` | Hashtable | Optional SharePoint PnP template sets; site URLs are resolved from CI environment variables. |

## Setup Metadata and Branch Environments

The setup scripts store platform and repository-generation settings in
`alm-config.psd1`. They use these values to seed future edits and generate the
GitHub Actions workflow, Azure DevOps pipeline and GitLab CI pipeline files. GitHub,
Azure DevOps and GitLab share `provider`, `repository`, and `ref`; platform-specific
options remain flat and use the `GitHub`, `azDO` or `GitLab` prefix.

`repository` identifies the shared ALM4Dataverse source repository, not the
application repository. For GitHub it is an `owner/repository` name; for GitLab it is
a `group/project` path, including nested groups; for Azure DevOps it is the shared
repository name. `ref` is the shared source branch/ref.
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

For GitLab, `developmentEnvironment` must be `Dev-<branch>` and
`buildValidation.environmentName` must be `Build-<branch>`. The generated pipeline attaches
those convention names dynamically so one job can run for every configured branch. Setup
writes the convention names and rejects a different name.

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
`azDOUseAlm4DataverseExtension` instead of the GitHub-specific options. For GitLab,
set `provider = 'GitLab'`, use the shared project path in `repository`, set its branch
or tag in `ref`, and use `GitLabDeploymentPromotionMode` and
`GitLabUseProtectedEnvironments` instead of the GitHub-specific options. Do not put
credentials, tenant IDs, or environment URLs in this metadata; setup stores
credential values in the platform's environment configuration.

Setup uses `alm-config.psd1` as the source for shared-source settings, platform options,
branches, and environment mappings. It does not infer missing settings from existing
workflow or pipeline files. An existing repository without configured branches starts
with its default branch and empty environment mappings; configure those values in the
guided editor and commit the config before applying it.

Run `setup-github.ps1 -ApplyConfig`, `setup-azdo.ps1 -ApplyConfig` or
`setup-gitlab.ps1 -ApplyConfig` to regenerate and publish workflow and pipeline files
from the config committed on the repository's default branch. This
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

### Configuration ownership

Setup classifies every key present in `alm-config.psd1` before preview and Apply:

- **Setup-managed**: a guided editor writes the value, including the GitHub and GitLab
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
setup edit cannot silently drop them. GitLab APPLY-CONFIG preserves committed
`solutionCheck.enabled` and branch `buildValidation.baselineRelease` values while
regenerating `.gitlab-ci.yml` and configuration metadata.

<a id="organization-settings"></a>

## Advanced Fork Configuration

To customize this configuration in a custom fork, you can edit the `alm-config-defaults.psd1` file in the ALM4Dataverse repository root.

Fork configuration is merged with `alm-config.psd1` as follows:

- **Hashtables**: Merged recursively; the application repository's values override your fork defaults.
- **Arrays**: Default items first, followed by application items.
- **Other values**: The application value wins, including `$false`, `0` and empty strings, and when the two types differ.
- **`$null`**: A `$null` or missing value on either side keeps the other side's value, so an application can't clear a default by setting it to `$null`.
- There is no separately loaded `fork-almconfig.psd1` file.

This allows forks to add custom defaults that contribute custom config to each repo using the pipelines and without needing to make edits in each of those repos. For example, standard hook scripts can be added to extend ALM4Dataverse across every consuming repo. See the note above about `[alm]` placeholder allowing you to put the scripts in your fork of this repo.
