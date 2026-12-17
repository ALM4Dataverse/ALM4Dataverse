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

## Configure role assignment rules

Select an app, then choose **Add role assignment rule**. A rule needs:

- **Role**: an actual platform role name. App roles start with `MicrosoftApp`, such as
  `MicrosoftAppReader` or `MicrosoftAppContributor`. Repository roles start with
  `Repository`, such as `RepositoryContributor`, and are allowed only for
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

- When `requiresDataverse = $false`, `POWER_PLATFORM_ENVIRONMENT_ID` is required in
  each configured environment.
- Each `$(ENV_VAR)` placeholder used in `roleAssignments` or `displayName` is required
  per environment. Setup detects both ordinary provider variables and existing provider
  secrets.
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
- principals are valid emails, object IDs or `$(ENV_VAR)` placeholders.

Setup still discovers and configures provider environment resources for each branch.
`POWER_PLATFORM_ENVIRONMENT_ID`, `CMR_CONNECTION_REF_<app-key>` and placeholder values
used by display names or role assignments remain ordinary provider environment variables
or secrets and are checked and listed under each environment's **Environment values**
item. See [GitHub variables and secrets](../config/github-secrets.md) and
[Azure DevOps variable groups](../config/azdo-environment-variable-group.md).
