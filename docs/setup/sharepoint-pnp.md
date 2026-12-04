# SharePoint PnP templates

The guided setup menu includes an optional **Configure SharePoint PnP
templates** step. Use it to define one or more repository folders containing
SharePoint PnP provisioning templates.

![SharePoint PnP setup step and subitems](./screenshots/sharepoint-pnp-menu.png)

The setup stores only folder paths and environment-variable names. Site URLs
are supplied by the target Azure DevOps variable group or GitHub environment at
EXPORT and DEPLOY time. The default site URL variable is
`SHAREPOINT_SITE_URL`; an individual template set can override it.

Select a template set to change its path, URL variable override, or EXPORT
setting. Add a set when the repository contains templates for another site.

![SharePoint PnP template set menu](./screenshots/sharepoint-pnp-editor.png)

EXPORT and DEPLOY use the existing Azure workload identity federation
credentials. The provider environment must expose `AZURE_CLIENT_ID`,
`AZURE_TENANT_ID`, and `AZURE_FEDERATED_TOKEN_FILE`; no SharePoint site
credentials are stored in the repository configuration.

For the configuration reference and CI variable requirements, see
[SharePoint PnP template sets](../config/alm-config.md#sharepoint-pnp-template-sets).
