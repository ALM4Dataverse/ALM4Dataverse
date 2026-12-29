# GitLab CI Manual Setup

Use this guide to create the GitLab and Dataverse resources yourself. The
[guided setup](automated-setup.md) performs the same steps interactively. Both routes
generate `.gitlab-ci.yml` automatically from `alm-config.psd1` at the end; this guide
covers the resource creation only. For GitHub Actions, use
[GitHub Actions manual setup](github-manual-setup.md). For Azure DevOps, use
[Azure DevOps manual setup](azdo-manual-setup.md).

## Before You Start

- A GitLab project with CI/CD enabled and permission to configure variables,
  environments and protected environments. A self-hosted instance is supported by
  setting `ALM_GITLAB_URL` (or `GITLAB_URL`) to its base URL.
- A GitLab runner available to the project. The generated pipeline defaults to runner
  tag `windows`; set `runner.GitLab` in `alm-config.psd1` to match your runners. Jobs
  need PowerShell 7 on `PATH`. If the runner has no .NET 10 SDK, dependency installation
  downloads the pinned official `dotnet-install` script from GitHub, verifies its SHA-256
  checksum, installs the SDK into the runner user's `~/.alm4dataverse/tools/dotnet-10`
  folder and adds it to `PATH` and `DOTNET_ROOT`, so allow outbound access to GitHub on
  first use.
  Deployment, import, comparison and validation jobs with Azure identity variables also
  provision the configured infrastructure command-line tools, including Azure CLI, into
  the runner user's `~/.alm4dataverse/tools` cache from their download and package hosts.
- Development and deployment Dataverse environments, with permission to create and manage
  application users.
- An Entra app registration for each target, or permission to create one.
- An existing licensed user in each environment to own and activate flows and other
  processes.
- The application files from a consistent ALM4Dataverse release. See
  [copy the application files](#2-copy-the-application-files).

> [!CAUTION]
> Use separate application identities for production and non-production. The application
> user authenticates automation; the service-account user owns and activates processes.
> They are not interchangeable. Treat pipeline and hook changes as privileged code
> changes.

## 1. Prepare Application Identities

For each target, register an app in Entra ID and record its application/client ID and
tenant ID. Under **API permissions**, add **Dynamics CRM** > **Delegated permissions** >
`user_impersonation` and grant admin consent. The Dataverse application user grants
access to the environment; the `user_impersonation` permission is the scope the
deployment identity requests. In the Power Platform admin center, select the Dataverse
environment, add an **Application user** for that app, and assign the required role.

Choose one authentication method; WIF/OIDC is recommended because it avoids client
secrets:

- **WIF/OIDC:** in **Certificates & secrets** > **Federated credentials**, add an
  **Other issuer** credential to each environment's application with issuer equal to
  your GitLab instance URL (for example `https://gitlab.com`), audience
  `api://AzureADTokenExchange`, and subject
  `project_path:<group/project>:ref_type:branch:ref:<branch>` for each branch that runs
  jobs in that environment. GitLab ID tokens keep the branch in their subject even when
  a job attaches an environment; environment-scoped variables select the application.
  No client secret is needed.
- **Client secret:** create a secret and store its value in GitLab CI/CD variables, not
  source control. Track its expiry and rotation process.

The generated pipeline requests a GitLab `id_token` with audience
`api://AzureADTokenExchange` and exposes it as `ALM_OIDC_TOKEN`. The ALM4Dataverse scripts
materialize it into `AZURE_FEDERATED_TOKEN_FILE` for Azure CLI, Az PowerShell, PAC CLI,
Fabric CLI and PnP.PowerShell.

Official guidance: [app registrations](https://learn.microsoft.com/en-us/entra/identity-platform/quickstart-register-app),
[Dataverse application users](https://learn.microsoft.com/en-us/power-platform/admin/manage-application-users),
and [GitLab OIDC with Azure](https://docs.gitlab.com/ci/cloud_services/azure/).

## 2. Copy The Application Files

Copy these static starter files from a consistent ALM4Dataverse release into your
application repository:

| Source | Destination | Purpose |
| --- | --- | --- |
| [alm-config.psd1](../../copy-to-your-repo/alm-config.psd1) | Repository root | Your application configuration; edit and commit this file. |
| [AI-agent context](../../copy-to-your-repo/AGENTS.md) | `AGENTS.md` at the repository root | Instructions for AI coding agents. |
| [CLI launcher](../../copy-to-your-repo/alm4d.ps1) | `alm4d.ps1` at the repository root | Optional launcher for the `alm4d` command-line interface. |

`.gitlab-ci.yml` is **generated** from `alm-config.psd1` by APPLY-CONFIG, not copied or
edited by hand. Set the setup metadata in `alm-config.psd1` - `provider = 'GitLab'`, the
shared project path in `repository` (for example `group/project` or
`group/subgroup/project`), its version in `ref`, the application branches with their
environments under `branches`, and the GitLab options such as
`GitLabDeploymentPromotionMode` and `GitLabUseProtectedEnvironments` - commit it, and then
apply the configuration. See
[setup metadata and branch environments](../config/alm-config.md#setup-metadata-and-branch-environments)
and [setup script parameters](../config/setup-script-parameters.md).

Run the generated `apply-config` job from **Build > Pipelines > Run pipeline** with
`ALM_OPERATION` set to `apply-config`, or run `./setup-gitlab.ps1 -ApplyConfig` from a
workstation. APPLY-CONFIG writes `.gitlab-ci.yml` with one shared `export`, `build` or
`build-validation`, `import` and `test` job, plus shared deployment and comparison jobs,
matching the shared pipelines used for GitHub Actions and Azure DevOps. Interactive
`-ApplyConfig` reviews the generated changes and lets you choose a direct commit or a merge
request; the unattended `-Commit` path opens a merge request from a timestamped branch.
Each job attaches its GitLab environment so environment-scoped variables apply; GitLab ID
token subjects remain branch-scoped.

Do not copy the GitHub workflow or Azure DevOps pipeline files unless you also configure
those platforms. Keep `AGENTS.md` and ask an AI agent to read it before changing Dataverse
components or ALM configuration. See
[application repository layout](../concepts/application-repository.md).

Configure `solutions` using unique names in dependency order, then customize optional
assets, hooks, checker rules and validation in the
[ALM configuration](../config/alm-config.md). Do not add plaintext secrets to that file.

## 3. Configure Credentials

Follow the [GitLab variables checklist](gitlab-variables.md) for `Dev-main`, your
deployment targets, and optional BUILD validation environment. GitLab environment names
must follow fixed conventions: a branch's development environment is `Dev-<branch>` and
its BUILD validation environment is `Build-<branch>`. The generated jobs use GitLab
environment-scoped project variables: the `environment_scope` is the environment name,
and `*` is the repository-wide scope. Setup writes the convention names to
`alm-config.psd1`.

The generated pipeline passes repository and environment variables to the shared
`gitlab-run-job.ps1` script. Secrets are stored as masked GitLab variables where the value
meets GitLab masking rules; otherwise they are stored without masking and setup warns that
maintainers can read them. Setup does not mark environment variables as protected by
default because protected variables are unavailable on non-protected branches. See the
[GitLab variables reference](../config/gitlab-variables.md) for the complete list.

## Deployment Configuration

Setup generates one shared `deploy-<environment>` job for each unique environment in the
configured branches' `deploymentEnvironments`, in promotion order. Select the promotion
strategy with
`GitLabDeploymentPromotionMode` in `alm-config.psd1` before applying: `'manual'` or
`'environment-approval'`. Guided setup edits the same setting in its deployment strategy
step.

### Manual Promotion

Set `GitLabDeploymentPromotionMode = 'manual'`. Each deployment job is added to a web
pipeline as a manual job (`when: manual`) and runs automatically when a pipeline is
triggered with `ALM_OPERATION=deploy`, `ALM_ENVIRONMENT=<environment>` and
`ALM_BRANCH=<branch>`. Supply `ALM_BUILD_ID` to deploy a specific BUILD pipeline; leave
it blank to select the latest successful BUILD pipeline on the branch.

### Environment Approval

Set `GitLabDeploymentPromotionMode = 'environment-approval'` and
`GitLabUseProtectedEnvironments = $true`. Generated deployment jobs start without a
manual click when a matching branch web pipeline supplies `ALM_ENVIRONMENT`, and the job
pauses at protected-environment approval rules configured in **Settings > CI/CD >
Protected environments** until an authorized user approves it. Without protection rules,
the job runs without an approval gate. Both modes run automatically for an API-triggered
`ALM_OPERATION=deploy` pipeline; only protected-environment rules provide an independent
approval gate.

### Branches And Additional Stages

For another deployment branch, add an entry to the `branches` map in `alm-config.psd1`
with `developmentEnvironment = 'Dev-<branch>'` and its `deploymentEnvironments`, commit
it, then run APPLY-CONFIG. Add a UAT stage by adding `UAT` to the branch's
`deploymentEnvironments` in promotion order; the generated jobs update automatically.
Test manual and API-triggered runs. In manual promotion, a web pipeline exposes each
`deploy-<environment>` job as a manual job; in environment promotion, a web pipeline that
supplies `ALM_ENVIRONMENT` starts the matching job subject to protected-environment rules.
Set `ALM_BRANCH` when a pipeline's ref differs from the source branch to deploy or
compare.

## BUILD Validation And Pull Requests

Setup writes BUILD validation settings under `branches.<branch>.buildValidation`.
Set `environmentName = 'Build-<branch>'` for each branch that should run validation, and
optionally `baselineRelease`. The selected environment needs its URL, credentials,
process-owner UPN, connections and Dataverse values. New branches can leave BUILD
validation disabled.

> [!CAUTION]
> Use a dedicated non-production Dataverse environment for BUILD validation. It is updated
> in place, not reset. Branches may use separate environments or deliberately share one;
> serialize builds that could update the same environment.

## Guided Setup Limits

GitLab guided setup edits branches, environments, solutions, runners, deployment
strategy, build/export tuning, static analysis, warning suppressions, UI tests, deployment
assurance, environment value sources, configuration settings, deployment order, Dataverse
requirement, data, assets/hooks and Classic Power Pages sites. It does not expose editors
for component mappings, SharePoint PnP, Fabric workspaces, managed identities, Dynamics 365
apps, Solution Checker, build-validation baseline releases, CMR apps or app users/roles.
Edit those settings in `alm-config.psd1` and run APPLY-CONFIG. Apply preserves committed
settings that the editor does not own, including `solutionCheck.enabled` and
`branches.<branch>.buildValidation.baselineRelease`.

## Next Steps

- [GitLab variables checklist](gitlab-variables.md)
- [GitLab variables reference](../config/gitlab-variables.md)
- [Pipeline, action and script reference](../config/pipelines.md)
- [Deploying releases](../usage/deploying.md)
