# Upgrade Notes

This page lists only breaking changes that force action when you upgrade. Entries are
grouped by the ALM4Dataverse version that introduced them, newest first; apply every entry
between your current ref and the target ref. New features, fixes and optional improvements
are in the [release notes](https://github.com/ALM4Dataverse/ALM4Dataverse/releases), and the
[update procedure](updating.md#update-an-application) explains how to roll an upgrade out
safely.

## v1.59.1

### Bind Shared Applications Again

**You'll see:** nothing until a job fails to sign in to Azure or Dataverse. In earlier versions,
`alm4d identity bind` reported success but didn't give access when the application already had a credential
for the same environment name from another GitHub repository or GitLab project.

**Do this:** if you used `alm4d identity bind` to share one application between repositories or projects,
update and run the command again for each one. Applications set up with guided setup aren't affected.

## v1.58.2

### Azure DevOps BUILD Fails Outside Pull Requests

**You'll see:** in v1.54.0 to v1.58.1, every Azure DevOps BUILD started by a branch push or by hand fails at
**Resolve BUILD SemVer and set run name** with
`The term 'System.PullRequest.TargetBranch' is not recognized`. Pull request builds and GitHub Actions
aren't affected.

**Do this:** update your shared repository to v1.58.2 and push its release tag. If your application follows a
branch, the next BUILD uses the fix. If it's pinned to a release, upgrade it with guided setup or
`setup --upgrade-to v1.58.2`, then run BUILD again.

## v1.58.1

### Check SharePoint Sets Added From The CLI

**You'll see:** nothing at first. In earlier versions, `alm4d sharepoint add` and `sharepoint set` with
`--site-url-env` also changed the default site variable for every set without its own. Those templates
could be applied to the wrong site.

**Do this:** if you used that option, open **Configure SharePoint PnP templates** in guided setup and check
**Default site URL variable**. Set it to the variable the other sets should use, normally
`SHAREPOINT_SITE_URL`. In `alm-config.psd1` it is `sharepointpnp.siteUrlEnvironmentVariable`. Upgrading
doesn't change the value.

### `setup --pin-to` And `--upgrade-to` Publish The Version At Apply

**You'll see:** `alm4d setup --pin-to` and `--upgrade-to` no longer change `alm-config.psd1` before guided
setup opens, and they stop with exit code `2` when combined with `--apply-config`.

**Do this:** choose Apply in guided setup to publish the version and the regenerated files together. A
script that only changes the version can use `alm4d version pin`. Once that change is on the default
branch, run `setup --apply-config`.

Setup also stops with exit code `4` when the configured release uses an older template version than the
CLI, because it would generate files that release rejects. Use `--upgrade-to`, or run setup from that
release.

### Check Azure DevOps Applications Pinned To A Release

**You'll see:** in earlier versions, choosing a release in setup or the CLI for an Azure DevOps
application wrote a bare version such as `ref = 'v1.57.1'`. Azure DevOps pipelines read that as a branch,
so they can't load their templates unless the shared repository has a branch with that name. `./alm4d.ps1`
also refused the correct `refs/tags/v1.57.1` form.

**Do this:** make sure your shared repository has the release tag, then upgrade with guided setup or
`setup --upgrade-to`. Both now write the `refs/tags/` form and update `alm4d.ps1`. If you aren't upgrading, open guided setup from this
release and apply. It corrects a bare version when the tag exists. To do it by hand, change `ref` to
`refs/tags/<version>` and regenerate the pipelines.

## v1.58.0

### Blocked `alm4d` Changes Return Exit Code 4

**You'll see:** a script that runs a direct `alm4d` change, or `alm4d change-set apply`, now
stops with exit code `4` and the error code `plan_blocked` when blockers prevent the change.
Earlier versions listed the blockers, changed nothing and returned exit code `0`, so the
script carried on as if the change had been made.

**Do this:** fix the blockers named in the output. If the script plans changes without
applying them, use `alm4d change-set plan`, which still returns `0` for a plan with blockers.
See [exit codes](../cli/overview.md#exit-codes).

## v1.54.0

### Generated Workflows And Pipelines Need Regeneration For Package Deployer Preview

**You'll see:** a shared template version error (`ALM4D_OUTDATED_PIPELINE` or
`ALM4D_OUTDATED_WORKFLOW`) naming setup and the selected ref when an application
repository still uses template version `14` or earlier after upgrading. Shared
templates and actions now support Package Deployer preview validation and deployment,
including the Windows runner defaults generated when `usePackageDeployer` is enabled.

**Do this:** run `setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig` in each
affected application repository, then publish the regenerated workflows or pipelines.
See [apply committed configuration](../setup/apply-committed-config.md).

### Generated Workflows And Pipelines Need Regeneration For Pull Request BUILD Validation

**You'll see:** a shared template version error (`ALM4D_OUTDATED_PIPELINE` or
`ALM4D_OUTDATED_WORKFLOW`) naming setup and the selected ref when an application
repository still uses template version `13` after upgrading. Generated Azure
DevOps BUILD pipelines now resolve a pull-request validation run through the pull
request's target branch and select the validation job mapped to that branch.

**Do this:** run `setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig` in each
affected application repository, then publish the regenerated workflows or pipelines.
See [apply committed configuration](../setup/apply-committed-config.md).

## v1.49.1

### Generated Workflows And Pipelines Need Regeneration For Deployment Reliability

**You'll see:** a shared template version error (`ALM4D_OUTDATED_PIPELINE` or
`ALM4D_OUTDATED_WORKFLOW`) naming setup and the selected ref when an application
repository still uses template version `12` after upgrading. Generated workflows and
pipelines now serialize BUILD validation and deployment stages, bound worker and REST
waits, and update GitHub environment pointers atomically.

**Do this:** run `setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig` in each
affected application repository, then publish the regenerated workflows or pipelines.
See [apply committed configuration](../setup/apply-committed-config.md).

### Build Artifacts Need The Deployment Validation Helper

**You'll see:** on Azure DevOps, DEPLOY fails with `The selected build artifact does not
include pipelines/scripts/validate-deployment-inputs.ps1` when deploying an artifact built
with an older shared version. Environment Analysis fails similarly when the candidate
BUILD artifact lacks the helper, and BUILD validation requires the candidate artifact it
deploys to include it.

**Do this:** rebuild the BUILD artifact on the upgraded ref and deploy or analyze that
new artifact. DEPLOY and Environment Analysis validate authentication and required runtime
inputs from the artifact before connecting or staging solutions, so the artifact must
include the matching validation helper.

## v1.48.4

### Shared Hooks In Maintainer-Only Folders Are No Longer Packaged

**You'll see:** after upgrading and rebuilding, a shared `[alm]` hook stored under
`.github`, `cli`, `docs`, `scripts`, `setup`, `tests`, `tools`, `copy-to-your-repo` or
`.devcontainer`, or as a root documentation, logo, setup or release file, fails with
`Hook script not found` when a hook runs from the build artifact, such as BUILD
validation deployment, DEPLOY, IMPORT deployment or artifact-based Playwright runs.
Build hooks that run during packing still use the full shared checkout. Build artifacts
no longer copy those maintainer-only paths.

**Do this:** move shared hook scripts and any files they read outside those paths in the
shared repository ref (for example under `custom-hooks/`), then rebuild. Hooks packaged
from the application repository as assets are unchanged.

## v1.46.0

### Generated Workflows And Pipelines Need Regeneration For Deployment Assurance

**You'll see:** a shared template version error naming setup and the selected ref when an
application repository still uses template version `11` after upgrading. Generated
workflows and pipelines now pass deployment operation context and publish deployment
assurance receipts.

**Do this:** run `setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig` in each
affected application repository, then publish the regenerated workflows or pipelines.
See [apply committed configuration](../setup/apply-committed-config.md).

## v1.43.0

### Generated Workflows And Pipelines Need Regeneration For Fabric Workspaces

**You'll see:** a shared template version error naming setup and the selected ref when an
application repository still uses template version `9` after upgrading. The generated
workflows and pipelines now include Fabric workspace runtime values and secret mappings
and carry the updated BUILD validation CLI lock handling.

**Do this:** run `setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig` in each
affected application repository, then publish the regenerated workflows or pipelines.
See [apply committed configuration](../setup/apply-committed-config.md).

## v1.41.0

### CMR Apps Use Repository Keys And Per-App Connection Variables

**You'll see:** validation fails for `cmrApps` entries that still use `appId` or
`targetDisplayName`, or deployments fail because the individual
`CMR_CONNECTION_REF_<app-id>_<reference>` variables or mass `CMR_CONNECTION_REFS` JSON
are no longer read.

**Do this:** give each app a stable lowercase-style `key` (using letters, digits, `.`,
`_` or `-`) and optional `sourceNamePattern` in place of `appId`; use `displayName` in
place of `targetDisplayName`; move `cmr-apps/<appId>` to `cmr-apps/<key>` or re-run
EXPORT; rebuild the app artifact; and for each app whose source metadata uses shared
connections configure one `CMR_CONNECTION_REF_<app-key>` JSON variable mapping connection
reference names to target connection IDs per environment. See
[CMR apps](copilot-managed-runtime-apps.md) and
[CMR connection references](copilot-managed-runtime-apps.md#connection-references). The new
guided setup CMR step can edit these fields.

### Generated Workflows And Pipelines Need Regeneration For Environment Value Sources

**You'll see:** a shared template version error naming setup and the selected ref when an
application repository still uses template version `8` after upgrading. The shared
templates and actions now load optional repository variables files and Azure Key Vault
secrets.

**Do this:** run `setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig` in each
affected application repository, then publish the regenerated workflows or pipelines.
See [apply committed configuration](../setup/apply-committed-config.md). Existing
environment values stored in GitHub or Azure DevOps continue to work unchanged.

## v1.34.0

### Generated Workflows And Pipelines Need Regeneration

**You'll see:** a shared template version error naming setup and the selected ref when
an application repository still uses the previous workflow and pipeline template version.

**Do this:** run `setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig` in
each affected application repository, then publish the regenerated workflows or pipelines.
See [apply committed configuration](../setup/apply-committed-config.md).

### Direct Remote Browser Access Is Disabled

**You'll see:** setup stops with an error if you use `-AllowRemoteConnections`; direct
remote HTTP access could expose the session token to anyone able to observe the network.

**Do this:** use Azure Cloud Shell Web preview or VS Code port forwarding to reach the
loopback-only browser host through the platform's authenticated encrypted tunnel.

## v1.20.0

### Pipelines And Workflows Are Generated From `alm-config.psd1`

**You'll see:** BUILD, DEPLOY, EXPORT or IMPORT stops with a shared template version error
naming the setup script and ref, because the workflow or pipeline file is missing the expected version or
carries an older one. Interactive setup no longer creates or edits these files by hand.

**Do this:** change the configuration in guided setup, which regenerates the workflows or pipelines when it
applies. If you use the CLI or edit `alm-config.psd1` yourself, commit the change and regenerate them by
running `setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig`, or the
APPLY-CONFIG pipeline or workflow. See [GitHub manual setup](../setup/github-manual-setup.md)
or [Azure DevOps manual setup](../setup/azdo-manual-setup.md).

### Branch Environments Must Be Configured In `alm-config.psd1`

**You'll see:** only branches in the `branches` map get DEPLOY workflows or pipelines and BUILD validation,
so a repository that still relies on settings inside old DEPLOY or BUILD files gets no
deployment stages. The first interactive run converts those files once and offers the result
for review; if conversion fails, it starts with no branches.

**Do this:** run interactive setup, check the converted branches and environments, and commit
`alm-config.psd1`. Afterwards, change branch, environment, solution, BUILD validation and
OIDC settings in guided setup, or edit that file and apply again. `-ApplyConfig` has no editors for them.
See [setup metadata and branch environments](../config/alm-config.md#setup-metadata-and-branch-environments).

### APPLY-CONFIG Opens A Pull Request

**You'll see:** APPLY-CONFIG pushes an `apply-config` branch and opens a pull request instead
of committing to the default branch. On GitHub the built-in token cannot write
`.github/workflows`, so the pull request carries those files under
`replace-github-workflows/`, and BUILD fails until they are applied.

**Do this:** on GitHub, enable **Allow GitHub Actions to create and approve pull requests**
under **Settings > Actions > General > Workflow permissions** (guided setup enables it),
then [apply the replacement workflow files on the pull request branch before merging](../setup/apply-committed-config.md#run-on-github-actions).
On Azure DevOps, run guided setup once without `-ApplyConfig` so the Build Service can
create branches and pull requests.

### Azure DevOps Pipelines Are Named After The Repository

**You'll see:** setup names pipelines `<repository>-BUILD`, `<repository>-EXPORT`,
`<repository>-IMPORT` and `<repository>-DEPLOY-<branch>`. If a project still has unqualified
`BUILD` pipelines for more than one repository, the DEPLOY pipeline resource is ambiguous and
BUILD completion no longer starts DEPLOY.

**Do this:** run interactive setup once so it renames the matching pipelines and rewrites the
DEPLOY pipeline's BUILD reference. `-ApplyConfig` does not change pipeline definitions; rename
manually created pipelines yourself.

## v1.19.2

### Old Build Artifacts Cannot Deploy With Newer Templates

**You'll see:** on Azure DevOps, DEPLOY fails with `The selected build artifact does not
include pipelines/scripts/connect-az.ps1`.

**Do this:** rebuild on the upgraded ref and deploy the new artifact. An artifact keeps the
deployment scripts it was built with, and DEPLOY reports a missing helper instead of loading
a different shared-code version.

## v1.16.0

### Solution Mapping Settings Were Replaced

**You'll see:** configuration validation fails and names the unsupported setting.

**Do this:** replace `mappingFile` with a `mappings` list on the solution, and solution-level
`buildCommands` with `buildCommand` on the mappings that produce the files. ALM4Dataverse
generates the SolutionPackager mapping file. See
[build processing](../setup/component-mappings.md#mapping-reference).

### Solution Mappings Require A Newer Data Module

**You'll see:** BUILD or EXPORT stops early because the `-MappingFile` parameter is
unavailable and asks you to update the module.

**Do this:** remove an old `Rnwood.Dataverse.Data.PowerShell` pin from `scriptDependencies`,
or raise it to the version in
[`alm-config-defaults.psd1`](../../alm-config-defaults.psd1).

## v1.15.0

### GitHub Gate Tags Were Renamed

**You'll see:** with `manual-gate-tag` promotion, a later stage rejects a build that already
passed its predecessor before the upgrade.

**Do this:** gates are now `deployed/<build-name>/<environment>`, not
`<build-name>/deployed/<environment>`. After checking that hooks are safe to repeat, redeploy
the same build through the predecessor stages to record the new gates. Do not create gate
tags by hand. See [deployment tags](deploying.md#deployment-tags).

## v1.10.0

### Environment Pointers From Older Versions Lack Release Metadata

**You'll see:** CLEANUP-RELEASES deletes a GitHub Release that is still deployed, because the
environment's `deployed/<environment>` pointer is an older lightweight tag without the
metadata that cleanup protects.

**Do this:** before the first cleanup after upgrading, redeploy the current build, or deploy
a new one, to each environment so its pointer is rewritten with the metadata. See
[GitHub Release cleanup](building-releases.md#github-release-cleanup).
