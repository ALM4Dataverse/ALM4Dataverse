# Application Repository Layout

An application repository holds everything specific to one application: solution
source, its ALM configuration, data, hooks and the small workflow or pipeline files that run the
shared automation. This page shows what a typical repository contains after setup and
a first EXPORT, and who changes each part.
GitLab CI projects use the [GitLab quickstart](../getting-started/quickstart-gitlab.md) or
[GitLab manual setup](../setup/gitlab-manual-setup.md): each job clones the shared project
into `alm` and runs from generated `.gitlab-ci.yml` instead of the GitHub workflow or Azure
DevOps pipeline folders.

## Typical Layout

```text
alm-config.psd1                 # ALM configuration: solutions, assets, hooks, options
alm4d.ps1                        # Starts the CLI; `./alm4d.ps1 setup` opens setup
AGENTS.md                       # Instructions for AI coding agents
solutions/
  ContosoCore/                  # Unpacked solution, written by EXPORT
    Other/Solution.xml          #   includes the solution version
    ...
  ContosoApp/
data/
  contoso_category/             # Example configuration data folder, written by EXPORT
    <record-id>.json
    deletions/                  # Removed records, processed at deployment
.github/workflows/              # GitHub Actions workflows: BUILD, EXPORT, IMPORT,
                                #   DEPLOY-<branch>, CLEANUP-RELEASES
pipelines/                      # Azure DevOps pipelines: BUILD, EXPORT, IMPORT, DEPLOY-<branch>
.gitlab-ci.yml                  # GitLab CI pipeline: generated shared jobs for all operations
```

Only one platform's files run: `.github/workflows/` on GitHub, `pipelines/` on Azure
DevOps, and `.gitlab-ci.yml` on GitLab. Setup generates most workflows or pipelines from
`alm-config.psd1`. A small set of files is copied as static starters instead: on GitHub,
`APPLY-CONFIG.yml` and `CLEANUP-RELEASES.yml`; on Azure DevOps, `APPLY-CONFIG.yml`. On
GitLab, `.gitlab-ci.yml` is generated and each job clones the shared GitLab project into
`alm`. Setup also copies `alm4d.ps1`, `AGENTS.md` and the initial `alm-config.psd1`
template. It copies only your platform's files. Repositories set up with `v1.59.0` or earlier
can also contain the other platform's folder, such as `pipelines/APPLY-CONFIG.yml` on GitHub.
That folder does nothing, so you can delete it; setup doesn't remove it or add it back.
Additional folders are yours to add, for example `plugins/`, `webresources/` or
`code-apps/` for components built from source; see
[Adding Dataverse components](../usage/adding-dataverse-components.md).

## Who Changes What

| Path | Changed by | Notes |
| --- | --- | --- |
| `solutions/<unique-name>/` | **EXPORT** | Deleted and re-created from the development environment on every export. Hand edits are lost at the next EXPORT unless the same change is made in Dataverse. Review it in pull requests; don't edit it directly. |
| `solutions/<unique-name>/Other/Solution.xml` version | **EXPORT** | Incremented when the solution changes. See [version increments](../usage/exporting-changes.md#version-increments). |
| `alm-config.psd1` | **Setup** and the CLI, or you | Solution list and order, configuration data, assets, hooks, mappings and options. See the [configuration reference](../config/alm-config.md). |
| `alm4d.ps1` | **Setup** | Run this launcher from an application clone to start the CLI. Run `./alm4d.ps1` for help or `./alm4d.ps1 setup` to [change an existing setup](../setup/automated-setup.md#re-running-setup). |
| `data/` folders configured under `data` | **EXPORT** | Records are written and committed by EXPORT; BUILD packages the folders automatically. See [version configuration data](../usage/versioning-configuration-data.md). |
| Hook scripts and their supporting folders | You, plus your export hooks | Export hooks can write files here, which EXPORT then commits. Package deployment hook files as assets. |
| Source projects mapped into solutions | You | Built during BUILD by `buildCommand` mappings. Projects own their analyzer packages and configuration; ALM4Dataverse checks the recommended baseline and reports `ALM-100` to `ALM-114` warnings. See [recommended static analysis](../setup/static-analysis.md). |
| Workflows/pipelines | **Setup** | Generated from `alm-config.psd1` and not edited by hand; each file carries a notice and a shared template version that stops stale files. Change the configuration in guided setup, which regenerates them. If you edit the file or use the CLI, commit it and run APPLY-CONFIG. See [re-running setup](../usage/updating.md#re-run-setup-carefully). |
| `AGENTS.md` | Setup creates it, then you | Setup never overwrites it once it exists. Add application-specific agent notes. |

## Static Analysis

Source projects own their analyzer packages and ESLint or MSBuild configuration.
ALM4Dataverse checks that detected npm and .NET projects use the recommended baseline
and reports gaps as advisory configuration warnings without editing project files.
Guided setup and the CLI edit only the `staticAnalysis` settings in `alm-config.psd1`.
See [recommended static analysis](../setup/static-analysis.md) for the packages, shared
defaults, ownership boundary and warning behavior.

## What Never Goes In The Repository

- Client secrets, tokens, passwords or connection strings. Store them in the CI
  platform; see [GitHub secrets](../config/github-secrets.md),
  [Azure DevOps variable groups](../config/azdo-environment-variable-group.md) or
  [GitLab variables and secrets](../config/gitlab-variables.md).
- Target-specific values such as connection IDs and Dataverse environment-variable
  values. These are supplied per target at deployment time.
- Build output, such as `bin/`, `obj/`, `node_modules/` or `dist/`. Add a `.gitignore`
  for the source projects you add. BUILD regenerates mapped outputs.
- Customer or personal data exported by hooks unintentionally. Choose tables and
  columns deliberately.

## What BUILD Packages

BUILD turns a commit of this repository into an artifact. It packs each folder under
`solutions/`, copies the paths listed in `assets`, and adds the configuration, a snapshot
of the shared deployment scripts and a dependency lock. Everything a deployment hook
needs at deploy time must therefore be listed in `assets`. See
[artifact layout](../usage/building-releases.md#artifact-layout).

## Related Pages

- [Glossary](glossary.md)
- [ALM configuration reference](../config/alm-config.md)
- [Recommended static analysis concept](../setup/static-analysis.md)
- [Configuration warnings](../config/configuration-warnings.md)
- [Writing hooks](../usage/writing-hooks.md)
