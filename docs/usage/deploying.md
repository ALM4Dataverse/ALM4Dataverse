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

For a read-only comparison of an environment with the last deployed build and a
proposed build, run `COMPARE` in GitHub Actions or Azure Pipelines. It runs daily
and can also be started manually for a branch and environment. The proposed build
is the latest successful build for the selected branch. The report shows differences
from the last deployment, when available, and possible changes in the proposed build.
The COMPARE run fails when confirmed drift is found, but it does not change the
environment or gate separate DEPLOY runs. See the
[environment analysis reference](../config/pipelines.md#environment-analysis).

### Review the Environment Analysis Report

Open the `COMPARE` run in GitHub Actions or Azure Pipelines. To check a
specific environment before deployment, start a manual run and select its branch and
environment. The report compares the proposed build with the build last deployed
there, if one is recorded.

Read the report in the run summary. Download the `environment-analysis-report` artifact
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
live SharePoint site.

Scheduled COMPARE runs are off by default. During setup, opt in each deployment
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
- CMR apps, process ownership and activation, customization publishing, solution
  import mode and same-version skip decisions, infrastructure module parameter values,
  managed identity ID replacement, and data drift since the last deployed build are
  not compared. They appear in **Other configured items** with a reason.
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

1. Select a successful build from the intended source branch and record its exact identity.
2. Verify target credentials, connections, Dataverse values, and the process-owner UPN. Connections and users must already exist.
3. Review solution removals, data migrations, organization settings, Dynamics 365 app installs or upgrades, and other hooks in that build. App package installation cannot be rolled back; managed deployments can overwrite unmanaged customizations and upgrades can remove components/data.
4. Check that no other import is still running against the target and that approval/concurrency controls are configured.
5. Take or confirm the appropriate environment backup and test a recovery plan for production changes.

> [!NOTE]
> Changing source configuration after BUILD does not change an existing package. Build
> a new release to change its solutions, hooks, defaults, or dependencies. Runtime target
> settings remain external and can change the effect of redeploying the same package.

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

## Deployment Sequence

- **The pipeline waits for all configured policies to be met.**
  For instance the exclusive lock and approval steps.
- **The deployment assets are resolved.** GitHub Actions tries the matching
  Release's `artifacts.zip` first, then downloads the selected BUILD Actions
  artifact if the Release asset is unavailable. Azure DevOps downloads the
  selected pipeline artifact.
- **The name of the deployment job matches the release number.**
- **Environment settings are read from the configuration associated with the environment** (Azure DevOps: variable group; GitHub Actions: GitHub environment values or repository variables, with optional environment prefixes; secrets are selected explicitly in `secrets-json`), matching with those required by each solution.
- **Configured Bicep and Terraform modules are deployed after `preDeploy` and before solution staging.** BUILD validates local modules and packages their files; DEPLOY uses the locked Azure CLI, Bicep CLI and Terraform versions. A failed infrastructure deployment stops the release.
- **Solutions are deployed if needed in the configured dependency order**:
  - If the solution is already present with the same version, the import is skipped.
  - If the solution is not currently present in the environment, the 'Import' method is used
  - If there's a pending unmerged upgrade with a different version, an error is thrown with details asking you to resolve it. This is not automated because it can result in data loss. You either need to remove (warning - data loss) or apply the prior upgrade before retrying.
  - If there's a pending upgrade for the same version, the 'Stage for upgrade' is skipped
  - If the solution is already present with a different version the 'Update' (if Major.Minor matches) or 'Stage for Upgrade' method is used
- **If you've configured any `dataMigrations` hook extensions in `alm-config.psd1`, these will be executed**.
  This stage is designed to let you run steps that need both the old and new components to be present. For instance, moving data from an old/obsolete column (which is no longer present in the solution version being upgraded to) and into a new column.
- **Solutions that have a pending upgrade then have them applied in reverse dependency order**.
- **Processes are assigned to the configured service-account user and activated.** Custom per-solution owner keys can select different users.
- **Managed identity solution components are validated before import, and their application and tenant IDs are replaced for the target environment.** After import, deployment verifies the record, its component binding and the managed layer, then prints the federated identity credential values. See [Deploy plug-in managed identities](managed-identities.md).
- **Code apps are deployed with their solution changes, configured [`data`](versioning-configuration-data.md) records are created or updated, then `postDeploy` hooks run.** By default, built files are patched into existing solution components before import; set `codeAppPublishMethod = 'pac'` to push with PAC after customizations are published. Code apps are configured per solution using the [`codeApps` setting](../config/alm-config.md#solutions).
- **Configured security assignments run after `postDeploy` and before post-deployment settings.** Role, column security profile, and owner-team membership rules resolve users and teams in the target. Rules for one principal run in configured order; distinct principals can run in parallel. Environments matching `securityAssignments.excludeEnvironments` skip the step. See [Security assignments](security-assignments.md).
- **Power Pages sites are uploaded after customizations are published.** Classic sites use the deployment profile mapped to the environment and apply the deletions recorded in `.portalconfig/manifest.yml`; code sites are uploaded with `pac pages upload-code-site`. See [Power Pages sites](adding-dataverse-components.md#power-pages-sites).
- **The workflow or pipeline records deployment success only after these steps complete.** Azure DevOps updates the environment pointer; GitHub updates the environment pointer in both promotion modes and writes a per-build success gate only in `manual-gate-tag` mode.

`preDeploy` runs before staging. The default is managed deployment; `deployUnmanaged`
selects a solution's unmanaged package. IMPORT uses the same deployment script with a
global unmanaged override and different import flags.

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
| Source build tag | Identifies the source commit used by a numbered build. Characters invalid in Git refs are sanitized. |
| `deployed/<build-name>/<environment>` | GitHub success/gate tag for that build and target, created and checked only in `manual-gate-tag` mode. |
| `deployed/<environment>` | Movable annotated pointer to the last successfully deployed source commit and BUILD run; GitHub also records the Release tag and updates this pointer in both promotion modes. |
| `alm4dataverse/metadata/<release-tag>` | GitHub cleanup's durable identity record for a removed Release, not an asset backup. |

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
