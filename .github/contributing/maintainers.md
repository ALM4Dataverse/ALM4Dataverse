# Maintainer Guide

This page is for maintainers of the shared ALM4Dataverse implementation or a fork.
Application teams should start with [updating and customizing](../../docs/usage/updating.md).

> [!CAUTION]
> Cloud setup, dependency-PR creation, and release publication change real resources.
> Do not run them as offline tests.

## User Documentation Style

Keep user-facing READMEs, guides, setup/usage pages, FAQs, CLI/config references and landing-page
copy written for the person completing the task. Follow the
[user documentation style](../../AGENTS.md#user-documentation-style): lead with the recommended path,
state prerequisites clearly, use plain language, keep implementation and maintainer detail out of
user guides, avoid duplicated or contradictory instructions, and verify commands, links and anchors.
Put maintainer details in this folder (`.github/contributing/`) or the relevant reference, and do
not put maintainer steps or links on landing pages. Package metadata and generated release notes must
link to the documentation for the matching release tag.

`docs/start-here.md` is the in-repository task map. Add or update it when you add a
major feature or change the recommended path. The docs-site navigation is defined in the
separate documentation site repository, so update it in the same release cycle as new
pages. List new preview or experimental capabilities in
`docs/usage/preview-features.md` with their status and limits.

## Documentation release review

Start with one user decision: **what will the next run do, and what will the operator see if it fails?**
Trace the answer through the [source map](#source-map), starting at the release tag you're documenting.
While developing a change, keep unreleased behavior on the matching branch. Don't present an
open proposal as a preview or an optional capability as a default.

| If this changes | Update together | Evidence to check |
| --- | --- | --- |
| A setting, default or setup step | [Task map](../../docs/start-here.md), editor guide, [setting index](../../docs/config/alm-config.md#find-a-setting), reference and matching CLI group | Compare template, shared defaults, runtime fallback, actual saved value and unsupported older pin. |
| A generated workflow or pipeline | Both quickstarts, manual routes, operation page, pipeline reference, diagnostics and recovery | Inspect the generated files for both platforms. Check triggers, required outside permissions, missing inputs, disabled gates and cancellation. |
| An operation or warning | Setup, usage, CLI examples, warning catalog and individual fix page | Reproduce the symptom, fix it and identify the evidence that confirms it. Test a partial failure as well as success. |
| A preview, compatibility boundary or upgrade | Preview list, [version profiles](#version-profiles), upgrade notes when breaking, shared-copy and application instructions | Identify which changes affect the next run, require regeneration or need a newly built artifact. |
| A new page or renamed heading | Inbound links, setup help, CLI help, task map, docs-site navigation, compatibility map and redirects | Build the site. Follow links from the actual entry points and check the previous published version still works. |

### Keep concept and feature pages connected

Concept pages in `docs/concepts` own decisions, failure modes and trade-offs. Feature pages own the
supported procedure, options, permissions and proof. Don't put a long comparison in the README or
a second setup tutorial in a concept page. Link in both directions at the point where the reader
needs it, to the most specific operation. A link to a general reference isn't enough if a reader
needs a particular editor.

When behavior changes, review the concept page as well as the feature page. Separate what the
platform enforces, what ALM4Dataverse enforces and what the team must do. The former Enterprise
ALM for Power Platform guide was folded into these pages; the documentation site redirects its old
URLs using `projects/_retired/enterprise-alm-for-power-platform.json`. Update that file when a page
or heading it targets moves.

### Exercise the reader journeys

Use synthetic data and a disposable checkout for local examples. For live verification
follow [the live test boundaries](#live-verification-boundaries). Pick affected paths:

- First GitHub deployment in both promotion modes: does the reader know whether to wait
  or start a run? Can they distinguish a predecessor tag from a review?
- Protected branch: demonstrate EXPORT to an integration branch and review before merge.
- Azure DevOps retry: select the same run even after a newer build exists. Distinguish
  the display version, source commit, run ID and deployed pointer.
- Test failure: establish whether a check ran against the previous or incoming app.
  Can support retrieve the report after a failed verification?
- CLI plan: stage in a disposable clone, review the ID, change the target and confirm
  that applying that ID stops. Applying a change set by name may replan.

Use neutral examples that make sense for any application. The guide's running example
belongs in the guide; don't retell it here. Where two builds are needed, leave a gap
between their numbers, because production rarely runs the build immediately before the
candidate. Run [local checks](#local-checks) and inspect the rendered
tables, command examples and mobile navigation. Link and syntax checks alone can't
tell whether an instruction is safe to follow.

## Source Map

| Location | Responsibility |
| --- | --- |
| [Shared defaults](../../alm-config-defaults.psd1) | Default dependency/PAC versions, module declarations, import timeout, and checker settings. |
| [PowerShell runtime](../../pipelines/scripts) | Configuration/hook handling, dependencies, authentication, export, build, import, deployment, and read-only environment analysis. |
| [Environment analysis modules](../../pipelines/scripts/environment-analysis) | Per-area comparison helpers; matching Markdown sections live in `report/`. Keep solution components, configuration data, settings, runtime values, Power Pages, Code Apps, deployment hooks, the unassessed deployment inventory, infrastructure and SharePoint PnP logic out of the analyzer orchestration script. |
| [Azure DevOps templates](../../pipelines/templates) | Platform authentication, jobs, artifacts, validation, and deployment pointers. |
| [GitHub actions](../actions) | Composite action wrappers and their shared credential/build/promotion helpers. |
| [Application templates](../../copy-to-your-repo) | Configuration template, AI-agent context, and declarative configuration-data and hook examples copied into consuming repositories; workflow and pipeline files are generated by setup, not stored here. |
| [GitHub Actions setup](../../setup-github.ps1), [Azure DevOps setup](../../setup-azdo.ps1), [GitLab CI setup](../../setup-gitlab.ps1), [shared setup modules](../../setup) | Interactive provisioning and workflow, pipeline and GitLab job generation. |
| [Setup screenshot capture](../../tools/SetupScreenshotCapture) | Capture setup screens as documentation PNGs. |
| [Setup end-to-end harness](../../tools/SetupE2e) | Drive and record the real setup scripts against disposable organizations under the shared-resource lock; see [setup end-to-end harness](setup-e2e.md) and the [E2E testing skill](../skills/e2e-testing/SKILL.md). |
| [CLI module](../../cli) and [CLI docs](../../docs/cli/overview.md) | `alm4d` command module, launchers and headless plan/apply engine; see the [CLI guide](../../docs/cli/overview.md), [command group reference](../../docs/cli/overview.md#command-group-reference) and [platform CLI plan](https://github.com/ALM4Dataverse/ALM4Dataverse/blob/main/docs/development/platform-cli-plan.md). |
| [Dev Container](../../.devcontainer) | Maintainer container with PowerShell, Git, GitHub CLI and screenshot dependencies; also mounts the Git common directory when the checkout is a linked worktree. |
| [Release preparation](../../prepare-release.ps1) | Generate standalone setup assets from a source checkout. |
| [Documentation site repository](https://github.com/alm4dataverse/alm4dataverse.github.io) | Versioned MkDocs Material site tooling, compatibility data export, shared theme and GitHub Pages publication; see [documentation site](#documentation-site). |
| [Maintainer workflows](../workflows) and [scripts](../scripts) | Release publication, dependency updates, cleanup, and regression checks. |
| [Upstream release tracking](../../scripts/upstream-release) | Fork automation that opens pull requests merging upstream releases, for GitHub and Azure DevOps forks; see [upstream release tracking](#upstream-release-tracking). |

> [!IMPORTANT]
> When changing behavior, update its runtime implementation, generated workflow or
> pipeline, setup generator, and [reference](../../docs/config/pipelines.md) together. Preserve documentation entry paths where
> practical. Treat generated workflow expressions and YAML as executable configuration.
> Whenever deployment behavior is added or changed, also consider whether Environment
> Analysis compares its effects. Add coverage where possible; otherwise make the report
> explicitly identify the unsupported or unassessed surface and explain the limitation.
> Keep its `PREVIEW` label and incomplete-or-incorrect-results warning consistent in
> the generated report and feature documentation. When report output changes, refresh
> the example in [the deployment guide](../../docs/usage/deploying.md) from the current report
> generator verbatim and update the focused tests.

## Shared Runtime Artifact Contents

BUILD copies the shared working tree into the artifact's `alm` directory with
`Copy-AlmSharedRuntime`. It excludes `.git` and top-level maintainer-only entries:
`.agents`, `.devcontainer`, `.github`, `.gitleaks.toml`, `.gitignore`, `AGENTS.md`,
`ALM4Dataverse.PackageDeployer`,
`cli`, `CONTRIBUTING.md`, `README.md`, `SECURITY.md`, `copy-to-your-repo`, `docs`,
`icon.png`, `logo.png`, `logo.svg`, `prepare-release.ps1`, `scripts`, `setup`,
`setup-azdo.ps1`, `setup-github.ps1`, `setup-gitlab.ps1`, `tests` and `tools`. It also omits the nested
maintainer-only `pipelines/maintenance` folder so the upstream release tracking
pipeline is not shipped in deployment artifacts. Git checkouts also exclude files
ignored by Git; non-Git GitHub action archives already contain only tracked files.
`LICENSE`, `alm-config-defaults.psd1`, `pipelines` and other shared folders remain
packaged. Linked or reparse paths fail instead of being followed.

When adding a top-level file or folder, decide whether deployment, BUILD validation,
environment analysis or shared `[alm]` hooks need it in the artifact. If not, add it to
the exclusion list in `pipelines/scripts/common.ps1` and update the focused tests and
documentation. Keep shared `[alm]` hook scripts and their supporting files outside the
excluded maintainer-only paths.

## Configuration Format Changes

`alm-config.psd1` is part of the application-facing configuration, not only a runtime
input. Guided setup is its primary editor, so adding, renaming or removing a key spans the
runtime, setup, documentation and tests. Treat a key as complete only when all of the
following are true.

1. **Runtime behavior.** The reader under [pipelines/scripts](../../pipelines/scripts)
   validates the value, defines defaults and failure behavior, and is covered by a
   focused test.
2. **Template and defaults.** Add a shared default to
   [alm-config-defaults.psd1](../../alm-config-defaults.psd1) only when every application
   should inherit it; otherwise keep the documented example in
   [copy-to-your-repo/alm-config.psd1](../../copy-to-your-repo/alm-config.psd1). The
   template comment states accepted values and whether guided setup owns the key.
   Fork defaults merge under the application file, so never move application-specific
   values into the shared defaults.
3. **Setup editor.** Add or extend the editor in [setup/common](../../setup/common) using
   the existing definition, validation, menu and writer patterns. Build every collection
   and catalogue picker as a `Table` section with useful columns and row actions, every
   editable object as a two-column `Form` section with an action section, and diagnostics
   as tables; follow [guided setup UI and screenshots](#guided-setup-ui-and-screenshots)
   instead of creating a plain option list. The writer must change
   only the selected value and preserve unrelated keys, comments and formatting. Use
   `Read-TextWithDefault`, `Read-YesNo`, `Read-MultilineText`, `Select-FromMenu` and the
   data-value parser rather than ad-hoc input; never execute scriptblocks.
4. **Platform wiring.** Add the editor to both the GitHub and Azure DevOps flows, either
   as an Advanced submenu step or a dedicated step, and decide explicitly what
   `-ApplyConfig` does (usually read-only). Serialization must produce the same file from
   both platforms and preserve unknown branch properties.
5. **CLI exposure.** Expose the key through the corresponding `alm4d` commands,
   configuration validation, ownership reporting and automatic schema/help entries,
   and apply the applicable version capability gates. Add focused CLI tests so the
   setup and CLI contracts validate and serialize the key consistently. Features
   exposed in guided setup also require CLI coverage; do not ship a setup-only
   capability without deciding its CLI contract.
6. **Ownership classification.** Add the root or nested path to
   [configuration-ownership.ps1](../../setup/common/configuration-ownership.ps1). A key that
   is intentionally manual must be classified as preserved, not omitted, so Preview, the
   CLI and the Advanced **Configuration ownership** item report it. Unknown keys and
   unsupported hook stages stay visible rather than being silently dropped.
7. **Documentation.** Update the exhaustive reference in
   [docs/config/alm-config.md](../../docs/config/alm-config.md), the matching
   [CLI command group page](#cli-documentation) and the relevant
   [setup guide](../../docs/setup/automated-setup.md) or linked focused guide. Keep advanced detail
   out of the basic first-run path. Maintain capture scenes and screenshots for every
   guided setup step with the [screenshot capture tool](#source-map), but include them
   in guides only when useful. Text-only output must be captured verbatim. See the
   [documentation guidelines](../../AGENTS.md#documentation).
8. **Tests and checks.** Cover the runtime parse/round-trip, setup validation and
   serialization, CLI commands and validation, ownership classification, the preview
   summary and both platform flows. Run `./scripts/Test-PowerShell.ps1`,
   `./.github/scripts/test-documentation.ps1` and `git diff --check`.
9. **Compatibility.** Prefer an optional key with a safe default. Renames and removals
   need a migration path and an entry in
   [upgrade notes](../../docs/usage/upgrade-notes.md) only when they force action; otherwise use
   release notes. Keep the old reader working long enough for generated workflow and
   pipeline files to be regenerated with the shared template version.

Mappings are the documented exception: setup maps individual components, code apps and
build commands, but it does not offer a raw mapping-table editor. Keep them classified as
preserved/manual and documented as such.

## CLI Documentation

The [CLI guide](../../docs/cli/overview.md) and [agent guide](../../docs/cli/agents.md) are the entry points
for `alm4d`. Every top-level command group reported by `alm4d schema --output json`
also has one reference page at `docs/cli/<group>.md` (for example `branch.md`,
`solution.md` and `change-set.md`). Follow the same structure on every group page:

1. A `# <Group> commands` heading, a short purpose paragraph and any non-obvious
   caveats.
2. `## Commands` - a table covering every command in the group with its kind, target
   and platform authentication requirements, whether it mutates, and a one-line
   purpose.
3. `## Arguments And Options` - a table listing positional argument limits and every
   command option with its value type. Escape table pipe characters.
4. `## Shared Options And Behavior` - the standard target selectors, output and
   prompt behavior, plans and change sets, version compatibility and help discovery
   links.
5. `## Related Pages` - links back to the CLI overview and agent guide.

When a command, positional argument, option, kind, target/auth requirement, option
type or user-visible behavior changes, update its group page in the same change. When
a new top-level command group is registered, add a page, link it from the
[command group reference](../../docs/cli/overview.md#command-group-reference), and update this
pattern if the shared structure changes. Run
`./.github/scripts/test-documentation.ps1`: it compares the pages with
`alm4d schema --output json`, checks the required headings, requires every command and
option to be documented and rejects stale group pages.

## Configuration Warnings

Advisory configuration warnings are defined once in
[pipelines/scripts/configuration-diagnostics.ps1](../../pipelines/scripts/configuration-diagnostics.ps1).
Guided setup and BUILD both call that catalogue with different fact snapshots: BUILD
supplies configuration and checked-in solution files, while setup can add live Dataverse,
Entra and platform facts. The catalogue is pure data and rules: it must not write logs,
show prompts, connect to services or depend on setup UI modules. Standalone setup
installers embed the same source through
[setup-sources.psd1](../../setup/setup-sources.psd1).

Every warning rule has:

1. A stable `ALM-NNN` ID. Do not reuse or renumber an existing ID.
2. A dedicated page for that warning ID under
   [docs/config/warnings](../../docs/config/warnings), linked from the
   [configuration warnings index](../../docs/config/configuration-warnings.md) and from the
   finding's `DocumentationUrl`. BUILD includes that link in its log warning. Each page
   must be self-contained and use a heading of the form `# ALM-NNN: Title`. New and
   revised pages use the standard sections `## Why it appears`, `## How to fix it`, and
   `## Related pages`. When a rule needs live platform facts, explain why BUILD cannot
   assess it offline.
3. A repository-only evaluator whenever configuration, repository files or checked-in
   solution manifests can determine the condition. Use a file parser as the offline
   alternative to live discovery instead of leaving the warning setup-only. For example,
   component mapping uses solution manifests as the BUILD fact source and merges live
   discovery in setup.
4. An explicit live-only classification and documented reason when repository facts
   cannot decide it. Do not guess from missing live data; the rule returns
   `NotAssessed` when a required fact source is absent.
5. Focused tests for the rule and a setup regression test when setup uses the same rule.
   The BUILD warning must stay advisory by default and must not duplicate a failure
   already reported by configuration validation. Escalation to an error is controlled by
   the repository's `warningErrors` list, not by the rule itself.

Update the warning index, the dedicated warning page, the CLI commands under the
`warning` group, and maintainer guidance in the same change as a new rule. When a new
setup warning is added, first check whether it can be evaluated offline or from files
and add that path to the shared catalogue; setup-only warning logic is not an acceptable
default. When a setup warning genuinely needs live facts, still add it to the catalogue
with the required live fact and its `LiveOnly` reason, and explain on its page why
offline evaluation cannot satisfy the condition. Do not omit a setup warning from the
catalogue just because BUILD cannot assess it. Validation errors shown in setup's amber
step summaries are not advisory warnings; keep them in the runtime validation path.

## Guided Setup UI and Screenshots

Every new or changed setup screen must use the shared rich menu vocabulary. Do not
introduce a plain string-option list for a collection, catalogue picker or editable
object, and do not leave a screen with only a label and no integrated actions. Decide the
layout before writing the editor:

- Use `Select-FromMenu -MenuSections` whenever a screen shows a collection, chooses from
  known records or catalogues, or edits one object. Sections must cover every item exactly
  once and action sections must set `IsAction = $true`.
- Use a `Table` section for every collection and for every picker that chooses from known
  records or catalogues, including long choice lists such as warning IDs. Give each row
  useful columns rather than a single label (for example ID plus summary, or ID, scope and
  justification), and attach actions to the row. Supported row actions are `Remove`,
  `MoveUp`, `MoveDown` and the warning-review-only `Suppress`; use them where suitable, and
  confirm destructive row actions with `Read-YesNo -DefaultNo`. Selecting the row itself
  opens its editor, actions or picker. The
  solution order screen in
  [solution-configuration.ps1](../../setup/common/solution-configuration.ps1) and the warning
  suppression editor in
  [warning-suppressions.ps1](../../setup/common/warning-suppressions.ps1) are the references.
- Use a two-column `Form` section with `Setting` and `Value` columns for one editable
  object, with one row per field. Every form row must be genuinely editable; support
  editing every field rather than rendering a read-only field with an edit affordance.
  The web host renders an edit action for each row. Keep review, save, remove and done
  actions in a separate action section below the form, as the advanced settings, managed
  identity and warning suppression editors do.
- Keep every label, row order and action index stable between the console and browser.
  The web host renders the same `Items` and `MenuSections`; each table or form row still
  needs a stable menu item label for search and keyboard navigation, and each menu item
  index must line up with its entry in the actions list even when sections interleave
  tables, forms and actions.
- Render diagnostics as a table, using `Add-SetupWebContentBlock` for the browser and
  the Spectre table helpers for the console, as in
  `Show-SetupManagedIdentityDiagnostics`.
- Cover the layout in Pester: assert table columns, row cells, row actions, form rows and
  editability, and action indices, not only that a label appears. Include add, edit,
  row-action removal and field-edit paths for new collections and editors.

Every new or changed setup screen also needs generated screenshots:

- Add a scene under
  [Capture-SetupScreenshots.ps1](../../tools/SetupScreenshotCapture/Capture-SetupScreenshots.ps1)
  and seed sample state so every table, form and picker image shows configured rows and
  values, not an empty menu.
- Use `WebActions` and `WebWaitText` for the browser path and `Interactions` for the
  console path. Capture each distinct screen and state: the main table, the selected-row
  form or editor, each field edit prompt, the add/edit picker and the destructive
  confirmation or removal action. Keep WebActions clicking the same seeded row or action
  that Interactions navigates to.
- Regenerate affected browser and console scenes with
  `pwsh -NoLogo -NoProfile -File ./tools/SetupScreenshotCapture/Capture-SetupScreenshots.ps1 -Scene <name>`
  and add `-Console` for the console image. Reference images selectively in guides, but
  keep the generated set complete.
- A scene body that reads the current scene name must use the switch variable (`$scene`)
  rather than an unrelated parameter name, and platform variants (`github-*`, `azdo-*`)
  must stay in sync with their source scene.

## Icon Set

The setup website uses [Lucide](https://lucide.dev) icons, pinned to `lucide-static`
v1.91.0. Lucide is released under the ISC license; keep the attribution comment above
the embedded symbols.

The icons are embedded as SVG `<symbol>` elements in
`setup/common/web-setup-assets.ps1`. Do not load Lucide from a CDN at runtime: setup
must work offline, inside the loopback browser, and under its content security policy.
Each symbol keeps Lucide's 24×24 view box and stroke contract
(`fill="none"`, `stroke="currentColor"`, `stroke-width="2"`, round caps and joins).

Setup JavaScript refers to the symbols through semantic IDs such as `icon('branch')`.
Keep those IDs stable. The semantic IDs and their Lucide source names are:

| Setup ID | Lucide icon |
| --- | --- |
| `check` | `check` |
| `dismiss` | `x` |
| `info` | `info` |
| `sun` / `moon` | `sun` / `moon` |
| `repo` | `folder-git-2` |
| `search` | `search` |
| `activity` | `activity` |
| `warning` | `triangle-alert` |
| `clock` | `clock` |
| `branch` | `git-branch` |
| `pull-request` | `git-pull-request` |
| `commit` | `git-commit-horizontal` |
| `tag` | `tag` |
| `environment` | `server` |
| `settings` | `settings` |
| `solution` | `package` |
| `data` | `database` |
| `runtimevalues` | `sliders-horizontal` |
| `asset` | `paperclip` |
| `hook` | `zap` |
| `plus` | `plus` |
| `blocked` | `circle-slash-2` |
| `folder` / `file` | `folder` / `file` |
| `identity` | `user-round` |
| `key` | `key-round` |
| `shield` | `shield-check` |
| `project` | `folder-kanban` |
| `mapping` | `map` |
| `export` / `import` | `upload` / `download` |
| `codeapp` | `app-window` |
| `codesite` | `globe` |
| `chevron` | `chevron-right` |
| `refresh` | `refresh-cw` |
| `arrow-left` / `arrow-up` | `arrow-left` / `arrow-up` |
| `dashboard` | `layout-dashboard` |

To update the icon set:

1. Pin a new `lucide-static` version and take the matching file from the package's
   `icons/<name>.svg` folder.
2. Replace the inner SVG markup for the semantic ID in `web-setup-assets.ps1`, keeping
   the 24×24 view box and Lucide stroke attributes.
3. Update the version in the HTML comment, this section, and the screenshot set.
4. Run `./scripts/Test-PowerShell.ps1`. The web asset test verifies that every required
   semantic ID is present and that embedded symbols use the Lucide stroke contract.

## Shared Template Version

Application pipelines and workflows embed the shared template version their generator
produced. The shared templates and composite actions validate it and stop
stale generated workflow and pipeline files with a regeneration instruction. Whenever a
change to the Azure DevOps templates ([pipelines/templates](../../pipelines/templates)),
the composite actions ([.github/actions](../actions)), or the workflow and
pipeline generators requires application workflows and pipelines to be regenerated, move
the version forward in all three places in the same change:

Also freeze the last release in the [version profile catalog](#version-profiles).

1. [setup/common/shared-template-version.ps1](../../setup/common/shared-template-version.ps1) — the value `Get-AlmSharedTemplateVersion` embeds in generated workflows and pipelines.
2. [pipelines/templates/steps/validate-shared-template-version.yml](../../pipelines/templates/steps/validate-shared-template-version.yml) — the expected literal the Azure DevOps guard checks.
3. [.github/actions/common/validate-caller-version.ps1](../actions/common/validate-caller-version.ps1) — the expected literal the composite-action guard checks.

The test suites enforce that the three literals agree and that every template and
action entry point carries the guard. Cosmetic comment or help-only changes that do
not require workflows and pipelines to be regenerated do not need a version bump.

## Version Profiles

Setup and the CLI decide what a configured version supports from the
[version profile catalog](../../setup/common/version-profiles.ps1), without running code from
that version. They refuse to edit an application whose release isn't in the catalog. The
documentation site also takes its "available from" ranges from it.

Each profile covers a range of releases with the same capabilities and shared template
version. The `current` profile covers the moving branches and every release from its
`FirstVersion` to `Get-AlmLatestReleaseVersion`.

**When a change adds or removes a capability, or moves the shared template version**, and the
`current` profile already covers a published release, make these edits in the same change:

1. Add a fixed profile that keeps the released capabilities and template version. Its range
   starts at the old `current` `FirstVersion` and ends at the last published release.
2. Set the `current` `FirstVersion` to the version that will introduce the change.
3. Change the `current` capabilities or template version.

Until the release step, setup doesn't offer the unreleased version as a pin.

**Before every release**, set `Get-AlmLatestReleaseVersion` to the version you're about to tag
and merge that change first.

[SetupVersionProfiles.Tests.ps1](../../tests/SetupVersionProfiles.Tests.ps1) reads the catalog
from every release tag and compares it with this one. A pull request fails if it changes what a
published release supports. A release tag fails validation, and isn't published, if it is newer
than `Get-AlmLatestReleaseVersion`. A tag build ignores tags newer than its own, so you can run an
older release again or publish a hotfix for it. The tests need a checkout with all tags.

Test the version choice rules against the small fixed catalog in that file, not the real one.

> [!NOTE]
> **Why this exists.** The catalog arrived in `v1.38.0` with `v1.37.1` as its newest release.
> Each later feature was added to the `current` profile only, no release step mentioned the
> catalog, and the tests asserted that `v1.37.1` was the latest. The 30 releases from `v1.38.0`
> to `v1.57.1` therefore reported themselves as unsupported when an application was pinned to
> them, and setup offered a downgrade to `v1.37.1` as the upgrade. Don't write a test that
> asserts a particular release is the latest; compare with the release tags instead.

## Local Checks

For comment/help changes, follow the
[commenting standard](powershell.md#commenting-standard) and
[repository instructions](../../AGENTS.md). Review generated
installers and workflow and pipeline templates as well as the source: prose inside embedded code
can alter emitted content even when the outer script still parses.

Use PowerShell 7.2 or newer from the repository root. YAML-related checks require `powershell-yaml`;
the documentation checker also uses `ConvertFrom-Markdown`/Markdig supplied with PowerShell.
Install the pinned validation tools from the trusted PowerShell Gallery:

```powershell
$policy = Import-PowerShellDataFile ./scripts/powershell-validation.psd1
foreach ($tool in $policy.Tools.GetEnumerator()) {
    Install-Module -Name $tool.Key -RequiredVersion $tool.Value -Repository PSGallery -Scope CurrentUser -Force
}
```

Run these checks without Dataverse or platform credentials:

```powershell
& ./scripts/Test-PowerShell.ps1
```

| Check | What it verifies | Boundary |
| --- | --- | --- |
| Workflow and pipeline validation | `actionlint` checks checked-in and setup-generated GitHub workflows; the pinned [Microsoft Azure Pipelines schema](https://github.com/microsoft/azure-pipelines-vscode/blob/9e40e814abd20917f273dd587497086f0476a563/service-schema.json) checks checked-in and setup-generated Azure pipeline YAML through Microsoft's language service. | The generic Azure schema does not include organization-specific extensions or expand templates against a live Azure DevOps organization. Known ALM4Dataverse extension tasks and inputs are allowlisted. |
| Dependency workflow | Data-file parsing, version JSON, update pattern, and branch naming. | Uses fixtures; does not query Gallery or create a PR. |
| Deployment options | Actual deployment scripts with missing, null, empty, false, and true keys under strict mode; generated/copied workflow promotion guards. | Dataverse calls are mocked; generator tests create temporary workflow and pipeline files. |
| Environment mapping | Direct/prefixed variables, selected-secret precedence, and preservation of existing runtime values. | Synthetic process values only; no Azure login. |
| Parallel export | Concurrency limits, failures, logs, hooks, version stability and resource cleanup. | Real thread jobs with a fake Dataverse module and temporary Git repositories; no live service calls. |
| Documentation | Local files/heading links, PowerShell/YAML/JSON fenced syntax, and presence of config/action/template names in references. | Not an external-link crawler, live example execution, or semantic proof of all documented behavior. |
| Secret scan | Pinned gitleaks scans tracked files with the [allowlist](../../.gitleaks.toml) for documented placeholder values. | Detects secret patterns in the working tree; repository secret scanning and push protection are complementary server-side controls. |

For a focused documentation check:

```powershell
& ./.github/scripts/test-documentation.ps1 -Paths README.md,docs/config/alm-config.md -SkipCoverage
```

Omit `-SkipCoverage` for the full reference-name check. Review editor Markdown/PowerShell
diagnostics and `git diff --check` as well. The Repository Validation workflow runs the
same shared validator on Windows and Linux. See [PowerShell development](powershell.md)
for suite organization, coverage gates and saved reports.

> [!TIP]
> Use `ContainsKey` before reading optional hashtable properties under strict mode.
> `PSObject.Properties.Name` does not enumerate hashtable entries. Include missing/null-key
> cases when testing optional configuration.

## Dev Container

The optional [Dev Container](../../.devcontainer/devcontainer.json) provides PowerShell, Git
and the screenshot dependencies. Its base image is pinned by digest, and its feature
artifacts are digest-locked in the lock file; Dependabot updates both through the
`devcontainers` ecosystem. The PowerShell feature's `version` option selects the
supported PowerShell runtime channel (`stable`), not the feature artifact version. The
`fonts-noto-mono` package comes from the Ubuntu archive at container creation and is
intentionally not version-pinned. The container is not a security boundary, so it
disables SELinux confinement to keep the bind-mounted workspace readable on enforcing
hosts such as Fedora. Rebuild an existing container after changing these options or its
forwarded ports; an attached container keeps the mounts, security options and port
forwarding it was created with.

The container has no browser or display. The browser setup detects the development
container, uses the port that `devcontainer.json` forwards, and prints where to open it
instead of launching a browser:

```text
ALM4Dataverse setup is ready in the development container on port 8000.
  1. In the VS Code Ports panel, check that port 8000 is forwarded.
  2. Open the forwarded address in your browser, usually http://localhost:8000.
Stop setup and run it with -Console to use the console menu instead.
Keep this window open while you complete setup. Press Ctrl+C to stop.
```

The repository `devcontainer.json` forwards port 8000 and labels it **ALM4Dataverse
setup**. Setup keeps that port instead of choosing another one, so the printed address is
predictable; if another process owns the port, setup falls back to the console.

Setup signs in with a device code either way: it prints a verification URL and code,
which you open in a browser on the host. The MSAL token cache stays inside the container,
so a rebuilt container asks for sign-in again. Pass `-Console` to use the console menu
instead of the forwarded browser.

The container also supports opening a linked Git worktree. Before the container starts,
`initializeCommand` links the checkout's Git common directory at
`.devcontainer/git-common`. The bind mount follows that link on both sides, so the common
directory lands at the same absolute path inside the container that the worktree's `.git`
file records. The link is ignored by Git, and the worktree's `.git` file is not changed, so
the same checkout keeps working on the host and as a normal repository. A workspace that
is not a Git checkout gets an empty temporary directory instead.

The automatic link is POSIX-only. On native Windows the command creates a placeholder
directory so the container still starts. To use Git from a worktree inside the container
on Windows, use WSL, or enable
`dev.containers.experimentalMountGitWorktreeCommonDir` and create the worktree with
`git worktree add --relative-paths`.

## Documentation Site

The published documentation site at [alm4dataverse.github.io](https://alm4dataverse.github.io/)
is built by the separate public repository
[alm4dataverse/alm4dataverse.github.io](https://github.com/alm4dataverse/alm4dataverse.github.io).
This repository keeps the canonical ALM4Dataverse Markdown under [docs](../../docs) and the
[version profile catalog](../../setup/common/version-profiles.ps1); the site repository owns
the shared MkDocs Material theme, navigation, build tooling and Pages workflow.

The site publishes the ALM4Dataverse documentation at `/stable/`, the
[Rnwood.Dataverse.Data.PowerShell](https://github.com/alm4dataverse/Rnwood.Dataverse.Data.PowerShell)
module documentation at `/powershell/`,
[Migration4Dataverse](https://github.com/alm4dataverse/Migration4Dataverse) at
`/migration4dataverse/`, and the
[ALM4Dataverse Azure DevOps Extensions](https://github.com/alm4dataverse/ALM4Dataverse-AzDOExtensions)
at `/azdo-extensions/`, the
[ALM4Dataverse ToolBox plugins](https://github.com/alm4dataverse/ALM4Dataverse-ToolboxPlugins)
at `/alm4dataverse-toolbox/`, and the
[PowerShell ToolBox plugins](https://github.com/alm4dataverse/Rnwood.Dataverse.Data.PowerShell-ToolboxPlugins)
at `/powershell-toolbox/`. Each project has its own documentation version selector where
it has release tags. ALM4Dataverse also shows version support ranges and feature-page
banners derived from `setup/common/version-profiles.ps1`.

**Versions and links.** For each project, `main` is published as `/latest/`, the latest
stable release tag is published as `/stable/`, and recent release tags are kept as
immutable `/vX.Y.Z/` paths. The site root introduces ALM4Dataverse,
links to its concept pages and lists the other projects.
Unversioned documentation URLs redirect to their project's `/stable/`
equivalent. Links inside a versioned docs tree stay in that version, and source links
point at the matching release tag. The site workflow polls this repository on a schedule
for new release tags; no dispatch step is needed here.

Keep the site tooling, theme and compatibility page map in the site repository. When
adding feature documentation that needs a version banner, update its page map there as
well as the documentation in this repository.

`Get-Alm4DataverseDocUrl` in
[setup-input-and-guidance.ps1](../../setup/common/setup-input-and-guidance.ps1) points setup
F1 help, guidance and completion links for the public ALM4Dataverse repository at the
documentation site matching the running ref: release tags use `/vX.Y.Z/`, `stable` uses
`/stable/`, and `main` or development refs use `/latest/`. Fork repositories keep
repository tree links to the selected fork and ref. The
[scaffolded application AGENTS.md](../../copy-to-your-repo/AGENTS.md) also links to the
versioned site and explains how to switch versions. The root [README](../../README.md)
links its documentation entries to the floating `/stable/` version; the site's shared
theme prompts visitors who arrive from another site to choose a documentation version,
with the latest stable release selected by default.

## Security Automation

The Repository Validation workflow runs a pinned gitleaks secret scan job on pull
requests, pushes and version tags. The [gitleaks configuration](../../.gitleaks.toml) extends
the upstream default rules and allowlists only documented placeholder credential values
(matched against the detected secret value, not identifier names) and one known
non-secret CLI test assignment anchored to the exact test line. It intentionally has no
path-wide exception for tests or docs, so a secret added there still fails CI. Update the
allowlist only with a narrow placeholder pattern or a reviewed false-positive line.

To verify detection locally, run the same pinned gitleaks version with the repository
configuration:

```powershell
gitleaks dir . --config .gitleaks.toml --no-banner --redact --verbose
```

To verify the CI gate from a throwaway branch, add a file containing a clearly fake but
token-shaped value, such as a synthetic GitHub personal access token made of non-sensitive
characters, and push the branch or open a pull request. The **Secret Scan** job and
**Validation Required** check must fail. Remove the file and branch afterward; never use a
real credential for the check.

[CODEOWNERS](../CODEOWNERS) requires maintainer review for privileged automation:
`.github/workflows/`, `.github/actions/`, `.github/scripts/`, setup entrypoints and
`setup/`, `pipelines/scripts/`, validation tooling under `scripts/`, release preparation
and the security configuration files.
For a fork, update the owner handle to a team or user that exists in that repository.
GitHub only requests CODEOWNER review when the repository's branch protection or ruleset
enables it.

## Dependency Updates

The [Update Script Dependencies workflow](../workflows/update-dependencies.yml)
runs daily at **02:00 UTC** and supports manual dispatch. It needs `contents: write`,
`pull-requests: write`, permission to create PRs, PowerShell Gallery access, Git, and `gh`.

1. [check-outdated-dependencies.ps1](../scripts/check-outdated-dependencies.ps1) reads `scriptDependencies`, compares Gallery versions, writes `outdated-deps.json`, and sets the `has_updates` step output.
2. [update-dependency-prs.ps1](../scripts/update-dependency-prs.ps1) creates or updates a dependency PR, changing the shared default module version.
3. Maintainers review upstream changes, run local checks, and test representative export/build/deploy operations before merging.

New branches use `deps/update-<lowercase-module-name>-to-<version>`. An existing matching
open dependency PR is reused, including its existing branch name.

> [!CAUTION]
> The updater rebases, commits, pushes with `--force-with-lease`, and edits PRs. Use its
> workflow/disposable checkout, not a working copy containing unrelated work. Its base is
> the current branch, with `main` fallback for `deps/*` and `copilot/*`; dispatch it on
> the intended base branch.

The checker warns if a Gallery query fails, so inspect warnings before treating a run
with no updates as a complete result. It does **not** update `pacCliVersion`, action
versions, or runner images. Review those separately and verify installer/cache/lock
behavior when changing them; action pins follow [GitHub Actions pinning](#github-actions-pinning).
Existing build artifacts retain their old locked versions.

### Dependency Coverage

Dependabot covers ecosystems with tracked manifests: `github-actions` and `devcontainers`.
The Update Script Dependencies workflow covers PowerShell modules in `scriptDependencies`.
Every remaining dependency surface is listed here as an intentional manual review so a new
pin is not added without an update path and owner.

| Surface | Where pinned | Update path | Exclusion or review note |
| --- | --- | --- | --- |
| GitHub Actions | Workflow and composite action `uses:` references | Dependabot `github-actions` | Follow [GitHub Actions pinning](#github-actions-pinning) and confirm the commit and version comment when merging a Dependabot PR. |
| Dev Container | `.devcontainer/devcontainer.json` and `devcontainer-lock.json` | Dependabot `devcontainers` | Base image is digest-pinned; feature artifacts are digest-locked. The PowerShell feature `version` remains a supported runtime selector and is pinned to 7.6 because PowerShell 7.7/.NET 11 currently fails to construct the Dataverse organization client. |
| Validation PowerShell modules | `scripts/powershell-validation.psd1` | Manual | Pester, PSScriptAnalyzer and powershell-yaml are exact-pinned in the policy file and installed by Repository Validation. They are Gallery modules without a repository manifest. |
| Validation and Copilot workflow toolchains | `.github/workflows/validation.yml` and `.github/workflows/copilot-setup-steps.yml` | Manual | Pinned gitleaks 8.30.1 (checksum-verified), actionlint v1.7.12, Azure Pipelines language service 0.9.3 and schema commit, plus Go 1.27.x, Node 26.x and .NET 10.x runtime lines. Update deliberately and verify workflow validation behavior. |
| PowerShell modules | `scriptDependencies` in `alm-config-defaults.psd1` | Update Script Dependencies workflow | The custom updater checks PowerShell Gallery and opens dependency PRs. |
| PAC CLI | `pacCliVersion` in `alm-config-defaults.psd1` | Manual | Intentionally excluded from the PowerShell updater because it is a NuGet-delivered tool, not a Gallery module. Update it deliberately and test installer/cache/lock behavior. |
| Runtime infrastructure and package pins | `azureCliVersion`, `bicepCliVersion`, `terraformCliVersion`, `nodeVersion`, `fabricCliVersion`, `cmrCliVersion`, `cmrNodeVersion` and `nugetDependencies` in `alm-config-defaults.psd1` | Manual | Pinned versions are checked during tool installation and recorded in `scriptDependencies.lock.json`. The `pip` installer is used only for the configured Azure CLI wheel; there is no separate requirements manifest. |
| Console framework | `$spectreVersion` in `setup/common/console-runtime-and-rendering.ps1` | Manual | PowerShell Core loads Spectre.Console 0.57.2 and its Spectre.Console.Ansi dependency into the temporary package cache; Windows PowerShell keeps Spectre.Console 0.49.1 and its .NET Framework support assemblies because 0.50+ requires .NET 8 references. Update deliberately and verify console rendering and screenshot capture. |
| Screenshot-capture NuGet packages | `Get-CapturePackageSpecification` in `tools/SetupScreenshotCapture/Capture-SetupScreenshots.ps1` | Manual | Versions are embedded in the capture tool and downloaded at runtime rather than declared in a `.csproj` manifest. Review Avalonia/SkiaSharp/Terminal upgrades and regenerate affected captures and tests. |
| Screenshot-capture Playwright npm tooling | `$script:CaptureWebPlaywrightVersion` in `Capture-SetupScreenshots.ps1` | Manual | Installed into a runtime cache, not a repository `package.json` manifest. Review browser compatibility and regenerate browser captures. |
| Bootstrap downloads | `setup/common/bootstrap-dependencies.ps1` | Manual | Portable Git and GitHub CLI are pinned by version, direct release URL and per-architecture SHA-256 digest. Update the version, URL and digest together with the focused bootstrap tests. |
| Repository container images | Runner settings in application `alm-config.psd1` | Not a repository dependency | No repository `Dockerfile` exists. User-configured job container images belong to each application's runner configuration. |

## GitHub Actions Pinning

Every external `uses:` reference in the [maintainer workflows](../workflows) and
[composite actions](../actions) is pinned to a full 40-character commit SHA with
a trailing `# vX.Y.Z` comment. The generated COMPARE and TEST workflows pin their
artifact uploads and checkouts the same way. The comment names the reviewed release; the
SHA is the immutable supply-chain boundary. Local action references and the
shared-repository refs generated for application workflows and pipelines stay symbolic
on purpose.

Maintainer workflows use GitHub-hosted runners and pin `actions/checkout` to v7.0.1.
Composite actions pin `actions/checkout` to v4.4.0, the latest v4 release, and their
other `uses:` references to current releases, including Node 24 actions such as
`actions/cache` v6, `actions/upload-artifact` v7, `actions/download-artifact` v8,
`actions/github-script` v9 and `azure/login` v3. These Node 24 actions require GitHub
Actions Runner 2.327.1 or later. Application workflows using self-hosted runners must
run that runner version or later; validate the minimum runner version before relying on
them.

Update a pin deliberately:

1. Read the action's release notes and licence at the target tag, confirm the tag's
   commit with `git ls-remote` (use the peeled `^{}` commit for an annotated tag), and
   confirm its inputs and runner requirements still match every workflow or action that
   uses it.
2. Update every occurrence to the target commit SHA and `# vX.Y.Z` comment together.
3. Run `./scripts/Test-PowerShell.ps1` and the checks in [local checks](#local-checks).
4. If the pin changes a generated workflow, update
   [workflow-template-updates.ps1](../../setup/github/workflow-template-updates.ps1) and the
   focused setup tests too.

Pinning the action references inside composite actions or the generated COMPARE upload
does not change any action input or workflow and pipeline contract, and existing
workflows and pipelines load the updated composite action through their shared reference.
It therefore does not require a [shared template version](#shared-template-version) bump;
new or regenerated workflows and pipelines pick up the pinned upload.

Dependency Review reports a GitHub Action licence it cannot resolve, such as
`actions/checkout` or `actions/create-github-app-token`, as an unknown licence warning
rather than a failure. Both action repositories publish MIT licences, so treat an unknown
result as metadata detection, not a licence incompatibility: verify the action's licence
at the reviewed tag before pinning it. This repository has no Dependency Review workflow
or licence allow/deny configuration; a repository that enables Dependency Review owns
that policy. Keep its policy aligned with the MIT licences of the pinned actions. If it
uses `allow-dependencies-licenses` to suppress an unresolved warning, tie each exception
to the reviewed action and remove it once GitHub resolves the licence metadata.

## Upstream Release Tracking

Users enable this from [track upstream releases](../../docs/usage/shared-repository.md#track-upstream-releases),
which also describes its settings and behavior. This section covers how it is built.

| File | Role |
| --- | --- |
| [update-upstream-release-pr.ps1](../../scripts/upstream-release/update-upstream-release-pr.ps1) | Entry script for the [workflow](../workflows/track-upstream-release.yml) and the [pipeline](../../pipelines/maintenance/track-upstream-release.yml); its parameter set chooses the fork's platform. |
| [upstream-release-functions.ps1](../../scripts/upstream-release/upstream-release-functions.ps1) | Platform-neutral engine: release discovery, the state file, the merge and the pull-request content. It reaches the fork only through the *fork platform interface* region. |
| [upstream-release-github.ps1](../../scripts/upstream-release/upstream-release-github.ps1), [upstream-release-azure-devops.ps1](../../scripts/upstream-release/upstream-release-azure-devops.ps1) | Adapters implementing that interface with `gh` and the Azure DevOps REST API. |
| [UpstreamReleaseTracking.Tests.ps1](../../tests/UpstreamReleaseTracking.Tests.ps1) | Runs the engine against temporary Git repositories with mocked platform APIs. |

The upstream is always on GitHub and is read with its REST API, never `gh`, so both
platforms share one implementation.

A fork that squash-merges updates never has the upstream tag commits in its history.
The engine therefore commits `.github/upstream-release.json` with each update and, when
the base branch lacks the current release's history, first records that release with a
merge commit that changes no files. Git then merges only the upstream changes since that
release.

Each release has its own branch, `update/upstream-release/<tag>`, built once from the base
branch by the run that opens its pull request; the engine never changes a pull request
afterwards. Each commit it creates carries an `Upstream-Release-Tracking` Git trailer for
people reading the history. The commit that records a baseline also carries an
`Upstream-Release-Baseline` trailer, so a bootstrap pull request whose marker was never
stored can still be followed up without `current-tag`.

Both platform adapters apply the `upstream-release` label to the pull request. Repository
Validation uses that label or a same-repository `update/upstream-release/` head branch
prefix to skip command coverage for automated update pull requests; fork pull requests
still enforce coverage. Syntax, analyzer and Pester checks still run.

The pull-request marker is a JSON object with `baseline`, `contentHash` (SHA-256 of the
title and of the description without the marker), `head` (the commit the run pushed) and,
once a newer pull request replaces it, `supersededBy`. Before replacing an open update
pull request for an older release, the engine reads it again and checks for signs that
people worked on it: a missing marker, a changed content hash, a branch that no longer
points to `head` (added, amended or force-pushed commits alike), or comments and reviews
by people. On GitHub, comments and reviews by bots are ignored; on Azure DevOps, system
comments and the comments and vote of the build service identity that created the pull
request are. Copilot coding agent work counts as people's work.

An untouched pull request is replaced in this order: its marker records `supersededBy`;
its branch is deleted by a push whose lease names `head`; then it gets a comment and is
closed. If someone pushed in the meantime the deletion is refused, the original marker is
restored and the pull request stays open, so no commit is lost and the pull request is
never closed without its branch. A pull request people worked on is left open with a
comment linking the replacement, posted only if no comment links it yet, so a rerun after
a failure neither skips nor repeats it. Pull requests and their activity are read to the
last page on both platforms. A closed, unmerged pull request without `supersededBy`
declines its release on scheduled runs; this is checked before a missing baseline is
reported, so declining a bootstrap pull request needs no `current-tag`.

The marker is written last on Azure DevOps, so a run that fails part-way through leaves a
pull request without one, which later runs keep. A run that finds its release already
proposed still replaces the pull requests for older releases, finishing the work of a
failed run, including closing one whose branch it already deleted. Pull requests from
other repositories that use the same branch names are ignored. Before replacing an
existing update branch, the engine lists the open pull requests from it into any branch;
one into another branch than the base (retargeted, or opened before the base branch was
changed) stops the run, so its branch is never overwritten.

> [!CAUTION]
> The script switches branches, commits, force-pushes `update/upstream-release/<tag>`
> with a lease and closes pull requests. Run it only in its workflow or pipeline checkout,
> not in a working copy.

## Prepare Standalone Setup Scripts

[prepare-release.ps1](../../prepare-release.ps1) requires PowerShell 7 and accepts:

| Parameter | Required | Meaning |
| --- | --- | --- |
| `TagName` | Yes | Ref embedded into the generated setup scripts. |
| `OutputDir` | Yes | Directory for the generated Azure DevOps and GitHub setup scripts. |
| `UpstreamRepo` | No | Upstream repository URL; defaults to the public ALM4Dataverse repository. Set it for a fork. |

It embeds shared setup helpers, the release ref, upstream URL, and the setup module
version read from defaults, then checks that required placeholders were replaced and
writes `SHA256SUMS` for the generated setup scripts and CLI archive. Source scripts need
adjacent helpers; the resulting release assets are standalone.

For a local preparation check, use a temporary output directory and an illustrative tag:

```powershell
$outputDirectory = Join-Path ([IO.Path]::GetTempPath()) ('alm-release-' + [guid]::NewGuid().ToString('N'))
& ./prepare-release.ps1 -TagName 'v1.2.3' -OutputDir $outputDirectory
```

> [!IMPORTANT]
> Release preparation generates files only; it does not push Git, publish a Release,
> or run setup. Parse and review the generated scripts without executing them merely
> to check syntax: setup provisions real resources.

## Publish A Shared Release

The [stable-release workflow](../workflows/stable-release.yml) responds to pushed
version tags in the configured three/four-part `v` formats, such as `v1.2.3` or `v1.2.3.4`.
This publishes the shared ALM4Dataverse code and standalone setup scripts; it is separate
from branch-suffixed BUILD prereleases and does not promote a BUILD artifact.
Releasing is a deliberate remote operation:

1. Review the intended source commit, docs, compatibility changes, local checks, and non-production hosted/Dataverse test results. If [upgrade notes](../../docs/usage/upgrade-notes.md) has an `Unreleased` heading, rename it to the new version and keep only breaking changes that require action.
2. In that change, set `Get-AlmLatestReleaseVersion` to the new version (see [Version Profiles](#version-profiles)). Merge it before tagging; validation fails for a tag newer than this value.
3. Create and push the intended version tag through the maintainer's authorized release process.
4. The workflow calls Repository Validation for that commit and will not prepare assets, publish or move `stable` if validation fails.
5. It prepares standalone setup scripts plus `SHA256SUMS`, creates or updates a non-draft/non-prerelease GitHub Release, generates setup links/notes, uploads or replaces the setup scripts, CLI archive and checksum file, then force-moves `stable` to that version commit only after publication succeeds.
6. Verify the version Release, assets (including matching SHA256SUMS), `stable` ref, and onboarding links. Communicate required workflow, pipeline and configuration changes.

The workflow requires `contents: write` and permission to move `stable`. Bootstrap
downloads are pinned by version, direct release URL and SHA-256 digest in
`setup/common/bootstrap-dependencies.ps1`; setup verifies each downloaded Git or GitHub
CLI archive before extraction and replaces cached copies whose recorded version differs.

> [!CAUTION]
> Release publication moves `stable`, so consumers following it can pick up changed
> automation. Commit-pinned consumers need an explicit update. Do not move an existing
> immutable version tag as a routine correction.

User-facing download instructions must use a reviewed version tag rather than a floating
latest-release URL for code execution. Keep release notes and guides aligned with the
tag-pinned URLs and publish `SHA256SUMS` with every release.

## Live Verification Boundaries

Before release, test relevant changes using intended non-production credentials on both
platforms where they affect shared behavior. Include authentication modes, source export,
managed/unmanaged imports, upgrade paths, hooks, deployment gates, retention/baselines,
and retries proportionately to the change. Validate generated workflow and pipeline
behavior in hosted runs as well as offline YAML checks.

Use dedicated test environments and inspect data effects. Do not run tests against
production just because a connection is available. Document any platform, plan, or
authentication mode that was not exercised.

Use the [setup end-to-end harness](setup-e2e.md) under its mandatory live
E2E gate for changes affecting setup flows, identity provisioning, generated workflow and
pipeline files, deployment/export/build/dependency runtime, templates, actions or shared
scripts. Keep
the recorded scenario with the change so the interaction can be replayed. Offline and CI
checks alone do not satisfy the gate; PRs must include live E2E evidence or an explicit
`LIVE E2E BLOCKED` reason with maintainer waiver.
