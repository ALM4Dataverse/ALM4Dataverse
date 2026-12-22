# Infrastructure module commands

Manage Bicep and Terraform deployment modules configured for the repository.

Each module sets its type, repository path and explicit deployment scope. BUILD packages module paths automatically.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d infrastructure-module add` | Configuration | Required | Not required | Yes | Add a Bicep or Terraform module. |
| `alm4d infrastructure-module list` | Read | Required | Not required | No | List infrastructure modules. |
| `alm4d infrastructure-module remove` | Configuration | Required | Not required | Yes | Remove an infrastructure module. |
| `alm4d infrastructure-module set` | Configuration | Required | Not required | Yes | Update an infrastructure module. |
| `alm4d infrastructure-module show` | Read | Required | Not required | No | Show an infrastructure module. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d infrastructure-module add` | `<path>` (required): repository-relative Bicep template or Terraform root configuration path. | `--type <bicep\|terraform>` (required for add): module type. `--scope-type <resourceGroup\|subscription\|managementGroup\|tenant>`: deployment scope. `--subscription-id <env-var>`: environment variable name supplying the subscription ID for `resourceGroup` or `subscription` scope. `--resource-group <env-var>`: environment variable name supplying the resource group for `resourceGroup` scope. `--parameters-json <json>`: JSON object mapping parameter names to environment-variable names or `{ "env": "...", "optional": true }` descriptors. `--depends-on <reference>` (repeatable): deployment steps or phases the module waits for. |
| `alm4d infrastructure-module list` | none | none |
| `alm4d infrastructure-module remove` | `<path>` (required): configured module path to remove. | none |
| `alm4d infrastructure-module set` | `<path>` (required): configured module path to update. | Same options as `infrastructure-module add`; only supplied properties change. |
| `alm4d infrastructure-module show` | `<path>` (required): configured module path to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
