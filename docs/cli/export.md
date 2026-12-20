# EXPORT commands

Request an EXPORT operation that downloads solutions, configuration data and metadata from the development environment.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d export request` | Action | Required | Not required | Yes | Plan an EXPORT operation. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d export request` | none | `--branch <branch>`: branch to export from; defaults to the target's checked-out branch and is required when the target has no branch. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
