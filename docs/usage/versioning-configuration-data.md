# Version Configuration Data

Use the **Configure data** step in guided setup, or the [`alm4d data`](../cli/data.md) commands, to keep
small, selected sets of configuration or reference records with your solutions. EXPORT writes the records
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

Not sure whether your records belong here? See
[configuration, business data and integrations](../concepts/data-and-migration.md#separate-configuration-business-data-and-integrations).

For custom data moves that a data entry cannot express, see
[Advanced data import and export with hooks](../config/example-hooks/data-import-export.md). For organization
and environment settings, use [environment settings](../setup/configuration-settings.md) instead.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | A small set of reference or configuration records must be the same in every environment. |
| Where is it in setup? | **Configure data** |
| Which setting is it? | `data` and `dataJobs` |
| Which command? | [`data`](../cli/data.md) |
| What should you know first? | It isn't a backup or a migration tool, and the records become readable in Git. |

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

## Configure In Guided Setup

Open the optional **Configure data** step. Add an entry, or select
a row to edit, move or remove it. If you change nothing, Apply leaves the committed value
in place.

![Configuration data table between the add and more-options menu sections](../setup/screenshots/data-configuration.png)

### Choose A Table

**Add a data entry** and **Edit a data entry** list every table in the selected DEV
environment with its display name and logical name. Type in the search box to narrow a
long list. When the table is not available in that environment, choose
**Type a table logical name...** and enter the logical name directly.

![Choosing a table from the environment list](../setup/screenshots/data-entry-add.png)

The environment is the solution source selected in **Configure solutions**, with the first
configured DEV environment as a fallback. If setup cannot reach the environment, the
table list is unavailable and the step asks for a typed logical name instead.

### Configure One Entry

![Data entry form with current values and direct edit actions](../setup/screenshots/data-entry-menu.png)

Each entry lets you set:

- a **dependency name**, unique across entries; the table logical name is the default;
- the **folder** for the JSON records, defaulting to `data/<tableName>`;
- the **columns** to export, or blank for all non-system columns;
- a **natural key** for file names and target matching;
- how removed target records are handled: delete, deactivate, keep, or a custom
  scriptblock;
- the entries this job waits for, or `none` for an independent job.

### Edit FetchXML

Choose **Use a FetchXML query** or **Edit the FetchXML query** when the entry needs linked
entities, grouped filters, or ordering that the column and filter options cannot express.
FetchXML replaces columns, filters and ordering for that entry.

![Editing a FetchXML query](../setup/screenshots/data-entry-fetchxml.png)

The query must contain exactly one top-level entity and match the selected table. When a
DEV environment is available, setup executes the query against it. If execution fails,
setup shows the Dataverse error and lets you choose **Edit FetchXML again** or
**Continue with this FetchXML**. Continuing keeps the query for EXPORT or DEPLOY, where it
will fail again unless the environment changes.

### Advanced Fields

Choose **Advanced query, matching and deletion fields** to edit less common options with
typed editors:

| Area | What you can change |
| --- | --- |
| Export query | Exclude or filter rows and columns, limit the number of rows, sort results, and export only active records. Export options are hidden when the entry uses FetchXML because FetchXML controls the query. |
| Matching target records | Choose which columns identify an existing record, add fallback match columns, map lookup columns, and ignore or skip updating selected properties. |
| Write behavior | Allow or block create and update operations, update only existing records, create only missing records, or choose upsert behavior. |
| Deletion | Set the state and status values used when deactivating a removed record, or supply a custom deletion scriptblock. |
| Runtime parameters | Override the parameters passed to export, deployment and deletion commands. |

Enter `--remove--` in a field to remove an override. **Advanced editing (PowerShell text)**
edits one whole entry as a hashtable. Setup parses scriptblocks and maps without running
them.

### Convert A CMT Schema

Choose **Convert a CMT schema** to create data entries from an existing Configuration
Migration Tool (CMT) schema XML file. Setup opens the shared repository file browser so
you can navigate folders, search and refresh, or type a repository-relative path, then
select the schema XML file. In browser setup, choose **Upload file** to add a local `.xml`
schema from your computer to the current repository folder and select it; uploads are
limited to 8 MB and do not overwrite existing files. Files ignored by `.gitignore` are
rejected because they would not be published. Uploaded files are included when setup
publishes the repository. Setup reads the file locally; it does not connect to Dataverse,
import a CMT package, or create, change or delete any record files under `data`.

![Converting a CMT schema into data entries](../setup/screenshots/data-cmt-schema.png)

See [what the conversion maps](#convert-from-a-cmt-schema).

## Add An Entry From The CLI

List referenced tables before the tables that look them up:

```powershell
./alm4d.ps1 data add contoso_category
./alm4d.ps1 data add contoso_setting --path data/settings `
  --columns contoso_name --columns contoso_value --columns contoso_categoryid --active-only on
```

[`alm4d data`](../cli/data.md) covers the table, folder, columns, FetchXML, sorting, dependencies and
create or update behavior. It has no options for natural keys, filters, protected columns or removed
records. Set those in guided setup or in the file.

## Write An Entry In The Config File

Setup and the CLI both write the `data` list in `alm-config.psd1`. Entries are table logical name strings
or hashtables:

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

## Property Reference

Entries deploy in the listed order. Deletion markers are processed in reverse.

| Property | Phase | Behavior |
| --- | --- | --- |
| `name` | Both | Dependency identifier for this job. Defaults to `tableName`. Must be unique across entries; set it when multiple entries use the same table. |
| `dependsOn` | Both | Names of other entries or [deployment dependency](../setup/deployment-ordering.md) references this job waits for. When omitted, the job waits for every entry listed before it, preserving fully serial execution. `@()` makes the job independent. Deployment-only references such as `phase:` and `hook:` affect DEPLOY only; EXPORT waits only for data entries. |
| `tableName` | Both | Table logical name. Required unless `fetchXml` supplies a single entity. |
| `path` | Both | Folder relative to the repository or artifact root. Defaults to `data/<tableName>`. Must be unique and must not contain `..` segments. |
| `columns`, `excludeColumns` | Export | Columns to export or exclude. Defaults to all non-system columns. Do not set both. |
| `filterValues`, `excludeFilterValues`, `excludeFilterOr`, `activeOnly` | Export | Passed to `Get-DataverseRecord`. Filters accept the cmdlet's `field:Operator` syntax and grouped `and`/`or`/`not` hashtables. |
| `orderBy`, `top` | Export | Passed to `Get-DataverseRecord`. |
| `fetchXml` | Export | Complete FetchXML query; see [FetchXML](#use-fetchxml). Cannot be combined with the simple query properties above. |
| `idProperties` | Export | Column or columns used to name JSON files. Defaults to `@('Id')`. Use a natural key when IDs differ between environments, for example `@('contoso_name')` or `@('firstname', 'lastname')`. These columns must be exported: include them in `columns` or keep them out of `excludeColumns`. |
| `matchOn` | Deploy | Identifies existing target records. A flat list (`@('contoso_name')`) is one match set; nested lists (`@(@('emailaddress1'), @('firstname', 'lastname'))`) are fallbacks tried in order. Defaults to `Id`, or to the configured `idProperties` when `idProperties` is not `Id`. The columns must be exported. |
| `lookupColumns`, `ignoreProperties`, `noUpdateColumns` | Deploy | Passed to `Set-DataverseRecord`. Use `ignoreProperties` to break circular lookup assignments, then set them in a later entry. |
| `noCreate`, `noUpdate`, `createOnly`, `upsert` | Deploy | Passed to `Set-DataverseRecord`. `upsert` requires a single `matchOn` set that is an alternate key. |
| `onDelete` | Both | `'delete'` (default), `'deactivate'`, `'none'`, or a scriptblock. See [Removed records](#handle-removed-records). |
| `deleteState` | Deploy | State/status applied by `onDelete = 'deactivate'`; defaults to `@{ statecode = 1 }`. |
| `exportParameters`, `deployParameters`, `deleteParameters` | Both | Extra cmdlet parameters; see [Advanced cmdlet parameters](#advanced-cmdlet-parameters). |

## Use Natural Keys

By default, each JSON file is named by the record's primary `Id`, and deployment matches
target records on that `Id`. Use `idProperties` when primary IDs differ between
environments, for example Teams created automatically with Business Units. In guided setup, set the
**natural key** on the entry. It writes:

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
[Edit FetchXML](#edit-fetchxml).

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

## Run Independent Jobs In Parallel

By default each entry waits for every entry listed before it, so the plan is fully
serial. In guided setup, choose the entries that each job waits for, or `none`, and set the limit under
**Advanced settings**. From the CLI:

```powershell
./alm4d.ps1 data add contoso_setting --depends-on contoso_category --depends-on contoso_product
./alm4d.ps1 data parallel set --max-parallel 2
```

In the file, `dependsOn` holds the same choice:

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

![Data scheduling settings](../setup/screenshots/data-advanced-settings.png)

## Handle Removed Records

When a record that was previously exported is no longer returned by the source query, it
is written to the entry's `deletions` subfolder unless you choose to keep it. Guided setup asks what to do
with removed records for each entry and stores the answer as `onDelete`. Deployment
processes deletion markers in reverse entry order:

| `onDelete` | Behavior |
| --- | --- |
| `'delete'` (default) | `Remove-DataverseRecord -IfExists` deletes matching target records. |
| `'deactivate'` | `Set-DataverseRecord -NoCreate` applies `deleteState` to matching target records. |
| `'none'` | No deletion markers are written or processed. |
| Scriptblock | Receives `($Records, $Entry, $Context)` and performs custom work. `$Records` is the deletion record array and `$Context` is the deployment hook context. |

Narrowing a filter or FetchXML query has the same effect as removing the records: anything that
stops matching becomes a deletion marker for every target. Review `deletions` in the pull request.

Deletes may need the reverse of the upsert dependency order, which is why they run from
the last entry to the first. Test deletion markers, repeated runs, and deactivation
state/status combinations in a non-production environment before enabling them in
production. Replayable operations such as `-IfExists` keep later releases safe.

## Folder Layout And File Columns

EXPORT creates the configured folder on the first run. Each record is one JSON file named
from `idProperties`, and removed records move to `deletions`. File and image columns are
downloaded to a `files` subfolder and uploaded again automatically during deployment.

Commit the folders with the rest of your source. Review them in pull requests and avoid
putting secrets or environment-specific values in any configured folder.

## Advanced Cmdlet Parameters

`exportParameters`, `deployParameters` and `deleteParameters` pass additional parameters
to the underlying Dataverse data operations. Values can be scriptblocks that receive the
operation context and emit exactly one value. The context contains `HookType`,
`BaseDirectory`, `Config`, and the matching hook context: export scriptblocks receive
`SourceDirectory`, `ArtifactStagingDirectory`, `TempDirectory` and `EnvironmentName`;
deployment scriptblocks receive `ArtifactsPath` and `UseUnmanagedSolutions`.

```powershell
@{
    tableName        = 'team'
    idProperties     = @('name')
    ignoreProperties = @('administratorid')
    exportParameters = @{
        Links = { param($Context) Get-ContosoTeamLink -Environment $Context.EnvironmentName }
    }
    deployParameters = @{
        BypassBusinessLogicExecution = @('CustomSync', 'CustomAsync')
        Retries                      = 3
    }
}
```

`TableName`, `Connection` and `FetchXml` are reserved in `exportParameters`;
`TableName`, `Connection`, `InputObject` and `Id` are reserved in `deployParameters`;
and `TableName`, `Connection`, `InputObject`, `Id` and `IfExists` are reserved in
`deleteParameters`. The pipeline supplies those values. Scriptblocks are trusted
PowerShell, not a security boundary.

## Compare Before Deploying

Read-only environment analysis compares proposed JSON records with the target using
the configured `matchOn` rules and reports exact create, update, delete and deactivate
operations by record identity. It shows identity keys and changed column names, but
not other record values, and honors `noCreate`, `noUpdate`, `createOnly`,
`ignoreProperties` and `noUpdateColumns`.
Ambiguous matches, lookup resolution, file-column attachments, custom cmdlet parameters
and scriptblocks are listed as unassessed; analysis never executes deletion scripts or
writes records.

Environment Analysis is a preview. See [its limits](environment-analysis.md).

## Migrate From Hooks

Repositories that used the supplied `data/system/export.ps1` and `data/system/import.ps1`
hooks can migrate one table at a time:

1. Add an entry for the table in **Configure data** or with `alm4d data add`, using the same columns, filters and
   `-idproperties` values as the hook.
2. Remove that table's export and import calls from the hook scripts. Remove the hook
   registrations and `assets` entries only when no other hook work remains.
3. Run EXPORT and DEPLOY to confirm the folder contents and target records match.

The folder format is unchanged, so existing JSON files continue to work. Direct
`Remove-DataverseRecord -IfExists` deletion matches the default `onDelete = 'delete'`;
add `onDelete = 'deactivate'` with `deleteState` for deactivation.

## Seed A New Environment Or Migrate Existing Data

`data` entries can seed a new environment with configuration and reference rows. Rehearse it like any
other release step:

1. **Start from a known baseline.** Apply the release's solutions and configuration to a
   disposable target, then seed on top of it. Record the starting state so failures
   can be told apart from pre-existing drift.
2. **Order by dependency.** Use `dependsOn` so referenced records exist before the
   records pointing at them, and keep independent entries parallel only where order
   doesn't matter (see [Run Independent Jobs In Parallel](#run-independent-jobs-in-parallel)).
3. **Match by natural key and run it twice.** With matching keys configured, a second run updates the same
   records instead of duplicating them. Check that, and your
   [removed-record behavior](#handle-removed-records), before you use it in production.
4. **Use realistic volume.** Tune `dataJobs.maxParallel` against the target's service limits, not a
   small development set.

Don't stretch `data` to carry business records. Put a small move that belongs to a schema change in a
`dataMigrations` or `afterData` [hook](writing-hooks.md#choose-the-hook-point). Run a large, historical
or cross-system move as a separate process. [Data and migration](../concepts/data-and-migration.md)
explains how to choose, [rehearse and cut over](../concepts/data-and-migration.md#rehearse-then-cut-over),
and [reconcile the result](../concepts/data-and-migration.md#reconcile-in-layers).

## Convert From A CMT Schema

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

Use **Convert a CMT schema** in guided setup, or `alm4d data convert-cmt <schema-file>`. The
conversion changes `alm-config.psd1` only. Run EXPORT afterwards to fill the folders.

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
