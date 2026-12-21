# Shared source commands

Show or set the shared ALM4Dataverse repository and ref, or plan shared repository updates and history backups.

`shared update` and `shared history backup` currently produce blocked plans. Use setup or APPLY-CONFIG for regeneration of generated workflow and pipeline files and shared history changes. To fast-forward an unmodified fork from upstream, run the upstream setup script and select an existing application repository that uses the fork, or use Git directly; see [updating and customizing](../usage/updating.md#keep-a-shared-copy-up-to-date).

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d shared history backup` | Action | Required | Not required | Yes | Plan a backup of shared repository history. |
| `alm4d shared show` | Read | Required | Not required | No | Show the configured shared workflow source. |
| `alm4d shared source set` | Configuration | Required | Not required | Yes | Set the shared workflow repository and ref. |
| `alm4d shared update` | Action | Required | Not required | Yes | Plan an update of the shared repository. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d shared history backup` | none | `--branch <branch>`: shared repository branch to back up. The command currently returns a blocked plan. |
| `alm4d shared show` | none | none |
| `alm4d shared source set` | none | `--source-github <owner/repository>` or `--source-azdo <organization>/<project>/<repository>` (one required): shared ALM4Dataverse source. `--source-ref <ref>`: shared branch, tag or commit; defaults to the configured `ref`. `--source-local <path>`: accepted only to report that a local shared source cannot be recorded. |
| `alm4d shared update` | none | `--strategy <fast-forward\|rebase\|reset>`: intended shared update strategy. `--backup <on\|off>`: create a backup before updating. The command currently returns a blocked plan. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
