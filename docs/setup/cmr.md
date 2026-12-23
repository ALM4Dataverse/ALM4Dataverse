# Configure Copilot Managed Runtime apps in guided setup

> [!NOTE]
> **PREVIEW and EXPERIMENTAL:** CMR automation uses a platform API that is still in
> preview and may change. See
> [Preview And Experimental Features](../usage/preview-features.md).

Both platform choices in [automated setup](automated-setup.md) include the optional
**Configure Copilot Managed Runtime apps** step. The experimental Copilot Managed
Runtime (CMR) settings control which CMR apps are exported, built and deployed, each
app's deployment mode and role assignment rules, and the CMR CLI and Node.js runtime
versions.

Whether environments include Dataverse is a separate repository setting in
[Configure Dataverse requirement](dataverse-requirement.md), above
**Choose branches and environments** on the setup map. This step refers to that setting
and works with either choice. For the full configuration contract, see
[Copilot Managed Runtime apps](../usage/copilot-managed-runtime-apps.md) and the
[configuration reference](../config/alm-config.md#copilot-managed-runtime-apps).

## Open the step

Select **Configure Copilot Managed Runtime apps** on the setup map. The setup-map
summary shows the number of configured apps and the CMR CLI and Node.js versions.
Closing the step without changes leaves the committed values in place; nothing is
written until you preview and apply the repository change.

![Guided setup map with the Copilot Managed Runtime apps step](./screenshots/cmr-step.png)

The editor shows a **CMR settings** form and a **Configured CMR apps** table. The
editor guidance points to **Configure Dataverse requirement** for `requiresDataverse`.
Use **Back** to leave the step without changing anything.

![Copilot Managed Runtime apps editor](./screenshots/cmr-editor.png)

## CMR settings and apps

Pin the CMR CLI and Node.js versions here; `--reset--` inherits the shared default. See
[CMR runtime versions](../usage/copilot-managed-runtime-apps.md#cmr-runtime-versions).

Select **Add CMR app** to add an entry, or select a row to edit its key, source-name
pattern, deployment mode, display-name template and overrides. Duplicate keys, duplicate
display names and invalid regular expressions are rejected. See
[CMR app entries](../usage/copilot-managed-runtime-apps.md#cmr-app-entries).

![Selecting a Power Platform environment, including one without Dataverse](./screenshots/power-platform-environment-selection.png)

![Editing a CMR app and its role assignment rules](./screenshots/cmr-app-editor.png)

## Override and role editors

Each app editor opens tables for connection reference overrides, `appSettings`
overrides, configuration files and role assignment rules.

![Connection reference metadata overrides](./screenshots/cmr-connection-reference-overrides.png)

![Dataset and data source metadata overrides](./screenshots/cmr-dataset-overrides.png)

![CMR app settings overrides](./screenshots/cmr-app-settings-overrides.png)

![CMR configuration files](./screenshots/cmr-configuration-files.png)

What each editor can change, and the rules deployment enforces, are in
[connection reference overrides](../usage/copilot-managed-runtime-apps.md#connection-reference-overrides),
[app settings overrides](../usage/copilot-managed-runtime-apps.md#app-settings-overrides),
[configuration files](../usage/copilot-managed-runtime-apps.md#configuration-files) and
[role assignment rules](../usage/copilot-managed-runtime-apps.md#role-assignment-rules).

## Environment values

CMR prerequisites are checked in each environment's **Environment values** item under
**Choose branches and environments**, which reports missing names. See
[Per-environment prerequisites](../usage/copilot-managed-runtime-apps.md#per-environment-prerequisites).

## Validation and apply

The editor shows validation errors inline and blocks **Done** until the draft is valid.
Preview and apply validate the same rules BUILD and DEPLOY enforce; see
[Validation rules](../usage/copilot-managed-runtime-apps.md#validation-rules).

Setup still discovers and configures platform environment resources for each branch.
When **Requires Dataverse** is **No** in
[Configure Dataverse requirement](dataverse-requirement.md), each environment's selected
or manually entered Power Platform environment ID is stored as
`POWER_PLATFORM_ENVIRONMENT_ID` in the GitHub environment/repository variables or Azure
DevOps variable group. Dataverse service-account steps, user provisioning and Azure
DevOps service connections are skipped. `CMR_CONNECTION_REF_<app-key>` and placeholder
values used by display names, role assignments, connection reference overrides, app
settings or configuration files remain ordinary platform environment variables or
secrets and are checked and listed under each environment's **Environment values**
item. Setup warns while a declared configuration file is absent from the repository,
because it cannot check that file's placeholders until it is present. See
[GitHub variables and secrets](../config/github-secrets.md) and
[Azure DevOps variable groups](../config/azdo-environment-variable-group.md).
