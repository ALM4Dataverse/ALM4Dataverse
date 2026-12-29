# Identity commands

Create, register, update, bind and remove Microsoft Entra application identities and rotate client secrets.

Secret rotation is a planned action. Avoid passing secret values on a command line; use the secret input options where available.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d identity add` | Configuration | Required | Not required | Yes | Create or register an application identity. |
| `alm4d identity bind` | Configuration | Required | Not required | Yes | Bind an identity to an environment. |
| `alm4d identity list` | Read | Required | Not required | No | List identities from Microsoft Entra. |
| `alm4d identity remove` | Configuration | Required | Not required | Yes | Remove an identity. |
| `alm4d identity secret rotate` | Configuration | Required | Not required | Yes | Rotate an application client secret. |
| `alm4d identity set` | Configuration | Required | Not required | Yes | Update an identity. |
| `alm4d identity show` | Read | Required | Not required | No | Show an identity. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d identity add` | `<name>` (required): identity name used in configuration and platform resources. | `--auth <method>`: authentication method, default `workload-identity`. `--app-id <client-id>`: existing Entra application client ID to reuse. `--tenant <tenant-id>`: Entra tenant ID. |
| `alm4d identity bind` | `<name>` (required): identity to bind to an environment. | `--environment <environment>` (required): target environment. `--service-account <upn>`: Dataverse service-account UPN. `--service-account-business-unit <name>`: optional Dataverse business unit for the service account; an empty value removes the override so the root business unit is used. |
| `alm4d identity list` | none | none |
| `alm4d identity remove` | `<name>` (required): identity to remove. | none |
| `alm4d identity secret rotate` | `<name>` (required): identity whose client secret to rotate. | `--environment <environment>` (required): environment whose platform secret store receives the new secret. |
| `alm4d identity set` | `<name>` (required): configured identity to update. | `--auth <method>`, `--app-id <client-id>`, `--tenant <tenant-id>`: update supplied identity settings. |
| `alm4d identity show` | `<name>` (required): identity to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, plans and change sets, version compatibility and help.

`identity bind` creates the matching workload identity federation credential for GitHub, Azure DevOps or GitLab. GitLab uses the instance URL as issuer and branch-scoped `project_path:<group/project>:ref_type:branch:ref:<branch>` subjects for each configured branch that runs the environment's jobs, or the repository branch when branches are not configured.

If the application already trusts the same issuer and subject, `identity bind` keeps that credential. Otherwise it adds one named after the repository or project, environment and, for GitLab, branch, so several repositories or projects can share an application. If Entra ID refuses the credential, the command fails with the reason. Fix the cause and run the bind again.

`identity bind --service-account-business-unit <value>` stores the optional Dataverse
business unit name for the environment's service account in platform environment state.
An empty value removes the stored override so the root business unit is used instead of
writing an empty platform variable. Guided setup uses the stored value to create or move
the Dataverse service-account user and assign the System Administrator role from that
business unit.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
