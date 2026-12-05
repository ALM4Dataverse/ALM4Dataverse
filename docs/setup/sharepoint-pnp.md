# SharePoint PnP templates

The guided setup menu includes an optional **Configure SharePoint PnP
templates** step. Use it to define one or more repository folders containing
SharePoint PnP provisioning templates.

![SharePoint PnP setup step and subitems](./screenshots/sharepoint-pnp-menu.png)

The setup stores only folder paths and environment-variable names. Site URLs
are supplied by the target Azure DevOps variable group or GitHub environment at
EXPORT and DEPLOY time. The default site URL variable is
`SHAREPOINT_SITE_URL`; an individual template set can override it.

Select a numbered template set to rename it or change its path, URL variable
override, or EXPORT setting. The number distinguishes sets if their names are
already duplicated, so setup can repair an invalid configuration. Add a set
when the repository contains templates for another site. Select **Done** to
return to setup and keep the changes.

EXPORT writes one XML file named after the set folder inside that folder. The
file name stays the same if you rename the set. BUILD and DEPLOY require every
configured set folder to contain at least one top-level XML file.

![SharePoint PnP template set menu](./screenshots/sharepoint-pnp-editor.png)

GitHub Actions uses provider-native federation and needs workflow permission
`id-token: write`, plus `AZURE_CLIENT_ID` and `AZURE_TENANT_ID`. For Azure
DevOps, use its native federation context when available, or provide a
refreshable `AZURE_FEDERATED_TOKEN_FILE` with `AZURE_CLIENT_ID`,
`AZURE_TENANT_ID`, and `AZURE_AUTHORITY_HOST` (`https://login.microsoftonline.com/`
for Azure public cloud). Do not use a one-time assertion file for long-running
provisioning. Use PnP.PowerShell 3.4.0 or later.

The Entra application also needs SharePoint permissions, not just Dataverse
access. `Sites.FullControl.All` with admin consent supports templates using all
handlers. If you use `Sites.Selected`, separately grant the application
appropriate access to every target site. Some handlers may also need Graph
application permissions. See the [full configuration and permissions
reference](../config/alm-config.md#sharepoint-pnp-template-sets).

For the configuration reference and CI variable requirements, see
[SharePoint PnP template sets](../config/alm-config.md#sharepoint-pnp-template-sets).
