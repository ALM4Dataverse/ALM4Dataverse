# GitHub Secrets & Variables Reference

This is the reference for credentials and target-specific values used by
the GitHub Actions integration. Follow the [configuration checklist](../setup/github-variables.md)
when adding an environment, and the [setup guide](../setup/automated-setup.md) for initial setup.

Make three separate choices: how the app authenticates (using workload identity
federation, also called WIF, or a client secret), where
values are stored (environment or repository values), and how promotion is
controlled (environment approval or manual gate tags). Storage location does not determine
authentication or grant approval capabilities.

> [!IMPORTANT]
> The composite actions receive repository variables as JSON and one `secrets-json` input
> containing only the named secret values selected by the workflow. The resolver
> never enumerates the GitHub `secrets` context.

---

## Approach comparison

| Choice | Recommended starting point | Alternative |
| --- | --- | --- |
| Authentication | WIF/OIDC, with no client secret | Client secret when federation is unavailable |
| Settings storage | GitHub environment variables and explicitly selected secrets | Repository variables (optional environment prefix) and explicitly mapped repository secrets |
| Promotion | Environment approvals where the repository supports required reviewers | Manual dispatch with same-build predecessor gate tags |

> [!IMPORTANT]
> **Plan restrictions.** GitHub Free supports environments/secrets only for public
> repositories. Pro/Team support private environments, but required reviewers and wait
> timers remain public-repository features on those plans. Private approval rules require
> the appropriate Enterprise capability. Check [environment availability](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments#prerequisites)
> and [protection-rule availability](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments).
>
> Repository values do not remove the shipped jobs' environment dependency; setup also
> stores client secrets there. Use a supported plan, or explicitly adapt jobs, secret
> storage, and OIDC subjects together for an environment-free workflow.

See the [manual setup guide](../setup/github-manual-setup.md) for detailed configuration
steps.

---

## Setup behavior (`setup-github.ps1`)

`setup-github.ps1` automatically detects whether the selected repository supports
GitHub environment approvals and configures credentials accordingly:

- **Environment mode** (setup detects approvals as available)
  - Creates/updates GitHub environments (for example `Dev-main`, `TEST`, `PROD`)
  - Stores credentials in those environments
  - Configures required reviewers on each environment
  - Generates deploy stages with `promotion-mode: environment-approval`

- **Fallback mode** (approvals unavailable)
  - Stores non-sensitive settings as repository variables, optionally prefixed by environment
  - Stores any client secret in its matching GitHub environment
  - Supports derived variable prefixes such as `DEV_MAIN_`, `TEST_`, and `PROD_`; prefixes are optional
  - Detects existing unprefixed repository credentials and keeps them unprefixed when setup is rerun
  - Generates deploy stages with `promotion-mode: manual-gate-tag` and manual dispatch from stage 1 onward

Change either mode with the guided **Configure GitHub deployment strategy** step, or by
setting `GitHubDeploymentPromotionMode` and `GitHubUseEnvironments` in `alm-config.psd1`,
committing them, and re-running setup; the workflows are generated from the
configuration, not edited by hand. Confirm
that the resulting environments and protection rules really exist and are supported by
your plan before treating a target as protected.

### App registration permissions

Setup checks the signed-in account's Entra ID directory roles, app-registration
ownership and the tenant's **Users can register applications** setting before it
offers app-registration changes. Actions the account cannot perform are dimmed and
cannot be selected:

- **Create new App Registration (Entra ID)** needs permission to create an app
  registration and its enterprise application. The Application Administrator,
  Cloud Application Administrator, Global Administrator and Application Developer
  roles grant it; otherwise the tenant must allow users to register applications.
  If the generated display name is already in use, setup chooses the next available
  numeric suffix rather than silently reusing that registration; the confirmation
  shows the actual name.
- **Generate a new client secret when changes are applied** adds a password
  credential, and the **Workload Identity Federation** choice adds a federated
  identity credential. Both need ownership of the app registration or an
  application-administration role.
- **Reuse** of a WIF credential for another environment adds a federated identity
  credential with that environment's subject, so it needs the same access.

When Microsoft Graph cannot answer, setup leaves the action available rather than
block a permitted account after a transient read failure; the later write still
requires Graph authorization and can fail. Custom directory roles are not inspected,
and an application owner can still be denied by the client application's granted
Graph scopes.

### Existing application validation

When you select **Enter existing App Registration details** or a search result, setup
reads the App Registration and checks:

- The client ID exists in the tenant.
- An enterprise application (service principal) exists.
- The app registration requests the Dataverse `user_impersonation` delegated
  permission (**API permissions** > **Dynamics CRM** > **Delegated permissions** >
  `user_impersonation`). An Entra administrator must grant admin consent.
- A non-expired client secret exists, a federated identity credential with audience
  `api://AzureADTokenExchange`, the exact required issuer and the exact required subject
  exists, or both. The issuer and subject are checked when setup knows them: the GitHub
  repository and environment values, or the Azure DevOps service connection values.

The Dataverse application user grants access to the environment; the
`user_impersonation` permission is the scope the deployment identity requests.

When setup inspects an existing GitHub target, it reads Actions variables and secret
metadata so it can preserve the current environment configuration. For fine-grained
personal access tokens and GitHub App tokens, grant **Variables: read** for
repository-level variables, **Secrets: read** for repository-level secrets, or
**Environments: read** for environment-level variables and secrets, and ensure the
identity can access the target environment. Classic personal access tokens and OAuth
tokens need the `repo` scope for private repositories. If GitHub denies a read, setup
stops with an actionable permission message rather than treating existing values as
missing.

Problems are shown before the authentication step with **Continue with this
application**, **Recheck application setup**, **Enter a different application ID**, and
**Go back to credential selection**. If the signed-in account cannot read the app
registration, setup warns that its permissions and credentials could not be verified.
Continuing records the explicit choice but does not change the app or attempt to create
an enterprise application whose existence could not be determined. Confirm the app and
enterprise application with an Entra administrator before applying the setup.

The authentication menu offers only the configured methods; if neither method is
usable, both remain available after the warning. When WIF is not already usable, WIF is
dimmed if setup can definitively determine that your account cannot manage credentials
on the app; an unknown capability remains available. Setup never displays or retrieves
an existing secret value, so client secret authentication still asks for the value.

**Create a new application manually (with instructions)** displays the Entra portal
steps and then validates the application ID you enter. **Search for an existing
application by name** lists applications whose display name starts with the text you
enter; it is dimmed when the account cannot list applications.

---

## Repository dispatch token for EXPORT → BUILD

The composite `EXPORT` action triggers `BUILD` by sending a `repository_dispatch`
event via the GitHub CLI/API after it pushes an export commit.

By default, this uses `GITHUB_TOKEN`. If your repository requires a separate token,
store one as an environment secret named `WORKFLOW_DISPATCH_TOKEN` (or legacy alias
`GH_WORKFLOW_TOKEN`) and add it to the Export workflow's `secrets-json` JSON object.

This token is separate from the Dataverse/Azure credentials shown below.

## Apply configuration

The `APPLY-CONFIG` workflow regenerates the workflows and opens a pull request for
them. It uses the run's built-in `GITHUB_TOKEN`, so no secret is required:

- If the regenerated files are already up to date, the run succeeds and changes nothing.
- Otherwise it pushes an `apply-config` branch and opens a pull request into the default
  branch.
- GitHub never lets the built-in token create or update files under `.github/workflows/`.
  The pull request therefore puts the regenerated workflow files in
  `replace-github-workflows/`. Follow the [replacement steps](../setup/apply-committed-config.md#run-on-github-actions)
  on the pull request branch before merging. BUILD fails on a branch that still
  contains the replacement folder.
- If the pull request cannot be created, the run fails after pushing the branch and uploads
  the workflow files as the `apply-config-files` artifact. The failure message explains what
  to do.

The pull request needs the repository setting **Allow GitHub Actions to create and approve
pull requests** (**Settings > Actions > General > Workflow permissions**). Guided setup turns
it on. Manual setup must turn it on (see [GitHub manual setup](../setup/github-manual-setup.md)).
If an organization policy forbids it, the run takes the failure path above.

Preview runs never push, so they need neither the setting nor a token.

## Release and cleanup permissions

The supplied BUILD and EXPORT workflows declare `contents: write`, `actions: read`,
and `id-token: write`. DEPLOY declares `actions: read`, `contents: write`, and
`id-token: write`; IMPORT declares `contents: read` and `id-token: write`.
`CLEANUP-RELEASES` declares `contents: write`. See the
[workflow permissions reference](pipelines.md#workflow-settings-and-permissions).

---

## Shared Per-Solution Values

Connection references and Dataverse environment variables use the same runtime names and
resolution rules for every authentication and storage approach. Only where you store
the values differs by approach.

### Per-solution connection references

For each connection reference used in your solutions, provide a **value** for
`DataverseConnRef_<schema_name>`:

| Runtime variable | Value |
| --- | --- |
| `DataverseConnRef_<schema_name>` | Connection ID for the named connection reference in the target environment. |

Connection references can also be supplied as one JSON object in
`DATAVERSE_CONNECTION_REFS` or its `DATAVERSE_CONN_REFS` alias. DEPLOY and Environment
Analysis use the same resolver: individual `DataverseConnRef_*` values are applied first,
then JSON values override matching names, and `DATAVERSE_CONNECTION_REFS` takes precedence
over `DATAVERSE_CONN_REFS` when both are non-empty. Avoid conflicting values for the same
connection reference. Supplying an ID does not create the connection or grant access to
it; the connection must already exist in the target environment.

Guided setup can discover selected solutions' connection references, edit values per
environment, and generate the required mappings. See
[Dataverse and CMR environment values](../setup/dataverse-runtime-values.md).

### Per-solution environment variable values

For each non-sensitive Dataverse environment variable, provide a value for
`DataverseEnvVar_<schema_name>`:

| Runtime variable | Value |
| --- | --- |
| `DataverseEnvVar_<schema_name>` | Value for the named Dataverse environment variable. |

Selected environments can instead use the optional `environmentValueSources` setting to
read non-sensitive variables from a repository JSON file and secrets from Azure Key Vault
by configurable convention or per-variable mapping. GitHub variable and secret storage above remains the
recommended default; see [Environment value sources](../usage/environment-value-sources.md).

Store sensitive values as secrets and map each one explicitly to its
`DataverseEnvVar_<schema_name>` runtime name in the action's `secrets-json` input. Only
entries explicitly listed there are passed; the resolver never enumerates the GitHub
`secrets` context. Add the authentication secret and any other secrets a stage needs to
that stage's `secrets-json` mapping.

```yaml
secrets-json: >-
  {
    "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }},
    "DataverseEnvVar_contoso_APIKey": ${{ toJSON(secrets.DATAVERSE_API_KEY) }}
  }
```

Each key is the runtime variable name and each value is the selected secret value,
serialized with `toJSON(...)` so quotes and newlines remain valid. GitHub does not
automatically forward every secret to a composite action. The resolver skips null,
empty, and whitespace-only values; this mechanism is not a general way to clear an
existing Dataverse value with an empty string. See
[credentials and value precedence](#how-credentials-flow-to-the-powershell-scripts)
for how selected secrets, environment values, and fallbacks are applied.

### CMR app connection references and role assignments

Experimental CMR apps use one non-sensitive GitHub variable per app instead of the
solution connection-reference variables. Configure it per environment, either directly
with the runtime name or with the environment prefix, for example
`TEST_MAIN_CMR_CONNECTION_REF_customer_contacts`:

| Variable name | Description |
| --- | --- |
| `CMR_CONNECTION_REF_<app-key>` | JSON object mapping connection reference names to target connection IDs for one app |

Characters other than letters, digits and underscores in the app key are replaced with
underscores, so app key `customer-contacts` uses
`CMR_CONNECTION_REF_customer_contacts`. For example:

```text
CMR_CONNECTION_REF_customer_contacts = {"shared-ref":"<target-connection-id>"}
```

The variable supplies only the target connection IDs for references that use a shared
connection in the source app. Connection metadata, datasets and app settings default to
the exported source app from the development environment and can be overridden per
environment with `$(ENV_VAR)` placeholders in `connectionReferenceOverrides`,
`appSettings` and `configurationFiles`. Missing IDs or placeholder values fail DEPLOY.
See [CMR connection references](../usage/copilot-managed-runtime-apps.md#connection-references),
[per-environment metadata overrides](../usage/copilot-managed-runtime-apps.md#connection-reference-overrides)
and [configuration files](../usage/copilot-managed-runtime-apps.md#configuration-files).

Role assignment principal values, display-name placeholders, connection reference
override placeholders, app setting placeholders and configuration file placeholders are
configured in each `cmrApps` entry. Supply each placeholder name as an ordinary GitHub
variable or explicitly selected secret mapped to that exact runtime name (for example
`CONTOSO_CMR_ADMINS`). Missing placeholder variables fail DEPLOY; an existing empty
variable contributes no principals. Guided setup checks each environment's
variables and secrets and can create or update these values in its **Environment values**
item. See [CMR role assignments](../usage/copilot-managed-runtime-apps.md#role-assignment-rules). When
`requiresDataverse = $false`, guided setup selects or accepts a manually entered Power
Platform environment ID for each branch environment and stores it as
`POWER_PLATFORM_ENVIRONMENT_ID` in the GitHub environment or prefixed repository
variables. For manual setup, provide that variable so Dataverse-independent EXPORT,
BUILD and DEPLOY can resolve the target environment without `DATAVERSE_URL`. WIF/OIDC
and client-secret credentials both work on GitHub because no service-connection URL is
needed. Connections must exist in the target environment; the variables supply IDs, not
credentials.

> [!WARNING]
> **PREVIEW:** Environment Analysis is a preview feature. Results could be incomplete
> or incorrect. Verify
> important findings in the target environment; see the
> [deployment guide](../usage/deploying.md#review-the-environment-analysis-report).

Environment Analysis compares supplied environment-variable values and connection IDs
with Dataverse without including the values in the report. The generated analysis
workflow reads non-sensitive proposed values from the selected GitHub environment's
variables; add any sensitive values it needs to that workflow's `secrets-json` mapping.

> [!NOTE]
> **Advanced: custom process owners.** For `serviceAccountUpnConfigKey = 'ContosoFlowOwner'`,
> supply `CONTOSOFLOWOWNER` in the workflow's `env` mapping, as a repository variable, or
> as an environment variable. Prefix the variable with the active environment name (for
> example, `TEST_MAIN_CONTOSOFLOWOWNER`) to override an unprefixed repository value.

---

## Approach 1: Workload Identity Federation (OIDC)

Store the following in each GitHub environment (Settings > Environments > {Environment Name}).
**No client secret is needed.**

> [!IMPORTANT]
> Leave `AZURE_CLIENT_SECRET` unset for WIF. The actions use `azure/login@v3` for OIDC
> authentication with `id-token: write` and `allow-no-subscriptions: true`. Dataverse
> scripts and PAC reuse the resulting non-interactive Azure identity context.

### Variables (non-sensitive values)

| Variable name | Description | Example value |
| --- | --- | --- |
| `AZURE_CLIENT_ID` | Azure app registration (client) ID | `00000000-0000-0000-0000-000000000001` |
| `AZURE_TENANT_ID` | Entra ID tenant (directory) ID | `00000000-0000-0000-0000-000000000002` |
| `DATAVERSE_URL` | URL of the target Dataverse environment | `https://yourorg-test.crm.dynamics.com` |
| `POWER_PLATFORM_ENVIRONMENT_ID` | Target Power Platform environment ID used instead of `DATAVERSE_URL` when `requiresDataverse = $false` | `00000000-0000-0000-0000-000000000000` |
| `DATAVERSESERVICEACCOUNTUPN` | UPN of the Dataverse service account | `svc-dataverse@contoso.com` |
| `DATAVERSESERVICEACCOUNTBUSINESSUNIT` | Optional Dataverse business unit name for the service account; unset means the root business unit. Guided setup writes this value only when non-empty, removes stale values when empty, and does not require it at deployment runtime. | `Contoso Sales` |

BUILD only resolves these action inputs when `environment-name` is nonempty.
EXPORT requires the client ID, tenant ID, and URL. IMPORT, DEPLOY, and authenticated
BUILD additionally validate that `DATAVERSESERVICEACCOUNTUPN` is present, including
when individual solutions have custom owner keys. This is a real enabled Dataverse
user with the required licensing, roles, and connection access, not the app registration.

`AZURE_TENANT_ID` can be a tenant GUID or tenant domain. Use the Dataverse base URL
for `DATAVERSE_URL`, not a maker-portal URL. These identifiers and URLs normally belong
in variables; genuine secrets belong in Secrets.

The environment-analysis action uses the same `DataverseEnvVar_<schema_name>` runtime
names and never includes the values in the report.

### Playwright test accounts

When `playwright` is enabled, each configured account slot needs values in every
selected environment. Setup writes these automatically.

| Variable or secret name | Kind | Description |
| --- | --- | --- |
| `ALM_TEST_<SLOT>_USERNAME` | Variable | Test-account UPN. |
| `ALM_TEST_<SLOT>_PASSWORD` | Secret | Test-account password for password authentication. |
| `ALM_TEST_<SLOT>_TOTP_SECRET` | Secret | Optional Base32 authenticator-app seed for password authentication. |
| `ALM_TEST_<SLOT>_CERTIFICATE` | Secret | Base64 PFX certificate and private key for certificate authentication. |
| `ALM_TEST_<SLOT>_CERTIFICATE_PASSWORD` | Secret | Optional PFX password for certificate authentication. |

The generated `TEST.yml` passes only the credential secret names for the selected
`accountAuthentication` method through `secrets-json`. The runner never writes their
values to logs, reports or `alm-config.psd1`. See
[Playwright UI tests](../usage/adding-ui-tests.md).

### Entra ID federated credential setup

For each GitHub environment (Dev-main, TEST-main, PROD, …), add a federated credential
to the corresponding App Registration:

| Field | Value |
| --- | --- |
| Issuer | `https://token.actions.githubusercontent.com` |
| Subject identifier | `repo:{owner}@{owner-id}/{repo}@{repo-id}:environment:{environment-name}` |
| Audience | `api://AzureADTokenExchange` |

> [!IMPORTANT]
> The subject above is the **immutable** format. A repository using legacy subjects needs
> `repo:{owner}/{repo}:environment:{environment-name}` instead. Check its OIDC setting
> before copying a subject. Matching is exact, including case and GitHub's escaping of
> `:` as `%3A` in context values.

**Examples** for repo `MyOrg/MyApp` with owner ID `123456` and repository ID `456789`:

| GitHub environment | Subject identifier |
| --- | --- |
| `Dev-main` | `repo:MyOrg@123456/MyApp@456789:environment:Dev-main` |
| `TEST-main` | `repo:MyOrg@123456/MyApp@456789:environment:TEST-main` |
| `PROD` | `repo:MyOrg@123456/MyApp@456789:environment:PROD` |

The numeric IDs are the GitHub `repository_owner_id` and `repository_id` values.
They are included when the repository uses GitHub's immutable subject claims. The
setup script reads the repository setting and configures the matching subject;
existing repositories retain the legacy format unless immutable subjects are enabled.
Manual-creation guidance shows the exact subject for the selected repository and
environment in its current mode; do not substitute a subject from another repository or
a generic example.

For an existing legacy repository, setup offers to enable immutable subjects when WIF
is selected. Review the [GitHub changelog](https://github.blog/changelog/2026-04-23-immutable-subject-claims-for-github-actions-oidc-tokens/#opt-in-for-existing-repositories)
first because other applications that trust legacy subjects may need updates.
The repository OIDC setting requires repository admin permission, so the
`APPLY-CONFIG` workflow cannot change it: it keeps the existing setting and assumes it
matches `GitHubUseImmutableWifSubject` in `alm-config.psd1`. Run setup interactively to
change the setting.

> [!NOTE]
> **Advanced: custom job subjects.** An environment-based subject requires a job that
> declares that environment. If you
> remove `environment` from a custom job, configure the corresponding branch or PR
> subject instead. Changing only secret locations does not change the OIDC subject.

Variables and secrets in the GitHub environment supply values to the actions. Store
non-sensitive connection-reference IDs and environment-variable values as environment
variables using the runtime names in [Shared per-solution values](#shared-per-solution-values).
Store each sensitive environment-variable value as an individual environment secret and
map it to its `DataverseEnvVar_<schema_name>` runtime name in `secrets-json`.

> [!WARNING]
> **PREVIEW:** Environment Analysis is a preview feature. Results could be incomplete
> or incorrect. Verify
> important findings in the target environment; see the
> [deployment guide](../usage/deploying.md#review-the-environment-analysis-report).

### Example: complete Dev-main environment (WIF)

| Name | Type | Value |
| --- | --- | --- |
| `AZURE_CLIENT_ID` | Variable | `00000000-0000-0000-0000-000000000001` |
| `AZURE_TENANT_ID` | Variable | `00000000-0000-0000-0000-000000000002` |
| `DATAVERSESERVICEACCOUNTUPN` | Variable | `svc-dataverse@contoso.com` |
| `DATAVERSE_URL` | Variable | `https://yourorg-dev.crm.dynamics.com` |
| `DataverseConnRef_contoso_sharedsharepointonline` | Variable | `12345678-1234-1234-1234-123456789abc` |
| `DataverseEnvVar_contoso_APIEndpoint` | Variable | `https://api.dev.contoso.com` |

---

## Approach 2: GitHub Environments with client secret

Store the following in each GitHub environment.

### Secrets (sensitive values)

| Secret name | Description |
| --- | --- |
| `AZURE_CLIENT_SECRET` | Azure app registration client secret |

Use the secret's **value**, not its ID. A nonempty client secret selects client-secret
authentication; remove its mapping/value when switching to WIF. Rotate expiring secrets
in each location that supplies them and validate the new credential before deleting the old one.

### Client-Secret Variables (Non-Sensitive Values)

| Variable name | Description | Example value |
| --- | --- | --- |
| `AZURE_CLIENT_ID` | Azure app registration (client) ID | `00000000-0000-0000-0000-000000000001` |
| `AZURE_TENANT_ID` | Entra ID tenant (directory) ID | `00000000-0000-0000-0000-000000000002` |
| `DATAVERSE_URL` | URL of the target Dataverse environment | `https://yourorg-test.crm.dynamics.com` |
| `POWER_PLATFORM_ENVIRONMENT_ID` | Target Power Platform environment ID used instead of `DATAVERSE_URL` when `requiresDataverse = $false` | `00000000-0000-0000-0000-000000000000` |
| `DATAVERSESERVICEACCOUNTUPN` | UPN of the Dataverse service account | `svc-dataverse@contoso.com` |
| `DATAVERSESERVICEACCOUNTBUSINESSUNIT` | Optional Dataverse business unit name for the service account; unset means the root business unit. Guided setup does not write empty values and removes stale values. | `Contoso Sales` |

### Per-solution connection references and environment variables

Store non-sensitive connection-reference IDs and environment-variable values as GitHub
environment variables using the runtime names in
[Shared per-solution values](#shared-per-solution-values). Store sensitive
environment-variable values as individual secrets in the same GitHub environment and
map each to its `DataverseEnvVar_<schema_name>` runtime name in `secrets-json`.

### Example: complete Dev-main environment (client secret)

| Name | Type | Value |
| --- | --- | --- |
| `AZURE_CLIENT_ID` | Variable | `00000000-0000-0000-0000-000000000001` |
| `AZURE_CLIENT_SECRET` | Secret | `<client secret value>` |
| `AZURE_TENANT_ID` | Variable | `00000000-0000-0000-0000-000000000002` |
| `DATAVERSESERVICEACCOUNTUPN` | Variable | `svc-dataverse@contoso.com` |
| `DATAVERSE_URL` | Variable | `https://yourorg-dev.crm.dynamics.com` |
| `DataverseConnRef_contoso_sharedsharepointonline` | Variable | `12345678-1234-1234-1234-123456789abc` |
| `DataverseEnvVar_contoso_APIEndpoint` | Variable | `https://api.dev.contoso.com` |

---

## Approach 3: Repository variables and secrets

Store non-sensitive configuration as repository variables and genuine secrets as
repository secrets (Settings > Secrets and variables > Actions). This manual approach
does not require storing the values themselves in GitHub environments, but the shipped
jobs still use GitHub environments for OIDC subjects and protection; see
[WIF subject for repository-variable setups](#wif-subject-for-repository-variable-setups).
Variable names may be unprefixed or use an environment-specific prefix; when both are
defined, the active environment's prefixed value takes precedence.

The composite actions automatically map repository variables to runtime variables
expected by the PowerShell scripts. Environment-specific prefixes are optional and are
removed during mapping; when both prefixed and unprefixed values exist, the prefixed value
wins. Repository secrets are not auto-discovered; explicitly map each one to its runtime name in each workflow's
`secrets-json` input using `toJSON(secrets.PREFIXED_SECRET_NAME)`.

When using an environment-specific prefix, the recommended format is
`{ENV}_{BRANCH}_` for branch-scoped environments or `{ENV}_` for shared environments.

Environment-prefixed variables use the effective environment name (for example
`Dev-main` → `DEV_MAIN_`). The prefix is optional; unprefixed variables fill values not
provided for the active environment.

Examples in the tables below use `TEST_MAIN_` (for `TEST-main` environment) and
`PROD_` (for `PROD` environment).  Adjust to match your environment names.

### Variables

| Variable name | Description | Example value |
| --- | --- | --- |
| `{PREFIX}AZURE_CLIENT_ID` | Azure app registration (client) ID | `00000000-0000-0000-0000-000000000001` |
| `{PREFIX}AZURE_TENANT_ID` | Entra ID tenant (directory) ID | `00000000-0000-0000-0000-000000000002` |
| `{PREFIX}DATAVERSE_SERVICE_ACCOUNT_UPN` | Dataverse service account UPN | `svc-dataverse@contoso.com` |
| `{PREFIX}DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT` | Optional Dataverse business unit name for the service account; unset means the root business unit and guided setup removes stale values | `Contoso Sales` |
| `{PREFIX}DATAVERSE_URL` | Dataverse environment URL | `https://yourorg-test.crm.dynamics.com` |
| `{PREFIX}POWER_PLATFORM_ENVIRONMENT_ID` | Target Power Platform environment ID used instead of `DATAVERSE_URL` when `requiresDataverse = $false` | `00000000-0000-0000-0000-000000000000` |
| `{PREFIX}DATAVERSE_CONN_REFS` | JSON - connection reference values | See below |
| `{PREFIX}DataverseConnRef_<schema_name>` | Individual connection reference value | `12345678-1234-1234-1234-123456789abc` |
| `{PREFIX}DataverseEnvVar_<schema_name>` | Individual Dataverse environment variable value | `https://api.test.contoso.com` |

### Connection references JSON format

Create a single repository variable `{PREFIX}DATAVERSE_CONN_REFS` containing a JSON
object that maps each connection reference schema name to its connection ID:

```json
{
  "contoso_sharedsharepointonline": "12345678-1234-1234-1234-123456789abc",
  "contoso_sharedcommondataserviceforapps": "98765432-9876-9876-9876-987654321abc"
}
```

### Individual Dataverse environment-variable values

Each non-sensitive connection-reference or environment-variable value can be an
individual prefixed repository variable or part of the JSON maps described in
[Shared per-solution values](#shared-per-solution-values). Use the runtime names there,
for example `TEST_MAIN_DataverseEnvVar_contoso_APIEndpoint`. Store sensitive values in
individual prefixed repository secrets and map each one in `secrets-json` as described
under [Secrets](#secrets).

> [!TIP]
> Client IDs, tenant IDs, URLs, connection IDs, and service-account UPNs are not
> credentials; store them as variables, not GitHub Secrets.

### WIF subject for repository-variable setups

Repository variables do not remove the shipped workflows' use of GitHub environments.
The generated workflows still run in a GitHub environment context for OIDC subjects and
environment protection:

- `EXPORT.yml` / `IMPORT.yml`: default environment is `Dev-{branch}`
- `DEPLOY-<branch>.yml`: uses the target environment name (for example `TEST-main`, `PROD`)
- BUILD validation, when enabled, also uses its named validation environment

For WIF, use the same environment-based subject format documented in
[Entra ID federated credential setup](#entra-id-federated-credential-setup) (the legacy
format if immutable subjects are not enabled). Create one federated credential per
GitHub environment you deploy against. Repository dispatch runs execute the workflow
from the default branch, even when the payload identifies another source branch; account
for that when using branch-based OIDC or environment deployment-branch policies in a
custom setup. You can use one App Registration (and one set of federated credentials)
for all environments, or create separate App Registrations per environment for stronger
isolation.

> [!IMPORTANT]
> Repository variables only change where values are stored. Keep the generated jobs'
> GitHub environments, or deliberately adapt both the workflows and their OIDC subjects
> and protection together. Without supported environments, WIF and approval protection
> are unavailable.

**References**:

- [Workload identity federation](https://learn.microsoft.com/en-us/entra/workload-id/workload-identity-federation)
- [GitHub OIDC with Azure](https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-azure)

### Example: complete set of secrets/variables for two environments

#### TEST-main (`TEST_MAIN_` prefix)

| Name | Type | Value |
| --- | --- | --- |
| `TEST_MAIN_AZURE_CLIENT_ID` | Variable | `00000000-0000-0000-0000-000000000003` |
| `TEST_MAIN_AZURE_TENANT_ID` | Variable | `00000000-0000-0000-0000-000000000002` |
| `TEST_MAIN_DATAVERSE_SERVICE_ACCOUNT_UPN` | Variable | `svc-dataverse@contoso.com` |
| `TEST_MAIN_DATAVERSE_URL` | Variable | `https://yourorg-test.crm.dynamics.com` |
| `TEST_MAIN_DATAVERSE_CONN_REFS` | Variable | `{"contoso_sharedsharepointonline":"abc..."}` |
| `TEST_MAIN_DataverseEnvVar_contoso_APIEndpoint` | Variable | `https://api.test.contoso.com` |

#### PROD (`PROD_` prefix)

| Name | Type | Value |
| --- | --- | --- |
| `PROD_AZURE_CLIENT_ID` | Variable | `00000000-0000-0000-0000-000000000005` |
| `PROD_AZURE_TENANT_ID` | Variable | `00000000-0000-0000-0000-000000000002` |
| `PROD_DATAVERSE_SERVICE_ACCOUNT_UPN` | Variable | `svc-dataverse@contoso.com` |
| `PROD_DATAVERSE_URL` | Variable | `https://yourorg.crm.dynamics.com` |
| `PROD_DATAVERSE_CONN_REFS` | Variable | `{"contoso_sharedsharepointonline":"def..."}` |
| `PROD_DataverseEnvVar_contoso_APIEndpoint` | Variable | `https://api.contoso.com` |

### Secrets

Store `{PREFIX}AZURE_CLIENT_SECRET` (for client-secret authentication) and sensitive
Dataverse environment-variable values as individual repository secrets, such as
`TEST_MAIN_AZURE_CLIENT_SECRET` or `TEST_MAIN_DATAVERSE_API_KEY`. Repository secrets are
not auto-discovered: in every workflow stage that needs one, add its runtime name to the
action's `secrets-json` input and read the stored secret with
`toJSON(secrets.<SECRET_NAME>)`:

```yaml
secrets-json: >-
  {
    "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.TEST_MAIN_AZURE_CLIENT_SECRET) }},
    "DataverseEnvVar_contoso_APIKey": ${{ toJSON(secrets.TEST_MAIN_DATAVERSE_API_KEY) }}
  }
```

The key is the runtime name the scripts read (for example
`DataverseEnvVar_contoso_APIKey`), and the value is the stored secret. The stage resolves
the stored name with any environment prefix first, then the unprefixed name according to
[Mapping Order And Aliases](#mapping-order-and-aliases). Keep every mapping current when
renaming a secret or changing an environment prefix.

## How credentials flow to the PowerShell scripts

The ALM4Dataverse PowerShell scripts use the following OS environment variables:

| OS env var | Source |
| --- | --- |
| `AZURE_CLIENT_ID` | GitHub environment variable, or auto-mapped from an unprefixed or environment-prefixed repository variable |
| `AZURE_TENANT_ID` | GitHub environment variable, or auto-mapped from an unprefixed or environment-prefixed repository variable |
| `AZURE_CLIENT_SECRET` | Explicitly passed in `secrets-json` from the selected repository or GitHub environment secret |
| `DATAVERSE_URL` | GitHub environment variable, or auto-mapped from an unprefixed or environment-prefixed repository variable |
| `POWER_PLATFORM_ENVIRONMENT_ID` | GitHub environment variable or prefixed repository variable written by guided setup for `requiresDataverse = $false`; auto-mapped from an unprefixed or environment-prefixed repository variable. Shipped pipelines for non-Dataverse repositories use this instead of `DATAVERSE_URL`. |
| `DATAVERSESERVICEACCOUNTUPN` | GitHub environment variable, or auto-mapped from an unprefixed or environment-prefixed repository variable |
| `DATAVERSESERVICEACCOUNTBUSINESSUNIT` | Guided setup environment or repository variable, written only when non-empty; unset means the root business unit and setup removes stale values. Deployment scripts do not require it; setup uses it to place the service account and assign its business-unit role. |
| `DataverseConnRef_<name>` | GitHub environment variable (direct), repository variable auto-mapped, **or** expanded from connection-reference JSON |
| `DataverseEnvVar_<name>` | Direct or repository variable (unprefixed or environment-prefixed), or explicitly selected secret |

The composite actions use one `azure/login@v3` step for both credential flows. When
`AZURE_CLIENT_SECRET` is absent, Azure Login uses `AZURE_CLIENT_ID` and
`AZURE_TENANT_ID` for GitHub OIDC. When it is present, the action supplies Azure
Login's `creds` JSON input, and `DefaultAzureCredential` also uses
`EnvironmentCredential` with `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, and
`AZURE_CLIENT_SECRET`.

### Mapping Order And Aliases

1. Explicit nonempty `secrets-json` entries set their exact runtime names, overriding existing values.
2. Existing nonempty runtime values are preserved when variables are mapped.
3. Environment-specific prefixed variables fill unset values.
4. Unprefixed variables fill remaining unset values.

The prefix is the effective environment name, uppercased, with runs of non-alphanumeric
characters replaced by `_`, plus a trailing `_`: `TEST-main` becomes `TEST_MAIN_`.
When both prefixed and unprefixed values target the same runtime variable, the
environment-specific value takes precedence.

For prefixed variables, `DATAVERSE_SERVICE_ACCOUNT_UPN` also populates
`DATAVERSESERVICEACCOUNTUPN`, and `DATAVERSE_CONN_REFS` also populates
`DATAVERSE_CONNECTION_REFS`. The direct standard service-account name is
`DATAVERSESERVICEACCOUNTUPN`. The direct JSON connection map accepts
`DATAVERSE_CONNECTION_REFS` or `DATAVERSE_CONN_REFS`.

> [!TIP]
> Configure each connection reference in either JSON or an individual variable, not both.
> DEPLOY and Environment Analysis resolve both sources directly; the calling action also
> expands JSON for compatibility. If both specify the same name, the JSON value wins. This
> supplies connection IDs; it does not create Power Platform connections or grant sharing
> permissions.

The environment-analysis action compares any supplied `DataverseEnvVar_*`,
`DataverseConnRef_*`, or `DATAVERSE_CONNECTION_REFS`/`DATAVERSE_CONN_REFS` proposed values
with the current environment, using the same connection-reference precedence as DEPLOY.
It omits the values from the report. Solution-package defaults are not used as
substitutes for target-specific runtime values.

`WORKFLOW_DISPATCH_TOKEN` is the runtime name for the optional EXPORT dispatch token.
The generated EXPORT mapping also accepts the stored secret name `GH_WORKFLOW_TOKEN` as
a legacy alias.

> [!NOTE]
> **Advanced: internal values.** `ALM_AZURE_CREDENTIALS`, `VARS_JSON`,
> `SELECTED_SECRETS_JSON`, and `RESOLVED_ENVIRONMENT_NAME` are produced by the actions.
> Do not create them as application settings.

---

## References

- [GitHub Setup Guide](../setup/automated-setup.md)
- [Workload identity federation overview](https://learn.microsoft.com/en-us/entra/workload-id/workload-identity-federation)
- [GitHub OIDC with Azure](https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-azure)
- [Connection references overview](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/create-connection-reference)
- [Environment variables overview](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/environmentvariables)
- [GitHub encrypted secrets](https://docs.github.com/en/actions/security-guides/encrypted-secrets)
- [GitHub variables](https://docs.github.com/en/actions/learn-github-actions/variables)
- [GitHub Environments](https://docs.github.com/en/actions/deployment/targeting-different-environments/using-environments-for-deployment)
