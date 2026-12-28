# ALM-119: Package Deployer is enabled with settings it does not support

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

`usePackageDeployer` is enabled, and the repository configures a setting that the
Package Deployer preview does not support or that limits its deployment path. Each
finding names the affected setting:

- **Unmanaged solution deployment.** A solution sets `deployUnmanaged = $true`. Package
  Deployer only deploys managed packages, so DEPLOY and BUILD validation fall back to
  the script-based deployment path for the repository.
- **No solution configured.** The package is built from managed solution packages. With
  no entry under `solutions`, BUILD cannot create the Package Deployer package and fails.
- **Prerelease Power Platform CLI.** `pacCliVersion = 'prerelease'` cannot be installed by
  the Windows Power Platform CLI MSI launcher that Package Deployer uses on Windows.
- **Job container or GitLab image configured.** A BUILD or DEPLOY runner sets `container.image` for GitHub or Azure DevOps, or `image` for GitLab. Package Deployer requires a Windows host with .NET Framework 4.7.2, PowerShell 7 and the Power Platform CLI MSI launcher; job containers and GitLab images are not validated for these tools, and GitHub-hosted Windows runners do not support job containers. A GitLab job image replaces the runner shell environment.

## Potential impact

The Package Deployer package may not build, may fail during deployment, or may silently fall back to script-based deployment instead of using Package Deployer. The deployment path can also differ between environments, making verification and troubleshooting harder.

## Solution

Use guided setup to resolve each finding:

- **Unmanaged solution:** open **Configure solutions**, edit the solution and turn off unmanaged package deployment. Alternatively set `deployUnmanaged = $false` in `alm-config.psd1` or set `usePackageDeployer = $false`.
- **No solution:** open **Configure solutions** and add the managed solution, or set `usePackageDeployer = $false`.
- **Prerelease PAC CLI:** open **Advanced > Runtime dependencies** and set PAC CLI to the latest stable release or an exact version. Alternatively edit `pacCliVersion` (`''` for latest stable or an exact version) or set `usePackageDeployer = $false`.
- **Job container or GitLab image:** open **Advanced > Configure job runners** and remove `container.image` for GitHub or Azure DevOps, or `image` for GitLab, from the BUILD and DEPLOY runners. Alternatively remove it in `alm-config.psd1` or verify a self-hosted container or GitLab image provides the required Windows tools.

Additional requirements fail validation rather than warning: `usePackageDeployer`
requires `requiresDataverse = $true`, and the selected runner must be Windows (see
[ALM-118](alm-118-package-deployer-runner.md)). The deployment host also needs
PowerShell 7 on `PATH`; setup cannot inspect that from repository configuration.
See [Package Deployer preview](../../setup/build-export-tuning.md#package-deployer-preview).

**Verify the fix.** Confirm the warning is absent under **Advanced** in guided setup and
during BUILD. Confirm BUILD produces
`ALM4Dataverse.PackageDeployer.pdpkg.zip`, and inspect the deployment log to confirm DEPLOY
uses `pac package deploy` rather than the script fallback.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
