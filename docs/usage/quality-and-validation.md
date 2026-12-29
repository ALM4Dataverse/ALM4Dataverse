# Quality And Validation

ALM4Dataverse provides several checks at different points in the delivery path. Each
check has a different purpose and boundary. Passing one does not prove that another is
unnecessary, and none replaces functional testing or approval by your team.

```mermaid
flowchart LR
    A[Review changes and settings] --> B[BUILD and configured checks]
    B --> C[Test deployment and acceptance]
    C --> D{Production approval}
    D -->|Withheld| H[Stop]
    D -->|Granted| E[Optional preflight]
    E --> F[Deploy selected build]
    F --> G[Verify the new version and monitor]
```

This is a suggested production policy. Configure the actual gates in your Git platform. A
scheduled COMPARE run is separate from this sequence.

This page covers the checks ALM4Dataverse supplies or can run for you. To decide which ones a
change needs, and which tests you have to write yourself, start with [Testing](../concepts/testing.md).
If coding agents write your changes, see also
[what people should review](../concepts/ai-agents.md).

## Checks At A Glance

| Check | When it runs | What it checks | What it does not prove |
| --- | --- | --- | --- |
| [Configuration warnings](../config/configuration-warnings.md) | Guided setup and BUILD | Repository configuration, solution source, static analysis setup, and live platform facts available to setup. | That environments are ready, that the package deploys, or that the application works. |
| [Recommended static analysis](../setup/static-analysis.md) | BUILD checks project declarations; your own toolchain runs the analyzers. | Whether npm and .NET projects declare the recommended packages and settings. | That the code has no analyzer findings; BUILD does not run ESLint or compile projects to collect diagnostics. |
| [Solution Checker](building-releases.md#pac-solution-checker) | Optional BUILD check | Package-level checks from Microsoft Power Apps Checker. | Runtime behavior or environment-specific upgrade success. |
| [BUILD validation](building-releases.md#build-validation) | Optional BUILD step | Deploys the candidate, and optionally a baseline, into a non-production validation environment. | A clean environment or complete rollback; validation updates its target in place. |
| [Environment Analysis](environment-analysis.md) (**PREVIEW**) | Manual or scheduled `COMPARE` | Drift between an environment and its last deployed build, plus the proposed build's deployment impact. | A simulated import or a deployment gate; results may be incomplete or incorrect. |
| [Deployment assurance](deployment-assurance.md) (**PREVIEW**) | DEPLOY when enabled | Read-only preflight before changes, verification after changes, receipts, and optional backup checkpoints. | Functional correctness, complete rollback, or that every environment surface is assessed. |
| [Playwright UI tests](adding-ui-tests.md) | Selected `preExport`, `preDeploy` or `postDeploy` stages, or manual development run | End-user flows in selected environments using configured test accounts. | Full application coverage or coverage of flows you did not write. |

## Before You Build

Use guided setup or the CLI to catch configuration problems before a hosted run:

- **Guided setup** validates configuration, checks whether warnings apply, and shows
  warnings in the Preview and Apply flow. Every advisory warning includes an `ALM-NNN` ID
  that links to an explanation and fix.
- **`alm4d config validate`, `version status`, and `doctor`** provide read-only checks
  and structured output for scripts and coding agents.
- **Recommended static analysis in guided setup** checks the `staticAnalysis`
  configuration itself. Project-level compliance warnings run in BUILD.

Use [Warning Suppressions And Error-Level Warnings](../config/configuration-warnings.md)
to record a justified suppression or promote selected warnings to BUILD errors. A
suppression records an accepted risk; it does not change what the check measures.

## During Build

BUILD checks the repository before it packs the package and can run optional checks on
the packed result:

- [Configuration warnings](../config/configuration-warnings.md) are advisory by default.
  They cover missing mappings, unsupported settings, runtime dependency advisories,
  static analysis declarations, and other repository-verifiable checks. BUILD never
  connects to Dataverse, Entra ID, or another external service to decide offline rules;
  live-only rules are reported as not assessed.
- [Recommended static analysis](../setup/static-analysis.md) reports `ALM-100` to
  `ALM-114` when detected npm or .NET projects do not declare the expected analyzer
  packages, lint script, ESLint configuration, or MSBuild settings.
- Project diagnostics report `ALM-115` and `ALM-116` when detected npm or .NET
  projects do not appear to have tests, and `ALM-117` when a detected technology has
  no enabled Dependabot or Renovate update configuration. These are file-based
  heuristics, not proof that tests run or that update automation is active.
- [PAC Solution Checker](building-releases.md#pac-solution-checker) analyzes the packed
  solution when enabled.
- [BUILD validation](building-releases.md#build-validation) deploys the candidate, and
  optionally a baseline, into a non-production Dataverse environment. A failure fails the
  BUILD run.

### Run Unit Tests And Linters In BUILD

BUILD doesn't run unit tests or ESLint by itself, even for projects that setup scaffolded with a
starter test. What it does run depends on the project:

| Project | What BUILD runs | How to add your checks |
| --- | --- | --- |
| Code App or Power Pages code site | `npm ci`, then `npm run build` | Add a `prebuild` script to `package.json`, such as `npm run lint && npm test`. npm runs it before `build`. |
| Mapped plug-in, web resource or code component | The mapping's [`buildCommand`](../setup/component-mappings.md#mapping-reference), if you set one | Compiling a .NET project runs its analyzers, and error-level findings fail BUILD. Run tests and ESLint from a `preBuild` hook. |

This `preBuild` hook runs .NET tests and a web-resource project's checks. Replace the two example
paths with your own:

```powershell
param([hashtable]$Context)

$ErrorActionPreference = 'Stop'

dotnet test "$($Context.SourceDirectory)/plugins/Contoso.Plugins/tests/Contoso.Plugins.Tests" --configuration Release
if ($LASTEXITCODE -ne 0) { throw "Plug-in tests failed with exit code $LASTEXITCODE." }

Push-Location "$($Context.SourceDirectory)/webresources/supplier-form"
try {
    npm ci
    if ($LASTEXITCODE -ne 0) { throw "npm ci failed with exit code $LASTEXITCODE." }
    npm run lint
    if ($LASTEXITCODE -ne 0) { throw "ESLint failed with exit code $LASTEXITCODE." }
    npm test
    if ($LASTEXITCODE -ne 0) { throw "Web resource tests failed with exit code $LASTEXITCODE." }
}
finally {
    Pop-Location
}
```

Save it as, for example, `hooks/run-tests.ps1`. Add it to the `preBuild` stage in guided setup's
[**Configure assets and hooks**](writing-hooks.md#configure-in-guided-setup) step, or run
`./alm4d.ps1 hook set preBuild --path hooks/run-tests.ps1`. Then push a
deliberately failing test and confirm that BUILD fails.

- **.NET Framework tests need a Windows job.** Test projects that setup scaffolds target `net48`, and
  GitHub jobs run on Ubuntu by default. Set the `build` and `import` jobs to a Windows
  [runner](../setup/advanced-settings.md#job-runners). GitLab jobs run only on runners matching
  their configured tags or image; the default `windows` tag selects a Windows runner.
- **IMPORT runs `preBuild` hooks too**, so a failing test also stops an IMPORT.
- **Node.js comes from the runner** unless BUILD already installs it for Code Apps, code sites or
  Playwright tests.
- **To report failures on a pull request**, run the same script in a job your branch policy requires.
  See [Use BUILD As A Merge Gate](building-releases.md#use-build-as-a-merge-gate).

## Before And After Deployment

- [Environment Analysis](environment-analysis.md) compares the proposed build with the
  last deployed build for a target. It marks surfaces it cannot assess instead of
  guessing. **PREVIEW:** results may be incomplete or incorrect. Confirmed drift fails the comparison run, not the deployment. Inspect the target before acting.
- [Deployment assurance](deployment-assurance.md) can run preflight checks before
  DEPLOY changes a target, verify the target afterwards, write deployment receipts, and
  create an optional backup checkpoint.
- [Adding Playwright UI Tests](adding-ui-tests.md) covers end-user flows in selected
  environments. BUILD packages the project. `preDeploy` tests the existing app before import. To check the newly installed build, enable `postDeploy` and verify which target ran. Check `failOperation` to see whether failure stops the operation.
- [Deploying](deploying.md) covers retry, redeploy, and recovery after a failed release.

## Related Pages

- [Testing](../concepts/testing.md)
- [Building Releases](building-releases.md)
- [Deploying](deploying.md)
- [Environment Analysis](environment-analysis.md)
- [Deployment Assurance](deployment-assurance.md)
- [Configuration Warnings](../config/configuration-warnings.md)
- [Recommended Static Analysis](../setup/static-analysis.md)
- [Responsibilities And Limits](../concepts/responsibilities.md)
