# Branch commands

Manage the branch mappings in `alm-config.psd1`, including each branch development, deployment and scheduled-analysis environments and BUILD validation settings.

Use `branch add` and `branch set` with the nested option names for development, deployment and build-validation settings. Use `environment` commands for per-environment details.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d branch add` | Configuration | Required | Not required | Yes | Add a branch mapping. |
| `alm4d branch list` | Read | Required | Not required | No | List configured branches. |
| `alm4d branch remove` | Configuration | Required | Not required | Yes | Remove a branch mapping. |
| `alm4d branch set` | Configuration | Required | Not required | Yes | Update a branch mapping. |
| `alm4d branch show` | Read | Required | Not required | No | Show one branch. |

## Arguments And Options

Use `alm4d branch show <branch>`. The branch is selected by the positional argument;
`--branch <name>` is also listed by the command schema but the command does not use it.

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d branch add` | `<branch>` (required): branch name to add to `branches`. | `--dev <environment>`: development environment name for the branch. `--environment <name>` (repeatable): deployment environment names in deployment order. `--scheduled-analysis <name>` (repeatable): deployment environments checked by scheduled COMPARE. `--build-validation <on\|off>`: enable or disable BUILD validation for the branch. `--build-environment <name>`: validation environment name when enabling BUILD validation (default `Build-<branch>`). `--baseline <value>`: BUILD validation baseline selector such as `@TEST` or a fixed build identity. |
| `alm4d branch list` | none | none |
| `alm4d branch remove` | `<branch>` (required): configured branch name to remove. | none |
| `alm4d branch set` | `<branch>` (required): configured branch name to update. | Same options as `branch add`; only supplied properties change. |
| `alm4d branch show` | `<branch>` (required): configured branch name to show. | `--branch <name>`: listed in the command schema; the positional `<branch>` argument selects the branch. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
