# Platform value commands

List platform variables and secret names for an environment, or set and remove platform values.
GitLab values are environment-scoped project variables; secret values are masked when GitLab masking rules allow and stored without masking otherwise. Variables are not marked protected by default because protected GitLab variables are unavailable on non-protected branches.

Never pass a secret value as a command-line argument. Use `--secret-file <path>` or `--secret-stdin` with `value set --secret`. Secret inputs stay in the local secret store only until the plan succeeds or the change set is removed.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d value list` | Read | Required | Required | No | List platform values for an environment. |
| `alm4d value set` | Configuration | Required | Not required | Yes | Set a platform variable or secret. |
| `alm4d value unset` | Configuration | Required | Not required | Yes | Remove a platform variable or secret. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d value list` | none | `--environment <environment>` (required): environment whose variables and secret names to list. |
| `alm4d value set` | `<name>` (required): platform variable or secret name. | `--environment <environment>` (required): target environment. `--value <value>`: value for a non-secret variable. `--secret` (switch): store as a secret. `--secret-file <path>`: file containing the secret (with `--secret`). `--secret-stdin` (switch): read the secret from standard input (with `--secret`). |
| `alm4d value unset` | `<name>` (required): platform variable or secret name to remove. | `--environment <environment>` (required): target environment. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
