# Deploying

Use DEPLOY to promote a successful build without rebuilding it. [Choose the exact run](#choose-a-build-and-target) or [check whether a retry is safe](#retry-redeploy-and-recovery).

```mermaid
flowchart LR
    B[Selected successful BUILD] --> T[Test with target settings]
    T --> V[Verify the result]
    V --> G{Production decision}
    G -->|Approved| P[Same build with production settings]
    G -->|Rejected| H[Hold release]
```

On GitHub Actions, the `build-run-name` selector accepts an exact Release tag, BUILD name, or
numeric BUILD run ID. The matching Release assets are preferred, with the BUILD
Actions artifact as fallback.

On GitHub Actions with `environment-approval`, BUILD dispatches the deployment
workflow with the exact Release/build identity. In `manual-gate-tag` mode, an
operator starts deployment from Actions. Azure DevOps continues to use its
selected pipeline resource artifact. On GitLab CI, a deployment pipeline is started
with `ALM_OPERATION=deploy`, `ALM_ENVIRONMENT=<environment>`, optionally
`ALM_BUILD_ID=<numeric BUILD pipeline ID>` and `ALM_BRANCH=<branch>`; without a BUILD ID it
selects the latest successful BUILD pipeline on the branch and downloads its build job
artifact. `GitLabDeploymentPromotionMode` controls whether a web pipeline exposes manual
deployment jobs or starts them for protected-environment approval; API dispatch runs the
matching deployment job automatically.

Before promoting a build, see [Quality And Validation](quality-and-validation.md) for
the checks that happen in setup, BUILD, before deployment, and after deployment.

> [!NOTE]
> Build versions and Git tags retain their branch suffix; there is no separate
> stable build promotion step.

The diagram shows a release policy, not a promise that your platform enforces it. Check [what your Git platform enforces](../concepts/approvals-and-releases.md#what-each-platform-enforces) and the actual rules on each target.

## Before You Deploy

> [!WARNING]
> **PREVIEW:** Environment Analysis is a preview feature. Results could be incomplete
> or incorrect. Verify important findings in the target environment before making
> deployment decisions.

### Pre-Deployment Checklist

1. Select a successful build from the intended source branch and record its exact identity.
2. Verify target credentials, connections, Dataverse values, and the process-owner UPN. Connections and users must already exist.
3. Review solution removals, data migrations, organization settings, Dynamics 365 app installs or upgrades, and other hooks in that build. App package installation cannot be rolled back; managed deployments [overwrite most unmanaged changes](#unmanaged-changes-in-the-target) to the components they contain, and upgrades can remove components and data.
4. Check that no other import is still running against the target and that approval/concurrency controls are configured.
5. Take or confirm the appropriate environment backup and test a recovery plan for production changes.

> [!NOTE]
> Changing source configuration after BUILD does not change an existing package. Build
> a new release to change its solutions, hooks, defaults, or dependencies. Runtime target
> settings remain external and can change the effect of redeploying the same package.

For a read-only comparison of an environment with the last deployed build and a
proposed build, run `COMPARE` in GitHub Actions, Azure Pipelines or a GitLab pipeline
(`ALM_OPERATION=compare`, `ALM_ENVIRONMENT=<environment>`). Scheduled analysis
is off by default; when enabled during setup, `COMPARE` runs daily only for the
branch/environment pairs opted in. It can also be started manually for any configured
branch and environment. The proposed build is the latest successful build for the
selected branch. The report shows differences from the last deployment, when available,
and possible changes in the proposed build. A `COMPARE` run fails when confirmed drift
is found, but it does not change the environment or gate separate DEPLOY runs. See the
[environment analysis reference](../config/pipelines.md#environment-analysis).

If [Playwright UI tests](adding-ui-tests.md) are enabled for
this environment, `preDeploy` tests run after the `preDeploy` hook and before any
solution import. `postDeploy` tests run after post-deploy settings. A failure stops the
deployment when `failOperation` is `$true`. The report lists the test configuration as
configured items that are not run by Environment Analysis.

### Review the Environment Analysis Report

Open the `COMPARE` run in GitHub Actions, Azure Pipelines or GitLab CI, or start a manual run for
a specific branch and environment. The report compares the proposed build with the build
last deployed there, if one is recorded, and separates **Environment drift** from
**Deployment impact**. Neither section simulates deployment, and areas the report cannot
compare are marked **Partially assessed** or **Not assessed** rather than omitted. The
full report anatomy, a sample report and per-surface coverage are in
[Environment Analysis](environment-analysis.md).

## Choose A Build And Target

Promote the same build through every target. If you haven't agreed when to release and who approves it, start with [approvals and releases](../concepts/approvals-and-releases.md).

**Azure DevOps:** open the branch's DEPLOY pipeline and choose **Run pipeline**. In
**Resources**, select the `build` resource's exact successful BUILD run. Select applicable
stages if needed, run, and complete any configured approvals. The default pipeline
resource trigger also starts DEPLOY after a matching branch BUILD.

**GitHub Actions:** open the branch's DEPLOY workflow and choose **Run workflow**.
Select the branch and enter `build-run-name` as a Release tag, exact BUILD name, or numeric
BUILD run ID. Blank selects the latest successful build, which may change between manual
promotions. Use an explicit identity when promoting or redeploying.

**GitLab CI:** open **Build > Pipelines** and choose **Run pipeline** on the branch that
owns the target environment. Add `ALM_OPERATION=deploy`, `ALM_ENVIRONMENT=<environment>`,
and `ALM_BUILD_ID=<numeric BUILD pipeline ID>`; optionally set `ALM_BRANCH` when it differs
from the pipeline ref. Run the pipeline. In `manual` mode you can instead supply only
`ALM_ENVIRONMENT` and start the generated manual `deploy-<environment>` job. In
`environment-approval` mode the matching job starts and waits for protected-environment
approval rules. Leave `ALM_BUILD_ID` blank to use the latest successful BUILD pipeline on
the branch; use an explicit ID when promoting or redeploying.

| GitHub mode | First stage | Later stages | Manual selection |
| --- | --- | --- | --- |
| `environment-approval` | Automatic build dispatch | Chain after success and configured environment protection checks | Empty `target-environment` starts from stage one; a named target selects that stage. |
| `manual-gate-tag` | Manual | Separate manual run per stage; checks predecessor tag for the same build | `target-environment` is required. |

Approval mode does not itself create an approval rule. Without configured protection,
stages run automatically. Gate-tag mode records prior success; it does not require an
independent reviewer. Configure [GitHub deployment modes](../setup/github-manual-setup.md#deployment-configuration)
and [platform plan restrictions](../setup/platform-limitations.md) deliberately. On GitLab,
`GitLabDeploymentPromotionMode = 'manual'` makes deployment jobs manual in web pipelines and
`environment-approval` starts them for protected-environment rules; `GitLabUseProtectedEnvironments`
controls whether setup and environment provisioners protect deployment environments.
Configure approval rules in GitLab's protected environments settings.

### Change the target list

In guided setup, edit **Choose branches and environments**. Add targets in promotion order to the relevant branch. If editing `alm-config.psd1` directly, change `branches.<branch>.deploymentEnvironments`. Don't edit the generated stage list: regeneration can replace it.

1. Provision identities, connections, permissions and target values. On Azure DevOps, verify the [service connection](../config/azdo-environment-service-connection.md), [variable group](../config/azdo-environment-variable-group.md), approval and exclusive lock. On GitHub, check [variables, secrets and protection](../setup/github-variables.md), including explicit secret mappings. On GitLab, check [environment-scoped project variables](../setup/gitlab-variables.md), protected environments and approval rules.
2. Preview and apply through setup. For a committed configuration change, [regenerate with APPLY-CONFIG](../setup/apply-committed-config.md). This doesn't provision resources. On GitHub, follow the workflow replacement instructions if the built-in token couldn't write the files.
3. Review and merge the generated changes. Compare the deployed branch, stages and external checks with the agreed order. Rehearse a refused approval. An exclusive lock serializes competing runs; it doesn't approve them or stop other writers.

## Monitor A Deployment

**Azure DevOps:**

1) Navigate to the **Pipelines** area of your AzDO project.
2) Select the **All** tab and navigate to the folder with the same name as your repo.
3) Select the `DEPLOY-<branchname>` pipeline and then select an instance of the job.
4) Each environment is displayed as a **Stage** with a status showing which one is currently active.
5) If the stage is pending approval, an approval request is shown. The configured approvers must approve before deployment starts.
6) Once approved, the deployment stage starts. Select the stage to follow progress and check it completes successfully.

**GitHub Actions:**

1) Navigate to the **Actions** tab of your repository.
2) Select the **DEPLOY-main** (or your branch) workflow from the left panel.
3) Select the running workflow run. Each deployment stage is shown as a job.
4) If an environment has required reviewers configured, a review request is shown. Approvers must approve before the stage runs.
5) Select a job to follow its progress and check it completes successfully.

**GitLab CI:**

1) Open **Build > Pipelines** for the project and select the deployment pipeline.
2) Open the `deploy-<environment>` job. If its protected environment requires approval, GitLab
   shows the job as waiting for approval; an authorized approver must approve it.
3) Follow the job log until it succeeds. DEPLOY creates or updates the annotated
   `deployed/<environment>` pointer tag after success.

In Azure DevOps and GitHub approval mode, a successful stage allows the next configured
stage to start, subject to checks. In GitHub manual gate-tag mode, start the next stage
separately with the same build identity. On GitLab, manual promotion requires starting
each deployment job or dispatch separately; environment promotion starts the matching job
and relies on protected-environment approval rules.

> [!WARNING]
> Before retrying a failed stage, inspect its logs and Dataverse solution history. A
> timeout or cancellation may leave an import running server-side. Hooks may already
> have partially changed data; repeated execution must be safe.

## Deploy With Package Deployer (PREVIEW)

A build can include a Package Deployer package, which you can also hand to a customer who doesn't use
ALM4Dataverse. It's off by default and needs Windows runners. See
[Package Deployer](package-deployer.md).

## Deployment Assurance And Preflight

Opt-in deployment assurance adds read-only preflight checks before any target change,
post-deployment verification afterwards, receipts published even on failure, and
optional backup checkpoints for DEPLOY. Preflight findings also appear in the
[Environment Analysis](environment-analysis.md) report when enabled, without creating a
deployment attempt. Behavior, receipts and verification hooks are in
[Deployment assurance](deployment-assurance.md).

## Deployment Sequence

`DEPLOY`, `IMPORT`, and BUILD deployment validation run the same deployment sequence.
For managed `DEPLOY` and BUILD validation, the optional
[Package Deployer preview](package-deployer.md) replaces the script path
with `pac package deploy` and runs the script sequence inside the package. `IMPORT`
always uses the script path and skips Package Deployer package generation. The
operations differ in their target and package selection: `DEPLOY` deploys the selected
build to a deployment environment, `IMPORT` builds from source and deploys unmanaged
packages to a development environment, and BUILD validation deploys to its validation
environment.
Optional item and hook [`dependsOn` dependencies](../setup/deployment-ordering.md)
can move individual items or add dependency ordering to hooks without changing items
that keep their defaults. See
[deployment order concepts](../setup/deployment-ordering.md#concepts) for diagrams of
the default sequence and advanced overrides, and
[configure deployment order in guided setup](../setup/deployment-ordering.md).

1. **Wait for configured controls.** The workflow or pipeline waits for configured checks
   and approvals, such as the Azure DevOps exclusive lock and approval, GitHub
   environment protection, or GitLab protected-environment approval rules. Generated
   GitHub DEPLOY and BUILD validation jobs set a concurrency group per target environment
   with `cancel-in-progress: false`; generated Azure DevOps BUILD, EXPORT, IMPORT and DEPLOY
   stages declare `lockBehavior: sequential` and rely on the Exclusive lock check setup adds
   to each `Environment-<name>` variable group; generated GitLab deployment jobs run on
   runners selected by tags or image and rely on GitLab environments and protection rules.
   Approval and concurrency remain separate controls.
2. **Resolve deployment assets.** GitHub Actions tries the matching Release's
   `artifacts.zip` first, then falls back to the selected BUILD Actions artifact. Azure
   DevOps downloads the selected BUILD pipeline artifact. GitLab CI downloads the selected
   BUILD job's artifact archive through the GitLab API and flattens its `artifacts/`
   directory to the deployment root. GitLab DEPLOY records the previous deployment pointer
   for its summary from tag metadata only, so expired old artifacts do not block a new deploy.
3. **Use the selected build's identity.** The deployment job name matches the release
   or build identity.
4. **Read environment settings.** Settings come from the configuration associated with
   the environment: the Azure DevOps variable group, GitHub environment values or GitHub
   repository variables with optional environment prefixes, or environment-scoped GitLab
   project variables. Secrets are selected explicitly in `secrets-json` or `secretVariables`,
   or are masked GitLab variables, and matched to the values each solution requires.
   Authentication inputs, configured service-account UPNs and
   runtime-value maps are validated before connecting or staging; missing or malformed
   values stop with no target change even when full preflight is disabled.
5. **Check Dynamics 365 app requirements and apply pre-deployment settings.** Configured
   Dynamics 365 app minimum versions are checked, and missing or older apps are installed
   or upgraded before other deployment changes. Configured pre-deployment organization
   and Power Platform settings are applied before `preDeploy`.
6. **Run `preDeploy` and deploy infrastructure modules.** Configured Bicep and Terraform
   modules deploy after `preDeploy` and before solution staging. BUILD validates local
   modules and packages their files; DEPLOY uses the locked Azure CLI, Bicep CLI and
   Terraform versions. A failed infrastructure deployment stops the release.
7. **Stage and deploy solutions in dependency order.** `preDeploy` runs before staging.
   The default is a managed package, or an unmanaged package when the solution sets
   `deployUnmanaged` or the operation is `IMPORT`. The table describes ALM4Dataverse's
   **managed deployment policy**, not a rule that Dataverse infers from the version
   number. Check for a newer installed version before promotion; don't assume a downgrade
   will work. EXPORT chooses the version change for you: removing something raises Minor, so
   DEPLOY upgrades. See [version increments](exporting-changes.md#version-increments).
   [Unmanaged imports](#unmanaged-imports) have different cleanup rules.

   | Target state | Deployment action |
   | --- | --- |
   | Solution is not installed | Imports the solution. |
   | Same version is installed | Skips the import. |
   | A different version is installed with the same Major.Minor | Applies an update. |
   | A different version is installed with a different Major.Minor | Stages the solution for upgrade. |
   | A pending upgrade exists for the same version | Skips staging the upgrade again. |
   | A pending, unmerged upgrade exists for a different version | Stops with an error and asks you to resolve the pending upgrade first. Apply it or remove it (which can lose data) before retrying; this is not automated because it can cause data loss. |

   Code Apps using the default `codeAppPublishMethod = 'solution'` are patched into the
   existing solution package before staging. Managed identity components are validated and
   their application and tenant IDs are replaced for the target environment before import;
   after import, deployment verifies the record, its component binding and the managed
   layer, then prints the federated identity credential values. See
   [Deploy plug-in managed identities](managed-identities.md).
8. **Run data migrations and apply staged upgrades.** Configured `dataMigrations` hooks
   run after staging and before upgrades apply. Use them for steps that need both the old
   and new components, such as moving data from an obsolete column into a new column.
   Solutions with a pending upgrade are then applied in reverse dependency order.
9. **Assign and activate processes.** Processes are assigned to the configured
   service-account user and activated. Custom per-solution owner keys can select
   different users. DEPLOY also turns on flows that support staff had turned off in the
   target; see [what DEPLOY turns on](../components/flows.md#what-deploy-turns-on).
10. **Publish customizations and Power Pages sites.** Deployment publishes all
    customizations after process activation. Classic Power Pages sites use the deployment
    profile mapped to the environment and apply the deletions recorded in
    `.portalconfig/manifest.yml`; code sites upload with `pac pages upload-code-site`.
    Configured sites upload sequentially, even when several are configured, so they do
    not race on the same environment and PAC profile; each upload is measured in the
    deployment phase timings. Code Apps using `codeAppPublishMethod = 'pac'` push built
    files after customizations are published. See
    [Power Pages sites](adding-dataverse-components.md#power-pages-sites).
11. **Deploy configuration data, SharePoint templates and Fabric workspaces.** Configured
    [`data`](versioning-configuration-data.md) records are created or updated, deletion
    markers are processed, configured SharePoint PnP template sets deploy, CMR apps
    deploy, and configured Power BI and Fabric workspaces deploy with the pinned Fabric
    CLI. See [Deploying Power BI and Fabric workspaces](powerbi-fabric.md).
12. **Run `postDeploy`, security assignments, and post-deployment settings.**
    `postDeploy` hooks run after data. Configured security assignments run after
    `postDeploy` and before post-deployment organization and Power Platform settings. Role,
    column security profile, and owner-team membership rules resolve users and teams in
    the target. Rules for one principal run in configured order; distinct principals can
    run in parallel. Environments matching `securityAssignments.excludeEnvironments` skip
    the step. See [Security assignments](security-assignments.md).
13. **Record deployment success.** The workflow or pipeline records success only after
    these steps complete. Azure DevOps updates the environment pointer; GitHub updates
    the environment pointer in both promotion modes and writes a per-build success gate
    only in `manual-gate-tag` mode. GitLab creates or updates the annotated
    `deployed/<environment>` Git tag through the GitLab API.

> [!IMPORTANT]
> **Advanced: single-solution migrations.** A single solution uses `Auto` import mode,
> which can apply its upgrade before `dataMigrations`. The multi-solution staging window
> does not exist in that case. Plan a separate migration release if your migration requires
> components that the upgrade removes. See [hook ordering](writing-hooks.md#hook-stages).

### Unmanaged changes in the target

Managed imports set Dataverse's overwrite option, so DEPLOY can remove a change somebody
made directly in the target. Find out what is there before you deploy, not afterwards.

| Situation | What DEPLOY does |
| --- | --- |
| Someone edited a component that is in the solution being imported | Overwrites or removes the direct edit. |
| The edit is to a form, site map, ribbon or app module | Dataverse merges these components, so the direct edit can survive. |
| Another managed solution sits on top of this one for that component | The option doesn't affect that component. |
| The edit is to a component outside the package | Leaves it alone. |
| The same solution version is already installed | Skips the import, so nothing is overwritten. |
| The solution is deployed unmanaged | Doesn't set the option. |

There is no setting to turn this off for managed deployments. Microsoft
[doesn't recommend the option](https://learn.microsoft.com/en-us/power-platform/alm/performance-recommendations)
as a routine answer to unmanaged changes, partly because it slows imports. Prevent the
changes instead:

1. Run [Environment Analysis](environment-analysis.md) (**PREVIEW**) and look for unmanaged
   customizations. Results may be incomplete or incorrect.
2. Copy anything worth keeping back into development and export it.
3. Block new changes with
   [`IsLockdownOfUnmanagedCustomizationEnabled`](adding-dataverse-components.md#organization-wide-settings).

See [solution layers](../concepts/solution-layers.md#handle-one-you-find) for why a direct change can
hide a later fix and how to handle one you find.

### Unmanaged imports

For IMPORT and solutions deployed unmanaged, check `unmanagedCleanup` before running. `Remove` (default) unlinks missing components from the solution. `Delete` can also remove eligible unshared components from the environment. Review the planned changes, check `unmanaged-cleanup-report.json` and investigate failures before retrying. This isn't a general cleanup of unmanaged layers over managed solutions. See [solution options](../setup/solutions-and-solution-checker.md) and [IMPORT](importing-changes.md).

## Deployment Tags

See the [Git tag catalog](../config/git-tags.md) for all tag namespaces and
which workflows create or update them.

| Tag | Meaning |
| --- | --- |
| `v<major>.<minor>.<run>-<branch>` | Source build tag that identifies the source commit used by a numbered build. Characters invalid in Git refs are sanitized. |
| `deployed/<build-key>/<environment>` | GitHub success/gate tag for that build and target, created and checked only in `manual-gate-tag` mode. |
| `deployed/<environment>` | Movable annotated pointer to the last successfully deployed source commit and BUILD run; GitHub also records the Release tag and updates this pointer in both promotion modes. |
| `alm4dataverse/metadata/<release-tag>` | GitHub cleanup's durable identity record for a removed Release, not an asset backup. |

On all platforms the pointer tag is moved after deployment succeeds. GitHub creates the
annotated tag object once and then force-updates the existing ref in a single atomic API
call; a first deployment creates the ref when no pointer exists yet. Azure DevOps updates
the annotated tag locally and force-pushes the ref. GitLab deletes an existing pointer tag
through the API and creates the updated annotated tag with the build, branch, source commit,
BUILD pipeline ID and release tag metadata. Earlier changes to the pointer may
remain in the target alongside the new pointer, so inspect the target before retrying a
failed deployment.

> [!NOTE]
> **Advanced: deployment pointers.** These tags support
> [BUILD baseline selection](building-releases.md#optional-baseline-release).
> BUILD validation and IMPORT do not move them. Do not manually create gate tags to
> bypass a failed deployment, or move environment pointers without reconciling actual state.

`environment-approval` does not create or check per-build gate tags. Its environment
pointers are still needed for `@environment` BUILD validation baselines and to protect
currently deployed Releases from cleanup. GitLab environment promotion behaves the same
way; its deployment pointer tag supports baseline selection and environment history.

When upgrading from the old `<build-name>/deployed/<environment>` gate naming,
existing gates do not satisfy the new manual promotion checks. Rerun deployment of
the same build through the predecessor stages to record the new gates before promoting
it further, after checking that custom hooks are safe to repeat. Do not delete source
build tags to work around the old naming collision.

### Example: test passed but production timed out

Suppose production runs build 171 and the runner times out while importing build 184. The last successful production pointer still refers to 171. That tells you which deployment finished successfully, **not** which components are installed now.

Keep the exact run ID, check [solution history and active operations](troubleshooting.md#solution-import-upgrade-or-process-activation) and inspect any [deployment receipt](deployment-assurance.md#receipts-and-recovery). If the client stopped before publishing a receipt, use server history and destination records. Don't start a second writer. Once the import finishes, check which hooks ran and what they changed in other systems before choosing a retry. A later successful BUILD isn't a replacement for 184.

## Retry, Redeploy, And Recovery

[Choose a recovery route](../concepts/recovery-and-operations.md#choose-a-recovery-route) to decide between retry, forward fix and restore.

To retry, confirm the previous Dataverse operation has finished, resolve any pending
upgrade/conflict, and rerun the failed Azure DevOps stage, GitHub job/workflow or GitLab
deployment job/pipeline with the same build. If replaying a GitHub workflow manually,
specify the target and exact build rather than relying on the latest-successful default;
on GitLab, supply the same numeric `ALM_BUILD_ID`.

To redeploy a known build, select its retained artifact/Release through the same DEPLOY
process. Same-version solution imports may be skipped, but surrounding hooks, activation,
and publishing still run. Test custom hooks for repeatability and verify target settings
afterward; redeployment is not guaranteed to force reapplication of every setting.

> [!CAUTION]
> **An older build is not a guaranteed rollback.** Dataverse solution downgrades, component
> removal, unmanaged layers, and data migrations may prevent or invalidate reverse deployment.
> Use a tested forward-fix or environment restore strategy as appropriate. Retain the
> necessary build assets and backups; deployment tags alone cannot restore data.

After success, verify solution versions, connection references, environment values,
flow ownership/activation, hook results, and application behavior. A success tag records
completion of automation, not functional acceptance testing.
