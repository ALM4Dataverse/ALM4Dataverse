# Dynamics 365 app commands

Manage Dynamics 365 app installation and minimum-version requirements in the configuration.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d d365-app add` | Configuration | Required | Not required | Yes | Add a Dynamics 365 app requirement. |
| `alm4d d365-app list` | Read | Required | Not required | No | List Dynamics 365 apps. |
| `alm4d d365-app remove` | Configuration | Required | Not required | Yes | Remove a Dynamics 365 app requirement. |
| `alm4d d365-app set` | Configuration | Required | Not required | Yes | Update a Dynamics 365 app requirement. |
| `alm4d d365-app show` | Read | Required | Not required | No | Show a Dynamics 365 app. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d d365-app add` | `<uniqueName>` (required): Dynamics 365 app package unique name. | `--minimum-version <version>`: optional minimum version with two to four numeric parts, for example `1.0.0.4`. |
| `alm4d d365-app list` | none | none |
| `alm4d d365-app remove` | `<uniqueName>` (required): configured app package unique name to remove. | none |
| `alm4d d365-app set` | `<uniqueName>` (required): configured app package unique name to update. | `--minimum-version <version>`: update the minimum version. |
| `alm4d d365-app show` | `<uniqueName>` (required): configured app package unique name to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
