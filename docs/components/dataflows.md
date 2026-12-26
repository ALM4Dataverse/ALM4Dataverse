# Power Platform Dataflows

Don't put a Power Platform dataflow in a solution that ALM4Dataverse deploys.
[Application users can't deploy dataflows](https://learn.microsoft.com/en-us/power-query/dataflows/dataflow-solution-awareness),
and DEPLOY signs in as an application user. Release its tables through ALM4Dataverse, then have a named
person import the dataflow, reconnect it and check a new refresh.

This page is about dataflows that load Dataverse tables. For Fabric items, see
[Power BI and Fabric workspaces](../usage/powerbi-fabric.md).

| Part of the dataflow | In the solution? | What you do in each target |
| --- | --- | --- |
| Queries and table mappings | Yes | Import them. Make changes only in development. |
| Destination tables | Only if you add them | Deploy them first in an ordinary solution. |
| Source credentials | No | Edit the connections after every import, even if the dataflow didn't change. |
| Incremental refresh settings | No | Apply them again after deployment. |
| Links to other dataflows | No | Reconnect them after deployment. |
| Loaded data | No | Refresh the dataflow. |

Dataflows can't use connection references or environment variables, so target settings can't supply the
source connection. Somebody has to open the dataflow in every environment.

## Decide Whether A Dataflow Fits

A dataflow suits a scheduled import that a licensed person can look after. That person must be available
in the release window for each environment.

Choose something else if releases must run unattended, or your policy doesn't allow a manual import to
production. A cloud flow or Azure integration may suit a recurring load.
[Configuration data](../usage/versioning-configuration-data.md) suits a small set of reference records.
For a one-time move, see [data and migration](../concepts/data-and-migration.md).

## Keep It Out Of The Automated Solutions

Put dataflows in a small solution that contains nothing else, and don't add that solution in guided
setup's **Configure solutions** step. Otherwise DEPLOY, IMPORT and BUILD validation all try to install it as the
application user. Setting `deployUnmanaged = $true` doesn't help: it changes the package, not who
imports it.

This has two consequences:

- **EXPORT and BUILD won't save it for you.** Export the dataflow solution yourself. Commit the `.zip`
  file in a folder listed as an [asset](../usage/writing-hooks.md#assets), so each build contains the
  exact file for the person who imports it.
- **The tables need another home.** Keep them in a solution that ALM4Dataverse deploys. Dataflows don't
  add their destination tables as required components, so a missing table won't be obvious until you test
  in a clean environment.

> [!CAUTION]
> If a managed solution already installed the dataflow, don't just remove it from that solution. EXPORT
> treats the removal as a reason to upgrade, and the
> [upgrade removes it from the target](../usage/exporting-changes.md#version-increments). Rehearse the
> move in a copy of the environment first.

## Use One Owner For Every Import

Have the same licensed account own and import the dataflow in a target every time. Updating a dataflow
that belongs to somebody else isn't supported. The import can report success while the dataflow keeps
running its old definition.

This happens because importing a dataflow creates an unmanaged layer, even in an environment that
[blocks unmanaged customizations](https://learn.microsoft.com/en-us/power-platform/alm/block-unmanaged-customizations#dataflows-arent-blocked).
The new definition can sit in the managed layer while the old one remains active above it.
[Solution layers](../concepts/solution-layers.md) explains the general behavior.

For that reason, consider importing this one small solution **unmanaged**. It avoids an old definition
hiding a new managed one. It's a deliberate exception to
[managed deployment](../concepts/solutions.md), so agree to it in advance and don't extend it to the
tables. If your policy requires managed solutions, use the same owner and check the definition that's
running after every import.

## Release It

Example: Contoso build 184 adds a column that the nightly supplier dataflow fills.

1. **Deploy build 184.** This adds the column. The old dataflow can keep running because it doesn't know
   about it.
2. **Hold the next environment.** Use an [approval](../concepts/approvals-and-releases.md) so the release
   doesn't move on while the manual work is unfinished.
3. **Import the dataflow file from build 184** as its owner. Don't export a newer copy. The environment
   mustn't be in administration mode unless background operations are enabled.
4. **Reconnect it.** Open **Dataverse** > **Dataflows**, edit the dataflow and enter its credentials. You
   can't do this from the **Solutions** page. Restore incremental refresh and links to other dataflows,
   then publish.
5. **Run a new refresh.** Yesterday's success doesn't count. Compare row counts with the source and check
   a supplier record that should contain the new value.
6. **Restore the schedule, then approve the next environment.**

If you're removing a column, reverse the first part: update the dataflow so it stops using the column
before you deploy the build that deletes it.

If a query is wrong, fix it in development. A repair made only in production will be missing from the
next import.

## Watch Refreshes

DEPLOY can't tell you if a dataflow stops working later. An expired password can leave users with old
data and no error in the app.

- Use a cloud flow with the
  [dataflow refresh trigger](https://learn.microsoft.com/en-us/power-query/dataflows/send-notification-when-dataflow-refresh-completes)
  to alert support when a refresh fails.
- Alert on silence too. A dataflow that never starts won't send a failure. Check that a success arrived
  by the agreed time.
- Name who responds and who can renew the source credentials. Copy refresh history elsewhere if you need
  to keep it for audit.

## When Something Goes Wrong

| Symptom | Check first |
| --- | --- |
| DEPLOY fails on a dataflow solution | Whether the solution is still listed in `solutions`. The application user can't install it. |
| Import succeeds but the old query runs | Who owns the dataflow in the target, and whether an unmanaged layer holds the old definition. |
| The dataflow can't be scheduled | Its connections haven't been edited since the import. |
| A full load runs where you expected a small one | Incremental refresh wasn't restored. |
| It's missing from **Add existing dataflows** | Incremental refresh is enabled. Those dataflows aren't shown on the **From Dataverse** tab. |
