# Bicep and Terraform Modules

The **Bicep and Terraform modules** step in the Advanced settings menu lets you
maintain the top-level `modules` list in `alm-config.psd1`. Use **Add a module**,
then choose Bicep or Terraform and choose whether the module comes from a repository
path or a module source. Repository paths use the same folder and file browser as
component mappings, including search, breadcrumbs, refresh, and typed-path fallback.
Module sources are entered as the registry or Git source address supported by the
selected module type.

The module editor also provides a nested parameter editor. Add, update, or remove
each exposed module parameter and enter the name of the environment variable that
will provide its value. Mark a parameter optional when the module declares a
default; an absent optional variable is then omitted from deployment.

Choose the deployment scope and its subscription, resource group, management
group, or location values in the module editor. Setup validates the declaration
but never reads environment-variable values. BUILD validates local modules and
DEPLOY runs them before solution imports. Required variables fail when absent;
present-but-empty values are passed through. Keep secrets out of `alm-config.psd1`.

The shared dependency installer manages Azure CLI, Bicep CLI, and Terraform when
modules are configured. For the development workflow and state requirements, see
[Adding Azure resources](../usage/adding-azure-resources.md).

See the [module configuration reference](../config/alm-config.md#bicep-and-terraform-modules) for the
complete declaration format.
