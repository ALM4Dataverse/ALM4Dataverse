# Plug-ins, Web Resources And Code Apps

Keep the source for your code in the repository, and have BUILD compile it and put the result into your solution. This
covers plug-ins, code components (PCF controls), web resources, Code Apps and Power Pages code sites.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | Your team maintains plug-ins, controls, web resources or apps as source code, and BUILD should compile them. |
| Where is it in setup? | **Configure plug-ins, Code Apps and web resources** |
| Which setting is it? | `mappings`, `codeApps` and `codeSites` on a [solution](solutions-and-solution-checker.md#solution-settings) |
| Which command? | [`solution mapping`](../cli/solution.md), [`scaffold`](../cli/scaffold.md) |
| What should you know first? | It replaces the compiled file in a solution. You still register a new plug-in or control in development first. |

## Release The Code You Reviewed

A solution carries compiled output: a DLL, a control bundle or minified JavaScript. Reviewers read
source. Without a mapping, the package contains whatever was last registered or uploaded in development,
which may be a build from somebody's laptop that matches no commit.

A mapping closes that gap. BUILD compiles the commit it is packaging and puts the result into the
solution, replacing the exported copy. Use one for any code your team maintains in the repository.
Without one, uploading to development and running EXPORT still works for a small static file that you
edit directly.

Before adding a language or framework, decide who will support it after its author moves on.
[Testing](../concepts/testing.md) and [static analysis](static-analysis.md) cover the checks that belong
in the project itself.

| Component | What to configure | Watch for |
| --- | --- | --- |
| Plug-in package | Map the built `.nupkg` | Dataverse [doesn't let you change the package's name or version](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/build-and-package#dependent-assemblies) once it is registered. Keep both fixed and raise the solution version instead. |
| Plug-in assembly | Map the built DLL | An assembly registered on its own [must be signed](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/build-and-package#sign-assemblies-before-registering-them) with a strong name. Set that up in the project. Signing for a [managed identity](../usage/managed-identities.md) is separate. |
| Power Apps component framework (PCF) control | Map the production build to the control's folder under `Controls` in the unpacked solution | Raise the version in `ControlManifest.Input.xml`, or [the change isn't detected](https://learn.microsoft.com/en-us/power-apps/developer/component-framework/code-components-alm#versioning-and-deploying-updates). A canvas app keeps its own copy until a maker updates and republishes the app. Setup doesn't discover these controls, so add the mapping yourself. |
| Bundled web resources | Map the output folder | Generated filenames must match the web resources that the app references. |
| Power Apps Code App | Add the project to `codeApps`, not `mappings` | Keep the default publish method unless you need PAC, which [needs a broader role](solutions-and-solution-checker.md#code-app-publishing). |

Commit the source and lockfile, not the compiled output. For Code Apps and code sites, BUILD restores the
locked npm packages first. For a mapping, it runs only the `buildCommand` you give it. If that command is
`npm`, point it at a package script that runs `npm ci` before the build, because a hosted runner starts
without `node_modules`.

Never compile an endpoint, key or environment ID into the output. The same build goes to every
environment, so a value baked in for test is still there in production. Read it at run time from
[an environment variable](dataverse-runtime-values.md) or another setting in the target.

### Raise The Solution Version

Merging a source change doesn't change the solution version. EXPORT raises it only for changes made in
that export. This matters because DEPLOY skips a solution whose version is already installed, so new code
under an old version would never arrive. BUILD's
[version collision guard](build-export-tuning.md#version-collision-guard) stops that by failing when the
content changed but the version didn't.

When a change is source only, raise `<Version>` in `solutions/<name>/Other/Solution.xml` in the same pull
request. Raise the last number for an ordinary change. Raise the second number and reset the last to
zero if the change removes a component, so that
[DEPLOY applies an upgrade](../usage/exporting-changes.md#version-increments). After merging,
[run IMPORT](../usage/importing-changes.md) so development has the same code and version. Otherwise the
next EXPORT counts from the older version there. Export unfinished maker work first.

### Check What Was Packed And What Runs

A successful BUILD proves that the project compiled, not that the right file was packed. For a new or
changed mapping:

1. Download the build artifact, open `solutions/<name>_managed.zip` and find the component. Confirm it is
   the new output, not the previous export.
2. After deploying to test, run something that only the new code does. A build number shown in the app or
   written to the plug-in trace makes this quick.
3. For an app, read a record that exists only in the target. This catches a new bundle that still talks to
   development.

If a form still behaves as it did before, look at the script in the browser's network tools and compare
it with the packed file. If a new private window loads the new file, the old session was cached. If both
load the old file, check the form's library reference, the
[solution layers](../concepts/solution-layers.md) and the mapping destination. Clearing caches won't help.

## Menu And Prompt Sequence

GitHub and Azure DevOps setup share the same optional component-mapping step. It
appears after **Configure solutions** and helps map source-controlled plug-ins, Code
Apps, Power Pages code sites, and grouped or bundled web resources into the selected
solutions. GitLab guided setup does not include this editor; add `mappings`, `codeApps`
or `codeSites` entries to `alm-config.psd1` manually and run APPLY-CONFIG.

The step is optional: it never blocks **Preview changes** or **Apply changes**. The
main setup menu shows an amber warning when discovery finds a suitable component that
is not represented by a `mappings`, `codeApps` or `codeSites` entry. Each configured
mapping, Code App or Code Site appears as a selectable subitem with its own icon, and
**Add a mapping**, **Add a Code App** and **Add a Code Site** start those add flows
directly from the setup map.

The browser and console use the same labels and actions. The examples below show the
key screens.

### Main setup menu warning

The warning is visible without opening the optional step, so users can continue with
the rest of setup or address the missing mapping immediately.

![Optional component-mapping step with an unmapped warning](screenshots/component-mapping-main-menu.png)

### Component mapping menu

Available and configured components appear as selectable rows in one table. Its columns
show the solution, component, kind, mapping status, source and destination. Select an
unmapped row to map that component, or a configured row to open its actions. Configured
rows also have a direct **Remove** action. Add actions are above the table; refresh and
**Done** are below it.

![Available and configured component table between menu actions](screenshots/component-mapping-menu.png)

Unmapped Code Sites appear in the table with their solution and mapping status:

![Unmapped Code Site as a selectable table row](screenshots/component-mapping-code-site.png)

### Locating source files

Each guided mapping lets you browse files already in the repository, add files while
setup is open, enter a repository-relative path or an absolute/`%VARIABLE%` source, or
skip the mapping.

**Browser setup** opens a visual repository picker: clickable breadcrumbs, a filter box,
an editable path field, refresh actions, and folder or file tiles with project, Code App
and Code Site badges.

**Console setup** shows the current folder as a table above a searchable choice list, with
the same markers and actions.

Setup works in a temporary clone of the selected application repository. To add files
while setup is open:

- **Browser setup:** in the repository picker, open the target repository folder and choose
  **Upload file**. Uploads are limited to 8 MB, existing files are not overwritten, and
  files ignored by `.gitignore` are rejected because they would not be published. The
  uploaded file is selected and included when setup publishes the repository.
- **Console setup:** add the file to the application repository at the repository-relative
  path you plan to map (for example `plugins/Contoso.Plugin/bin/Release/Contoso.Plugin.dll`),
  then choose **Refresh folder list from disk**. If you committed and pushed the file from
  another clone, choose **Fetch `<branch>` from remote and refresh** instead.

**Refresh** (browser) and **Refresh folder list from disk** (console) rescan the working
tree, so files added in another window appear. Remote refresh fast-forwards only a clean
checkout and refuses to overwrite local changes. A typed relative path must exist below the
repository root before Apply; an absolute or `%VARIABLE%` source is accepted without
browsing because it exists only during BUILD.

![Repository folder browser with refresh action](screenshots/component-mapping-browser.png)

### Scaffolding starter projects

The component-mapping editor can create a new source project instead of mapping an
existing one. Choose **Scaffold plug-in project**, **Scaffold web resource project**,
**Scaffold Code App project** or **Scaffold Code Site project**. Setup confirms the new
repository-relative path, refuses to overwrite a non-empty folder, and adds the new
mapping, Code App or Code Site to the selected solution configuration.

![Prompt for a new plug-in project folder](screenshots/component-mapping-scaffold-plugin.png)

BUILD doesn't run the starter tests or linters by itself. Add them with
[Run Unit Tests And Linters In BUILD](../usage/quality-and-validation.md#run-unit-tests-and-linters-in-build).

Setup uses published tools where available:

- **Plug-in projects** use `pac plugin init` to create a plug-in package (preferred) or
  traditional assembly project. Setup adds the recommended .NET analyzer settings,
  analyzer package and a starter test project that references the plug-in project.
- **Bundled web resources and code sites** use create-vite. Setup adds the Dataverse
  ESLint preset, lint and test scripts, a starter test, lockfile and, for code sites, the
  documented `powerpages.config.json` settings and post-build bundle cleanup.
- **Power Apps Code Apps** use Microsoft's published Vite template and `npm`, with
  optional `pa app init` when a Power Platform environment ID is supplied. Without an
  environment ID, setup leaves the files ready and shows the exact `pa app init` command
  to run before mapping the app.
- **Static web resources** create a small HTML, JavaScript and CSS starter because no
  published static web-resource generator exists.

Generated projects satisfy the shared configuration warnings: mappings and solution
entries prevent unmapped-source warnings, npm projects include the analyzer preset and
lint configuration, .NET projects include analyzer packages and tests, and setup creates
a root `renovate.json` with Renovate's recommended configuration when no dependency
update configuration exists. Existing Renovate or Dependabot files are preserved and
setup warns you to confirm they cover the new project.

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

![Code Site folder browser](screenshots/component-mapping-code-site-folder.png)

![Code site paths prompt in a solution's advanced settings](screenshots/solution-code-site-path-prompt.png)

### Editing configured entries

Existing mappings, Code App paths and Code Site paths remain editable from the component
menu. Editing
reopens the same field-level prompts and source browser used for new entries. The table
shows the mapped Code App project path or mapping source and destination, so the current
selection is visible before you edit it.

Leaving the step with **Done** or **Back** keeps the mappings added in that visit; nothing
is written until setup publishes the repository change.

## Discovery and matching

Setup queries the selected DEV environment for candidate components:

- Plug-in packages and traditional plug-in assemblies.
- Code Apps, identified from the app's metadata.
- Code web resources that share a name prefix, grouped so one folder mapping can cover a
  bundle.
- Power Pages code sites (single-page-application sites) that belong to a selected
  solution. Classic Power Pages sites are not discovered here; add them in
  [Configure classic Power Pages sites](classic-power-pages.md).

Setup checks whether each candidate is already mapped:

- A Code App is mapped when a configured project contains `power.config.json` with an
  `appDisplayName` matching the discovered app.
- A Code Site is mapped when a configured project's `powerpages.config.json` has a
  `siteName` matching the discovered site name (ignoring case).
- Plug-ins and web resources are matched against the source or destination text in
  configured mappings.

When solution files are already checked in, setup also reads component metadata from
them, so mapping warnings remain available even if no environment connection can be made.
Both the root `customizations.xml` layout and the component-file layout produced by
EXPORT are read. BUILD uses the same diagnostic and matching rules with those
repository-only facts. See
[reproducing configuration warnings during BUILD](../usage/building-releases.md#repository-configuration-warnings).

Existing mappings, Code App paths, Code Site paths and unrelated solution settings are
retained when you change solution selection. Matching is only a guide: the runtime
remains the final validator for package paths and build output. Configured source folders
are preserved when setup publishes, so they are included in the repository change
alongside the updated `alm-config.psd1`.

## Generated configuration

<details>
<summary>Advanced: examples of generated alm-config.psd1 entries</summary>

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

Code Apps use project paths and an optional publish method (`solution` patches the
solution package before import, the default; `pac` uses PAC code push after import):

```powershell
solutions = @(
    @{
        name = 'ContosoApp'
        codeApps = @('code-apps/customer-portal')
        codeAppPublishMethod = 'solution'
    }
)
```

Power Pages code sites list their project folders in `codeSites`:

```powershell
solutions = @(
    @{
        name = 'ContosoPortal'
        codeSites = @('code-sites/customer-portal')
    }
)
```

</details>

## Mapping reference

- `type` (required): `Folder`, `FileToFile`, or `FileToPath`, matching the
  SolutionPackager directive.
- `source` (required): Path to the source file or folder. Relative paths are
  resolved from the repository root; absolute paths and `%variable%`
  environment-variable references are also supported. The guided source picker can
  browse repository paths or accept an absolute path or `%VARIABLE%` reference that
  only exists in the build environment.
- `destination` (required): Path or pattern in the solution package. Relative
  paths are resolved from that solution's folder; absolute paths and
  `%variable%` references are also supported.
- `buildCommand` (optional): Command to run before packing this mapping's
  source during BUILD. EXPORT does not run build commands. It uses `executable`,
  an `arguments` array, optional `workingDirectory`, optional `parallel`
  (default `$true`), and an optional `name` used in build logs. Guided setup edits
  all five fields and preserves any other keys in the existing command.

Source paths are checked after build commands run. The mapping array's order is
preserved in the generated mapping XML and therefore determines precedence
when rules overlap.

The directives follow the [official SolutionPackager mapping specification](https://learn.microsoft.com/en-us/power-platform/alm/solution-packager-tool):

- `Folder` maps folder hierarchies and does not support wildcards or file names.
- `FileToFile` requires a filename in both `map` and `to`; filename wildcards
  are not supported, although the folder wildcard `\**` is.
- `FileToPath` requires a filename or filename pattern in `map` (for example,
  `*.ext` or `*.*`); `to` must be a folder path without a filename.
- Earlier directives take precedence. A matched file must exist in at least
  one alternative location or SolutionPackager reports an error.

ALM4Dataverse generates the XML mapping file from `mappings` in a temporary
location for packing and unpacking and removes it afterward; users do not
maintain a separate mapping file. The former `mappingFile` and solution-level
`buildCommands` settings are not accepted. BUILD and export package comparison
require a version of `Rnwood.Dataverse.Data.PowerShell` that supports mapping-aware
packaging and unpacking; the pipeline fails early with an instruction to update the
module dependency if that support is unavailable. The mapping-aware unpack operations
retain automatic `.msapp` folder preprocessing.

Build commands use an executable and an argument array (not a shell command
string); each argument is passed as a distinct process argument.
`workingDirectory` is optional and defaults to the repository root; relative
working directories are resolved from that root. Commands are grouped by
consecutive `parallel` values in mapping order. Parallel commands run
concurrently, limited by `build.maxParallel`; set an individual command's
`parallel = $false` to run it sequentially. Groups execute in order, and all
commands finish before solution packing begins. When `build.parallel = $false`,
all commands run sequentially in solution and mapping order.
