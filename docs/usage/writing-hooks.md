# Writing Hooks

Hooks are PowerShell scripts that ALM4Dataverse runs at fixed points in EXPORT, BUILD,
DEPLOY and IMPORT. Use them for work that isn't a solution component: custom data moves,
organization changes, data migrations, extra build outputs, or checks.

This guide covers writing, registering, testing and debugging a hook. The
[hook reference](../config/alm-config.md#hooks) lists every hook point, the operations
that run it, and the exact `$Context` values it receives.

> [!TIP]
> Check the available settings before writing a hook. Configuration data,
> organization settings, SolutionPackager mappings, Code Apps and connection references
> are all configured directly in [`alm-config.psd1`](../config/alm-config.md). Most
> configuration-record versioning needs the `data` setting, not a hook; see
> [Version configuration data](versioning-configuration-data.md).

> [!IMPORTANT]
> Guided setup can select hook scripts and stages; see
> [Configure deployment assets and hooks](../setup/assets-and-hooks.md). Listing a hook
> does not package its script, so also add the script or its folder to `assets` or `data`.

> **Concepts first:** Decide [whether the logic belongs in a hook, a pipeline or configuration](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/composing-delivery-actions/).

## Choose The Hook Point

| You want to... | Use |
| --- | --- |
| Capture simple configuration records into source control | The [`data`](../config/alm-config.md#configuration-data) setting, not a hook |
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
| Give hook scripts explicit dependency order within a stage | Named hook hashtable entries with `name`, `script` and `dependsOn` (see [Deployment dependencies](../config/alm-config.md#deployment-dependencies)) |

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
  `-IfExists` deletes and checks for work that's already done.
- **Never log secrets.** Don't print whole environment-variable or configuration
  collections, and don't put secret values on a native command line.
- **Guard optional settings.** Under strict mode, test `ContainsKey` before reading an
  optional configuration key.

## Register And Package It

Add the script path to the hook list in `alm-config.psd1`. Paths are relative to the
repository root:

```powershell
@{
    hooks = @{
        postDeploy = @('data/settings/import.ps1')
    }
    assets = @('data')
}
```

To run a hook only when Dataverse is available, replace its string entry with a
hashtable that sets `skipWhenDataverseDisabled = $true`:

```powershell
hooks = @{
    postDeploy = @(
        @{ path = 'data/settings/import.ps1'; skipWhenDataverseDisabled = $true }
    )
}
```

Unmarked hooks run regardless of `requiresDataverse`. Marked hooks are still skipped
with a log message when `requiresDataverse = $false` and run normally when it is
`$true`. In a Dataverse-independent repository, hooks receive no default Dataverse
connection or `DATAVERSE_URL`; use environment variables for the values they need.

Export and build hooks run from your source checkout, so registration is enough.
**Deployment hooks run from the artifact**, so their scripts and any files they read
must also be inside a folder listed in `assets`. A deployment hook that isn't packaged
fails with a missing-file error.

Changes to a deployment hook take effect only in a **new BUILD**. Redeploying an existing
build runs the hook version packaged with that build.

Environment Analysis compares configured deployment hook files between the last
deployed build and the proposed build. It reports added, changed and removed files
without running them, so hook effects remain unassessed.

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
| Azure CLI signed in as the application identity | GitHub only | GitHub, when BUILD validation is configured | Yes when an Azure session is needed | GitHub only |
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

Extra PowerShell modules come from [`scriptDependencies`](../config/alm-config.md#script-dependencies);
they are installed and version-locked with the build.

### Named Hook Entries

A hook stage list can contain legacy script path strings, legacy hashtables with `path`
and optional `skipWhenDataverseDisabled`, or named hashtables with `name`, `script`,
optional `dependsOn` and optional `skipWhenDataverseDisabled`:

```powershell
hooks = @{
    preImport = @(
        'hooks/existing.ps1'
        @{ name = 'seed-reference'; script = 'hooks/seed.ps1' }
    )
    postDeploy = @(
        @{ name = 'verify'; script = 'hooks/verify.ps1'; dependsOn = @('hook:seed-reference', 'phase:contentUploaded') }
    )
}
```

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
[direct PowerShell usage](../config/pipelines.md#direct-powershell-usage).

### Test hooks automatically with Pester

The local run above proves one execution against one environment. For hooks whose
logic matters — transformations, migrations, external calls — add automated tests so a
refactor or module upgrade can't change behaviour silently:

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
   hook calls, and assert on behaviour and outcomes — not on internal call order:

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

This is the same code-level discipline the guide describes for compiled Dataverse
code in [deployment hooks and scripts](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/artifacts/deployment-hooks-scripts/)
and [testing and validation](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/testing-validation/).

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
[hook script paths](../config/alm-config.md#hook-script-path-placeholder) and
[updating and customizing](updating.md#choose-the-smallest-extension-point).

## Examples

- [Advanced data import and export with hooks](../config/example-hooks/data-import-export.md): hook-based configuration-data moves when the `data` setting is not enough.
