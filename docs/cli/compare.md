# COMPARE commands

Request read-only Environment Analysis that compares the selected environment with the deployed baseline and latest candidate build.

COMPARE never changes Dataverse. The generated report is marked PREVIEW and may identify surfaces it cannot assess. GitLab comparison jobs use the same analysis and update their report as a job artifact.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d compare request` | Action | Required | Not required | Yes | Plan a COMPARE operation. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d compare request` | none | `--branch <branch>`: branch whose latest successful BUILD is the proposed build; defaults to the target's checked-out branch. `--environment <environment>` (required): configured deployment environment to compare. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
