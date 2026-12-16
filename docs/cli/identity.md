# Identity commands

Create, register, update, bind and remove Microsoft Entra application identities and rotate client secrets.

Secret rotation is a planned action. Avoid passing secret values on a command line; use the secret input options where available.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d identity add` | Configuration | Required | Not required | Yes | Create or register an application identity. |
| `alm4d identity bind` | Configuration | Required | Not required | Yes | Bind an identity to an environment. |
| `alm4d identity list` | Read | Required | Not required | No | List identities from Microsoft Entra. |
| `alm4d identity remove` | Configuration | Required | Not required | Yes | Remove an identity. |
| `alm4d identity secret rotate` | Configuration | Required | Not required | Yes | Rotate an application client secret. |
| `alm4d identity set` | Configuration | Required | Not required | Yes | Update an identity. |
| `alm4d identity show` | Read | Required | Not required | No | Show an identity. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d identity add` | 1 required | --app-id <value>, --auth <value>, --tenant <value> |
| `alm4d identity bind` | 1 required | --environment <value>, --service-account <value>, --service-account-business-unit <value> |
| `alm4d identity list` | none | none |
| `alm4d identity remove` | 1 required | none |
| `alm4d identity secret rotate` | 1 required | --environment <value> |
| `alm4d identity set` | 1 required | --app-id <value>, --auth <value>, --tenant <value> |
| `alm4d identity show` | 1 required | none |

## Shared Options And Behavior

- **Service account business unit.** `identity bind --service-account-business-unit <value>` stores the optional Dataverse business unit name for the environment's service account in provider environment state. Use an empty value for the root business unit. Guided setup uses the stored value to create or move the Dataverse service-account user and assign the System Administrator role from that business unit.

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
