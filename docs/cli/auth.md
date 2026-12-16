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
| `alm4d auth login` | none | --method <value>, --provider <value> |
| `alm4d auth logout` | none | --provider <value> |
| `alm4d auth status` | none | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
