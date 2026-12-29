# PowerShell Development

## Commenting Standard

Review every entry point, helper and embedded program when changing documented behavior.
Comments are written individually after reading the implementation, the code that calls
it and the tests. Do not generate help blocks from names, bulk-insert comments, or use scripts
to draft prose. Automated inventories and validation are useful; automated comment
authorship is not part of this repository's workflow.

- Give executable entry points accurate comment-based help for purpose, meaningful
  parameters, prerequisites, side effects, outputs and errors. Examples must match
  actual usage and must not include credentials.
- Document shared and non-trivial helpers where their behavior is not evident:
  return shape, sentinel/null behavior, ordering, state owned by the calling code, failure
  propagation and mutation/confirmation boundaries.
- Use short inline comments for non-obvious reasons, invariants and compatibility
  constraints. Do not narrate assignments, loops, assertions or readable names.
  A trivial private helper does not need boilerplate merely to increase a count.
- Assess existing comments too. Correct misleading claims and remove redundant
  narration; preserve explanations of constraints that still apply.
- Keep one authoritative explanation near the behavior it owns. Review source
  templates and generators together, using the correct host/embedded comment
  syntax. Do not accidentally change a YAML scalar or a here-string's emitted code.
- Keep comment-only work behavior-neutral: preserve executable tokens, literals,
  configuration, test assertions and generated interfaces. Run existing validation,
  including the changed-file coverage gate, rather than assuming prose cannot
  affect parsing or help discovery.
- Never claim complete dry-run support, runtime compatibility, security assurance
  or live integration coverage based only on comments or mocked tests.

Complete coverage means every file and relevant symbol/block is assessed for
useful documentation, not a compulsory comment on every line. Maintain comments
and help alongside future behavior changes as required by
[repository instructions](../../AGENTS.md).
Assistant-authored prose is not represented as human-authored or human-approved;
maintainers review it through the normal pull-request process.

## Local Validation

Use PowerShell 7.2 or newer and Git. Install the pinned validation tools from
the repository root:

```powershell
$policy = Import-PowerShellDataFile ./scripts/powershell-validation.psd1
foreach ($tool in $policy.Tools.GetEnumerator()) {
    Install-Module -Name $tool.Key -RequiredVersion $tool.Value -Repository PSGallery -Scope CurrentUser -Force
}
```

Run the same checks used by CI:

```powershell
./scripts/Test-PowerShell.ps1
```

The command validates tracked and non-ignored untracked PowerShell files and
executes Pester. It syntax-checks `.ps1`, `.psm1`, `.psd1`, `.psrc`, and `.pssc`,
runs the configured PSScriptAnalyzer rules on scripts, modules, and `.psd1` files,
and parses `.ps1xml` and `.cdxml` as XML.

Test results are written to `TestResults/powershell.xml`. Unless `-SkipCoverage` is
passed, command coverage for executable scripts and modules is written to
`TestResults/coverage.xml` in JaCoCo format, with per-file results in
`TestResults/coverage-files.json` and `TestResults/coverage-summary.md`. With
`-AllFilesCoverage`, `TestResults/coverage-all-files.json` also reports every executable
source file, including unchanged files. The changed-file report controls the coverage
gate; the all-file report identifies remaining coverage gaps and is what CI publishes on
coverage-enforcing pull request runs. `-SkipCoverage` skips coverage instrumentation,
reports and enforcement while still running syntax, analyzer and Pester checks. It also
removes coverage reports left in `TestResults` by earlier runs so published artifacts
cannot contain stale coverage.

Test files can run in several child processes with `-ShardCount <n>`; `0` uses one
shard per processor. Each shard runs Pester in its own process, which isolates the
process-wide environment and `$HOME` changes the suites make. Per-file coverage is
unioned across shards, the failure summary is merged, and the NUnit reports are
combined into `TestResults/powershell.xml`. Shards are balanced using the container
times in the previous report, so keep that report between runs. On a 16-core machine
this takes a full run from about 900 seconds to about 390 seconds, where the slowest
single suite sets the floor. Shard output is written to `TestResults/shard-*.log` for
diagnosis.

Tests use temporary repositories and mocked Dataverse/package operations.
They do not provision resources, contact Dataverse, or push Git changes.
Release packaging tests generate and parse both standalone setup installers.

## Setup Screenshot Capture

The full capture regenerates the setup PNGs. It runs the real setup helpers, starts the
real loopback browser setup, and renders the page with a pinned Playwright Chromium
build. It requires PowerShell 7.6 on .NET 10 or newer, Node.js with npm, NuGet access on
first use, and the platform font listed in the
[repository instructions](../../AGENTS.md). The first browser capture downloads the
pinned Playwright browser. The Dev Container installs Node.js and Noto Sans Mono.

Run the full capture from the repository root:

```powershell
pwsh -NoLogo -NoProfile -File ./tools/SetupScreenshotCapture/Capture-SetupScreenshots.ps1
```

Use `-Scene <name>` to capture one PNG. Pass `-Console` to capture the console setup
instead; that path needs no Node.js and keeps the PTY-backed terminal renderer used by
the setup E2E tool.

## Test Organisation

Suites live under `tests/`, grouped by the behaviour they own:

- Pipeline build, connection, deployment/import, export, and shared helpers:
    `PipelineBuild`, `PipelineConnection`, `PipelineDeployment`, `PipelineExport`,
    and `PipelineCommon`.
    Code App solution ZIP rewriting and missing-component behavior are covered by
    `PipelineCodeAppPackage`.
    Build/export cases also cover ordered inline mappings, generated mapping-file
    lifetime, build-command staging and preservation of mapped source changes.
- Export configuration, logging, concurrency limits, worker failures and cleanup:
    `ParallelExport`. These tests run real thread jobs with an isolated fake
    Dataverse module and temporary Git repositories; they do not contact Dataverse.
- Dependency installation, cache outputs, and update automation:
    `PipelineDependencies`, `DependencyCache`, and `DependencyUpdates`.
- Fork upstream release tracking for GitHub and Azure DevOps forks, against
    temporary Git repositories with mocked platform APIs: `UpstreamReleaseTracking`.
- Azure DevOps and GitHub baseline selection: `BuildBaseline` and
    `GitHubBuildBaseline`.
- GitHub deployment gates, environment mapping, and authentication:
    `GitHubDeployment` and `GitHubEnvironment`.
- Coverage calculations, validation enforcement, and release packaging:
    `Coverage`, `Validation`, and `Release`.
- Documentation links, examples and configuration reference coverage: `Documentation`.
- Shared setup prompts, rendering, configuration and selectors: `SetupCommon`.
- Platform identity, Dataverse users, solutions and environments: `SetupEnvironment`.
- Platform authentication, lookup failures, mutation guards and generated files:
    `SetupProviders`.
- Repository selection, synchronization, publication and cleanup: `SetupRepository`.
- Branch-aware setup wizard decisions and editor callbacks: `SetupWizard`.
- Browser setup host, embedded assets, prompt bridge and web step board: `SetupWeb`.

Each suite is named `<Suite>.Tests.ps1`. Tests invoke the production scripts and
helpers, assert resulting artifacts and decisions, and mock external service and
command boundaries. Temporary configurations, archives, and Git repositories
isolate test cases. Tests restore environment values and working directories.

Two shared mechanisms keep test files independent of execution order, because a
sharded or focused run does not visit them in the same sequence:

- `tests/Pester.BeforeContainer.ps1` runs before every test container and defines
  `$global:LASTEXITCODE` when no native command has set it yet. Tests save and restore
  that variable, and PowerShell leaves it undefined in a fresh process.
- Fake CLR types, such as the Spectre.Console substitute in `tests/helpers`, must be
  installed by every file that needs them, from one shared definition. A type cannot be
  replaced once loaded, so a file that installs a smaller or different set changes what
  later files see.

The pinned Pester version comes from `scripts/powershell-validation.psd1`. Pester 6
changed two mock behaviours that test authors must account for:

- A mock with a `-ParameterFilter` no longer calls the original command when no filter
  matches; it throws. Add a catch-all `Mock <command> { ... }` for the calls a test does
  not simulate.
- A module-qualified call such as `Microsoft.PowerShell.Management\Set-Content` inside a
  mock body reaches that mock again and recurses. Capture the real command before mocking
  it and delegate the calls a scenario does not simulate.

`tests/helpers/PesterMockHelpers.ps1` provides both: `Get-PesterRealCommand` captures a
command, and a catch-all mock delegates with
`Invoke-PesterRealCommand -Name <command> -Parameters $PesterBoundParameters`. The capture
lives in a process-wide static because a mock body runs in the scope of the code that
calls it, and production scripts invoked with `&` get their own script scope. A mock body also runs once
per pipeline item, so a command that must receive the whole pipeline, such as the real
`ForEach-Object -Parallel` cases, cannot be mocked and delegated; keep those tests in a
suite that does not mock that command.

Run a specific suite while iterating:

```powershell
Invoke-Pester -Path ./tests/PipelineBuild.Tests.ps1 -Output Detailed
```

A focused Pester run verifies behaviour; it does not replace the full validation
command or its per-file coverage gate.

Run setup suites in a fresh PowerShell process to report command coverage for all
setup source modules:

```powershell
pwsh -NoProfile -File ./tests/helpers/Invoke-SetupTests.ps1
pwsh -NoProfile -File ./tests/helpers/Invoke-SetupTests.ps1 -TestPath tests/SetupEnvironment.Tests.ps1
```

The setup runner uses the pinned Pester version, fails on test failures, and prints
per-module coverage and the largest uncovered functions. A single-suite percentage
reports only that suite's coverage. Use the full validation command for analyzer
checks, saved artifacts and enforcement of the 65% changed-file gate.

Setup sources are feature-sliced under [setup/common](../../setup/common),
[setup/azdo](../../setup/azdo), and [setup/github](../../setup/github). The
[source manifest](../../setup/setup-sources.psd1) defines development and release
load order; preserve it when adding or moving source fragments.

### Setup Mutation Guards

Reviewed configuration, directory, repository, pipeline/workflow, credential,
and provisioning helpers support `-WhatIf` and `-Confirm`. A declined operation
returns before authentication, prompts, service requests, or filesystem changes.
Confirmation messages identify the target without including credential values.
Normal approved operations retain their existing behavior.

> [!CAUTION]
> This protection applies to the reviewed helpers, not the complete interactive
> setup scripts. The wizards do not yet support a complete dry run. Do not treat
> `$WhatIfPreference` as a safe dry-run switch for an entire setup session.

Failed Azure DevOps lookups propagate permission and authentication failures
instead of treating them as missing resources. Best-effort cleanup failures
emit static verbose diagnostics without replacing the original operation failure
or discarding an otherwise successful result.

> [!WARNING]
> `-UseDeviceAuthentication` selects device-code sign-in instead of opening a separate
> sign-in browser when setup needs interactive sign-in. Otherwise setup uses browser
> sign-in when available and falls back to device code on hosts without a usable
> browser, such as a Dev Container, SSH session or CI.

## Coverage Gate

Each added, modified, copied, or renamed `.ps1` or `.psm1` helper source file must
have at least **65% command coverage across the entire file**, not just changed
lines. The check compares the unrounded percentage; a repository-wide average
cannot compensate for an under-covered file. The root `setup-azdo.ps1`,
`setup-github.ps1` and `setup-gitlab.ps1` entrypoints are excluded from command coverage because they
coordinate interactive startup; they still receive syntax and analyzer checks,
and release tests verify the generated standalone installers.

Files under `tests/`, `*.Tests.ps1`, and `*.Tests.psm1` are excluded from source
coverage. Deleted files are not checked. Data, manifest, configuration, and XML
files do not have an executable coverage threshold. Files with no executable
commands are reported as not applicable.

Local runs include staged, unstaged, and non-ignored untracked changes against
`HEAD`. To compare committed revisions:

```powershell
./scripts/Test-PowerShell.ps1 -BaseRef origin/main -HeadRef HEAD
```

CI enforces the coverage gate on pull requests only. It compares the pull request base
commit with the checked-out head commit. Pull requests labeled `upstream-release` or
same-repository pull requests opened from an `update/upstream-release/` branch, which the
[upstream release tracking](../../docs/usage/shared-repository.md#track-upstream-releases) automation
opens, skip command coverage, as do pushes to `main`, version tag pushes and manual
workflow dispatches; those runs still perform syntax, analyzer and Pester checks.

A local validator run with `-HeadRef` but no `-BaseRef` compares with its first parent.
A first commit or a new branch push with no previous commit checks all source files.
An unavailable comparison commit fails validation rather than skipping coverage. Pass
`-SkipCoverage` to skip coverage instrumentation, reports and threshold enforcement
locally; CI uses it on the runs described above.

Coverage reports are generated before reporting test or threshold failures.
Existing tests may pass while coverage fails; add meaningful tests rather than
excluding under-covered source files or reducing the threshold.

Pester charges a fixed cost for every file it instruments, even when the file never
executes, so a local run instruments only the changed files the gate enforces. Pass
`-AllFilesCoverage` to instrument every executable source file and also write the
diagnostic `TestResults/coverage-all-files.json`. Coverage-enforcing CI runs pass it so
the published report stays complete; the result is the same for the changed files either
way.

### Setup Coverage Limits

Every helper source file under `setup/` is subject to the same 65% whole-file
command coverage threshold as other executable source files. The two root setup
entrypoints are orchestration scripts and are exempt from command coverage;
syntax and analyzer checks still apply, and release tests validate both generated
standalone installers.

Setup tests cover prompt and rendering behavior, configuration editing, wizard
steps, branch/environment mapping, identity reuse and creation, service-account
ownership, Dataverse solution discovery, GitHub and Azure DevOps permissions, generated
files, repository publication, cleanup and mutation guards. Service and native-command
boundaries are mocked; configuration and workflow files are generated in temporary
directories. Both generated standalone installers are syntax-checked.

> [!IMPORTANT]
> Coverage does not certify an entire interactive installation, real console
> rendering, authentication or live resource provisioning. Review the all-file
> coverage report when extending setup behavior and add meaningful regression
> scenarios for the affected paths.

The automated suite does not certify real PAC/Dataverse integrations or parallel
solution-checker execution. Parallel export runtime scenarios use controlled
service responses; checker parsing, result handling, and thresholds are tested
with controlled command responses.

## Analyzer Policy

The policy enables PSScriptAnalyzer's default rule set using
`IncludeDefaultRules = $true`, rather than maintaining a small `IncludeRules`
allowlist. New default rules supplied by a future pinned analyzer upgrade are
therefore included automatically. Rules requiring explicit configuration, such as
target-specific compatibility checks, are not enabled by this setting alone.

The only global exclusion is `PSAvoidUsingWriteHost`. Host output is intentional
for Azure DevOps logging commands, GitHub workflow commands, and interactive
setup progress. Data returned to calling code should still use the success output stream.

Rules that resolve command metadata, such as `PSAvoidUsingCmdletAliases` and
`PSShouldProcess`, treat every project-local function and test stub as an unresolved
command name. PowerShell answers each miss by scanning `PSModulePath` for a module
that might export it, which dominated a full-repository run. The validator therefore
analyzes with `PSModulePath` limited to `$PSHOME/Modules` and restores the previous
value afterward, so findings and runtime do not depend on which modules a developer
or runner has installed. A rule that needs installed modules for its own profile must
not be added as a default rule while this restriction applies.

Naming, aliases, unused parameters, output types, empty catches, encoding,
whitespace, and state-changing function checks remain enabled. A high finding
count is not justification for excluding a rule. False positives for specific interfaces
should be reviewed individually rather than hidden by a global exclusion.

Fix findings where the intended behavior is clear. Do not introduce exceptions
solely to make CI pass.

Nine existing credential-related exceptions are recorded individually in
`scripts/powershell-validation.psd1`. Two concern credential display names rather
than secret values. The others preserve existing structured authentication and
OAuth token interfaces pending a separate credential-handling audit. These
exceptions are not a claim that all credential handling has been security-reviewed.

Eighteen state-change findings have exact exceptions for console rendering,
script-local UI state, process-local cleanup, in-memory counters and selection
objects, OIDC subject formatting, and test fixtures/stubs. Rendering prerequisites
may initialize console dependencies; these exceptions do not imply that the
complete wizard is safe to run under `-WhatIf`. Actual provisioning and file-change
helpers identified by this rule use `ShouldProcess` guards instead of exceptions.

Required mock signatures, hook entry points, fixed callback arguments, and
parameters used inside nested callbacks have justified local
`SuppressMessageAttribute` declarations. Production declarations name the exact
parameter. Blanket unused-parameter suppressions are restricted to empty test
command stubs; a regression test enforces that boundary. Two naming suppressions
preserve external Dataverse cmdlet names in their corresponding test stubs.

Internal helpers use approved verbs and singular nouns, even when they return
collections. Dead internal parameters and their call sites have been removed.
Regression tests require zero findings for unused parameters, singular nouns,
and approved verbs without adding global rule exclusions.

Each exception names the exact file, function, rule, source expression, and reason.
Unexpected findings fail validation. Exceptions that match zero or multiple
findings also fail and must be reviewed, not automatically refreshed.

Validation fails at the analyzer gate when new findings are introduced; tests and
coverage are not run after analyzer failure. Use focused Pester runs while
addressing analyzer findings. Parallel export has local justifications for its
explicitly parameter-bound worker and mandatory resource teardown; its start
helpers use tested `ShouldProcess` guards.

## CI Checks

The Repository Validation workflow runs on pull requests, pushes to `main`, version
tags, manual dispatch, and as the reusable validation gate for the stable release
workflow. It runs a pinned gitleaks secret scan with the repository allowlist, runs the
local validator on Windows and Linux using PowerShell 7, checks checked-in and
setup-generated GitHub workflows with `actionlint`, and validates checked-in and
setup-generated Azure DevOps pipelines against Microsoft's Azure Pipelines schema.
Windows additionally parses the generated installers with Windows PowerShell 5.1. This
is a syntax check, not a full setup runtime compatibility test.

Test and coverage reports are retained as workflow artifacts for 14 days,
including when validation fails. On coverage-enforcing pull requests, the per-file
coverage table also appears in the GitHub Actions job summary, and a file below 65%
fails the matrix job and the **Validation Required** check. Pushes to `main`, version tags,
manual runs and pull requests labeled `upstream-release` skip command coverage and still
run the syntax, analyzer and Pester checks.

Repository maintainers should require **Validation Required** in the branch
ruleset. The workflow alone does not configure branch protection; the stable release
workflow calls this reusable validation and cannot publish or move `stable` unless it
passes for the tagged commit.

Pull requests created using `GITHUB_TOKEN` do not automatically trigger the
pull-request workflow. Dependency automation needs a GitHub App token or another
explicit validation trigger before its pull requests can satisfy a required check.

## Regression Tests

Run the focused suite directly when iterating:

```powershell
Invoke-Pester -Path ./tests -Output Detailed
```

Add tests against the production script or helper when fixing behavior. Cover
missing and null optional values, explicit false and zero values, empty query
results, and failure paths where relevant. Avoid copying production logic into tests.
