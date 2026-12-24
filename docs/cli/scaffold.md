# Scaffold commands

Create starter source projects in a local application repository using the same
scaffolds as guided setup. Generated projects include the recommended analyzer, lint,
test and dependency-update configuration so they do not introduce ALM4Dataverse
configuration warnings.

These commands write files directly into the local checkout and do not stage a plan,
require `--yes`, or support `--change-set`. Review and commit the generated files with
your normal Git workflow. They require a local target and do not need a configured
version profile or authenticated platform session. New component, module, SharePoint
and Fabric project folders must not contain files, and a new hook script path must not
already exist. The Playwright command creates only missing files so it can upgrade an
existing UI test folder without replacing files.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d scaffold code-app` | Action | Required | Not required | Yes | Create a Power Apps Code App starter project. |
| `alm4d scaffold code-site` | Action | Required | Not required | Yes | Create a Power Pages code site starter project. |
| `alm4d scaffold fabric` | Action | Required | Not required | Yes | Create a Power BI and Fabric workspace starter. |
| `alm4d scaffold hook` | Action | Required | Not required | Yes | Create a deployment hook script starter. |
| `alm4d scaffold module` | Action | Required | Not required | Yes | Create a Bicep or Terraform infrastructure module starter. |
| `alm4d scaffold playwright` | Action | Required | Not required | Yes | Create a starter Playwright UI test project. |
| `alm4d scaffold plugin` | Action | Required | Not required | Yes | Create a Dataverse plug-in package or assembly starter project. |
| `alm4d scaffold sharepoint` | Action | Required | Not required | Yes | Create a SharePoint PnP template set starter. |
| `alm4d scaffold web-resource` | Action | Required | Not required | Yes | Create a static or Vite-bundled web resource starter project. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d scaffold code-app` | `<path>` (required): new repository-relative project folder. | `--display-name <name>`: app display name, default folder name. `--environment-id <id>`: environment used for `pa app init`. `--description <text>`: app description. |
| `alm4d scaffold code-site` | `<path>` (required): new repository-relative project folder. | `--site-name <name>`: Power Pages site name, default folder name. `--template <template>`: `react-ts`, `vue-ts` or `vanilla-ts`, default `react-ts`. |
| `alm4d scaffold fabric` | `<path>` (required): new repository-relative workspace folder. | `--name <name>`: workspace name, default folder name. |
| `alm4d scaffold hook` | `<path>` (required): new repository-relative `.ps1` or `.pwsh` script path. | `--stage <stage>` (required): lifecycle hook stage such as `preBuild`, `preDeploy` or `postDeploy`; run `alm4d schema --output json` or `alm4d deployment-order show` to see supported stages. |
| `alm4d scaffold module` | `<path>` (required): new repository-relative module folder. | `--type <type>`: `bicep` or `terraform`, default `bicep`. `--scope-type <scope>`: `resourceGroup`, `subscription`, `managementGroup` or `tenant`, default `resourceGroup`. `--name <name>`: module name, default folder name. |
| `alm4d scaffold playwright` | `<path>` (required): repository-relative Playwright test folder. | none |
| `alm4d scaffold plugin` | `<path>` (required): new repository-relative plug-in project folder. | `--kind <kind>`: `package` or `assembly`, default `package`. `--author <author>`: package author, default `ALM4Dataverse`. `--skip-signing <on\|off>`: skip strong-name signing. |
| `alm4d scaffold sharepoint` | `<path>` (required): new repository-relative template set folder. | `--name <name>`: template set name, default folder name. |
| `alm4d scaffold web-resource` | `<path>` (required): new repository-relative project folder. | `--name <name>`: web resource name, default folder name. `--kind <kind>`: `bundled` or `static`, default `bundled`. `--template <template>`: `vanilla-ts`, `react-ts` or `vue-ts`, default `vanilla-ts`. |

Published tools are used where they exist: `pac plugin init` for plug-ins, create-vite
for bundled web resources and code sites, Microsoft's Power Apps Code App template with
the Power Apps CLI for Code Apps, and `npm` for lockfiles. Output lists created and
skipped paths relative to the scaffold project folder, any manual follow-up warnings in
both `data.warnings` and the envelope `warnings`, and mapping metadata for configuration
commands such as `alm4d solution mapping add` and `alm4d solution add`. The
`data.dependencyUpdateConfig` field reports whether the root update configuration was
created or an existing file was preserved.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

Scaffold commands require a local target because remote targets resolve to temporary
snapshots; a remote selector fails with `local_target_required` before any snapshot is
created. Commit and publish generated files using your normal Git workflow. Generated
npm projects satisfy the shared analyzer and lint rules and include starter tests;
generated .NET plug-in projects include analyzer packages, recommended analyzer settings
and a test project. Setup also adds a root `renovate.json` when no dependency-update
configuration exists so the new project does not raise ALM-117. Existing Renovate,
Dependabot or other update configuration is preserved unchanged and a warning reminds
you to confirm it covers the new project.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
- [Guided component mappings](../setup/component-mappings.md)
- [Adding Dataverse components](../usage/adding-dataverse-components.md)
