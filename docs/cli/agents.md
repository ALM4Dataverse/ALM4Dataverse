# Using the ALM4Dataverse CLI from agents

`alm4d` is designed for tools that cannot answer prompts or interpret colored tables.
This guide covers how to configure an agent run, operate the CLI safely and
troubleshoot failures. See the [CLI overview](overview.md) for the task-oriented guide,
or open the matching page from the
[command group reference](overview.md#command-group-reference) for a group's commands,
arguments and options.

## Compare agent options

An agent can work with ALM4Dataverse in four ways. Pick one before configuring
anything else:

| Option | Choose it when | Needs | Runs low-risk steps automatically? | How changes are approved |
| --- | --- | --- | --- | --- |
| `alm4d` CLI (this guide) | You are scripting, using a coding agent in a terminal, or changing configuration and running day-2 operations outside the guided wizard. | PowerShell 7.2 or newer, Git, and provider authentication. | The calling agent decides what to run next; the CLI itself does not run a chat agent loop. | Every configuration or action mutation plans first. Apply needs confirmation or `--yes`; use `--change-set` and review the plan before applying. `setup` starts the guided wizard. |
| Built-in GitHub Copilot assistant | You want help choosing values or running low-risk steps inside the guided setup or project dashboard. | Browser setup or dashboard, a GitHub Copilot or GitHub CLI sign-in, and the pinned packages and runtime downloaded the first time the assistant is turned on. | Yes. When you give it an objective, ordinary low-risk screen choices run automatically. | Its plans are generated from registered actions. High-risk steps and repository file edits need **Approve plan** plus their own confirmation. Operator-only confirmations and secret inputs are always answered by you. |
| Built-in assistant with BYOK | You want the same panel with your own model endpoint instead of GitHub Copilot sign-in. | A supported HTTP or HTTPS model endpoint, model name, optional API key and provider type (`openai`, `azure`, `anthropic` or `google`). | Yes, with the same automatic low-risk behavior and **Stop** control as GitHub Copilot. | The same plan approval and step confirmations as GitHub Copilot. Your model must support tool calling. |
| MCP bridge for your own assistant | Your own MCP-capable assistant should read the current setup context and propose plans while setup is open. | A local setup session, plus the loopback HTTP endpoint and per-session bearer token shown in the assistant panel. No GitHub Copilot sign-in, BYOK setup, package download or runtime download is required. | No. MCP tools cannot run setup actions or approve/execute a plan. | Every MCP proposal appears in setup for you to approve or dismiss, and each high-risk step or file edit is confirmed again. |

The built-in assistant and MCP bridge are optional and off by default. The rest of
setup works unchanged when they are not used. For configuration, operation and
troubleshooting details specific to the built-in assistant, BYOK and MCP, see
[GitHub Copilot and MCP access](../setup/copilot-assistant.md).

## Configure an agent run

### Choose the launcher

Use the launcher that matches where the command runs:

- **Application repository launcher:** `./alm4d.ps1` at the root of an application
  repository. It reads `alm-config.psd1` from the default branch on `origin`, fetches
  the exact configured shared repository and version, and runs the CLI from that
  checkout. When you do not pass a target selector, it adds `--local <application
  checkout>` and `--config-source <committed configuration snapshot>` so the working
  checkout remains the write target. It does not change the local checkout or upgrade
  the shared version. Git must be installed and able to read both repositories. Use
  `-RepositoryPath <path>` (or `--repository-path <path>`) to point at another
  application clone when running the script from elsewhere.
- **Shared checkout or release zip launcher:** `./cli/bin/alm4d.ps1` (PowerShell on
  every platform), `./cli/bin/alm4d.cmd` (Windows command shim) or `./cli/bin/alm4d`
  (POSIX launcher). The release package `alm4d-cli.zip` contains this launcher with
  `cli/`, `setup/`, `pipelines/scripts/`, `copy-to-your-repo/`,
  `alm-config-defaults.psd1` and the generated setup entrypoints. Extract it and run
  the launcher from the extracted folder.

PowerShell 7.2 or newer is required. There is no implicit current-directory target:
pass exactly one target selector unless the application repository launcher supplies
its default. If the configured shared version does not contain `cli/bin/alm4d.ps1`,
update the shared version or use the released setup script for that release.

### Prepare tools and authentication

Install PowerShell 7.2 or newer, Git and the provider tools you need. Unattended runs
should not depend on interactive sign-in. Provide credentials through environment
variables or finish sign-in before starting the agent:

- **GitHub:** `GH_TOKEN` or `GITHUB_TOKEN`, or an existing `gh auth login` session.
  The CLI reads the environment tokens first, then asks `gh auth token`.
- **Azure DevOps:** `AZURE_DEVOPS_EXT_PAT`, `AZURE_DEVOPS_TOKEN` or `AZDO_TOKEN`, or an
  existing `az login` session (the CLI requests an Azure DevOps access token through
  Azure CLI).
- **Microsoft Entra and Microsoft Graph operations:** sign in with Azure CLI (`az
  login` or `alm4d auth login --provider azdo`). Those operations use the Azure CLI
  session. Complete Azure CLI sign-in first; the CLI asks it for access tokens on
  demand.

Do not put secrets in command-line options, plan bundles, prompts, issues or logs.
Check readiness without changing anything:

```powershell
./cli/bin/alm4d.ps1 auth status --output json
./cli/bin/alm4d.ps1 doctor --scope tools,auth --local $repo --output json
./cli/bin/alm4d.ps1 target show --local $repo --output json
```

`doctor` is read-only and returns exit code `0` even when it finds missing tools or
credentials. Inspect `data.healthy` and the `findings` entries instead. Complete
browser, device-code or provider CLI sign-in before an unattended run.

### Isolate state

The CLI keeps change sets, plans, results, temporary remote snapshots, saved contexts
and pending secret slots in one state directory. The default is
`%LOCALAPPDATA%\alm4d` on Windows and `$XDG_STATE_HOME/alm4d` or
`~/.local/state/alm4d` elsewhere. Give each concurrent job or agent its own directory:

```powershell
./cli/bin/alm4d.ps1 change-set plan setup-test --local $repo --state-dir C:\temp\job-42 --output json
./cli/bin/alm4d.ps1 version --state-dir C:\temp\job-42 --output json
```

`--state-dir <path>` takes precedence over the `ALM_STATE_DIR` environment variable.
Plans and results from one state directory are not visible in another unless moved
with `plan export` and `plan import`. Do not share one state directory between
concurrent jobs. A saved context is only a shorthand for a target selector; plans and
change sets always embed the resolved target, so applying a plan does not depend on
the context still existing.

### Choose the version and compatibility profile

The CLI maps the application's configured ALM4Dataverse version to a compatibility
profile. It does not run setup code from an older shared version. Profiles currently
cover `v1.26.1`, `v1.27.0`, `v1.28.0`, `v1.37.1` and the moving branch names `main`,
`stable`, `latest` and `current`.

A **moving branch** is a branch that advances over time, as opposed to a fixed release
tag or commit. Moving branches warn on commands and require an explicit choice in
setup. Older fixed versions can optionally upgrade and pin to a newer supported
version.

```powershell
./cli/bin/alm4d.ps1 version status --local $repo --output json

# Keep following the moving shared branch for automatic updates
./cli/bin/alm4d.ps1 setup --keep-floating --local $repo

# Upgrade and pin an older or moving version
./cli/bin/alm4d.ps1 setup --upgrade-to v1.37.1 --yes --local $repo

# Pin without starting setup, then regenerate callers
./cli/bin/alm4d.ps1 version pin v1.37.1 --yes --local $repo
./cli/bin/alm4d.ps1 setup --apply-config --local $repo
```

Without `--keep-floating`, `--pin-to` or `--upgrade-to`, an interactive terminal asks
for a version choice when a choice is required. Cancelling that choice returns
`floating_ref_choice_declined` or `version_choice_declined`; an unsupported configured
version that cannot be managed in place returns `version_choice_required` (all exit
code `6`). Non-interactive setup fails with `floating_ref_choice_required` (exit code
`6`) when following a moving branch and with `version_profile_unsupported` (exit code
`4`) for an unsupported version. Pass `--keep-floating`, `--pin-to` or `--upgrade-to`
as appropriate. A supported older fixed version is kept in non-interactive setup
unless `--upgrade-to` is passed. `--keep-floating` cannot be combined with `--pin-to`
or `--upgrade-to`. `version pin` accepts a supported release tag or a 40-character
commit SHA and rejects moving branch names. It changes only `alm-config.psd1`;
regenerate and publish caller files with `setup --apply-config`.

Commands that read or edit a target check the configured version and reject
unsupported versions or features with `version_profile_unsupported` or
`feature_unsupported` (exit code `4`). The profile and unsupported keys are reported
by `version status` and in command warnings. Do not hand-edit generated workflows or
pipelines to work around a version block; upgrade or pin the shared version and
regenerate callers.

## Discover commands and options

Run these read-only discovery commands without a target:

```powershell
./cli/bin/alm4d.ps1 schema --output json
./cli/bin/alm4d.ps1 help branch --output json
./cli/bin/alm4d.ps1 version --output json
```

`schema --output json` returns every implemented command with its `kind`,
`targetRequired`, `mutating`, `requiresAuth`, positional limits and named options.
Option types are:

- `String` - one value.
- `StringArray` - repeat the option for each value.
- `Int` - an integer.
- `Bool` - accepts `on`/`off` or `true`/`false`; omitting the value means true.
- `Switch` - no value.

Do not guess flags. Read the command's schema entry or `help <command>` first. Long
options can be written as `--name value` or `--name=value`. On/off values accept
`on`/`off`, `true`/`false`, `yes`/`no` and `1`/`0`. Option names are not abbreviated,
and command names are not abbreviated automatically.

### Global options

Global options may appear before or after the command. Their order relative to the
command does not change their meaning. Use only the options that apply to the selected
operation:

| Option | Values | Purpose and notes |
| --- | --- | --- |
| `--local <path>` | Directory path | Target an existing application checkout. Reads the working tree, including uncommitted configuration edits, and writes file changes there. This is the only target that accepts `--config-source`. |
| `--github <owner>/<repository>` | Remote repository | Read a temporary snapshot and publish changes to GitHub. Requires `--publish commit` or `--publish pull-request` (default `pull-request`). |
| `--azdo <organization>/<project>/<repository>` | Remote repository | Read a temporary snapshot and publish changes to Azure DevOps. Requires `--publish commit` or `--publish pull-request` (default `pull-request`). |
| `--context <name>` | Saved name | Resolve a target saved with `context use`. A saved context embeds its mode, provider, repository, path and optional ref; a plan records the resolved target. |
| `--ref <branch\|tag\|commit>` | Remote ref | Select the remote snapshot for `--github`, `--azdo` or a saved remote `--context`. It defaults to the repository's default branch and is not used for `--local` targets. |
| `--config-source <path>` | Local config file | Use another configuration file for version and configuration checks while `--local` remains the write target. Only valid with `--local`; the application repository launcher adds it to read the committed configuration snapshot. |
| `--publish <none\|commit\|pull-request>` | Publication mode | Choose how planned file changes are published when planning. Defaults to `none` for `--local` and `pull-request` for remote targets. Remote targets reject `none`. The choice is recorded in the plan and cannot change at apply time. |
| `--change-set <name>` | Change set name | Opt into a multi-step change set: a mutating command stages its intent instead of applying immediately. Omit it to plan, confirm and apply one change in the same invocation. Names start with a letter or digit and use letters, digits, dots, underscores or hyphens. |
| `--output <human\|json\|ndjson>` | Output format | Select human-readable output (default), one JSON envelope, or NDJSON action events followed by a final compact envelope. `-o` is the short form. |
| `--json` | Alias | Same as `--output json`. Implies `--no-input`. |
| `--ndjson` | Alias | Same as `--output ndjson`. Implies `--no-input`. |
| `--yes` | Switch | Confirm an apply or other guarded mutation without an interactive question. Required for a non-interactive apply. It does not review or validate a plan for you. |
| `--no-input` | Switch | Fail with a structured error instead of prompting for missing input, sign-in or confirmation. Implied by JSON and NDJSON output. |
| `--state-dir <path>` | Directory path | Use a separate directory for changesets, plans, results, snapshots, secrets and contexts. Overrides `ALM_STATE_DIR` and the user default. |
| `--verbose`, `--quiet` | Switches | Accepted logging switches. They do not change JSON/NDJSON output, warnings in the envelope or exit codes. |
| `--help`, `-h` | Switch | Show help for the command or group. Help never requires a target or authentication. |

Shared workflow source options belong to `shared source set`: pass one of
`--source-github <owner>/<repository>` or `--source-azdo
<organization>/<project>/<repository>`, and optionally `--source-ref <ref>` (which
defaults to the configured ref). `--source-local` is accepted only to report that a
local shared source cannot be recorded in provider caller configuration.

### Compare output formats

| Format | What stdout contains | Prompts | Best for |
| --- | --- | --- | --- |
| `human` (default) | Tables and readable summaries, plus `Warning:` and `Error:`/`Hint:` lines. | Interactive prompts are allowed unless `--no-input` is passed. | A person reading a terminal. |
| `json` | One structured envelope with `schemaVersion`, `command`, `status`, `exitCode`, `data`, `warnings` and `errors`. | Never; `--no-input` is implied. | Agents parsing one result per invocation. |
| `ndjson` | One JSON event per line for long-running actions (when data has `actions`), then one compact final envelope with the same fields as `json`. | Never; `--no-input` is implied. | Agents following progress while still reading one final result. |

Progress and diagnostics never mix into JSON or NDJSON stdout. With `json` or
`ndjson`, confirm a mutation by passing `--yes`; without it an apply returns
`confirmation_required` (exit code `6`) and leaves the target unchanged. JSON and
NDJSON errors use the same envelope shape with `status: "failed"`, `data: null` and an
`errors` array. Each error has `code`, `message`, `hint`, `retryable` and optional
`details`.

## Operate the CLI

### Inspect before changing

Start with read-only commands. They do not change the target repository or provider
resources, and their exit code `0` reports that the check ran:

```powershell
./cli/bin/alm4d.ps1 config show --local $repo --output json
./cli/bin/alm4d.ps1 config show --local $repo --effective --output json
./cli/bin/alm4d.ps1 config validate --local $repo --output json
./cli/bin/alm4d.ps1 config diff --local $repo --output json
./cli/bin/alm4d.ps1 config explain export.parallel --local $repo --output json
./cli/bin/alm4d.ps1 config ownership --local $repo --output json
./cli/bin/alm4d.ps1 dashboard snapshot --local $repo --output json
./cli/bin/alm4d.ps1 run list --local $repo --output json
./cli/bin/alm4d.ps1 approval list --local $repo --output json
```

`config show` shows the application file; add `--effective` for merged shared
defaults. `config validate` reports `data.valid` and `data.issues` and still exits `0`
when the check ran. `config explain` and `config ownership` show ownership and
preservation rules; unknown and preserved keys stay visible when other values change.
Client-side validation is not a substitute for provider or Dataverse checks performed
during plan and apply.

### Single change

A single mutating command computes a plan, confirms it and applies it immediately:

```powershell
$repo = 'C:\src\contoso-app'

# Interactive: shows the plan and asks for confirmation before applying.
./cli/bin/alm4d.ps1 branch add develop --dev Dev-develop --local $repo

# Non-interactive: --yes is required to confirm apply.
./cli/bin/alm4d.ps1 branch add develop --dev Dev-develop --local $repo --yes --output json
```

Without `--yes` in JSON/NDJSON or `--no-input` mode, the command returns
`confirmation_required` (exit code `6`) and does not change the target. A successful
single change returns data including `planId`, `applyId`, `status` and `actions`; a
successful apply has status `succeeded`. Do not pass `--yes` to an unreviewed change
unless your workflow already treats the planned outcome as pre-approved.

### Multi-step change sets

Use a named change set when several related changes should be reviewed and applied
together. Pass `--change-set <name>` to every mutation. A change set is bound to one
target and one kind: configuration intents and action intents cannot be mixed. The
first command creates the name; later commands append intents. Staging never changes
the target.

Recommended agent sequence:

```powershell
$Repo = 'C:\src\contoso-app'
$alm = './cli/bin/alm4d.ps1'
$changeSet = 'setup-test'

# Stage intents. Each returns status = staged and changes no target.
$null = & $alm branch add develop --dev Dev-develop --local $Repo --change-set $changeSet --output json | ConvertFrom-Json
$null = & $alm solution add ContosoCore --local $Repo --change-set $changeSet --output json | ConvertFrom-Json

# Plan and inspect the combined result.
$plan = & $alm change-set plan $changeSet --output json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw ($plan.errors | ConvertTo-Json -Depth 10) }
$plan.data.planId
$plan.data.status
$plan.data.actions
$plan.data.files
$plan.data.blockers
$plan.data.warnings

# Apply only when the plan is ready and reviewed.
if ($plan.data.status -eq 'ready') {
    $apply = & $alm change-set apply $changeSet --yes --output json | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0) { throw ($apply.data.actions | ConvertTo-Json -Depth 10) }
}
```

- If `change-set plan` returns status `blocked`, inspect `data.blockers`, fix the
  cause in a new change set and plan again. Do not call apply for a blocked plan.
- Repeating `change-set plan` returns the same plan while the change set and target
  snapshot are unchanged. Changing the change set or target produces a new plan.
- `change-set apply` reuses a valid plan or computes a new one when needed. A
  successful apply closes the change set name; choose a new name for another
  multi-step change. Repeating apply after success returns `already_applied`.
- Plans are immutable and expire after seven days. A plan becomes stale when the CLI
  version, target files, configuration digest (a fingerprint of `alm-config.psd1`)
  or branch state changes. Create and review a new plan instead of applying a stale
  one.

### Plans, results and recovery

Use lifecycle commands to inspect, move and resume plans:

```powershell
./cli/bin/alm4d.ps1 plan show $plan.data.planId --output json
./cli/bin/alm4d.ps1 plan diff $plan.data.planId --output json
./cli/bin/alm4d.ps1 plan export $plan.data.planId --file ./plan.json --state-dir C:\temp\job-42 --output json
./cli/bin/alm4d.ps1 plan import --file ./plan.json --state-dir C:\temp\job-42 --output json
./cli/bin/alm4d.ps1 apply $plan.data.planId --yes --output json
./cli/bin/alm4d.ps1 result show $apply.data.applyId --output json
```

An imported local plan needs an explicit `--local <path>` or `--context <name>`
target that matches the plan target; a bundle cannot redirect writes to another
checkout. A plan bundle contains plan input and output but no tokens or secret
values.

Apply records one outcome for each action:

| Outcome | Meaning | Agent action |
| --- | --- | --- |
| `applied` | Action completed and was verified. | Continue or finish. |
| `skipped` | Action was not needed. | Continue or finish. |
| `failed` | Action did not complete and its outcome is known. | Fix the cause. If `retryable` is true, retry with `apply <plan-id> --yes --resume`; otherwise create a new plan. |
| `not_run` | An earlier failure stopped the plan before this action. | Fix the earlier failure, then resume or create a new plan. |
| `unconfirmed` | The provider or remote did not confirm the outcome. | Stop and investigate the target before doing anything else. Never retry automatically. |

A plan with any `failed`, `not_run` or `unconfirmed` action ends as `partial` with
exit code `5`. Successful actions are not rolled back. If the target changed after
planning, create a new plan instead of resuming. `--resume` skips successful actions,
retries safe failed actions and leaves unconfirmed actions alone. `apply` and
`change-set apply` accept `--resume`; investigate `unconfirmed` outcomes before
retrying anything.

### Guided setup and configuration edits

`alm4d setup` is the one direct interactive command rather than a staged plan. It
opens the guided wizard for the selected repository. Add `--console` for the terminal
menu, or `--apply-config` to regenerate callers from committed configuration without
editing settings. Add `--preview` with `--apply-config` to inspect changes without
publishing. The version options described under
[version and compatibility](#choose-the-version-and-compatibility-profile) apply to
setup too.

For configuration changes from an agent, prefer explicit resource commands such as
`branch`, `environment`, `solution`, `setting`, `runtime` and `value-source` instead
of editing generated files. There is no generic `config set <path> <value>` escape
hatch; use `config show`, `config validate`, `config explain`, `config ownership` and
`config diff` to inspect, and use the matching resource command to change a setting.
After changing the shared version with `version pin`, run `setup --apply-config` to
regenerate and publish callers.

### Day-2 operations and dashboard

Day-2 action commands plan and apply after confirmation, or stage inside a change set:

```powershell
./cli/bin/alm4d.ps1 export request --branch develop --local $repo --yes --output json
./cli/bin/alm4d.ps1 build request --branch develop --local $repo --yes --output json
./cli/bin/alm4d.ps1 compare request --branch main --environment TEST --local $repo --yes --output json
./cli/bin/alm4d.ps1 deploy request --branch main --environment TEST --local $repo --yes --output json

# Stage several actions together
./cli/bin/alm4d.ps1 export request --branch develop --change-set release-run --local $repo
./cli/bin/alm4d.ps1 build request --branch develop --change-set release-run --local $repo
./cli/bin/alm4d.ps1 change-set apply release-run --yes --output json
```

Runtime operations (`export`, `build`, `deploy`, `compare`, approvals and run
controls) read committed configuration, never uncommitted local files. With
`--local`, they read `alm-config.psd1` from the selected commit (`HEAD`); commit and
push configuration changes before dispatching runtime operations.

Inspect and manage runs and approvals with `run list`, `run show`, `run logs`,
`run cancel`, `approval list`, `approval show`, `approval approve` and
`approval reject`. Cancelling a run and submitting an approval are planned actions.
`deploy request` can finish with a run waiting for approval; approve that run
separately. `dashboard` and `dashboard open` launch an interactive process for a
person; agents should use `dashboard snapshot`. `run watch` reports one current state
snapshot; poll `run show` or `run logs` explicitly when an automation loop needs
updates.

### Secrets

Never put a secret in a command-line option, plan bundle, issue or log. Stage secret
values with `--secret-file <path>` or `--secret-stdin` together with `value set
--secret`:

```powershell
Get-Content -LiteralPath ./secret.txt -Raw | ./cli/bin/alm4d.ps1 value set API_SECRET --environment Dev-main --secret --secret-stdin --local $repo --yes --output json
```

The change set, plan, results and logs contain only a secret slot ID or the secret
name and destination, never the value. Apply reads the protected slot; a successful
apply deletes it. A partial apply keeps the slot until the change set is discarded or
the plan succeeds. Secret values are held in the local secret store only until then.

## Troubleshoot an agent run

### Follow this sequence

1. **Use the exit code for control flow.** Read `status`, `data`, `warnings` and
   `errors` from the JSON envelope (or the final NDJSON line). Do not scrape human
   text or colored tables.
2. **Run the read-only checks.** `doctor` checks tools, authentication,
   configuration, provider readiness and PAC availability. `config validate`,
   `version status`, `auth status` and `target show` narrow the cause. Pass the target
   selector when you want `doctor --scope config,provider,dataverse` (or all scopes) to
   inspect a repository.
3. **Fix the cause, then replan.** If files, configuration, branch state or the CLI
   version changed, create a new plan. Never retry an `unconfirmed` apply action.
   Do not bypass version, validation or approval failures by editing generated
   callers.

### Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Command completed, including a read check with findings (`doctor`, `config validate`) or a plan with blockers. Inspect `status`, `data` and `errors`. |
| `1` | Unexpected failure. Keep the error details for diagnosis. |
| `2` | Invalid command, option or value. Read the schema or help and correct the invocation. |
| `3` | Authentication, authorization or missing prerequisite. Check `auth status` and `doctor --scope tools,auth`. |
| `4` | Stale plan, conflict, unsupported version/feature or missing resource. Refresh state and create a new plan when needed. |
| `5` | Apply finished with `failed`, `not_run` or `unconfirmed` actions (partial result). Inspect `result show`; resume only safe failures. |
| `6` | Input, sign-in, version choice or confirmation required in non-interactive mode. Supply the missing option or complete sign-in first. |

For a full list of statuses, see [Exit Codes](overview.md#exit-codes). Read-only checks
such as `doctor` and `config validate` still return exit code `0` when findings exist;
inspect `data.healthy` or `data.valid` rather than relying on a nonzero exit.

### Common error codes and remedies

| Error or symptom | What it means | What to do |
| --- | --- | --- |
| `target_required`, `multiple_targets` | A target-required command was called without exactly one selector, or with more than one. | Pass exactly one of `--local`, `--github`, `--azdo` or `--context`. Use the root `alm4d.ps1` launcher to default to the application checkout. |
| `context_not_found` | The saved context name does not exist in this state directory. | Run `context list --output json` and use an existing name or pass a direct target. |
| `path_not_found`, `config_not_found`, `config_invalid`, `config_incomplete` | The local path or config file is missing, malformed or incomplete. | Check the path and `--state-dir`. After fixing syntax or values, run `config validate --local <path> --output json`. |
| `unknown_command`, `unknown_option`, `missing_option`, `missing_option_value`, `missing_argument`, `unexpected_argument`, `invalid_option` | The invocation does not match the command schema or a global option is in the wrong place. | Read `alm4d help <command>` or the command entry from `alm4d schema --output json`; do not guess flags or abbreviate command names. |
| `invalid_target`, `invalid_publication`, `invalid_output`, `invalid_provider`, `invalid_change_set_name`, `invalid_boolean` | A value has the wrong format or is not supported for this option. | Correct the value using the option table above; `--publish none` is only for local targets, and `--config-source` is only for `--local`. |
| `auth_required`, `auth_failed` | No usable provider credential was found, or interactive sign-in failed. | Set `GH_TOKEN`/`GITHUB_TOKEN` or `AZURE_DEVOPS_EXT_PAT`/`AZURE_DEVOPS_TOKEN`/`AZDO_TOKEN`, or sign in with `gh auth login`/`az login` before the unattended run. Check `auth status`. |
| `provider_target_unresolved`, `provider_required` | A provider operation needs a repository or organization that could not be resolved from the local checkout. | Add the provider `origin` remote, pass `--github` or `--azdo`, or save a context. For Azure DevOps setup, resolve the organization, project and repository explicitly. |
| `remote_clone_failed`, `remote_ref_not_found`, `remote_checkout_failed` | The remote snapshot could not be fetched or checked out. | Check the target format, `--ref`, network access and credentials. Remote targets read a temporary snapshot; local targets do not use `--ref`. |
| `version_profile_unsupported`, `feature_unsupported` | The configured ALM4Dataverse version does not support the command or requested feature. | Run `version status --local <path> --output json`, then upgrade or pin to a supported release and regenerate callers with `setup --apply-config`. |
| `floating_ref_choice_required`, `version_choice_required`, `version_choice_declined`, `floating_ref_choice_declined` | Setup needs an explicit moving-branch or version choice, or the interactive choice was cancelled. | Pass `--keep-floating`, `--pin-to <version>` or `--upgrade-to <version>` as appropriate; rerun interactively to choose. |
| `confirmation_required`, `confirmation_declined` | Apply needs confirmation in non-interactive mode, or the interactive answer was not yes. | Review the plan, then pass `--yes` for a non-interactive apply. A declined confirmation changes nothing. |
| `changeset_closed`, `changeset_kind_mismatch`, `changeset_target_mismatch` | The change set was already applied, mixes configuration and action intents, or belongs to another target. | Start a new change set for the new work and use one target and one kind per change set. |
| `plan_blocked`, `intent_plan_failed` | The plan has blockers or the staged intent could not plan. | Read `data.blockers` and `errors`, fix the cause in a new change set and plan again. Do not apply a blocked plan. |
| `plan_stale`, `plan_expired`, `plan_version_mismatch`, `plan_target_mismatch`, `invalid_plan_bundle`, `unsupported_plan_bundle` | The plan no longer matches the target, CLI version or expiry, or the imported bundle is invalid. | Use the same target and CLI version, check bundle format and schema version, and create a new plan. Plans expire after seven days. |
| `imported_plan_target_required` | An imported local plan was applied without a matching local target. | Pass the explicit matching `--local <path>` or `--context <name>`. |
| `resume_required` | The plan has a partial result and needs an explicit resume. | Inspect `result show`. If outcomes are known and safe, rerun apply with `--resume`; otherwise create a new plan. |
| `already_applied` (status) | The plan already completed successfully. | Treat as success; do not reapply. The previous `applyId` and actions are returned. |
| `provider_api_failed`, `provider_operation_failed`, `publish_failed` | A provider API call, provisioning operation or publication failed. | Read `details` for status, URI or outcome; fix permissions/state, then plan again. A failed publication may leave local writes applied; inspect before retrying. |
| `provider_operation_timeout` (and any `unconfirmed` outcome) | The operation did not confirm completion; its side effects may exist. | Investigate the target first. Do not retry automatically; a subsequent plan must reflect the observed state. |
| `state_corrupt`, `invalid_state_id` | A state file could not be read or an identifier contains invalid characters. | Use a separate `--state-dir` or remove the corrupt file after inspecting it; use valid change set and plan identifiers. |
| `unsupported_source`, `unsupported_command`, `unsupported_intent` | The requested source or work item is not implemented in this build. | Use the supported provider source options and delegated setup/APPLY-CONFIG paths. |
| `unexpected_error` | An unhandled failure occurred; `details.type` identifies the exception type. | Capture the command, exit code, sanitized message and details; rerun with a focused check rather than looping on the same call. |

### Common operational problems

- **A command waits at a prompt.** Use `--output json`/`--json` or `--ndjson` to imply
  `--no-input`, pass `--no-input` explicitly, and add `--yes` when you intend to
  apply. Complete sign-in before the unattended run.
- **Apply exits with code `5`.** The result is `partial`: inspect `result show
  <apply-id> --output json`. `not_run` actions were stopped by an earlier failure;
  `unconfirmed` outcomes must be investigated. Resume only when all remaining
  failures are safe retryable actions.
- **A plan is rejected as stale.** The target files, configuration digest, branch
  state or CLI version changed after planning. Do not force apply; create and review a
  new plan.
- **`config validate` or `doctor` exits `0` but is not healthy.** That is normal for a
  diagnostic check. Read `data.valid`/`data.issues` or `data.healthy`/`data.findings`
  and each finding's `Remedy`.
- **A configuration key is preserved or unknown.** Read `config explain <path>` and
  `config ownership` first. Setup preserves unknown keys when writing other values;
  do not delete or hand-edit generated callers to make a key disappear.
- **`generate request`, `shared update` or `shared history backup` produces a blocked
  plan.** These operations are deliberately delegated to existing setup scripts in
  this build. Use guided setup, `setup --apply-config`, or the `APPLY-CONFIG` pipeline
  or workflow instead of editing caller files or shared history directly.
- **`run watch` or `dashboard` behaves unexpectedly.** `run watch` returns one
  snapshot; use `run show`/`run logs` to poll. `dashboard` and `dashboard open` start
  an interactive process; agents should use `dashboard snapshot`.
- **Parallel jobs interfere with each other.** Give each job its own `--state-dir` or
  `ALM_STATE_DIR`. Change sets, plans, results and contexts are not shared between
  state directories unless explicitly exported and imported.

## Boundaries to respect

- `generate request`, `shared update` and `shared history backup` currently produce
  blocked plans. Caller regeneration and shared history updates remain with the setup
  scripts and the `APPLY-CONFIG` pipeline or workflow. Treat blockers as a stop
  signal, not as an invitation to edit generated files directly.
- `run watch` reports one state snapshot; use `run show` or `run logs` when polling
  from an automation loop.
- `dashboard` (and `dashboard open`) launches an interactive process for a person.
  Agents should use `dashboard snapshot`, `run`, and `approval` commands instead.
- Client-side configuration validation cannot replace provider or Dataverse checks
  performed during plan and apply. A `ready` plan is reviewable, not a guarantee that
  every provider precondition remains true at apply time.
- Never put credentials, tokens or real tenant, environment or user identifiers in
  commands, plans, transcripts or logs. Use sanitized examples and current
  environment-provided credentials.
