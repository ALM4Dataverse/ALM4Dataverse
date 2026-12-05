# Launcher integration

ALM4Dataverse setup can run from a launcher such as the
[Power Platform ToolBox ALM4Dataverse Setup tool](https://github.com/alm4dataverse/alm4dataverse-toolboxplugins).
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

It contains the provider, setup version, shared ref, loopback URL and token, port, process id,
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

## Embedded wizard messages

When the wizard is embedded (`window.parent !== window`), it posts messages to its launcher:

| Message | Purpose |
| --- | --- |
| `open-url` | Open an external help, sign-in, repository or next-step link. The launcher must only open `http` and `https` URLs. |
| `state` | Current section, title, provider and repository. |
| `finished` | Successful completion with the repository URL, provider, applied state and summary. |
| `heartbeat` | The wizard is alive. |

The launcher sends `theme` to switch the wizard between light and dark. All messages carry a
`source` and `version`; launchers must validate them, the message event source and the event
origin. The wizard keeps working unchanged in a normal browser tab.

## Example

```powershell
.\setup-github.ps1 -NoBrowser -Port 17887
```

Read `<working folder>/.alm4dataverse/setup-host.json`, wait for `url`, and embed it in a browser
control. The Power Platform ToolBox tool uses exactly this flow and is the reference implementation.
