# Hook commands

List, inspect, set and remove pipeline hook scripts for each supported stage.

Hooks are trusted code executed with pipeline credentials. Review changes before applying them.

A stage can hold plain script paths, the older `@{ path = ... }` entry shape, or **named
hook steps**. A named step adds a `name`, a `script` path and an optional `dependsOn` list.
Named steps let you order work inside one stage and let other deployment items wait for a
specific step with `hook:<name>`.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d hook list` | Read | Required | Not required | No | List hooks, including each named step. |
| `alm4d hook remove` | Configuration | Required | Not required | Yes | Remove all hooks for a stage or one named step. |
| `alm4d hook set` | Configuration | Required | Not required | Yes | Set scripts for a hook stage or add a named step. |
| `alm4d hook show` | Read | Required | Not required | No | Show a hook stage, including names and dependencies. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d hook list` | none | none |
| `alm4d hook remove` | `<stage>` (required): hook stage to clear or change. | `--name <name>`: remove only this named step instead of every entry in the stage. |
| `alm4d hook set` | `<stage>` (required): hook stage to set. Same valid stage names as `hook remove`. | `--path <script-path>` (repeatable): repository-relative hook script paths for the stage, or the single script for a named step. `--name <name>`: add or update one named step in the stage without removing other steps. `--depends-on <reference>` (repeatable): deployment step or phase the named step waits for. |
| `alm4d hook show` | `<stage>` (required): hook stage to show. | none |

## Stages

| Operation | Stages |
| --- | --- |
| Build | `preBuild`, `postBuild` |
| Export | `preExport`, `preExportSolution`, `parallelExportSolution`, `postExportSolution`, `postExport` |
| Deployment | `preDeploy`, `preImport`, `preSolutionImport`, `postSolutionImport`, `postImport`, `dataMigrations`, `postSolutionUpgrade`, `afterUpgrade`, `afterActivation`, `afterPublish`, `beforeData`, `afterData`, `afterSharePoint`, `postDeploy` |
| Verification | `postDeployVerification` |

## Named Hook Steps

Set a named step by passing both `--name` and one `--path`:

```powershell
./alm4d.ps1 hook set afterPublish --name deploy-pages --path hooks/pages.ps1 `
  --depends-on phase:customizationsPublished --local $repo

./alm4d.ps1 hook set afterPublish --name deploy-portal --path hooks/portal.ps1 `
  --depends-on hook:deploy-pages --local $repo
```

`--depends-on` accepts the same references as deployment items: `phase:<name>`,
`solution:<name>`, `solution:*`, `data:<name>`, `module:<path>`, `sharepoint:<name>`,
`codeSite:<path>`, `classicSite:<name>`, `cmrApp:<key>`, `hook:<name>` and collection
wildcards such as `data:*`. The CLI rejects empty references, unknown references,
self-dependencies and cycles before writing the configuration.

`alm4d hook set <stage> --path <script>` keeps the older behavior and replaces the stage
with plain script paths. When the stage already contains named steps, the command refuses
instead of discarding them; update the named step with `--name`, or run
`alm4d hook remove <stage>` first.

`alm4d hook remove <stage> --name <name>` removes one named step. Removing a step that
another step depends on is reported as a blocker, so remove or re-point the dependent
steps first.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Deployment order commands](deployment-order.md)
- [Using the CLI from agents](agents.md)
