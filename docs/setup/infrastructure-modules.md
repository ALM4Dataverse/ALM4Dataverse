# Bicep and Terraform Modules

The **Bicep and Terraform modules** step in the Advanced settings menu lets you
maintain the top-level `modules` list in `alm-config.psd1`. Use **Add a module**,
then choose Bicep or Terraform and select a repository file or folder. Repository
paths use the same folder and file browser as component mappings, including search,
breadcrumbs, refresh, and typed-path fallback.

The module menu also offers **Scaffold Bicep module** and **Scaffold Terraform module**
to create a starter module folder with `main.bicep` or `main.tf` and a README, then add
it to the module list with scope defaults you can edit. The scaffold refuses a folder
that already contains files so existing work is never overwritten.

![Prompt for a new infrastructure module folder](./screenshots/module-scaffold-folder.png)

Configured modules appear as rows in the editor table. Select a row to edit its
details or parameters, or use the row's **Remove** action; removal is also available
inside the selected module's action menu. **Done** returns to Advanced settings.

The module editor provides a nested parameter editor. Add, update, or remove each
exposed module parameter and enter the name of the environment variable that provides its
value. Mark a parameter optional when the module declares a default; an absent optional
variable is then omitted from deployment.

Choose the deployment scope in the module editor. For resource-group and subscription
scopes, enter the names of the environment variables that provide the subscription ID and
resource group for the target environment; the values are not stored in
`alm-config.psd1`. Management-group and location settings remain configuration values.
Setup checks the declaration without reading environment-variable values. Required
variables must exist when deployment runs. Keep secrets and target identifiers out of
`alm-config.psd1`.

> [!IMPORTANT]
> DEPLOY runs Terraform with `apply -auto-approve`. Approving a release does not approve a saved Terraform plan. If you must apply the exact reviewed plan, leave that module out of this deployment and use a separate gated infrastructure job. Changes to Azure survive a later failure in Dataverse.

BUILD validates local modules. By default DEPLOY runs them before solution imports. The shared
dependency installer manages Azure CLI, Bicep CLI, and Terraform when modules are
configured. For the development workflow and state requirements, see
[Adding Azure resources](../usage/adding-azure-resources.md).

See the [module configuration reference](../config/alm-config.md#bicep-and-terraform-modules)
for the complete declaration format, reserved Terraform scope inputs and validation
behavior.
