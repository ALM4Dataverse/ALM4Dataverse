# Frequently Asked Questions

> **Concepts first:** If you're weighing an existing pipeline against a shared implementation, [compare the controls and ownership costs](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/approach-comparison/). For setup and operating questions, use the answers below.

## Where Should I Start?

Use [Start Here](start-here.md) to choose a guide for your task. For a first
application, follow the [GitHub Actions](getting-started/quickstart-github.md) or
[Azure DevOps](getting-started/quickstart-azdo.md) quickstart. For an existing
application, start with [Automated Setup](setup/automated-setup.md) or
[Updating And Customizing ALM4Dataverse](usage/updating.md).

For ownership and limits before production, read
[Responsibilities And Limits](concepts/responsibilities.md). For what the available
checks prove, see [Quality And Validation](usage/quality-and-validation.md).

## Should I Use Azure DevOps Or GitHub?

Start with the platform your organization already uses and licenses. Both run the same
core ALM4Dataverse automation.

| If this fits your team | Choose | Why |
| --- | --- | --- |
| You already use Azure DevOps, or need deployment approvals on private repositories at low cost | Azure DevOps | Environment approval checks are included without a separate premium approval plan, and paid hosted capacity is a flat monthly purchase. |
| You already use GitHub, or want free hosted CI for a public repository | GitHub | Public repositories can use standard GitHub-hosted runners for free. Private repositories need a plan that includes environments. |
| You need private repositories with independent required-reviewer approvals | Azure DevOps, or GitHub Enterprise Cloud | Private GitHub repositories can have environments on Pro or Team, but required-reviewer approvals need Enterprise Cloud. |

For current plan allowances, maximum job durations, monthly costs and official pricing
links, see [Platform pricing and runner limits](setup/platform-pricing-and-limits.md).

## Can I Run Setup Without Installing PowerShell On My Computer?

Yes. Both setup scripts can run in [Azure Cloud Shell](https://shell.azure.com), which
provides PowerShell in your browser without installing anything on your computer. Choose
**PowerShell** in Cloud Shell, then follow the Cloud Shell instructions for
[GitHub Actions](setup/automated-setup.md#github-actions) or
[Azure DevOps](setup/automated-setup.md#azure-devops). Cloud Shell has no local browser,
so setup prints the port to expose through the Cloud Shell **Web preview** menu; the
guided wizard opens in the new browser tab. To use the console menu instead, stop setup
and run it again with `-Console`. For other machines where the browser page cannot be
reached, see [console setup](setup/console-setup.md).

## Why should I use this instead of Power Platform Pipelines?

Both approaches can move Dataverse solutions between environments. The right choice
depends on who owns the release process, how much control you need, and what your
organization already licenses.

[Power Platform Pipelines](https://learn.microsoft.com/power-platform/alm/pipelines)
is the in-product, maker-facing option. It may fit better when:

- Makers should start deployments inside Power Apps without using Git, YAML, or a
  separate pipeline platform.
- Deploying one solution at a time from one development environment per solution covers
  your workflow.
- You need solutions and their connection references or environment variables, but not
  configuration data, custom packaging, or PowerShell deployment hooks in the same
  release. Power Platform Pipelines deploys solutions, not table records.
- Every target environment can be a Managed Environment and you already have the
  required premium use rights.

ALM4Dataverse is intended for teams that want Git-based source control,
branch and pull-request policies, reusable Azure DevOps or GitHub automation, and
repeatable packages that can include configuration data, assets, and PowerShell hooks.
It also lets different applications and branches use their own source repository,
release path, and environment mappings. It is not a better choice just because it has
more features: it also means operating repositories, identities, pipeline permissions,
retention, and custom hooks.

You can use both approaches in one organization. For example, keep Power Platform
Pipelines for simple maker-led apps and use ALM4Dataverse for applications that need a
repository-based release process. Promote each solution through one path so there is a
single deployment history and approval trail. Start with the
[release workflow](start-here.md#run-and-improve-releases) and
[setup choices](start-here.md#set-up-your-first-application).

## Do I Need Managed Environments Or Premium Power Platform Licenses?

ALM4Dataverse does not require Managed Environments for its target environments. It
uses your Azure DevOps or GitHub pipeline plan, an Entra application identity, and
Dataverse APIs and tools. You still need the applicable Dataverse licenses, environment
access, and permissions for the identities and users who build and deploy. See
[responsibilities and limits](concepts/responsibilities.md) and
[platform pricing and runner limits](setup/platform-pricing-and-limits.md).

Power Platform Pipelines has different requirements. Microsoft requires all
non-development environments used in a pipeline to be Managed Environments, and Managed
Environments require licenses granting premium use rights. Development and host
environments have separate rules. Check Microsoft's current requirements before
comparing cost.

## Do We Have To Move From Azure DevOps To GitHub?

No. Setup supports both Azure DevOps and GitHub and generates pipelines or workflows for
the platform you choose. Do not move source control just to adopt ALM4Dataverse. Choose
the platform where your team already works and whose approval, billing, and runner
model fits your organization; see
[Should I use Azure DevOps or GitHub?](#should-i-use-azure-devops-or-github) and
[platform pricing and runner limits](setup/platform-pricing-and-limits.md).

## Why Not Use The Power Platform CLI Or Our Own Pipeline YAML?

The Power Platform CLI (`pac`) performs solution export, packing, import, and many
environment operations. Writing your own YAML around it is a valid approach, especially
when you already have a maintained pipeline framework. ALM4Dataverse uses PAC CLI and
GitHub or Azure DevOps automation to supply the surrounding workflow: a
configuration-driven setup, numbered immutable builds, dependency ordering, target
connection and environment settings, process ownership, release selection, and
PowerShell hooks. You configure
those behaviors instead of maintaining a copy of each step.

It is not an all-or-nothing replacement for your existing pipelines. Other Azure DevOps pipelines
or GitHub workflows in the same organization are unaffected, and you can adopt
ALM4Dataverse for one application at a time. If a scenario needs behavior outside the
[configuration](config/alm-config.md) or [pipeline contract](config/pipelines.md), use
hooks or a fork of the shared repository instead of forcing the flow into the supplied
templates.

## What If We Already Have Working Pipelines Or Build Tools Tasks?

Keeping a pipeline that already works is a valid choice. Compare it with the
[configuration choices](start-here.md#configure-your-application) and
[when Power Platform Pipelines fits better](#why-should-i-use-this-instead-of-power-platform-pipelines),
and move an application only when the shared release model, configuration data, hooks,
or setup saves more effort than maintaining your own implementation.

ALM4Dataverse does not remove the underlying platform tools. On Azure DevOps it still
uses the Power Platform Build Tools extension and PAC CLI; on GitHub it uses GitHub
Actions and PAC CLI. Existing extension installations, service connections, and other
pipelines can remain for work outside the migrated applications.

## Why would I use this instead of my own Pipelines/Workflows?

It supplies shared implementations for packing, dependency-aware solution deployment,
connection references, Dataverse values, process ownership/activation, release selection,
and extension hooks. You configure those behaviors instead of maintaining copies of
each step. Review the [configuration](config/alm-config.md) and [pipeline reference](config/pipelines.md)
to decide whether the existing behavior fits; hooks and forks remain options where it does not.

## What About ALM Accelerator For Power Platform?

Microsoft has deprecated the ALM Accelerator for Power Platform and is no longer adding
features or reviewing issues for it. Microsoft's current guidance points new scenarios
to Power Platform Pipelines or to source-control integration and extended pipelines with
Azure DevOps, GitHub, and other platforms. If you already use ALM Accelerator, plan a
transition rather than selecting it for a new project. ALM4Dataverse is an independent
choice for teams that want a repository-based flow on Azure DevOps or GitHub.

## Do We Still Need To Set Up Branch Policies, Tests, And Backups?

Yes. ALM4Dataverse automates export, packaging, deployment, and release bookkeeping; it
does not decide who may merge or deploy, test your application, reset environments, or
guarantee rollback. Configure GitHub or Azure DevOps branch policies or rulesets, required
reviewers, functional tests, and environment backups yourself. The
[responsibilities and limits](concepts/responsibilities.md) page lists what setup leaves
to your team, and the [branching strategies](usage/branching-strategies.md) guide
explains how branches map to development and deployment environments.

## Do I Need A Second Repository For The Shared Code?

On Azure DevOps, yes; on GitHub, no. Each application has its own **application
repository** for solution source, configuration, data, and workflows or pipelines. The
**shared repository** holds the reusable automation, so multiple applications can use
the same tested code.

- **Azure DevOps:** setup imports a copy of the shared repository into your project, and the pipelines reference it as `ALM4Dataverse`.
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
A separate Dataverse user, the service account (also called the process owner), owns and
activates flows and other processes after deployment. They are different identities.
The service account needs the relevant permissions, licensing and access to connections;
setting its user name does not create a user or a connection. In Azure DevOps, identify
it with `DataverseServiceAccountUpn` in the variable group; on GitHub, use the
`DATAVERSESERVICEACCOUNTUPN` environment variable. See
[Azure DevOps settings](config/azdo-environment-variable-group.md) or
[GitHub settings](config/github-secrets.md).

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
See [BUILD validation](usage/building-releases.md#build-validation). For a browser check of the newly installed version, configure [Playwright](setup/playwright-tests.md) at `postDeploy`.

## Is GitHub Free Enough?

For a public repository, it can be. For the supplied private-repository setup, no: GitHub
Free private repositories do not include environments, and the supplied jobs require
them. Paying for extra Actions minutes does not add environments. See
[Platform pricing and runner limits](setup/platform-pricing-and-limits.md) for free
allowances, paid costs, and the difference between environments and approval gates.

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
