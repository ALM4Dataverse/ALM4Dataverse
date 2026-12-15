# Change set commands

Group related configuration or day-2 action intents under one name, then plan and apply them together.

Configuration and action intents cannot be mixed in the same change set. A successful apply closes the name; start a new change set for further work.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d change-set apply` | Lifecycle | Not required | Not required | Yes | Apply the plan for a change set, computing one when needed. |
| `alm4d change-set list` | Lifecycle | Not required | Not required | No | List staged change sets. |
| `alm4d change-set plan` | Lifecycle | Not required | Not required | No | Compute or reuse the reviewable plan for a change set. |
| `alm4d change-set remove` | Lifecycle | Not required | Not required | No | Discard a staged change set. |
| `alm4d change-set show` | Lifecycle | Not required | Not required | No | Show a staged change set. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d change-set apply` | 1 required | --resume |
| `alm4d change-set list` | none | none |
| `alm4d change-set plan` | 1 required | none |
| `alm4d change-set remove` | 1 required | none |
| `alm4d change-set show` | 1 required | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
