# Building Releases

```mermaid
flowchart LR
    A[Repository Branch<br/>&lt;branchname&gt;] --> B[BUILD Pipeline]
    B --> C[Deployment artifacts]
    B --> D[GitHub and GitLab: Release assets]
    B -. Optional deployment validation .-> E[Dataverse validation environment]

    style A fill:#e1f5fe
    style C fill:#f3e5f5
    style D fill:#f3e5f5
    style E fill:#f3e5f5
    style B fill:#fff3e0
```

The `BUILD` workflow or pipeline creates a numbered package from your repository. You can
deploy that same package to multiple environments without rebuilding it. You can also
configure BUILD to deploy the package to a validation environment or run PAC Solution
Checker on the packed solutions. For where these checks fit beside setup warnings,
static analysis, Environment Analysis, and deployment assurance, see
[Quality And Validation](quality-and-validation.md).

See the [Git tag catalog](../config/git-tags.md) for the source BUILD tag,
solution content claims, deployment baseline pointers, and stable product
release tags.

## SemVer BUILD versions

Versions start from `1.0` unless you change it. When branches need distinct version lines, open
**Advanced > Version base and branch overrides** in guided setup, or use the CLI:

```powershell
./alm4d.ps1 tuning set --version-default 1.0 --branch-version main=2.0
```

See
[BUILD SemVer configuration](../setup/build-export-tuning.md#version-base-and-branch-overrides) for details.

> [!NOTE]
> **Advanced: version and artifact identity.** BUILD uses the CI run number as
> PATCH and the normalized branch name as the prerelease identifier; for example,
> `2.1.42-main` or `1.0.43-feat-abc` for `feat/abc`. Slashes and other branch
> punctuation become hyphens. The repository name remains in the displayed run
> name, not in the SemVer version. All BUILD versions and source tags retain
> this branch suffix; there is no stable build promotion workflow or pipeline.
>
> Every successful BUILD artifact includes `build-version.json`, which records
> the version, source branch and commit, platform, and exact run ID. DEPLOY and
> baseline validation consume the selected successful BUILD and its exact
> platform-specific artifacts; they do not change or rebuild the package.

## Prerequisites And Outputs

Before you build:

- Run [EXPORT](exporting-changes.md) first if configured solution folders are not yet in source control.
- Keep the `solutions` array in dependency order, and make sure every configured asset path exists.
- Make the environment variables required by configured Bicep and Terraform modules available. BUILD validates local modules and resolves their required variables even when the build is package-only.
- Provide a suitable authenticated identity for PAC Solution Checker and any connected hooks. A package-only BUILD without Solution Checker or connected hooks does not need a Dataverse target.

| Platform | Build output | How DEPLOY selects it |
| --- | --- | --- |
| Azure DevOps | Pipeline artifact `artifacts`, optional `solution-check-report`, SemVer prerelease source tag, and `build-version.json` | The `build` pipeline resource, selected automatically or through **Run pipeline > Resources** |
| GitHub Actions | Actions artifacts, successful BUILD prerelease assets, SemVer source tag, and `build-version.json` | Exact Release tag, BUILD name, or numeric BUILD run ID; latest-successful selection is also available |
| GitLab CI | BUILD job artifact `artifacts/`, optional `solution-check-report`, SemVer source tag and GitLab release, and `build-version.json` | Exact GitLab BUILD pipeline ID or successful BUILD pipeline on the branch; latest successful BUILD with artifacts is selected when no ID is supplied |

> [!NOTE]
> The build/run identity is not the same as a solution version. Multiple solutions in one
> build can have different versions, and several builds may reference one source commit.
> Use the exact build identity when deploying or selecting a baseline.

On GitHub Actions, each successful branch BUILD publishes the same separate
deployment archives as both Actions artifacts and GitHub prerelease assets:

- `artifacts.zip` — the deployment artifacts, including solutions, configured
  assets, scripts, configuration, and dependency locks.
- `solution-check-report.zip` — published when a solution-check report exists.

The prerelease assets and Actions artifacts contain the same deployment package.
Both retain the branch-suffixed BUILD tag and version. On GitLab CI, the successful
`build` job stores the deployment artifacts under `artifacts/` as a job artifact, and
BUILD creates the branch-suffixed tag and a GitLab release with the build metadata and
summary. DEPLOY downloads the top BUILD job artifact through the GitLab API and flattens
`artifacts/` to the deployment root.

The generated `BUILD` job handles pushes on configured branches. Azure DevOps sees the EXPORT commit as a push. On GitHub, [EXPORT explicitly dispatches BUILD](exporting-changes.md) with the exported branch and commit. The dispatch workflow must exist on the default branch. On GitLab, EXPORT pushes the commit and the push starts the generated `build` or `build-validation` job. An unchanged export doesn't start a build. [Require validation before merge](branching-strategies.md#build-validation-and-pull-requests) separately.

To build manually, select BUILD in **Actions > Run workflow** on GitHub, **Pipelines > BUILD > Run pipeline** in Azure DevOps, or run a GitLab pipeline on the branch with `ALM_OPERATION=build` (or start the generated `build` / `build-validation` manual job in a web pipeline).

### Artifact Layout

```text
artifacts/
  alm-config.psd1
  build-version.json
  scriptDependencies.lock.json
  managed-identities.json
  ALM4Dataverse.PackageDeployer.pdpkg.zip
  modules/
  solutions/
    ContosoCore.zip
    ContosoCore_managed.zip
  alm/
    alm-config-defaults.psd1
    pipelines/scripts/
  data/
  solution-check/
```

The artifact root contains `solutions/`, `alm/` and any configured `assets`, `data`
or Fabric workspace folders at their repository-relative paths. `modules/` and
`ALM4Dataverse.PackageDeployer.pdpkg.zip` exist only when `usePackageDeployer` is
enabled; the package is a copy of the deployment inputs for the preview Package
Deployer path. The `data/` entry shown
above is only an example of a configured folder; it appears only if the repository
configures a `data` folder or includes one in `assets`. Fabric workspace folders
configured under `fabric.workspaces` are packaged automatically. `solution-check/`
exists only when checks generate reports. `managed-identities.json` exists only when a solution configures `managedIdentities`;
it contains public certificate hash material used to report federated identity credential values.

> [!NOTE]
> **Advanced: packaged tooling.** The `alm` directory snapshots the shared repository,
> including its deployment scripts/defaults, while excluding `.git` metadata and
> maintainer-only content such as documentation, setup, tests, tools and the CLI. Git
> checkouts also omit files ignored by Git; GitHub action checkouts are archive extracts
> that already omit ignored and untracked files. The lock records the exact loaded PowerShell
> module versions and installed PAC version. Deployment uses these packaged scripts,
> settings, and versions instead of rebuilding source or using newer deployment scripts.
> Target-specific credentials/settings are still supplied at runtime.

### What BUILD excludes from the artifact

BUILD snapshots the shared repository into the artifact's `alm/` directory, excluding
`.git`, files ignored by Git in a Git checkout, and top-level maintainer-only entries:
`.agents`, `.devcontainer`, `.github`, `.gitleaks.toml`, `.gitignore`, `AGENTS.md`,
`cli`, `CONTRIBUTING.md`, `README.md`, `SECURITY.md`, `copy-to-your-repo`, `docs`,
`icon.png`, `logo.png`, `logo.svg`, `prepare-release.ps1`, `scripts`, `setup`,
`setup-azdo.ps1`, `setup-github.ps1`, `setup-gitlab.ps1`, `tests` and `tools`. It also omits the nested
maintainer-only `pipelines/maintenance` folder, which holds upstream release tracking
automation rather than deployment content. Linked or reparse paths fail instead of
being followed. `LICENSE`, `alm-config-defaults.psd1`, `pipelines` and other shared
folders remain packaged.

Put shared `[alm]` hook scripts and their supporting files outside the excluded
paths, in a packaged folder such as `custom-hooks/`, or DEPLOY fails with "hook script
not found". The same applies to your application repository: a deployment hook can only
use files that [assets](writing-hooks.md#register-and-package-it) put in the artifact.

Treat artifacts as executable deployment content: they include hooks and scripts.
Limit write access and never package secret values or sensitive data inadvertently. See
[Builds And Supply Chain](../concepts/builds-and-supply-chain.md) for what must stay out and how
to protect the code that ends up here.

## Repository configuration warnings

BUILD reports persistent repository configuration warnings before packing. These checks
are read-only: they inspect `alm-config.psd1`, the checked-in unpacked solution files and
the project files that the static analysis rules check, such as `package.json`, ESLint
configurations, `.csproj`, `Directory.Build.props` and `packages.config`. They never
connect to Dataverse, Entra or another external service. For example, when a
solution contains a Code App whose `power.config.json` display name does not match any
configured `codeApps` project, BUILD writes one warning naming the solution and app.
Static analysis checks report `ALM-100` to `ALM-114` when projects are missing the
recommended ESLint package, configuration or lint script, or recommended .NET analyzer
packages and settings. Project diagnostics report `ALM-115` and `ALM-116` when
detected npm or .NET projects do not appear to have tests, and `ALM-117` when a
detected technology has no enabled Dependabot or Renovate update configuration.

The same diagnostic rules are used by guided setup, which can additionally supply live
environment facts; setup validates the `staticAnalysis` configuration itself while
static analysis compliance warnings are reported by BUILD. Project diagnostics
`ALM-115` to `ALM-117` are file-based checks and also appear in guided setup dashboards.
Every warning has a stable ID and a
dedicated page in the
[configuration warnings reference](../config/configuration-warnings.md), including
live-only rules; those pages explain why BUILD marks them unassessed instead of guessing
when environment values, identities or other live data are unavailable. Warnings do not
fail the build, and components already present in the solution folder are not reported
as needing a mapping. Suppressed findings write a plain informational line with the
configured justification instead of a warning annotation; see
[suppressing warnings](../config/configuration-warnings.md#suppressing-warnings).
Repositories can also list warning IDs in `warningErrors` to make matching findings fail
BUILD as errors; see
[escalating warnings to errors](../config/configuration-warnings.md#escalating-warnings-to-errors).

### What to retain for a release

Keep the package, its source commit, the release tag or pipeline run ID, and the validation
reports. If you used an earlier build as the baseline, retain it too. GitHub, Azure DevOps and
GitLab delete these at different times, so check
[which evidence outlives the run](../concepts/builds-and-supply-chain.md#evidence-that-outlives-the-run)
before you need it.

Don't promote a diagnostic artifact from a failed run.
[Select this exact build in DEPLOY](deploying.md#choose-a-build-and-target).

## BUILD validation

BUILD validation has two optional parts: deploying the generated solution
packages to a Dataverse environment, and statically analyzing those packages
with PAC Solution Checker. Successful builds also run the
[Solution version collision guard](#solution-version-collision-guard), which is
separate from validation.

### Dataverse validation environment

This is a configured Dataverse environment that BUILD connects to using its
configured service connection, GitHub environment credentials or GitLab
environment-scoped project variables. BUILD first
authenticates and calls `WhoAmI` to confirm access. After generating the
deployment artifacts, it runs the normal deployment script from those
artifacts against the validation environment. This imports the packaged
solutions using the configured deployment and upgrade behavior and runs
configured deployment hooks. A failure to import, upgrade, or complete a hook
fails the BUILD run.

Before deploying either the baseline or candidate, BUILD copies the publishable
artifacts so deployment validation does not put Terraform state into what is published.
Failed builds can still publish partial diagnostics when that copy completed; an
interrupted or failed copy is not published. BUILD refuses to publish a staging tree
containing symbolic links, Terraform state files or `.terraform` directories. Remove
sensitive files from configured assets and hook outputs before retrying; this check does
not detect secrets in arbitrary files. On self-hosted runners, protect and clean working
and temporary directories according to your retention policy, because validation can
leave Terraform state there.

Setup can configure a shared validation environment for generated
BUILD pipelines/workflows, so builds from different branches deploy to that
same environment, or map each branch to its own. On Azure DevOps, each branch
mapping selects a separate job at runtime with its branch's own service
connection and variable group as compile-time settings; commits on a branch
without a mapping still build and publish artifacts but skip validation
deployment. The validation environment is separate from each branch's
`Dev-<branchname>` environment and from the environments in `DEPLOY-<branchname>`.

An Azure DevOps **Build validation** branch policy runs the pipeline on the pull
request's proposed merge (`refs/pull/<id>/merge`) rather than on the target
branch's own commit. BUILD treats the pull request's target branch as the
effective branch for that run, so the target branch's version line, validation
mapping and baseline selector apply. A pull request into `main` therefore builds
with `main`'s settings and version suffix even though the checked-out commit is
the merge result. A pull request whose target branch has no validation mapping
packs and publishes artifacts without deploying validation.

A branch name in a validation map becomes part of an Azure Pipelines job
identifier. Names may use letters, digits and standard branch punctuation such
as `/`, `-` and `_`; setup rejects names containing spaces or non-ASCII
characters because they cannot be escaped into a valid job identifier and would
stop the pipeline from compiling.

> [!CAUTION]
> Choose a non-production target that is safe to update repeatedly. BUILD does not reset
> it: solutions and hooks can change target state, and concurrent builds can interfere.
> Serialize builds or use separate validation targets. A baseline deployment does not
> restore a snapshot or guarantee a downgrade; keep the target compatible with the
> intended upgrade path and refresh it deliberately when needed.
>
> Successful validation proves deployment completed, not that end-user behavior is correct.

Turn on BUILD validation for a branch in guided setup's **Choose branches and environments** step, or
with `./alm4d.ps1 branch set <branch> --build-environment <name> --build-validation on`. Setup wires the
environment into BUILD. If you maintain the platform by hand, set
`branches.<branch>.buildValidation.environmentName` in `alm-config.psd1` to a matching Power Platform service connection and
`Environment-<name>` variable group, then run `setup-azdo.ps1 -ApplyConfig`. GitHub
Actions uses the same name for the BUILD job's GitHub `environment` and the action's
`environment-name` input. GitLab uses the convention `Build-<branch>` as the BUILD job's
GitLab environment and writes `buildValidation.environmentName`; setup rejects other
validation environment names for GitLab. On GitLab merge-request pipelines or refs under
`refs/merge-requests/`, BUILD uses `CI_MERGE_REQUEST_TARGET_BRANCH_NAME` as the effective
branch for versioning and validation settings.
The credentials and deployment settings must be available to that job. See
[Azure DevOps setup](../setup/azdo-manual-setup.md),
[GitHub setup](../setup/automated-setup.md) and [GitLab CI manual setup](../setup/gitlab-manual-setup.md).

### Optional baseline release

BUILD validation can deploy a previously successful BUILD package before the
candidate package. This is useful when the validation environment needs the
same installed-solution baseline that a target environment currently has.
Both packages are deployed with the normal deployment process and their own
packaged configuration. If a configured `@environment-name` has no successful
deployment pointer yet, BUILD warns and validates only the candidate. Other
baseline resolution, download, or deployment failures fail BUILD before the
candidate is deployed.

Choose the baseline for each validated branch in **Choose branches and environments**, or with
`./alm4d.ps1 branch set <branch> --baseline <value>`. Both store it as
`branches.<branch>.buildValidation.baselineRelease`. A branch-level value takes precedence over the
legacy top-level `buildValidation.baselineRelease`, which applies only to branches
without that key. Setup copies the legacy value into branch settings when it converts
a repository that predates the `branches` map:

- Leave it empty to deploy only the current candidate.
- Use `@<environment-name>` to resolve the most recently successfully
  deployed BUILD run recorded for that deployment environment.
- Use a fixed build identifier: an Azure DevOps BUILD run ID or build number;
  a GitLab BUILD pipeline ID or release tag; or a GitHub BUILD run ID or GitHub Release tag.
  GitHub resolves a run ID to its Release and downloads the durable `artifacts.zip` asset,
  not the expiring Actions artifact. GitLab resolves a numeric pipeline ID (including
  from a release description) or the deployed pointer tag and downloads the BUILD job artifact.

Setup asks for a baseline source deployment environment separately
from the Dataverse validation target. It also offers a no-baseline choice and a typed
fixed BUILD run ID, build number, or release tag.
On initial use, the selected source may not yet have a successful deployment;
the first BUILD then warns and deploys only the candidate. After a successful
`DEPLOY` to the source, subsequent builds use that deployed version as the
baseline. Do not select the BUILD validation target as the baseline source:
BUILD does not update deployment pointers when it writes to its validation
environment.

> [!NOTE]
> **Advanced: older deployment pointers.** For environments deployed before build-ID
> pointers were introduced, the resolver uses the existing source-commit pointer to find
> a unique successful build. If more than one successful build matches that commit,
> configure a fixed build identifier to avoid guessing which package was deployed.

GitHub release cleanup keeps Releases referenced by active deployment pointers,
so their packaged baseline assets remain available. A fixed GitHub baseline
Release must also be retained (cleanup may remove an old Release that is no
longer an active deployment). Azure DevOps baseline artifacts must be retained
by the project’s pipeline retention policy. GitLab baseline artifacts must be retained
by the project's job artifact and release settings. If the referenced Release,
pipeline artifact or GitLab job artifact has been removed, BUILD fails with a
resolution/download error; choose a retained baseline or adjust retention.

### PAC Solution Checker

When `solutionCheck.enabled` is `$true` globally or for an individual
solution, BUILD runs `pac solution check` against that solution's packed
solution zip before deploying. This is a static solution-quality check; it
reports rule findings and does not replace deployment validation or run
functional tests in an environment. If the checker fails its threshold, BUILD
fails and the validation deployment does not proceed.

`solutionCheck.failThreshold` determines the severity at which findings (or
higher) cause BUILD to fail (default: `Critical`), and
`solutionCheck.maxParallel` limits how many solution checks run concurrently (default: `4`). The checker
uses the runner's non-interactive Azure identity context. A Dataverse
deployment validation environment is optional for PAC Solution Checker if that
identity context is otherwise available. See [Solution Check configuration](../setup/solutions-and-solution-checker.md#solution-checker)
for configuration examples, settings, authentication behavior, and reports.

### Monitor A BUILD

#### Azure DevOps

1) Navigate to the **Pipelines** area of your AzDO project.
2) Select the **All** tab and navigate to the folder with the same name as your repo. (If you only have one repo, this will be the same as your project name by default.)
3) Select the `BUILD` pipeline and then select an instance of the job.
4) The view will switch automatically to show progress. Wait until it is shown as successful.

#### GitHub Actions

1) Navigate to the **Actions** tab of your repository.
2) Select the **BUILD** workflow from the left panel.
3) Select the running workflow run. Wait until it is shown as successful (green checkmark).
4) Open the repository's **Releases** page and find the Release for the build tag.

#### GitLab CI

1) In your GitLab project, open **Build > Pipelines** and select the pipeline for the branch.
2) Open the `build` or `build-validation` job and wait until it succeeds.
3) Open **Deploy > Releases** and find the release for the build tag, or download the BUILD
   job's `artifacts/` artifact. The pipeline ID is the build identity used by DEPLOY.

### What Happens During BUILD

- BUILD stops before packing if a configured solution has no exported files. Run EXPORT to add them, or remove the solution from the configuration.
- Solutions are packed from `solutions/<unique-name>` into both managed and unmanaged packages through the Dataverse PowerShell module/PAC tooling.
- The optional PAC Solution Checker and Dataverse deployment validation run as described in [BUILD validation](#build-validation).
- If you've configured any hook extensions in `alm-config.psd1`, these will be executed and can add to the build steps and the assets.
- Any additional paths configured in `assets` will be copied to the build assets.
- The configuration, shared scripts/defaults (excluding `.git` metadata, maintainer-only docs/setup/tests/tools/CLI, and Git-ignored files when copying from a Git checkout), and dependency lock are copied to the build assets. Runner images, external services, and runtime environment settings are not frozen by this snapshot.
- When `usePackageDeployer` is enabled, BUILD saves the locked PowerShell modules under `modules/` and `ALM4Dataverse.PackageDeployer.pdpkg.zip` is built or updated from the staged artifact for the preview Package Deployer path. BUILD and managed DEPLOY require a Windows runner when this setting is enabled and stop with a clear Windows requirement on other platforms. IMPORT never uses Package Deployer, skips package generation, and keeps the script deployment path. See [Package Deployer preview](../setup/build-export-tuning.md#package-deployer-preview).

### BUILD phase timings

BUILD records how long each phase takes and prints a timing table when the build completes.
CI run summaries append the same table so slow stages can be identified from the run
result without replaying logs. Entries include dependency installation, each Code App
and Power Pages code site build (with separate `npm ci` and `npm run build` durations),
validation and build commands, packing, solution checks, artifact staging and
publication, and the validation deployment phases. Validation deployment entries cover
baseline and candidate work separately, including preflight and backup, hooks, solution
imports, publishing, Playwright project/browser/test work, each Power Pages code site
and classic site upload, data and infrastructure deployment, and verification.

Code App and code site builds run concurrently up to `build.maxParallel` with output
replayed in configuration order; see
[Build Processing](../setup/component-mappings.md#mapping-reference). Validation deployment
mutations remain ordered: solutions import in dependency order, hooks run in configured
order, baseline always precedes candidate, Power Pages sites upload one at a time
because they share the target environment and PAC profile, and Playwright projects or
account test groups are not split across parallel runs because they sign in and mutate
the same target environment. PAC uploads records in concurrent batches within each
classic site upload.

Code App and Power Pages code-site projects are eligible for parallel builds when
their output paths don't conflict and they don't share an npm workspace: BUILD runs
them concurrently up to `build.maxParallel` (default 2, set `build.parallel` to
disable) and replays output in configuration order. Projects with shared output paths
or workspace dependencies stay sequential, as do all validation-deployment mutations
below — parallelism speeds up producing the artifact, never the ordered deployment
of it. Each phase, parallel or not, gets its own timing entry above.

For local runs without a provided timing file, BUILD writes `build-timings.json`
inside the staging directory, and deployment writes `deployment-timings.json` beside the
artifact. CI runs keep timing data in the runner temporary directory and include it in
the operation summary instead of changing the published artifact.

### Use BUILD As A Merge Gate

The BUILD result is useful as a merge gate: a failed build or enabled solution check marks that branch's build as failed. ALM4Dataverse does not automatically add branch protection or PR policies. Configure those in your source-control platform if a PR must not merge until validation succeeds:

- **Azure DevOps**: add a **Build validation** branch policy for the target branch and select the BUILD pipeline. The policy's pull-request runs use the target branch's version line and validation mapping, and BUILD deploys validation for the mapped target branch when the mapping includes it.
- **GitHub**: add the BUILD status check to the target branch's ruleset or branch protection required checks. The generated BUILD workflow is triggered by pushes, not by `pull_request`; it checks the pushed branch commit. If policy requires validation of the generated PR merge result, configure a PR-triggered workflow or merge-queue validation separately. A BUILD that EXPORT starts can leave the required check pending; if it does, run BUILD manually on the source branch. See [validating a pull request](branching-strategies.md#build-validation-and-pull-requests).
- **GitLab**: require the `build` or `build-validation` job to pass with merge request approval rules or protected branches. The generated GitLab pipeline runs `build-validation` on pushes to configured branches, and merge-request refs use `CI_MERGE_REQUEST_TARGET_BRANCH_NAME` for branch settings.

### Solution Check Report Outputs

- In build artifacts under `solution-check/`
  - `summary.md`
  - `solution-check-summary.json`
  - per-solution PAC logs/output
- As a dedicated CI artifact named `solution-check-report` for quick access from pipeline/workflow results.

If checks fail, the logs clearly state which solution breached the configured threshold and what the highest severity was.

### What To Do Next

- Check the run result, enabled validation results, and reports before promoting.
- GitHub DEPLOY prefers Release assets with Actions-artifact fallback; Azure DevOps DEPLOY uses the selected pipeline artifact; GitLab DEPLOY downloads the selected BUILD job artifact. See [Deploying](deploying.md).
- Failed builds may publish partial artifacts for diagnosis. Do not use them as successful release packages.

## Solution version collision guard

BUILD checks each solution package against its solution version to prevent
different content from being published with the same version number. Identical
rebuilds are allowed; on a content mismatch, BUILD fails and asks you to increment
the solution version. The check is enabled by default and can be disabled with
`build.versionCollisionGuard = $false`.

> [!NOTE]
> **Advanced: collision records and requirements.** After packing and solution
> checks succeed, BUILD fingerprints the contents of each managed and unmanaged
> solution package and records the fingerprint against that solution's four-part
> version with an annotated Git tag:
> `alm4dv/solution-content/<solution-unique-name>/<version>`. The tag push is an
> atomic claim. This includes mapped outputs produced by BUILD commands, even
> when those generated files are not tracked by Git.
>
> IMPORT also uses BUILD to pack a temporary unmanaged package, but skips the
> content claim because that package is deployed directly rather than published
> as a release artifact. When `usePackageDeployer` is enabled, IMPORT also skips
> Package Deployer package generation because Package Deployer applies only to DEPLOY.
>
> The guard requires the BUILD identity to fetch from `origin` and create tags.
> GitHub BUILD already requests `contents: write`; Azure DevOps needs repository
> tag-creation permission for its build identity; GitLab needs a token that can push tags
> (`GITLAB_PUSH_TOKEN` or `GITLAB_TOKEN` when the job token cannot). Do not delete or force-update
> content-claim tags. A claim is created after solution checks and before
> artifact publication; a later failure may leave a claim behind, which
> intentionally favors a version gap over allowing the same version to identify
> different content.
>
> Content claims are introduced prospectively. Before enabling concurrent builds
> for an existing release line, verify that previously published artifacts do not
> already reuse a solution version for different content; the guard cannot infer
> historical package contents from existing EXPORT reservation tags. See
> [Build Processing](../setup/component-mappings.md#mapping-reference) for configuration.

### Agent file attachment name workaround

PAC CLI currently decodes percent-encoded botcomponent file attachment names when it
unpacks a solution, turning names such as `references%2FREFERENCE-doc.md` or
`Orders%2C%20Subscriptions%20%231.md` into folders or decoded characters. Packing that
source again produces entries Dataverse cannot resolve during import, and names with
hashes can stop PAC CLI packing. EXPORT restores the exact encoded names from each
component's `botcomponent.xml`; BUILD repairs legacy decoded source before packing and
repairs packed archives before checks, fingerprinting and import; DEPLOY also repairs
packed archives before import. This
workaround is enabled by default and can be disabled with
`workarounds.agentFileAttachmentPaths = $false`; see
[Workarounds](../setup/build-export-tuning.md#agent-file-attachment-workaround) for details.

## GitHub Release cleanup

The copied CLEANUP-RELEASES workflow runs on delete events, daily at **03:17 UTC**, and
manually. Keep it on the default branch for scheduled runs. It operates only on Releases
recognized by ALM4Dataverse build metadata, not arbitrary Releases.

For existing branches it retains the newest `max-releases-per-branch` builds (default
`10`), plus Releases referenced by active annotated `deployed/<environment>` pointers.
For deleted branches it removes managed Releases except those protected by active
pointers. The count can therefore exceed the configured cap.

Before deleting a Release, cleanup creates an annotated
`alm4dataverse/metadata/<release-tag>` tag containing branch, build name, source commit,
and BUILD run ID. This metadata preserves identity, **not the deleted asset files**.
Cleanup does not delete the source version tag, the gate tags, or Actions artifacts.
Legacy lightweight environment pointers do not contain the Release-tag metadata used
by the retention protection; review older deployments before cleanup.

To change retention, adjust the cleanup workflow's default or run CLEANUP-RELEASES manually with
a positive `max-releases-per-branch`.

> [!CAUTION]
> Cleanup has no dry-run input. Check which baselines and recovery builds you must retain
> first. A fixed baseline not referenced by an active pointer can still be deleted.
> GitHub baseline validation requires its Release asset; ordinary DEPLOY's Actions
> fallback only helps while that artifact remains retained. Metadata tags do not preserve
> deleted asset files.

Azure DevOps retention is controlled by project/pipeline policy, not this GitHub workflow.
GitLab job artifact and release retention are controlled by project CI/CD settings and
edition limits. Retain deployed and baseline builds explicitly where needed. On GitHub,
Actions artifacts request 90-day retention subject to platform policy; Release cleanup is a
separate policy. On GitLab, generated jobs request 90-day BUILD artifacts and 30-day
deployment or comparison artifacts, subject to project retention.
