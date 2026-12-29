# Running The Scripts Directly

The generated workflows and pipelines call these PowerShell scripts for you. Read this page only if you're building
your own automation around them or investigating a problem on your computer.

> [!NOTE]
> Direct scripts are building blocks for advanced automation. Prefer the generated workflows
> for authentication, artifacts, tagging, and promotion. Direct scripts do **not** create
> CI runs, GitHub and GitLab Releases, deployment gates, or source commits.

Use PowerShell 7 with Git and a .NET SDK compatible with the selected PAC tool (dependency installation installs .NET 10 under `~/.alm4dataverse/tools/dotnet-10` when it is missing), access to the PowerShell Gallery/NuGet feeds, and trusted scripts. The installer uses the current directory for configuration and any lock file. Authenticate non-interactively before connected operations; `connect.ps1` uses `DefaultAzureCredential`, confirms access with `WhoAmI`, and initializes PAC authentication.

To run a read-only environment comparison, first connect to the target, then provide
the last deployed BUILD artifact (when available) and the proposed BUILD artifact:

```powershell
& './alm/pipelines/scripts/connect.ps1' -Url $environmentUrl
$env:ALM_ENVIRONMENT_NAME = 'TEST'
& './alm/pipelines/scripts/analyze-environment.ps1' `
    -CandidateArtifactsPath './candidate-artifacts' `
    -EnvironmentName $env:ALM_ENVIRONMENT_NAME `
    -BaselineBuildId '1234' `
    -CandidateBuildId '5678' `
    -ReportPath './environment-analysis-report.json'
```

Omit `BaselineArtifactsPath` when no successful deployment baseline exists; the
report then records `NoDeploymentRecorded` and does not claim that drift was assessed.
`BaselineBuildId`, `CandidateBuildId`, and `BaselineState` identify resolved runs in
generated workflows. Candidate and baseline `alm-config.psd1` files are merged with
their artifact shared defaults before analysis, so inherited fork configuration,
hooks and settings are included. Solution packages are selected like DEPLOY using
each solution's `deployUnmanaged` setting; pass `-UseUnmanagedSolutions` to force
unmanaged packages for direct analysis runs. The report has separate `Drift` and `DeploymentImpact` sections.
Drift contains directly observed findings (installed solution versions, comparable
root-component differences, and active unmanaged layers). Deployment impact lists
exact comparable root-component additions/removals and declarative data record
creates, updates, deletes, and deactivations. Data matching follows configured
`matchOn` rules; the report lists record identity keys and changed column names,
not other record values. Where the target row has a Dataverse ID, the report links to
that record. It compares configured deployment hook files without executing them and
does not write records.

The report builds its component-type catalog from Dataverse metadata and includes
types found in solution manifests even when Dataverse has no catalog entry for
them. It compares package identities by component type plus object ID, falling
back to type plus schema name when the ID is absent. The report separates package
identity coverage from live-target comparison coverage. Managed live comparison
requires object IDs; where a component type lacks them, live additions/removals
for that type are suppressed and the entries are marked as not compared against
the target rather than implying full coverage. The component mapping inventory
shows per-entry identity, table/name-column enrichment, and target comparison
status. Optional `msdyn_solutioncomponentsummary` and
`msdyn_solutioncomponentcountsummary` rows enrich mappings when available, but
missing rows do not prevent generic identity comparison. If one of those optional
reads fails, the analyzer warns and continues without that enrichment. The analyzer also reads
`solutioncomponentdefinition` for its component-type-to-table definitions and
matches a component type to entity metadata when both its label and
`ObjectTypeCode` identify the same table. For example, component type 300
(`Canvas App`) maps to the `canvasapp` table, whose primary ID and name columns
come from `EntityMetadata`.

The report also marks solution component updates as unassessed when changed
package files cannot be mapped reliably to individual components. The **Unmanaged
component cleanup preview** section plans, for each candidate solution, which target
components are absent from the candidate package and what `Remove` and `Delete` would
do. It shows implied table children, shared-solution, dependency and managed-layer
blockers, unassessable types, and never imports or changes Dataverse. It uses the same
live component mapping and safe delete-primitive resolution as deployment. When mapping
paths and package metadata identify one existing manifest component, it reports
that package component as updated without claiming to simulate an import. Its
`UnsupportedComponentTypes` section lists observed solution component types whose
identity or update comparison is incomplete. `UnsupportedConfiguredComponents`
also inventories CMR apps, process ownership and activation, customization
publishing, solution import decisions, infrastructure module parameter values,
managed identity replacement, configured assets, code apps/sites, Power Pages sites,
deployment hooks, settings, Package Deployer preview lifecycle behavior and data
features not yet compared.
Configured lookups are resolved with `lookupColumns` keys rather than compared by
environment-specific record IDs. File and image columns are compared by content
hashes; neither data nor file contents are included in the report. Ambiguous data
matches, unavailable content, and dynamic scriptblocks or custom parameters are
reported as unassessed rather than guessed.
GitHub Actions, Azure DevOps and GitLab CI all render a Markdown report in the job summary, including record-level
impact and the unsupported inventory; the full JSON report remains a pipeline
artifact. Package-file differences are advisory because exports can contain
environment-specific metadata. The analyzer never imports, publishes, or writes
Dataverse; export and query failures stop the run rather than producing a
success-shaped report.

| Script | Parameters | Working directory and effect |
| --- | --- | --- |
| [installdependencies.ps1](../../pipelines/scripts/installdependencies.ps1) | `ForBuild`, `ForPlaywrightTests`, `InfrastructureOnly` and `SkipPacInstall` (switches, off by default) | Application or artifact root; installs/imports configured modules, downloads configured NuGet libraries and installs PAC, honoring `scriptDependencies.lock.json` when present. Pass `-ForBuild` before BUILD or IMPORT; it ensures configured Node.js when a solution has `codeApps` or `codeSites`, and installs `cmrNodeVersion` whenever CMR apps are configured. `-ForPlaywrightTests` installs the configured Node.js runtime when Playwright tests are enabled. `-InfrastructureOnly` installs configured infrastructure and Fabric CLIs only. `-SkipPacInstall` skips PAC installation when the Package Deployer host already provides PAC. On Windows, `usePackageDeployer = $true` uses the PAC MSI launcher; other repositories use the .NET tool path. |
| [connect.ps1](../../pipelines/scripts/connect.ps1) | `Url` (required string) | Authenticates to the supplied Dataverse URL using the process's Azure identity. |
| [build.ps1](../../pipelines/scripts/build.ps1) | `SourceDirectory`, `ArtifactStagingDirectory` (required strings); `SkipVersionCollisionGuard`, `SkipPackageDeployer` (switches, off by default) | Application root; reports repository-only configuration warnings from checked-in solution files, packs both solution types, builds configured Code Apps and CMR apps, runs checker/build hooks, copies assets, snapshots shared runtime files (excluding `.git`, maintainer-only docs/setup/tests/tools/CLI and, in Git checkouts, Git-ignored files), writes dependency lock, and when `usePackageDeployer` is enabled saves bundled modules and builds or updates `ALM4Dataverse.PackageDeployer.pdpkg.zip`. `SkipVersionCollisionGuard` skips the remote content claim for temporary IMPORT builds. `SkipPackageDeployer` skips Package Deployer generation and recipient files even when `usePackageDeployer` is enabled; IMPORT uses it because IMPORT never uses Package Deployer. BUILD stops with a clear Windows requirement when Package Deployer generation is requested on another platform. It also writes `Deploy-Package.ps1`, `deployment-context.example.json` and `DEPLOY.md` beside the package, listing the exact connection references, environment variables and feature values required by that build. No validation-environment deployment on its own. |
| [export.ps1](../../pipelines/scripts/export.ps1) | `SourceDirectory`, `ArtifactStagingDirectory`, `BranchName` (required); `TempDirectory`; `EnvironmentName` (default `Unknown`); `DefaultBranchName` (optional); `PassThru` (switch, off) | Application root; exports solutions and configured platform-managed CMR apps, and updates source and Dataverse versions. `BranchName` is the exact source branch; `DefaultBranchName` identifies the repository default branch for the default-version warning and otherwise resolves from `origin/HEAD`. `TempDirectory` defaults to a unique directory created under the operating system temp path and removed when export finishes; pass a path to override it and keep that directory. `EnvironmentName` is a label, not authentication. `PassThru` additionally returns elapsed seconds and package timings; it does not disable source or version updates. |
| [analyze-environment.ps1](../../pipelines/scripts/analyze-environment.ps1) | `CandidateArtifactsPath`, `EnvironmentName` (required); `BaselineArtifactsPath`, `BaselineBuildId`, `CandidateBuildId`, `BaselineState`, `ReportPath`, `UseUnmanagedSolutions` (switch, off by default) | Read-only comparison of packaged solutions and configured data with a connected Dataverse environment, plus a read-only stale unmanaged component cleanup preview, plan-only infrastructure assessment and SharePoint template inventory. Uses merged candidate/baseline configuration and selects managed or unmanaged packages like DEPLOY (`UseUnmanagedSolutions` forces unmanaged for direct runs). The proposed build is required; the last deployed build is optional. Requires read access to solutions, components, component layers and configured data tables, permission to export configured solutions, and suitable Azure permissions for configured infrastructure scopes; writes JSON and Markdown reports beside the selected report path. |
| [resolve-azdo-environment-analysis.ps1](../../pipelines/scripts/resolve-azdo-environment-analysis.ps1) | `BuildPipelineName`, `BranchName`, `EnvironmentName`, `OutputRoot`, `RepositoryPath` (required) | Azure DevOps comparison-workflow helper; uses read APIs and the checked-out repository's deployed pointer to download the proposed build and optional last deployed build artifacts. It does not change remote refs. |
| [deploy.ps1](../../pipelines/scripts/deploy.ps1) | `ArtifactsPath` (required); `UseUnmanagedSolutions` (switch, off by default); `Operation` (`DEPLOY` default, `IMPORT` or `BUILD_VALIDATION`) | Artifact root; imports, upgrades, activates processes, publishes, preflights and cleans stale unmanaged components according to each solution's `unmanagedCleanup` (`Remove` default or `Delete`) with verification and an artifact cleanup report, deploys configured CMR apps in artifact or source mode, applies configured security assignments unless the environment is excluded, and runs deployment hooks. When `usePackageDeployer` is enabled for managed `DEPLOY` or `BUILD_VALIDATION` operations, invokes `pac package deploy` with the artifact package and runs the script sequence inside it; unmanaged deployment and `IMPORT` use the script path, and package deployment stops with a clear Windows requirement on other platforms. `Operation` sets the assurance receipt and verification-hook context; only `DEPLOY` runs opt-in backup checkpoints. |
| [import.ps1](../../pipelines/scripts/import.ps1) | `SourceDirectory`, `ArtifactStagingDirectory` (required strings) | Application root; builds and deploys unmanaged. Already requires a connection. Skips version claims and Package Deployer package generation even when `usePackageDeployer` is enabled, so IMPORT always uses the script deployment path and does not require Windows for Package Deployer. |
| [resolvedependencycache.ps1](../../pipelines/scripts/resolvedependencycache.ps1) | `BaseDirectory` (default `.`); `AlmScriptsRoot` (default script directory) | Emits `module_cache_enabled`, `module_cache_key`, `pac_cache_enabled`, `pac_cache_key` for GitHub caching. |

For a local build, run from your application checkout with the ALM4Dataverse checkout next to it:

```powershell
$almRoot = (Resolve-Path '../ALM4Dataverse').Path
$sourceRoot = (Get-Location).Path
$artifactRoot = Join-Path ([IO.Path]::GetTempPath()) 'contoso-artifacts'
New-Item -ItemType Directory -Path $artifactRoot -Force | Out-Null

& "$almRoot/pipelines/scripts/installdependencies.ps1" -ForBuild
& "$almRoot/pipelines/scripts/build.ps1" -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot
```

For direct EXPORT calls, connect to the development environment first and pass
the exact branch name. Supply the repository default branch when known; otherwise
EXPORT resolves it from `origin/HEAD` for the default-version warning.

```powershell
$exportArtifacts = Join-Path ([IO.Path]::GetTempPath()) 'contoso-export-artifacts'
$exportTemp = Join-Path ([IO.Path]::GetTempPath()) 'contoso-export-temp'
New-Item -ItemType Directory -Path $exportArtifacts, $exportTemp -Force | Out-Null

& "$almRoot/pipelines/scripts/export.ps1" `
    -SourceDirectory $sourceRoot `
    -ArtifactStagingDirectory $exportArtifacts `
    -TempDirectory $exportTemp `
    -BranchName 'feature/customer-import' `
    -DefaultBranchName 'main' `
    -EnvironmentName 'Development'
```

Use a fresh artifact directory for each build. If checker rules or custom hooks require
a connection, establish one first.

> [!CAUTION]
> The local deployment example below changes Dataverse. Confirm the target and use
> the **artifact's own** scripts and dependency lock.

```powershell
Push-Location $artifactRoot
try {
    & './alm/pipelines/scripts/installdependencies.ps1'
    & './alm/pipelines/scripts/connect.ps1' -Url $env:DATAVERSE_URL
    & './alm/pipelines/scripts/deploy.ps1' -ArtifactsPath '.'
}
finally {
    Pop-Location
}
```

Supply service-account, connection-reference, and environment-variable values to the process beforehand. Never put secrets into source-controlled commands or commit build output containing sensitive hook data.
