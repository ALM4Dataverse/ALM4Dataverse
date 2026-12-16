# Frequently Asked Questions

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

Choose the approach that fits your delivery process. Power Platform Pipelines provides
an integrated maker-facing deployment experience. ALM4Dataverse is intended for teams
that want Git-based source control, branch/PR policies, reusable Azure DevOps or GitHub
automation, and PowerShell hooks for data and other deployment tasks.

ALM4Dataverse also means operating repositories, identities, pipeline permissions,
retention, and custom hooks. It is not a replacement for Dataverse governance, licensing,
backups, or functional testing. Start with the [workflow overview](../README.md#how-it-works)
and [setup choices](../README.md#getting-started).

## Why would I use this instead of my own Pipelines/Workflows?

It supplies shared implementations for packing, dependency-aware solution deployment,
connection references, Dataverse values, process ownership/activation, release selection,
and extension hooks. You configure those behaviors instead of maintaining copies of
each step. Review the [configuration](config/alm-config.md) and [pipeline reference](config/pipelines.md)
to decide whether the existing behavior fits; hooks and forks remain options where it does not.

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
See [BUILD validation](usage/building-releases.md#build-validation).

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
