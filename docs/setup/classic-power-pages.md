# Configure classic Power Pages sites

A *classic* Power Pages site keeps its pages, templates and settings as files that the
Power Platform CLI (PAC) downloads from your DEV environment and uploads to later ones
(`pac pages download` and `pac pages upload`). The optional **Configure classic Power
Pages sites** step lists those sites in `classicPowerPagesSites` in `alm-config.psd1`.
It never blocks **Preview changes**, but apply stops if an entry is invalid.

Power Pages single-page-application *code sites* are different; map them in
[component mappings](component-mappings.md#code-sites). See the
[configuration reference](../config/alm-config.md#classic-power-pages-sites) for every
key and the [guided component mappings](../config/alm-config.md#guided-component-mappings)
reference for code sites.

## Prompt sequence

![Classic Power Pages sites and actions in one menu](./screenshots/classic-power-pages-sites.png)

Choose **Add a classic Power Pages site** (from the step or its setup-map subitem), then
answer:

1. **Name** – a short label that is unique in the repository.

   ![Name prompt](./screenshots/classic-power-pages-name.png)
2. **Folder** – the repository folder that holds (or will hold) the downloaded site,
   chosen with the same repository browser as component mappings.

   ![Folder browser](./screenshots/classic-power-pages-folder.png)
3. **Website id** – setup first asks whether to list the sites in the DEV environment
   ([list prompt](./screenshots/classic-power-pages-list-sites.png)). If you say yes you
   pick from the list, or choose **Type a website id**
   ([site choice](./screenshots/classic-power-pages-site-choice.png)); otherwise type the
   GUID ([website id prompt](./screenshots/classic-power-pages-website-id.png)). Code
   sites are not listed because they belong to a solution.
4. **Data model** – standard (`1`, the default for classic sites) or enhanced (`2`),
   passed to PAC as `--modelVersion`. Picking a site from the list fills this in.

   ![Data model prompt](./screenshots/classic-power-pages-data-model.png)
5. **Per-environment deployment profiles** – optional. Setup asks whether to set them
   ([question](./screenshots/classic-power-pages-profiles-question.png)), then asks for
   one profile name per environment and a `*` default:

   ![Deployment profile prompt](./screenshots/classic-power-pages-profile.png)

Configured sites appear as selectable rows in a table with their folder, data model,
deployment profiles and validation status. **Add** is above the table; **Done** is below.
Select a row to open the site actions, or use its **Remove** action to remove that site
directly. The edit form shows the current name, folder, website ID, data model and
deployment profiles as read-only fields with a direct Edit action beside each one.
**Remove site** and **Done** are below the fields. Removing a site only stops exporting
and deploying it; the folder stays, and uncommitted changes in it are kept when setup
publishes.

![Edit site form with current values and direct edit actions](./screenshots/classic-power-pages-edit-site.png)

Removing a site asks for confirmation after you choose **Remove site**
([site actions](./screenshots/classic-power-pages-remove.png)). Removing a site only
stops exporting and deploying it; the folder stays.
Unknown keys you added by hand inside an entry are preserved.

```powershell
classicPowerPagesSites = @(
    @{
        name               = 'Contoso Portal'
        path               = 'sites/contoso-portal'
        websiteId          = '00000000-0000-0000-0000-000000000000'
        modelVersion       = 1
        deploymentProfiles = @{ TEST = 'test'; PROD = 'prod'; '*' = 'default' }
    }
)
```

## Per-environment deployment profiles

PAC reads settings that differ per environment from
`<folder>/deployment-profiles/<profile>.deployment.yml`. Setup asks for a profile name
for each deployment environment of your branches, plus a `*` row used by every other
environment. Leave a row blank to skip it. When a row already has a profile, press Enter to keep it or type `-` to remove it. Profile names may use letters, numbers, `.`, `_` and `-`. Setup reports an error until each mapped profile's file exists in the site's `deployment-profiles` folder, because BUILD and DEPLOY fail on a missing file. With no mapping, DEPLOY uses a profile named
after the lower-cased environment if that file exists, otherwise PAC's default. Profile
files can hold `${OS.VARIABLE}` placeholders, which DEPLOY fills from environment
variables on the runner, so keep secrets out of the files.

## How deletions work

Setup does not create or edit these files, but it helps to know what they do:

- `.portalconfig/manifest.yml` in the site folder tracks what was deleted. Keep it in source control;
  `pac pages upload` applies it in every environment.
- The per-environment `.portalconfig/<environment-host>-manifest.yml` file records the state of the last DEV export.
  EXPORT keeps it committed so unattended exports can notice deletions, and BUILD leaves
  it out of the build artifact.
