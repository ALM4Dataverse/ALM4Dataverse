# Updating And Customizing ALM4Dataverse

Treat shared automation as a versioned dependency. Test updates with representative
solutions, data hooks, and authentication before rolling them out across applications.

Start with [what's pinned now](#find-the-shared-repository-and-version). Then decide what the next run needs:

1. **Refresh the shared copy?** If you maintain a fork or Azure Repos copy, [bring the required version into it](shared-repository.md#keep-a-shared-copy-up-to-date). A pinned application hasn't moved yet.
2. **Move this application?** [Change its reference](#update-an-application) and check the [upgrade notes](upgrade-notes.md) for each version crossed.
3. **Regenerate files?** Review the generated workflow or pipeline diff. A stale template version can stop a run even when the application source hasn't changed.
4. **Rebuild?** A new pin doesn't rewrite an old package. If a required runtime helper is absent, build and qualify a new release rather than replacing files in the approved package.

Pilot on one application, verify the selected version in a run, then repeat the update in the others.
[Why ALM4Dataverse](../concepts/why-alm4dataverse.md) explains how one shared implementation scales
across repositories.

Two choices control how your applications receive shared updates:

- **Where the shared automation lives** determines who can change it and how an update
  reaches that copy. It can be the public ALM4Dataverse GitHub repository, a GitHub fork
  or private copy your organization controls, an Azure Repos shared repository in your
  project, or a GitLab shared project path such as `group/ALM4Dataverse`.
- **Which version each application uses** determines when that application starts using
  an update. Most applications should pin a released version tag or commit ID. A branch
  or moving tag follows new commits automatically.

Git calls a branch, tag, or commit a *reference*, often shortened to *ref*. The
`alm-config.psd1` setting that selects the shared version is named `ref`, and generated
workflow and pipeline files also use the word. This page usually says “branch, tag, or
commit” instead. See [Versioning And Pinning](../concepts/versioning-and-pinning.md) for
the full model of shared versions, compatibility profiles, and template versions.

Most readers need one of these paths:

| I want to… | Start with |
| --- | --- |
| Update a pinned application safely | [Pinned to a tag or commit](#pinned-to-a-tag-or-commit) |
| Keep an unmodified fork or Azure copy current | [Keep a shared copy up to date](shared-repository.md#keep-a-shared-copy-up-to-date) |
| Maintain a customized fork or require pull-request review | [Track upstream releases](shared-repository.md#track-upstream-releases) |
| Know whether my application updates automatically | [What happens when shared code changes](#what-happens-when-shared-code-changes) |
| Regenerate workflows or pipelines after a config change | [Regenerate workflows and pipelines](#regenerate-workflows-and-pipelines-with-apply-config) |

## Understand What Is Pinned

Changing the shared version changes code that runs with deployment access, so review it like any
other privileged change. See
[Builds And Supply Chain](../concepts/builds-and-supply-chain.md#pin-what-runs) for what else to pin
and who should be able to change it.

### Find the shared repository and version

For an application created or updated by setup, `alm-config.psd1` records the shared
source:

- `repository` is the shared repository. On GitHub it is `owner/repository`; on Azure
  DevOps it is the shared repository name; on GitLab it is a `group/project` path, including
  nested groups.
- `ref` selects the shared branch, tag, or commit. On GitHub, a tag or commit ID is the
  value after `@` in generated `uses:` lines such as
  `contoso/ALM4Dataverse/.github/actions/build@v1.2.3`. On Azure DevOps, generated
  pipelines declare the shared repository resource with the alias `ALM4Dataverse` and
  write the selected version as `refs/heads/<branch>`, `refs/tags/<tag>`, or a full
  40-character commit ID. On GitLab, `.gitlab-ci.yml` stores the shared project path and
  ref in `ALM_SHARED_REPOSITORY` and `ALM_SHARED_REF`; each job clones that ref into `alm`.
  Setup and the CLI accept branch, tag or full commit ID for GitLab.

A bare name in the Azure DevOps setting is treated as a branch. For example, `v1.2.3`
becomes `refs/heads/v1.2.3`. To use a tag on Azure DevOps, write
`refs/tags/v1.2.3`. Setup and the CLI write a release you choose, such as `v1.2.3`, in that form for you.

Do not edit generated workflow or pipeline files to change the shared version. Use setup or the CLI
**from the release you're moving to**, as described in [Update An Application](#update-an-application).
It updates `alm-config.psd1` and regenerates the files together. Your repository's `./alm4d.ps1` runs the
version you already use, so it can't move you to a newer release. If you edit `ref` in the file yourself, commit it and regenerate as described in the same section. An application configured by hand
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

1. Choose the release tag or full commit ID to adopt. If you use a fork, Azure Repos
   shared copy or GitLab shared project, first bring that shared copy up to the release by
   fast-forwarding, merging the tracking pull request, or merging upstream changes manually.
   Confirm that the chosen tag or commit exists in that shared repository. This shared-copy
   update does not change the application while the application remains pinned.
2. Download `setup-github.ps1`, `setup-azdo.ps1` or `setup-gitlab.ps1` from the
   [release](https://github.com/ALM4Dataverse/ALM4Dataverse/releases) you are moving to and run it. Choose
   that version, make any configuration changes the upgrade notes ask for, and apply through your normal
   review process. Setup updates `ref` and regenerates workflows and pipelines together. To choose the
   version from the command line instead, extract `alm4d-cli.zip` from that release and run:

   ```powershell
   ./cli/bin/alm4d.ps1 setup --upgrade-to v1.2.3 --local 'C:\src\contoso-app'
   ```

   Guided setup opens with that version selected. Nothing changes until you apply.
3. If you maintain `alm-config.psd1` yourself instead, change `ref` there and regenerate with setup from the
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
pipelines. The `alm4d` CLI provides the same version actions. To move to a newer release, run these from the
`alm4d-cli.zip` of that release rather than your repository's `./alm4d.ps1`:

```powershell
$repo = 'C:\src\contoso-app'

# Keep following the shared branch for automatic updates
./cli/bin/alm4d.ps1 setup --keep-floating --local $repo

# Upgrade and pin a fixed version
./cli/bin/alm4d.ps1 setup --upgrade-to v1.2.3 --yes --local $repo

# Change only the pin. Commit and merge it, then regenerate workflows and pipelines
./cli/bin/alm4d.ps1 version pin v1.2.3 --yes --local $repo
./cli/bin/alm4d.ps1 setup --apply-config --local $repo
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
[track upstream releases](shared-repository.md#track-upstream-releases) and open a pull request for each new
one. Ensure dispatch-driven workflow definitions exist on the default branch. Review
permissions, job environments, OpenID Connect (OIDC) subjects, selected secret mappings,
and promotion conditions when adopting newer workflows. Shared workflows pin third-party
actions to reviewed commits; review those pins as you would any other dependency.

#### Azure DevOps

Fetch and review upstream changes in the shared Azure Repos repository, then merge them
through your normal review process, or let the shared repository
[track upstream releases](shared-repository.md#track-upstream-releases) and open that pull request for you.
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

#### GitLab CI

Update the shared GitLab project copy, then regenerate `.gitlab-ci.yml` with setup or
APPLY-CONFIG. `alm-config.psd1` stores the shared project path in `repository` (including
nested groups) and the selected branch, tag or commit in `ref`. The generated pipeline
clones that project into `alm` in each job and records both values in
`ALM_SHARED_REPOSITORY` and `ALM_SHARED_REF`. Its `ALM_SHARED_TEMPLATE_VERSION` stops stale
pipelines with a regeneration instruction. GitLab project variables, protected
environments, runner tags or image, and the environment-scoped `AZURE_*` and Dataverse
values remain platform resources and are not replaced by updating Git files.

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
[update strategy](shared-repository.md#choose-an-update-strategy). Review it before continuing, especially when the
shared repository has local changes. A launcher run whose version supports it keeps the shared
source fixed.

Setup copies the scaffold again when it re-runs. It keeps these application files and
settings:

- `alm-config.psd1`, which is merged with your solution selection rather than replaced.
- `AGENTS.md` and everything under `data/`, which are created only when missing.
- On GitHub: `secrets-json` mappings in every workflow.
- On Azure DevOps: `secretVariables` lists in BUILD, EXPORT and IMPORT, and extra stage
  parameters for DEPLOY environments that remain selected.
- On GitLab: generated `.gitlab-ci.yml` content is replaced from `alm-config.psd1`, while
  project variables and protected environments stay in GitLab.

Other scaffold files that differ from the release are replaced. That includes BUILD,
EXPORT and IMPORT, which setup regenerates from `alm-config.psd1` on all platforms, and
every DEPLOY workflow or pipeline. To regenerate these files without the guided
editors, see [Apply a committed configuration](../setup/apply-committed-config.md) for
workstation and hosted instructions.

> [!CAUTION]
> Setup is not a generic merge tool for arbitrary customization. If interrupted, inspect
> resources and commits already created before retrying.

## Choose The Smallest Extension Point

- **Application configuration:** change solution order and options, assets, checker settings, module
  versions, and the import timeout in guided setup or with the CLI.
- **Hooks:** use the documented lifecycle points for data or organization changes. Package
  deployment scripts as assets, fail clearly, and make retries safe.
- **Workflow and pipeline customization:** choose permissions, approvals, concurrency, and
  runtime secret mappings in the platform. Choose branches, environments and deployment targets in
  guided setup, which regenerates the workflows and pipelines.
- **Shared fork:** change reusable behavior only when configuration or hooks are
  insufficient, and test all affected applications.

> [!NOTE]
> **Advanced: shared fork defaults.** A fork can set defaults for every application in
> [alm-config-defaults.psd1](../../alm-config-defaults.psd1), including shared hooks
> referenced with `[alm]`. See
> [fork configuration](../config/alm-config.md#advanced-fork-configuration) for the
> merge rules.

## Rotate Credentials And Review Access

Rotate client secrets before expiry and update the appropriate platform secret, service
connection or GitLab environment-scoped variable. Verify a non-production run before
removing the old credential. Workload identity federation (WIF) removes the client secret
but still requires correct trust, application-user roles, and periodic access review.
Branch or environment renames may require updated OpenID Connect (OIDC) subjects and
workflows or pipelines; on GitLab, add a federated credential for every branch that runs
jobs in each environment.

Do not rebuild solely to rotate a runtime credential, and never add that credential to
the artifact. Review process-owner accounts, connection access, approvals, tag-write
permissions, and artifact retention alongside authentication.

Maintaining a shared fork or publishing setup assets? Use the
[maintainer guide](../../.github/contributing/maintainers.md).
