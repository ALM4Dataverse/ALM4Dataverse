# Guided Setup

This page explains every stage of the setup wizard. **For a first deployment, follow the
[GitHub](../getting-started/quickstart-github.md), [Azure DevOps](../getting-started/quickstart-azdo.md)
or [GitLab CI](../getting-started/quickstart-gitlab.md) quickstart instead.** It tells you which answers to give. Come back here when you add environments, change
settings or want to know what a step does.

The wizard creates or selects the resources your release needs, writes `alm-config.psd1` and generates the
workflows or pipelines. It doesn't create Dataverse environments. For creating resources without the wizard,
see [GitHub manual setup](github-manual-setup.md), [Azure DevOps manual setup](azdo-manual-setup.md) or
[GitLab CI manual setup](gitlab-manual-setup.md).

## Before You Start

Before you confirm a creation prompt, check the account, organization and target.
In application setup, creating a project, repository (including a new shared repository
and its seed), Entra app, service principal or secret can happen **during selection**.
Installing a missing Azure DevOps extension or enabling GitHub Actions to create and
approve pull requests can also happen then. These prompts default to No. Canceling
later won't undo confirmed work. On GitHub and Azure DevOps, Preview identifies it as **Already applied**.

On GitLab, only creating a project happens during selection. The variables, environments and
federated credentials you enter are listed in Preview and written when you apply.

Updating an existing shared repository, including seeding an empty one, waits for
Apply. The separate shared-only create and update routes also defer their writes to
Apply. See [when shared repository changes happen](../usage/shared-repository.md#choose-an-update-strategy).

Use the [preparation checklist](../getting-started/prepare.md) to collect the environments, permissions,
accounts and connections you need. Two points matter only for particular setups:

- **An environment you can't sign in to.** You can enter the address of a deployment or BUILD validation
  target that setup doesn't list. Preview warns when it can't inspect one. Setup does need access to
  development, because it reads your solutions from there.
- **Environments without Dataverse.** For a repository with `requiresDataverse = $false`, setup lists Power
  Platform environments instead and also accepts an environment ID. See
  [Dataverse requirement](dataverse-requirement.md).

For the rights you need on each platform, see [GitHub plan limitations](github-manual-setup.md#github-licence-limitations),
[Azure DevOps organization requirements](azdo-organisation-requirements.md) or
[GitLab manual setup](gitlab-manual-setup.md). GitHub setup uses the GitHub CLI and asks
for its `workflow` permission. GitLab setup reads `GITLAB_TOKEN`, `GL_TOKEN` or
`GITLAB_PAT`, or asks the signed-in GitLab CLI for the token; GitLab.com accounts also
need identity verification before CI jobs can run.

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
> see [Cloud selection](platform-limitations.md#cloud-selection) for the current support
> note and feedback link.

## Run Setup

- **On Windows (recommended):** open [ALM4Dataverse Setup and
  Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/) in XrmToolBox. You don't need to
  connect to Dataverse first. Choose an existing folder, an existing repository or a new one. Each version of the
  tool uses the matching ALM4Dataverse release.
- **In your browser, on any computer:** [run the setup script](run-setup-script.md). That page also covers Azure
  Cloud Shell and the terminal menu.
- **For a repository you've already set up:** [rerun setup](#re-running-setup) from your copy of it.
- **Power Platform ToolBox Desktop (coming soon):** the same tool is waiting for marketplace approval. Until then you
  can [sideload it](https://alm4dataverse.github.io/alm4dataverse-toolbox/stable/power-platform-toolbox-sideload/).

## Guided Setup Steps

The browser wizard shows a setup map and returns to it after each step. New repositories
unlock required steps in order; an existing repository starts from its saved configuration.
**Back** returns to the previous prompt. You can leave optional settings at their defaults
and revisit them later. The terminal and browser show the activity log.

Each step says what it's for and whether you can skip it. **Learn more** opens the page about that step. Inside
a step, the link names the page it opens. In the terminal, press **F1** instead.

![Guided setup map for a new GitHub repository](screenshots/github-menu-new-repository.png)

### 1. Select the application and shared repositories

1. Choose **Set up a new application repository**, **Configure an existing
   repository**, **Create a shared repository only**, or **Update a shared repository
   only**, then sign in. Setup can initialize an empty existing repository. To create or
   update a shared repository copy without an application repository, see
   [Create a shared repository only](../usage/shared-repository.md#create-a-shared-repository-only) and
   [Update a shared repository only](../usage/shared-repository.md#update-a-shared-repository-only).
2. Select or create the application repository. For Azure DevOps, also select the
   organization and project. Keep the ALM4Dataverse extension enabled unless you must
   use Microsoft tooling only; WIF requires it.
3. Review **Select cloud** and choose the cloud that hosts the Power Platform and
   Dataverse environments. Existing repositories start from their committed value. Only
   the public cloud has been tested end to end. Changing the cloud after signing in or
   loading environments requires restarting setup so later calls use the new authority
   and endpoints.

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
     [shared repository updates](../usage/updating.md). On GitHub and Azure
     DevOps, choosing Rebase or Reset also asks whether to create a backup branch before
     Preview; if chosen, the branch is created during Apply, immediately before the
     history change. Existing shared-repository history updates and seeding of an
     existing empty shared repository are deferred until Apply, and Preview lists them
     before they run.

If you created a shared repository during selection, its initial history already exists. See [what happens before Preview](#before-you-start).

### 2. Configure branches and environments

For GitHub, review **Configure GitHub deployment strategy** first. Its choices control
credential storage and promotion; available approvals depend on your GitHub plan. See
the [credential and promotion reference](../config/github-secrets.md#approach-comparison).
For GitLab, guided setup opens an overview with **Configured branches** and **Solutions**
tables and a **Setup options** form instead of the step map used by GitHub and Azure DevOps.
Use **Setup options** to set the shared project and ref, promotion mode, protected
environments, Dataverse requirement and job runners. Development environments must use
`Dev-<branch>` and BUILD validation environments must use `Build-<branch>`; setup writes
those names. See [GitLab variables and secrets](../config/gitlab-variables.md). GitLab
guided setup can create or select an application project, create environments and
environment-scoped variables, and add a federated credential when an existing Entra
application is visible through the Azure CLI. It does not create Entra applications,
Dataverse application users or Dataverse roles, so prepare those before running setup as
described in [GitLab CI manual setup](gitlab-manual-setup.md#1-prepare-application-identities);
its Preview lists the generated files and the GitLab and Entra ID changes to be made.

Before configuring branches, review **Configure Dataverse requirement** above this step.
It defaults to **Yes** when every environment includes Dataverse. Choose **No** for a
repository that uses Power Platform environments without Dataverse; setup then lists
Power Platform environments instead of Dataverse environments and skips
Dataverse-only setup steps. See [Dataverse requirement](dataverse-requirement.md).

Open **Choose branches and environments**:

1. For a new repository, choose a branch strategy. For a simple start, choose `main only`.
   Existing repositories use their saved mappings. Setup does not create branch policies.
   Setup checks whether the default branch requires pull requests. If it does, `main only`
   is marked as not recommended, and the step shows a warning while the repository has only
   `main` or `main` has a DEV environment, because exports and deployments commit
   directly to a branch. Choose `main + develop` and put DEV on `develop`. If setup cannot
   read the branch rules, it shows no warning.

   ![Branch strategy prompt when main requires pull requests](screenshots/branch-strategy-pull-requests-required.png)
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

4. Add a non-production deployment environment, give it a short name such as `TEST`, and
   configure its identity and service account. Add further targets in promotion order.
   For a deployment or BUILD validation target, choose **Enter an environment URL** if it
   is not listed or your account cannot access it; Preview warns when it cannot inspect
   that environment.
5. For each deployment environment, choose whether scheduled COMPARE runs should check
   it. This is off by default; manual runs can still select any deployment environment.

6. Leave BUILD validation off for the first setup if you do not need it yet; you can
   [enable it later](../usage/building-releases.md#build-validation).
7. Review the nested branch and environment list. Select a branch or environment to edit
   it. In the browser, use the branch row's **Remove** icon to remove that mapping
   directly; in the console, select the branch and choose **Remove branch mapping** from
   its actions. **Add a branch mapping** appears above the list and **Done** below it.

Select a branch and choose **Assign environments** to set its deployment targets in
one pass. Toggle each target with Space in the console or its checkbox in the browser,
then press Enter or choose **Done**. Clearing every checkbox and accepting removes all
deployment targets from the branch. A deployment environment can belong to only one
branch.

Keep client secrets in the platform's secret store, never in `alm-config.psd1` or source
control. For existing identities, manual creation, validation and platform-specific
permissions, see [authentication options](authentication-options.md). For optional
repository-file variables and Azure Key Vault secret sources, see
[environment value sources](../usage/environment-value-sources.md) under **Advanced**.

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

> [!IMPORTANT]
> Before adding Terraform, understand its deployment contract: DEPLOY runs
> `terraform apply -auto-approve`. A release approval does not approve a saved Terraform
> plan, and Azure changes can remain if a later Dataverse step fails. If you need to
> approve the exact plan, use a separately gated infrastructure job. See
> [Bicep and Terraform modules](../usage/adding-azure-resources.md).

| What you want to configure | Guide |
| --- | --- |
| Solution Checker or per-solution options | [Solutions and Solution Checker](solutions-and-solution-checker.md) |
| Minimum versions for Dynamics 365 apps | [Dynamics 365 apps](d365-apps.md) |
| Dataverse requirement and environments without Dataverse | [Dataverse requirement](dataverse-requirement.md) |
| Copilot Managed Runtime apps (PREVIEW, experimental) and CMR runtime versions | [CMR apps](../usage/copilot-managed-runtime-apps.md) |
| Organization and Power Platform settings | [Organization and Power Platform settings](configuration-settings.md) |
| Repository variables file or Azure Key Vault secret sources (under **Advanced**) | [Environment value sources](../usage/environment-value-sources.md) |
| Connection references and environment-variable values | [Dataverse environment values](dataverse-runtime-values.md) |
| Plug-ins, Code Apps, Power Pages code sites or web resources | [Component mappings](component-mappings.md) |
| Classic Power Pages sites | [Classic Power Pages sites](classic-power-pages.md) |
| Configuration data | [Configure data](../usage/versioning-configuration-data.md) |
| Deployment assets and hooks | [Assets and hooks](../usage/writing-hooks.md) |
| SharePoint PnP templates | [SharePoint PnP templates](../usage/sharepoint-pnp-templates.md) |
| Power BI and Fabric workspaces | [Power BI and Fabric workspaces](../usage/powerbi-fabric.md) |
| Playwright UI tests and per-environment test accounts | [Playwright UI tests](../usage/adding-ui-tests.md) |
| Deployment preflight, verification and backup checkpoints (PREVIEW) | [Deployment assurance](../usage/deployment-assurance.md) |
| Recommended static analysis for npm and .NET projects | [Recommended static analysis](static-analysis.md) |
| Warning suppressions or BUILD errors from selected warning IDs | [Warning suppressions and error-level warnings](advanced-settings.md#warning-suppressions-and-error-level-warnings) |
| Bicep or Terraform modules | [Infrastructure modules](../usage/adding-azure-resources.md) |
| Runtime and dependency versions | [Runtime and dependency versions](runtime-dependencies.md) |
| Build, export and deployment tuning | [Build, export and deployment tuning](build-export-tuning.md) |
| Package Deployer (PREVIEW) deployment | [Package Deployer preview](build-export-tuning.md#package-deployer-preview) |
| Deployment order and named hook steps | [Deployment order](deployment-ordering.md) |
| Security role, column profile and team assignments | [Security assignments](../usage/security-assignments.md) |
| Advanced options overview | [Advanced settings](advanced-settings.md) |
| Existing identities, authentication and reuse warnings | [Authentication options](authentication-options.md) |
| Applying a committed configuration without the wizard | [Apply a Committed Configuration](apply-committed-config.md) |

### 5. Preview and apply

Immediately before Preview, choose the publication branch and whether to commit directly
or open a pull request. Use a pull request when review is required or the branch is
protected.

Check **Already applied** against [the actions you confirmed earlier](#before-you-start). If a secret was created, you can't retrieve its value later. Review the remaining changes separately, including any update or backup branch for an existing shared repository.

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

![GitHub setup preview showing the repository and external-resource plan](screenshots/github-setup-change-review.png)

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

Warnings shown before applying or on setup steps include their stable `ALM-NNN` ID so
you can find the matching rule and choose whether to fix it or add it to
**Advanced > Warning suppressions**. The [project dashboard](project-dashboard.md#configuration-warnings-and-errors)
also shows active configuration warnings and errors in a bar whose **Review warnings
and errors** action opens the review, where rows open setup steps or suppress accepted
warnings directly. See [configuration warnings](../config/configuration-warnings.md).

On GitHub and Azure DevOps, setup asks about a backup branch for a shared-repository
Rebase or Reset before Preview and creates it during Apply, immediately before the history
rewrite. None of the platforms backs up application-repository commits or pull requests. A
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

The last screen lists what to do next, in order, and why.

![Final setup screen with numbered next steps](screenshots/setup-completion.png)

Check the summary against the application repository. Find `alm-config.psd1`, the generated workflow or pipeline files and any pull request that still needs to merge. Check the branch, development URL and first deployment target. For an unconfirmed operation, inspect the resource before repeating it. If a platform permission or connection is still missing, finish that work before starting EXPORT.

For GitHub, supply target-specific values using the
[environment checklist](github-variables.md). For Azure DevOps, supply values using
[variable groups](../config/azdo-environment-variable-group.md) and add approvers to
each `<environment> deployment approvers` team; setup initially adds only you. For
GitLab, supply environment-scoped project variables using the
[GitLab variables checklist](gitlab-variables.md).

Then follow the [GitHub quickstart](../getting-started/quickstart-github.md#5-export-your-app),
[Azure DevOps quickstart](../getting-started/quickstart-azdo.md#5-export-your-app) or
[GitLab CI quickstart](../getting-started/quickstart-gitlab.md#5-export-your-app) to
export solutions, check the build and deploy it to test. A build before the first
export can fail because solution source is not present yet. Configure branch policies or
PR validation separately; setup does not create them.

## Choose The Shared Version

When setup reads an existing `alm-config.psd1`, it checks which ALM4Dataverse version
the repository is configured to use and shows the available choices. A branch such as
`main` follows automatic updates; a release tag or commit SHA uses a fixed version.

- **Older fixed version:** keep the current version (no upgrade) or optionally upgrade
  and pin to a newer release. The latest upgrade is highlighted first but is never selected
  automatically.
- **Moving branch:** keep following the branch for automatic updates, or pin a fixed
  version for this repository. Setup only offers a fixed version whose shared template
  version matches the setup you are running, because it must generate files that version
  accepts. If the version you want is not offered, run setup from that release and pin to
  it there.
- **Version newer than the setup you're running:** setup stops and names the release whose
  setup you need. It never offers an older version in its place.
- **Unrecognized version:** choose a supported version to upgrade and pin before setup
  can configure the repository.

Choosing an upgrade or pin changes the ALM4Dataverse version recorded in the setup
result and generated workflows or pipelines. Keeping the current version preserves the
configured version and does not force an upgrade.

The setup map also reflects the selected version. Steps that require features not
available in that version are shown as **Unavailable** with a short explanation in plain
text and the version that adds support; selecting one explains why it cannot open. They
are shown as warnings only when `alm-config.psd1` already has custom configuration for
that feature. Preview also stops if `alm-config.psd1` contains settings the selected
version does not support.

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
PowerShell switches instead: pass `-Console` to `setup-github.ps1`, `setup-azdo.ps1` or
`setup-gitlab.ps1` (for example `.\setup-azdo.ps1 -Console`) to use the terminal menu. See
[the terminal menu](run-setup-script.md#use-the-terminal-instead-of-a-browser) and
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
