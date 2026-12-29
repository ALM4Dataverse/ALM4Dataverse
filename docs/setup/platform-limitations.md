# Platform Limitations

Check these boundaries before creating repositories or promising a deployment route.

| Decision | What setup can configure | What you need to verify |
| --- | --- | --- |
| Azure DevOps | Azure DevOps Services, a shared Azure Repos copy, service connections and variable groups | Use the same Microsoft Entra tenant for the setup account, organization and Dataverse environments. Azure DevOps Server is not the tested route. See [organization requirements](azdo-organisation-requirements.md). |
| GitHub | Environments, credentials and a promotion strategy | Private Free repositories lack the required environments. Private Pro and Team environments don't include required reviewers. Manual gate tags prove order only. See [plan restrictions](github-manual-setup.md#github-licence-limitations). |
| GitLab | GitLab environments, environment-scoped project variables, protected environments and a GitLab runner | GitLab.com accounts need identity verification before CI jobs can run. Protected environment approvals depend on the GitLab plan; manual promotion proves order only. Runner tags must match an available runner, including Windows for Package Deployer. See [GitLab manual setup](gitlab-manual-setup.md). |
| Cloud | [Cloud selection](#cloud-selection) changes service and authentication endpoints | Only the public cloud is tested end to end. A selectable endpoint doesn't establish support for every service, identity flow or tool in that cloud. |
| Execution capacity | [Job runner settings](advanced-settings.md#job-runners) select hosted, self-hosted or container jobs where supported | You supply and authorize private pools, runners and images. Verify tools, network access, isolation and job duration. Setup doesn't provision the machines. |
| Target environment | Setup maps a branch to existing environments and configures release resources | A platform environment is not a Dataverse environment. Provision Dataverse, licenses, connections and capacity first. Check exceptions for [Dataverse-independent repositories](dataverse-requirement.md). |

## Choosing Between GitHub, Azure DevOps And GitLab

Stay on the platform your organization already uses unless one of these limits blocks you. All three
run the same ALM4Dataverse automation, and all support workload identity federation, so none needs a
stored client secret. Moving between them costs history, policies, identities, approvals and
retraining.

| If this matters most | Choose | Why |
| --- | --- | --- |
| Independent approval on a private repository at low cost | Azure DevOps | Approval checks don't need a separate premium plan. On GitHub, required reviewers for private repositories need Enterprise Cloud. On GitLab, protected-environment approval rules depend on the edition or plan. |
| Your organization already works in GitHub | GitHub | Private repositories need a plan that includes environments. Without required reviewers, manual gate tags record the order of deployments, not somebody else's approval. |
| Your organization already works in GitLab | GitLab | Uses GitLab environments, environment-scoped project variables, protected environments and runners selected by tag. The generated pipeline uses shared jobs across branches and requires `Dev-<branch>` and `Build-<branch>` environment names. Approval rules depend on the plan. |
| Imports or BUILD validation that run longer than an hour | GitHub, or Azure DevOps with paid or self-hosted capacity | A free Azure DevOps hosted job stops at 60 minutes, even with monthly minutes left. GitHub-hosted jobs can run for 6 hours. GitLab runner limits depend on the plan and runner type. |
| Free hosted jobs for a repository that is already public | GitHub | Standard hosted runners are free for public repositories. Don't make an application repository public to get them. GitLab.com public projects still use the plan's shared-runner compute allowance. |
| Dataverse environments outside the Azure DevOps organization's tenant | GitHub or GitLab | Azure DevOps setup expects the account, organization and environments in one Microsoft Entra tenant. GitHub and GitLab store a tenant ID for each environment, but guided setup signs in to one tenant, so test this and expect some manual setup. |

No choice changes your Power Platform licensing. Compare [prices, allowances and job
limits](platform-pricing-and-limits.md) for the whole organization, because users, runner time and
storage are shared across repositories.

Before you commit, test two things on the plan you intend to use:

1. **Time a representative upgrade.** Compare it with the limit for one job as well as the monthly
   allowance.
2. **Try to approve your own production deployment.** If you can, and policy requires a second
   person, change the approval rules or the plan. See [Approvals And
   Releases](../concepts/approvals-and-releases.md).

## Cloud selection

`cloud` selects the Microsoft cloud used by the pipeline scripts and guided setup. It
applies to the Power Platform API, the Power Platform admin API, Dynamics 365 app
package inventory and installation, CMR commands and managed
Git URLs, Dataverse environment discovery, Microsoft Graph identity provisioning, Azure
CLI and Az PowerShell authentication, PAC authentication and the `AZURE_AUTHORITY_HOST`
used by workload identity.

| Value | Power Platform API | Dataverse discovery | Microsoft Graph | Authentication cloud |
| --- | --- | --- | --- | --- |
| `public` | `https://api.powerplatform.com` | `https://globaldisco.crm.dynamics.com` | `https://graph.microsoft.com` | Azure public |
| `test` | `https://api.test.powerplatform.com` | `https://globaldisco.crm.dynamics.com` | `https://graph.microsoft.com` | Azure public |
| `preprod` | `https://api.preprod.powerplatform.com` | `https://globaldisco.crm.dynamics.com` | `https://graph.microsoft.com` | Azure public |
| `usgov` | `https://api.gov.powerplatform.microsoft.us` | `https://globaldisco.crm9.dynamics.com` | `https://graph.microsoft.us` | Azure Government |
| `usgovhigh` | `https://api.high.powerplatform.microsoft.us` | `https://globaldisco.crm.microsoftdynamics.us` | `https://graph.microsoft.us` | Azure Government |
| `usgovdod` | `https://api.appsplatform.us` | `https://globaldisco.crm.appsplatform.us` | `https://graph.microsoft.us` | Azure Government |
| `china` | `https://api.powerplatform.partner.microsoftonline.cn` | `https://globaldisco.crm.dynamics.cn` | `https://microsoftgraph.chinacloudapi.cn` | Azure China |

CMR platform-managed Git URLs use the environment API host derived from the Power
Platform API, for example `environment.api.powerplatform.com` for the public cloud.

The default is `public`. The value must match the environments and identities used by the
repository; signing in to a Microsoft Entra tenant from a different cloud fails rather
than falling back to public. Guided setup shows **Select cloud** before the shared
repository and branch steps and writes a changed choice to `alm-config.psd1` when you
apply. An existing repository starts from its committed `cloud` value. Unattended runs
and the initial sign-in of a new repository read `ALM_CLOUD` when no configuration value
exists, so set it before the first run when that tenant belongs to another cloud.

> [!IMPORTANT]
> Only the **public** cloud has been tested so far. The `test`, `preprod`, `usgov`,
> `usgovhigh`, `usgovdod` and `china` mappings use Microsoft's documented endpoints but
> have not been validated against live tenants. Please report results or corrections by
> [opening an issue](https://github.com/ALM4Dataverse/ALM4Dataverse/issues).

Cloud-aware Dataverse environment discovery needs `Rnwood.Dataverse.Data.PowerShell`
`4.1.0` or later, which supports the `Get-DataverseEnvironment -DiscoveryServiceUrl`
parameter. The shared defaults pin `4.1.1`; the public cloud keeps working with earlier
versions.
