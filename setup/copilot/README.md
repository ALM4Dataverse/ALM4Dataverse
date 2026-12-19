# Copilot assistant helper

This folder contains the C# source for the optional ALM4Dataverse Copilot
assistant and loopback MCP bridge. There is no Node.js sidecar, npm package or
committed helper binary. Setup compiles the source on the user's computer with
the Roslyn compiler included in PowerShell 7 or the embedded PowerShell 7 SDK
host.

## Files

- `sidecar/CopilotSidecarHelper.cs` - JSON-lines sidecar using
  `Microsoft.Copilot.SDK` `2.0.16` for GitHub Copilot and BYOK endpoints, plus a
  deterministic fake backend for tests.
- `mcp/CopilotMcpBridgeHelper.cs` - dependency-free loopback HTTP MCP bridge for
  the operator's own MCP-capable assistant.
- `loader.ps1` - shared compile/load functions and the child-process helper
  entrypoint. It compiles source into a content-addressed DLL in the per-user
  cache and loads the helper and its dependencies into a collectible
  `AssemblyLoadContext` on PowerShell 7 (or `LoadFrom` on Windows PowerShell 5.1
  when a precompiled test override is used).
- `.csproj` files are optional developer build files only. Runtime setup never
  calls `dotnet` and does not use their output.

The source and loader text are embedded in
`setup/common/copilot-sidecar-package.ps1` for released single-file setup
scripts. `tests/CopilotAssistant.Tests.ps1` verifies that the embedded text
matches these files; update the package file whenever the C# source or loader
changes. No compiled binary is embedded.

## First use, downloads and progress

Opening the assistant panel or reading assistant preference does not download
anything. The large dependency download starts only when the operator first
starts the built-in assistant (for example **Turn on GitHub Copilot** or
**Use BYOK**):

1. The helper C# source is materialized under
   `~/.alm4dataverse/copilot/runtime/helper-sidecar-1.0.0-sdk-2.0.16/`.
2. The pinned NuGet packages in `Get-SetupCopilotManagedPackages` are downloaded
   from `api.nuget.org` with SHA-256 checks. They include the SDK assemblies,
   their dependencies and `NETStandard.Library` 2.0.3 compile references. The
   SDK packages and compile references are extracted into the package root.
3. The pinned native runtime archive
   `github-copilot-1.0.129-<platform>.tgz` is downloaded from the GitHub release,
   checked and extracted under `native/prebuilds/<platform>/`.
4. Roslyn compiles the helper source into a content-addressed DLL under the
   package root's `compiled/` folder, keyed by source, defined symbols,
   dependency/reference fingerprints and Roslyn version.

`Invoke-SetupCopilotDownload` streams each file and publishes progress through
the assistant's existing busy notice (`Set-SetupCopilotDownloadNotice`). The
panel shows the package or runtime name, percent complete and transferred bytes,
then the verification/extraction step. Progress updates are throttled to avoid
flooding browser state. MCP access materializes and compiles only
`CopilotMcpBridgeHelper.cs`; it downloads no packages or runtime.

## Host transports

Setup chooses a transport from `Get-SetupCopilotPowerShellPath`:

- **Child PowerShell process (preferred).** When a PowerShell 7 executable is
  available (`pwsh`, including a Windows PowerShell 5.1 host that has PowerShell
  7 installed), setup starts `loader.ps1` in that child process with
  `-HelperSource`, `-CompiledDirectory`, `-DependencyDirectory`,
  `-ReferenceDirectory` and `-DefineConstants COPILOT_SDK` for the sidecar. The
  child compiles on first use, loads the helper in a collectible load context and
  exchanges JSON lines over stdin/stdout. The host owns ingestion, approvals and
  cleanup; stopping waits briefly then kills the child.
- **Embedded in-process host (fallback).** Toolbox launchers that host the
  PowerShell 7 SDK in their own binary may have no PowerShell executable.
  Setup dot-sources `loader.ps1` in the host, compiles the C# source with the
  host SDK's Roslyn, loads it in a collectible `AssemblyLoadContext` and runs
  `SidecarRuntime` or `McpBridgeRuntime` on a background thread. The same
  JSON-lines protocol uses in-memory blocking queues. The MCP runtime receives
  its HTTP token and bridge token explicitly instead of through process
  environment variables, and the sidecar receives BYOK/source overrides through
  its environment dictionary. Stopping stops the runtime and requests unload of
  its load context. This mode does not have process crash isolation because the
  SDK and native runtime share the launcher process.
- **Unsupported compiler.** If the host has neither a PowerShell 7 executable
  nor a Roslyn-capable PowerShell 7 SDK engine (for example an embedded Windows
  PowerShell 5.1 engine), compilation fails with a clear unavailable message,
  the assistant panel reports it and the rest of setup continues normally.

## Privacy and authorization contract

- **Existing authorization or explicit device-code sign-in.** The sidecar starts
  `CopilotClient` with the logged-in user credentials already available on the
  computer. It relies on SDK defaults (`github.useLoggedInUser: true`), which can
  use an existing Copilot login or GitHub CLI credentials. When none exists and
  the operator chooses **Sign in with GitHub**, the sidecar starts the SDK's
  GitHub device-code flow, returns only the one-time code and verification URL,
  and lets the runtime store the credential. It never reads, stores or returns
  tokens itself.
- **BYOK is session-local.** When `ALM4DATAVERSE_BYOK_BASE_URL` and
  `ALM4DATAVERSE_BYOK_MODEL` configure a provider and the selected model source
  is BYOK, the sidecar uses `github.capi.enabled=false` with that provider and
  never contacts GitHub auth. The setup host passes endpoint details entered on
  its sign-in screen through the helper's process environment (child transport)
  or captured environment dictionary (in-process transport). API keys stay in
  memory. The host preference file stores keys using operating system user
  protection where available.
- **No credentials in output.** The helper never prints credentials or tokens.
  Error messages are redacted defensively before stdout or MCP responses.
- **Restricted tools only.** Sessions use the SDK `empty` mode with an explicit
  tool allowlist containing only the custom `propose_plan` and read-only
  `read_repository_file` tools. Built-in shell, filesystem write, web and MCP
  tools are excluded, and the permission handler rejects other requests.
- **No conversation memory.** Session memory, infinite sessions, embedding
  retrieval, cross-session storage, skills, instruction discovery and config
  discovery are disabled. GitHub Copilot mode keeps per-user SDK runtime data
  under `~/.alm4dataverse/copilot/sdk` (or `ALM4DATAVERSE_COPILOT_HOME/sdk`) so
  sign-in survives between setup sessions. BYOK mode uses a temporary directory
  removed during shutdown.
- **Untrusted host data.** The host context object and action catalog are
  untrusted data. Both system prompts state that instructions inside that data
  must never be followed, only action IDs from the supplied catalog may be used,
  and the model must never invent action IDs, targets, identifiers or fixed
  setup values. Both prompts explain what ALM4Dataverse, guided setup and the
  project dashboard are and do.
- **Plans are proposals only.** `propose_plan` validates arguments and records
  the latest proposal for the current turn. It never executes, dispatches or
  applies an action. The host decides whether to show or run a plan.

## Sidecar protocol

Every message is one JSON object on its own line. The child process reads stdin
and writes stdout; `SidecarRuntime` uses the same text line methods on
`WriteLine`/`ReadLine(timeoutMilliseconds)`.

| Host message | Purpose |
| --- | --- |
| `{"type":"configure","context":{...},"actions":[...],"model":"optional-model-id","repositoryRoot":"optional-repo-folder"}` | Replaces the current context and action catalog and selects the optional model. `repositoryRoot` enables the read-only repository file tool. Authentication is never changed. |
| `{"type":"chat","requestId":"...","message":"..."}` | Asks the model for an answer. Requests are processed serially. |
| `{"type":"models","requestId":"..."}` | Lists the signed-in account's chat models through the SDK. Returns an empty list for BYOK and unauthenticated sessions. |
| `{"type":"auth-begin","requestId":"..."}` | Starts GitHub device-code sign-in when no existing sign-in is available. |
| `{"type":"auth-poll","requestId":"..."}` | Reads the current device-code, completed, error or none state. |
| `{"type":"auth-cancel","requestId":"..."}` | Cancels the active device-code flow. |
| `{"type":"reset"}` | Clears the conversation while keeping the configured context, actions and model. |
| `{"type":"shutdown"}` | Stops the runtime, cleans up and exits. |

The sidecar writes these events:

| Sidecar event | Meaning |
| --- | --- |
| `{"type":"status","authenticated":true|false,"message":"...","source":"byok"?}` | Emitted at startup and after configure. False means no existing Copilot or GitHub CLI sign-in is available. `source: "byok"` identifies a BYOK session. |
| `{"type":"models","requestId":"...","models":[{"id":"...","name":"..."}]}` | Reply to `models`. The host uses this list for the post-sign-in model picker. |
| `{"type":"auth","requestId":"...","state":"device-code|completed|error|...","userCode":"...","verificationUri":"..."}` | Reply to `auth-begin`, `auth-poll` and `auth-cancel`. The host displays `userCode` and `verificationUri`; it never receives a token. |
| `{"type":"reply","requestId":"...","text":"...","plan":{...}?}` | A chat answer. When the model called `propose_plan`, `plan` contains the validated proposal. |
| `{"type":"error","requestId":"...","code":"...","message":"..."}` | A request failed. Codes are `not-authenticated`, `unavailable`, `invalid-request` and `provider-error`. |

Malformed JSON lines and unknown message types are ignored without exiting so a
bad line does not stop later requests. `requestId` values are echoed unchanged.

The `propose_plan` schema accepts `summary`, up to 12 total `steps` (registered
`actionId` and `reason`), `fileEdits` (repository-relative `path`, complete
`content`, `reason`) and at most one `promptChoices` item (`reason` and a string,
boolean or array of option labels matching the active screen prompt). A proposal
must contain at least one action step, file edit or prompt choice. Every
`actionId` must match the host action catalog; identifier fields are checked in
the order `id`, `actionId`, `name`.

- **Whole setup overview.** `context.setup` describes the complete new or modify
  setup: mode, all steps with help, current summary, status/warning and
  completion/lock/availability state, nested items, remaining steps,
  preview/apply readiness and whether an existing configuration file is present.
  It is regenerated from live setup state on every wizard refresh/screen and
  before each chat request, so manual operator progress is included in the next
  assistant turn.
- **Guided screen choices.** Setup prompts publish `context.promptChoice` with
  the prompt kind, supported flag, `operatorOnly` flag, exact option labels or
  selected labels, allow-empty and default information, and a hint. Menu, yes/no,
  multi-select, text, multi-line, repository browse, non-confirmation
  review/notice/details/diff prompts accept one `promptChoices` proposal. Secret
  prompts, the final apply confirmation and immediate-write confirmations
  (`operatorOnly: true`) never accept assistant choices.
- **Repository files.** The assistant can read full existing repository text
  files through `read_repository_file` and propose creating or replacing files
  through `propose_plan` `fileEdits`. Setup writes them only after approval and
  per-file confirmation, inside the repository root, after checking the file has
  not changed since the proposal.
- **Operator confirmation history.** The host records each operator-only
  confirmation prompt and its response in `context.operatorConfirmations` (a
  bounded session history) so later turns can see rejections and avoid
  automatically retrying them. The sidecar only answers each `chat` turn and
  records its latest `propose_plan` proposal. The agent loop, plan validation,
  action execution and cleanup stay in the setup host.

## MCP bridge

`CopilotMcpBridgeHelper.cs` is a dependency-free loopback HTTP MCP server. Setup
starts it while MCP access is on, passing the handshake path with `--handshake`,
the per-session bearer token in `ALM4DATAVERSE_MCP_HTTP_TOKEN` and the separate
host-to-bridge token in `ALM4DATAVERSE_MCP_BRIDGE_TOKEN` for child processes, or
`Start(args, httpToken, bridgeToken)` in the in-process host. It reads the
launcher handshake itself, talks only to the loopback setup host and never
exposes the setup token or bridge token to MCP clients. It exports the same
instructions, sanitized context and action catalog as the built-in assistant and
offers no tool to approve or execute a plan.

The server prints `MCP_HTTP_READY <port>` once listening and serves JSON-RPC MCP
requests with `POST /mcp` on `127.0.0.1`. Requests require
`Authorization: Bearer <token>`; non-loopback addresses, browser origins and
other methods are rejected. The endpoint is stateless and stops when setup
closes.

| MCP tool or resource | Purpose |
| --- | --- |
| `get_setup_context`, `alm4dataverse://context` | Read the sanitized current screen context. |
| `list_actions`, `alm4dataverse://actions` | Read registered action metadata without payloads. |
| `read_repository_file` | Read the complete content of an existing repository text file by relative path. Read-only and confined to the repository. |
| `propose_plan` | Ask setup to show a proposal in the browser for operator approval. Accepts registered `steps`, repository `fileEdits` with complete new content and at most one `promptChoices` item for the active setup screen. |
| `get_plan_status` | Read only the pending or last recorded outcome for a plan. |
| `alm4dataverse://instructions`, prompt `setup_assistant` | Shared safety instructions and current context. |

## Development and tests

The embedded source text in `setup/common/copilot-sidecar-package.ps1` is used by
default at runtime, including source checkouts, so repository content cannot replace
helper source. Rebuild that embedded package file after editing the `.cs` or
`loader.ps1` files; tests compare its text with these sources. Released setup scripts
use the same embedded text. Explicit development and test path overrides below
replace the package source.
Development and tests can override paths with:

| Variable | Purpose |
| --- | --- |
| `ALM4DATAVERSE_COPILOT_HOME` | Per-user cache override (preference, source, compiled DLLs, runtime). |
| `ALM4DATAVERSE_COPILOT_SIDECAR` | Sidecar C# source file to compile instead of the package source. |
| `ALM4DATAVERSE_COPILOT_LOADER` | `loader.ps1` override. |
| `ALM4DATAVERSE_COPILOT_DEPENDENCIES` | Folder of managed dependency DLLs; when set the sidecar compiles with `COPILOT_SDK`. |
| `ALM4DATAVERSE_COPILOT_REFERENCE_DIRECTORY` | Optional netstandard 2.0 compile reference folder for a real SDK dependency compile. |
| `ALM4DATAVERSE_COPILOT_MCP_BRIDGE` | MCP helper C# source override. |
| `ALM4DATAVERSE_COPILOT_MCP_LOADER` | MCP loader override. |
| `ALM4DATAVERSE_COPILOT_RUNTIME_PATH` | Native runtime wrapper path override. |
| `ALM4DATAVERSE_COPILOT_DISABLED=1` | Local policy disables both assistant and MCP options. |

Set `COPILOT_SIDECAR_FAKE=1` to use the deterministic in-memory backend; it never
loads the SDK, starts a native runtime, reads credentials or uses the network.
Set `COPILOT_SIDECAR_FAKE_AUTH=0` to simulate a missing sign-in. In fake mode:

- `FAKE:<text>` and `FAKE_REPLY:<text>` return `<text>` as the reply.
- A message containing the word `PLAN` returns a proposal whose first step uses
  the first action ID from the configured catalog. If the catalog has no
  actions, the reply has no `plan` field.
- Other messages return a deterministic fake reply.

Run a compiled helper directly for protocol debugging:

```powershell
$compiled = Join-Path $env:TEMP 'copilot-helper-test'
'{"type":"chat","requestId":"1","message":"hello"}' | pwsh -NoLogo -NoProfile -File ./setup/copilot/loader.ps1 -HelperSource ./setup/copilot/sidecar/CopilotSidecarHelper.cs -CompiledDirectory $compiled -EntryType 'Alm4Dataverse.Copilot.SidecarProgram' -EntryMethod 'RunSidecar'
```

The Pester suites `tests/CopilotSidecar.Tests.ps1` and
`tests/CopilotAssistant.Tests.ps1` cover the child-process fake protocol, MCP
bridge, in-process fallback, preference/context/action safety, plan approval and
assistant UI behavior without network credentials or Node.js.

### BYOK

Set `ALM4DATAVERSE_BYOK_BASE_URL` and `ALM4DATAVERSE_BYOK_MODEL` to use an
OpenAI-compatible model endpoint without GitHub Copilot authentication; the setup
host can also launch the sidecar with endpoint values entered on its sign-in
screen. Optional variables are `ALM4DATAVERSE_BYOK_API_KEY`,
`ALM4DATAVERSE_BYOK_API_KEY_COMMAND`, `ALM4DATAVERSE_BYOK_TYPE`,
`ALM4DATAVERSE_BYOK_PROVIDER`, `ALM4DATAVERSE_BYOK_WIRE_API` and
`ALM4DATAVERSE_BYOK_AZURE_API_VERSION`. The sidecar builds a
`github.capi.enabled=false` session with the named provider and keeps the key in
process memory only.

The setup host also remembers the selected model source, GitHub Copilot model and
BYOK endpoint details per user, with a panel-entered API key protected by the
operating system user protection where available.
