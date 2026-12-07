# Automated Setup

Use the guided wizard to set up an application repository for GitHub Actions or Azure
DevOps. It creates or selects resources, writes `alm-config.psd1` and generates the
workflows or pipelines that run the shared automation. It does not create Dataverse
environments.

This guide follows a basic first setup. For the complete journey to a first deployment,
use the [GitHub quickstart](../getting-started/quickstart-github.md) or
[Azure DevOps quickstart](../getting-started/quickstart-azdo.md). To create resources
yourself, see [GitHub manual setup](github-manual-setup.md) or
[Azure DevOps manual setup](azdo-manual-setup.md).

## Before You Start

Have the following ready:

- A development Dataverse environment and at least one non-production deployment
  environment, with permission to manage application users.
- An Entra application for each target, or permission to create one and configure its
  authentication. Prefer workload identity federation (WIF) over a client secret.
- A licensed user in each environment to own and activate flows and other processes.
  This service account is separate from the application identity.
- The unique names of the unmanaged solutions in development, in dependency order.
- Windows PowerShell 5.1 or PowerShell 7 on Windows, or PowerShell 7 and Git on Linux,
  with network access to the provider and Microsoft services. Setup can also run in
  Azure Cloud Shell.

For **GitHub**, you need permission to create or configure a repository with Actions
enabled, including its workflows, variables, secrets and environments. Check
[GitHub plan limitations](github-manual-setup.md#github-licence-limitations). Setup uses
the GitHub CLI and requests its `workflow` scope; on Windows it can download a temporary
CLI if necessary.

For **Azure DevOps**, you need an organization that can run Microsoft-hosted pipelines
and project administrator rights, or collection administrator rights to create a
project. The organization and Dataverse environments must use the same Entra tenant.
See [organization requirements](azdo-organisation-requirements.md).

> [!CAUTION]
> Use separate application identities for production and non-production. Standard setup
> assigns the application user the Dataverse System Administrator role; treat workflow
> and hook changes as privileged code.

## Run Setup

Download and review the released script for your provider, then run it in PowerShell:

**GitHub Actions**

```powershell
Invoke-WebRequest 'https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-github.ps1' -OutFile './setup-github.ps1'
.\setup-github.ps1
```

**Azure DevOps**

```powershell
Invoke-WebRequest 'https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-azdo.ps1' -OutFile './setup-azdo.ps1'
.\setup-azdo.ps1
```

Use the released script: it embeds its helpers, unlike a raw source-repository download.
For tenant and shared-ref options, see [setup parameters](../config/pipelines.md#setup-script-parameters).

### Project dashboard (PREVIEW)

**PREVIEW:** After signing in and selecting an application repository, choose
**PREVIEW: Show project dashboard** from the setup menu. To open it directly, run the
provider script with `-Dashboard`, for example `.\setup-github.ps1 -Dashboard` or
`.\setup-azdo.ps1 -Dashboard`. The dashboard uses the configured branches in the
repository's `alm-config.psd1` and shows their commit summaries, configured
environments, running jobs, recent successful deployments, subsequent failures and
pending deployment approvals. Each branch is shown as an operations lane: commits
lead into environments in deployment order, with active jobs displayed beside the
environment they affect. Development environments provide confirmed EXPORT and
IMPORT actions that dispatch the configured provider pipeline. A pending
deployment can be approved after confirmation when the dashboard can uniquely
identify its run and environment; ambiguous Azure DevOps approvals remain
unmapped rather than being attached to the wrong deployment. EXPORT opens a
browser dialog for its commit message, while IMPORT opens a dialog with the branch
commits and defaults to the most recent commit. Dashboard refreshes and actions keep the
current board visible and show progress inline rather than covering the whole
browser page. Choose **Refresh dashboard** to reload provider state or
**Return to setup** to continue. The dashboard
uses the browser setup by default; add `-Console` to use the terminal view.
Opening the Azure DevOps dashboard directly reads an existing repository without
installing extensions or updating the shared workflow repository.
For a disconnected preview, run `.\setup-github.ps1 -DashboardDemo`; it shows a
realistic `main`, `develop` and `hotfix` board without signing in or contacting a
repository.
Direct remote HTTP access with `-AllowRemoteConnections` is disabled because it would
expose the setup token without encryption. Use Azure Cloud Shell Web preview or VS Code
port forwarding for access from another machine; these keep the local listener behind
the platform's authenticated encrypted tunnel.

![PREVIEW project dashboard showing branch, commit and environment status](./screenshots/github-dashboard.png)

### Run in Azure Cloud Shell

<details>
<summary>Cloud Shell, Dev Container and console instructions</summary>

Choose **PowerShell** in [Azure Cloud Shell](https://shell.azure.com), download and run
the released script as above, and keep the shell open. Setup prints the port to expose:
select **Web preview**, enter that port, and choose **Open and browse**. To use the
console instead, stop setup and rerun the script with `-Console`.

The [Dev Container](../../.devcontainer/devcontainer.json) also supports setup. Open the
forwarded address from the VS Code Ports panel, or pass `-Console`. Sign in with the
device code shown in the terminal. The container is not a security boundary.

See [console setup](console-setup.md) for console navigation and
[alternative launch options](alternative-launch-options.md) to run a
trusted release with one command.

</details>

## Guided Setup

The browser wizard shows a setup map and returns to it after each step. New repositories
unlock required steps in order; an existing repository starts from its saved configuration.
**Back** returns to the previous prompt. You can leave optional settings at their defaults
and revisit them later. The terminal and browser show the activity log.

![Guided setup map for a new GitHub repository](./screenshots/github-menu-new-repository.png)

### 1. Select the application and shared repositories

1. Choose **Set up a new application repository** or **Configure an existing repository**,
   then sign in. Setup can initialize an empty existing repository.
2. Select or create the application repository. For Azure DevOps, also select the
   organization and project. Keep the ALM4Dataverse extension enabled unless you must
   use Microsoft tooling only; WIF requires it.
3. Select or create the shared repository containing the ALM4Dataverse automation. On
   GitHub, when no shared repository is already configured, the first choice uses the
   repository setup is running from at the current ALM4Dataverse ref; setup does not
   modify that source repository. This avoids maintaining a separate copy. Enterprise
   teams should use a fork they control for change control and release management.
   When a shared repository is already configured, setup keeps it as the first choice.
   If setup asks for an update strategy, choose the offered fast-forward when appropriate
   or review the [strategy details](shared-repository-updates.md). An
   existing empty shared repository is seeded from the selected ref when you apply;
   preview shows this update before it runs.
4. Choose the publication branch and whether to commit directly or open a pull request.
   Use a pull request when review is required or the branch is protected.

![Selecting or creating the shared workflow repository](./screenshots/github-shared-workflow-repository.png)

![Selecting a shared workflow repository when one is already configured](./screenshots/github-shared-workflow-repository-existing.png)

> [!IMPORTANT]
> Creating repositories or an Azure DevOps project happens immediately, before preview.
> Azure DevOps also applies a selected shared-repository update immediately; GitHub
> applies it when you choose **Apply changes**.

### 2. Configure branches and environments

For GitHub, review **Configure GitHub deployment strategy** first. Its choices control
credential storage and promotion; available approvals depend on your GitHub plan. See
the [credential and promotion reference](../config/github-secrets.md#approach-comparison).

Open **Choose branches and environments**:

1. For a new repository, choose a branch strategy. For a simple start, choose `main only`.
   Existing repositories use their saved mappings. Setup does not create branch policies.
   Setup checks whether the default branch requires pull requests. If it does, `main only`
   is marked as not recommended, and the step shows a warning while the repository has only
   `main` or `main` has a DEV environment, because exports and deployments commit
   directly to a branch. Choose `main + develop` and put DEV on `develop`. If setup cannot
   read the branch rules, it shows no warning.

   ![Branch strategy prompt when main requires pull requests](./screenshots/branch-strategy-pull-requests-required.png)
2. Enable the branch's DEV environment and select your development Dataverse environment.
3. Choose or create an application identity and configure its authentication. WIF is
   recommended. Select the licensed service account that will own processes.
4. Add a non-production deployment environment, give it a short name such as `TEST`, and
   configure its identity and service account. Add further targets in promotion order.
5. For each deployment environment, choose whether scheduled COMPARE runs should check
   it. This is off by default; manual runs can still select any deployment environment.

![Choose whether scheduled COMPARE runs check an environment](screenshots/scheduled-analysis-opt-in.png)

6. Leave BUILD validation off for the first setup if you do not need it yet; you can
   [enable it later](../usage/building-releases.md#build-validation).
7. Review the branch map and choose **Done**.

![GitHub branch-to-environment mapping table](./screenshots/branch-mapping.png)

Keep client secrets in the provider's secret store, never in `alm-config.psd1` or source
control. For existing identities, manual creation, validation and provider-specific
permissions, see [authentication options](authentication-options.md).

### 3. Choose solutions

Open **Configure solutions** to review and order the unmanaged solutions to export. Setup
checks configured DEV environments in branch order and uses the first environment that
contains user-created unmanaged solutions; no branch or environment selection prompt is
needed. If none contains eligible solutions, the existing solution configuration is
preserved. Put dependencies first. The step is optional in setup but recommended for a
first solution deployment.

![Selecting and ordering solutions](./screenshots/solutions-configuration.png)

Per-solution options and Solution Checker are covered in
[solutions and Solution Checker](solutions-and-solution-checker.md).
Setup discovers the selected solutions' connection references and environment variables.
Use the environment's nested **Environment variable and connection reference values**
item to enter target values; missing
required values remain in the setup warning until saved. See
[Dataverse environment values](dataverse-runtime-values.md).

### 4. Review optional configuration

The remaining setup-map steps are optional. Skip them for a basic first setup, or follow
the relevant guide:

| What you want to configure | Guide |
| --- | --- |
| Solution Checker or per-solution options | [Solutions and Solution Checker](solutions-and-solution-checker.md) |
| Organization and Power Platform settings | [Settings](configuration-settings.md) |
| Plug-ins, Code Apps, Power Pages code sites or web resources | [Component mappings](component-mappings.md) |
| Classic Power Pages sites | [Classic Power Pages sites](classic-power-pages.md) |
| Configuration data | [Data](data-configuration.md) |
| Deployment assets and hooks | [Assets and hooks](assets-and-hooks.md) |
| Bicep or Terraform modules | [Infrastructure modules](infrastructure-modules.md) |
| Runtime versions, dependencies and tuning | [Advanced settings](advanced-settings.md) |

### 5. Preview and apply

Choose **Preview changes** to review generated files, the configuration diff and
external operations. The preview marks operations already performed during setup.
Preview does not change the repository or target environments. It is optional;
**Apply changes** becomes available when required steps are complete.

![GitHub setup change summary and review menu](./screenshots/github-setup-change-review.png)

Choose **Apply changes** to publish the files and perform the remaining operations. If
any step still shows a warning, such as a deployment app or service account shared by
several environments, setup lists the warnings first. Choose **Go back and review** to
return to the steps, or continue to apply anyway.

![Warnings listed before applying changes](./screenshots/github-apply-warnings.png)

If Apply fails, correct the problem and retry; successful operations are not rolled back.
Review and merge any pull request before continuing.

## After Setup

For GitHub, supply target-specific values using the
[environment checklist](github-variables.md). For Azure DevOps, supply values using
[variable groups](../config/azdo-environment-variable-group.md) and add approvers to
each `<environment> deployment approvers` team; setup initially adds only you.

Then follow the [GitHub quickstart](../getting-started/quickstart-github.md#2-export-your-solutions)
or [Azure DevOps quickstart](../getting-started/quickstart-azdo.md#2-export-your-solutions)
to export solutions, check the build and deploy it to test. A build before the first
export can fail because solution source is not present yet. Configure branch policies or
PR validation separately; setup does not create them.

## Re-Running Setup

To add environments or change configuration, open PowerShell in your application
repository clone and run:

```powershell
.\edit-alm-config.ps1
```

The launcher reads the configuration committed to the default branch on `origin`.
It opens setup from that exact shared repository and ref, including your fork if you
use one. It prints the resolved commit and does not download the latest release or
upgrade the shared repository. Git must be installed and able to read both repositories.
For Azure DevOps, the shared repository must be in the application repository's project.
If the shared ref predates launcher support, the wizard will still ask you to select
the existing application repository. Leave the shared repository unchanged.

Run the launcher only from an application repository whose configured shared source
you trust. A branch ref can pick up new commits; a pinned commit does not move.

Setup copies the launcher when it uses a shared source that contains it. If your clone
does not have it yet, you can get the launcher from a reviewed version's
`copy-to-your-repo` folder and run it with `-RepositoryPath` pointing at your clone.
You can also use the [released script](#run-setup) for your chosen version and select
**Configure an existing repository**. To change the shared version intentionally,
follow [Update an application](../usage/updating.md#update-an-application).

Review **Preview changes** before applying:
some files and values are preserved, but other workflow or pipeline customizations can be
overwritten. GitHub cannot reveal existing secret values, so map relocated secrets
explicitly. See [re-running setup](../usage/updating.md#re-run-setup-carefully).

> [!CAUTION]
> Do not run two setups against the same repository at once. If setup fails partway,
> inspect resources already created before retrying; changes are not automatically
> rolled back.

To regenerate workflows or pipelines from a committed configuration without the guided editors, see
[Apply a committed config](apply-committed-config.md).
