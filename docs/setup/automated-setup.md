# Automated Setup

Automated setup is the recommended route for both GitHub Actions and Azure DevOps. One
guided script creates or selects the application repository, configures the provider
settings and credentials, and generates the caller workflows or pipelines from
`alm-config.psd1`. It does not create Dataverse environments or replace your backup and
recovery plan. Both providers generate caller files automatically from `alm-config.psd1`;
the difference is who creates everything else.

Use this guide for either provider. Provider-specific prompts are called out where they
differ; shared prompts are shown once. To create the provider and Dataverse resources
yourself, use [GitHub manual setup](github-manual-setup.md) or
[Azure DevOps manual setup](azdo-manual-setup.md). For the shortest path to a first
deployment, start with the [GitHub quickstart](../getting-started/quickstart-github.md) or
[Azure DevOps quickstart](../getting-started/quickstart-azdo.md).

## Before You Start

You need:

- **A GitHub repository** with Actions enabled and permission to configure its workflows,
  variables, secrets and environments. Use a public repository, or a private one on a plan
  with environments; see
  [plan limitations](github-manual-setup.md#github-licence-limitations).
- **An Azure DevOps organization** that can run pipelines on Microsoft-hosted agents, and
  a project where you are a Project Administrator, or Project Collection Administrator
  rights so setup can create one. See
  [organization requirements](azdo-organisation-requirements.md).
- **Development and deployment Dataverse environments**, with permission to create and
  manage application users. Azure DevOps requires all environments to be in the same Entra
  ID tenant as the organization.
- **An Entra app registration for each target**, or permission to create one and configure
  its authentication.
- **An existing licensed user** in each environment to own and activate flows and other
  processes.
- **The unique names of your solutions**, in dependency order.
- **Windows PowerShell 5.1 or PowerShell 7** on Windows, or PowerShell 7 on Linux with Git
  on `PATH`, and network access to the provider and the required Microsoft services.
  GitHub setup also needs the GitHub CLI or downloads a temporary one on Windows. Azure
  DevOps setup downloads its PowerShell modules and, on Windows, temporary Git. Azure
  Cloud Shell includes PowerShell, Git and GitHub CLI.
- The GitHub CLI sign-in needs the `workflow` scope because setup creates and updates
  `.github/workflows` files; setup requests it for new logins and adds it to an existing
  OAuth login.

> [!NOTE]
> **Optional Dev Container.** The repository includes a
> [Dev Container](../../.devcontainer/devcontainer.json) with PowerShell 7, Git and
> GitHub CLI. It is not a security boundary; setup still acts with the permissions of the
> authenticated accounts. Use least-privilege identities. The container has no browser and
> forwards the setup port, so open the forwarded address from the VS Code Ports panel, or
> pass `-Console`. Sign-in shows a device code to enter at the printed URL in a browser on
> your machine.

> [!CAUTION]
> Use separate application identities for production and non-production. The application
> user authenticates automation; the service-account user owns and activates processes.
> They are not interchangeable. The standard setup assigns the application user the
> Dataverse System Administrator role. Treat workflow and hook changes as privileged code
> changes.

## Run Setup

Download the released script, review it, then run it.

### GitHub Actions

```powershell
Invoke-WebRequest 'https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-github.ps1' -OutFile './setup-github.ps1'
.\setup-github.ps1
```

If you have already reviewed and trust the release, you can run the one-line bootstrap
instead:

```powershell
iex ((irm https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-github.ps1).TrimStart([char]0xFEFF))
```

### Azure DevOps

```powershell
Invoke-WebRequest 'https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-azdo.ps1' -OutFile './setup-azdo.ps1'
.\setup-azdo.ps1
```

If you have already reviewed and trust the release, you can run the one-line bootstrap
instead:

```powershell
iex ((irm https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-azdo.ps1).TrimStart([char]0xFEFF))
```

To select a tenant or a specific shared-code ref, see
[setup parameters](../config/pipelines.md#setup-script-parameters).

> [!NOTE]
> Released setup scripts embed their helpers. A raw script downloaded from the source
> repository is not equivalent and needs its adjacent files.

### Run in Azure Cloud Shell

Setup can run in [Azure Cloud Shell](https://shell.azure.com). Choose **PowerShell** and
run the one-line bootstrap for the provider you are configuring:

```powershell
iwr https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-github.ps1 | iex
```

```powershell
iwr https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-azdo.ps1 | iex
```

Cloud Shell has no local browser, so setup keeps the browser wizard and prints the
loopback port to expose, for example:

```text
ALM4Dataverse setup is ready in Azure Cloud Shell on port 8000.
  1. Select 'Web preview' in the Cloud Shell toolbar.
  2. Enter port 8000 and select 'Open and browse'.
The setup page opens in the new browser tab.
Stop setup and run it with -Console to use the console menu instead.
Keep this window open while you complete setup. Press Ctrl+C to stop.
```

The [Web preview menu](https://learn.microsoft.com/azure/cloud-shell/use-the-shell-window#web-preview-menu)
opens the port and the guided wizard in a new browser tab. To use the console menu
instead, stop setup and run it again with `-Console`.

## Guided Setup

Setup opens a guided wizard in your browser. New repositories unlock steps in order; an
existing repository starts from the settings in `alm-config.psd1` and lets you open any
step. After each step you return to the setup map. **Preview changes** is optional, and
**Apply changes** stays unavailable until every required step is complete. Settings,
solutions, data, assets and hooks are optional steps, so you can apply without visiting
them; solutions are marked **Recommended** while the list is empty. Each prompt links to its help page,
and **Back** returns to the previous prompt. The terminal stays available and shows the
same activity log as the page.

Pass `-Console` to use the console menu instead, for example over a slow remote
connection. Azure Cloud Shell keeps the browser wizard and prints the port to expose
through the **Web preview** menu; development containers forward the setup port and print
the address to open. A remote shell without a local browser and unattended
`-Commit`/`-PreviewOnly` runs use the console automatically, and setup falls back to it
with a message if the browser page cannot start.

![Guided setup map for a new GitHub repository](./screenshots/github-menu-new-repository.png)

![Guided setup map for an existing GitHub repository with saved branch mappings](./screenshots/github-menu-existing-repository.png)

![Guided setup map for a new Azure DevOps repository](./screenshots/azdo-menu-new-repository.png)

![Guided setup map when the configured GitHub shared workflow repository is inaccessible](./screenshots/github-menu-unavailable-shared-repository.png)

The Azure DevOps map uses the same cards; its shared-repository labels differ. Both maps
offer an **Advanced** step. GitHub also contains the repository-wide OIDC subject choice.
Both providers contain the shared runtime dependency items and the build, export and
deployment tuning editors.

### 1. New or existing repository

Choose **Set up a new application repository** to create the repository and its first
branch, or **Configure an existing repository** to use one that already exists. An
existing repository can be empty; setup creates its initial branch and commit when it
publishes files. The choice appears before authentication.

![New or existing repository choice](./screenshots/setup-mode-choice.png)

### 2. Sign in and select the application repository

#### GitHub Actions

Setup signs in to GitHub and Azure, then resolves the application repository. When the
GitHub CLI login is missing the `workflow` scope required for workflow files, setup opens
GitHub to add it before continuing. With **Set up a new application repository**, setup
asks for the owner, repository name and visibility and creates the repository directly.
With **Configure an existing repository**, setup lists repositories you own, repositories
in your organizations, and repositories shared with you as a collaborator; choose the
repository to configure.

![GitHub authentication choices](./screenshots/github-authentication.png)

![Selecting an existing GitHub application repository](./screenshots/github-application-repository.png)

#### Azure DevOps

Setup signs in to Azure DevOps and Azure, then asks for the organization, project and
application repository. You can reuse an existing Azure login. Creating a project or
repository happens immediately. After you select the repository, setup checks for Power
Platform Build Tools and asks whether to use the ALM4Dataverse extension. Keep it enabled
unless you must use Microsoft tooling only; workload identity federation requires it. See
[service connections](../config/azdo-environment-service-connection.md).

![Azure DevOps authentication choices](./screenshots/azdo-authentication.png)

![Azure DevOps organization selection](./screenshots/azdo-project-selection.png)

![Azure DevOps application repository selection](./screenshots/azdo-main-repository-selection.png)

![Azure DevOps extension confirmation with Workload Identity Federation guidance](./screenshots/azdo-extension-mode.png)

### 3. Select the shared repository

The shared repository contains the composite actions, reusable workflows and pipeline
templates setup copies into the application repository. Select an existing fork or private
repository, or create one; creating it asks for confirmation because it is created before
preview. When creating, setup asks for the owner and defaults to the owner of the
application repository.

Setup checks the selected repository automatically when it resolves an existing
repository and again after you select a different shared repository. A repository created
by setup is aligned to the running ref immediately, so its strategy step starts as **No
action needed**. The **Define shared repository update strategy** step shows **No action
needed** when the repository already matches, or is ahead of, the ALM4Dataverse ref you
are running. If the check finds a fast-forward, an alignment, or diverged history, choose
the strategy there. GitHub records it and performs the update only when you choose
**Apply changes**; Azure DevOps applies it immediately so the preview uses the updated
template source. Apply uses the selected strategy without prompting again. If a check
fails, the step shows the reason and lets you retry.

If **Rebase** cannot apply cleanly, setup aborts the rebase before reporting the failure
so **Retry** and later attempts start from a clean work root. Choose **Fast-forward** when
it is offered; otherwise **Reset** force-aligns the shared repository to the running ref.
Rebasing an older application branch onto a shared repository that already contains newer
shared commits is the usual cause of this conflict.

##### GitHub Actions shared workflow repository

![Selecting or creating the shared workflow repository](./screenshots/github-shared-workflow-repository.png)

![Choosing a shared workflow repository update strategy](./screenshots/github-shared-repository-update.png)

##### Azure DevOps shared repository

![Azure DevOps shared repository selection and creation confirmation](./screenshots/azdo-shared-repository-selection.png)

![Choosing a shared repository update strategy](./screenshots/azdo-shared-repository-update.png)

To get a pull request for each new upstream release afterwards, enable
[upstream release tracking](../usage/updating.md#track-upstream-releases) in the shared
repository.

### 4. Choose the publication method

Choose where setup publishes the generated files and whether it commits directly or opens
a pull request. The default branch is offered first. Choose the pull request option when
the target branch is protected or review is required; choose a direct commit when the
change should activate immediately. Setup asks for the target branch only when more than
one branch is available at this point, then asks for the publication mode.

![Choosing the target branch for generated setup files](./screenshots/publication-method-branch.png)

![Choosing direct commit or pull request publication](./screenshots/publication-method-mode.png)

### 5. Configure branches and environments

GitHub also inserts **Configure GitHub deployment strategy** before branch setup. It
chooses three settings that generate the caller workflows:

- **Credential storage**: GitHub environments, or repository variables with
  environment-scoped client secrets.
- **DEPLOY promotion mode**: `manual-gate-tag`, or `environment-approval` when
  environments and required reviewers are available.
- **Repository variable prefix**: environment-prefixed names, or one unprefixed set.

Environment approval requires environment storage, so choosing repository variables
falls back to tag promotion. Changing storage after branches are configured does not move
existing credentials; review the branch environments before applying. `-ApplyConfig` shows
the committed choice without an editor.

**Configure branches, dev and deployment envs** defines each branch, its DEV environment,
its deployment targets and its BUILD validation. Select the row to start. When an existing
repository already has a complete saved branch and environment configuration, the step
starts marked complete and does not need to be visited. The menu lists each branch's DEV
environment, BUILD validation and deployment targets in that order, and the branch rows
use the branch icon while environment rows use their type badge. Each branch ends with
**Add a deployment environment**, and **Add a branch mapping** appears after the branch
list; both start the matching add flow directly from the setup map.

1. **Choose a branch strategy.** For a new repository, choose `main only` or
   `main + develop`. Existing repositories start from the mappings in `alm-config.psd1`
   and skip this prompt. This creates branch mappings, not branch protection or policies.
   See [branching strategies](../usage/branching-strategies.md).

   ![Branch strategy menu](./screenshots/branch-strategy.png)

2. **Add or edit branch mappings.** Choose **Add a branch mapping** or **Edit a branch
   mapping**. The branch table above the menu, and the same table inside a branch's edit
   menu, show its current DEV environment, deployment targets and BUILD validation. Branch
   names must be unique.

   ![Prompt for a new branch name](./screenshots/branch-name.png)

3. **Configure the DEV environment.** A branch without one shows **DEV: Not configured**.
   Select it (or **Edit DEV environment**) to open the DEV detail menu, then choose
   **Enable DEV environment** to configure a Dataverse environment for the branch, or
   **Do not enable DEV environment** to leave it unconfigured. The remaining steps stay
   unavailable until it is enabled. Setup names it `Dev-<branch>`. Only branches with a
   DEV environment can be a solution source.

   ![GitHub DEV environment detail menu with the enable choice](./screenshots/github-dev-menu.png)

   ![Azure DevOps DEV environment detail menu with the enable choice](./screenshots/azdo-dev-menu.png)

   ![GitHub DEV environment selection](./screenshots/github-dev-environment-selection.png)

   4. **Choose credentials and the process owner.** The environment detail menu asks for the
   Dataverse environment, its credential and the service account. Setup can create an App
   Registration or Entra app and service connection, reuse existing ones, or let you enter
   existing details. GitHub asks whether to use workload identity federation or a client
   secret; Azure DevOps prefers **Workload Identity Federation**. If you choose a client
   secret, store it in the provider secret store; never put it in `alm-config.psd1` or
   source control. Rotating an existing secret is deferred until you choose **Apply
   changes**. Setup first checks your Entra ID permissions; actions your signed-in account
   cannot perform, such as creating an app registration or adding a federated credential,
   are dimmed and cannot be selected. See
   [GitHub app registration permissions](../config/github-secrets.md#app-registration-permissions)
   or
   [Azure DevOps app registration permissions](../config/azdo-environment-service-connection.md#app-registration-permissions).

   When you enter an existing application ID, setup checks that it exists, has the
   Dataverse `user_impersonation` permission, has an enterprise application and has a
   usable client secret or federated credential. For WIF, it also requires the exact
   federated credential issuer and subject for the selected repository and environment.
   Problems are shown with **Continue with this application**, **Recheck application
   setup** and **Enter a different application ID** options, and the next authentication
   menu offers only the methods configured on the app. **Create a new application manually
   (with instructions)** shows the Entra portal steps, including the `user_impersonation`
   scope and manual WIF credential steps, and then validates the ID you enter. WIF and
   client secret are alternatives; WIF is recommended. **Search for an existing
   application by name** searches this tenant by display-name prefix when your account can
   list applications. Reusing an existing service connection does not change its Entra
   application.

   ![GitHub credential choices](./screenshots/github-credentials.png)

   ![Azure DevOps credential choices](./screenshots/azdo-credentials.png)

   ![GitHub manual application creation instructions](./screenshots/github-manual-instructions.png)

   ![Azure DevOps manual application creation instructions](./screenshots/azdo-manual-instructions.png)

   The manual instructions show the exact WIF subject for the selected repository and
   environment. Setup computes it from the provider's current OIDC mode or the service
   connection, so legacy name-based and immutable owner/repository-ID subjects are not
   interchangeable. Do not copy a subject from another repository or from a generic
   example.

   Setup explains each validation problem and offers **Continue**, **Recheck**, or
   **Enter a different application ID**. The validation dialog is shared by both setup
   providers.

   The validation dialogs are the same for both providers.

   | Validation problem | What setup reports |
   | --- | --- |
   | Application not found | ![Validation: application not found](./screenshots/validation-application-not-found.png) |
   | Dataverse user_impersonation permission missing | ![Validation: Dataverse permission missing](./screenshots/validation-missing-dataverse-permission.png) |
   | Enterprise application missing | ![Validation: enterprise application missing](./screenshots/validation-missing-enterprise-app.png) |
   | No usable client secret or federated credential | ![Validation: no usable credential](./screenshots/validation-missing-credentials.png) |
   | Client secret expired | ![Validation: expired client secret](./screenshots/validation-expired-secret.png) |
   | Federated credential uses the wrong issuer or audience | ![Validation: wrong federated credential](./screenshots/validation-wrong-federated-credential.png) |
   | Federated credential uses the wrong subject | ![Validation: wrong federated subject](./screenshots/validation-wrong-federated-subject.png) |
   | Validation could not complete | ![Validation: check failed](./screenshots/validation-check-failed.png) |

   ![Authentication type choices](./screenshots/github-authentication-type.png)

   ![Service-account choices](./screenshots/github-service-account.png)

   The service account is the licensed user that owns processes, not the application
   identity. Setup checks the format of a manually entered UPN but does not verify its
   licensing or roles.

5. **Add deployment targets.** Choose **Add an environment**, then complete the Dataverse
   environment, short name (`TEST`, `UAT`, `PROD`), credentials and service account. Add
   targets in promotion order; the list order becomes the deployment stage order. A
   branch can have no deployment targets.

   ![GitHub per-environment detail menu](./screenshots/environment-detail-menu.png)

   ![Azure DevOps per-environment detail menu](./screenshots/azdo-environment-detail-menu.png)

   ![GitHub deployment environment selection](./screenshots/github-deployment-environment-selection.png)

      ![Prompt for a deployment environment short name](./screenshots/deployment-short-name.png)

      ![GitHub deployment environment plan](./screenshots/deployment-environment-plan.png)

   6. **Enable BUILD validation (optional).** Choose a non-production Dataverse environment
   to receive each build, then its provider environment or connection, credentials,
   service account and optional baseline. Leave it off for now if you are still setting
   up; you can enable it later. See
   [BUILD validation](../usage/building-releases.md#build-validation).

   ![GitHub BUILD validation environment selection for a branch](./screenshots/github-build-validation.png)

   ![Azure DevOps BUILD validation environment selection for a branch](./screenshots/azdo-build-validation.png)

7. **Review the branch map.** Check the table, then choose **Done**. Reopen a branch to
   change its DEV environment, deployment targets or BUILD validation.

   ![GitHub branch-to-environment mapping table](./screenshots/branch-mapping.png)

### 6. Configure solutions

This optional step is **Recommended** while no solution is selected. Each selected solution
is a selectable subitem with a solution icon; **Add solution** opens the solution picker
directly from the setup map. Choose a branch with a DEV environment as the discovery
source, then select and order the solutions. The summary shows them in dependency order.
See [solutions configuration](../config/alm-config.md#solutions).

![Setup map with solution subitems](./screenshots/solutions-main-menu.png)

When more than one branch has a DEV environment, choose which branch supplies the
solutions. GitHub and Azure DevOps label the same choice slightly differently.

![Choosing the GitHub branch for solution discovery](./screenshots/github-solutions-discovery-branch.png)

![Choosing the Azure DevOps branch for solution discovery](./screenshots/azdo-solutions-discovery-branch.png)

Setup then confirms or asks for the DEV environment that contains the unmanaged
solutions.

![Selecting the DEV environment for solution discovery](./screenshots/solutions-dev-environment.png)

**Add a solution** lists every unmanaged solution that is not already selected.

![Selecting a solution to add](./screenshots/solutions-add-solution.png)

The **Manage solutions** menu lists each selected solution in dependency order, and the
table above it summarises the advanced settings for every solution. Select one to move it
up or down, remove it, or open its advanced settings instead of editing the whole list at
once. The setup map also shows only the non-default settings under **Configure solutions**.

![Selecting and ordering managed solutions](./screenshots/solutions-configuration.png)

![Per-solution action menu](./screenshots/solution-actions-menu.png)

#### Advanced solution settings

The advanced settings screen edits the supported per-solution `alm-config.psd1` values
without touching mappings, other checker options, or unrelated custom properties. Each
menu item shows the current value:

- `deployUnmanaged`
- `serviceAccountUpnConfigKey`
- `codeApps` and `codeAppPublishMethod`
- the per-solution `solutionCheck` override, including `enabled`, `geo`,
  `failThreshold`, `ruleSet`, `excludedFiles` and `ruleLevelOverride`

![Advanced solution settings menu](./screenshots/solution-advanced-settings.png)

![Managed or unmanaged package choice](./screenshots/solution-deploy-mode.png)

The service-account key is optional; when no override is configured, deployment uses the
default service account.

![Service-account configuration key choices](./screenshots/solution-service-account-menu.png)

![Service-account configuration key prompt](./screenshots/solution-service-account.png)

Code App paths are validated against the repository. Each project must contain
`package.json`, a package lockfile, and `power.config.json`; invalid paths are rejected
without changing the configured values. Code Apps can also be discovered and edited from
the [component mapping step](component-mappings.md).

![Code App path choices](./screenshots/solution-code-app-paths-menu.png)

![Code App paths prompt](./screenshots/solution-code-app-paths.png)

![Code App publish method choices](./screenshots/solution-code-app-publish-method.png)

The per-solution checker editor marks values that inherit the global configuration. Clear
the whole override to inherit every global value again, or override individual keys.

![Per-solution solution-check override](./screenshots/solution-checker-solution-menu.png)

![Per-solution solution-check menu](./screenshots/solution-check-override.png)

Changes are written when setup applies the repository change; existing mappings and other
checker settings are retained.

### 7. Configure Solution Checker

This optional step edits the global `solutionCheck` defaults used by BUILD. It controls
whether checking runs, the checker geography, failure threshold, rule set, excluded files,
rule-level overrides and how many solutions are checked concurrently. Set values are
inherited by every solution unless that solution overrides them in its advanced settings.
See [Solution Check configuration](../config/alm-config.md#solution-check-pac-solution-check).

The setup map summarises only values that differ from the shipped defaults.

![Configure Solution Checker in the setup map](./screenshots/solution-checker-configuration.png)

Each menu row shows the current effective value and marks a shipped default, so the menu
is self-describing without a separate settings table. The setting applies to the whole
configuration; per-solution values are edited from each solution.

![Global Solution Checker settings](./screenshots/solution-checker-global-menu.png)

![Enabling Solution Checker](./screenshots/solution-checker-enabled-menu.png)

The fail threshold is chosen from the supported severities.

![Solution Checker fail threshold](./screenshots/solution-checker-threshold-menu.png)

Geography and rule set are typed values; leaving one empty restores the shipped default.

![Solution Checker geography](./screenshots/solution-checker-geo-prompt.png)

![Solution Checker rule set](./screenshots/solution-checker-ruleset-prompt.png)

Excluded-file patterns are entered as a comma-separated list. Global and per-solution
patterns are combined by BUILD.

![Solution Checker excluded files menu](./screenshots/solution-checker-excluded-files-menu.png)

![Solution Checker excluded files](./screenshots/solution-checker-excluded-files-prompt.png)

Rule-level overrides accept a PowerShell array, a hashtable, or a JSON file path. Invalid
values are reported and the previous setting is kept.

![Solution Checker rule overrides menu](./screenshots/solution-checker-rule-overrides-menu.png)

![Solution Checker rule overrides](./screenshots/solution-checker-rule-overrides-prompt.png)

`maxParallel` is global only because it limits the whole BUILD run.

![Solution Checker maximum concurrency](./screenshots/solution-checker-max-parallel-prompt.png)

**Reset to shipped defaults** clears every explicit global setting again.

![Solution Checker reset](./screenshots/solution-checker-reset.png)

When you do not review this step, setup keeps its existing behavior: it sets
`solutionCheck.enabled` from whether BUILD validation is enabled for at least one branch.
Once you review the step, the values you save, including `enabled`, are written as shown.
The preview lists the effective checker configuration for the global defaults and every
selected solution.

### 8. Configure organization and Power Platform settings

This optional step manages the `organizationSettings`, `orgDbOrgSettings`,
`powerPlatformSettings` and `postDeploy*` maps. Each configured setting is a selectable
subitem with a settings icon; **Add setting** adds another one directly from the setup
map. Select a setting to edit, remove or move it between deployment phases. The property
picker is searchable and shows catalog metadata. See
[organization and Power Platform settings](configuration-settings.md).

![Organization and Power Platform settings menu](./screenshots/configuration-settings-menu.png)

![Managing a configured setting](./screenshots/configuration-settings-item-menu.png)

![Searchable setting catalog](./screenshots/configuration-settings-catalog.png)

### 9. Configure plug-ins, Code Apps and web resources

The optional **Configure plug-ins, Code Apps and web resources** step maps solution
components to source files. Each configured mapping or Code App is a selectable subitem
with a type icon, and **Add a mapping** and **Add a Code App** add them directly from the
setup map. Use the shared
[guided component mapping guide](component-mappings.md) for the complete menu and prompt
sequence, full-height screenshots, refresh behavior, and generated configuration.

![Component mapping main menu](./screenshots/component-mapping-main-menu.png)

![Component mapping menu](./screenshots/component-mapping-menu.png)

### 10. Configure data

This optional step manages the declarative `data` value that versions configuration
records with the repository. Each data job is a selectable subitem with a data icon;
**Add a data entry** adds another job directly from the setup map. The current jobs are
listed above the menu, tables come from the selected DEV environment, and advanced options
such as FetchXML are edited per entry. **Advanced settings** edits
`dataJobs.maxParallel`, the shared concurrency limit that applies only where `dependsOn`
lets jobs run independently; `1` forces sequential processing. See
[Configure data in guided setup](data-configuration.md).

![Configuration data menu](./screenshots/data-configuration.png)

![Data scheduling settings](./screenshots/data-advanced-settings.png)

![Setting the maximum parallel data jobs](./screenshots/data-advanced-max-parallel.png)

![Adding a data entry](./screenshots/data-entry-add.png)

![Editing a data entry](./screenshots/data-entry-edit.png)

![Data entry action menu](./screenshots/data-entry-menu.png)

![Data entry deletion mode](./screenshots/data-entry-deletion.png)

![Data entry FetchXML](./screenshots/data-entry-fetchxml.png)

![Data entry FetchXML validation error](./screenshots/data-entry-fetchxml-error.png)

![Data entry PowerShell text](./screenshots/data-entry-text.png)

### 11. Configure assets and hooks

This optional step manages the `assets` and `hooks` values. Each configured asset
collection and hook stage is a selectable subitem with a type icon, and **Add assets or
hooks** starts the editor directly from the setup map. Use the repository browser to add
files or hook scripts, reorder scripts within a stage, and remove unsupported stage names.
Setup shows an amber warning and blocks Apply while a configured path is missing, a hook is
not packaged by `assets` or `data`, or a stage name is not recognized.

![Assets and hooks step on the setup map](./screenshots/assets-and-hooks-menu.png)

![Assets and hooks editor with the current configuration](./screenshots/assets-and-hooks-editor.png)

See [configure deployment assets and hooks](assets-and-hooks.md) for the editor sequence,
the shared `[alm]` script option, and the packaging rules.

### 12. Advanced

**Advanced** groups repository-wide settings that most projects keep at their defaults.
Both providers list `pacCliVersion`, `nodeVersion`, `scriptDependencies` and
`nugetDependencies`; each row shows the current application value or the shared default it
inherits. Choose an item to set an exact value, use a floating selector where supported,
or reset it to the shared default. Existing dependency entries are preserved unless you
change them, and invalid versions or dependency shapes are rejected before Apply. See
[configure runtime and dependency versions](runtime-dependencies.md) for the item
walkthrough, consuming jobs and reset behavior.

Both providers also offer four tuning editors and a configuration-ownership report:

- **Version base and branch overrides** edits `buildVersion.default` and
  `buildVersion.branches`.
- **Export concurrency** edits `export.parallel`, `export.maxParallel` and
  `export.maxConcurrentOperations`.
- **Build concurrency and version collision guard** edits `build.parallel`,
  `build.maxParallel` and `build.versionCollisionGuard`.
- **Import timeout** edits `importTimeoutSeconds`.

Each row shows the effective value and marks inherited values as **default**. Clear a
value, or use the reset action, to restore the shared default. Invalid versions, branch
names, types and ranges are rejected before Apply. See
[configure build, export and deployment tuning](build-export-tuning.md) for each setting's
operational impact, validation and reset behavior.

The separate **Configure data** > **Advanced settings** submenu edits
`dataJobs.maxParallel`; see [configuration data](../usage/versioning-configuration-data.md).

The tuning step also edits the legacy top-level `buildValidation.baselineRelease`
fallback. Branches with their own `buildValidation.baselineRelease` ignore it, and apply
no longer resets the root value.

**Configuration ownership** summarizes how setup treats the committed file. Select it to
see every preserved and unsupported key, or review the same table in **Preview changes**;
see [configuration ownership](../config/alm-config.md#configuration-ownership).

![Advanced GitHub settings submenu](./screenshots/github-advanced-settings.png)

![Advanced Azure DevOps settings](./screenshots/azdo-advanced-settings.png)

For GitHub, choose **GitHub OIDC subject format** to use immutable subjects (recommended)
or legacy subjects when at least one credential uses workload identity federation. The
setting is changed during Apply. Review other applications that trust the repository
before changing this repository-wide setting; switching to immutable subjects can stop
workflows that still expect legacy subjects.

![GitHub OIDC subject format choice](./screenshots/github-oidc-identity.png)

### 13. Preview and apply

**Preview changes** shows the generated files, the `alm-config.psd1` diff and the external
operations that Apply will perform. For GitHub these are repository OIDC settings,
environment variables, secrets and approvals, federated credentials, application users
and process owners. For Azure DevOps these are pipelines and permissions, service
connections and federated credentials, variable groups and checks, environments,
application users and process owners. Preview leaves the repository and the target
environments unchanged. Operations already completed during setup are marked **Already
applied**.

![GitHub setup change summary and review menu](./screenshots/github-setup-change-review.png)

![Azure DevOps setup change summary and review menu](./screenshots/azdo-setup-change-review.png)

![Scrollable colored side-by-side setup diff](./screenshots/setup-change-side-by-side-diff.png)

When the menu shows **Apply changes** as ready, select it to publish the files and apply
the listed operations. You do not have to preview first. If Apply fails, setup keeps your
selections so you can correct the problem and retry. Operations that already succeeded are
not rolled back.

![Guided setup menu with Apply changes ready for GitHub](./screenshots/github-apply-changes.png)

![Guided setup menu with Apply changes ready for Azure DevOps](./screenshots/azdo-apply-changes.png)

### 14. Apply a committed config

If `alm-config.psd1` is reviewed and committed on the default branch, regenerate the
caller files without the settings editors.

#### GitHub Actions

```powershell
.\setup-github.ps1 -ApplyConfig
```

This mode selects an existing repository and reads the provider, repository, ref, provider
options and branch mappings from the committed config. It does not create repositories,
configure GitHub environments, secrets, OIDC subjects or approvals, or offer the branch,
environment, solution, BUILD validation, data or Advanced editors. It reads the committed
`data` value and packages its folders. Add `-PreviewOnly` to inspect the diffs without
publishing:

```powershell
.\setup-github.ps1 -ApplyConfig -PreviewOnly
```

> [!IMPORTANT]
> GitHub does not let the built-in Actions token create or update files under
> `.github/workflows/`. The APPLY-CONFIG **workflow** therefore opens a pull request that
> puts the regenerated workflow files in `replace-github-workflows/`. Merge it, replace
> `.github/workflows` with that folder, and commit; BUILD fails until you do. Guided setup
> enables **Allow GitHub Actions to create and approve pull requests** so the workflow can
> open the pull request. Preview runs never change anything. Running `-ApplyConfig -Commit`
> on a workstation uses your own sign-in and opens a pull request the same way. See
> [apply configuration](../config/github-secrets.md#apply-configuration).

#### Azure DevOps

```powershell
.\setup-azdo.ps1 -ApplyConfig
```

This mode selects existing resources and reads the shared repository, ref, provider
options and branch mappings from the committed config. It does not create repositories,
install extensions, provision Azure DevOps resources, or offer the branch, environment,
solution, BUILD validation, data or Advanced editors. It reads the committed `data` value
and packages its folders. Add `-PreviewOnly` to inspect the diffs without publishing:

```powershell
.\setup-azdo.ps1 -ApplyConfig -PreviewOnly
```

Applying publishes through a pull request. The pipeline pushes an `apply-config` branch and
opens a pull request into the default branch as the project's Build Service identity. Guided
setup grants that identity Contribute, Create branch and Contribute to pull requests on the
application repository. `-ApplyConfig` does not change permissions, so a project set up
before this change needs one guided setup run (`setup-azdo.ps1` without `-ApplyConfig`). If
the pull request cannot be created, the pipeline fails after pushing the branch and publishes
the generated files as the `apply-config-files` pipeline artifact.

See
[setup metadata and branch environments](../config/alm-config.md#setup-metadata-and-branch-environments).

## After Setup

### GitHub Actions

1. Review the generated files, then commit them or merge the pull requests setup created.
2. Run EXPORT from the intended development branch with a meaningful commit message.
3. Review the exported `solutions/<unique-name>` files and any data changes.
4. Check the resulting BUILD and its Release. A build before the first export may fail
   because solution source is not present yet.
5. Deploy that exact build to the first non-production target and verify process activation
   and application behavior.
6. Promote the same build through the remaining configured targets.

### Azure DevOps

1. Review the generated files, then commit them or merge the pull requests setup created.
2. Add target values that setup cannot infer: connection references, environment-variable
   values and custom secrets. See
   [variable groups](../config/azdo-environment-variable-group.md).
3. Add the right people to each `<environment> deployment approvers` team; setup creates
   the teams with only you in them.
4. Run [EXPORT](../usage/exporting-changes.md), check
   [BUILD](../usage/building-releases.md), then deploy that build to a non-production
   target.
5. Configure branch policies or PR build validation separately; setup does not create
   them.

Continue with [exporting](../usage/exporting-changes.md),
[building](../usage/building-releases.md), [deploying](../usage/deploying.md), or
[importing](../usage/importing-changes.md).

## Re-Running Setup

Re-running setup can update generated files. Existing `secrets-json` mappings, `AGENTS.md`
and files under `data/` are preserved. Review the resulting diff; other workflow or
pipeline customizations can be overwritten. See
[re-running setup](../usage/updating.md#re-run-setup-carefully). GitHub cannot reveal
existing secret values, so map relocated secrets explicitly.

Re-run Azure DevOps setup to add environments or branches. Setup keeps some files and
settings and replaces others.

> [!CAUTION]
> Do not run two setups against the same repository at once. If setup fails partway,
> inspect resources already created before retrying; changes are not automatically rolled
> back.

## Limitations

### GitHub Actions

- GitHub requires a plan with environments for private repositories. See
  [plan limitations](github-manual-setup.md#github-licence-limitations).
- The GitHub CLI sign-in needs the `workflow` scope while setup writes workflow files.

### Azure DevOps

- The setup account, the Azure DevOps organization and all Dataverse environments must be
  in the same Entra ID tenant.
- Only the commercial `Azure Cloud` is supported; sovereign clouds are not.
- Generated pipelines use Microsoft-hosted `windows-2022` agents. Self-hosted agents
  require manual template changes.
- Entra apps created by setup are named `<project> - <environment> deployment`; you can
  rename them later.

## Component mappings

Use the shared [guided component mapping guide](component-mappings.md) for the complete
menu and prompt sequence, full-height screenshots, refresh behavior, and generated
configuration. The same screens are used by both setup providers.
