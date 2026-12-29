# Build, Export And Deployment Tuning

The guided setup **Advanced** step edits the build, export and deployment settings that
control reliability, concurrency and solution versioning. GitHub Actions, Azure DevOps and
GitLab offer the same editors alongside the shared
[runtime and dependency versions](runtime-dependencies.md); GitHub adds the
repository-wide [OIDC subject choice](../config/github-secrets.md) to the same step.

Every value is optional. A setting you do not override inherits
[`alm-config-defaults.psd1`](../../alm-config-defaults.psd1), including fork defaults.
The editor shows effective values in read-only fields with a direct Edit action, and marks
inherited values with **default**. Clearing a value, or using the reset action, removes
the application override so the shared default applies again.

From the CLI, [`alm4d tuning`](../cli/tuning.md) changes the same values, except where a section below
says otherwise. The PowerShell blocks on this page show what both routes write to `alm-config.psd1`.

![Export concurrency editor](screenshots/build-export-tuning-editor.png)

## Before you start

- Use a test environment or a disposable repository for large concurrency changes.
- Review [BUILD SemVer](../usage/building-releases.md) and
  [branching strategies](../usage/branching-strategies.md) before changing version bases.
- Confirm the pipeline agents and Dataverse environments can sustain higher concurrency.
  Raising limits increases throughput and service load together.

## Version base and branch overrides

Give each branch a MAJOR.MINOR version line. Open **Version base and branch overrides**, or set a shared
default and any full branch-name overrides from the CLI:

```powershell
./alm4d.ps1 tuning set --version-default 1.0 `
  --branch-version main=2.0 --branch-version develop=1.5 --branch-version release/1.x=1.4
```

Both write `buildVersion`:

```powershell
buildVersion = @{
    default = '1.0'
    branches = @{
        main          = '2.0'
        develop       = '1.5'
        'release/1.x' = '1.4'
    }
}
```

Values must be two non-negative integers without leading zeroes, for example `1.4`.
Each component must fit a 32-bit integer because it becomes part of the Dataverse
solution version. Branch keys are full branch names such as `main` or `release/1.x`;
`refs/heads/` prefixes and names Git disallows are rejected.

BUILD and EXPORT fail early when a branch resolves to an invalid base. An invalid value
also blocks Preview and Apply, so a pipeline cannot start with a configuration that will
fail at the first export.

> [!NOTE]
> **Advanced: version derivation.** Branch keys are full branch names, including
> any slash-separated prefix. Values must be two non-negative SemVer integers
> without leading zeroes, such as `'2.1'`; BUILD and EXPORT fail early if the
> selected value is invalid.
>
> The CI run number supplies PATCH, and the normalized branch name is the
> SemVer prerelease identifier. For example, `main` might produce
> `2.1.42-main`, while `feat/abc` with the default `1.0` base might produce
> `1.0.43-feat-abc`. Slashes and other branch punctuation become hyphens.
> Numeric-only branch slugs with leading zeroes get a `b` prefix to remain
> valid SemVer identifiers (for example, branch `01` becomes `b01`). Every
> build retains this branch suffix in its version and source tag; no stable
> build promotion is provided.
>
> For solution versions, the configured MAJOR.MINOR maps to the Dataverse
> solution's `Major.Build` components. The solution's `Minor` component remains
> the non-additive upgrade counter used by DEPLOY.
>
> `build-version.json` in each artifact records its version, branch, platform,
> source commit, and exact CI run ID. Azure DevOps, GitHub and GitLab keep the original
> branch-suffixed build identity for deployment and baseline selection.

## Export concurrency

Open **Export concurrency**, or run `./alm4d.ps1 tuning set --export-parallel on --export-max-parallel 2`.
The CLI has no option for `maxConcurrentOperations`.

```powershell
export = @{
    parallel = $true
    maxParallel = 2
    maxConcurrentOperations = 4
}
```

| Setting | Type | Default | Behavior |
| --- | --- | --- | --- |
| `export.parallel` | Boolean | `$true` | Export managed and unmanaged packages concurrently; `$false` retains sequential export. |
| `export.maxParallel` | Integer, `1` to `8` | `2` | Maximum simultaneous package exports, including both packages of the same solution. |
| `export.maxConcurrentOperations` | Integer, `1` to `8` | `4` | Shared limit for package exports and environment version updates. Per-solution parallel hooks can use their provided `OperationBudget` to share this limit. |

Parallel export shortens runs but increases concurrent Dataverse calls. Lower the limits
when exports time out, when the environment throttles requests, or when agents run out of
resources. Hooks do not run under a separate limit: a hook that uses its provided
`OperationBudget` shares the operation limit, while any Dataverse calls it makes directly
outside that budget are not counted.

Missing, null, or empty optional settings use the defaults; an explicit `$false`
is preserved. Invalid types
or out-of-range limits fail with a configuration error. Unpacking, change detection, and
version updates run in configured solution order.

## Build concurrency, workarounds and version collision guard

Open the editor of the same name, or run
`./alm4d.ps1 tuning set --build-parallel on --build-max-parallel 2 --version-collision-guard on`.

![Build concurrency and workaround editor](screenshots/build-export-tuning-build-editor.png)

```powershell
build = @{
    parallel = $true
    maxParallel = 2
    versionCollisionGuard = $true
}
```

| Setting | Type | Default | Behavior |
| --- | --- | --- | --- |
| `build.parallel` | Boolean | `$true` | Run eligible code app/site builds, build commands and solution packs in parallel within their respective stages; `$false` runs each stage sequentially. |
| `build.maxParallel` | Integer, `1` to `8` | `2` | Maximum concurrent code project builds, build commands or solution packs within each stage. |
| `build.versionCollisionGuard` | Boolean | `$true` | Rejects different solution package content sharing the same solution version. Set to `$false` to disable the check. |

Independent code app and code site projects build concurrently up to **Maximum parallel
build tasks**; projects that share a project or output path or declare an npm or
workspace dependency remain sequential. All code projects and build commands finish
before packing starts. These limits apply independently of Solution Checker concurrency.
BUILD prints a per-phase timing breakdown, including each project build and validation
deployment phase, and appends it to CI run summaries. See
[BUILD phase timings](../usage/building-releases.md#build-phase-timings).

### Version collision guard

The version collision guard prevents two different packages from sharing one version.
Disabling it saves a content comparison but permits silent overwrites in the artifact.
Disable it only when another process guarantees unique solution versions.

After packing and solution checks, BUILD fingerprints the resulting managed and
unmanaged package contents. A previously claimed version is accepted only when
the package fingerprint matches, so generated mapped output is covered even when
it is ignored or otherwise invisible to EXPORT's Git-based source-change check.
IMPORT skips the claim for its temporary unmanaged package because it deploys that
package directly rather than publishing a release artifact.
On a mismatch, increment the solution version and rebuild. EXPORT does not run
mapping `buildCommand` entries, so make sure version changes for generated
solution content are made in source or are otherwise visible to EXPORT.

### Agent file attachment workaround

Change this in the same editor, or run `./alm4d.ps1 workaround set --agent-file-attachment-paths on`:

```powershell
workarounds = @{
    agentFileAttachmentPaths = $true
}
```

PAC CLI currently URL-decodes botcomponent file attachment names when it unpacks a
solution zip. For example, `references%2FREFERENCE-doc.md` becomes a `references`
folder and a name with spaces, a comma or a hash such as
`Orders%2C%20Subscriptions%20%231.md` becomes `Orders, Subscriptions #1.md`. Packing
that source again produces a path Dataverse cannot resolve during solution import, and
some names (including hashes) can even stop PAC CLI packing. With this workaround
enabled, EXPORT restores the encoded file name in the unpacked solution source, BUILD
repairs legacy decoded source before packing and restores the encoded entry name in both
packed solution packages before checks and fingerprinting, and DEPLOY repairs any
remaining package before import. The helpers read the expected name from the component's
`botcomponent.xml`, so encoded path separators, spaces, commas, hashes and other escaped
characters are restored exactly. Set it to `$false` only when the upstream
[PAC CLI issues](https://github.com/microsoft/powerplatform-build-tools/issues/1528)
and [filename decoding issue](https://github.com/microsoft/powerplatform-build-tools/issues/1253)
are fixed or your solutions do not contain agent file attachments.

## Package Deployer preview

> [!WARNING]
> Package Deployer integration is a **PREVIEW** feature. Some ALM4Dataverse features or
> deployment scenarios may not work with it or may behave differently. Test the workflows,
> hooks, settings and target data you depend on in a non-production environment before
> enabling it for production deployments.

`usePackageDeployer` is a top-level Boolean that opts into the Package Deployer preview.
It defaults to `$false`. Turn it on under **Advanced > Build concurrency, workarounds and version collision
guard** in guided setup, or run `./alm4d.ps1 tuning set --use-package-deployer on`. Both write:

```powershell
@{
    usePackageDeployer = $true
}
```

When enabled, BUILD saves the locked PowerShell modules beside `alm-config.psd1` and
ensures `ALM4Dataverse.PackageDeployer.pdpkg.zip` exists in the artifact staging
directory:

- If the package zip exists, it is reused and updated with the current artifact files.
- If it is missing, it is generated with `dotnet publish` from
  `ALM4Dataverse.PackageDeployer/ALM4Dataverse.PackageDeployer.csproj` in the shared
  repository. A missing project fails BUILD with a clear error.
- The package includes the shared PowerShell runtime, `alm-config.psd1`,
  `scriptDependencies.lock.json`, solutions, configuration data, assets, modules,
  code apps/sites, site and workspace folders, Playwright projects, and configured
  deployment hooks at their artifact paths under `PkgAssets`. Bundled PowerShell module
  assemblies are preserved as `.dll.bin` inside the package and restored before the
  deployment scripts run with PowerShell 7 (`pwsh.exe`).
- Package Deployer's native solution-import decisions are skipped when they would
  otherwise run; the packaged deployment script performs imports using the configured
  solution order. Existing Package Deployer skip decisions are preserved.
- BUILD requires at least one solution entry so it can package a managed solution.
  A repository with no solutions cannot complete the preview package build.

When enabled, DEPLOY uses `pac package deploy` with the generated package for the
standard managed deployment path. The package runs `installdependencies.ps1` once, then
the packaged `deploy.ps1` performs the normal script-based deployment inside the package,
so settings, hooks, data, assets, code apps, Power Pages, security assignments, CMR,
SharePoint PnP, Fabric, assurance and verification behavior stay consistent. Deployment
outputs written inside the package (deployment receipts, Playwright reports and results)
are copied back to the outer artifact directory when it is available.

- Package Deployer BUILD and DEPLOY require a Windows runner: the package project
  targets .NET Framework 4.7.2, and PAC's `package deploy` command requires the Windows
  MSI launcher. BUILD templates install the .NET SDK; deployment requires PowerShell 7
  (`pwsh.exe`) on `PATH`. On Linux or macOS, BUILD and managed DEPLOY stop with a clear
  Windows requirement before packing or changing the environment. IMPORT never uses
  Package Deployer and keeps the script-based deployment path.
- Guided setup and BUILD report runner settings that are not Windows or that cannot be
  confirmed as Windows as [ALM-118](../config/warnings/alm-118-package-deployer-runner.md).
  They report unmanaged fallback, a missing solution, the unsupported `'prerelease'`
  PAC selector and BUILD/DEPLOY job containers as
  [ALM-119](../config/warnings/alm-119-package-deployer-limitation.md). Resolve the
  warnings or suppress an accepted one in `warningSuppressions`.
- On Windows with `usePackageDeployer = $true`, `installdependencies.ps1` uses the
  official Power Platform CLI MSI launcher and its `pac install` command instead of the
  .NET tool package, because `pac package deploy` is unavailable in the .NET tool build.
  Pin a version accepted by the Windows launcher, or use `''` for the latest stable
  version; `'prerelease'` is not supported by the Windows MSI path. Repositories without
  Package Deployer keep the .NET tool path on Windows.
- `setup-github.ps1` generates GitHub BUILD and DEPLOY jobs on `windows-latest` when
  `usePackageDeployer` is enabled and no explicit runner override is configured.
  `setup-gitlab.ps1` uses the configured GitLab runner tags and image; the default
  `windows` tag must match a Windows runner. Rerun setup after enabling the setting to
  regenerate existing workflows and pipelines. Manually maintained GitHub workflows,
  Azure DevOps pipelines and GitLab pipelines must use Windows agents for both stages.
  IMPORT does not use Package Deployer, so its runner is unaffected.
- Package Deployer deployment applies to `DEPLOY` and BUILD validation operations.
  `UseUnmanagedSolutions` (IMPORT) and any solution that sets `deployUnmanaged = $true`
  use the script-based deployment path; IMPORT also skips Package Deployer package
  generation even when `usePackageDeployer` is enabled. Inside the Package Deployer
  package itself, script-based deployment steps run without recursively invoking package
  deploy. A configured `deployUnmanaged = $true` solution emits ALM-119 in guided setup
  and BUILD.
- Job containers and GitLab images are not validated for the Windows .NET Framework,
  PowerShell 7 and PAC MSI requirements, and GitHub-hosted Windows runners do not support
  container jobs. A GitLab job image replaces the runner shell environment. Remove
  `container.image` (GitHub or Azure DevOps) or `image` (GitLab) from BUILD and DEPLOY
  runners or validate a self-hosted container or image; setup and BUILD emit ALM-119
  when one is configured.
- `requiresDataverse = $false` is rejected as a validation error when
  `usePackageDeployer` is enabled. BUILD needs at least one solution entry so it can
  package a managed solution.
- Build artifacts retain their solution archives, assets and code apps for IMPORT and
  per-solution unmanaged fallbacks.
- Environment Analysis compares packaged files but marks Package Deployer lifecycle
  callbacks, native skip decisions and package deployment side effects **not assessed**
  in **Other configured items**.

BUILD writes `Deploy-Package.ps1`, `deployment-context.example.json` and `DEPLOY.md`
beside the package for customer or external-recipient deployments, listing the exact
connection references and environment variables found in the packaged solutions and
configured features. The recipient wrapper uses `DefaultAzureCredential` for the Azure
identity (for example an Azure CLI sign-in, environment credentials or managed identity)
and shows the detected Azure login. In interactive sessions it falls back to the Azure
CLI `az login` prompt when no non-interactive credential is available; CI and
`-NonInteractive` runs use only non-interactive credential types and fail clearly when
none are available. It creates a temporary PAC profile for the target environment, runs
`pac package deploy`, and restores the original PAC auth and token state afterwards. See
[deploying a package as a customer or external recipient](../usage/package-deployer.md#deploy-a-package-as-a-customer-or-external-recipient)
and the advanced
[standard PAC command reference](../usage/package-deployer.md#advanced-deploy-a-downloaded-package-with-the-standard-pac-command).

## Legacy BUILD baseline fallback

**Legacy BUILD baseline fallback** sets the top-level `buildValidation.baselineRelease`.
It applies only to branches whose `branches.<branch>.buildValidation.baselineRelease` is
absent, for example a branch entry created by hand. Use `@environment-name`, a BUILD run
ID, an exact build number, or a release tag, or leave it empty. Apply no longer resets this
value; the branch editor owns per-branch baselines.

## Import timeout

Open **Import timeout** in guided setup, or run `./alm4d.ps1 tuning set --import-timeout 10800`.

The `importTimeoutSeconds` setting is passed to `Import-DataverseSolution` for each individual solution import. The default is 10800 seconds (3 hours). A client-side timeout does not establish that the server-side Dataverse operation has stopped.

The same setting bounds parallel EXPORT waits: a package worker waiting for a shared
operation slot, the scheduler waiting for a worker to finish and export hook workers
all fail at operation level with the active worker details after this many seconds.
Configuration-data worker phases use the same bound, resetting it after each normal
completion so one hung worker cannot wait for the whole job timeout. Direct helper calls
can pass `WaitTimeoutSeconds` to override it.

```powershell
importTimeoutSeconds = 10800
```

The CI job also has a timeout covering installation, all imports, and hooks. Shipped jobs request 360 minutes, but your platform's lower limit still applies. Token and API REST requests use an explicit per-request timeout (30 seconds for normal API calls; 120 seconds for file downloads and all CMR API calls) with a small bounded retry for idempotent GET/HEAD calls and token requests so a stalled connection fails before the job timeout. Mutating calls are not retried automatically.

| Platform | Job timeout configuration | Capacity considerations |
| --- | --- | --- |
| Azure DevOps | `timeoutInMinutes`; exposed as a parameter by each generated template (`build`, `export`, `import`, `deploy`, `compare` and `test`) | Free private Microsoft-hosted jobs allow 60 minutes; paid hosted jobs allow 360. Check your organization's entitlement for other grants. |
| GitHub Actions | `jobs.<job-id>.timeout-minutes` in the workflow | GitHub-hosted jobs allow 6 hours. Self-hosted jobs also have platform limits; they are not unlimited. |

For Azure DevOps, set these fields within the existing deployment-stage entry:

```yaml
template: pipelines/templates/stages/deploy-environment.yml@ALM4Dataverse
parameters:
    environmentName: TEST-main
    timeoutInMinutes: 120
```

For GitHub, set `timeout-minutes` beside `runs-on` on a manual workflow job, **not** under the composite action's `with`. Generated workflows are regenerated from setup and restore their generated timeouts; change the shared generator for a permanent change. See [GitHub limits](https://docs.github.com/en/actions/reference/limits) and [Microsoft-hosted agent limits](https://learn.microsoft.com/en-us/azure/devops/pipelines/agents/hosted#capabilities-and-limitations) before changing runner or timeout settings.

### What to do after a timeout

> [!WARNING]
> After a job timeout, the solution import may still be running inside Dataverse.
> **Do not immediately retry**: a concurrent import of the same solution can cause conflicts.

1. Open the target Dataverse environment.
2. Navigate to **Settings → Solutions → Solution history** (or go to **make.powerapps.com → Solutions → See history** for the relevant solution).
3. Wait until the import operation shown there reaches a terminal state (**Succeeded** or **Failed**).
4. Inspect the final result and any pending upgrade, correct the cause, then retry the same selected build. Consider whether hooks partially ran and whether repeating them is safe.

Concurrent configuration data jobs are limited by `dataJobs.maxParallel`. Edit that value
from **Configure data** > **Advanced settings**; its read-only field stays with the data
entries it affects. See [configuration data](../usage/versioning-configuration-data.md).

## Validate, preview and apply

Each typed value is validated before it replaces the previous value, so an invalid entry
leaves the existing setting intact. The Advanced step shows a warning and blocks Preview
and Apply while any setting is invalid, including when the value was hand-edited in
`alm-config.psd1`.

The setup preview shows a table of every effective value and whether it is an application
override or an inherited default. Only changed settings are written. Existing values,
unknown sibling keys, unrelated configuration and comments outside the edited value
are preserved. Reset values remove the application key so shared defaults apply again.
