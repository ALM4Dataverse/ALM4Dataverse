# Using the ALM4Dataverse CLI from agents

`alm4d` is designed for tools that cannot answer prompts or interpret colored tables.
This guide describes the stable automation contract. See the [CLI overview](overview.md)
for the task-oriented guide, or open the matching page from the
[command group reference](overview.md#command-group-reference) for a group's commands,
arguments and options.

## Discover Commands

Run these read-only commands without a target:

```powershell
./cli/bin/alm4d.ps1 schema --output json
./cli/bin/alm4d.ps1 help branch --output json
./cli/bin/alm4d.ps1 version --output json
```

`schema --json` returns every implemented command with its `kind`, `targetRequired`,
`mutating`, `requiresAuth`, positional limits and named options. Option types are:

- `String` — one value.
- `StringArray` — repeat the option for each value.
- `Int` — an integer.
- `Bool` — accepts `on`/`off`, `true`/`false` or no value for true.
- `Switch` — no value.

Do not guess flags. Read the command's schema entry or `help` first.

## Always Pass A Target

Repository commands require exactly one of `--local`, `--github`, `--azdo` or
`--context`. There is no implicit working-directory target. Commands that create a
repository, project or extension use the selector to name the destination.

Use `--local` for an existing checkout, or a remote selector for a temporary snapshot.
A saved context is convenient for people but a plan always embeds the resolved target,
so apply does not depend on the context still existing.

## Single Changes And Change Sets

The interactive `setup` command starts guided setup directly for a person or an agent
with an interactive terminal. Before launching the wizard it checks the configured
ALM4Dataverse version and shows keep, optional upgrade and pin choices when relevant.
In non-interactive mode, pass `--keep-floating` when following a moving branch, or
`--pin-to <version>` / `--upgrade-to <version>` to use a fixed version; an older fixed
version is kept unless `--upgrade-to` is supplied.

A single resource or day-2 mutation plans and applies immediately. In JSON mode,
`--yes` is required to confirm apply; without it the command returns
`confirmation_required` and leaves the target unchanged. The successful JSON result
contains `data.planId`, `data.applyId`, `data.status` and `data.actions`.

For multiple related changes, pass `--change-set <name>` to every mutation. The first
command creates the named change set; later commands append intents. Use the same
target and intent kind: configuration and action intents cannot be mixed.

1. Stage commands with `--change-set <name> --output json`. Each returns
   `changeSetId = <name>` and `status = staged`; no target changed.
2. Run `change-set plan <name> --output json`. Inspect `data.planId`, `data.status`,
   `data.actions`, `data.files`, `data.blockers` and `data.warnings`. Repeating plan
   returns the same plan while the change set and target snapshot are unchanged.
3. If status is `blocked`, fix the cause in a new change set and plan again. Do not
   call apply.
4. Review with `plan show` or `plan diff`, then run
   `change-set apply <name> --yes --output json`. It reuses the valid plan, or
   computes a new one when the change set or target changed. A successful apply
   closes the change set name.

Plans are immutable; changing the change set does not change an existing plan. A plan
becomes stale if the CLI version, files, configuration digest (a fingerprint of
`alm-config.psd1`) or branch state change. Create and review a new plan instead of
applying a stale one.

Recommended shell sequence for a multi-step change:

```powershell
$Repo = 'C:\src\contoso-app'
$alm = './cli/bin/alm4d.ps1'
$changeSet = 'setup-test'
$null = & $alm branch add develop --dev Dev-develop --local $Repo --change-set $changeSet --output json | ConvertFrom-Json
$null = & $alm solution add ContosoCore --local $Repo --change-set $changeSet --output json | ConvertFrom-Json
$plan = & $alm change-set plan $changeSet --output json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or $plan.data.status -ne 'ready') { throw ($plan.data.blockers -join '; ') }
$apply = & $alm change-set apply $changeSet --yes --output json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw ($apply.data.actions | ConvertTo-Json -Depth 10) }
```

In `pwsh`, `--json` is a shorthand for `--output json`. JSON and NDJSON modes imply
`--no-input`, so a command never waits for a prompt.

## Parse Results And Errors

A successful or diagnostic command returns one envelope:

```json
{
  "schemaVersion": "1.0",
  "command": "plan",
  "status": "ready",
  "exitCode": 0,
  "data": {},
  "warnings": [],
  "errors": []
}
```

Errors use the same envelope with `data: null` and an `errors` array. Each error has:

- `code` — stable machine-readable category, for example `plan_stale`,
  `plan_blocked`, `confirmation_required`, `provider_target_unresolved`,
  `feature_unsupported`, `version_profile_unsupported`,
  `floating_ref_choice_required`, `version_choice_required` and
  `version_choice_declined`.
- `message` — human-readable explanation.
- `hint` — suggested next action, possibly empty.
- `retryable` — whether repeating the same invocation could succeed. Never repeat an
  action whose status is `unconfirmed`.
- `details` — optional platform status, URI or outcome metadata.

Use the process exit code for control flow and `status`/`errors` for explanation.
Read-only checks such as `config validate` and `doctor` return exit code `0` when the
check ran; inspect `data.valid` or `data.healthy` for findings.

## Handle Apply Outcomes

Each action result has one of:

- `applied` — action completed and was verified.
- `skipped` — action was not needed.
- `failed` — action did not complete and its outcome is known. A failed action with
  `retryable: true` can be retried with `apply <plan-id> --yes --resume`.
- `not_run` — an earlier failure stopped the plan before this action.
- `unconfirmed` — the platform or remote did not confirm the outcome. Investigate the
  target before doing anything else. Apply never retries this action automatically and
  returns exit code `5`.

When applying an imported local plan, pass an explicit `--local <path>` or
`--context <name>` that matches the plan target.

A plan with any failed, not-run or unconfirmed action is `partial`. Successful
actions are not rolled back. `--resume` skips successful actions, retries safe failed
actions and leaves unconfirmed actions alone. If the target changed, create a new
plan instead of resuming.

## Secrets

Never put a secret in a command-line option, plan bundle, issue or log. Stage secret
values with `--secret-file <path>` or `--secret-stdin`. The change set and plan
contain only a secret slot ID. Apply reads the protected slot, and a successful apply
deletes it.

`git` prompts, browser sign-in and interactive GitHub and Azure CLI sign-in must be completed before
an unattended run. Check `auth status` or use environment tokens (`GH_TOKEN`,
`GITHUB_TOKEN`, `AZURE_DEVOPS_EXT_PAT`, `AZURE_DEVOPS_TOKEN`). For a private upstream
GitHub repository, set `UPSTREAM_READ_TOKEN`; `shared upstream releases` and
`shared update --upstream-ref latest` can then list and select its releases. `doctor --scope
tools,auth,config` gives a structured readiness report.

## Isolate Parallel Work

The default state directory is per user. Give each concurrent job or agent its own
directory:

```powershell
./cli/bin/alm4d.ps1 change-set plan setup-test --state-dir C:\temp\job-42 --output json
```

or set `ALM_STATE_DIR`. Plans and results from one state directory are not visible
from another unless exported with `plan export` and imported with `plan import`.

## Boundaries To Respect

- `generate request` and `shared history backup` currently produce blocked plans.
  Regeneration of generated workflow and pipeline files and shared history backups
  remain with the setup scripts and the `APPLY-CONFIG` pipeline or workflow. Treat
  blockers as a stop signal, not as an invitation to edit generated files directly.
  `shared create` creates and seeds a shared repository copy when the target does not
  exist; `shared update --strategy fast-forward` updates a configured shared repository
  copy from upstream after planning and confirmation. Rebase, reset and backup plans
  remain blocked with guidance.
- `run watch` reports one state snapshot; use `run show` or `run logs` when polling
  from an automation loop.
- `dashboard` (and `dashboard open`) launches an interactive process for a person.
  Agents should use `dashboard snapshot`, `run`, and `approval` commands instead.
- Client-side configuration validation cannot replace platform or Dataverse checks
  performed during plan and apply. A `ready` plan is reviewable, not a guarantee that
  every platform precondition remains true at apply time.
