# Configuration commands

Inspect, validate, diff, explain and classify the settings in `alm-config.psd1` without editing them.

Unknown and preserved keys stay visible. Validation is client-side and does not replace provider or Dataverse checks performed during plan and apply.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d config diff` | Read | Required | Not required | No | Show uncommitted configuration changes. |
| `alm4d config explain` | Read | Required | Not required | No | Explain one configuration key. |
| `alm4d config ownership` | Read | Required | Not required | No | Classify configured and unknown keys. |
| `alm4d config show` | Read | Required | Not required | No | Show alm-config.psd1 values. |
| `alm4d config validate` | Read | Required | Not required | No | Validate the configuration. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d config diff` | none | none |
| `alm4d config explain` | 1 required | none |
| `alm4d config ownership` | 0 to 1 optional | none |
| `alm4d config show` | none | --effective |
| `alm4d config validate` | none | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
