# Dataverse Requirement

`requiresDataverse` says whether every Power Platform environment in the repository includes
Dataverse. The default is `$true`.

## Configure in guided setup

Select **Configure Dataverse requirement** on the setup map, above **Choose branches and
environments**. Nothing is written until you apply.

![Dataverse requirement editor](screenshots/dataverse-requirement-editor.png)

### Choose Yes or No

- **Yes** is the default. Every configured Power Platform environment must include
  Dataverse. Setup lists Dataverse environments and configures Dataverse service
  accounts, application users, security roles and Azure DevOps service connections.
- **No** is for repositories whose Power Platform environments do not include Dataverse.
  Setup lists Power Platform environments, including environments without Dataverse,
  and stores each selected or manually entered environment ID as
  `POWER_PLATFORM_ENVIRONMENT_ID`. Service-account, Dataverse user, role and Azure DevOps
  service-connection steps are skipped.

Change this setting before configuring branch environments. If you change it after
configuring environments, reopen **Choose branches and environments** to review the
environment selections and required values.

## What changes with No

- EXPORT, BUILD and DEPLOY allow Dataverse-independent features: CMR apps,
  SharePoint PnP template sets, assets, and hooks that run around build, export or
  deployment. The shared `dataverseDependentModules` list in
  [`alm-config-defaults.psd1`](../../alm-config-defaults.psd1) names every module that
  requires Dataverse: `solutions`, `d365Apps`, `data`, `classicPowerPagesSites`,
  `modules`, `securityAssignments`, `usePackageDeployer` and the organization/Power
  Platform setting maps. Any non-empty value for a listed module is reported as warning
  [`ALM-044`](../config/warnings/alm-044-dataverse-dependent-settings-with-dataverse-disabled.md)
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
  ID resolution uses `POWER_PLATFORM_ENVIRONMENT_ID` (GitHub environment or
  repository variable, Azure DevOps variable group variable or GitLab environment-scoped
  project variable) instead of WhoAmI.
- Repositories with `requiresDataverse = $false` support Dataverse-independent
  features such as `cmrApps` for EXPORT, BUILD, DEPLOY, IMPORT and Environment Analysis
  without Dataverse. Environment Analysis compares build artifacts and reports
  Dataverse-backed surfaces that it cannot compare without a Dataverse environment.
  Azure DevOps pipelines and GitLab jobs for these repositories skip the Power Platform service
  connection and PAC installation; they authenticate from client-secret
  `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_CLIENT_SECRET` values stored in the
  environment variable group.

## Change the requirement from the CLI

The same setting is available without guided setup through the
[`dataverse-requirement` CLI commands](../cli/dataverse-requirement.md):

```powershell
./alm4d.ps1 dataverse-requirement show
./alm4d.ps1 dataverse-requirement set no --yes
```

The CLI validates the Boolean value and writes `requiresDataverse` to `alm-config.psd1`.
Commit the change, then run
[`./alm4d.ps1 setup --apply-config`](apply-committed-config.md) to regenerate workflows
and pipelines from committed configuration, or re-run guided setup to review environment
resources. When switching to **No**, reopen **Choose branches and environments** in
guided setup to review Power Platform environment selections and service connections.
Set the requirement back to `yes` before configuring Dataverse-dependent features.

## Related guides

- [Configure Copilot Managed Runtime apps](../usage/copilot-managed-runtime-apps.md) covers CMR apps, role assignment
  rules and CMR runtime versions. CMR apps work with either Dataverse requirement.
- [Dataverse and CMR environment values](dataverse-runtime-values.md) explains the
  per-environment values and when `POWER_PLATFORM_ENVIRONMENT_ID` is used.
- [Automated setup](automated-setup.md) covers the rest of the guided setup journey.
