# Hooks And Assets

Hooks are PowerShell scripts that ALM4Dataverse runs at fixed points in EXPORT, BUILD,
DEPLOY and IMPORT. Use them for work that isn't a solution component: custom data moves,
organization changes, data migrations, extra build outputs, or checks. Assets are extra
files that BUILD copies into the artifact, including your deployment hooks.

> [!TIP]
> Check the available settings before writing a hook. Configuration data,
> organization settings, source mappings, Code Apps and connection references all have their own
> steps in [guided setup](../setup/automated-setup.md) and commands in the [CLI](../cli/overview.md).
> Most configuration records need a **Configure data** entry, not a hook; see
> [Version configuration data](versioning-configuration-data.md).

See [when a hook is the right choice](../concepts/data-and-migration.md#use-a-hook-only-when-settings-cant-do-the-job)
for the trade-offs, including why large data moves belong elsewhere.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | You need a step that no setting covers. |
| Where is it in setup? | **Configure assets and hooks** |
| Which setting is it? | `hooks` and `assets` |
| Which command? | [`hook`](../cli/hook.md), [`asset`](../cli/asset.md) |
| What should you know first? | Your scripts run with the deployment's administrator access. You maintain and test them. |

## Choose The Hook Point

| You want to... | Use |
| --- | --- |
| Capture simple configuration records into source control | A [configuration data](versioning-configuration-data.md) entry, not a hook |
| Do per-solution work during export, such as extra files for that solution | `postExportSolution` or `parallelExportSolution` |
| Generate or validate files before packing | `preBuild` |
| Inspect or add to the packed artifact | `postBuild` |
| Prepare the target before solutions are imported | `preDeploy` or `preImport` |
| Run custom work between or around individual solution imports and upgrades | `preSolutionImport`, `postSolutionImport` or `postSolutionUpgrade` |
| Move data that needs both old and new schema | `dataMigrations` |
| Run work after upgrades, activation or publish | `afterUpgrade`, `afterActivation` or `afterPublish` |
| Run work before or after declarative configuration data | `beforeData` or `afterData` |
| Run work after SharePoint PnP provisioning and before CMR apps | `afterSharePoint` |
| Run custom data logic or finish setup after import | `postDeploy` |
| Verify application behavior after built-in deployment checks | `postDeployVerification` |
| Give hook scripts explicit dependency order within a stage | Named hook hashtable entries with `name`, `script` and `dependsOn` (see [Deployment dependencies](../setup/deployment-ordering.md)) |

Deployment hooks run in **three** situations: DEPLOY to a target, IMPORT to a
development environment, and BUILD validation against its validation environment.
Write them so they're correct in all three, or detect the target as described below.

## Write The Script

Start from this shape:

```powershell
param([hashtable]$Context)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Write-Host "Running $($Context.HookType) against $env:DATAVERSE_URL"

$recordsPath = Join-Path $PSScriptRoot 'records'
if (-not (Test-Path -LiteralPath $recordsPath)) {
    throw "Expected configuration records at '$recordsPath'."
}

Get-DataverseRecordsFolder -InputPath $recordsPath |
    Set-DataverseRecord -TableName contoso_setting
```

Rules that keep hooks predictable:

- **Fail loudly.** Keep `$ErrorActionPreference = 'Stop'`, throw on unexpected state,
  and check `$LASTEXITCODE` after every native command such as `dotnet`, `npm` or `pac`.
  A hook that writes an error and continues lets a broken deployment report success.
- **Resolve paths from the script.** Use `$PSScriptRoot` or `$Context.BaseDirectory`.
  Deployment hooks run from the build artifact, not from your repository checkout.
- **Make it safe to repeat.** Retries, redeployments, BUILD validation and IMPORT all
  rerun deployment hooks, even when every solution import is skipped. Prefer creating or updating records,
  `-IfExists` deletes and checks for work that's already done. For calls to other systems, see
  [making hooks safe to run twice](../concepts/data-and-migration.md#make-hooks-safe-to-run-twice).
- **Never log secrets.** Don't print whole environment-variable or configuration
  collections, and don't put secret values on a native command line.
- **Guard optional settings.** Under strict mode, test `ContainsKey` before reading an
  optional configuration key.

## Configure In Guided Setup

Open the optional **Configure assets and hooks** step. Select **Assets**
or a hook stage to add, reorder or remove entries. Setup reports a hook that isn't packaged and
blocks Apply until you fix it. A misspelled stage is kept but marked **Unsupported**, because
nothing would run it.

![Assets and hook stages in the editor menu](../setup/screenshots/assets-and-hooks-menu.png)

Assets are repository files or folders copied verbatim into the build artifact. They keep
their repository layout. Choose **Add an asset** to browse the application repository and
select a file or folder. In browser setup, **Upload file** adds a
local file of up to 8 MB. It doesn't overwrite existing files, and it rejects files that
`.gitignore` excludes.

Hook scripts run at fixed lifecycle stages. Select a stage, then choose **Add a script**.
Repository scripts are selected from the same repository browser and must be files. Choose
**Scaffold a hook script** to create a new PowerShell script for the stage and add both the
script and its packaging asset automatically; review the starter before committing.
**Advanced:** if you need a script supplied by the shared ALM4Dataverse repository rather
than your application repository, the `[alm]` option accepts a typed path to it because
those scripts are not shown in the repository browser. See
[hooks](#hook-stages).

![Hook stage menu with script actions](../setup/screenshots/assets-and-hooks-hook-stage.png)

The stage table shows each script's **Skipped without Dataverse** value. Select a script
and choose **Skip when Dataverse is disabled** to mark it with
`skipWhenDataverseDisabled = $true`; choose **Run when Dataverse is disabled** to remove
the marker. Marked scripts are skipped when `requiresDataverse = $false` and run normally
when it is `$true`. Unmarked scripts run in both modes and receive no Dataverse connection
when Dataverse is disabled.

> [!CAUTION]
> Hooks are trusted code that runs with pipeline credentials. Review every script before it
> is committed, and keep secrets out of scripts and assets.

## Register And Package It

A deployment hook needs two entries: the script in its stage, and a folder that contains the script in
the assets. **Scaffold a hook script** in guided setup adds both. From the CLI, add each one. Paths are
relative to the repository root:

```powershell
./alm4d.ps1 hook set postDeploy --path data/settings/import.ps1
./alm4d.ps1 asset add data
```

`hook set` replaces the stage's whole list unless you give `--name`, so repeat `--path` for every script
you want to keep.

<details>
<summary>Config file equivalent</summary>

```powershell
@{
    hooks = @{
        postDeploy = @('data/settings/import.ps1')
    }
    assets = @('data')
}
```

</details>

To run a hook only when Dataverse is available, select the script in guided setup and choose **Skip when
Dataverse is disabled**. The CLI has no option for this.

<details>
<summary>Config file equivalent</summary>

```powershell
hooks = @{
    postDeploy = @(
        @{ path = 'data/settings/import.ps1'; skipWhenDataverseDisabled = $true }
    )
}
```

</details>

Unmarked hooks run regardless of `requiresDataverse`. Marked hooks are still skipped
with a log message when `requiresDataverse = $false` and run normally when it is
`$true`. In a Dataverse-independent repository, hooks receive no default Dataverse
connection or `DATAVERSE_URL`; use environment variables for the values they need.

Export and build hooks run from your source checkout, so registration is enough.
**Deployment hooks run from the artifact**, so their scripts and any files they read
must also be inside a folder listed under **Assets**. A deployment hook that isn't packaged
fails with a missing-file error.

Changes to a deployment hook take effect only in a **new BUILD**. Redeploying an existing
build runs the hook version packaged with that build.

Environment Analysis compares configured deployment hook files between the last
deployed build and the proposed build. It reports added, changed and removed files
without running them, so hook effects remain unassessed.

Unsupported properties and non-Boolean markers fail before any hook runs.

## Hook Stages

| Hook | Run by | When |
| --- | --- | --- |
| `preExport` | EXPORT | Before any solution is exported. |
| `preExportSolution` | EXPORT | Before each solution's package exports begin. |
| `parallelExportSolution` | EXPORT | Started alongside each solution's package exports. EXPORT waits for it before unpacking and comparing that solution. With sequential export, it runs synchronously before the solution is exported. |
| `postExportSolution` | EXPORT | After each solution is unpacked and compared. With parallel export, hooks for different solutions can run concurrently with remaining exports. |
| `postExport` | EXPORT | After all solutions are exported, unpacked and versioned, and after configured `data` entries are exported. |
| `preBuild` | BUILD, IMPORT | Before solutions are packed. |
| `postBuild` | BUILD, IMPORT | After solutions are packed and assets copied. |
| `preDeploy` | DEPLOY, IMPORT, BUILD validation | Before solutions are staged or imported. |
| `preImport` | DEPLOY, IMPORT, BUILD validation | After package preparation and before solutions are staged. |
| `preSolutionImport` | DEPLOY, IMPORT, BUILD validation | Before each solution is staged. Receives `SolutionName` and `SolutionIndex`. |
| `postSolutionImport` | DEPLOY, IMPORT, BUILD validation | After each solution is staged. Receives `SolutionName` and `SolutionIndex`. |
| `postImport` | DEPLOY, IMPORT, BUILD validation | After all solutions are staged and before `dataMigrations`. |
| `dataMigrations` | DEPLOY, IMPORT, BUILD validation | After solutions are staged, before upgrades are applied. Use it to relocate data before columns are removed. |
| `postSolutionUpgrade` | DEPLOY, IMPORT, BUILD validation | After each managed solution upgrade. Receives `SolutionName` and `SolutionIndex`. |
| `afterUpgrade` | DEPLOY, IMPORT, BUILD validation | After managed solution upgrades and before process activation. |
| `afterActivation` | DEPLOY, IMPORT, BUILD validation | After processes are activated and before publishing customizations. |
| `afterPublish` | DEPLOY, IMPORT, BUILD validation | After customizations are published and before Power Pages/code app uploads. |
| `beforeData` | DEPLOY, IMPORT, BUILD validation | After Power Pages/code app uploads and before declarative `data` deployment. |
| `afterData` | DEPLOY, IMPORT, BUILD validation | After declarative `data` upserts/deletions and before SharePoint PnP deployment. |
| `afterSharePoint` | DEPLOY, IMPORT, BUILD validation | After SharePoint PnP deployment and before CMR app deployment. |
| `postDeploy` | DEPLOY, IMPORT, BUILD validation | After customizations are published, processes activated, configured `data`/SharePoint PnP/CMR work completed, and before post-deployment settings. |
| `postDeployVerification` | DEPLOY, IMPORT, BUILD validation | After built-in verification checks and the mandatory managed-identity assertion. A failing verification hook fails deployment verification. |

Hooks run in their resolved order, and a missing or failing hook fails the operation. `IMPORT` runs the build hooks and then the deployment hooks; it does not run export hooks. BUILD validation runs the selected package's deployment hooks, including data migrations, and also runs the baseline package's hooks when a baseline is configured.

> [!CAUTION]
> **Advanced: migration timing.** Multi-solution managed deployments stage imports in
> dependency order and apply upgrades in reverse order after `dataMigrations`. A single
> solution uses `Auto` mode, which may complete its upgrade before this hook. Do not
> assume removed components remain available; design and test a staged migration release
> when the migration requires them.

## What A Hook Can Use

A `postDeployVerification` hook runs after built-in deployment verification. It
receives a restricted context: `HookType`, `BaseDirectory`, `Operation` (`DEPLOY`,
`IMPORT` or `BUILD_VALIDATION`), `TargetEnvironment` (name, URL and cloud),
`BuildIdentity`, `DeploymentId`, `ReceiptPath`, `ArtifactsPath` and
`UseUnmanagedSolutions`. It does not receive `Config` or resolved runtime values,
connection maps or secrets. Paths support the shared `[alm]` root placeholder and
`skipWhenDataverseDisabled` marker. Receipts record whether the hook passed and a
generic failure message; hook console output and exception text are not copied into
receipts. A hook that throws fails verification with a clear "changes applied,
verification failed" outcome; record cleanup or other side effects as repeatable.
See the
[deployment smoke-test example](../config/example-hooks/deployment-smoke-test.md).

Every connected operation signs in before its hooks run. Azure DevOps
`requiresDataverse = $false` deployments and analyses only sign in when an operation
needs an Azure session, such as Key Vault secret loading or infrastructure modules:

| Available | EXPORT | BUILD | DEPLOY | IMPORT |
| --- | --- | --- | --- | --- |
| Default Dataverse connection (`Rnwood.Dataverse.Data.PowerShell` cmdlets work without `-Connection`) | Yes | When BUILD validation is configured | Yes | Yes |
| `$env:DATAVERSE_URL`, the connected environment's URL | Yes | When BUILD validation is configured | Yes | Yes |
| PAC CLI authenticated to that environment | Yes | When BUILD validation is configured | Yes | Yes |
| Azure CLI signed in as the application identity | GitHub and GitLab only | GitHub or GitLab, when BUILD validation is configured | Yes when an Azure session is needed | GitHub and GitLab only |
| Az PowerShell signed in as the application identity | No | No | Yes when `requiresDataverse` is `$true` or an Azure session is needed | No |

Az PowerShell and Azure CLI sessions have no subscription selected. Select one
explicitly if a hook calls subscription-scoped commands. Without BUILD validation, BUILD
build hooks run with no Dataverse or Azure connection. When `requiresDataverse = $false`
the pipeline also runs without a Dataverse connection; mark hooks that need Dataverse
with `skipWhenDataverseDisabled = $true`. On Azure DevOps, a `requiresDataverse = $false`
deployment hook that depends on an Az PowerShell or Azure CLI session must perform its
own sign-in, because the pipeline skips Azure sign-in unless an enabled Key Vault secret
source or infrastructure module operation needs it (and `requiresDataverse = $false`
deployments reject configured infrastructure modules).

Extra PowerShell modules come from [`scriptDependencies`](../setup/runtime-dependencies.md#powershell-modules);
they are installed and version-locked with the build.

### Named Hook Entries

A hook stage list can contain legacy script path strings, legacy hashtables with `path`
and optional `skipWhenDataverseDisabled`, or named hashtables with `name`, `script`,
optional `dependsOn` and optional `skipWhenDataverseDisabled`. Named entries let other steps wait for a
hook. Add one in guided setup under
[**Advanced > Configure deployment order**](../setup/deployment-ordering.md#add-or-edit-named-hook-steps),
or with the CLI:

```powershell
./alm4d.ps1 hook set preImport --name seed-reference --path hooks/seed.ps1
./alm4d.ps1 hook set postDeploy --name verify --path hooks/verify.ps1 `
  --depends-on hook:seed-reference --depends-on phase:contentUploaded
```

<details>
<summary>Config file equivalent</summary>

```powershell
hooks = @{
    preImport = @(
        @{ name = 'seed-reference'; script = 'hooks/seed.ps1' }
    )
    postDeploy = @(
        @{ name = 'verify'; script = 'hooks/verify.ps1'; dependsOn = @('hook:seed-reference', 'phase:contentUploaded') }
    )
}
```

</details>

Named and legacy entries receive the same `-Context`, with `HookType` set to the stage
name. Named entries also receive `StepName`. Legacy strings and named entries without
`dependsOn` run in listed order within a stage; `dependsOn` accepts named hooks plus
item identifiers, phase anchors and collection wildcards such as `data:*`. Dependencies
in earlier stages are already satisfied. Names must be unique across hook stages, and
dependencies cannot cross operation families, point to later stages, or let a hook wait
for an item in its own or a later phase. Per-solution stages (`preSolutionImport`,
`postSolutionImport` and `postSolutionUpgrade`) run for each solution, so they cannot
depend on milestones that complete only after all solutions reach that point.

### Settings And Secrets

Hooks read target-specific values from environment variables. Store them with the
target's other settings:

- **GitHub Actions:** add variables to the GitHub environment (or as repository
  variables) and they're available automatically. Secrets must be selected in the
  action's `secrets-json` input. See [GitHub secrets and variables](../config/github-secrets.md).
- **Azure DevOps:** add variables to the target's `Environment-<name>` variable group.
  Non-secret variables are available automatically; list each secret in the template's
  `secretVariables` parameter. See [variable groups](../config/azdo-environment-variable-group.md#secret-values).
- **GitLab CI:** add environment-scoped project variables for the target environment.
  Non-secret variables are available to jobs that attach that environment; mark secrets as
  masked/protected where GitLab supports it. See [GitLab variables and secrets](../config/gitlab-variables.md).

Azure DevOps exposes variable names in uppercase on the runner. Windows environment
variables are case-insensitive, but read names in uppercase if you also run hooks on
Linux, for example `$env:CONTOSO_API_BASEURL`.

### Identify The Target

`$Context` doesn't say which environment a deployment hook is targeting, or whether it's
running for DEPLOY or BUILD validation. `$Context.UseUnmanagedSolutions` is `$true` only
for IMPORT. When a hook must behave differently per target:

- compare `$env:DATAVERSE_URL` with known URLs, or
- define a variable such as `CONTOSOTARGETNAME` for each target, and read it with a clear failure when it's missing.

```powershell
$targetName = [Environment]::GetEnvironmentVariable('CONTOSOTARGETNAME')
if ([string]::IsNullOrWhiteSpace($targetName)) {
    throw 'Set CONTOSOTARGETNAME in this target''s environment settings.'
}
if ($targetName -eq 'PROD') {
    Write-Host 'Skipping sample data in production.'
    return
}
```

Environment variable names are case-sensitive on Linux. Define and read the exact same
casing for every target, for example uppercase `CONTOSOTARGETNAME`, which also matches
Azure DevOps's uppercase variable names on both Windows and Linux. On Windows the case
does not matter, but a script that works on Windows can fail on Linux if it reads a
different casing from the configured name.

## Hook Context

Each hook script receives a `$Context` parameter containing:

- `HookType`: The type of hook being executed
- `BaseDirectory`: The base directory for the hook (source or artifacts root)
- `Config`: The merged alm-config.psd1 configuration, including shared/fork defaults. Module entries stay unresolved (scope and parameter environment-variable names) so resolved infrastructure values and secrets are not placed in hook context or default hook diagnostic logs.
- Additional context specific to the hook type:
  - **preBuild, postBuild**: `SourceDirectory`, `ArtifactStagingDirectory`
  - **preExport, postExport**: `SourceDirectory`, `ArtifactStagingDirectory`, `TempDirectory`, `EnvironmentName`
  - **preExportSolution, parallelExportSolution, postExportSolution**: the export context above, plus `SolutionName`, `SolutionConfig`, and `SolutionIndex`
  - Per-solution hooks also receive a cloned `Connection`. In parallel export mode, the hook worker sets that clone as its default connection for the duration of the hook, so existing Dataverse commands resolve to the right client. Hooks can also pass `$Context.Connection` explicitly. Parallel hooks receive the shared `OperationBudget` and `CancellationToken`.
  - `postExportSolution` hook output is collected by solution in `SolutionHookResults` and passed to the `postExport` hook.
  - `parallelExportSolution` hook output is collected by solution in `ParallelExportSolutionHookResults` and passed to the `postExport` hook.
  - **preDeploy, preImport, preSolutionImport, postSolutionImport, postImport, dataMigrations, postSolutionUpgrade, afterUpgrade, afterActivation, afterPublish, beforeData, afterData, afterSharePoint, postDeploy**: `ArtifactsPath`, `UseUnmanagedSolutions`. The switch is true for IMPORT, which forces unmanaged packages; DEPLOY and BUILD validation leave it false, even when a solution is configured with `deployUnmanaged`.
  - **preSolutionImport, postSolutionImport, postSolutionUpgrade** additionally receive `SolutionName` and `SolutionIndex` (one-based configured solution order).
  - **postDeployVerification**: the restricted deployment context `HookType`, `BaseDirectory`, `Operation`, `TargetEnvironment`, `BuildIdentity`, `DeploymentId`, `ReceiptPath`, `ArtifactsPath` and `UseUnmanagedSolutions` (plus `StepName` for a named entry). It does not include `Config`, resolved runtime values, connection maps or secrets, and receipts store only a generic failure message rather than hook exception text.
  - Named hashtable hook entries additionally receive `StepName` with their configured `name`. `HookType` remains the stage name for both legacy and named entries.

Per-solution hooks for different solutions may run concurrently when `export.parallel` is enabled. `parallelExportSolution` also runs concurrently with package exports for the same solution; EXPORT waits for it before unpacking. Keep hook side effects solution-scoped and use the provided `OperationBudget` for Dataverse operations. Hooks listed for a single phase run in their configured order; solution-to-solution completion order is not guaranteed. With sequential exports, all per-solution hooks run synchronously.

## Assets

Extra folders or files to include in build artifacts. Without Terraform modules,
assets are copied verbatim. With Terraform modules configured, BUILD excludes
Terraform state files and `.terraform` directories from assets and automatically
packaged `data` folders. Assets inside a Terraform module path also omit `.git`, `.aws`
and `.azure` directories and files that look like Terraform variables or saved plans
(`*.tfvars`, `*.tfvars.json`, `tfplan`, `*.tfplan`), environment files (`.env`,
`.env.*`, `.npmrc`, `.terraformrc`, `terraform.rc`), credentials or service-account
files (`credentials*`, `serviceaccount.json`, names containing `privatekey`,
`clientsecret` or their separator variants), key and certificate extensions (`.pem`,
`.key`, `.pfx`, `.p12`, `.p8`, `.jks`, `.crt`, `.cer`, `.der`, `.cert`) and SSH private
keys (`id_rsa`, `id_ecdsa`, `id_ed25519` with an optional suffix). State files match
names containing `tfstate` such as `terraform.tfstate` and backups. Other asset contents
are copied as-is. This filename filtering is not secret-content detection; never place
secrets in assets.

```powershell
assets = @(
    'config',
    'documentation'
)
```

Paths are relative to the repository root and retain that layout inside the artifact.
Every listed path must exist or the build fails. Folders configured in
[`data`](versioning-configuration-data.md) are packaged automatically and do not need an `assets`
entry; listing a parent folder such as `data` still works and is not copied twice.

> [!IMPORTANT]
> Include every application-owned deployment hook and its supporting files in `assets`.
> Listing a hook does not automatically package its script. Do not include credentials
> or environment-specific secrets in assets. Also exclude Terraform variable
> files and saved plans. When Terraform modules are configured, BUILD omits files whose
> names contain `tfstate` and `.terraform` directories, even if explicitly
> listed as assets or found in automatically packaged data folders. Without
> Terraform modules, assets and data folders are not filtered. This filename filtering is
> not secret-content detection; keep sensitive files out of all packaged paths.

## Test A Hook

1. **Check the syntax.** Open the script in an editor with PowerShell support or run a
   PowerShell syntax check before testing.
2. **Run it locally against a non-production environment.** Run these commands from your
   application repository root with an ALM4Dataverse checkout beside it (for this example,
   `../ALM4Dataverse`), and sign in first with `az login` or set the `AZURE_*` variables
   for a non-production application identity. Install dependencies from the shared
   checkout, connect, then call the hook with a context like the one the pipeline
   supplies:

   ```powershell
   $almRoot = (Resolve-Path '../ALM4Dataverse').Path
   & "$almRoot/pipelines/scripts/installdependencies.ps1"
   & "$almRoot/pipelines/scripts/connect.ps1" -Url 'https://contoso-dev.crm.dynamics.com'

   $config = Import-PowerShellDataFile ./alm-config.psd1
   & ./data/settings/import.ps1 -Context @{
       HookType              = 'postDeploy'
       BaseDirectory         = (Get-Location).Path
       Config                = $config
       ArtifactsPath         = (Get-Location).Path
       UseUnmanagedSolutions = $false
   }
   ```

   The local `Config` is your unmerged file; the pipeline passes it merged with the
   shared defaults. Infrastructure module entries remain unresolved in `$Context.Config`;
   read resolved parameter values from their configured environment variables instead of
   expecting them in the configuration object or hook logs.
3. **Run it twice.** The second run should succeed and change nothing unexpected.
4. **Exercise it through the pipeline.** Run IMPORT on a development branch, or BUILD with
   validation enabled, before deploying to a shared target.

For local BUILD and DEPLOY runs of the full scripts, see
[direct PowerShell usage](../config/direct-powershell.md).

### Test hooks automatically with Pester

The local run above proves one execution against one environment. For hooks whose
logic matters — transformations, migrations, external calls — add automated tests so a
refactor or module upgrade can't change behavior silently:

1. **Structure the hook for testability.** Define functions for the logic and keep the
   top-level call thin: run the entry point only when `$Context` is supplied, so tests
   can load the functions without executing the hook:

   ```powershell
   param([hashtable]$Context)

   function Update-RecordStatus {
       param($Record, [string]$Status)
       # transform and upsert logic
   }

   if ($Context) {
       Update-RecordStatus -Record $Context.Record -Status 'Ready'
   }
   ```

2. **Dot-source and mock the boundary.** In a `*.Tests.ps1` file beside the hook, load
   the script without a context, mock the Dataverse cmdlets or wrapper functions the
   hook calls, and assert on behavior and outcomes — not on internal call order:

   ```powershell
   BeforeAll {
       . ./set-record-status.ps1
       Mock Update-DataverseRecord { }
   }

   It 'marks the record ready' {
       Update-RecordStatus -Record @{ id = '1' } -Status 'Ready'
       Should -Invoke Update-DataverseRecord -Times 1 -Exactly
   }
   ```

3. **Run tests in the pull request.** `Invoke-Pester` locally and as a CI step (for
   example from a mapped `buildCommand` or a platform test step) so hook changes are
   gated like application code. Keep the manual local run above as the integration
   check against a real non-production environment — mocked tests prove your logic,
   not Dataverse.

See [testing](../concepts/testing.md) for where these tests fit beside plug-in unit tests, BUILD
validation and acceptance testing.

## Debug A Failing Hook

- The log shows each hook's script path as it starts. Find the first error after it.
- A missing script in DEPLOY usually means the folder isn't in `assets`, or the build
  predates the hook. Rebuild after fixing.
- A hook that works in DEPLOY but not BUILD validation is reading a setting that only
  the DEPLOY target has. Add the setting to the validation environment too.
- A hook that changed data before failing leaves those changes in place. Check the
  target state before retrying.

## Share Hooks Across Applications

A shared fork of ALM4Dataverse can provide hooks for every application repository that uses it. Reference
them with the `[alm]` placeholder, for example `'[alm]/custom-hooks/audit.ps1'`, and add
them to the fork's `alm-config-defaults.psd1`. Keep shared hooks outside maintainer-only
entries that are omitted from build artifacts, such as `cli`, `docs`, `setup`, `tests`,
`tools` and `scripts`. See
[updating and customizing](updating.md#choose-the-smallest-extension-point).

## Examples

- [Advanced data import and export with hooks](../config/example-hooks/data-import-export.md): hook-based configuration-data moves when the `data` setting is not enough.
