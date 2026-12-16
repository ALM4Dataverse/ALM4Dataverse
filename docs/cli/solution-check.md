# Solution Checker commands

Show or update PAC Solution Checker settings applied during BUILD.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d solution-check set` | Configuration | Required | Not required | Yes | Update Solution Checker settings. |
| `alm4d solution-check show` | Read | Required | Not required | No | Show Solution Checker settings. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d solution-check set` | none | `--enabled <on\|off>`: enable or disable Solution Checker. `--geo <region>`: PAC checker geography such as `Europe`, `UnitedStates` or `Japan`. `--fail-threshold <severity>`: minimum severity that fails BUILD: `Critical` (default), `High`, `Medium`, `Low` or `Informational`. `--rule-set <value>`: rule set name, GUID or `none` to omit the rule-set option. `--max-parallel <int>`: maximum solutions checked at once (default `4`). `--excluded-file <glob>` (repeatable): exclusion pattern. |
| `alm4d solution-check show` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
