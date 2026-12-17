# Apply a Committed Configuration

Use this guide to regenerate workflows or pipelines from `alm-config.psd1` without
running the guided editors or provisioning resources. Review the configuration and
merge it into the application's default branch first. All three routes read only
committed changes, not uncommitted edits, and each also packages any configured data
folders.

On GitHub, prefer the workstation route when you can run PowerShell: it publishes with
your own credentials and avoids the workflow replacement step described under
[Run on GitHub Actions](#run-on-github-actions).

## Run From A Workstation

From a clone of your application repository, preview the changes without publishing:

```powershell
.\alm4d.ps1 setup --apply-config --preview
```

When you're ready to publish, run:

```powershell
.\alm4d.ps1 setup --apply-config
```

Sign in and choose how to publish. A direct commit takes effect when setup pushes it
to the target branch. A pull request takes effect after you review and merge it. On
GitHub, if the PR contains `replace-github-workflows/`, follow the replacement steps
below before merging.

If `alm4d.ps1` is missing from your clone, copy it from the same ALM4Dataverse release
into the repository root, or use the matching
[reviewed provider setup script](automated-setup.md#run-setup) with `-ApplyConfig`
(`setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig`), adding `-PreviewOnly`
for preview.

## Run On GitHub Actions

1. In your application repository, open **Actions > APPLY-CONFIG > Run workflow**.
   Enable **preview** to see diffs in the run log without publishing. Run it again
   with preview off to publish.
2. If there are changes, open the pull request into the default branch.
3. The built-in Actions token cannot write to `.github/workflows/`. If the pull request
   contains a `replace-github-workflows/` folder instead of updated workflow files,
   check out the pull request branch and complete these replacement steps:
   1. Compare the files in `replace-github-workflows/` with `.github/workflows/`, and
      check whether anyone changed workflows since the run.
   2. Replace the contents of `.github/workflows/` with the files from
      `replace-github-workflows/`, then delete the `replace-github-workflows/` folder so
      no copy remains at the repository root.
   3. Commit and push to the pull request branch using an account allowed to update
      workflow files. If you cannot push to that branch, ask a maintainer who can.
4. Review the actual workflow diff in the pull request and merge it. If the pull request
   was already merged with the replacement folder still present, make the same
   replacement in a follow-up pull request targeting the default branch. BUILD fails on
   a branch that still contains the replacement folder.

If the workflow pushes a branch but cannot open the pull request, open it manually
from the branch named in the run log. See [GitHub apply permissions and recovery](../config/github-secrets.md#apply-configuration).

## Run On Azure DevOps

1. In your application project, open **Pipelines**, select **APPLY-CONFIG**, and
   choose **Run pipeline**. Select **Preview changes without committing** to see
   diffs in the run log. Run it again with preview off to publish.
2. If there are changes, review and complete the pull request into the default branch.
   The generated pipelines take effect when the PR merges; there is no folder
   replacement step.

Guided setup grants the project's Build Service identity the required repository
permissions; `-ApplyConfig` does not. If the pipeline pushes a branch but cannot open
a pull request, open it manually from that branch. The run publishes the generated
files as the `apply-config-files` artifact.

See [setup metadata and branch environments](../config/alm-config.md#setup-metadata-and-branch-environments).
