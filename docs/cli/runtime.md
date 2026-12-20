# Runtime dependency commands

Show or update runtime dependency versions and remove overrides such as CLI tools, Node.js or PowerShell modules.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d runtime list` | Read | Required | Not required | No | Show runtime dependency versions. |
| `alm4d runtime remove` | Configuration | Required | Not required | Yes | Remove a runtime dependency override. |
| `alm4d runtime set` | Configuration | Required | Not required | Yes | Set a runtime dependency version. |
| `alm4d runtime show` | Read | Required | Not required | No | Show runtime dependency versions. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d runtime list` | none | none |
| `alm4d runtime remove` | none | `--kind <kind>` (required): runtime dependency kind. Allowed values: `pac`, `node`, `azure-cli`, `bicep`, `terraform`, `fabric`, `script`, `nuget`. `--kind fabric` removes the `fabricCliVersion` override. `--name <name>` (required for `script` and `nuget`): dependency name to remove. |
| `alm4d runtime set` | none | `--kind <kind>` (required): runtime dependency kind, same allowed values as `runtime remove`. `--name <name>` (required for `script` and `nuget`): dependency name. `--version <value>` (required): version or selector for the dependency. For `--kind fabric`, use an exact version, `prerelease`, or an empty value for the latest stable release. |
| `alm4d runtime show` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
