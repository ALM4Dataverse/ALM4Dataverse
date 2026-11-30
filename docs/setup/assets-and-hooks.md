# Configure deployment assets and hooks in guided setup

Both provider choices in [automated setup](automated-setup.md) include the same optional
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
fail.

For the complete property rules, see [assets](../config/alm-config.md#assets) and
[hooks](../config/alm-config.md#hooks). For writing a hook script, its authentication
context and retry behavior, see [Writing hooks](../usage/writing-hooks.md).

## Review the current configuration

The current assets and configured hook stages are shown above the editor menu with their
paths and a status. Unknown stages are preserved but marked **Unsupported** because the
runtime never invokes them.

![Guided setup map with the assets and hooks step](./screenshots/assets-and-hooks-menu.png)

![Current assets and hook stages above the editor menu](./screenshots/assets-and-hooks-editor.png)

Choose **Edit assets** to change the copied files, or an **Edit hook stage** entry to
change the scripts for one lifecycle stage. **Remove unsupported hook stage(s)** deletes a
stage name that a newer runtime may no longer recognize; correct a misspelled stage instead
when it was meant to run. Choose **Done** to return to the setup map. Nested asset and stage
menus return with **Back to assets and hooks**; nothing is written until setup applies the
repository change.

## Configure assets

Assets are repository files or folders copied verbatim into the build artifact. They keep
their repository layout. Choose **Add an asset** to browse the application repository and
select a file or folder. The browser refreshes from disk, so files added in another window
can be selected without leaving setup, and it can fast-forward the branch from the remote
when that is safe.

![Browsing the repository for an asset](./screenshots/assets-and-hooks-asset-source.png)

Folders configured in `data` are packaged automatically and do not need an asset entry. Do
not include credentials, environment-specific values or build output in assets.

## Configure hooks

Hook scripts run at fixed lifecycle stages. Select a stage, then choose **Add a script**.
Repository scripts are selected from the same repository browser and must be files. The
shared `[alm]` option accepts a typed path to a script supplied by the ALM4Dataverse
checkout, which is not available to the repository browser.

![Hook stage menu with script actions](./screenshots/assets-and-hooks-hook-stage.png)

Hooks run in the listed order. Use **Move a script up** and **Move a script down** to
change that order before applying. Removing a script or clearing a stage asks for
confirmation.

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
