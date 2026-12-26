# Adding Dataverse Components

Use this page to get common Dataverse components into an ALM4Dataverse release.
For the full solution configuration reference, see [Solutions](../setup/solutions-and-solution-checker.md#solution-settings). For export, build, and
deployment behavior, see [Exporting changes](exporting-changes.md),
[Building releases](building-releases.md), and [Deploying](deploying.md).
For Azure resources used by your application, see
[Adding Azure resources](adding-azure-resources.md).

Each section starts with guided setup, then gives the [`alm4d` command](../cli/overview.md) for scripts,
agents and quick edits. Both write `alm-config.psd1` for you and check the result, so you rarely need to
edit that file by hand. Run setup from your application repository with `./alm4d.ps1 setup`. The matching
file entries are there for reviewing a change or maintaining the file yourself.

Some components need work in each target that a solution can't do for you. Check
[what the solution doesn't supply](#check-what-the-solution-doesnt-supply) before planning a release.

Guided setup and the `alm4d scaffold` commands can create starter source projects for
plug-ins, web resources, Power Apps Code Apps, Power Pages code sites, infrastructure
modules, SharePoint PnP template sets, Fabric workspaces and deployment hooks. They use
published tools where available and add the analyzer, lint, test and dependency-update
configuration needed by the shared configuration warnings. See
[guided component mappings](../setup/component-mappings.md#scaffolding-starter-projects)
and [scaffold commands](../cli/scaffold.md).

## Organization-Wide Settings

Some environment switches aren't solution components. In guided setup, open **Configure environment
settings** and choose **Add setting**. Search for the setting, enter its value, and choose whether DEPLOY
applies it before or after the release.

The same choices are available from the command line. This example turns on Power Apps component framework
(PCF) controls and Code Apps, allows unmanaged customizations during deployment, then blocks them afterward:

```powershell
./alm4d.ps1 setting set IsCustomControlsInCanvasAppsEnabled --value '$true'
./alm4d.ps1 setting set PowerApps_AllowCodeApps --phase power-platform --value '$true'
./alm4d.ps1 setting set IsLockdownOfUnmanagedCustomizationEnabled --phase orgdb --value '$false'
./alm4d.ps1 setting set IsLockdownOfUnmanagedCustomizationEnabled --phase post-deploy-orgdb --value '$true'
```

<details>
<summary>Config file equivalent</summary>

```powershell
organizationSettings = @{
    IsCustomControlsInCanvasAppsEnabled = $true
}

orgDbOrgSettings = @{
    IsLockdownOfUnmanagedCustomizationEnabled = $false
}

postDeployOrgDbOrgSettings = @{
    IsLockdownOfUnmanagedCustomizationEnabled = $true
}

powerPlatformSettings = @{
    PowerApps_AllowCodeApps = $true
}
```

</details>

The post-deployment values are applied near the end, so a deployment that fails partway can leave the
block off. Check it after any failure. See
[block direct changes](../concepts/solution-layers.md#block-direct-changes).

See the detailed [organization and Power Platform settings configuration](../setup/configuration-settings.md)
before applying environment-wide changes. Power Platform API setting names have no
complete public catalog; while changing a setting in the Power Platform admin center
(PPAC), inspect the request in your browser's developer tools Network tab.

## Security Assignments

Security role and column security profile definitions usually ship inside a solution, but
their environment-specific assignments do not. Use **Advanced > Security assignments** in guided setup
to assign roles, column security profiles, or owner-team membership after deployment. See
[Security assignments](security-assignments.md).

## Power BI and Fabric Workspaces

Workspace-scoped Power BI and Microsoft Fabric items, such as semantic models, reports,
notebooks, lakehouses and data pipelines, are added in guided setup's **Configure Power BI and Fabric
workspaces** step or with [`alm4d fabric`](../cli/fabric.md). BUILD packages
their Git-format item folders and DEPLOY runs the pinned Fabric CLI with target
workspace GUIDs and parameter values supplied by each target environment. See
[Deploying Power BI and Fabric workspaces](powerbi-fabric.md).

## Configuration Data

Configuration and reference records that are not solution components can be released with your
solutions. In guided setup, open **Configure data** and choose **Add an entry** to pick a table, its
columns and the natural key that identifies each record. EXPORT writes them to JSON folders, BUILD packages
the folders, and DEPLOY, IMPORT and BUILD validation create or update them after solutions are
imported. List referenced tables before the tables that look them up.

The CLI adds the same entries, one command each:

```powershell
./alm4d.ps1 data add contoso_category
./alm4d.ps1 data add contoso_setting --columns contoso_name --columns contoso_value
```

The CLI has no option for the natural key. Set it in guided setup, or with `idProperties` in the file.

<details>
<summary>Config file equivalent</summary>

```powershell
@{
    data = @(
        @{ tableName = 'contoso_category' }
        @{
            tableName    = 'contoso_setting'
            idProperties = @('contoso_name')
        }
    )
}
```

</details>

See [Version configuration data](versioning-configuration-data.md) for scope, FetchXML,
natural keys, removal handling and every property.

## Solutions

Create or select a solution in Power Apps, set its publisher and unique name, then add
components in that solution. See Microsoft's
[Create a solution in Power Apps](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/create-solution)
guide for the maker-portal steps.

Then tell ALM4Dataverse about it. In guided setup, open **Configure solutions**, add the solution from
your development environment and use **Move up** and **Move down** to set the order. Or use the CLI with
the solution's unique name:

```powershell
./alm4d.ps1 solution add ContosoCore
./alm4d.ps1 solution add ContosoApp
```

<details>
<summary>Config file equivalent</summary>

```powershell
@{
    solutions = @(
        @{ name = 'ContosoCore' }
        @{ name = 'ContosoApp' }
    )
}
```

</details>

Keep solutions in dependency order: a solution that depends on another solution should
come after it. [`solution move`](../cli/solution.md) changes the order from the command line. If the
application already has the solution, no configuration change is needed to add components to it.

### Check what the solution doesn't supply

Open the page for each component you use. It covers what to prepare, the order to deploy and how to
check the result.

| Component | Configure in ALM4Dataverse | Prepare or check yourself |
| --- | --- | --- |
| [Canvas app](../components/canvas-apps.md) | Add its solution and set its environment values. | App sharing, access to data, and a test as an ordinary user. |
| [Cloud flow](../components/flows.md) | [Set target connection IDs](../setup/dataverse-runtime-values.md) and the [process owner](../setup/solutions-and-solution-checker.md#process-owners). | Connection consent and sharing, then one real run. |
| [Desktop flow](../components/flows.md#desktop-flows-need-a-machine) | Include the desktop flow and the cloud flow that calls it. | Machines, unattended capacity, Windows credentials and one real run. |
| [Custom connector](../components/custom-connectors.md) | Put it in its own solution, listed before the solutions that use it. | The connection, its sharing and the API host in use. |
| [Copilot Studio agent](../components/copilot-studio.md) | Add its solution after its dependencies. See [attachment-name repair](../setup/build-export-tuning.md#agent-file-attachment-workaround). | Publishing, channels, knowledge permissions and answers. |
| [Power Platform dataflow](../components/dataflows.md) | Deploy its tables, but leave the dataflow's solution out of **Configure solutions**. | A person imports it, reconnects it and checks a new refresh. |

An approval can hold a release while a person performs a task. It doesn't perform the task or supply evidence that it worked.

## Plug-ins

### Plug-in Packages (Preferred)

For a Dataverse plug-in package (`PluginPackage` solution component with dependent
assemblies), follow Microsoft's instructions to [create and register a plug-in package
using PAC CLI](https://learn.microsoft.com/en-us/power-platform/developer/howto/cli-create-package)
or [using Visual Studio](https://learn.microsoft.com/en-us/power-platform/developer/howto/vs-create-package).

**Simple workflow:** Build and register or update the package in DEV, add the package
and required plug-in types and steps to the solution, then run EXPORT. If this is a new
solution, add its unique name as described in [Solutions](#solutions).

**Build and map the package from repository source:** Create the package project in
`plugins/Contoso.Plugins/` using Microsoft's instructions above. This rebuilds the
package from the latest source during BUILD and includes it in the published solution,
so code changes don't require registering the package in DEV and exporting it again.

In guided setup, open **Configure plug-ins, Code Apps and web resources** and choose **Add a mapping**.
Setup finds projects in the repository, suggests the build command and checks the path against the
exported solution. From the CLI:

```powershell
./alm4d.ps1 solution mapping add ContosoPlugins --type FileToFile `
  --source plugins/Contoso.Plugins/bin/Release/Contoso.Plugins.1.0.0.nupkg `
  --destination pluginpackages/Contoso.Plugins/package/Contoso.Plugins.nupkg `
  --build-name 'Build Contoso plug-in package' --build-executable dotnet `
  --build-arguments build --build-arguments plugins/Contoso.Plugins/Contoso.Plugins.csproj `
  --build-arguments=--configuration --build-arguments Release
```

<details>
<summary>Config file equivalent</summary>

Merge this property into the solution's existing entry in `solutions`:

```powershell
@{
    name = 'ContosoPlugins'
    mappings = @(
        @{
            type = 'FileToFile'
            source = 'plugins/Contoso.Plugins/bin/Release/Contoso.Plugins.1.0.0.nupkg'
            destination = 'pluginpackages\Contoso.Plugins\package\Contoso.Plugins.nupkg'
            buildCommand = @{
                name = 'Build Contoso plug-in package'
                executable = 'dotnet'
                arguments = @('build', 'plugins/Contoso.Plugins/Contoso.Plugins.csproj', '--configuration', 'Release')
            }
        }
    )
}
```

</details>

Use the actual package output filename and the package path and filename from the
unpacked solution. The build command runs during BUILD, so build the package before EXPORT
as well. See the [SolutionPackager mapping reference](../setup/component-mappings.md#mapping-reference)
for path rules.

### Traditional Plug-in Assemblies

Use Microsoft's guides to [write a plug-in](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/write-plug-in)
and [register a plug-in](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/register-plug-in).
Register or update the assembly and its plug-in types and steps in DEV, and include the
required components in the solution you export.

**Simple workflow:** Register or update the assembly in DEV as part of the solution and
run EXPORT.

**Build the DLL from repository source:** Create the project at
`plugins/Contoso.Plugin/Contoso.Plugin.csproj`, then choose **Add a mapping** in the same setup step.
This builds the checked-in project and packages its latest DLL with the solution, so source changes
don't require registering the assembly in DEV and exporting it again. From the CLI:

```powershell
./alm4d.ps1 solution mapping add ContosoPlugins --type FileToFile `
  --source plugins/Contoso.Plugin/bin/Release/Contoso.Plugin.dll `
  --destination PluginAssemblies/Contoso.Plugin.dll `
  --build-name 'Build Contoso plug-in' --build-executable dotnet `
  --build-arguments build --build-arguments plugins/Contoso.Plugin/Contoso.Plugin.csproj `
  --build-arguments=--configuration --build-arguments Release
```

<details>
<summary>Config file equivalent</summary>

Merge this property into the solution's existing entry in `solutions`:

```powershell
@{
    name = 'ContosoPlugins'
    mappings = @(
        @{
            type = 'FileToFile'
            source = 'plugins/Contoso.Plugin/bin/Release/Contoso.Plugin.dll'
            destination = 'PluginAssemblies\Contoso.Plugin.dll'
            buildCommand = @{
                name = 'Build Contoso plug-in'
                executable = 'dotnet'
                arguments = @('build', 'plugins/Contoso.Plugin/Contoso.Plugin.csproj', '--configuration', 'Release')
            }
        }
    )
}
```

</details>

The build command runs during BUILD, not EXPORT. For an existing solution, the mapped
source path must be available when EXPORT compares the previous package. See the
[SolutionPackager mapping reference](../setup/component-mappings.md#mapping-reference).

### Managed Identities

A plug-in that calls an Azure resource can use a Dataverse managed identity instead of a
stored secret. The plug-in package or assembly must be signed, and the `managedidentity`
record must be a solution component bound to the component in DEV.

In guided setup, open **Configure solutions**, select the solution, then choose **Advanced settings** and
**Managed identities**. Use a `$(VARIABLE_NAME)` placeholder for the application ID so deployment replaces
the exported one with each environment's value. The CLI can't edit managed identities.

<details>
<summary>Config file equivalent</summary>

```powershell
@{
    name = 'ContosoPlugins'
    managedIdentities = @(
        @{
            name            = 'contoso-keyvault'
            applicationId   = '$(CONTOSO_KEYVAULT_APP_ID)'
            certificatePath = 'certs/contoso-plugin-signing.cer'
            component       = @{
                type = 'PluginPackage'
                name = 'contoso_Contoso.Plugins'
            }
        }
    )
}
```

</details>

BUILD validates the record and binding, DEPLOY and IMPORT patch the target application and
tenant IDs before import, and the deployment report contains the federated identity
credential values. See [Deploy plug-in managed identities](managed-identities.md) for the
full setup, signing and troubleshooting walkthrough.

## Web Resources

### Simple Web Resources

For a small static JavaScript, HTML, CSS, or image file, use the
[Microsoft web resource instructions](https://learn.microsoft.com/en-us/power-apps/maker/model-driven-apps/create-edit-web-resources)
to add it to the solution in DEV, then run EXPORT.

**Map repository files into the solution:** Create
`webresources/contoso/` and put the static files there. This keeps the files in source control
and includes the latest files in the published solution during BUILD, without manually
adding each change to the DEV solution and exporting it again.

In guided setup, open **Configure plug-ins, Code Apps and web resources** and choose **Add a mapping**.
From the CLI:

```powershell
./alm4d.ps1 solution mapping add ContosoApp --type Folder `
  --source webresources/contoso --destination WebResources/Contoso
```

<details>
<summary>Config file equivalent</summary>

Merge this property into the solution's existing entry in `solutions`:

```powershell
@{
    name = 'ContosoApp'
    mappings = @(
        @{
            type = 'Folder'
            source = 'webresources/contoso'
            destination = 'WebResources\Contoso'
        }
    )
}
```

</details>

For an individual file, use `FileToFile` instead. These mappings put files into the
solution package, so don't list them as assets too. Keep package paths consistent with the
web-resource names referenced by the app. See the
[mapping reference](../setup/component-mappings.md#mapping-reference) for path rules.

### Bundled Web Resources (for example, Vite)

Vite's [production build guide](https://vite.dev/guide/build) describes its default
`dist` output.

**Simple workflow:** Build locally, add the files from `dist` as web resources in the
DEV solution, then run EXPORT.

**Build and map repository output:** Keep the Vite project and lockfile in
`webresources/contoso/`. A mapping with a build command builds
the project during BUILD and packs `dist`, so each release includes the latest source
and generated files without manually uploading them to DEV and exporting again.

BUILD runs only the command you give a mapping, and a hosted runner starts without
`node_modules`. Add a script to the project's `package.json` that restores the locked packages
first:

```json
{
  "scripts": {
    "build": "vite build",
    "build:package": "npm ci && npm run build"
  }
}
```

Then choose **Add a mapping** in guided setup, with `dist` as the source and the script as the build
command. From the CLI:

```powershell
./alm4d.ps1 solution mapping add ContosoApp --type Folder `
  --source webresources/contoso/dist --destination WebResources/Contoso `
  --build-name 'Build Contoso web resources' --build-executable npm `
  --build-arguments run --build-arguments build:package `
  --build-working-directory webresources/contoso
```

<details>
<summary>Config file equivalent</summary>

Merge this property into the solution's existing entry in `solutions`:

```powershell
@{
    name = 'ContosoApp'
    mappings = @(
        @{
            type = 'Folder'
            source = 'webresources/contoso/dist'
            destination = 'WebResources\Contoso'
            buildCommand = @{
                name = 'Build Contoso web resources'
                executable = 'npm'
                arguments = @('run', 'build:package')
                workingDirectory = 'webresources/contoso'
            }
        }
    )
}
```

</details>

A change to the source alone doesn't raise the solution version. See
[raise the solution version](../setup/component-mappings.md#raise-the-solution-version) before
releasing one.

Configure Vite's output and asset paths so the HTML resource and every emitted file
resolve correctly after upload to Dataverse, then test them from the deployed app.

The build command runs during BUILD only. EXPORT does not run it, and mapped
source paths for an existing solution must be available when EXPORT reconstructs and
compares the previous package. See [Build Processing](../setup/component-mappings.md#mapping-reference)
and [Export Processing](../setup/build-export-tuning.md#export-concurrency) for these mapping
requirements and other supported options.

## Power Apps Code Apps

Follow Microsoft's [Code Apps quickstart](https://learn.microsoft.com/en-us/power-apps/developer/code-apps/how-to/create-an-app-from-scratch)
to create the app. Keep its project and npm lockfile in source control.

In guided setup, open **Configure plug-ins, Code Apps and web resources** and choose **Add a Code App**.
From the CLI, give the owning solution the project's path in the repository:

```powershell
./alm4d.ps1 solution set ContosoApp --code-app code-apps/ContosoCodeApp
```

<details>
<summary>Config file equivalent</summary>

```powershell
@{
    name = 'ContosoApp'
    codeApps = @('code-apps/ContosoCodeApp')
}
```

</details>

BUILD and IMPORT install dependencies and run each app's build before packaging it.
The artifact contains only `power.config.json` and the configured `buildPath`
output needed by deployment; project metadata, dependencies, secret/credential
files, and linked paths are excluded. Files under the build output whose names look
like secrets or keys fail the build; the [`codeApps` setting](../setup/solutions-and-solution-checker.md#solution-settings)
lists the rejected names. This filename policy does not detect arbitrary secret content.
By default, DEPLOY and IMPORT patch the built files into the app's existing component in
the owning solution before importing it. The Code App must already be included as a root
component in that solution; otherwise deployment fails before any solution is imported.
To use `pac code push` after import instead, change **Code app publish method** in the solution's
**Advanced settings**, or run `./alm4d.ps1 solution set ContosoApp --publish-method pac`. Don't list code
app projects as assets.

The PAC method requires a tenant-scoped Power Platform API RBAC role; Dataverse
permissions alone aren't sufficient. See
[Assign roles to service principals](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment).
The solution-package default avoids this broader permission requirement. See
[solution settings](../setup/solutions-and-solution-checker.md#solution-settings) for details and
[Node.js for Code Apps](../setup/runtime-dependencies.md#nodejs-version) for version
selection and conditional installation.

## Power Pages sites

Two kinds of Power Pages content are supported besides what travels in solutions.
[Power Pages sites](../setup/classic-power-pages.md) explains how each one is released.

- **Classic sites** (content stored as a folder of files, with the standard or enhanced
  data model) are added in guided setup's **Configure classic Power Pages sites** step or with
  [`alm4d classic-pages`](../cli/classic-pages.md). EXPORT downloads each site with
  `pac pages download`, BUILD packs the folder, and DEPLOY runs `pac pages upload` using
  a deployment profile chosen for the target environment. Commit the site folder,
  including `.portalconfig/manifest.yml` and the development environment's `.portalconfig/*-manifest.yml`, so
  deletions you make in development reach the other environments. See
  [Classic Power Pages sites](../setup/classic-power-pages.md#classic-power-pages-sites) for the
  format, per-environment profiles and the delete-and-export workflow.
- **Code sites** (single-page applications) belong to a solution. Choose **Add a Code Site** in
  **Configure plug-ins, Code Apps and web resources**, or use
  [`alm4d solution code-site`](../cli/solution.md). They are built with npm and uploaded with `pac pages upload-code-site`. See
  [Power Pages code sites](../setup/classic-power-pages.md#power-pages-code-sites).

Interactive setup can discover both from the development environment in the optional
component-mappings step.
