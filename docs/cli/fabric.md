# Fabric commands

Manage workspace-scoped Power BI and Fabric items used for deployment.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d fabric add` | Configuration | Required | Not required | Yes | Add a Power BI and Fabric workspace. |
| `alm4d fabric list` | Read | Required | Not required | No | List Power BI and Fabric workspaces. |
| `alm4d fabric remove` | Configuration | Required | Not required | Yes | Remove a Power BI and Fabric workspace. |
| `alm4d fabric set` | Configuration | Required | Not required | Yes | Update a Power BI and Fabric workspace. |
| `alm4d fabric show` | Read | Required | Not required | No | Show a Power BI and Fabric workspace. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d fabric add` | `<name>` (required): unique Fabric workspace label. | `--path <path>` (required): repository-relative folder containing `<item>.<Type>` folders. `--workspace-id-env <variable>` (required): environment variable holding the target workspace GUID. `--item-types <type>...`: Fabric item types in deployment scope. `--parameter-file <path>`: parameter file relative to the workspace folder. `--unpublish <on\|off>`: remove orphaned workspace items during deployment (default off; requires item types). |
| `alm4d fabric list` | none | none |
| `alm4d fabric remove` | `<name>` (required): configured workspace label to remove. | none |
| `alm4d fabric set` | `<name>` (required): configured workspace label to update. | `--path <path>`, `--workspace-id-env <variable>`, `--item-types <type>...`, `--parameter-file <path>`, `--unpublish <on\|off>`: update supplied properties only. |
| `alm4d fabric show` | `<name>` (required): configured workspace label to show. | none |

Use `alm4d runtime set --kind fabric --version <version>` to set
`fabricCliVersion`. Workspace GUIDs and `$ENV:` parameter values remain platform
variables for each target environment and are not stored by these commands.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
- [Power BI and Fabric workspaces setup guide](../usage/powerbi-fabric.md)
