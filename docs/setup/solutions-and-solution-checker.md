# Solutions and Solution Checker

In **Configure solutions**, choose a branch with a DEV environment, add unmanaged
solutions and order them by dependency. The selected solutions appear as rows in the menu
table. Select a row to open **Advanced settings** and other actions, or use the row's
**Remove**, **Move up** and **Move down** controls to change the list directly. In the
console, select a row and choose the matching action from its menu. The editor supports
managed or unmanaged deployment, a
service-account configuration key, Code App paths and publish method, Power Pages Code
Site paths, managed identity records, and per-solution
Solution Checker overrides. The advanced editor shows each current value in a read-only
form with its own Edit action; Done remains below the fields. Existing mappings and
unrelated checker settings are retained. Code App and Code Site paths are validated;
[component mappings](component-mappings.md) can also discover and edit them.

> **Concepts first:** [Choose how to handle omitted components](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/artifacts/solutions-and-packages/). Managed update and upgrade have different effects. The cleanup option below is for unmanaged imports. Check [which components each solution should include](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/artifacts/solution-layers-and-component-inclusion/) before exporting it.

**Unmanaged cleanup** chooses what happens to components in a target unmanaged solution
that are missing from the imported package. **Remove** is the default and only unlinks
their solution membership; **Delete** also deletes unshared components when a safe live
delete operation resolves. Components in another solution are always only unlinked.
The option requires an ALM4Dataverse version that supports stale unmanaged component
cleanup; setup hides it for older versions. Components in another solution, system or
managed metadata, and anything whose shared membership, layers, dependencies or delete
target cannot be verified are never deleted; only this solution's membership is removed.

![Unmanaged cleanup choices in the advanced solution settings](./screenshots/solution-unmanaged-cleanup.png)

Managed identity settings require ALM4Dataverse v1.37.1 or a branch that follows automatic
updates and includes support for them. When the configured version does not support them,
setup hides this editor and version validation reports any configured `managedIdentities`
entries as unsupported for that version.

The **Managed identities** editor lists the identities configured for the solution. Each
entry must match a managed identity record that is already a component of the exported
solution. Use `$(VARIABLE_NAME)` placeholders for application and tenant IDs so deployment
can replace the development identity with the target environment's values. Select
**Review required environment values and warnings** inside the editor to see the
environment values deployment must provide and any validation warnings, such as a literal
application ID or a missing solution record. See
[Deploy plug-in managed identities](../usage/managed-identities.md) for record
requirements, validation rules and certificate options.

![Managed identities editor](./screenshots/solution-managed-identities.png)

The optional **Configure Solution Checker** step edits global checker settings: whether
checking runs, geography, failure threshold, rule set, excluded files, rule overrides and
concurrency. Its read-only form shows effective values and whether each is inherited;
choose Edit beside a setting to change it. Per-solution settings inherit global values
unless overridden. Clear an override to inherit again; reset global settings to return to
shipped defaults.

If you do not review the checker step, setup turns Solution Checker on automatically when
BUILD validation is enabled for any branch, and leaves it off otherwise. Once you review
the step, setup saves the values you choose. Preview shows the effective checker
configuration. See the [solutions](../config/alm-config.md#solutions) and
[Solution Checker](../config/alm-config.md#solution-check-pac-solution-check)
references for supported values.
