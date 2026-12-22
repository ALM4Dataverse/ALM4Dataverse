# Tuning commands

Show or set build, export, versioning and import-timeout tuning values.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d tuning set` | Configuration | Required | Not required | Yes | Set build, export, versioning or timeout tuning. |
| `alm4d tuning show` | Read | Required | Not required | No | Show build, export and deployment tuning. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d tuning set` | none | `--version-default <major.minor>`: default `buildVersion` base. `--branch-version <branch=version>` (repeatable): branch-specific version base, for example `main=2.1`. `--export-parallel <on\|off>`, `--export-max-parallel <1-8>`: export parallelism. `--build-parallel <on\|off>`, `--build-max-parallel <1-8>`: build parallelism. `--version-collision-guard <on\|off>`: package version collision guard. `--import-timeout <seconds>`: `importTimeoutSeconds`. `--baseline <value>`: legacy `buildValidation.baselineRelease` selector. |
| `alm4d tuning show` | none | none |

`--export-max-parallel` and `--build-max-parallel` accept only `1` through `8`. Use
`alm4d data parallel set --max-parallel <1-8>` for declarative data jobs.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
