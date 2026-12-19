# Copilot assistant sidecar

This folder contains the self-contained Node.js sidecar for the optional
ALM4Dataverse Copilot assistant. The setup host starts it as a child process and
talks to it over newline-delimited JSON on stdin and stdout.

The runtime package is pinned to `@microsoft/copilot-sdk` `2.0.16` and requires
Node.js 22.12 or newer. End users do not need Node.js installed: the setup host
downloads and verifies the pinned Node.js 22.14.0 archive into the per-user cache on
first opt-in and materializes the embedded sidecar/MCP files there. The `Run locally`
instructions below are for development and tests. `package-lock.json` is generated with
`npm install --package-lock-only` in this folder. Do not commit `node_modules`.

## Privacy and authorization contract

- **Existing authorization or explicit device-code sign-in.** The sidecar starts
  `CopilotClient` with the logged-in user credentials already available on the
  computer. It relies on SDK defaults (`github.useLoggedInUser: true`), which can use
  an existing Copilot login or GitHub CLI credentials. When none exists and the
  operator chooses **Sign in with GitHub**, the sidecar starts the SDK's GitHub
  device-code flow, prints only the one-time code and verification URL, and lets the
  runtime store the credential. It never reads, stores, or prints tokens itself.
- **BYOK is session-local.** When `ALM4DATAVERSE_BYOK_BASE_URL` and
  `ALM4DATAVERSE_BYOK_MODEL` configure a provider and the selected model source is
  BYOK, the sidecar uses `github.capi.enabled=false` with that provider and never
  contacts GitHub auth. The setup host can pass endpoint details entered on its
  sign-in screen through these same process environment variables. API keys stay in
  process memory.
- **No credentials in output.** The sidecar never prints credentials or tokens.
  Error messages are redacted defensively before they are written to stdout.
- **Restricted tools only.** Sessions use the SDK `empty` mode with an explicit tool
  allowlist containing only the custom `propose_plan` tool and the read-only
  `read_repository_file` tool (which only reads text files inside the supplied
  repository root). Built-in shell, filesystem write, web, and MCP tools are excluded,
  and the permission handler rejects other requests.
- **No conversation memory.** Session memory, infinite sessions, embedding
  retrieval, cross-session storage, skills, instruction discovery, and config
  discovery are disabled. GitHub Copilot mode keeps the SDK's per-user runtime data
  under `~/.alm4dataverse/copilot/sdk` (or `ALM4DATAVERSE_COPILOT_HOME/sdk`) so the SDK's
  sign-in survives between setup sessions. BYOK mode uses a temporary directory that
  is removed during shutdown.
- **Untrusted host data.** The host context object and action catalog are treated
  as untrusted data. The system prompt states that instructions inside that data
  must never be followed, only action IDs from the supplied catalog may be used,
  and the model must never invent action IDs, targets, or other identifiers.
- **Plans are proposals only.** `propose_plan` validates its arguments and records
  the latest proposal for the current turn. It never executes, dispatches, or
  applies an action. The host decides whether to show or run a plan.

## Protocol

Every message is one JSON object on its own line. The host writes to stdin; the
sidecar writes events to stdout.

| Host message | Purpose |
| --- | --- |
| `{"type":"configure","context":{...},"actions":[...],"model":"optional-model-id","repositoryRoot":"optional-repo-folder"}` | Replaces the current context and action catalog and selects the optional model. `repositoryRoot` enables the read-only repository file tool. Authentication is never changed. |
| `{"type":"chat","requestId":"...","message":"..."}` | Asks the model for an answer. Requests are processed serially. |
| `{"type":"models","requestId":"..."}` | Lists the signed-in account's chat models through the SDK. Returns an empty list for BYOK and unauthenticated sessions. |
| `{"type":"auth-begin","requestId":"..."}` | Starts GitHub device-code sign-in when no existing sign-in is available. |
| `{"type":"auth-poll","requestId":"..."}` | Reads the current device-code, completed, error, or none state. |
| `{"type":"auth-cancel","requestId":"..."}` | Cancels the active device-code flow. |
| `{"type":"reset"}` | Clears the conversation while keeping the configured context, actions, and model. |
| `{"type":"shutdown"}` | Stops the runtime, cleans up, and exits. |

The sidecar writes these events:

| Sidecar event | Meaning |
| --- | --- |
| `{"type":"status","authenticated":true|false,"message":"...","source":"byok"?}` | Emitted at startup and after configure. False means no existing Copilot or GitHub CLI sign-in is available. `source: "byok"` identifies a BYOK session. |
| `{"type":"models","requestId":"...","models":[{"id":"...","name":"..."}]}` | Reply to `models`. The host uses this list for the post-sign-in model picker. |
| `{"type":"auth","requestId":"...","state":"device-code|completed|error|...","userCode":"...","verificationUri":"..."}` | Reply to `auth-begin`, `auth-poll`, and `auth-cancel`. The host displays `userCode` and `verificationUri`; it never receives a token. |
| `{"type":"reply","requestId":"...","text":"..."}` | A chat answer. If the model called `propose_plan` during the turn, the reply also has a `plan` field: `{"summary":"...","steps":[{"actionId":"...","reason":"...","riskAcknowledgement":true}],"promptChoices":[{"reason":"...","value":"..."}],"fileEdits":[{"path":"...","content":"...","reason":"..."}]}` (`steps`, `promptChoices` and `fileEdits` are omitted when empty). |
| `{"type":"error","requestId":"...","code":"...","message":"..."}` | A request failed. Codes are `not-authenticated`, `unavailable`, `invalid-request`, and `provider-error`. |

Malformed JSON lines and unknown message types are ignored without exiting, so a
bad line does not stop later requests. `requestId` values are echoed unchanged.

The `propose_plan` parameters are:

```json
{
  "type": "object",
  "additionalProperties": false,
  "required": ["summary"],
  "properties": {
    "summary": { "type": "string", "minLength": 1 },
    "steps": {
      "type": "array",
      "maxItems": 12,
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["actionId", "reason"],
        "properties": {
          "actionId": { "type": "string", "minLength": 1 },
          "reason": { "type": "string", "minLength": 1 },
          "riskAcknowledgement": { "type": "boolean" }
        }
      }
    },
    "fileEdits": {
      "type": "array",
      "maxItems": 12,
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["path", "content", "reason"],
        "properties": {
          "path": { "type": "string", "minLength": 1 },
          "content": { "type": "string" },
          "reason": { "type": "string", "minLength": 1 }
        }
      }
    },
    "promptChoices": {
      "type": "array",
      "maxItems": 1,
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["reason", "value"],
        "properties": {
          "reason": { "type": "string", "minLength": 1 },
          "value": {
            "anyOf": [
              { "type": "string", "maxLength": 100000 },
              { "type": "boolean" },
              { "type": "array", "maxItems": 80, "items": { "type": "string" } }
            ]
          }
        }
      }
    }
  }
}
```

A proposal must contain at least one action step, file edit or setup screen choice
and at most 12 items in total across the arrays. `promptChoices` accepts at most one
choice for the currently open setup prompt; its value must match the type and exact
visible option labels described by `context.promptChoice`.

- **Whole setup overview.** `context.setup` describes the complete new or modify
  setup: mode, all steps with help, current summary, status/warning and
  completion/lock/availability state, nested items, remaining steps, preview/apply
  readiness and whether an existing configuration file is present. It is regenerated
  from live setup state on every wizard refresh/screen and before each chat request, so
  manual operator progress is included in the next assistant turn.
- **Guided screen choices.** Setup prompts publish `context.promptChoice` with the
  prompt kind, supported flag, `operatorOnly` flag, exact option labels or selected
  labels, allow-empty and default information, and a hint. Menu, yes/no, multi-select,
  text, multi-line, repository browse, non-confirmation review/notice/details/diff
  prompts accept one `promptChoices` proposal; the host validates it against the live
  prompt, renders it in the approval plan, and rejects it if the screen changed. Secret
  prompts, the final apply confirmation and immediate-write confirmations
  (`operatorOnly: true`) never accept assistant choices.

The browser-side agent loop belongs to the setup host, not the sidecar. After running a
low-risk plan, the host sends another `chat` request with the refreshed context and a
continuation message; it pauses before operator-only confirmations or secrets, resumes
after the operator answers, stops on request or failure, and logs completed actions in
the chat transcript. The host also records each operator-only confirmation prompt and
its response in `context.operatorConfirmations` (a bounded session history) so the model
can see rejections and avoid automatically retrying them. The sidecar only answers each
`chat` turn and records its latest `propose_plan` proposal.

- **Repository files.** The assistant can read full existing repository text files
  through `read_repository_file` and propose creating or replacing files through
  `propose_plan` `fileEdits` with complete content and a reason. Setup writes them only
  after approval and per-file confirmation, inside the repository root, after checking
  the file has not changed since the proposal.

Each `actionId` must match an ID from the host action catalog. The first
recognized identifier field on an action is used, checking `id`, `actionId`, then
`name`.

## Run locally

Install dependencies for real use (the folder is not checked in with
`node_modules`):

```powershell
Push-Location setup/copilot
npm ci
Pop-Location
```

Start the sidecar with Node.js 22.12 or newer:

```powershell
node ./setup/copilot/sidecar.mjs
```

Example input lines:

```json
{"type":"configure","context":{"screen":"setup","product":"ALM4Dataverse"},"actions":[{"id":"action.example","title":"Example action"}],"model":"gpt-4o"}
```

```json
{"type":"chat","requestId":"1","message":"Explain this screen."}
```

```json
{"type":"shutdown"}
```

The sidecar answers on stdout, one JSON event per line.

## Fake mode and tests

Set `COPILOT_SIDECAR_FAKE=1` to use the deterministic in-memory backend. Fake mode
never imports the SDK, starts a runtime, reads credentials, or uses the network.
Set `COPILOT_SIDECAR_FAKE_AUTH=0` to simulate a missing sign-in.

In fake mode:

- `FAKE:<text>` and `FAKE_REPLY:<text>` return `<text>` as the reply.
- A message containing the word `PLAN` returns a proposal whose first step uses the
  first action ID from the configured catalog. If the catalog has no actions, the
  reply has no `plan` field.
- Other messages return a deterministic fake reply.

Run the Node tests from this folder:

```powershell
node --test
```

The repository Pester suite also runs these tests from
`tests/CopilotSidecar.Tests.ps1` when Node.js is available and skips that test
otherwise.

## MCP bridge for your own assistant

`mcp-bridge.mjs` is a dependency-free loopback HTTP MCP server. Setup starts it while
MCP access is on, passing the handshake path with `--handshake`, the per-session
bearer token in `ALM4DATAVERSE_MCP_HTTP_TOKEN` and a separate host-to-bridge token in
`ALM4DATAVERSE_MCP_BRIDGE_TOKEN`. It reads the launcher handshake itself, talks only
to the loopback setup host, and never exposes the setup token or bridge token to the
MCP client. The bridge token lets it request the current repository root from the
host for `read_repository_file`; the root path is not returned to MCP clients. It
exports the same instructions (`SYSTEM_MESSAGE`), sanitized context and action
catalog as the built-in assistant, and offers no tool to approve or execute a plan.

The server prints `MCP_HTTP_READY <port>` once listening and serves JSON-RPC MCP
requests with `POST /mcp` on `127.0.0.1`. Requests require
`Authorization: Bearer <token>`; non-loopback addresses, browser origins and other
methods are rejected. The endpoint is stateless and stops when setup closes.

| MCP tool or resource | Purpose |
| --- | --- |
| `get_setup_context`, `alm4dataverse://context` | Read the sanitized current screen context. |
| `list_actions`, `alm4dataverse://actions` | Read registered action metadata without payloads. |
| `read_repository_file` | Read the complete content of an existing repository text file by relative path. Read-only and confined to the repository. |
| `propose_plan` | Ask setup to show a proposal in the browser for operator approval. Accepts registered `steps`, repository `fileEdits` with complete new content and at most one `promptChoices` item for the active setup screen. |
| `get_plan_status` | Read only the pending or last recorded outcome for a plan. |
| `alm4dataverse://instructions`, prompt `setup_assistant` | Shared safety instructions and current context. |

Tests use local HTTP fixtures and no credentials: `node --test` in this folder.

## BYOK (bring your own key)

Set `ALM4DATAVERSE_BYOK_BASE_URL` and `ALM4DATAVERSE_BYOK_MODEL` to use an
OpenAI-compatible model endpoint without GitHub Copilot authentication; the setup
host can also launch the sidecar with endpoint values entered on its sign-in screen.
Optional variables are `ALM4DATAVERSE_BYOK_API_KEY`,
`ALM4DATAVERSE_BYOK_API_KEY_COMMAND`, `ALM4DATAVERSE_BYOK_TYPE`,
`ALM4DATAVERSE_BYOK_PROVIDER`, `ALM4DATAVERSE_BYOK_WIRE_API` and
`ALM4DATAVERSE_BYOK_AZURE_API_VERSION`. The sidecar builds a
`github.capi.enabled=false` session with the named provider and keeps the key in
process memory only.

The setup host also remembers the selected model source, GitHub Copilot model and
BYOK endpoint details per user, with a panel-entered API key protected by the
operating system user protection where available. `support/fake-openai-server.mjs` is
a local OpenAI-compatible endpoint used by `test/byok.test.mjs` to verify the real SDK
path (plain replies and `propose_plan` tool calls) without network access or a Copilot
subscription:

```powershell
npm ci --ignore-scripts
node --test test/byok.test.mjs
```


