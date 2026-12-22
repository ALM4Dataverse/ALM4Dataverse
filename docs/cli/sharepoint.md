# SharePoint PnP commands

Manage SharePoint PnP provisioning template sets used for deployment.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d sharepoint add` | Configuration | Required | Not required | Yes | Add a SharePoint PnP template set. |
| `alm4d sharepoint list` | Read | Required | Not required | No | List SharePoint PnP sets. |
| `alm4d sharepoint remove` | Configuration | Required | Not required | Yes | Remove a SharePoint PnP template set. |
| `alm4d sharepoint set` | Configuration | Required | Not required | Yes | Update a SharePoint PnP template set. |
| `alm4d sharepoint show` | Read | Required | Not required | No | Show a SharePoint PnP set. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d sharepoint add` | `<name>` (required): unique SharePoint PnP template set label. | `--path <path>` (required for add): repository-relative folder containing the templates. `--site-url-env <variable>`: environment variable holding the target site URL for this set. `--export <on\|off>`: enable or disable export for the set (default on). `--depends-on <reference>` (repeatable): deployment steps or phases the set waits for. |
| `alm4d sharepoint list` | none | none |
| `alm4d sharepoint remove` | `<name>` (required): configured set label to remove. | none |
| `alm4d sharepoint set` | `<name>` (required): configured set label to update. | `--path <path>`, `--site-url-env <variable>`, `--export <on\|off>` and `--depends-on <reference>`: update supplied properties only. |
| `alm4d sharepoint show` | `<name>` (required): configured set label to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
