# Your Shared Repository

The shared repository holds the automation that every application uses. On GitHub you can use the public
ALM4Dataverse repository and skip this page. Read it if you use Azure DevOps or GitLab, or if your organization keeps
its own GitHub copy.

Updating the shared repository doesn't update an application that uses a fixed version. After you change the
copy, [update each application](updating.md#update-an-application).

| I want to… | Go to |
| --- | --- |
| Decide where the shared code should live | [Shared repository locations](#shared-repository-locations) |
| Make a copy | [Create a shared repository](#create-a-shared-repository) |
| Update a copy we haven't changed | [Keep a shared copy up to date](#keep-a-shared-copy-up-to-date) |
| Update a copy we have changed, or review every update | [Track upstream releases](#track-upstream-releases) |

## Shared repository locations

| Shared source | Who changes the shared copy | How updates reach it |
| --- | --- | --- |
| Public ALM4Dataverse GitHub repository used directly | ALM4Dataverse maintainers; the consuming application cannot change it | GitHub Releases and the version each application selects. There is no upstream tracking pull request in an application repository. |
| GitHub fork or private copy owned by your organization | Your organization | Fast-forward from upstream when the fork has no custom changes; otherwise merge upstream updates through the [upstream release tracking](#track-upstream-releases) pull request or manually. A private fork must allow application repositories to use its actions. |
| Azure Repos shared repository in the application's project | Your organization | Setup imports a copy. Fast-forward it from upstream when it has no custom changes; otherwise update it with the [upstream release tracking](#track-upstream-releases) pipeline or manually. Keep the pipeline alias `ALM4Dataverse`. |

A fork of another fork can track that intermediate fork by setting
`UPSTREAM_REPOSITORY` as described in [Track Upstream Releases](#track-upstream-releases).

## Create A Shared Repository

To create a shared repository copy without an application repository, use one of these:

- **Guided setup:** run `setup-github.ps1`, `setup-azdo.ps1` or `setup-gitlab.ps1` and choose **Create a
  shared repository only**, or pass `-CreateSharedRepositoryOnly`. Setup shows what it will create
  and creates and seeds the repository only after you confirm. On GitHub, choose a public
  fork or a private repository and configure the Actions access policy. On Azure DevOps,
  choose an existing project or create one, then name the shared repository. See
  [Create a shared repository only](#create-a-shared-repository-only).
- **CLI:** use `alm4d shared create --github <owner>/<repository> --visibility <private|public>`
  for GitHub,
  `alm4d shared create --azdo <organization>/<project>/<repository>` for Azure Repos, or
  `alm4d shared create --gitlab <group>/<project>` for GitLab.
  Pass `--upstream-github` (or set `UPSTREAM_REPOSITORY`) and `--upstream-ref` (or
  `latest` for the latest stable published release) when the upstream is not
  `ALM4Dataverse/ALM4Dataverse` at `stable`. See
  [shared source commands](../cli/shared.md#create-a-shared-repository).

A newly created shared repository is not yet used by any application repository. In each
consuming repository, run setup and choose **Configure an existing repository** (or
**Set up a new application repository** for a new one). Select the new shared repository
and the branch or version to follow when setup asks for the shared workflow repository,
then preview and apply. Setup saves the choice in `alm-config.psd1` and regenerates the
workflow and pipeline files. Repositories that follow a floating branch, such as `main`
or `stable`, later use `APPLY-CONFIG`, or setup and apply, when the template version
changes; repositories pinned to a fixed version ref must run setup, move the ref
forwards to the new version, and apply the changes. The guided setup completion screen
repeats this guidance.

### Create a shared repository only

To create a shared repository copy without an application repository, run either setup
script and choose **Create a shared repository only** at the first prompt, or pass
`-CreateSharedRepositoryOnly` to skip the prompt:

```powershell
.\setup-github.ps1 -CreateSharedRepositoryOnly
.\setup-azdo.ps1 -CreateSharedRepositoryOnly
.\setup-gitlab.ps1 -CreateSharedRepositoryOnly
```

Setup shows a Preview and creates and seeds the repository only after you confirm
**Apply**. On GitHub, choose the repository owner and name and whether to create a
public fork or a private repository. Setup creates the repository during Apply, seeds
or aligns the shared branch from the selected upstream repository release, and configures
its Actions access policy. On Azure DevOps, sign in, choose an existing project or create
a new one, and name the shared repository; Apply creates the repository and seeds its
`main` branch from the selected upstream release. Creating a new Azure DevOps project is
a separate, confirmed write during that selection step; the shared repository is created
only after you confirm **Apply**. On GitLab, setup names the private project it will create and
the upstream version it will copy, and creates nothing unless you confirm.

In the shared repository step, confirm or change the detected upstream GitHub repository
and choose a published release to seed from; every release, including prereleases, is
listed with the latest stable release first and selected by default. Pass
`-UpstreamRepository` and `-UpstreamRef` to skip those prompts. For a private upstream,
use the offered GitHub sign-in: choose an existing stored GitHub login or sign in with
a different account. That login is used only for upstream access and does not change the
GitHub login used for the rest of setup. This flow does not open, clone or change an
application repository, does not edit
`alm-config.psd1`, and does not regenerate generated workflow or pipeline files.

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

The `alm4d shared create` command performs the same creation and seeding from the
command line. See [Create a shared repository](#create-a-shared-repository)
and [shared source commands](../cli/shared.md#create-a-shared-repository).

## Keep A Shared Copy Up To Date

If your organization has a fork or copy that contains **no custom changes**, fast-forward
it from the upstream repository. This is the simplest way to keep an unmodified copy
current. Enable [upstream release tracking](#track-upstream-releases) only when your
organization needs pull-request review for every update, or when the copy contains its
own changes that must be preserved and merged.

```mermaid
flowchart TD
    Q["Need to update your shared copy"] --> C{"Has local custom changes, or<br/>does policy require a pull request?"}
    C -->|"No"| FF["Fast-forward from upstream<br/>Recommended: setup, Sync fork, or git merge --ff-only"]
    C -->|"Yes"| PR["Merge upstream changes through a pull request<br/>Use upstream release tracking"]
```

Fast-forwarding moves the branch forward to the upstream commit without creating a merge
commit. Git refuses a fast-forward if the copy has commits that upstream does not
contain, so it cannot discard custom work.

### Recommended: Fast-forward Through Setup Or CLI

Run setup from the upstream version you want and select an application repository that uses
your copy, or choose **Update a shared repository only** (`-SharedRepositoryOnly`). Setup
compares the copy with that version and offers an [update strategy](#choose-an-update-strategy).
Preview shows the planned change, and setup makes it only during **Apply**.

From the command line, `alm4d shared update --strategy fast-forward`, or its default
strategy, fast-forwards the shared repository configured for an application target from
upstream. It resolves the configured shared branch and upstream target from
`--upstream-github`, `UPSTREAM_REPOSITORY`, or the shared branch's committed
`.github/upstream-release.json` tracking file. Use `--upstream-ref latest` to select the
latest stable published release, or list versions with `alm4d shared upstream releases`.
For a private upstream, set `UPSTREAM_READ_TOKEN`. The command plans the update and uses
a non-force push with remote verification. A diverged branch returns the non-retryable
`shared_update_diverged` error with guidance; use a pull request or the setup wizard's
Rebase or Reset strategy in that case. See
[shared source commands](../cli/shared.md#update-a-shared-repository).

The shared repository changes do not edit any application repository. Each consuming
application still needs follow-up according to how it pins the shared repository:

- A repository that follows a floating branch, such as `main` or `stable`, runs its
  `APPLY-CONFIG` pipeline or workflow, or re-runs setup and applies the changes, to
  regenerate generated workflow and pipeline files for the new template version.
- A repository pinned to a fixed version ref runs setup, moves the ref forwards to the new
  version, and applies the changes.

This does not move an application's pinned version.

Use the manual routes below when no application repository uses the copy yet and you
prefer not to run setup, when you cannot run setup, when branch protection blocks direct
pushes, or when the copy needs Rebase or Reset instead of fast-forward. Use
[upstream release tracking](#track-upstream-releases) when local changes must be merged
through a reviewed pull request.

### Choose An Update Strategy

Setup needs no strategy when the shared repository is new, is empty, or already matches or is
ahead of the selected version.

| Strategy | What it does | When to choose it |
| --- | --- | --- |
| **Fast-forward** | Moves the shared branch forward to the selected version without creating a merge commit. | The shared repository has no local changes to preserve. |
| **Rebase** | Replays local shared-repository commits on top of the selected version. | You have local changes and want linear history. A rebase can conflict. |
| **Reset** | Forces the shared branch to match the selected version. | You deliberately want to discard local shared-repository history. |

A failed rebase stops before leaving a half-finished rebase behind. Reset can discard
commits and is not a backup.

When you choose **Rebase** or **Reset**, setup asks before Preview whether to create a backup
branch. The answer defaults to **No**. A backup preserves only the shared repository's Git
history. It does not back up secrets, identities, variable groups, service connections or
Dataverse environments.

If Apply updates the shared repository or creates its backup branch and then fails before
finishing, setup keeps those completed facts when you return to the menu: the history and
backup rows stay **Already applied**, and retrying does not create a second backup. Select a
different shared repository or target version to clear the recorded result and assess the
new choice.

When setup runs from a packaged installer without local `copy-to-your-repo` templates and
the selected shared repository has a pending history update, Preview generates file diffs
from the shared repository's templates at selection time while listing the planned history
update. Apply updates the shared repository and regenerates files from the updated
templates, so the published file changes can include template updates beyond those shown
in the Preview diff. Review the planned history update together with the file changes.

### Update From An Older Fork Or A Private Upstream

When you run **Create a shared repository only** or **Update a shared repository only**
from an older fork or copy of the shared repository, you can choose a newer upstream
release instead of being limited to the version of the setup script you are running. The
same choices work in GitHub, Azure DevOps and GitLab setup.

Inside the shared repository step, setup shows the upstream repository with the detected
value filled in and asks you to confirm or change it. Setup detects the upstream from the
committed `.github/upstream-release.json` tracking file, the `UPSTREAM_REPOSITORY`
repository or pipeline variable when available, and a local checkout of the fork. If none
is found, it uses the upstream the setup script was built from. You can enter an
`owner/repository` name or a github.com URL.

Setup then reads the upstream's published GitHub releases:

- **Update only:** It finds the release the shared copy already contains from
  `.github/upstream-release.json`, upstream tags in its history, or finally the running
  setup version. It lists every newer release, including prereleases, with **Version**
  and **Type** columns. The latest stable release is first and is selected by default.
- **Create only:** It lists every published release, including prereleases, and defaults
  to the latest stable release as the seed version.

You can skip the prompts with `-UpstreamRepository` and `-UpstreamRef`; for example
`.\setup-github.ps1 -SharedRepositoryOnly -UpstreamRepository contoso/shared-upstream -UpstreamRef v1.37.0`.
`-UpstreamRef` can name any branch, tag or commit; a full 40-character commit SHA works
even when the upstream server does not advertise it as a ref. Setup compares annotated
release tags by the commit they point to, so a shared copy at the same commit is reported
as up to date. `-UpstreamRepository` accepts an `owner/repository` name, the same name
with a `.git` suffix, or a github.com URL. The completion and preview screens show the
selected upstream repository, current release and target version.

If the upstream is private, setup first tries the current GitHub login or
`UPSTREAM_READ_TOKEN`. If it still cannot read the releases, it follows the same GitHub
sign-in pattern used elsewhere in setup: choose an existing stored GitHub login or sign
in with a different GitHub account. That login is used only for the upstream repository,
so signing in with a different account does not change the GitHub login used for the
rest of setup. The isolated sign-in session is removed immediately after setup reads its
token, and the token is never written to a remote URL or repository file. For unattended
runs, set `UPSTREAM_READ_TOKEN` before running setup.

![Choosing the upstream repository](../setup/screenshots/shared-upstream-repository-prompt.png)

![Choosing an upstream release newer than the current release](../setup/screenshots/shared-upstream-release-picker.png)

![Choosing how to authenticate to a private upstream](../setup/screenshots/shared-upstream-authentication.png)

### Fast-forward A GitHub Fork Manually

On the fork's GitHub page, choose **Sync fork**, then **Update branch**. This
fast-forwards the branch when it has no commits of its own. Do not use it if the fork
contains custom commits that you need to keep.

From a local clone, fetch upstream and require a fast-forward merge. In the example,
replace `contoso` with your organization and `alm4dataverse-shared` with your fork name:

```powershell
git clone https://github.com/contoso/alm4dataverse-shared.git
Set-Location alm4dataverse-shared
git remote add upstream https://github.com/ALM4Dataverse/ALM4Dataverse.git
git fetch upstream
git switch main
git merge --ff-only upstream/main
git push origin main
```

To copy only a tested release instead of the latest upstream development branch, fetch
the release tag and fast-forward to it:

```powershell
git fetch upstream --tags
git merge --ff-only v1.2.3
git push origin main
```

Syncing a branch does not copy new tags to a fork. If applications pin release tags, also
copy the chosen upstream tag to the fork, or pin the full commit ID now contained in the
synced branch:

```powershell
git fetch upstream refs/tags/v1.2.3:refs/tags/v1.2.3
git push origin refs/tags/v1.2.3:refs/tags/v1.2.3
```

### Fast-forward An Azure Repos Shared Copy Manually

From a local clone of the Azure Repos shared repository, use the same fast-forward-only
pattern. In the example, replace `contoso`, `Platform`, and `ALM4Dataverse` with your
organization, project, and shared repository name:

```powershell
git clone https://dev.azure.com/contoso/Platform/_git/ALM4Dataverse
Set-Location ALM4Dataverse
git remote add upstream https://github.com/ALM4Dataverse/ALM4Dataverse.git
git fetch upstream
git switch main
git merge --ff-only upstream/main
git push origin main
```

To align with a tested release rather than the latest upstream development branch:

```powershell
git fetch upstream --tags
git merge --ff-only v1.2.3
git push origin main
```

If branch protection blocks the direct push, or the copy contains local changes, use the
[upstream release tracking](#track-upstream-releases) pull-request flow instead.
Fast-forwarding the shared copy changes the branch, not any application's pinned version.

### Update a shared repository only

To roll a shared repository copy forward to a newer ALM4Dataverse version without
changing any application repository, run either setup script and choose **Update a shared
repository only** at the first prompt, or pass `-SharedRepositoryOnly` to skip the prompt:

```powershell
.\setup-github.ps1 -SharedRepositoryOnly
.\setup-azdo.ps1 -SharedRepositoryOnly
.\setup-gitlab.ps1 -SharedRepositoryOnly
```

Setup signs in to GitHub, Azure DevOps or GitLab, selects an existing shared repository copy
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

When the update finishes, the completion screen explains what consuming repositories must
do:

- A repository that follows a floating branch, such as `main` or `stable`, runs
  `APPLY-CONFIG` or re-runs setup and applies the changes to regenerate its workflows and
  pipelines.
- A repository pinned to a fixed version ref runs setup, moves the ref forwards to the new
  version, and applies the changes.

See [Shared Repository Updates](updating.md) and
[Keep a shared copy up to date](#keep-a-shared-copy-up-to-date) for
details.

## Track Upstream Releases

You need upstream release tracking only when you maintain a copy of the shared automation:
On GitLab, use `alm4d shared update --gitlab <group>/<project>` or seed a GitLab shared
project from the upstream GitHub repository with `setup-gitlab.ps1 -CreateSharedRepositoryOnly`;
generated application jobs clone the shared GitLab project into `alm`. Fast-forward update
strategies apply to GitHub forks and Azure Repos copies; GitLab shared copies can be
seeded and then updated with GitLab token access.

The upstream release tracking automation runs on a GitHub fork or private copy, or an Azure Repos shared repository. An application using
the public ALM4Dataverse GitHub repository directly receives upstream releases according
to the version it selects and has no copy to track.

**Use fast-forwarding instead when the copy has no custom changes and your organization
does not require a pull request or review for updates.** See
[Keep A Shared Copy Up To Date](#keep-a-shared-copy-up-to-date). Enable the tracking
automation described below when the copy contains organization-specific changes, or when
branch policy requires every upstream update to arrive and be reviewed as a pull request.

Every shared repository that setup creates contains automation that opens a pull request
merging each new upstream release into it. Review updates through that pull request
instead of fetching them by hand. Tracking is off until you enable it.

Merging a tracking pull request updates the shared copy's branch. It does not edit
application repositories or change the branch, tag, or commit that any application uses.
Applications following the updated branch adopt the release on their next run; pinned
applications are unaffected until they update their version. The pull request also does
not create or move tags in your copy. If applications in your copy pin tags, ensure each
release tag exists there before changing an application to it.

| Shared repository on | Automation | Enable it by |
| --- | --- | --- |
| GitHub | [Track Upstream Release workflow](../../.github/workflows/track-upstream-release.yml) | Setting the repository variable `UPSTREAM_TRACKING_ENABLED` to `true`; see [GitHub](#github-shared-repository). |
| Azure Repos | [Track Upstream Release pipeline](../../pipelines/maintenance/track-upstream-release.yml) | Creating a pipeline from that file; see [Azure DevOps](#azure-devops-shared-repository). |

Both run daily at **03:30 UTC** and on demand. The upstream defaults to
`ALM4Dataverse/ALM4Dataverse`; set `UPSTREAM_REPOSITORY` when your shared repository was
created from another fork, such as your organization's. The upstream can be public or
private.

What a run does:

1. Lists the upstream's GitHub releases and picks the newest. Drafts are ignored;
   prereleases count only when you enable them.
2. Works out which release your shared repository already contains, from
   `.github/upstream-release.json` or from upstream release tags in its history.
3. Merges the new release into a branch named after it, `update/upstream-release/<tag>`,
   and opens a pull request. Its description lists the release notes and the files where
   your repository differs from the release, with a GitHub Copilot prompt for the
   [fork difference audit](../../AGENTS.md#fork-difference-audit).
4. When the merge conflicts, still opens the pull request, as a draft, with the conflict
   markers committed and the conflicted files listed. Resolve them with your platform's
   conflict tools or a local checkout, then mark the pull request ready. The description
   includes a GitHub Copilot prompt that resolves them on a local checkout.

Each release gets its own pull request, and the automation never changes a pull request
after opening it. When a newer release is proposed, each older update pull request is:

- **Closed, and its branch deleted,** when nobody has worked on it.
- **Left open, with a comment linking the new pull request,** when anyone has pushed to
  its branch (including amended or force-pushed commits), edited its title or description,
  commented on it or reviewed it (on Azure DevOps, voted on it), even while the run that
  replaces it is in progress. Work done by the Copilot coding agent counts too. Merge it
  first, or close it when you no longer need it.

A scheduled run never proposes an older release than an open pull request does, for
example the newest stable release after you requested a prerelease. Closing a pull
request without merging declines that release; the next newer release opens a new one. If
you retarget an update pull request to another branch, the run stops rather than reusing
its branch; merge, close or retarget it back first.

> [!NOTE]
> When your repository has neither, for example because earlier updates were
> squash-merged, the first run fails and lists what it checked and the recent upstream
> releases. Run it once manually with `current-tag` (Azure Pipelines: `currentTag`) set to
> the release your repository contains. Merging the resulting pull request records the
> release in `.github/upstream-release.json`, so later runs need no input. If that release
> is already the newest, the pull request only adds that file.

Run it manually to override the defaults:

| Run input (GitHub / Azure Pipelines) | Effect |
| --- | --- |
| `target-tag` / `targetTag` | Merge this release instead of the newest one, including a prerelease or a declined release. |
| `current-tag` / `currentTag` | Release your repository already contains; only needed when the run cannot detect it. An open pull request for the same release built from another release is replaced, unless people worked on it. |
| `include-prereleases` / `includePrereleases` | `true` or `false` overrides the repository or pipeline setting for this run. |
| `dry-run` / `dryRun` | Report what would happen without pushing or changing pull requests. |

> [!IMPORTANT]
> Merging the pull request updates the shared code on the branch it targets. Each
> application starts using that code according to the version it selects. Review and test
> the result as described in [Update An Application](updating.md#update-an-application) before
> relying on it.

### GitHub Shared Repository

Set the repository variable `UPSTREAM_TRACKING_ENABLED` to `true`. GitHub disables
scheduled workflows in a new fork until you enable Actions in its **Actions** tab. The
workflow does nothing in the upstream repository itself. The pull request targets
`UPSTREAM_BASE_BRANCH`, which defaults to the repository's default branch.

| Setting | Kind | Purpose |
| --- | --- | --- |
| `UPSTREAM_REPOSITORY` | Variable | Upstream `owner/name`. Default `ALM4Dataverse/ALM4Dataverse`. |
| `UPSTREAM_BASE_BRANCH` | Variable | Branch the pull request targets. Default: the repository's default branch. |
| `UPSTREAM_INCLUDE_PRERELEASES` | Variable | `true` to consider prereleases on scheduled runs. |
| `UPSTREAM_TRACKING_APP_CLIENT_ID`, `UPSTREAM_TRACKING_APP_PRIVATE_KEY` | Variable, secret | Recommended. A GitHub App installed on the repository with read and write access to contents, issues, pull requests and workflows. |
| `UPSTREAM_TRACKING_TOKEN` | Secret | Alternative to the App: a fine-grained personal access token with the same permissions. |
| `UPSTREAM_REPOSITORY_PRIVATE` | Variable | `true` when the upstream is private and the App is also installed on it with contents read access. |
| `UPSTREAM_READ_TOKEN` | Secret | Alternative for a private upstream: a token with contents read access to it. |

Without an App or `UPSTREAM_TRACKING_TOKEN`, the workflow uses the built-in
`GITHUB_TOKEN`. That needs **Settings > Actions > General > Allow GitHub Actions to create
and approve pull requests**. It cannot push upstream changes to `.github/workflows`, so
such releases fail with setup guidance, and its pull requests do not start other
workflows.

### Azure DevOps Shared Repository

Create a pipeline from `pipelines/maintenance/track-upstream-release.yml` in the shared
repository. Its schedule runs on `main`; change the `branches` filter if your default
branch differs. The pull request targets `UPSTREAM_BASE_BRANCH`, which defaults to `main`.

Grant the project's build service identity (*`<Project>` Build Service (`<Organization>`)*)
these permissions on the shared repository: **Contribute**, **Create branch**,
**Contribute to pull requests** and **Force push**. Force push lets it delete the branch of
a pull request it replaces, and replace a branch left by a failed run. The pull request is
created by that identity, so your branch policies apply to it as usual.

| Pipeline variable | Purpose |
| --- | --- |
| `UPSTREAM_REPOSITORY` | Upstream `owner/name`. Default `ALM4Dataverse/ALM4Dataverse`. |
| `UPSTREAM_BASE_BRANCH` | Branch the pull request targets. Default `main`. |
| `UPSTREAM_INCLUDE_PRERELEASES` | `true` to consider prereleases on scheduled runs. |
| `UPSTREAM_READ_TOKEN` (secret) | Required for a private upstream: a GitHub token with contents read access to it. A public upstream is read anonymously. |

Azure DevOps limits a pull-request description to 4,000 characters, so the file list and
conflicts are posted as an *Upstream release details* comment.
