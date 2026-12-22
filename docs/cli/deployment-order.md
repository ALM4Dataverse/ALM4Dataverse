# Deployment order commands

Inspect the deployment phases and dependencies that ALM4Dataverse resolves before a
deployment starts.

Deployment order is configured with `dependsOn` on data entries, infrastructure modules,
SharePoint PnP sets, classic Power Pages sites, CMR apps, solution code sites and named
hook steps. These commands read the resolved result so you can review the phase order and
what each step waits for without running a deployment.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d deployment-order plan` | Read | Required | Not required | No | Show the resolved deployment order and waits. |
| `alm4d deployment-order show` | Read | Required | Not required | No | Show deployment phases, aliases and hook slots. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d deployment-order plan` | none | none |
| `alm4d deployment-order show` | none | none |

`deployment-order show` lists the built-in phases in order with their accepted aliases,
whether the phase runs its configured hook and when it happens. `deployment-order plan`
resolves the configured items and named hook steps into those phases and prints each
step's phase and `dependsOn` references. When a dependency is unknown, self-referential or
cyclic, the command stops with `invalid_deployment_order` and the planner message; run
`alm4d config validate` after correcting the configuration.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Hook commands](hook.md)
- [Data commands](data.md)
- [Using the CLI from agents](agents.md)
