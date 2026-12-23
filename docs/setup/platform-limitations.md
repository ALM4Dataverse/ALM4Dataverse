# Platform Limitations

Check these boundaries before creating repositories or promising a deployment route.

| Decision | What setup can configure | What you need to verify |
| --- | --- | --- |
| Azure DevOps | Azure DevOps Services, a shared Azure Repos copy, service connections and variable groups | Use the same Microsoft Entra tenant for the setup account, organization and Dataverse environments. Azure DevOps Server is not the tested route. See [organization requirements](azdo-organisation-requirements.md). |
| GitHub | Environments, credentials and a promotion strategy | Private Free repositories lack the required environments. Private Pro and Team environments don't include required reviewers. Manual gate tags prove order only. See [plan restrictions](github-manual-setup.md#github-licence-limitations). |
| Cloud | [Cloud selection](../config/alm-config.md#cloud-selection) changes service and authentication endpoints | Only the public cloud is tested end to end. A selectable endpoint doesn't establish support for every service, identity flow or tool in that cloud. |
| Execution capacity | [Job runner settings](../config/alm-config.md#job-runners) select hosted, self-hosted or container jobs where supported | You supply and authorize private pools, runners and images. Verify tools, network access, isolation and job duration. Setup doesn't provision the machines. |
| Target environment | Setup maps a branch to existing environments and configures release resources | A platform environment is not a Dataverse environment. Provision Dataverse, licenses, connections and capacity first. Check exceptions for [Dataverse-independent repositories](dataverse-requirement.md). |

Compare [prices and job limits](platform-pricing-and-limits.md) and [which platform fits your controls](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/choosing-azure-devops-or-github/).
