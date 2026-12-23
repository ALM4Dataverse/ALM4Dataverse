# Dataverse requirement commands

Show or change whether every configured Power Platform environment includes Dataverse.

When the requirement is **No**, EXPORT, BUILD, DEPLOY, IMPORT and Environment Analysis
support Dataverse-independent features such as CMR apps, SharePoint PnP template sets,
assets and hooks. If Dataverse-dependent settings remain configured, EXPORT, BUILD,
DEPLOY and IMPORT reject the configuration, while setup and BUILD report `ALM-044`.
Environment Analysis marks Dataverse-backed surfaces that it cannot compare as
unassessed.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d dataverse-requirement set` | Configuration | Required | Not required | Yes | Set whether every Power Platform environment includes Dataverse. |
| `alm4d dataverse-requirement show` | Read | Required | Not required | No | Show whether every Power Platform environment includes Dataverse. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d dataverse-requirement set` | `<value>` (required): `yes` or `no`, or another accepted on/off boolean value. | none |
| `alm4d dataverse-requirement show` | none | none |

## Apply The Change

The commands update `requiresDataverse` in `alm-config.psd1`. Generated workflows and
pipelines embed the requirement, and platform environment resources are managed by
guided setup, so commit the configuration change and regenerate generated files with
[`setup --apply-config`](../setup/apply-committed-config.md) or re-run guided setup.
When switching to **No**, reopen **Choose branches and environments** in guided setup
to review Power Platform environment selections and service connections.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
- [Dataverse requirement configuration](../config/alm-config.md#dataverse-requirement)
- [Configure the Dataverse requirement in guided setup](../setup/dataverse-requirement.md)
