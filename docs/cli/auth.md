# Authentication commands

Inspect provider sign-in sessions and start or end GitHub CLI and Azure CLI sign-in.

Interactive sign-in commands call `gh auth login` or `az login`. Unattended automation should pass provider tokens through the environment instead of invoking these commands.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d auth login` | Session | Not required | Not required | No | Sign in to a provider CLI. |
| `alm4d auth logout` | Session | Not required | Not required | No | Sign out of a provider CLI. |
| `alm4d auth status` | Session | Not required | Not required | No | Show available provider sessions. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d auth login` | none | `--provider <github\|azdo>` (default `github`): provider CLI to sign in to. `--method <value>`: GitHub sign-in method; `browser` (default) requests browser-based sign-in with `gh auth login --web`, another value lets the CLI use its default flow. Ignored for Azure DevOps (`az login`). |
| `alm4d auth logout` | none | `--provider <github\|azdo>` (default `github`): provider CLI to sign out of. |
| `alm4d auth status` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
