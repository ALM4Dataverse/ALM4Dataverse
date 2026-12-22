# Shared Repository Updates

The shared repository contains the automation your application uses. It can be the
public ALM4Dataverse GitHub repository, a fork or private copy on GitHub, or an Azure
Repos repository in your project. Setup sometimes needs to initialize or update a shared
repository before it can generate workflows and pipelines.

## What Setup Does

Setup compares the shared repository with the version of setup you are running.

- A **new repository** is initialized from the selected version without asking for an
  update strategy. A private GitHub repository starts empty and is seeded automatically.
- An existing repository that **already matches or is ahead** of the setup version needs
  no update.
- An existing repository that **differs** needs an update strategy. You can retry a failed
  check.

GitHub setup can also use the public ALM4Dataverse source repository directly at the
version being run. That option is read-only and needs no update strategy. Use a fork you
control when you need change control and release management.

## Update An Older Fork From Its Upstream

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
`-UpstreamRef` can name any branch, tag or commit. The completion and preview screens
show the selected upstream repository, current release and target version.

If the upstream is private, setup first tries the current GitHub login or
`UPSTREAM_READ_TOKEN`. If it still cannot read the releases, it follows the same GitHub
sign-in pattern used elsewhere in setup: choose an existing stored GitHub login or sign
in with a different GitHub account. That login is used only for the upstream repository,
so signing in with a different account does not change the GitHub login used for the
rest of setup. The isolated sign-in session is removed immediately after setup reads its
token, and the token is never written to a remote URL or repository file. For unattended
runs, set `UPSTREAM_READ_TOKEN` before running setup.

![Choosing the upstream repository](./screenshots/shared-upstream-repository-prompt.png)

![Choosing an upstream release newer than the current release](./screenshots/shared-upstream-release-picker.png)

![Choosing how to authenticate to a private upstream](./screenshots/shared-upstream-authentication.png)

## Choose An Update Strategy

| Strategy | What it does | When to choose it |
| --- | --- | --- |
| **Fast-forward** | Moves the shared branch forward to the selected version without creating a merge commit. | The shared repository has no local changes to preserve. |
| **Rebase** | Replays local shared-repository commits on top of the selected version. | You have local changes and want linear history. A rebase can conflict. |
| **Reset** | Forces the shared branch to match the selected version. | You deliberately want to discard local shared-repository history. |

A failed rebase stops before leaving a half-finished rebase behind. Reset can discard
commits and is not a backup.

## When Changes Happen

The update timing differs by platform today:

- **GitHub:** Setup performs the selected update during **Apply**. When Rebase or Reset
  is selected, setup asks before **Preview** whether to create a backup branch. If
  chosen, setup creates that backup during **Apply**, immediately before rewriting
  history.
- **Azure DevOps:** During full setup, setup performs an existing-repository update
  during repository selection, before **Preview**, so Preview uses the updated templates.
  Setup asks about a backup immediately before the history rewrite during selection.
  Creating and initializing a new shared repository also happens before Preview. In
  [shared-repository-only mode](automated-setup.md#update-a-shared-repository-only), Azure
  DevOps applies existing-repository updates at **Apply** and asks about a Rebase or Reset
  backup before Preview. In
  [create-only mode](automated-setup.md#create-a-shared-repository-only), repository
  creation and seeding happen during **Apply**.

A backup preserves only the shared repository's Git history. It does not back up
secrets, application identities, variable groups, service connections, Dataverse
environments, or other platform resources.

To create a shared repository copy without an application repository, choose **Create a
shared repository only** in guided setup or pass `-CreateSharedRepositoryOnly`. Setup
creates and seeds the repository only after Preview and Apply confirmation, then shows
[guidance for consuming repositories](automated-setup.md#create-a-shared-repository-only).
From the command line, `alm4d shared create` creates a GitHub private repository or
public fork, or an Azure Repos repository, and seeds it from the upstream ref. See
[shared source commands](../cli/shared.md#create-a-shared-repository).

To update only the shared repository from the command line, use
`alm4d shared update` with its default `fast-forward` strategy. See
[shared source commands](../cli/shared.md#update-a-shared-repository). It changes only
the shared repository branch; each consuming repository still applies the update through
`APPLY-CONFIG` or by running setup and applying its changes. Guided setup's
**Update a shared repository only** mode or `-SharedRepositoryOnly` performs the same
shared-repository-only update across the supported strategies.

> [!IMPORTANT]
> Review shared-repository history changes before accepting them. A backup is available
> only when setup offers it, and a backup branch does not restore any other resource.

## Keep An Unmodified Copy Current

If your fork or Azure Repos copy has **no organization-specific changes**, do not enable
update automation. Fast-forward it from upstream instead:

- **Recommended when an existing application repository uses the copy:** run setup from
  the upstream version you want, select that existing application repository, and choose
  the offered **Fast-forward** option. Setup compares the shared copy with the version
  setup is running from. On GitHub the update runs at Apply; on Azure DevOps it runs
  during repository selection before Preview. To update the shared copy without an
  application repository, choose **Update a shared repository only** or pass
  `-SharedRepositoryOnly`, or use `alm4d shared update` from the command line.
- **On an unmodified GitHub fork without setup:** choose **Sync fork > Update branch**,
  or use a fast-forward-only Git merge from upstream.
- **On an unmodified Azure Repos copy without setup:** use the same local fast-forward
  merge and push.

See [Keep A Shared Copy Up To Date](../usage/updating.md#keep-a-shared-copy-up-to-date)
for the setup route, commands, cautions, and tag handling.

Use [upstream release tracking](../usage/updating.md#track-upstream-releases) when the
copy carries local changes to preserve, or when organization policy requires every
update to go through a pull request and review.

## Related Pages

- [Automated Setup](automated-setup.md)
- [Updating And Customizing ALM4Dataverse](../usage/updating.md)
- [Re-running Setup](automated-setup.md#re-running-setup)
