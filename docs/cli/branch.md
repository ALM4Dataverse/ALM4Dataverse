# Branch commands

Manage the branch mappings in `alm-config.psd1`, including each branch development, deployment and scheduled-analysis environments and BUILD validation settings.

Use `branch add` and `branch set` with the nested option names for development, deployment and build-validation settings. Use `environment` commands for per-environment details.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d branch add` | Configuration | Required | Not required | Yes | Add a branch mapping. |
| `alm4d branch list` | Read | Required | Not required | No | List configured branches. |
| `alm4d branch remove` | Configuration | Required | Not required | Yes | Remove a branch mapping. |
| `alm4d branch set` | Configuration | Required | Not required | Yes | Update a branch mapping. |
| `alm4d branch show` | Read | Required | Not required | No | Show one branch. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d branch add` | 1 required | --baseline <value>, --build-environment <value>, --build-validation <on\|off>, --dev <value>, --environment <value> (repeatable), --scheduled-analysis <value> (repeatable) |
| `alm4d branch list` | none | none |
| `alm4d branch remove` | 1 required | none |
| `alm4d branch set` | 1 required | --baseline <value>, --build-environment <value>, --build-validation <on\|off>, --dev <value>, --environment <value> (repeatable), --scheduled-analysis <value> (repeatable) |
| `alm4d branch show` | 1 required | --branch <value> |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
