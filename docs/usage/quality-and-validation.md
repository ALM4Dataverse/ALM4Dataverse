# Quality And Validation

ALM4Dataverse provides several checks at different points in the delivery path. Each
check has a different purpose and boundary. Passing one does not prove that another is
unnecessary, and none replaces functional testing or approval by your team.

```mermaid
flowchart LR
    A["Edit configuration<br/>and source"] --> B["Guided setup checks<br/>and configuration warnings"]
    B --> C["BUILD<br/>static analysis, checker,<br/>and package warnings"]
    C --> D["BUILD validation<br/>deploy the candidate"]
    D --> E["Environment Analysis<br/>compare proposed and deployed builds"]
    E --> F["Deployment assurance<br/>preflight and post-deploy verification"]
    F --> G["Tests, approvals,<br/>and production monitoring"]
```

## Checks At A Glance

| Check | When it runs | What it checks | What it does not prove |
| --- | --- | --- | --- |
| [Configuration warnings](../config/configuration-warnings.md) | Guided setup and BUILD | Repository configuration, solution source, static analysis setup, and live platform facts available to setup. | That environments are ready, that the package deploys, or that the application works. |
| [Recommended static analysis](../concepts/static-analysis.md) | BUILD checks project declarations; your own toolchain runs the analyzers. | Whether npm and .NET projects declare the recommended packages and settings. | That the code has no analyzer findings; BUILD does not run ESLint or compile projects to collect diagnostics. |
| [Solution Checker](building-releases.md#pac-solution-checker) | Optional BUILD check | Package-level checks from Microsoft Power Apps Checker. | Runtime behavior or environment-specific upgrade success. |
| [BUILD validation](building-releases.md#build-validation) | Optional BUILD step | Deploys the candidate, and optionally a baseline, into a non-production validation environment. | A clean environment or complete rollback; validation updates its target in place. |
| [Environment Analysis](environment-analysis.md) (**PREVIEW**) | Manual or scheduled `COMPARE` | Drift between an environment and its last deployed build, plus the proposed build's deployment impact. | A simulated import or a deployment gate; results may be incomplete or incorrect. |
| [Deployment assurance](deployment-assurance.md) (**PREVIEW**) | DEPLOY when enabled | Read-only preflight before changes, verification after changes, receipts, and optional backup checkpoints. | Functional correctness, complete rollback, or that every environment surface is assessed. |
| [Playwright UI tests](adding-ui-tests.md) | BUILD or deployment-assurance verification when configured | End-user flows in selected environments using configured test accounts. | Full application coverage or coverage of flows you did not write. |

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
- [Recommended static analysis](../concepts/static-analysis.md) reports `ALM-100` to
  `ALM-114` when detected npm or .NET projects do not declare the expected analyzer
  packages, lint script, ESLint configuration, or MSBuild settings.
- [PAC Solution Checker](building-releases.md#pac-solution-checker) analyzes the packed
  solution when enabled.
- [BUILD validation](building-releases.md#build-validation) deploys the candidate, and
  optionally a baseline, into a non-production Dataverse environment. A failure fails the
  BUILD run.

## Before And After Deployment

- [Environment Analysis](environment-analysis.md) compares the proposed build with the
  last deployed build for a target. It marks surfaces it cannot assess instead of
  guessing. The report is advisory and preview output; verify important findings in the
  target environment.
- [Deployment assurance](deployment-assurance.md) can run preflight checks before
  DEPLOY changes a target, verify the target afterwards, write deployment receipts, and
  create an optional backup checkpoint.
- [Adding Playwright UI Tests](adding-ui-tests.md) covers end-user flows in selected
  environments. It is not a replacement for lower-level unit tests or manual acceptance
  testing.
- [Deploying](deploying.md) covers retry, redeploy, and recovery after a failed release.

## Related Pages

- [Building Releases](building-releases.md)
- [Deploying](deploying.md)
- [Environment Analysis](environment-analysis.md)
- [Deployment Assurance](deployment-assurance.md)
- [Configuration Warnings](../config/configuration-warnings.md)
- [Recommended Static Analysis](../concepts/static-analysis.md)
- [Responsibilities And Limits](../concepts/responsibilities.md)
