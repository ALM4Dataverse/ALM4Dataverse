# Repository commands

Show application repository details or plan GitHub, Azure DevOps or GitLab repository creation and initialization.

Repository creation and initialization are reviewable plans. Apply publishes according to the selected target and publication mode. For GitLab, `--publish pull-request` opens a merge request.

For `repo create`, a GitLab project can go in a group (`--gitlab my-group/my-app`) or in your own namespace (`--gitlab my-username/my-app`).

`repo initialize` copies only the files the target platform uses: `.github/workflows` for GitHub and `pipelines` for Azure DevOps. GitLab gets neither, because setup generates its `.gitlab-ci.yml`. For a local folder with no Git remote and no `provider` in `alm-config.psd1`, it copies both.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d repo create` | Action | Required | Not required | Yes | Plan creation of a GitHub, Azure DevOps or GitLab repository. |
| `alm4d repo initialize` | Action | Required | Not required | Yes | Plan seeding an empty application repository. |
| `alm4d repo show` | Read | Required | Not required | No | Show application repository details. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d repo create` | none | `--visibility <private\|public>`: repository visibility, default `private`. `--initialize <on\|off>`: seed the new repository from the application template, default off. |
| `alm4d repo initialize` | none | none |
| `alm4d repo show` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
