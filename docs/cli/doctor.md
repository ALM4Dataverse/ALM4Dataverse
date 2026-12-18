# Doctor commands

Check local tools, provider authentication, configuration, provider readiness and PAC availability in one read-only report.

A doctor finding is a readiness result, not an exit failure. Inspect `data.healthy` and the findings table.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d doctor` | Read | Not required | Not required | No | Check tools, authentication and configuration. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d doctor` | none | `--scope <areas>`: comma-separated areas to check. Areas: `tools`, `auth`, `config`, `provider`, `dataverse`; default `all`. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
