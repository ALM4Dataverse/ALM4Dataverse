# Pipeline, Action, And Script Reference

Use this reference when customizing workflows or pipelines that use the shared
automation. For ordinary operation, follow
the [usage guides](../start-here.md#run-and-improve-releases). Solution and hook settings are in
the [ALM configuration reference](alm-config.md).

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

GitHub Actions and Azure DevOps both write a Markdown run summary for BUILD, EXPORT, IMPORT and DEPLOY
with the result, target, build identity, artifacts or tags, and next action. COMPARE
writes its environment comparison report as the summary. Warnings and errors use each
platform's native annotations, and configuration dumps and debug details stay hidden
unless debug logging is enabled (`ALM_CI_DEBUG=true` for local runs, or the platform's
own debug option).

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
retry policy does not wrap interactive `alm4d` CLI calls to GitHub or Azure DevOps, setup authentication
helpers or the upstream-release fork automation, which rely on their command or platform
timeouts.

The cleanup workflow invokes a **reusable workflow**, unlike the five composite actions. Its `max-releases-per-branch` number input defaults to `10`. Use a positive retention count; the workflow treats zero as the default. Active deployment-pointer Releases may be retained beyond the cap. See [cleanup behavior](../usage/building-releases.md#github-release-cleanup).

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

## Setup Script Parameters

Both [setup-azdo.ps1](../../setup-azdo.ps1) and [setup-github.ps1](../../setup-github.ps1) accept:

| Parameter | Type | Default | Meaning |
| --- | --- | --- | --- |
| `Console` | Switch | Off | Use the console menu instead of the browser setup. A remote shell without a local browser and unattended `-Commit`/`-PreviewOnly` runs already use the console. In Azure Cloud Shell, setup keeps the browser wizard and prints the port to expose through the **Web preview** menu; development containers forward the setup port and print the address to open. Pass `Console` to use the terminal in either environment. |
| `NoBrowser` | Switch | Off | Start the browser setup host without opening a browser window automatically. Use with `Port` when a launcher, remote session or automation controls the local setup page; setup prints the URL for manual entry. Environments that cannot show the browser page still fall back to the console. |
| `Web` | Switch | Deprecated | Accepted so existing invocations keep working. Setup opens the browser setup by default; use `Console` to force the console menu. |
| `Port` | Integer | `0` (automatic) | Optional fixed loopback port for the browser setup. Zero chooses a free port. Supply one when a launcher or firewall needs a predictable address. |
| `TenantId` | String | Tenant returned by sign-in | Constrain setup's Microsoft sign-in to a tenant GUID or domain. Ignored by GitHub `-ApplyConfig`, which does not sign in to Azure. |
| `UseDeviceAuthentication` | Switch | Off | Select device-code sign-in instead of opening a separate sign-in browser when setup needs interactive sign-in. Otherwise setup uses browser sign-in when available and device code on hosts without a usable browser. |
| `ALM4DataverseRef` | String | Embedded release ref | Choose the canonical ALM4Dataverse ref used as the update base during setup. Repository-source scripts resolve the local branch/commit, falling back to `stable`. |
| `ConfiguredSharedRepository` | String | Empty | Supplied by the application launcher with the repository identity and `ALM4DataverseRef`. Selects the existing application repository and keeps the configured shared source fixed. Not used with `Commit`. |
| `SharedRepository` | String | Empty | Preselect the shared workflow repository for guided setup. GitHub uses `owner/repository`; Azure DevOps uses a repository name in the selected project. The wizard can still change this selection. |
| `SharedRepositoryRef` | String | Repository default | Preselect the branch, tag or commit used by `SharedRepository`. Requires `SharedRepository`; the wizard can still change this selection. |
| `PreferredUsername` | String | Empty | Azure DevOps only: reuse the selected cached Azure account for setup, `ListRepositories`, and `ListSharedRefs`. Full setup carries the identity through later token requests and rejects authentication as a different account. |
| `SwitchAccount` | Switch | Off | GitHub only: with `LauncherMode SignIn`, offer cached GitHub CLI accounts and the option to sign in with another account before returning the selected account. |
| `LauncherMode` | String | `Full` | `Full` runs the normal setup wizard. `SignIn` starts the browser host, connects the GitHub or Azure DevOps account and exits. `ListRepositories` reports cached sign-in state and accessible repositories without prompting. Azure DevOps `ListSharedRefs` returns branches and tags for one repository using cached sign-in. `PreferredUsername` keeps Azure DevOps discovery on the selected account. Launcher modes require `LauncherResultPath` and cannot be combined with apply/commit options. |
| `LauncherResultPath` | String | Empty | File that receives the JSON result for `SignIn`, `ListRepositories` or Azure DevOps `ListSharedRefs`. It is separate from the browser setup handshake and contains no access tokens. |
| `SharedRepositoryOnly` | Switch | Off | Run guided setup for one shared repository copy only, without an application repository. Skip the new/existing mode menu and offer **Update a shared repository only** behavior directly. Cannot be combined with application repository targets, launcher modes, apply options, dashboard or `NewRepository`. On Azure DevOps, `OrganizationName` and `ProjectName` may be supplied to preselect the project, while `RepositoryName` must be empty. See [Update a shared repository only](../setup/automated-setup.md#update-a-shared-repository-only). |
| `CreateSharedRepositoryOnly` | Switch | Off | Run guided setup to create and seed one shared repository copy only, without an application repository. Skip the new/existing mode menu and offer **Create a shared repository only** behavior directly. Cannot be combined with application repository targets, launcher modes, apply options, dashboard, `NewRepository` or `SharedRepositoryOnly`. On Azure DevOps, `OrganizationName` and `ProjectName` may be supplied to preselect the target project, while `RepositoryName` must be empty. See [Create a shared repository only](../setup/automated-setup.md#create-a-shared-repository-only). |
| `ApplyConfig` | Switch | Off | Select an existing repository and review then regenerate/publish workflow or pipeline files from its committed `alm-config.psd1`; skips settings editors and platform-resource provisioning. Branch, environment, solution, BUILD validation and OIDC changes are made only by editing and committing `alm-config.psd1`. Its external-resource plan is empty. Requires `provider`, `repository`, `ref`, and a non-empty `branches` map. |
| `PreviewOnly` | Switch | Off | With `ApplyConfig`, show the setup summary and select individual changed files to preview without publishing or modifying files. The selected file diff is written without paging. Requires `ApplyConfig`. Supplying the headless parameters below makes the run unattended; the APPLY-CONFIG workflow's preview option uses this. |
| `Commit` | Switch | Off | With `ApplyConfig`, skip every prompt and commit the regenerated files for all configured branches directly to the default branch. Used by the APPLY-CONFIG workflow; it requires the headless parameters below. |
| `RepositoryFullName` | String | Empty | GitHub only: owner/name of the application repository. Supplying it without an apply/commit mode targets that existing repository in guided setup and clones it into a temporary working tree. For unattended `-Commit` and `-PreviewOnly` runs it is resolved from the running workflow's repository by the APPLY-CONFIG action. |
| `Dashboard` | Switch | Off | **PREVIEW:** Authenticate, select an existing application repository, and open the project dashboard. The browser dashboard is used by default; add `Console` for the terminal view. See [Project dashboard](../setup/automated-setup.md#project-dashboard-preview) for its branch lanes, deployment approvals, release-coverage matrix and settings actions. |
| `DashboardDemo` | Switch | Off | **PREVIEW:** Open a disconnected browser dashboard example without platform authentication or repository access. The example contains realistic `main`, `develop` and `hotfix` branches, active jobs, deployment failures and an approval state. Use it to review the dashboard layout. |
| `AllowRemoteConnections` | Switch | Off | Direct remote HTTP browser access is disabled because it exposes the setup token without encryption. Set this switch only if you need to see the explicit unsupported-access error; use Azure Cloud Shell Web preview or VS Code port forwarding instead. |
| `RemoteAddress` | String | Automatic | Retained for compatibility, but direct remote browser access is disabled and this address is not advertised. |
| `AccessToken` | String | Empty | Azure DevOps only: bearer token for unattended `-Commit` and `-PreviewOnly` runs; the APPLY-CONFIG pipeline supplies `System.AccessToken`. |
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
```

Setup still clones the repository into a temporary working tree for review and
publication; the launcher only supplies a working folder for the setup script, its log
and the handshake. Launcher modes return machine-readable results:

```powershell
.\setup-github.ps1 -LauncherMode ListRepositories -LauncherResultPath './repos.json' -NoBrowser
.\setup-github.ps1 -LauncherMode SignIn -LauncherResultPath './signin.json' -NoBrowser
```

To regenerate files from configuration that has already been committed to the
application repository, run `.\setup-github.ps1 -ApplyConfig` or
`.\setup-azdo.ps1 -ApplyConfig`. The scripts require an existing repository and do not
create platform resources in this mode. Branches, environments, solutions,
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

## Direct PowerShell Usage

> [!NOTE]
> Direct scripts are building blocks for advanced automation. Prefer the generated workflows
> for authentication, artifacts, tagging, and promotion. Direct scripts do **not** create
> CI runs, GitHub Releases, deployment gates, or source commits.

Use PowerShell 7 with Git and a .NET SDK compatible with the selected PAC tool, access to the PowerShell Gallery/NuGet feeds, and trusted scripts. The installer uses the current directory for configuration and any lock file. Authenticate non-interactively before connected operations; `connect.ps1` uses `DefaultAzureCredential`, confirms access with `WhoAmI`, and initializes PAC authentication.

To run a read-only environment comparison, first connect to the target, then provide
the last deployed BUILD artifact (when available) and the proposed BUILD artifact:

```powershell
& './alm/pipelines/scripts/connect.ps1' -Url $environmentUrl
$env:ALM_ENVIRONMENT_NAME = 'TEST'
& './alm/pipelines/scripts/analyze-environment.ps1' `
    -CandidateArtifactsPath './candidate-artifacts' `
    -EnvironmentName $env:ALM_ENVIRONMENT_NAME `
    -BaselineBuildId '1234' `
    -CandidateBuildId '5678' `
    -ReportPath './environment-analysis-report.json'
```

Omit `BaselineArtifactsPath` when no successful deployment baseline exists; the
report then records `NoDeploymentRecorded` and does not claim that drift was assessed.
`BaselineBuildId`, `CandidateBuildId`, and `BaselineState` identify resolved runs in
generated workflows. Candidate and baseline `alm-config.psd1` files are merged with
their artifact shared defaults before analysis, so inherited fork configuration,
hooks and settings are included. Solution packages are selected like DEPLOY using
each solution's `deployUnmanaged` setting; pass `-UseUnmanagedSolutions` to force
unmanaged packages for direct analysis runs. The report has separate `Drift` and `DeploymentImpact` sections.
Drift contains directly observed findings (installed solution versions, comparable
root-component differences, and active unmanaged layers). Deployment impact lists
exact comparable root-component additions/removals and declarative data record
creates, updates, deletes, and deactivations. Data matching follows configured
`matchOn` rules; the report lists record identity keys and changed column names,
not other record values. Where the target row has a Dataverse ID, the report links to
that record. It compares configured deployment hook files without executing them and
does not write records.

The report builds its component-type catalog from Dataverse metadata and includes
types found in solution manifests even when Dataverse has no catalog entry for
them. It compares package identities by component type plus object ID, falling
back to type plus schema name when the ID is absent. The report separates package
identity coverage from live-target comparison coverage. Managed live comparison
requires object IDs; where a component type lacks them, live additions/removals
for that type are suppressed and the entries are marked as not compared against
the target rather than implying full coverage. The component mapping inventory
shows per-entry identity, table/name-column enrichment, and target comparison
status. Optional `msdyn_solutioncomponentsummary` and
`msdyn_solutioncomponentcountsummary` rows enrich mappings when available, but
missing rows do not prevent generic identity comparison. If one of those optional
reads fails, the analyzer warns and continues without that enrichment. The analyzer also reads
`solutioncomponentdefinition` for its component-type-to-table definitions and
matches a component type to entity metadata when both its label and
`ObjectTypeCode` identify the same table. For example, component type 300
(`Canvas App`) maps to the `canvasapp` table, whose primary ID and name columns
come from `EntityMetadata`.

The report also marks solution component updates as unassessed when changed
package files cannot be mapped reliably to individual components. The **Unmanaged
component cleanup preview** section plans, for each candidate solution, which target
components are absent from the candidate package and what `Remove` and `Delete` would
do. It shows implied table children, shared-solution, dependency and managed-layer
blockers, unassessable types, and never imports or changes Dataverse. It uses the same
live component mapping and safe delete-primitive resolution as deployment. When mapping
paths and package metadata identify one existing manifest component, it reports
that package component as updated without claiming to simulate an import. Its
`UnsupportedComponentTypes` section lists observed solution component types whose
identity or update comparison is incomplete. `UnsupportedConfiguredComponents`
also inventories CMR apps, process ownership and activation, customization
publishing, solution import decisions, infrastructure module parameter values,
managed identity replacement, configured assets, code apps/sites, Power Pages sites,
deployment hooks, settings, Package Deployer preview lifecycle behavior and data
features not yet compared.
Configured lookups are resolved with `lookupColumns` keys rather than compared by
environment-specific record IDs. File and image columns are compared by content
hashes; neither data nor file contents are included in the report. Ambiguous data
matches, unavailable content, and dynamic scriptblocks or custom parameters are
reported as unassessed rather than guessed.
GitHub Actions and Azure DevOps both render a Markdown report in the job summary, including record-level
impact and the unsupported inventory; the full JSON report remains a pipeline
artifact. Package-file differences are advisory because exports can contain
environment-specific metadata. The analyzer never imports, publishes, or writes
Dataverse; export and query failures stop the run rather than producing a
success-shaped report.

| Script | Parameters | Working directory and effect |
| --- | --- | --- |
| [installdependencies.ps1](../../pipelines/scripts/installdependencies.ps1) | `ForBuild`, `ForPlaywrightTests`, `InfrastructureOnly` and `SkipPacInstall` (switches, off by default) | Application or artifact root; installs/imports configured modules, downloads configured NuGet libraries and installs PAC, honoring `scriptDependencies.lock.json` when present. Pass `-ForBuild` before BUILD or IMPORT; it ensures configured Node.js when a solution has `codeApps` or `codeSites`, and installs `cmrNodeVersion` whenever CMR apps are configured. `-ForPlaywrightTests` installs the configured Node.js runtime when Playwright tests are enabled. `-InfrastructureOnly` installs configured infrastructure and Fabric CLIs only. `-SkipPacInstall` skips PAC installation when the Package Deployer host already provides PAC. On Windows, `usePackageDeployer = $true` uses the PAC MSI launcher; other repositories use the .NET tool path. |
| [connect.ps1](../../pipelines/scripts/connect.ps1) | `Url` (required string) | Authenticates to the supplied Dataverse URL using the process's Azure identity. |
| [build.ps1](../../pipelines/scripts/build.ps1) | `SourceDirectory`, `ArtifactStagingDirectory` (required strings); `SkipVersionCollisionGuard`, `SkipPackageDeployer` (switches, off by default) | Application root; reports repository-only configuration warnings from checked-in solution files, packs both solution types, builds configured Code Apps and CMR apps, runs checker/build hooks, copies assets, snapshots shared runtime files (excluding `.git`, maintainer-only docs/setup/tests/tools/CLI and, in Git checkouts, Git-ignored files), writes dependency lock, and when `usePackageDeployer` is enabled saves bundled modules and builds or updates `ALM4Dataverse.PackageDeployer.pdpkg.zip`. `SkipVersionCollisionGuard` skips the remote content claim for temporary IMPORT builds. `SkipPackageDeployer` skips Package Deployer generation and recipient files even when `usePackageDeployer` is enabled; IMPORT uses it because IMPORT never uses Package Deployer. BUILD stops with a clear Windows requirement when Package Deployer generation is requested on another platform. It also writes `Deploy-Package.ps1`, `deployment-context.example.json` and `DEPLOY.md` beside the package, listing the exact connection references, environment variables and feature values required by that build. No validation-environment deployment on its own. |
| [export.ps1](../../pipelines/scripts/export.ps1) | `SourceDirectory`, `ArtifactStagingDirectory`, `BranchName` (required); `TempDirectory`; `EnvironmentName` (default `Unknown`); `DefaultBranchName` (optional); `PassThru` (switch, off) | Application root; exports solutions and configured platform-managed CMR apps, and updates source and Dataverse versions. `BranchName` is the exact source branch; `DefaultBranchName` identifies the repository default branch for the default-version warning and otherwise resolves from `origin/HEAD`. `TempDirectory` defaults to a unique directory created under the operating system temp path and removed when export finishes; pass a path to override it and keep that directory. `EnvironmentName` is a label, not authentication. `PassThru` additionally returns elapsed seconds and package timings; it does not disable source or version updates. |
| [analyze-environment.ps1](../../pipelines/scripts/analyze-environment.ps1) | `CandidateArtifactsPath`, `EnvironmentName` (required); `BaselineArtifactsPath`, `BaselineBuildId`, `CandidateBuildId`, `BaselineState`, `ReportPath`, `UseUnmanagedSolutions` (switch, off by default) | Read-only comparison of packaged solutions and configured data with a connected Dataverse environment, plus a read-only stale unmanaged component cleanup preview, plan-only infrastructure assessment and SharePoint template inventory. Uses merged candidate/baseline configuration and selects managed or unmanaged packages like DEPLOY (`UseUnmanagedSolutions` forces unmanaged for direct runs). The proposed build is required; the last deployed build is optional. Requires read access to solutions, components, component layers and configured data tables, permission to export configured solutions, and suitable Azure permissions for configured infrastructure scopes; writes JSON and Markdown reports beside the selected report path. |
| [resolve-azdo-environment-analysis.ps1](../../pipelines/scripts/resolve-azdo-environment-analysis.ps1) | `BuildPipelineName`, `BranchName`, `EnvironmentName`, `OutputRoot`, `RepositoryPath` (required) | Azure DevOps comparison-workflow helper; uses read APIs and the checked-out repository's deployed pointer to download the proposed build and optional last deployed build artifacts. It does not change remote refs. |
| [deploy.ps1](../../pipelines/scripts/deploy.ps1) | `ArtifactsPath` (required); `UseUnmanagedSolutions` (switch, off by default); `Operation` (`DEPLOY` default, `IMPORT` or `BUILD_VALIDATION`) | Artifact root; imports, upgrades, activates processes, publishes, preflights and cleans stale unmanaged components according to each solution's `unmanagedCleanup` (`Remove` default or `Delete`) with verification and an artifact cleanup report, deploys configured CMR apps in artifact or source mode, applies configured security assignments unless the environment is excluded, and runs deployment hooks. When `usePackageDeployer` is enabled for managed `DEPLOY` or `BUILD_VALIDATION` operations, invokes `pac package deploy` with the artifact package and runs the script sequence inside it; unmanaged deployment and `IMPORT` use the script path, and package deployment stops with a clear Windows requirement on other platforms. `Operation` sets the assurance receipt and verification-hook context; only `DEPLOY` runs opt-in backup checkpoints. |
| [import.ps1](../../pipelines/scripts/import.ps1) | `SourceDirectory`, `ArtifactStagingDirectory` (required strings) | Application root; builds and deploys unmanaged. Already requires a connection. Skips version claims and Package Deployer package generation even when `usePackageDeployer` is enabled, so IMPORT always uses the script deployment path and does not require Windows for Package Deployer. |
| [resolvedependencycache.ps1](../../pipelines/scripts/resolvedependencycache.ps1) | `BaseDirectory` (default `.`); `AlmScriptsRoot` (default script directory) | Emits `module_cache_enabled`, `module_cache_key`, `pac_cache_enabled`, `pac_cache_key` for GitHub caching. |

For a local build, run from your application checkout with the ALM4Dataverse checkout next to it:

```powershell
$almRoot = (Resolve-Path '../ALM4Dataverse').Path
$sourceRoot = (Get-Location).Path
$artifactRoot = Join-Path ([IO.Path]::GetTempPath()) 'contoso-artifacts'
New-Item -ItemType Directory -Path $artifactRoot -Force | Out-Null

& "$almRoot/pipelines/scripts/installdependencies.ps1" -ForBuild
& "$almRoot/pipelines/scripts/build.ps1" -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot
```

For direct EXPORT calls, connect to the development environment first and pass
the exact branch name. Supply the repository default branch when known; otherwise
EXPORT resolves it from `origin/HEAD` for the default-version warning.

```powershell
$exportArtifacts = Join-Path ([IO.Path]::GetTempPath()) 'contoso-export-artifacts'
$exportTemp = Join-Path ([IO.Path]::GetTempPath()) 'contoso-export-temp'
New-Item -ItemType Directory -Path $exportArtifacts, $exportTemp -Force | Out-Null

& "$almRoot/pipelines/scripts/export.ps1" `
    -SourceDirectory $sourceRoot `
    -ArtifactStagingDirectory $exportArtifacts `
    -TempDirectory $exportTemp `
    -BranchName 'feature/customer-import' `
    -DefaultBranchName 'main' `
    -EnvironmentName 'Development'
```

Use a fresh artifact directory for each build. If checker rules or custom hooks require
a connection, establish one first.

> [!CAUTION]
> The local deployment example below changes Dataverse. Confirm the target and use
> the **artifact's own** scripts and dependency lock.

```powershell
Push-Location $artifactRoot
try {
    & './alm/pipelines/scripts/installdependencies.ps1'
    & './alm/pipelines/scripts/connect.ps1' -Url $env:DATAVERSE_URL
    & './alm/pipelines/scripts/deploy.ps1' -ArtifactsPath '.'
}
finally {
    Pop-Location
}
```

Supply service-account, connection-reference, and environment-variable values to the process beforehand. Never put secrets into source-controlled commands or commit build output containing sensitive hook data.
