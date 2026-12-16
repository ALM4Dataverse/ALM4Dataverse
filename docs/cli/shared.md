# Shared source commands

Show or set the shared ALM4Dataverse repository and ref, or plan shared repository updates and history backups.

`shared update` and `shared history backup` currently produce blocked plans. Use setup or APPLY-CONFIG for caller regeneration and shared history changes.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d shared history backup` | Action | Required | Not required | Yes | Plan a backup of shared repository history. |
| `alm4d shared show` | Read | Required | Not required | No | Show the configured shared workflow source. |
| `alm4d shared source set` | Configuration | Required | Not required | Yes | Set the shared workflow repository and ref. |
| `alm4d shared update` | Action | Required | Not required | Yes | Plan an update of the shared repository. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d shared history backup` | none | --branch <value> |
| `alm4d shared show` | none | none |
| `alm4d shared source set` | none | none |
| `alm4d shared update` | none | --backup <on\|off>, --strategy <value> |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
