# Classic Power Pages commands

Manage classic Power Pages sites downloaded and uploaded by EXPORT and DEPLOY.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d classic-pages add` | Configuration | Required | Not required | Yes | Add a classic Power Pages site. |
| `alm4d classic-pages list` | Read | Required | Not required | No | List classic Power Pages sites. |
| `alm4d classic-pages remove` | Configuration | Required | Not required | Yes | Remove a classic Power Pages site. |
| `alm4d classic-pages set` | Configuration | Required | Not required | Yes | Update a classic Power Pages site. |
| `alm4d classic-pages show` | Read | Required | Not required | No | Show a classic Power Pages site. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d classic-pages add` | `<name>` (required): unique label for the site. | `--path <path>` (required for add): repository-relative site folder. `--website-id <guid>`: site ID in the development environment. `--model-version <1\|2>`: data model version (default `1`). `--depends-on <reference>` (repeatable): deployment steps or phases the site waits for. |
| `alm4d classic-pages list` | none | none |
| `alm4d classic-pages remove` | `<name>` (required): configured site label to remove. | none |
| `alm4d classic-pages set` | `<name>` (required): configured site label to update. | `--path <path>`, `--website-id <guid>`, `--model-version <1\|2>` and `--depends-on <reference>`: update the supplied properties only. |
| `alm4d classic-pages show` | `<name>` (required): configured site label to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
