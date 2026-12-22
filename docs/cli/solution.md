# Solution commands

Manage solution processing order, deployment options and component mappings under each solution.

Component mappings belong to their parent solution. Use `solution mapping add` with either package file/folder mappings or build commands.

Code sites also belong to their parent solution. Use `solution code-site add`, `solution code-site set` and `solution code-site remove` to manage their paths and deployment dependencies. `--depends-on` accepts the same references as deployment items, for example `cmrApp:<key>`, `phase:<name>`, `data:<name>` or `data:*`.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d solution add` | Configuration | Required | Not required | Yes | Add a solution to process. |
| `alm4d solution code-site add` | Configuration | Required | Not required | Yes | Add a code site to a solution. |
| `alm4d solution code-site list` | Read | Required | Not required | No | List code sites for a solution. |
| `alm4d solution code-site remove` | Configuration | Required | Not required | Yes | Remove a code site from a solution. |
| `alm4d solution code-site set` | Configuration | Required | Not required | Yes | Update a code site dependency. |
| `alm4d solution code-site show` | Read | Required | Not required | No | Show a code site for a solution. |
| `alm4d solution list` | Read | Required | Not required | No | List solutions in order. |
| `alm4d solution mapping add` | Configuration | Required | Not required | Yes | Add a component mapping to a solution. |
| `alm4d solution mapping list` | Read | Required | Not required | No | List mappings for a solution. |
| `alm4d solution mapping remove` | Configuration | Required | Not required | Yes | Remove a component mapping. |
| `alm4d solution mapping set` | Configuration | Required | Not required | Yes | Update a component mapping. |
| `alm4d solution mapping show` | Read | Required | Not required | No | Show a solution mapping. |
| `alm4d solution move` | Configuration | Required | Not required | Yes | Move a solution in dependency order. |
| `alm4d solution remove` | Configuration | Required | Not required | Yes | Remove a solution. |
| `alm4d solution set` | Configuration | Required | Not required | Yes | Update a solution. |
| `alm4d solution show` | Read | Required | Not required | No | Show one solution. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d solution add` | `<name>` (required): Dataverse solution unique name. | `--unmanaged <on\|off>`: set `deployUnmanaged`. `--unmanaged-cleanup <Remove\|Delete>`: set stale unmanaged component cleanup mode. `--service-account-key <key>`: set `serviceAccountUpnConfigKey`. `--publish-method <solution\|pac>`: set `codeAppPublishMethod`. `--check <on\|off>`: enable or disable per-solution Solution Checker. `--code-app <path>` (repeatable): code app project paths. `--code-site <path>` (repeatable): code site project paths. `--folder <path>`: source folder option listed by the schema; solution source remains under `solutions/<name>`. |
| `alm4d solution code-site add` | `<solution-name>` and `<path>` (required): configured solution and repository-relative code site path. | `--depends-on <reference>` (repeatable): deployment steps or phases the code site waits for. |
| `alm4d solution code-site list` | `<solution-name>` (required): configured solution name. | none |
| `alm4d solution code-site remove` | `<solution-name>` and `<path>` (required): configured solution and code site path to remove. | none |
| `alm4d solution code-site set` | `<solution-name>` and `<path>` (required): configured solution and code site path to update. | `--depends-on <reference>` (repeatable): replace the code site dependency list. |
| `alm4d solution code-site show` | `<solution-name>` and `<path>` (required): configured solution and code site path to show. | none |
| `alm4d solution list` | none | none |
| `alm4d solution mapping add` | `<solution-name>` (required): configured solution name. | `--type <Folder\|FileToFile\|FileToPath>` (required), `--source <path>` (required) and `--destination <path>` (required): mapping rule. Optional build command: `--build-executable <executable>`, `--build-arguments <arg>` (repeatable), `--build-name <label>`, `--build-working-directory <path>`, `--build-parallel <on\|off>`. |
| `alm4d solution mapping list` | `<solution-name>` (required): configured solution name. | none |
| `alm4d solution mapping remove` | `<solution-name>` (required): configured solution name. | `--source <path>` (required): mapping source path identifying the mapping to remove. |
| `alm4d solution mapping set` | `<solution-name>` (required): configured solution name. | `--source <path>` (required): mapping source path identifying the mapping to update. `--type <Folder\|FileToFile\|FileToPath>`, `--destination <path>` and the build command options update supplied fields. |
| `alm4d solution mapping show` | `<solution-name>` (required) and optional `[source]`: solution name and optional mapping source filter. | none |
| `alm4d solution move` | `<solution-name>` (required): configured solution name to move. | Use one of `--before <solution-name>`, `--after <solution-name>` or `--index <int>` (1-based position) to choose the new position. |
| `alm4d solution remove` | `<solution-name>` (required): configured solution name to remove. | none |
| `alm4d solution set` | `<solution-name>` (required): configured solution name to update. | Same options as `solution add`; only supplied properties change. |
| `alm4d solution show` | `<solution-name>` (required): configured solution name to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
