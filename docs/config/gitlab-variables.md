# GitLab Variables & Secrets Reference

This is the reference for credentials and target-specific values used by the GitLab CI
integration. Follow the [configuration checklist](../setup/gitlab-variables.md) when
adding an environment, and the [setup guide](../setup/automated-setup.md) for initial
setup.

GitLab stores project variables with an `environment_scope`. Setup uses the environment
name from `alm-config.psd1` as the scope, so `TEST` variables apply only to jobs that use
the `TEST` GitLab environment. Use `*` for repository-wide values.

> [!IMPORTANT]
> GitLab masks a variable only when its value meets GitLab masking rules. Setup marks a
> secret as masked when possible; otherwise it stores the value without masking and
> warns that maintainers can read it. Setup does not mark environment variables as
> protected by default because protected GitLab variables are unavailable on
> non-protected branches. Never put secrets in `alm-config.psd1`.

## Setup behavior (`setup-gitlab.ps1`)

`setup-gitlab.ps1` creates or updates GitLab environments and environment-scoped project
variables for each configured environment. It uses an existing Entra application for each
environment, adds a GitLab federated identity credential when an Azure CLI session can
see the application, and stores a client secret when you choose client-secret
authentication. It does not create Entra applications, Dataverse application users or
Dataverse roles; create those first as described in
[GitLab CI manual setup](../setup/gitlab-manual-setup.md#1-prepare-application-identities).
It writes `provider = 'GitLab'`, the shared project path, the shared ref, branches,
runner settings and GitLab deployment options to `alm-config.psd1`, then generates
`.gitlab-ci.yml`.

Change deployment behavior with the guided **Setup options** form, or by setting
`GitLabDeploymentPromotionMode` and `GitLabUseProtectedEnvironments` in `alm-config.psd1`,
committing them, and re-running setup or APPLY-CONFIG.

## Authentication

### Workload identity federation (recommended)

The generated `.gitlab-ci.yml` defines an `id_tokens` entry for `ALM_OIDC_TOKEN` with
audience `api://AzureADTokenExchange`. Runtime jobs attach the convention development
environment `Dev-<branch>`, the convention BUILD validation environment `Build-<branch>`,
or the configured deployment environment (for example `TEST`). Attaching the environment
exposes its environment-scoped project variables to the job. GitLab ID tokens include the
environment as a claim, but their subject claim stays branch-scoped, so every job on a
branch uses the same subject: `project_path:<group/project>:ref_type:branch:ref:<branch>`.
The shared scripts materialize the token into `AZURE_FEDERATED_TOKEN_FILE` for Azure CLI,
Az PowerShell, PAC CLI, Fabric CLI and PnP.PowerShell.

Add an Entra federated credential to each environment's application with:

- Issuer: your GitLab instance URL, for example `https://gitlab.com`.
- Audience: `api://AzureADTokenExchange`.
- Subject: `project_path:<group/project>:ref_type:branch:ref:<branch>` for each branch
  that runs jobs in that environment.

Set `AZURE_CLIENT_ID` and `AZURE_TENANT_ID` as environment-scoped GitLab variables. Do not
set `AZURE_CLIENT_SECRET`.

### Client secret

Set `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_CLIENT_SECRET` as environment-scoped
GitLab variables. Mark `AZURE_CLIENT_SECRET` as masked. Mark it as protected as well only
when every branch that needs this environment is a protected branch.

## Environment variables

| Variable | Scope | Secret | Purpose |
| --- | --- | --- | --- |
| `DATAVERSE_URL` | Environment | No | Target Dataverse environment URL. |
| `AZURE_CLIENT_ID` | Environment | No | Entra application (client) ID. |
| `AZURE_TENANT_ID` | Environment | No | Entra tenant ID. |
| `AZURE_CLIENT_SECRET` | Environment | Yes | Client secret when not using WIF. |
| `DATAVERSESERVICEACCOUNTUPN` | Environment | No | Licensed user that owns and activates processes. |
| `DATAVERSESERVICEACCOUNTBUSINESSUNIT` | Environment | No | Optional service-account business unit. |
| `POWER_PLATFORM_ENVIRONMENT_ID` | Environment | No | Power Platform environment ID for Dataverse-independent repositories. |
| `DATAVERSE_CONNECTION_REFS` | Environment | No | JSON object of connection-reference IDs. |
| `DataverseConnRef_<schema_name>` | Environment | No | Connection ID for one connection reference. |
| `DataverseEnvVar_<schema_name>` | Environment | No | Value for one Dataverse environment variable. |
| `GITLAB_PUSH_TOKEN` | Repository | Yes | Optional token used to push exported commits, tags and deployment pointers when the job token cannot. A repository-wide `GITLAB_TOKEN` also works for job API, clone and push calls. |
| `GITLAB_SHARED_TOKEN` | Repository | Yes | Optional token used to clone a private shared ALM4Dataverse project. Without it, `GITLAB_TOKEN`, `GL_TOKEN`, `GITLAB_PAT` or a CI job token allowed to clone the shared project is used. |
| `GITLAB_TOKEN` | Repository | Yes | Optional personal or OAuth token used for shared project clone, job API calls, exported commits and deployment tags. Administer it as a masked project variable and rotate it; prefer a short-lived token where your GitLab plan supports it. |
| `ALM_TEST_<slot>_USERNAME` | Environment | No | Playwright account username. |
| `ALM_TEST_<slot>_PASSWORD` | Environment | Yes | Playwright account password. |
| `ALM_TEST_<slot>_TOTP` | Environment | Yes | Playwright TOTP secret. |
| `ALM_TEST_<slot>_CERTIFICATE` | Environment | Yes | Playwright certificate value. |
| `ALM_TEST_<slot>_CERTIFICATE_PASSWORD` | Environment | Yes | Playwright certificate password. |

## Pipeline dispatch variables

The generated `.gitlab-ci.yml` reads these variables when you run a pipeline manually or
through the GitLab API:

| Variable | Purpose |
| --- | --- |
| `ALM_OPERATION` | `export`, `build`, `deploy`, `import`, `compare`, `test` or `apply-config`. |
| `ALM_ENVIRONMENT` | Target environment for `deploy` or `compare`. |
| `ALM_BRANCH` | Source branch for `deploy` or `compare`; overrides the pipeline ref when set. |
| `ALM_BUILD_ID` | Optional BUILD pipeline ID for `deploy` or `compare`. |
| `ALM_COMMIT_MESSAGE` | Commit message for `export`. |

## Deployment pointers

After a successful deployment, the `deploy` job creates or updates an annotated Git tag
named `deployed/<environment>` on the deployed source commit. GitLab tag names cannot
contain spaces or several punctuation characters, so runs of characters outside letters,
digits, `.`, `_` and `-` become one hyphen (for example `Test Env` becomes
`deployed/Test-Env`). The tag message records the build version, branch, source commit,
BUILD pipeline ID and release tag. Environment Analysis reads this tag to find the last
deployed build.

## Related Pages

- [GitLab variables checklist](../setup/gitlab-variables.md)
- [GitLab manual setup](../setup/gitlab-manual-setup.md)
- [Pipeline, action and script reference](pipelines.md)
- [ALM configuration](alm-config.md)
