# Launcher integration

ALM4Dataverse setup can run from a launcher such as
[ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/)
in XrmToolBox. The Power Platform ToolBox version of the same tool is coming soon while waiting
for marketplace approval; until it is approved, users can
[sideload it into Power Platform ToolBox](https://alm4dataverse.github.io/alm4dataverse-toolbox/stable/power-platform-toolbox-sideload/).
The launcher starts the released setup script and attaches to the browser wizard, so the operator
does not copy a tokenized URL or leave the launcher to complete setup.

This page describes the stable contract. The reference schemas and a full implementation checklist
are in the [toolbox plugins repository](https://github.com/alm4dataverse/alm4dataverse-toolboxplugins).

## Start with a fixed port

Pass `Port` when the launcher or a firewall needs a predictable loopback address:

```powershell
.\setup-github.ps1 -NoBrowser -Port 17887
```

Zero, the default, chooses a free port. Setup prints the actual port and URL in the terminal.

## Handshake file

While the browser host is running, setup writes:

```
<working folder>/.alm4dataverse/setup-host.json
```

It contains the platform (`provider`), setup version, shared version information, loopback URL and token, port, process id,
working folder, repository when known, start and update times, and the terminal state. The launcher
polls the file and loads the URL into its embedded browser.

Rules:

- The file is user-only and written atomically.
- The URL must be `http://127.0.0.1:<port>/?token=…`; a launcher must reject any other origin.
- Never persist, log or transmit the token.
- When setup finishes, exits or is cancelled, the token and URL are cleared and `finished`,
  `cancelled`, `error` and `result` describe the outcome.
- Do not commit `.alm4dataverse/`; add it to the application repository's `.gitignore`.

Because setup can sit on one prompt for a long time, the loopback server also touches a sibling
`setup-host.heartbeat` file every few seconds. A launcher treats an old `updatedAt` and an old
heartbeat as a dead host. Both files live only while setup is running.

## Launcher operations

A launcher can ask setup to check sign-in state, return accessible repositories, or open only the
sign-in flow. It can also request a version-specific prerequisite report. These modes return JSON
to `LauncherResultPath` and are separate from the wizard handshake:

```powershell
# Check cached sign-in and list accessible repositories. Never prompts.
.\setup-github.ps1 -LauncherMode ListRepositories -LauncherResultPath './repos.json' -NoBrowser
.\setup-azdo.ps1 -LauncherMode ListRepositories -LauncherResultPath './repos.json' -NoBrowser

# List branches and tags for one Azure Repos shared source. Never prompts.
.\setup-azdo.ps1 -LauncherMode ListSharedRefs -OrganizationName 'contoso' -ProjectName 'Platform' `
    -SharedRepository 'ALM4Dataverse' -LauncherResultPath './refs.json' -NoBrowser

# Open only the platform sign-in flow, then exit.
.\setup-github.ps1 -LauncherMode SignIn -LauncherResultPath './signin.json' -NoBrowser
.\setup-azdo.ps1 -LauncherMode SignIn -LauncherResultPath './signin.json' -NoBrowser

# Offer cached GitHub accounts before sign-in when the operator wants to switch.
.\setup-github.ps1 -LauncherMode SignIn -SwitchAccount -LauncherResultPath './signin.json' -NoBrowser

# Keep Azure DevOps repository and ref discovery on the account selected by the launcher.
.\setup-azdo.ps1 -LauncherMode ListRepositories -PreferredUsername 'selected@example.com' `
    -LauncherResultPath './repos.json' -NoBrowser
.\setup-azdo.ps1 -LauncherMode ListSharedRefs -OrganizationName 'contoso' -ProjectName 'Platform' `
    -SharedRepository 'ALM4Dataverse' -PreferredUsername 'selected@example.com' `
    -LauncherResultPath './refs.json' -NoBrowser

# Report required command availability without installing anything or starting setup.
.\setup-github.ps1 -LauncherMode CheckPrerequisites -LauncherResultPath './prerequisites.json' -NoBrowser
.\setup-azdo.ps1 -LauncherMode CheckPrerequisites -LauncherResultPath './prerequisites.json' -NoBrowser
```

Launcher results include `schemaVersion`, `product`, `operation` and `provider`.
`ListRepositories` also returns `signedIn`, `account`, `repositories` and `error`. GitHub
repositories contain `id`, `name` and `defaultBranch`; Azure DevOps repositories also contain
`organization`, `project` and `repository`. The results never contain access tokens.
`ListSharedRefs` returns `refs` containing fully qualified Azure Repos refs (for example,
`refs/heads/stable` or `refs/tags/v1.2.0`) in `tag`, along with a display `version` and `kind`.
Only prerelease tags are marked for clients to hide by default. A launcher can run `ListRepositories`, show a sign-in action when
`signedIn` is false, run `SignIn` in an embedded browser host, and then repeat the list request.
For GitHub, add `-SwitchAccount` to `SignIn` to choose among cached GitHub CLI accounts or
sign in with another account. For Azure DevOps, pass `-PreferredUsername` to repository listing,
shared-version listing, and full setup to reuse the selected cached Azure account consistently;
full setup carries that identity through later token requests and rejects an interactive
authentication result for a different account rather than silently switching identities.

`CheckPrerequisites` returns a `prerequisites` array. Each entry has an `id`, display `name`,
required `command`, `present` boolean and `setupWillInstall` boolean. GitHub setup reports Git and
the GitHub CLI; Azure DevOps setup reports Git. The operation only checks command availability and
does not install tools. Requirements and installation behavior belong to the selected setup release,
so launchers should treat the report as informational and let setup remain authoritative.

Guided setup can target an existing remote repository without a checkout folder:

```powershell
.\setup-github.ps1 -RepositoryFullName 'contoso/app' -NoBrowser
.\setup-azdo.ps1 -OrganizationName 'contoso' -ProjectName 'Platform' -RepositoryName 'App' -NoBrowser
```

Setup clones the selected repository into a temporary working tree for the wizard. You only
need a working folder for the setup script, handshake and logs.

Launchers can also open guided setup for only a shared repository copy without an
application repository:

```powershell
# Create and seed a new shared repository copy
.\setup-github.ps1 -CreateSharedRepositoryOnly -NoBrowser
.\setup-azdo.ps1 -CreateSharedRepositoryOnly -NoBrowser

# Assess and update an existing shared repository copy
.\setup-github.ps1 -SharedRepositoryOnly -NoBrowser
.\setup-azdo.ps1 -SharedRepositoryOnly -NoBrowser
```

These switches skip the new/existing mode menu. Do not pass an application repository
target or a fixed shared repository selection with them; the wizard selects or creates
the shared repository itself and explains the consuming-repository follow-up at
completion.

## Embedded wizard messages

When the wizard is embedded (`window.parent !== window`), it posts messages to its launcher:

| Message | Purpose |
| --- | --- |
| `open-url` | Open an external help, sign-in, repository or next-step link. The launcher must only open `http` and `https` URLs. |
| `state` | Current section, title, platform (`provider`) and repository. |
| `finished` | Successful completion with the repository URL, platform (`provider`), applied state and summary. |
| `heartbeat` | The wizard is alive. |

The launcher sends `theme` to switch the wizard between light and dark. All messages carry a
`source` and `version`; launchers must validate them, the message event source and the event
origin. The wizard keeps working unchanged in a normal browser tab.

## Example

```powershell
.\setup-github.ps1 -NoBrowser -Port 17887
```

Read `<working folder>/.alm4dataverse/setup-host.json`, wait for `url`, and embed it in a browser
control. The XrmToolBox and Power Platform ToolBox versions of ALM4Dataverse Setup and Dashboard
use exactly this flow and are the reference implementation.
