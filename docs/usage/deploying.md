# Deploying

Use DEPLOY to promote a successful build without rebuilding it. [Choose the exact run](#choose-a-build-and-target) or [check whether a retry is safe](#retry-redeploy-and-recovery).

```mermaid
flowchart LR
    B[Selected successful BUILD] --> T[Test with target settings]
    T --> V[Verify the result]
    V --> G{Production decision}
    G -->|Approved| P[Same build with production settings]
    G -->|Rejected| H[Hold release]
```

On GitHub Actions, the `build-run-name` selector accepts an exact Release tag, BUILD name, or
numeric BUILD run ID. The matching Release assets are preferred, with the BUILD
Actions artifact as fallback.

On GitHub Actions with `environment-approval`, BUILD dispatches the deployment
workflow with the exact Release/build identity. In `manual-gate-tag` mode, an
operator starts deployment from Actions. Azure DevOps continues to use its
selected pipeline resource artifact.

Before promoting a build, see [Quality And Validation](quality-and-validation.md) for
the checks that happen in setup, BUILD, before deployment, and after deployment.

> [!NOTE]
> Build versions and Git tags retain their branch suffix; there is no separate
> stable build promotion step.

The diagram shows a release policy, not a promise that your platform enforces it. [Decide what approval must prove](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/approvals-and-promotion/) and check the actual rules on each target.

## Before You Deploy

> [!WARNING]
> **PREVIEW:** Environment Analysis is a preview feature. Results could be incomplete
> or incorrect. Verify important findings in the target environment before making
> deployment decisions.

### Pre-Deployment Checklist

1. Select a successful build from the intended source branch and record its exact identity.
2. Verify target credentials, connections, Dataverse values, and the process-owner UPN. Connections and users must already exist.
3. Review solution removals, data migrations, organization settings, Dynamics 365 app installs or upgrades, and other hooks in that build. App package installation cannot be rolled back; managed deployments [overwrite most unmanaged changes](#unmanaged-changes-in-the-target) to the components they contain, and upgrades can remove components and data.
4. Check that no other import is still running against the target and that approval/concurrency controls are configured.
5. Take or confirm the appropriate environment backup and test a recovery plan for production changes.

> [!NOTE]
> Changing source configuration after BUILD does not change an existing package. Build
> a new release to change its solutions, hooks, defaults, or dependencies. Runtime target
> settings remain external and can change the effect of redeploying the same package.

For a read-only comparison of an environment with the last deployed build and a
proposed build, run `COMPARE` in GitHub Actions or Azure Pipelines. Scheduled analysis
is off by default; when enabled during setup, `COMPARE` runs daily only for the
branch/environment pairs opted in. It can also be started manually for any configured
branch and environment. The proposed build is the latest successful build for the
selected branch. The report shows differences from the last deployment, when available,
and possible changes in the proposed build. A `COMPARE` run fails when confirmed drift
is found, but it does not change the environment or gate separate DEPLOY runs. See the
[environment analysis reference](../config/pipelines.md#environment-analysis).

If [Playwright UI tests](../config/alm-config.md#playwright-ui-tests) are enabled for
this environment, `preDeploy` tests run after the `preDeploy` hook and before any
solution import. `postDeploy` tests run after post-deploy settings. A failure stops the
deployment when `failOperation` is `$true`. The report lists the test configuration as
configured items that are not run by Environment Analysis.

### Review the Environment Analysis Report

Open the `COMPARE` run in GitHub Actions or Azure Pipelines, or start a manual run for
a specific branch and environment. The report compares the proposed build with the build
last deployed there, if one is recorded, and separates **Environment drift** from
**Deployment impact**. Neither section simulates deployment, and areas the report cannot
compare are marked **Partially assessed** or **Not assessed** rather than omitted. The
full report anatomy, a sample report and per-surface coverage are in
[Environment Analysis](environment-analysis.md).

## Choose A Build And Target

Decide [how often to release and who admits a change](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/release-cadence-and-feature-flags/) first. Then promote the same build every time.

**Azure DevOps:** open the branch's DEPLOY pipeline and choose **Run pipeline**. In
**Resources**, select the `build` resource's exact successful BUILD run. Select applicable
stages if needed, run, and complete any configured approvals. The default pipeline
resource trigger also starts DEPLOY after a matching branch BUILD.

**GitHub Actions:** open the branch's DEPLOY workflow and choose **Run workflow**.
Select the branch and enter `build-run-name` as a Release tag, exact BUILD name, or numeric
BUILD run ID. Blank selects the latest successful build, which may change between manual
promotions. Use an explicit identity when promoting or redeploying.

| GitHub mode | First stage | Later stages | Manual selection |
| --- | --- | --- | --- |
| `environment-approval` | Automatic build dispatch | Chain after success and configured environment protection checks | Empty `target-environment` starts from stage one; a named target selects that stage. |
| `manual-gate-tag` | Manual | Separate manual run per stage; checks predecessor tag for the same build | `target-environment` is required. |

Approval mode does not itself create an approval rule. Without configured protection,
stages run automatically. Gate-tag mode records prior success; it does not require an
independent reviewer. Configure [GitHub deployment modes](../setup/github-manual-setup.md#deployment-configuration)
and [platform plan restrictions](../setup/github-manual-setup.md#github-licence-limitations) deliberately.

### Change the target list

In guided setup, edit **Choose branches and environments**. Add targets in promotion order to the relevant branch. If editing `alm-config.psd1` directly, change `branches.<branch>.deploymentEnvironments`. Don't edit the generated stage list: regeneration can replace it.

1. Provision identities, connections, permissions and target values. On Azure DevOps, verify the [service connection](../config/azdo-environment-service-connection.md), [variable group](../config/azdo-environment-variable-group.md), approval and exclusive lock. On GitHub, check [variables, secrets and protection](../setup/github-variables.md), including explicit secret mappings.
2. Preview and apply through setup. For a committed configuration change, [regenerate with APPLY-CONFIG](../setup/apply-committed-config.md). This doesn't provision resources. On GitHub, follow the workflow replacement instructions if the built-in token couldn't write the files.
3. Review and merge the generated changes. Compare the deployed branch, stages and external checks with the agreed order. Rehearse a refused approval. An exclusive lock serializes competing runs; it doesn't approve them or stop other writers.

## Monitor A Deployment

**Azure DevOps:**

1) Navigate to the **Pipelines** area of your AzDO project.
2) Select the **All** tab and navigate to the folder with the same name as your repo.
3) Select the `DEPLOY-<branchname>` pipeline and then select an instance of the job.
4) Each environment is displayed as a **Stage** with a status showing which one is currently active.
5) If the stage is pending approval, an approval request is shown. The configured approvers must approve before deployment starts.
6) Once approved, the deployment stage starts. Select the stage to follow progress and check it completes successfully.

**GitHub Actions:**

1) Navigate to the **Actions** tab of your repository.
2) Select the **DEPLOY-main** (or your branch) workflow from the left panel.
3) Select the running workflow run. Each deployment stage is shown as a job.
4) If an environment has required reviewers configured, a review request is shown. Approvers must approve before the stage runs.
5) Select a job to follow its progress and check it completes successfully.

In Azure DevOps and GitHub approval mode, a successful stage allows the next configured
stage to start, subject to checks. In GitHub manual gate-tag mode, start the next stage
separately with the same build identity.

> [!WARNING]
> Before retrying a failed stage, inspect its logs and Dataverse solution history. A
> timeout or cancellation may leave an import running server-side. Hooks may already
> have partially changed data; repeated execution must be safe.

## Optional Package Deployer Preview

Package Deployer integration is a **PREVIEW** feature. Some ALM4Dataverse features or
deployment scenarios may not work with it or may behave differently. Test the workflows,
hooks, settings and data you rely on in a non-production environment before enabling it
for production.

To opt in, set the top-level `usePackageDeployer = $true` in the root `alm-config.psd1`
(or use **Advanced > Build concurrency, workarounds and version collision guard** in
guided setup) and run BUILD. It defaults to `$false`. For the standard managed deployment
path, DEPLOY then uses `ALM4Dataverse.PackageDeployer.pdpkg.zip` from the build artifacts
with `pac package deploy`. Inside the package, the normal script-based deployment runs
the configured settings, hooks, data, assets, code apps, Power Pages, security
assignments, CMR, SharePoint PnP, Fabric, assurance and verification behavior. Outputs
such as deployment receipts and Playwright reports are copied back to the outer artifact
directory for upload.

- Package Deployer BUILD and DEPLOY require Windows runners. The package project
  targets .NET Framework 4.7.2, the packaged deployment script requires PowerShell 7
  (`pwsh.exe`) on `PATH`, and `pac package deploy` requires PAC's Windows MSI launcher.
  BUILD and managed DEPLOY stop with a clear Windows requirement on other operating
  systems. Package Deployer deployment applies only to `DEPLOY` operations.
- `setup-github.ps1` generates `windows-latest` BUILD and DEPLOY jobs when
  `usePackageDeployer` is enabled and no explicit runner override is configured. Rerun
  setup or `-ApplyConfig` after enabling the setting to regenerate existing workflows.
  Manually maintained workflows and Azure DevOps pipelines must use Windows agents for
  both stages. IMPORT never uses Package Deployer, so its runner is unaffected.
- `IMPORT` always uses the script-based deployment path and skips Package Deployer
  package generation even when `usePackageDeployer` is enabled; its runner is therefore
  unaffected. `UseUnmanagedSolutions` and solutions with `deployUnmanaged = $true` use
  the script-based deployment path. Guided setup and BUILD emit
  [ALM-119](../config/warnings/alm-119-package-deployer-limitation.md) for unmanaged
  solution fallback, a missing solution, the unsupported `'prerelease'` PAC selector and
  BUILD/DEPLOY job containers.
- Guided setup and BUILD emit
  [ALM-118](../config/warnings/alm-118-package-deployer-runner.md) when a BUILD or DEPLOY
  runner is not Windows or cannot be confirmed as Windows from its labels, image or
  demand. The generated GitHub jobs use `windows-latest` and Azure DevOps defaults to
  `windows-2022` when no runner is configured.
- Environment Analysis reports Package Deployer lifecycle behavior as **not assessed**
  in **Other configured items**; it still compares the solution packages.

See [Package Deployer preview](../config/alm-config.md#package-deployer-preview) for
configuration, artifact and compatibility details.

### Deploy A Package As A Customer Or External Recipient

Use this section when a BUILD artifact is handed to another team or customer who does
not use ALM4Dataverse. When `usePackageDeployer = $true`, BUILD writes three recipient
files beside `ALM4Dataverse.PackageDeployer.pdpkg.zip`:

- `Deploy-Package.ps1` - the supported wrapper script. It validates a friendly JSON
  context file, authenticates a temporary PAC profile with `DefaultAzureCredential`
  (showing the detected Azure login, falling back to the Azure CLI `az login` prompt
  when needed in interactive sessions), passes the values into the package through
  environment variables, runs `pac package deploy`, writes receipts and test reports to
  a stable `deployment-output` folder, and restores the original PAC auth and token
  state afterwards.
- `deployment-context.example.json` — an editable template containing the exact keys this
  build needs, including each configured solution's service-account key, every connection
  reference and Dataverse environment variable found in the packaged solutions, and the
  feature variables derived from the current configuration.
- `DEPLOY.md` — a self-contained handout generated from the current build. It lists the
  packaged solutions and the exact required values, explains how to fill the JSON file,
  where to keep secrets out of the file, how to run the wrapper, what the package does
  not roll back, and where outputs appear.

The generated guide reads the packaged managed solution `customizations.xml` to name
connection references and environment-variable definitions explicitly. It does not rely
on generic naming patterns. Feature variables are included when the build uses them:
Fabric workspace IDs and `parameter.yml` `$ENV:` tokens, SharePoint site URLs, CMR
connection-reference JSON and placeholders, Playwright account slots, infrastructure
module scope and parameter variables, managed-identity placeholders and variables
referenced by hook scripts. Sensitive values are listed separately and appear in the
example as `${env:NAME}` references so the value can stay in the recipient's process
environment.

> [!WARNING]
> The package changes the target environment directly and is not transactional. Test in
> a non-production environment first, confirm the target URL and context values belong to
> the intended target, and make sure no other solution import is running.

The recipient needs a Windows computer with PowerShell 7 (`pwsh`), Power Platform CLI
installed with its Windows installer, an Azure identity available to
`DefaultAzureCredential` (or Azure CLI installed for the `az login` prompt), network
access, and permission to import the packaged solutions and use the configured
features. For example, sign in with Azure CLI first:

```powershell
az login
```

The wrapper tries `DefaultAzureCredential` first and reports the detected Azure login.
That supports Azure CLI sign-in, environment credentials, managed identity and other
non-interactive Azure credentials without a prompt. If no non-interactive credential is
available and the session is interactive, the wrapper shows the error, opens Azure CLI's
interactive sign-in prompt (`az login`) and retries; it then creates a temporary PAC
profile from the detected Azure identity, uses it for the deployment, and restores the
original PAC auth and token state afterwards. In CI environments or when
`-NonInteractive` is supplied, the wrapper uses only non-interactive credential types
and fails clearly instead of prompting. The recipient does not sign in to Power Platform
CLI separately. The Azure CLI sign-in also supplies `DefaultAzureCredential` for other
Azure-backed features in the package; features listed under **Additional access
requirements** in the generated guide may still need their own identity or federation
configuration.

The recipient then copies `deployment-context.example.json` to
`deployment-context.json`, replaces the placeholder values, and runs:

```powershell
pwsh .\Deploy-Package.ps1 -ContextFile .\deployment-context.json
```

`pwsh .\Deploy-Package.ps1 -Help` lists the optional overrides. The wrapper accepts
`-EnvironmentUrl`, `-TargetName`, `-ServiceAccountUpn`, `-OutputPath`, `-PackageRoot`,
`-Operation` and `-NonInteractive` overrides. `targetName` is optional for ordinary
deployment and defaults to the host name from `environmentUrl`. If no interactive prompt
is wanted or available, configure `DefaultAzureCredential` first, for example with
`az login` or service principal environment variables, or pass `-NonInteractive`. The
wrapper does not start the deployment when authentication fails and removes any
temporary PAC profile left behind by the failed sign-in.

For a package that must work without internal environment names, the package author
should also:

- Keep the repository on the managed deployment path; unmanaged solutions require the
  script deployment path.
- Use `_ALL_` Fabric parameter mappings and a `*` classic Power Pages deployment profile
  where target-independent values are possible.
- Review the **Target name** section of the generated `DEPLOY.md`. Features such as
  backup checkpoints, security-assignment exclusions, Playwright environment selection
  and Fabric environment keys use `targetName`; supply it in the context file when the
  recipient must match a configured value.
- Test the artifact using the generated context file and wrapper before distributing it.
  Secrets should be supplied only through environment variables referenced with
  `${env:NAME}` or already present in the recipient's process environment.

### Advanced: Deploy A Downloaded Package With The Standard PAC Command

Use the wrapper above for normal recipient deployments. The standard PAC command remains
available for troubleshooting or custom automation and still requires a separate PAC
sign-in. A downloaded BUILD artifact contains the locked PowerShell runtime,
`alm-config.psd1`, solutions, assets, hooks and other packaged deployment inputs. It runs the normal
deployment sequence inside the package, including settings, hooks, data, code apps,
Power Pages, security assignments, CMR, SharePoint PnP, Fabric, assurance and
verification when those features are configured. It changes the target environment
directly and is not transactional, so test in a non-production environment first and
confirm that the build and settings belong to the intended target.

#### Prepare The Windows Host

1. On GitHub Actions, download `artifacts.zip` from the successful BUILD run's Actions
   artifacts or prerelease Release and expand it. On Azure DevOps, download the BUILD
   pipeline's `artifacts` artifact and expand it. Confirm the expanded artifact root
   contains `ALM4Dataverse.PackageDeployer.pdpkg.zip`, `alm-config.psd1` and `alm\`.
2. Use a Windows host with PowerShell 7 (`pwsh.exe`) on `PATH`, PAC installed with the
   Windows MSI launcher (not the .NET tool build), and access to the target environment.
   The package runs its bundled dependency setup, restores preserved PowerShell module
   assemblies and executes the packaged deployment script. The host needs network
   access to restore those dependencies.
3. Authenticate PAC as an identity that can import solutions and use the configured
   features in the target environment. For example:

   ```powershell
   pac auth create --environment 'https://<your-environment>.crm.dynamics.com'
   ```

4. For features that need Azure API access, provide an Azure identity as described in
   [Supply Settings And Feature Context](#supply-settings-and-feature-context). Bicep and
   Terraform modules also need an Azure CLI or Terraform sign-in; the package installs
   the configured infrastructure and Fabric tools, but it does not create a sign-in for
   you.
5. When Playwright UI tests are enabled, the package installs the configured
   `nodeVersion` and npm as part of its dependency setup. No separate Node.js
   installation is required.

#### Supply Settings And Feature Context

There are two ways to supply target context:

- **Shell environment variables:** Any environment variable set before running `pac` is
  inherited by the packaged deployment script. Use this for secret values and for
  values that contain the `|` separator.
- **`--settings`:** Pass one quoted, pipe-separated list of `name=value` entries. Each
  entry becomes an environment variable in the packaged deployment script. A
  `--settings` entry overrides the same-named shell variable. Keep secrets out of the
  command line; set them in the shell environment instead.

Set `ALM4DATAVERSE_OUTER_ARTIFACTS_PATH` as a shell environment variable to the expanded
artifact root. The package then copies `deployment-receipts`, `playwright-report` and
`playwright-results` back to that directory. It must be set in the shell, not only in
`--settings`, because the package reads it before starting the packaged deployment script.
`--settings` entries are passed to that script.

The default packaged operation is `DEPLOY`. To run the package as a BUILD validation
deployment instead, pass `ALM4DATAVERSE_PACKAGE_OPERATION=BUILD_VALIDATION` through
`--settings`.

From the expanded artifact root, supply the values needed for the build:

```powershell
$env:ALM_ENVIRONMENT_NAME = 'TEST'
$env:ALM4DATAVERSE_OUTER_ARTIFACTS_PATH = (Get-Location).Path
$env:AZURE_CLIENT_ID = '<client-id>'
$env:AZURE_TENANT_ID = '<tenant-id>'
$env:AZURE_CLIENT_SECRET = '<client-secret>'

pac package deploy `
  --package .\ALM4Dataverse.PackageDeployer.pdpkg.zip `
  --environment 'https://<your-environment>.crm.dynamics.com' `
  --logConsole `
  --settings 'ALM_ENVIRONMENT_NAME=TEST|DataverseServiceAccountUpn=<service-account-upn>|DataverseConnRef_<schema-name>=<connection-id>|DataverseEnvVar_<schema-name>=<value>'
```

Omit entries that the build does not need. Use the shell instead of the command line
for environment-variable secrets, connection IDs and other sensitive values. Non-Windows
hosts and the .NET tool build of PAC do not support `pac package deploy` for Dataverse
packages.

The following values are required or commonly used:

| Value | What to provide | Used by |
| --- | --- | --- |
| `--environment` | Target Dataverse URL. The package receives it as `DATAVERSE_URL`. It must match the environment PAC is authenticated to. | All Dataverse deployment steps. |
| `DataverseServiceAccountUpn` | UPN of the existing enabled user that owns and activates processes. If a solution sets `serviceAccountUpnConfigKey`, provide that key name and value instead; deployment reads the uppercased key. Values must be valid UPNs without surrounding whitespace. | Process ownership and activation for each configured solution. |
| `DataverseConnRef_<schema-name>` | Connection ID in the target environment for each connection reference. You can supply a single JSON object in `DATAVERSE_CONNECTION_REFS` instead; JSON values override matching prefixed entries. The legacy `DATAVERSE_CONN_REFS` alias is accepted when the canonical name is empty. | Connection references. Connections must already exist. |
| `DataverseEnvVar_<schema-name>` | Value for each Dataverse environment-variable definition, including sensitive values. | Dataverse environment variables. |
| `ALM_ENVIRONMENT_NAME` | Optional target name for environment-specific features. In package deployment, when it is not supplied, the target Dataverse host name from `--environment` is used automatically. Supply the configured name when Fabric `parameter.yml` keys, assurance backup environments, security-assignment exclusions, classic Power Pages deployment profiles, Playwright environment selection or CMR `$(ALM_ENVIRONMENT_NAME)` placeholders need a specific value. | Validation, purpose-built target profiles and the features listed here. |
| Azure identity | `AZURE_CLIENT_ID` and `AZURE_TENANT_ID`, plus either `AZURE_CLIENT_SECRET` or a workload identity token file in `AZURE_FEDERATED_TOKEN_FILE` with `AZURE_AUTHORITY_HOST` (for public cloud, `https://login.microsoftonline.com/`). An Azure CLI sign-in can also supply the identity where a feature accepts `DefaultAzureCredential` or Azure CLI authentication. | Power Platform API features, Fabric, CMR, SharePoint PnP, managed identities, assurance backups and infrastructure modules. |
| Configuration placeholders | Values for any single-value or filtered `$(...)` environment placeholder used in configuration settings, `parameter.yml`, CMR metadata, deployment profiles or hooks. Supply them as shell variables or `--settings` entries. | General configuration, hooks and feature-specific templates. |

Feature-specific context needed when that feature is configured:

| Feature | Additional values and context |
| --- | --- |
| Dataverse solutions, activation, data, assets and hooks | Supply the base values above. Hooks run in the packaged environment with the default Dataverse connection, `DATAVERSE_URL` and the supplied environment variables. Provide every custom variable a hook reads, including a target-name variable if the hook needs to distinguish targets or operations; `$Context` does not include the target environment name or the DEPLOY/BUILD validation distinction. |
| Power Pages classic and code sites | Supply `ALM_ENVIRONMENT_NAME` to select a classic site's deployment profile. Values used as `${OS.VARIABLE_NAME}` in a deployment profile must also be present in the environment. Code sites use the authenticated PAC profile. |
| Code Apps | Solution-mode code apps need no extra values. `codeAppPublishMethod = 'pac'` uses the authenticated PAC profile and requires the identity to have the Power Platform API RBAC permissions described in [Code Apps](../config/alm-config.md#solutions). |
| Dynamics 365 apps and Power Platform settings | Supply the Azure identity values. The identity needs the Power Platform API permissions described in [Dynamics 365 apps](../config/alm-config.md#dynamics-365-apps) and [Organization and Power Platform settings](../config/alm-config.md#organization-and-power-platform-settings). |
| Bicep and Terraform modules | Supply every environment variable named by `scope.subscriptionId`, `scope.resourceGroup` and required `parameters`, plus any optional parameter variables you want to set. For Bicep, sign in to Azure CLI as the deployment identity. For Terraform, sign in with Azure CLI or supply the ARM credentials expected by the Terraform AzureRM configuration; the script maps `AZURE_TENANT_ID` to `ARM_TENANT_ID` and sets the module scope values. |
| SharePoint PnP templates | Supply the site URL variable for each set (default `SHAREPOINT_SITE_URL`) and a federation context: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, a refreshable `AZURE_FEDERATED_TOKEN_FILE` and `AZURE_AUTHORITY_HOST`. A client secret or interactive Azure CLI sign-in alone is not accepted by the SharePoint PnP connection check. |
| Power BI and Fabric workspaces | Supply `ALM_ENVIRONMENT_NAME`, the target workspace GUID variable named by each `workspaceIdEnvironmentVariable`, and the active `parameter.yml` `$ENV:` values. Supply the Azure identity values or sign in with Azure CLI; only the public cloud is currently tested for Fabric deployment. |
| CMR apps | Supply the Azure identity values, `CMR_CONNECTION_REF_<app-key>` JSON for source connections that use shared connections, and every `$(ENV_VAR)` placeholder used by the app's display name, role assignments, connection reference overrides, app settings or configuration files. `POWER_PLATFORM_ENVIRONMENT_ID` is not required because Package Deployer requires Dataverse and resolves the environment from the connected organization. |
| Security assignments | Supply the base values and, when `securityAssignments.excludeEnvironments` is configured, `ALM_ENVIRONMENT_NAME`. The referenced roles, teams, users and security profiles must already exist in the target. |
| Managed identities | Supply the values referenced by `managedIdentities[].applicationId` and optional `tenantId` placeholders (the tenant defaults to `AZURE_TENANT_ID`). Supply the Azure identity values for Power Platform environment resolution and FIC verification, or set `ALM_DATAVERSE_ENVIRONMENT_ID` to the target Power Platform environment GUID. `federatedCredentialCheck` also uses the authenticated PAC profile for its preview verification command. |
| Deployment assurance and preflight | Supply the Azure identity values for backup checkpoints and the base service-account and runtime values for preflight and verification. Set `ALM_ENVIRONMENT_NAME` so `deploymentAssurance.backup.environments` can match the target. Set `ALM4DATAVERSE_OUTER_ARTIFACTS_PATH` in the shell to copy receipts and summaries back to the expanded artifact root. |
| Playwright UI tests | Supply `ALM_ENVIRONMENT_NAME` so the target is selected, plus the account slot variables for the configured authentication method: `ALM_TEST_<SLOT>_USERNAME` and `ALM_TEST_<SLOT>_PASSWORD` with optional `ALM_TEST_<SLOT>_TOTP_SECRET`, or `ALM_TEST_<SLOT>_CERTIFICATE` with optional `ALM_TEST_<SLOT>_CERTIFICATE_PASSWORD`. The package installs the configured Node.js runtime. Set `ALM4DATAVERSE_OUTER_ARTIFACTS_PATH` in the shell to copy reports and results back. |

## Deployment Assurance And Preflight

Opt-in deployment assurance adds read-only preflight checks before any target change,
post-deployment verification afterwards, receipts published even on failure, and
optional backup checkpoints for DEPLOY. Preflight findings also appear in the
[Environment Analysis](environment-analysis.md) report when enabled, without creating a
deployment attempt. Behaviour, receipts and verification hooks are in
[Deployment assurance](deployment-assurance.md).

## Deployment Sequence

`DEPLOY`, `IMPORT`, and BUILD deployment validation run the same deployment sequence.
For managed `DEPLOY` and BUILD validation, the optional
[Package Deployer preview](#optional-package-deployer-preview) replaces the script path
with `pac package deploy` and runs the script sequence inside the package. `IMPORT`
always uses the script path and skips Package Deployer package generation. The
operations differ in their target and package selection: `DEPLOY` deploys the selected
build to a deployment environment, `IMPORT` builds from source and deploys unmanaged
packages to a development environment, and BUILD validation deploys to its validation
environment.
Optional item and hook [`dependsOn` dependencies](../config/alm-config.md#deployment-dependencies)
can move individual items or add dependency ordering to hooks without changing items
that keep their defaults. See
[deployment order concepts](../setup/deployment-ordering.md#concepts) for diagrams of
the default sequence and advanced overrides, and
[configure deployment order in guided setup](../setup/deployment-ordering.md).

1. **Wait for configured controls.** The workflow or pipeline waits for configured checks
   and approvals, such as the Azure DevOps exclusive lock and approval, or GitHub
   environment protection. Generated GitHub DEPLOY and BUILD validation jobs set a
   concurrency group per target environment with `cancel-in-progress: false`; generated
   Azure DevOps BUILD, EXPORT, IMPORT and DEPLOY stages declare `lockBehavior: sequential`
   and rely on the Exclusive lock check setup adds to each `Environment-<name>` variable
   group. Approval and concurrency remain separate controls.
2. **Resolve deployment assets.** GitHub Actions tries the matching Release's
   `artifacts.zip` first, then falls back to the selected BUILD Actions artifact. Azure
   DevOps downloads the selected BUILD pipeline artifact.
3. **Use the selected build's identity.** The deployment job name matches the release
   or build identity.
4. **Read environment settings.** Settings come from the configuration associated with
   the environment: the Azure DevOps variable group, GitHub environment values, or GitHub
   repository variables with optional environment prefixes. Secrets are selected
   explicitly in `secrets-json` or `secretVariables` and matched to the values each
   solution requires. Authentication inputs, configured service-account UPNs and
   runtime-value maps are validated before connecting or staging; missing or malformed
   values stop with no target change even when full preflight is disabled.
5. **Check Dynamics 365 app requirements and apply pre-deployment settings.** Configured
   Dynamics 365 app minimum versions are checked, and missing or older apps are installed
   or upgraded before other deployment changes. Configured pre-deployment organization
   and Power Platform settings are applied before `preDeploy`.
6. **Run `preDeploy` and deploy infrastructure modules.** Configured Bicep and Terraform
   modules deploy after `preDeploy` and before solution staging. BUILD validates local
   modules and packages their files; DEPLOY uses the locked Azure CLI, Bicep CLI and
   Terraform versions. A failed infrastructure deployment stops the release.
7. **Stage and deploy solutions in dependency order.** `preDeploy` runs before staging.
   The default is a managed package, or an unmanaged package when the solution sets
   `deployUnmanaged` or the operation is `IMPORT`. The table describes ALM4Dataverse's
   **managed deployment policy**, not a rule that Dataverse infers from the version
   number. Check for a newer installed version before promotion; don't assume a downgrade
   will work. EXPORT chooses the version change for you: removing something raises Minor, so
   DEPLOY upgrades. See [version increments](exporting-changes.md#version-increments).
   [Unmanaged imports](#unmanaged-imports) have different cleanup rules.

   | Target state | Deployment action |
   | --- | --- |
   | Solution is not installed | Imports the solution. |
   | Same version is installed | Skips the import. |
   | A different version is installed with the same Major.Minor | Applies an update. |
   | A different version is installed with a different Major.Minor | Stages the solution for upgrade. |
   | A pending upgrade exists for the same version | Skips staging the upgrade again. |
   | A pending, unmerged upgrade exists for a different version | Stops with an error and asks you to resolve the pending upgrade first. Apply it or remove it (which can lose data) before retrying; this is not automated because it can cause data loss. |

   Code Apps using the default `codeAppPublishMethod = 'solution'` are patched into the
   existing solution package before staging. Managed identity components are validated and
   their application and tenant IDs are replaced for the target environment before import;
   after import, deployment verifies the record, its component binding and the managed
   layer, then prints the federated identity credential values. See
   [Deploy plug-in managed identities](managed-identities.md).
8. **Run data migrations and apply staged upgrades.** Configured `dataMigrations` hooks
   run after staging and before upgrades apply. Use them for steps that need both the old
   and new components, such as moving data from an obsolete column into a new column.
   Solutions with a pending upgrade are then applied in reverse dependency order.
9. **Assign and activate processes.** Processes are assigned to the configured
   service-account user and activated. Custom per-solution owner keys can select
   different users.
10. **Publish customizations and Power Pages sites.** Deployment publishes all
    customizations after process activation. Classic Power Pages sites use the deployment
    profile mapped to the environment and apply the deletions recorded in
    `.portalconfig/manifest.yml`; code sites upload with `pac pages upload-code-site`.
    Configured sites upload sequentially, even when several are configured, so they do
    not race on the same environment and PAC profile; each upload is measured in the
    deployment phase timings. Code Apps using `codeAppPublishMethod = 'pac'` push built
    files after customizations are published. See
    [Power Pages sites](adding-dataverse-components.md#power-pages-sites).
11. **Deploy configuration data, SharePoint templates and Fabric workspaces.** Configured
    [`data`](versioning-configuration-data.md) records are created or updated, deletion
    markers are processed, configured SharePoint PnP template sets deploy, CMR apps
    deploy, and configured Power BI and Fabric workspaces deploy with the pinned Fabric
    CLI. See [Deploying Power BI and Fabric workspaces](powerbi-fabric.md).
12. **Run `postDeploy`, security assignments, and post-deployment settings.**
    `postDeploy` hooks run after data. Configured security assignments run after
    `postDeploy` and before post-deployment organization and Power Platform settings. Role,
    column security profile, and owner-team membership rules resolve users and teams in
    the target. Rules for one principal run in configured order; distinct principals can
    run in parallel. Environments matching `securityAssignments.excludeEnvironments` skip
    the step. See [Security assignments](security-assignments.md).
13. **Record deployment success.** The workflow or pipeline records success only after
    these steps complete. Azure DevOps updates the environment pointer; GitHub updates
    the environment pointer in both promotion modes and writes a per-build success gate
    only in `manual-gate-tag` mode.

> [!IMPORTANT]
> **Advanced: single-solution migrations.** A single solution uses `Auto` import mode,
> which can apply its upgrade before `dataMigrations`. The multi-solution staging window
> does not exist in that case. Plan a separate migration release if your migration requires
> components that the upgrade removes. See [hook ordering](../config/alm-config.md#hooks).

### Unmanaged changes in the target

Managed imports set Dataverse's overwrite option, so DEPLOY can remove a change somebody
made directly in the target. Find out what is there before you deploy, not afterwards.

| Situation | What DEPLOY does |
| --- | --- |
| Someone edited a component that is in the solution being imported | Overwrites or removes the direct edit. |
| The edit is to a form, site map, ribbon or app module | Dataverse merges these components, so the direct edit can survive. |
| Another managed solution sits on top of this one for that component | The option doesn't affect that component. |
| The edit is to a component outside the package | Leaves it alone. |
| The same solution version is already installed | Skips the import, so nothing is overwritten. |
| The solution is deployed unmanaged | Doesn't set the option. |

There is no setting to turn this off for managed deployments. Microsoft
[doesn't recommend the option](https://learn.microsoft.com/en-us/power-platform/alm/performance-recommendations)
as a routine answer to unmanaged changes, partly because it slows imports. Prevent the
changes instead:

1. Run [Environment Analysis](environment-analysis.md) (**PREVIEW**) and look for unmanaged
   customizations. Results may be incomplete or incorrect.
2. Copy anything worth keeping back into development and export it.
3. Block new changes with
   [`IsLockdownOfUnmanagedCustomizationEnabled`](adding-dataverse-components.md#organization-wide-settings).

See [why direct changes hide or lose fixes](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/artifacts/solution-layers-and-component-inclusion/)
for how to handle one you find.

### Unmanaged imports

For IMPORT and solutions deployed unmanaged, check `unmanagedCleanup` before running. `Remove` (default) unlinks missing components from the solution. `Delete` can also remove eligible unshared components from the environment. Review the planned changes, check `unmanaged-cleanup-report.json` and investigate failures before retrying. This isn't a general cleanup of unmanaged layers over managed solutions. See [solution options](../setup/solutions-and-solution-checker.md) and [IMPORT](importing-changes.md).

## Deployment Tags

See the [Git tag catalog](../config/git-tags.md) for all tag namespaces and
which workflows create or update them.

| Tag | Meaning |
| --- | --- |
| `v<major>.<minor>.<run>-<branch>` | Source build tag that identifies the source commit used by a numbered build. Characters invalid in Git refs are sanitized. |
| `deployed/<build-key>/<environment>` | GitHub success/gate tag for that build and target, created and checked only in `manual-gate-tag` mode. |
| `deployed/<environment>` | Movable annotated pointer to the last successfully deployed source commit and BUILD run; GitHub also records the Release tag and updates this pointer in both promotion modes. |
| `alm4dataverse/metadata/<release-tag>` | GitHub cleanup's durable identity record for a removed Release, not an asset backup. |

On both platforms the pointer tag is moved after deployment succeeds. GitHub creates the
annotated tag object once and then force-updates the existing ref in a single atomic API
call; a first deployment creates the ref when no pointer exists yet. Azure DevOps updates
the annotated tag locally and force-pushes the ref. Earlier changes to the pointer may
remain in the target alongside the new pointer, so inspect the target before retrying a
failed deployment.

> [!NOTE]
> **Advanced: deployment pointers.** These tags support
> [BUILD baseline selection](building-releases.md#optional-baseline-release).
> BUILD validation and IMPORT do not move them. Do not manually create gate tags to
> bypass a failed deployment, or move environment pointers without reconciling actual state.

`environment-approval` does not create or check per-build gate tags. Its environment
pointers are still needed for `@environment` BUILD validation baselines and to protect
currently deployed Releases from cleanup.

When upgrading from the old `<build-name>/deployed/<environment>` gate naming,
existing gates do not satisfy the new manual promotion checks. Rerun deployment of
the same build through the predecessor stages to record the new gates before promoting
it further, after checking that custom hooks are safe to repeat. Do not delete source
build tags to work around the old naming collision.

### Example: test passed but production timed out

Suppose production runs build 171 and the runner times out while importing build 184. The last successful production pointer still refers to 171. That tells you which deployment finished successfully, **not** which components are installed now.

Keep the exact run ID, check [solution history and active operations](troubleshooting.md#solution-import-upgrade-or-process-activation) and inspect any [deployment receipt](deployment-assurance.md#receipts-and-recovery). If the client stopped before publishing a receipt, use server history and destination records. Don't start a second writer. Once the import finishes, check which hooks ran and what they changed in other systems before choosing a retry. A later successful BUILD isn't a replacement for 184.

## Retry, Redeploy, And Recovery

Use the [recovery decision guide](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/recovery/) to choose between retry, forward fix and restore.

To retry, confirm the previous Dataverse operation has finished, resolve any pending
upgrade/conflict, and rerun the failed Azure DevOps stage or GitHub job/workflow with
the same build. If replaying a GitHub workflow manually, specify the target and exact
build rather than relying on the latest-successful default.

To redeploy a known build, select its retained artifact/Release through the same DEPLOY
process. Same-version solution imports may be skipped, but surrounding hooks, activation,
and publishing still run. Test custom hooks for repeatability and verify target settings
afterward; redeployment is not guaranteed to force reapplication of every setting.

> [!CAUTION]
> **An older build is not a guaranteed rollback.** Dataverse solution downgrades, component
> removal, unmanaged layers, and data migrations may prevent or invalidate reverse deployment.
> Use a tested forward-fix or environment restore strategy as appropriate. Retain the
> necessary build assets and backups; deployment tags alone cannot restore data.

After success, verify solution versions, connection references, environment values,
flow ownership/activation, hook results, and application behavior. A success tag records
completion of automation, not functional acceptance testing.
