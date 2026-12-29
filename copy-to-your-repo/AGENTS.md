# Instructions for AI Agents

This application repository uses [ALM4Dataverse](https://github.com/ALM4Dataverse/ALM4Dataverse)
to export, build, and deploy Microsoft Dataverse solutions. Application-specific
configuration, unpacked solutions, source projects, and hooks belong in this repository;
the shared automation and detailed guides live in the ALM4Dataverse repository.

## Read The Docs For The Version In Use

The links below point at the latest stable documentation site. This repository may use
a different version of the shared code, and its behavior and settings can differ. Find
the version in use:

- **GitHub Actions:** the ref after `@` in `uses: ALM4Dataverse/ALM4Dataverse/...@<ref>`
  in `.github/workflows/*.yml`.
- **Azure DevOps:** the `ref` of the `ALM4Dataverse` repository resource in
  `pipelines/*.yml`. Without a `ref`, it is the default branch of the shared repository
  in the same Azure DevOps project; read the `docs` folder there.
- **GitLab CI:** `ALM_SHARED_REF` in `.gitlab-ci.yml` (the shared GitLab project is
  `ALM_SHARED_REPOSITORY`); read the matching tag or commit in that shared project or the
  `docs` folder there.

To read a page for a release version, replace `/stable/` with `/<version>/` in its
link, for example `/v1.38.0/`. Use `/latest/` for the main branch preview.

## Before Changing Anything

1. Read the task guide for [adding solutions, plug-ins, web resources, and Code Apps](https://alm4dataverse.github.io/stable/usage/adding-dataverse-components/).
2. Check the [ALM configuration reference](https://alm4dataverse.github.io/stable/config/alm-config/) and the relevant [export](https://alm4dataverse.github.io/stable/usage/exporting-changes/), [build](https://alm4dataverse.github.io/stable/usage/building-releases/), or [deployment](https://alm4dataverse.github.io/stable/usage/deploying/) guide.
3. Use and extend the solution list and mappings in `alm-config.psd1`. Dataverse components must be part of a solution; the `assets` setting only copies extra files into the build artifact.
4. Use the `data` setting in `alm-config.psd1` to version configuration records. Prefer it to a custom export/import hook for simple table-to-folder copies.
5. Prefer guided setup for `alm-config.psd1` edits. When a supported setting has no guided editor, check the configuration reference for the manual contract and the setup **Configuration ownership** report before editing the file by hand. Do not assume a value is unsupported because guided setup does not edit it.
6. Whenever deployment behavior is added or changed—including scripts, hooks, configured data, or infrastructure—check whether the read-only Environment Analysis (`COMPARE`) report covers its effects. This feature is PREVIEW and results could be incomplete or incorrect; keep that warning clear in user guidance. Do not treat missing findings as proof that there are no changes. If a surface cannot be assessed, make sure the report identifies that limitation as unsupported or unassessed with a reason; raise shared analyzer gaps with ALM4Dataverse maintainers.
7. Each npm project must use the `@alm4dataverse/dataverse-analyzers` ESLint preset and each .NET project (`.csproj`) must reference the `ALM4Dataverse.DataverseAnalyzers` NuGet analyzer package. Follow the [recommended static analysis setup guide](https://alm4dataverse.github.io/stable/setup/static-analysis/) and configure each project's own ESLint or MSBuild files; use **Advanced > Static analysis** to adjust checks and exclusions. BUILD reports `ALM-100` to `ALM-114` configuration warnings for gaps and never injects project configuration.

## Who Owns Which Files

- `solutions/<unique-name>/` is written by EXPORT, which deletes and re-creates it from
  the development environment. Don't edit it by hand: make the change in Dataverse
  and export, or keep the source in this repository and map it into the solution with
  `mappings` or `codeApps`, as the components guide describes.
- `alm-config.psd1`, `data/` folders configured under `data`, hook scripts and source
  projects belong to this application. Edit them freely; EXPORT rewrites records in the
  configured `data` folders.
- Supported `alm-config.psd1` settings that guided setup exposes should be changed
   through setup so validation, ownership reporting and all platform flows stay aligned.
  Run `./alm4d.ps1` for CLI help or `./alm4d.ps1 setup` to open setup for the application's configured shared version.
  Values that setup reports as preserved are still supported; edit them manually and
  keep the comments that explain their contract. If a fork adds a new configuration key,
  expose and classify it in the fork's setup source as described in the shared
  [maintainer guide](https://github.com/ALM4Dataverse/ALM4Dataverse/blob/main/.github/contributing/maintainers.md#configuration-format-changes).
- Application workflows and pipelines (`.github/workflows/`, `pipelines/` and
  `.gitlab-ci.yml`) are generated from `alm-config.psd1`; editing them directly is not
  supported and they carry a shared template version that stops stale files. Change
  `alm-config.psd1`, commit it, and apply it again to regenerate them: the repository's
  APPLY-CONFIG pipeline, workflow or GitLab `apply-config` job commits the regenerated
  files for you, or run `setup-github.ps1 -ApplyConfig`, `setup-azdo.ps1 -ApplyConfig` or
  `setup-gitlab.ps1 -ApplyConfig` locally. See
  [re-running setup](https://alm4dataverse.github.io/stable/usage/updating/#re-run-setup-carefully).

The [repository layout](https://alm4dataverse.github.io/stable/concepts/application-repository/)
page describes each file.

## Writing Hooks

Follow [writing hooks](https://alm4dataverse.github.io/stable/usage/writing-hooks/).
In short: a hook is a script with `param([hashtable]$Context)`, listed under `hooks` in
`alm-config.psd1`. Deployment hooks run from the build artifact, so their files must be
listed in `assets`. They also run during IMPORT and BUILD validation, and again on every
retry, so make them safe to repeat. Throw on failure.

## Checks Before Committing

- `Import-PowerShellDataFile ./alm-config.psd1` must succeed.
- Changed `.ps1` files must parse without errors.
- Run the owning project's build for any changed source project.

BUILD runs the full packaging checks when the change is pushed; review its result.

## Rules

- Never add credentials, tokens, connection strings or environment-specific secrets to
  source control. They belong in the CI platform's secrets, variable groups or
  environment-scoped GitLab project variables.
- Prefer the shared documentation and this repository's existing configuration over
  assumptions.
