# ALM-118: Package Deployer needs a Windows runner

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

> [!NOTE]
> Package Deployer integration is a **PREVIEW** feature. See
> [Package Deployer preview](../../setup/build-export-tuning.md#package-deployer-preview) for its limits,
> requirements and supported deployment path.

`usePackageDeployer` is enabled, and a configured GitHub, Azure DevOps or GitLab runner
for the BUILD or DEPLOY scope is not a Windows runner, or its configuration does not
prove that it is Windows. Package Deployer BUILD and DEPLOY require Windows because the package
project targets .NET Framework 4.7.2, the deployment host runs PowerShell 7
(`pwsh.exe`) and `pac package deploy` needs the Windows Power Platform CLI MSI launcher.
Package Deployer deployment applies to DEPLOY and BUILD validation operations; IMPORT
skips Package Deployer package generation and always uses the script deployment path.

## Potential impact

BUILD validation and DEPLOY cannot run Package Deployer on the configured runner, so the package-based deployment path fails or cannot be used. A non-Windows or unconfirmed runner leaves the deployment without the Windows tools that Package Deployer requires.

## Solution

In guided setup, open **Advanced > Configure job runners** and set the effective runner for both the BUILD and DEPLOY scopes to a Windows runner. Alternatively edit `runner` in `alm-config.psd1`:

- For GitHub, use `runsOn = @('windows-latest')` or a self-hosted Windows label set such as `@('self-hosted', 'windows', 'x64')` without Linux or macOS labels.
- For Azure DevOps, use a Microsoft-hosted `windows-*` image such as `windows-2022`, or a self-hosted pool that includes the demand `Agent.OS -equals Windows_NT`.

The warning is reported when the effective runner for BUILD or DEPLOY:

- Uses a hosted non-Windows image or label such as `ubuntu-latest` or `macos-latest`.
- Uses a self-hosted label set with Linux or macOS labels and no Windows label.
- Uses a self-hosted Azure DevOps pool whose `Agent.OS` demand selects Linux or macOS.
- Cannot be confirmed as Windows, for example a GitHub runner with only `self-hosted`
  or custom labels, or an Azure DevOps self-hosted pool without an `Agent.OS` demand.
- Contains conflicting Windows and non-Windows platform labels or demands.

When no runner is configured, setup generates `windows-latest` for GitHub BUILD and
DEPLOY jobs, uses `windows-2022` for Azure DevOps, and uses the GitLab tag `windows` for
GitLab jobs, so no warning is reported. An override for the `build` or `deployment` job
scope replaces the matching platform default. Check both scopes after editing. See
[job runners](../../setup/advanced-settings.md#job-runners) and
[Package Deployer preview](../../setup/build-export-tuning.md#package-deployer-preview).

**Verify the fix.** Run guided setup and open **Advanced > Configure job runners** to
confirm the BUILD and DEPLOY entries are Windows, or inspect the effective `runner`
configuration. Regenerate workflows or pipelines so generated jobs use the corrected
runner, and confirm a BUILD run starts on Windows.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
