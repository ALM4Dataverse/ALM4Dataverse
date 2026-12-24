# Adding Dataverse Components

Use this guide to get common Dataverse components into an ALM4Dataverse release.
For the full solution configuration reference, see [Solutions](../setup/solutions-and-solution-checker.md#solution-settings). For export, build, and
deployment behavior, see [Exporting changes](exporting-changes.md),
[Building releases](building-releases.md), and [Deploying](deploying.md).
For Azure resources used by your application, see
[Adding Azure resources](adding-azure-resources.md).

> **Concepts first:** Use the [component playbooks](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/overview/) to identify what won't travel in the package and who verifies each component.

Guided setup and the `alm4d scaffold` commands can create starter source projects for
plug-ins, web resources, Power Apps Code Apps, Power Pages code sites, infrastructure
modules, SharePoint PnP template sets, Fabric workspaces and deployment hooks. They use
published tools where available and add the analyzer, lint, test and dependency-update
configuration needed by the shared configuration warnings. See
[guided component mappings](../setup/component-mappings.md#scaffolding-starter-projects)
and [scaffold commands](../cli/scaffold.md).

## Organization-Wide Settings

Some environment switches aren't solution components. Configure them in `alm-config.psd1`
with `organizationSettings` or `orgDbOrgSettings` to apply them before deployment;
use `postDeployOrganizationSettings` or `postDeployOrgDbOrgSettings` to apply values
after deployment. For example, enable Power Apps component framework (PCF) controls and
Code Apps, allow unmanaged customizations during deployment, then block them afterward:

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

See the detailed [organization and Power Platform settings configuration](../setup/configuration-settings.md)
before applying environment-wide changes. Power Platform API setting names have no
complete public catalog; while changing a setting in the Power Platform admin center
(PPAC), inspect the request in your browser's developer tools Network tab.

## Security Assignments

Security role and column security profile definitions usually ship inside a solution, but
their environment-specific assignments do not. Use `securityAssignments` to assign roles,
column security profiles, or owner-team membership after deployment. See
[Security assignments](security-assignments.md).

## Power BI and Fabric Workspaces

Workspace-scoped Power BI and Microsoft Fabric items, such as semantic models, reports,
notebooks, lakehouses and data pipelines, are configured under `fabric`. BUILD packages
their Git-format item folders and DEPLOY runs the pinned Fabric CLI with target
workspace GUIDs and parameter values supplied by each target environment. See
[Deploying Power BI and Fabric workspaces](powerbi-fabric.md) and the
[configuration reference](powerbi-fabric.md).

## Configuration Data

Configuration and reference records that are not solution components can be versioned
with the `data` setting. EXPORT writes them to JSON folders, BUILD packages
the folders, and DEPLOY, IMPORT and BUILD validation create or update them after solutions are
imported. List referenced tables before the tables that look them up:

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

See [Version configuration data](versioning-configuration-data.md) for scope, FetchXML,
natural keys and removal handling, and the
[configuration data reference](versioning-configuration-data.md) for every
property.

## Solutions

Create or select a solution in Power Apps, set its publisher and unique name, then add
components in that solution. See Microsoft's
[Create a solution in Power Apps](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/create-solution)
guide for the maker-portal steps.

Add the solution's unique name to `solutions` in the root hashtable in
`alm-config.psd1`. Merge it into the existing settings rather than replacing other
configuration. For example, a minimal root hashtable with two solutions is:

```powershell
@{
    solutions = @(
        @{ name = 'ContosoCore' }
        @{ name = 'ContosoApp' }
    )
}
```

Keep solutions in dependency order: a solution that depends on another solution should
come after it. If the application already has the solution, no configuration change is
needed to add components to it.

### Check what the solution doesn't supply

| Component | Configure in ALM4Dataverse | Verify separately |
| --- | --- | --- |
| [Custom connector](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/components/custom-connectors/) and [cloud flow](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/components/cloud-flows/) | Put the connector solution before its consumers. [Map target connection IDs](../setup/dataverse-runtime-values.md) and set the process owner. | Consent, sharing, activation and one completed business event. |
| [Desktop flow](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/components/desktop-flows/) | Include the desktop and calling cloud flows, then check their target bindings. | Machine registration, capacity, unattended credentials and a real run. |
| [Canvas app](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/components/canvas-apps/) | Confirm the app survives the [solution export](exporting-changes.md) and pack round trip before adopting that source layout. | Test the published app with the intended role and data source. |
| [Copilot Studio agent](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/components/copilot-studio/) | Add its solution after dependencies. See [attachment-name repair](../setup/build-export-tuning.md#agent-file-attachment-workaround). | Publish and test channels, knowledge permissions and model behavior separately. A [harness migration](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/components/copilot-studio/) is not an import option. [Choose one source of truth](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/components/copilot-studio/) first. |
| Power Platform dataflow | Keep prerequisite solutions on the automated route. [Application users can't deploy dataflows](https://learn.microsoft.com/en-us/power-query/dataflows/dataflow-solution-awareness). Changing the package to unmanaged doesn't change the identity. | Use a separately controlled user import. [Restore target settings and reconcile a new refresh](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/components/dataflows/) before continuing. |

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
Add the `mappings` property to the existing `ContosoPlugins` solution entry inside your
`solutions` array; keep your other solutions and solution properties:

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

Use the actual package output filename and the package path and filename from the
unpacked solution. `buildCommand` runs during BUILD, so build the package before EXPORT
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
`plugins/Contoso.Plugin/Contoso.Plugin.csproj`, then add a `mappings` property to the
existing `ContosoPlugins` solution entry inside your `solutions` array. Keep your other
solutions and properties. This builds the checked-in project and packages its
latest DLL with the solution, so source changes don't require registering the assembly
in DEV and exporting it again:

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

The `buildCommand` runs during BUILD, not EXPORT. For an existing solution, the mapped
source path must be available when EXPORT compares the previous package. See the
[SolutionPackager mapping reference](../setup/component-mappings.md#mapping-reference).

### Managed Identities

A plug-in that calls an Azure resource can use a Dataverse managed identity instead of a
stored secret. The plug-in package or assembly must be signed, and the `managedidentity`
record must be a solution component bound to the component in DEV. Add the
`managedIdentities` property to the existing `ContosoPlugins` solution entry inside your
`solutions` array, keeping other solutions and properties. Add the per-environment
values there so deployment replaces the exported application ID:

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
`webresources/contoso/` and put the static files there. Add a `mappings` property to
the existing `ContosoApp` solution entry inside your `solutions` array; keep other
solutions and properties. This keeps the files in source control
and includes the latest files in the published solution during BUILD, without manually
adding each change to the DEV solution and exporting it again:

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

For an individual file, use `FileToFile` instead. These mappings put files into the
solution package; they do not go in `assets`. Keep package paths consistent with the
web-resource names referenced by the app. See the
[mapping reference](../setup/component-mappings.md#mapping-reference) for path rules.

### Bundled Web Resources (for example, Vite)

Vite's [production build guide](https://vite.dev/guide/build) describes its default
`dist` output.

**Simple workflow:** Build locally, add the files from `dist` as web resources in the
DEV solution, then run EXPORT.

**Build and map repository output:** Keep the Vite project and lockfile in
`webresources/contoso/`. Add a `mappings` property to the existing `ContosoApp` solution
entry inside your `solutions` array; keep other solutions and properties. This builds
the project during BUILD and packs `dist`, so each release includes the latest source
and generated files without manually uploading them to DEV and exporting again:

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
                arguments = @('run', 'build')
                workingDirectory = 'webresources/contoso'
            }
        }
    )
}
```

Configure Vite's output and asset paths so the HTML resource and every emitted file
resolve correctly after upload to Dataverse, then test them from the deployed app.

The `buildCommand` above runs during BUILD only. EXPORT does not run it, and mapped
source paths for an existing solution must be available when EXPORT reconstructs and
compares the previous package. See [Build Processing](../setup/component-mappings.md#mapping-reference)
and [Export Processing](../setup/build-export-tuning.md#export-concurrency) for these mapping
requirements and other supported options.

## Power Apps Code Apps

Follow Microsoft's [Code Apps quickstart](https://learn.microsoft.com/en-us/power-apps/developer/code-apps/how-to/create-an-app-from-scratch)
to create the app. Keep its project and npm lockfile in source control. Add the
repository-relative project path to the owning solution entry's `codeApps` property
inside your `solutions` array; keep your other solutions and properties:

```powershell
@{
    name = 'ContosoApp'
    codeApps = @('code-apps/ContosoCodeApp')
}
```

BUILD and IMPORT install dependencies and run each app's build before packaging it.
The artifact contains only `power.config.json` and the configured `buildPath`
output needed by deployment; project metadata, dependencies, secret/credential
files, and linked paths are excluded. Files under the build output whose names look
like secrets or keys fail the build; the [`codeApps` setting](../setup/solutions-and-solution-checker.md#solution-settings)
lists the rejected names. This filename policy does not detect arbitrary secret content.
By default, DEPLOY and IMPORT patch the built files into the app's existing component in
the owning solution before importing it. The Code App must already be included as a root
component in that solution; otherwise deployment fails before any solution is imported.
Set `codeAppPublishMethod = 'pac'` to use `pac code push` after import instead. Keep code
app projects out of `assets`.

The PAC method requires a tenant-scoped Power Platform API RBAC role; Dataverse
permissions alone aren't sufficient. See
[Assign roles to service principals](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment).
The solution-package default avoids this broader permission requirement. See
[solution settings](../setup/solutions-and-solution-checker.md#solution-settings) for details and
[Node.js for Code Apps](../setup/runtime-dependencies.md#nodejs-version) for version
selection and conditional installation.

## Power Pages sites

Two kinds of Power Pages content are supported besides what travels in solutions. See [how each site model changes a release](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/components/power-pages/).

- **Classic sites** (content stored as a folder of files, with the standard or enhanced
  data model) are listed in `classicPowerPagesSites`. EXPORT downloads each site with
  `pac pages download`, BUILD packs the folder, and DEPLOY runs `pac pages upload` using
  a deployment profile chosen for the target environment. Commit the site folder,
  including `.portalconfig/manifest.yml` and the development environment's `.portalconfig/*-manifest.yml`, so
  deletions you make in development reach the other environments. See
  [Classic Power Pages sites](../setup/classic-power-pages.md#classic-power-pages-sites) for the
  format, per-environment profiles and the delete-and-export workflow.
- **Code sites** (single-page applications) are listed in a solution's `codeSites`
  setting and are built with npm and uploaded with `pac pages upload-code-site`. See
  [Power Pages code sites](../setup/classic-power-pages.md#power-pages-code-sites).

Interactive setup can discover both from the development environment in the optional
component-mappings step.
