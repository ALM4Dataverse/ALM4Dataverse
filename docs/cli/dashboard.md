# Dashboard commands

Open the project dashboard interactively or return its current state as structured data.

`dashboard` and `dashboard open` launch an interactive process; use `dashboard snapshot` from scripts and agents.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d dashboard` | Read | Required | Required | No | Open the project dashboard for the selected target. |
| `alm4d dashboard open` | Read | Required | Required | No | Open the project dashboard in a separate PowerShell process. |
| `alm4d dashboard snapshot` | Read | Required | Required | No | Return the current project dashboard state. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d dashboard` | none | `--console` (switch): use the terminal dashboard instead of the browser dashboard. |
| `alm4d dashboard open` | none | `--console` (switch): use the terminal dashboard instead of the browser dashboard. |
| `alm4d dashboard snapshot` | none | `--branch <branch>`: limit the snapshot to one configured branch. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
