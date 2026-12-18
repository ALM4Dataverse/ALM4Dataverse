# Configure Data In Guided Setup

Both provider choices in [automated setup](automated-setup.md) include the same optional
**Configure data** step. Use it to set up
`data` in `alm-config.psd1` without hand-editing PowerShell until you
need an advanced option.

The step appears after **Configure solutions**. It reads the committed `data` value when
it opens, so existing entries are retained unless you remove or change them. Closing the
step without changes leaves the committed value in place. Each configured job appears as
a selectable subitem with a data icon on the setup map, and **Add a data entry** starts
the add flow directly from that map.

For the task guide and the complete property rules, see
[Version configuration data](../usage/versioning-configuration-data.md) and
[configuration data](../config/alm-config.md#configuration-data). For data moves that the
`data` setting cannot express, see
[Advanced data import and export with hooks](../config/example-hooks/data-import-export.md).

## Review And Manage The Current Jobs

Configured jobs appear as selectable rows in a table in the menu. Its columns show the
job, Dataverse table, JSON folder, removal behavior and dependencies, so you can review
the same plan EXPORT, BUILD and DEPLOY use.

![Configuration data table between the add and more-options menu sections](./screenshots/data-configuration.png)

Choose **Add a data entry** above the table to add a job. Select a table row to open its
actions, or use the row's **Remove**, **Move up** and **Move down** controls for direct
changes. The row actions include editing, removal, moving to a chosen position, viewing
PowerShell data and advanced text editing. Advanced scheduling settings and **Done** are
below the table.

## Convert A CMT Schema

Choose **Convert a CMT schema** to create data entries from an existing Configuration
Migration Tool (CMT) schema XML file. Setup opens the shared repository file browser so
you can navigate folders, search and refresh, or type a repository-relative path, then
select the schema XML file. In browser setup, choose **Upload file** to add a local `.xml`
schema from your computer to the current repository folder and select it; uploads are
limited to 8 MB and do not overwrite existing files. Files ignored by `.gitignore` are
rejected because they would not be published. Uploaded files are included when setup
publishes the repository. Setup reads the file locally; it does not connect to Dataverse,
import a CMT package, or create, change or delete any record files under `data`.

![Converting a CMT schema into data entries](./screenshots/data-cmt-schema.png)

The conversion adds one data entry per CMT entity, following CMT's entity import order
when present. Each entry keeps the selected columns, a FetchXML query built from the
entity filter, the columns CMT used to compare updates as the matching columns, and CMT's
update behavior (skip update becomes no-update; force create becomes create-only).
Converted entries keep removed records because CMT does not track deletions. Tables
already configured in `data` are skipped so conversion does not overwrite your entries.

CMT settings that `data` cannot express, such as relationships and disabling plug-ins,
are reported as warnings for manual review. Review the added entries before choosing
**Done**; existing CMT packages and record folders remain untouched. See
[Convert from a CMT schema](../usage/versioning-configuration-data.md#convert-from-a-cmt-schema)
for the full property mapping.

## Configure Data Scheduling

Select **Advanced settings** to edit `dataJobs.maxParallel`, the limit shared by every
configuration data job. A read-only field shows whether the limit is the shipped default
or an explicit override, with an Edit action beside it. The data step summary and preview
report the same value.

![Data scheduling settings](./screenshots/data-advanced-settings.png)

Parallelism applies only where `dependsOn` allows independent jobs to overlap. Entries
without `dependsOn` wait for every entry listed before them, so the plan stays serial
regardless of the limit. Set `1` to force sequential processing; valid values are `1`
through `8`. Choosing **Use the shared default** removes the override so the shipped
default of `2` applies again.

An unsupported hand-edited value is shown as invalid and blocks preview and apply until
it is corrected. Setup writes the value only when it differs from the committed
configuration and preserves other `dataJobs` keys and unrelated settings.

## Choose A Table

**Add a data entry** and **Edit a data entry** list every table in the selected DEV
environment with its display name and logical name. Type in the search box to narrow a
long list. When the table is not available in that environment, choose
**Type a table logical name...** and enter the logical name directly.

![Choosing a table from the environment list](./screenshots/data-entry-add.png)

The environment is the solution source selected in **Configure solutions**, with the first
configured DEV environment as a fallback. If setup cannot reach the environment, the
table list is unavailable and the step asks for a typed logical name instead.

## Configure One Entry

Adding or editing an entry opens a form of read-only fields. Each field shows its current
value—including the table, query style, dependency name, folder, columns, natural key,
removal behavior and dependencies—with an Edit action beside it. Choose Edit for one
value, then return to review the updated form. Advanced editing and Done remain separate
actions below the fields.

![Data entry form with current values and direct edit actions](./screenshots/data-entry-menu.png)

Each entry lets you set:

- a **dependency name**, unique across entries; the table logical name is the default;
- the **folder** for the JSON records, defaulting to `data/<tableName>`;
- the **columns** to export, or blank for all non-system columns;
- a **natural key** for file names and target matching;
- how removed target records are handled: delete, deactivate, keep, or a custom
  scriptblock;
- the entries this job waits for, or `none` for an independent job.

The removal choice applies when a previously exported record is no longer returned by the
source query. Delete removes the target record, deactivate applies the entry's state and
status values, and keep writes the deletion marker without processing it.

The table field keeps the current table at the top of the environment list. Other fields
pre-fill the current value, so changing one option does not require re-entering the rest.

Omit `dependsOn` to keep the default serial chain. Choose `none` only when the job is
independent and may run in parallel; see
[Run independent jobs in parallel](../usage/versioning-configuration-data.md#run-independent-jobs-in-parallel).

## Edit FetchXML

Choose **Use a FetchXML query** or **Edit the FetchXML query** when the entry needs linked
entities, grouped filters, or ordering that the column and filter options cannot express.
FetchXML replaces columns, filters and ordering for that entry.

![Editing a FetchXML query](./screenshots/data-entry-fetchxml.png)

The query must contain exactly one top-level entity and match the selected table. When a
DEV environment is available, setup executes the query against it. If execution fails,
setup shows the Dataverse error and lets you choose **Edit FetchXML again** or
**Continue with this FetchXML**. Continuing keeps the query for EXPORT or DEPLOY, where it
will fail again unless the environment changes.

## Advanced Fields

Choose **Advanced query, matching and deletion fields** to edit less common options with
typed editors:

| Area | What you can change |
| --- | --- |
| Export query | Exclude or filter rows and columns, limit the number of rows, sort results, and export only active records. Export options are hidden when the entry uses FetchXML because FetchXML controls the query. |
| Matching target records | Choose which columns identify an existing record, add fallback match columns, map lookup columns, and ignore or skip updating selected properties. |
| Write behavior | Allow or block create and update operations, update only existing records, create only missing records, or choose upsert behavior. |
| Deletion | Set the state and status values used when deactivating a removed record, or supply a custom deletion scriptblock. |
| Runtime parameters | Override the parameters passed to export, deployment and deletion commands. |

Each read-only field shows its current value with a direct Edit action. Enter
`--remove--` in a field editor to remove an override. Scriptblocks and nested maps are
entered as PowerShell data text, parsed without execution, and validated by the same
entry checks used before apply. See the
[configuration data reference](../config/alm-config.md#configuration-data) for every
property and its meaning.

## Advanced Editing

The advanced-field editors do not cover the whole entry as a single expression.
Choose **Show the data entry as text** to inspect one entry, or **Advanced editing
(PowerShell text)** to change it. The prompt is labelled **Advanced editing** and links to
the guidance doc. The value is one PowerShell hashtable expression and must use literal
values and scriptblocks, just like `alm-config.psd1`.

Advanced editing is intentionally per entry; there is no whole-`data` replacement step.
FetchXML supplied through advanced editing is also executed and validated before the
entry is accepted. See [Use FetchXML](../usage/versioning-configuration-data.md#use-fetchxml)
for an example, and
[advanced cmdlet parameters](../usage/versioning-configuration-data.md#advanced-cmdlet-parameters)
for parameter overrides.

> [!NOTE]
> `-ApplyConfig` reads the committed `data` value and packages its folders. It does not
> open the data editor; edit and commit `alm-config.psd1` to change data in that mode.
