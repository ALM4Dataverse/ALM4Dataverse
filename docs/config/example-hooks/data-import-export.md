# Advanced Data Import and Export with Hooks

> [!NOTE]
> **Advanced.** For most configuration data, use the `data` setting. It
> exports, packages and deploys configuration records without custom scripts. Start with
> [Version configuration data](../../usage/versioning-configuration-data.md) and the
> [configuration data reference](../../usage/versioning-configuration-data.md).
>
> Use the hook approach on this page only when you need custom logic the `data` setting
> cannot express, such as conditional exports, cross-table transformations, or custom
> deletion or deactivation handling.

Use hooks to version small, intentional sets of configuration or lookup records with
your solutions.

> [!CAUTION]
> This is not an environment backup or a general-purpose production data migration
> service. Exported records become repository content. Choose tables/columns explicitly,
> review privacy requirements, and never export passwords, tokens, or customer data
> unintentionally.

## Register And Package The Hooks

The supplied template does not include example data hook scripts; create them from the
examples below. Register them in guided setup's **Configure assets and hooks** step, or with the CLI:

```powershell
./alm4d.ps1 hook set postExport --path data/settings/export.ps1
./alm4d.ps1 hook set postDeploy --path data/settings/import.ps1
./alm4d.ps1 asset add data/settings
```

Both write these entries to `alm-config.psd1`:

```powershell
@{
  hooks = @{
    postExport = @('data/settings/export.ps1')
    postDeploy = @('data/settings/import.ps1')
  }
  assets = @('data/settings')
}
```

EXPORT commits the record files, BUILD copies the asset folder, and DEPLOY/IMPORT run the
import hook. BUILD validation also runs deployment hooks against its validation
environment.

Unlike configured `data` folders, hook scripts and the folders they read or write must be
listed as assets. Registering a hook does not package its script or record folders.

## Exporting

Add your tables with the pattern below, reproducing the block for each table. By default,
all non-system columns are output. Add `-columns new_column1, new_column2` if you would
rather list them individually.

Edit `data/settings/export.ps1`:

```powershell
param([hashtable]$Context)

$ErrorActionPreference = 'Stop'

Get-DataverseRecord -TableName new_exampleconfigtable |
  Set-DataverseRecordsFolder -OutputPath $PSScriptRoot/new_exampleconfigtable -withdeletions

Get-DataverseRecord -TableName new_anotherconfigtable |
  Set-DataverseRecordsFolder -OutputPath $PSScriptRoot/new_anotherconfigtable -withdeletions
```

When EXPORT runs, a folder is created with a JSON file representing each record.

The filename is the ID of the record. For some records (for example Teams automatically
created when Business Units are created) this is an unstable system-generated value. You
can specify a list of column names to `-idproperties` instead. For example
`-idproperties new_name` or `-idproperties firstname, lastname`.

`-withdeletions` is optional. It records removed records in a subfolder called
`deletions` so you can mirror that as deletions or deactivations. See
[handle removed records](../../usage/versioning-configuration-data.md#handle-removed-records)
for the equivalent `data` setting.

> [!NOTE]
> **Advanced: record identity.** Primary IDs work when the same logical records are
> created with the same IDs across environments. Natural-key matching may be needed for
> existing target records. The same matching rules apply to `data` entries; see
> [use natural keys](../../usage/versioning-configuration-data.md#use-natural-keys).

## Importing/Deploying

Add your tables with the pattern below, repeating the block for each table. Create or update
referenced records before the records that depend on them. For circular dependencies, break
the chain first, then set the remaining lookup field in a second step.

> [!CAUTION]
> The example's second phase deletes target records. Review dependency order, test
> deletion markers in non-production, and make repeated runs safe before enabling it for
> production data. Deletes may need the reverse order from creating or updating records.

Edit `data/settings/import.ps1`:

```powershell
param([hashtable]$Context)

$ErrorActionPreference = 'Stop'

### Phase 1 - Upsert new and updated records

Get-DataverseRecordsFolder -InputPath $PSScriptRoot/new_exampleconfigtable |
  Set-DataverseRecord -TableName new_exampleconfigtable -Verbose

Get-DataverseRecordsFolder -InputPath $PSScriptRoot/new_anotherconfigtable |
  Set-DataverseRecord -TableName new_anotherconfigtable -Verbose

### Phase 2 - Remove/deactivate deleted records

Get-DataverseRecordsFolder -InputPath $PSScriptRoot/new_anotherconfigtable -deletions |
  Remove-DataverseRecord -TableName new_anotherconfigtable -Verbose -IfExists

Get-DataverseRecordsFolder -InputPath $PSScriptRoot/new_exampleconfigtable -deletions |
  Remove-DataverseRecord -TableName new_exampleconfigtable -Verbose -IfExists
```

The first phase creates or updates records, matching existing records by their primary ID.
Change this with `-matchon` on
`Set-DataverseRecord`, for example `-matchon firstname, lastname`.

The second phase deals with records removed from the source. You can delete them,
deactivate them, or add custom logic to rename them with a prefix.

Review deletion order for related tables: creating or updating records normally follows dependency order, while
deletes may need the reverse. Deletion markers can replay on later releases, so use
repeatable operations such as `-IfExists` and retain the intended history. For
deactivation, use that table's valid `statecode`/`statuscode` combination instead of
assuming one status value works for every table.

> [!TIP]
> Reuse the pipeline's default Dataverse connection; an undefined `$c` variable is not
> needed. Resolve record folders from `$PSScriptRoot` so the same script works from source
> and packaged artifacts. Keep related scripts and files in `assets` and fail on errors.

Test record creation and updates, relationships, deletion markers, and a second run against a non-production
target before enabling deletion in production.

For schema-changing migrations that need both old and new columns, use the
[`dataMigrations` hook](../../usage/writing-hooks.md#hook-stages) and review its single-solution timing
caveat. For the full lifecycle of hook-based records, see
[Writing hooks](../../usage/writing-hooks.md).
