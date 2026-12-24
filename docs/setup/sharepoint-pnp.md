# SharePoint PnP templates

The guided setup menu includes an optional **Configure SharePoint PnP
templates** step. Use it to define one or more repository folders containing
SharePoint PnP provisioning templates.

![SharePoint PnP setup step and subitems](./screenshots/sharepoint-pnp-menu.png)

The setup stores only folder paths and environment-variable names. Site URLs
are supplied by the target Azure DevOps variable group or GitHub environment at
EXPORT and DEPLOY time. The default site URL variable is
`SHAREPOINT_SITE_URL`; an individual template set can override it.

Configured sets appear as rows in the editor table. Select a row to open its
read-only fields and choose **Edit** beside the name, path, URL variable override,
or EXPORT setting. Remove a set directly from its row or from the set's action
menu. The table keeps duplicate or invalid names distinguishable so setup can
repair them. The default site URL variable appears above the sets as a field with
its own **Edit** action. Add a set when the repository contains templates for
another site, or choose **Scaffold template set** to create a starter folder with a
minimal top-level XML template that can be replaced with a PnP PowerShell export.
Select **Done** to return to setup and keep the changes.

EXPORT writes one XML file named after the set folder inside that folder. The
file name stays the same if you rename the set. BUILD and DEPLOY require every
configured set folder to contain at least one top-level XML file.

![SharePoint PnP template set menu](./screenshots/sharepoint-pnp-editor.png)

Your Entra application needs SharePoint permissions as well as Dataverse access:
`Sites.FullControl.All` with admin consent supports templates that use all handlers, or
`Sites.Selected` requires separate access granted for every target site. Some handlers
may also need Microsoft Graph application permissions. Your CI platform must also be able
to supply a federated token for the application. Use PnP.PowerShell 3.4.0 or later.

See the [SharePoint PnP template sets reference](../config/alm-config.md#sharepoint-pnp-template-sets)
for federation prerequisites, CI variables, the full permission details and the
configuration reference.
