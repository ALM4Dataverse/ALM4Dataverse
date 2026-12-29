# Configuration Warnings

Guided setup and BUILD report configuration warnings from one shared rule catalogue
implemented in
[`pipelines/scripts/configuration-diagnostics.ps1`](../../pipelines/scripts/configuration-diagnostics.ps1).
Each warning has a stable `ALM-NNN` ID and its own page. BUILD log warnings link directly
to that page. For where these warnings fit beside other checks, see
[Quality And Validation](../usage/quality-and-validation.md).

Warnings are **advisory by default**: they do not fail a build unless you promote their ID
to an error, as described under
[escalating warnings to errors](#escalating-warnings-to-errors). Invalid selections that
make a run fail are validation errors handled by the normal runtime checks, not warnings.

## What Assesses A Warning

The **Assessed by** column tells you where a warning can appear:

- **BUILD and setup:** both can decide the rule from configuration, checked-in solution
  files, or project files. BUILD never needs a Dataverse or Git platform connection for
  these rules.
- **Guided setup (live):** the rule needs live Dataverse, Entra ID, GitHub, Azure DevOps
  or GitLab facts. Guided setup can check it while it has that connection; BUILD reports the
  rule as not assessed instead of guessing. Each page explains what offline evidence is
  missing.
- **BUILD:** the rule checks project files during BUILD. Guided setup validates the
  matching configuration itself, but project compliance warnings are reported by BUILD.

```mermaid
flowchart TD
    W["A warning ALM-NNN appears"] --> Q{"Is the reported configuration<br/>intentional and accepted?"}
    Q -->|"No"| F["Fix the cause using the<br/>warning page"]
    Q -->|"Yes"| S["Suppress it narrowly<br/>with a justification"]
    W --> E{"Must this check block BUILD?"}
    E -->|"Yes"| X["Treat it as an error-level warning"]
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
| ALM-001 | A solution component has no mapped source code in the solution configuration. | BUILD and setup | [Solution component has no mapped source code](warnings/alm-001-unmapped-solution-component.md) |
| ALM-002 | A configuration key or hook stage is not recognized and has no effect. | BUILD and setup | [Configuration setting is not recognized](warnings/alm-002-unsupported-configuration-setting.md) |
| ALM-003 | A tool or package version differs from the shared default or is not pinned. | BUILD and setup | [Tool or package version differs from the shared default](warnings/alm-003-runtime-dependency-advisory.md) |
| ALM-004 | No solution is selected while Dataverse deployment is required. | BUILD and setup | [No solution selected for Dataverse deployment](warnings/alm-004-missing-dataverse-solution.md) |
| ALM-005 | A solution contains managed identities but the solution has no managed identity configuration. | BUILD and setup | [Solution managed identities are not configured](warnings/alm-005-managed-identity-setting-missing.md) |
| ALM-006 | The configuration excludes managed identities that are still in the solution. | BUILD and setup | [Managed identities in the solution are excluded by configuration](warnings/alm-006-managed-identity-assertion-failed.md) |
| ALM-007 | A managed identity entry has no name. | BUILD and setup | [Managed identity entry has no name](warnings/alm-007-managed-identity-name-missing.md) |
| ALM-008 | A managed identity uses one fixed application ID in every environment. | BUILD and setup | [One managed identity is shared across environments](warnings/alm-008-managed-identity-shared-application-id.md) |
| ALM-009 | A managed identity application ID is not a GUID or a single placeholder. | BUILD and setup | [Managed identity application ID is invalid](warnings/alm-009-managed-identity-application-id-invalid.md) |
| ALM-010 | The federated credential check is set to error without a certificate. | BUILD and setup | [Managed identity credential check requires a certificate](warnings/alm-010-managed-identity-error-check-without-certificate.md) |
| ALM-011 | A configured managed identity is not in the exported solution. | BUILD and setup | [Configured managed identity is not in the solution](warnings/alm-011-managed-identity-record-missing.md) |
| ALM-012 | A managed identity is not linked to its configured component in the solution. | BUILD and setup | [Managed identity is not linked to its component](warnings/alm-012-managed-identity-component-unbound.md) |
| ALM-013 | A managed identity is also linked to a plug-in assembly with the same name. | BUILD and setup | [Managed identity is also linked to a plug-in assembly](warnings/alm-013-managed-identity-assembly-binding.md) |
| ALM-014 | A solution contains a managed identity with no configuration entry. | BUILD and setup | [Solution managed identity has no configuration entry](warnings/alm-014-managed-identity-record-unconfigured.md) |
| ALM-015 | Managed identities are configured but the solution source folder is missing. | BUILD and setup | [Managed identity solution source is missing](warnings/alm-015-managed-identity-source-missing.md) |
| ALM-016 | A managed identity variable required by an environment is not set there. | Guided setup (live) | [Managed identity variable is not set for an environment](warnings/alm-016-managed-identity-environment-variable.md) |
| ALM-017 | A Copilot Managed Runtime app has no exported source metadata file. | BUILD and setup | [Copilot Managed Runtime app source metadata is missing](warnings/alm-017-cmr-source-metadata-missing.md) |
| ALM-018 | A Copilot Managed Runtime app source metadata file cannot be read as JSON. | BUILD and setup | [Copilot Managed Runtime app source metadata cannot be read](warnings/alm-018-cmr-source-metadata-unreadable.md) |
| ALM-019 | A Copilot Managed Runtime app configuration file listed in configuration is missing. | BUILD and setup | [Copilot Managed Runtime app configuration file is missing](warnings/alm-019-cmr-configuration-file-missing.md) |
| ALM-020 | UI tests are enabled without test account slots. | BUILD and setup | [UI tests have no test account slots](warnings/alm-020-playwright-no-account-slots.md) |
| ALM-021 | UI tests are enabled but no environments are selected. | BUILD and setup | [UI tests have no selected environments](warnings/alm-021-playwright-no-environments.md) |
| ALM-022 | The UI test folder path is absolute or contains parent segments. | BUILD and setup | [UI test folder path is invalid](warnings/alm-022-playwright-invalid-path.md) |
| ALM-023 | The configured UI test folder does not exist. | BUILD and setup | [UI test folder does not exist](warnings/alm-023-playwright-folder-missing.md) |
| ALM-024 | The UI test folder has no package.json. | BUILD and setup | [UI test project has no package.json](warnings/alm-024-playwright-package-missing.md) |
| ALM-025 | UI tests are enabled without selected run stages. | BUILD and setup | [UI tests have no stages selected](warnings/alm-025-playwright-no-stages.md) |
| ALM-026 | A UI test environment is missing account values for a slot. | Guided setup (live) | [UI test environment is missing account values](warnings/alm-026-playwright-environment-account-value-missing.md) |
| ALM-027 | Security assignments exclude every environment with the `*` pattern. | BUILD and setup | [Security assignments apply to no environments](warnings/alm-027-security-assignment-global-exclusion.md) |
| ALM-028 | A security assignment targets a system-managed team. | BUILD and setup | [Security assignment targets a system team](warnings/alm-028-security-assignment-system-managed-team.md) |
| ALM-029 | A Replace security role rule removes other direct roles. | BUILD and setup | [Security assignment removes other roles](warnings/alm-029-security-assignment-replace-mode.md) |
| ALM-030 | A repository variables file uses the current branch. | BUILD and setup | [Environment values file points at the current branch](warnings/alm-030-environment-values-current-branch.md) |
| ALM-031 | A repository variables file is on a different branch than publication. | Guided setup (live) | [Environment values file is on a different branch than publication](warnings/alm-031-environment-values-publication-branch-mismatch.md) |
| ALM-032 | Required environment values are missing for a target environment. | Guided setup (live) | [Required environment value is missing](warnings/alm-032-runtime-values-missing.md) |
| ALM-033 | Guided setup could not check environment value requirements. | Guided setup (live) | [Environment values could not be checked](warnings/alm-033-runtime-values-not-assessed.md) |
| ALM-034 | Branch protection blocks direct exports or deployments. | Guided setup (live) | [Branch protection blocks direct updates](warnings/alm-034-branch-protection-requires-pull-requests.md) |
| ALM-035 | One deployment identity is shared across environments. | Guided setup (live) | [One deployment identity is shared across environments](warnings/alm-035-environment-identity-shared.md) |
| ALM-036 | A deployment service principal uses a client secret instead of WIF. | Guided setup (live) | [Deployment service principal uses a client secret](warnings/alm-036-environment-identity-client-secret.md) |
| ALM-037 | The service account eligibility was not confirmed. | Guided setup (live) | [Service account eligibility was not confirmed](warnings/alm-037-service-account-validation.md) |
| ALM-038 | A federated credential could not be added or verified. | Guided setup (live) | [Federated credential could not be added or verified](warnings/alm-038-federated-credential-setup.md) |
| ALM-039 | `alm-config-defaults.psd1` could not be read from the selected shared repository version. | Guided setup | [Shared dependency defaults are unavailable](warnings/alm-039-shared-dependency-defaults-unavailable.md) |
| ALM-040 | A JavaScript web resource in a solution has no mapped source code. | BUILD and setup | [JavaScript web resource has no mapped source code](warnings/alm-040-unmapped-javascript-web-resource.md) |
| ALM-041 | An HTML web resource in a solution has no mapped source code. | BUILD and setup | [HTML web resource has no mapped source code](warnings/alm-041-unmapped-html-web-resource.md) |
| ALM-042 | An environment variable has no input or validation settings. | BUILD and setup | [Environment variable has no input or validation settings](warnings/alm-042-environment-variable-definition-metadata-missing.md) |
| ALM-043 | A solution stores an environment-specific environment variable value. | BUILD and setup | [Environment variable includes an environment-specific value](warnings/alm-043-environment-variable-current-value-included.md) |
| ALM-044 | Settings that need Dataverse are configured while Dataverse is disabled. | BUILD and setup | [Settings that need Dataverse are configured while Dataverse is disabled](warnings/alm-044-dataverse-dependent-settings-with-dataverse-disabled.md) |
| ALM-100 | An npm project is missing required analysis packages. | BUILD | [npm project is missing required analysis packages](warnings/alm-100-static-analysis-npm-dependency-missing.md) |
| ALM-101 | An npm project has no usable lint script. | BUILD | [npm project has no lint script](warnings/alm-101-static-analysis-npm-lint-script-missing.md) |
| ALM-102 | An npm project has no ESLint configuration file. | BUILD | [npm project has no ESLint configuration](warnings/alm-102-static-analysis-eslint-config-missing.md) |
| ALM-103 | An npm project ESLint configuration does not use the recommended preset. | BUILD | [ESLint configuration does not use the recommended preset](warnings/alm-103-static-analysis-eslint-preset-not-imported.md) |
| ALM-104 | A detected npm project has an unreadable package.json. | BUILD | [package.json cannot be read](warnings/alm-104-static-analysis-invalid-package-json.md) |
| ALM-105 | A .NET project is missing required analyzer packages. | BUILD | [.NET project is missing required analyzer packages](warnings/alm-105-static-analysis-dotnet-analyzer-package-missing.md) |
| ALM-106 | A .NET project file cannot be read as MSBuild XML. | BUILD | [Project file cannot be read](warnings/alm-106-static-analysis-invalid-project-file.md) |
| ALM-107 | A legacy NuGet packages.config cannot be read as XML. | BUILD | [Legacy packages.config cannot be read](warnings/alm-107-static-analysis-invalid-packages-config.md) |
| ALM-108 | A .NET project disables .NET analyzers. | BUILD | [.NET analyzers are disabled](warnings/alm-108-static-analysis-dotnet-analyzers-disabled.md) |
| ALM-109 | A .NET project does not enable .NET analyzers for its target framework. | BUILD | [.NET analyzers are not enabled](warnings/alm-109-static-analysis-dotnet-enable-analyzers-missing.md) |
| ALM-110 | A .NET project uses an analysis mode below the recommended baseline. | BUILD | [.NET analysis mode is too low](warnings/alm-110-static-analysis-dotnet-analysis-mode-insufficient.md) |
| ALM-111 | A .NET project does not set an accepted analysis mode. | BUILD | [.NET analysis mode is not set](warnings/alm-111-static-analysis-dotnet-analysis-mode-missing.md) |
| ALM-112 | A .NET project uses an analysis level below the recommended baseline. | BUILD | [.NET analysis level is too low](warnings/alm-112-static-analysis-dotnet-analysis-level-insufficient.md) |
| ALM-113 | A legacy .NET Framework project does not set its analysis level. | BUILD | [Legacy .NET project analysis level is not set](warnings/alm-113-static-analysis-legacy-analysis-level-missing.md) |
| ALM-114 | A legacy .NET Framework project is missing the legacy analyzer package. | BUILD | [Legacy .NET project is missing analyzer packages](warnings/alm-114-static-analysis-legacy-analyzer-package-missing.md) |
| ALM-115 | An npm project has no detected tests. | BUILD and setup | [npm project has no tests](warnings/alm-115-npm-project-tests-missing.md) |
| ALM-116 | A .NET project has no detected tests. | BUILD and setup | [.NET project has no tests](warnings/alm-116-dotnet-project-tests-missing.md) |
| ALM-117 | A detected technology has no enabled dependency update configuration. | BUILD and setup | [Dependency updates are not configured](warnings/alm-117-dependency-update-configuration-missing.md) |
| ALM-118 | Package Deployer is enabled but a BUILD or DEPLOY runner is not Windows or cannot be confirmed as Windows. | BUILD and setup | [Package Deployer needs a Windows runner](warnings/alm-118-package-deployer-runner.md) |
| ALM-119 | Package Deployer is enabled with a setting it does not support or a setting that limits deployment. | BUILD and setup | [Package Deployer is enabled with settings it does not support](warnings/alm-119-package-deployer-limitation.md) |

Static analysis warnings (`ALM-100` to `ALM-114`) report recommended project analysis configuration for detected npm and .NET projects. See [recommended static analysis](../setup/static-analysis.md) for how the packages, defaults and checks fit together. BUILD assesses them from checked-in project files; guided setup validates the `staticAnalysis` configuration itself. They can be suppressed or escalated like any other configuration warning.

Project diagnostics (`ALM-115` to `ALM-117`) report npm and .NET projects without
detected tests and detected technologies without enabled Dependabot or Renovate
updates. BUILD and guided setup both assess them from checked-in repository files
using the same project discovery and `staticAnalysis.exclude` patterns. They are
advisory heuristics and can be suppressed or escalated like any other configuration
warning.

## Suppressing warnings

Suppress a warning to hide a finding you've accepted while keeping the reason with the repository. In
guided setup, open **Advanced > Warning suppressions** and choose **Add a warning suppression**. From the
CLI:

```powershell
./alm4d.ps1 warning add ALM-001 --scope solutions/ContosoApp `
  --reason 'Code App source is maintained in another repository.'
```

Both write `warningSuppressions` in `alm-config.psd1`:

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

You can make a rule block BUILD for a repository. In **Advanced > Warning suppressions**, choose **Add an
error-level warning**, or use the CLI:

```powershell
./alm4d.ps1 warning error add ALM-007
```

Both write the IDs to `warningErrors`:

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
