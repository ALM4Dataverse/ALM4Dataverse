# Deployment strategy commands

Show or set deployment strategy and credential storage options for the configured platform.

Deployment ordering itself is configured through `dependsOn` on deployment items and
named hook steps. Use [deployment order commands](deployment-order.md) to review the
resolved phase order and waits.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d deployment set` | Configuration | Required | Not required | Yes | Set deployment strategy and credential storage. |
| `alm4d deployment show` | Read | Required | Not required | No | Show deployment strategy settings. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d deployment set` | none | `--promotion <manual-gate-tag\|environment-approval>`: GitHub deployment promotion mode. `--use-environments <on\|off>`: whether GitHub uses environments for credential scoping. `--use-repository-variable-prefix <on\|off>`: whether repository variables use environment prefixes. `--immutable-subject <on\|off>`: whether GitHub OIDC subjects use immutable owner and repository IDs. `--use-extension <on\|off>`: whether Azure DevOps uses the ALM4Dataverse extension. `--gitlab-promotion <manual\|environment-approval>`: GitLab deployment promotion mode; `manual` makes deployment jobs manual in web pipelines and `environment-approval` starts them for protected-environment approval rules. `--gitlab-protected-environments <on\|off>`: whether GitLab deployment environments are protected. |
| `alm4d deployment show` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
