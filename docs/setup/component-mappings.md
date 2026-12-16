# Guided component mappings

GitHub and Azure DevOps setup share the same optional component-mapping step. It
appears after **Configure solutions** and helps map source-controlled plug-ins, Code
Apps, Power Pages code sites, and grouped or bundled web resources into the selected
solutions.

The step is optional: it never blocks **Preview changes** or **Apply changes**. The
main setup menu shows an amber warning when discovery finds a suitable component that
is not represented by a `mappings`, `codeApps` or `codeSites` entry. Each configured
mapping, Code App or Code Site appears as a selectable subitem with its own icon, and
**Add a mapping**, **Add a Code App** and **Add a Code Site** start those add flows
directly from the setup map.

## Menu and prompt sequence

The browser and console use the same labels and actions. The examples below show the
key screens.

### Main setup menu warning

The warning is visible without opening the optional step, so users can continue with
the rest of setup or address the missing mapping immediately.

![Optional component-mapping step with an unmapped warning](./screenshots/component-mapping-main-menu.png)

### Component mapping menu

Available and configured components appear as selectable rows in one table. Its columns
show the solution, component, kind, mapping status, source and destination. Select an
unmapped row to map that component, or a configured row to open its actions. Configured
rows also have a direct **Remove** action. Add actions are above the table; refresh and
**Done** are below it.

![Available and configured component table between menu actions](./screenshots/component-mapping-menu.png)

Unmapped Code Sites appear in the table with their solution and mapping status:

![Unmapped Code Site as a selectable table row](./screenshots/component-mapping-code-site.png)

### Locating source files

Each guided mapping first lets the user browse existing repository files, add files to
the temporary setup checkout and refresh, enter a relative path or an absolute or
`%VARIABLE%` source, or skip the mapping.

**Browser setup** opens a visual repository picker instead of a menu: clickable
breadcrumbs, a filter box, an editable path field, up/refresh/fetch actions, and folder or
file tiles with project, Code App and Code Site badges. When the picker allows files,
**Upload file** adds a local file to the current repository folder and selects it;
uploads are limited to 8 MB, existing files are not overwritten and files ignored by
`.gitignore` are rejected because they would not be published. Uploaded files are
included when setup publishes the repository. **Console setup**
renders the current folder as a table above a searchable choice list, with the same
markers and actions. Both rescan the live working tree, so files added in another window
appear after **Refresh**. Remote refresh fast-forwards only when the checkout has no local
changes.

### Mapping type

Custom plug-in and web-resource mappings can use `FileToFile`, `Folder`, or
`FileToPath`, the mapping types supported by SolutionPackager.

### Solution destination

The destination prompt is prefilled from discovered component metadata when possible,
and remains editable for custom or unusual unpacked solution layouts.

### BUILD command

Mappings that need a project build can add a BUILD-only executable, argument list,
working directory, optional log name and optional parallel setting. EXPORT never runs this
command, and editing a command preserves any other keys already present.

### Code App publish method

Code Apps can patch the solution package before import (the default) or use PAC code
push after import.

The same Code App paths and publish method can be edited from a solution's **Advanced
settings** in the [Configure solutions](automated-setup.md#3-choose-solutions) step.
Changes made in either place persist to the same `codeApps` and `codeAppPublishMethod`
values.

### Code Sites

A Code Site is a Power Pages single-page application project (for example React or
Vue) that BUILD compiles with `npm` and DEPLOY uploads with `pac pages upload-code-site`.
Choose **Add a Code Site** (or map a discovered one) and pick the project folder. The
folder must contain `package.json`, a lock file (`package-lock.json` or
`npm-shrinkwrap.json`) and `powerpages.config.json`, which names the site and its build
output folder. Code Sites do not use deployment profiles, so the site must read any
environment-specific values at run time. The same paths can be edited from a solution's
**Advanced settings** (**Code site paths**) and persist to `codeSites`.

![Code Site folder browser](./screenshots/component-mapping-code-site-folder.png)

![Code site paths prompt in a solution's advanced settings](./screenshots/solution-code-site-path-prompt.png)

### Editing configured entries

Existing mappings, Code App paths and Code Site paths remain editable from the component
menu. Editing
reopens the same field-level prompts and source browser used for new entries. The table
shows the mapped Code App project path or mapping source and destination, so the current
selection is visible before you edit it.

Leaving the step with **Done** or **Back** keeps the mappings added in that visit; nothing
is written until setup publishes the repository change.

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
- Power Pages code sites: rows of the enhanced data model `powerpagesite` table whose
  `powerpagesitetype` is `2` (single-page-application sites) and that belong to a
  selected solution. Classic sites are not discovered here; add them in
  [Configure classic Power Pages sites](classic-power-pages.md).

Existing `mappings`, `codeApps`, `codeSites`, and unrelated solution properties are
retained when solution selection is refreshed. A Code App is considered mapped when its
configured project contains `power.config.json` with an `appDisplayName` matching the
discovered component. A Code Site is mapped when a configured project's
`powerpages.config.json` has a `siteName` matching the discovered site name (ignoring
case). Plug-in and web-resource candidates are matched to configured mapping source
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
for validation and all supported mapping options.

Power Pages code sites list their project folders in `codeSites`:

```powershell
solutions = @(
    @{
        name = 'ContosoPortal'
        codeSites = @('code-sites/customer-portal')
    }
)
```
