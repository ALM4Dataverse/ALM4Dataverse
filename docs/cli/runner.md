# Runner commands

Show or set job runner configuration for GitHub, Azure DevOps and GitLab pipeline jobs.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d runner set` | Configuration | Required | Not required | Yes | Set job runner configuration. |
| `alm4d runner show` | Read | Required | Not required | No | Show job runner settings. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d runner set` | none | `--provider <GitHub\|azDO\|GitLab>` (required): platform whose runner settings to change. `--scope <scope>`: `default` (platform default) or a job scope: `build`, `export`, `import`, `deployment`. `--runs-on <label>` (repeatable): GitHub runner labels. `--container-image <image>`: job container image for GitHub and Azure DevOps. `--pool <name>`: Azure DevOps self-hosted pool name. `--vm-image <image>`: Azure DevOps Microsoft-hosted VM image. `--demands <demand>` (repeatable): Azure DevOps agent demands. `--tags <tag>` (repeatable): GitLab runner tags. `--image <image>`: GitLab job image. |
| `alm4d runner show` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
