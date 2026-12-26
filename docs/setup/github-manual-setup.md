# GitHub Actions Manual Setup

Use this guide to create the GitHub and Dataverse resources yourself. The
[automated setup](automated-setup.md) performs the same steps interactively. Both routes
generate the workflows automatically from `alm-config.psd1` at the end; this guide
covers the resource creation only. For Azure DevOps, use
[Azure DevOps manual setup](azdo-manual-setup.md).

## Before You Start

- A GitHub repository with Actions enabled and permission to configure its workflows,
  variables, secrets and environments. Use a public repository, or a private one on a plan
  with environments; see [plan limitations](#github-licence-limitations).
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
> They are not interchangeable. Treat workflow and hook changes as privileged code
> changes.

## 1. Prepare Application Identities

For each target, register an app in Entra ID and record its application/client ID and
tenant ID. Under **API permissions**, add **Dynamics CRM** > **Delegated permissions** >
`user_impersonation` and grant admin consent. The Dataverse application user grants
access to the environment; the `user_impersonation` permission is the scope the
deployment identity requests. In the Power Platform admin center, select the Dataverse
environment, add an **Application user** for that app, and assign the required role.
Guided setup validates the app registration, its Dataverse permission, enterprise
application and configured client secret or federated credential when you enter an
existing application ID.

Choose one authentication method; WIF/OIDC is recommended because it avoids client
secrets:

- **WIF/OIDC:** in **Certificates & secrets** > **Federated credentials**, add a
  GitHub Actions credential with issuer `https://token.actions.githubusercontent.com`,
  audience `api://AzureADTokenExchange`, and the exact job subject for this repository
  and environment. The subject uses either the legacy name-based format or the immutable
  owner/repository-ID format, depending on the repository's current OIDC setting; do not
  substitute a subject from another repository or a generic example. Add one credential
  for each environment. No client secret is needed.
- **Client secret:** create a secret and store its value in GitHub Secrets, not source
  control. Track its expiry and rotation process.

The [credential reference](../config/github-secrets.md#entra-id-federated-credential-setup)
shows both legacy and immutable subject formats. For environment-based jobs, create a
credential for each relevant GitHub environment, including BUILD validation when enabled.

> [!NOTE]
> **Advanced: immutable OIDC subjects.** Setup can offer to enable these on existing
> repositories. Review other applications trusting the old subjects before changing this
> repository-wide setting.

Official guidance: [app registrations](https://learn.microsoft.com/en-us/entra/identity-platform/quickstart-register-app),
[Dataverse application users](https://learn.microsoft.com/en-us/power-platform/admin/manage-application-users),
and [GitHub OIDC with Azure](https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-azure).

## 2. Copy The Application Files

Copy these static starter files from a consistent ALM4Dataverse release into your
application repository:

| Source | Destination | Purpose |
| --- | --- | --- |
| [alm-config.psd1](../../copy-to-your-repo/alm-config.psd1) | Repository root | Your application configuration; edit and commit this file. |
| [AI-agent context](../../copy-to-your-repo/AGENTS.md) | `AGENTS.md` at the repository root | Instructions for AI coding agents. |
| [APPLY-CONFIG workflow](../../copy-to-your-repo/.github/workflows/APPLY-CONFIG.yml) | `.github/workflows/APPLY-CONFIG.yml` | Static workflow that regenerates the other workflow files from committed configuration. |
| [CLEANUP-RELEASES workflow](../../copy-to-your-repo/.github/workflows/CLEANUP-RELEASES.yml) | `.github/workflows/CLEANUP-RELEASES.yml` | Static workflow that removes old GitHub Releases according to retention settings. |
| [CLI launcher](../../copy-to-your-repo/alm4d.ps1) | `alm4d.ps1` at the repository root | Optional launcher for the `alm4d` command-line interface. |

The other workflow files are **generated** from `alm-config.psd1` by APPLY-CONFIG, not
copied or edited by hand: applying the configuration writes BUILD, EXPORT, IMPORT,
COMPARE and DEPLOY-<branch> into `.github/workflows/`. Set the setup metadata in
`alm-config.psd1` — `provider = 'GitHub'`, the shared repository name in `repository`, its
version in `ref`, the application branches with their environments under `branches`, and
the GitHub options such as `GitHubDeploymentPromotionMode` — commit it, and then apply the
configuration:

Before the first hosted run, enable **Allow GitHub Actions to create and approve pull requests**
under **Settings > Actions > General > Workflow permissions**. Guided setup does this for
you, but manual setup does not. Then [run APPLY-CONFIG on GitHub Actions](apply-committed-config.md#run-on-github-actions)
and install any replacement workflows on the pull request branch before merging.
Alternatively, [apply the configuration from a workstation](apply-committed-config.md#run-from-a-workstation).
APPLY-CONFIG writes all generated workflow files, including the DEPLOY workflow for each
configured deployment branch.

See
[setup metadata and branch environments](../config/alm-config.md#setup-metadata-and-branch-environments)
and [setup script parameters](../config/setup-script-parameters.md).

Do not copy the Azure DevOps `pipelines` files unless you also configure that platform.
Keep `AGENTS.md` and ask an AI agent to read it before changing Dataverse components or
ALM configuration. See [application repository layout](../concepts/application-repository.md).

Configure `solutions` using unique names in dependency order, then customize optional
assets, hooks, checker rules and validation in the
[ALM configuration](../config/alm-config.md). Do not add plaintext secrets to that file.

## 3. Configure Credentials

Follow the [environment checklist](github-variables.md) for `Dev-main`, your deployment
targets, and optional BUILD validation environment. The generated workflow's
`environment` selects GitHub environment settings; `environment-name` tells the action
which configuration prefix to resolve. Keep the names in `alm-config.psd1` consistent with
the checklist names.

Each generated workflow passes repository and environment variables to its actions
automatically. GitHub Actions does not give workflows secrets automatically: for every
secret an action needs, the workflow's `secrets-json` input must explicitly map the
stored secret name to the runtime name, for example `toJSON(secrets.NAME)`. When setup or
APPLY-CONFIG regenerates a workflow, it preserves your existing `secrets-json` mappings
while regenerating the rest of the file, so keep custom secret mappings there instead of
editing other workflow steps. For prefixed repository secrets, map the stored prefixed
name to the unprefixed runtime name in each deployment stage. Do not duplicate a setting
in multiple forms and rely on ambiguous precedence. See the
[explicit secret mapping](../config/github-secrets.md#per-solution-environment-variable-values)
for examples and name rules.

The complete settings are maintained in one
[credential reference](../config/github-secrets.md):

| Requirement | Reference |
| --- | --- |
| Environment values with WIF | [WIF settings and subjects](../config/github-secrets.md#approach-1-workload-identity-federation-oidc) |
| Environment values with a client secret | [Client-secret settings](../config/github-secrets.md#approach-2-github-environments-with-client-secret) |
| Repository values | [Repository variables and secrets](../config/github-secrets.md#approach-3-repository-variables-and-secrets) |
| Connection references and Dataverse variables | [Per-solution settings](../config/github-secrets.md#per-solution-connection-references) |
| Custom secrets and process-owner keys | [Explicit mapping](../config/github-secrets.md#per-solution-environment-variable-values) |

## Deployment Configuration

Setup generates DEPLOY-<branch> with one job per entry in the branch's
`deploymentEnvironments`, in promotion order. Select the promotion strategy with
`./alm4d.ps1 deployment set --promotion environment-approval` or `--promotion manual-gate-tag` before
applying. That sets `GitHubDeploymentPromotionMode` in `alm-config.psd1`. Guided setup offers the same choice
in **Configure GitHub deployment strategy**. See the [deploy action reference](../config/pipelines.md#deploy).

### Environment Approval Mode

Choose `environment-approval`. A successful BUILD
automatically starts the first deployment stage, and later stages run after their
predecessor stages succeed.

> [!IMPORTANT]
> Configure required reviewers on each GitHub environment where your plan supports them.
> Without protection rules, `environment-approval` can deploy through every stage
> automatically.

For a manual run, leave `target-environment` empty to start at the first stage, or set it
to a named stage. The `build-run-name` selector can be an exact Release tag, BUILD name, or
numeric BUILD run ID; blank means the latest successful BUILD from the selected branch. For
promotion, use an explicit identity so a newer build is not selected by accident.

### Manual Gate-Tag Promotion

`manual-gate-tag` is the alternative when required reviewers are unavailable, such as
private Pro/Team repositories. It does not make private GitHub Free repositories work: the
supplied jobs still need GitHub environments, which private Free repositories lack. See
[plan limitations](#github-licence-limitations).

Choose `manual-gate-tag`, commit the configuration, and
then [apply the configuration on GitHub Actions](apply-committed-config.md#run-on-github-actions)
or [from a workstation](apply-committed-config.md#run-from-a-workstation) so the DEPLOY
workflow is regenerated. In this mode, `target-environment` is a required choice
containing your target names, and a manual run deploys only the selected stage.

Run DEPLOY manually for the first target, inspect the result, then run it again for the
next target with the same build identity. Later stages require a success tag for that
build in the previous environment. These tags enforce recorded order, not a separate
person's approval. Anyone able to modify trusted workflows, credentials or gate tags can
affect that control, so secure those permissions.

### Branches And Additional Stages

For another deployment branch, run `./alm4d.ps1 branch add <branch> --dev <name> --environment <name>`, or
add an entry to the `branches` map in `alm-config.psd1` with
its own `developmentEnvironment` and `deploymentEnvironments`. Commit it, then
[apply the configuration](apply-committed-config.md#run-on-github-actions) (or apply from a
workstation). Add a UAT stage by adding `UAT` to the branch's `deploymentEnvironments` in
promotion order; the generated jobs chain and update predecessors automatically. Test
automatic and targeted manual runs.

> [!NOTE]
> Automatic deployment identifies branches by a normalized name: lowercase the branch name,
> replace runs of non-alphanumeric characters with `-`, and trim `-` from the ends. For
> example, `feature/customer-import` becomes `feature-customer-import`. Avoid branch names
> that normalize to the same value. The
> [action reference](../config/pipelines.md#deploy) defines all supported inputs.

Automatic deployment starts from workflows on the default branch even when the build
comes from another source branch. Keep environment deployment branch and tag policies
consistent with that behavior. See [branching strategies](../usage/branching-strategies.md).

## BUILD Validation And Pull Requests

Setup writes BUILD validation settings under `branches.<branch>.buildValidation`.
Configure an environment name and, optionally, `baselineRelease` for each branch that
should run validation. The selected environment needs its URL, credentials,
process-owner UPN, connections and Dataverse values. New branches can leave BUILD
validation disabled.

> [!CAUTION]
> Use a dedicated non-production Dataverse environment for BUILD validation. It is updated
> in place, not reset. Branches may use separate environments or deliberately share one;
> serialize builds that could update the same environment.

Optionally set each branch's `buildValidation.baselineRelease` to a retained build or
`@<deployment-environment>`. That source environment is separate from the validation
target. The legacy top-level `buildValidation.baselineRelease` is only a fallback for older
configurations; see
[setup metadata and branch environments](../config/alm-config.md#setup-metadata-and-branch-environments).

Enable Solution Checker separately if required. It checks package quality, not end-user
behavior. The generated BUILD workflow runs on branch pushes, manual dispatch and export
dispatch, not `pull_request`. Configure required status checks in repository policies; add
PR-merge or merge-queue validation separately when required. Do not expose privileged
credentials to untrusted PR code. See
[building releases](../usage/building-releases.md).

## Permissions And Timeouts

Keep the workflows' explicit job-level permissions, described in the
[permissions reference](../config/pipelines.md#workflow-settings-and-permissions), and
verify that organization and repository policy permit them. EXPORT pushes source changes;
BUILD publishes tags and Releases; DEPLOY writes success and pointer tags; cleanup deletes
managed Releases. Branch and tag rules must permit these intended operations.

Workflow jobs run on `ubuntu-latest` and request `timeout-minutes: 360` at job level. Do not
pass a timeout as a composite-action input. Generated DEPLOY groups and the shared
development-environment group used by EXPORT and IMPORT do not cancel in-progress work,
because server-side imports can continue after cancellation. Cancel a deployment manually
only after understanding its recovery steps. See [timeouts](build-export-tuning.md#import-timeout).

> [!NOTE]
> EXPORT normally uses the workflow's built-in `GITHUB_TOKEN` to start BUILD. Dataverse
> credentials do not grant GitHub repository access.

<details>
<summary>Advanced: separate workflow dispatch token</summary>

If repository policy requires a separate token to start BUILD, store a secret named
`WORKFLOW_DISPATCH_TOKEN` (or the legacy alias `GH_WORKFLOW_TOKEN`) and add it to the
EXPORT workflow's `secrets-json` mapping. See
[repository dispatch token for EXPORT to BUILD](../config/github-secrets.md#repository-dispatch-token-for-export--build).

</details>

## GitHub Licence Limitations

| Capability | Public repositories on Free/Pro/Team | Private Free | Private Pro/Team |
| --- | --- | --- | --- |
| GitHub Actions | Available, subject to policy/limits | Available, subject to limits | Available, subject to limits |
| Environments and environment secrets/variables | Available | Not available | Available |
| Required reviewers and wait timers | Available | Not available | Not available |
| Environment deployment branch/tag restrictions | Available | Not available | Available |

For private-repository required reviewers, check the applicable GitHub Enterprise
offering. These are platform capabilities, not features ALM4Dataverse can enable on an
unsupported plan. Storing credentials as prefixed repository variables or secrets, or
using manual gate tags, does not provide protected environment secrets or an independent
approval step.

Consult [environment availability](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments),
[protection rules](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments),
and [current Actions limits](https://docs.github.com/en/actions/reference/limits).
The supplied Linux jobs should not be budgeted using Windows-runner multipliers.

## Verify The Installation

1. Commit the configured application files.
2. Run EXPORT from the intended development branch and inspect its commit.
3. Verify BUILD succeeds and publishes the expected Release.
4. Deploy that exact build to the first non-production target and verify process
   activation and application behavior.
5. Promote the same build through later targets, checking approvals and deployment
   history.

Continue with [exporting](../usage/exporting-changes.md),
[building](../usage/building-releases.md), [deploying](../usage/deploying.md), or
[importing](../usage/importing-changes.md).
