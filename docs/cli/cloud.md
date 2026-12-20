# Cloud commands

Show or set the Microsoft cloud used for Power Platform and Dataverse endpoints.

The cloud affects authentication authorities, API URLs and deployment endpoints. Public is the default.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d cloud set` | Configuration | Required | Not required | Yes | Set the Microsoft cloud. |
| `alm4d cloud show` | Read | Required | Not required | No | Show the configured Microsoft cloud. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d cloud set` | `<cloud>` (required): Microsoft cloud name. Allowed values: `public`, `test`, `preprod`, `usgov`, `usgovhigh`, `usgovdod`, `china`. | none |
| `alm4d cloud show` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
