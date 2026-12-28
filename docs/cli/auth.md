# Authentication commands

Inspect platform sign-in sessions and start or end GitHub CLI, Azure CLI and GitLab CLI sign-in.

Interactive sign-in commands call `gh auth login`, `az login` or `glab auth login`. Unattended automation should pass GitHub, Azure DevOps or GitLab tokens through the environment instead of invoking these commands. GitLab reads `GITLAB_TOKEN`, `GL_TOKEN`, `GITLAB_PAT` or `CI_JOB_TOKEN`.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d auth login` | Session | Not required | Not required | No | Sign in to the GitHub, Azure DevOps or GitLab CLI. |
| `alm4d auth logout` | Session | Not required | Not required | No | Sign out of the GitHub, Azure DevOps or GitLab CLI. |
| `alm4d auth status` | Session | Not required | Not required | No | Show available platform sessions. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d auth login` | none | `--provider <github\|azdo\|gitlab>` (default `github`): platform CLI to sign in to. `--method <value>`: GitHub sign-in method; `browser` (default) requests browser-based sign-in with `gh auth login --web`, another value lets the CLI use its default flow. For GitLab, `browser` requests `glab auth login --web`. Ignored for Azure DevOps (`az login`). |
| `alm4d auth logout` | none | `--provider <github\|azdo\|gitlab>` (default `github`): platform CLI to sign out of. |
| `alm4d auth status` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
