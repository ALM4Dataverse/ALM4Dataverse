# Configure runtime and dependency versions in guided setup

Both platform choices in [automated setup](automated-setup.md) include an **Advanced**
step for the runtime versions and dependencies that jobs install: PAC CLI, Node.js,
Azure CLI, Bicep CLI, Terraform CLI, PowerShell modules and NuGet packages.

The step edits application overrides only. Values you leave unset inherit the shared
defaults in [`alm-config-defaults.psd1`](../../alm-config-defaults.psd1), so a shared
default change still reaches every repository that did not override it. Closing the step
without a change leaves the committed value in place, and nothing is written until setup
publishes the repository change. Applying a committed configuration uses the saved values
without opening the editor.

For the complete property rules, see
[script dependencies](../config/alm-config.md#script-dependencies),
[NuGet dependencies](../config/alm-config.md#nuget-dependencies),
[PAC CLI version](../config/alm-config.md#pac-cli-version) and
[`nodeVersion`](../config/alm-config.md#nodejs-for-code-apps).

> [!NOTE]
> The repository setting `requiresDataverse` is edited in the
> [Configure Dataverse requirement step](dataverse-requirement.md). The Copilot Managed
> Runtime settings `cmrApps`, `cmrCliVersion` and `cmrNodeVersion` are edited in the
> [Copilot Managed Runtime apps step](cmr.md). `fabric` and `fabricCliVersion` are
> edited in the [Power BI and Fabric workspaces step](fabric.md); `cloud` is edited by setup. Connection
> IDs and role assignment rules use the variables or secrets named by their
> configuration placeholders.
> CMR app automation uses the Power Platform API with the pipeline identity. Connection
> definitions come from the exported source app, while per-environment target connection
> IDs come from one `CMR_CONNECTION_REF_<app-key>` JSON variable per app. Role
> assignment rules are configured per app with actual
> platform role names and static values or `$(ENV_VAR)` placeholders. This has been
> validated on the public cloud. See
> [Copilot Managed Runtime Apps](../config/alm-config.md#copilot-managed-runtime-apps).

## Which Jobs Resolve Each Dependency

Every job reads the merged application and shared configuration. A build artifact's
dependency lock takes precedence over floating version selectors for later jobs.

| Dependency | Used by jobs | Runtime effect |
| --- | --- | --- |
| PAC CLI | BUILD, EXPORT, DEPLOY, IMPORT | Installs the Power Platform CLI. BUILD records the installed version in the build dependency lock. |
| Node.js | BUILD, IMPORT | Installed only when at least one solution configures code apps or Power Pages code sites. A major version accepts a compatible installed release or downloads the latest stable patch; an exact version pins it. |
| Azure CLI | BUILD and DEPLOY when infrastructure modules are configured | Selects the Azure CLI used for infrastructure deployment. |
| Bicep CLI | BUILD and DEPLOY when infrastructure modules are configured | Selects the Bicep CLI used for infrastructure deployment. |
| Terraform CLI | BUILD and DEPLOY when infrastructure modules are configured | Selects the Terraform CLI used for infrastructure deployment. |
| PowerShell modules | BUILD, EXPORT, DEPLOY, IMPORT | Installs configured PowerShell Gallery modules before jobs run. Shared default modules must remain at or above their required version. BUILD records the exact loaded versions in the dependency lock. |
| NuGet packages | BUILD, EXPORT, DEPLOY, IMPORT | Downloads exact package versions. Deployment and import load the assembly for filtered placeholders such as `$(NAME \| url_encode)` in organization settings values. |

## Open the Advanced step

Select **Advanced** on the setup map. The submenu lists each dependency item with its
current application value or the shared default it inherits.

![Advanced GitHub settings with runtime dependency items](./screenshots/github-advanced-settings.png)

The GitHub Advanced step also contains the repository-wide OIDC subject choice. Azure
DevOps has no equivalent because its authentication is configured per service connection.

## PAC CLI version

Select **PAC CLI version** to set an exact version, use the latest stable release (an empty
value), use the latest prerelease, or reset to the shared default.

An exact version must be a three-part numeric version with an optional prerelease suffix,
for example `2.17.1` or `2.17.1-preview.1`. Ranges and wildcards are rejected.

On Windows with `usePackageDeployer = $true`, dependency installation uses PAC's official
MSI launcher and its `pac install` command so `pac package deploy` is available for the
Package Deployer preview. That path does not support `prerelease`; pin a version it
accepts or use an empty value for the latest stable release. Repositories without Package
Deployer keep the .NET tool path on Windows. See
[PAC CLI version](../config/alm-config.md#pac-cli-version).

## Node.js version

Select **Node.js version** to set a major version such as `26` or an exact version such as
`26.3.1`. A leading `v` is accepted and removed. Reset the item to inherit the shared
default again.

Node.js is installed only for BUILD and IMPORT that include code apps or Power Pages code
sites. A repository without either keeps the value but does not install Node.js.

## PowerShell modules

Select **PowerShell module dependencies** to add, update or remove application overrides.
The menu table shows each configured override and the shared default for the same module.
Select a row to edit its version or remove the override, or use its **Remove** action to
remove it directly. **Add or update a module** is above the table; reset and **Back** are
below it.

![PowerShell module dependency editor](./screenshots/runtime-dependency-modules.png)

Versions accept `''` for the latest stable release, `prerelease`, or an exact version such
as `2.12.1` or `1.0.0-beta.1`. A module that is also a shared default cannot be pinned
below the shared version because dependency installation fails that job. Removing an
override restores the shared default for that module; **Reset module overrides to shared
defaults** removes every override after confirmation.

When `requiresDataverse` is `$false`, the dependency installer skips only the modules
named by the shared `dataverseDependentPowerShellModules` default list. By default that
list contains `Rnwood.Dataverse.Data.PowerShell`; `Az.Accounts` and any other configured
module, such as `PnP.PowerShell` or a module used by hooks, are still installed and
loaded. Keep a custom Dataverse-only module out of Dataverse-independent runs by adding
it to that shared default list in `alm-config-defaults.psd1`.

## NuGet packages

Select **NuGet dependencies** to add, update or remove package overrides. The menu table
shows each configured package override and its shared default. Select a row to edit or
remove it, or use its **Remove** action to remove it directly. Package versions must be
exact. The package must contain an assembly named after its identifier, and the downloaded
assembly is loaded by deployment, so only add packages you trust.

![NuGet dependency editor](./screenshots/runtime-dependency-nuget.png)

Removing an override restores the shared default for that package. **Reset NuGet overrides
to shared defaults** removes every override after confirmation.

## Validation and warnings

Each typed value is validated before it replaces the current one, so an invalid entry
leaves the previous value intact. Apply and preview also reject a hand-edited
`alm-config.psd1` that the dependency installer would fail, including:

- a PAC CLI selector that is not empty, `prerelease`, or an exact version;
- a Node.js selector that is not a major or exact version;
- a module or package version that is a range, wildcard or malformed value;
- a dependency value that is not a hashtable;
- a shared module pinned below its bundled minimum.

The editor guidance and the preview summary call out the effects that remain valid
choices:

- **Compatibility.** Overriding a shared module below its required minimum fails
  dependency installation. A floating selector must still resolve to a release at or
  above that minimum.
- **Lock files.** BUILD records the exact resolved versions in the build's dependency
  lock. Later DEPLOY or IMPORT jobs use the lock from the build artifact, so changing a
  version affects the next BUILD and that build's deployment, not an older artifact.
- **Caching.** Modules, PAC CLI and NuGet libraries are cached per version. The first job
  that needs a changed version downloads it; hosted runners start without the cache.

## Preview and reset behavior

Dependency changes are written to `alm-config.psd1` like any other setup setting. The
preview diff shows the changed keys, and the review summary shows the effective values
with their shared defaults and the jobs that use them.

Resetting an item removes its application key rather than writing today's default value.
That keeps the repository aligned with future changes to `alm-config-defaults.psd1`.
Overrides that remain in the file are preserved exactly unless you edit that item.

You can also edit dependency values directly in `alm-config.psd1`, commit the change, and
apply the configuration with APPLY-CONFIG. If your organization uses a fork of the shared
repository, its defaults file supplies the values your application inherits unless you
override them here.
