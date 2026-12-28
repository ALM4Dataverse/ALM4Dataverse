# Frequently Asked Questions

Short answers to common questions, with links to the page that covers each one. If you're still deciding
whether to adopt ALM4Dataverse, start with [Why ALM4Dataverse](concepts/why-alm4dataverse.md).

## Where Should I Start?

Use [Start Here](start-here.md) to choose a guide for your task. For a first
application, follow the [GitHub Actions](getting-started/quickstart-github.md),
[Azure DevOps](getting-started/quickstart-azdo.md) or
[GitLab CI](getting-started/quickstart-gitlab.md) quickstart. For an existing
application, start with [Guided Setup](setup/automated-setup.md) or
[Updating And Customizing ALM4Dataverse](usage/updating.md).

For ownership and limits before production, read
[Responsibilities And Limits](concepts/responsibilities.md). For what the available
checks prove, see [Quality And Validation](usage/quality-and-validation.md).

## Should I Use Azure DevOps, GitHub Or GitLab?

Start with the platform your organization already uses and licenses. All three run the
same core ALM4Dataverse automation. The usual reason to choose differently is production
approval on a private repository: Azure DevOps includes approval checks, while GitHub
needs Enterprise Cloud for required reviewers and GitLab protected-environment approval
rules depend on the plan.

See [Choosing Between GitHub, Azure DevOps And GitLab](setup/platform-limitations.md#choosing-between-github-azure-devops-and-gitlab)
for the decision, and [Platform pricing and runner limits](setup/platform-pricing-and-limits.md)
for allowances, job durations and costs.

## Can I Run Setup Without Installing PowerShell On My Computer?

Yes. The setup scripts can run in [Azure Cloud Shell](https://shell.azure.com), which
provides PowerShell in your browser without installing anything on your computer. Choose
**PowerShell** in Cloud Shell, then follow the Cloud Shell instructions in
[Run the setup script](setup/run-setup-script.md#run-in-azure-cloud-shell). For GitLab CI,
set `GITLAB_TOKEN` or run `glab auth login` before starting `setup-gitlab.ps1`. Cloud Shell has no local browser,
so setup prints the port to expose through the Cloud Shell **Web preview** menu; the
guided wizard opens in the new browser tab. To use the console menu instead, stop setup
and run it again with `-Console`. For other machines where the browser page cannot be
reached, see [console setup](setup/run-setup-script.md#use-the-terminal-instead-of-a-browser).

## Why should I use this instead of Power Platform Pipelines?

Use ALM4Dataverse when a release has to carry several solutions, code built from
reviewed source, configuration data or scripts. Use
[Power Platform Pipelines](https://learn.microsoft.com/power-platform/alm/pipelines)
when each release is one solution, makers should deploy it from inside Power Apps, and
your targets can be Managed Environments.

You can use both in one organization, as long as each solution has one release path to a
target. [Why ALM4Dataverse](concepts/why-alm4dataverse.md) compares them, including what
you take on with a Git-based route.

## Do I Need Managed Environments Or Premium Power Platform Licenses?

ALM4Dataverse does not require Managed Environments for its target environments. It
uses your Azure DevOps, GitHub or GitLab pipeline plan, an Entra application identity, and
Dataverse APIs and tools. You still need the applicable Dataverse licenses, environment
access, and permissions for the identities and users who build and deploy. See
[responsibilities and limits](concepts/responsibilities.md) and
[platform pricing and runner limits](setup/platform-pricing-and-limits.md).

Power Platform Pipelines has different requirements. Microsoft requires all
non-development environments used in a pipeline to be Managed Environments, and Managed
Environments require licenses granting premium use rights. Development and host
environments have separate rules. Check Microsoft's current requirements before
comparing cost.

## Do We Have To Move To A Different Platform?

No. Setup supports Azure DevOps, GitHub and GitLab and generates pipelines or workflows
for the platform you choose. Don't move source control just to adopt ALM4Dataverse. If a
plan limit is blocking you, compare the cost of [a plan or runner change](setup/platform-limitations.md#choosing-between-github-azure-devops-and-gitlab)
with the cost of moving.

## Why Not Use The Power Platform CLI Or Our Own Pipeline YAML?

You can. The Power Platform CLI (`pac`) handles export, packing and import, and
ALM4Dataverse uses it too. The larger job is everything around those commands: numbered
builds, dependency ordering, target settings, process ownership, release selection and
recovery from partial failures. ALM4Dataverse supplies those from configuration for
GitHub Actions, Azure DevOps and GitLab CI instead of code you maintain. See [what building your own costs](concepts/why-alm4dataverse.md#what-building-your-own-costs).

If you need behavior outside the [configuration](config/alm-config.md) or
[pipeline contract](config/pipelines.md), use hooks first and a fork of the shared
repository only when hooks aren't enough.

## What If We Already Have Working Pipelines Or Build Tools Tasks?

Keep them if they work. Move an application only when the shared release model saves
more effort than maintaining your own. You can move
[one application at a time](concepts/why-alm4dataverse.md#run-it-beside-another-route).

Other Azure DevOps pipelines, GitHub workflows and GitLab pipelines in the same
organization are unaffected. Existing extension installations and service connections can
remain for them. On Azure DevOps, ALM4Dataverse uses the Power Platform Build Tools
extension and PAC CLI; on GitHub it uses GitHub Actions and PAC CLI; on GitLab it uses
GitLab CI runners and PAC CLI.

## Why would I use this instead of my own Pipelines/Workflows?

To configure the release instead of maintaining the code that performs it, especially
when several applications would otherwise each hold a copy. See
[Run It Across Many Repositories](concepts/why-alm4dataverse.md#run-it-across-many-repositories).

## What About ALM Accelerator For Power Platform?

Microsoft has deprecated the ALM Accelerator for Power Platform and is no longer adding
features or reviewing issues for it. Microsoft's current guidance points new scenarios
to Power Platform Pipelines or to source-control integration and extended pipelines with
Azure DevOps, GitHub, and other platforms. If you already use ALM Accelerator, plan a
transition rather than selecting it for a new project. ALM4Dataverse is an independent
choice for teams that want a repository-based flow on Azure DevOps, GitHub or GitLab.

## Do We Still Need To Set Up Branch Policies, Tests, And Backups?

Yes. ALM4Dataverse automates export, packaging, deployment, and release bookkeeping; it
does not decide who may merge or deploy, test your application, reset environments, or
guarantee rollback. Configure GitHub branch protection or rulesets, Azure DevOps branch
policies or GitLab protected branches and merge request approval rules, required
reviewers, functional tests, and environment backups yourself. The
[responsibilities and limits](concepts/responsibilities.md) page lists what setup leaves
to your team, and the [branching strategies](usage/branching-strategies.md) guide
explains how branches map to development and deployment environments.

## Do I Need A Second Repository For The Shared Code?

On Azure DevOps and GitLab, yes; on GitHub, no. Each application has its own
**application repository** for solution source, configuration, data, and workflows or
pipelines. The **shared repository** holds the reusable automation, so multiple
applications can use the same tested code.

- **Azure DevOps:** setup imports a copy of the shared repository into your project, and the pipelines reference it as `ALM4Dataverse`.
- **GitLab:** each generated job clones the shared GitLab project into `alm`, so configure a shared project path such as `group/ALM4Dataverse` or a fork.
- **GitHub:** workflows can use the public shared repository's actions directly; you do not need a second repository in your organization unless you want to maintain your own copy or fork.

> [!NOTE]
> **Advanced: packaged automation.** Each build includes the shared deployment scripts
> it used. Updating the shared version affects future builds, not existing release
> artifacts. See [updating](usage/updating.md).

## Can I Use Multiple Solutions Or Only Data?

Yes. List solutions by unique name in dependency order, with foundational solutions first.
If an application does not deploy any solutions, set `solutions = @()`. This is supported
for repositories that only package assets (such as configuration data, infrastructure
modules or templates) or run hooks. List any assets and hooks you need explicitly.
Even when there are no solutions, configure the identities and environment settings that
the operations you use still require, such as an application user for EXPORT or
deployment. Managed deployment is the normal downstream default; you can choose unmanaged
deployment for individual solutions.

## Why Are An Application User And A Service-Account User Both Needed?

The Entra application authenticates automation through a Dataverse application user.
It imports solutions and turns flows on. A separate Dataverse user, the service account
(also called the process owner), owns flows and other processes after deployment. They are
different identities, and [both need access to the flows' connections](components/flows.md#prepare-connections-and-ownership).
The service account also needs the relevant permissions and licensing;
setting its user name does not create a user or a connection. In Azure DevOps, identify
it with `DataverseServiceAccountUpn` in the variable group; on GitHub, use the
`DATAVERSESERVICEACCOUNTUPN` environment variable; on GitLab, use the environment-scoped
`DATAVERSESERVICEACCOUNTUPN` project variable. See
[Azure DevOps settings](config/azdo-environment-variable-group.md),
[GitHub settings](config/github-secrets.md) or
[GitLab settings](config/gitlab-variables.md).

## Does IMPORT Overwrite My Development Environment?

IMPORT builds the selected source and deploys it unmanaged. It is not a three-way merge,
a clean environment reset, or a guarantee that obsolete unmanaged components disappear.

> [!IMPORTANT]
> EXPORT and review maker changes before integrating upstream source and running IMPORT.
> Follow the [development synchronization procedure](usage/importing-changes.md) to preserve
> your work before updating the environment.

## Why Did EXPORT Produce No Commit Or No New Solution Version?

An unchanged export produces no commit. A commit that only changes data or hook output
can be created without changing a solution version. When a solution does change, EXPORT
increments its Dataverse version. See
[version increments](usage/exporting-changes.md#version-increments) for how the branch
name sets the starting major and minor version and when the minor or revision part
increases.

## Why Was A Solution Skipped During Deployment?

Deployment skips a solution when the target environment already has that same solution
version installed. Do not change a package in place and expect the same version to force
a reimport. Surrounding hooks, process activation, and publishing still run. Investigate
source/version and target state before rerunning; see [troubleshooting](usage/troubleshooting.md).

## Can I Roll Back By Deploying An Older Build?

Not reliably.

> [!CAUTION]
> An old package cannot undo every solution upgrade, component deletion, unmanaged layer,
> or data migration. Keep required artifacts and environment backups, and use a tested
> forward-fix or restore strategy. Tags record identity; they are not backups.
> See [recovery guidance](usage/deploying.md#retry-redeploy-and-recovery).

## Does BUILD Prove My Application Works?

BUILD always packages source. Optional Solution Checker provides static analysis;
optional deployment validation exercises installation/upgrade against a configured
Dataverse environment. Neither replaces functional tests. Validation modifies its target
and does not reset it automatically. PR checks must also be configured separately.
See [BUILD validation](usage/building-releases.md#build-validation). For a browser check of the newly installed version, configure [Playwright](usage/adding-ui-tests.md) at `postDeploy`.

## Is GitHub Free Enough?

For a public repository, it can be. For the supplied private-repository setup, no: GitHub
Free private repositories do not include environments, and the supplied jobs require
them. Paying for extra Actions minutes does not add environments. See
[Platform pricing and runner limits](setup/platform-pricing-and-limits.md) for free
allowances, paid costs, and the difference between environments and approval gates.

## Is GitLab Free Enough?

It can be for a small project, depending on your edition and runner setup. GitLab.com
Free includes a limited monthly compute-minutes allowance, but protected-environment
approval rules, hosted Windows runners and other features depend on your GitLab edition
or runner configuration. The generated pipeline defaults to a Windows runner tag, so
confirm that a suitable runner is available to your project. See
[Platform pricing and runner limits](setup/platform-pricing-and-limits.md) and
[GitLab manual setup](setup/gitlab-manual-setup.md).

## Why Is A Git Push Rejected For Workflow Files?

GitHub only lets credentials with the `workflow` permission create or update files under
`.github/workflows`. The GitHub CLI OAuth login does not request that scope by default.
Setup requests it for new logins and adds it to an existing OAuth login; if a push still
reports `without 'workflow' scope`, run `gh auth refresh -h github.com -s workflow` and
rerun. Fine-grained personal access tokens need **Workflows: Read and write**, and
classic tokens need the `workflow` scope.

## Where Do I Start When A Run Fails?

Record the operation, source branch/SHA, exact BUILD identity, target, and first failing
step. Check [troubleshooting](usage/troubleshooting.md) before retrying an import or
changing permissions. Remove secrets and sensitive record contents from any shared logs.
