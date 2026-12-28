# Environment value source commands

Show or change the per-environment variable and secret sources stored in
`environmentValueSources`. `value-source set --variables-mode` and `--secrets-mode` accept the literal values
`provider` or `repository` and `provider` or `keyVault`. GitHub, Azure DevOps and GitLab
variables and secrets remain the default.
Repository variables files store deployment values on a branch separate from artifact
build branches; leaving `--variables-branch` blank uses the current branch and produces a
not-recommended warning.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d value-source show` | Read | Required | Not required | No | Show environment variable and secret source settings. |
| `alm4d value-source set` | Configuration | Required | Not required | Yes | Set environment variable and secret sources. |
| `alm4d value-source remove` | Configuration | Required | Not required | Yes | Remove environment value source settings or an environment override. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d value-source show` | none | none |
| `alm4d value-source set` | none | `--environment <name>`: set an override for one environment instead of global defaults. `--variables-mode <provider\|repository>`: variables source mode. `--variables-path <path>`: repository-relative JSON file path. `--variables-branch <branch>`: branch holding the variables file; keep it separate from artifact branches. `--secrets-mode <provider\|keyVault>`: secrets source mode. `--key-vault <name>`: Azure Key Vault name or template. `--convention-enabled <on\|off>`: use the configured secret-name convention. `--convention-template <template>`: convention template containing `{name}` once. `--unprefixed-fallback <on\|off>`: also load unprefixed secret names. `--secret-mapping <runtime=secret>` (repeatable): explicit mapping, or `runtime=false` to disable a variable. |
| `alm4d value-source remove` | none | `--environment <name>`: remove only that environment override; omit to remove all `environmentValueSources` settings. |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
