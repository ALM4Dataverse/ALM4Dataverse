# Version commands

Show CLI and core versions, inspect a target compatibility profile and pin the shared ALM4Dataverse version to a supported release tag or commit.

`version pin` changes only `alm-config.psd1`; regenerate and publish generated workflow and pipeline files with `setup --apply-config`. Moving branch names are rejected for pinning.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d version` | Session | Not required | Not required | No | Show CLI, core and schema versions. |
| `alm4d version pin` | Configuration | Required | Not required | Yes | Pin the shared ALM4Dataverse version to a release tag or commit SHA. |
| `alm4d version status` | Read | Required | Not required | No | Show the target version profile, moving-branch status and pin choices. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d version` | none | none |
| `alm4d version pin` | `<version-or-commit>` (required): supported release tag or 40-character commit SHA. Moving branch names are rejected. | none |
| `alm4d version status` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
