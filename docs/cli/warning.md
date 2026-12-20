# Warning commands

Inspect, add, update and remove the `warningSuppressions` entries in `alm-config.psd1`.
Each suppression requires a warning ID (or `*`), a `global` or `solutions/<name>` scope,
and a non-empty justification. BUILD and guided setup apply the same entries; see
[configuration warnings](../config/configuration-warnings.md#suppressing-warnings).

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d warning add` | Configuration | Required | Not required | Yes | Add a configuration warning suppression. |
| `alm4d warning list` | Read | Required | Not required | No | List configured configuration warning suppressions. |
| `alm4d warning remove` | Configuration | Required | Not required | Yes | Remove a configuration warning suppression. |
| `alm4d warning set` | Configuration | Required | Not required | Yes | Update the justification for a configuration warning suppression. |
| `alm4d warning show` | Read | Required | Not required | No | Show configuration warning suppressions for one warning ID. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d warning add` | `<id>` (required): warning ID from the configuration warnings index or `*`. | `--scope <scope>`: `global` (default) or `solutions/<name>`. `--reason <justification>` (required): non-empty reason stored with the suppression. |
| `alm4d warning list` | none | `--id <id>`: only list entries for this warning ID. `--scope <scope>`: only list entries with this scope. |
| `alm4d warning remove` | `<id>` (required): warning ID or `*`. | `--scope <scope>`: `global` (default) or `solutions/<name>`. |
| `alm4d warning set` | `<id>` (required): warning ID or `*`. | `--scope <scope>`: `global` (default) or `solutions/<name>`. `--reason <justification>` (required): replacement non-empty reason. |
| `alm4d warning show` | `<id>` (required): warning ID or `*`. | `--scope <scope>`: only show an entry with this scope. |

Suppressions are applied by the shared diagnostic rules only when the reason is
non-empty. Removing the last suppression removes the `warningSuppressions` root setting.
These commands require an ALM4Dataverse version profile with configuration warning
support; older pinned versions report `feature_unsupported`.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
- [Configuration warnings](../config/configuration-warnings.md)
