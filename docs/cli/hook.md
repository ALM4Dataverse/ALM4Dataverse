# Hook commands

List, inspect, set and remove pipeline hook scripts for each supported stage.

Hooks are trusted code executed with pipeline credentials. Review changes before applying them.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d hook list` | Read | Required | Not required | No | List hooks. |
| `alm4d hook remove` | Configuration | Required | Not required | Yes | Remove hooks for a stage. |
| `alm4d hook set` | Configuration | Required | Not required | Yes | Set scripts for a hook stage. |
| `alm4d hook show` | Read | Required | Not required | No | Show a hook stage. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d hook list` | none | none |
| `alm4d hook remove` | `<stage>` (required): hook stage to clear. Valid stages: `preBuild`, `postBuild`, `preExport`, `postExport`, `preExportSolution`, `parallelExportSolution`, `postExportSolution`, `preDeploy`, `postDeploy`, `dataMigrations`. | none |
| `alm4d hook set` | `<stage>` (required): hook stage to set. Same valid stage names as `hook remove`. | `--path <script-path>` (repeatable, at least one required): repository-relative hook script paths for the stage. |
| `alm4d hook show` | `<stage>` (required): hook stage to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
