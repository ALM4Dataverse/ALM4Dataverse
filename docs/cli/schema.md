# Schema commands

Return the machine-readable catalog of every implemented command, kind, target and authentication requirement, positional limit and option type.

Read the schema before generating scripts or agent calls instead of guessing flags.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d schema` | Session | Not required | Not required | No | Return the machine-readable command catalog. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d schema` | none | none (use the shared `--output json` or `--json` option for machine-readable output). |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
