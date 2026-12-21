# Start Here

Use this page to find the guide for the task in front of you. The
[Enterprise ALM for Power Platform](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/)
guide explains the wider principles and compares delivery approaches. These pages explain
how to configure and operate ALM4Dataverse.

- **Set up your first application:** follow the GitHub Actions or Azure DevOps quickstart, then [Automated Setup](setup/automated-setup.md).
- **Configure a feature or environment value:** use the setup guides and the [ALM configuration reference](config/alm-config.md).
- **Run or improve a release:** see [Quality And Validation](usage/quality-and-validation.md) for where checks fit, or [EXPORT](usage/exporting-changes.md), [BUILD](usage/building-releases.md), [DEPLOY](usage/deploying.md), and [IMPORT](usage/importing-changes.md).
- **Update ALM4Dataverse or maintain a shared copy:** start with [Updating And Customizing](usage/updating.md).
- **Automate with a coding agent or script:** read the [CLI overview](cli/overview.md) and [agent guide](cli/agents.md).
- **Look up a setting, warning, command, or tag:** use [Reference and Help](#reference-and-help).

## Set Up Your First Application

1. Choose your platform: [GitHub Actions](getting-started/quickstart-github.md) or
   [Azure DevOps](getting-started/quickstart-azdo.md).
2. Follow [Automated Setup](setup/automated-setup.md) to create or configure the
   application repository, shared repository, identities, environments, and first
   workflows or pipelines.
3. Review [Responsibilities And Limits](concepts/responsibilities.md) before relying on
   automation for production.

If you prefer to create resources yourself, use
[GitHub Actions Manual Setup](setup/github-manual-setup.md) or
[Azure DevOps Manual Setup](setup/azdo-manual-setup.md).

## Understand The Core Model

- [Application Repository Layout](concepts/application-repository.md): what belongs in the
  application repository and what setup generates.
- [Versioning And Pinning](concepts/versioning-and-pinning.md): how the shared repository,
  branch, tag, commit, compatibility profile, and template version relate.
- [Glossary](concepts/glossary.md): meanings for environments, identities, packages,
  operations, and shared-source terms.
- [Shared Repository Updates](setup/shared-repository-updates.md): how setup initializes
  or updates a shared repository.
- [Updating And Customizing ALM4Dataverse](usage/updating.md): choose and update a shared
  version, fast-forward an unmodified fork, and roll out upgrades.

## Configure Your Application

Setup guides cover the wizard editors and configuration options:

- [Solutions And Solution Checker](setup/solutions-and-solution-checker.md)
- [Component Mappings](setup/component-mappings.md)
- [Dynamics 365 Apps](setup/d365-apps.md)
- [Configuration Data](setup/data-configuration.md)
- [Assets And Hooks](setup/assets-and-hooks.md)
- [Configuration Settings](setup/configuration-settings.md)
- [Dataverse Runtime Values](setup/dataverse-runtime-values.md)
- [Environment Value Sources](setup/environment-value-sources.md)
- [Security Assignments](setup/security-assignments.md)
- [Classic Power Pages Sites](setup/classic-power-pages.md) and
  [Copilot Managed Runtime Apps](setup/cmr.md)
- [Power BI And Fabric](setup/fabric.md), [SharePoint PnP](setup/sharepoint-pnp.md), and
  [Azure Infrastructure Modules](setup/infrastructure-modules.md)
- [Playwright UI Tests](setup/playwright-tests.md)
- [Runtime And Dependency Versions](setup/runtime-dependencies.md),
  [Build, Export, And Deployment Tuning](setup/build-export-tuning.md), and
  [Advanced Settings](setup/advanced-settings.md)
- [Recommended Static Analysis](setup/static-analysis.md)
- [Warning Suppressions And Error-Level Warnings](config/configuration-warnings.md)
- [Deployment Assurance](setup/deployment-assurance.md)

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
- [Environment Analysis](usage/environment-analysis.md) compares an environment with the
  proposed and last-deployed builds.
- [Importing Changes](usage/importing-changes.md) rebuilds a development environment from
  source.
- [Quality And Validation](usage/quality-and-validation.md) maps all checks to where they
  run and what they prove.
- [Versioning Configuration Data](usage/versioning-configuration-data.md),
  [Environment Value Sources](usage/environment-value-sources.md), and
  [Writing Hooks](usage/writing-hooks.md) cover data and customization.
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
- [Shared Repository Updates](setup/shared-repository-updates.md) explains setup's
  fast-forward, rebase, reset, and backup behavior.

## Automate With The CLI

- [CLI Overview](cli/overview.md) explains the `alm4d` command-line interface for
  configuration, planning, day-2 operations, and the dashboard.
- [Using The CLI From Agents](cli/agents.md) covers safe unattended operation, change
  sets, plans, results, and troubleshooting.

## Reference And Help

- [ALM Configuration](config/alm-config.md)
- [Pipelines, Actions, And Scripts](config/pipelines.md)
- [Configuration Warnings](config/configuration-warnings.md)
- [Recommended Static Analysis](concepts/static-analysis.md)
- [Git Tag Catalog](config/git-tags.md)
- [GitHub Variables And Secrets](config/github-secrets.md)
- [Azure DevOps Variable Groups](config/azdo-environment-variable-group.md)
- [Azure DevOps Service Connections](config/azdo-environment-service-connection.md)
- [Platform Pricing And Limits](setup/platform-pricing-and-limits.md)
- [Frequently Asked Questions](faqs.md)
- [Troubleshooting](usage/troubleshooting.md)
- [Preview And Experimental Features](usage/preview-features.md)

## Contribute Or Maintain

- [Maintainer Guide](maintainers.md)
- [PowerShell Development](development/powershell.md)
- [Setup End-To-End Harness](development/setup-e2e.md)
- [Contributing](../CONTRIBUTING.md)
