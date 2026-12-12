# Bicep and Terraform Modules

The **Bicep and Terraform modules** step in the Advanced settings menu lets you
maintain the top-level `modules` list in `alm-config.psd1`. Use **Add a module**,
then choose Bicep or Terraform and select a repository file or folder. Repository
paths use the same folder and file browser as component mappings, including search,
breadcrumbs, refresh, and typed-path fallback.

Configured modules appear as rows in the editor table. Select a row to edit its
details or parameters, or use the row's **Remove** action; removal is also available
inside the selected module's action menu. **Done** returns to Advanced settings.

The module editor also provides a nested parameter editor. Add, update, or remove
each exposed module parameter and enter the name of the environment variable that
will provide its value. Mark a parameter optional when the module declares a
default; an absent optional variable is then omitted from deployment.

Choose the deployment scope in the module editor. For resource-group and
subscription scopes, enter the names of the environment variables that provide
the subscription ID and resource group for the target environment; the values
are not stored in `alm-config.psd1`. Management-group and location settings
remain configuration values. Setup validates the declaration but never reads
environment-variable values. BUILD validates local modules and DEPLOY runs them
before solution imports. Required variables fail when absent; present-but-empty
module parameter values are passed through. Keep secrets and target identifiers
out of `alm-config.psd1`. Terraform modules receive the resolved scope through
reserved `TF_VAR_alm_*` inputs documented in the configuration reference.

The shared dependency installer manages Azure CLI, Bicep CLI, and Terraform when
modules are configured. For the development workflow and state requirements, see
[Adding Azure resources](../usage/adding-azure-resources.md).

See the [module configuration reference](../config/alm-config.md#bicep-and-terraform-modules) for the
complete declaration format.
