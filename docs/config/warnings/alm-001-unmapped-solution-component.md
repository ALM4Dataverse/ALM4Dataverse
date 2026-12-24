# ALM-001: Solution component has no mapped source code

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A solution contains a Code App, Code Site, plug-in assembly, plug-in package or grouped web resource that has no mapped source code in this repository. The component may have been edited or built elsewhere, so without a mapping the repository cannot rebuild or replace it.

## Potential impact

Components without mapped source code cannot be built with the solution. The version packaged in the solution and the source you maintain can drift apart, which makes bug fixes risky because a later export or build may silently replace your changes with an older or different copy. For a Code App, the source project and the app bundled in the solution are not guaranteed to match.

## Solution

In guided setup, open **Configure plug-ins, Code Apps and web resources** and map each listed component to its source. To create a new source project instead, use the editor's **Scaffold** actions, which add the mapping or solution entry automatically. A scaffolded Code App is only added to the solution after `pa app init` creates `power.config.json`, so finish initialization first when no environment ID is supplied:

- **Code App:** choose **Add a Code App** and select the project folder that contains `power.config.json`. Alternatively add the folder path to the solution's `codeApps` array in `alm-config.psd1`. The project matches when its `power.config.json` `appDisplayName` equals the component display name.
- **Code Site:** choose **Add a Code Site** and select the project folder that contains `powerpages.config.json`. Alternatively add the path to the solution's `codeSites` array in `alm-config.psd1`. The project matches when its `powerpages.config.json` `siteName` equals the component name.
- **Plug-in assembly, plug-in package or web-resource bundle:** choose **Add a mapping** and select the source file or folder. Alternatively add a `mappings` entry whose source or destination matches the component name. Web resources grouped under one path prefix match by that prefix. A bundle containing only JavaScript or HTML web resources is reported by `ALM-040` or `ALM-041` instead.

A component already present at its exported location under the solution folder needs no mapping. If the component is not maintained in this repository, remove it from the solution in development and export again, or suppress the warning with a justification.

BUILD reads checked-in solution files without connecting to Dataverse. Guided setup also reads the live solution components when it has a connection.

See [guided component mappings](../../setup/component-mappings.md) and the [mappings reference](../alm-config.md#guided-component-mappings).

**Verify the fix.** Rebuild and inspect the package to confirm it contains the intended output. For a new Code App, match its exported path to the project path in the solution entry.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
