# GitHub Copilot journey captures

These screenshots were captured from the loopback setup page using the demo
dashboard and a demo action handler. No repository, pipeline, environment or tenant
was changed.

## Initial state and MCP link - `initial-state/`, `mcp-link/`

The initial capture is taken as soon as setup loads, before any user action: the
dashboard is full width and only the GitHub Copilot button is visible in the
bottom-right corner. Opening the assistant shows the two-choice screen for GitHub
Copilot and **Use MCP**. The MCP capture shows the panel after choosing **Use MCP**
from that choice screen. It lists the loopback HTTP endpoint, a masked bearer token
with **Copy token**, and what the external assistant can do, including reading
repository files, using the whole new-or-modify setup overview, and proposing screen
choices, plans or repository file edits for approval.

| Screenshot | State |
| --- | --- |
| [initial-setup.png](initial-state/initial-setup.png) | Setup just loaded with no assistant open and no user action. |
| [assistant-choice.png](initial-state/assistant-choice.png) | Initial assistant screen offering **Turn on GitHub Copilot** and **Use MCP**, with what each option does (including whole-setup guidance and guided screen choices) and what leaves the computer. |
| [mcp-panel.png](mcp-link/mcp-panel.png) | MCP link result: loopback HTTP endpoint, masked bearer token with Copy token, capabilities including reading repository files, whole-setup context, screen choices, plans and repository file edits, and controls to turn MCP off or switch to built-in GitHub Copilot. |

## Live authenticated session - `live/`

Captured with the real sidecar and the operator's existing authenticated GitHub
Copilot session (no fake auth).

| Screenshot | State |
| --- | --- |
| [01-before-enabling.png](live/01-before-enabling.png) | Dashboard before any assistant preference exists. |
| [02-consent.png](live/02-consent.png) | Pre-enable consent and data explanation. |
| [03-ready-after-enable.png](live/03-ready-after-enable.png) | Existing GitHub Copilot session accepted; the subtle model picker under the message box lists the models reported by the SDK. |
| [04-live-quota-error.png](live/04-live-quota-error.png) | First live model request returned the account's additional-usage-limit error. The error is shown in the panel without breaking setup. |

Authentication succeeded; the model response was blocked by the account's usage
limit.

## Missing sign-in state - `no-auth/`

Captured with the deterministic fake backend in unauthenticated mode to show the
pre-login states that appear when no existing Copilot or GitHub CLI sign-in exists.

| Screenshot | State |
| --- | --- |
| [01-before-enabling.png](no-auth/01-before-enabling.png) | Dashboard before enabling. |
| [02-consent.png](no-auth/02-consent.png) | Consent before enabling; there is no model picker before sign-in. |
| [03-device-code-sign-in.png](no-auth/03-device-code-sign-in.png) | Setup starts GitHub device-code sign-in automatically because no existing sign-in exists. The test backend shows the reserved sample code `ABCD-1234`. |
| [04-sign-in-required.png](no-auth/04-sign-in-required.png) | After cancelling the code, the panel offers **Sign in with GitHub**, **Check again**, and the BYOK form with direct endpoint fields and an **Environment variables** link. |
| [05-byok-environment-variables.png](no-auth/05-byok-environment-variables.png) | The **Environment variables** popup lists the `ALM4DATAVERSE_BYOK_*` variables and their meaning. |
| [06-byok-ready.png](no-auth/06-byok-ready.png) | Filling the BYOK form in fake mode reaches ready without GitHub sign-in; the BYOK panel shows the subtle icon-led model text box under the chat message box. The fake backend does not contact the example endpoint. |

## Complete BYOK journey against a fake endpoint - `byok-fake/`

Captured through the real Copilot SDK sidecar using BYOK environment variables
pointed at the local OpenAI-compatible fake endpoint in
[`setup/copilot/support/fake-openai-server.mjs`](../../../setup/copilot/support/fake-openai-server.mjs).
The fake endpoint is used as the model provider; the action execution is simulated
by the demo harness.

| Screenshot | State |
| --- | --- |
| [01-before-enabling.png](byok-fake/01-before-enabling.png) | Dashboard before enabling. |
| [02-consent.png](byok-fake/02-consent.png) | Consent identifies the configured BYOK model and host; no API key is shown. |
| [03-ready-after-enable.png](byok-fake/03-ready-after-enable.png) | Assistant ready using BYOK without GitHub Copilot auth; the panel shows an editable model text box under the chat message box, with the endpoint host in its tooltip. |
| [04-question-answered.png](byok-fake/04-question-answered.png) | Answer about checking the supplied context for project information. |
| [05-plan-review.png](byok-fake/05-plan-review.png) | `propose_plan` tool call rendered as a host-validated plan awaiting approval. |
| [06-plan-completed.png](byok-fake/06-plan-completed.png) | After approval, the simulated demo action completes and the panel reports it. |

The driver transcript is in [byok-fake/transcript.json](byok-fake/transcript.json).
The fake endpoint received only the sanitized setup context and action catalogue and
the test API key; the key was not present in any sidecar output.

## Complete HR project agent journey - `hr-project/`

This sequence demonstrates one continuous agent run for the objective **"Help me setup
ALM for the HR project"** across a real guided setup board and real setup prompts.
It was captured against the real loopback setup web host and the real Copilot SDK
sidecar in BYOK mode, pointed at a deterministic local demonstration model endpoint.
The endpoint returns scripted `propose_plan` calls from the sanitized setup context and
`promptChoice` metadata; all provider and repository actions are simulated by the demo
harness. No repository, pipeline, environment, tenant or user was changed, and the
organization, tenant, URLs and repository name use reserved example values.

The demonstration shows the host-side agent loop end to end: ordinary plan choices run
automatically, the agent pauses at an operator-only immediate-action confirmation and
resumes after the operator answers, a notice is acknowledged, a high-risk apply plan
waits for **Approve plan** and its own high-risk browser confirmation, the final apply
confirmation is answered only by the operator, and the completion screen records the
simulated result. Each completed action is rendered as a distinct compact `Agent action`
row in the chat rather than assistant prose, warnings and errors have their own notice
rows, and the **Stop** button remains visible while the agent runs or waits.

| Screenshot | State |
| --- | --- |
| [01-setup-board.png](hr-project/01-setup-board.png) | Guided setup board for the HR project before opening the assistant. |
| [02-assistant-choice.png](hr-project/02-assistant-choice.png) | Initial choice screen offering GitHub Copilot or **Use MCP**. |
| [03-assistant-ready.png](hr-project/03-assistant-ready.png) | Assistant ready in BYOK mode with the message box and model text box. |
| [04-objective-sent.png](hr-project/04-objective-sent.png) | Operator sends "Help me setup ALM for the HR project" and the agent starts. |
| [05-repository-type-prompt.png](hr-project/05-repository-type-prompt.png) | Agent opened the repository type step; the setup menu prompt is displayed. |
| [06-repository-name-prompt.png](hr-project/06-repository-name-prompt.png) | Agent chose "Set up a new application repository"; the repository name prompt is next. |
| [07-deployment-stages-prompt.png](hr-project/07-deployment-stages-prompt.png) | Agent named the HR repository and opened the deployment stages multi-select. |
| [08-operator-confirmation-paused.png](hr-project/08-operator-confirmation-paused.png) | Agent paused at the operator-only immediate-action confirmation: "Waiting for you to confirm an immediate action." with **Stop** available. |
| [09-resumed-readiness-review.png](hr-project/09-resumed-readiness-review.png) | After the operator answered Yes, the agent resumed and reached the readiness notice prompt. |
| [10-apply-plan-approval.png](hr-project/10-apply-plan-approval.png) | All steps are complete; the high-risk apply plan awaits **Approve plan** with the high-risk confirmation notice. |
| [11-final-operator-confirmation.png](hr-project/11-final-operator-confirmation.png) | After plan approval, the final apply confirmation is operator-only: "Waiting for you to confirm applying changes." |
| [12-setup-complete.png](hr-project/12-setup-complete.png) | Operator confirmed; the simulated apply completed and the completion screen shows the recorded agent actions and summary. |

The chat transcript is in [hr-project/transcript.json](hr-project/transcript.json).
The deterministic model received only the sanitized current screen context, the
whole-setup overview, the registered action catalogue, `promptChoice` metadata and the
test key; the key did not appear in the sidecar or browser output.


