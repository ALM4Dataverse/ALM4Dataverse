# Shared source commands

Create or update a shared ALM4Dataverse repository copy, or show and set the shared repository used by an application repository.

`shared create` creates a shared repository copy and seeds or aligns it from a GitHub upstream repository. It supports a private GitHub repository, a public GitHub fork, a private Azure Repos repository, and a GitLab project. `shared update` supports the safe `fast-forward` strategy for a configured GitHub fork, Azure Repos copy or GitLab project. Neither command edits an application repository's `alm-config.psd1`, pinned version, or generated workflow and pipeline files. `--strategy rebase`, `--strategy reset` and `shared history backup` currently produce blocked plans with guidance to use the setup wizard instead.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d shared create` | Action | Required | Required | Yes | Plan and apply creation of a shared repository copy from upstream. |
| `alm4d shared history backup` | Action | Required | Required | Yes | Plan a backup of shared repository history. The command currently returns a blocked plan. |
| `alm4d shared show` | Read | Required | Not required | No | Show the configured shared workflow source. |
| `alm4d shared source set` | Configuration | Required | Not required | Yes | Set the shared workflow repository and ref. |
| `alm4d shared upstream releases` | Read | Required | Required for a private upstream | No | List published upstream GitHub releases for the shared repository. |
| `alm4d shared update` | Action | Required | Required | Yes | Plan and apply a fast-forward update of the shared repository from upstream. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d shared create` | none | `--visibility <private\|public>`: repository type, default `private`. `private` creates a private GitHub repository, Azure Repos repository or GitLab project seeded from upstream. `public` creates a public GitHub fork and aligns the target branch to upstream; Azure Repos supports `private` only. `--branch <branch>`: branch to create or align in the new shared repository, default `main`. `--upstream-github <owner/repository>`: upstream GitHub repository; defaults to `UPSTREAM_REPOSITORY` or `ALM4Dataverse/ALM4Dataverse`. An `owner/repository.git` value is accepted. `--upstream-ref <ref>`: upstream branch, tag, commit or `latest` for the latest stable published release; defaults to `stable`. |
| `alm4d shared history backup` | none | `--branch <branch>`: shared repository branch to back up. The command currently returns a blocked plan. |
| `alm4d shared show` | none | none |
| `alm4d shared source set` | none | `--source-github <owner/repository>`, `--source-azdo <organization>/<project>/<repository>` or `--source-gitlab <group>/<project>` (one required): shared ALM4Dataverse source. GitLab accepts nested groups. `--source-ref <ref>`: shared branch, tag or commit; defaults to the configured `ref`. `--source-local <path>`: accepted only to report that a local shared source cannot be recorded. |
| `alm4d shared update` | none | `--strategy <fast-forward\|rebase\|reset>`: shared update strategy; defaults to `fast-forward`, which is the only supported strategy and rejects history that has diverged. `--backup <on\|off>`: create a backup before updating; fast-forward keeps existing history and rejects `--backup on`. `--upstream-github <owner/repository>`: upstream GitHub repository; defaults to `UPSTREAM_REPOSITORY`, then the shared repository's committed `.github/upstream-release.json` tracking metadata, then `ALM4Dataverse/ALM4Dataverse`. An `owner/repository.git` value is accepted. `--upstream-ref <ref>`: upstream branch, tag, commit or `latest` for the latest stable published release; defaults to the configured shared `ref`. |
| `alm4d shared upstream releases` | none | `--upstream-github <owner/repository>`: upstream GitHub repository to list; defaults to the same detection used by `shared update`. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

### Create A Shared Repository

Use `--github owner/repository`, `--azdo organization/project/repository` or
`--gitlab group/project` to name the shared repository to create. A local target produces
a blocked plan. The target
repository must not already exist; if it does, the plan is blocked with guidance to use
`shared source set` instead. The plan also resolves the upstream ref and fails before
apply when the upstream ref cannot be found.

`shared create` plans two actions: create the repository through the platform API, then
seed or align the new branch from the upstream commit. Before apply, the command checks
that the upstream ref has not moved. Successful apply verifies the new branch tip and
reports the created repository, branch and commit. A failed create action stops before
seeding. If the remote cannot be verified after pushing, the action is marked
unconfirmed so it is not retried blindly.

The created shared repository is not yet used by any application repository. In each
consuming repository, run setup and choose **Configure an existing repository** (or
**Set up a new application repository** for a new one). Select the new shared repository
and the branch or version to follow when setup asks for the shared workflow repository,
then preview and apply. Setup saves the choice in `alm-config.psd1`, regenerates the
workflow and pipeline files, and continues from there. After that, repositories
following a floating branch such as `main` or `stable` regenerate their generated
workflow and pipeline files with `APPLY-CONFIG`, or by running setup and applying, when
the template version changes; repositories pinned to a fixed version ref must run setup,
move the ref forwards to the new version, and apply the changes.

### Update A Shared Repository

`shared update` resolves the configured shared repository and branch from the
application target's `alm-config.psd1`, then resolves the upstream repository from
`--upstream-github`, `UPSTREAM_REPOSITORY`, the shared branch's committed
`.github/upstream-release.json` tracking file, or `ALM4Dataverse/ALM4Dataverse`. An
`owner/repository.git` value is treated as `owner/repository`, so the `.git` suffix is
never added twice to the Git URL. It compares the shared branch with the upstream target
and records the shared repository, branch, current commit, target commit, upstream
version, strategy, and backup status in the plan. Pass `--upstream-ref latest` to select
the latest stable published upstream release instead of the configured shared branch, or
list available versions with `shared upstream releases`; the listing reads every page of
published releases rather than stopping at the first 100. A branch, tag or full commit
SHA is accepted as `--upstream-ref`. Apply after confirmation fast-forwards the shared
branch and verifies the remote tip. A stale plan is rejected with `plan_stale`, and
diverged history is rejected with the non-retryable `shared_update_diverged` error.
Resolve divergence through a pull request or the setup wizard's Rebase or Reset
strategies.

Azure DevOps organization, project and repository names are used as raw names and
percent-encoded when the command builds a Git URL, so a project with a space works. Pass
the name as written in Azure DevOps, not a value that is already percent-encoded.

For a private upstream, set `UPSTREAM_READ_TOKEN` to a token with read access to that
repository. The fork uses the normal GitHub, Azure DevOps or GitLab login; the upstream read
token is sent only to the upstream remote. Without `UPSTREAM_READ_TOKEN`, the normal
GitHub token is used for both remotes. GitLab reads `GITLAB_TOKEN`, `GL_TOKEN` or
`GITLAB_PAT` for CLI Git and API operations. Generated GitLab jobs can also use
`GITLAB_SHARED_TOKEN` (for the shared project clone) and `GITLAB_PUSH_TOKEN` (for push).

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
