# Environment Analysis

`COMPARE` is a read-only **PREVIEW** comparison of an environment with its last deployed
build and the proposed build. Use it before deployment to review drift and deployment
impact without changing the target. Results can be incomplete or incorrect; verify
important findings in the target environment before making deployment decisions. See
[Preview And Experimental Features](preview-features.md) for all preview capabilities
and their limits.

The report is evidence for a decision. It doesn't simulate a deployment or stop one. See
[testing](../concepts/testing.md) for the checks to use beside it, and
[watching for breakage](../concepts/recovery-and-operations.md#watch-for-breakage-without-a-deployment)
for using it between deployments.

## Review the Environment Analysis Report

Open the `COMPARE` run in GitHub Actions, Azure Pipelines or GitLab CI. To check a
specific environment before deployment, start a manual run and select its branch and
environment. The report compares the proposed build with the build last deployed
there, if one is recorded.

Read the report in the run summary. Download the analysis artifact whose name includes the branch and environment (for example `environment-analysis-main-TEST` on GitHub Actions, `environment-analysis-report-main_TEST` on Azure Pipelines, or `environment-analysis-report.json` and `.md` on GitLab CI). Long names are shortened with a deterministic hash suffix so identifiers stay within platform limits, for the full JSON report. The report has two main sections:

- **Environment drift** shows differences between the environment and its last deployed build,
  such as solution versions, components, and customizations. Without a recorded
  deployment, the report cannot check drift.
- **Deployment impact** shows changes the proposed build may make, including solution
  components, a read-only stale unmanaged component cleanup preview, configured data records, settings, environment variables, connection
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
not assessed. The report compares deployment hook files across all deployment hook
stages by path and content, and reports changes to `skipWhenDataverseDisabled`, but it
does not run hooks and does not claim to know their effects. Hook paths that are missing from
the build or resolve outside the build artifact are marked **Not assessed**.
Configured deployment ordering (`dependsOn` on items, phase anchors or named hook
steps) is also marked **Not assessed**: the report does not simulate phase placement
or how changed execution order affects deployment side effects. When
`usePackageDeployer` is enabled, the report also marks Package Deployer lifecycle
callbacks, native solution skip decisions and package deployment side effects **Not
assessed**; it still compares the packaged solution files and configured data.
Classic Power Pages files are compared, but a deployment profile selected for the
environment is marked **Not assessed**; the report does not compare the values it applies.
Analysis does not import solutions, change Dataverse records or apply infrastructure
plans. Terraform planning can read remote state and run configured integrations and data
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

### Unmanaged component cleanup preview

**PREVIEW:** This section plans stale unmanaged component cleanup without simulating an import or changing Dataverse. Review these items before choosing Remove or Delete.

Assessment: **Not applicable**. Remove unlinks solution membership only; Delete also removes unshared components when a live delete operation resolves safely.

#### Example

Configured mode: Remove. Target: managed target solution (cleanup not applicable). Status: **Not applicable**.

## Other configured items

These configured items and deployment behaviors could not be fully compared. The reason is shown for each one.

| Type | Configuration path | Configured item | Why it could not be compared |
|---|---|---|---|
| CMR app | cmrApps[0] | Contacts (ALM4Dataverse) | CMR apps are provisioned and deployed outside Dataverse. The report does not inspect the target app or compare its built files with the environment. |
| Deployment hook | hooks.preDeploy[0] | hooks/pre.ps1 | The report compares configured hook files between builds but does not run hooks or assess their effects. |
| Deployment order | dependsOn | Deployment dependency ordering | Deployment resolves dependsOn references, phase anchors and named hook ordering at run time. The report does not simulate phase placement or compare the side effects of changed execution order. |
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
  guess them. Store sensitive values as secrets; see the GitHub, Azure DevOps and GitLab
  guidance below. Environment variable values are never included in the report; the report can
  mark a proposed value as `Invalid` with the definition's validation error message, or
  mark a required definition with no default and no supplied value as `Missing`.
  Definitions with malformed or unrecognized validation metadata, and solution packages
  whose definitions cannot be read, are shown as not assessed.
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
  infrastructure module parameter values, managed identity ID replacement, Package
  Deployer preview lifecycle behavior and native import skip decisions, and data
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
[GitHub secrets guidance](../config/github-secrets.md), and
[GitLab variables guidance](../config/gitlab-variables.md) for permissions and
runtime-value configuration.

## Configuration reference

Environment names, scheduling and pipeline inputs are in the
[environment analysis reference](../config/pipelines.md#environment-analysis). To run a
comparison, see [Deploying](deploying.md).
