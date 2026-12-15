# Dynamics 365 app commands

Manage Dynamics 365 app installation and minimum-version requirements in the configuration.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d d365-app add` | Configuration | Required | Not required | Yes | Add a Dynamics 365 app requirement. |
| `alm4d d365-app list` | Read | Required | Not required | No | List Dynamics 365 apps. |
| `alm4d d365-app remove` | Configuration | Required | Not required | Yes | Remove a Dynamics 365 app requirement. |
| `alm4d d365-app set` | Configuration | Required | Not required | Yes | Update a Dynamics 365 app requirement. |
| `alm4d d365-app show` | Read | Required | Not required | No | Show a Dynamics 365 app. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d d365-app add` | 1 required | --minimum-version <value> |
| `alm4d d365-app list` | none | none |
| `alm4d d365-app remove` | 1 required | none |
| `alm4d d365-app set` | 1 required | --minimum-version <value> |
| `alm4d d365-app show` | 1 required | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
