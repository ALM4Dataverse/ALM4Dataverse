# Data And Migration

A Dataverse solution carries tables, forms, flows and plug-ins. It doesn't carry the rows an app
needs, the script that fills in a new column, or the records your users already own. Leave those out
of the plan and the solution imports cleanly into an app nobody can use.

This page helps you decide which data travels with a release, which needs a migration of its own,
and how to change a live schema without losing records.

## Separate Configuration, Business Data And Integrations

Decide which of these you have before you choose a tool. One change often contains all three.

| | Configuration data | Business data | Integration |
| --- | --- | --- | --- |
| What it is | A small set of rows the app needs to behave correctly: categories, settings, queues, reference lists | Records people create and maintain: accounts, cases, orders, notes, attachments | Records exchanged with another system for as long as the app is live |
| Who owns the rows | The application team, in source control | The business | Both systems, under agreed rules |
| How it moves | With every release, through the [`data`](../usage/versioning-configuration-data.md) setting | A migration with its own rehearsal, cutover and sign-off | A running process with its own monitoring |

Suppose Contoso replaces a free-text payment terms column on its supplier table with a fixed list.
The list of terms is configuration, because every environment needs the same rows. The suppliers are
business data and stay where they are. Filling in the new lookup on each supplier is a one-off
migration. Sending approved suppliers to the finance system is an integration, and it must not fire
because a rehearsal or a bulk update touched every supplier.

Test and sample data belong in none of these columns. Seed them separately, and never from something
that runs against production.

## Decide Who Owns Each Configuration Row

DEPLOY writes the build's configuration rows over the matching rows in the target. Rows that were
never in source are left alone. That's what you want for rows the team owns, and a problem for
values an administrator maintains in production. Decide for each table:

- **How rows are matched.** Use a business key, such as a name or code, when the target could
  already hold the row under a different ID. Matching on the wrong key creates duplicates.
- **Whether production values win.** If administrators maintain a value in the target, exclude that
  column from updates with `noUpdateColumns`, or create the row once and leave it alone with
  `createOnly`.
- **What happens when a row leaves source.** The default is `onDelete = 'delete'`, which deletes the
  matching row in every target. Choose `deactivate` when live records may still point to the row, or
  `none` when the target should keep it.

> [!WARNING]
> Narrowing a filter counts as removing rows. A record that was exported before and no longer
> matches the query becomes a deletion for every environment. Review the `deletions` folders in the
> pull request, and test removals in a non-production environment first.

See the [property reference](../usage/versioning-configuration-data.md#property-reference) for these
options and [removed records](../usage/versioning-configuration-data.md#handle-removed-records) for
what each deletion choice does.

## Keep Personal Data And Secrets Out Of The Repository

Every exported row becomes permanent repository history and part of each build. Deleting it in a
later commit doesn't remove it from either. So:

- Name the columns to export for any table that could hold personal data, instead of taking the
  default of all non-system columns. Check owner, contact and free-text columns in the first export.
- Keep URLs, connection IDs and credentials in each target's
  [settings](settings-and-connections.md). A row that holds an environment-specific value will
  overwrite production with development's.
- Version migration mappings, queries and scripts. Keep the extracts, rejected rows and
  reconciliation reports in access-controlled storage with an agreed deletion date.

BUILD doesn't scan data or assets for personal data or secrets. Your review is the control.

## Put Steps In The Right Order

A step that runs before the thing it depends on leaves you with a half-finished deployment. The
[standard order](../setup/deployment-ordering.md#simple-defaults) stages solutions, runs migrations
while old and new schema coexist, applies upgrades, turns on processes, publishes, then loads
configuration data. Three consequences catch people out:

- **Configuration rows arrive late.** They load after upgrades, so a `dataMigrations` hook can't use
  rows from the same build. Run the work in `afterData`, or move that data entry earlier with
  `dependsOn = @('phase:solutionsStaged')`.
- **Processes are already on when data loads.** Writing rows can trigger flows and plug-ins. Decide
  whether that's wanted before you load a large set.
- **A single solution may not get a migration window.** With only one configured solution, the
  import can finish its upgrade before `dataMigrations` runs. Don't rely on a removed column still
  being there. Split the change across releases instead.

Within the configuration rows, load parents before children. If two tables point at each other, load
one without the lookup and fill it in with a later entry.

## Use A Hook Only When Settings Can't Do The Job

A [hook](../usage/writing-hooks.md) is a script that runs at a fixed point with deployment
credentials. That makes it powerful, and it means a reviewer has to read code to know what a release
will change. Check for a declarative setting first: most reference data, settings, connections and
file mappings have one.

Hooks suit small transformations, a call to a service with no built-in support, and checks. They're
a poor place for large loads. A hook has no checkpoint unless you write one, its time counts against
the deployment, and it runs again on every later release until you remove it.

### Make Hooks Safe To Run Twice

Retries, redeployments, BUILD validation and IMPORT all run deployment hooks, even when every
solution import is skipped. Nothing rolls back a hook that fails halfway. Assume a second run and
design for it:

- Match on a stable key and update, rather than always creating.
- Only touch rows that still need the change. A backfill that fills *empty* lookups won't overwrite
  a value somebody has corrected since.
- Before calling another system, look up the request by a key you chose, such as target, build and
  operation. If it completed, record the result and move on. If it never started, send it once.
- If you can't tell whether it completed, stop with a clear error. A person can check. A guess can
  create a second order.

Prove it by running the hook twice against the same non-production environment. The second run
should change nothing.

## Change Schema In Steps

Replacing a column in one release removes the old data and breaks anything still reading it, and
redeploying the older build won't bring the values back. Spread the change across releases:

1. **Expand.** Add the new column or table beside the old one. Remove nothing.
2. **Migrate.** Copy the values while both exist, using a hook for a small set or a separate process
   for a large one. Then switch apps, flows, reports and integrations to the new column.
3. **Contract.** Remove the old column in a later release, once nothing reads it.

For the payment terms example, one build adds the lookup, loads the list of terms and backfills
suppliers in an `afterData` hook. The text column stays until a later build removes it.

Before you contract, check two things that Dataverse's own dependency check won't tell you. Reports,
integrations and scripts outside Dataverse may still read the old column. And every target must have
been through the migrating release: an environment that jumps straight from the old build to the
contracting one can lose the data without ever copying it. Remove the backfill hook only after that
too.

Removing a component changes how the solution is installed. EXPORT and DEPLOY choose the upgrade for
you; see [version increments](../usage/exporting-changes.md#version-increments).

## Choose How To Move Business Data

Default to a separate, supervised process for business records. A deployment hook is reasonable when
the change is bounded, belongs to this schema change and comfortably fits the release window.

| Approach | Fits | Watch out for |
| --- | --- | --- |
| Deployment hook | A small backfill tied to one release | Runs again on retry, BUILD validation and IMPORT |
| [Configuration Migration Tool](https://learn.microsoft.com/en-us/power-platform/admin/manage-configuration-data) or [`pac data`](https://learn.microsoft.com/en-us/power-platform/developer/cli/reference/data) | A one-off move of a small or medium set of related tables | Not a bulk engine, and no record of removed rows |
| Script using the [Dataverse Web API](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/webapi/overview) or PowerShell | Transformations you need to control closely | You write the batching, throttling, retries and error records |
| [Dataflows](../components/dataflows.md), Azure Data Factory or Fabric | Large, historical or repeated loads with joins | Identity, network access and rejected rows need designing |
| [Migration4Dataverse](https://alm4dataverse.github.io/migration4dataverse/stable/) | Reviewable migration files with checkpoints and captured row errors | A separate project in **early preview**, described by its own docs as not production-ready. Test it on non-production data first |

ALM4Dataverse packages and runs your hooks. It doesn't throttle, checkpoint or reconcile a migration
for you.

## Plan The Migration First

These answers change the design, so get them before anyone writes a mapping:

- **Which source wins** when two systems disagree, and who decides?
- **What stays behind?** Closed cases and audit history can often stay in a read-only archive. Write
  down what you exclude, or its absence will look like a failure.
- **How do owners map?** Users, teams and business units must exist in the target before rows can
  belong to them. People who've left need a rule.
- **What runs when a row is created?** Plug-ins, flows, duplicate detection and integrations fire
  during a load. Either allow them, or have a named person turn them off and back on as a step in
  the runbook.
- **How long does it take** at real volume, against the target's API limits?

## Rehearse, Then Cut Over

A plan that has never moved realistic data is a guess. Development data won't contain the odd values
people have typed over the years, so rehearse on an access-restricted copy of production, with
outbound connections pointed at test systems.

1. Start from the release production is running, then deploy the candidate build. Record both build
   numbers.
2. Run the same steps you'll run on the day, with the same scripts and people. Time them.
3. Reconcile, then have real users in real roles try the work they do most.
4. If a mapping is wrong, fix it in source, build again, reset the copy and start from step 1. Don't
   correct rows by hand in the rehearsal environment. You'd be proving a process production won't
   follow.

[BUILD validation](../usage/building-releases.md#build-validation) can deploy a baseline and then
the candidate for you. It doesn't reset the environment or check your records, so resetting and
reconciling stay with your team. Don't let two builds use the same copy.

For cutover, stop changes in the source or plan a final load of whatever changed. Agree beforehand
the latest time you can still turn back, and who makes that call. A partly loaded system isn't ready
because the window ran out. See [recovery](recovery-and-operations.md) for what a restore would cost
you.

## Reconcile In Layers

> [!IMPORTANT]
> A successful load isn't a correct one. Counts can match while owners, statuses, lookups or balances are
> wrong. Agree the checks with the business before the load, not after you've seen the results.

Check in this order, because each layer finds what the one before it can't:

1. **Counts and totals.** Rows by table and by segment, plus sums for money and quantities.
2. **Keys and relationships.** No duplicates or empty lookups, and the right owner, status and
   attachments.
3. **Business rules.** Statements the owner can agree with, such as "every open case has an owner".
4. **People.** Representative users confirm records they know.

List every rejected or manually corrected row with its source key, the reason and an owner. The
migration is finished when the business can use the data and somebody owns each exception.

### Example: A Count That Looked Right

Contoso rehearses its payment terms change on 412 suppliers:

| Old text | Suppliers | New term | Result |
| --- | ---: | --- | --- |
| 30 days | 241 | Net 30 | Accepted |
| Net 30 | 102 | Net 30 | Accepted |
| 60 days | 46 | Net 60 | Accepted |
| 30 EOM | 23 | None | Stopped: nobody had mapped it |

All 412 suppliers are still there, so a row count passes. Checking for empty lookups finds the 23.
The obvious guess is Net 30, but finance explains that "30 EOM" means 30 days from the end of the
month. Guessing would have paid 23 suppliers on the wrong date.

The new term and its mapping both ship in the package, so the fix needs a new build. The team resets
the copy and rehearses again: 343 Net 30, 46 Net 60, 23 end of month, none empty. They keep both
reports. The first shows why the mapping exists.
