# Data commands

Manage configuration data entries that are exported as JSON folders, packaged by BUILD and deployed by DEPLOY, IMPORT and validation runs.

An entry can use table columns or a complete FetchXML query, but not both. Entries deploy in dependency order.

`alm4d data convert-cmt <schema-file>` converts a Configuration Migration Tool schema XML file into `data` entries. It reads the schema locally without connecting to Dataverse, importing packages, or changing record files. Selected fields become columns or FetchXML attributes, entity filters become FetchXML, and CMT `entityImportOrder`, `updateCompare`, `skipupdate` and `forcecreate` map to entry order, `matchOn`, `noUpdate` and `createOnly`. Converted entries use `onDelete = 'none'`. Tables already configured are skipped, and CMT relationships or `disableplugins` warnings are returned for manual review.

The CLI reaches the same conversion as guided setup, so automation can produce identical `data` entries without importing packages or changing record files. Pass the schema path as a positional argument; relative paths resolve from the current directory.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d data add` | Configuration | Required | Not required | Yes | Add a configuration data entry. |
| `alm4d data convert-cmt` | Configuration | Required | Not required | Yes | Convert a Configuration Migration Tool schema into data entries. |
| `alm4d data list` | Read | Required | Not required | No | List data entries. |
| `alm4d data remove` | Configuration | Required | Not required | Yes | Remove a configuration data entry. |
| `alm4d data set` | Configuration | Required | Not required | Yes | Update a configuration data entry. |
| `alm4d data show` | Read | Required | Not required | No | Show a data entry. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d data add` | 1 required | --active-only <on\|off>, --columns <value> (repeatable), --create-only <on\|off>, --depends-on <value> (repeatable), --exclude-columns <value> (repeatable), --fetch-xml <value>, --no-create <on\|off>, --no-update <on\|off>, --order-by <value>, --path <value>, --table <value>, --top <int>, --upsert <on\|off> |
| `alm4d data convert-cmt` | 1 required (CMT schema XML file path, resolved from the current directory) | none |
| `alm4d data list` | none | none |
| `alm4d data remove` | 1 required | none |
| `alm4d data set` | 1 required | --active-only <on\|off>, --columns <value> (repeatable), --create-only <on\|off>, --depends-on <value> (repeatable), --exclude-columns <value> (repeatable), --fetch-xml <value>, --no-create <on\|off>, --no-update <on\|off>, --order-by <value>, --path <value>, --table <value>, --top <int>, --upsert <on\|off> |
| `alm4d data show` | 1 required | none |

## Shared Options And Behavior

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`, `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`, or `--context <name>`. See [targets](overview.md#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`. JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation. Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation. Pass `--change-set <name>` to stage several configuration or action intents for review with `change-set plan` and `change-set apply`.
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse version profile and reject unsupported versions or features with `version_profile_unsupported` or `feature_unsupported`. See [version compatibility](overview.md#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage, `alm4d schema --output json` for the complete catalog, or read [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
