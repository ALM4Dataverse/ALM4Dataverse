# Branching Strategies

Choose branches by how many changes people need to work on at once, then give each of those streams
its own development environment. Git branches are cheap and can be merged. Dataverse development
environments cost money and can't be.

ALM4Dataverse can build and deploy from several branches. `EXPORT` writes changes from the
development environment associated with a branch back to that branch. `BUILD` runs when the branch
changes, and the branch's `DEPLOY-<branchname>` workflow or pipeline deploys that build to its
configured environments.

## Choose A Branch Model

Start with `main` and `develop` if you need review before release, which most teams do. Add a stream
only when you have the parallel work to justify another environment.

| Model | Development environments | Choose it when | What it won't do |
| --- | --- | --- | --- |
| [Main only](#main-only) | One | One person, a prototype, or a team that accepts exports going straight to `main` | Review a change before it can be built for release |
| [Main and develop](#main-and-develop) | One, shared | The team works on one release at a time and needs pull-request review | Separate two people's unfinished work |
| [Main and develop, plus hotfix](#hotfix-branch) | Two, one of them temporary | Production needs a fix while unfinished work sits in development | Separate the features inside `develop` |
| [Feature branches](#feature-branch-per-feature) | One for each active feature | Several changes must progress, pause or be dropped independently | Save you the cost of creating, connecting and removing each environment |

### One Branch, One Development Environment

A branch isolates work only if its environment does too. All unmanaged solutions in an environment
share one layer. Adding a table to a second solution doesn't copy it, so an edit through either
solution changes both. If two features share an environment, the next EXPORT takes both, whatever
the branches look like.

Treat each development environment as belonging to one branch at a time. If you have to share one,
reserve it: one stream uses it, exports, and hands it over. IMPORT updates an environment from source
but doesn't reset it, so components from the previous work can remain. Start from a clean
environment when that matters. [Environments](../concepts/environments.md) covers what each one costs.

### Merge For Review, Promote The Build

A merge decides which source can be released. A deployment decides which tested package goes where.
Keep those decisions apart, and don't create a `test` or `prod` branch that you merge into to deploy.
Each branch produces its own build, so the package you tested wouldn't be the package you released.
Instead, list your targets in order under one branch and
[promote the same build](deploying.md#choose-a-build-and-target) through them.

In the two-branch model, `develop` builds are for integration testing. Test the `main` build again
before production: it's a different package, even if the source is identical.

## Branch And Environment Names

| Branch | GitHub and GitLab development environment | Azure DevOps development service connection/group suffix |
| --- | --- | --- |
| `main` | `Dev-main` | `Dev-main` |
| `develop` | `Dev-develop` | `Dev-develop` |
| `feature/customer-import` | `Dev-feature/customer-import` | `Dev-customer-import` |

GitHub and GitLab use the full branch name for their environment names, while Azure DevOps
pipelines use only the final path component. Avoid duplicate leaf names across Azure
DevOps branches. Names in the examples below use the GitHub full-branch convention;
apply the table when configuring Azure DevOps. GitLab requires the exact `Dev-<branch>`
and `Build-<branch>` convention because generated jobs attach those names dynamically.

For every development branch, configure credentials, target settings, and any workload
identity federation (WIF) subject before using EXPORT/IMPORT. Feature environments are not created automatically
when you create a branch. A deployment workflow or pipeline is only needed if that branch must also
promote numbered builds to downstream targets.

BUILD versions use the configured `buildVersion.branches` MAJOR.MINOR value for the
full branch name, or `buildVersion.default` when the branch has no entry. Add an
entry when a branch begins a distinct release line; see the
[SemVer settings](../setup/build-export-tuning.md#version-base-and-branch-overrides).

> [!NOTE]
> **Advanced: solution version mapping.** The branch MAJOR.MINOR also defines
> the Dataverse solution `Major.Build` base. The solution `Minor` component
> remains the non-additive upgrade counter. Changing a branch's base resets that
> counter, so the first release afterward can be an upgrade even if you only added
> components. See [version increments](exporting-changes.md#version-increments).

> [!NOTE]
> **Advanced: branch-specific triggers.** GitHub dispatch-driven BUILD/DEPLOY definitions
> must be present on the default branch. For a new deployment branch, update its dispatch
> token, `trigger-branch`, job conditions, credentials, and target list together. Azure
> DevOps deployment pipelines instead filter their BUILD pipeline resource by branch.
> GitLab uses shared jobs with rules matching `CI_COMMIT_REF_NAME` (or
> `CI_MERGE_REQUEST_TARGET_BRANCH_NAME` for merge-request refs) against the configured
> branches; regenerate `.gitlab-ci.yml` with APPLY-CONFIG after changing branches.
> See the [pipeline reference](../config/pipelines.md).

## Build validation and pull requests

> [!IMPORTANT]
> ALM4Dataverse does not create branch protection or pull-request policies. For every model below
> except main only, configure your repository to require review and a successful BUILD before
> merging into `main`. See
> [protecting the path to production](../concepts/source-control.md#protect-the-path-to-production).

`BUILD` runs when changes are pushed to a branch, including commits created by `EXPORT`. It can also
run Solution Checker and deploy the package to a validation environment, which shows that the
import, upgrade and hooks complete. It isn't a functional test, and it changes that environment
without resetting it. Each branch can select its own validation environment and baseline. See
[BUILD validation](building-releases.md#build-validation) for how these work.

The platforms check different commits:

- **Azure DevOps:** a **Build validation** branch policy builds the pull request's proposed merge
  result. BUILD uses the target branch's version line, validation mapping and baseline selector for
  that run. A target branch without a validation mapping still packs and publishes artifacts, but
  doesn't deploy validation. Branch names in a validation mapping must be usable in an Azure
  Pipelines job identifier, so setup rejects names containing spaces or non-ASCII characters.
- **GitHub:** the default BUILD workflow checks pushed branch commits and has no `pull_request`
  trigger. Require branches to be up to date before merging, so the commit that passed already
  includes `main`. If your policy requires a fresh build of the merge result, add pull-request or
  merge-queue validation yourself.
- **GitLab:** the generated pipeline uses shared jobs with rules for configured branches and
  merge-request refs. For `refs/merge-requests/<id>/head` or `/merge`, BUILD reads the target
  branch from `CI_MERGE_REQUEST_TARGET_BRANCH_NAME` for branch settings and versioning. Add
  merge request approval rules or require the `build-validation` job in your protected branch
  or merge request rules if validation must block merging.

> [!NOTE]
> **GitHub: a required BUILD check can stay pending after EXPORT.** EXPORT starts BUILD with a
> repository dispatch, and GitHub reports those runs against the default branch, not the exported
> commit. If the pull request keeps waiting for the check, run BUILD manually on the source branch.

## Main only

Use this simple pattern when developers are allowed to export directly to
`main` and the repository does not require pull requests for changes to `main`.

```mermaid
gitGraph
    commit id: "Initial"
    commit id: "EXPORT from Dev-main"
    commit id: "EXPORT from Dev-main"
```

Each `EXPORT` takes the configured solution state from `Dev-main` and commits
any detected changes directly to `main`. The resulting change triggers
`BUILD`; deploy the `main` build to your test environment and then Production using `DEPLOY-main`,
with any required approval gate configured on the Production environment.

| Branch | `EXPORT` source environment | Branch updated by `EXPORT` | `DEPLOY` targets |
| --- | --- | --- | --- |
| `main` | `Dev-main` | `main` | Test, then Production |

Everyone works in the same `Dev-main` environment, so a colleague's half-finished change travels in
the next export and can reach a release. A deployment approval is the only point where somebody can
stop it.

> [!TIP]
> Need pull-request review before changes enter `main`? Use the `main` and `develop`
> pattern below. The main-only pattern exports directly to `main` and does not meet
> that requirement.

## Main and develop

Use `develop` as the integration branch for ongoing work. `EXPORT` commits
changes from `Dev-develop` directly to `develop`. When those changes are ready
for release, open a pull request from `develop` into `main`. Merging it
triggers a `BUILD` from `main`.

```mermaid
gitGraph
    commit id: "Initial"
    branch develop
    checkout develop
    commit id: "EXPORT from Dev-develop"
    commit id: "EXPORT from Dev-develop"
    checkout main
    merge develop id: "Approved PR"
```

Deploy builds from `develop` to a non-production environment for integration
testing, and check that the latest `develop` build and its validation succeed before opening the
release pull request. After the merge, promote the `main` build through acceptance testing to
Production, where you can require a separate environment approval.

| Branch | `EXPORT` source environment | Branch updated by `EXPORT` | `DEPLOY` target |
| --- | --- | --- | --- |
| `develop` | `Dev-develop` | `develop` | Dev/Test or another non-production environment |
| `main` | Not used for routine changes | Updated by the approved PR from `develop` | Acceptance testing, then Production |

- **Don't run `EXPORT` against `main`** for routine work. That would bypass the required review.
- **The pull request contains everything in `develop`.** An export includes all changes to the
  configured solutions in its source environment, not a hand-picked subset, so a release can't leave
  out a feature that's already there. Coordinate with other makers, keep unfinished work
  [switched off](../concepts/approvals-and-releases.md#deploy-now-release-later) or use feature branches.
- **Merge with a merge commit, not a squash.** `develop` lives on after the pull request. Squashing
  leaves Git without a shared history, so the next release can conflict with changes you've already
  merged.

Configure `DEPLOY-develop` and `DEPLOY-main` with their respective targets and policies.

## Hotfix Branch

Production needs a small fix today, but `develop` holds a half-finished feature. Fix it on a
short-lived branch that starts from what production is running, with its own development environment.

```mermaid
gitGraph
    commit id: "Release in production"
    branch develop
    checkout develop
    commit id: "Unfinished feature"
    checkout main
    branch hotfix
    checkout hotfix
    commit id: "EXPORT the fix"
    checkout main
    merge hotfix id: "Expedited PR"
    checkout develop
    merge main id: "Bring the fix back"
```

1. Find the commit production runs. The [`deployed/<environment>` tag](deploying.md#deployment-tags)
   points to it. Create `hotfix` from that commit.
2. Set up `Dev-hotfix` and run IMPORT on `hotfix`. Use a clean environment. If it still contains the
   unfinished feature, your export will too.
3. Make the smallest fix, EXPORT to `hotfix` and check the diff for anything unrelated.
4. Open a pull request into `main` with your expedited review, then promote the new `main` build
   through test to Production. It's a faster version of the same path, not a way around it.
5. EXPORT outstanding maker work to `develop`, merge `main` into `develop`,
   [resolve any conflict](#when-solution-source-conflicts) and IMPORT. Skip this and the next release
   brings the fault back.
6. Test the fix again with the unfinished feature present, then delete the hotfix branch and retire
   or reset its environment.

> [!IMPORTANT]
> A `main` build ships everything merged into `main`, not just your fix. If `main` already holds work
> that isn't ready, give `hotfix` its own deployment targets and release that branch's build instead.
> [Change the target list](deploying.md#change-the-target-list) under the `hotfix` branch, use the same
> approvals as `main`, and still merge the fix back.

If you use feature branches, a hotfix is simply an urgent feature branch that starts from the
released commit.

## Feature branch per feature

Use a separate branch and development environment for each feature when
developers need to work independently. In this example, feature branches start
from `main` and are merged into `main` through a pull request. Each branch has
its own convention-based development environment, `Dev-<branchname>` (for
example, branch `feature/customer-import` uses `Dev-feature/customer-import`,
subject to your CI platform's environment naming rules).

```mermaid
gitGraph
    commit id: "main baseline"
    branch feature/example
    checkout feature/example
    commit id: "EXPORT feature work"
    checkout main
    commit id: "main advances"
    checkout feature/example
    commit id: "EXPORT before upstream sync"
    merge main id: "Sync upstream"
    checkout main
    merge feature/example id: "Approved PR"
```

Run `IMPORT` for the feature branch when creating or preparing its development
environment, so it starts from the branch's source-controlled contents. Limit access to the people
working on that feature.

Each export to a feature branch triggers a BUILD for that branch. Review its
result and any enabled Solution Checker report, and resolve failures before
opening a pull request into `main`. After [bringing in changes from `main`](#merge-solution-source),
check the new branch BUILD as well.

Deploy the `main` build to test and then Production after the pull request is approved and merged.
Two features that work alone can still fail together, so run acceptance tests on the merged build. A
feature branch can also have its own `DEPLOY-<branchname>` target for isolated testing, but that is
optional and separate from the development environment used by `EXPORT` and `IMPORT`.

| Branch | `EXPORT` source environment | Branch updated by `EXPORT` | `DEPLOY` target |
| --- | --- | --- | --- |
| `feature/<name>` | `Dev-feature/<name>` | That feature branch | Optional isolated test environment |
| `main` | Not used for routine feature work | Updated by approved PRs from feature branches | Test, then Production |

Keep these branches short-lived. Bring `main` in often, because several small merges are easier than
one long one. When the branch merges, delete it and reset or remove its environment, credentials and
connections. An abandoned feature environment still costs money and still has access.

## Merge Solution Source

Git can merge unpacked solution files. Dataverse can't merge two environments. Importing an
unmanaged solution updates components in place, so for an overlapping component the last import
wins. Always merge in Git, then update the environment.

> [!IMPORTANT]
> Preserve maker work before synchronizing: run `EXPORT` from the branch's development
> environment, merge or rebase upstream changes into the branch, then run
> `IMPORT`. This order captures environment changes in source control before IMPORT
> updates the environment from the integrated branch.

Never skip the last step. If the environment doesn't have the merged changes, the next EXPORT writes
its older state over them and removes your colleague's work.

Don't merge by importing one exported zip over another. A zip is a deployment package, and Dataverse
won't warn you about what it replaced.

### When Solution Source Conflicts

Sooner or later two people change the same form and Git shows you several hundred lines of XML. Don't
pick a side and hope.

| What conflicted | What to do |
| --- | --- |
| Solution version, in `Other/Solution.xml` | Set a version higher than **both** sides. Raise Revision by one, or raise Minor and set Revision to 0 if the merge removes a component. |
| The list of components in `Other/Solution.xml` | Usually keep both additions. Check that every listed component still has its source files. |
| A form, view or site map | Merge only a trivial edit by hand. Otherwise keep one side, IMPORT it, make the other change again in the designer and EXPORT. |
| A flow or canvas app | Keep one version and repeat the other change in the designer. |
| Plug-in or script source | Merge it as ordinary code and run the tests. Rebuild the output; never merge it. |

The version matters more than it looks. The merged content is new, so it can't share a version with
either side:

- IMPORT skips a solution when the environment already has that version. Your branch's environment
  never receives the other person's changes, and the next EXPORT removes them.
- BUILD's [collision guard](building-releases.md#solution-version-collision-guard) fails if that
  version was already built with different content.

If BUILD still reports a collision, another branch has used the number. Raise it again.

Then build the merged commit and import it somewhere disposable, such as the branch's
[validation environment](building-releases.md#dataverse-validation-environment). Valid XML can still
be a broken form. Open the affected forms and apps before you approve the merge.

Repeating somebody's change in the designer feels wasteful. It's normally quicker than finding out
which identifier you dropped. If the same form conflicts every week, give it one owner.
