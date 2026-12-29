# Importing Changes

```mermaid
flowchart LR
    A[Repository Branch<br/>&lt;branchname&gt;] --> B[IMPORT Pipeline]
    B --> C[Development Environment<br/>Dev-&lt;branchname&gt;]
    D[<small>Environment settings: Dev-&lt;branchname&gt;</small>] --> B

    style A fill:#e1f5fe
    style C fill:#f3e5f5
    style B fill:#fff3e0
```

The `IMPORT` pipeline for each repo is used:

- When you have an empty development environment and you want to seed it from source control so you can start development.
- When you have an existing development environment and you want to update it with any changes from source control.

> [!IMPORTANT]
> IMPORT is for **development synchronization**, not promotion of a numbered release.
> It packs the selected source and imports unmanaged solutions. Use [DEPLOY](deploying.md)
> to promote a previously built package without rebuilding it.

## Before You Import

1. EXPORT any uncommitted maker work first. IMPORT is not a merge of target-only changes with source control.
2. Merge/rebase the desired upstream changes into the development branch and [resolve conflicts in source control](branching-strategies.md#when-solution-source-conflicts). Give merged solution content a new version: IMPORT skips a solution when the environment already has that version.
3. Confirm the branch's development target and its connection references, Dataverse values, and process-owner UPN.
4. Ensure external dependencies, connections, users, and required licenses exist in the target. IMPORT does not create a Dataverse environment or those dependencies.
5. Inspect configured build/deployment hooks; they may modify data or organization settings.

> [!NOTE]
> **Advanced: branch-specific development targets.**
>
> ALM4Dataverse uses a convention-based approach to associate each branch with a development environment:
>
> - **Azure DevOps**: uses `Dev-<Build.SourceBranchName>`, the final branch path component. For `feature/customer-import`, this is `Dev-customer-import`.
> - **GitHub Actions**: uses the GitHub environment named `Dev-<branchname>` (e.g. `Dev-main`).
> - **GitLab CI**: uses the GitLab environment named `Dev-<branchname>` (e.g. `Dev-main`).
>
> GitHub Actions and GitLab CI use the full branch name. See
> [branching strategies](branching-strategies.md) for the naming difference and the
> sequence EXPORT, integrate source, then IMPORT.

## Run IMPORT

**Azure DevOps:**

1) Navigate to the **Pipelines** area of your AzDO project.
2) Select the **All** tab and navigate to the folder with the same name as your repo.
3) Select the `IMPORT` pipeline and click **Run pipeline**.
4) If you're using multiple branches, select the correct branch. Otherwise it defaults to `main`.
5) Click **Run**. The view will switch automatically to show progress. Wait until it is shown as successful.

**GitHub Actions:**

1) Navigate to the **Actions** tab of your repository.
2) Select the **IMPORT** workflow and click **Run workflow**.
3) If you're using multiple branches, select the correct branch. Otherwise it defaults to `main`.
4) Click **Run workflow**. Select the running workflow run to follow its progress. Wait until it is shown as successful (green checkmark).

**GitLab CI:**

1) Open **Build > Pipelines** in your GitLab project and choose **Run pipeline** on the branch.
2) Add `ALM_OPERATION=import` and, when the environment is not `Dev-<branch>`, `ALM_ENVIRONMENT=<environment>`, then run the pipeline.
3) Open the `import` job and wait until it succeeds.

## What Happens

IMPORT connects to the development target, runs the normal build process, then
deploys every solution as an unmanaged package. IMPORT always uses unmanaged packages,
regardless of each solution's `deployUnmanaged` setting. Package Deployer applies only
to DEPLOY: when `usePackageDeployer` is enabled, IMPORT skips Package Deployer package
generation and uses the script deployment path on its configured runner. Enabled
checker rules and
`preBuild`/`postBuild` hooks run, followed by the normal deployment lifecycle:
`preDeploy`, `preImport`, `preSolutionImport`, `postSolutionImport`, `postImport`,
`dataMigrations`, `postSolutionUpgrade`, `afterUpgrade`, `afterActivation`, `afterPublish`,
`beforeData`, `afterData`, `afterSharePoint` and `postDeploy`, plus configured
[`data`](versioning-configuration-data.md) deployment. Optional item and hook
`dependsOn` dependencies can move items or order hooks; see
[deployment order concepts](../setup/deployment-ordering.md#concepts).

Code Apps are built and published exactly as in BUILD and DEPLOY, so a configured app
needs a committed npm lock file and must already be in its solution. See
[Power Apps Code Apps](adding-dataverse-components.md#power-apps-code-apps) and the
[`codeApps` setting](../setup/solutions-and-solution-checker.md#solution-settings). Configured
[Power BI and Fabric workspaces](powerbi-fabric.md) also deploy during IMPORT using the
pinned Fabric CLI and the development target's configured workspace GUID.

> [!NOTE]
> **Advanced: import behavior.** Unmanaged imports use `NoUpgrade` mode and do not set
> overwrite-unmanaged-customizations. They still use same-version skipping, so IMPORT
> does not force unchanged-version packages to reimport. After imports and `dataMigrations`, IMPORT cleans components that are in the target solution but absent
> from the imported package: by default (`unmanagedCleanup = 'Remove'`) it removes only
> their membership in that solution; with `'Delete'` it also deletes unshared
> components when a live delete operation resolves safely. Components in another
> solution are only unlinked. The stale plan is printed before staging, outcomes are
> verified afterward, and the structured report is written to
> `unmanaged-cleanup-report.json` in the artifact. IMPORT is not an environment reset. Any existing pending
> solution upgrades need particular care.

Configure [guided setup](../setup/automated-setup.md) or the solution's **Advanced
settings** to choose `Remove` (default) or `Delete` for a solution.

Target settings come from the [Azure DevOps development variable group](../config/azdo-environment-variable-group.md),
[GitHub environment/prefixed configuration](../setup/github-variables.md) or environment-scoped
[GitLab project variables](../setup/gitlab-variables.md). Secrets
must be explicitly mapped into the pipeline or workflow environment (or stored as environment-scoped
masked variables on GitLab).

IMPORT does not create a BUILD Release, change source versions, commit changes, or update
the successful deployment pointer used for baseline validation. It does publish
customizations and perform normal process ownership/activation.

## Verify The Result

Check the target environment's solution versions and import history, verify connections
and environment values, and confirm workflows/flows are active under the intended user.
Test the affected app behavior before resuming development. A successful pipeline does
not substitute for functional testing or prove an environment has been fully reset.
