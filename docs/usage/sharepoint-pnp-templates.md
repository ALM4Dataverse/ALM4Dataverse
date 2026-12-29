# SharePoint PnP Templates

Version SharePoint site structure — lists, pages, web parts and terms — as PnP
provisioning templates that travel through the same numbered build and ordered
deployment as your Dataverse solutions.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | Your app needs SharePoint lists, libraries or pages set up the same way in every site. |
| Where is it in setup? | **Configure SharePoint PnP templates** |
| Which setting is it? | `sharepointpnp` |
| Which command? | [`sharepoint`](../cli/sharepoint.md) |
| What should you know first? | Applying a template can overwrite edits that people made to the site. |

## Decide What The Template Owns

Applying a template can overwrite changes that people made to the site after the last release. Decide
which parts belong to the release and which belong to the site's owners before the first deployment to a
site in use.

EXPORT captures every type of content PnP supports, and DEPLOY applies everything in the XML files. There
is no setting to leave out pages or navigation. If you capture a whole site to release one document
library, you also release its home page.

- **The release owns the whole site.** Let EXPORT capture it, and tell site owners that direct edits can be
  lost.
- **The release owns part of a site.** Write or trim the XML so it contains only that part, then set
  `export = $false` so the next EXPORT doesn't capture the rest again. This is the safer default for a site
  people already use. Every XML file at the top of the folder is applied, so remove full captures from it.

Test the second deployment, not just the first. In a test site, apply the template, add a paragraph to
the home page and change a column that the release owns. Then deploy the same build again. The column
should return to its released state and the paragraph should still be there.

After each deployment, check the pages, lists, permissions and web parts people use. A template that
applied without errors doesn't prove the site works. See
[data and migration](../concepts/data-and-migration.md) for content that isn't structure.

## Configure In Guided Setup

Use the optional **Configure SharePoint PnP templates** step, or
[`alm4d sharepoint`](../cli/sharepoint.md). Add a row for each repository folder that holds
templates, and override the site URL variable where a set belongs to another site.
**Scaffold template set** creates a starter folder with a minimal template.

![SharePoint PnP template set menu](../setup/screenshots/sharepoint-pnp-editor.png)

## How It Fits The Lifecycle

1. Author each template set as a folder in the application repository containing one
   or more top-level PnP XML files.
2. Add the sets in guided setup or with the CLI. BUILD packages the configured paths
   automatically — they do not need to be repeated in `assets`.
3. EXPORT writes `<folder-name>.xml` into each set folder, where the name is the set
   folder's final path component; renaming the set does not rename its exported
   file. Set `export = $false` for sets you only deploy. EXPORT runs the `preExport`
   hook before retrieving templates, so the hook can prepare source-site state or
   refreshable federation credentials.
4. DEPLOY requires each configured folder to contain at least one top-level XML
   file, checks every set, the PnP.PowerShell module and commands, and the selected
   federation context before changing the target or running deployment hooks, then
   applies the templates.

From the CLI:

```powershell
./alm4d.ps1 sharepoint add core-site --path sharepoint/core-site
./alm4d.ps1 sharepoint add intranet-site --path sharepoint/intranet-site `
  --site-url-env SHAREPOINT_INTRANET_SITE_URL --export off
```

`--site-url-env` applies only to the set you name. Both routes write the same entries to `alm-config.psd1`:

```powershell
sharepointpnp = @{
    sets = @(
        @{ name = 'core-site'; path = 'sharepoint/core-site' }
        @{
            name = 'intranet-site'
            path = 'sharepoint/intranet-site'
            siteUrlEnvironmentVariable = 'SHAREPOINT_INTRANET_SITE_URL'
            export = $false
        }
    )
}
```

The repository configuration contains paths and environment-variable names only —
never a site URL. Each set resolves its site URL from its own
`siteUrlEnvironmentVariable`, or `SHAREPOINT_SITE_URL` by default. To change the default for
every set, use **Default site URL variable** in guided setup, which writes a top-level
`siteUrlEnvironmentVariable`. The CLI has no option for it. A set can also
declare [`dependsOn`](../setup/deployment-ordering.md).

## Per-Environment Values

Your GitHub, Azure DevOps or GitLab configuration must define the selected variable for each
EXPORT and DEPLOY target: the target variable group on Azure DevOps, the target
environment or repository variables on GitHub, or the GitLab environment-scoped project
variable. Configure the required identity variables
and any refreshable token file in the pipeline environment rather than creating them in a
deployment hook.

On GitHub Actions the workflow must allow `id-token: write` and provide
`AZURE_CLIENT_ID` and `AZURE_TENANT_ID`; PnP PowerShell requests fresh federation
assertions as needed. On Azure DevOps, native federation works where
available; the workload-identity file fallback requires `AZURE_FEDERATED_TOKEN_FILE`,
`AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_AUTHORITY_HOST` (for Azure public
cloud, `https://login.microsoftonline.com/`). GitLab jobs materialize the project's
`id_tokens` `ALM_OIDC_TOKEN` into `AZURE_FEDERATED_TOKEN_FILE` for PnP PowerShell, with
`AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and the GitLab federated credential for the project
and branch. Any token-file producer must refresh
the assertion during long-running provisioning.

## Prerequisites

- **PnP.PowerShell 3.4.0 or later**, pinned: add a `'PnP.PowerShell'` entry to
  `scriptDependencies` so BUILD records it and EXPORT, DEPLOY and IMPORT install the
  same version, for renewable native federation.
- **SharePoint permissions for the Entra application.** Dataverse access alone is not
  sufficient. For templates using all handlers, grant the application permission
  `Sites.FullControl.All` with admin consent. With `Sites.Selected`, grant the
  permission and separately assign the application appropriate access (normally
  `FullControl`) on every target site. Handlers that use Microsoft Graph may need
  additional Graph application permissions — grant only what the handlers in use
  require.

## Boundaries

- Template sets also work in repositories with `requiresDataverse = $false`; the site
  URL and federation values above are the only target configuration they need.
- Environment Analysis lists the packaged template files but does not compare them
  with a live SharePoint site; see
  [Environment Analysis](environment-analysis.md) for what reviewed-but-not-compared
  means.
- Review templates like code. Applying one can overwrite later site changes; see
  [what the template owns](#decide-what-the-template-owns).
