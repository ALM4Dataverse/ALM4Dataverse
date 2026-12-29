# Run commands

List, show, watch, read logs for and cancel GitHub, Azure DevOps and GitLab pipeline or workflow runs.

`run watch` returns one current state snapshot; automation loops should call `run show` or `run logs` explicitly. Cancelling a run is a planned action.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d run cancel` | Action | Required | Not required | Yes | Plan cancellation of a pipeline or workflow run. |
| `alm4d run list` | Read | Required | Required | No | List pipeline and workflow runs. |
| `alm4d run logs` | Read | Required | Required | No | Read pipeline or workflow run logs. |
| `alm4d run show` | Read | Required | Required | No | Show a pipeline or workflow run. |
| `alm4d run watch` | Read | Required | Required | No | Show the current state of a pipeline or workflow run. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d run cancel` | `<run-id>` (required): pipeline or workflow run or build ID to cancel. | none |
| `alm4d run list` | none | `--branch <branch>`: filter runs by branch name. `--status <value>`: filter by run status or result. |
| `alm4d run logs` | `<run-id>` (required): pipeline or workflow run or build ID whose logs to read. | `--job <name>`: optional job filter. `--follow` (switch): request follow mode where supported; this build reads the available logs once. |
| `alm4d run show` | `<run-id>` (required): pipeline or workflow run or build ID to show. | none |
| `alm4d run watch` | `<run-id>` (required): pipeline or workflow run or build ID to report. | `--follow` (switch): request follow mode where supported; this build returns one current state snapshot and does not stream updates. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
