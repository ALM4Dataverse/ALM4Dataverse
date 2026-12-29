# Setup Script Parameters

You don't need these for guided setup. Use them to start setup from another tool, target a repository without a
local copy, or regenerate files without prompts. To download the script, see
[Run the setup script](../setup/run-setup-script.md).

[setup-azdo.ps1](../../setup-azdo.ps1), [setup-github.ps1](../../setup-github.ps1) and
[setup-gitlab.ps1](../../setup-gitlab.ps1) accept:

| Parameter | Type | Default | Meaning |
| --- | --- | --- | --- |
| `Console` | Switch | Off | Use the console menu instead of the browser setup. A remote shell without a local browser and unattended `-Commit`/`-PreviewOnly` runs already use the console. In Azure Cloud Shell, setup keeps the browser wizard and prints the port to expose through the **Web preview** menu; development containers forward the setup port and print the address to open. Pass `Console` to use the terminal in either environment. |
| `NoBrowser` | Switch | Off | Start the browser setup host without opening a browser window automatically. Use with `Port` when a launcher, remote session or automation controls the local setup page; setup prints the URL for manual entry. Environments that cannot show the browser page still fall back to the console. |
| `Web` | Switch | Deprecated | Accepted so existing invocations keep working. Setup opens the browser setup by default; use `Console` to force the console menu. |
| `Port` | Integer | `0` (automatic) | Optional fixed loopback port for the browser setup. Zero chooses a free port. Supply one when a launcher or firewall needs a predictable address. |
| `TenantId` | String | Tenant returned by sign-in | Constrain setup's Microsoft sign-in to a tenant GUID or domain. Ignored by GitHub and GitLab `-ApplyConfig`, which do not sign in to Azure. |
| `UseDeviceAuthentication` | Switch | Off | Select device-code sign-in instead of opening a separate sign-in browser when setup needs interactive sign-in. Otherwise setup uses browser sign-in when available and device code on hosts without a usable browser. |
| `ALM4DataverseRef` | String | Embedded release ref | Choose the canonical ALM4Dataverse ref used as the update base during setup. Repository-source scripts resolve the local branch/commit, falling back to `stable`. |
| `ConfiguredSharedRepository` | String | Empty | Supplied by the application launcher with the repository identity and `ALM4DataverseRef`. Selects the existing application repository and keeps the configured shared source fixed. Not used with `Commit`. |
| `TargetRef` | String | Empty | Supplied by the CLI with `ConfiguredSharedRepository` for `setup --upgrade-to` or `--pin-to`. Setup starts from the committed version and writes this one with the regenerated files at Apply. Not used with `ApplyConfig`. |
| `SharedRepository` | String | Empty | Preselect the shared workflow repository for guided setup. GitHub uses `owner/repository`; GitLab uses `group/project` (including nested groups); Azure DevOps uses a repository name in the selected project. The wizard can still change this selection. |
| `SharedRepositoryRef` | String | Repository default | Preselect the branch, tag or commit used by `SharedRepository`. Requires `SharedRepository`; the wizard can still change this selection. |
| `PreferredUsername` | String | Empty | Azure DevOps only: reuse the selected cached Azure account for setup, `ListRepositories`, and `ListSharedRefs`. Full setup carries the identity through later token requests and rejects authentication as a different account. |
| `SwitchAccount` | Switch | Off | GitHub only: with `LauncherMode SignIn`, offer cached GitHub CLI accounts and the option to sign in with another account before returning the selected account. |
| `LauncherMode` | String | `Full` | `Full` runs the normal setup wizard. `SignIn` starts the browser host, connects the GitHub, Azure DevOps or GitLab account and exits. `ListRepositories` reports cached sign-in state and accessible repositories without prompting. Azure DevOps `ListSharedRefs` returns branches and tags for one repository using cached sign-in. `PreferredUsername` keeps Azure DevOps discovery on the selected account. Launcher modes require `LauncherResultPath` and cannot be combined with apply/commit options. |
| `LauncherResultPath` | String | Empty | File that receives the JSON result for `SignIn`, `ListRepositories` or Azure DevOps `ListSharedRefs`. It is separate from the browser setup handshake and contains no access tokens. |
| `SharedRepositoryOnly` | Switch | Off | Run guided setup for one shared repository copy only, without an application repository. Skip the new/existing mode menu and offer **Update a shared repository only** behavior directly. Cannot be combined with application repository targets, launcher modes, apply options, dashboard or `NewRepository`. On Azure DevOps, `OrganizationName` and `ProjectName` may be supplied to preselect the project, while `RepositoryName` must be empty. See [Update a shared repository only](../usage/shared-repository.md#update-a-shared-repository-only). |
| `CreateSharedRepositoryOnly` | Switch | Off | Run guided setup to create and seed one shared repository copy only, without an application repository. Skip the new/existing mode menu and offer **Create a shared repository only** behavior directly. Cannot be combined with application repository targets, launcher modes, apply options, dashboard, `NewRepository` or `SharedRepositoryOnly`. On Azure DevOps, `OrganizationName` and `ProjectName` may be supplied to preselect the target project, while `RepositoryName` must be empty. See [Create a shared repository only](../usage/shared-repository.md#create-a-shared-repository-only). |
| `ApplyConfig` | Switch | Off | Select an existing repository and review then regenerate/publish workflow or pipeline files from its committed `alm-config.psd1`; skips settings editors and platform-resource provisioning. Branch, environment, solution, BUILD validation and OIDC changes are made only by editing and committing `alm-config.psd1`. Its external-resource plan is empty. Requires `provider`, `repository`, `ref`, and a non-empty `branches` map. |
| `PreviewOnly` | Switch | Off | With `ApplyConfig`, show the generated changes without publishing or modifying files. GitHub and Azure DevOps let you select individual changed files to preview; GitLab lists the changed files. Requires `ApplyConfig`. Supplying the headless parameters below makes the run unattended; the APPLY-CONFIG workflow's preview option uses this. |
| `Commit` | Switch | Off | With `ApplyConfig`, skip every prompt and publish the regenerated files for all configured branches: GitHub and Azure DevOps open a pull request and GitLab opens a merge request. Used by the APPLY-CONFIG workflow; it requires the headless parameters below. |
| `RepositoryFullName` | String | Empty | GitHub or GitLab: owner/name or group/project path of the application repository. Supplying it without an apply/commit mode targets that existing repository in guided setup and clones it into a temporary working tree. For unattended `-Commit` and `-PreviewOnly` runs it is resolved from the running workflow's repository by the APPLY-CONFIG action. |
| `Dashboard` | Switch | Off | **PREVIEW:** Authenticate, select an existing application repository, and open the project dashboard. The browser dashboard is used by default; add `Console` for the terminal view. See [Project dashboard](../setup/project-dashboard.md) for its branch lanes, deployment approvals, release-coverage matrix and settings actions. |
| `DashboardDemo` | Switch | Off | **PREVIEW:** Open a disconnected browser dashboard example without platform authentication or repository access. The example contains realistic `main`, `develop` and `hotfix` branches, active jobs, deployment failures and an approval state. Use it to review the dashboard layout. |
| `AllowRemoteConnections` | Switch | Off | Direct remote HTTP browser access is disabled because it exposes the setup token without encryption. Set this switch only if you need to see the explicit unsupported-access error; use Azure Cloud Shell Web preview or VS Code port forwarding instead. |
| `RemoteAddress` | String | Automatic | Retained for compatibility, but direct remote browser access is disabled and this address is not advertised. |
| `AccessToken` | String | Empty | Azure DevOps or GitLab: bearer token for unattended `-Commit` and `-PreviewOnly` runs; the APPLY-CONFIG pipeline supplies `System.AccessToken` or the GitLab job token. |
| `GitLabUrl` | String | `https://gitlab.com` | GitLab only: base URL of the GitLab instance. Also read from `ALM_GITLAB_URL`, `GITLAB_URL` or `CI_SERVER_URL`. |
| `OrganizationName` | String | Empty | Azure DevOps only: organization for the target project. Supply it with `ProjectName` and `RepositoryName` to target an existing repository in guided setup (no local checkout is required); unattended apply runs derive it from `System.CollectionUri`. |
| `ProjectName` | String | Empty | Azure DevOps only: project for the target repository. Supply it with the other target parameters to target an existing repository in guided setup; unattended apply runs receive `System.TeamProject`. |
| `RepositoryName` | String | Empty | Azure DevOps only: application repository. Supply it with the other target parameters to target an existing repository in guided setup; unattended apply runs receive `Build.Repository.Name`. |

Launchers can start setup and attach to the wizard without copying its tokenized URL. See
[Launcher integration](../../.github/contributing/launcher-integration.md) for the handshake, the fixed `Port`
option and the embedded-wizard messages.

Download a released script to review it and pass parameters. For example, after reviewing the downloaded GitHub setup script:

```powershell
.\setup-github.ps1 -TenantId '00000000-0000-0000-0000-000000000001' -ALM4DataverseRef 'stable'
```

Target an existing remote repository without a local checkout:

```powershell
.\setup-github.ps1 -RepositoryFullName 'contoso/app' -NoBrowser
.\setup-azdo.ps1 -OrganizationName 'contoso' -ProjectName 'Platform' -RepositoryName 'App' -NoBrowser
.\setup-gitlab.ps1 -RepositoryFullName 'contoso/app' -NoBrowser
```

Setup still clones the repository into a temporary working tree for review and
publication; the launcher only supplies a working folder for the setup script, its log
and the handshake. Launcher modes return machine-readable results:

```powershell
.\setup-github.ps1 -LauncherMode ListRepositories -LauncherResultPath './repos.json' -NoBrowser
.\setup-github.ps1 -LauncherMode SignIn -LauncherResultPath './signin.json' -NoBrowser
```

To regenerate files from configuration that has already been committed to the
application repository, run `.\setup-github.ps1 -ApplyConfig`,
`.\setup-azdo.ps1 -ApplyConfig` or `.\setup-gitlab.ps1 -ApplyConfig`. The scripts require
an existing repository and do not create platform resources in this mode. Branches, environments, solutions,
BUILD validation and OIDC settings are not editable in this mode: change them in
`alm-config.psd1`, commit it, then run the command again.

Add `-PreviewOnly` to either command to show the generated change summary and select
individual file diffs without publishing; the selected file is written without paging.
It is available only with `-ApplyConfig`.
Normal guided setup also lists deferred platform, Entra ID, and Dataverse operations
separately from repository-file changes. This is an intent plan, not a live resource
diff; it excludes prerequisites already applied during setup and never prints secret
values. `-ApplyConfig` remains repository-file-only.
The downloadable release scripts embed their helpers and dependency versions. Raw
repository-source scripts require the adjacent shared helper and defaults files;
downloading just the raw script is not equivalent to downloading a Release asset.
Normal setup provisions selected cloud resources; `-ApplyConfig` publishes repository
files only and is not a dry run unless `-PreviewOnly` is specified.
