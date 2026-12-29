# ALM4Dataverse

![ALM4Dataverse](logo.png)

Source-controlled application lifecycle management for Microsoft Dataverse, using
**Azure DevOps**, **GitHub Actions** or **GitLab CI**. Export maker changes, build a
numbered deployment package, and promote that same package through your environments.

| What do you need to do? | Start here |
| --- | --- |
| Decide whether it fits | [Why ALM4Dataverse](https://alm4dataverse.github.io/stable/concepts/why-alm4dataverse/) compares the alternatives, including when to choose one of them. |
| See what changes for your team | [How your team works](https://alm4dataverse.github.io/stable/concepts/how-your-team-works/) shows a normal week, who does what, and the rules that prevent lost work. |
| Deploy to test | [Prepare](https://alm4dataverse.github.io/stable/getting-started/prepare/), then follow the [GitHub Actions quickstart](https://alm4dataverse.github.io/stable/getting-started/quickstart-github/), [Azure DevOps quickstart](https://alm4dataverse.github.io/stable/getting-started/quickstart-azdo/) or [GitLab CI quickstart](https://alm4dataverse.github.io/stable/getting-started/quickstart-gitlab/). |
| Operate an existing release | [Select a build](https://alm4dataverse.github.io/stable/usage/deploying/), [investigate a failure](https://alm4dataverse.github.io/stable/usage/troubleshooting/) or [update the shared version](https://alm4dataverse.github.io/stable/usage/updating/). |

## How It Works

```mermaid
flowchart LR
    Dev[Development Dataverse] -->|EXPORT| Source[Application repository]
    Source -->|BUILD| Package[Numbered package]
    Package -->|DEPLOY| Test[Test environment]
    Package -->|DEPLOY after checks| Prod[Production environment]
    Source -->|IMPORT unmanaged| Dev
```

Your application repository holds solution source, `alm-config.psd1`, optional data,
assets and scripts. Guided setup generates small workflows or pipelines that use a
shared version of ALM4Dataverse. GitHub can use the public repository directly;
Azure DevOps and GitLab CI clone a shared copy, in Azure Repos or a GitLab project.

- **EXPORT** commits the configured maker changes directly to the selected branch.
  Use an integration branch when changes must be reviewed before reaching `main`.
- **BUILD** packs solutions and supporting files from one commit, records dependencies
  and can check packages or rehearse deployment in a validation environment.
- **DEPLOY** uses a successful build, orders the work and applies target values,
  connections, ownership and optional security assignments. Managed solutions are the default.
- **IMPORT** rebuilds from source and synchronizes development using unmanaged solutions.
  Save outstanding maker work first. It's not a merge or rollback.
- **APPLY-CONFIG** regenerates files from committed settings. It doesn't provision
  resources. [Review and publish the changes](https://alm4dataverse.github.io/stable/setup/apply-committed-config/).

## Getting Started

For a Dataverse app, prepare development and test environments, an application identity
per environment and a licensed process owner. Setup can create application users with
broad administrative roles. Check [responsibilities and limits](https://alm4dataverse.github.io/stable/concepts/responsibilities/)
and [platform requirements](https://alm4dataverse.github.io/stable/setup/platform-pricing-and-limits/) first.

On Windows, open [ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/)
in XrmToolBox. The quickstarts also cover the released PowerShell scripts. Use
[guided setup](https://alm4dataverse.github.io/stable/setup/automated-setup/) for the walkthrough.

> [!IMPORTANT]
> Preview shows the work **still to do**. Some actions you confirm during selection,
> such as creating a repository or an identity, happen immediately. Canceling later
> doesn't undo them. Check **Already applied** before starting again.

![Guided setup showing the file changes and resources to review before applying](docs/setup/screenshots/github-setup-change-review.png)

## Project Dashboard

**PREVIEW:** Open the [project dashboard](https://alm4dataverse.github.io/stable/setup/project-dashboard/)
from guided setup to inspect results, start operations or review pending approvals.
Launching a setup script with `-Dashboard` directly gives a read-only view.
Check the underlying run before acting: reports and approvals may be incomplete or incorrect.

## Features

Use [component mappings](https://alm4dataverse.github.io/stable/usage/adding-dataverse-components/)
for plug-ins, web resources, Code Apps and Power Pages. The same release can carry
[configuration data](https://alm4dataverse.github.io/stable/usage/versioning-configuration-data/),
[Azure resources](https://alm4dataverse.github.io/stable/usage/adding-azure-resources/),
[SharePoint templates](https://alm4dataverse.github.io/stable/usage/sharepoint-pnp-templates/)
and [Fabric or Power BI workspaces](https://alm4dataverse.github.io/stable/usage/powerbi-fabric/).
Check the [deployment order](https://alm4dataverse.github.io/stable/setup/deployment-ordering/):
these services don't share a transaction.

## How It Compares

| Requirement | What to check |
| --- | --- |
| Promote a single solution unchanged | Power Platform Pipelines already does this. Check its Managed Environment and licensing requirements. |
| Build several solutions from reviewed source with compiled code, data and scripts | ALM4Dataverse packages them together and orders deployment. You maintain the application, settings, tests and custom scripts. |
| Require a specific approval or integration | Verify the controls on your actual platform and plan. GitHub manual gate tags and GitLab manual promotion enforce order, not independent approval. A shared custom pipeline may fit better if you need different controls. |

See [Why ALM4Dataverse](https://alm4dataverse.github.io/stable/concepts/why-alm4dataverse/) for the trade-offs
and how to leave, or the [FAQ](https://alm4dataverse.github.io/stable/faqs/) for short answers. ALM4Dataverse can run
tests you provide. Your team owns coverage, acceptance, backups and recovery.

## Documentation

[Start Here](https://alm4dataverse.github.io/stable/start-here/) maps each task to its page. Concept pages help
you decide how to work, and setup and usage pages show you how to do it. Check your application's shared `ref` and choose the
matching documentation version before adopting a setting.

- **Before you build:** choose your [environments](https://alm4dataverse.github.io/stable/concepts/environments/), [solution boundaries](https://alm4dataverse.github.io/stable/concepts/solutions/) and [branches](https://alm4dataverse.github.io/stable/usage/branching-strategies/).
- **Before production:** plan [testing](https://alm4dataverse.github.io/stable/concepts/testing/), [approvals](https://alm4dataverse.github.io/stable/concepts/approvals-and-releases/), [identities](https://alm4dataverse.github.io/stable/concepts/identities-and-access/) and [recovery](https://alm4dataverse.github.io/stable/concepts/recovery-and-operations/).
- [Configuration reference](https://alm4dataverse.github.io/stable/config/alm-config/): solutions, hooks, test accounts, runtime settings and dependencies.
- [Quality and validation](https://alm4dataverse.github.io/stable/usage/quality-and-validation/): warnings, static analysis, Solution Checker, Playwright and deployment checks.
- [Preview and experimental features](https://alm4dataverse.github.io/stable/usage/preview-features/): Environment Analysis, deployment assurance, dashboard and Copilot Managed Runtime support. **PREVIEW** Environment Analysis is read-only and can be incomplete or incorrect.
- [Command-line interface](https://alm4dataverse.github.io/stable/cli/overview/): use `alm4d` from scripts or [external coding agents](https://alm4dataverse.github.io/stable/cli/agents/). Decide [what an agent may reach](https://alm4dataverse.github.io/stable/concepts/ai-agents/) and have it read the application's [`AGENTS.md`](copy-to-your-repo/AGENTS.md) first.

## Contributing And Support

[Contribute](CONTRIBUTING.md) · [Report a security issue privately](SECURITY.md)
