# Plan commands

Inspect, diff, export and import immutable plans produced by change sets and staged actions.

Plans are tied to the CLI version, target snapshot and configuration digest. Imported local plans require an explicit matching target when applied.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d plan diff` | Lifecycle | Not required | Not required | No | Show a plan with file diffs. |
| `alm4d plan export` | Lifecycle | Not required | Not required | No | Write a portable plan bundle. |
| `alm4d plan import` | Lifecycle | Not required | Not required | No | Import a portable plan bundle. |
| `alm4d plan list` | Lifecycle | Not required | Not required | No | List plans. |
| `alm4d plan show` | Lifecycle | Not required | Not required | No | Show a plan. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d plan diff` | 1 required | none |
| `alm4d plan export` | 1 required | --file <value> |
| `alm4d plan import` | none | --file <value> |
| `alm4d plan list` | none | none |
| `alm4d plan show` | 1 required | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
