# Solution commands

Manage solution processing order, deployment options and component mappings under each solution.

Component mappings belong to their parent solution. Use `solution mapping add` with either package file/folder mappings or build commands.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d solution add` | Configuration | Required | Not required | Yes | Add a solution to process. |
| `alm4d solution list` | Read | Required | Not required | No | List solutions in order. |
| `alm4d solution mapping add` | Configuration | Required | Not required | Yes | Add a component mapping to a solution. |
| `alm4d solution mapping list` | Read | Required | Not required | No | List mappings for a solution. |
| `alm4d solution mapping remove` | Configuration | Required | Not required | Yes | Remove a component mapping. |
| `alm4d solution mapping set` | Configuration | Required | Not required | Yes | Update a component mapping. |
| `alm4d solution mapping show` | Read | Required | Not required | No | Show a solution mapping. |
| `alm4d solution move` | Configuration | Required | Not required | Yes | Move a solution in dependency order. |
| `alm4d solution remove` | Configuration | Required | Not required | Yes | Remove a solution. |
| `alm4d solution set` | Configuration | Required | Not required | Yes | Update a solution. |
| `alm4d solution show` | Read | Required | Not required | No | Show one solution. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d solution add` | 1 required | --check <on\|off>, --code-app <value> (repeatable), --code-site <value> (repeatable), --folder <value>, --publish-method <value>, --service-account-key <value>, --unmanaged <on\|off> |
| `alm4d solution list` | none | none |
| `alm4d solution mapping add` | 1 required | --build-arguments <value> (repeatable), --build-executable <value>, --build-name <value>, --build-parallel <on\|off>, --build-working-directory <value>, --destination <value>, --source <value>, --type <value> |
| `alm4d solution mapping list` | 1 required | none |
| `alm4d solution mapping remove` | 1 required | --source <value> |
| `alm4d solution mapping set` | 1 required | --build-arguments <value> (repeatable), --build-executable <value>, --build-name <value>, --build-parallel <on\|off>, --build-working-directory <value>, --destination <value>, --source <value>, --type <value> |
| `alm4d solution mapping show` | 1 to 2 | none |
| `alm4d solution move` | 1 required | --after <value>, --before <value>, --index <int> |
| `alm4d solution remove` | 1 required | none |
| `alm4d solution set` | 1 required | --check <on\|off>, --code-app <value> (repeatable), --code-site <value> (repeatable), --folder <value>, --publish-method <value>, --service-account-key <value>, --unmanaged <on\|off> |
| `alm4d solution show` | 1 required | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
