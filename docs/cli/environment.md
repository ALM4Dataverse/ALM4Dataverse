# Environment commands

Manage deployment environments, ordering, approval settings and scheduled analysis for a branch.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d environment add` | Configuration | Required | Not required | Yes | Add a deployment environment to a branch. |
| `alm4d environment list` | Read | Required | Not required | No | List configured environments. |
| `alm4d environment remove` | Configuration | Required | Not required | Yes | Remove a deployment environment. |
| `alm4d environment set` | Configuration | Required | Not required | Yes | Update an environment setting. |
| `alm4d environment show` | Read | Required | Not required | No | Show one environment. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d environment add` | 1 required | --branch <value>, --dataverse <value>, --order <int> |
| `alm4d environment list` | none | none |
| `alm4d environment remove` | 1 required | --branch <value> |
| `alm4d environment set` | 1 required | --approval-mode <value>, --branch <value>, --compare-schedule <on\|off>, --reviewer <value> (repeatable) |
| `alm4d environment show` | 1 required | --branch <value> |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
