# Start Here

Use this page to find the documentation for the task in front of you.

| Your task | Where to go |
| --- | --- |
| A deployment failed or didn't start | [Troubleshooting](usage/troubleshooting.md) and [retry or recovery](usage/deploying.md#retry-redeploy-and-recovery) |
| Identify the build running in an environment | [Deployment tags](usage/deploying.md#deployment-tags) and [project dashboard (PREVIEW)](setup/project-dashboard.md) |
| Change a setting | [Find the editor, key and command](config/alm-config.md#find-a-setting), then [regenerate from committed configuration](setup/apply-committed-config.md) if editing by hand |
| Decide whether ALM4Dataverse fits | [Why ALM4Dataverse](concepts/why-alm4dataverse.md), including when to choose something else |
| Plan environments, solutions and releases | [Plan how you'll work](#plan-how-youll-work) |
| Decide which checks to enable | [Quality and validation](usage/quality-and-validation.md) and [preview limits](usage/preview-features.md) |
| Upgrade or automate | [Check your pin](concepts/versioning-and-pinning.md), [update an application](usage/updating.md) or [use the CLI](cli/overview.md) |

## Plan How You'll Work

You don't need to read these before trying a quickstart. Read them before production depends on
the answers.

| Decision | Read |
| --- | --- |
| Which controls matter, and who owns each one | [Principles and ownership](concepts/principles.md) |
| How many environments, and what each is for | [Environments](concepts/environments.md) |
| How to divide solutions, and move from unmanaged to managed | [Solutions](concepts/solutions.md) |
| Why users see something other than what you deployed | [Solution layers](concepts/solution-layers.md) |
| What belongs in Git and who protects it | [Source control](concepts/source-control.md), then [branching strategies](usage/branching-strategies.md) |
| Which values and connections change per environment | [Settings and connections](concepts/settings-and-connections.md) |
| Who deploys, who owns the flows and who gets access | [Identities and access](concepts/identities-and-access.md) |
| How to move reference data and existing records | [Data and migration](concepts/data-and-migration.md) |
| What a build must prove, and what runs with your credentials | [Builds and supply chain](concepts/builds-and-supply-chain.md) |
| What to test, where and when | [Testing](concepts/testing.md) |
| Who approves, how often you release, and how to release later | [Approvals and releases](concepts/approvals-and-releases.md) |
| What to do when a release goes wrong | [Recovery and operations](concepts/recovery-and-operations.md) |
| How to let AI agents change your application | [AI agents](concepts/ai-agents.md) |

Some components need extra care in a release: [canvas apps](components/canvas-apps.md),
[cloud and desktop flows](components/flows.md), [custom connectors](components/custom-connectors.md),
[Copilot Studio agents](components/copilot-studio.md) and [dataflows](components/dataflows.md).

## Set Up Your First Application

Check [responsibilities and limits](concepts/responsibilities.md) and [platform requirements](setup/platform-limitations.md).
For Dataverse, have development and test environments ready. A GitHub or Azure DevOps
environment holds deployment controls; creating one doesn't create a Dataverse database.

Follow **one** quickstart: [GitHub Actions](getting-started/quickstart-github.md) or
[Azure DevOps](getting-started/quickstart-azdo.md). Both include [guided setup](setup/automated-setup.md)
and return you to EXPORT, BUILD and the first test deployment. Don't run setup a second time.
If your administrators provision resources separately, use [GitHub manual setup](setup/github-manual-setup.md)
or [Azure DevOps manual setup](setup/azdo-manual-setup.md).

Before following a reference, check which release your application uses. From a configured
application checkout run `./alm4d.ps1 version status` and select the corresponding docs version.
The stable pages describe the current release, not necessarily your pin.

## Understand The Core Model

- [Application Repository Layout](concepts/application-repository.md): what belongs in the
  application repository and what setup generates.
- [Versioning And Pinning](concepts/versioning-and-pinning.md): how the shared repository,
  branch, tag, commit, compatibility profile, and template version relate.
- [Glossary](concepts/glossary.md): meanings for environments, identities, packages,
  operations, and shared-source terms.
- [Shared Repository Updates](usage/updating.md): how setup initializes
  or updates a shared repository.
- [Updating And Customizing ALM4Dataverse](usage/updating.md): choose and update a shared
  version, fast-forward an unmodified fork, and roll out upgrades.

## Configure Your Application

Setup guides cover the wizard editors and configuration options:

- [Solutions And Solution Checker](setup/solutions-and-solution-checker.md)
- [Component Mappings](setup/component-mappings.md)
- [Dynamics 365 Apps](setup/d365-apps.md)
- [Configuration Data](usage/versioning-configuration-data.md)
- [Assets And Hooks](usage/writing-hooks.md) and [Deployment Ordering](setup/deployment-ordering.md)
- [Configuration Settings](setup/configuration-settings.md)
- [Dataverse Requirement](setup/dataverse-requirement.md)
- [Dataverse Runtime Values](setup/dataverse-runtime-values.md)
- [Environment Value Sources](usage/environment-value-sources.md)
- [Security Assignments](usage/security-assignments.md)
- [Classic Power Pages Sites](setup/classic-power-pages.md) and
  [Copilot Managed Runtime Apps](usage/copilot-managed-runtime-apps.md)
- [Power BI And Fabric](usage/powerbi-fabric.md), [SharePoint PnP](usage/sharepoint-pnp-templates.md), and
  [Azure Infrastructure Modules](usage/adding-azure-resources.md)
- [Playwright UI Tests](usage/adding-ui-tests.md)
- [Runtime And Dependency Versions](setup/runtime-dependencies.md),
  [Build, Export, And Deployment Tuning](setup/build-export-tuning.md), and
  [Advanced Settings](setup/advanced-settings.md)
- [Package Deployer (PREVIEW)](setup/build-export-tuning.md#package-deployer-preview)
- [Recommended Static Analysis](setup/static-analysis.md)
- [Warning Suppressions And Error-Level Warnings](config/configuration-warnings.md)
- [Deployment Assurance (PREVIEW)](usage/deployment-assurance.md)
- [Apply a committed configuration](setup/apply-committed-config.md) without provisioning resources

Use [ALM Configuration](config/alm-config.md) for every setting, default, merge rule, and
configuration example.

## Run And Improve Releases

- [Branching Strategies](usage/branching-strategies.md) shows how branches map to
  development, validation, and deployment environments.
- [Exporting Changes](usage/exporting-changes.md) captures development work in source
  control.
- [Building Releases](usage/building-releases.md) creates one numbered package, optional
  Solution Checker and deployment validation, and configuration warnings.
- [Deploying](usage/deploying.md) promotes that package and covers monitoring, retry,
  redeploy, and recovery.
- [Environment Analysis (PREVIEW)](usage/environment-analysis.md) compares the target with the proposed and last-deployed builds. Results can be incomplete or incorrect.
- [Importing Changes](usage/importing-changes.md) synchronizes an existing development environment from source. It does not reset it.
- [Quality And Validation](usage/quality-and-validation.md) maps all checks to where they
  run and what they prove.
- [Versioning Configuration Data](usage/versioning-configuration-data.md),
  [Environment Value Sources](usage/environment-value-sources.md), and
  [Writing Hooks](usage/writing-hooks.md) cover data and customization.
- [Copilot Managed Runtime apps (PREVIEW, experimental)](usage/copilot-managed-runtime-apps.md) covers source and artifact deployment, including apps without Dataverse.
- [Adding Dataverse Components](usage/adding-dataverse-components.md),
  [Adding UI Tests](usage/adding-ui-tests.md),
  [Managed Identities](usage/managed-identities.md),
  [Security Assignments](usage/security-assignments.md),
  [Power BI And Fabric](usage/powerbi-fabric.md),
  [SharePoint PnP Templates](usage/sharepoint-pnp-templates.md), and
  [Azure Resources](usage/adding-azure-resources.md) cover larger feature areas.

## Update And Maintain Shared Automation

- [Updating And Customizing ALM4Dataverse](usage/updating.md) is the procedure for updating
  applications, fast-forwarding copies, and tracking upstream releases.
- [Versioning And Pinning](concepts/versioning-and-pinning.md) explains the underlying
  choices.
- [Upgrade Notes](usage/upgrade-notes.md) lists breaking changes that require action.
- [Shared Repository Updates](usage/updating.md) explains setup's
  fast-forward, rebase, reset, and backup behavior.

## Automate With The CLI

- [CLI Overview](cli/overview.md) explains the `alm4d` command-line interface for
  configuration, planning, day-2 operations, and the dashboard.
- [Scaffold Commands](cli/scaffold.md) create starter projects for plug-ins, web
  resources, Code Apps, code sites, modules, SharePoint, Fabric and hooks.
- [Using The CLI From Agents](cli/agents.md) covers safe unattended operation, change
  sets, plans, results, and troubleshooting.

## Reference And Help

- [ALM Configuration](config/alm-config.md)
- [Pipelines, Actions, And Scripts](config/pipelines.md)
- [Configuration Warnings](config/configuration-warnings.md)
- [Git Tag Catalog](config/git-tags.md)
- [GitHub Variables And Secrets](config/github-secrets.md)
- [Azure DevOps Variable Groups](config/azdo-environment-variable-group.md)
- [Azure DevOps Service Connections](config/azdo-environment-service-connection.md)
- [Platform Pricing And Limits](setup/platform-pricing-and-limits.md)
- [Frequently Asked Questions](faqs.md)
- [Troubleshooting](usage/troubleshooting.md)
- [Preview And Experimental Features](usage/preview-features.md)

## Contribute Or Maintain

- [Maintainer Guide](../.github/contributing/maintainers.md)
- [PowerShell Development](../.github/contributing/powershell.md)
- [Setup End-To-End Harness](../.github/contributing/setup-e2e.md)
- [Contributing](../CONTRIBUTING.md)
