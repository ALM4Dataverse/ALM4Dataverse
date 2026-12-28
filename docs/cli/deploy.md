# DEPLOY commands

Request a DEPLOY pipeline or workflow operation for a configured branch and environment.
GitLab deploy jobs deploy the selected BUILD pipeline artifacts and update the `deployed/<environment>` tag after success.

A deploy request can finish with a run waiting for approval. Review and approve that pending deployment separately.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d deploy request` | Action | Required | Not required | Yes | Plan a DEPLOY operation. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d deploy request` | none | `--branch <branch>`: branch whose deployment workflow or pipeline to trigger; defaults to the target's checked-out branch. `--environment <environment>` (required): configured deployment environment for that branch. `--build <build>`: build identity to deploy. Azure DevOps and GitLab require a numeric BUILD run or pipeline ID; GitHub Actions accepts a Release tag, BUILD name or run ID and defaults to the latest successful BUILD when omitted. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
