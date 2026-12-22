# Copilot Managed Runtime apps

> [!NOTE]
> **PREVIEW and EXPERIMENTAL:** CMR automation uses a platform API that is still in
> preview and may change. See
> [Preview And Experimental Features](preview-features.md) for current feature limits.

Deploy Copilot Managed Runtime (CMR) apps alongside Dataverse solutions from the same
numbered build, including from repositories whose Power Platform environments do not
include Dataverse. This page is the behaviour contract: app entries, deployment modes,
per-environment overrides, role assignments, prerequisites and validation. For the
configuration keys, see [Copilot Managed Runtime Apps](../config/alm-config.md#copilot-managed-runtime-apps);
for the editor screens, see [Configure Copilot Managed Runtime apps in guided setup](../setup/cmr.md);
for the commands, see [`alm4d cmr`](../cli/cmr.md).

> **Concepts first:** managed hosting changes the release contract — build identity,
> promotion and approvals still apply, but targets are CMR apps, not environments. See
> [Copilot Managed Runtime apps in ALM](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/copilot-managed-runtime/) in the Enterprise ALM guide.

## Dataverse requirement and runtime versions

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

- **CMR CLI version** sets `cmrCliVersion`. Enter an exact npm version such as `1.2.0`,
  `latest` or `prerelease`, or an empty value for the latest stable release. Enter
  `--reset--` to remove the application override and inherit the shared default. CMR
  CLI 1.2.0 requires Node.js 24.11 or newer.
- **CMR Node.js version** sets `cmrNodeVersion`. Enter a major version such as `24` or
  an exact release such as `24.24.0`. Enter `--reset--` to inherit the shared default.
  CMR uses this Node.js runtime separately from `nodeVersion` for existing Code Apps.

## CMR app entries

Each app needs a stable key and a unique display-name template when
provided. Guided setup rejects duplicate keys, duplicate display names and invalid
regular expressions when you configure entries.


Each app has:

- **Key** (`key`): a stable repository name using letters, digits, `.`, `_` or `-` and
  starting with a letter or digit. It names `cmr-apps/<key>` and the app's GitHub or
  Azure DevOps variable `CMR_CONNECTION_REF_<key>`. The key stays the same across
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

## Connection reference overrides

Each override is keyed by a connection reference name from the
exported source `ms.config.json`.

For each connection reference, you can override:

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



## App settings overrides

`appSettings` overrides are name/value pairs. Enter the setting name (for example
`showHeader`) and a PowerShell data value;
strings may contain `$(ENV_VAR)` placeholders. Values are merged over the source
`appSettings` at DEPLOY. When the source setting is Boolean or numeric, a resolved
placeholder string must match that type. Remove an override by deleting its entry.


## Configuration files

Declare app files whose placeholders resolve per target environment at DEPLOY.
Each declaration has a source path and a build output path:

- **Source path**: path relative to the CMR app project, used by source deployment.
- **Build output path**: path relative to the build output folder, used by artifact
  deployment. Leave it empty when adding a file to default to the source path.

Paths cannot point outside the app project or build output or at
`ms.config.json`. In source mode, a source path cannot be inside `buildPath` because
source artifacts exclude build output. Add or update the files in the CMR source
repository so EXPORT keeps them. DEPLOY resolves `$(ENV_VAR)` and filtered placeholders from the target
environment's GitHub or Azure DevOps variables or secrets before packaging or pushing.


## Role assignment rules

Each app can have role assignment rules. A rule needs:

- **Role**: an actual platform role name. App roles are `MicrosoftAppReader`,
  `MicrosoftAppContributor` and `MicrosoftAppTestOperator`. Repository roles are
  `RepositoryContributor` and `RepositoryOwner`, and are allowed only for
  `deploymentMode = 'source'`.
- **Principals**: comma-separated email addresses, Microsoft Entra object IDs, or
  `$(ENV_VAR)` placeholders. Missing placeholder variables fail DEPLOY with a clear
  error; an existing empty variable is valid and contributes no principals. Place
  placeholder values in each target environment's GitHub or Azure DevOps variables or
  secrets.

Each role may appear only once per app. Omit `roleAssignments` to leave existing
assignments untouched.

## Per-environment prerequisites

Every configured DEV, BUILD validation and deployment target needs the values in
this section. Setup and deployment check GitHub or Azure DevOps storage where they can
and warn when a prerequisite is missing:

- Each `$(ENV_VAR)` placeholder used in `roleAssignments`, `displayName`,
  `connectionReferenceOverrides`, `appSettings` or a declared `configurationFiles`
  source file is required per environment. Setup detects both ordinary variables and
  existing secrets in GitHub or Azure DevOps.
- `CMR_CONNECTION_REF_<app-key>` is required when the exported source app metadata
  (`cmr-apps/<key>/ms.config.json`) uses shared connections. Its JSON value maps
  connection reference names to target connection IDs. Setup can only check this after
  the source metadata is in the repository; the CMR step warns while it is absent
  (`ALM-017` to `ALM-019` in [configuration warnings](../config/configuration-warnings.md)).
  Characters outside letters, digits and underscores in the app key are replaced with
  underscores in the variable name.
- When the platform check cannot run, setup reports that prerequisites could not be
  checked instead of blocking configuration.

Configured CMR prerequisite runtime names are included in generated GitHub
`secrets-json` bindings and generated Azure DevOps pipeline `secretVariables` lists, so
storing a CMR prerequisite as a normal variable or a secret both work.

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

## Validation rules

BUILD, DEPLOY and guided setup validate the same rules, including:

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

Setup still discovers and configures Azure DevOps or GitHub environment resources for each branch.
When `requiresDataverse = $false`, each environment's selected or manually entered
Power Platform environment ID is stored as `POWER_PLATFORM_ENVIRONMENT_ID` in the
GitHub environment/repository variables or Azure DevOps variable group. Dataverse
service-account steps, user provisioning and Azure DevOps service connections are
skipped. `CMR_CONNECTION_REF_<app-key>` and placeholder values used by display names,
role assignments, connection reference overrides, app settings or configuration files
remain ordinary GitHub or Azure DevOps environment variables or secrets and are checked and listed
under each environment's **Environment values** item. Setup warns while a declared
configuration file is absent from the repository, because it cannot check that file's
placeholders until it is present. See
[GitHub variables and secrets](../config/github-secrets.md) and
[Azure DevOps variable groups](../config/azdo-environment-variable-group.md).

## Configure in guided setup

The editor walkthrough, screenshots and per-environment value checks are in
[Configure Copilot Managed Runtime apps in guided setup](../setup/cmr.md). The same
settings are available from [`alm4d cmr`](../cli/cmr.md) commands.
