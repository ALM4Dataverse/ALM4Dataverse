# BUILD commands

Request a BUILD pipeline or workflow operation for a configured branch.

BUILD packs configured solutions, data folders, assets and modules into release artifacts. Dispatch options are validated against the generated workflow or pipeline before any run is requested.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d build request` | Action | Required | Not required | Yes | Plan a BUILD operation. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d build request` | none | `--branch <branch>`: branch to build; defaults to the target's checked-out branch and is required when the target has no branch. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
