# Power Pages Sites

Choose the route by how the site is stored. Run `pac pages list -v` if you don't know which
[data model](https://learn.microsoft.com/en-us/power-platform/alm/power-pages/portals-alm) a site uses.

| Site | Use | What tends to go wrong |
| --- | --- | --- |
| Classic site, kept as files that the Power Platform CLI (PAC) downloads and uploads. A standard data model site has to use this route because its content can't go in a solution. | [Classic Power Pages sites](#classic-power-pages-sites), below | Recorded deletions reach every environment. Site settings keep development values unless a deployment profile changes them. |
| Single-page application that you build with npm | A solution's [code sites](#power-pages-code-sites) | The site isn't active after its first upload. Development values are compiled into the bundle. |
| Enhanced data model or code site that already ships as solution components | Nothing. The solution carries it. | Pages and tables added after the site joined the solution [aren't included automatically](https://learn.microsoft.com/en-us/power-platform/alm/power-pages/portals-alm#enhanced-data-model-sites). Add them before each EXPORT. |

Use one route for each site. An upload writes directly to the target, so a site that is also in a managed
solution can end up with direct changes that hide the solution's later updates.

With every route, someone must [check the site itself](#check-the-site-not-the-upload) after deployment.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | A Power Pages site must release with your solutions. |
| Where is it in setup? | **Configure classic Power Pages sites**, or **Configure plug-ins, Code Apps and web resources** for a site built with npm |
| Which setting is it? | `classicPowerPagesSites`, or `codeSites` on a solution |
| Which command? | [`classic-pages`](../cli/classic-pages.md), [`solution`](../cli/solution.md) |
| What should you know first? | Use one route for each site. Somebody must check the site after deployment. |

## Classic Power Pages sites

These are Power Pages sites that are exchanged with the
[`pac pages`](https://learn.microsoft.com/en-us/power-platform/developer/cli/reference/pages)
download and upload commands, using the folder layout described in
[Power Pages in source control](https://learn.microsoft.com/en-us/power-pages/configure/power-platform-cli).
"Classic" here means the site's content is managed as a folder of files rather than
as a solution component or a built code site; it works with the standard (`1`) and
enhanced (`2`) data models.

### Configure in guided setup

Open the optional **Configure classic Power Pages sites** step.

![Classic Power Pages sites and actions in one menu](screenshots/classic-power-pages-sites.png)

Choose **Add a classic Power Pages site** (from the step or its setup-map subitem), then
answer:

1. **Name** – a short label that is unique in the repository.

   ![Name prompt](screenshots/classic-power-pages-name.png)
2. **Folder** – the repository folder that holds (or will hold) the downloaded site,
   chosen with the same repository browser as component mappings.

   ![Folder browser](screenshots/classic-power-pages-folder.png)
3. **Website id** – setup first asks whether to list the sites in the DEV environment
   ([list prompt](screenshots/classic-power-pages-list-sites.png)). If you say yes you
   pick from the list, or choose **Type a website id**
   ([site choice](screenshots/classic-power-pages-site-choice.png)); otherwise type the
   GUID ([website id prompt](screenshots/classic-power-pages-website-id.png)). Code
   sites are not listed because they belong to a solution.
4. **Data model** – standard (`1`, the default for classic sites) or enhanced (`2`).
   Picking a site from the list fills this in.

   ![Data model prompt](screenshots/classic-power-pages-data-model.png)
5. **Per-environment deployment profiles** – optional. Setup asks whether to set them
   ([question](screenshots/classic-power-pages-profiles-question.png)), then asks for
   one profile name per environment and a `*` default:

   ![Deployment profile prompt](screenshots/classic-power-pages-profile.png)

Configured sites appear as selectable rows in a table with their folder, data model,
deployment profiles and validation status. **Add** is above the table; **Done** is below.
Select a row to open the site actions, or use its **Remove** action to remove that site
directly. The edit form shows the current name, folder, website ID, data model and
deployment profiles as read-only fields with a direct Edit action beside each one.
**Remove site** and **Done** are below the fields. Removing a site only stops exporting
and deploying it; the folder stays, and uncommitted changes in it are kept when setup
publishes.

![Edit site form with current values and direct edit actions](screenshots/classic-power-pages-edit-site.png)

Removing a site asks for confirmation after you choose **Remove site**
([site actions](screenshots/classic-power-pages-remove.png)). Unknown keys you added
by hand inside an entry are preserved.

### Configure from the CLI

```powershell
./alm4d.ps1 classic-pages add ContosoPortal --path power-pages/contoso-portal `
  --website-id 00000000-0000-0000-0000-000000000000 --model-version 1
```

[`alm4d classic-pages`](../cli/classic-pages.md) doesn't set deployment profiles. Use guided setup for those.

### Settings

Setup and the CLI write each site to `alm-config.psd1`:

```powershell
classicPowerPagesSites = @(
    @{
        name = 'ContosoPortal'                       # Unique label used in logs
        path = 'power-pages/contoso-portal'          # Repository-relative site folder
        websiteId = '00000000-0000-0000-0000-000000000000'  # Site in the development environment
        modelVersion = 1                              # Optional: 1 (default) or 2
        deploymentProfiles = @{                       # Optional per-environment profiles
            '*'  = 'default'
            PROD = 'prod'
        }
    }
)
```

- `name` (required): Unique, case-insensitive label.
- `path` (required): Repository-relative folder for the site. It must not contain `..`,
  be absolute, or pass through a linked folder, and two sites cannot share a folder.
- `websiteId` (required): The GUID of the site in the development environment. EXPORT
  passes it to `pac pages download`. Find it with `pac pages list`.
- `modelVersion` (optional, default `1`): `1` for the standard data model or `2` for
  the enhanced data model. It is passed to both download and upload.
- `deploymentProfiles` (optional): A hashtable of environment name to PAC deployment
  profile name. See below.

Entries also accept [`dependsOn`](deployment-ordering.md).

### Export

EXPORT runs `pac pages download --overwrite` for each site after the
solutions have been exported and before configuration data and the `postExport` hook.
PAC downloads into a folder named after the site, so EXPORT downloads into a temporary
folder and copies the result into `path`. When `path` already has content, EXPORT first
downloads a copy of it, so PAC sees the previous environment manifest and can record
deletions. The deployment profile folder is not produced by PAC, so EXPORT keeps it. The
downloaded files are committed with the other exported changes.

### Build and deploy

BUILD copies each site folder into the artifact, including
`deployment-profiles` and `.portalconfig/manifest.yml`, but without the per-environment
`.portalconfig/*-manifest.yml` file. GitHub BUILD keeps the deletion manifest and PAC's language
metadata in both its workflow artifact and release archive without including other hidden files;
GitLab BUILD publishes the same files in its job artifact. DEPLOY runs
`pac pages upload` against the target environment
after solutions are imported and published, and before configuration data and the
`postDeploy` hook. Deployment does not pass `--forceUploadAll`: without an environment
manifest PAC already uploads everything. PAC uploads records in concurrent batches
internally; ALM4Dataverse still uploads configured sites one at a time because uploads
share the target environment and PAC profile. Deployment phase timings record each
classic and code site upload separately.

> [!NOTE]
> Deployment uses the PAC profile established by the connection step and the `--environment`
> URL of the target. The identity needs permission to write website content in the
> target environment.

### Per-environment deployment profiles

PAC [deployment profiles](https://learn.microsoft.com/en-us/power-pages/configure/power-platform-cli)
are files named `<site folder>/deployment-profiles/<name>.deployment.yml` that override
column values for chosen records. Profiles can read runner environment variables with
`${OS.VARIABLE_NAME}`, so secrets and URLs stay in the environment's variable group or
secrets rather than in the repository. DEPLOY selects the profile in this order:

1. the `deploymentProfiles` key that equals the deployment environment name
   (case-insensitive; this is the environment name from the `branches` configuration,
   passed to the deploy step as `ALM_ENVIRONMENT_NAME`);
2. the `'*'` key;
3. a profile named after the lower-cased environment name, when its file exists;
4. otherwise no profile is passed and PAC uses `default`.

A mapped profile whose file is missing fails BUILD and DEPLOY before the environment is
changed (DEPLOY checks it before settings, hooks, infrastructure and imports), so a site is never uploaded with values meant for another environment.

In guided setup, press Enter to keep a profile or type `-` to remove it. Profile names may use
letters, numbers, `.`, `_` and `-`.

### How deletions work

PAC tracks removed content with two manifest files in the `.portalconfig`
folder of the site folder:

- `.portalconfig/manifest.yml` records the records and files deleted in the development
  environment. Commit it. It applies to every upload, so each environment removes the
  same content.
- `.portalconfig/<environment-host>-manifest.yml` records what PAC last downloaded from or
  uploaded to that environment. Microsoft suggests keeping it out of source control. ALM4Dataverse
  EXPORT runs in a fresh checkout, so it needs the development environment's file from
  the previous export to detect what you deleted since. Commit that one file, and do not
  add `*-manifest.yml` to `.gitignore`. BUILD never copies the per-environment manifest
  into the artifact, so every deployment is a complete upload plus the deletions listed in
  `.portalconfig/manifest.yml`.

To delete content: run EXPORT first so the repository is current, delete the content in
the development environment, then run EXPORT again so `.portalconfig/manifest.yml` records the
deletion. The next BUILD and DEPLOY remove it from the other environments.

> [!WARNING]
> DEPLOY has no separate switch for deletions. Whatever `.portalconfig/manifest.yml` lists is removed from
> every target, so review changes to that file in the pull request as carefully as the pages themselves.

## Power Pages code sites

A solution's `codeSites` entry lists one or more repository-relative single-page-application
projects to build and upload with `pac pages upload-code-site`. Each project needs
`package.json`, `package-lock.json` (or `npm-shrinkwrap.json`) and `powerpages.config.json`
with `siteName` and `compiledPath`. BUILD and IMPORT run `npm ci` and `npm run build`,
then copy only `powerpages.config.json` and the `compiledPath` output into the artifact
after the same secret-file name checks as code apps. DEPLOY uploads the compiled site after
the solutions are published. Code sites support no deployment profiles, so keep
environment-specific values out of the compiled bundle and read them at run time. Code sites
need PAC CLI 1.44 or later, and the repository's pinned PAC version already satisfies it.
Do not also list the project in `assets`. A `codeSites` entry can be a path string or a
hashtable with `path` and optional `dependsOn`; see
[Deployment dependencies](deployment-ordering.md).

The first upload creates an inactive site in the target environment. Activate it before
the next upload to that environment: PAC updates the active site by name, but repeated
uploads before activation can create additional inactive sites. This also applies when
BUILD validation uploads to the same environment as DEPLOY. See Microsoft's
[activation instructions](https://learn.microsoft.com/en-us/power-pages/configure/create-code-sites#activate-and-test-your-site).

Guided setup discovers and edits code sites in [component mappings](component-mappings.md#code-sites).

## Check The Site, Not The Upload

A successful upload or import means the content was written. It doesn't mean visitors can use the site.
After deploying to a target:

1. **Activate** the site if this is its first deployment there.
2. **Open a changed page.** If the old version appears,
   [clear the server-side cache](https://learn.microsoft.com/en-us/power-pages/admin/clear-server-side-cache)
   before looking for a deployment fault.
3. **Try it without signing in.** Public pages should load and restricted pages shouldn't.
4. **Sign in as a user with only the intended web role.** Open a restricted page and submit a form. An
   administrator's session doesn't test table permissions.
5. **Check a value that differs by environment**, such as an API address or sign-in setting.

[Playwright tests](../usage/adding-ui-tests.md) can repeat the page checks after each deployment.
Don't fix what you find in the live site. The next deployment can overwrite the fix, or the fix can hide
the next deployment. Change it in development and release it.
