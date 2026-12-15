# Classic Power Pages commands

Manage classic Power Pages sites downloaded and uploaded by EXPORT and DEPLOY.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d classic-pages add` | Configuration | Required | Not required | Yes | Add a classic Power Pages site. |
| `alm4d classic-pages list` | Read | Required | Not required | No | List classic Power Pages sites. |
| `alm4d classic-pages remove` | Configuration | Required | Not required | Yes | Remove a classic Power Pages site. |
| `alm4d classic-pages set` | Configuration | Required | Not required | Yes | Update a classic Power Pages site. |
| `alm4d classic-pages show` | Read | Required | Not required | No | Show a classic Power Pages site. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d classic-pages add` | 1 required | --model-version <value>, --path <value>, --website-id <value> |
| `alm4d classic-pages list` | none | none |
| `alm4d classic-pages remove` | 1 required | none |
| `alm4d classic-pages set` | 1 required | --model-version <value>, --path <value>, --website-id <value> |
| `alm4d classic-pages show` | 1 required | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
