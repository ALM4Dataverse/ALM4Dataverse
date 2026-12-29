# Exporting Changes

```mermaid
flowchart LR
    A[Development Environment<br/>Dev-&lt;branchname&gt;] --> B[EXPORT Pipeline]
    B --> C[Repository Branch<br/>&lt;branchname&gt;]
    
    style A fill:#f3e5f5
    style C fill:#e1f5fe
    style B fill:#fff3e0
```

The `EXPORT` workflow or pipeline copies your configured solutions and any selected data
from the development environment into your repository.

EXPORT replaces the solution files on the branch. If someone else is editing those files in Git,
agree [which copy is authoritative](../concepts/source-control.md) first.

## Before You Export

- Save and publish the intended maker changes, and confirm the configured solutions contain all required components.
- Check the selected branch and its development Dataverse URL. EXPORT writes to that branch directly; it does not open a pull request.
- Coordinate with other makers using the same development environment. All configured solution changes are exported, not just yours.
- If [Playwright UI tests](adding-ui-tests.md) are enabled for this environment, they run after the `preExport` hook and before solutions are captured. A failure stops the export when `failOperation` is `$true`.

> [!IMPORTANT]
> Ensure the automation identity can export solutions, update solution versions,
> and push to the branch. Branch protection may require an integration branch
> instead of exporting directly to `main`.
>
> Review data hooks before running them: exported records become repository
> contents and must not contain secrets or inappropriate personal data.

> [!TIP]
> Export frequently; there is no need to wait until you are ready to deploy. Each export
> captures your work in source control and creates a useful history.

Exporting takes all changes to the configured solutions (and other assets) from the
associated environment. There is no method to select individual changes, so coordinate
with other makers sharing that environment.

> [!NOTE]
> **Advanced: branch-specific development targets.**
>
> ALM4Dataverse uses a convention-based approach to associate each branch with a development environment:
>
> - **Azure DevOps**: looks for a service connection named `Dev-<Build.SourceBranchName>` (e.g. `Dev-main`). A branch such as `feature/customer-import` uses its last path component: `Dev-customer-import`.
> - **GitHub Actions**: uses the GitHub environment named `Dev-<branchname>` (e.g. `Dev-main`).
> - **GitLab CI**: uses the GitLab environment named `Dev-<branchname>` (e.g. `Dev-main`).
>
> GitHub Actions and GitLab CI use the full branch name, so that same feature branch
> defaults to `Dev-feature/customer-import`. On GitHub, an explicit action
> `environment-name` can override credential resolution; update the job environment and
> OIDC credential consistently. GitLab requires the `Dev-<branch>` convention.
> See [branching strategies](branching-strategies.md).

## Run EXPORT

**Azure DevOps:**

1) Navigate to the **Pipelines** area of your AzDO project.
2) Select the **All** tab and navigate to the folder with the same name as your repo.
3) Select the `EXPORT` pipeline and click **Run pipeline**.
4) If you're using multiple branches, select the correct branch. Otherwise it defaults to `main`.
5) Enter the commit message.
   This is the message that will be logged in source control history. If you include ticket numbers in `#1234 #2345` format, the changes will also be shown against those tickets in the 'Development' section.
6) Click **Run**. The view will switch automatically to show progress. Wait until it is shown as successful.

**GitHub Actions:**

1) Navigate to the **Actions** tab of your repository.
2) Select the **EXPORT** workflow and click **Run workflow**.
3) If you're using multiple branches, select the correct branch. Otherwise it defaults to `main`.
4) Enter the commit message and click **Run workflow**.
5) Select the running workflow run to follow its progress. Wait until it is shown as successful (green checkmark).

**GitLab CI:**

1) In your GitLab project, open **Build > Pipelines** and choose **Run pipeline** on the branch.
2) Add `ALM_OPERATION=export` and, optionally, `ALM_COMMIT_MESSAGE=<message>` as pipeline variables and run the pipeline.
3) Open the `export` job and wait until it succeeds. GitLab runners select the job by its `runner.GitLab` tags or image; configure them in guided setup or `alm-config.psd1`.
4) Review the exported commit in the project's **Code** page.

## What Happens

1. Dependencies are installed and the application identity connects to the development environment.
2. `preExport` hooks run.
3. Each configured solution is exported to `solutions/<unique-name>`, including unpacked canvas-app content. Existing source is replaced by the export.
4. Solution changes are compared with the prior source; changed solutions reserve a unique version tag, then have their versions updated in both source and Dataverse.
5. Configured [`data`](versioning-configuration-data.md) entries are exported, then `postExport` hooks run.
6. All working-tree changes are committed with the supplied message and pushed. Azure DevOps uses the requesting user's name/email; GitHub uses the triggering actor and a GitHub noreply address; GitLab uses the `ALM4Dataverse export` committer identity.

No detected changes means no new commit. Data-only changes, from `data` entries or hooks, can create a commit without incrementing any solution version.

Fabric workspace item folders are not exported by EXPORT. Commit them using Fabric Git
integration or an explicit export step; EXPORT validates the `fabric` configuration and
commits any changes produced by hooks or other configured sources.

> [!NOTE]
> **Advanced: triggering BUILD.** On Azure DevOps the push triggers BUILD. On GitLab the
> push to a configured branch triggers the generated `build` or `build-validation` job.
> On GitHub, EXPORT explicitly sends a repository-dispatch event after pushing, because a
> push made with `GITHUB_TOKEN` does not normally trigger another push workflow. BUILD
> checks out the exact exported commit; the GitHub BUILD workflow must exist on the
> default branch. On GitLab, the pipeline pushes through `GITLAB_PUSH_TOKEN` or
> `GITLAB_TOKEN` and excludes the shared runtime clone `alm` from the commit.

### Version Increments

EXPORT works out whether your change adds to the solution or takes something away, and
that decides how it deploys:

- **You only added or changed components.** Revision goes up. DEPLOY applies an update.
- **You removed something, such as a column.** Minor goes up. DEPLOY stages an upgrade,
  which removes the component and any data in it from the target.

You don't choose between update and upgrade at deployment time. Check the version change in
the EXPORT commit: an unexpected Minor increase means something has gone from the solution.
Taking a component out of the solution counts, even if you keep it in development. See
[install, update or upgrade](../concepts/solutions.md#install-update-or-upgrade).

> [!NOTE]
> **Advanced: version calculation and reservations.** The branch's configured
> `buildVersion` MAJOR.MINOR sets the solution's `Major.Build` base. The solution
> version format is `Major.Minor.Build.Revision`; `Minor` remains the
> non-additive upgrade counter used by DEPLOY. If an exported solution's
> `Major.Build` differs from the branch base, EXPORT resets its minor and
> revision counters before applying the current change's increment.
>
> | Detected solution change | Version effect | Example |
> | --- | --- | --- |
> | Additive change (or first export) with matching `Major.Build` | Increment revision | With base `2.3`, `2.4.3.7` becomes `2.4.3.8` |
> | Non-additive change with matching `Major.Build` | Increment minor and reset revision | With base `2.3`, `2.4.3.7` becomes `2.5.3.0` |
> | Additive change with mismatched `Major.Build` | Reset minor/revision, then increment revision | With base `2.3`, `1.9.8.9` becomes `2.0.3.1` |
> | Non-additive change with mismatched `Major.Build` | Reset minor/revision, then increment minor | With base `2.3`, `1.9.8.9` becomes `2.1.3.0` |
> | No source changes | No increment | Version remains unchanged |
>
> Changing only the MINOR part of `buildVersion` can make the solution version go *down*. With
> a new base of `2.4`, `2.4.3.7` becomes `2.0.4.1`. Microsoft requires an update to have a higher
> version than the one installed, so raise MAJOR instead if the solution's own Minor is above 0.
>
> Changed solutions reserve their four-part version using a lightweight Git
> tag named `alm4dv/solution-version/<solution-unique-name>/<version>` (for
> example, `alm4dv/solution-version/Example/2.4.3.8`). The reservation tag is
> pushed to `origin` before the version is written to the exported solution.
> If another branch already reserved that version, EXPORT applies the same
> change-type increment again and retries. The push is the atomic claim, so
> simultaneous exports cannot both reserve the same version.
>
> Reservation tags are not release tags and do not trigger BUILD workflows.
> They are not removed when a later export step fails; this leaves a gap rather
> than allowing another branch to reuse the version. Do not delete or
> force-update these tags. GitHub EXPORT needs `contents: write`; the Azure
> DevOps build identity needs permission to create repository tags; GitLab needs a token
> that can push tags (CI job tokens often need `GITLAB_PUSH_TOKEN` or `GITLAB_TOKEN`).
>
> When EXPORT runs on a non-default branch without a matching
> `buildVersion.branches` entry, it warns that `buildVersion.default` is being
> used. Configure an explicit branch base when that branch needs a different
> MAJOR.MINOR.
>
> Component comparison determines the change type, but does not guarantee that
> a business change is backward-compatible. The CI build/release identity is
> separate from each solution's version.

## Verify And Continue

Review the resulting commit for unintended solution/data changes, then check [BUILD](building-releases.md).

> [!WARNING]
> If the push fails because the branch advanced, do not force-push over others' changes.
> Coordinate the export/source changes, synchronize the development environment as
> appropriate, and rerun. EXPORT may already have updated Dataverse versions before a
> later Git failure. See [importing changes](importing-changes.md) for safe synchronization.

## Export Processing

Managed and unmanaged packages are exported in parallel by default, with up to
two package exports at once. Unpacking, change detection, and version updates
still run in the configured solution order. Pre-export and post-export hooks
keep their existing order and context.

To change this, open **Advanced > Export concurrency** in guided setup, or run
`./alm4d.ps1 tuning set --export-parallel off` for sequential exports. `--export-max-parallel`
(`export.maxParallel`) controls simultaneous package exports. `export.maxConcurrentOperations` limits
package exports and environment version updates together; set it in guided setup, because the CLI has no
option for it. Both limits accept integers from `1` to `8`. Custom hooks are
outside these limits. See [Export Processing settings](../setup/build-export-tuning.md#export-concurrency).

Waiting for an export worker, an export hook worker or a shared operation slot is bounded
by the import timeout (`importTimeoutSeconds`, default three hours). If a worker hangs, EXPORT fails with the
active solution and phase instead of waiting for the pipeline job timeout. Increase
it under **Advanced > Import timeout**, or with `./alm4d.ps1 tuning set --import-timeout`, only when legitimate exports or hooks take longer, and check the
environment before retrying because a timed-out package may still be completing in
Dataverse.

## Export Logs

Live messages identify the solution and phase, for example
`[MySolution][Export:Managed]`. Detailed package output is grouped by solution
and phase. Failures include the actual error in the standard log.

The final summary reports each solution's completed packages and elapsed export
time, including on failure. Export duration is elapsed time, not the sum of
concurrent package durations. Sequential mode does not collect per-package timings;
the summary reports only the overall export duration.

Detailed logs, `summary.json`, and parallel package `timings.json` are retained
under `export-logs` in the artifact staging directory. Azure DevOps publishes
the `export-logs` artifact, GitHub Actions uploads it even if export fails, and GitLab
publishes it as job artifacts. Local runs retain the same files.

For local script options and return values, see
[Direct PowerShell Usage](../config/direct-powershell.md).

## Viewing Exported Changes

**Azure DevOps:**

1) Navigate to **Repos** in Azure DevOps and select the correct repo and branch.
2) Switch to the **History** view.
3) Each commit is displayed with its message. Click a commit to see the full set of changes.

**GitHub:**

1) Navigate to your repository and select the correct branch.
2) Click **Commits** (shown above the file list).
3) Each commit is listed with its message. Click a commit to see the full diff.

**GitLab:**

1) Open your project and choose **Code > Commits** for the branch.
2) Select a commit to see its full diff.
