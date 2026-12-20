# Setup commands

Open guided setup for the selected application repository. Guided setup edits configuration interactively; `--apply-config` regenerates workflow and pipeline files from committed configuration.

Version checks show keep, optional upgrade and pin choices when relevant. A moving
branch (such as `main` or `stable`) receives updates over time, while a pinned version
stays fixed until changed. In non-interactive mode, pass `--keep-floating` to keep
following a moving branch, or `--pin-to <version>` or `--upgrade-to <version>` as
appropriate. Add `--preview` to inspect ApplyConfig changes without publishing.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d setup` | Action | Required | Not required | Yes | Open guided setup for the selected application repository. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d setup` | none | `--console` (switch): use the terminal setup menu instead of the browser wizard. `--apply-config` (switch): regenerate workflow and pipeline files from committed configuration without editing settings. `--preview` (switch): show ApplyConfig changes without publishing; requires `--apply-config`. `--keep-floating` (switch): keep following the current moving shared branch in non-interactive setup. `--pin-to <version>`: pin the shared version to a supported release tag or commit. `--upgrade-to <version>`: upgrade the shared version to a supported release. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
