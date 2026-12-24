# Workaround commands

Show or set temporary workarounds for upstream platform defects.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d workaround set` | Configuration | Required | Not required | Yes | Set build workaround settings. |
| `alm4d workaround show` | Read | Required | Not required | No | Show build workaround settings. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d workaround set` | none | `--agent-file-attachment-paths <on\|off>`: enable or disable repair of PAC CLI decoded agent file attachment names. |
| `alm4d workaround show` | none | none |

Workarounds are enabled by default and can be turned off when the upstream defect is
fixed or the affected content is not used. The agent file attachment workaround repairs
encoded attachment names during EXPORT, BUILD and deployment. It requires a supported
ALM4Dataverse version profile with the `workarounds` capability; older pinned versions
report the feature as unsupported. See the
[configuration reference](../setup/build-export-tuning.md#agent-file-attachment-workaround) and
[build, export and deployment tuning](../setup/build-export-tuning.md).

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
- [Configuration reference](../setup/build-export-tuning.md#agent-file-attachment-workaround)
