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
  environment, with permission to manage application users. Setup lists environments
  from Dataverse discovery, but you can also enter an environment URL for a deployment
  or BUILD validation target that is not listed or that your account cannot access;
  Preview warns when it cannot inspect that environment. A DEV environment still needs
  access when you use **Configure solutions** to discover solutions. For a repository
  with `requiresDataverse = $false`, you instead need Power Platform environments
  (including environments without Dataverse); setup lists them from the Power Platform
  admin API and also accepts a manually entered environment ID.
- An Entra application for each target, or permission to create one and configure its
  authentication. Prefer workload identity federation (WIF) over a client secret.
- A licensed user in each environment to own and activate flows and other processes.
  This service account is separate from the application identity.
- The unique names of the unmanaged solutions in development, in dependency order.

### Tools

Setup needs network access to your Git platform and Microsoft services.

| Where you run setup | What you need |
| --- | --- |
| Windows in XrmToolBox | [ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/) from the XrmToolBox Tool Library, XrmToolBox 1.2026.9.78 or later, the .NET 10 runtime and the Microsoft Edge WebView2 Runtime. |
| Windows in PowerShell | Windows PowerShell 5.1 or PowerShell 7. |
| Linux | PowerShell 7 and Git. |
| [Azure Cloud Shell](https://shell.azure.com) | Nothing to install; choose PowerShell. |
| Dev Container | Open the provided container and read the device code shown in the terminal. |

### Platform Permissions

| Platform | What you need |
| --- | --- |
| GitHub Actions | Permission to create or configure a repository with Actions enabled, including its workflows, variables, secrets and environments. Check [GitHub plan limitations](github-manual-setup.md#github-licence-limitations). Setup uses the GitHub CLI and requests its `workflow` scope; on Windows it can download a temporary CLI if needed. |
| Azure DevOps | An organization that can run Microsoft-hosted pipelines, and project administrator rights (or collection administrator rights to create a project). The organization and Dataverse environments must use the same Entra tenant. See [organization requirements](azdo-organisation-requirements.md). |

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

### In XrmToolBox (Recommended on Windows)

Install [ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/)
from the XrmToolBox Tool Library, then open it from the XrmToolBox **Tools** tab. You do
not need to connect to Dataverse first. Choose an existing folder, an existing GitHub or
Azure DevOps repository, or a new repository, then follow the same [guided setup
steps](#guided-setup) inside XrmToolBox.

Each tool version uses the matching ALM4Dataverse release and its setup script. From the
same tool you can choose **Dashboard** beside a saved target or **Open dashboard** for a
selected folder or repository to open the [project dashboard](project-dashboard.md).

**Power Platform ToolBox Desktop is coming soon.** The same **ALM4Dataverse Setup and
Dashboard** tool has been submitted to the Power Platform ToolBox marketplace and is
waiting for approval. Until it is approved, you can
[sideload it into Power Platform ToolBox](https://alm4dataverse.github.io/alm4dataverse-toolbox/stable/power-platform-toolbox-sideload/).

### With the Released PowerShell Script

On Linux, in Azure Cloud Shell or a Dev Container, or when you prefer the command line,
download and review the released script for your platform, then run it in PowerShell.
Choose a reviewed release tag and replace `vX.Y.Z`; the download URL is pinned to that
tag instead of a moving latest release. The examples also verify the download against
the release's `SHA256SUMS` file before running it.

**GitHub Actions**

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
$assetName = 'setup-github.ps1'
$releaseBase = "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag"
Invoke-WebRequest "$releaseBase/$assetName" -OutFile "./$assetName"
Invoke-WebRequest "$releaseBase/SHA256SUMS" -OutFile './SHA256SUMS'
$expectedHash = (Get-Content './SHA256SUMS' | Where-Object { $_ -match "  $([regex]::Escape($assetName))$" } | Select-Object -First 1) -replace '  .*$', ''
if ((Get-FileHash "./$assetName" -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedHash) {
    throw "SHA256SUMS verification failed for $assetName."
}
.\setup-github.ps1
```

**Azure DevOps**

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
$assetName = 'setup-azdo.ps1'
$releaseBase = "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag"
Invoke-WebRequest "$releaseBase/$assetName" -OutFile "./$assetName"
Invoke-WebRequest "$releaseBase/SHA256SUMS" -OutFile './SHA256SUMS'
$expectedHash = (Get-Content './SHA256SUMS' | Where-Object { $_ -match "  $([regex]::Escape($assetName))$" } | Select-Object -First 1) -replace '  .*$', ''
if ((Get-FileHash "./$assetName" -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedHash) {
    throw "SHA256SUMS verification failed for $assetName."
}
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

**PREVIEW:** Open the dashboard in
[ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/)
from XrmToolBox: choose **Dashboard** beside a saved target, or **Open dashboard** when
an existing folder or repository is selected. You can also open it from the setup menu
after signing in and selecting an application repository, or run
`.\setup-github.ps1 -Dashboard` or `.\setup-azdo.ps1 -Dashboard` directly for a read-only
view. It shows each configured branch's commits, environments, running jobs, deployment
results, pending approvals and release coverage. You can start EXPORT and IMPORT, approve
pending deployments and start a read-only environment comparison; results may be
incomplete or incorrect. See [Project Dashboard (PREVIEW)](project-dashboard.md) for the
full walkthrough, actions and screenshots.

### Run in Azure Cloud Shell

#### GitHub Actions

Choose **PowerShell** in [Azure Cloud Shell](https://shell.azure.com), then download
and run `setup-github.ps1` as shown above and keep the shell open. Setup prints the port
to expose: select **Web preview**, enter that port, and choose **Open and browse**. To use
the console menu instead, stop setup and rerun the script with `-Console`.

#### Azure DevOps

Choose **PowerShell** in [Azure Cloud Shell](https://shell.azure.com), then download
and run `setup-azdo.ps1` as shown above and keep the shell open. Setup prints the port
to expose: select **Web preview**, enter that port, and choose **Open and browse**. To use
the console menu instead, stop setup and rerun the script with `-Console`.

### Run in a Dev Container

The [Dev Container](../../.devcontainer/devcontainer.json) also supports setup. Open the
forwarded address from the VS Code Ports panel, or pass `-Console` to use the console
menu. Sign in with the device code shown in the terminal. The container is not a
security boundary.

### Use Console Mode

Pass `-Console` to the setup script to use the terminal menu instead of the browser
wizard. See [console setup](console-setup.md) for navigation, and
[alternative launch options](alternative-launch-options.md) to run a trusted release
with one command.

## Guided Setup

The browser wizard shows a setup map and returns to it after each step. New repositories
unlock required steps in order; an existing repository starts from its saved configuration.
**Back** returns to the previous prompt. You can leave optional settings at their defaults
and revisit them later. The terminal and browser show the activity log.

![Guided setup map for a new GitHub repository](./screenshots/github-menu-new-repository.png)

### 1. Select the application and shared repositories

1. Choose **Set up a new application repository**, **Configure an existing
   repository**, **Create a shared repository only**, or **Update a shared repository
   only**, then sign in. Setup can initialize an empty existing repository. To create or
   update a shared repository copy without an application repository, see
   [Create a shared repository only](#create-a-shared-repository-only) and
   [Update a shared repository only](#update-a-shared-repository-only).
2. Select or create the application repository. For Azure DevOps, also select the
   organization and project. Keep the ALM4Dataverse extension enabled unless you must
   use Microsoft tooling only; WIF requires it.
3. Review **Select cloud** and choose the cloud that hosts the Power Platform and
   Dataverse environments. Existing repositories start from their committed value. Only
   the public cloud has been tested end to end. Changing the cloud after signing in or
   loading environments requires restarting setup so later calls use the new authority
   and endpoints.

   ![Selecting the Microsoft cloud for Power Platform and Dataverse](./screenshots/cloud-selection.png)

4. Select or create the shared repository that contains the ALM4Dataverse automation.
   The shared repository is separate from your application repository.
   - **Recommended on GitHub:** use the public ALM4Dataverse repository directly. When no
     shared repository is configured yet, the first choice uses the repository setup is
     running from at the current ALM4Dataverse version and does not change that source
     repository, so you do not need to maintain a separate copy. Enterprise teams that
     need change control over the automation should instead choose a fork they control.
   - If a shared repository is already configured, setup keeps it as the first choice.
     Its **reference** is the ALM4Dataverse version: a branch such as `main` follows
     automatic updates, while a release tag or commit fixes the version. A newly created
     shared repository is initialized from the selected version. Private GitHub
     repositories start empty and are seeded automatically.
   - For an existing shared repository, choose an offered update strategy or read
     [shared repository updates](shared-repository-updates.md). On GitHub and Azure
     DevOps, choosing Rebase or Reset also asks whether to create a backup branch before
     Preview; if chosen, the branch is created during Apply, immediately before the
     history change. Existing shared-repository history updates and seeding of an
     existing empty shared repository are deferred until Apply, and Preview lists them
     before they run.

![Selecting or creating the shared workflow repository](./screenshots/github-shared-workflow-repository.png)

![Selecting a shared workflow repository when one is already configured](./screenshots/github-shared-workflow-repository-existing.png)

> [!IMPORTANT]
> Repository and Azure DevOps project creation, Entra app registration/service-principal
> creation, client-secret generation, and installation of missing Azure DevOps extensions
> happen immediately during selection, before preview. These writes require explicit
> default-No confirmations; a new Entra app, its service principal, and its initial
> secret may be covered by one combined prompt. Creating a new shared repository and
> its initial seed also happen during selection on GitHub and Azure DevOps, with the
> creation confirmation; the seeded history remains if setup is later stopped. Preview
> marks these completed early operations, including the created shared repository and
> its seed, as **Already applied**; it does not undo them. Existing shared-repository
> history updates and seeding of an existing empty shared repository are deferred until
> Apply on both GitHub and Azure DevOps, so Preview can list the planned update and
> optional backup branch before anything changes. The separate
> [Create a shared repository only](#create-a-shared-repository-only) and
> [Update a shared repository only](#update-a-shared-repository-only) flows do not open
> an application repository; Create defers repository creation and seeding until Apply,
> and Update defers history changes until Apply.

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
   The menu lists environments returned by discovery. Choose **Enter an environment URL**
   to enter a full `https://` Dataverse environment URL without embedded credentials for
   an environment that is not listed. Use the organization host from the supported
   Dataverse cloud domains (for example `https://contoso.crm.dynamics.com`). Setup also
   offers a saved environment URL when discovery does not return it. To discover solutions
   from DEV in **Configure solutions**, your account needs access to that environment.
   When `requiresDataverse = $false`, setup lists Power Platform environments from the
   Power Platform admin API (including environments without Dataverse), lets you select
   one, or accepts a manually entered environment ID. The selected ID is stored as
   `POWER_PLATFORM_ENVIRONMENT_ID`, and the service-account steps below are skipped.
3. Choose or create an application identity and configure its authentication. WIF is
   recommended. Select the licensed service account that will own processes. Optionally
   choose the Dataverse business unit for that service account; leave it empty for the
   root business unit. Setup removes a stale business-unit variable when the choice is
   empty, creates a missing service-account user in that business unit, moves an existing
   user when it is in another business unit, and assigns the System Administrator role
   from that business unit. Dataverse-independent environments
   skip the service-account steps; Azure DevOps environments use client-secret
   authentication in their variable group instead of a Power Platform service
   connection.

   ![Choosing the optional service account business unit](./screenshots/service-account-business-unit.png)
4. Add a non-production deployment environment, give it a short name such as `TEST`, and
   configure its identity and service account. Add further targets in promotion order.
   For a deployment or BUILD validation target, choose **Enter an environment URL** if it
   is not listed or your account cannot access it; Preview warns when it cannot inspect
   that environment.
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

Keep client secrets in the platform's secret store, never in `alm-config.psd1` or source
control. For existing identities, manual creation, validation and platform-specific
permissions, see [authentication options](authentication-options.md). For optional
repository-file variables and Azure Key Vault secret sources, see
[environment value sources](environment-value-sources.md) under **Advanced**.

### 3. Choose solutions

Existing solution names appear on the main menu. Open **Configure solutions** to review
and order the unmanaged solutions to export, putting dependencies first. The step is
optional but recommended for a first solution deployment.

When setup prepares the main menu, it checks the saved solution requirements against the
configured DEV environments so each environment can show missing runtime values without
you opening its editor. This read-only check may ask you to sign in to Dataverse; it reads
solution metadata, not runtime values, and refreshes when the saved solutions or
configured DEV environments change. To read solutions from an environment, setup checks
configured DEV environments in branch order and uses the first one that contains the
saved solutions. If none does, setup keeps your saved configuration and says the
requirements could not be assessed.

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
| Organization and Power Platform settings | [Organization and Power Platform settings](configuration-settings.md) |
| Repository variables file or Azure Key Vault secret sources (under **Advanced**) | [Environment value sources](environment-value-sources.md) |
| Connection references and environment-variable values | [Dataverse environment values](dataverse-runtime-values.md) |
| Plug-ins, Code Apps, Power Pages code sites or web resources | [Component mappings](component-mappings.md) |
| Classic Power Pages sites | [Classic Power Pages sites](classic-power-pages.md) |
| Configuration data | [Configure data](data-configuration.md) |
| Deployment assets and hooks | [Assets and hooks](assets-and-hooks.md) |
| SharePoint PnP templates | [SharePoint PnP templates](sharepoint-pnp.md) |
| Power BI and Fabric workspaces | [Power BI and Fabric workspaces](fabric.md) |
| Playwright UI tests and per-environment test accounts | [Playwright UI tests](playwright-tests.md) |
| Deployment preflight, verification and backup checkpoints | [Deployment assurance](deployment-assurance.md) |
| Recommended static analysis for npm and .NET projects | [Recommended static analysis](static-analysis.md) |
| Warning suppressions or BUILD errors from selected warning IDs | [Warning suppressions and error-level warnings](advanced-settings.md#warning-suppressions-and-error-level-warnings) |
| Bicep or Terraform modules | [Infrastructure modules](infrastructure-modules.md) |
| Runtime and dependency versions | [Runtime and dependency versions](runtime-dependencies.md) |
| Build, export and deployment tuning | [Build, export and deployment tuning](build-export-tuning.md) |
| Deployment order and named hook steps | [Deployment order](deployment-ordering.md) |
| Security role, column profile and team assignments | [Security assignments](security-assignments.md) |
| Advanced options overview | [Advanced settings](advanced-settings.md) |
| Existing identities, authentication and reuse warnings | [Authentication options](authentication-options.md) |
| Applying a committed configuration without the wizard | [Apply a Committed Configuration](apply-committed-config.md) |

### 5. Preview and apply

Immediately before Preview, choose the publication branch and whether to commit directly
or open a pull request. Use a pull request when review is required or the branch is
protected.

Some operations happen immediately during selection, before Preview, each with a
default-No confirmation. They are not undone if you cancel later. These include creating
a repository, project or new shared repository (including its initial seed), creating an
Entra app registration, service principal or client secret, installing an Azure DevOps
extension, and enabling GitHub Actions to create and approve pull requests. Secret
values are never shown and cannot be recovered. Preview marks completed early actions as
**Already applied** and leaves them out of the remaining plan.

Existing shared-repository history updates, and the optional backup branch chosen before
Preview for a Rebase or Reset, run during Apply after the final confirmation. Cancelling
before Apply leaves an existing shared repository unchanged on both GitHub and Azure
DevOps.

Choose **Preview changes** to review generated files, configuration diffs, and platform
or Dataverse changes that remain. The plan lists any planned shared-repository history
update, the Actions access-policy change Apply will check, and the optional backup branch
that Apply will perform. For a fork or private copy, the history item names the upstream
release or reference setup will apply (for example `v1.53.0`), not the copy's own branch
such as `main`. Changes are grouped by platform repository or project and target, and
selecting a file action opens its exact diff. Unchanged lines in long diffs start
collapsed. Preview itself does not change the repository or environments. A successful
preview is required before **Apply changes** is enabled; any edit after previewing
requires a new Preview.

Preview checks Dataverse users and role assignments in every configured environment on
each run. If it cannot inspect an environment because of missing access or any other
error, setup shows a warning with the error and the requirements: the signed-in setup
user needs access to the environment and read access to business units, security roles,
users and role assignments (System Administrator or equivalent), and permission to
manage application users and assign the System Administrator and System Customizer roles
when applying changes. In the target environment, the deployment application user
(service principal) must exist or be creatable with **System Administrator** and
**System Customizer**, and the service account must be an enabled licensed user that
exists or can be created with **System Administrator** in its target business unit.
Choose **Retry** to check the
environment again (retrying may prompt for Azure sign-in when no cached token exists), or
**Continue without checking** to keep the plan with a review-only item. Every later Preview checks that environment again, and Apply still attempts the
Dataverse user and role changes. Apply confirmation warns when these unassessed writes
are not included in the reviewed action count.

![Warning when Preview cannot check Dataverse access for an environment](./screenshots/preview-dataverse-access-warning.png)

![GitHub setup preview showing the repository and external-resource plan](./screenshots/github-setup-change-review.png)

Preview identifies affected variables and secrets by name, never secret values, and
shows the affected Dataverse environments, tenant, application/client ID, service-account
UPN and optional business unit. Dataverse role changes are described as ensuring that
application users have **System Administrator** and **System Customizer**, and service
accounts have **System Administrator** from their target business unit. If an
environment could not be inspected, the plan lists a review-only **Dataverse environment
access** item with the error and the requirements instead of its Dataverse user and role
changes.

Choose **Apply changes** to publish the reviewed files and perform the remaining
platform and Dataverse changes. Apply asks for a separate default-No confirmation naming
the repository or project, Entra tenant, affected environments, file changes and planned
operations. If warnings remain, such as an application identity or service account
shared by several environments, setup lists them first so you can go back or continue.

![Warnings to review before applying with their ALM warning IDs](./screenshots/github-apply-warnings.png)

![GitHub Apply confirmation with the reviewed files, tenant, environments and operations](./screenshots/github-apply-confirmation.png)

Warnings shown before applying or on setup steps include their stable `ALM-NNN` ID so
you can find the matching rule and choose whether to fix it or add it to
**Advanced > Warning suppressions**. See
[configuration warnings](../config/configuration-warnings.md).

On both GitHub and Azure DevOps, setup asks about a backup branch for a shared-repository
Rebase or Reset before Preview and creates it during Apply, immediately before the history
rewrite. Neither platform backs up application-repository commits or pull requests. A
backup preserves only the shared repository's history, not secrets, Entra changes,
Dataverse users or role assignments.

After Apply, the results view shows each action as completed, **Not run** if setup stopped
before starting it, or **Outcome not confirmed** if setup failed and could not determine
the exact per-resource state. Check those resources before retrying. Completed changes
are never rolled back automatically. If Apply fails, fix the problem and retry, and merge
any pull request before continuing. A shared-repository history update or backup branch
that already ran stays marked **Already applied** when you return to the setup menu, so
the plan does not ask for it again and a retry does not create a second backup. Choosing a
different shared repository or target version clears that recorded result and assesses the
new choice.

The unattended `-ApplyConfig` path only regenerates and publishes repository files from
committed configuration; it does not provision platform or Dataverse resources. See
[Apply a Committed Configuration](apply-committed-config.md).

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

## Create a shared repository only

To create a shared repository copy without an application repository, run either setup
script and choose **Create a shared repository only** at the first prompt, or pass
`-CreateSharedRepositoryOnly` to skip the prompt:

```powershell
.\setup-github.ps1 -CreateSharedRepositoryOnly
.\setup-azdo.ps1 -CreateSharedRepositoryOnly
```

Setup shows a Preview and creates and seeds the repository only after you confirm
**Apply**. On GitHub, choose the repository owner and name and whether to create a
public fork or a private repository. Setup creates the repository during Apply, seeds
or aligns the shared branch from the selected upstream repository release, and configures
its Actions access policy. On Azure DevOps, sign in, choose an existing project or create
a new one, and name the shared repository; Apply creates the repository and seeds its
`main` branch from the selected upstream release. Creating a new Azure DevOps project is
a separate, confirmed write during that selection step; the shared repository is created
only after you confirm **Apply**.

In the shared repository step, confirm or change the detected upstream GitHub repository
and choose a published release to seed from; every release, including prereleases, is
listed with the latest stable release first and selected by default. Pass
`-UpstreamRepository` and `-UpstreamRef` to skip those prompts. For a private upstream,
use the offered GitHub sign-in: choose an existing stored GitHub login or sign in with
a different account. That login is used only for upstream access and does not change the
GitHub login used for the rest of setup. This flow does not open, clone or change an
application repository, does not edit
`alm-config.psd1`, and does not regenerate generated workflow or pipeline files.

![Creating a shared repository in guided setup](./screenshots/shared-repository-only-create-menu.png)

When creation finishes, the completion screen explains how consuming repositories adopt
the new shared repository:

- Each consuming repository runs setup, chooses **Configure an existing repository**
  (or **Set up a new application repository** for a new repository), selects the new
  shared repository and the branch or version to follow when setup asks for the shared
  workflow repository, and then previews and applies the changes. Setup saves the choice
  in `alm-config.psd1` and regenerates the workflow and pipeline files.
- A repository that follows a floating branch, such as `main` or `stable`, receives
  later shared updates automatically and runs `APPLY-CONFIG`, or re-runs setup and
  applies the changes, to regenerate its workflows and pipelines when the template
  version changes.
- A repository pinned to a fixed version ref runs setup, moves the ref forwards to the
  new version, and applies the changes.

![Guidance on the shared repository creation completion screen](./screenshots/shared-repository-only-create-completion.png)

The `alm4d shared create` command performs the same creation and seeding from the
command line. See [Create a shared repository](../usage/updating.md#create-a-shared-repository)
and [shared source commands](../cli/shared.md#create-a-shared-repository).

## Update a shared repository only

To roll a shared repository copy forward to a newer ALM4Dataverse version without
changing any application repository, run either setup script and choose **Update a shared
repository only** at the first prompt, or pass `-SharedRepositoryOnly` to skip the prompt:

```powershell
.\setup-github.ps1 -SharedRepositoryOnly
.\setup-azdo.ps1 -SharedRepositoryOnly
```

Setup signs in to GitHub or Azure DevOps, selects an existing shared repository copy
(or the public ALM4Dataverse repository directly on GitHub), assesses it against the
selected upstream GitHub release, and offers the same update strategies as full setup.
The shared repository step confirms the detected upstream repository and lets you choose
a release newer than the copy's current upstream release; prereleases are included and
the latest stable release is first and selected by default. Pass `-UpstreamRepository`
and `-UpstreamRef` to skip those prompts. For a private upstream, reuse an existing stored
GitHub login or sign in with a different GitHub account; that login is used only for the
upstream and does not change the main setup login. This flow does not create a shared repository; use
**Create a shared repository only** when none exists yet. It shows a Preview and applies
the update only after you confirm **Apply**. This flow does not open, clone or change an
application repository, does not edit `alm-config.psd1`, and does not regenerate
generated workflow or pipeline files.

![Updating a shared repository in guided setup](./screenshots/shared-repository-only-menu.png)

When the update finishes, the completion screen explains what consuming repositories must
do:

- A repository that follows a floating branch, such as `main` or `stable`, runs
  `APPLY-CONFIG` or re-runs setup and applies the changes to regenerate its workflows and
  pipelines.
- A repository pinned to a fixed version ref runs setup, moves the ref forwards to the new
  version, and applies the changes.

![Guidance on the shared repository setup completion screen](./screenshots/shared-repository-only-completion.png)

See [Shared Repository Updates](shared-repository-updates.md) and
[Keep a shared copy up to date](../usage/updating.md#keep-a-shared-copy-up-to-date) for
details.

## Re-Running Setup

To add environments or change configuration, open PowerShell in your clone of the
application repository and run:

```powershell
.\alm4d.ps1 setup
```

Running `.\alm4d.ps1` with no arguments prints the CLI help message. `setup` starts
guided setup using the shared repository and version committed in `alm-config.psd1`,
including your fork if you use one. The launcher reads that configuration from the
default branch on `origin`, does not download the latest release or upgrade the shared
repository, and does not change your working copy. Git must be installed and able to read
both repositories. For Azure DevOps, the shared repository must be in the application
repository's project.

From the launcher, add `--console` for the terminal menu or `--apply-config` to regenerate
workflow or pipeline files instead of editing settings. The downloaded setup scripts use
PowerShell switches instead: pass `-Console` to `setup-github.ps1` or `setup-azdo.ps1`
(for example `.\setup-azdo.ps1 -Console`) to use the terminal menu. See
[console setup](console-setup.md) and
[Apply a Committed Configuration](apply-committed-config.md).

Run the launcher only from an application repository whose configured shared source
you trust. A branch such as `main` can pick up new commits; a pinned commit does not
move.

Setup copies `alm4d.ps1` when it uses a shared source that contains it. If your clone
does not have it yet, copy it from the same shared release into your clone root and run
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
