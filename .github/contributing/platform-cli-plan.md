# Platform CLI Plan

**Status:** implemented in [`cli/`](../../cli); see the [CLI guide](../../docs/cli/overview.md)
and [agent guide](../../docs/cli/agents.md). Generated workflow and pipeline regeneration and
shared-repository history backups or rewrites remain blocked plans delegated to the
existing setup flows. `alm4d shared update` performs fast-forward updates of a configured
shared repository copy.

This plan defines a command-line interface for ALM4Dataverse aimed at power users,
scripts and coding agents. It covers every setup activity, and the day-2 operations
and dashboard that sit alongside them. The goal is not a terminal copy of the wizard.
It is a predictable automation surface over the same setup and deployment behavior.

The existing setup scripts and browser wizard stay available. The CLI, wizard and
`-ApplyConfig` path should eventually use the same headless activity code so their
validation, previews and writes cannot drift apart.

## Decisions

| Area | Decision |
| --- | --- |
| Scope | Whole platform surface: setup, configuration, generated files, export, build, deploy, compare, runs, approvals and dashboard. |
| Runtime | PowerShell 7.2+ module with a thin `alm4d` launcher. The module contains the behavior; the launcher only finds PowerShell and loads the module. |
| Repository source | Local checkouts and remote GitHub or Azure DevOps repositories are equal, explicit target modes. |
| Safety | A single mutation plans, confirms and applies in one invocation. Multi-step changes stage intents with `--change-set <name>`; `alm4d change-set plan` reviews the combined plan and `alm4d change-set apply` executes it. |
| Command shape | Resource groups with verbs: `alm4d <resource> <verb> [name]`, for example `alm4d environment add TEST`. |
| Automation | Complete arguments never prompt. Machine-readable output, stable exit codes and no hidden current-directory target. |

## Goals And Non-Goals

Goals:

- Make every wizard setup activity available as an individual command.
- Let a script or agent compose several changes, inspect their combined effect and apply
  them once.
- Produce the same `alm-config.psd1`, generated workflow and pipeline files and platform
  changes as the wizard for the same intent.
- Support local checkout authoring and remote repository authoring without making one
  a second-class path.
- Make destructive or external actions reviewable, verifiable and safe to retry.
- Expose enough machine-readable detail for an agent to discover commands, resolve
  missing input and interpret failures without scraping text.

Non-goals for the first release:

- No generic `alm4d config set <path> <value>` escape hatch. It would bypass validation,
  ownership rules and the carefully designed editors. Power users can edit the file
  directly and run `alm4d config validate`.
- No new provisioning layer or deployment engine. The CLI drives the existing
  ALM4Dataverse behavior.
- No silent installation of Git, platform CLIs, PAC or other tools. Commands report
  what is missing and how to install it; the existing wizard can keep its download
  behavior.
- No automatic rollback. Like setup today, apply reports every action outcome and may
  leave partial changes.

## How The Interface Works

### Command Grammar

```text
alm4d <group> [<subgroup>] <verb> [name or id] [options]
```

Examples:

```text
alm4d environment add TEST --branch main --change-set setup-test --dataverse https://contoso-test.crm.dynamics.com
alm4d change-set plan setup-test
alm4d change-set apply setup-test --yes
```

Global options may appear before or after the command:

| Option | Purpose |
| --- | --- |
| `TARGET` | Selects the application repository. See [Targets](#targets). |
| `--change-set <name>` | Opts into a multi-step change: adds the intent to the named change set, creating it if missing, and does not apply. Without it, a single mutation plans and applies immediately after confirmation. |
| `--output human\|json\|ndjson` | Selects output format. `human` is the default in a terminal. Structured formats never prompt. |
| `--yes` | Confirms an apply or other guarded action without an interactive question. Required for non-interactive apply. |
| `--no-input` | Fails instead of prompting for missing input. |
| `--state-dir <path>` | Uses a separate directory for change sets, plans and results. Also available as `ALM_STATE_DIR`, which lets agents and CI jobs isolate parallel runs. |
| `--verbose`, `--quiet`, `--help` | Adjust logging or show help. Help never requires authentication. |

Aliases are limited to documented, non-ambiguous forms. Command names are not
abbreviated automatically.

### Targets

Every target is explicit. There is no implicit use of the current directory or a
previously selected repository.

| Selector | Meaning |
| --- | --- |
| `--local <path>` | An application checkout. Authoring reads its working tree, including uncommitted edits. |
| `--github <owner>/<repo>` | A GitHub repository. Reads clone a temporary snapshot of the selected ref. |
| `--azdo <org>/<project>/<repo>` | An Azure DevOps repository with the same behavior. |
| `--context <name>` | A saved target. It is a convenience for typing; every plan records the resolved target, not just the context name. |

Remote selectors accept `--ref <branch\|tag\|commit>`, defaulting to the repository's
default branch. Local selectors do not take `--ref`; the checkout already defines the
snapshot. Commands that touch a shared workflow repository accept the matching source
selector: `--source-local`, `--source-github` or `--source-azdo`, plus `--source-ref`.

Contexts are managed with `alm4d context`. A local checkout resolves its GitHub or Azure
DevOps target from its Git remote. If there is no unambiguous remote, config-only
commands still work and platform commands fail with an instruction to pass a remote
target or save a context. The plan always records the chosen remote.

### Local And Remote Modes

The same commands produce the same desired configuration in both modes. They differ
only in where the source comes from and how file changes are published.

| Step | Local mode | Remote mode |
| --- | --- | --- |
| Read | Working tree at the selected path. | Temporary clone at the selected ref, pinned to a commit. |
| Plan | Records the base commit and a digest of relevant working-tree files. | Records the resolved commit SHA. |
| Apply files | Writes `alm-config.psd1` and generated files in the checkout. By default they stay uncommitted. | Commits to a branch or opens a pull request according to the plan's publication choice. |
| Other actions | Platform and Dataverse actions run from the plan. | The same actions run from the plan. |

Local apply accepts `--publish none|commit|pull-request`; `none` is the default. Remote
apply accepts `commit` or `pull-request`; `pull-request` is the default. Publication is
recorded in the plan, so apply cannot choose differently.

Platform and Dataverse resources do not depend on publishing the local file changes.
A plan shows file actions and remote actions separately because one can succeed while
the other fails. For example, a local config can be written while an Entra app
creation fails.

Runtime operations (`export`, `build`, `deploy`, `compare`, approvals and run controls)
use committed configuration, never uncommitted local files. Remote targets read the
committed snapshot at the configured ref. With `--local`, the CLI reads
`alm-config.psd1` from the selected commit (`HEAD`); commit and push configuration
changes before dispatching runtime operations.

### Change sets, Plans And Apply

A single mutating command computes a plan, confirms it (unless `--yes` is passed) and
applies it immediately. A multi-step change opts into a named change set with
`--change-set <name>`:

1. A mutating command with `--change-set <name>` appends the intent to that change set,
   creating it if missing, and does not change the target. Change sets are bound to one
   target and one kind: configuration or action.
2. `alm4d change-set plan <name>` reads current target state, validates the combined
   intent, discovers dependent resources and computes an immutable plan, reusing the
   latest plan while the change set and target snapshot are unchanged. The plan
   contains file changes, platform and Dataverse actions, warnings, blockers and
   postconditions.
3. `alm4d change-set apply <name>` applies that valid plan, or computes a new one when
   needed, using `--yes` non-interactively. It checks that the target still matches the
   plan's preconditions and records every outcome. A successful apply closes the
   change set name. `alm4d apply <plan-id>` remains for imported plans and explicit
   resume.
4. `alm4d result show <apply-id>` reports what happened, including actions that were not
   run or whose outcome could not be confirmed.

A change set can collect many changes, such as a branch, two environments, their identities
and their runtime values, so a user reviews one combined plan. Configuration and action
intents cannot share a change set because a pipeline dispatch must use the committed
configuration it will run with.

A plan is reusable only while it is valid. Apply refuses a plan when the selected source,
branch head, configuration digest or relevant platform resources have changed. The
remedy is a new plan, not a silent replan. A successful apply is recorded so repeating
the same apply returns `already_applied`. A failed apply can be resumed with the same
plan only for actions whose prior outcome is known; an action with an unknown outcome
is never retried automatically.

Plans record the CLI and core version that produced them. Apply rejects a different
version by default because action behavior could differ, and asks for a new plan.

### Input, Confirmation And Output

- A command with enough arguments never prompts. Missing required input fails in
  non-interactive use with a structured error naming the option or resource to supply.
- Interactive terminal use may prompt for missing values, but never turns a missing
  target into an implicit choice.
- `--no-input` forbids all prompts, including sign-in. `--output json` and `ndjson` imply
  `--no-input`. Applying without `--yes` then fails with `confirmation_required`.
- Human output uses tables and summaries. JSON writes one stable result envelope to
  standard output, with progress and diagnostics on standard error. `ndjson` streams one
  event per line for long-running apply, run watching and log following.
- Secret values are never accepted as ordinary arguments that appear in shell history.
  Commands read them from standard input or a file. Plans, results, logs and change sets
  record secret names and destinations, never values.
- Secret input is held in a short-lived protected store until apply or change set removal.
  The store uses an operating-system credential store where available and otherwise a
  restricted-permission file, with a pluggable secret store for managed environments.

### Exit Codes And Errors

| Code | Meaning |
| --- | --- |
| `0` | The command completed. This includes a read-only check with findings, and a plan with changes; inspect the result for `status`. |
| `1` | Unexpected failure. |
| `2` | Invalid command, option or value. |
| `3` | Authentication, authorization or missing prerequisite. |
| `4` | Stale plan, changed precondition, conflict or resource not found. |
| `5` | Apply finished with failed, not-run or unconfirmed actions. |
| `6` | Input, sign-in or confirmation required in non-interactive mode. |

Errors in JSON mode have a stable shape: `code`, `message`, `hint`, `retryable` and
optional `details`. `retryable` never tells an agent to repeat an action whose outcome
is unconfirmed.

## Command Outline

Options below show the decisions a command captures, not every flag. The generated
command schema is the exhaustive reference. Only implemented commands appear in
`alm4d schema`.

`TARGET` is a required target selector on every command that reads or changes an
application repository. It is shown as a placeholder rather than repeating the three
selector forms on each line. `alm4d doctor` can omit it for local tool checks.

### Discovery, Targets And Session

```text
alm4d version [--json]
alm4d help [group [verb]] [--json]
alm4d schema [--json]                         Machine-readable commands, options and output schemas
alm4d completion <pwsh|bash|zsh|fish>

alm4d target show TARGET                      Resolved platform, repository, ref, config source and cloud
alm4d context list
alm4d context show <name>
alm4d context use <name> TARGET [--source ...]
alm4d context remove <name>

alm4d auth status [--provider github|azdo]
alm4d auth login --provider github|azdo [--method browser|device] [--account <name>]
alm4d auth logout --provider github|azdo [--account <name>]

alm4d doctor [--scope all|tools|auth|config|provider|dataverse] [TARGET]
```

Context changes and sign-in change only local CLI configuration or session caches, not
the selected repository, so they run immediately. `alm4d doctor` is read-only and reports
findings, affected commands and remedies. `alm4d schema` is the discovery contract for
agents: every entry states target kinds, required authentication, whether it mutates,
whether it takes a change set, output schema version and an example.

### Repository And Platform Bootstrap

```text
alm4d repo show TARGET
alm4d repo create --github <owner>/<repo> --visibility private [--initialize]
alm4d repo create --azdo <org>/<project>/<repo> [--initialize]
alm4d repo initialize TARGET               Seed an empty application repository

alm4d provider show (--github <owner> | --azdo <org>)
alm4d provider project create --azdo <org>/<project> --process <process> [--visibility ...]
alm4d provider extension ensure --azdo <org> --extension <id> [--publisher ...]

alm4d shared create (--github <owner>/<repo> | --azdo <org>/<project>/<repo>) [--visibility private|public] [--branch <branch>] [--upstream-github <owner>/<repo>] [--upstream-ref <ref>]
alm4d shared show TARGET
alm4d shared source set TARGET (--source-local <path> | --source-github <owner>/<repo> | --source-azdo <org>/<project>/<repo>) [--source-ref <ref>] [--update-strategy seed|fast-forward|rebase|reset] [--backup]
alm4d shared update TARGET [--strategy fast-forward|rebase|reset] [--backup on|off] [--upstream-github <owner>/<repo>] [--upstream-ref <ref>]
alm4d shared upstream releases TARGET [--upstream-github <owner>/<repo>]
alm4d shared history backup TARGET --branch <branch>

alm4d publication show TARGET
alm4d publication set TARGET --mode commit|pull-request [--target-branch <branch>] [--branch-name-prefix <prefix>]

alm4d cloud show TARGET
alm4d cloud set TARGET <cloud>
```

Creation selects a resource that may not exist yet, so those commands name their target
with the creation flags rather than a repository selector. `alm4d shared create`
creates and seeds a shared repository copy directly without an application repository;
`alm4d shared source set` selects an existing shared source for an application
repository. `alm4d shared update` changes existing shared history; normal configuration
plans seed or fast-forward it when the selected strategy permits. Fast-forward is the
default and currently the only applied update strategy; it rejects a diverged shared
branch instead of rewriting history. Rebase, reset and history backup plans remain
blocked, and rebase and reset plans include the optional backup action and show it
explicitly.

### Branches, Environments, Identities And Values

```text
alm4d branch list TARGET
alm4d branch show <branch> TARGET
alm4d branch add <branch> TARGET --default-branch <branch> --dev <name> --dataverse <url>
alm4d branch set <branch> TARGET [--dev ...] [--build-validation on|off] [--baseline <version>]
alm4d branch remove <branch> TARGET

alm4d environment list TARGET [--branch <branch>]
alm4d environment show <name> TARGET [--branch <branch>]
alm4d environment add <name> TARGET --branch <branch> --order <n> --dataverse <url>
alm4d environment set <name> TARGET [--branch <branch>] [--compare-schedule on|off] [--approval-mode ...] [--reviewer ...]
alm4d environment remove <name> TARGET [--branch <branch>]

alm4d identity list TARGET
alm4d identity show <name> TARGET
alm4d identity add <name> TARGET --auth workload-identity|client-secret [--app-id <id>] [--tenant <id>]
alm4d identity set <name> TARGET [--auth ...] [--app-id <id>] [--tenant <id>]
alm4d identity bind <name> TARGET --environment <name> --service-account <upn> [--service-account-business-unit <business-unit>]
alm4d identity secret rotate <name> TARGET
alm4d identity remove <name> TARGET

alm4d value list TARGET --environment <name>
alm4d value set TARGET --environment <name> <logical-name> --value <text>
alm4d value set TARGET --environment <name> <logical-name> --value-stdin
alm4d value set TARGET --environment <name> <logical-name> --secret --secret-file <path>
alm4d value unset TARGET --environment <name> <logical-name>
```

`alm4d value` manages connection-reference IDs and environment-variable overrides stored
in GitHub or Azure DevOps variables and secrets. It does not read or display existing
secret values.
Removing a non-sensitive override returns the managed value to the solution default;
removing a secret deletes it at its destination. `identity secret rotate` creates a new
secret without placing it in configuration.

### Solutions, Mappings And Optional Configuration

These commands edit the managed sections of `alm-config.psd1`. They share one option
vocabulary for lists and ordered items: `--before`, `--after`, `--index`, and repeated
options for collections. The exact option set comes from each resource's schema.

```text
alm4d solution list TARGET
alm4d solution show <name> TARGET
alm4d solution add <name> TARGET [--folder <path>] [--unmanaged] [--check]
alm4d solution set <name> TARGET [--folder ...] [--unmanaged on|off] [--check ...]
alm4d solution move <name> TARGET (--before <name> | --after <name> | --index <n>)
alm4d solution remove <name> TARGET
alm4d solution-check show|set TARGET [options]

alm4d d365-app list|show|add|set|remove TARGET
alm4d d365-app add <name> TARGET --minimum-version <version>

alm4d solution mapping list|show|add|set|remove TARGET  Plug-ins, code apps, Power Pages code sites, web resources
alm4d classic-pages list|show|add|set|remove TARGET
alm4d data list|show|add|set|remove TARGET        Jobs, tables, FetchXML, schedules and advanced fields
alm4d asset list|show|add|set|remove TARGET
alm4d hook list|show|set|remove TARGET
alm4d sharepoint list|show|add|set|remove TARGET
alm4d infrastructure-module list|show|add|set|remove TARGET  Bicep and Terraform deployment modules

alm4d setting list|show|set|unset TARGET --phase <phase> <key>
alm4d runner show|set TARGET [options]
alm4d tuning show|set TARGET [options]             Versioning, concurrency, collision guard, baseline and timeout
alm4d runtime list|show|set|remove TARGET          PAC, Node.js, PowerShell modules, NuGet and script dependencies
alm4d deployment show|set TARGET                   GitHub promotion and credential storage, OIDC subject format
```

Each group validates its own values and cross-references, such as solution dependency
order, required runtime values and component mapping destinations. `set` changes only
the named fields; omitting an option does not clear it. Removal is explicit with
`remove` or `unset`. `alm4d setting` uses the existing phase and settings catalog rather
than accepting arbitrary names.

Read-only configuration inspection is separate from editing:

```text
alm4d config show TARGET [--effective]
alm4d config validate TARGET
alm4d config diff TARGET [--change-set <name>]
alm4d config explain TARGET <path>
alm4d config ownership TARGET [path]
```

`--effective` shows merged defaults and sources. `alm4d config explain` identifies who
owns a key, whether CLI commands manage it and which reference describes it.
`ownership` makes preserved and unsupported keys visible rather than hiding them.

### Change sets, Plans And Results

```text
alm4d change-set list
alm4d change-set show <name>
alm4d change-set plan <name>                  Compute or reuse the reviewable plan
alm4d change-set apply <name> [--yes]         Apply the change set plan
alm4d change-set remove <name>

alm4d plan list
alm4d plan show <plan-id>
alm4d plan diff <plan-id>                     Show exact file and action differences
alm4d plan export <plan-id> --file <path>     Write a portable plan bundle
alm4d plan import --file <path>               Import a plan bundle into this state directory
alm4d apply <plan-id> [--yes] [--resume]
alm4d result list
alm4d result show <apply-id>
```

The plan presentation reuses the setup review hierarchy: the GitHub or Azure DevOps
project or repository, then named targets such as an environment or variable group, then
selectable actions.
Human output summarizes first and offers diffs on request. JSON includes every action,
its dependencies, warnings, blockers and whether a value is secret. `alm4d plan diff`
never pages in non-interactive use.

`alm4d apply` prints progress to standard error in human and JSON modes so standard
output remains one result. In `ndjson` mode it emits action-start, action-result and
final-result events. A result distinguishes `applied`, `skipped`, `failed`, `not_run` and
`unconfirmed`.

### Day-2 Operations

Action commands use a `request` verb because they stage an action in a change set rather
than starting it. The remaining command verbs read state; `run cancel` and approval
decisions are mutating and therefore stage intents too.

```text
alm4d generate request TARGET [--branch <branch>] [--change-set <name>]
alm4d export request TARGET --branch <branch> [--change-set <name>]
alm4d build request TARGET --branch <branch> [--change-set <name>]
alm4d compare request TARGET --branch <branch> --environment <name> [--change-set <name>]
alm4d deploy request TARGET --branch <branch> --environment <name> [--build <run-id>] [--change-set <name>]

alm4d run list TARGET [--branch <branch>] [--environment <name>] [--status <status>]
alm4d run show <run-id> TARGET
alm4d run watch <run-id> TARGET [--follow]
alm4d run logs <run-id> TARGET [--job <name>] [--follow]
alm4d run cancel <run-id> TARGET [--change-set <name>]

alm4d approval list TARGET [--pending]
alm4d approval show <approval-id> TARGET
alm4d approval approve <approval-id> TARGET [--change-set <name>]
alm4d approval reject <approval-id> TARGET --reason <text> [--change-set <name>]
```

`generate request` is the CLI form of `-ApplyConfig`: it regenerates workflows and
pipelines from committed configuration and publishes them; it does not provision
resources. `export`, `build`, `compare` and `deploy` dispatch the configured GitHub
Actions workflow or Azure DevOps pipeline for the selected branch and target. Their
plans show the resolved commit, environment, relevant configuration and what the platform
will do. Deploy may finish apply with a run that is waiting for approval; granting that
approval is a separate planned action.

Run plans are idempotent by plan ID. Before dispatch, apply checks for an existing run
that matches the plan and target. If the platform's response leaves it unclear whether a
run started, the result is `unconfirmed` and is not retried automatically. Hooks are not
run as standalone CLI commands; their configured stages execute inside the build or
deploy run that invokes them.

### Dashboard

```text
alm4d dashboard open TARGET [--console]
alm4d dashboard snapshot TARGET [--branch <branch>] [--json]
```

`dashboard open` starts the existing project dashboard, using the real auth and data
sources. `dashboard snapshot` returns the same read-only board data for an agent or
report. Actions taken inside the browser dashboard use the same activity contracts as
the CLI: they show a plan-like confirmation before changing or dispatching anything.
The CLI does not need a separate dashboard action vocabulary; `export request` and
`approval approve` are that vocabulary.

## Architecture

### One Headless Activity Layer

The wizard currently mixes editors, state, validation, preview generation and apply in
large flows. The CLI must not copy those flows. Extract an activity layer that both
interfaces call. Each activity provides:

- Read current state and describe what is configured.
- Validate a requested intent, including values it can only check against GitHub, Azure
  DevOps or Dataverse.
- Convert intent plus state into normalized plan actions, using the existing preview
  builders and action hierarchy.
- Execute an approved action through existing platform and Dataverse helpers.
- Verify the expected postcondition and return a typed outcome.

The first extraction should reuse the existing configuration reader, writers,
ownership classification, preview and apply action types, and platform clients. Moving
the wizard onto the same layer can happen incrementally, guarded by parity tests. A
temporary adapter around an existing helper is acceptable; reimplementing its rules is
not.

### Module And Launchers

```text
cli/
  Alm4Dataverse.Cli.psd1
  Alm4Dataverse.Cli.psm1
  Private/00-Core.ps1             Parsing, output, state store, process and diff helpers
  Private/10-Targets.ps1          Local, remote and context target resolution
  Private/20-Config.ps1           Merge, validation, ownership and PSD1 text updates
  Private/30-Lifecycle.ps1        Change sets, plans, file publication and apply engine
  Private/40-ConfigCommands.ps1   Configuration and resource command behavior
  Private/50-Operations.ps1       Platform adapters, pipeline actions, runs and approvals
  Private/90-Registry.ps1         Command catalog and CLI entry point
  bin/alm4d.ps1                   PowerShell launcher
  bin/alm4d.cmd                   Windows command shim
  bin/alm4d                       POSIX launcher
```

The shared activity layer lives with the setup implementation it reuses, not inside the
UI modules. The release build bundles the activity layer, setup core and CLI module
together from one source set. A version check fails the build if the bundled setup core
used by the scripts and CLI differs. The CLI module requires PowerShell 7.2 or newer;
the existing setup scripts keep their current Windows PowerShell 5.1 support.

Releasing the CLI with the same version and tag as ALM4Dataverse keeps templates,
generated workflow and pipeline files and the shared template version aligned.
`alm4d version` reports the CLI, bundled core, shared template version and configured
runtime dependency versions.
Installing the module is a separate release asset step and is never performed
implicitly by another command.

### Change sets, Plans And Storage

Change sets, plans, apply journals and result records are versioned JSON documents in the
state directory. They contain no access tokens or secret values. They record enough
information to show the resolved target, source snapshot, configuration digest and tool
version, and to verify preconditions at apply time. File permissions restrict them to
the current user.

State is local to the machine by default. Sharing a plan between machines requires
exporting and importing a portable plan bundle; the bundle includes the plan and its
input snapshot but never credentials or secret values. An imported plan is still
subject to the same precondition checks.

Secret values use a separate protected store. A change set references a secret slot; the
plan lists only the destination and name. Apply resolves the slot, and the value is
deleted after a successful apply or when the change set is removed. If the value is missing
at apply time, apply stops before the dependent action with an input-required error.

### Platforms And Runtime

Core commands speak in ALM4Dataverse concepts, not GitHub or Azure DevOps terms.
Platform adapters translate plan actions and observations. Platform-neutral validation
stays in the activity layer. Platform-specific validation, such as Azure DevOps
extension requirements or GitHub environment rules, comes from the adapter and appears
as warnings or blockers in the plan.

Authentication reuses existing sessions and environment credentials for GitHub,
Azure DevOps, Azure, Power Platform and Dataverse. Commands never print token values,
and `alm4d auth status` reports account, tenant, cloud, expiry and missing scopes only.
Sign-in is a direct local-session command, not a planned target mutation. Plans record
tenant and cloud and fail at apply if the active session resolves to a different one.

## Delivery Plan

Each milestone ships working commands, schema entries, tests and documentation. A
command does not appear in the public catalog until its plan and apply path work for
both GitHub and Azure DevOps; an experimental section is unnecessary.

### Milestone 1: Contract And Read-Only Value

- Create the module, launchers, global options, structured output, errors, state
  directory, schema/help generation and completion.
- Implement target resolution for local, GitHub and Azure DevOps, including context
  records and source snapshots.
- Implement `version`, `target show`, `context`, `auth status/login/logout`,
  `doctor`, `config show`, `config validate`, `config explain` and `config ownership`.
- Implement `plan list/show/diff` and `result list/show` around the change set and plan
  store, with tests for integrity, expiry, permissions and redaction.
- Prototype the headless activity interface with one read-only activity and one
  config-only editor to prove the adapter before broad extraction.

### Milestone 2: Configuration Authoring And Generation

- Add every configuration resource command from the outline, first for local and remote
  snapshots, with combined-change set validation and exact `alm-config.psd1` diffs.
- Implement plan generation for workflow and pipeline files and the config-only apply
  path. Cover both platforms and the same serialization, ownership and preservation
  rules as the wizard.
- Add `generate request` with local, commit and pull-request publication, including the
  existing GitHub workflow replacement behavior.
- Reach parity with wizard preview for every configuration editor, including warnings,
  runtime-value discovery and blockers. No platform resource is created in this
  milestone; plans may contain blockers for unsupported apply actions.

### Milestone 3: Platform And Dataverse Provisioning

- Add planned apply for branches, environments, identities, credentials, runtime values
  and platform setup (environments, variable groups, service connections, pipelines,
  permissions and federated credentials).
- Add Dataverse application users, service-account users and role verification.
- Implement precondition checks, verification, partial-failure results, resume rules and
  confirmation behavior. Add tests that inject failure before, during and after each
  resource type and prove uncertain actions are not retried.
- Deliver this as vertical slices: an activity works for plan and apply on both
  platforms before moving on. Start with environments and runtime values, then
  identities and credentials, then repository and platform bootstrap.

### Milestone 4: Bootstrap And Complete Setup Parity

- Add repository creation, project and extension setup, shared-repository source and
  history commands, and empty-repository initialization.
- Compose all setup activities into a complete first-run scenario. Add a parity suite
  that runs the wizard and the equivalent CLI change set against the same fixture and compares
  the resulting config, generated files, plan actions and platform state.
- Exercise real flows with the setup end-to-end harness; keep pull-request-only and
  platform-specific branches in that matrix.

### Milestone 5: Day-2 Operations And Dashboard

- Add `run`, `approval`, `export`, `build`, `compare` and `deploy` commands over a
  platform operations adapter, with idempotency and uncertain-dispatch handling.
- Add `dashboard snapshot` and `dashboard open`, and route interactive dashboard actions
  through the same plan and confirmation services.
- Ensure day-2 plans use committed branch configuration and clearly identify the
  resolved commit, environment, build and platform run they refer to.

### Milestone 6: Packaging And Adoption

- Publish the module, launchers, install instructions and agent guide as release assets.
- Add a generated command reference and an agent quickstart covering discovery,
  structured errors, change sets, plan review and apply.
- Run the existing setup scripts and `-ApplyConfig` regression suites unchanged. The
  wizard and CLI remain supported; nothing switches automatically to the CLI.

## Tests And Documentation

Tests must cover the contract, not only individual functions:

- Every schema command has validation, help, example, JSON shape and exit-code tests.
- A complete argument set produces no prompt. Missing input fails with the documented
  code in `--no-input` and JSON modes. Secrets never appear in output, plans, logs or
  apply records.
- Golden plans for representative GitHub and Azure DevOps changes. Mixed change sets show
  combined effects and cross-resource warnings.
- Apply refuses changed local files, moved remote branches, changed CLI versions and
  changed platform resources. Re-applying a completed plan is safe; uncertain actions
  are never retried.
- Local and remote modes produce the same serialized config and generated files for the
  same intent. Runtime operations reject uncommitted or unpushed configuration.
- Wizard and CLI parity for each activity, with shared helper tests remaining the source
  of truth for detailed validation.
- Contract tests for action dispatch use fakes and run without tenant credentials.
  Live provisioning runs only through the existing disposable-environment harness.

Documentation should present the CLI as a separate power-user and automation path, not
expand the basic wizard guide. Keep a short task guide for common flows and let the
generated reference hold exhaustive options. The agent guide explains how to discover
commands, create and inspect a plan, handle each error code and avoid re-running an
unconfirmed action.

## Open Questions

These need a short design decision before the related milestone, with a proposed
default in parentheses.

- **Local checkout with several remotes.** Which remote is the platform target when
  `origin` is a fork and another remote is upstream? (Default to `origin`; allow a saved
  context to name the publication remote and fail when it cannot be resolved uniquely.)
- **Plan bundle portability.** Which parts of the snapshot are included when a plan is
  exported to another machine? (Include changed config inputs and the plan; keep
  generated output reproducible from those inputs rather than bundling all secrets or
  platform state.)
- **State retention.** How long should plans and results stay by default? (Keep results
  until the user removes them; expire unused change sets and plans after a configured period,
  and always show expiry in `show`.)
- **Operating systems.** Does the first release support macOS as well as Windows and
  Linux? (Ship Windows and Linux first if existing platform authentication helpers are
  not validated on macOS; add macOS once the same contract tests pass.)
