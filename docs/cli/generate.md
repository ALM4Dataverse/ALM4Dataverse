# GENERATE commands

Request a GENERATE operation for generated workflow and pipeline files.

In this build `generate request` produces a blocked plan that explains why workflow and pipeline generation remains with setup and APPLY-CONFIG. Treat blockers as a stop signal.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d generate request` | Action | Required | Not required | Yes | Plan a GENERATE operation. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d generate request` | none | `--branch <branch>`: branch whose workflow and pipeline files would be generated. This build still returns a blocked plan. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
