# Environment commands

Manage deployment environments, ordering, approval settings and scheduled analysis for a branch.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d environment add` | Configuration | Required | Not required | Yes | Add a deployment environment to a branch. |
| `alm4d environment list` | Read | Required | Not required | No | List configured environments. |
| `alm4d environment remove` | Configuration | Required | Not required | Yes | Remove a deployment environment. |
| `alm4d environment set` | Configuration | Required | Not required | Yes | Update an environment setting. |
| `alm4d environment show` | Read | Required | Not required | No | Show one environment. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d environment add` | `<environment>` (required): deployment environment name to add. | `--branch <branch>` (required unless the environment is already assigned): branch that owns the environment. `--order <int>`: 1-based position in the branch deployment order; defaults to the end. `--dataverse <url>`: target Dataverse URL recorded for platform environment provisioning. |
| `alm4d environment list` | none | none |
| `alm4d environment remove` | `<environment>` (required): deployment environment name to remove. | `--branch <branch>`: limit removal to this branch; otherwise remove from matching branches. |
| `alm4d environment set` | `<environment>` (required): deployment environment name to update. | `--branch <branch>`: owning branch; optional when the environment is already assigned. `--compare-schedule <on\|off>`: include or remove the environment in daily scheduled COMPARE. `--approval-mode <value>`: platform approval mode for the environment. `--reviewer <identity>` (repeatable): reviewer to apply for environment approval. |
| `alm4d environment show` | `<environment>` (required): deployment environment name to show. | `--branch <name>`: listed in the command schema; show matches the environment name across branches. |

GitLab deployment environment approval is configured in **Settings > CI/CD >
Protected environments**. `environment add` and `environment remove` can provision or
remove the GitLab environment and its protection when those actions are planned.
`--approval-mode` and `--reviewer` are GitHub and Azure DevOps settings.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
