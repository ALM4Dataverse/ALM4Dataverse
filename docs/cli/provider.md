# Platform commands

Show the resolved platform and repository or plan platform-specific project and extension setup.
These commands use the `provider` command name.

Creation actions produce reviewable plans instead of changing platform resources immediately.
GitLab project creation is available through `repo create` and `shared create`.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d provider extension ensure` | Action | Required | Not required | Yes | Plan installation of an Azure DevOps extension. |
| `alm4d provider project create` | Action | Required | Not required | Yes | Plan creation of an Azure DevOps project. |
| `alm4d provider show` | Read | Required | Not required | No | Show the resolved platform and repository. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d provider extension ensure` | none | `--organization <organization>` (required): Azure DevOps organization. `--extension <name>` (required): extension name. `--publisher <publisher>`: extension publisher, default `ALM4Dataverse`. |
| `alm4d provider project create` | `<organization>/<project>` (required): Azure DevOps organization and project to create. | `--process <value>`: process template, default `Agile`. `--visibility <private\|public>`: project visibility, default `private`. |
| `alm4d provider show` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
