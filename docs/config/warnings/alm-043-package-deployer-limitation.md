# ALM-043: Package Deployer preview limitation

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
- **Job container configured.** A BUILD or DEPLOY runner sets `container.image`. Package
  Deployer requires a Windows host with .NET Framework 4.7.2, PowerShell 7 and the
  Power Platform CLI MSI launcher; job containers are not validated for these tools, and
  GitHub-hosted Windows runners do not support job containers.

Additional requirements fail validation rather than warning: `usePackageDeployer`
requires `requiresDataverse = $true`, and the selected runner must be Windows (see
[ALM-042](alm-042-package-deployer-runner.md)). The deployment host also needs
PowerShell 7 on `PATH`; setup cannot inspect that from repository configuration.

Use guided setup or `alm-config.psd1` to resolve each finding: remove
`deployUnmanaged = $true` (or accept the script fallback), add at least one solution,
set `pacCliVersion` to `''` for the latest stable release or an exact version, and
remove `container.image` from BUILD and DEPLOY runners or verify a self-hosted container
provides the required tools. See
[Package Deployer preview](../alm-config.md#package-deployer-preview).

**Verify the fix.** Confirm the warning is absent under **Advanced** in guided setup and
during BUILD. Confirm BUILD produces
`ALM4Dataverse.PackageDeployer.pdpkg.zip`, and inspect the deployment log to confirm DEPLOY
uses `pac package deploy` rather than the script fallback.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
