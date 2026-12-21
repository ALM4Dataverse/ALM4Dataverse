# Configure deployment order in guided setup

Guided setup exposes deployment ordering under **Advanced** as **Configure deployment
order**. The standard deployment order works for most applications, so this step is
optional and no configuration is required for existing repositories.

The step reads the committed item `dependsOn` values and `hooks` when opened. Closing
without changes or saving unrelated setup settings leaves existing configuration
unchanged; setup writes item dependencies and named hook steps only for values you
actually change.

For the complete property rules, reference identifiers and phase list, see
[Deployment dependencies](../config/alm-config.md#deployment-dependencies)
and [Hooks](../config/alm-config.md#hooks).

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

Configured items and named hook steps can add `dependsOn` directly on themselves. There
is no separate placement map or deployment container key. For example:

- a data entry can depend on `phase:solutionsStaged`;
- a SharePoint PnP set can depend on `data:contoso_settings`;
- a code site can depend on `phase:customizationsPublished`;
- a CMR app can depend on `sharepoint:core-site`;
- a named hook step can depend on another hook, `solution:*`, a wildcard such as
  `data:*`, or a phase anchor.

```mermaid
flowchart TB
    subgraph Phases [Fixed lifecycle phase spine]
        S1["preDeploy"] --> S2["preImport"]
        S2 --> S3["postImport"]
        S3 --> S4["dataMigrations"]
        S4 --> S5["afterUpgrade"]
        S5 --> S6["afterActivation"]
        S6 --> S7["afterPublish"]
        S7 --> S8["beforeData"]
        S8 --> S9["afterData"]
        S9 --> S10["afterSharePoint"]
        S10 --> S11["afterCmrApps"]
        S11 --> S12["postDeploy"]
        S12 --> S13["postDeploySettings"]
    end
    subgraph Items [Item-local dependsOn]
        M["module:path<br/>default: preDeploy"] --> Map["Each configured item declares optional dependsOn<br/>data:items dependsOn phase:solutionsStaged<br/>sharepoint:core-site dependsOn data:items<br/>codeSite:portal dependsOn phase:customizationsPublished<br/>cmrApp:key dependsOn sharepoint:core-site"]
        D["data:name<br/>default: beforeData"] --> Map
        P["sharepoint:name<br/>default: afterData"] --> Map
    end
    subgraph HookEntries [Hook entries inside one stage]
        L["Legacy script path string"] --> N1["Named entry without dependsOn<br/>waits for the preceding entry"]
        N1 --> N2["Named entry with dependsOn<br/>waits for referenced steps or dependencies"]
        N2 --> Order["Resolved hook entry order"]
    end
    subgraph Within [Order inside every phase]
        H1["Hook entries in resolved order"] --> H2["Assigned modules"]
        H2 --> H3["Assigned data"]
        H3 --> H4["Assigned SharePoint, sites and apps"]
    end
    Map --> S3
    Map --> S7
    Map --> S10
    Order --> H1
```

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

![Guided setup deployment order plan](./screenshots/deployment-order-plan.png)

## Effective deployment plan

The first table is read-only and shows the resolved order for the next build: required
built-in steps, each deployment phase, configured items at their effective phase, and
named hook steps. Each row shows:

- the step or item name;
- its type (built-in, hook, module, configuration data, SharePoint PnP, code site,
  classic site, CMR app or hook step);
- the phase where it runs;
- whether the position is **Default** or **Custom**;
- dependencies from `dependsOn`.

Selecting a plan row explains that the plan is read-only. Select a configured item or
named hook step below it to change dependencies.

## Edit item dependencies

The **Configured items** table lists data entries, infrastructure modules, SharePoint
PnP sets, code sites, classic Power Pages sites and CMR apps whose dependencies can be
edited. Selecting an item opens its dependency prompt:

- Enter one or more comma-separated references, leave blank to keep the current value,
  type `none` to replace defaults with an explicit empty dependency list, or type
  `default` to remove `dependsOn` and restore the default placement.
- Supported references are `data:<name>`, `module:<path>`, `sharepoint:<name>`,
  `codeSite:<path>`, `classicSite:<name>`, `cmrApp:<key>`, `hook:<name>`,
  `solution:<name>`, `solution:*`, `phase:<name>` and collection wildcards such as
  `data:*`.
- Existing settings on the item are unchanged; only its `dependsOn` value changes, blank
  keeps the current value, and `default` removes the property rather than materializing
  defaults.

Default phases are:

| Item | Default phase | Earliest allowed phase |
| --- | --- | --- |
| Infrastructure module | `preDeploy` | `preDeploy` |
| Configuration data entry | `beforeData` | `preDeploy` |
| SharePoint PnP template set | `afterData` | `preDeploy` |
| Power Pages code site | `afterPublish` | `afterPublish` |
| Classic Power Pages site | `afterPublish` | `afterPublish` |
| CMR app | `afterSharePoint` | `afterPublish` |

![Editing dependsOn for a configured item](./screenshots/deployment-order-item-dependency.png)

Items in the same phase run in the order shown in the plan. Modules, data entries and
SharePoint sets keep their historical category order unless a dependency requires a
different order. Data entries without `dependsOn` keep the serial chain in listed order;
data deletion markers are processed in reverse dependency order within their phase.

## Add or edit named hook steps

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

Named hook steps and legacy hook scripts receive the usual hook `-Context`; `HookType`
is the stage name and named entries also receive `StepName` with their configured
`name`. Named hook dependencies within a stage are ordered by `dependsOn`; entries
without `dependsOn` wait for the preceding entry in the stage.

![Adding a named hook step](./screenshots/deployment-order-add-step.png)

> [!CAUTION]
> Hooks are trusted PowerShell that runs with pipeline credentials. Review every script
> before applying. Deployment failures do not roll back earlier changes.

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
Azure DevOps and GitHub use the same
editor, console and browser flows, and `-ApplyConfig` validates the committed
configuration without opening the editor.

Deployment ordering is available when the selected ALM4Dataverse version supports it.
Older pinned versions keep this step unavailable, and their preview rejects dependency
ordering that relies on newer features: `dependsOn` on modules, SharePoint PnP sets,
classic sites, CMR apps or code sites, deployment references in data `dependsOn`,
named hook entries, or hooks in deployment stages added after v1.37.1. Legacy hook
paths in `preDeploy`, `dataMigrations` and `postDeploy`, and bare data-only `dependsOn`
references remain supported without this step.

Additional deployment hook stages are configured under **Configure assets and hooks**:
`preImport`, `preSolutionImport`, `postSolutionImport`, `postImport`,
`postSolutionUpgrade`, `afterUpgrade`, `afterActivation`, `afterPublish`, `beforeData`,
`afterData` and `afterSharePoint`, in addition to `preDeploy`, `dataMigrations` and
`postDeploy`. Per-solution hooks receive `SolutionName` and `SolutionIndex` in their
context.
