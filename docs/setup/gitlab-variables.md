# GitLab Variables Checklist

Use this checklist when adding an environment to a GitLab CI application repository.
The complete reference is in [GitLab variables and secrets](../config/gitlab-variables.md).

## For Each Environment

Create a GitLab environment with the same name as the environment in `alm-config.psd1`
(for example `Dev-main`, `TEST`, `PROD` or `Build-main`). Development environments must
follow `Dev-<branch>` and BUILD validation environments must follow `Build-<branch>`;
deployment environment names are unrestricted. Add these project variables with
`environment_scope` set to that environment name:

| Variable | Secret? | Purpose |
| --- | --- | --- |
| `DATAVERSE_URL` | No | Target Dataverse environment URL. |
| `AZURE_CLIENT_ID` | No | Entra application (client) ID for the deployment identity. |
| `AZURE_TENANT_ID` | No | Entra tenant ID. |
| `DATAVERSESERVICEACCOUNTUPN` | No | Licensed user that owns and activates processes. |
| `DATAVERSESERVICEACCOUNTBUSINESSUNIT` | No | Optional business unit name for the service account. |
| `AZURE_CLIENT_SECRET` | Yes | Only when using client-secret authentication instead of WIF. |
| `DataverseConnRef_<schema_name>` | No | Connection ID for each connection reference. |
| `DataverseEnvVar_<schema_name>` | No | Value for each non-sensitive environment variable. |
| `ALM_TEST_<slot>_USERNAME` and related values | Mixed | Playwright UI test account values when UI tests are enabled. |

For workload identity federation, add an Entra federated credential to each
environment's application with issuer equal to your GitLab instance URL (for example
`https://gitlab.com`), audience `api://AzureADTokenExchange`, and subject
`project_path:<group/project>:ref_type:branch:ref:<branch>` for each branch that runs
jobs in that environment. GitLab ID tokens keep the branch in their subject even when a
job attaches an environment; the environment-scoped `AZURE_CLIENT_ID` and
`AZURE_TENANT_ID` variables select the application. The generated pipeline requests an
`id_token` for audience `api://AzureADTokenExchange` and exposes it as
`ALM_OIDC_TOKEN`.

## Repository-Wide Values

Use `environment_scope = *` for values shared by every environment, such as
`GITLAB_PUSH_TOKEN` when the built-in job token cannot push exported commits or
deployment pointer tags, `GITLAB_SHARED_TOKEN` for a private shared ALM4Dataverse project,
or `GITLAB_TOKEN` for clone, API, push and tag calls together. Prefer environment-scoped
values when an environment needs a different value.

## Pipeline Dispatch Variables

The generated `.gitlab-ci.yml` reads these pipeline variables when you run a pipeline
manually or through the GitLab API:

| Variable | Purpose |
| --- | --- |
| `ALM_OPERATION` | `export`, `build`, `deploy`, `import`, `compare`, `test` or `apply-config`. |
| `ALM_ENVIRONMENT` | Target environment for `deploy` or `compare`. |
| `ALM_BRANCH` | Source branch for `deploy` or `compare`; overrides the pipeline ref when set. |
| `ALM_BUILD_ID` | Optional BUILD pipeline ID for `deploy` or `compare`. |
| `ALM_COMMIT_MESSAGE` | Commit message for `export`. |

## Runner Tags

The generated pipeline uses runner tag `windows` by default. Set `runner.GitLab` in
`alm-config.psd1` or use **Setup options > Job runners** in guided setup to match your
GitLab runners, for example:

```powershell
runner = @{
    GitLab = @{
        default = @{
            tags = @('windows')
            image = 'mcr.microsoft.com/powershell:latest'
        }
    }
}
```

See [job runners](advanced-settings.md#job-runners).
