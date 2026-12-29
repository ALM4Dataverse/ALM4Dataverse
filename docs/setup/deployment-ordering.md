# Deployment Order

The standard order works for most applications, so you rarely need this page. Read it when a
step has to run earlier or later than its default. Guided setup edits the order under
**Advanced > Configure deployment order**.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | One step has to run earlier or later than normal. |
| Where is it in setup? | **Advanced > Configure deployment order** |
| Which setting is it? | `dependsOn` on the item |
| Which command? | Inspect it with [`deployment-order`](../cli/deployment-order.md) |
| What should you know first? | Most applications never need it. Phases that protect the deployment can't be reordered. |

## Concepts

Deployment ordering has two parts: a fixed sequence of phases that protects the
deployment safety rules, and optional dependencies that choose where configured work
runs inside that sequence. Apps are installed first, solutions are staged before
migrations and upgrades, upgrades are applied in reverse dependency order, processes are
activated before publishing, Power Pages and Code Apps are uploaded after publish, and
post-deployment settings and verification run last.

### Simple defaults

Without any `dependsOn` values or named hook entries, every item uses its default phase
and the deployment runs in this order:

```mermaid
flowchart TB
    subgraph Setup [Before solutions are staged]
        A["Preflight validation"] --> Apps["Install or upgrade Dynamics 365 apps"]
        Apps --> Settings["Apply pre-deployment settings"]
        Settings --> B["preDeploy hooks"]
        B --> C["Infrastructure modules<br/>default: preDeploy"]
        C --> D["preImport hooks"]
    end
    subgraph Import [Solution staging and upgrades]
        E["Stage solutions<br/>preSolutionImport and postSolutionImport per solution"] --> F["postImport hooks"]
        F --> G["dataMigrations hooks"]
        G --> H["Upgrade solutions in reverse order<br/>postSolutionUpgrade after each upgrade"]
        H --> I["afterUpgrade hooks"]
    end
    subgraph Publish [Activation, publish and uploads]
        J["Activate processes"] --> K["afterActivation hooks"]
        K --> L["Publish customizations"]
        L --> M["afterPublish hooks"]
        M --> N["Upload Power Pages sites<br/>code sites and classic sites"]
    end
    subgraph Data [Data, SharePoint and completion]
        O["beforeData hooks"] --> P["Configuration data<br/>default: beforeData"]
        P --> Q["afterData hooks"]
        Q --> R["SharePoint PnP sets<br/>default: afterData"]
        R --> S["afterSharePoint hooks"]
        S --> T["Deploy CMR apps<br/>default: afterSharePoint"]
        T --> U["afterCmrApps phase"]
        U --> V["postDeploy hooks"]
        V --> W["Post-deployment settings"]
        W --> X["postDeploySettings phase and verification"]
    end
    D --> E
    I --> J
    N --> O
```

### Advanced overrides

In guided setup, open **Advanced > Configure deployment order** and select an item to
[change what it waits for](#edit-the-order-in-guided-setup). From the CLI, use `--depends-on` when you add
or change the item:

```powershell
./alm4d.ps1 data set contoso_settings --depends-on phase:solutionsStaged
./alm4d.ps1 sharepoint set core-site --depends-on data:contoso_settings
```

Both write `dependsOn` on the item. For example:

- a data entry can depend on `phase:solutionsStaged`;
- a SharePoint PnP set can depend on `data:contoso_settings`;
- a code site can depend on `phase:customizationsPublished`;
- a CMR app can depend on `sharepoint:core-site`;
- a named hook step can depend on another hook, `solution:*`, a wildcard such as
  `data:*`, or a phase anchor.

<details>
<summary>Config file equivalent</summary>

```powershell
@{
    data = @(
        @{
            name      = 'contoso_settings'
            dependsOn = @('phase:solutionsStaged')
        }
        @{
            name      = 'contoso_details'
            dependsOn = @('contoso_settings')   # existing bare data reference still works
        }
    )

    sharepointpnp = @{
        sets = @(
            @{
                name      = 'core-site'
                path      = 'sharepoint/core-site'
                dependsOn = @('data:contoso_settings')
            }
        )
    }

    hooks = @{
        postDeploy = @(
            @{
                name      = 'verify-reference'
                script    = 'hooks/verify.ps1'
                dependsOn = @('data:contoso_details', 'hook:seed-reference')
            }
        )
    }
}
```

</details>

An item's explicit `dependsOn` replaces its default placement; its phase is the latest
phase required by its dependencies. Wildcards such as `data:*` depend on every other
configured step of that kind, and `solution:*` means every configured solution is
staged. Within each phase, hook entries run before items. A legacy hook string or named
entry without `dependsOn` waits for the preceding entry in that stage. A named entry
with `dependsOn` waits for its named dependencies in the same stage, because earlier
stages are already satisfied. Dependencies cannot cross operation families, form cycles,
reference unknown steps, point from a hook to an item in the same or later phase, or
move code sites, classic sites or CMR apps before `afterPublish`. Per-solution hooks
(`preSolutionImport`, `postSolutionImport` and `postSolutionUpgrade`) cannot depend on a
phase or solution milestone that completes only after every solution reaches that
point. The runtime and guided setup validate these rules before deployment or Apply.

## References

Supported item identifiers are case-insensitive:

- `module:<path>` refers to a `modules` entry's repository `path`. Duplicate module
  paths are rejected.
- `data:<name>` refers to a `data` entry's `name` (or default `tableName`).
- `sharepoint:<name>` refers to a `sharepointpnp.sets` entry's `name`.
- `codeSite:<path>` refers to a solution `codeSites` path. The entry can be a string
  shorthand or a hashtable with `path` and optional `dependsOn`.
- `classicSite:<name>` refers to a `classicPowerPagesSites` entry's `name`.
- `cmrApp:<key>` refers to a `cmrApps` entry's `key`; the entry can be a string
  shorthand or a hashtable with `key` and optional `dependsOn`.
- `hook:<name>` refers to a named hook entry. In a hook's own `dependsOn`, the
  `hook:` prefix is optional.
- `solution:<name>` refers to a configured solution; `solution:*` refers to all
  configured solutions.

Collection wildcards such as `module:*`, `data:*`, `sharepoint:*`, `codeSite:*`,
`classicSite:*`, `cmrApp:*` and `hook:*` depend on every configured step of that kind
except the dependent step itself. A wildcard that matches nothing is an error.

`phase:<name>` anchors a step to the fixed deployment lifecycle. The canonical phases
and their friendly aliases are:

| Canonical phase | Friendly alias | Position |
| --- | --- | --- |
| `preDeploy` | `preDeploymentSettings`, `appsInstalled` | After pre-deployment settings and the `preDeploy` hook. |
| `preImport` | — | Before solutions are staged. |
| `postImport` | `solutionsStaged` | After solutions are staged and before `dataMigrations`. |
| `dataMigrations` | — | After staging and before managed upgrades. |
| `afterUpgrade` | `solutionsUpgraded` | After managed upgrades and before activation. |
| `afterActivation` | `processesActivated` | After process activation and before publish. |
| `afterPublish` | `customizationsPublished` | After publish and before uploads/data. |
| `beforeData` | `contentUploaded` | After content uploads and before declarative data. |
| `afterData` | — | After declarative data and before SharePoint PnP. |
| `afterSharePoint` | `sharePointDeployed` | After SharePoint PnP and before CMR apps. |
| `afterCmrApps` | `cmrAppsDeployed` | After CMR apps and before the `postDeploy` hook. |
| `postDeploy` | — | After the `postDeploy` hook and before post-deployment settings. |
| `postDeploySettings` | `postDeploymentSettings` | After post-deployment settings and before verification. |

## Default phases

| Item | Default phase | Earliest allowed phase |
| --- | --- | --- |
| Infrastructure module | `preDeploy` | `preDeploy` |
| Configuration data entry | `beforeData` | `preDeploy` |
| SharePoint PnP template set | `afterData` | `preDeploy` |
| Power Pages code site | `afterPublish` | `afterPublish` |
| Classic Power Pages site | `afterPublish` | `afterPublish` |
| CMR app | `afterSharePoint` | `afterPublish` |

Items in the same phase run in the order shown in the plan. Modules, data entries and
SharePoint sets keep their historical category order unless a dependency requires a
different order. Data entries without `dependsOn` keep the serial chain in listed order;
data deletion markers are processed in reverse dependency order within their phase.

## Edit the order in guided setup

The first table is read-only and shows the resolved order for the next build: required
built-in steps, each deployment phase, configured items at their effective phase, and
named hook steps.

![Guided setup deployment order plan](screenshots/deployment-order-plan.png)

Select an item under **Configured items** to change its dependencies. Leave the prompt blank to
keep the current value, type `none` for an explicit empty list, or `default` to remove
`dependsOn`.

![Editing dependsOn for a configured item](screenshots/deployment-order-item-dependency.png)

### Add or edit named hook steps

Named hook steps are hashtable entries inside a stage's `hooks` array. Choose **Add
named hook step** to create one:

1. Enter a unique name using letters, digits, underscores, dots or hyphens.
2. Choose a repository script file, or use a shared `[alm]/...` script path. The script
   must also be packaged in `assets` or a data folder.
3. Select the hook stage where it runs.
4. Optionally list steps that must run first using the same step and phase references as
   item dependencies. Type `none` for an explicit empty dependency list, or `default` to
   remove `dependsOn` and use the stage's default ordering.

Select an existing named hook step row to edit its fields, move it to another stage or
remove it. Existing legacy string script paths remain valid and retain their listed
order.

![Adding a named hook step](screenshots/deployment-order-add-step.png)

> [!CAUTION]
> Hooks are trusted PowerShell that runs with pipeline credentials. Review every script
> before applying. Deployment failures do not roll back earlier changes.

## Rules for named hook entries

A named entry requires a globally unique name matching the same identifier rules as
configuration data jobs (letters, digits, `_`, `.` and `-`), a non-empty script path,
optional `dependsOn` using the same references, phases and wildcards as items, and
optional Boolean `skipWhenDataverseDisabled` with the same behavior as legacy entries.
Hook-to-hook dependencies must be in the same operation family (deployment, export,
build or verification) and same or earlier hook stage. A deployment hook cannot depend
on an item in the same or a later phase because hooks run before items in their phase.
The per-solution stages `preSolutionImport`, `postSolutionImport` and
`postSolutionUpgrade` run once for each solution, so they cannot depend on a phase or
solution milestone that completes only after all configured solutions reach that point;
for example, `postSolutionImport` cannot depend on `phase:postImport` or `solution:*`,
and `postSolutionUpgrade` cannot depend on `phase:afterUpgrade`.

Within a hook stage:

- legacy string entries run in listed order;
- a named entry without `dependsOn` waits for the preceding entry in that stage;
- a named entry with `dependsOn` waits for its named hook dependencies in the same
  stage (dependencies in earlier stages are already satisfied);
- `hook:*` waits for every other configured deployment hook, including legacy entries
  in the same stage.

See [hooks and assets](../usage/writing-hooks.md#named-hook-entries) for the entry format.

## Validation and preview

The screen and **Preview changes** block applying while validation errors remain, for
example:

- an unknown step identifier, unknown phase anchor, unknown solution or wildcard that
  matches no configured step;
- a duplicate named hook entry, a dependency cycle, a self-dependency, a hook dependency
  on an item in the same or later phase, or a dependency across operation families;
- a code site, classic site or CMR app moved before `afterPublish`;
- a hook script that is missing or not packaged.

The setup map shows an amber warning when the committed ordering is invalid. The
**Preview changes** summary reports item dependency overrides and named hook steps.
Applying changes only the configured values you edited and preserves unrelated settings
and comments outside the edited values. Because a changed section is rewritten as a
whole, comments or custom formatting inside that changed value may not be preserved.
Azure DevOps, GitHub and GitLab use the same
editor, console and browser flows, and `-ApplyConfig` validates the committed
configuration without opening the editor.

Deployment ordering is available when the selected ALM4Dataverse version supports it.
Older pinned versions keep this step unavailable, and their preview rejects dependency
ordering that relies on newer features: `dependsOn` on modules, SharePoint PnP sets,
classic sites, CMR apps or code sites, deployment references in data `dependsOn`,
named hook entries, or hooks in deployment stages added in `v1.51.0`. Legacy hook
paths in `preDeploy`, `dataMigrations` and `postDeploy`, and bare data-only `dependsOn`
references remain supported without this step.
