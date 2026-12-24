# Updating And Customizing ALM4Dataverse

Treat shared automation as a versioned dependency. Test updates with representative
solutions, data hooks, and authentication before rolling them out across applications.

Start with [what's pinned now](#find-the-shared-repository-and-version). Then decide what the next run needs:

1. **Refresh the shared copy?** If you maintain a fork or Azure Repos copy, [bring the required version into it](#keep-a-shared-copy-up-to-date). A pinned application hasn't moved yet.
2. **Move this application?** [Change its reference](#update-an-application) and check the [upgrade notes](upgrade-notes.md) for each version crossed.
3. **Regenerate files?** Review the generated workflow or pipeline diff. A stale template version can stop a run even when the application source hasn't changed.
4. **Rebuild?** A new pin doesn't rewrite an old package. If a required runtime helper is absent, build and qualify a new release rather than replacing files in the approved package.

Pilot on one application, verify the selected version in a run, then [roll the change out across repositories](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/scaling-across-repositories/).

Two choices control how your applications receive shared updates:

- **Where the shared automation lives** determines who can change it and how an update
  reaches that copy. It can be the public ALM4Dataverse GitHub repository, a GitHub fork
  or private copy your organization controls, or an Azure Repos shared repository in your
  project.
- **Which version each application uses** determines when that application starts using
  an update. Most applications should pin a released version tag or commit ID. A branch
  or moving tag follows new commits automatically.

Git calls a branch, tag, or commit a *reference*, often shortened to *ref*. The
`alm-config.psd1` setting that selects the shared version is named `ref`, and generated
workflow and pipeline files also use the word. This guide usually says “branch, tag, or
commit” instead. See [Versioning And Pinning](../concepts/versioning-and-pinning.md) for
the full model of shared versions, compatibility profiles, and template versions.

Most readers need one of these paths:

| I want to… | Start with |
| --- | --- |
| Update a pinned application safely | [Pinned to a tag or commit](#pinned-to-a-tag-or-commit) |
| Keep an unmodified fork or Azure copy current | [Keep a shared copy up to date](#keep-a-shared-copy-up-to-date) |
| Maintain a customised fork or require pull-request review | [Track upstream releases](#track-upstream-releases) |
| Know whether my application updates automatically | [What happens when shared code changes](#what-happens-when-shared-code-changes) |
| Regenerate workflows or pipelines after a config change | [Regenerate workflows and pipelines](#regenerate-workflows-and-pipelines-with-apply-config) |

## Understand What Is Pinned

Changing the shared version changes code that runs with deployment access. See [release supply-chain security](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/release-supply-chain/) and [who should own shared automation](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/moving-to-pro-code/).

### Find the shared repository and version

For an application created or updated by setup, `alm-config.psd1` records the shared
source:

- `repository` is the shared repository. On GitHub it is `owner/repository`; on Azure
  DevOps it is the shared repository name.
- `ref` selects the shared branch, tag, or commit. On GitHub, a tag or commit ID is the
  value after `@` in generated `uses:` lines such as
  `contoso/ALM4Dataverse/.github/actions/build@v1.2.3`. On Azure DevOps, generated
  pipelines declare the shared repository resource with the alias `ALM4Dataverse` and
  write the selected version as `refs/heads/<branch>`, `refs/tags/<tag>`, or a full
  40-character commit ID.

A bare name in the Azure DevOps setting is treated as a branch. For example, `v1.2.3`
becomes `refs/heads/v1.2.3`. To use a tag on Azure DevOps, write
`refs/tags/v1.2.3`.

Do not edit generated workflow or pipeline files to change the shared version. Change
`alm-config.psd1`, commit it, and regenerate the files with setup as described in
[Update An Application](#update-an-application). An application configured by hand
before setup generated these files may need every shared `uses:` line or repository
resource updated consistently.

### Pinned and moving choices

Pinned choices come first because they make upgrades deliberate. Choose a moving branch
or tag only when you intend future runs to adopt new shared code without an application
change.

| Shared version | What future runs use | What is needed to adopt a new release |
| --- | --- | --- |
| **Version tag**, for example `v1.2.3` | The commit the tag points to. New shared commits and tags do not affect the application. | Change `ref` to the new tag and regenerate. Tags can technically be moved; protect release tags and do not move published ones. |
| **Full commit ID** | Exactly that commit. New shared commits, tags, and branches do not affect the application. This is the strongest pin. | Change `ref` to the new full commit ID and regenerate. The commit must exist in the selected shared repository. |
| **Branch**, for example `main` | The latest commit on that branch each time a workflow or pipeline starts. | Nothing in the application is required to select new shared code. Merge or push the shared update, or update the branch to the desired commit. |
| **Moving `stable` tag** | The release that `stable` currently points to. Upstream publication moves `stable` to each new stable release. | Nothing in the application is required. A new release starts affecting the application as soon as `stable` moves. |

Other things affect a run but are not selected by the shared version:

| Item | When it is selected | Effect of an update |
| --- | --- | --- |
| Application configuration, solution source, and assets | The application source commit selected for BUILD | Included in that new build's package. |
| Deployment scripts, shared defaults, and dependency lock | Copied or generated during BUILD | Remain inside existing artifacts after shared code changes. |
| Target credentials, connections, and values | At deployment time | Can change the effect of deploying an unchanged package. |
| Hosted runner and external services | At run time | Not frozen by the build artifact. |

> [!TIP]
> Pin a tested release tag or full commit ID when you need controlled upgrades and
> reproducible builds. `main`, `stable`, and the latest setup download can change without
> an application commit. Record the tested shared repository and version for each
> application instead of assuming all applications update together.

### What happens when shared code changes

Changing files in the shared repository does not edit consuming application
repositories. The result depends on both where the application gets shared code and
which version it selects:

```mermaid
flowchart TD
    R["Upstream release published"] --> S{"How the application gets shared code"}
    S -->|"Public GitHub repository used directly"| V{"What version does the application select?"}
    S -->|"Your fork or Azure Repos copy is updated"| V
    V -->|"Pinned tag or commit"| P["Application stays on old version<br/>until you update it and regenerate"]
    V -->|"Branch or moving stable tag"| F["Next run uses new shared code automatically"]
    P -->|"Update version and regenerate files"| U["Next run uses new version"]
    F --> G["Regenerate first if the release<br/>changes generated-file requirements"]
```

- **Applications pinned to a tag or commit are unaffected.** Merging an upstream update
  into your fork or updating the shared repository's main branch does not move an
  application that points to `v1.2.3` or a fixed commit ID. The application must change
  its selected version and regenerate its files before future runs use the update.
- **Applications following a branch or `stable` use the new shared code on their next
  run automatically.** No application commit is needed just to select the newer shared
  commit. However, the existing generated workflow or pipeline files may not be
  compatible with it.
  - Shared templates and actions check the generated-file version recorded by setup. When
    an update requires regenerated workflow or pipeline files, the run stops with an
    instruction to rerun setup instead of continuing with mismatched files.
  - Other releases may add, rename, or require configuration or generated-file changes.
    Review the [upgrade notes](upgrade-notes.md) and
    [release notes](https://github.com/ALM4Dataverse/ALM4Dataverse/releases). Update and
    regenerate affected applications before, or together with, moving a shared branch
    that they follow.
- **Moving or rewriting a branch or tag affects the same applications that point to it.**
  A future run resolves the branch or tag again. Do not move published release tags or
  rewrite a shared branch used by production applications; publish a new commit or
  release instead.
- **Deleting the branch or tag an application points to stops future runs** until the
  application is pointed at an existing branch, tag, or commit.
- **Existing build artifacts and Releases keep their packaged deployment scripts.**
  Updating shared code does not patch an old Release or artifact. BUILD a new package to
  include a deployment-code change.

For a pinned application, changing `ref` in `alm-config.psd1` alone is not enough: the
generated workflow or pipeline contains the old literal reference until setup regenerates
it. GitHub requires a literal value after `@` in `uses:` rather than an expression.

> [!IMPORTANT]
> Updating the workflow, pipeline, or shared repository does not patch old Release assets.
> Existing artifacts still run their packaged deployment scripts. Rebuild to include a
> deployment-code fix, and distinguish reverting automation source from recovering
> Dataverse solution or data state.
>
> A newer DEPLOY template may require a helper that an older artifact does not contain.
> The template checks for the packaged helper and gives a rebuild instruction instead of
> silently loading a helper from a different shared-code version.

### Shared repository locations

| Shared source | Who changes the shared copy | How updates reach it |
| --- | --- | --- |
| Public ALM4Dataverse GitHub repository used directly | ALM4Dataverse maintainers; the consuming application cannot change it | GitHub Releases and the version each application selects. There is no upstream tracking pull request in an application repository. |
| GitHub fork or private copy owned by your organization | Your organization | Fast-forward from upstream when the fork has no custom changes; otherwise merge upstream updates through the [upstream release tracking](#track-upstream-releases) pull request or manually. A private fork must allow application repositories to use its actions. |
| Azure Repos shared repository in the application's project | Your organization | Setup imports a copy. Fast-forward it from upstream when it has no custom changes; otherwise update it with the [upstream release tracking](#track-upstream-releases) pipeline or manually. Keep the pipeline alias `ALM4Dataverse`. |

A fork of another fork can track that intermediate fork by setting
`UPSTREAM_REPOSITORY` as described in [Track Upstream Releases](#track-upstream-releases).

### Create A Shared Repository

To create a shared repository copy without an application repository, use one of these:

- **Guided setup:** run `setup-github.ps1` or `setup-azdo.ps1` and choose **Create a
  shared repository only**, or pass `-CreateSharedRepositoryOnly`. Setup shows a preview
  and creates and seeds the repository only after you confirm. On GitHub, choose a public
  fork or a private repository and configure the Actions access policy. On Azure DevOps,
  choose an existing project or create one, then name the shared repository. See
  [Create a shared repository only](../setup/automated-setup.md#create-a-shared-repository-only).
- **CLI:** use `alm4d shared create --github <owner>/<repository> --visibility <private|public>`
  for GitHub or
  `alm4d shared create --azdo <organization>/<project>/<repository>` for Azure Repos.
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

### Keep A Shared Copy Up To Date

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

#### Recommended: Fast-forward Through Setup Or CLI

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

#### Choose An Update Strategy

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

#### Update From An Older Fork Or A Private Upstream

When you run **Create a shared repository only** or **Update a shared repository only**
from an older fork or copy of the shared repository, you can choose a newer upstream
release instead of being limited to the version of the setup script you are running. The
same choices work in GitHub and Azure DevOps setup.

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

#### Fast-forward A GitHub Fork Manually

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

#### Fast-forward An Azure Repos Shared Copy Manually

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

### Update An Application

Record the current shared repository and selected version, successful production build
identities, target settings, and required backups. Retain artifacts needed for recovery
and baseline validation.

Review the [upgrade notes](upgrade-notes.md) and upstream
[release notes](https://github.com/ALM4Dataverse/ALM4Dataverse/releases), and compare
changed workflows and pipelines, default settings, action or template inputs, and hook
behavior.

#### Pinned To A Tag Or Commit

This is the controlled upgrade path for most applications.

1. Choose the release tag or full commit ID to adopt. If you use a fork or Azure Repos
   shared copy, first bring that shared copy up to the release by fast-forwarding,
   merging the tracking pull request, or merging upstream changes manually. Confirm that
   the chosen tag or commit exists in that shared repository. This shared-copy update
   does not change the application while the application remains pinned.
2. Update `ref` and any required configuration changes in `alm-config.psd1`, following
   your normal review process.
3. Regenerate workflows and pipelines from the updated configuration with setup from the
   version you are moving to. Use a reviewed released setup script from that version when
   crossing releases. Regeneration through the launcher or APPLY-CONFIG is suitable only
   after that route already runs the target version; APPLY-CONFIG also reads the
   configuration committed on the application's default branch. The old static
   APPLY-CONFIG workflow or pipeline runs the shared version it already points to, so do
   not assume an older generator can produce files for a newer release. Review the
   generated diff and any required configuration changes.
4. Run EXPORT/IMPORT only against intended development targets. BUILD a new package and
   exercise checker or baseline validation where configured.
5. Deploy the exact new build to a representative non-production target. Verify upgrades,
   data changes, connections, ownership, and a repeated deployment.
6. Promote that same build through normal controls, then repeat the update for other
   pinned applications.

#### Following A Branch Or Moving Tag

Use this path only when automatic adoption is intentional. The shared branch update or
`stable` move is the rollout event.

1. Review the candidate shared changes and test them with a representative application
   first. Point a test application at the candidate tag or commit, or keep production
   applications pinned while validating the candidate. Once a shared branch moves, every
   application following it sees the new code on its next run.
2. Apply any required application configuration changes and regenerate affected workflows
   and pipelines. A release that changes the generated-file contract needs this step; the
   shared template version check otherwise stops the run with a regeneration instruction.
3. Merge the shared-copy update, or let upstream publish the new stable release. For a
   fork, merge the tracking pull request into the branch that floating applications
   follow. For Azure Repos, merge it into the branch named by the pipeline resource.
   Confirm the tracking base branch is the branch your applications follow.
4. Verify the next workflow or pipeline run. Applications pinned to a tag or commit are
   still unaffected and adopt the release only through
   [the pinned path](#pinned-to-a-tag-or-commit).

### Regenerate Workflows And Pipelines With APPLY-CONFIG

A repository configured to follow a branch such as `main` or `stable` receives shared
updates automatically. When the branch moves to a newer template version than the one
used for the generated workflows and pipelines, BUILD, EXPORT, DEPLOY and IMPORT stop
before doing work with an outdated workflow or pipeline error. The error identifies this
as an upgrade signal: run `APPLY-CONFIG` with the now-current shared tooling to regenerate
the workflows and pipelines, or run setup with the latest tooling at the chosen version.
The repository keeps following the branch, so future shared updates continue through the
same check.

For a fixed version, upgrade or pin explicitly first, then regenerate the workflows and
pipelines. The `alm4d` CLI provides the same version actions without opening the wizard:

```powershell
$repo = 'C:\src\contoso-app'

# Keep following the shared branch for automatic updates
./alm4d.ps1 setup --keep-floating --local $repo

# Upgrade and pin a fixed version
./alm4d.ps1 setup --upgrade-to v1.2.3 --yes --local $repo

# Change the pin, then regenerate workflows and pipelines
./alm4d.ps1 version pin v1.2.3 --yes --local $repo
./alm4d.ps1 setup --apply-config --local $repo
```

`./alm4d.ps1 version status --local $repo` and guided setup report the compatibility
profile, whether the repository follows a branch or uses a fixed version, and available
upgrades and pin choices without forcing them. Steps that the selected version does not
support are marked unavailable.

### Roll Back Or Recover

- For a pinned application, point `ref` back to the previous tested tag or commit and
  regenerate. The shared copy can remain updated.
- For an application following a branch, revert the shared branch with a reviewed change
  or restore the previous tested version. Moving the branch also changes every other
  application following it.
- A shared-code rollback does not undo Dataverse solution or data changes. Use a tested
  forward fix or environment recovery plan, and keep required artifacts and backups.
  Tags record identity; they are not backups.

### Platform Notes

#### GitHub Actions

Review every remote action and workflow `uses:` reference, including BUILD, EXPORT,
IMPORT, each DEPLOY job, and the reusable cleanup workflow. Keep those references
consistent with the shared repository and version you intend future builds to use; see
the [action reference](../config/pipelines.md). GitHub requires a literal value after `@`
in `uses:`, not a runtime expression.

For a fork, change the action and workflow owner consistently. A private fork must allow
application repositories to use its actions. Your shared workflow repository can
[track upstream releases](#track-upstream-releases) and open a pull request for each new
one. Ensure dispatch-driven workflow definitions exist on the default branch. Review
permissions, job environments, OpenID Connect (OIDC) subjects, selected secret mappings,
and promotion conditions when adopting newer workflows. Shared workflows pin third-party
actions to reviewed commits; review those pins as you would any other dependency.

#### Azure DevOps

Fetch and review upstream changes in the shared Azure Repos repository, then merge them
through your normal review process, or let the shared repository
[track upstream releases](#track-upstream-releases) and open that pull request for you.
Update an application's generated repository resource version when it pins a different
branch, tag, or commit:

- Branch: `refs/heads/<branch>` (a bare name in `ref` becomes this form).
- Tag: `refs/tags/<tag>`.
- Commit: the full 40-character commit ID.

Preserve the alias `ALM4Dataverse` used by templates. Compare generated pipelines as well
as shared templates: build pipeline resource paths, branch filters, stage lists,
extension mode, variable-group declarations, and explicitly mapped secrets may require
coordinated updates. Existing pipeline and resource permissions are not replaced by
updating Git files.

## Track Upstream Releases

You need upstream release tracking only when you maintain a copy of the shared automation:
a GitHub fork or private copy, or an Azure Repos shared repository. An application using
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
> the result as described in [Update An Application](#update-an-application) before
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

## Re-Run Setup Carefully

Re-running setup and moving to a newer shared version are different actions.

- **Routine configuration changes:** [run the application launcher](../setup/automated-setup.md#re-running-setup)
  to open setup at the configured shared repository and version. The launcher resolves that
  exact version, prints the commit, and does not download the latest release or upgrade
  the shared repository. A branch can pick up new commits; a pinned tag or commit does not
  move.
- **Regenerate from committed configuration:** use the repository's APPLY-CONFIG workflow
  or pipeline, or run setup with `-ApplyConfig` from a workstation. It regenerates
  workflows and pipelines from `alm-config.psd1` without running the configuration
  editors. See [Apply a committed configuration](../setup/apply-committed-config.md).
- **Change the shared version:** follow [Update An Application](#update-an-application).
  Use a reviewed released setup script when the launcher is missing or when moving
  explicitly to a different release.

When run directly, guided setup checks the shared repository and may ask for an
[update strategy](#choose-an-update-strategy). Review it before continuing, especially when the
shared repository has local changes. A launcher run whose version supports it keeps the shared
source fixed.

Setup copies the scaffold again when it re-runs. It keeps these application files and
settings:

- `alm-config.psd1`, which is merged with your solution selection rather than replaced.
- `AGENTS.md` and everything under `data/`, which are created only when missing.
- On GitHub: `secrets-json` mappings in every workflow.
- On Azure DevOps: `secretVariables` lists in BUILD, EXPORT and IMPORT, and extra stage
  parameters for DEPLOY environments that remain selected.

Other scaffold files that differ from the release are replaced. That includes BUILD,
EXPORT and IMPORT, which setup regenerates from `alm-config.psd1` on both platforms, and
every `DEPLOY-<branch>` workflow or pipeline. To regenerate these files without the guided
editors, see [Apply a committed configuration](../setup/apply-committed-config.md) for
workstation and hosted instructions.

> [!CAUTION]
> Setup is not a generic merge tool for arbitrary customization. If interrupted, inspect
> resources and commits already created before retrying.

## Choose The Smallest Extension Point

- **Application configuration:** solution order/options, assets, checker settings, module
  versions, and import timeout belong in the application data file.
- **Hooks:** use the documented lifecycle points for data or organization changes. Package
  deployment scripts as assets, fail clearly, and make retries safe.
- **Workflow and pipeline customization:** choose permissions, approvals, concurrency, and
  runtime secret mappings in the platform. Branches, environments and deployment targets
  belong in `alm-config.psd1`; setup regenerates workflows and pipelines from it.
- **Shared fork:** change reusable behavior only when configuration or hooks are
  insufficient, and test all affected applications.

> [!NOTE]
> **Advanced: shared fork defaults.** A fork can set defaults for every application in
> [alm-config-defaults.psd1](../../alm-config-defaults.psd1), including shared hooks
> referenced with `[alm]`. See
> [fork configuration](../config/alm-config.md#advanced---fork-configuration) for the
> merge rules.

## Rotate Credentials And Review Access

Rotate client secrets before expiry and update the appropriate platform secret or service
connection. Verify a non-production run before removing the old credential. Workload
identity federation (WIF) removes the client secret but still requires correct trust,
application-user roles, and periodic access review. Branch or environment renames may
require updated OpenID Connect (OIDC) subjects and workflows or pipelines.

Do not rebuild solely to rotate a runtime credential, and never add that credential to
the artifact. Review process-owner accounts, connection access, approvals, tag-write
permissions, and artifact retention alongside authentication.

Maintaining a shared fork or publishing setup assets? Use the
[maintainer guide](../../.github/contributing/maintainers.md).
