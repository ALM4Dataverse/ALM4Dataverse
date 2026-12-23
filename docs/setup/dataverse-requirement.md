# Configure the Dataverse requirement in guided setup

Use the **Configure Dataverse requirement** step to tell setup whether every Power
Platform environment in your repository includes Dataverse. The step appears on the
setup map above **Choose branches and environments**, before setup lists or configures
any branch environment.

For the full behavior and supported features, see
[Dataverse requirement](../config/alm-config.md#dataverse-requirement). For Copilot
Managed Runtime (CMR) settings, see
[Configure Copilot Managed Runtime apps](cmr.md).

## Open the step

Select **Configure Dataverse requirement** on the setup map. The step row shows
**Requires Dataverse: Yes** or **No**. Closing the step without changes leaves the
committed value in place, and nothing is written until you preview and apply the
repository change.

![Guided setup map with the Configure Dataverse requirement step](./screenshots/dataverse-requirement-step.png)

The editor shows a **Requirement** form with the **Requires Dataverse** setting. Select
the setting to change it, or choose **Done** to return without changing it.

![Dataverse requirement editor](./screenshots/dataverse-requirement-editor.png)

## Choose Yes or No

**Requires Dataverse** sets `requiresDataverse` in `alm-config.psd1`.

- **Yes** is the default. Every configured Power Platform environment must include
  Dataverse. Setup lists Dataverse environments and configures Dataverse service
  accounts, application users, security roles and Azure DevOps service connections.
- **No** is for repositories whose Power Platform environments do not include Dataverse.
  Setup lists Power Platform environments, including environments without Dataverse,
  and stores each selected or manually entered environment ID as
  `POWER_PLATFORM_ENVIRONMENT_ID`. Service-account, Dataverse user, role and Azure DevOps
  service-connection steps are skipped.

![Confirming the Dataverse requirement](./screenshots/dataverse-requirement-prompt.png)

With **No**, EXPORT, BUILD, DEPLOY, IMPORT and Environment Analysis support
Dataverse-independent features such as CMR apps, SharePoint PnP template sets, assets
and hooks. Dataverse-dependent settings such as solutions, Dynamics 365 apps and
configuration data are rejected by EXPORT, BUILD, DEPLOY and IMPORT until you remove
them or set **Requires Dataverse** back to **Yes**. Environment Analysis marks
Dataverse-backed surfaces that it cannot compare as unassessed. If any dependent
settings are still configured, setup and BUILD show the shared
[`ALM-042`](../config/warnings/alm-042-dataverse-dependent-settings-with-dataverse-disabled.md)
warning naming them. See
[Dataverse requirement](../config/alm-config.md#dataverse-requirement) for the complete
behavior and hooks.

Change this setting before configuring branch environments. If you change it after
configuring environments, reopen **Choose branches and environments** to review the
environment selections and required values.

## Validation and apply

Preview and apply validate the same Boolean rule that the pipelines enforce. The editor
does not change any environment or repository until you confirm **Apply changes**.

## Change the requirement from the CLI

The same setting is available without guided setup through the
[`dataverse-requirement` CLI commands](../cli/dataverse-requirement.md):

```powershell
./alm4d.ps1 dataverse-requirement show
./alm4d.ps1 dataverse-requirement set no --yes
```

The CLI validates the Boolean value and writes `requiresDataverse` to `alm-config.psd1`.
Commit the change, then run
[`./alm4d.ps1 setup --apply-config`](apply-committed-config.md) to regenerate workflows
and pipelines from committed configuration, or re-run guided setup to review environment
resources. When switching to **No**, reopen **Choose branches and environments** in
guided setup to review Power Platform environment selections and service connections.
Set the requirement back to `yes` before configuring Dataverse-dependent features.

## Related guides

- [Configure Copilot Managed Runtime apps](cmr.md) covers CMR apps, role assignment
  rules and CMR runtime versions. CMR apps work with either Dataverse requirement.
- [Dataverse and CMR environment values](dataverse-runtime-values.md) explains the
  per-environment values and when `POWER_PLATFORM_ENVIRONMENT_ID` is used.
- [Automated setup](automated-setup.md) covers the rest of the guided setup journey.
