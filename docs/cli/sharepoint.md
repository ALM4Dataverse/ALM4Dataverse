# SharePoint PnP commands

Manage SharePoint PnP provisioning template sets used for deployment.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d sharepoint add` | Configuration | Required | Not required | Yes | Add a SharePoint PnP template set. |
| `alm4d sharepoint list` | Read | Required | Not required | No | List SharePoint PnP sets. |
| `alm4d sharepoint remove` | Configuration | Required | Not required | Yes | Remove a SharePoint PnP template set. |
| `alm4d sharepoint set` | Configuration | Required | Not required | Yes | Update a SharePoint PnP template set. |
| `alm4d sharepoint show` | Read | Required | Not required | No | Show a SharePoint PnP set. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d sharepoint add` | 1 required | --export <on\|off>, --path <value>, --site-url-env <value> |
| `alm4d sharepoint list` | none | none |
| `alm4d sharepoint remove` | 1 required | none |
| `alm4d sharepoint set` | 1 required | --export <on\|off>, --path <value>, --site-url-env <value> |
| `alm4d sharepoint show` | 1 required | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
