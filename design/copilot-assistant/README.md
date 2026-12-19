# GitHub Copilot — UI previews

These are design mockups for the optional GitHub Copilot (powered by the Copilot SDK) in guided setup and
the project dashboard. They are not screenshots of an implemented feature. All names,
repositories, environments, commits and codes are reserved examples.

## View the storyboard

Open [`index.html`](index.html) in a browser. It presents 15 screens in four sequences,
with a short explanation of the design intent for each one. Use the sidebar or the left
and right arrow keys to move through the story. Each screen has an **Open full size**
link.

You can also open one screen directly, for example
[`screen.html?id=s06`](screen.html?id=s06), or use the PNG files in [`screens/`](screens/).

## Sequences

### A. Turning it on

| Step | Preview | What the user sees |
| --- | --- | --- |
| 01 | [An optional entry point](screens/01-entry-point.png) | Ordinary setup, with one optional Copilot button. Nothing changes until it is chosen. |
| 02 | [Consent](screens/02-consent.png) | What the assistant can do, what leaves the computer, separate sign-in, and a clear way to decline. |
| 03 | [Install and sign in](screens/03-install-sign-in.png) | Pinned assistant verified, then a device code for a separate GitHub Copilot sign-in. |

### B. Guided setup

| Step | Preview | What the user sees |
| --- | --- | --- |
| 04 | [Explain the screen](screens/04-guide-setup.png) | An explanation of the current setup screen, a documentation link, and an explicit statement that nothing changed. |
| 05 | [Suggestion](screens/05-assist-suggestion.png) | A suggested value that opens in the normal editor; the user still saves it there. |
| 06 | [Plan review](screens/06-plan-review.png) | A three-step plan with targets and before/after changes. Nothing runs until approved. |
| 07 | [Plan running](screens/07-plan-running.png) | The host executes steps in order, the setup page updates, and the user can stop before the next step. |
| 08 | [Plan invalidated](screens/08-plan-invalidated.png) | Configuration changed after approval. Nothing ran; the user is offered a fresh plan. |

There are no Guide, Assist and Act modes. One assistant produces answers, suggestions or
plans as the request requires. A persistent strip states the boundary, and each response
card shows whether it is a suggestion, a plan awaiting approval, or an approved plan
running.

### C. Project dashboard

| Step | Preview | What the user sees |
| --- | --- | --- |
| 09 | [Explain state](screens/09-dashboard-guide.png) | The assistant explains why PROD is waiting for approval, using the board cards as evidence. |
| 10 | [Production plan](screens/10-production-plan.png) | A one-step plan for a specific deployment approval, with repository, branch and commit pinned. |
| 11 | [Step confirmation](screens/11-production-step-confirmation.png) | A host-owned confirmation for the high-impact production step, separate from plan approval. |
| 12 | [Completed](screens/12-plan-complete.png) | The board shows the approval recorded and queued; the untouched sibling request is called out. |
| 13 | [Async boundary](screens/13-async-boundary.png) | An export can be approved now; the import waits for the artifact and is a separate plan. |

### D. Embedded launchers

| Step | Preview | What the user sees |
| --- | --- | --- |
| 14 | [Power Platform ToolBox](screens/14-embedded-power-platform-toolbox.png) | The same setup host and assistant pane inside the toolbox, with sign-in handed to the system browser. |
| 15 | [XrmToolBox](screens/15-embedded-xrmtoolbox.png) | The same setup UI inside XrmToolBox; the launcher needs no SDK, runtime or new integration. |

## Files

- `index.html` - interactive storyboard for reviewing the sequence.
- `screen.html` - all mockup screens; select one with `?id=s01` through `?id=s15`.
- `screens/` - 1440 x 920 PNG exports of each screen.
- `github-copilot-assistant-dashboard.png` - current implementation screenshot with the GitHub Copilot open and the dashboard content resized beside it.
- `journey/README.md` - captured initial state, MCP link result, pre-login, live-session and BYOK fake-endpoint journey.

> The production UI uses the GitHub Copilot mark, offers direct BYOK entry with an
> environment-variable hint on the sign-in screen, shows a model picker after Copilot
> sign-in, and uses an editable model text box in BYOK mode. Its setup context
> includes a whole new-or-modify setup overview and lets the assistant propose
> individual screen choices for operator approval. The original storyboard remains as
> a design record.

The mockups use the repository's existing setup palette and layout conventions. The
assistant is a right-hand pane that leaves the setup page or dashboard visible and
operable. Plans and confirmations are drawn by the host from action details, not from
free-form model text. Sample content includes configuration changes, production
deployment approvals, and launcher sign-in handoff to illustrate the safety boundaries
from the proposal.






