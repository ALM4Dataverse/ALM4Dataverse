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

Open the `COMPARE` run in GitHub Actions or Azure Pipelines. To check a
specific environment before deployment, start a manual run and select its branch and
environment. The report compares the proposed build with the build last deployed
there, if one is recorded.

Read the report in the run summary. Download the analysis artifact whose name includes the branch and environment (for example `environment-analysis-main-TEST` on GitHub Actions or `environment-analysis-report-main_TEST` on Azure Pipelines). Long names are shortened with a deterministic hash suffix so identifiers stay within provider limits.
for the full JSON report. The report has two main sections:

- **Environment drift** shows differences between the environment and its last deployed build,
  such as solution versions, components, and customizations. Without a recorded
  deployment, the report cannot check drift.
- **Deployment impact** shows changes the proposed build may make, including solution
  components, configured data records, settings, environment variables, connection
  references, Dynamics 365 app installs or upgrades, Power Pages sites, Code App files,
  security assignments, and infrastructure plans. Security assignments show planned
  additions and removals for direct roles, column security profiles, and owner-team
  membership; an excluded environment is reported with the matching pattern. Data
  changes show the record identity and changed columns, not the record's other values.
  Configured lookups are resolved by their configured key; file and image columns are
  compared by content hash. Neither lookup values nor file or image contents are included.
  Setting values, connection IDs, infrastructure parameter values and raw plan output
  are not shown. Where the target record can be identified, the report links to it in
  Dataverse. New records do not have a target record to link to.

Each solution entry reports the package kind and path selected like DEPLOY: managed
(`<name>_managed.zip`) by default, or unmanaged (`<name>.zip`) when the solution sets
`deployUnmanaged`. A direct analysis run can also pass `-UseUnmanagedSolutions` to
force unmanaged packages. Candidate and baseline configurations use the same merged
configuration path as DEPLOY, so inherited fork defaults, hooks, and settings appear in
the report. Connection-reference inputs follow DEPLOY's precedence: `DataverseConnRef_*`
variables are applied first, then values from `DATAVERSE_CONNECTION_REFS` (or its
`DATAVERSE_CONN_REFS` fallback) override matching names.

Check the status and the **Unsupported component types** and **Other configured items**
sections. **Partially assessed** means some items could not be
compared. **Not assessed** means the report could not compare that area. Neither means
there were no changes. The report does not simulate a deployment: it cannot always link
changed package files to a specific component. Mapping paths and package metadata link
files to existing components only when that match is unambiguous; other effects remain
not assessed. The report compares deployment hook files by path and content, but it does
not run hooks and does not claim to know their effects. Hook paths that are missing from
the build or resolve outside the build artifact are marked **Not assessed**.
Classic Power Pages files are compared, but a deployment profile selected for the
environment is marked **Not assessed**; the report does not compare the values it applies.
Analysis does not import solutions, change Dataverse records or apply infrastructure
plans. Terraform planning can read remote state and run configured providers and data
sources, and may briefly acquire its normal state lock. Only use it with trusted
Terraform code. SharePoint PnP template files are listed but are not compared with a
live SharePoint site. Fabric workspace item folders are listed but are not compared
with a live Fabric workspace.

Scheduled analysis is off by default. During setup, opt in each deployment
environment that should be checked daily. A scheduled or manual run fails when it
finds confirmed environment drift, while deployment-impact risks alone do not fail
the run. Manual runs can select one configured environment even when it is not
included in the schedule. The report remains available when a confirmed difference
fails the run.

<details>
<summary>Example environment comparison report (sample values)</summary>

```markdown
# PREVIEW: Environment comparison: TEST

> [!WARNING]
> **PREVIEW:** Environment Analysis is a preview feature. Results could be incomplete or incorrect. Verify important findings in the target environment before deployment.

> Read-only comparison generated 2026-12-05T16:58:33.4348777Z. It does not import solutions or change Dataverse records.

| Last deployed build | Proposed build | Environment drift | Deployment impact |
|---|---|---|---|
| Build 1234 | Build 5678 | **Assessed** - 2 confirmed differences | **Partially assessed** - 2 possible solution changes or issues; 3 configured data changes; 2 security assignment changes; 0 infrastructure changes |

**How to read this:** the proposed build is the latest successful build for the selected branch. Environment drift shows differences from the last deployed build. Deployment impact estimates what the proposed build may change; it does not simulate a solution import. Review items marked **Partially assessed** or **Not assessed** before deployment.

## Environment drift

Differences between the current environment and the last deployed build:

### Example

| Finding | What this means | Dataverse record |
|---|---|---|
| Unmanaged customization | This component has an unmanaged customization in the 'Active' layer. | - |
| Solution version differs from last deployment | The installed version 1.0.1.0 differs from the version 1.0.0.0 in the last deployed build. | - |

## Deployment impact

Possible effects of deploying the proposed build to this environment:

### Example

Deployment selects the **Managed** (`solutions/Example_managed.zip`) package.

| Potential change | What this means |
|---|---|
| Component added to proposed build | The proposed build adds component 'new_flow' (type 29) compared with the last deployed build. |
| Package files differ from last deployed build | The proposed package files differ from the last deployed build. This does not show exactly what an import will change. Files: customizations.xml, solution.xml. |


### Dynamics 365 apps

Drift assessment: **Not configured**.
No app minimum versions were recorded for the last deployment.

Deployment impact assessment: **Not configured**.
No Dynamics 365 app minimum versions are configured.
### Configuration data

Assessment: **Assessed**. The report shows record identifiers and changed column names, but not other record values.

| Create | Update | Delete | Deactivate | Not assessed |
|---:|---:|---:|---:|---:|
| 1 | 1 | 1 | 0 | 0 |

| Change | Table | Record | Changed columns | Found in | Details | Target record |
|---|---|---|---|---|---|---|
| Update | contoso_setting | Id=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa | contoso_value | Proposed build | - | [Open in Dataverse](https://example.crm.dynamics.com/main.aspx?pagetype=entityrecord&etn=contoso_setting&id=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa) |
| Create | contoso_setting | Id=proposed-new |  | Proposed build | - | - |
| Delete | contoso_setting | Id=bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb |  | Last deployed build | - | [Open in Dataverse](https://example.crm.dynamics.com/main.aspx?pagetype=entityrecord&etn=contoso_setting&id=bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb) |

### Environment settings

Assessment: **Not configured**. Setting values are never included in the report. When both pre- and post-deployment settings are available, the post-deployment settings are used.

No configured setting changes were identified.

### Environment variables and connection references

Assessment: **Not configured**. Environment variable values, connection IDs and secrets are compared privately and are never included in this report.

No environment variable or connection reference values were provided for comparison.

### Security assignments

Assessment: **Assessed**. 1 addition(s), 1 removal(s), 1 unchanged.

| Change | Rule | Principal | Scope | Details | Target |
|---|---|---|---|---|---|
| Add | #1 Add | Team: Contoso App Team | Contoso | Contoso App User | [Open in Dataverse](https://example.crm.dynamics.com/main.aspx?pagetype=entityrecord&etn=team&id=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa) |
| Remove | #2 Replace | User: maker@contoso.com | Contoso | Basic User | [Open in Dataverse](https://example.crm.dynamics.com/main.aspx?pagetype=entityrecord&etn=systemuser&id=bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb) |

Only direct assignments are compared. Roles inherited from team membership are not included. Replace entries are scoped to their role business unit.

### Power Pages sites

Assessment: **Partially assessed**. Site files are downloaded and compared without making changes. The report lists file paths, but not file contents or site IDs. Deletions listed by a classic site are marked not assessed because the affected records cannot yet be identified.

No configured Power Pages site changes were identified.

### Code Apps

Assessment: **Not configured**. Code App files are compared with the current environment when an export is available; otherwise, they are compared with the last deployed build. The report says which comparison was used.

No Code App file changes were identified.


### Deployment hooks

Assessment: **Partially assessed**. Configured hook files are compared by content between the last deployed build and the proposed build. Hook effects are **not assessed**: the report never runs hook code and cannot know what it would change.

| Change | Hook point | Hook file | Effect |
|---|---|---|---|
| Changed | preDeploy | hooks/pre.ps1 | The deployment runs this hook, but the report cannot determine its effects without executing it. |
| Added | postDeploy | hooks/post.ps1 | The proposed build adds this hook, but the report cannot determine its effects without executing it. |

### Package file changes and component updates

Mapping paths and solution-package metadata can link some changed files to existing components. This compares package contents only; it does not simulate a solution import.

| Solution | Component type | Components | Changed package files | Assessment |
|---|---|---|---|---|
| Example | Workflow (29) | Not identified | customizations.xml | Not assessed |

### Solution component coverage

The report found 3 component types in Dataverse and 3 component types in solution packages, including types not listed by Dataverse. It matched 3 of 3 components between packages (100%) and compared 0 of them with the current environment (0%). It could not compare 3 of these components with the environment. Matches use the component type and package ID, or the schema name when no ID is available. Components without enough information to match are listed as not compared.

When Dataverse can identify a component's table and record name, the report includes a link to that record. If it cannot identify the table, package comparison can still be performed.

| Solution | Found in | Component type | Component | Dataverse table | Record name column | How matched | Comparison with environment | Target record |
|---|---|---|---|---|---|---|---|---|
| Example | Last deployed build | Workflow (29) | example_flow | Not identified | Not identified | Matched by component type and ID or schema name | Not compared: unsupported component type | - |
| Example | Proposed build | Workflow (29) | example_flow | Not identified | Not identified | Matched by component type and ID or schema name | Not compared: unsupported component type | - |
| Example | Proposed build | Workflow (29) | new_flow | Not identified | Not identified | Matched by component type and ID or schema name | Not compared: unsupported component type | - |

### Unsupported component types

These component types were found in the solution packages but could not be fully compared with the environment. The reason is shown for each type.

Managed identity application and tenant IDs are replaced during deployment and are not compared by this report.

| Solution | Component type | Count | Found in | Why it was not compared |
|---|---|---:|---|---|
| Example | Attribute (2) | 1 | Current environment | These components could not be identified well enough to match them to the current environment. |
| Example | Workflow (29) | 3 | Last deployed build, Proposed build, Current environment | Some package components do not have IDs that can be matched to the current environment. |
| Example | Workflow (29) | 1 | Current environment, Proposed build | Changed package files may belong to one or more listed components; the report cannot identify which component was updated. |

### Infrastructure modules

Assessment: **Not configured**. Bicep checks what would change in Azure; Terraform creates a plan. Neither applies changes. Resource values and command output are not included.

No infrastructure modules are configured.

### SharePoint templates

Assessment: **Not configured**. Template files are listed, but this report does not connect to SharePoint or compare site contents.

No SharePoint template folders are configured.

### Power BI and Fabric workspaces

Assessment: **Not configured**. Workspace item folders are listed, but this report does not connect to Fabric or compare workspace definitions.

No Fabric workspaces are configured.

## Other configured items

These configured items and deployment behaviors could not be fully compared. The reason is shown for each one.

| Type | Configuration path | Configured item | Why it could not be compared |
|---|---|---|---|
| CMR app | cmrApps[0] | Contacts (ALM4Dataverse) | CMR apps are provisioned and deployed outside Dataverse. The report does not inspect the target app or compare its built files with the environment. |
| Deployment hook | hooks.preDeploy[0] | hooks/pre.ps1 | The report compares configured hook files between builds but does not run hooks or assess their effects. |
| Process ownership and activation | solutions.Example.serviceAccountUpnConfigKey | Example | Deployment assigns the processes in this solution to the configured service account and activates them. The report does not compare process ownership or activation state. |
| Customization publishing | solutions | Publish all customizations | Deployment publishes customizations after imports and process activation. Publishing can surface components and cascade changes; the report does not simulate it. |
| Solution import behavior | solutions | Import, upgrade and same-version skip | Deployment chooses import, update, staged upgrade or skip based on the installed solution. The report compares package contents but does not simulate these decisions or holding solutions. |
| Power Pages code site | solutions.Example.codeSites |  | The proposed code site files could not be inspected. Check the pipeline logs for details. |


For more detail, download the JSON report: `environment-analysis-report.json`.
```

</details>

Some comparisons need extra setup or permissions:

- To compare environment variables and connection references, provide their values
  for the selected environment. The report does not use solution-package defaults to
  guess them. Store sensitive values as secrets; see the provider guides below.
- Comparing Power Platform settings requires the
  `EnvironmentManagement.Settings.Read` permission.
- Configured Dynamics 365 app versions require
  `EnvironmentManagement.Environments.Read` and
  `AppManagement.ApplicationPackages.Read`. DEPLOY also needs
  `AppManagement.ApplicationPackages.Install` and permission to administer apps
  in the target environment. Package installations can update solutions and
  components and cannot be rolled back.
- Power Pages comparisons need exactly one matching site and a successful PAC download.
- Code App files may be compared with the last deployed BUILD instead of the live
  environment. Check the report to see which was used.
- Code Apps configured with `codeAppPublishMethod = 'pac'` are not yet assessed;
  that method deploys project files separately from the solution package.
- CMR apps, Power BI and Fabric workspaces, process ownership and activation,
  customization publishing, solution import mode and same-version skip decisions,
  infrastructure module parameter values, managed identity ID replacement, and data
  drift since the last deployed build are not compared. They appear in **Other
  configured items** with a reason.
- Deployment hook files are compared by content, but their effects are unknown and
  they are never executed. Inspect hook changes before deployment.
- Infrastructure plans need suitable Azure and Terraform backend access for each
  configured scope. A failed plan is marked as not assessed; it does not run a
  deployment command. Some Azure results cannot confirm whether a resource will
  change, so the report marks them as not assessed instead of counting them as changes.

For details, see the
[environment analysis reference](../config/pipelines.md#environment-analysis),
[Azure DevOps variable-group guidance](../config/azdo-environment-variable-group.md),
and [GitHub secrets guidance](../config/github-secrets.md) for permissions and
runtime-value configuration.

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

Deployment assurance is an opt-in preview capability aligned with COMPARE/drift
analysis. Set `deploymentAssurance.preflight = $true` to enable read-only
preflight checks before any target change. When enabled, DEPLOY checks
credentials, service accounts, runtime inputs, target solution state, settings
prerequisites and CMR readiness. Blocked checks fail before changes are applied
and produce a `failed_preflight` receipt; preflight is off by default.

Basic deployment input validation is independent of `deploymentAssurance.preflight`:
before connecting or staging any solution, deployment checks the required
authentication inputs, every configured service-account UPN and the
connection-reference and environment-variable override maps. A missing or malformed
value stops the run with no changes applied.

To inspect the same checks without creating a deployment attempt, enable preflight
and run **COMPARE** for the branch and environment. Its read-only report includes a
**Deployment preflight** section showing each check, finding, remediation and
status (`Passed`, `Warning`, `Blocked` or `Unassessable`). When preflight is
disabled, COMPARE omits that section. COMPARE does not create a backup, receipt,
tag or deployment record, and a passing result does not replace the preflight
that DEPLOY runs again immediately before mutation.

Post-deployment verification is also off by default; set
`deploymentAssurance.verification = $true` to enable it. After deployment,
built-in verification checks installed solution versions, applied
environment-variable and connection-reference values, process activation and
ownership, and configuration data where feasible, then runs any
`postDeployVerification` hooks. Verification failures report that changes
were applied but verification failed and prevent success tags from moving.
Managed-identity deployment assertions remain a separate mandatory gate after
post-deployment hooks regardless of the verification setting; their failures are
reported as verification failures when verification is enabled and as deployment
failures otherwise. Hook console output and exception text are not copied into receipts; the receipt
records hook status and a generic failure message only.
Deployment receipts and summaries are published from the artifact even when
deployment or verification fails. Opt-in backup checkpoints are configured
through `deploymentAssurance.backup.environments` and run only for DEPLOY; see the
[configuration reference](../config/alm-config.md#deployment-assurance) and the
[setup guide](../setup/deployment-assurance.md).

## Deployment Sequence

`DEPLOY`, `IMPORT`, and BUILD deployment validation run the same deployment sequence.
They differ in their target and package selection: `DEPLOY` deploys the selected build to
a deployment environment, `IMPORT` builds from source and deploys unmanaged packages to
a development environment, and BUILD validation deploys to its validation environment.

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
