# ALM4Dataverse

![ALM4Dataverse](logo.png)

Source-controlled application lifecycle management for Microsoft Dataverse, using
**Azure DevOps** or **GitHub Actions**. Export maker changes, build a numbered
deployment package, and promote that same package through your environments.

This repository contains the shared PowerShell automation, pipeline and action
templates, setup scripts, and the guides for operating and extending them. Basic
Dataverse solution knowledge is assumed.

## How It Works

```mermaid
flowchart LR
    Dev[Development Dataverse] -->|EXPORT| Source[Application repository]
    Source -->|BUILD| Package[Versioned deployment package]
    Package -->|DEPLOY| Test[Test environment]
    Package -->|DEPLOY after checks| Prod[Production environment]
    Source -->|IMPORT unmanaged| Dev
```

ALM4Dataverse uses one `alm-config.psd1` file to describe how your application should
be built and deployed. Guided setup provides visual editors for this file, or you can
edit it manually. Setup generates your pipelines or workflows from the config. For
later config edits, run the repository's `APPLY-CONFIG` pipeline or workflow to
regenerate them.

| Operation | Purpose | Result |
| --- | --- | --- |
| [APPLY-CONFIG](docs/config/pipelines.md#apply-config) | Apply committed `alm-config.psd1` changes | Regenerate the application's pipeline or workflow files from its configuration. |
| [EXPORT](docs/usage/exporting-changes.md) | Capture development changes | Unpacked solution source, version updates, optional data, and a pushed commit. |
| [BUILD](docs/usage/building-releases.md) | Package a selected source commit | Managed/unmanaged packages, configured assets, deployment scripts, and a dependency lock; optional checker and deployment validation. |
| [DEPLOY](docs/usage/deploying.md) | Promote an existing successful build | Target settings applied during import, process ownership/activation, hooks, and deployment history. No rebuild. |
| [IMPORT](docs/usage/importing-changes.md) | Synchronize a development environment | A build from source deployed unmanaged, including normal build/deployment hooks. |

Each application gets its own **application repository** holding its solution source,
configuration, data and small workflow or pipeline files. The reusable automation lives
in the **shared repository**: the public ALM4Dataverse repository, or a copy or fork that
your organization controls. Azure DevOps projects use an imported copy of the shared
repository; GitHub workflows use it directly. See the
[application repository layout](docs/concepts/application-repository.md) and the
[glossary](docs/concepts/glossary.md).

## Getting Started

The recommended way to run setup on Windows is
[ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/)
from the XrmToolBox Tool Library. The tool opens the same guided wizard inside XrmToolBox
and can also open the project dashboard; you do not need to connect to Dataverse first.

**Power Platform ToolBox Desktop is coming soon.** The same **ALM4Dataverse Setup and
Dashboard** tool is waiting for marketplace approval. Until it is approved, you can
[sideload it into Power Platform ToolBox](https://alm4dataverse.github.io/alm4dataverse-toolbox/stable/power-platform-toolbox-sideload/).

You can also run setup with the released PowerShell script in a terminal, in Azure Cloud
Shell or in a Dev Container. Pick a platform and follow its quickstart: it takes you from
nothing to a first test deployment using automated setup. The wizard asks only for the
choices it needs; pass `-Console` when you prefer the console menu.

- [Quickstart: GitHub Actions](docs/getting-started/quickstart-github.md)
- [Quickstart: Azure DevOps](docs/getting-started/quickstart-azdo.md)

Preview setup's proposed file changes before applying them. The menu shows where to
configure the application, and the review screen lets you inspect the generated changes.

<p align="center">
  <img src="docs/setup/screenshots/github-menu-existing-repository.png" alt="GitHub Actions setup menu with configuration sections and Preview changes and Apply changes buttons" width="49%">
  <img src="docs/setup/screenshots/github-setup-change-review.png" alt="Setup change review listing modified, deleted, and added workflow files before applying" width="49%">
</p>

Not sure which platform? Read
[Should I use Azure DevOps or GitHub?](docs/faqs.md#should-i-use-azure-devops-or-github)

> [!IMPORTANT]
> ALM4Dataverse doesn't create environments, test your application, or guarantee
> rollback. Read [responsibilities and limits](docs/concepts/responsibilities.md) before
> production depends on it.

## Project Dashboard

**PREVIEW:** The project dashboard gives you one view of recent commits,
development and deployment environments, running jobs, deployment results, pending
approvals and release coverage. Open it in
[ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/)
from XrmToolBox: choose **Dashboard** beside a saved target, or **Open dashboard** for a
selected folder or repository. You can also open it from guided setup, or run
`.\setup-github.ps1 -Dashboard` or `.\setup-azdo.ps1 -Dashboard` for a read-only view.
Start EXPORT and IMPORT, approve pending deployments and compare environments from the
dashboard; results may be incomplete or incorrect. See
[Project Dashboard guide](docs/setup/project-dashboard.md) for the full walkthrough.

![PREVIEW project dashboard showing branch lanes, recent commits, environment health, deployment approvals and release actions](docs/setup/screenshots/github-dashboard.png)

## Features

- Deploy one or more solutions in dependency order, with managed deployment by default
  and unmanaged deployment available per solution.
- Promote the same numbered package through every environment, with target-specific
  connection references, environment values and process ownership applied at deployment.
- Choose who can approve each deployment using your platform's approval controls, and
  work on separate development and deployment branches.
- Apply declarative security role, column security profile and team membership
  assignments during deployment.
- Export and deploy configuration data, including optional FetchXML queries, and run
  your own PowerShell hooks during export, build and deployment.
- Check solution quality and validate upgrades against a non-production environment
  before they reach production.
- **PREVIEW** Environment Analysis compares an environment with proposed and
  last-deployed builds, reports drift and deployment impact, and can run daily on a
  schedule; results may be incomplete or incorrect.

### Advanced Capabilities

- Enforce minimum versions for Dynamics 365 apps before deployment.
- Deploy Dataverse plug-ins with managed identities that use per-environment
  application IDs and federated credentials.
- Package and deploy Bicep or Terraform modules, SharePoint PnP template sets, classic
  Power Pages sites, Power Pages code sites built from source, and Dataverse components
  built from source such as plug-ins, web resources and Code Apps.
- Pin module and PAC CLI dependencies for repeatable builds, and use configurable
  self-hosted runners or job containers when hosted runners do not fit.
- Run on Microsoft public cloud, with cloud selection also covering test, preproduction,
  US Government and China endpoints (only public cloud is tested so far), and
  experimental Copilot Managed Runtime (CMR) app support, including repositories that
  do not include Dataverse.

## How It Compares

![Comparison of ALM4Dataverse, Power Platform Pipelines and hand-crafted Azure DevOps or GitHub pipelines across common Dataverse application ALM capabilities, each marked as standard, by extension, or not present](docs/alm4dataverse-vs-power-platform-pipelines.drawio.png)

For when each approach fits, see the FAQ on
[Power Platform Pipelines and alternatives](docs/faqs.md#why-should-i-use-this-instead-of-power-platform-pipelines).
It covers Managed Environment licensing, keeping existing pipelines, using both
approaches in one organization, and the retirement of the ALM Accelerator.

## Documentation

Read the published documentation at [alm4dataverse.github.io](https://alm4dataverse.github.io/).
The site opens the latest stable release by default and keeps recent versions in the
version selector. It also has sections for the PowerShell module, Migration4Dataverse,
the ALM4Dataverse Azure DevOps extensions and the ToolBox plugins.

### Set Up

| Platform | Guides |
| --- | --- |
| GitHub Actions | [Quickstart](docs/getting-started/quickstart-github.md), [automated setup](docs/setup/automated-setup.md), [manual setup](docs/setup/github-manual-setup.md), [environment checklist](docs/setup/github-variables.md) |
| Azure DevOps | [Quickstart](docs/getting-started/quickstart-azdo.md), [requirements](docs/setup/azdo-organisation-requirements.md), [automated setup](docs/setup/automated-setup.md), [manual setup](docs/setup/azdo-manual-setup.md) |

For optional wizard steps, see the
[complete list of optional configuration guides](docs/setup/automated-setup.md#4-review-optional-configuration),
including [solutions and Solution Checker](docs/setup/solutions-and-solution-checker.md),
[Dynamics 365 apps](docs/setup/d365-apps.md),
[organization and Power Platform settings](docs/setup/configuration-settings.md),
[component mappings](docs/setup/component-mappings.md),
[classic Power Pages sites](docs/setup/classic-power-pages.md),
[configuration data](docs/setup/data-configuration.md),
[assets and hooks](docs/setup/assets-and-hooks.md),
[SharePoint PnP templates](docs/setup/sharepoint-pnp.md),
[Bicep and Terraform modules](docs/setup/infrastructure-modules.md),
[runtime and dependency versions](docs/setup/runtime-dependencies.md),
[build, export and deployment tuning](docs/setup/build-export-tuning.md),
[security assignments](docs/setup/security-assignments.md) and
[advanced settings](docs/setup/advanced-settings.md). For applying a committed
configuration without the wizard, see
[Apply a Committed Configuration](docs/setup/apply-committed-config.md). For
terminal-based setup, see [console setup](docs/setup/console-setup.md).

### Use It Day To Day

- [Branching strategies](docs/usage/branching-strategies.md): choose development and promotion branches.
- [Exporting changes](docs/usage/exporting-changes.md): capture maker changes and understand version increments.
- [Building releases](docs/usage/building-releases.md): artifacts, checker reports, deployment validation, and GitHub Release cleanup.
- [Deploying](docs/usage/deploying.md): select builds, promote, retry, redeploy, and plan recovery.
- [Versioning configuration data](docs/usage/versioning-configuration-data.md): export, FetchXML-query, and deploy configuration records declaratively.
- [Importing changes](docs/usage/importing-changes.md): synchronize development from source.
- [Troubleshooting](docs/usage/troubleshooting.md): diagnose authentication, triggers, packaging, imports, and missing artifacts.

### Extend And Customize

- [Writing hooks](docs/usage/writing-hooks.md): run your own PowerShell during export, build and deployment.
- [Advanced data import and export with hooks](docs/config/example-hooks/data-import-export.md): hook-based configuration-data moves when the declarative setting is not enough.
- [Adding solutions, plug-ins, web resources, and Code Apps](docs/usage/adding-dataverse-components.md): build components from source into solutions.
- [Adding Azure resources](docs/usage/adding-azure-resources.md): develop and deploy Bicep or Terraform alongside your application.
- [Updating and customizing](docs/usage/updating.md): shared-code upgrades, forks, re-running setup, and credential rotation.
- [Upgrade notes](docs/usage/upgrade-notes.md): breaking changes that need action when you move to a newer shared version.

### Reference

- [ALM4Dataverse CLI](docs/cli/overview.md): `alm4d` commands for setup, configuration, plans, operations and the dashboard, with an [agent guide](docs/cli/agents.md).
- [ALM configuration](docs/config/alm-config.md): every application/default setting, merge behavior, hook context, checker, and timeout.
- [Pipelines, actions, and scripts](docs/config/pipelines.md): inputs, outputs, parameters, permissions, and direct PowerShell usage.
- [Git tag catalog](docs/config/git-tags.md): solution reservations, build identities, deployment pointers, gates, and cleanup metadata.
- [GitHub variables and secrets](docs/config/github-secrets.md): credentials, prefixes, secret selection, and OIDC.
- [Azure DevOps variable groups](docs/config/azdo-environment-variable-group.md): process owner, target values, and secrets.
- [Azure DevOps service connections](docs/config/azdo-environment-service-connection.md): authentication and authorization.
- [Frequently asked questions](docs/faqs.md)

### AI Agents

Application repositories created by setup include an
[`AGENTS.md`](copy-to-your-repo/AGENTS.md) that tells coding agents which shared
framework is in use, which files they may change, and where the guides for the pinned
version live. Ask an agent to read it before it changes Dataverse components or ALM
configuration. Agents working on this repository should start with the root
[`AGENTS.md`](AGENTS.md).

## Contributing And Support

- [Contributing](CONTRIBUTING.md): how to propose changes, run checks, and write documentation.
- [Security policy](SECURITY.md): how to report a vulnerability privately.
- [Maintainer guide](docs/maintainers.md): source map, tests, dependency updates, and shared releases.
- [PowerShell development](docs/development/powershell.md): local checks, analyzer policy, and coverage.
- [Maintainer scripts and checks](.github/scripts/README.md)
