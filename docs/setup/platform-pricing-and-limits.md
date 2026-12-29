# Platform Pricing and Runner Limits

This page collects the advertised plan allowances, job time limits and paid usage costs
for Azure DevOps Services, GitHub Actions and GitLab CI. For help choosing a platform, see
[Choosing Between GitHub, Azure DevOps And GitLab](platform-limitations.md#choosing-between-github-azure-devops-and-gitlab)
and [GitLab CI pricing](https://about.gitlab.com/pricing/).

> [!NOTE]
> **Pricing checked: 12 October 2026.** Figures below are advertised USD prices for
> Azure DevOps Services and GitHub's cloud plans, excluding taxes. Billing terms,
> regional pricing, contracts, and existing license entitlements can change the total.
> Dataverse/Power Platform licenses, environment capacity, and service-account licenses
> are separate. GitLab runner minutes, storage, protected environments and approval rules
> depend on the GitLab edition and plan; check the official [GitLab pricing](https://about.gitlab.com/pricing/)
> and [runner limits](https://docs.gitlab.com/ci/pipelines/process/scheduling/) before
> purchasing. GitLab limits are therefore described by edition and plan below rather than
> as a fixed advertised total. Check the linked official prices before purchasing.

## What Can I Use For Free?

| Requirement | Azure DevOps Services | GitHub Free | GitLab.com Free |
| --- | --- | --- | --- |
| Private source repositories | Unlimited repositories; first **5 Basic users** free. | Unlimited repositories and collaborators, with a limited private-repository feature set. | Private repositories are available; namespace user limits and compute allowances depend on the current GitLab plan. |
| Hosted jobs for private repositories | **1 concurrent job**, **1,800 minutes/month**, maximum **60 minutes per job**. | **2,000 minutes/month** for standard Linux runners, maximum **6 hours per hosted job**. The supplied private-repository setup also needs GitHub environments, which private repositories on Free do not provide. | A limited monthly compute-minutes allowance applies to shared runners. Windows runner availability, job timeout limits and additional minutes depend on the GitLab plan and runner type. |
| Private deployment environments and approvals | Environment approvals/checks are available without a separate premium approval plan. | Private environments are not available on Free; public environments and required-reviewer approvals are available. | Protected environments are available, but approval rules depend on your GitLab edition or plan. Manual promotion proves order only. |
| Private build-artifact storage | Pipeline Artifacts do not incur Azure Artifacts package-feed storage charges; retention policies still apply. | **500 MB**, shared with GitHub Packages storage. | Artifact and job-log retention are configurable; storage, transfer and retention allowances depend on the GitLab plan. |

Azure's hosted free grant requires linking a valid Azure subscription through organization
billing. The allowances are shared across the Azure DevOps organization or GitHub billing
account, not granted again for each repository, pipeline, or user. GitLab shared-runner
allowances apply at the namespace or subscription level and depend on the plan.

For **public GitHub repositories**, standard GitHub-hosted runner execution is free;
larger runners remain billable. GitLab.com public projects still use the plan's
shared-runner compute allowance and available runner types. Azure DevOps no longer allows
new public projects, and existing public projects are due to become private in 2027, so
use its private-project allowances when planning a new setup.

> [!CAUTION]
> Do not make an application repository public just to obtain free CI. Solution source,
> configuration, and exported records may contain confidential business information.

## How Long Can A Job Run?

The **maximum runtime of one job** is separate from the **monthly minutes allowance**.
The job limit covers setup, all solution operations, and hooks in that job, not each
individual step or solution. This is especially important for long Dataverse imports,
upgrades, and BUILD validation that deploys both a baseline and a candidate release.

| Runner and plan | Maximum runtime per job |
| --- | --- |
| Azure DevOps Microsoft-hosted, free private-project tier | **60 minutes**, even with unused monthly minutes. |
| Azure DevOps Microsoft-hosted, paid parallel job | **360 minutes (6 hours)**; unlimited monthly minutes does not mean unlimited job duration. |
| GitHub-hosted, any plan | **360 minutes (6 hours)**, including public repositories. Buying more minutes or upgrading the plan does not raise this limit. |
| GitLab.com shared runners | Limits depend on the GitLab plan and runner type. The generated pipeline requests a 6-hour job timeout; check the runner setting and your edition's maximum. Self-hosted GitLab runners are limited by your runner configuration. |

> [!IMPORTANT]
> **A 90-minute deployment cannot finish on Azure DevOps's free hosted tier**, even if
> it is your only run that month. Budget for a paid hosted parallel job (**$40/month**)
> or a suitably configured self-hosted agent. The supplied ALM4Dataverse jobs request
> 360 minutes, but that setting cannot override the platform's lower free-tier limit.

The separate `importTimeoutSeconds` setting defaults to **10,800 seconds (3 hours)**.
Increasing it extends each import or app installation wait and the bounded export, hook,
operation-budget and configuration-data worker waits; it cannot extend the runner's job
limit.
Shorter configured job or step timeouts can stop work sooner than the platform maximum.
If a job times out, the Dataverse operation may still be running: inspect solution
history before retrying. See [timeout troubleshooting](../usage/troubleshooting.md#solution-import-upgrade-or-process-activation).

## What Costs Money Beyond Those Limits?

For organization-owned repositories, separate **user licenses** from **runner usage**:

| Cost | Azure DevOps Services | GitHub | GitLab |
| --- | --- | --- | --- |
| Additional users or private-repository features | Basic is **$6/user/month** after the first five free users. Eligible existing licenses can cover access. | Team is **$4/user/month**; Enterprise Cloud starts at **$21/user/month**. Paid seats apply to billable users, not just users after the first five. | Seat price and included features vary by edition (Free, Premium and Ultimate). Check current GitLab pricing for the edition you need. |
| More hosted runtime | **$40/month per paid parallel job**, with unlimited monthly minutes and a **6-hour per-job limit**. The first purchase upgrades the free slot; two simultaneous paid jobs require two purchases. | Team includes **3,000 minutes/month** and Enterprise Cloud **50,000**. Extra standard Linux x64 minutes cost **$0.006/minute**; standard Windows minutes cost **$0.010/minute**. | Purchase additional compute minutes or use self-managed runners. Rates and included minutes depend on the GitLab plan and runner size. |
| Additional artifact storage | Pipeline Artifacts remain exempt from package-feed storage billing. The separate Azure Artifacts feed allowance/prices are not the build ZIP storage allowance. | Team includes **2 GB** and Enterprise Cloud **50 GB** of shared Actions/Packages storage. Excess artifact storage is **$0.25/GB/month**, accrued hourly. | Storage and transfer allowances depend on the plan; excess usage may be charged depending on the edition. |

The supplied Azure pipelines use Windows agents; the supplied GitHub workflows use
`ubuntu-latest`, so use the Linux rate when estimating their Actions costs. The generated
GitLab pipeline defaults to the `windows` runner tag, so confirm which hosted or
self-managed Windows runners your plan provides and how they are billed. Retries and
failed jobs also consume runtime. Configure usage budgets and artifact retention; GitHub
may block further usage at the allowance if paid overages are not enabled.

**Example:** five users consuming 5,000 hosted job-minutes in a month would pay **$40**
for one Azure hosted slot, with no Basic seat charge. GitHub Team would cost **$20**
for five seats plus **$12** for 2,000 extra standard Linux minutes: **$32**, before any
storage overage. These are illustrative totals with no other account usage; the Team
option does **not** include private deployment required-reviewer approvals.

> [!IMPORTANT]
> **A paid GitHub environment is not the same as a deployment approval gate.** Team
> supports private environments, but their required-reviewer rules and wait timers need
> Enterprise Cloud. Pro supports private environments for personal repositories, with
> the same approval limitation. ALM4Dataverse's manual gate-tag promotion records the
> order builds were promoted in; it does not add an independent approval step. Storing
> prefixed credentials at repository level does not remove the supplied jobs'
> requirement for GitHub environments. See the
> [GitHub plan limitations](github-manual-setup.md#github-licence-limitations).

Official sources: [Azure DevOps pricing](https://azure.microsoft.com/en-us/pricing/details/devops/azure-devops-services/),
[Azure hosted-job rules](https://learn.microsoft.com/en-us/azure/devops/pipelines/licensing/concurrent-jobs?view=azure-devops),
[Azure artifact storage billing](https://learn.microsoft.com/en-us/azure/devops/artifacts/artifact-storage?view=azure-devops#faqs),
[GitHub pricing](https://github.com/pricing),
[GitLab pricing](https://about.gitlab.com/pricing/),
[GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions),
[GitHub Actions runtime limits](https://docs.github.com/en/actions/reference/limits),
and [GitHub environment protection rules](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments).

> [!NOTE]
> **Advanced: self-hosted runners.** Azure includes one free self-hosted parallel job
> with unlimited minutes; additional slots cost **$15/month** each, before any existing
> entitlements. Azure imposes no service-level runtime cap on self-hosted jobs; GitHub
> allows up to **5 days per self-hosted job** and does not charge for runner execution.
> GitLab self-managed runners avoid GitLab.com compute-minute charges, but you pay for and
> maintain the machines and configure their tags and timeouts. The supplied 360-minute
> job timeout still applies unless you change it, and import timeouts must also allow for
> the expected operation duration. In all cases you pay for and maintain the machines,
> adapt the supplied hosted-runner configuration, and still need the appropriate
> repository/environment plan. Self-hosting does not unlock GitHub's private approval
> features.
