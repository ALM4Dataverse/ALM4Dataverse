# Runtime And Dependency Versions

Choose the versions of PAC CLI, Node.js, Azure CLI, Bicep, Terraform, PowerShell modules and
NuGet packages that jobs install. Leave a value unset to inherit
[`alm-config-defaults.psd1`](../../alm-config-defaults.psd1), so a shared change still reaches you.
Open **Advanced > Runtime dependencies** in guided setup, or use [`alm4d runtime`](../cli/runtime.md). The
PowerShell blocks on this page show what both routes write to `alm-config.psd1`.

Guided setup shows the shared versions from the shared repository, at the branch, tag or commit you
selected. If it can't read them, it shows
[warning ALM-039](../config/warnings/alm-039-shared-dependency-defaults-unavailable.md).

CMR and Fabric tools have their own settings: see [CMR runtime versions](../usage/copilot-managed-runtime-apps.md#cmr-runtime-versions) and
[Fabric workspaces](../usage/powerbi-fabric.md).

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

## The dependency lock

The build writes the exact loaded module versions, installed PAC version and, when Fabric workspaces are configured, the installed Fabric CLI package version to `scriptDependencies.lock.json` in the artifact. Deployment's dependency installer reads this lock instead of resolving floating versions again. The application configuration itself is copied unchanged, alongside a snapshot of the shared ALM4Dataverse repository.

> [!NOTE]
> **Advanced: reproducibility and caching.** Packages must still be obtainable from their
> feeds. The lock does not freeze the hosted runner image or all external services/tools.
> GitHub actions cache modules and the tools directory (PAC and NuGet libraries) by
> operating system and version specifications; cache hits are an optimization, not a
> substitute for the lock or installation step. GitLab jobs install missing tools into
> the runner user's `~/.alm4dataverse/tools` cache on first use, including the .NET 10
> SDK and infrastructure CLIs.

## PAC CLI version

```powershell
./alm4d.ps1 runtime set --kind pac --version 2.17.1
```

This writes:

```powershell
pacCliVersion = '2.17.1'
```

- Empty string (`''`): Installs the latest stable version
- `'prerelease'`: Installs the latest prerelease version with the .NET tool path. The Windows MSI path used when `usePackageDeployer = $true` does not support this selector and reports [ALM-119](../config/warnings/alm-119-package-deployer-limitation.md)
- Specific version (for example `'2.17.1'`): Installs that exact version

For reproducible builds/deployments, pin an explicit version. On Windows with `usePackageDeployer = $true`, confirm the exact version is accepted by the Windows MSI launcher; use `''` for the latest stable release when a different full-framework CLI version is required.

An exact version has three numeric parts and an optional prerelease suffix. Ranges and
wildcards are rejected.

> [!NOTE]
> **Advanced: PAC on Azure DevOps.**
> Azure DevOps templates intentionally set `PowerPlatformToolInstaller@2` with `AddToolsToPath: false`.
> This prevents the Power Platform Build Tools `pac` from being added to `PATH` and ensures
> the pinned `pacCliVersion` installed by the dependency installer is the one used.

## Node.js version

`nodeVersion` accepts a major version such as `'26'` or an exact release such as
`'26.0.0'`. For a major version, the installer reuses an already available compatible
Node.js version or downloads the latest stable patch from nodejs.org. Exact versions
are pinned. Downloads are checksum-verified and cached under the runner user's
`.alm4dataverse/tools/node` directory. This setup runs only when the dependency installer
is invoked with its build flag by BUILD or IMPORT and at least one `codeApps` or
`codeSites` path is configured; EXPORT and deployment-only jobs do not install Node.js.
Configured CMR apps install their separate `cmrNodeVersion` for EXPORT, BUILD, DEPLOY
and IMPORT.

## PowerShell modules

Add a module in guided setup, or name it on the command line:

```powershell
./alm4d.ps1 runtime set --kind script --name PnP.PowerShell --version 3.4.0
```

```powershell
scriptDependencies = @{
    'PnP.PowerShell' = '3.4.0'      # Minimum for renewable platform-native federation
    'PSFramework'    = ''           # Latest stable
    'MyModule'       = 'prerelease' # Latest prerelease
}
```

- Empty string (`''`): Installs the latest stable version
- `'prerelease'`: Installs the latest prerelease version
- Specific version (e.g., `'3.4.0'` or `'1.0.0-beta.1'`): Installs that exact version

![PowerShell module dependency editor](screenshots/runtime-dependency-modules.png)

A module that is also a shared default cannot be pinned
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

Libraries used by deployment runtime helpers are declared as exact NuGet package
versions. Change them in guided setup, or with `./alm4d.ps1 runtime set --kind nuget --name DotLiquid --version 2.3.260`:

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

![NuGet dependency editor](screenshots/runtime-dependency-nuget.png)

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

## Reset to the shared default

Resetting an item removes its application key rather than writing today's default value.
That keeps the repository aligned with future changes to `alm-config-defaults.psd1`.
Overrides that remain in the file are preserved exactly unless you edit that item.
