# Configuration Warnings

Guided setup and BUILD report configuration warnings from one shared rule catalogue
implemented in
[`pipelines/scripts/configuration-diagnostics.ps1`](../../pipelines/scripts/configuration-diagnostics.ps1).
Each warning has a stable `ALM-NNN` ID and its own page. BUILD log warnings link directly
to that page. For where these warnings fit beside other checks, see
[Quality And Validation](../usage/quality-and-validation.md).

Warnings are **advisory by default**: they do not fail a build unless you promote their ID
to an error with `warningErrors`, as described under
[escalating warnings to errors](#escalating-warnings-to-errors). Invalid selections that
make a run fail are validation errors handled by the normal runtime checks, not warnings.

## What Assesses A Warning

The **Assessed by** column tells you where a warning can appear:

- **BUILD and setup:** both can decide the rule from configuration, checked-in solution
  files, or project files. BUILD never needs a Dataverse or Git platform connection for
  these rules.
- **Guided setup (live):** the rule needs live Dataverse, Entra ID, GitHub, or Azure
  DevOps facts. Guided setup can check it while it has that connection; BUILD reports the
  rule as not assessed instead of guessing. Each page explains what offline evidence is
  missing.
- **BUILD:** the rule checks project files during BUILD. Guided setup validates the
  matching configuration itself, but project compliance warnings are reported by BUILD.

```mermaid
flowchart TD
    W["A warning ALM-NNN appears"] --> Q{"Is the reported configuration<br/>intentional and accepted?"}
    Q -->|"No"| F["Fix the cause using the<br/>warning page"]
    Q -->|"Yes"| S["Add a narrow warningSuppressions entry<br/>with a justification"]
    W --> E{"Must this check block BUILD?"}
    E -->|"Yes"| X["Add the ID to warningErrors"]
    E -->|"No"| D["Keep the warning advisory"]
```

`warningErrors` takes precedence over a suppression for the same ID, so use it when a
matching finding should stop BUILD rather than remain an accepted warning.

## Warning Catalogue

Open the ID for the symptom, correction and a check you can perform afterwards.
Rerun the check in the **Assessed by** column. BUILD can't prove that a live-only
finding is fixed. If you keep a warning, record who owns the decision and when to
review it. A suppression hides a finding; it doesn't repair the target.

| ID | Summary | Assessed by | Details |
| --- | --- | --- | --- |
| ALM-001 | A solution component is not represented by the configured source mapping or project path. | BUILD and setup | [Unmapped solution component](warnings/alm-001-unmapped-solution-component.md) |
| ALM-002 | A configuration key or hook stage is not understood by setup or the runtime. | BUILD and setup | [Unsupported configuration setting](warnings/alm-002-unsupported-configuration-setting.md) |
| ALM-003 | A tool, module or NuGet setting differs from, floats away from, or is missing from the shared defaults. | BUILD and setup | [Runtime dependency advisory](warnings/alm-003-runtime-dependency-advisory.md) |
| ALM-004 | No solution is configured while Dataverse deployment is required. | BUILD and setup | [No solution configured for Dataverse deployment](warnings/alm-004-missing-dataverse-solution.md) |
| ALM-005 | The solution source has managed identities but the solution entry has no managed identity setting. | BUILD and setup | [Managed identity setting missing](warnings/alm-005-managed-identity-setting-missing.md) |
| ALM-006 | The solution asserts no managed identities while the solution source contains records. | BUILD and setup | [Managed identity assertion failed](warnings/alm-006-managed-identity-assertion-failed.md) |
| ALM-007 | A managed identity entry has no name. | BUILD and setup | [Managed identity name missing](warnings/alm-007-managed-identity-name-missing.md) |
| ALM-008 | A managed identity uses a literal application ID shared by every environment. | BUILD and setup | [Managed identity application ID shared across environments](warnings/alm-008-managed-identity-shared-application-id.md) |
| ALM-009 | A managed identity application ID is not a GUID or single placeholder. | BUILD and setup | [Managed identity application ID invalid](warnings/alm-009-managed-identity-application-id-invalid.md) |
| ALM-010 | Federated credential error checking is enabled without a certificate. | BUILD and setup | [Managed identity federated credential check without certificate](warnings/alm-010-managed-identity-error-check-without-certificate.md) |
| ALM-011 | A configured managed identity record is not in the solution source. | BUILD and setup | [Managed identity record missing from solution source](warnings/alm-011-managed-identity-record-missing.md) |
| ALM-012 | A managed identity is not bound to its configured component in the solution source. | BUILD and setup | [Managed identity component not bound](warnings/alm-012-managed-identity-component-unbound.md) |
| ALM-013 | A managed identity is also bound to a plug-in assembly with the same name. | BUILD and setup | [Managed identity also bound to plug-in assembly](warnings/alm-013-managed-identity-assembly-binding.md) |
| ALM-014 | A solution source managed identity has no configuration entry. | BUILD and setup | [Managed identity record not configured](warnings/alm-014-managed-identity-record-unconfigured.md) |
| ALM-015 | Managed identities are configured but the solution source folder is missing. | BUILD and setup | [Managed identity solution source missing](warnings/alm-015-managed-identity-source-missing.md) |
| ALM-016 | Managed identity variables must be set in the configured environments. | Guided setup (live) | [Managed identity environment variable required](warnings/alm-016-managed-identity-environment-variable.md) |
| ALM-017 | A CMR app has no exported source metadata file. | BUILD and setup | [CMR source metadata missing](warnings/alm-017-cmr-source-metadata-missing.md) |
| ALM-018 | A CMR app source metadata file cannot be read as a JSON object. | BUILD and setup | [CMR source metadata unreadable](warnings/alm-018-cmr-source-metadata-unreadable.md) |
| ALM-019 | A CMR app configuration file source path does not exist. | BUILD and setup | [CMR configuration file missing](warnings/alm-019-cmr-configuration-file-missing.md) |
| ALM-020 | Playwright UI tests are enabled without account slots. | BUILD and setup | [Playwright UI tests without account slots](warnings/alm-020-playwright-no-account-slots.md) |
| ALM-021 | Playwright UI tests select no environments in opt-in mode. | BUILD and setup | [Playwright UI tests without selected environments](warnings/alm-021-playwright-no-environments.md) |
| ALM-022 | The Playwright test path is absolute or contains parent segments. | BUILD and setup | [Playwright test path invalid](warnings/alm-022-playwright-invalid-path.md) |
| ALM-023 | The configured Playwright test folder does not exist. | BUILD and setup | [Playwright test folder missing](warnings/alm-023-playwright-folder-missing.md) |
| ALM-024 | The Playwright test folder has no package.json. | BUILD and setup | [Playwright test project has no package.json](warnings/alm-024-playwright-package-missing.md) |
| ALM-025 | Playwright UI tests select no stages to run. | BUILD and setup | [Playwright UI tests without stages](warnings/alm-025-playwright-no-stages.md) |
| ALM-026 | A selected UI test environment lacks an account value for a slot. | Guided setup (live) | [Playwright environment account value missing](warnings/alm-026-playwright-environment-account-value-missing.md) |
| ALM-027 | Security assignments exclude every environment with the `*` pattern. | BUILD and setup | [Security assignments exclude every environment](warnings/alm-027-security-assignment-global-exclusion.md) |
| ALM-028 | A security assignment targets a system-managed or default team. | BUILD and setup | [Security assignment targets system-managed team](warnings/alm-028-security-assignment-system-managed-team.md) |
| ALM-029 | A `Replace` security role rule removes other direct roles. | BUILD and setup | [Security assignment Replace mode removes other roles](warnings/alm-029-security-assignment-replace-mode.md) |
| ALM-030 | A repository variables file uses the current branch. | BUILD and setup | [Environment values file uses the current branch](warnings/alm-030-environment-values-current-branch.md) |
| ALM-031 | A repository variables file is configured on another branch than the publication branch. | Guided setup (live) | [Environment values file is on another branch](warnings/alm-031-environment-values-publication-branch-mismatch.md) |
| ALM-032 | Required environment variables or connection reference values are missing from GitHub or Azure DevOps storage. | Guided setup (live) | [Required runtime value missing](warnings/alm-032-runtime-values-missing.md) |
| ALM-033 | Guided setup could not discover the solution runtime value requirements. | Guided setup (live) | [Runtime value requirements could not be assessed](warnings/alm-033-runtime-values-not-assessed.md) |
| ALM-034 | The default branch requires pull requests, so direct export and deployment commits are blocked. | Guided setup (live) | [Pull-request-required branch blocks direct commits](warnings/alm-034-branch-protection-requires-pull-requests.md) |
| ALM-035 | Multiple environments share a deployment service principal or service account. | Guided setup (live) | [Deployment identity shared across environments](warnings/alm-035-environment-identity-shared.md) |
| ALM-036 | A deployment service principal authenticates with a client secret instead of WIF. | Guided setup (live) | [Deployment service principal uses a client secret](warnings/alm-036-environment-identity-client-secret.md) |
| ALM-037 | A service account may not be enabled or eligible in the target environment. | Guided setup (live) | [Service account eligibility could not be confirmed](warnings/alm-037-service-account-validation.md) |
| ALM-038 | Guided setup could not add or verify an Entra ID federated credential. | Guided setup (live) | [Entra federated credential setup warning](warnings/alm-038-federated-credential-setup.md) |
| ALM-039 | The shared `alm-config-defaults.psd1` file could not be read. | Guided setup | [Shared dependency defaults unavailable](warnings/alm-039-shared-dependency-defaults-unavailable.md) |
| ALM-040 | A JavaScript web resource in a solution has no mappings entry. | BUILD and setup | [Unmapped JavaScript web resource](warnings/alm-040-unmapped-javascript-web-resource.md) |
| ALM-041 | An HTML web resource in a solution has no mappings entry. | BUILD and setup | [Unmapped HTML web resource](warnings/alm-041-unmapped-html-web-resource.md) |
| ALM-042 | An environment variable definition in checked-in solution source has none of the new Required, hint, Learn more URL or validation metadata. | BUILD and setup | [Environment variable definition missing validation metadata](warnings/alm-042-environment-variable-definition-metadata-missing.md) |
| ALM-043 | A solution includes an environment variable current value that should be supplied per environment. | BUILD and setup | [Environment variable definition includes current value](warnings/alm-043-environment-variable-current-value-included.md) |
| ALM-044 | Dataverse-dependent settings are configured while `requiresDataverse` is `$false`. | BUILD and setup | [Dataverse-dependent settings with Dataverse disabled](warnings/alm-044-dataverse-dependent-settings-with-dataverse-disabled.md) |
| ALM-100 | An npm project does not declare packages required by the recommended static analysis preset. | BUILD | [Static analysis npm dependency missing](warnings/alm-100-static-analysis-npm-dependency-missing.md) |
| ALM-101 | An npm project does not define the configured lint script. | BUILD | [Static analysis npm lint script missing](warnings/alm-101-static-analysis-npm-lint-script-missing.md) |
| ALM-102 | An npm project does not have a flat ESLint configuration file. | BUILD | [Static analysis ESLint config missing](warnings/alm-102-static-analysis-eslint-config-missing.md) |
| ALM-103 | An npm project ESLint config does not reference the recommended preset. | BUILD | [Static analysis ESLint preset not imported](warnings/alm-103-static-analysis-eslint-preset-not-imported.md) |
| ALM-104 | A detected npm project has invalid package.json content. | BUILD | [Invalid static analysis package.json](warnings/alm-104-static-analysis-invalid-package-json.md) |
| ALM-105 | A .NET project does not reference a required analyzer package. | BUILD | [Static analysis .NET analyzer package missing](warnings/alm-105-static-analysis-dotnet-analyzer-package-missing.md) |
| ALM-106 | A .NET project file could not be read as MSBuild XML. | BUILD | [Invalid static analysis .NET project file](warnings/alm-106-static-analysis-invalid-project-file.md) |
| ALM-107 | A legacy NuGet packages.config file is not valid XML. | BUILD | [Invalid static analysis packages.config](warnings/alm-107-static-analysis-invalid-packages-config.md) |
| ALM-108 | A .NET project explicitly disables .NET analyzers. | BUILD | [Static analysis .NET analyzers disabled](warnings/alm-108-static-analysis-dotnet-analyzers-disabled.md) |
| ALM-109 | A .NET project targets an older framework without enabling analyzers. | BUILD | [Static analysis .NET EnableNETAnalyzers missing](warnings/alm-109-static-analysis-dotnet-enable-analyzers-missing.md) |
| ALM-110 | A .NET project uses an analysis mode outside the accepted baseline. | BUILD | [Static analysis .NET analysis mode insufficient](warnings/alm-110-static-analysis-dotnet-analysis-mode-insufficient.md) |
| ALM-111 | A .NET project does not set an accepted analysis mode. | BUILD | [Static analysis .NET analysis mode missing](warnings/alm-111-static-analysis-dotnet-analysis-mode-missing.md) |
| ALM-112 | A .NET project uses an analysis level outside the accepted baseline. | BUILD | [Static analysis .NET analysis level insufficient](warnings/alm-112-static-analysis-dotnet-analysis-level-insufficient.md) |
| ALM-113 | A legacy .NET Framework project does not set EffectiveAnalysisLevel. | BUILD | [Static analysis legacy .NET analysis level missing](warnings/alm-113-static-analysis-legacy-analysis-level-missing.md) |
| ALM-114 | A legacy .NET Framework project does not reference the legacy analyzer package. | BUILD | [Static analysis legacy .NET analyzer package missing](warnings/alm-114-static-analysis-legacy-analyzer-package-missing.md) |
| ALM-115 | An npm project has no detected test files or usable test script. | BUILD and setup | [npm project tests not detected](warnings/alm-115-npm-project-tests-missing.md) |
| ALM-116 | A .NET project has no detected test project reference or test attributes. | BUILD and setup | [.NET project tests not detected](warnings/alm-116-dotnet-project-tests-missing.md) |
| ALM-117 | A detected technology has no enabled dependency update configuration. | BUILD and setup | [Dependency update configuration missing](warnings/alm-117-dependency-update-configuration-missing.md) |
| ALM-118 | A Package Deployer BUILD or DEPLOY runner is not Windows or cannot be confirmed as Windows. | BUILD and setup | [Package Deployer runner is unsupported or unconfirmed](warnings/alm-118-package-deployer-runner.md) |
| ALM-119 | A configured setting is unsupported or limited when Package Deployer is enabled. | BUILD and setup | [Package Deployer preview limitation](warnings/alm-119-package-deployer-limitation.md) |

Static analysis warnings (`ALM-100` to `ALM-114`) report recommended project analysis configuration for detected npm and .NET projects. See [recommended static analysis](../concepts/static-analysis.md) for how the packages, defaults and checks fit together. BUILD assesses them from checked-in project files; guided setup validates the `staticAnalysis` configuration itself. They can be suppressed or escalated like any other configuration warning.

Project diagnostics (`ALM-115` to `ALM-117`) report npm and .NET projects without
detected tests and detected technologies without enabled Dependabot or Renovate
updates. BUILD and guided setup both assess them from checked-in repository files
using the same project discovery and `staticAnalysis.exclude` patterns. They are
advisory heuristics and can be suppressed or escalated like any other configuration
warning.

## Suppressing warnings

Add `warningSuppressions` to `alm-config.psd1` to hide an accepted warning while
keeping the reason with the repository:

```powershell
warningSuppressions = @(
    @{
        id = 'ALM-001'
        scope = 'solutions/ContosoApp'
        reason = 'Code App source is maintained in another repository.'
    }
)
```

- `id` is a warning ID from the table above, or `*` to match every warning.
- `scope` is `global` (or omitted) to match every solution, or `solutions/<name>`
  to limit the suppression to one solution. Solution-scoped suppressions do not
  match configuration warnings that have no solution.
- `reason` must not be blank. Entries with an unknown ID, invalid scope or missing
  justification are ignored, so the warning remains visible, and `alm4d config validate`
  reports them as warnings.

The guided setup **Advanced > Warning suppressions** editor works in browser and
console setup, shows configured suppressions and error-level warning rules in tables
with row removal actions, opens a form editor for each entry, and requires a
justification for each addition or edit. BUILD and setup apply the same suppression
matching. BUILD logs write a plain informational line with the suppressed finding's
scope and reason, while the ordinary warning annotation is omitted.

Scripts and coding agents can use the [`alm4d warning` commands](../cli/warning.md) to
list, add, update and remove the same suppressions. Suppressions require a supported
ALM4Dataverse version profile with configuration warning support.

## Escalating warnings to errors

Some rules can be made blocking for a repository by listing their IDs in `warningErrors`:

```powershell
warningErrors = @('ALM-007', 'ALM-040')
```

- Matching findings are reported with error severity. BUILD writes them as error
  annotations and fails after reporting every active finding, rather than exiting 0 with
  advisory warnings.
- Error escalation takes precedence over `warningSuppressions` for the same warning ID,
  so a suppressed entry cannot hide a configured error. `alm4d config validate` reports
  that conflict.
- Only documented `ALM-NNN` IDs are accepted. Invalid or duplicate entries are ignored
  and reported by `alm4d config validate`.
- Guided setup's **Advanced > Warning suppressions** editor adds and removes error-level
  warnings alongside suppressions, and the [`alm4d warning error` commands](../cli/warning.md)
  read and edit `warningErrors` without hand-editing `alm-config.psd1`.

## Dashboard warning bar

The [project dashboard](../setup/project-dashboard.md) shows active configuration
warnings and errors in a bar above its branch board using the same catalogue, suppressions
and `warningErrors` severity as BUILD and guided setup. Choose **Review warnings and
errors** to open the guided setup warning review, where each finding shows its severity,
warning ID, message and responsible setup step. Select a row to open its actions, including
opening the responsible setup step or suppressing the warning, or use the row's secondary
**Suppress** action directly. Suppressing asks you to choose between the affected solution
scope (the default) and `global`, then enter a non-empty justification; warnings without a
solution scope are suppressed globally. For an error-level warning it also confirms removal
from `warningErrors`, because error escalation takes precedence over suppression. The
suppression is kept in your setup changes and is written to `alm-config.psd1` only when
setup previews or applies. If the selected ALM4Dataverse version does not support
configuration warnings, the review still lists findings and setup steps but omits the
suppression actions.
Warnings shown as errors on the dashboard are the IDs listed in `warningErrors`; they are
not validation failures from a running pipeline.

## Setup validation and operational messages

Guided setup also shows amber summaries and warning output for some items that are not
advisory configuration warnings in this catalogue:

- **Configuration validation errors** block Preview or Apply and are handled by the
  normal validation rules: CMR configuration validation, deployment asset and hook path
  and packaging validation, build/export/deployment tuning validation, static analysis
  configuration validation, classic Power Pages site validation, SharePoint PnP and
  Fabric configuration validation, deployment assurance validation, security assignment
  validation errors, and runtime dependency validation errors. They can appear in a setup step's warning summary because they need
  attention before applying, but BUILD reports them as validation failures rather than
  warning annotations.
- **Operational or platform messages** depend on the current setup session rather than
  repository configuration, such as platform permission lookups, pipeline authorization
  notices, token-cache read failures, local Playwright sign-in test results and
  repository setup inspection warnings. They are emitted only for that live operation;
  they are not configuration warnings and do not have stable warning IDs.

New setup configuration warnings must still use the shared catalogue with a stable ID
and dedicated documentation page, and must evaluate offline when repository facts are
sufficient. When a warning genuinely needs live facts, add it to the catalogue with the
missing fact requirement documented on its page and explain why offline evaluation
cannot decide it.
