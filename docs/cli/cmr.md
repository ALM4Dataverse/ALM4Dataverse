# CMR app commands

Manage Copilot Managed Runtime (CMR) app entries in the configuration, including per-environment connection-reference overrides, app settings overrides and configuration files.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d cmr add` | Configuration | Required | Not required | Yes | Add a CMR app entry. |
| `alm4d cmr list` | Read | Required | Not required | No | List CMR apps. |
| `alm4d cmr remove` | Configuration | Required | Not required | Yes | Remove a CMR app entry. |
| `alm4d cmr set` | Configuration | Required | Not required | Yes | Update a CMR app entry. |
| `alm4d cmr show` | Read | Required | Not required | No | Show a CMR app entry. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d cmr add` | `<key>` (required): stable app key naming `cmr-apps/<key>` and `CMR_CONNECTION_REF_<key>`. | `--source-name-pattern <regex>`: case-insensitive DEV app display-name pattern. `--display-name <template>`: target display-name template supporting `$(ENV_VAR)` placeholders. `--deployment-mode <artifact\|source>`: deployment mode (default `artifact`). `--connection-reference-overrides-json <json>`: JSON object keyed by connection reference name. `--app-settings-json <json>`: JSON object of `ms.config.json` `appSettings` overrides. `--role-assignments-json <json>`: JSON array of role assignment rules. `--configuration-file <path[=buildPath]>`: repeat to declare app configuration files whose placeholders resolve at DEPLOY. `--depends-on <reference>` (repeatable): deployment steps or phases the app waits for. |
| `alm4d cmr list` | none | none |
| `alm4d cmr remove` | `<key>` (required): configured app key to remove. | none |
| `alm4d cmr set` | `<key>` (required): configured app key to update. | `--source-name-pattern`, `--display-name`, `--deployment-mode`, `--connection-reference-overrides-json`, `--app-settings-json`, `--role-assignments-json`, `--configuration-file` and `--depends-on`: replace only the supplied properties. An empty string or `{}`/`[]` removes the supplied optional property. |
| `alm4d cmr show` | `<key>` (required): configured app key to show. | none |

Connection-reference overrides can change only existing source connection-reference metadata permitted by CMR: `authenticationType`, connector `allowedActions` and existing `dataSets` dataset/data-source metadata fields. Connector `id`, `displayName`, `dataSources` and `sharedConnectionId` are fixed. Values may use `$(ENV_VAR)` and filtered placeholders.

`configurationFiles` entries use a source-relative path, optionally with a build-output path after `=`, for example `public/appsettings.json=appsettings.json`. In source mode the source path cannot be inside the app's build output.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help. The full configuration contract is in
[Copilot Managed Runtime Apps](../usage/copilot-managed-runtime-apps.md)
and [Connection references](../usage/copilot-managed-runtime-apps.md#connection-references).

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
