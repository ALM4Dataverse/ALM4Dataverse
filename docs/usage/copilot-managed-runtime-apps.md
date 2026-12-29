# Copilot Managed Runtime Apps

> [!NOTE]
> **PREVIEW and EXPERIMENTAL:** CMR automation uses a platform API that is still in
> preview and may change. See
> [Preview And Experimental Features](preview-features.md) for current feature limits.

Deploy Copilot Managed Runtime (CMR) apps from the same numbered build as your Dataverse
solutions, including from repositories whose environments do not include Dataverse. Whether
environments include Dataverse is a [separate setting](../setup/dataverse-requirement.md).

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | You release Copilot Managed Runtime apps, with or without Dataverse. |
| Where is it in setup? | **Configure Copilot Managed Runtime apps** |
| Which setting is it? | `cmrApps` |
| Which command? | [`cmr`](../cli/cmr.md) |
| What should you know first? | **Preview and experimental.** The platform's API can change. Test it before you rely on it. |

## Decide Whether This Fits

A CMR app isn't a solution component. It runs on Microsoft-managed hosting, and each target gets its own
app with its own ID, connections and role assignments. ALM4Dataverse finds or creates that app by display
name, applies the target's settings and deploys the build. Agents made in Copilot Studio are different:
they [ship in solutions](../components/copilot-studio.md).

**Choose who builds the app.** This also decides what your evidence proves.

| Mode | Who builds what users run | Choose it when |
| --- | --- | --- |
| `artifact` (default) | ALM4Dataverse, once, during BUILD | You want test and production to run the same built files. You need external artifact deployment enabled, and probably a target app created in advance. |
| `source` | CMR, again for each target, from the packaged source | Your organization doesn't allow external artifact deployment. The source is the same, but each target gets a new build, so check that target. |

**Check which approvals apply.** Microsoft's preview
[CMR projects](https://learn.microsoft.com/en-us/copilot/managed-runtime/projects/overview) have their own
deployment targets and approvals. ALM4Dataverse doesn't manage them, and CMR doesn't support them for
external artifacts. The approval that counts here is the one on your Azure DevOps, GitHub or GitLab
[deployment environment](../concepts/approvals-and-releases.md). A CMR project target is also not a
separate environment: test and production share one Power Platform environment, and a test target gets no
data of its own. ALM4Dataverse deploys to a different environment for each target.

**Choose shared connections carefully.** A shared connection lets every user work through one account.
`allowedActions` limits what the app can do with it, but
[doesn't filter rows](https://learn.microsoft.com/en-us/copilot/managed-runtime/developer/apps/shared-connections).
If users should see different records, use per-user connections, or an account that can read only what
everyone may see.

After deployment, open the app as an ordinary user, confirm that it reads the target's data and try
something that user shouldn't be able to do. [Environment Analysis](environment-analysis.md) doesn't
inspect CMR apps, so it won't report a difference.

## Configure in guided setup

Select **Configure Copilot Managed Runtime apps** on the setup map, or use
[`alm4d cmr`](../cli/cmr.md). Set the CLI and Node.js versions, then add an app or select a
row to edit its fields. Setup rejects duplicate keys, duplicate display names and invalid
regular expressions, and writes nothing until you apply.

![Copilot Managed Runtime apps editor](../setup/screenshots/cmr-editor.png)

Each app opens tables for connection reference overrides, app settings, configuration files
and role assignments.

![Editing a CMR app and its role assignment rules](../setup/screenshots/cmr-app-editor.png)

![Connection reference metadata overrides](../setup/screenshots/cmr-connection-reference-overrides.png)

![Dataset and data source metadata overrides](../setup/screenshots/cmr-dataset-overrides.png)

![CMR app settings overrides](../setup/screenshots/cmr-app-settings-overrides.png)

![CMR configuration files](../setup/screenshots/cmr-configuration-files.png)

## App entries

Add each CMR app separately from your solutions, in the setup step above or with the CLI:

```powershell
./alm4d.ps1 cmr add customer-contacts --deployment-mode artifact `
  --display-name 'Customer Contacts - $(ALM_ENVIRONMENT_NAME)'
```

Each entry uses a stable, repository-owned key; CMR app IDs are platform-generated per environment and are
not configuration keys. Source code is stored at `cmr-apps/<key>`. In `alm-config.psd1`, an entry looks
like this:

```powershell
cloud = 'public'
cmrApps = @(
    @{
        key = 'customer-contacts'
        sourceNamePattern = '^Customer Contacts(?: \(Legacy\))?$'
        displayName = 'Customer Contacts - $(ALM_ENVIRONMENT_NAME)'
        deploymentMode = 'artifact' # or 'source'
    }
)
```

Each item is a key string or a hashtable:

- **Key** (`key`, required): a stable name using letters, digits, `.`, `_` or `-`
  and starting with a letter or digit. It names `cmr-apps/<key>` and the app's
  `CMR_CONNECTION_REF_<key>` platform variable. Keys must be unique. A string item is
  shorthand for a key whose `sourceNamePattern` matches that key exactly.
- **Source name pattern** (`sourceNamePattern`, optional): a case-insensitive
  regular expression matched against app `displayName` values in the currently
  connected DEV environment. EXPORT requires exactly one match, so an older app
  display name can still be matched. Defaults to an exact match for `key`.
- **Display name** (`displayName`, optional): the target app display name, supporting
  `$(ENV_VAR)` and filtered `$(ENV_VAR | filter)` placeholders resolved per target
  environment at DEPLOY. For example, `'Customer Contacts - $(ALM_ENVIRONMENT_NAME)'`
  names the target app per environment. Omitted uses the matched source app display
  name plus `(ALM4Dataverse)`.
- **Deployment mode** (`deploymentMode`, optional): `artifact` (default) uploads
  built output to an externally provided build target app, while `source` pushes
  source into a platform-managed target Git repository and supports repository role
  assignments.
- **Dependencies** (`dependsOn`, optional): deployment steps, phases or wildcards this
  app waits for; see [Deployment dependencies](../setup/deployment-ordering.md).
- **Role assignment rules** (`roleAssignments`, optional): desired-state assignments
  described under [Role assignments](#role-assignment-rules).
- **Connection reference overrides** (`connectionReferenceOverrides`, optional):
  per-environment metadata overrides keyed by source connection reference name,
  described under [Per-environment metadata overrides](#connection-reference-overrides).
- **App settings** (`appSettings`, optional): CMR `ms.config.json` `appSettings`
  overrides merged over the exported source defaults, with `$(ENV_VAR)` placeholders
  resolved at DEPLOY.
- **Configuration files** (`configurationFiles`, optional): source and build-output
  relative paths for app configuration files whose `$(ENV_VAR)` and filtered
  placeholders are resolved per target environment at DEPLOY, described under
  [Configuration files](#configuration-files).

## Export, build and deploy

The source app must use a platform-managed Git repository (`repoType = 'native'`). EXPORT
reads the app metadata from the CMR API, clones the app into `cmr-apps/<key>` and removes
the nested `.git` directory so the source belongs to your repository. The platform `appId`
and `environmentId` stay in `ms.config.json` as metadata, so DEV environments can host
different source app IDs for the same key.

When `displayName` is omitted, the matched source app display name plus
`(ALM4Dataverse)` is used. When `displayName` contains placeholders, DEPLOY resolves
them from the target environment's platform variables or secrets before matching or
creating the target app. BUILD records the display-name template and deployment mode
in the artifact manifest, so target configuration does not need to repeat them.

BUILD stores the resolved `cloud` value in the build manifest and passes it to every
CMR operation. DEPLOY rejects an artifact whose recorded cloud differs from the current
`cloud`, so rebuild after changing it.

CMR uses the global [`cloud`](../setup/platform-limitations.md#cloud-selection) setting, which must match the source app's `ms.config.json` and the
target. Only the public cloud has been validated, with a service principal and WIF.

### Artifact mode

`deploymentMode = 'artifact'` is the default. BUILD runs `npm ci` and `ms app pack`,
then stages the configured client build output and deployment metadata. DEPLOY reuses
the target app with the resolved display name, or creates an externally provided build
app (`repoType = 'none'`) when the identity can create one. It uploads the ZIP through
the CMR API `uploadBuild` endpoint and then calls the `deploy` endpoint with the
returned commit. On the public cloud, creating an externally provided build app with a
service principal currently fails with HTTP 502 `The project service is unavailable`.
Create that target app in advance (for example with `ms app create --repo none` using
an interactive user), grant the pipeline identity Contributor access on the app, and
set `displayName` to its display name so DEPLOY reuses it. Where `displayName` resolves
differently per target environment, the same artifact can deploy to each target with
that target's resolved name; changing the configured template requires a rebuild.

### Source mode

`deploymentMode = 'source'` also runs the local build during BUILD, and includes a
filtered source tree in the build artifact. During DEPLOY, ALM4Dataverse creates or
reuses a target app with a platform-managed Git repository, applies target-specific
configuration and connection references, commits and pushes the source, then starts a
CMR build for that commit and waits for it to succeed before calling deploy. This mode
does not require external artifact deployment to be enabled. It does require Git push
access to the target app's managed repository. CMR performs a remote build, so
deployment takes longer and depends on the platform builder and its package-registry
access. The source artifact excludes `ms.config.json`, Git metadata, `node_modules`,
the local build output, and files whose names indicate secrets or credentials; those
unsafe filenames fail the build. Do not rely on local `.npmrc` credentials or local
environment files in a remote build.

DEPLOY creates a separate target app when needed and supported, or reuses the app with
the resolved target display name in the connected environment. Names must be unique
within the target environment. Artifact mode requires an externally provided build
target app; source mode uses a platform-managed Git-backed target app.

## Connection references

Automated target configuration works with any connector and dataset shape supported by
CMR. The source app's `ms.config.json` exported from the development environment is the
authoritative default definition of what the app needs: connector, display name, data
sources, authentication type, datasets, table names, `allowedActions`, `appSettings`
and `iconPath`. BUILD copies that metadata into the build artifact and does not copy
the development environment's `sharedConnectionId`. DEPLOY writes the target
`ms.config.json` directly without using the CMR CLI or a client secret. This works with
WIF for all connectors.

Each app whose source metadata uses shared connections has one non-sensitive platform
variable named:

```text
CMR_CONNECTION_REF_<app-key>
```

Its value is a JSON object mapping connection reference names to target connection IDs:

```text
CMR_CONNECTION_REF_customer_contacts = {"shared-ref":"<target-connection-id>"}
```

Characters other than letters, digits and underscores in the app key are replaced with
underscores, so app key `customer-contacts` becomes `CMR_CONNECTION_REF_customer_contacts`.
GitHub actions and GitLab environment-scoped variables accept the unprefixed variable or an
environment-prefixed variable such as `TEST_MAIN_CMR_CONNECTION_REF_customer_contacts`;
Azure DevOps variable groups expose the runtime name directly.

The key is the repository-owned `key` from `cmrApps`, not the source app ID or target
app ID. It is one stable logical key used by every target environment even when DEV
environments use different platform app IDs; target apps are matched by the resolved
display name in each target environment.

- Every source connection reference that had a `sharedConnectionId` in the development
  environment must have a target connection ID. If it is missing, DEPLOY fails with an
  error naming the reference.
- Supplying an ID for a reference that does not use a shared connection is also
  rejected so configuration drift is visible.
- References with no `sharedConnectionId` in the source app keep their credential-less
  SSO metadata unchanged. Source `allowedActions` and all other connection metadata
  are reused as defaults unless a configured override changes an overridable field.
- Connections must already exist and be authenticated in the target environment.
  Supply the connection ID from the target environment, not a connection-reference
  record ID. The pipeline writes the binding into the CMR app configuration; it does
  not create connections or grant permissions on them.

CMR uses its own `CMR_CONNECTION_REF_<app-key>` variables instead of the solution
`DataverseConnRef_*` or `DATAVERSE_CONNECTION_REFS` variables.

## Connection reference overrides

Use `connectionReferenceOverrides` and `appSettings` to vary CMR metadata per target
environment while keeping the exported source `ms.config.json` authoritative for
defaults. Override values may contain `$(ENV_VAR)` and filtered
`$(ENV_VAR | filter)` placeholders resolved from the target environment's platform
variables or secrets at DEPLOY. BUILD validates the override shape against the
exported source metadata and records it in the artifact manifest; changing an override
requires a rebuild. DEPLOY resolves and validates the values before creating or
updating the target app.

```powershell
cmrApps = @(
    @{
        key = 'customer-contacts'
        sourceNamePattern = '^Customer Contacts$'
        deploymentMode = 'source'
        connectionReferenceOverrides = @{
            'shared-ref' = @{
                authenticationType = '$(CMR_AUTH_TYPE)'
                allowedActions = @('$(CMR_CONNECTION_ACTION)')
                dataSets = @{
                    current = @{
                        datasetName = '$(CMR_DATASET_NAME)'
                        dataSources = @{
                            contact = @{ tableName = '$(CMR_CONTACT_TABLE)' }
                        }
                    }
                }
            }
        }
        appSettings = @{
            showHeader = '$(CMR_SHOW_HEADER)'
        }
    }
)
```

The following table defines which `ms.config.json` metadata is fixed, overridable or
unsupported. Supported overrides can change only fields that already exist in the
exported source metadata except `allowedActions`, which may add or replace the
connector-level action list. Adding or removing connection references, datasets or
data sources is not supported by overrides.

| Metadata | Behavior |
| --- | --- |
| `appId`, `environmentId`, `repoType`, `cloud`, `version`, `buildCommand`, `buildPath`, `buildEntryPoint` | Fixed. EXPORT and BUILD manage these fields; `targetDisplayName` uses the `displayName` setting. |
| `appDisplayName` | Set from `displayName` or the source app name plus `(ALM4Dataverse)` at DEPLOY. |
| `iconPath` | Fixed. Copied from the exported source metadata. |
| `connectionReferences.<name>` names and `id`, `displayName`, `dataSources` | Fixed. Overrides that change connector identity or add or remove references are rejected. |
| `connectionReferences.<name>.sharedConnectionId` | Set only by `CMR_CONNECTION_REF_<app-key>`, never by metadata overrides. |
| `connectionReferences.<name>.authenticationType` | Overridable with a non-empty string or placeholder. |
| `connectionReferences.<name>.allowedActions` | Overridable with a non-empty array of action names or placeholders. Required by CMR for shared connections. |
| `connectionReferences.<name>.dataSets.<dataset>.datasetName` | Overridable reserved control field that renames the target dataset key. Supports placeholders. |
| `connectionReferences.<name>.dataSets.<dataset>.dataSources.<table>.<field>` | Overridable for existing metadata fields such as `tableName`, `allowedActions` or connector settings. Supports placeholders. Unknown data sources or fields are rejected. |
| `appSettings` | Overridable and deep-merged over source `appSettings`. Supports placeholders; when the source setting is Boolean or numeric, the resolved string must match its type. |
| Other top-level fields or unknown override fields | Unsupported. BUILD and DEPLOY fail clearly instead of passing them through. |

## Configuration files

`configurationFiles` declares app configuration files whose text contains
`$(ENV_VAR)` or filtered `$(ENV_VAR | filter)` placeholders that must be resolved per
target environment at DEPLOY. This keeps environment-specific values out of the
artifact and source commits.

```powershell
cmrApps = @(
    @{
        key = 'customer-contacts'
        deploymentMode = 'source'
        configurationFiles = @(
            'public/appsettings.json'
            @{ path = 'public/runtime.json'; buildPath = 'runtime.json' }
        )
    }
)
```

Each entry is either a relative path string or a hashtable with `path` (required
source-relative path used by source deployment) and optional `buildPath`
(build-output-relative path used by artifact deployment; defaults to `path`). Paths
must stay inside the CMR app project or build output and cannot point at
`ms.config.json`. In source deployment, `path` cannot be inside the app's `buildPath`
because source artifacts exclude build output. BUILD validates that each declared file
exists for the configured deployment mode and records the declarations in the artifact
manifest. DEPLOY reads
the file from the artifact, resolves placeholders from the target environment's
platform variables or secrets, and writes the resolved file into the deployment
payload before packaging or pushing. Missing variables, missing files or changes to
the declarations after BUILD fail clearly. Files are not changed by EXPORT; add or
update them in the CMR source repository so the next export keeps them.

## Role assignment rules

Configure optional per-app role assignment rules in `cmrApps` using the actual platform role
names. EXPORT does not copy development environment role assignments; the rules are
the desired role assignment state for the target app. Each rule supplies a static principal
value, a list of values, or values containing `$(ENV_VAR)` placeholders:

```powershell
cmrApps = @(
    @{
        key = 'customer-contacts'
        sourceNamePattern = '^Customer Contacts$'
        displayName = 'Customer Contacts - $(ALM_ENVIRONMENT_NAME)'
        deploymentMode = 'source'
        roleAssignments = @(
            @{
                role = 'MicrosoftAppReader'
                principals = @('alice@contoso.com', '$(CONTOSO_CMR_READERS)')
            }
            @{
                role = 'MicrosoftAppContributor'
                principals = @('$(CONTOSO_CMR_ADMINS)')
            }
            @{
                role = 'RepositoryContributor'
                principals = @('$(CONTOSO_CMR_ADMINS)')
            }
        )
    }
)
```

- Each rule has `role`, an actual platform role name, and `principals`, a string or
  array of strings. App roles apply to the target app: `MicrosoftAppReader`,
  `MicrosoftAppContributor` and `MicrosoftAppTestOperator`. Repository roles apply
  to the app's platform-managed Git repository: `RepositoryContributor` and
  `RepositoryOwner`. A principal is an email address or Microsoft Entra object ID.
  Use an object ID for groups, teams, and service principals.
- `$(ENV_VAR)` placeholders use the same configuration placeholder rules as other
  settings. DEPLOY fails with an error when a referenced platform variable or secret is
  missing. An existing empty variable is valid and contributes no principals. A
  placeholder may also expand to several principals separated by commas, semicolons,
  or newlines (surrounding whitespace is ignored).
- Omit `roleAssignments` or a role rule to leave that role untouched. Rules are optional; any
  role you list is applied as desired state.
- Repository roles apply only to `deploymentMode = 'source'`; an artifact target has no
  source repository and rejects repository rules.
- Place the placeholder variables or secrets in each target environment using the
  normal platform variable and secret configuration. Do not store real principal IDs in
  committed configuration when they vary by environment.
- Each configured role is managed as desired state after deployment: missing assignments
  are added and existing assignments for that role that are not in the target list are
  removed. Other roles are untouched.
- A target app must be accessible to the pipeline identity for role management. Apps
  created by DEPLOY are owned by the pipeline identity. For a pre-created artifact
  target, grant the identity ownership or sufficient role assignment permissions.

## Per-environment prerequisites

Every configured DEV, BUILD validation and deployment target needs the values in
this section. Setup and deployment check GitHub, Azure DevOps or GitLab storage where they can
and warn when a prerequisite is missing:

- Each `$(ENV_VAR)` placeholder used in `roleAssignments`, `displayName`,
  `connectionReferenceOverrides`, `appSettings` or a declared `configurationFiles`
  source file is required per environment. Setup detects both ordinary variables and
  existing secrets in GitHub, Azure DevOps or GitLab.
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
`secrets-json` bindings, generated Azure DevOps pipeline `secretVariables` lists, and
GitLab environment-scoped project variables, so storing a CMR prerequisite as a normal
variable or a secret both work.

### Identity and permissions

For artifact mode, enable **AllowExternalArtifactDeployment** (the Copilot governance
setting key is `ManagedApps_AllowExternalArtifactDeploy`) on every target environment.
Creating source or target apps through the CMR API also requires the
`ManagedApps_AppCreationFromCLI` setting in that environment. In Dataverse-enabled
environments, the pipeline identity must be an application user with the **System Administrator** and **System Customizer** roles.
Guided setup assigns both roles to setup-created service principals in each configured
environment; manually selected identities need the roles assigned separately. The
identity also needs access to each CMR app it exports or deploys, such as Contributor
access on a pre-created artifact target. Power Platform API delegated OAuth scopes are
not service-principal permissions: Microsoft documents delegated scopes for
user-context applications and RBAC for service-principal access.

EXPORT, BUILD and DEPLOY call the Power Platform API with the pipeline identity. The
identity is `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and either `AZURE_CLIENT_SECRET` or
workload identity federation (WIF). This supports WIF pipelines for CMR operations.
BUILD runs the local `ms app pack` command without credentials: the CLI otherwise
treats `CI=true` as requiring service-principal credentials even for this local
operation, so ALM4Dataverse disables that implicit mode only for the pack subprocess.
EXPORT and source mode also require Git and Git Credential Manager on the runner.
See Microsoft's [CMR deployment prerequisites and permissions](https://learn.microsoft.com/microsoft-365/copilot-managed-runtime/developer/apps/deploy-managed-apps-github-actions?view=o365-worldwide)
and [Power Platform API authentication and service-principal RBAC](https://learn.microsoft.com/power-platform/admin/programmability-authentication-v2).

## CMR runtime versions

`cmrCliVersion` accepts `''` or `'latest'` to select the npm `latest` tag,
`'prerelease'` to select the newest published prerelease, or an exact version such as
`'1.2.0'`. BUILD resolves floating selections and records the exact version in
`scriptDependencies.lock.json`. `cmrNodeVersion` accepts a major version or an exact
release; the installed runtime must be Node.js 24.11 or newer. CMR uses its own Node
runtime so it does not change `nodeVersion` for existing Code Apps.

In guided setup, `--reset--` removes the override and inherits the shared default.

## Deployment preflight

Before EXPORT, BUILD or DEPLOY changes anything, CMR configuration validation
checks the shared configuration rules, artifact metadata, cloud and deployment-mode
combinations, display names and connection-reference mappings. When
`requiresDataverse = $false`, deployment validation does not require a service-account
UPN, and Azure DevOps deployment and analysis stages skip Azure sign-in unless an
operation needs it, such as loading Key Vault secrets. GitLab deployment and analysis
jobs also sign in only when the target needs Azure or Dataverse; WIF uses the job's
`ALM_OIDC_TOKEN` materialized to `AZURE_FEDERATED_TOKEN_FILE`. Environment Analysis can also plan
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

- `requiresDataverse` is Boolean (see [Dataverse requirement](../setup/dataverse-requirement.md)) and CMR runtime version syntax is valid;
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
