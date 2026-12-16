# Dashboard commands

Open the project dashboard interactively or return its current state as structured data.

`dashboard` and `dashboard open` launch an interactive process; use `dashboard snapshot` from scripts and agents.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d dashboard` | Read | Required | Required | No | Open the project dashboard for the selected target. |
| `alm4d dashboard open` | Read | Required | Required | No | Open the project dashboard in a separate PowerShell process. |
| `alm4d dashboard snapshot` | Read | Required | Required | No | Return the current project dashboard state. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d dashboard` | none | --console |
| `alm4d dashboard open` | none | --console |
| `alm4d dashboard snapshot` | none | --branch <value> |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
