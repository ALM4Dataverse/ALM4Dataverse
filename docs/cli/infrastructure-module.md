# Infrastructure module commands

Manage Bicep and Terraform deployment modules configured for the repository.

Each module sets its type, repository path and explicit deployment scope. BUILD packages module paths automatically.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d infrastructure-module add` | Configuration | Required | Not required | Yes | Add a Bicep or Terraform module. |
| `alm4d infrastructure-module list` | Read | Required | Not required | No | List infrastructure modules. |
| `alm4d infrastructure-module remove` | Configuration | Required | Not required | Yes | Remove an infrastructure module. |
| `alm4d infrastructure-module set` | Configuration | Required | Not required | Yes | Update an infrastructure module. |
| `alm4d infrastructure-module show` | Read | Required | Not required | No | Show an infrastructure module. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d infrastructure-module add` | 1 required | --parameters-json <value>, --resource-group <value>, --scope-type <value>, --subscription-id <value>, --type <value> |
| `alm4d infrastructure-module list` | none | none |
| `alm4d infrastructure-module remove` | 1 required | none |
| `alm4d infrastructure-module set` | 1 required | --parameters-json <value>, --resource-group <value>, --scope-type <value>, --subscription-id <value>, --type <value> |
| `alm4d infrastructure-module show` | 1 required | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
