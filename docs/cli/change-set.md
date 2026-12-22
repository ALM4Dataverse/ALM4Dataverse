# Change set commands

Group related configuration or day-2 action intents under one name, then plan and apply them together.

Configuration and action intents cannot be mixed in the same change set. A successful apply closes the name; start a new change set for further work.

Use `change-set apply` only if automatic replanning is acceptable. To enforce review of a particular proposal, inspect the plan, retain its ID and [apply that ID](apply.md). A stale plan requires a new decision. See the [worked example](agents.md).

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d change-set apply` | Lifecycle | Not required | Not required | Yes | Apply the plan for a change set, computing one when needed. |
| `alm4d change-set list` | Lifecycle | Not required | Not required | No | List staged change sets. |
| `alm4d change-set plan` | Lifecycle | Not required | Not required | No | Compute or reuse the reviewable plan for a change set. |
| `alm4d change-set remove` | Lifecycle | Not required | Not required | No | Discard a staged change set. |
| `alm4d change-set show` | Lifecycle | Not required | Not required | No | Show a staged change set. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d change-set apply` | `<change-set-name>` (required): staged change set to apply. | `--resume` (switch): continue a partially applied plan by retrying safe failed actions. |
| `alm4d change-set list` | none | none |
| `alm4d change-set plan` | `<change-set-name>` (required): staged change set to plan. | none |
| `alm4d change-set remove` | `<change-set-name>` (required): staged change set to discard. | none |
| `alm4d change-set show` | `<change-set-name>` (required): staged change set to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
