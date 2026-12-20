# Configure Copilot Managed Runtime apps in guided setup

Both provider choices in [automated setup](automated-setup.md) include the optional
**Configure Copilot Managed Runtime apps** step. The experimental Copilot Managed
Runtime (CMR) settings control whether your environments include Dataverse, which CMR
apps are exported, built and deployed, each app's deployment mode and role assignment
rules, and the CMR CLI and Node.js runtime versions.

Use this step when a repository deploys CMR apps, including repositories whose Power
Platform environments do not include Dataverse. For the full configuration contract,
see [Copilot Managed Runtime Apps](../config/alm-config.md#copilot-managed-runtime-apps)
and [Role assignments](../config/alm-config.md#role-assignments).

## Open the step

Select **Configure Copilot Managed Runtime apps** on the setup map. The setup-map
summary shows the number of configured apps, whether Dataverse is required, and the CMR
CLI and Node.js versions. Closing the step without changes leaves the committed values
in place; nothing is written until you preview and apply the repository change.

![Guided setup map with the Copilot Managed Runtime apps step](./screenshots/cmr-step.png)

The editor shows a **Feature settings** form and a **Configured CMR apps** table. Use
**Back** to leave the step without changing anything.

![Copilot Managed Runtime apps editor](./screenshots/cmr-editor.png)

## Feature settings

- **Requires Dataverse** sets `requiresDataverse`. Choose **Yes** when every configured
  Power Platform environment includes Dataverse. Choose **No** for environments without
  Dataverse. In that mode EXPORT, BUILD, DEPLOY, IMPORT and Environment Analysis work
  with Dataverse-independent features such as CMR apps, SharePoint PnP templates and
  hooks. Shared-default lists control which settings and PowerShell modules are
  rejected or skipped. Hooks can be marked `skipWhenDataverseDisabled = $true` so they
  skip when Dataverse is off. Dataverse-dependent settings fail with a clear error.
  When you configure a branch environment, guided setup lists Power Platform
  environments from the Power Platform admin API (including environments without
  Dataverse), lets you select one, or accepts a manually entered environment ID. The
  environment ID is stored as `POWER_PLATFORM_ENVIRONMENT_ID`. Service-account steps are
  skipped, and Azure DevOps environments use client-secret authentication in their
  variable group instead of a Power Platform service connection.

![Selecting a Power Platform environment, including one without Dataverse](./screenshots/power-platform-environment-selection.png)
- **CMR CLI version** sets `cmrCliVersion`. Enter an exact npm version such as `1.2.0`,
  `latest` or `prerelease`, or an empty value for the latest stable release. Enter
  `--reset--` to remove the application override and inherit the shared default. CMR
  CLI 1.2.0 requires Node.js 24.11 or newer.
- **CMR Node.js version** sets `cmrNodeVersion`. Enter a major version such as `24` or
  an exact release such as `24.11.1`. Enter `--reset--` to inherit the shared default.
  CMR uses this Node.js runtime separately from `nodeVersion` for existing Code Apps.

## Configure CMR apps

Select **Add CMR app** to add an entry, or select a row in the **Configured CMR apps**
table to edit it. Each app needs a stable key and a unique display-name template when
provided. The setup editor rejects duplicate keys, duplicate display names and invalid
regular expressions. Use the row's **Remove** action to delete an app after confirmation.

![Editing a CMR app and its role assignment rules](./screenshots/cmr-app-editor.png)

Each app has:

- **Key** (`key`): a stable repository name using letters, digits, `.`, `_` or `-` and
  starting with a letter or digit. It names `cmr-apps/<key>` and the app's
  `CMR_CONNECTION_REF_<key>` provider variable. The key stays the same across
  environments even when their platform app IDs differ.
- **Source name pattern** (`sourceNamePattern`): optional case-insensitive regular
  expression matched against app display names in the connected DEV environment. EXPORT
  requires exactly one match, allowing an older source app name to match. Defaults to
  an exact match for the key.
- **Deployment mode** (`deploymentMode`): `artifact` (default) uploads built output to
  an externally provided build target app, while `source` pushes source into a
  platform-managed target Git repository and supports repository role assignments.
- **Display name** (`displayName`): optional target app name template supporting
  `$(ENV_VAR)` and filtered `$(ENV_VAR | filter)` placeholders resolved per target
  environment at DEPLOY, for example `Customer Contacts - $(ALM_ENVIRONMENT_NAME)`.
  Leave empty to use the matched source app name plus `(ALM4Dataverse)`.
- **Role assignment rules** (`roleAssignments`): optional desired-state assignments.
- **Connection reference overrides** (`connectionReferenceOverrides`): optional
  per-environment overrides for existing connection-reference metadata.
- **App settings overrides** (`appSettings`): optional overrides merged over the
  exported source CMR `appSettings`.
- **Configuration files** (`configurationFiles`): optional app configuration files
  whose `$(ENV_VAR)` placeholders resolve at DEPLOY.

## Configure connection reference overrides

Select **Connection reference overrides** in the app editor to add, edit or remove
metadata overrides. Each override is keyed by a connection reference name from the
exported source `ms.config.json`. Use the row's **Remove** action to delete an override.

For each connection reference, the editor exposes:

- **Authentication type override**: optional non-empty string, which may use
  `$(ENV_VAR)` placeholders.
- **Connector allowed actions**: optional comma-separated connector-level action list
  for connectors that expose actions rather than tables.
- **Data set overrides**: a table of source dataset overrides. Select a dataset row to:
  - set an optional **Target dataset name** placeholder to rename the dataset key;
  - edit **Data source overrides**, a table of existing data source metadata fields
    such as `tableName` or `allowedActions`. Select a metadata row to edit its value
    and use **Add metadata override** to add another field.

Connector identity fields (`id`, `displayName`, `dataSources`) and
`sharedConnectionId` are fixed and cannot be overridden. Keep using
`CMR_CONNECTION_REF_<app-key>` for target shared connection IDs. Override values are
PowerShell data values (strings, numbers, Booleans, arrays or hashtables) and strings
may contain `$(ENV_VAR)` and filtered placeholders. Guided setup rejects unknown
fields, scriptblocks and invalid shapes. BUILD validates override references, datasets,
data sources and fields against the exported source `ms.config.json` before building.

![Connection reference metadata overrides](./screenshots/cmr-connection-reference-overrides.png)

![Dataset and data source metadata overrides](./screenshots/cmr-dataset-overrides.png)

## Configure app settings overrides

Select **App settings overrides** in the app editor to add or edit CMR `appSettings`
values. Enter the setting name (for example `showHeader`) and a PowerShell data value;
strings may contain `$(ENV_VAR)` placeholders. Values are merged over the source
`appSettings` at DEPLOY. When the source setting is Boolean or numeric, a resolved
placeholder string must match that type. Select a row to update its value or use its
**Remove** action to delete the override.

![CMR app settings overrides](./screenshots/cmr-app-settings-overrides.png)

## Configure configuration files

Select **Configuration files** in the app editor to declare app files whose
placeholders resolve per target environment at DEPLOY. Each row shows its source path
and build output path:

- **Source path**: path relative to the CMR app project, used by source deployment.
- **Build output path**: path relative to the build output folder, used by artifact
  deployment. Leave it empty when adding a file to default to the source path.

Select a row to edit either path, or use its **Remove** action to delete the
declaration. Paths cannot point outside the app project or build output or at
`ms.config.json`. In source mode, a source path cannot be inside `buildPath` because
source artifacts exclude build output. Add or update the files in the CMR source
repository so EXPORT keeps them. DEPLOY resolves `$(ENV_VAR)` and filtered placeholders from the target
environment's provider variables or secrets before packaging or pushing.

![CMR configuration files](./screenshots/cmr-configuration-files.png)

## Configure role assignment rules

Select an app, then choose **Add role assignment rule**. A rule needs:

- **Role**: an actual platform role name. App roles are `MicrosoftAppReader`,
  `MicrosoftAppContributor` and `MicrosoftAppTestOperator`. Repository roles are
  `RepositoryContributor` and `RepositoryOwner`, and are allowed only for
  `deploymentMode = 'source'`.
- **Principals**: comma-separated email addresses, Microsoft Entra object IDs, or
  `$(ENV_VAR)` placeholders. Missing placeholder variables fail DEPLOY with a clear
  error; an existing empty variable is valid and contributes no principals. Place
  placeholder values in each target environment's provider variables or secrets.

Each role may appear only once per app. Rules table rows let you edit a rule or remove
it directly. Omit `roleAssignments` to leave existing assignments untouched.

## Per-environment prerequisites

Setup carries CMR requirements into the normal environment values editor for every
configured DEV, BUILD validation and deployment target. Open **Choose branches and
environments** and select an environment's **Environment values** item. The menu and
setup-map warnings report how many required values are missing and name them.

Setup checks provider storage where it can and warns when a prerequisite is missing:

- Each `$(ENV_VAR)` placeholder used in `roleAssignments`, `displayName`,
  `connectionReferenceOverrides`, `appSettings` or a declared `configurationFiles`
  source file is required per environment. Setup detects both ordinary provider
  variables and existing provider secrets.
- `CMR_CONNECTION_REF_<app-key>` is required when the exported source app metadata
  (`cmr-apps/<key>/ms.config.json`) uses shared connections. Its JSON value maps
  connection reference names to target connection IDs. Setup can only check this after
  the source metadata is in the repository; the CMR step warns while it is absent.
  Characters outside letters, digits and underscores in the app key are replaced with
  underscores in the variable name.
- When the provider check cannot run, setup reports that prerequisites could not be
  checked instead of blocking configuration.

Configured CMR prerequisite runtime names are included in generated GitHub
`secrets-json` bindings and Azure DevOps caller `secretVariables` lists, so storing a CMR
prerequisite as a normal variable or a secret both work.

## Deployment preflight

Before EXPORT, BUILD or DEPLOY changes anything, CMR configuration validation
checks the shared configuration rules, artifact metadata, cloud and deployment-mode
combinations, display names and connection-reference mappings. When
`requiresDataverse = $false`, deployment validation does not require a service-account
UPN, and Azure DevOps deployment and analysis stages skip Azure sign-in unless an
operation needs it, such as loading Key Vault secrets. Environment Analysis can also plan
configured infrastructure modules and signs in for that; DEPLOY rejects configured
infrastructure modules when `requiresDataverse = $false`.

Deployment preflight is an opt-in preview feature: set
`deploymentAssurance.preflight = $true` to run the read-only target checks.
When enabled, DEPLOY checks governance settings, target app access and
permissions, target connection readiness and configured role names before making
changes. Role names are checked against the CMR platform app and repository roles
(`MicrosoftAppReader`, `MicrosoftAppContributor`, `MicrosoftAppTestOperator`,
`RepositoryContributor` and `RepositoryOwner`). A configured target connection that
is absent from the target environment's connection list is blocked. Checks that
cannot be assessed with the current preview API or identity are reported as
unassessable with a reason rather than assumed to pass. Findings refer to app keys
and reference names and never print connection IDs, secrets, emails or object
identifiers.

When preflight is enabled, COMPARE also shows these read-only checks in the
**Deployment preflight** section of its report, without creating a deployment
attempt, receipt or target change. When preflight is disabled (the default),
COMPARE omits that section.

## Validation and apply

The editor shows validation errors inline and blocks **Done** until the draft is valid.
Preview and apply validate the same rules before writing `alm-config.psd1`, including:

- `requiresDataverse` is Boolean and CMR runtime version syntax is valid;
- every app has a valid unique key and its `sourceNamePattern`, when supplied, is a
  valid regular expression;
- deployment mode is `artifact` or `source`;
- non-empty display-name templates are unique;
- each role rule uses a valid platform role name, has no duplicate role, and repository
  roles appear only in `source` mode;
- principals are valid emails, object IDs or `$(ENV_VAR)` placeholders;
- `connectionReferenceOverrides` contain only supported fields for existing
  references, datasets and data sources, with valid types and no scriptblocks;
- `appSettings` is a hashtable with non-executable values;
- `configurationFiles` entries use safe relative source and build output paths with no
  duplicates.

Setup still discovers and configures provider environment resources for each branch.
When `requiresDataverse = $false`, each environment's selected or manually entered
Power Platform environment ID is stored as `POWER_PLATFORM_ENVIRONMENT_ID` in the
GitHub environment/repository variables or Azure DevOps variable group. Dataverse
service-account steps, user provisioning and Azure DevOps service connections are
skipped. `CMR_CONNECTION_REF_<app-key>` and placeholder values used by display names,
role assignments, connection reference overrides, app settings or configuration files
remain ordinary provider environment variables or secrets and are checked and listed
under each environment's **Environment values** item. Setup warns while a declared
configuration file is absent from the repository, because it cannot check that file's
placeholders until it is present. See
[GitHub variables and secrets](../config/github-secrets.md) and
[Azure DevOps variable groups](../config/azdo-environment-variable-group.md).
