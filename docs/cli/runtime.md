# Runtime dependency commands

Show or update runtime dependency versions and remove overrides such as CLI tools, Node.js or PowerShell modules.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d runtime list` | Read | Required | Not required | No | Show runtime dependency versions. |
| `alm4d runtime remove` | Configuration | Required | Not required | Yes | Remove a runtime dependency override. |
| `alm4d runtime set` | Configuration | Required | Not required | Yes | Set a runtime dependency version. |
| `alm4d runtime show` | Read | Required | Not required | No | Show runtime dependency versions. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d runtime list` | none | none |
| `alm4d runtime remove` | none | --kind <value>, --name <value> |
| `alm4d runtime set` | none | --kind <value>, --name <value>, --version <value> |
| `alm4d runtime show` | none | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
