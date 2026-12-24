# Configure deployment assets and hooks in guided setup

Both platform choices in [automated setup](automated-setup.md) include the same optional
**Configure assets and hooks** step. Use it to manage the `assets` and `hooks` values in
`alm-config.psd1` without hand-editing PowerShell.

The step appears after **Configure data**. It reads the committed values when it opens, so
existing assets and hook stages are retained unless you remove or change them. Closing the
step without changes leaves the committed value in place. Nothing is written until setup
publishes the repository change, and `-ApplyConfig` reads the committed value without
opening the editor.

Each configured asset collection and hook stage appears as a selectable subitem on the
setup map, and **Add assets or hooks** starts the editor directly. An amber warning appears
on the map while the current configuration has an error that would make BUILD or DEPLOY
fail. Those summaries are validation errors rather than advisory configuration warnings;
see [configuration warnings](../config/configuration-warnings.md#setup-validation-and-operational-messages).

For the complete property rules, see [assets](../config/alm-config.md#assets) and
[hooks](../config/alm-config.md#hooks). For writing a hook script, its authentication
context and retry behavior, see [Writing hooks](../usage/writing-hooks.md).

## Review the current configuration

The editor menu includes a selectable table of assets and hook stages with their configured
paths and status. Select **Assets** or a supported hook stage to open its focused editor.
Unknown stages are preserved but marked **Unsupported** because the runtime never invokes
them; remove one directly from its row or from its action menu.

![Guided setup map with the assets and hooks step](./screenshots/assets-and-hooks-step.png)

![Assets and hook stages in the editor menu](./screenshots/assets-and-hooks-menu.png)

![Configured deployment assets](./screenshots/assets-and-hooks-editor.png)

Select the **Assets** row to change copied files, or a supported hook-stage row to change
its scripts. Asset and script tables let you select a row to edit or open its actions; use
the row's **Remove**, **Move up** or **Move down** control for direct changes. Correct a
misspelled unsupported stage when it was meant to run. Choose **Done** to return to the
setup map. Nested asset and stage menus return with **Back to assets and hooks**; nothing
is written until setup applies the repository change.

## Configure assets

Assets are repository files or folders copied verbatim into the build artifact. They keep
their repository layout. Choose **Add an asset** to browse the application repository and
select a file or folder. The browser refreshes from disk, so files added in another window
can be selected without leaving setup, and it can fast-forward the branch from the remote
when that is safe. In browser setup, **Upload file** adds a local file to the current
repository folder and selects it; uploads are limited to 8 MB, existing files are not
overwritten and files ignored by `.gitignore` are rejected because they would not be
published. Uploaded files are included when setup publishes the repository. Console
setup continues to use files and paths already in the checkout.

![Browsing the repository for an asset](./screenshots/assets-and-hooks-asset-source.png)

Folders configured in `data` are packaged automatically and do not need an asset entry. Do
not include credentials, environment-specific values or build output in assets.

## Configure hooks

Hook scripts run at fixed lifecycle stages. Select a stage, then choose **Add a script**.
Repository scripts are selected from the same repository browser and must be files. Choose
**Scaffold a hook script** to create a new PowerShell script for the stage and add both the
script and its packaging asset automatically; review the starter before committing.
**Advanced:** if you need a script supplied by the shared ALM4Dataverse repository rather
than your application repository, the `[alm]` option accepts a typed path to it because
those scripts are not shown in the repository browser. See
[hooks](../config/alm-config.md#hooks).

Named hook hashtable entries with `name`, `script`, optional `dependsOn` and optional
`skipWhenDataverseDisabled` are preserved here and edited under **Advanced > Configure
deployment order** (apart from their script path and skip marker); existing script paths
remain plain strings.

![Hook stage menu with script actions](./screenshots/assets-and-hooks-hook-stage.png)

Hooks run in their resolved order. Legacy script paths and named entries without
`dependsOn` run in the listed order, while `dependsOn` orders named entries within a
stage; see [named hook entries](../config/alm-config.md#named-hook-entries). Use
**Move a script up** and **Move a script down** to change listed order before applying.
Removing a script or clearing a stage asks for confirmation.

The stage table shows each script's **Skipped without Dataverse** value. Select a script
and choose **Skip when Dataverse is disabled** to mark it with
`skipWhenDataverseDisabled = $true`; choose **Run when Dataverse is disabled** to remove
the marker. Marked scripts are skipped when `requiresDataverse = $false` and run normally
when it is `$true`. Unmarked scripts run in both modes and receive no Dataverse connection
when Dataverse is disabled.

> [!IMPORTANT]
> Listing a hook does not package its script. Add the script, or a folder containing it, to
> `assets` or a `data` folder. Setup reports a hook that is not packaged and blocks Apply
> until the error is fixed.

> [!CAUTION]
> Hooks are trusted code that runs with pipeline credentials. Review every script before it
> is committed, and keep secrets out of scripts and assets.

The available stages and the operation that runs each one are listed in
[hooks](../config/alm-config.md#hooks). A stage name is written as-is; setup reports an
unknown name rather than dropping it so a typo cannot silently remove a hook.
