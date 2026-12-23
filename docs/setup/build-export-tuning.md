# Configure build, export and deployment tuning

The guided setup **Advanced** step edits the build, export and deployment settings that
control reliability, concurrency and solution versioning. Both GitHub Actions and Azure
DevOps offer the same editors alongside the shared
[runtime and dependency versions](runtime-dependencies.md); GitHub adds the
repository-wide [OIDC subject choice](../config/github-secrets.md) to the same step.

Every value is optional. A setting you do not override inherits
[`alm-config-defaults.psd1`](../../alm-config-defaults.psd1), including fork defaults.
The editor shows effective values in read-only fields with a direct Edit action, and marks
inherited values with **default**. Clearing a value, or using the reset action, removes
the application override so the shared default applies again.

![Export concurrency editor](./screenshots/build-export-tuning-editor.png)

## Before you start

- Use a test environment or a disposable repository for large concurrency changes.
- Review [BUILD SemVer](../usage/building-releases.md) and
  [branching strategies](../usage/branching-strategies.md) before changing version bases.
- Confirm the pipeline agents and Dataverse environments can sustain higher concurrency.
  Raising limits increases throughput and service load together.

## Version base and branch overrides

**Default version base** sets `buildVersion.default`. **Branch version overrides** maps
full branch names to their own `MAJOR.MINOR` release base. BUILD uses the CI run number
for the PATCH component, so the base only controls the release line.

Values must be two non-negative integers without leading zeroes, for example `1.4`.
Each component must fit a 32-bit integer because it becomes part of the Dataverse
solution version. Branch keys are full branch names such as `main` or `release/1.x`;
`refs/heads/` prefixes and names Git disallows are rejected.

BUILD and EXPORT fail early when a branch resolves to an invalid base. An invalid value
also blocks Preview and Apply, so a pipeline cannot start with a configuration that will
fail at the first export.

## Export concurrency

| Setting | Default | Effect |
| --- | --- | --- |
| Export in parallel | `$true` | Exports managed and unmanaged packages concurrently. `$false` keeps sequential export. |
| Maximum parallel exports | `2` | Limits simultaneous package exports, including both packages of one solution. |
| Maximum concurrent export operations | `4` | Shared limit for package exports and environment version updates. Per-solution parallel hooks that use the provided `OperationBudget` also count against this shared limit. |

Parallel export shortens runs but increases concurrent Dataverse calls. Lower the limits
when exports time out, when the environment throttles requests, or when agents run out of
resources. Hooks do not run under a separate limit: a hook that uses its provided
`OperationBudget` shares the operation limit, while any Dataverse calls it makes directly
outside that budget are not counted.

## Build concurrency, workarounds and version collision guard

![Build concurrency and workaround editor](./screenshots/build-export-tuning-build-editor.png)

| Setting | Default | Effect |
| --- | --- | --- |
| Build in parallel | `$true` | Runs eligible code app/site builds, build commands and solution packing concurrently. `$false` runs each stage sequentially. |
| Maximum parallel build tasks | `2` | Limits concurrent code project builds, build commands or solution packs within each stage. |
| Version collision guard | `$true` | Rejects different solution content that shares one solution version. |
| Build and deploy through Package Deployer (PREVIEW) | `$false` | Sets `usePackageDeployer`; adds a Package Deployer package to BUILD artifacts and deploys managed solutions through `pac package deploy`. Requires Windows runners for BUILD and DEPLOY, Dataverse and at least one managed solution; unmanaged imports still use the script deployment path and skip package generation. |
| Agent file attachment path workaround | `$true` | Repairs PAC CLI decoded file attachment names, including encoded paths, spaces, commas and hashes, during EXPORT, BUILD and deployment. |

Independent code app and code site projects build concurrently up to **Maximum parallel
build tasks**; projects that share a project or output path or declare an npm or
workspace dependency remain sequential. All code projects and build commands finish
before packing starts. These limits apply independently of Solution Checker concurrency.
BUILD prints a per-phase timing breakdown, including each project build and validation
deployment phase, and appends it to CI run summaries. See
[BUILD phase timings](../usage/building-releases.md#build-phase-timings).

The version collision guard prevents two different packages from sharing one version.
Disabling it saves a content comparison but permits silent overwrites in the artifact.
Disable it only when another process guarantees unique solution versions.

The agent file attachment path workaround keeps Copilot Studio agent file attachments
importable with solutions exported by PAC CLI. It restores the exact encoded file name
recorded in each component's `botcomponent.xml`, including encoded path separators,
spaces, commas, hashes and other escaped characters. Disable it only when your solutions
do not contain agent file attachments or the upstream
[PAC CLI issues](https://github.com/microsoft/powerplatform-build-tools/issues/1528) are
fixed.

## Package Deployer preview

> [!WARNING]
> Package Deployer integration is a **PREVIEW** feature. Some ALM4Dataverse features and
> deployment scenarios may not work with it or may behave differently. Test the prepared
> package, hooks, settings and data in a non-production environment before relying on it
> for production deployment.

The same **Advanced** build editor includes **Build and deploy through Package
Deployer (PREVIEW)**, which writes the top-level `usePackageDeployer` setting. It
defaults to `$false`. Enable it only on a Windows runner setup with at least one
managed solution: BUILD creates `ALM4Dataverse.PackageDeployer.pdpkg.zip` in the
artifact, and managed deployment uses `pac package deploy` for that package. The
package carries the shared runtime, configuration, solutions, data, assets, code
apps/sites, site and workspace folders, Playwright tests and configured hooks.

Unmanaged IMPORT and any solution with `deployUnmanaged = $true` keep the script
deployment path. IMPORT also skips Package Deployer package generation even when this
setting is enabled, so its runner is unaffected. After enabling the setting, rerun
setup or apply the committed configuration so generated GitHub workflows select
`windows-latest` for BUILD and DEPLOY (unless you explicitly configured another runner;
it must still be Windows). Azure DevOps jobs must also use Windows agents. Guided setup
warns under **Advanced**
and **Build concurrency, workarounds and version collision guard** for non-Windows or
unconfirmed runners (ALM-118) and for unmanaged fallback, missing solutions, the
`'prerelease'` PAC selector and job containers (ALM-119). Package Deployer is a preview
feature: review its limits in the [configuration
reference](../config/alm-config.md#package-deployer-preview), see
[deploying a package as a customer or external recipient](../usage/deploying.md#deploy-a-package-as-a-customer-or-external-recipient)
or the advanced
[standard PAC command reference](../usage/deploying.md#advanced-deploy-a-downloaded-package-with-the-standard-pac-command)
for manual testing, and test your hooks, settings and data in a non-production environment
first.

## Legacy BUILD baseline fallback

**Legacy BUILD baseline fallback** sets the top-level `buildValidation.baselineRelease`.
It applies only to branches whose `branches.<branch>.buildValidation.baselineRelease` is
absent, for example a branch entry created by hand. Use `@environment-name`, a BUILD run
ID, an exact build number, or a release tag, or leave it empty. Apply no longer resets this
value; the branch editor owns per-branch baselines.

## Import timeout

| Setting | Default | Effect |
| --- | --- | --- |
| Import timeout (seconds) | `10800` | Timeout for each individual solution import and Dynamics 365 app installation, and bounds parallel export, hook, operation-budget and configuration-data worker waits. |

A client-side import timeout does not stop the server-side Dataverse operation. Increase
the timeout for large or complex environments, and check the environment after a timed-out
import before retrying. The same value bounds waits for export worker slots, hook workers,
operation-budget slots and configuration-data workers, so a hung worker fails at operation
level instead of waiting for the pipeline job timeout. See [import timeout](../config/alm-config.md#import-timeout).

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
