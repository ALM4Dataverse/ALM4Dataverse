# Setup end-to-end harness

[`tools/SetupE2e/Invoke-SetupE2e.ps1`](../../tools/SetupE2e/Invoke-SetupE2e.ps1) runs the
real `setup-azdo.ps1` or `setup-github.ps1` in a pseudo-terminal, records every keystroke
and screen frame, and can replay a recorded sequence. Use it to verify the interactive
setup experience end to end against disposable organizations. Scenarios drive the console
menus, so the harness always passes `-Console` to setup; the browser experience is covered
by the screenshot capture tool.

> [!WARNING]
> A run provisions real Azure DevOps or GitHub resources, creates Entra app
> registrations, and changes Dataverse environments. Run it only against a dedicated
> project and non-production environments with a dedicated test account.

## Prerequisites

- PowerShell 7.2 or newer for the harness itself.
- Azure Artifacts access for the pinned `Rnwood.Dataverse.Data.PowerShell` module on the
  first run, plus `git`, an authenticated `gh`, and network access to both platforms.
  `gh` is also required for the shared-resource lock for both GitHub and Azure DevOps.
- `setupPowerShellPath` in the configuration when the current host runtime cannot load
  the pinned Dataverse module. PowerShell 7.7/.NET 11 currently fails to construct the
  Dataverse organization client; PowerShell 7.6 works. See
  [ALM4Dataverse/Rnwood.Dataverse.Data.PowerShell#1541](https://github.com/ALM4Dataverse/Rnwood.Dataverse.Data.PowerShell/issues/1541).
- One interactive sign-in per service. The harness recorders keep that sign-in so later
  steps run unattended; it never records tokens.

## Mandatory live E2E gate

Changes affecting setup flows, Entra/identity provisioning, generated workflow and
pipeline files, deployment/import/export/build/dependency runtime, templates, GitHub
actions, or shared runtime scripts must be exercised through the real harness against a
real application repository and real test environments under the shared-resource lock
before they are reported complete or merged. Offline Pester suites, mocks, analyzer checks, documentation
validation and hosted CI are necessary but do not satisfy this gate.

Record the PR number/commit, scenario name(s), run directory and events/transcript
evidence, observed behavior, cleanup verification and lock release in the PR. Keep raw
artifacts and real identifiers out of the repository. If live E2E is blocked by missing
credentials/access, an unavailable service or a held lock, report `LIVE E2E BLOCKED` with
the exact reason; a maintainer must explicitly waive the gate before merge. Re-run
affected live E2E after code changes unless the change is provably behavior-neutral.

## Shared-resource lock

All E2E runs use one shared set of test repositories and Dataverse environments, so only
one pull request or operator may use them at a time. The harness enforces this with a
lease stored as an annotated Git tag, `refs/tags/e2e-lock-<name>`, in a GitHub
coordination repository. The tag is outside the test repositories, and creating the ref
is atomic, so a second run cannot acquire the same resource set.

The default `shared` lock takes repository `lock.repository` from
`config.local.psd1`, or this checkout's GitHub `origin` when that value is blank. Set
`lock.repository` to a dedicated coordination repository when forks or operators should
share the lock. Pull request number comes from `-PullRequestNumber` or
`GITHUB_PR_NUMBER`; branch, commit, scenario, owner and expiry are recorded in the lease.

The run protocol is:

1. Check the holder before preparing changes or resources:
   ```powershell
   ./tools/SetupE2e/e2e-lock.ps1 -Repository 'example-owner/example-repo' -Name shared -Status
   ```
2. Pass the pull request number to the harness. If the branch has no pull request yet,
   commit and push the branch and open the pull request first so the lock and final
   evidence reference it; a draft pull request is acceptable until the E2E run passes:
   ```powershell
   ./tools/SetupE2e/Invoke-SetupE2e.ps1 -Scenario azdo-new-repository -PullRequestNumber 310
   ```
   The harness acquires the lock before starting the setup terminal. By default a
   contended lock fails with the active holder's PR, owner, branch, commit, scenario and
   acquisition/expiry times. Set `lock.waitSeconds` or `-LockWaitSeconds` to wait and
   poll instead; zero fails immediately. When you keep a lock after an earlier run, pass
   `-ReuseHeldLock` with the same `-LockOwner` to run the next harness invocation under
   that lease.
3. Clean up and verify the test repositories and environments while the lock is held. The
   harness **keeps the lock after the run** by default so post-run cleanup cannot overlap
   another PR. Pass `-ReleaseLockOnSuccess` only when the scenario is self-contained and
   needs no post-run cleanup.
4. After cleanup and verification, release the lease printed by the harness:
   ```powershell
   ./tools/SetupE2e/e2e-lock.ps1 -Repository 'example-owner/example-repo' -Name shared -Release -LeaseId 'lease-id'
   ```
5. A failed, aborted or dirty run needs a decision before the next run. Verify what the
   shared test repositories and environments contain and clean up anything the run
   created. If you are stopping, release your lease with its lease ID; keep the lock if
   you will continue testing under it, then release it when you are done. The lock tool
   authorizes `-Release` by the recorded lease ID, so treat that ID from your own run as
   belonging to your run; never use another operator's lease ID or release another
   operator's active lock. Use `-ForceRelease` only for an abandoned, corrupt or
   unreadable lease after verifying the shared resources are clean:
   ```powershell
   ./tools/SetupE2e/e2e-lock.ps1 -Repository 'example-owner/example-repo' -Name shared -Release -LeaseId 'lease-id'
   ./tools/SetupE2e/e2e-lock.ps1 -Repository 'example-owner/example-repo' -Name shared -ForceRelease
   ```

Expiry is advisory and never allows automatic takeover: a long interactive run may be
legitimately active past `expiresAt`, while an abandoned dirty run must be inspected
before its lock is cleared. Use distinct `lock.name` values only for truly independent
resource pools; if the two platforms share any repository or Dataverse environment, keep
the same `shared` lock. The reusable agent instructions are in the
[E2E testing skill](../../.github/skills/e2e-testing/SKILL.md).

## Configuration

1. Copy [`config.example.psd1`](../../tools/SetupE2e/config.example.psd1) to
   `tools/SetupE2e/config.local.psd1`. The local file is ignored by Git. When working in a
   linked worktree, copying `tools/SetupE2e/config.local.psd1` from the main worktree is
   acceptable because it is not committed state; each worktree keeps its own ignored
   copy.
2. Fill in the disposable organization, project, repository, environment names and
   Dataverse URLs, or verify that a copied file still points at the shared test
   resources. Keep real tenant, environment or user identifiers out of committed
   files.
3. Optionally set `lock.repository` to the GitHub coordination repository holding the
   lock tag; leave it blank to use this checkout's GitHub origin. Keep
   `lock.name = 'shared'` unless resource sets are genuinely isolated, and adjust
   `waitSeconds` if a run should queue instead of failing on contention.
4. Optionally add `setupPowerShellPath` to select the child PowerShell used by setup.

Scenarios live in [`scenarios.psd1`](../../tools/SetupE2e/scenarios.psd1). Every `Wait`
text must appear verbatim on the rendered screen. The harness expands
`{{section.key}}` placeholders and the key tokens `{ENTER}`, `{TAB}`, `{ESC}`,
`{SPACE}`, `{BACKSPACE}`, `{DELETE}`, `{UP}`, `{DOWN}`, `{LEFT}`, `{RIGHT}`, `{HOME}`,
`{END}`, `{PGUP}` and `{PGDN}`. Use double braces for literal braces.

## Run

```powershell
./tools/SetupE2e/Invoke-SetupE2e.ps1 -ListScenarios
./tools/SetupE2e/Invoke-SetupE2e.ps1 -Interactive -Provider azdo -PullRequestNumber 310
./tools/SetupE2e/Invoke-SetupE2e.ps1 -Scenario azdo-new-repository -PullRequestNumber 310
./tools/SetupE2e/Invoke-SetupE2e.ps1 -Scenario github-existing-repository -PullRequestNumber 310
```

`github-existing-repository` expects the configured application repository to exist
with no ALM4Dataverse configuration and a configured fork of the shared workflow
repository. Align the fork with the shared branch before the run so the version check
does not stop at a reconciliation prompt. The scenario creates Entra app registrations
and a GitHub environment per deployment target, so use a disposable repository and
tenant.

`github-scaffold-projects` expects an existing configured repository and leaves shared
resources unchanged. It opens **Configure plug-ins, Code Apps and web resources**, uses
**Scaffold web resource project** to create a static starter in the setup working tree,
and then exits without applying changes. Inspect the capture and transcript for the
created file count and top-level edit description; the shared repository and Dataverse
environments are not changed.

`github-solutions-advanced-settings` expects an existing configured repository with a
`scripts` folder that contains `e2e-post-deploy.ps1`, and a shared repository with
`custom-hooks/e2e-pre-build.ps1`. It accepts the suggested shared workflow repository
update strategy when one is pending. It edits the global Solution Checker settings, edits
one solution's advanced settings and checker override, adds the `scripts` asset, adds the
repository `postDeploy` hook and the shared `[alm]` `preBuild` hook, reopens that solution
from the setup-map subitem, completes the remaining optional steps, previews the change and
applies it with a direct commit to the default branch. Inspect the committed
`alm-config.psd1` to confirm the global enabled, fail threshold and the per-solution fail
threshold and enabled override were written, `assets` and `hooks` were added, and existing
`serviceAccountUpnConfigKey`, `codeApps`, `codeAppPublishMethod` and mappings were kept.
After the apply, run BUILD and confirm its log contains both E2E hook messages, which
proves the packaged repository hook and the shared `[alm]` hook executed.

`github-runtime-dependencies` expects an existing configured repository and leaves the
shared workflow repository unchanged. It rejects an invalid PAC CLI version, then writes
explicit PAC, Node.js, module and NuGet overrides, previews the `alm-config.psd1` change,
and applies it with a direct commit. Confirm the committed file contains the four
dependency values and retains any module entries the repository already had. Run
`github-runtime-dependencies-reset` next to reset every item; confirm the four application
keys are removed so the shared defaults apply again.

`github-static-analysis` expects an existing configured repository and an unchanged
shared repository. It adds an excluded project folder, edits npm and .NET form
settings and list overrides through the Advanced static analysis editor, previews
the `alm-config.psd1` change and applies it with a direct commit. Inspect the committed
file to confirm the `staticAnalysis` exclusions and npm/.NET overrides were written
without changing project ESLint or MSBuild files. Run `github-static-analysis-reset`
next to reset every override and confirm the `staticAnalysis` block is removed so the
shared defaults apply again.

`github-deployment-dependencies` expects an existing configured repository with one
`data` entry, `scripts/e2e-post-deploy.ps1` present and `scripts` packaged in `assets`.
It opens **Advanced > Configure deployment order**, adds a named `postDeploy` hook step
with `dependsOn = @('phase:preDeploy')`, sets the data entry's `dependsOn` to
`phase:postImport`, previews and applies. Confirm the committed `alm-config.psd1`
contains the named hook entry and data `dependsOn`, and that other items and hooks were
preserved.

`github-build-export-tuning` expects an existing configured repository and an unchanged
shared repository. It accepts the suggested shared workflow repository update strategy
when one is pending, edits the default version base, adds a `release/1.x` branch override,
raises export parallelism, disables the version collision guard and changes the import
timeout, then previews the `alm-config.psd1` diff and applies it with a direct commit.
Inspect the committed file to confirm the new values and that unrelated solutions, data,
assets and hooks were preserved. Run `github-build-export-tuning-reset` next to reset every
override; confirm the supported keys are removed, unknown sibling keys remain, and the
shared defaults apply again.

Each run writes to `TestResults/setup-e2e/<timestamp>-<platform>-<mode>/`:

| File | Content |
| --- | --- |
| `session.cast` | asciinema v2 recording with real timing. |
| `transcript.txt` | Keystrokes interleaved with the rendered screens and timestamps. |
| `events.jsonl` | Structured steps, notes, assertions, captures and completion state. |
| `latest.txt` | Current screen, updated while the run is live. |
| `state.json` | Sequence and readiness state used by interactive drivers. |
| `control.jsonl` | Appended commands for interactive mode. |
| `screens/`, `images/` | Text and optional PNG snapshots. |

Run artifacts contain organization, project, environment and user names. They are
ignored by Git; do not publish raw recordings.

## Interactive driving

Start with `-Interactive`, then append one JSON object per line to `control.jsonl`
using the `action` names `wait`, `type`, `keys`, `select`, `capture`, `assert`, `note`,
`sleep` and `stop`. Read `latest.txt` and `state.json` between commands. Interactive
`wait` probes are capped at ten seconds so a wrong guess cannot block corrective input;
send another wait to keep polling. Waits and assertions are non-fatal in interactive
mode, but `select` throws when its item never appears so a wrong screen cannot activate a
different menu entry. `select` waits for a highlighted menu to render, narrows a searchable menu by
typing the requested label, or moves the highlight with Down on a short menu, then
presses Enter.

## View a recording in a browser

`Write-SetupE2eHtmlViewer` in the harness script turns a run directory into a
self-contained HTML replay with a playhead, playback speed, and a clickable synchronised
input list. It embeds the captured frames, so no data leaves the workstation:

```powershell
. ./tools/SetupE2e/Invoke-SetupE2e.ps1
$path = Write-SetupE2eHtmlViewer -RunDirectory ./TestResults/setup-e2e/<run-directory>
Start-Process $path
```

The page needs no network access and is written inside the ignored run directory.

## Recorded scenario actions

| Action | Fields | Behavior |
| --- | --- | --- |
| `Wait` | `Text`, optional `TimeoutSeconds` | Samples the screen until the text appears. |
| `Assert` | `Text`, optional `TimeoutSeconds` | Like `Wait`, but records the intent as an assertion. |
| `Type` | `Text`, optional `TypingDelayMilliseconds` | Types characters one at a time. |
| `Keys` | `Keys` | Sends key tokens or printable text. |
| `Select` | `Text` | Filters a searchable menu or moves the highlight to the item containing the text, then presses Enter. |
| `AnswerIfPresent` | `Text`, optional `Type`, `Keys` and `TimeoutSeconds` | Answers an optional y/n or text prompt when it appears; continues when it does not. |
| `Capture` | `Label` | Writes a numbered screen snapshot. |
| `Sleep` | `Milliseconds` | Waits without touching the terminal. |
| `Note` | `Text` | Writes a marker into the transcript and events. |

`Select` makes scenarios independent of account-specific list ordering: repositories,
environments and solutions appear in different positions in every organization.

`Wait` samples the whole visible screen, including content the terminal has not
repainted yet. Make repeated text unique to the current step, for example wait for
`Credentials - WIF - <app> - TEST - deployment` instead of `Credentials - WIF`, and add
a short `Sleep` after a selection that replaces a screen with a different instance of
the same title. Otherwise a stale frame can satisfy the wait and the next action runs
against the wrong prompt.

## GitHub notes

- The generated **APPLY-CONFIG** workflow opens a pull request with the built-in Actions
  token. It puts workflow files in `replace-github-workflows/`, because that token cannot
  change `.github/workflows`, and uploads the `apply-config-files` artifact only when the
  pull request cannot be created. The repository must allow Actions to create pull
  requests; guided setup enables this. Preview runs and runs with no changes open no
  pull request. See [apply configuration](../config/github-secrets.md#apply-configuration).
- A workflow dispatch needs the workflow file on the default branch. Push the scaffold
  file, then dispatch it by its exact file name, or the API answers `404 workflow not
  found on the default branch`.
- Disposable repositories used for validation should be private. Private repositories on
  the free plan have no branch protection or rulesets, so a direct apply commit is
  accepted once the token has the workflow permission.

## Azure DevOps notes

- Environments created for deployment stages carry approval checks. The harness controls
  only the terminal, so approve checks through the Approvals API after the run queues a
  deployment, or approve them manually. A `.http`-free example using the authenticated
  REST client is in the validation log referenced by the pull request that added this
  guide.
- Pipeline definitions are named `<repository>-BUILD`, `<repository>-EXPORT`,
  `<repository>-IMPORT` and `<repository>-DEPLOY-<branch>`. Pipeline completion triggers
  resolve the BUILD resource by name, so a project with two application repositories must
  not contain two pipelines named `BUILD`. Setup adopts and renames older unqualified
  definitions that point at the same repository, and rewrites generated DEPLOY pipelines
  to the qualified name.
- Pipeline completion triggers are registered from the YAML that exists on each
  definition's branch when the definition is created. Setup now seeds a new repository's
  default branch with the first direct-commit publication, so main's generated pipelines
  exist before its `DEPLOY-<branch>` definition is created. Without that seeding, a
  deployment configured for a branch that is only created later never fires from BUILD
  completion until its YAML changes; regenerate or apply configuration again after such a
  branch is created outside setup.
- Deleted Git repositories stay in the project recycle bin. Purge them before reusing a
  repository name in a repeat run; otherwise repository creation fails with `409`.

## Cleanup

Perform cleanup and verification while the shared-resource lock is still held, then
release the lease with the command printed by the harness. Remove or recycle-run specific
resources after a validation:

- Azure DevOps: pipelines, environments, service connections, variable groups, and the
  application/shared repositories. Purge recycled repositories.
- GitHub: the disposable repositories and the environments created on them.
- Dataverse: application users and service-account role assignments created for the test
  environments.
