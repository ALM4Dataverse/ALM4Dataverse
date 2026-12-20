# Assurance commands

Show or set deployment preflight, post-deployment verification and opt-in backup environments.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d assurance set` | Configuration | Required | Not required | Yes | Set deployment assurance settings. |
| `alm4d assurance show` | Read | Required | Not required | No | Show deployment assurance settings. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d assurance set` | none | `--preflight <on\|off>`: enable preflight checks. `--verification <on\|off>`: enable post-deployment verification. `--backup-environment <name>...`: deployment environment names that opt into a backup checkpoint. `--clear-backup-environments`: remove all backup environments. |
| `alm4d assurance show` | none | none |

This opt-in capability is presented as part of the preview COMPARE/drift feature
and is off by default. It requires a supported ALM4Dataverse version profile with the
deployment assurance capability; older pinned versions report the feature as unsupported.
Backup checkpoints are opt-in and run only for named `DEPLOY` environments. COMPARE
displays read-only preflight findings only when preflight is enabled and never creates a deployment attempt, receipt or
backup checkpoint. See the [setup guide](../setup/deployment-assurance.md) and the
[configuration reference](../config/alm-config.md#deployment-assurance).

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
- [Deployment assurance setup guide](../setup/deployment-assurance.md)
