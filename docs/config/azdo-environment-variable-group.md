# Azure DevOps Environment Variable Groups

Use variable groups for target-specific settings, and [service connections](azdo-environment-service-connection.md) for authentication. Do not put target credentials or secret values into the application's configuration or build artifacts.

## Overview

Each environment (Dev-main, TEST-main, UAT-main, PROD, etc.) requires a variable group named `Environment-{EnvironmentName}` containing environment-specific configuration values.

These variable groups are used by the pipelines to:

- Configure connection references to use environment-specific connections
- Set environment variable values that differ between environments
- Select the user who owns and activates workflows and flows
- Provide settings for custom hooks

> [!NOTE]
> **Advanced: custom pipelines.** EXPORT and IMPORT pipelines attach the development group,
> DEPLOY uses each target group, and optional BUILD validation uses its own group.
> Preserve those declarations when customizing pipelines; the shared export/import
> templates do not attach the group themselves.

## Variable Group Naming Convention

Variable groups must follow this naming pattern:

`Environment-<environment name>`

For example:

- `Environment-Dev-main`
- `Environment-PROD`

The default development name uses `Dev-<Build.SourceBranchName>`. Azure DevOps uses the final branch path component: `feature/customer-import` becomes `Dev-customer-import`. See [branching strategies](../usage/branching-strategies.md) before introducing branches with slashes.

## Required Variables

| Variable | Required for | Value |
| --- | --- | --- |
| `DataverseServiceAccountUpn` | Process activation during IMPORT, DEPLOY, and BUILD deployment validation | UPN of an existing enabled user in the target Dataverse environment. |
| Custom key named by `solutions[].serviceAccountUpnConfigKey` | A solution that overrides its process owner | UPN of that solution's owner. The runner reads the uppercased key. |
| `DataverseConnRef_<schema-name>` | Each connection reference needing a target connection | Existing connection ID in the target environment. You can instead supply a JSON map in `DATAVERSE_CONNECTION_REFS` or `DATAVERSE_CONN_REFS`. |
| `DataverseEnvVar_<schema-name>` | Each environment variable needing a target value | String value, with sensitive values marked secret. |
| `POWER_PLATFORM_ENVIRONMENT_ID` | Dataverse-independent environments (`requiresDataverse = $false`) | Target Power Platform environment ID GUID (or `Default-<guid>` for the default environment). |
| `AZURE_CLIENT_ID` | Dataverse-independent environments (`requiresDataverse = $false`) | Entra application/client ID for pipeline authentication. |
| `AZURE_TENANT_ID` | Dataverse-independent environments (`requiresDataverse = $false`) | Entra tenant GUID or domain. |
| `AZURE_CLIENT_SECRET` | Dataverse-independent environments (`requiresDataverse = $false`) | Secret value for the Entra application; mark it secret and list it under each generated pipeline's `secretVariables`. |
| `ALM_TEST_<SLOT>_USERNAME` | Playwright UI tests for that account slot | Test-account UPN. |
| `ALM_TEST_<SLOT>_PASSWORD` | Playwright password authentication | Test-account password, marked secret. |
| `ALM_TEST_<SLOT>_TOTP_SECRET` | Playwright password authentication when the account uses TOTP MFA | Base32 authenticator-app seed, marked secret. |
| `ALM_TEST_<SLOT>_CERTIFICATE` | Playwright certificate authentication | Base64 PFX certificate and private key, marked secret. |
| `ALM_TEST_<SLOT>_CERTIFICATE_PASSWORD` | Playwright certificate authentication when the PFX is password-protected | PFX password, marked secret. |

When Playwright tests are enabled, setup also writes `DATAVERSE_URL` and lists the
credential names for the selected `accountAuthentication` method in the generated
`TEST.yml` pipeline. Values remain in the variable group. See
[Playwright UI tests](../usage/adding-ui-tests.md).

Guided setup can discover these requirements from selected solutions and manage the
values per environment. See [Dataverse and CMR environment values](../setup/dataverse-runtime-values.md).

When `requiresDataverse = $true`, DEPLOY, IMPORT and BUILD validation validate every
configured solution's service-account UPN variable (the default
`DataverseServiceAccountUpn` or its `serviceAccountUpnConfigKey`) before connecting or
staging solutions. Missing or malformed UPNs and malformed connection-reference or
environment-variable override maps stop with no target changes, even when
`deploymentAssurance.preflight` is disabled. When `requiresDataverse = $false`, no
service-account UPN is required.

### Dataverse-independent environments

When `requiresDataverse = $false`, guided setup does not create an Azure DevOps Power
Platform service connection because that connection type requires a Dataverse URL.
Instead, it stores `POWER_PLATFORM_ENVIRONMENT_ID`, `AZURE_CLIENT_ID` and
`AZURE_TENANT_ID` as variables and `AZURE_CLIENT_SECRET` as a secret in each
`Environment-<name>` group. These environments require client-secret authentication;
WIF is not used without a service connection. Setup adds `AZURE_CLIENT_SECRET` to the
generated pipeline `secretVariables` lists as an explicitly mapped secret. The generated
pipelines skip the Set Connection Variables task and PAC installer and expose the
client ID, tenant ID and client secret directly to the connected step. The environment
wizard selects an environment from the Power Platform admin API (including environments
without Dataverse) or accepts a manually entered environment ID and stores it as
`POWER_PLATFORM_ENVIRONMENT_ID`.

### Service Account Business Unit

`DataverseServiceAccountBusinessUnit` is an optional setup-managed variable. Omit it to
use the root business unit; guided setup does not create an empty variable and removes a
stale value when the business unit is empty. When it names a Dataverse business unit,
guided setup creates or moves the service-account user into that business unit and
assigns the System Administrator role from that business unit. Pipelines do not read this
variable at deployment runtime; setup uses it to discover and preserve the placement.

> [!IMPORTANT]
> The service account is **not** the service principal/application user used for
> authentication. It needs appropriate licenses, roles, and connection access for the
> processes it owns. Connections must already exist; supplying an ID does not create
> one or grant access to it.

### Connection Reference Variables

Connection references in Dataverse solutions must be configured to point to the correct connection in each environment.

**Naming Pattern**: `DataverseConnRef_{connectionreference_uniquename}`

For each connection reference in your solution:

- **Variable name**: `DataverseConnRef_` followed by the connection reference unique name (schema name)
- **Variable value**: The connection ID from the target environment

**Example**:

```text
Variable Name: DataverseConnRef_contoso_sharedsharepointonline_12abc
Variable Value: 00000000-0000-0000-0000-000000000000
```

You can also define a single `DATAVERSE_CONNECTION_REFS` variable containing a JSON object
that maps connection reference schema names to connection IDs. The legacy
`DATAVERSE_CONN_REFS` name is accepted as a fallback when `DATAVERSE_CONNECTION_REFS` is
blank:

```json
{
  "contoso_sharedsharepointonline_12abc": "00000000-0000-0000-0000-000000000000"
}
```

DEPLOY and Environment Analysis use the same resolver. Individual `DataverseConnRef_*`
variables are applied first, then JSON values override matching names, so configure each
connection reference in one place rather than supplying conflicting values. A JSON-only
value is applied by DEPLOY and compared by Environment Analysis.

#### How to Find Connection Reference Unique Names

- Open your solution in the maker portal.
- Go to **Connection References**.
- Note the **Name** column, which contains the unique/schema name.

#### How to Find Connection IDs

1. Navigate to the target environment in the [Power Platform maker portal](https://make.powerapps.com).
2. Select the correct environment from the environment picker
3. Go to **Data** > **Connections**
4. Find the connection you want to use
5. Click on the connection to open its details
6. The Connection ID is in the URL: `https://make.powerapps.com/environments/{envid}/connections/{connectiontype}/{connectionid}`
7. Copy the `{connectionid}` exactly; use the connection identifier, not the Dataverse connection-reference record ID.

### CMR app connection references and role assignments

Experimental CMR apps use one additional non-sensitive variable per app in each target
variable group instead of `DataverseConnRef_*`:

- `CMR_CONNECTION_REF_<app-key>`: JSON object mapping connection reference names to
  target connection IDs for one app. Characters outside letters, digits and underscores
  in the app key are replaced with underscores in the variable name.

Only references that use a shared connection in the source app need entries.

Role assignment principal values, display-name placeholders, connection reference
override placeholders, app setting placeholders and configuration file placeholders are
configured in each `cmrApps` entry. Add each placeholder name to the variable group, or
map a selected secret to that runtime name with the normal variable-group secret
mapping. Missing placeholder variables fail deployment; an existing empty variable
contributes no principals. Guided setup checks each environment's
variable group and can create or update these values in its **Environment values** item.
When `requiresDataverse = $false`, guided setup stores the selected or manually entered
`POWER_PLATFORM_ENVIRONMENT_ID` in each target variable group so Dataverse-independent
operations can resolve the environment without a Dataverse URL. Connections must already
exist in the target environment; these variables supply IDs, not credentials or
connection creation. See
[CMR connection references](../usage/copilot-managed-runtime-apps.md#connection-references),
[per-environment metadata overrides](../usage/copilot-managed-runtime-apps.md#connection-reference-overrides),
[configuration files](../usage/copilot-managed-runtime-apps.md#configuration-files) and
[CMR role assignments](../usage/copilot-managed-runtime-apps.md#role-assignment-rules).

### Environment Variable Values

Environment variables in Dataverse can have different values in each environment.

**Naming Pattern**: `DataverseEnvVar_{environmentvariable_schemaname}`

For each environment variable in your solution:

- **Variable name**: `DataverseEnvVar_` followed by the environment variable schema name
- **Variable value**: The value for this environment

**Example**:

```text
Variable Name: DataverseEnvVar_contoso_APIEndpoint
Variable Value: https://api.production.contoso.com
```

#### How to Find Environment Variable Schema Names

- Open your solution in the maker portal.
- Go to **Environment variables**.
- Note the **Name** column, which contains the schema name.

### Secret Values

Mark sensitive variables as secret using the lock control in the variable group.

> [!IMPORTANT]
> Azure DevOps does not automatically expose secret variables to scripts. List each
> secret's name in the `secretVariables` parameter of every pipeline, deployment stage,
> or analysis stage that needs it. Declaring a secret only in the group is not enough.

For a deployment target, add the names to that stage entry in `DEPLOY-<branch>.yml`:

```yaml
- template: pipelines/templates/stages/deploy-environment.yml@ALM4Dataverse
  parameters:
    environmentName: PROD
    secretVariables:
      - DataverseEnvVar_contoso_APIKey
```

For the development environment, add the same parameter to the template invocation in
`EXPORT.yml` and `IMPORT.yml`; for BUILD validation, add it in `BUILD.yml`. Each listed
name is passed to the script and its hooks under the same name. See the
[template parameter reference](pipelines.md#azure-devops-templates).

> [!WARNING]
> **PREVIEW:** Environment Analysis is a preview feature. Results could be incomplete
> or incorrect. Verify
> important findings in the target environment; see the
> [deployment guide](../usage/deploying.md#review-the-environment-analysis-report).

For read-only environment analysis, add sensitive proposed values to the matching
branch/environment stage in `COMPARE.yml`:

```yaml
secretVariables:
  - DataverseEnvVar_contoso_APIKey
```

Setup preserves these per-target lists when regenerating the pipeline. The analysis
compares supplied environment-variable values and connection IDs with the current
Dataverse values using the same connection-reference precedence as DEPLOY, but never
includes the values in its report. Non-secret values in the selected environment group
are available automatically.

Do not echo secrets or include them in a command line. Variable-group approvals protect access to the group; they are not a replacement for restricting who can edit the pipeline and its hooks.

## Example Variable Groups

### Environment-Dev-main

| Variable Name | Value | Notes |
| --- | --- | --- |
| `DataverseServiceAccountUpn` | `svc-dataverse-dev@contoso.com` | Process owner in Dev |
| `DataverseConnRef_contoso_sharedsharepointonline_12abc` | `12345678-1234-1234-1234-123456789abc` | SharePoint connection for dev site |
| `DataverseConnRef_contoso_sharedcommondataserviceforapps_98xyz` | `98765432-9876-9876-9876-987654321abc` | Dataverse connection |
| `DataverseEnvVar_contoso_APIEndpoint` | `https://api.dev.contoso.com` | Dev API endpoint |
| `DataverseEnvVar_contoso_BatchSize` | `10` | Smaller batch size for dev |
| `DataverseEnvVar_contoso_FeatureXEnabled` | `true` | Feature flag |

### Environment-TEST-main

| Variable Name | Value | Notes |
| --- | --- | --- |
| `DataverseServiceAccountUpn` | `svc-dataverse-test@contoso.com` | Process owner in Test |
| `DataverseConnRef_contoso_sharedsharepointonline_12abc` | `23456789-2345-2345-2345-23456789abcd` | SharePoint connection for test site |
| `DataverseConnRef_contoso_sharedcommondataserviceforapps_98xyz` | `87654321-8765-8765-8765-876543219abc` | Dataverse connection |
| `DataverseEnvVar_contoso_APIEndpoint` | `https://api.test.contoso.com` | Test API endpoint |
| `DataverseEnvVar_contoso_BatchSize` | `50` | Medium batch size for test |
| `DataverseEnvVar_contoso_FeatureXEnabled` | `true` | Feature flag |

### Environment-PROD

| Variable Name | Value | Notes |
| --- | --- | --- |
| `DataverseServiceAccountUpn` | `svc-dataverse-prod@contoso.com` | Process owner in Production |
| `DataverseConnRef_contoso_sharedsharepointonline_12abc` | `34567890-3456-3456-3456-34567890abce` | SharePoint connection for prod site |
| `DataverseConnRef_contoso_sharedcommondataserviceforapps_98xyz` | `76543210-7654-7654-7654-765432108abc` | Dataverse connection |
| `DataverseEnvVar_contoso_APIEndpoint` | `https://api.contoso.com` | Production API endpoint |
| `DataverseEnvVar_contoso_BatchSize` | `100` | Larger batch size for production |
| `DataverseEnvVar_contoso_FeatureXEnabled` | `false` | Feature disabled in prod initially |

## Alternative Storage

Guided setup and the shared runtime also support optional global and per-environment
sources in `environmentValueSources`: non-sensitive variables from a repository JSON file
(optionally read from a branch) and secrets from Azure Key Vault with a configurable
convention and optional per-variable mappings. Azure DevOps variable-group storage above remains the
recommended default. See [Environment value sources](../usage/environment-value-sources.md).

## Permissions And Checks

Authorize each pipeline that uses the group under **Pipeline permissions**. Add an **Exclusive lock** for operations sharing a target. Add **Approvals** for controlled deployment targets; BUILD's disposable validation environment normally should not require deployment approval. Review existing checks when reusing a group because setup leaves them in place.

Guided setup adds the **Exclusive lock** check automatically, and generated BUILD,
EXPORT, IMPORT and DEPLOY stages declare `lockBehavior: sequential`. Pipelines sharing an
`Environment-<name>` group are therefore serialized; the group's lock is shared across
branch pipelines that use the same target. If you create or reuse a group manually, add
the Exclusive lock check in Azure DevOps because template YAML cannot create that
resource check.

## Reference

- [Use Azure DevOps variable groups](https://learn.microsoft.com/en-us/azure/devops/pipelines/library/variable-groups)
- [Connection references overview](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/create-connection-reference)
- [Environment variables overview](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/environmentvariables)
