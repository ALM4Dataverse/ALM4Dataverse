# Guided component mappings

GitHub and Azure DevOps setup share the same optional component-mapping step. It
appears after **Configure solutions** and helps map source-controlled plug-ins, Code
Apps, and grouped or bundled web resources into the selected solutions.

The step is optional: it never blocks **Preview changes** or **Apply changes**. The
main setup menu shows an amber warning when discovery finds a suitable component that
is not represented by a `mappings` or `codeApps` entry. Each configured mapping or Code
App appears as a selectable subitem with a mapping or Code App icon, and **Add a
mapping** and **Add a Code App** start those add flows directly from the setup map.

## Menu and prompt sequence

The complete browser surfaces are shown below. Console setup uses the same labels and
actions in the terminal menu.

### Main setup menu warning

The warning is visible without opening the optional step, so users can continue with
the rest of setup or address the missing mapping immediately.

![Optional component-mapping step with an unmapped warning](./screenshots/component-mapping-main-menu.png)

### Component mapping menu

The editor shows discovered components, their mapping status, source and destination,
then offers map, add, edit, remove, and refresh actions.

![Component mapping table and management menu](./screenshots/component-mapping-menu.png)

### Locating source files

Each guided mapping first lets the user browse existing repository files, add files to
the temporary setup checkout and refresh, enter a relative path or an absolute or
`%VARIABLE%` source, or skip the mapping.

**Browser setup** opens a visual repository picker instead of a menu: clickable
breadcrumbs, a filter box, an editable path field, up/refresh/fetch actions, and folder or
file tiles with project and Code App badges. **Console setup** renders the current folder
as a table above a searchable choice list, with the same markers and actions. Both rescan
the live working tree, so files added in another window appear after **Refresh**. Remote
refresh fast-forwards only when the checkout has no local changes.

![Source-file location choices](./screenshots/component-mapping-source-location.png)

### Mapping type

Custom plug-in and web-resource mappings can use `FileToFile`, `Folder`, or
`FileToPath`, matching the SolutionPackager contract.

![SolutionPackager mapping type choices](./screenshots/component-mapping-type.png)

### Solution destination

The destination prompt is prefilled from discovered component metadata when possible,
and remains editable for custom or unusual unpacked solution layouts.

![Solution package destination prompt](./screenshots/component-mapping-destination.png)

### BUILD command

Mappings that need a project build can add a BUILD-only executable, argument list,
working directory, optional log name and optional parallel setting. EXPORT never runs this
command, and editing a command preserves any other keys already present.

![BUILD command choice for a mapping](./screenshots/component-mapping-build-command.png)

### Code App publish method

Code Apps can patch the solution package before import (the default) or use PAC code
push after import.

![Code App publish method choices](./screenshots/component-code-app-publish-method.png)

The same Code App paths and publish method can be edited from a solution's **Advanced
settings** in the [Configure solutions](automated-setup.md#6-configure-solutions) step.
Changes made in either place persist to the same `codeApps` and `codeAppPublishMethod`
values.

### Editing configured entries

Existing mappings and Code App paths remain editable from the component menu. Editing
reopens the same field-level prompts and source browser used for new entries. The table
shows the mapped Code App project path or mapping source and destination, so the current
selection is visible before you edit it.

Leaving the step with **Done** or **Back** keeps the mappings added in that visit; nothing
is written until setup publishes the repository change.

![Editing a configured component mapping](./screenshots/component-mapping-edit.png)

### Folder browser and refresh

The browser rescans the filesystem every time it renders. **Refresh** (console:
**Refresh folder list from disk**) detects files added while setup is running. A separate remote-refresh action
fast-forwards a clean checkout after changes were committed and pushed elsewhere; it
refuses to overwrite local changes.

![Repository folder browser with refresh action](./screenshots/component-mapping-browser.png)

## Discovery and matching

Setup queries the selected DEV environment for:

- Plug-in packages and traditional plug-in assemblies.
- Canvas Apps whose `canvasapptype` is `4` (Code Apps).
- Code web resources grouped by their shared name prefix so a bundle can be mapped by
  one folder directive.

Existing `mappings`, `codeApps`, and unrelated solution properties are retained when
solution selection is refreshed. A Code App is considered mapped when its configured
project contains `power.config.json` with an `appDisplayName` matching the discovered
component. Plug-in and web-resource candidates are matched to configured mapping source
or destination text; the runtime remains the final validator for package paths and
build output.

## Adding files while setup is open

Setup uses a temporary clone or working tree of the selected application repository.
Users can:

1. Place files in that working tree and choose **Refresh** (console: **Refresh folder
   list from disk**).
2. Commit and push files from another checkout, then choose **Fetch `<branch>` from
   remote and refresh**.
3. Enter a repository-relative path manually after the files exist.

Configured source folders are preserved while publication resets and cleans the
temporary setup clone. They are therefore included in the generated repository change
alongside the updated `alm-config.psd1`.

## Generated configuration

Plug-ins and web resources use ordered SolutionPackager mappings:

```powershell
solutions = @(
    @{
        name = 'ContosoPlugins'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Contoso.Plugin/bin/Release/Contoso.Plugin.dll'
                destination = 'PluginAssemblies\Contoso.Plugin.dll'
                buildCommand = @{
                    executable = 'dotnet'
                    arguments = @('build', 'plugins/Contoso.Plugin/Contoso.Plugin.csproj', '--configuration', 'Release')
                }
            }
        )
    }
)
```

Code Apps use the existing project-path configuration:

```powershell
solutions = @(
    @{
        name = 'ContosoApp'
        codeApps = @('code-apps/customer-portal')
        codeAppPublishMethod = 'solution'
    }
)
```

See the [configuration reference](../config/alm-config.md#guided-component-mappings)
for runtime validation and the full accepted mapping contract.
