# Setting commands

Set or unset organization-table, organization database and Power Platform environment settings for deployment phases.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d setting set` | Configuration | Required | Not required | Yes | Set an organization or Power Platform setting. |
| `alm4d setting unset` | Configuration | Required | Not required | Yes | Remove an organization or Power Platform setting. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d setting set` | `<setting-key>` (required): organization-table, OrgDbOrgSettings or Power Platform setting name. | `--phase <phase>`: `organization` (default), `orgdb`, `power-platform`, `post-deploy-organization`, `post-deploy-orgdb` or `post-deploy-power-platform`. `--value <value>` (required): setting value, parsed as a PowerShell data value where valid (for example `$true`, `10`, `'text'`). |
| `alm4d setting unset` | `<setting-key>` (required): setting name to remove. | `--phase <phase>`: same allowed phases as `setting set`; default `organization`. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
