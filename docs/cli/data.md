# Data commands

Manage configuration data entries that are exported as JSON folders, packaged by BUILD and deployed by DEPLOY, IMPORT and validation runs.

An entry can use table columns or a complete FetchXML query, but not both. Entries deploy in dependency order. `--depends-on` accepts `data:<entry-name>`, a bare entry name, `phase:<name>`, `module:<path>`, `sharepoint:<name>`, `codeSite:<path>`, `classicSite:<name>`, `cmrApp:<key>`, `hook:<name>`, `solution:<name>`, `solution:*` and collection wildcards such as `data:*`. The CLI rejects empty, unknown, self-referential and cyclic dependencies before writing the configuration.

Declarative data jobs run concurrently only when entries declare `dependsOn`. Configure the maximum with `alm4d data parallel set --max-parallel <1-8>`; the default is `2`. `maxParallel = 1` forces sequential jobs.

`alm4d data convert-cmt <schema-file>` converts a Configuration Migration Tool schema XML file into `data` entries. It reads the schema locally without connecting to Dataverse, importing packages, or changing record files. Selected fields become columns or FetchXML attributes, entity filters become FetchXML, and CMT `entityImportOrder`, `updateCompare`, `skipupdate` and `forcecreate` map to entry order, `matchOn`, `noUpdate` and `createOnly`. Converted entries use `onDelete = 'none'`. Tables already configured are skipped, and CMT relationships or `disableplugins` warnings are returned for manual review.

The CLI reaches the same conversion as guided setup, so automation can produce identical `data` entries without importing packages or changing record files. Pass the schema path as a positional argument; relative paths resolve from the current directory.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d data add` | Configuration | Required | Not required | Yes | Add a configuration data entry. |
| `alm4d data convert-cmt` | Configuration | Required | Not required | Yes | Convert a Configuration Migration Tool schema into data entries. |
| `alm4d data list` | Read | Required | Not required | No | List data entries. |
| `alm4d data parallel set` | Configuration | Required | Not required | Yes | Set the maximum concurrent declarative data jobs. |
| `alm4d data parallel show` | Read | Required | Not required | No | Show declarative data job parallelism. |
| `alm4d data remove` | Configuration | Required | Not required | Yes | Remove a configuration data entry. |
| `alm4d data set` | Configuration | Required | Not required | Yes | Update a configuration data entry. |
| `alm4d data show` | Read | Required | Not required | No | Show a data entry. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d data add` | `<entry-name>` (required): name for the data entry; used as the default table name when it looks like a logical table name (`prefix_name`). | `--table <name>`: logical table name; required for add when `<entry-name>` is not a logical table name. `--path <path>`: data folder relative to the repository root. `--columns <name>` (repeatable) and `--exclude-columns <name>` (repeatable): exported columns. `--fetch-xml <xml>`: complete FetchXML query. `--depends-on <reference>` (repeatable): deployment step or phase references, for example `data:orders`, `phase:postImport` or `solution:*`. `--upsert <on\|off>`, `--create-only <on\|off>`, `--no-update <on\|off>`, `--no-create <on\|off>`: deployment behavior. `--active-only <on\|off>`: export active rows only. `--order-by <value>` and `--top <int>`: export ordering and row limit. |
| `alm4d data convert-cmt` | `<schema-file>` (required): Configuration Migration Tool schema XML file path, resolved from the current directory. | none |
| `alm4d data list` | none | none |
| `alm4d data parallel set` | none | `--max-parallel <1-8>` (required): maximum concurrent data jobs. `1` runs every job sequentially. |
| `alm4d data parallel show` | none | none |
| `alm4d data remove` | `<entry-name>` (required): data entry name or table name to remove. | none |
| `alm4d data set` | `<entry-name>` (required): data entry name or table name to update. | Same options as `data add`; only supplied properties change. |
| `alm4d data show` | `<entry-name>` (required): data entry name or table name to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
