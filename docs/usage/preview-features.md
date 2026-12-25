# Preview And Experimental Features

Some ALM4Dataverse features are still being evaluated. They are useful, but their output
or interface may change, and some results may be incomplete. Check the feature page and
your repository's configured ALM4Dataverse version before relying on them in production.

| Status | What it means |
| --- | --- |
| **PREVIEW** | The feature is available for evaluation, but results may be incomplete or incorrect and behavior may change. Verify important results before acting on them. |
| **EXPERIMENTAL** | The feature is optional, may require a separate sign-in or local setup, and may change significantly or be removed. |

## Current Preview And Experimental Features

| Feature | Status | What it does | Important limits |
| --- | --- | --- | --- |
| [Environment Analysis](environment-analysis.md) (`COMPARE`) | PREVIEW | Compares a target environment with its last deployed build and the proposed build, reporting drift and deployment impact. | Read-only analysis, not an import simulation or deployment gate. Results may be incomplete or incorrect; some surfaces are reported as unassessed. |
| [Deployment Assurance](deployment-assurance.md) | PREVIEW | Adds opt-in preflight checks before DEPLOY, post-deployment verification, deployment receipts, and optional backup checkpoints. | Off by default. Does not guarantee rollback or assess every platform surface. |
| [Project Dashboard](../setup/project-dashboard.md) | PREVIEW | Shows branch commits, environments, running jobs, deployments, approvals, and release coverage in one view. | Reports and approvals may be incomplete or incorrect. Verify important information on the platform. |
| [Copilot Managed Runtime Apps](copilot-managed-runtime-apps.md) | PREVIEW and EXPERIMENTAL | Exports, builds, and deploys Copilot Managed Runtime (CMR) apps, including repositories whose Power Platform environments do not include Dataverse. | Uses a platform API that is still in preview. Requires the configured CMR CLI, Node.js, connection, and role settings. See [CMR setup](copilot-managed-runtime-apps.md) and [Dataverse requirement setup](../setup/dataverse-requirement.md). |
| [Package Deployer](../setup/build-export-tuning.md#package-deployer-preview) (`usePackageDeployer`) | PREVIEW | Adds a Package Deployer package to BUILD artifacts and deploys managed solutions through `pac package deploy`. | Disabled by default. Requires Windows runners for BUILD and DEPLOY, PowerShell 7, PAC's Windows MSI launcher and at least one solution. Unmanaged deployments and IMPORT use the script path; IMPORT also skips package generation. `pacCliVersion = 'prerelease'` and BUILD/DEPLOY job containers are unsupported, and `requiresDataverse = $false` is rejected. Guided setup and BUILD warn about runner and feature limits as ALM-118 and ALM-119. Validate before production use; see [deploying a package as a customer or external recipient](package-deployer.md#deploy-a-package-as-a-customer-or-external-recipient) for the wrapper, generated context file, exact required values and deployment guide. |

## Version Support

Preview and experimental features may require a newer shared version. Setup marks steps
that the selected version cannot support as **Unavailable** and explains which version
adds support. The `alm4d` CLI checks the same version profile before running a command.

Run `./alm4d.ps1 version status --local <repository>` or see the
[configuration reference](../config/alm-config.md) for settings. To update a pinned
repository, follow [Update An Application](updating.md#update-an-application).

## Related Pages

- [Quality And Validation](quality-and-validation.md)
- [Updating And Customizing ALM4Dataverse](updating.md)
- [Responsibilities And Limits](../concepts/responsibilities.md)
