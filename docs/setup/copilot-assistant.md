# GitHub Copilot and MCP access (EXPERIMENTAL)

Guided setup and the project dashboard can show an optional assistant in a side panel. The UI calls it **GitHub Copilot for ALM4Dataverse**; it is powered by the GitHub Copilot SDK.
It can explain the whole new or modify setup, guide the current screen choice, read
existing repository files, suggest values, and prepare plans using actions registered
by setup, including edits to repository files. High-risk actions and repository file
edits wait for your approval in the browser. When you give GitHub Copilot an objective,
it can work as an agent through ordinary setup screens, pause for operator-only
confirmations and secret inputs, and resume after you answer; **Stop** ends agent
control at any time.

> [!NOTE]
> **EXPERIMENTAL:** The assistant is optional and off by default. The rest of setup works
> unchanged when it is off, unavailable, or blocked by policy.

## Compare the options

Choose the way you want an agent to help before turning anything on:

| Option | Choose it when | Needs | Runs low-risk setup steps automatically? | Plan approval and limits |
| --- | --- | --- | --- | --- |
| **GitHub Copilot** in the assistant panel | You want in-browser help explaining the current screen or dashboard and guiding low-risk setup steps. | A GitHub Copilot or GitHub CLI sign-in, or GitHub device-code sign-in, plus the helper compiled on this computer and pinned NuGet packages, compile references and native runtime downloaded the first time you turn it on. | Yes. After you give it an objective, ordinary low-risk screen choices run automatically. | High-risk steps and repository file edits wait for **Approve plan** and their own confirmation. Operator-only confirmations and secrets are always answered by you. Use **Stop** to end agent control after the current operation. |
| **BYOK endpoint** in the assistant panel | You want the same in-browser panel with your own model endpoint, without a GitHub Copilot sign-in or subscription. | The helper compiled on this computer, pinned NuGet packages, compile references and native runtime downloaded the first time you use BYOK, and a supported HTTP or HTTPS model endpoint, model name, optional API key and provider type (`openai`, `azure`, `anthropic` or `google`), entered in the panel or with `ALM4DATAVERSE_BYOK_*` variables. | Yes, with the same auto-run and **Stop** behavior as GitHub Copilot. | The same plan approval and step confirmations as GitHub Copilot. The model must support tool calling. Non-secret choices are remembered per user; the API key is protected by the operating system when saved. |
| **Use MCP** with your own AI assistant | Your own MCP-capable assistant should read the current setup context and propose plans while setup is open. | The helper compiled on this computer; MCP downloads no packages or runtime. It also needs the loopback endpoint URL and per-session bearer token shown in the panel. No GitHub Copilot sign-in or BYOK setup is needed. | No. MCP has no tool to run or approve actions. | Every plan appears in setup for you to approve or dismiss, and each high-risk step or file edit is confirmed again. The endpoint and token are valid only for the open setup session. |
| **`alm4d` CLI** with a coding agent | You need unattended configuration changes, plans, day-2 operations or scripts outside the guided wizard. | PowerShell 7.2 or newer, Git, provider authentication and explicit target selectors. Structured output uses `--output json` or `--ndjson`. | The calling agent chooses and runs each command; the CLI does not run a built-in chat loop. | Mutations plan first and require confirmation or `--yes`. Use change sets and review the plan before applying. See [Using the CLI from agents](../cli/agents.md). |

The rest of this page covers the in-browser assistant and MCP bridge. For the CLI
workflow, option comparison and troubleshooting, use the
[CLI agent guide](../cli/agents.md). If you do not use any of these options, guided
setup works normally with no runtime download or model connection.

## Turn it on

Choose **GitHub Copilot** in the bottom-right corner of browser setup. Review the consent
text, then choose one of two options:

- **Turn on GitHub Copilot** prepares the helper under `~/.alm4dataverse/copilot`
  and uses an existing GitHub Copilot sign-in on the computer. The Copilot SDK also
  accepts an existing GitHub CLI sign-in. When none exists, setup starts GitHub
  device-code sign-in. Setup never reads or stores the token itself.
- **Use MCP** starts a local HTTP MCP endpoint for your own AI assistant. It needs no
  GitHub Copilot sign-in or BYOK setup, makes the same safe context and action catalog
  available through the local bridge, and does not enable the built-in assistant.

You do not need Node.js, the .NET SDK or administrator rights. Setup embeds the helper
C# source text, not a compiled binary, and compiles it with the Roslyn compiler that
ships with PowerShell 7 or the embedded PowerShell 7 SDK host. Nothing is downloaded
when setup starts, when you open the assistant panel, or while you review the options.
The large downloads begin only when you first ask the built-in assistant to start, for
example when you choose **Turn on GitHub Copilot** or **Use BYOK**. Setup then:

1. writes the helper source into the current user's cache under
   `~/.alm4dataverse/copilot`;
2. downloads the pinned .NET SDK assemblies, their dependencies and the netstandard
   compile references from `api.nuget.org`, and the pinned Copilot native runtime from
   its GitHub release; the panel shows the current package or runtime, percentage and
   bytes as each file streams, then the verification and extraction step;
3. verifies the pinned SHA-256 hashes and extracts the files under
   `~/.alm4dataverse/copilot`; and
4. compiles the helper source into that cache on first use.

That first opt-in therefore needs access to `api.nuget.org` and `github.com` (plus
`tar`, included on Windows 10/11, Linux and macOS). MCP access compiles only the
self-contained MCP helper source and downloads no packages or runtime. If the download,
install or compile fails, the assistant panel reports the error as unavailable, lists
the failed step and the rest of setup continues normally. Later starts reuse the
verified cache without downloading again.

The helper runs in a child PowerShell process when a PowerShell 7 executable is
available. The XrmToolBox and Power Platform ToolBox launchers can also run without a
PowerShell installation because they host the PowerShell 7 SDK directly: in that case
setup compiles and runs the helper in-process on a background thread in an isolated
load context, with the same approval, confirmation history and **Stop** behavior.
Embedded in-process hosting has less crash isolation than a child process because the
SDK and native runtime share the launcher process. If the host uses a Windows
PowerShell 5.1 engine or has no Roslyn compiler, the optional assistant reports
unavailable and the rest of setup works normally. Development and tests can override the
helper source with `ALM4DATAVERSE_COPILOT_SIDECAR`, `ALM4DATAVERSE_COPILOT_LOADER` and
`ALM4DATAVERSE_COPILOT_DEPENDENCIES`; no system Node.js is used.

If no existing Copilot sign-in is found, setup starts GitHub **device-code sign-in**:
open the shown GitHub sign-in page, enter the one-time code, and the panel moves to
ready when GitHub confirms it. You can also sign in with `gh auth login` or the Copilot
CLI and choose **Check again**, or choose **Use BYOK instead**. Setup never substitutes
its own provider token.

The sign-in screen also offers **Use your own model endpoint (BYOK)**. Enter the
endpoint URL, model name, optional API key and provider type directly there. An
**Environment variables** link opens a popup listing the `ALM4DATAVERSE_BYOK_*`
variables that can preconfigure the same values. BYOK does not require a GitHub
Copilot sign-in; the non-secret endpoint details and model are remembered for the
current user as described in [Remembered choices](#remembered-choices), and the API
key is protected with operating system user protection rather than kept in plaintext.

Once the assistant is ready:

- With **GitHub Copilot**, use the model picker under the message box to choose from
  the models the Copilot SDK reports for the signed-in account. The selection applies
  to the next message.
- With **BYOK**, use the model text box under the message box to enter another model
  name for the configured endpoint and choose the check button or press Enter.

The device-code sign-in is driven through the SDK runtime on this computer. Setup
shows the code and verification page, waits in the background while the operator
finishes in the browser, and never receives the resulting GitHub token. Cancelling the
prompt cancels the pending flow. Sign-in data is kept by the SDK runtime under the
current user's `~/.alm4dataverse/copilot/sdk` folder so later setup sessions stay signed in.

The preference is stored for the current user, not in the application repository. Set
`ALM4DATAVERSE_COPILOT_DISABLED=1` (or `true`) to disable both options on a computer.
Repository content cannot enable the assistant. Clear the variable and start setup
again to make the options available.

### Bring your own key (BYOK)

Enter the endpoint details on the sign-in screen, or set these environment variables
before starting setup to use your own OpenAI-compatible model endpoint instead of
GitHub Copilot sign-in:

| Variable | Required | Purpose |
| --- | --- | --- |
| `ALM4DATAVERSE_BYOK_BASE_URL` | Yes | Model endpoint URL, for example `https://my-model.example/v1`. |
| `ALM4DATAVERSE_BYOK_MODEL` | Yes | Model or deployment name sent to that endpoint. |
| `ALM4DATAVERSE_BYOK_API_KEY` | Provider-dependent | Key kept only in host and helper memory; never written to setup state or logs. |
| `ALM4DATAVERSE_BYOK_API_KEY_COMMAND` | Optional | Command run before a request to obtain a fresh key. |
| `ALM4DATAVERSE_BYOK_TYPE` | Optional | `openai` (default), `azure`, `anthropic` or `google`. Use `azure` for Azure OpenAI hosts. |
| `ALM4DATAVERSE_BYOK_PROVIDER` | Optional | Local provider name used in the session, default `byok`. |
| `ALM4DATAVERSE_BYOK_WIRE_API` | Optional | `completions` (default) or `responses` for OpenAI/Azure endpoints. |
| `ALM4DATAVERSE_BYOK_AZURE_API_VERSION` | Optional | Azure OpenAI API version when using the versioned route. |

BYOK does not require a GitHub Copilot subscription and does not read GitHub
credentials. The model must support tool calling for plan proposals. The consent
panel identifies BYOK by model and host without displaying the key. The SDK marks its
multi-provider BYOK configuration as experimental, so keep the helper package pinned.

### Remembered choices

Setup remembers the non-secret model source, GitHub Copilot model choice, BYOK endpoint
details and BYOK model for the current user in
`~/.alm4dataverse/copilot/preference.json`. An API key entered in the panel is
protected with the operating system user protection (DPAPI on Windows) and is never
stored in plaintext. If operating system protection is unavailable, the key is not
saved and must be entered again next time. An API key or key command provided through
`ALM4DATAVERSE_BYOK_*` environment variables stays in memory only and is never written
to the preference file, including when the BYOK model changes. Saved panel values take
precedence over environment defaults, and blank saved fields still fall back to the
environment variables above. GitHub sign-in is remembered by the Copilot SDK runtime
so later setup sessions stay signed in.

## Use the built-in GitHub Copilot

Open **GitHub Copilot** while a setup screen or the project dashboard is visible. The assistant
receives a small, sanitized projection of the current screen:

- Setup prompts contribute their heading, kind, message, full guidance lines and
  actions, the same setup guide link that F1 opens with a hint to offer it when more
  help is needed, plus `promptChoice` describing the live screen's selectable options,
  current selection, default, allow-empty state and whether the prompt is an
  operator-only confirmation. Secret prompts never expose or accept assistant values.
  File contents are not included.
- After an operator-only confirmation has been answered, `operatorConfirmations` lists
  the confirmation prompts that setup showed (title, kind, immediate-action or
  final-apply type, guidance) together with the operator's recorded response (`Yes`,
  `No`, `Back` or `Cancelled`). The bounded session history lets a later agent turn
  know what was declined and avoid retrying it automatically. Secret values are never
  recorded.
- The dashboard contributes its branch and environment state.
- Every setup screen also carries `setup`, the sanitized overview of the whole setup:
  whether it is a new repository or a modification, all steps with help, current
  summary, warnings and completion/lock/availability state, nested items, remaining
  steps, preview/apply readiness and whether an existing configuration file is present.
  Setup regenerates it from live setup state on every screen and wizard board refresh,
  and sends the latest context before each chat turn, so steps the operator completed
  manually are reflected with their updated summaries and warnings when they ask for
  help again.
- The current application repository contributes a repository-relative list of existing
  files. The assistant can call its read-only `read_repository_file` tool to read the
  complete content of an existing repository text file when needed.
- Tokens, passwords, credentials and token-like values are removed. Unusual property
  names and embedded secrets are rejected or redacted before a request is sent.

Ask questions in the panel. The assistant can stay oriented to the whole new or modify
setup while guiding the choice on the current screen. When it proposes a plan, setup
renders it from its registered action metadata. A plan can include one screen choice
as `promptChoices` (for example a menu label, Yes/No boolean, array of multi-select
labels or text value) matching `context.promptChoice`; the host validates it against
the live prompt and shows it in the approval card. It can also propose creating or
replacing repository files with complete new content, for example to add a hook script.
File edits are shown by path and reason; their content stays in the host and is written
only after you approve the plan and confirm each file change. A file edit is rejected
if the file changed after the plan was prepared. Choose **Approve plan** or dismiss it.
The browser sends only action identifiers, confirmed file-edit paths and a single-use
plan token; the host still owns the executable payloads. High-risk steps and file
edits ask again before running. When you give GitHub Copilot an objective, it can also
run as an agent: plans with only ordinary screen choices or other low-risk steps run
automatically, each completed action appears as a distinct `Agent action` row in the
chat, the run pauses for operator-only confirmations and secrets, and **Stop** ends
control after the current operation. See
[Work as an agent across setup screens](#work-as-an-agent-across-setup-screens).
If the current state changes, action identifiers no
longer match the catalog and a screen choice no longer matches the active prompt; the
plan is rejected without running.

Messages are kept for the setup session only. The helper's only tools are the
read-only repository file reader and `propose_plan`, which records a proposed plan. It
never receives general shell, web, write-file, MCP or memory tools, and it cannot edit
files directly.

### Work as an agent across setup screens

Give the assistant an objective in the message box, for example to set up a project.
Setup then drives a bounded agent loop while the panel is open:

- Ordinary screen choices and other plans without high-risk steps or repository file
  edits run automatically as the next part of the objective. After each step, setup
  sends the model the refreshed setup overview and the new screen's context.
- A plan with a high-risk action or repository file edit waits for **Approve plan**.
  The browser also asks its own confirmation for each high-risk step and file change
  before running it.
- When setup reaches an operator-only confirmation or secret prompt, the agent pauses
  and the panel explains why. Complete that prompt normally in setup; the agent
  receives the next screen's context and continues after your answer. Setup records
  each operator-only confirmation prompt and your response in
  `context.operatorConfirmations`. If you reject or back out of a confirmation, the
  model is told what was shown and that you answered No, Back or Cancelled, and its
  instructions forbid automatically retrying the same action without addressing your
  choice.
- Use **Stop** in the assistant panel, or close the assistant panel, to stop the agent
  after the current operation finishes. Dismissing a plan or a validation or execution
  failure also stops the run. The loop also stops after a bounded number of turns.
- Each completed agent action is logged in the chat transcript as `Agent action: ...`
  in the model-visible transcript, and rendered in the panel as a distinct compact
  action row with a check icon rather than assistant prose. Warnings such as an
  operator stop and errors such as a stopped plan use their own notice rows, so
  generated answers and host-recorded events are visually separate.

The MCP option does not run this host-side agent loop. Your own MCP assistant sees the
same context — including `context.operatorConfirmations` with previous prompt titles
and responses — and action catalogue, and proposes plans, but every MCP plan waits in
setup for your approval.

## Registered actions

The assistant can propose only actions the open screen has registered. The preview
currently includes:

- Setup board: jump to any available setup step, including nested rows whose parent
  steps are currently enabled, open an available setup step, run **Preview changes**,
  and run **Apply changes**. A plan can start one board action at a time. Applying
  changes always asks for its own confirmation.
- Project dashboard: start an **EXPORT** from a branch with a development environment,
  and approve any environment with exactly one unambiguous pending deployment.
  Approval always asks for its own confirmation.
- **IMPORT** is not offered as an assistant action because the dashboard does not
  currently expose artifact readiness in its snapshot. Feature editors remain under the
  operator's control; the assistant can explain and point to them.
- **Guided screen choices:** all non-secret configuration screens are answerable:
  menu, yes/no, multi-select, text, multi-line, repository browse, non-confirmation
  change review, notice acknowledgement, action details and file diff close actions.
  A plan answers one screen prompt at a time; after it is applied and the prompt
  advances, the assistant receives the refreshed setup overview and the next
  prompt's choice options. The assistant never invents labels, paths or values outside
  the supplied context.
- **Operator-only confirmations:** the final confirmation that applies changes
  (`confirmation: true` / **Yes, apply changes**) and dangerous immediate-write
  confirmations (for example creating repositories, projects, projects' Entra service
  principals/applications/client secrets, installing extensions, changing repository
  permissions, force-pushing shared repositories, or exiting without applying) are
  marked `operatorOnly: true` and cannot be included in an assistant plan. The
  assistant may explain them but the operator must answer them in the normal setup
  UI. Secret inputs remain operator-only too. Each answered operator-only confirmation
  is added to `context.operatorConfirmations`, including rejected confirmations, so the
  assistant can respond to the operator's decision instead of proposing it again.

## Use your own AI assistant with MCP

After choosing **Use MCP** on the initial assistant screen, setup starts a loopback-only
HTTP MCP endpoint for the current setup session and shows its URL, such as:

```text
http://127.0.0.1:<port>/mcp
```

Add that URL as an HTTP MCP server in your MCP-capable assistant while setup is open.
The request needs the session's `Authorization: Bearer <token>` header. The panel hides
the token and provides **Copy token** for copying it into your MCP client
configuration.

The endpoint accepts only loopback connections, rejects browser-origin requests and
requires the per-session bearer token. It stops when you turn MCP access off or close
setup. The bridge reads the launcher handshake itself and keeps the setup session token
out of the MCP conversation.

The MCP server exposes:

- Instructions resource `alm4dataverse://instructions`.
- Context resource `alm4dataverse://context` and action resource
  `alm4dataverse://actions`.
- Tools `get_setup_context`, `list_actions`, `read_repository_file`, `propose_plan`
  and `get_plan_status`.

There is no MCP tool to approve or execute a plan. `propose_plan` sends a proposal to
the open setup host; the plan appears in the setup browser for the operator to approve
or dismiss. The proposal can contain registered action steps and repository file
edits with complete new content. `read_repository_file` reads the complete content of
an existing repository text file by a repository-relative path, with the same read-only
containment rules as the built-in assistant; the host reveals the repository root only
to the bridge process through a separate session token. `get_plan_status` reports
whether a plan is pending approval, completed, failed, rejected, or no longer current.
The MCP prompt `setup_assistant` combines the instructions with the current sanitized
context.

## Embedding and cleanup

The panel is part of the existing loopback setup page, so XrmToolBox and Power Platform
ToolBox need no launcher integration for it. Device-code sign-in opens the GitHub
verification page only after the operator chooses to open it; setup never handles the
token. The helper and the loopback HTTP MCP bridge use the current user's cache. Setup
stops both helpers when setup closes: a child helper process is shut down or killed,
while an in-process helper runtime is stopped and its isolated load context unloaded.
Turning MCP access off stops the HTTP endpoint immediately. The endpoint URL and token
are valid only for the current setup session.

## Troubleshooting

- **Assistant is disabled or not offered:** check that
  `ALM4DATAVERSE_COPILOT_DISABLED` is not set to `1` or `true` in the environment
  starting setup. Repository content cannot enable or disable the assistant. Clear
  the variable and start a new setup session.
- **No existing Copilot sign-in:** setup starts GitHub device-code sign-in and shows
  the code and link. Enter the code there, or choose **Use your own endpoint (BYOK)
  instead** to enter an endpoint on the sign-in screen. You can also sign in with
  `gh auth login` / the Copilot CLI and choose **Check again**.
- **BYOK endpoint fails:** check that the endpoint URL is `http` or `https` without a
  username or password in the URL, that the model name is correct for that provider,
  and that the provider type (`openai`, `azure`, `anthropic` or `google`) and API key
  match it. Enter the corrected values again. The sign-in screen keeps the non-secret
  values you entered; enter the key again if it was not kept from the environment.
  If the model cannot call tools, plan proposals will not work.
- **BYOK key is not remembered:** the non-secret endpoint, model, provider type and
  model source are saved for the current user, but saving the API key needs operating
  system user protection. If protection is unavailable, enter the key again next
  session. The key is never written to setup state or logs.
- **Model list is empty or a model request fails:** with GitHub Copilot, confirm the
  account is signed in and choose a model reported by the model picker. With BYOK,
  type the model name in the text box under the message box and choose the check
  button or press Enter. A quota, subscription or provider error appears in the chat;
  check the account or endpoint, switch to another model, or use BYOK instead of
  retrying the same request unchanged.
- **Runtime download fails:** check access to `api.nuget.org` and the GitHub release
  downloads for `github-copilot-1.0.129-<platform>.tgz`, that `tar` is on PATH, and
  write access to the current user's cache under `~/.alm4dataverse/copilot`. The panel
  shows which package or runtime is downloading and the transfer progress, so a failed
  step identifies where the connection stopped. Setup verifies the pinned SHA-256
  hashes of every package and the native runtime. If MCP alone is enough, **Use MCP**
  needs none of those downloads. The panel reports the error as unavailable and setup
  continues normally.
- **Helper cannot compile:** the built-in assistant needs PowerShell 7 with Roslyn or
  an embedded PowerShell 7 SDK host. On Windows PowerShell 5.1, install PowerShell 7
  or open setup from the XrmToolBox or Power Platform ToolBox launcher. If the launcher
  itself uses a Windows PowerShell 5.1 engine, the optional assistant reports
  unavailable while normal setup continues.
- **Plan stopped:** the screen state changed or a registered step failed. Read the
  message in the panel, refresh the screen, and prepare a new plan.
- **Agent stopped:** choose **Stop** to end agent control after the current operation
  finishes; it does not interrupt an operation already in progress. Dismissing a
  waiting plan also stops the run. A plan that stops because the screen changed or a
  registered step failed reports the reason in the chat.
- **Screen choice rejected:** the prompt changed, the choice label/value no longer
  matches the visible options, or the prompt is a secret or operator-only
  confirmation. The operator must answer the applied-changes or immediate-action
  confirmation in setup; reopen the current screen and prepare a new plan from its
  updated `promptChoice` guidance for ordinary choices.
- **Operator rejected a confirmation:** the assistant receives what setup showed and
  your recorded answer (`No`, `Back` or `Cancelled`), and its instructions forbid
  retrying the same rejected action automatically. Answer the prompt normally if you
  want to continue, or send a new objective.
- **MCP client cannot connect:** keep the setup page open, use the loopback HTTP
  endpoint shown in the panel, and click **Copy token** to fill the `Authorization:
  Bearer` header in your MCP client. Only loopback connections are accepted and
  browser-origin requests are rejected. If the panel says the HTTP endpoint is
  unavailable, turn MCP access off and on again. The endpoint and token change each
  setup session and stop when setup closes.
- **MCP plan was not accepted:** MCP clients cannot approve or execute plans, and a
  new proposal is rejected while another plan is waiting in setup. Approve or dismiss
  the waiting plan in the browser, then propose the changed plan again.
