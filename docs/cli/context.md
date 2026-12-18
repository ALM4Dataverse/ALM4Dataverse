# Context commands

Save, list, show and remove named target selectors for reuse.

A saved context is only a shorthand for a target selector. Plans and change sets always embed the resolved target, so applying a plan does not depend on the context still existing.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d context list` | Session | Not required | Not required | No | List saved targets. |
| `alm4d context remove` | Session | Not required | Not required | No | Remove a saved target. |
| `alm4d context show` | Session | Not required | Not required | No | Show a saved target. |
| `alm4d context use` | Session | Required | Not required | No | Save a target under a name. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d context list` | none | none |
| `alm4d context remove` | `<name>` (required): saved target name to remove. | none |
| `alm4d context show` | `<name>` (required): saved target name to show. | none |
| `alm4d context use` | `<name>` (required): name to save the resolved target under. | none (target selector options choose the target being saved). |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
