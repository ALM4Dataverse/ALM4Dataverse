# Result commands

List and inspect recorded apply results and their per-action outcomes.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d result list` | Lifecycle | Not required | Not required | No | List apply results. |
| `alm4d result show` | Lifecycle | Not required | Not required | No | Show an apply result. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d result list` | none | none |
| `alm4d result show` | `<result-id>` (required): apply result ID, for example `res_...`. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
