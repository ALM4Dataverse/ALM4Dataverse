# ALM4Dataverse CLI (`alm4d`)

`alm4d` is the command-line interface for power users, scripts and coding agents. It
uses the same `alm-config.psd1` rules and setup helpers as the guided wizard, but
exposes individual activities as commands with reviewable plans.

PowerShell 7.2 or newer is required. The CLI is a PowerShell module with thin
launchers:

```text
cli/bin/alm4d.ps1     PowerShell launcher on every platform
cli/bin/alm4d.cmd     Windows command shim
cli/bin/alm4d         POSIX launcher
```

For example, from a source checkout:

```powershell
./cli/bin/alm4d.ps1 version
./cli/bin/alm4d.ps1 schema --json
```

The release package `alm4d-cli.zip` contains the same `cli`, `setup`,
`pipelines/scripts`, `copy-to-your-repo` folders, `alm-config-defaults.psd1` and the
generated `setup-github.ps1`, `setup-azdo.ps1` and `setup-gitlab.ps1` scripts. Extract it
and run `cli/bin/alm4d.ps1`; no installer writes outside the extracted folder.

Application repositories receive a root `alm4d.ps1` launcher from `copy-to-your-repo`.
It reads the application's committed configuration, fetches the configured shared
repository and ref, and runs the CLI from that exact shared checkout with the
application checkout as the default local target. Run it with no arguments for the
default help message:

```powershell
./alm4d.ps1
./alm4d.ps1 setup
./alm4d.ps1 setup --console
./alm4d.ps1 dashboard
./alm4d.ps1 help solution
```

`setup` is the one direct interactive command rather than a staged plan: it starts
the guided setup wizard for the selected repository. Add `--console` for the terminal
menu, or `--apply-config` (optionally with `--preview`) to regenerate workflow and
pipeline files from committed configuration.

## Core Workflow

Examples in this section run from an ALM4Dataverse source checkout and call
`./cli/bin/alm4d.ps1`. In an application repository, run the root `./alm4d.ps1` launcher
instead: it reads the application's committed configuration, uses the shared CLI version
configured for the repository, and defaults to the application checkout as its local
target. You can omit `--local` when running it from that checkout.

Single changes apply after the plan is computed and confirmed. Pick **one** alternative below in a disposable application clone. Replace the path and development environment. For the multi-step example instead, skip this block.

```powershell
$repo = 'C:\src\contoso-app'

# Interactive: shows the plan and asks for confirmation before applying.
./cli/bin/alm4d.ps1 branch add develop --dev Dev-develop --local $repo

# Non-interactive: --yes is required; otherwise the command stops after planning.
./cli/bin/alm4d.ps1 branch add develop --dev Dev-develop --local $repo --yes
```

For several related changes, explicitly opt into a named **change set** with
`--change-set <name>`. Mutating commands with `--change-set` only stage their intent;
they do not change the target. The first command creates the name. Planning and
applying the combined plan can happen in one command or in separate review steps:

```powershell
./cli/bin/alm4d.ps1 branch add develop --dev Dev-develop --local $repo --change-set setup-test
./cli/bin/alm4d.ps1 solution add ContosoCore --local $repo --change-set setup-test
./cli/bin/alm4d.ps1 environment add TEST --branch develop --order 1 --local $repo --change-set setup-test

# Inspect the proposed changes before giving permission to write.
$plan = ./cli/bin/alm4d.ps1 change-set plan setup-test --output json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or $plan.data.status -ne 'ready') { throw 'Check plan blockers' }
./cli/bin/alm4d.ps1 plan show $plan.data.planId
```

After review, use `./cli/bin/alm4d.ps1 apply $plan.data.planId` and confirm the action.
For unattended execution, [check each result and apply the reviewed ID](agents.md).
Applying a change set **by name** can create a new plan. Don't use that shortcut when
approval is tied to the plan you inspected.

A change set cannot mix configuration intents with day-2 actions. A plan is refused
when local files, configuration, or the remote branch change after planning. It becomes
stale because a plan is tied to the CLI version, the target snapshot and a
**configuration digest** (a fingerprint of the `alm-config.psd1` contents), and it
expires after seven days. A successful apply closes the change set name; choose a new
name for another multi-step change. A successful plan is not executed twice; repeating
apply returns `already_applied`.

## Targets

Pass exactly one target selector on repository commands:

- `--local <path>` reads and writes a local checkout. File changes stay uncommitted
  unless `--publish commit` or `--publish pull-request` is passed when planning. The
  application launcher adds `--config-source <path>` so version and configuration
  checks use the committed default-branch configuration it validated; the working
  checkout remains the write target.
- `--github <owner>/<repo>` reads a temporary snapshot of the repository. Apply
  publishes by pull request by default; `--publish commit` pushes to the configured
  branch. Remote targets require a publication mode, so `--publish none` is rejected
  there and is meant for local checkouts.
- `--azdo <organization>/<project>/<repository>` behaves the same way for Azure
  DevOps.
- `--gitlab <group>/<project>` behaves the same way for GitLab, including nested groups.
  Use `ALM_GITLAB_URL` or `GITLAB_URL` for a self-hosted GitLab instance.
- `--context <name>` resolves a target saved with `alm4d context use`.

There is no implicit current-directory target. A local checkout resolves its
application repository from its Git `origin` remote. If platform operations need a
repository that cannot be resolved, add the remote, pass the remote target, or save a
context.

Save common targets once:

```powershell
./cli/bin/alm4d.ps1 context use dev --local 'C:\src\contoso-app'
./cli/bin/alm4d.ps1 branch list --context dev
```

## Version Compatibility And Version Pinning

The CLI maps the application's configured ALM4Dataverse version to a **compatibility
profile** using data shipped with the tool. It does not run setup code from the older
shared version. Profiles cover `v1.26.1`, `v1.27.0`, `v1.28.0`, every release from `v1.37.1`
to the release the CLI came from, and the moving branch names `main`, `stable`, `latest` and
`current`. If your application uses a release newer than your CLI, the CLI stops and asks you
to use the one from that release. In this guide, a
**moving branch** (also called a floating ref, as in `--keep-floating` and the
`floating_ref_choice_required` error code) is a branch that advances over time, as
opposed to a fixed release tag or commit.

```powershell
./cli/bin/alm4d.ps1 version status --local $repo
```

The status reports the version, template version, capabilities, upgrade options,
unavailable features, unsupported configured keys and whether the repository follows a
moving branch or uses a fixed version. Features unavailable in that version are blocked
in the wizard/CLI and checked again when planning. Direct commands return
`feature_unsupported` or `version_profile_unsupported`.

Older fixed versions can optionally upgrade and pin to a newer supported version. The menu and
`version status` list only releases whose workflows and pipelines this CLI can generate. Run
the CLI from the release you're moving to: it doesn't recognize releases newer than itself, and
your repository's `./alm4d.ps1` always runs the version you already use. Moving branches produce a warning on commands and require an explicit
choice during setup:

```powershell
$tag = 'vX.Y.Z' # a release listed by version status

# Keep following the shared branch for automatic updates
./cli/bin/alm4d.ps1 setup --keep-floating --local $repo

# Upgrade and pin an older version (also possible when following a branch)
./cli/bin/alm4d.ps1 setup --upgrade-to $tag --yes --local $repo

# Pin a fixed version before setup
./cli/bin/alm4d.ps1 setup --pin-to $tag --yes --local $repo

# Pin without starting setup. Commit and merge the change, then regenerate the files
./cli/bin/alm4d.ps1 version pin $tag --yes --local $repo
./cli/bin/alm4d.ps1 setup --apply-config --local $repo
```

Without `--upgrade-to` or `--pin-to`, interactive setup shows the keep, upgrade and pin
choices (the latest upgrade is highlighted). Non-interactive setup keeps a fixed version
unless `--upgrade-to` is passed. If that release uses an older template version than this CLI, setup can't
keep it: it stops with exit code `4`, and the menu offers only upgrades. Setup still requires an explicit
choice when following a branch or using an unrecognized version.

`version pin` accepts a supported release tag or a 40-character commit SHA and rejects
moving branch names. It doesn't check that the tag was released, so confirm that it exists in
your shared repository. It changes only `alm-config.psd1`; regenerate and publish generated workflow and pipeline files with
`setup --apply-config`. `--upgrade-to` accepts only a newer release; use `--pin-to` to choose an
older one deliberately. Both open guided setup with the new version selected, and Apply publishes
it together with the regenerated files; nothing changes before that. Setup starts from the version
on your default branch, so merge any local change to `alm-config.psd1` first. `setup` stops if the
release uses an older template version than this CLI. When `setup --pin-to` or `--upgrade-to` moves to a newer
template version than the running CLI checkout, guided setup fetches and runs the
destination version's setup sources instead of the older entrypoint. Following a moving branch keeps automatic updates active: when
the branch moves to a newer template version, outdated workflows and pipelines stop with
an upgrade message, and `APPLY-CONFIG` using the new shared tooling regenerates them.
Fixed versions receive upgrades only through an explicit version change.

## Commands

The full machine-readable catalog is available with `alm4d schema --json`. The main
groups are:

| Group | Commands |
| --- | --- |
| Session | `setup`, `version`, `help`, `schema`, `completion`, `target show`, `context`, `auth`, `doctor` |
| Repository | `repo show`, `repo create`, `repo initialize`, `provider show`, `provider project create`, `provider extension ensure`, `shared`, `publication`, `cloud`, `scaffold` |
| Configuration | `branch`, `environment`, `identity`, `value`, `value-source`, `solution`, `solution mapping`, `solution code-site`, `solution-check`, `d365-app`, `classic-pages`, `cmr`, `data`, `data parallel`, `asset`, `hook`, `sharepoint`, `fabric`, `playwright`, `infrastructure-module`, `setting`, `runner`, `tuning`, `workaround`, `runtime`, `dataverse-requirement`, `deployment`, `deployment-order`, `static-analysis`, `warning`, `config` |
| Lifecycle | `change-set`, `plan`, `apply`, `result` |
| Operations | `generate`, `export`, `build`, `compare`, `deploy` with `request`; `run`; `approval`; `dashboard` |

`Mutating` in the command tables means the command can change configuration, generated
workflow and pipeline files, platform resources or plan state, so it plans first and needs confirmation. The
local `scaffold` commands are the exception: they write a new starter directly, reject
`--change-set`, and do not need `--yes` or a version profile. `No` means the command does
not change the target repository or platform resources. Some
session and lifecycle commands marked `No` still change local CLI state: `context use`
and `context remove` save or remove a target, `change-set remove` discards staged work,
`plan import` writes an imported plan to local state, and `auth login`/`auth logout`
change GitHub, Azure DevOps or GitLab CLI sign-in sessions.

Configuration commands use resource-group verbs consistently: `list`, `show`, `add`,
`set`, `remove`, plus resource-specific verbs such as `solution move`, `solution code-site add`, `hook set` and
`environment set`. Component mappings are under the solution they belong to:

```powershell
./cli/bin/alm4d.ps1 solution mapping add ContosoCore --local $repo `
  --type FileToFile --source plugins/Contoso.Plugin/bin/Release/Contoso.Plugin.dll `
  --destination 'PluginAssemblies\Contoso.Plugin.dll' `
  --build-executable dotnet --build-arguments build --build-arguments plugins/Contoso.Plugin/Contoso.Plugin.csproj
```

Bicep and Terraform deployment modules use `infrastructure-module`:

```powershell
./cli/bin/alm4d.ps1 infrastructure-module add infra/main.bicep --local $repo `
  --type bicep --scope-type resourceGroup --subscription-id AZURE_SUBSCRIPTION_ID `
  --resource-group AZURE_RESOURCE_GROUP --parameters-json '{"location":{"env":"AZURE_LOCATION","optional":true}}'
```

Review the resolved deployment order after adding `dependsOn` references, and set the
declarative data job limit when entries can run independently:

```powershell
./cli/bin/alm4d.ps1 deployment-order show --local $repo
./cli/bin/alm4d.ps1 deployment-order plan --local $repo
./cli/bin/alm4d.ps1 data parallel set --max-parallel 4 --local $repo
```

Use `alm4d config show`, `config validate`, `config explain <path>` and
`config ownership` to inspect configuration without editing it. Unknown and preserved
keys stay visible and are preserved when another key changes.

## Shared Options And Behavior

These options and rules apply across command groups unless a group page says otherwise.

- **Targets.** Commands whose target is Required accept exactly one of `--local <path>`,
  `--github <owner>/<repository>`, `--azdo <organization>/<project>/<repository>`,
  `--gitlab <group>/<project>`, or `--context <name>`. See [Targets](#targets).
- **Output and prompts.** Use `--output human|json|ndjson`, `--json`, or `--ndjson`.
  JSON and NDJSON imply `--no-input`; add `--yes` when a mutation needs confirmation.
  Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate plans and results.
- **On/off options.** Options shown as `<on|off>` accept `on`/`off` or `true`/`false`.
  Options shown as switches take no value.
- **Plans and change sets.** Mutating commands plan first and apply after confirmation.
  Pass `--change-set <name>` to stage several configuration or action intents for review
  with `change-set plan`. Execute a reviewed ID with `apply <plan-id>`; `change-set apply`
  can compute a replacement plan if the target changed. Local `scaffold` commands write
  directly and reject `--change-set`; see [scaffold commands](scaffold.md).
- **Version compatibility.** Commands on targets check the configured ALM4Dataverse
  version profile and reject unsupported versions or features with
  `version_profile_unsupported` or `feature_unsupported`. Local `scaffold` commands do
  not require a version profile. See
  [version compatibility](#version-compatibility-and-version-pinning).
- **Help and discovery.** Run `alm4d help <command>` for concise usage,
  `alm4d schema --output json` for the complete catalog, or read
  [the agent guide](agents.md) for exit codes, envelopes and automation rules.

## Command Group Reference

Each top-level command group has a dedicated page with its commands, positional
arguments, options and shared behavior. The pages describe the same commands and
options returned by `alm4d schema --output json`.

- **Session and setup:** [setup](setup.md), [version](version.md), [help](help.md),
  [schema](schema.md), [completion](completion.md), [target](target.md),
  [context](context.md), [auth](auth.md), [doctor](doctor.md)
- **Repository:** [repo](repo.md), [platform commands](provider.md), [shared](shared.md),
  [publication](publication.md), [cloud](cloud.md), [scaffold](scaffold.md)
- **Configuration:** [branch](branch.md), [environment](environment.md),
  [identity](identity.md), [value](value.md), [value-source](value-source.md),
  [solution](solution.md),
  [solution-check](solution-check.md), [d365-app](d365-app.md),
  [classic-pages](classic-pages.md), [cmr](cmr.md), [data](data.md), [asset](asset.md),
  [hook](hook.md), [sharepoint](sharepoint.md), [fabric](fabric.md), [playwright](playwright.md),
  [infrastructure-module](infrastructure-module.md), [setting](setting.md),
  [runner](runner.md), [tuning](tuning.md), [workaround](workaround.md), [runtime](runtime.md),
  [dataverse-requirement](dataverse-requirement.md),
  [deployment](deployment.md), [deployment order](deployment-order.md), [assurance](assurance.md),
  [static-analysis](static-analysis.md), [warning](warning.md), [config](config.md)
- **Lifecycle:** [change-set](change-set.md), [plan](plan.md), [apply](apply.md),
  [result](result.md)
- **Operations:** [generate](generate.md), [export](export.md), [build](build.md),
  [compare](compare.md), [deploy](deploy.md), [run](run.md),
  [approval](approval.md), [dashboard](dashboard.md)

## Change Sets, Plans And Results

| Goal | Command |
| --- | --- |
| Inspect staged intents | `change-set list` and `change-set show <name>` |
| Compute a proposal | `change-set plan <name>` |
| Review the exact target and writes | `plan show <plan-id>` and `plan diff <plan-id>` |
| Export for another operator | `plan export <plan-id> --file plan.json` |
| Execute the reviewed proposal | `apply <plan-id>` |
| Investigate completion or partial work | `result show <result-id>` |
| Discard an unwanted change set | `change-set remove <name>` |

Replace names and IDs with the values returned by your CLI. For a worked example, see [the core workflow](#core-workflow).

`change-set plan` computes a plan, or reuses the latest one while the change set and
target snapshot are unchanged. `change-set apply` applies that valid plan and
computes a new one when needed; a successful apply closes the change set name.
`plan show`, `plan diff`, `plan export` and `plan import` inspect or move immutable
plans. `apply <plan-id>` checks that specific plan and refuses stale input.
Applying an imported local plan requires an explicit matching `--local <path>` or
`--context <name>` target so a bundle cannot redirect writes to another directory.

Plans expire after seven days and are tied to the CLI version, target snapshot and
configuration digest. The digest is a fingerprint of the `alm-config.psd1` contents, so
a plan becomes stale if the configuration, source snapshot, CLI version or branch state
changes after planning; review and create a new plan instead of applying a stale one.
`plan export` and `plan import` move a plan bundle between state directories or
machines. A bundle contains plan input and output but no tokens or secret values.

Use `--state-dir <path>` or `ALM_STATE_DIR` to isolate change sets, plans and results
for parallel jobs. By default they live under the current user's local application-data
or XDG state directory.

## Actions And Day-2 Operations

A single action plans and applies immediately after confirmation, or stages
inside a named change set when `--change-set` is supplied. Choose one example,
not the entire block. Replace branch, target and run ID with values from your
application. An EXPORT with changes already triggers BUILD.

```powershell
./cli/bin/alm4d.ps1 export request --branch develop --local $repo --yes
./cli/bin/alm4d.ps1 build request --branch develop --local $repo --yes
./cli/bin/alm4d.ps1 compare request --branch main --environment TEST --local $repo --yes
# Replace 4217 with the numeric run ID from the successful BUILD you reviewed.
./cli/bin/alm4d.ps1 deploy request --branch main --environment TEST --build 4217 --local $repo --yes

# Alternative: stage a deployment for review without dispatching it.
./cli/bin/alm4d.ps1 deploy request --branch main --environment TEST --build 4217 --change-set release-run --local $repo
./cli/bin/alm4d.ps1 change-set plan release-run
```

Use the BUILD **run ID**, not the display version or the DEPLOY run ID. Azure DevOps and
GitLab require a numeric ID. GitHub also accepts a release tag or exact BUILD name.
Omitting `--build` on GitHub selects the latest successful build, which can change between
stages. The examples above are independent requests; requesting a build doesn't wait for
it to finish. See [deployment commands](deploy.md).

Inspect runs and approvals with `run list`, `run show`, `run logs`, `run cancel`,
`approval list`, `approval show`, `approval approve` and `approval reject`. Cancelling
a run and submitting an approval are also planned actions. `deploy request` can
finish with a run waiting for approval; approve that run separately.

`dashboard` (or `dashboard open`) starts the existing project dashboard in a
separate PowerShell process; add `--console` for the terminal dashboard. `dashboard
snapshot` returns the current branches, environments and recent runs as structured
data for scripts and agents.

Check the action result as well as the command name:

- `generate request` produces a blocked plan. Use [setup or APPLY-CONFIG](../setup/apply-committed-config.md) to regenerate application files.
- `shared create` seeds a copy from upstream. `shared update` supports fast-forward only. Rebase, reset and `shared history backup` produce blocked plans. Use [shared repository setup](../usage/updating.md) for those decisions. APPLY-CONFIG doesn't update shared history.
- [IMPORT](../usage/importing-changes.md) is available through the platform workflow or pipeline. Don't assume every workflow has a corresponding request command. Use `schema --json` to check your version.

The `run watch` command reports the current run state once rather than streaming updates.

## Authentication And Secrets

The CLI reads existing platform sign-in sessions and environment credentials. Set
`GH_TOKEN` or `GITHUB_TOKEN` for GitHub, `AZURE_DEVOPS_EXT_PAT` or
`AZURE_DEVOPS_TOKEN` for Azure DevOps, and `GITLAB_TOKEN`, `GL_TOKEN` or `GITLAB_PAT`
for GitLab. Sign in with `gh auth login`, `az login` or `glab auth login`.
Microsoft Entra and Dataverse-operating commands use the Azure CLI session. Check
availability with:

```powershell
./cli/bin/alm4d.ps1 auth status
./cli/bin/alm4d.ps1 doctor --scope tools,auth
```

Never pass secret values as command-line arguments. `value set --secret` reads from
`--secret-file` or `--secret-stdin`. Plans and results record the secret name and
destination, not its value. Secret inputs are kept in the local secret store only
until the plan succeeds or the change set is removed.

## Exit Codes

| Code | Meaning |
| --- | --- |
| `0` | Command completed, including a read check with findings or `change-set plan` for a plan with blockers. |
| `1` | Unexpected failure. |
| `2` | Invalid command, option or value. |
| `3` | Authentication, authorization or missing prerequisite. |
| `4` | Nothing was applied: the change has blockers (`plan_blocked`), the plan is stale, or a resource conflicts or is missing. |
| `5` | Apply finished with failed, not-run or unconfirmed actions. |
| `6` | Input, sign-in or confirmation required in non-interactive mode. |

With `--output json`, standard output is one JSON envelope with `status`, `data`,
`warnings`, `errors` and `exitCode`. Progress and warnings never mix into JSON output.
`--output ndjson` emits action events followed by a final compressed result.

For agent-specific guidance, see [Using the CLI from agents](agents.md). For
contributor design and command-classification rules, see the maintainer document
[platform CLI plan](https://github.com/ALM4Dataverse/ALM4Dataverse/blob/main/.github/contributing/platform-cli-plan.md).
