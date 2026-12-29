# Package Deployer (PREVIEW)

Use Package Deployer when you must give a release to someone who won't run your workflow or pipeline, such as a
customer with their own administrators. Leave it off otherwise: the normal deployment does the same work with fewer
moving parts and doesn't need Windows runners.

Package Deployer integration is a **PREVIEW** feature. Some ALM4Dataverse features or
deployment scenarios may not work with it or may behave differently. Test the workflows,
hooks, settings and data you rely on in a non-production environment before enabling it
for production.

To opt in, turn it on in guided setup under **Advanced > Build concurrency, workarounds and version
collision guard**, or run `./alm4d.ps1 tuning set --use-package-deployer on`. Both set
`usePackageDeployer`, which defaults to `$false`. Then run BUILD. For the standard managed deployment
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
  both stages. GitLab uses the configured runner tags or image; the default `windows` tag
  must match a Windows runner. IMPORT never uses Package Deployer, so its runner is unaffected.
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
  demand. The generated GitHub jobs use `windows-latest`, Azure DevOps defaults to
  `windows-2022`, and GitLab defaults to the `windows` runner tag when no runner is configured.
- Environment Analysis reports Package Deployer lifecycle behavior as **not assessed**
  in **Other configured items**; it still compares the solution packages.

See [Package Deployer preview](../setup/build-export-tuning.md#package-deployer-preview) for
configuration, artifact and compatibility details.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | You must hand a release to somebody who won't run your workflow or pipeline. |
| Where is it in setup? | **Advanced > Build concurrency, workarounds and version collision guard** |
| Which setting is it? | `usePackageDeployer` |
| Which command? | [`tuning`](../cli/tuning.md) |
| What should you know first? | **Preview**, and off by default. BUILD and DEPLOY need Windows runners. |

## Deploy A Package As A Customer Or External Recipient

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

## Advanced: Deploy A Downloaded Package With The Standard PAC Command

Use the wrapper above for normal recipient deployments. The standard PAC command remains
available for troubleshooting or custom automation and still requires a separate PAC
sign-in. A downloaded BUILD artifact contains the locked PowerShell runtime,
`alm-config.psd1`, solutions, assets, hooks and other packaged deployment inputs. It runs the normal
deployment sequence inside the package, including settings, hooks, data, code apps,
Power Pages, security assignments, CMR, SharePoint PnP, Fabric, assurance and
verification when those features are configured. It changes the target environment
directly and is not transactional, so test in a non-production environment first and
confirm that the build and settings belong to the intended target.

### Prepare The Windows Host

1. On GitHub Actions, download `artifacts.zip` from the successful BUILD run's Actions
   artifacts or prerelease Release and expand it. On Azure DevOps, download the BUILD
   pipeline's `artifacts` artifact and expand it. On GitLab CI, download the BUILD job's
   `artifacts` artifact and expand it; its nested `artifacts/` directory becomes the
   deployment root when DEPLOY expands the archive. Confirm the expanded artifact root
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

### Supply Settings And Feature Context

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
| Code Apps | Solution-mode code apps need no extra values. `codeAppPublishMethod = 'pac'` uses the authenticated PAC profile and requires the identity to have the Power Platform API RBAC permissions described in [Code Apps](../setup/solutions-and-solution-checker.md#solution-settings). |
| Dynamics 365 apps and Power Platform settings | Supply the Azure identity values. The identity needs the Power Platform API permissions described in [Dynamics 365 apps](../setup/d365-apps.md) and [Organization and Power Platform settings](../setup/configuration-settings.md). |
| Bicep and Terraform modules | Supply every environment variable named by `scope.subscriptionId`, `scope.resourceGroup` and required `parameters`, plus any optional parameter variables you want to set. For Bicep, sign in to Azure CLI as the deployment identity. For Terraform, sign in with Azure CLI or supply the ARM credentials expected by the Terraform AzureRM configuration; the script maps `AZURE_TENANT_ID` to `ARM_TENANT_ID` and sets the module scope values. |
| SharePoint PnP templates | Supply the site URL variable for each set (default `SHAREPOINT_SITE_URL`) and a federation context: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, a refreshable `AZURE_FEDERATED_TOKEN_FILE` and `AZURE_AUTHORITY_HOST`. A client secret or interactive Azure CLI sign-in alone is not accepted by the SharePoint PnP connection check. |
| Power BI and Fabric workspaces | Supply `ALM_ENVIRONMENT_NAME`, the target workspace GUID variable named by each `workspaceIdEnvironmentVariable`, and the active `parameter.yml` `$ENV:` values. Supply the Azure identity values or sign in with Azure CLI; only the public cloud is currently tested for Fabric deployment. |
| CMR apps | Supply the Azure identity values, `CMR_CONNECTION_REF_<app-key>` JSON for source connections that use shared connections, and every `$(ENV_VAR)` placeholder used by the app's display name, role assignments, connection reference overrides, app settings or configuration files. `POWER_PLATFORM_ENVIRONMENT_ID` is not required because Package Deployer requires Dataverse and resolves the environment from the connected organization. |
| Security assignments | Supply the base values and, when `securityAssignments.excludeEnvironments` is configured, `ALM_ENVIRONMENT_NAME`. The referenced roles, teams, users and security profiles must already exist in the target. |
| Managed identities | Supply the values referenced by `managedIdentities[].applicationId` and optional `tenantId` placeholders (the tenant defaults to `AZURE_TENANT_ID`). Supply the Azure identity values for Power Platform environment resolution and FIC verification, or set `ALM_DATAVERSE_ENVIRONMENT_ID` to the target Power Platform environment GUID. `federatedCredentialCheck` also uses the authenticated PAC profile for its preview verification command. |
| Deployment assurance and preflight | Supply the Azure identity values for backup checkpoints and the base service-account and runtime values for preflight and verification. Set `ALM_ENVIRONMENT_NAME` so `deploymentAssurance.backup.environments` can match the target. Set `ALM4DATAVERSE_OUTER_ARTIFACTS_PATH` in the shell to copy receipts and summaries back to the expanded artifact root. |
| Playwright UI tests | Supply `ALM_ENVIRONMENT_NAME` so the target is selected, plus the account slot variables for the configured authentication method: `ALM_TEST_<SLOT>_USERNAME` and `ALM_TEST_<SLOT>_PASSWORD` with optional `ALM_TEST_<SLOT>_TOTP_SECRET`, or `ALM_TEST_<SLOT>_CERTIFICATE` with optional `ALM_TEST_<SLOT>_CERTIFICATE_PASSWORD`. The package installs the configured Node.js runtime. Set `ALM4DATAVERSE_OUTER_ARTIFACTS_PATH` in the shell to copy reports and results back. |
