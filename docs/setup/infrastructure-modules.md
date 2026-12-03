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
will provide its value.

Setup validates the declaration but never reads those environment variables. BUILD
and deployment resolve them later, fail when a declared variable is absent, and
accept a variable that is present with an empty value. Keep secrets out of
`alm-config.psd1`.

See the [module configuration reference](../config/alm-config.md#bicep-and-terraform-modules) for the
complete declaration format.
