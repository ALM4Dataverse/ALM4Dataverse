# Plan commands

Inspect, diff, export and import immutable plans produced by change sets and staged actions.

Plans are tied to the CLI version, target snapshot and configuration digest. The
configuration digest is a fingerprint of the `alm-config.psd1` contents; if the
configuration, source snapshot, CLI version or branch state changes, the plan becomes
stale and must be reviewed and replanned. Imported local plans require an explicit
matching target when applied.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d plan diff` | Lifecycle | Not required | Not required | No | Show a plan with file diffs. |
| `alm4d plan export` | Lifecycle | Not required | Not required | No | Write a portable plan bundle. |
| `alm4d plan import` | Lifecycle | Not required | Not required | No | Import a portable plan bundle. |
| `alm4d plan list` | Lifecycle | Not required | Not required | No | List plans. |
| `alm4d plan show` | Lifecycle | Not required | Not required | No | Show a plan. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d plan diff` | `<plan-id>` (required): plan ID to show with file diffs. | none |
| `alm4d plan export` | `<plan-id>` (required): plan ID to export. | `--file <path>` (required): destination path for the portable plan bundle. |
| `alm4d plan import` | none | `--file <path>` (required): path to the portable plan bundle to import. |
| `alm4d plan list` | none | none |
| `alm4d plan show` | `<plan-id>` (required): plan ID to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
