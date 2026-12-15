# Provider value commands

List provider variables and secret names for an environment, or set and remove provider values.

Never pass a secret value as a command-line argument. Use `--secret-file <path>` or `--secret-stdin` with `value set --secret`. Secret inputs stay in the local secret store only until the plan succeeds or the change set is removed.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d value list` | Read | Required | Required | No | List provider values for an environment. |
| `alm4d value set` | Configuration | Required | Not required | Yes | Set a provider variable or secret. |
| `alm4d value unset` | Configuration | Required | Not required | Yes | Remove a provider variable or secret. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d value list` | none | --environment <value> |
| `alm4d value set` | 1 required | --environment <value>, --secret, --secret-file <value>, --secret-stdin, --value <value> |
| `alm4d value unset` | 1 required | --environment <value> |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
