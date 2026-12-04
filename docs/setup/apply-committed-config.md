# Apply a Committed Configuration

Use `-ApplyConfig` when `alm-config.psd1` has been reviewed and committed on the default
branch and you want to regenerate workflows or pipelines without the guided editors.
This mode selects existing resources and reads the committed configuration; it does not
create provider resources or offer the settings editors. It packages configured data folders. Add
`-PreviewOnly` to inspect changes without publishing.

<details>
<summary>GitHub Actions</summary>

```powershell
.\setup-github.ps1 -ApplyConfig
```

The **APPLY-CONFIG** workflow opens a pull request. Because GitHub's built-in Actions
token cannot update workflow files, changed workflows are placed in
`replace-github-workflows/`: merge the pull request, replace `.github/workflows` with
that folder, and commit. BUILD fails until this is done. Setup enables the repository
setting that allows Actions to create pull requests. A workstation run with
`-ApplyConfig -Commit` uses your sign-in and opens a pull request. See
[apply configuration](../config/github-secrets.md#apply-configuration).

</details>

<details>
<summary>Azure DevOps</summary>

```powershell
.\setup-azdo.ps1 -ApplyConfig
```

The pipeline pushes an `apply-config` branch and opens a pull request as the project's
Build Service identity. Guided setup grants the required repository permissions;
`-ApplyConfig` does not. If pull-request creation fails, the pipeline fails after pushing
the branch and publishes the generated files as the `apply-config-files` artifact.

</details>

See [setup metadata and branch environments](../config/alm-config.md#setup-metadata-and-branch-environments).
