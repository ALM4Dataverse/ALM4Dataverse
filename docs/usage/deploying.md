# Deploying

```mermaid
flowchart LR
  A[Successful BUILD artifacts<br/>or GitHub Release assets] --> B[DEPLOY Pipeline]
    B -- 1. When approved ---> C[Environment<br/>Env1]
    B -- 2. When approved ---> E[Environment<br/>Env2]
    D[<small>Environment settings: env1</small>] --> C
    F[<small>Environment settings: env2</small>] --> E

    style A fill:#e1f5fe
    style C fill:#f3e5f5
    style B fill:#fff3e0
    style E fill:#f3e5f5
```

The `DEPLOY-<branchname>` workflow deploys a selected build to one or more
environments using environment-specific settings. On GitHub Actions, the
existing `build-run-name` selector accepts an exact Release tag, BUILD name, or
numeric BUILD run ID. The matching Release assets are preferred, with the BUILD
Actions artifact as fallback.

On GitHub Actions with `environment-approval`, BUILD dispatches the deployment
workflow with the exact Release/build identity. In `manual-gate-tag` mode, an
operator starts deployment from Actions. Azure DevOps continues to use its
selected pipeline resource artifact.

Before promoting a build, see [Quality And Validation](quality-and-validation.md) for
the checks that happen in setup, BUILD, before deployment, and after deployment.

> [!NOTE]
> Build versions and Git tags retain their branch suffix; there is no separate
> stable build promotion step.

## Before You Deploy

> [!WARNING]
> **PREVIEW:** Environment Analysis is a preview feature. Results could be incomplete
> or incorrect. Verify important findings in the target environment before making
> deployment decisions.

### Pre-Deployment Checklist

1. Select a successful build from the intended source branch and record its exact identity.
2. Verify target credentials, connections, Dataverse values, and the process-owner UPN. Connections and users must already exist.
3. Review solution removals, data migrations, organization settings, Dynamics 365 app installs or upgrades, and other hooks in that build. App package installation cannot be rolled back; managed deployments can overwrite unmanaged customizations and upgrades can remove components/data.
4. Check that no other import is still running against the target and that approval/concurrency controls are configured.
5. Take or confirm the appropriate environment backup and test a recovery plan for production changes.

> [!NOTE]
> Changing source configuration after BUILD does not change an existing package. Build
> a new release to change its solutions, hooks, defaults, or dependencies. Runtime target
> settings remain external and can change the effect of redeploying the same package.

For a read-only comparison of an environment with the last deployed build and a
proposed build, run `COMPARE` in GitHub Actions or Azure Pipelines. Scheduled analysis
is off by default; when enabled during setup, `COMPARE` runs daily only for the
branch/environment pairs opted in. It can also be started manually for any configured
branch and environment. The proposed build is the latest successful build for the
selected branch. The report shows differences from the last deployment, when available,
and possible changes in the proposed build. A `COMPARE` run fails when confirmed drift
is found, but it does not change the environment or gate separate DEPLOY runs. See the
[environment analysis reference](../config/pipelines.md#environment-analysis).

If [Playwright UI tests](../config/alm-config.md#playwright-ui-tests) are enabled for
this environment, `preDeploy` tests run after the `preDeploy` hook and before any
solution import. `postDeploy` tests run after post-deploy settings. A failure stops the
deployment when `failOperation` is `$true`. The report lists the test configuration as
configured items that are not run by Environment Analysis.

### Review the Environment Analysis Report

Open the `COMPARE` run in GitHub Actions or Azure Pipelines, or start a manual run for
a specific branch and environment. The report compares the proposed build with the build
last deployed there, if one is recorded, and separates **Environment drift** from
**Deployment impact**. Neither section simulates deployment, and areas the report cannot
compare are marked **Partially assessed** or **Not assessed** rather than omitted. The
full report anatomy, a sample report and per-surface coverage are in
[Environment Analysis](environment-analysis.md).

## Choose A Build And Target

**Azure DevOps:** open the branch's DEPLOY pipeline and choose **Run pipeline**. In
**Resources**, select the `build` resource's exact successful BUILD run. Select applicable
stages if needed, run, and complete any configured approvals. The default pipeline
resource trigger also starts DEPLOY after a matching branch BUILD.

**GitHub Actions:** open the branch's DEPLOY workflow and choose **Run workflow**.
Select the branch and enter `build-run-name` as a Release tag, exact BUILD name, or numeric
BUILD run ID. Blank selects the latest successful build, which may change between manual
promotions. Use an explicit identity when promoting or redeploying.

| GitHub mode | First stage | Later stages | Manual selection |
| --- | --- | --- | --- |
| `environment-approval` | Automatic build dispatch | Chain after success and configured environment protection checks | Empty `target-environment` starts from stage one; a named target selects that stage. |
| `manual-gate-tag` | Manual | Separate manual run per stage; checks predecessor tag for the same build | `target-environment` is required. |

Approval mode does not itself create an approval rule. Without configured protection,
stages run automatically. Gate-tag mode records prior success; it does not require an
independent reviewer. Configure [GitHub deployment modes](../setup/github-manual-setup.md#deployment-configuration)
and [platform plan restrictions](../setup/github-manual-setup.md#github-licence-limitations) deliberately.

> [!IMPORTANT]
> **Configure deployment targets.**
>
> Each `DEPLOY-<branchname>.yml` pipeline/workflow is associated with a single branch and must be edited to add a list of environments to deploy to, in sequence.
>
> **Azure DevOps**: Each environment requires a [service connection](../config/azdo-environment-service-connection.md) for auth and a [variable group](../config/azdo-environment-variable-group.md) for environment-specific values. Add the following variable group policies:
>
> - **Exclusive lock** — ensures only one deployment at a time can touch the environment.
> - **Approval** — requires approvers to sign off before deployment starts.
>
> **GitHub Actions**: Each target requires [variables and secrets](../setup/github-variables.md). Secrets must be listed explicitly in each stage's `secrets-json` input. Required-reviewer availability depends on plan and visibility; private Pro/Team repositories do not have this rule. See [manual gate-tag promotion](../setup/github-manual-setup.md#manual-gate-tag-promotion) for the manual alternative.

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

In Azure DevOps and GitHub approval mode, a successful stage allows the next configured
stage to start, subject to checks. In GitHub manual gate-tag mode, start the next stage
separately with the same build identity.

> [!WARNING]
> Before retrying a failed stage, inspect its logs and Dataverse solution history. A
> timeout or cancellation may leave an import running server-side. Hooks may already
> have partially changed data; repeated execution must be safe.

## Deployment Assurance And Preflight

Opt-in deployment assurance adds read-only preflight checks before any target change,
post-deployment verification afterwards, receipts published even on failure, and
optional backup checkpoints for DEPLOY. Preflight findings also appear in the
[Environment Analysis](environment-analysis.md) report when enabled, without creating a
deployment attempt. Behaviour, receipts and verification hooks are in
[Deployment assurance](deployment-assurance.md).

## Deployment Sequence

`DEPLOY`, `IMPORT`, and BUILD deployment validation run the same deployment sequence.
They differ in their target and package selection: `DEPLOY` deploys the selected build to
a deployment environment, `IMPORT` builds from source and deploys unmanaged packages to
a development environment, and BUILD validation deploys to its validation environment.
Optional item and hook [`dependsOn` dependencies](../config/alm-config.md#deployment-dependencies)
can move individual items or add dependency ordering to hooks without changing items
that keep their defaults. See
[deployment order concepts](../setup/deployment-ordering.md#concepts) for diagrams of
the default sequence and advanced overrides, and
[configure deployment order in guided setup](../setup/deployment-ordering.md).

1. **Wait for configured controls.** The workflow or pipeline waits for configured checks
   and approvals, such as the Azure DevOps exclusive lock and approval, or GitHub
   environment protection. Generated GitHub DEPLOY and BUILD validation jobs set a
   concurrency group per target environment with `cancel-in-progress: false`; generated
   Azure DevOps BUILD, EXPORT, IMPORT and DEPLOY stages declare `lockBehavior: sequential`
   and rely on the Exclusive lock check setup adds to each `Environment-<name>` variable
   group. Approval and concurrency remain separate controls.
2. **Resolve deployment assets.** GitHub Actions tries the matching Release's
   `artifacts.zip` first, then falls back to the selected BUILD Actions artifact. Azure
   DevOps downloads the selected BUILD pipeline artifact.
3. **Use the selected build's identity.** The deployment job name matches the release
   or build identity.
4. **Read environment settings.** Settings come from the configuration associated with
   the environment: the Azure DevOps variable group, GitHub environment values, or GitHub
   repository variables with optional environment prefixes. Secrets are selected
   explicitly in `secrets-json` or `secretVariables` and matched to the values each
   solution requires. Authentication inputs, configured service-account UPNs and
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
   `deployUnmanaged` or the operation is `IMPORT`. Deployment decides what to do for each
   solution from the target state:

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
   different users.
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
    only in `manual-gate-tag` mode.

> [!IMPORTANT]
> **Advanced: single-solution migrations.** A single solution uses `Auto` import mode,
> which can apply its upgrade before `dataMigrations`. The multi-solution staging window
> does not exist in that case. Plan a separate migration release if your migration requires
> components that the upgrade removes. See [hook ordering](../config/alm-config.md#hooks).

## Deployment Tags

See the [Git tag catalog](../config/git-tags.md) for all tag namespaces and
which workflows create or update them.

| Tag | Meaning |
| --- | --- |
| `v<major>.<minor>.<run>-<branch>` | Source build tag that identifies the source commit used by a numbered build. Characters invalid in Git refs are sanitized. |
| `deployed/<build-key>/<environment>` | GitHub success/gate tag for that build and target, created and checked only in `manual-gate-tag` mode. |
| `deployed/<environment>` | Movable annotated pointer to the last successfully deployed source commit and BUILD run; GitHub also records the Release tag and updates this pointer in both promotion modes. |
| `alm4dataverse/metadata/<release-tag>` | GitHub cleanup's durable identity record for a removed Release, not an asset backup. |

On both platforms the pointer tag is moved after deployment succeeds. GitHub creates the
annotated tag object once and then force-updates the existing ref in a single atomic API
call; a first deployment creates the ref when no pointer exists yet. Azure DevOps updates
the annotated tag locally and force-pushes the ref. Earlier changes to the pointer may
remain in the target alongside the new pointer, so inspect the target before retrying a
failed deployment.

> [!NOTE]
> **Advanced: deployment pointers.** These tags support
> [BUILD baseline selection](building-releases.md#optional-baseline-release).
> BUILD validation and IMPORT do not move them. Do not manually create gate tags to
> bypass a failed deployment, or move environment pointers without reconciling actual state.

`environment-approval` does not create or check per-build gate tags. Its environment
pointers are still needed for `@environment` BUILD validation baselines and to protect
currently deployed Releases from cleanup.

When upgrading from the old `<build-name>/deployed/<environment>` gate naming,
existing gates do not satisfy the new manual promotion checks. Rerun deployment of
the same build through the predecessor stages to record the new gates before promoting
it further, after checking that custom hooks are safe to repeat. Do not delete source
build tags to work around the old naming collision.

## Retry, Redeploy, And Recovery

To retry, confirm the previous Dataverse operation has finished, resolve any pending
upgrade/conflict, and rerun the failed Azure DevOps stage or GitHub job/workflow with
the same build. If replaying a GitHub workflow manually, specify the target and exact
build rather than relying on the latest-successful default.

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
