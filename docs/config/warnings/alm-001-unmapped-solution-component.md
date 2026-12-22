# ALM-001: Unmapped solution component

[Configuration warnings](../configuration-warnings.md) | This warning is reported by
BUILD and guided setup.

A solution contains a component that typically comes from source outside the checked-in
solution folder, but no `mappings`, `codeApps` or `codeSites` entry represents it.

Setup discovers components from the connected Dataverse environment and also reads
checked-in unpacked solution files. BUILD uses only the solution files, so it needs no
Dataverse connection. Both the root `customizations.xml` layout and the component-file
layout produced by EXPORT are read.

The warning names the solution and component. The component kind controls the action:

- **Code App:** the warning includes the display name from the solution manifest.
  Add the project directory to the solution's `codeApps` array. It is matched when the
  project's `power.config.json` `appDisplayName` equals the solution component's display
  name.
- **Code Site:** add the project directory to the solution's `codeSites` array. It is
  matched when the project's `powerpages.config.json` `siteName` equals the component's
  site name.
- **Plug-in assembly, plug-in package or web-resource bundle:** add a `mappings` entry
  whose source or destination token matches the component name. Web resources grouped
  under one path prefix are matched by that prefix. A bundle that contains only
  JavaScript or HTML web resources is reported by `ALM-040` or `ALM-041` instead.

BUILD does not warn for a component that is already present at its expected location in
the solution folder. For example, a plug-in assembly exported under `PluginAssemblies`
is already packaged and does not need a mapping. BUILD reads Code Apps, plug-in
assemblies and grouped web resources from the root `customizations.xml` and the EXPORT
component-file layout. Components that exist only in the live environment, including
plug-in packages in some exported layouts, are assessed when guided setup has live
discovery data; BUILD does not guess when that fact is unavailable.

See [guided component mappings](../../setup/component-mappings.md) and the
[mappings reference](../alm-config.md#guided-component-mappings).

**Verify the fix.** For a new Code App, match its exported path to the project in the solution entry. Rebuild and inspect the package to confirm it contains the intended output.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
