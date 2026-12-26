# Azure DevOps Organization Requirements

Before setting up ALM4Dataverse, your Azure DevOps organization needs to be configured.
The default route uses **Azure DevOps Services** with Microsoft-hosted Windows agents on the public cloud. You can select an existing self-hosted pool in [job runner settings](advanced-settings.md#job-runners); you supply the machines, permissions and capacity. Check [tenant and cloud boundaries](platform-limitations.md) before creating resources.

## Create An Azure DevOps Organization

If you do not have an Azure DevOps organization, follow
[Microsoft's instructions to create one](https://learn.microsoft.com/en-us/azure/devops/organizations/accounts/create-organization?view=azure-devops#create-an-organization-1).

> [!TIP]
> Name the organization after your company or division, not a specific project or stage.

## Pipeline Capacity

For Microsoft-hosted pipelines, check your organization has hosted capacity. Choose free limited
usage for short jobs, or purchase hosted parallel jobs for longer deployments:

- **Free limited pipelines usage:** if your organization qualifies, you can request the
  free tier with limited pipeline parallel jobs. This is suitable for short runs only.
- **Paid parallel jobs (recommended for long imports or upgrades):** purchase
  Microsoft-hosted parallel-job capacity to allow jobs up to 6 hours and remove the
  monthly hosted-minute cap on purchased capacity. It does not provide unlimited
  concurrency or unlimited job duration.

[Request free limited pipeline usage](https://learn.microsoft.com/en-us/azure/devops/pipelines/get-started/what-is-azure-pipelines?view=azure-devops#azure-pipelines-pricing)
or
[configure paid parallel jobs](https://learn.microsoft.com/en-us/azure/devops/pipelines/licensing/concurrent-jobs?view=azure-devops&tabs=ms-hosted).

> [!IMPORTANT]
> Free private hosted jobs are limited to 60 minutes; paid hosted jobs can run up to
> 360 minutes. ALM4Dataverse requests 360 minutes but cannot raise your capacity limit.
> Check current grants and limits rather than assuming a public project receives a
> particular entitlement. Microsoft maintains the
> [hosted-agent limits](https://learn.microsoft.com/en-us/azure/devops/pipelines/agents/hosted#capabilities-and-limitations).

Ensure hosted agents can reach Dataverse and the required package feeds. Private network
endpoints or restrictive IP rules may need a different runner or network arrangement.

## Permissions

Arrange permission to create repositories, pipelines, variable groups, environments, and
service connections. Installing extensions can require organization-level access. Entra
app and Dataverse application-user permissions are separate from Azure DevOps
permissions. After setup, authorize the runtime Build Service only for the resources
each pipeline needs; see [pipeline permissions](azdo-manual-setup.md#9-pipeline-permissions).

## Extensions

### Power Platform Build Tools

The Power Platform Build Tools extension is required for the pipelines to work.

> [!NOTE]
> **Advanced: PAC version selection.** ALM4Dataverse installs the Power Platform CLI
> (PAC) through its dependency installer and pins it to the version configured for your
> application or the shared defaults. To choose a version, see
> [runtime and dependency versions](runtime-dependencies.md#pac-cli-version).

1. Go to the Azure DevOps Marketplace: [Power Platform Build Tools](https://marketplace.visualstudio.com/items?itemName=microsoft-IsvExpTools.PowerPlatform-BuildTools)
2. Select **Get it free**.
3. Select your Azure DevOps organization.
4. Select **Install**.

Reference: [Install extensions](https://learn.microsoft.com/en-us/azure/devops/marketplace/install-extension).

## ALM4Dataverse Azure DevOps Extension

Install the [ALM4Dataverse Azure DevOps extension](https://marketplace.visualstudio.com/items?itemName=ALM4Dataverse.alm4dataverse-azdo-extensions)
unless you have a specific reason not to. ALM4Dataverse uses it by default, and the
extension is required for workload identity federation (WIF).

If you must use Microsoft's Power Platform Build Tools connection task instead, answer **No** when setup
asks **Use ALM4Dataverse AzDO extension?**. From the CLI, run
`./alm4d.ps1 deployment set --use-extension off`, commit the change and regenerate the pipeline files with
APPLY-CONFIG. Both store `azDOUseAlm4DataverseExtension = $false`. In that mode, only client-secret authentication is supported;
WIF is not available.

1. Go to the Azure DevOps Marketplace: [ALM4Dataverse Azure DevOps Extensions](https://marketplace.visualstudio.com/items?itemName=ALM4Dataverse.alm4dataverse-azdo-extensions)
2. Select **Get it free**.
3. Select your Azure DevOps organization.
4. Select **Install**.

Reference: [Install extensions](https://learn.microsoft.com/en-us/azure/devops/marketplace/install-extension).
