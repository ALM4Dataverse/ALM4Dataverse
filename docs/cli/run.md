# Run commands

List, show, watch, read logs for and cancel provider pipeline or workflow runs.

`run watch` returns one current state snapshot; automation loops should call `run show` or `run logs` explicitly. Cancelling a run is a planned action.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d run cancel` | Action | Required | Not required | Yes | Plan cancellation of a provider run. |
| `alm4d run list` | Read | Required | Required | No | List provider runs. |
| `alm4d run logs` | Read | Required | Required | No | Read provider run logs. |
| `alm4d run show` | Read | Required | Required | No | Show a provider run. |
| `alm4d run watch` | Read | Required | Required | No | Show the current state of a provider run. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d run cancel` | 1 required | none |
| `alm4d run list` | none | --branch <value>, --status <value> |
| `alm4d run logs` | 1 required | --follow, --job <value> |
| `alm4d run show` | 1 required | none |
| `alm4d run watch` | 1 required | --follow |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
