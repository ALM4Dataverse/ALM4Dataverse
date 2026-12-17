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
> assigns application users the Dataverse System Administrator and System Customizer
> roles required by CMR app deployment; treat workflow and hook changes as privileged
> code.

> [!NOTE]
> **Select cloud** chooses the Microsoft cloud used for Microsoft 365 sign-in, Graph
> identity provisioning, Power Platform, Dataverse discovery and CMR calls. An existing
> repository starts from its committed `cloud` value; a new repository starts on
> `public`. For an unattended run, or to sign in to a different cloud before the first
> interactive step, set `ALM_CLOUD` first. Only the public cloud has been tested so far;
> see [Cloud selection](../config/alm-config.md#cloud-selection) for the current support
> note and feedback link.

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
For tenant and shared-version options, see [setup parameters](../config/pipelines.md#setup-script-parameters).

### Choose the shared version

When setup reads an existing `alm-config.psd1`, it checks which ALM4Dataverse version
the repository is configured to use and shows the available choices. A branch such as
`main` follows automatic updates; a release tag or commit SHA uses a fixed version.

- **Older fixed version:** keep the current version (no upgrade) or optionally upgrade
  and pin to an intermediate or the latest supported version. The latest upgrade is
  highlighted first but is never selected automatically.
- **Moving branch:** keep following the branch for automatic updates, or pin a fixed
  version for this repository.
- **Unrecognized version:** choose a supported version to upgrade and pin before setup
  can configure the repository.

Choosing an upgrade or pin changes the ALM4Dataverse version recorded in the setup
result and generated workflows or pipelines. Keeping the current version preserves the
configured version and does not force an upgrade.

![Choosing whether to upgrade and pin an older shared version](./screenshots/setup-version-upgrade-choice.png)

![Choosing to keep following a branch or pin a fixed version](./screenshots/setup-version-floating-choice.png)

The setup map also reflects the selected version. Steps that require features not
available in that version are shown as **Unavailable** with a short explanation in plain
text and the version that adds support; selecting one explains why it cannot open. They
are shown as warnings only when `alm-config.psd1` already has custom configuration for
that feature. Preview also stops if `alm-config.psd1` contains settings the selected
version does not support.

![Version-gated setup steps unavailable on an older shared version](./screenshots/github-menu-version-gated.png)

### Project dashboard (PREVIEW)

**PREVIEW:** After signing in and selecting an application repository, choose
**PREVIEW: Show project dashboard** from the setup menu. To open it directly, run the
provider script with `-Dashboard`, for example `.\setup-github.ps1 -Dashboard` or
`.\setup-azdo.ps1 -Dashboard`. The dashboard uses the configured branches in the
repository's `alm-config.psd1` and shows their commit summaries, configured
environments, running jobs, recent successful deployments, subsequent failures and
pending deployment approvals. Each branch is shown as an operations lane: recent
commits, the development environment, then deployment environments in promotion
order, with active jobs displayed beside the environment they affect. The board uses
the full browser width so wide screens can show every environment without squeezing
the cards. Development environments provide confirmed EXPORT and IMPORT actions that
dispatch the configured provider pipeline. A pending deployment can be approved after
confirmation when the dashboard can uniquely identify its run and environment;
ambiguous Azure DevOps approvals remain unmapped rather than being attached to the
wrong deployment. EXPORT opens a browser dialog for its commit message, while IMPORT
opens a dialog with the branch commits and defaults to the most recent commit.
Development and deployment environment cards also offer a read-only **Compare** action
that starts the configured `COMPARE` workflow or pipeline for that branch and
environment. Environment analysis is a **PREVIEW** feature: it never deploys and may
report incomplete results. A **Daily** marker shows when that environment is also
included in scheduled analysis. The **Last** label shows the most recent analysis
run; a failed run means the confirmed-drift check failed, so open the run to review the
report. Use the **View by** switch to change the board from **Environment** to
**Release**. Release view shows one row per build and one column per deployment
environment, so you can see which environments have that build, which are waiting for
approval, and which still run an earlier build. Older builds are kept when they are an
environment's last attempted build. Builds omitted from the compact view appear as
expandable groups in their chronological position; select a group to reveal its builds.
A build that was deployed before but is no longer current stays marked **Deployed** and
says which newer build superseded it. Pending cells can be approved, and cells on another
build can deploy that build for promotion or rollback. When the dashboard is opened from the
setup menu, every branch and environment has a settings button that opens the matching
branch and environment editor in guided setup. A direct `-Dashboard` run remains
read-only. Dashboard
refreshes and actions keep the current board visible and show progress in a stable
status line rather than covering or shifting the page. Choose **Refresh dashboard** to
reload provider state or **Return to setup** to continue. The dashboard uses the browser
setup by default; add `-Console` to use the terminal view.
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

![Release coverage showing each build against the branch's deployment environments](./screenshots/github-dashboard-builds.png)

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
3. Review **Select cloud** and choose the cloud that hosts the Power Platform and
   Dataverse environments. Existing repositories start from their committed value. Only
   the public cloud has been tested end to end. Changing the cloud after signing in or
   loading environments requires restarting setup so later calls use the new authority
   and endpoints.

   ![Selecting the Microsoft cloud for Power Platform and Dataverse](./screenshots/cloud-selection.png)

4. Select or create the shared repository containing the ALM4Dataverse automation. On
   GitHub, when no shared repository is already configured, the first choice uses the
   repository setup is running from at the current ALM4Dataverse ref; setup does not
   modify that source repository. This avoids maintaining a separate copy. Enterprise
   teams should use a fork they control for change control and release management.
   When a shared repository is already configured, setup keeps it as the first choice.
   A newly created shared repository is initialized from the selected ref without a
   separate update-strategy or backup prompt. Private GitHub repositories start empty
   and are seeded automatically. For an existing repository, choose an offered
   update strategy or review the [strategy details](shared-repository-updates.md).
   Choosing Rebase or Reset on an existing GitHub repository also asks whether to create
   a backup branch before Preview; if chosen, the branch is created during Apply,
   immediately before the history change. An existing empty GitHub repository is seeded
   when you apply; Preview shows this update before it runs.
5. Choose the publication branch and whether to commit directly or open a pull request.
   Use a pull request when review is required or the branch is protected.

![Selecting or creating the shared workflow repository](./screenshots/github-shared-workflow-repository.png)

![Selecting a shared workflow repository when one is already configured](./screenshots/github-shared-workflow-repository-existing.png)

> [!IMPORTANT]
> Repository and Azure DevOps project creation, Entra app registration/service-principal
> creation, client-secret generation, and installation of missing Azure DevOps extensions
> happen immediately during selection, before preview. These writes require explicit
> default-No confirmations; a new Entra app, its service principal, and its initial
> secret may be covered by one combined prompt. Azure DevOps shared-repository seeding or
> history updates for existing repositories also happen during selection and require
> confirmation. A newly created Azure DevOps shared repository is seeded automatically
> after the repository-creation confirmation. Existing GitHub shared-workflow history
> updates are deferred until Apply; newly created repositories are initialized during
> selection. Preview marks completed early operations as **Already applied**; it does not
> undo them.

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
   recommended. Select the licensed service account that will own processes. Optionally
   choose the Dataverse business unit for that service account; leave it empty for the
   root business unit. Setup creates a missing service-account user in that business
   unit, moves an existing user when it is in another business unit, and assigns the
   System Administrator role from that business unit.

   ![Choosing the optional service account business unit](./screenshots/service-account-business-unit.png)
4. Add a non-production deployment environment, give it a short name such as `TEST`, and
   configure its identity and service account. Add further targets in promotion order.
5. For each deployment environment, choose whether scheduled COMPARE runs should check
   it. This is off by default; manual runs can still select any deployment environment.

![Choose whether scheduled COMPARE runs check an environment](screenshots/scheduled-analysis-opt-in.png)

6. Leave BUILD validation off for the first setup if you do not need it yet; you can
   [enable it later](../usage/building-releases.md#build-validation).
7. Review the nested branch and environment list. Select a branch or environment to edit
   it. In the browser, use the branch row's **Remove** icon to remove that mapping
   directly; in the console, select the branch and choose **Remove branch mapping** from
   its actions. **Add a branch mapping** appears above the list and **Done** below it.

![Nested branch and environment list with direct branch removal](./screenshots/branch-mapping.png)

Select a branch and choose **Assign environments** to set its deployment targets in
one pass. Toggle each target with Space in the console or its checkbox in the browser,
then press Enter or choose **Done**. Clearing every checkbox and accepting removes all
deployment targets from the branch. A deployment environment can belong to only one
branch.

![Selecting multiple deployment environments for a branch](./screenshots/branch-environment-selection.png)

Keep client secrets in the provider's secret store, never in `alm-config.psd1` or source
control. For existing identities, manual creation, validation and provider-specific
permissions, see [authentication options](authentication-options.md).

### 3. Choose solutions

Existing solution names are shown on the main menu without opening the step. Open
**Configure solutions** to review and order the unmanaged solutions to export. Setup
checks saved solution requirements against configured DEV environments when the main
menu is prepared, so each environment can show missing runtime values without opening
**Configure solutions**. This read-only check may require signing in to Dataverse; it
reads solution metadata, not the values themselves. It refreshes when the saved
solutions or configured DEV environments change. Opening **Configure solutions**
checks DEV environments in branch order and uses the first environment with eligible
unmanaged solutions, without asking you to select a branch or environment. If no
configured DEV environment contains the saved solutions, setup preserves the saved
configuration and shows that the requirements could not be assessed. Put dependencies
first. The step is optional in setup but recommended for a first solution deployment.

![Selecting and ordering solutions](./screenshots/solutions-configuration.png)

Per-solution options and Solution Checker are covered in
[solutions and Solution Checker](solutions-and-solution-checker.md).
Setup discovers the selected solutions' connection references and environment variables.
Use the environment's nested **Environment values** item to enter target values.
Missing runtime names appear on that environment's menu item
and in the warning summary above Preview; required values remain in the warning until
saved, but their values are never shown. See
[Dataverse and CMR environment values](dataverse-runtime-values.md).

### 4. Review optional configuration

The remaining setup-map steps are optional. Skip them for a basic first setup, or follow
the relevant guide:

| What you want to configure | Guide |
| --- | --- |
| Solution Checker or per-solution options | [Solutions and Solution Checker](solutions-and-solution-checker.md) |
| Minimum versions for Dynamics 365 apps | [Dynamics 365 apps](d365-apps.md) |
| Copilot Managed Runtime apps, Dataverse requirement and CMR runtime versions | [CMR apps](cmr.md) |
| Organization and Power Platform settings | [Settings](configuration-settings.md) |
| Plug-ins, Code Apps, Power Pages code sites or web resources | [Component mappings](component-mappings.md) |
| Classic Power Pages sites | [Classic Power Pages sites](classic-power-pages.md) |
| Configuration data | [Data](data-configuration.md) |
| Deployment assets and hooks | [Assets and hooks](assets-and-hooks.md) |
| Bicep or Terraform modules | [Infrastructure modules](infrastructure-modules.md) |
| Runtime versions, dependencies and tuning | [Advanced settings](advanced-settings.md) |

### 5. Preview and apply

Immediately before Preview, choose the publication branch and whether to commit directly
or open a pull request. Use a pull request when review is required or the branch is
protected.

The setup board repeats warnings above the Preview button. Choose **Preview changes** to
review generated files, the configuration diff and external changes that remain to be
made. In the browser, long runs of unchanged lines in file diffs start collapsed and can
be expanded when needed. Actions already completed during setup are
omitted from Preview and shown in the final action results. Preview does not itself
change the repository or target environments. A successful preview is required before
**Apply changes** is enabled. Re-running any setup step invalidates the preview, so
review again after changing the target, tenant, environments, identities, or any other
setup scope.

![GitHub setup preview showing the complete repository and external-resource plan](./screenshots/github-setup-change-review.png)

![Azure DevOps setup preview showing the complete repository and external-resource plan](./screenshots/azdo-setup-change-review.png)

The review is grouped by provider project or repository, then by the named target
(for example, GitHub environment **PROD** or Azure DevOps variable group
**Environment-PROD**), with selectable operations at the lowest level. Resource type
and icon appear in the target heading, and each operation has a brief summary.
Repository file actions sit under **Branch: _name_ (commit to branch)**; in pull-request
mode, a separate **Open or update pull request** action shares the source-branch parent
and names the target branch. Select an action to inspect its full details and
affected-resource links; select a file action to open its exact diff:

![GitHub action details for a non-secret environment variable](./screenshots/github-setup-change-action-detail.png)

![Azure DevOps action details for a non-secret variable-group variable](./screenshots/azdo-setup-change-action-detail.png)

![Azure DevOps variable-group creation details showing seeded variable values](./screenshots/azdo-variable-group-seed-action-detail.png)

Before Preview succeeds, **Apply changes** remains unavailable. Any edit after a
successful Preview requires a new Preview:

![GitHub Apply changes is blocked until Preview succeeds](./screenshots/github-apply-changes.png)

![Azure DevOps Apply changes is blocked until Preview succeeds](./screenshots/azdo-apply-changes.png)

#### Operations performed before Preview

These are immediate writes, each with a point-of-action confirmation. They are omitted
from Preview and shown as completed in the final action results:

| Operation | Timing and confirmation | Final result entry |
| --- | --- | --- |
| Create a GitHub application repository or shared-workflow repository/fork, Azure DevOps project, main Azure Repos repository, or shared Azure Repos repository | During selection, before Preview; default-No confirmation names the repository/project and selected visibility/process where applicable. | Created repository/project and target are identified as completed during setup. |
| Install a missing Azure DevOps extension | During Azure DevOps setup, before Preview; default-No confirmation names the extension and organization. | Installed extension is identified as completed during setup. |
| Create an Entra app registration/service principal or generate a client secret | During credential selection, before Preview; default-No confirmation names the tenant and application. If a new registration's generated display name is already used, setup selects the next available numeric suffix. A new app and its service principal/initial secret can share a prompt; creating a secret for an existing app has its own prompt. | App registration, service principal, and any newly generated secret are shown separately as completed. Secret values are never shown or recoverable. |
| Enable GitHub Actions to create and approve pull-request reviews | When pull-request publication is selected, before Preview; default-No confirmation names the repository and explains the immediate permission change. | If changed, shown as completed during setup, including the ability to approve reviews. |
| Seed, fast-forward, rebase, or reset existing Azure DevOps shared-repository history | During shared-repository selection, before Preview; default-No confirmation names the repository, ref, and history action. A newly created repository is seeded automatically after its creation confirmation. | Completed update and selected strategy are identified as completed during setup. |
| Create an Azure DevOps shared-repository backup branch | Offered only before a shared-repository Rebase or Reset, never for application-repository commits or pull requests. The default-No confirmation names the shared repository and source branch. | If created, the backup branch and source branch are shown as completed during setup. |

Examples of default-No point-of-action confirmations:

![Confirming creation of a GitHub application repository](./screenshots/github-repository-creation-confirmation.png)

![Confirming creation of a GitHub shared-workflow fork](./screenshots/github-shared-workflow-repository-creation-confirmation.png)

![Confirming a GitHub shared-workflow history reset before Apply](./screenshots/github-shared-history-confirmation.png)

![Confirming creation of an Azure DevOps project](./screenshots/azdo-project-creation-confirmation.png)

![Confirming creation of the main Azure Repos repository](./screenshots/azdo-repository-creation-confirmation.png)

![Confirming creation of an Azure DevOps shared repository](./screenshots/azdo-shared-repository-creation-confirmation.png)

![Confirming an Azure DevOps shared-repository history reset during selection](./screenshots/azdo-shared-history-confirmation.png)

![Confirming an optional Azure DevOps shared-repository backup before a history rewrite](./screenshots/azdo-shared-history-backup-confirmation.png)

![Confirming creation of an Entra app, service principal, and client secret](./screenshots/entra-app-creation-confirmation.png)

![Confirming creation of a missing Entra service principal](./screenshots/entra-service-principal-confirmation.png)

![Confirming a new client secret for an existing Entra app](./screenshots/entra-secret-creation-confirmation.png)

![Confirming the GitHub Actions pull-request permission change](./screenshots/github-pull-request-permission-confirmation.png)

![Confirming installation of the Azure DevOps extension](./screenshots/azdo-extension-install-confirmation.png)

#### Planned changes in Preview

Preview and the separate confirmation refer to the same action count and list each
planned change with its target. GitHub changes are nested within their repository;
Azure DevOps changes are nested within their project or repository. Targets are grouped
within that context rather than split into provider and repository-file sections. Each
item has a resource type and icon (for example, repository, file, environment, identity,
variable, or secret). In particular, review the following provider actions:

| Provider | Planned changes shown in Preview |
| --- | --- |
| GitHub | Shared-workflow repository seed/fast-forward/rebase/reset and, if chosen, a shared-repository backup branch before Rebase/Reset; repository OIDC settings; GitHub shared-workflow Actions access policy; GitHub environments; repository/environment variable names and non-secret values, secret names only; approval reviewers; Entra federated credentials; and Dataverse application users and service-account users, including moving a service-account user to its configured business unit and the business-unit System Administrator role. |
| Azure DevOps | YAML pipeline registration/retargeting; Build Service and pipeline permissions; service connections; Azure DevOps environments; `Environment-<name>` variable groups, non-secret variable names and values, secret names only, approval/lock checks and pipeline authorization; Entra federated credentials; and Dataverse application users and service-account users, including moving a service-account user to its configured business unit and the business-unit System Administrator role. |

![Choosing whether to back up the GitHub shared-workflow repository during update-strategy setup](./screenshots/github-shared-history-backup-confirmation.png)

For both providers, Preview identifies each affected Dataverse environment by its
short name and URL, the tenant, application/client ID, service-account UPN, optional
service-account business unit, and relevant variable or secret names. Secret values are
never displayed; provider secrets cannot be read back or backed up. Dataverse role
changes are described as ensuring that application users have **System Administrator**
and **System Customizer**, and service accounts have **System Administrator** from their
target business unit.

After Preview, **Apply changes** asks for a separate default-No confirmation naming the
provider repository/project, Entra tenant, affected Dataverse environments, repository
file changes, and planned provider/Dataverse operations. Choose **No** to return to the
wizard. For GitHub, setup asks about a backup branch in the shared-repository update
strategy step before Preview; if chosen, Apply creates it immediately before a Rebase or
Reset. Azure DevOps asks about its backup immediately before the history rewrite during
repository selection. Neither provider offers a backup for application-repository
commits or pull-request publication. A backup preserves only the shared repository's
current history; it does not back up secrets, Entra changes, Dataverse users, or role
assignments.

![GitHub Apply confirmation with the reviewed files, tenant, environments, and resource operations](./screenshots/github-apply-confirmation.png)

![Azure DevOps Apply confirmation with the reviewed files, tenant, environments, and resource operations](./screenshots/azdo-apply-confirmation.png)

Choose **Apply changes** to publish the reviewed files and perform the remaining
changes. If any step still shows a warning, such as a deployment app or service
account shared by several environments, setup lists the warnings first. Choose
**Go back and review** to return to the steps, or continue to apply anyway.

![Warnings listed before applying changes](./screenshots/github-apply-warnings.png)

#### Setup action results

The final view uses the same project/repository and target hierarchy and resource types
for successful actions, including work completed before Preview. If setup is stopped
before an action starts, it is shown as **Not run**.
If setup fails during execution and the exact per-resource state cannot be confirmed,
the affected actions are shown as **Outcome not confirmed**; some changes may already
have completed and others may not have run. Verify the target resources before retrying.
Optional actions are identified separately and may need verification against the target.
Completed changes are never rolled back automatically.

![GitHub setup results showing completed setup and repository actions](./screenshots/github-setup-action-results.png)

![Azure DevOps setup results showing completed setup and repository actions](./screenshots/azdo-setup-action-results.png)

![Stopped setup results showing not-run and unconfirmed actions](./screenshots/setup-action-results-stopped.png)

If Apply fails, correct the problem and retry; successful operations are not rolled back.
Review and merge any pull request before continuing.

The unattended `-ApplyConfig` path is limited to regenerating and publishing repository
files from committed configuration; it does not provision provider or Dataverse
resources. It uses a pull request for repository review rather than the interactive
preview and confirmation flow.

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
.\alm4d.ps1
.\alm4d.ps1 setup
```

With no arguments the launcher prints the CLI help message. `setup` starts guided
setup from the shared repository and ref committed in the application's
`alm-config.psd1`, including your fork if you use one. The launcher reads that
configuration from the default branch on `origin`, does not download the latest
release or upgrade the shared repository, and does not change your working copy.
Git must be installed and able to read both repositories. Add `--console` for the
terminal menu or `--apply-config` to regenerate callers instead of editing settings.
For Azure DevOps, the shared repository must be in the application repository's
project.

Run the launcher only from an application repository whose configured shared source
you trust. A branch ref can pick up new commits; a pinned commit does not move.

Setup copies `alm4d.ps1` when it uses a shared source that contains it. If your clone
does not have it yet, copy it from `copy-to-your-repo` in a reviewed version and run
it with `-RepositoryPath` pointing at your clone. If the configured shared version does
not include the CLI yet, use the [released setup script](#run-setup) for a version that
does and select **Configure an existing repository**; leave the shared repository
unchanged. To change the shared version intentionally, follow
[Update an application](../usage/updating.md#update-an-application).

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
