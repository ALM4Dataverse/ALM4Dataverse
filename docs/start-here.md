# Start Here

Pick the line that sounds like you. Each one leads to a single page, and that page tells you what to
read next.

## I'm New To ALM4Dataverse

| I want to… | Read |
| --- | --- |
| See it working | [One-minute video](https://youtu.be/H9ZIdWoJZZ4) |
| Decide whether it suits us | [Why ALM4Dataverse](concepts/why-alm4dataverse.md) compares it with Power Platform Pipelines and with building your own |
| Choose a platform | [Choosing between them](setup/platform-limitations.md#choosing-between-github-azure-devops-and-gitlab) |
| Deploy my first app | [Prepare](getting-started/prepare.md), then follow the [GitHub](getting-started/quickstart-github.md), [Azure DevOps](getting-started/quickstart-azdo.md) or [GitLab CI](getting-started/quickstart-gitlab.md) quickstart |
| Know what my team will have to do | [How your team works](concepts/how-your-team-works.md) |

You don't need to know Git, YAML or PowerShell for the quickstart.

## I'm Planning For Production

Read these in order. Each one gives you a default and says when to choose differently.

1. [How your team works](concepts/how-your-team-works.md): the normal week, the rules and the reasons.
2. [Environments](concepts/environments.md) and [branches](usage/branching-strategies.md): how many, and what each is for.
3. [Solutions](concepts/solutions.md): where to divide them, and how to move from unmanaged to managed.
4. [Identities and access](concepts/identities-and-access.md) and [settings and
   connections](concepts/settings-and-connections.md): what every environment needs of its own.
5. [Testing](concepts/testing.md) and [approvals](concepts/approvals-and-releases.md): what to prove, and who decides.
6. [Recovery](concepts/recovery-and-operations.md): what to do when a release goes wrong.

Then check [what stays your responsibility](concepts/responsibilities.md).

## I Already Use It

| I want to… | Read |
| --- | --- |
| Fix a failed run | [Troubleshooting](usage/troubleshooting.md) |
| Export, deploy or update development | [EXPORT](usage/exporting-changes.md), [DEPLOY](usage/deploying.md) or [IMPORT](usage/importing-changes.md) |
| Add something to a release, such as data, a plug-in or a site | [What a release can carry](usage/adding-dataverse-components.md) |
| Add an environment or change settings in the wizard | [Rerun setup](setup/automated-setup.md#re-running-setup) |
| Turn on more checks | [Quality and validation](usage/quality-and-validation.md) |
| Update ALM4Dataverse | [Updating](usage/updating.md) and [upgrade notes](usage/upgrade-notes.md) |

## I Work In Config Files Or The Command Line

| I want to… | Read |
| --- | --- |
| Find a setting, its command and its wizard step | [Find a setting](config/alm-config.md#find-a-setting) |
| Edit configuration by hand, then regenerate files | [Apply a committed configuration](setup/apply-committed-config.md) |
| Script changes | [CLI overview](cli/overview.md) |
| Let a coding agent make changes | [What an agent may reach](concepts/ai-agents.md), then [using the CLI from agents](cli/agents.md) |
| Create the resources without the wizard | [GitHub](setup/github-manual-setup.md), [Azure DevOps](setup/azdo-manual-setup.md) or [GitLab CI](setup/gitlab-manual-setup.md) manual setup |
| Change how a release runs | [Hooks](usage/writing-hooks.md) and the [pipeline reference](config/pipelines.md) |

These pages describe the current release. To see which version your application uses, run
`./alm4d.ps1 version status` in your copy of its repository.
