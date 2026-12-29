# Source Control

Git should hold everything you need to rebuild the application, and nothing that belongs to one
environment. It records what you meant to build. It doesn't prove that a package works, that anyone
approved it or that it reached production.

That matters because Power Platform lets people change things without touching Git. A maker can edit
a shared environment after the build, and a pipeline can deploy a zip that nobody can trace to a
commit. The rules on this page close those gaps.

## What Belongs In Git

Ask two questions about each file. Would a reviewer need to see it change before approving the
release? Is it safe and correct for every target? Commit it if both answers are yes.

| Item | In Git? | Why |
| --- | --- | --- |
| Unpacked solution source | Yes | BUILD packs the release from it, and reviewers can see each change. |
| Source for plug-ins, code components, scripts and Code Apps, with lock files | Yes | BUILD compiles it again. Leave out `bin/`, `obj/`, `node_modules/` and `dist/`. |
| `alm-config.psd1`, hooks, Bicep, Terraform and SharePoint templates | Yes | They decide what a deployment does, so review them as code. |
| Small sets of configuration records | Yes, chosen deliberately | Pick tables, columns and rows on purpose. See [data and migration](data-and-migration.md). |
| Connection IDs, target URLs and environment-variable values | Normally no | Each target supplies its own at deployment. See [settings and connections](settings-and-connections.md). |
| Passwords, client secrets, tokens and certificates | Never | They stay in history after you delete them. |
| Solution zips and other build output | No | The numbered build holds the package. A zip in Git can disagree with the source beside it. |
| Terraform state, backups and customer data | No | Use storage with its own access rules and retention. |

Non-sensitive target values are the one exception worth considering. If you want them reviewed in a
pull request, use the supported [repository JSON file](../usage/environment-value-sources.md), not a
value left inside a solution.

See [application repository layout](application-repository.md) for where each of these goes.

## One Repository Per Application

Give each application that releases on its own schedule its own repository. A repository has one
`alm-config.psd1`, and BUILD packs every solution listed there into one numbered package. Two
unrelated applications in one repository are therefore built, versioned and deployed together, and
a fix for one waits for the other to be ready.

Keep several solutions in one repository when the same team owns them and they release together.
[Solutions](solutions.md) covers where to split them. You don't need to copy pipeline logic into each
repository: the generated files call a [shared version you choose](versioning-and-pinning.md).

## One Authoritative Copy Per Component

Several editing tools are fine. Two independent copies of the same component are not. For each kind
of component, agree where people edit it, which copy BUILD reads, and which files are generated.

| Component | Edit it in | What BUILD reads |
| --- | --- | --- |
| Tables, forms, views, flows and canvas apps | The development environment | `solutions/<unique-name>/`, written by [EXPORT](../usage/exporting-changes.md) |
| Plug-ins, code components, scripts and Code Apps | Their source project in Git | The project, [mapped into the solution](../setup/component-mappings.md) |
| Configuration records | The development environment | The `data/` folders, written by EXPORT |
| Hooks, settings and infrastructure | Git | The same files |

Treat `solutions/` as generated. EXPORT deletes each configured solution's folder and creates it
again from development, so an edit made only in Git disappears at the next export. The one time you
do edit it by hand is to [resolve a merge conflict](../usage/branching-strategies.md#when-solution-source-conflicts).

### When Two People Change The Same Component

Suppose a maker changes a form in development while a developer or coding agent changes the same
form in a pull request. The pull request merges cleanly. Then somebody runs EXPORT, and the
environment's version of the form replaces the merged one.

Git doesn't report a conflict here. EXPORT starts from the current branch and writes the
environment's state over it, so the lost change looks like an ordinary edit in the export commit.

If both edits already exist:

1. Ask everyone to stop importing into that environment. An IMPORT could overwrite the maker's work.
2. Run EXPORT if the maker's change isn't in Git yet. Both versions are now in the branch history: one
   in the pull request, one in the export commit.
3. Compare each version with the last one they shared, and agree the behavior you want.
4. Make the combined change in one place. For a form or flow, that means the designer.
5. EXPORT it and review the diff, then [IMPORT](../usage/importing-changes.md) the agreed source into
   any other development environment that needs it.
6. Run EXPORT once more. Any difference it finds is a change you haven't explained yet.

To prevent it, always EXPORT before you merge other work into the branch, and IMPORT afterwards. If the same component collides
every week, give it one owner.

## Unpacked Source And Packed Solutions

Dataverse imports a zip file, which nobody can review. EXPORT unpacks each solution into separate
files, including the contents of canvas apps, and BUILD packs them again into managed and unmanaged
zips from the same source. Don't commit either zip.

- **Match the format.** ALM4Dataverse reads the version from `Other/Solution.xml` in each solution
  folder. The [YAML source format](https://learn.microsoft.com/en-us/power-platform/alm/solution-source-control-yaml-format)
  that Dataverse Git integration writes has a different layout. Don't point both at the same folders.
- **Use an unpacked canvas app to review, not to edit.** Make the change in Power Apps Studio. See
  [canvas apps](../components/canvas-apps.md).
- **Never reuse a version for different content.** EXPORT raises the version of each changed solution,
  and BUILD [fails if the same version already has different content](../usage/building-releases.md#solution-version-collision-guard).

## Protect The Path To Production

A branch that feeds production needs rules on the Git platform. Setup generates the workflows and
pipelines, but it doesn't create branch policies or rulesets. You have to add them.

| Protection | GitHub | Azure DevOps | GitLab |
| --- | --- | --- | --- |
| Require a pull request, a reviewer and a passing build | [Rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/about-rulesets) or branch protection | [Branch policies](https://learn.microsoft.com/en-us/azure/devops/repos/git/branch-policies?view=azure-devops) with **Build validation** | [Protected branches](https://docs.gitlab.com/user/project/repository/branches/protected/) and merge request approval rules |
| Require a specialist for certain paths | `CODEOWNERS`, with code owner review required | Automatically included reviewers with a path filter | Merge request approval rules with eligible approvers and path-specific rules where your edition supports them |
| Limit who can use deployment credentials | Environment secrets, with protection rules | Checks and permissions on the `Environment-<name>` variable group and service connection | Protected environments and environment-scoped variables |

Private repositories on GitHub Free have no branch protection, rulesets or environments. Private
repositories on Pro and Team have environments but not required reviewers for deployments. On
GitLab.com, protected-environment approval rules depend on the edition or plan. Check
[the plan limits](../setup/platform-limitations.md) before you promise a control.

EXPORT and BUILD must keep working under the rules you add. EXPORT pushes straight to its branch, so
send routine exports to a development branch instead of a protected `main`. EXPORT, BUILD and DEPLOY
also create tags. See [branching strategies](../usage/branching-strategies.md).

### Who Can Change The Checks

A pull request changes a plug-in and the workflow that tests it. The build is green. Did the tests
pass, or did the change stop them running?

Anyone who can change workflow or pipeline files, hooks or `alm-config.psd1` on a deployment branch
can change what runs with your deployment credentials. So:

- Require a second reviewer for `.github/workflows/`, `pipelines/`, `.gitlab-ci.yml`, `alm-config.psd1`,
  hook scripts and the files that assign reviewers.
- Restrict the shared repository the same way. If you follow a branch or moving tag there, a change
  to it runs in your application without a pull request in yours.
- When a check's definition changes, confirm that the expected test really ran against this commit.
- Dismiss earlier approvals when new commits arrive.
- Keep the production approval outside the repository. An approval on a GitHub environment, an
  Azure DevOps variable group or a GitLab protected environment can't be removed by editing a file.
  GitHub manual gate tags and GitLab manual promotion don't have that property. See
  [approvals and releases](approvals-and-releases.md#what-each-platform-enforces).

## Keep Secrets Out

- **Don't have one to leak.** Prefer [workload identity federation](../setup/authentication-options.md),
  which signs in without a stored client secret.
- **Store what remains on the platform.** Use [GitHub secrets](../config/github-secrets.md),
  [secret variables](../config/azdo-environment-variable-group.md),
  [GitLab variables and secrets](../config/gitlab-variables.md) or
  [Azure Key Vault](../usage/environment-value-sources.md), separately for each environment. On GitHub,
  prefer environment secrets: a workflow on any branch can read a repository secret. On GitLab, use
  environment-scoped variables and masked/protected secret variables where the plan supports them.
- **Read what EXPORT commits.** Configuration records, flow definitions and solution environment
  variables can all carry a value someone typed in. BUILD warns when solution source includes a
  [current environment-variable value](../config/warnings/alm-043-environment-variable-current-value-included.md).
  It doesn't scan for secrets, so turn on your Git platform's secret scanning if your plan has it.
- **Don't give credentials to untrusted code.** A pull request from a fork or an unreviewed branch
  can print any secret its job receives.

If a secret does reach Git, revoke or rotate it first. Removing it from the latest commit leaves it in
history and in every clone. Rewriting history is a second, optional step and doesn't make the old
value safe to use.
