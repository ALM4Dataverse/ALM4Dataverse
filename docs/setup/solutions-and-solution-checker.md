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

Managed identity records require ALM4Dataverse v1.37.1 or a moving branch that uses the
same capabilities. When the configured version does not support them, setup hides this
editor and version validation reports any configured `managedIdentities` entries as
unsupported for that version.

The **Managed identities** editor lists the identities configured for the solution. Each
entry must match a `managedidentity` record that is already a component of the exported
solution. Use `$(VARIABLE_NAME)` for the application and tenant IDs so deployment can
replace the development identity. Setup warns about:

- each environment variable the deployment must provide, with the configured development
  and deployment environment names where available;
- a literal application ID, which makes every environment share one identity;
- `federatedCredentialCheck = 'error'` without a public signing certificate;
- a record that is not in the solution source;
- a component that is not bound to the identity in the solution source;
- a solution source that contains a managed identity while the setting is absent, or
  asserts `@()` when a record exists.

Select **Review required environment values and warnings** inside the editor to see the
full list. The optional public certificate is validated against the repository; private-key
containers are rejected. See
[Deploy plug-in managed identities](../usage/managed-identities.md).

![Managed identities editor](./screenshots/solution-managed-identities.png)

The optional **Configure Solution Checker** step edits global checker settings: whether
checking runs, geography, failure threshold, rule set, excluded files, rule overrides and
concurrency. Its read-only form shows effective values and whether each is inherited;
choose Edit beside a setting to change it. Per-solution settings inherit global values
unless overridden. Clear an override to inherit again; reset global settings to return to
shipped defaults.

If you do not review the checker step, setup sets `solutionCheck.enabled` according to
whether BUILD validation is enabled for any branch. Once you review it, setup writes the
values you save. Preview shows the effective checker configuration. See the
[solutions](../config/alm-config.md#solutions) and
[Solution Checker](../config/alm-config.md#solution-check-pac-solution-check)
references for supported values.
