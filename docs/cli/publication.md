# Publication commands

Show or record publication preferences such as target branch, direct commit or pull request and branch-name prefix for planning.

## Commands

| Command | Kind | Target | Provider auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d publication set` | Configuration | Required | Not required | Yes | Record publication preferences for planning. |
| `alm4d publication show` | Read | Required | Not required | No | Show publication and promotion settings. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d publication set` | none | `--mode <commit\|pull-request>`: publication preference; publication is chosen at plan time with `--publish`, so this currently returns a warning. `--target-branch <branch>`: target branch preference; resolved from the repository default branch at plan time and currently returns a warning. `--branch-name-prefix <prefix>`: prefix preference for generated pull-request branches. |
| `alm4d publication show` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
