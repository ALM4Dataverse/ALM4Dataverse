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
| `alm4d context remove` | 1 required | none |
| `alm4d context show` | 1 required | none |
| `alm4d context use` | 1 required | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
