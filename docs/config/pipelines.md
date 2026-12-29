# Pipeline, Action, And Script Reference

Use this reference when customizing workflows or pipelines that use the shared
automation. For ordinary operation, follow
the [usage guides](../start-here.md#i-already-use-it). Solution and hook settings are in
the [ALM configuration reference](alm-config.md).

Looking for something else? [Setup script parameters](setup-script-parameters.md) and [running the scripts
directly](direct-powershell.md) have their own pages.

## GitHub Composite Actions

Setup generates workflows in the application repository's
`.github/workflows/` from `alm-config.psd1`; the shared actions own the steps inside
each job. These are composite actions invoked from `steps`, not reusable workflows
invoked directly from `jobs`. Only `CLEANUP-RELEASES` is copied as-is from the shared
repository's `copy-to-your-repo` scaffold.

Job placement is configured in the `runner` section of
[`alm-config.psd1`](../setup/advanced-settings.md#job-runners). Setup resolves the platform default
and any job-scope override into the generated workflow. The shared action or template
does not choose a different runner at runtime.

The templates reference `ALM4Dataverse/ALM4Dataverse/.github/actions/<action>@main`.
Setup substitutes its selected ALM4Dataverse ref.

> [!TIP]
> Pin a tested release tag or commit for controlled upgrades. Update all generated action
> references and the cleanup workflow consistently. A private fork must also allow
> application repositories to use its actions.

### Common Inputs

| Input | Required | Default | Meaning |
| --- | --- | --- | --- |
| `shared-template-version` | No | `''` | Shared template version the workflow was generated for. A missing or stale value stops the workflow with an instruction to regenerate it with setup. |
| `vars-json` | No | `{}` | Pass `${{ toJSON(vars) }}` to supply repository and selected environment variables. |
| `secrets-json` | No | `{}` | JSON object of explicitly selected secrets mapped to runtime variable names. Use `toJSON(secrets.NAME)` for each value. |

> [!IMPORTANT]
> Action inputs do not select a GitHub job environment. For environment-scoped values,
> set `jobs.<id>.environment` as well as the action's `environment-name`, using identical
> names. See [credentials and value precedence](github-secrets.md).

### Apply Config

Source: [apply-config action](../../.github/actions/apply-config/action.yml). Runs the
shared setup entrypoint from the action's own checkout ref and commits the regenerated
workflows, so the static `APPLY-CONFIG` workflow never needs regeneration. With
`preview` enabled it shows the changes that would be committed without pushing them.

| Input | Required | Default | Meaning |
| --- | --- | --- | --- |
| `github-token` | No | `github.token` | Token used to clone and push the application repository. Optional. GitHub blocks that token from changing workflow files, so a run that changes them puts those files in `replace-github-workflows/` in the pull request and uploads them as the `apply-config-files` artifact only if the pull request cannot be created. See [apply configuration](github-secrets.md#apply-configuration). |
| `repository` | No | `${{ github.repository }}` | Application repository as `owner/name`. |
| `preview` | No | `false` | When `true`, applies the committed configuration and shows the resulting file changes without committing or pushing them. |
| `shared-repository` | Yes | None | Shared ALM4Dataverse repository that contains the action and the setup source; generated workflows pass the repository recorded in `alm-config.psd1`. |
| `shared-ref` | Yes | None | ALM4Dataverse branch, tag or commit checked out for the setup source; generated workflows record the version from `alm-config.psd1`. |

### Build

Source: [build action](../../.github/actions/build/action.yml).

| Input | Required | Default | Meaning |
| --- | --- | --- | --- |
| `build-name` | Yes | None | Repository-prefixed display name retained for run selection; SemVer tags are resolved separately from `alm-config.psd1`. |
| `source-ref` | No | `''` | Checkout ref or commit; empty uses `github.sha`. Dispatch workflows pass the exported commit SHA. |
| `source-branch` | No | `''` | Source branch recorded for Release metadata and deployment dispatch. Custom workflows should supply it explicitly. |
| `environment-name` | No | `''` | Nonempty enables authentication and baseline/candidate deployment validation. |

Outputs: `run-id` (numeric Actions run ID), `run-name` (the supplied display name), `build-version` (branch-suffixed SemVer), `release-tag` (the same suffixed version as a source tag), and `release-url`.

Build artifacts are uploaded as `artifacts` and, when present, `solution-check-report`, with a requested 90-day retention. Upload steps run even after failure to aid diagnosis; partial artifacts from a failed run are not a deployable release. Successful builds publish `artifacts.zip` and optionally `solution-check-report.zip` as prerelease assets, then send a branch-scoped deployment dispatch. See [building releases](../usage/building-releases.md).

### Export

Source: [export action](../../.github/actions/export/action.yml).

| Input | Required | Default | Meaning |
| --- | --- | --- | --- |
| `commit-message` | Yes | None | Message for the commit containing exported changes. |
| `environment-name` | No | `''` | Credential/value environment; empty resolves to `Dev-<github.ref_name>`. |
| `dev-environment-label` | No | `''` | Label passed to the script and export hook context; empty resolves to `Dev-<github.ref_name>`. Does not select a Dataverse URL. |

Outputs: `pushed` (`true` or `false`) and `pushed-sha` (the new commit SHA, empty when nothing was committed).

The action commits all working-tree changes, pushes to the selected branch, and sends `alm4dataverse-export-build` through `repository_dispatch` only when it created a commit.

> [!NOTE]
> **Advanced: solution version reservations.** Changed solutions reserve their
> versions with non-force-pushed tags under `alm4dv/solution-version/`. The
> GitHub token therefore needs `contents: write`. The target BUILD workflow
> must be present on the repository's default branch. Configure an optional
> `WORKFLOW_DISPATCH_TOKEN` through `secrets-json` only when repository policy
> requires a separate token.

### Import

Source: [import action](../../.github/actions/import/action.yml).

| Input | Required | Default | Meaning |
| --- | --- | --- | --- |
| `environment-name` | No | `''` | Credential/value environment; empty resolves to `Dev-<github.ref_name>`. |
| `source-commit` | No | `''` | Full 40-character commit SHA to check out for IMPORT; empty checks out the selected workflow branch. |

No action outputs. Imports a fresh build of the selected source as unmanaged solutions. Build hooks, enabled checker rules, and deployment hooks run. It does not publish a BUILD Release or advance a deployment pointer.

### Deploy

Source: [deploy action](../../.github/actions/deploy/action.yml).

| Input | Required | Default | Meaning |
| --- | --- | --- | --- |
| `environment-name` | Yes | None | Target credential/value environment and deployment identity. |
| `previous-environment-name` | No | `''` | Predecessor environment for manual promotion's same-build gate. Empty means first stage. |
| `promotion-mode` | No | `manual-gate-tag` | `manual-gate-tag` or `environment-approval`. Generated DEPLOY workflows use `GitHubDeploymentPromotionMode`. Check the selected mode and the actual environment rules. |
| `trigger-branch` | No | `''` | Branch owned by this deployment workflow. Set it explicitly on every stage. |
| `github-context-json` | Yes | None | Pass `${{ toJSON(github) }}` unchanged. |
| `caller-inputs-json` | Yes | None | Pass `${{ toJSON(inputs) }}` unchanged. |

No action outputs. Build selection comes from the workflow's `build-run-name` and `target-environment` dispatch inputs, or the automatic dispatch payload. Do not invent additional action inputs with these names.

The selector accepts a Release tag, exact BUILD name, or numeric BUILD run ID; blank selects the latest successful BUILD from the selected branch. It validates branch/build identity, prefers Release assets, and can fall back to retained Actions artifacts. See [deployment modes and recovery](../usage/deploying.md).

### Environment Analysis

Source: [analyze-environment action](../../.github/actions/analyze-environment/action.yml).
Setup generates one `COMPARE` workflow or pipeline for all configured deployment
environments. Scheduled runs occur daily at 03:17 UTC and include only the
branch/environment pairs opted in through `scheduledAnalysisEnvironments`. Setup
asks about each environment; the default is off. Manual runs select one pair from
all configured deployment environments, including those left out of the schedule.
The stage fails when the report finds one or more confirmed environment drift
differences. Deployment-impact risks do not fail the stage.

> [!WARNING]
> **PREVIEW:** Environment Analysis is a preview feature. Results could be incomplete
> or incorrect. Verify important findings in the target environment before relying on
> the report for deployment decisions.

The workflow has `actions: read`, `contents: read`, and `id-token: write` permissions.
It compares the latest successful BUILD on the selected branch (the proposed build)
with the build recorded by the `deployed/<environment>` pointer (the last deployed
build). If no deployment pointer exists, it can still report possible changes in
the proposed build, but cannot check environment drift. The action downloads
retained Actions artifacts, falling back to the BUILD Release asset when needed.
Each run publishes `environment-analysis-report.json` as a workflow artifact whose name includes the branch and environment.
The report is published before a confirmed-drift failure so the findings remain
available for review. If no deployed build is recorded, drift cannot be checked;
that unassessed state does not count as a confirmed difference.
The generated action receives `environment-name` and `branch-name` to select the
target and proposed build; it also accepts the common shared-template and
authentication-variable inputs above.

The report includes separate environment drift and deployment impact sections,
build IDs, observed differences (including installed solution versions and unmanaged
customizations), possible changes, and component types that could not be fully
compared with the environment. Package-file differences are advisory; they are not
an import simulation and may include environment-specific metadata. Each solution
reports the package kind and path selected the same way DEPLOY selects it: managed
(`<name>_managed.zip`) by default, or unmanaged (`<name>.zip`) when the solution sets
`deployUnmanaged`. The generated COMPARE workflow does not pass the global
`UseUnmanagedSolutions` switch because it compares DEPLOY outputs; direct analysis
runs can pass it to force unmanaged packages. Unmanaged solutions are exported for
package comparison. Managed solutions cannot be exported, so their components are
compared by ID when the packages provide one. Missing IDs and managed package-file
changes remain unassessed. The connection needs read access to the solution inventory
and configured data tables, plus export permission for unmanaged solutions. Failure
to query or export stops analysis rather than returning a success-shaped report.

Candidate and baseline configurations are loaded through the same merged
configuration path as DEPLOY, including the artifact's shared/fork defaults. Inherited
solutions, hooks, settings, modules, data and other configured analysis therefore
appear in the report even when the application configuration omits them.

The report compares configured deployment hook files between the last deployed build
and the proposed build by path and content hash. It lists added, changed and removed
hook files with unknown effects; it never runs hook code, so it cannot say what those
hooks will change. A hook path that is not packaged in both builds, or that resolves
outside the build artifact, is listed as not compared. Inherited fork hooks appear in
the configured-items inventory with the same unassessed reason.

Every other step in the [deployment sequence](../usage/deploying.md#deployment-sequence)
is covered by a report section or named in `UnsupportedConfiguredComponents` with a
reason. That inventory includes CMR apps, process ownership and activation,
customization publishing, solution import mode and same-version skip decisions,
infrastructure module parameter values, managed identity ID replacement, and data
drift since the last deployed build. CMR apps are deployed through the Power Platform API
outside Dataverse, so the report does not inspect the target app or its built files.

The report catalogs component types exposed by the target's
`solutioncomponent.componenttype` metadata, then adds types found only in solution
packages or optional Dataverse summaries. Components are matched by type and package
ID, or by type and schema name when an ID is absent. Newly introduced component
types are included rather than silently skipped. A component that cannot be matched
is listed as not compared, with the reason.

Optional Dataverse summary tables and entity metadata can identify a component's
table and record name. This information adds detail but is not required for package
comparison. The Markdown and JSON reports include component types and matching
details for entries in the last deployed build, proposed build, and current
environment. When a component maps to a Dataverse table and its target record is
present, the report links to that record. Links are omitted when the table or target
record cannot be identified.

Configured Bicep and Terraform modules are assessed with plan-only commands. Bicep
uses Azure What-If; Terraform runs `plan` and never `apply`. The report lists resource
actions and identifiers or Terraform addresses, but not parameter values or raw
command output. A failed plan is marked as not assessed. Azure What-If `Ignore`
results and `Deploy` results from resource-ID-only output are also marked as not
assessed because they cannot confirm whether a resource will change. Terraform can
read remote state and run configured Terraform plug-ins and data sources while planning, so
only use this analysis with trusted module code. It may briefly acquire Terraform's
normal state lock, but does not apply the plan.

SharePoint PnP template sets are listed by file, but are not compared with a live
SharePoint site. They appear as not compared in the report and in the unsupported
configured-items list. Analysis does not sign in to SharePoint or apply templates.

Configured `securityAssignments` are compared with the target using the same planner
as DEPLOY. The report shows direct role, column security profile, and owner-team
membership additions and removals, plus rules that could not be assessed. Replace is
compared only within its role business unit; roles inherited through team membership
and roles from other business units are not included. An environment matching
`securityAssignments.excludeEnvironments` is reported as **Excluded** with the matching
pattern and is not treated as unassessed. Analysis never changes security.

### Run UI Tests

Source: [run-tests action](../../.github/actions/run-tests/action.yml). Used only by
the generated `TEST.yml` workflow. It runs Playwright against the selected development
environment without exporting or changing solutions. The calling workflow must check out the
application at `self` and ALM4Dataverse at `alm`.

| Input | Required | Default | Meaning |
| --- | --- | --- | --- |
| `environment-name` | Yes | None | GitHub environment whose `DATAVERSE_URL`, usernames and test-account secrets are used. The generated workflow sets `Dev-<branch>`. |
| `test-filter` | No | `''` | Optional Playwright `--grep` expression. |
| `shared-template-version`, `vars-json`, `secrets-json` | No | See [common inputs](#common-inputs) | The generated workflow maps only the credential secrets for the selected Playwright `accountAuthentication` method and configured account slots. |

No action outputs. The action fails the workflow when tests ran and failed, even when
`playwright.failOperation` is `false`, because a manual test run is itself the operation.
The generated workflow attaches the interactive `playwright-report` artifact and
JUnit `playwright-results` artifact when the test run produced report or result files,
regardless of the test outcome. Uploads are skipped when no files exist, so a successful
run is not marked partially successful only because Playwright tests are disabled.

### Workflow Settings And Permissions

Each generated workflow starts with a notice that it comes from
`alm-config.psd1` and that direct edits are unsupported: change `alm-config.psd1`,
commit it, and apply it again (the APPLY-CONFIG workflow or `-ApplyConfig`) to
regenerate the workflow.

GitHub Actions, Azure DevOps and GitLab CI write a Markdown run summary for BUILD,
EXPORT, IMPORT and DEPLOY with the result, target, build identity, artifacts or tags,
and next action. COMPARE writes its environment comparison report as the summary.
Warnings and errors use each platform's native annotations where available, and
configuration dumps and debug details stay hidden unless debug logging is enabled
(`ALM_CI_DEBUG=true` for local runs, or the platform's own debug option).

| Workflow | Trigger | Declared token permissions |
| --- | --- | --- |
| `BUILD` | Branch pushes, manual dispatch, export dispatch | `contents: write`, `actions: read`, `id-token: write` |
| `EXPORT` | Manual dispatch with commit message | `contents: write`, `actions: read`, `id-token: write` |
| `IMPORT` | Manual dispatch | `contents: read`, `id-token: write` |
| `DEPLOY-<branch>` | Manual dispatch and, in approval mode, branch-scoped build dispatch | `contents: write`, `actions: read`, `id-token: write` |
| `COMPARE` | Daily at 03:17 UTC and manual target selection | `actions: read`, `contents: read`, `id-token: write` |
| `CLEANUP-RELEASES` | Delete events, daily at 03:17 UTC, manual dispatch | `contents: write` |

`id-token: write` permits OIDC authentication; it does not grant Dataverse permissions. `contents: write` supports commits, dispatches, Releases, and/or deployment tags depending on the workflow. Grant only what each job needs, subject to organization policy.

Shipped GitHub workflows run on `ubuntu-latest` with `timeout-minutes: 360`.

> [!IMPORTANT]
> The deployment workflow uses a concurrency group per environment with
> `cancel-in-progress: false`. A newer run waits instead of cancelling an in-progress
> deployment, because a cancelled job does not stop a Dataverse import that is already
> running server-side. Cancel a deployment manually only after confirming the target
> operation has finished or accepting the recovery steps. Approval and concurrency are
> separate controls.

Generated GitHub workflows serialize mutating runs per target: DEPLOY jobs use one group
per deployment environment, EXPORT and IMPORT share the group for the branch's
`Dev-<branch>` environment, and BUILD validation jobs use the group for their selected
validation environment. A lock is declared inside each generated workflow, so it
applies across all runs of those workflows in the repository.

Azure Pipelines has no YAML concurrency group. Instead, generated BUILD, EXPORT, IMPORT
and DEPLOY stages declare `lockBehavior: sequential`, and setup adds an **Exclusive lock**
check to each `Environment-<name>` variable group. Pipelines that use the same shared
variable group therefore wait for the current holder before starting a mutating stage.
On a branch, EXPORT and IMPORT use `Environment-Dev-<branch>`; BUILD validation and
DEPLOY use `Environment-<environmentName>`. Because Azure DevOps cannot create that
resource check from template YAML alone, reusing a manually created variable group
requires adding the Exclusive lock check in Azure DevOps. Approval checks remain
separate, as on GitHub.

The platforms differ in how they hold waiting runs. GitHub's concurrency group keeps one
running and replaces older pending runs with the newest pending run; Azure Pipelines
`lockBehavior: sequential` lets waiting runs proceed in order. In both cases an
already-running deployment is not cancelled by the normal concurrency control.

Parallel export workers, per-solution hook workers, configuration-data workers and
operation-budget waits use `importTimeoutSeconds` (or an explicit `WaitTimeoutSeconds`
parameter for direct calls) as a bounded wait. A worker that does not finish or release
its operation slot within that time fails the operation with the active worker details
instead of waiting for the platform job timeout. Waits reset after a worker completes
normally, so long multi-step phases are bounded per completed operation rather than by
one fixed phase duration.

REST calls in pipeline runtime scripts, GitHub composite action helpers and generated
workflow actions pass an explicit timeout (30 seconds by default; 120 seconds for file
downloads and all CMR API calls). Idempotent GET and HEAD requests, including CMR API
GET calls, retry transient network, timeout, 408, 425, 429 and selected 5xx failures up
to three total attempts; token endpoint POST requests explicitly opt into the same small
bounded retry. Other mutations are attempted once and are never replayed implicitly. This
retry policy does not wrap interactive `alm4d` CLI calls to GitHub, Azure DevOps or GitLab, setup authentication
helpers or the upstream-release fork automation, which rely on their command or platform
timeouts.

The cleanup workflow invokes a **reusable workflow**, unlike the five composite actions. Its `max-releases-per-branch` number input defaults to `10`. Use a positive retention count; the workflow treats zero as the default. Active deployment-pointer Releases may be retained beyond the cap. See [cleanup behavior](../usage/building-releases.md#github-release-cleanup).

## GitLab CI Pipeline

Setup generates `.gitlab-ci.yml` in the application repository from `alm-config.psd1`.
The file clones the shared ALM4Dataverse project into `alm` and invokes
`pipelines/scripts/gitlab-run-job.ps1` for each operation. Like the GitHub Actions and
Azure DevOps pipelines, jobs are shared across branches: `apply-config`, `export`,
`build`, `import`, `test` when Playwright UI tests are enabled, and one
`deploy-<environment>` and `compare-<environment>` job per unique deployment environment
used by the configured branches. Rules compare `CI_COMMIT_REF_NAME` against the configured
branch list, so only matching branch jobs run. Deployment and comparison rules also match
an explicit `ALM_BRANCH` override.

GitLab environment names follow fixed conventions so one job can run for many branches.
The development environment for a branch must be `Dev-<branch>`, and a branch's BUILD
validation environment must be `Build-<branch>`. Setup writes these names and rejects
other names. Export, import, test and non-validation build jobs attach
`Dev-$CI_COMMIT_REF_NAME`; BUILD validation jobs attach `Build-$CI_COMMIT_REF_NAME`.
Deployment and comparison jobs attach their literal configured deployment environment.
Attaching an environment exposes its environment-scoped project variables to the job and
adds environment claims to the GitLab ID token. The token subject remains branch-scoped
for every job on that branch.

The generated pipeline declares these variables:

| Variable | Meaning |
| --- | --- |
| `ALM_SHARED_REPOSITORY` | Shared ALM4Dataverse project path. |
| `ALM_SHARED_REF` | Shared project branch, tag or commit. |
| `ALM_SHARED_TEMPLATE_VERSION` | Shared template version the pipeline was generated for; a mismatch stops the job with a regeneration instruction. |
| `ALM_OPERATION` | Optional operation selector: `export`, `build`, `deploy`, `import`, `compare`, `test` or `apply-config`. |
| `ALM_ENVIRONMENT` | Target environment for `deploy` or `compare`. |
| `ALM_BRANCH` | Source branch for `deploy` or `compare`; overrides the pipeline ref when set. |
| `ALM_BUILD_ID` | Optional BUILD pipeline ID for `deploy` or `compare`. |
| `ALM_COMMIT_MESSAGE` | Commit message for `export`. |
| `ALM_DEFAULT_BRANCH` | Repository default branch passed to the job scripts. |
| `ALM_REQUIRES_DATAVERSE` | Whether configured environments require Dataverse. |
| `ALM_DEPLOYMENT_PROMOTION_MODE` | Generated GitLab promotion mode. |
| `ALM_PROTECTED_ENVIRONMENTS` | Whether generated environments are expected to be protected. |

The `build` or `build-validation` job runs automatically on pushes to configured branches
and can be run manually or through the API. Other jobs are manual in web pipelines and run
automatically when the matching `ALM_OPERATION` variable is supplied and
`CI_COMMIT_REF_NAME` is a configured branch. Deploy and compare jobs also match
`ALM_ENVIRONMENT`, so run them from a branch that owns the environment. `ALM_BRANCH`
overrides the source branch recorded and used by deploy and compare jobs; when
omitting it, the pipeline ref (`CI_COMMIT_REF_NAME`) is used.

Deployment job rules depend on `GitLabDeploymentPromotionMode`. In `manual` mode each
`deploy-<environment>` job is `when: manual` in a matching web pipeline and runs
automatically for an API-triggered `ALM_OPERATION=deploy` pipeline. In
`environment-approval` mode a matching web pipeline that supplies `ALM_ENVIRONMENT`
starts the deployment job without a manual gate, so GitLab protected-environment
approval rules pause it. `GitLabUseProtectedEnvironments` controls whether setup and
environment provisioning protect deployment environments; approval rules themselves are
configured in GitLab. Deployment jobs create or update the annotated
`deployed/<environment>` tag after success, normalizing characters that are invalid in a
Git tag to hyphens. DEPLOY reads only the pointer metadata for its summary and does not
require the previous build's artifacts to remain available.

The generated pipeline defines `id_tokens` for `ALM_OIDC_TOKEN` with audience
`api://AzureADTokenExchange` in the shared `.alm-base` job. The shared scripts materialize
the token into `AZURE_FEDERATED_TOKEN_FILE` for Azure CLI, Az PowerShell, PAC CLI,
Fabric CLI and PnP.PowerShell. For a federated credential subject, use the branch that
runs the job, for example `project_path:<group/project>:ref_type:branch:ref:main`.
GitLab keeps the subject branch-scoped even when the job attaches an environment;
environment-scoped variables select the application for each environment.

For BUILD validation, `baselineRelease` accepts a numeric GitLab BUILD pipeline ID, an
existing release tag, or `@<environment>` to follow the `deployed/<environment>` tag. A
missing environment pointer warns and validates the candidate only.

GitLab runner tags and optional job images come from `runner.GitLab` in
`alm-config.psd1` and apply to each job scope. The default tag is `windows`. Jobs need
PowerShell 7 on `PATH`. If a runner has no .NET 10 SDK, dependency installation downloads
the pinned official `dotnet-install` script from GitHub, verifies its SHA-256 checksum,
installs the SDK into the runner user's `~/.alm4dataverse/tools/dotnet-10` folder and adds
it to `PATH` and `DOTNET_ROOT`, which requires outbound access to GitHub on first use.
Deployment, import, comparison and validation jobs with Azure identity variables also
provision the configured infrastructure command-line tools, including Azure CLI, into the
runner user's `~/.alm4dataverse/tools` cache. Each job runs its operation scripts in one
PowerShell process, so resolved environment values persist directly in that process;
`ALM_CI_DEBUG=true` enables debug output. See
[GitLab variables and secrets](gitlab-variables.md) and
[GitLab manual setup](../setup/gitlab-manual-setup.md).

## Azure DevOps Templates

Setup generates the pipelines in the application repository's
`pipelines/` from `alm-config.psd1`. They declare the shared repository resource using
the alias `ALM4Dataverse`; keep this alias because templates also check it out by
name. They run PowerShell 7 on `windows-2022` and request 360-minute jobs, subject to
your hosted capacity limit. BUILD jobs install the .NET 10 SDK so the optional Package
Deployer package project can build. Each generated pipeline starts with a notice that it
comes from `alm-config.psd1` and that direct edits are unsupported:
change `alm-config.psd1`, commit it, and re-run setup to regenerate the pipeline.

| Template | Parameter | Type | Default | Meaning |
| --- | --- | --- | --- | --- |
| [build](../../pipelines/templates/build.yml) | `buildEnvironmentName` | String | `''` | Fallback validation service connection and `Environment-<name>` variable group used only when `buildValidationEnvironments` is empty. When set and the map is empty, every branch validates against it and the service connection is compiled as a literal pipeline input. Ignored when a branch mapping is configured. |
| build | `buildValidationEnvironments` | Object map | `{}` | Maps application branch names to validation service connection names. The template generates one build job per entry; each job is selected at runtime by comparing `refs/heads/<branch>` with the run's source branch, or with the pull request's target branch (accepting `refs/heads/<branch>` or a bare `<branch>` name) when a branch policy validates a pull request. Each job's `Environment-<name>` variable group and `PowerPlatformSPN` service-connection input are compile-time literals for that entry. A non-empty map is authoritative: a branch without an entry does not deploy validation but still packs, publishes and tags artifacts. Keys are plain branch names; setup normalizes a `refs/heads/` prefix (and rejects tag refs) and rejects any name that cannot become a valid Azure Pipelines job identifier, such as a name containing spaces or non-ASCII characters. Branch keys should be unique ignoring case because Azure Pipelines runtime expressions compare strings case-insensitively. Setup generates this map from `branches.<branch>.buildValidation.environmentName`. |
| build | `useAlm4DataverseExtension` | Boolean | `true` | Use the ALM4Dataverse connection-variable task. |
| build | `requiresDataverse` | Boolean | `true` | When `false`, BUILD resolves the validation target from `POWER_PLATFORM_ENVIRONMENT_ID` and `AZURE_CLIENT_ID`/`AZURE_TENANT_ID`/`AZURE_CLIENT_SECRET` in the variable group instead of a service connection and skips PAC installation. Setup generates `false` for Dataverse-independent repositories. |
| build | `timeoutInMinutes` | Number | `360` | BUILD job timeout in minutes. |
| build | `sharedTemplateVersion` | String | `''` | Shared template version this workflow was generated for; a missing or stale value fails the pipeline's first step with a regeneration instruction. |
| build | `secretVariables` | List of names | `[]` | Secret variables from the selected validation group to expose to connected build and validation-deployment steps. Ignored when validation is disabled globally and for every branch. |
| [export](../../pipelines/templates/export.yml) | `commitMessage` | String | Required | Commit message for exported changes. |
| export | `useAlm4DataverseExtension` | Boolean | `true` | Connection-variable task selection. |
| export | `requiresDataverse` | Boolean | `true` | When `false`, EXPORT resolves the development target from `POWER_PLATFORM_ENVIRONMENT_ID` and variable-group credentials without a service connection and skips PAC installation. Setup generates `false` for Dataverse-independent repositories. |
| export | `timeoutInMinutes` | Number | `360` | EXPORT job timeout in minutes. |
| export | `sharedTemplateVersion` | String | `''` | Shared template version this pipeline was generated for; a missing or stale value fails the pipeline's first step with a regeneration instruction. |
| export | `secretVariables` | List of names | `[]` | Secret variables from the development group to expose to export scripts and hooks. |
| [import](../../pipelines/templates/import.yml) | `useAlm4DataverseExtension` | Boolean | `true` | Connection-variable task selection. |
| import | `requiresDataverse` | Boolean | `true` | When `false`, IMPORT resolves the development target from `POWER_PLATFORM_ENVIRONMENT_ID` and variable-group credentials without a service connection and skips PAC installation. Setup generates `false` for Dataverse-independent repositories. |
| import | `timeoutInMinutes` | Number | `360` | IMPORT job timeout in minutes. |
| import | `sharedTemplateVersion` | String | `''` | Shared template version this pipeline was generated for; a missing or stale value fails the pipeline's first step with a regeneration instruction. |
| import | `secretVariables` | List of names | `[]` | Secret variables from the development group to expose to build/deployment scripts and hooks. |
| [deploy stage](../../pipelines/templates/stages/deploy-environment.yml) | `environmentName` | String | Required | Service connection, Azure DevOps environment, and `Environment-<name>` variable group. |
| deploy stage | `useAlm4DataverseExtension` | Boolean | `true` | Connection-variable task selection. |
| deploy stage | `requiresDataverse` | Boolean | `true` | When `false`, DEPLOY resolves the target from `POWER_PLATFORM_ENVIRONMENT_ID` and credentials in `Environment-<name>` without a service connection and skips PAC installation. Setup generates `false` for Dataverse-independent repositories. |
| deploy stage | `sharedTemplateVersion` | String | `''` | Shared template version this stage was generated for; a missing or stale value fails the stage's first step with a regeneration instruction. |
| deploy stage | `timeoutInMinutes` | Number | `360` | Deployment job timeout in minutes. |
| deploy stage | `secretVariables` | List of names | `[]` | Secret variables from `Environment-<environmentName>` to expose to the deployment script and hooks. |
| [analysis stage](../../pipelines/templates/stages/analyze-environment.yml) | `targetId` | String | Required | Unique generated stage identifier. |
| analysis stage | `targetBranch`, `environmentName`, `buildPipelineName` | String | Required | Selects the latest successful BUILD for the branch and the deployed pointer for the environment. The stage exports and inspects the environment without importing or publishing solutions. |
| analysis stage | `useAlm4DataverseExtension` | Boolean | `true` | Connection-variable task selection. |
| analysis stage | `requiresDataverse` | Boolean | `true` | When `false`, Environment Analysis resolves the target from `POWER_PLATFORM_ENVIRONMENT_ID` and variable-group credentials without a service connection and skips PAC installation. Setup generates `false` for Dataverse-independent repositories. |
| analysis stage | `sharedTemplateVersion` | String | `''` | Shared template version this stage was generated for; a missing or stale value fails the stage's first step with a regeneration instruction. |
| analysis stage | `secretVariables` | List of names | `[]` | Secret values from `Environment-<environmentName>` to expose to analysis, including sensitive `DataverseEnvVar_<name>` values. |
| analysis stage | `timeoutInMinutes` | Number | `360` | Analysis job timeout in minutes. |
| [test](../../pipelines/templates/test.yml) | `branch` | String | `main` | Application branch whose `Environment-Dev-<branch>` variable group supplies the target URL, usernames and test-account secrets. |
| test | `testFilter` | String | `''` | Optional Playwright `--grep` expression. |
| test | `runner` | Object | Windows hosted agent | Job runner configuration. |
| test | `timeoutInMinutes` | Number | `120` | Playwright UI test job timeout in minutes. |
| test | `sharedTemplateVersion` | String | `''` | Shared template version this pipeline was generated for; a missing or stale value fails the pipeline's first step with a regeneration instruction. |
| test | `testSecretVariables` | List of names | `[]` | Playwright credential secret names to map from the development variable group. The generated `TEST.yml` lists only the configured slots and selected authentication method. |
| [apply config](../../pipelines/templates/apply-config.yml) | `organizationUri` | String | `''` | Azure DevOps collection URI; the template derives the organization from it. The static APPLY-CONFIG pipeline passes `$(System.CollectionUri)`. |
| apply config | `projectName` | String | `''` | Azure DevOps project name. The static APPLY-CONFIG pipeline passes `$(System.TeamProject)`. |
| apply config | `preview` | Boolean | `false` | When `true`, applies the committed configuration and shows the resulting file changes without committing or pushing them. |

The shared build job template (`pipelines/templates/jobs/build.yml`) is used internally by `build.yml`. Besides the settings above, it accepts `name` (unique job identifier), `branchName` (source branch handled by that job), `selector` (the job whose output selects the pack-only job) and `hasValidationMap` (whether the branch validation map is configured, so an unmapped branch's run summary says it is not mapped). Generated pipelines do not reference it directly.

Azure Pipelines never passes secret variables to scripts automatically. Each name in
`secretVariables` is mapped from the attached variable group into the script
environment under the same name, for example:

```yaml
- template: pipelines/templates/stages/deploy-environment.yml@ALM4Dataverse
  parameters:
    environmentName: PROD
    secretVariables:
      - DataverseEnvVar_contoso_APIKey
```

Non-secret group variables need no entry. Re-running setup keeps existing
`secretVariables` lists in BUILD, EXPORT and IMPORT, and keeps `secretVariables` and
other extra stage parameters for DEPLOY environments that are still selected. It
also preserves per-branch/environment `secretVariables` lists in
`COMPARE.yml`. With `requiresDataverse: true`, the connection task supplies
`AZURE_CLIENT_SECRET`, so templates ignore an `AZURE_CLIENT_SECRET` entry in
`secretVariables` instead of mapping the environment variable twice.

With `useAlm4DataverseExtension: false`, the Microsoft Power Platform Build Tools task is used and **client-secret authentication is required**. WIF requires the ALM4Dataverse extension. Tool installation keeps `AddToolsToPath: false` so the configured PAC version is used. With `requiresDataverse: false`, the service-connection task and PAC installation are skipped, Azure DevOps uses client-secret credentials from the attached variable group, and `AZURE_CLIENT_SECRET` is supplied through `secretVariables`. See [Azure DevOps environment variable groups](azdo-environment-variable-group.md#dataverse-independent-environments).

Azure DevOps templates validate authentication inputs, required service-account UPNs and runtime-value maps before connecting or staging deployments. With `requiresDataverse: false`, a module-free deployment or analysis skips Azure CLI/Az PowerShell sign-in and does not require a federated-token file unless an operation needs an Azure session, such as Key Vault secret loading. Environment Analysis can also plan configured infrastructure modules and signs in for that; DEPLOY rejects configured infrastructure modules when `requiresDataverse: false`.

EXPORT and IMPORT resolve their development service connection from `Dev-$(Build.SourceBranchName)`. Azure DevOps's `Build.SourceBranchName` is the final branch path component: `feature/customer-import` resolves to `Dev-customer-import`, unlike GitHub's full branch name. Avoid branch-leaf collisions or customize the naming logic consistently.

DEPLOY expects a pipeline resource alias `build`, whose source names the application's repository-qualified BUILD pipeline, for example `app-BUILD`. Setup qualifies BUILD, EXPORT, IMPORT and DEPLOY names with the application repository name so several repositories can share one project without ambiguous pipeline resources. The deployment job downloads that resource's `artifacts` and runs its packaged scripts. It updates the annotated `deployed/<environmentName>` tag after success. Grant repository tag creation and force-update permissions only to the trusted build identity and required scope.

`pipelines/TEST.yml` is generated only when Playwright UI tests are enabled and the
DEV workflow is selected. It runs manually with a branch and optional Playwright grep
filter, attaches `Environment-Dev-<branch>`, and maps only the configured test-account
secrets. It does not export, build or change Dataverse solutions. Setup creates its
pipeline definition with the other generated definitions. EXPORT, IMPORT, BUILD
validation and DEPLOY publish the interactive `playwright-report` artifact and
`playwright-results` when the run produced report or result files, and publish stage
JUnit results to the pipeline **Tests** tab. Missing report folders skip the upload
instead of turning a successful run into partially successful; BUILD validation and
analysis only accept successful BUILD results.

`pipelines/COMPARE.yml` runs daily at 03:17 UTC on the repository's default
branch and analyzes every configured branch/environment pair. A manual run offers a
single branch/environment selector. It resolves the latest successful BUILD through
the Azure DevOps read API, reads the annotated deployment pointer, downloads the
corresponding artifacts, and publishes `environment-analysis-report.json` as an
analysis pipeline artifact named with the target identifier (for example
`environment-analysis-report-main_TEST`). The pipeline identity needs read
access to BUILD runs/artifacts and repository tags, plus the selected Power Platform
service connection. Analysis is advisory and never blocks deployment. Non-secret
values from the selected target variable group are available to the analysis step.
List any sensitive proposed values, such as a secret
`DataverseEnvVar_<schema-name>`, under that target's `secretVariables` parameter in
the generated pipeline; setup preserves these lists when regenerating it. Runtime
environment-variable values and connection IDs are compared with Dataverse, but
their values are never written to either report. Connection-reference resolution is
shared with DEPLOY: `DataverseConnRef_*` variables are applied first, then JSON values
from `DATAVERSE_CONNECTION_REFS` (or `DATAVERSE_CONN_REFS` when the canonical variable
is blank) override matching names. The analysis identity also needs
`EnvironmentManagement.Settings.Read` to compare Power Platform settings; denied
access is reported as unassessed.
When `d365Apps` is configured, Environment Analysis also needs
`EnvironmentManagement.Environments.Read` to resolve the target environment and
`AppManagement.ApplicationPackages.Read` to compare installed and available app
versions. DEPLOY needs those read permissions and
`AppManagement.ApplicationPackages.Install`; the installing identity must also be
allowed to administer apps in the target environment.

The GitHub analysis action receives environment/repository variables through
`vars-json` and only the explicitly selected secrets through `secrets-json`. Add
sensitive Dataverse environment-variable values to that input under their
`DataverseEnvVar_<schema-name>` runtime name. Candidate values come from the target
environment's configured variables, not from solution-package defaults; if no
runtime value is supplied, the analyzer does not infer one.

The report also compares configured Dynamics 365 app versions, organization settings
and OrgDbOrgSettings, Power Pages code-site and classic-site files, and Code App
package files. Site
matching requires exactly one target with the configured site name; missing or
ambiguous matches and failed PAC downloads are unassessed. Classic-site PAC
file removals are unassessed because a file missing from the candidate is not
necessarily deleted in the target; deletions are controlled by a manifest that is
not yet compared to individual records. A classic-site deployment profile selected
for the target environment is also marked unassessed because its applied values
are not compared. Code App package changes identify
whether they were compared with a live unmanaged-solution export or the deployed
BUILD package; managed Canvas App package content is not readable from the target
Dataverse API and is explicitly not presented as live-verified.
Code Apps configured with `codeAppPublishMethod = 'pac'` are unassessed because DEPLOY
pushes the built project files separately from the solution package, and analysis does
not yet compare those PAC push inputs with the target. A missing or empty `codeApps`
collection means no Code Apps are configured for that solution and is reported as not
configured, not as an unassessed check.
