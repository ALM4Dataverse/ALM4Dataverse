# Upgrade Notes

Use this page when you move an application to a newer shared ref. It lists changes that
need action on your side. Each entry gives what you'll see if the action is missed and
what to do. Routine fixes and new optional features are in the
[release notes](https://github.com/ALM4Dataverse/ALM4Dataverse/releases); the
[update procedure](updating.md#update-an-application) explains how to roll an upgrade
out safely.

## Setup

### Guided Setup Opens In The Browser

**You'll see:** running `setup-github.ps1` or `setup-azdo.ps1` opens the guided setup in
your default browser instead of the console menu. The browser page and the terminal stay
available together, and no setup credential or secret value is served to the page.

**Do this:** nothing for a normal run. Pass `-Console` when you want the console menu, for
example over a slow remote connection. `-Web` is still accepted but no longer changes
anything. Azure Cloud Shell, a remote shell without a local browser, and unattended
`-Commit`/`-PreviewOnly` runs use the console automatically, and setup falls back to the
console with a message if the browser page cannot start.

### Guided Setup Validates Existing App Registrations

**You'll see:** after you enter an existing application ID, guided setup reports whether
the app exists, requests the Dataverse `user_impersonation` permission, has an enterprise
application (service principal), and has a usable client secret or federated identity
credential. For WIF, setup also checks the exact federated credential issuer and subject
when it knows the repository and environment or service connection. It offers **Continue with
this application**, **Recheck application setup** and **Enter a different application
ID**, and the authentication menu only offers methods configured on the app. If neither
method is usable, both remain available after the warning, but WIF is dimmed when setup
can definitively determine that your account cannot manage credentials on the app.

**Do this:** add the missing `user_impersonation` permission, enterprise application or
credential in Entra, correct a federated credential subject to the exact value setup
shows, and choose **Recheck**, or choose **Continue** to proceed with the warning. No
action is needed for app registrations that already have the permission, an enterprise
application and a correctly configured authentication method. The new **Create a new
application manually (with instructions)** and **Search for an existing application by
name** options are optional.

### Guided Setup Requests The GitHub Workflow Scope

**You'll see:** guided setup signs in to GitHub with the `workflow` scope, and an existing
GitHub CLI OAuth login that lacks it opens GitHub to add the scope before setup continues.
Setup creates and updates `.github/workflows` files, which GitHub rejects for OAuth
credentials without that scope. Fine-grained and App tokens are not refreshed
automatically.

**Do this:** approve the scope request. If you decline, run
`gh auth refresh -h github.com -s workflow` and rerun, or grant **Workflows: Read and
write** to a fine-grained token. Until the credential has the permission, a push fails
with `refusing to allow an OAuth App to create or update workflow ... without 'workflow'
scope`.

### Apply Configuration Opens A Pull Request

**You'll see:** APPLY-CONFIG pushes an `apply-config` branch and opens a pull request into
the default branch, instead of committing to the default branch. It needs no secret. On
GitHub, the built-in token cannot change files under `.github/workflows/`, so the pull
request puts the regenerated workflow files in `replace-github-workflows/` and its
description explains how to apply them. On Azure DevOps, the pipeline uploads the
`apply-config-files` artifact only when the pull request cannot be created.

**Do this:** on GitHub, enable **Allow GitHub Actions to create and approve pull requests**
under **Settings > Actions > General > Workflow permissions**. Guided setup turns it on;
manual setup must do it. Then merge the pull request, delete `.github/workflows`, and rename
`replace-github-workflows` to `.github/workflows`. BUILD fails until you do. The BUILD check
comes from the shared build action, so it applies once your caller's shared workflow
reference includes this change (the default `stable` reference does after the next release).
On Azure DevOps, run guided setup once (`setup-azdo.ps1`
without `-ApplyConfig`) so the Build Service can create branches and pull requests. See
[apply configuration](../config/github-secrets.md#apply-configuration).

### Azure DevOps Pipeline Names Include The Repository Name

**You'll see:** the pipelines setup creates are named `<repository>-BUILD`,
`<repository>-EXPORT`, `<repository>-IMPORT` and `<repository>-DEPLOY-<branch>`. Existing
pipelines named `BUILD`, `EXPORT`, `IMPORT` or `DEPLOY-<branch>` are renamed in place when
their repository matches, and generated DEPLOY callers reference the qualified BUILD name.
Without the qualified names, two application repositories in one project both named
`BUILD` make the DEPLOY pipeline resource ambiguous and BUILD completion no longer starts
DEPLOY.

**Do this:** run the interactive setup script once for the application repository so it
renames the existing pipelines and rewrites the DEPLOY caller's BUILD reference. Running
`-ApplyConfig` alone keeps the current BUILD reference, because that mode does not change
pipeline definitions. Check that the existing pipelines were renamed instead of
duplicated. If you created pipelines manually, rename them to include the repository
name.

### GitHub BUILD Workflow Requires Regeneration

**You'll see:** BUILD fails before any job runs with a template error such as
`The following format string references more arguments than were supplied:
{0}-{1}-{2}-{3}` when BUILD validation is disabled, which is the default. The generated
run name had four placeholders but only three values.

**Do this:** regenerate `.github/workflows/BUILD.yml` by running
`setup-github.ps1 -ApplyConfig -Commit` from the application repository, or by running the
APPLY-CONFIG workflow. The corrected generator supplies the fourth value.

### GitHub DEPLOY Selects The Requested BUILD's Source Branch

**You'll see:** a DEPLOY workflow dispatched with a numeric `build-run-name`, or a BUILD
started through `repository_dispatch` from EXPORT, fails with
`Selected BUILD branch 'main' does not match deployment branch 'develop'` even though the
selected BUILD built `develop`. The shared resolver read Release lists as one nested
array, so it missed the branch in the Release metadata and fell back to the run's
`head_branch` (`main` for dispatch runs).

**Do this:** update the application's shared workflow source to a ref that contains the
resolver fix, or re-run setup to update the shared workflow repository. No configuration
change is required.

### Caller Pipelines And Workflows Are Generated From `alm-config.psd1`

**You'll see:** BUILD, DEPLOY, EXPORT and IMPORT pipelines or workflows stop immediately
with a shared template version error: the caller file is missing the version the shared
templates expect, or carries an older one. The error names the setup script and the ref
the caller points to, and asks you to regenerate the caller. Interactive setup no longer
offers to create or edit those files by hand.

**Do this:** treat the generated caller files as read-only. Change configuration only in
`alm-config.psd1`, then regenerate the callers by running
`setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig` from the application
repository, or by running the APPLY-CONFIG pipeline or workflow that setup added to the
repository, which applies the committed `alm-config.psd1` and commits the regenerated
files. See [GitHub manual setup](../setup/github-manual-setup.md) or
[Azure DevOps manual setup](../setup/azdo-manual-setup.md).

### Setup Publishes Every Branch In One Change

**You'll see:** guided setup asks once where to publish, instead of once per branch, and
writes the workflows or pipelines for every configured branch in a single commit or pull
request. Applying committed configuration with `-ApplyConfig -Commit`, or with the
APPLY-CONFIG pipeline or workflow, opens a pull request into the repository's default branch.

**Do this:** when reviewing the publication, check that every configured branch appears
in the single change. To review the changes before they are merged, run the
APPLY-CONFIG pipeline or workflow with its preview option enabled (or
`-ApplyConfig -PreviewOnly` on a workstation); `-ApplyConfig -Commit` always opens a pull
request instead of committing directly.

### Shared Repository Checks Run Automatically

**You'll see:** setup now checks the shared repository when it opens an existing
repository and again after you select a different shared repository. The former
**Check and update shared repository version** step is now
**Define shared repository update strategy**. It shows **No action needed** when the
repository already matches, or is ahead of, the configured ref, and only asks for
fast-forward, alignment, rebase, reset, or leave when an update is required. A failed
check is shown on the step and can be retried without restarting setup.

**Do this:** no action is needed for an up-to-date repository; you no longer need to open
the step just to run the check. Choose the update strategy only when setup reports that
one is required. On GitHub, the chosen strategy runs during **Apply changes**. On Azure
DevOps, the chosen strategy runs immediately so the preview uses the updated template
source.

### Guided Setup Defers More Writes Until Apply

**You'll see:** GitHub shared workflow repository reconciliation and client-secret
rotation wait for **Apply changes**, and creating a shared repository or Entra
application asks for confirmation first. The preview marks changes already applied during
setup as **Already applied**.

**Do this:** review the preview before applying if you relied on the version step or
credential step completing immediately. Declining a creation confirmation returns to the
menu or repository-name prompt without creating anything. With `-ApplyConfig`, no
repository version changes are made.

### Declined DEV Environments Stay Disabled

**You'll see:** guided setup previously rediscovered a `Dev-<branch>` environment for a
branch where you chose not to configure DEV, showed it in the branch menu, and wrote
`developmentEnvironment` back to `alm-config.psd1`.

**Do this:** run guided setup once for the application repository, open each affected
branch and choose **Disable DEV environment**, then complete the setup. Saving regenerates
`alm-config.psd1` without the unintended `developmentEnvironment` entry.

## Configuration

### Filtered Placeholders Download DotLiquid

**You'll see:** dependency installation downloads the `DotLiquid` NuGet package from
nuget.org the first time and caches it under `HOME/.alm4dataverse/tools/nuget`.
Configured setting values can use `$(NAME | filter)`, for example
`$(YAMMER_LINK | url_encode)`, in addition to the existing `$(NAME)` form. The
default is version `2.3.260` in `nugetDependencies`.

**Do this:** allow the dependency installation step to reach nuget.org. No
configuration change is required unless you pin a different version or add another
NuGet library to `nugetDependencies`. Versions must be exact. See
[NuGet dependencies](../config/alm-config.md#nuget-dependencies) and
[placeholder filters](../config/alm-config.md#placeholder-filters).

### Configuration Data Uses The Declarative `data` Setting

**You'll see:** the supplied `alm-config.psd1` template no longer ships the
`data/system/export.ps1` and `data/system/import.ps1` example hooks or lists them under
`hooks`. BUILD packages folders configured under `data` automatically, so `assets` no
longer needs a `data` entry for those folders.

**Do this:** for simple table-to-folder copies, move each table from your hook scripts to
a `data` entry in `alm-config.psd1` and remove the corresponding hook registration. See
[Version configuration data](versioning-configuration-data.md) for the guide and
[Advanced data import and export with hooks](../config/example-hooks/data-import-export.md)
for the hook-based approach that remains supported.
Existing hook scripts keep working: nothing changes for repositories that still register
them and list their folders in `assets`. The JSON folder, `deletions` and `files` layout is
compatible, so migrate one table at a time.

### `mappingFile` And Solution-Level `buildCommands` Were Removed

**You'll see:** configuration validation fails and names the unsupported setting.

**Do this:** replace `mappingFile` with a `mappings` list on the solution, and solution-level
`buildCommands` with `buildCommand` entries on the mappings that produce the files. ALM4Dataverse
now generates the SolutionPackager mapping file itself. See
[build processing](../config/alm-config.md#build-processing).

### Mapping Support Needs A Newer Data Module

**You'll see:** BUILD or EXPORT stops early, saying a `-MappingFile` parameter is
unavailable and asking you to update the module.

**Do this:** remove any old `Rnwood.Dataverse.Data.PowerShell` pin from
`scriptDependencies`, or raise it to the version in
[`alm-config-defaults.psd1`](../../alm-config-defaults.psd1).

## Builds And Deployments

### Old Builds Lack Newer Deployment Helpers

**You'll see:** on Azure DevOps, DEPLOY fails with "The selected build artifact does not
include pipelines/scripts/connect-az.ps1".

**Do this:** run BUILD on the upgraded shared ref and deploy the new build. A build
keeps the deployment scripts it was built with, so an upgrade never changes old builds.
DEPLOY reports a missing helper instead of loading one from a different version.

### GitHub Gate Tags Were Renamed

**You'll see:** with `manual-gate-tag` promotion, a later stage refuses a build that
already passed its predecessor before the upgrade.

**Do this:** gates are now `deployed/<build-name>/<environment>`, not
`<build-name>/deployed/<environment>`. Redeploy the same build through the predecessor
stages to record the new gates, after checking that your hooks are safe to repeat. Don't
create gate tags by hand. See [deployment tags](deploying.md#deployment-tags).

### Older Environment Pointers Lack Release Metadata

**You'll see:** CLEANUP-RELEASES deletes a GitHub Release that is still deployed, because
the environment's `deployed/<environment>` pointer is an older lightweight tag without the
Release metadata that cleanup protects.

**Do this:** before the first cleanup after upgrading, redeploy the current build to each
environment (or deploy a new one) so its pointer is rewritten with the metadata. See
[GitHub Release cleanup](building-releases.md#github-release-cleanup).

## Secrets

### Azure DevOps Secrets Must Be Listed In The Caller

**You'll see:** a hook or `DataverseEnvVar_*` setting stored as a **secret** variable in
a variable group arrives empty.

**Do this:** list those variable names in the caller's `secretVariables` parameter
instead of editing the shared templates. Earlier releases had no supported way to pass
them. See
[secret values](../config/azdo-environment-variable-group.md#secret-values).

### GitHub Immutable OIDC Subjects

**You'll see:** after accepting setup's offer to enable immutable OIDC subjects, Azure
sign-in fails with a subject mismatch for a credential that setup didn't create.

**Do this:** the setting applies to the whole repository. Setup updates the credentials it
manages; update any other federated credentials that trust this repository to the
immutable format. See
[federated credential setup](../config/github-secrets.md#entra-id-federated-credential-setup).

## Setup

### `-UseDeviceAuthentication` Is Ignored

**You'll see:** setup chooses browser or device-code sign-in automatically even though
you passed the switch.

**Do this:** nothing. Setup signs in with a browser when the host can open one and shows
a device code when it cannot, such as in a Dev Container, SSH session or CI. The switch
is still accepted so existing commands don't fail.

### Branch Environments Must Be Configured In `alm-config.psd1`

**You'll see:** if `alm-config.psd1` has no `branches` map but the repository already has
DEPLOY or BUILD workflows or pipelines, interactive setup shows a notice that it has
converted those existing settings into `branches`. The branches are saved to
`alm-config.psd1` when setup completes, and the file-change review shows the diff. This
one-time conversion reads the committed workflow or pipeline files; it is the only time
setup does so. After the `branches` map is committed, those files are no longer read for
branch settings. If the conversion fails, setup says so and starts with empty branch
mappings, so you re-enter the values.

Repositories without legacy evidence start with the repository's default branch and empty
environment mappings.

**Do this:** in interactive setup, check the converted branches and environments, then
commit `alm-config.psd1`. If conversion failed, configure the branch and its environments
again, then commit the file. To regenerate the caller files afterward, run
`setup-github.ps1 -ApplyConfig` or `setup-azdo.ps1 -ApplyConfig` from the application
repository. See [setup metadata and branch environments](../config/alm-config.md#setup-metadata-and-branch-environments).

`-ApplyConfig` does not offer the branch, environment, solution, BUILD validation or OIDC
editors. To change those settings, edit and commit `alm-config.psd1`, then run
`-ApplyConfig` again to regenerate the caller files.

### Re-Running Setup Keeps More Of Your Files

Re-running setup now keeps an existing `AGENTS.md`, files under `data/` and, on Azure
DevOps, `secretVariables` lists and extra DEPLOY stage parameters. Earlier releases
overwrote them, so check whether a previous re-run removed customizations you still need.
See [re-running setup](updating.md#re-run-setup-carefully).
