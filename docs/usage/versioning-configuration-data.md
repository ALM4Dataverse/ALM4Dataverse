# Version Configuration Data

Use the `data` setting in `alm-config.psd1` to keep small, selected
sets of configuration or reference records with your solutions. EXPORT writes the records
to JSON folders in source control, BUILD packages them, and DEPLOY, IMPORT and BUILD
validation create or update them after solutions are imported. The folder format remains
compatible with files produced by existing data hook scripts.

Configuration records are not solution components. For solutions, plug-ins, web
resources and Code Apps, see [Adding Dataverse components](adding-dataverse-components.md).

> [!CAUTION]
> This is not an environment backup or a general-purpose production data migration
> service. Exported records become repository content. Choose tables and columns
> explicitly, review privacy requirements, and never export passwords, tokens, or
> customer data unintentionally.

For every property and the exact execution order, see
[configuration data](../config/alm-config.md#configuration-data). For custom data moves
that the setting cannot express, see
[Advanced data import and export with hooks](../config/example-hooks/data-import-export.md).

> **Concepts first:** Separate [configuration from business data](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/data-assets-hooks/). Plan [migration and reconciliation](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/data-migration-and-reconciliation/) separately.

## How It Fits The Pipeline

1. **EXPORT** queries each entry and writes one JSON file per record. It also writes
   removed records to a `deletions` subfolder unless deletion tracking is disabled.
   This runs after solutions are exported and versioned, and before the `postExport`
   hook.
2. **BUILD** validates the entries and copies every existing data folder into the
   artifact. A folder that has not been exported yet is skipped, so you can commit the
   configuration before the first export.
3. **DEPLOY**, **IMPORT** and **BUILD validation** create or update records in configured order
   after customizations are published and any `beforeData` hooks, then process deletion
   markers in reverse order within their phase. By default data runs before the
   `afterData` hook, SharePoint PnP provisioning and the `postDeploy` hook; use
   `dependsOn` references such as `phase:solutionsStaged` to move entries. See
   [deployment order concepts](../setup/deployment-ordering.md#concepts). A folder missing
   from the artifact is skipped.

Because BUILD validation and IMPORT run the normal deployment script, configuration
records are also applied to those environments. Treat the records as environment
settings and test them like any other deployment change.

## Add An Entry

Entries are table logical name strings or hashtables. List referenced tables before the
tables that look them up:

```powershell
@{
    data = @(
        @{ tableName = 'contoso_category' }

        @{
            tableName       = 'contoso_setting'
            path            = 'data/settings'
            columns         = @('contoso_name', 'contoso_value', 'contoso_categoryid')
            filterValues    = @(@{ 'contoso_name:Like' = 'App.%' })
            activeOnly      = $true
            idProperties    = @('contoso_name')
            matchOn         = @('contoso_name')
            noUpdateColumns = @('contoso_value')
        }
    )
}
```

- `path` is optional and defaults to `data/<tableName>`. BUILD packages the folder
  automatically, so it does not need an `assets` entry.
- By default, all non-system columns are exported. Use `columns` to list them explicitly
  or `excludeColumns` to remove specific columns.
- `filterValues` is an array of filter hashtables. Each entry uses
  `<column>:<operator>` as its key and the comparison value as its value, for example
  `filterValues = @(@{ 'contoso_name:Like' = 'App.%' })` or
  `@{ 'statecode:Equal' = 0 }`. Multiple conditions are combined by default; grouped
  `and`/`or`/`not` hashtables can express more complex filters. `activeOnly = $true`
  limits export to active rows. `excludeFilterValues`, `excludeFilterOr`, `orderBy` and
  `top` are also available.

> [!IMPORTANT]
> Columns used by `idProperties` or `matchOn` must be exported. EXPORT fails when an
> explicit `columns` list omits one of them, or when `excludeColumns` removes one.

## Configure In Guided Setup

The GitHub and Azure DevOps guided setup wizards share a **Configure data** step. It lists
the current jobs above the menu, offers the environment's tables in a searchable list, and
edits advanced values per entry. Entry order can be changed with **Move a data entry**;
the choice moves an entry above or below another entry, or to the top or bottom. See
[Configure data in guided setup](../setup/data-configuration.md).

The step reads the committed `data` value when it opens. If you do not change it, Apply
leaves the committed value in place.

## Use Natural Keys

By default, each JSON file is named by the record's primary `Id`, and deployment matches
target records on that `Id`. Use `idProperties` when primary IDs differ between
environments, for example Teams created automatically with Business Units:

```powershell
@{
    data = @(
        @{
            tableName    = 'team'
            idProperties = @('name')
            matchOn      = @('name')
        }
    )
}
```

- A flat `matchOn` list is one match set. Nested lists are fallbacks tried in order:
  `matchOn = @(@('emailaddress1'), @('firstname', 'lastname'))`.
- When `idProperties` is not `Id` and `matchOn` is omitted, the same columns become the
  default `matchOn`, so repeated deployments update instead of creating duplicates.
- Use `ignoreProperties` to break circular lookup assignments, then set the remaining
  lookup in a later entry.

> [!NOTE]
> **Advanced: record identity.** Primary IDs work when the same logical records are
> created with the same IDs across environments. Natural-key matching may be needed for
> pre-existing target records. Test lookup resolution as well as top-level records.

## Use FetchXML

Use `fetchXml` when you need linked entities, complex filter groups, or sorting that the
simple query properties cannot express. Advanced Find and FetchXML Builder both produce
compatible queries. The guided setup FetchXML editor executes the query and reports
Dataverse errors before saving; see
[Edit FetchXML](../setup/data-configuration.md#edit-fetchxml).

```powershell
@{
    data = @(
        @{
            path     = 'data/contoso-queues'
            fetchXml = @'
<fetch>
  <entity name="queue">
    <attribute name="queueid" />
    <attribute name="name" />
    <attribute name="description" />
    <link-entity name="businessunit" from="businessunitid" to="businessunitid" alias="bu">
      <attribute name="name" />
      <filter>
        <condition attribute="name" operator="like" value="Contoso%" />
      </filter>
    </link-entity>
    <filter type="and">
      <condition attribute="statecode" operator="eq" value="0" />
    </filter>
    <order attribute="name" />
  </entity>
</fetch>
'@
        }
    )
}
```

- The `<entity>`, `<attribute>`, `<filter>`, `<link-entity>` and `<order>` elements define
  the exported data. Request every column used by `idProperties`, `matchOn` or
  `noUpdateColumns`.
- `tableName` is inferred from the single top-level `<entity name="...">`. Exactly one
  top-level entity is supported; use separate entries for different tables.
- Do not combine `fetchXml` with the simple query properties such as `columns`,
  `filterValues`, `orderBy` or `top`; EXPORT rejects the combination.
- Deployment reads the exported JSON folders and uses the same `matchOn`,
  `idProperties` and deletion rules.

See [FetchXML](../config/alm-config.md#fetchxml) for the full property rules.

## Run Independent Jobs In Parallel

By default each entry waits for every entry listed before it, so the plan is fully
serial. Add `dependsOn` to opt into dependency-aware execution:

```powershell
@{
    dataJobs = @{ maxParallel = 2 }

    data = @(
        @{ name = 'categories'; tableName = 'contoso_category'; dependsOn = @() }
        @{ name = 'products'; tableName = 'contoso_product'; dependsOn = @() }
        @{ tableName = 'contoso_setting'; dependsOn = @('categories', 'products') }
    )
}
```

- `name` defaults to `tableName` and identifies the job in `dependsOn`. Set a distinct
  name when more than one entry uses the same table.
- `dependsOn = @()` means the job has no dependencies; omit `dependsOn` to wait for all
  previous entries.
- `dataJobs.maxParallel` (1 to 8, default 2) caps concurrent jobs. Set it to 1 to keep
  execution deterministic while still declaring dependencies.
- These dependencies apply to export and to creating or updating records. For deletion
  they are reversed, so dependent records are removed before the entries they reference.
- Jobs with a custom `onDelete` scriptblock disable parallel deletion for that phase.

Dependencies are advisory for correctness: list a lookup's target table before the table
that references it. Independent entries with no data relationship can run concurrently.
Parallel jobs use cloned Dataverse connections, so they require the
`Rnwood.Dataverse.Data.PowerShell` module version that supports cloning. The shared
defaults pin `4.1.1`, which supports cloning; if you override `scriptDependencies` with
an older version, either update the module or set `dataJobs.maxParallel = 1` to run
sequentially.

## Handle Removed Records

When a record that was previously exported is no longer returned by the source query, it
is written to the entry's `deletions` subfolder unless `onDelete = 'none'`. Set
`onDelete` to delete target records (the default), deactivate them with `deleteState`, or
run a scriptblock that receives `($Records, $Entry, $Context)`.

Deletion markers run from the last entry to the first because deletes may need the reverse
of the order used to create or update records. Test them, repeated runs, and deactivation
state/status combinations in a non-production environment before enabling them in
production. See [removed records](../config/alm-config.md#removed-records) for every
option.

## Folder Layout And File Columns

EXPORT creates the configured folder on the first run. Each record is one JSON file named
from `idProperties`, and removed records move to `deletions`. File and image columns are
downloaded to a `files` subfolder and uploaded again automatically during deployment.

Commit the folders with the rest of your source. Review them in pull requests and avoid
putting secrets or environment-specific values in any configured folder.

## Advanced Cmdlet Parameters

`exportParameters`, `deployParameters` and `deleteParameters` pass additional parameters
to the underlying cmdlets, and values can be scriptblocks that receive the operation
context and emit exactly one value.

```powershell
@{
    data = @(
        @{
            tableName        = 'team'
            idProperties     = @('name')
            ignoreProperties = @('administratorid')
            deployParameters = @{
                BypassBusinessLogicExecution = @('CustomSync', 'CustomAsync')
                Retries                      = 3
            }
        }
    )
}
```

See [advanced cmdlet parameters](../config/alm-config.md#advanced-cmdlet-parameters) for
the scriptblock context and reserved parameter names. Scriptblocks are trusted
PowerShell, not a security boundary.

## Migrate From Hooks

Repositories that used the supplied `data/system/export.ps1` and `data/system/import.ps1`
hooks can migrate one table at a time:

1. Add a `data` entry for the table, using the same columns, filters and
   `-idproperties` values as the hook.
2. Remove that table's export and import calls from the hook scripts. Remove the hook
   registrations and `assets` entries only when no other hook work remains.
3. Run EXPORT and DEPLOY to confirm the folder contents and target records match.

The folder format is unchanged, so existing JSON files continue to work. Direct
`Remove-DataverseRecord -IfExists` deletion matches the default `onDelete = 'delete'`;
add `onDelete = 'deactivate'` with `deleteState` for deactivation.

## Seed A New Environment Or Migrate Existing Data

Treat seeding and migration as a rehearsed release step, not as side effects of
deployment:

1. **Start from a known baseline.** Apply the release's solutions and configuration to a
   disposable target, then seed on top of it. Record the starting state so failures
   can be told apart from pre-existing drift.
2. **Order by dependency.** Use `dependsOn` so referenced records exist before the
   records pointing at them, and keep independent entries parallel only where order
   doesn't matter (see [Run Independent Jobs In Parallel](#run-independent-jobs-in-parallel)).
3. **Match by natural key and re-run safely.** Entries upsert by their configured keys,
   so a re-run converges instead of duplicating. Exercise the re-run in rehearsal —
   including your [removed-record behaviour](#handle-removed-records) — before cutover.
4. **Rehearse the real load.** Run the same extract and load against a target with
   realistic volume and representative users, timed, at least once. Tune batching and
   parallelism against service limits, not the development machine.
5. **Reconcile before sign-off.** Compare counts and control totals, verify keys and
   relationships, sample the business assertions users depend on, and record every
   rejected or manually fixed row in an exception register with an owner. The load is
   finished when the business can use the data, not when it stops logging errors.
6. **Escalate deliberately.** Configuration and reference rows belong in `data`
   entries. Bounded schema-transition movement belongs in a `dataMigrations` hook.
   Large, historical or cross-system movement belongs in a separate, evidenced
   migration process with its own rehearsal and reconciliation — see
   [Migrate From Hooks](#migrate-from-hooks) for the boundary, and
   [Migration rehearsal, cutover and reconciliation](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/migration-rehearsal-and-reconciliation/)
   for the cutover discipline.

## Convert From A CMT Schema

If an existing Configuration Migration Tool (CMT) schema XML file describes configuration
you want to move to `data`, use **Convert a CMT schema** in the guided setup
[Configure data](../setup/data-configuration.md#convert-a-cmt-schema) step. Setup converts
the schema into `data` entries in `alm-config.psd1` only. It does not import the CMT data
package or create, change or delete files under the configured data folders, so run EXPORT
after applying setup to populate the JSON folders from the connected development
environment. From the command line, `alm4d data convert-cmt <schema-file>` performs the
same conversion through a reviewed configuration change; see
[data commands](../cli/data.md).

The conversion maps CMT schema settings as follows:

| CMT schema setting | Converted `data` setting |
| --- | --- |
| Entity `<entity name>` | `tableName` |
| `<fields><field name>` | `columns`, or FetchXML `<attribute>` elements when the entity has a filter |
| Entity `<filter>` | `fetchXml`, preserving nested filters, linked entities and query options |
| Field `updateCompare="true"` | `matchOn` |
| Entity `skipupdate="true"` | `noUpdate = $true` |
| Entity `forcecreate="true"` | `createOnly = $true` |
| Entity import order | Entry order, using `entityImportOrder` before document order |

Converted entries set `onDelete = 'none'` to match CMT, which does not track removed
records. Entities already present in `data` are skipped. CMT relationships and
`disableplugins` settings have no direct `data` equivalent and are reported as warnings;
review lookup columns, dependencies and deployment parameters before applying the
converted entries. CMT's primary-name fallback matching is not converted: entries without
`updateCompare` fields use the normal `data` primary-ID matching unless you edit `matchOn`.

## Test The Result

1. Run EXPORT on a development branch and review the generated JSON and `deletions`
   folders.
2. Run IMPORT or BUILD validation against a non-production environment and confirm
   records, lookups, file columns and repeated runs behave as intended.
3. Test deletion behavior explicitly. Run deployment twice to prove it is repeatable.

See [exporting changes](exporting-changes.md), [importing changes](importing-changes.md)
and [deploying](deploying.md) for the surrounding pipeline behavior, and
[troubleshooting](troubleshooting.md) when a run fails.

## Further Reading

For the background of the folder-based approach:

- [Rob Wood - Versioning config data in D365/Power Apps - beyond the Configuration Migration Tool](https://rnwood.co.uk/posts/versioning-config-data-in-power-platform-beyond-the-cmt)
- [Rob Wood - Versioning config data in D365/Power Apps - beyond the CMT - part 2](https://rnwood.co.uk/posts/versioning-config-data-in-power-platform-beyond-the-cmt-part2)
