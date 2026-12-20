# Asset commands

Manage extra deployment asset paths copied into build artifacts.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d asset add` | Configuration | Required | Not required | Yes | Add a deployment asset path. |
| `alm4d asset list` | Read | Required | Not required | No | List deployment assets. |
| `alm4d asset remove` | Configuration | Required | Not required | Yes | Remove a deployment asset path. |
| `alm4d asset show` | Read | Required | Not required | No | Show a deployment asset. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d asset add` | `<path>` (required): repository-relative asset path to add. | none |
| `alm4d asset list` | none | none |
| `alm4d asset remove` | `<path>` (required): configured asset path to remove. | none |
| `alm4d asset show` | `<path>` (required): configured asset path to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
