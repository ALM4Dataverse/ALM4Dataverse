# Apply commands

Execute an immutable plan that was reviewed, imported or left partial. Apply revalidates the plan target and records every action result.

Use `--resume` only for a plan whose earlier apply stopped with retryable failed actions. Investigate `unconfirmed` actions before retrying anything.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d apply` | Lifecycle | Not required | Not required | Yes | Execute an immutable plan. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d apply` | `<plan-id>` (required): ID of the immutable plan to execute. | `--resume` (switch): continue a partially applied plan by retrying safe failed actions. Investigate `unconfirmed` actions first. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
