# Solutions

A solution boundary decides what ships together, what an upgrade can delete and who has to agree
before either happens. It's easy to draw early and expensive to move once production holds data.

Start with **one solution, one custom publisher, unmanaged in development and managed everywhere else**.
Split it when you have a reason from the list below, not because the solution looks big.

## Choose The Boundary

Keep things together when they change together. If a new column on the supplier table always needs a
form change and a flow change, putting them in three solutions gives you three things to order and no
extra freedom.

| Situation | Do this |
| --- | --- |
| One team, one release date | One solution |
| Several teams changing the same tables and apps | Still one solution. Work on branches with separate development environments, and merge in Git |
| Applications with different owners, release dates and tables | One solution each |
| Several applications building on common tables | A shared base solution, with each application's solution on top |
| A platform limit, such as package size, forces a split | Split out only what the limit affects |

Splitting doesn't avoid conflicts. It changes where you meet them. In one solution, two people
changing the same form get a merge conflict, and a reviewer sees both changes before anything is
built. In two solutions, both imports succeed and Dataverse decides the result through
[solution layers](solution-layers.md). You find out by opening the form.

Splitting by component type, such as "tables", "flows" and "apps", is usually the worst of both. Nearly
every change crosses the boundary, and the solutions can't be released independently.

If you do split:

- Use one publisher for all of them.
- Never put the same unmanaged component in two solutions.
- Keep related tables together. One lookup between tables in different solutions ties them together.
- Give a base solution its own development environment. Install it as *managed* in each application's
  development environment, so nobody can edit the base by accident.

Microsoft's [solution strategies](https://learn.microsoft.com/en-us/power-platform/alm/organize-solutions)
describe the same choices with diagrams.

### Keep Dependencies Pointing One Way

A dependent solution needs its base installed first, and the base can't be removed underneath it.
Put the base first in guided setup's **Configure solutions** step, or with `alm4d solution move`. DEPLOY imports in that order and applies
staged upgrades in reverse. See [solution settings](../setup/solutions-and-solution-checker.md).

Two solutions that extend each other's components are a trap: you may be unable to uninstall or
upgrade either. Move the shared part down into the base before that happens.

Dataverse doesn't detect every dependency. A flow that uses a column from another solution can import
successfully and then fail when it runs. Test an install into an environment that has never had your
solution, as well as an upgrade.

## Create The Publisher First

The publisher owns the components, and its prefix becomes part of their names. Once a component has
been installed as managed, you can't move it to another publisher. The only way out is to delete it
and create it again, which loses the data in a table or column unless you move it first.

So create a custom publisher with a meaningful prefix before the first table, and use it for every
solution in the application. Don't build in the default solution or with its default publisher.

## Use Managed Solutions Outside Development

Unmanaged solutions are for editing. Managed solutions are for everywhere else. BUILD packs both from
the same source, DEPLOY installs the managed one, and [IMPORT](../usage/importing-changes.md) always
installs unmanaged into development.

| | Managed in test and production | Unmanaged in test and production |
| --- | --- | --- |
| Removing something | An upgrade can remove what you dropped | Import never deletes. [Unmanaged cleanup](../setup/solutions-and-solution-checker.md#unmanaged-cleanup) runs afterward |
| Telling a release from a direct edit | Separate layers show who changed what | Both land in the same layer |
| Uninstalling | Removes the solution's components and their data | Deleting the solution leaves its components behind |

You can set `deployUnmanaged` for a solution during a transition. Don't leave it as the permanent answer.

You can't install a managed solution in the environment that holds its unmanaged original, so test the
managed package somewhere else.

A managed solution isn't a complete application. Rows, connections, secrets and security assignments
travel separately; [data and migration](data-and-migration.md) and
[settings and connections](settings-and-connections.md) cover those.

## Install, Update Or Upgrade

Dataverse can apply a newer managed solution in two ways, and they differ on one point: what happens
to components that were in the old version but aren't in the new one.

- An **update** leaves them in place.
- An **upgrade** deletes them, along with the data in any deleted table or column. A *staged*
  upgrade keeps old and new together until it's applied, which gives a migration time to run.

You don't choose between them when you deploy with ALM4Dataverse. EXPORT detects whether something was
removed and records that in the solution version. DEPLOY then compares the four-part version
(`Major.Minor.Build.Revision`) in the package with the one installed in *that target*:

| Installed in the target | What DEPLOY does with a managed solution |
| --- | --- |
| Nothing | Installs it |
| The same version | Skips the import. Hooks, data and the remaining steps still run |
| A different version with the same Major and Minor | Updates |
| A different Major or Minor | Upgrades |

What follows from that rule isn't always obvious:

- **Removing something in development schedules its deletion in production.** Taking a component out of
  the solution counts, even if it still exists in development.
- **Check Minor in the EXPORT commit.** If `2.4.3.7` became `2.5.3.0` and nobody meant to remove
  anything, stop there. See [version increments](../usage/exporting-changes.md#version-increments).
- **One build can update one target and upgrade another.** If production is three releases behind and any of
  them removed a component, production gets the upgrade.
- **An upgrade doesn't always mean a deletion.** Moving the branch to a new major version changes Major
  as well, so the next release upgrades even if you only added things.
- **DEPLOY only looks for a difference, not a higher number.** It doesn't refuse an older build for
  you, but Microsoft requires an update to have a higher version than the one installed. Going
  back needs a [recovery plan](recovery-and-operations.md).

Suppose the installed `2.4.0.6` has a `Payment terms` text column, and you replace it with a lookup.
Installing the new version in an empty environment looks perfect. In production the upgrade deletes
the text column and everything typed into it. Rehearse against the version production is running, and
[change the schema in steps](data-and-migration.md#change-schema-in-steps).

With several solutions configured, DEPLOY stages the upgrades, runs `dataMigrations` hooks, then applies them.
With only one, the upgrade can finish before those hooks run.

### Agree Who Owns Removals

If two teams share a solution, either can delete the other's work by leaving it out. Name one person
who confirms each removal: nothing depends on it, its data has been moved or can go, and it was meant.
Moving a component to another solution is a removal from the first one, so rehearse that too.

[Environment Analysis](../usage/environment-analysis.md) (**PREVIEW**) compares the proposed build with
the target before you deploy. Treat it as a prompt for that review, not a replacement.

## Move An Unmanaged Production To Managed

You can convert a production environment that was built from unmanaged imports. Plan it as a release of its own,
because there's no undo button short of restoring a backup.

1. **Settle the publisher.** After this you can't change it.
2. **Put everything you customized into one solution in development.** Include all of each table you
   created. For Microsoft tables, include [only what you changed](solution-layers.md#include-only-what-you-own).
   You can split later; untangling overlapping solutions during a conversion is far harder.
3. **Copy production and rehearse there.** Delete the *unmanaged solution record* that has the same name.
   Its components stay where they are. Don't delete the components themselves.
4. **Deploy the managed build to the copy.** Remove that old record first: DEPLOY compares names and
   versions and doesn't check whether the installed solution is unmanaged, so a matching version is skipped.
5. **Look for components that still have an unmanaged layer.** They were probably missed. Add them in
   development and repeat on a fresh copy.
6. **Prove the application works.** Compare record counts, open the forms with real user roles and run
   the important flows.
7. **Back up production and repeat the rehearsed steps.** Then
   [block unmanaged changes](solution-layers.md#block-direct-changes), or you'll be doing this again.

Microsoft's [conversion procedure](https://learn.microsoft.com/en-us/power-platform/alm/move-from-unmanaged-managed-alm)
has the detail for each step.

## Customize Dynamics 365 Apps

Sales, Customer Service and Field Service arrive as managed solutions that Microsoft updates on its own
schedule. Yours sits on top, so their changes can affect you when you haven't released anything.

- **Take only what you change.** Add the one column you altered on `account`, not the whole table.
- **Match app versions.** If development has a newer app than production, your solution can depend on
  something production doesn't have. [Set minimum versions](../setup/d365-apps.md) and DEPLOY
  installs or upgrades the apps first. An app upgrade can't be rolled back, so make a large one its
  own release.
- **Add rather than edit.** Your own form or view is easier to keep than a heavily changed Microsoft one.
- **Copy Microsoft's security roles instead of editing them.** Their updates can remove your changes.
- **Retest when Microsoft updates**, not only when you release.

## When Imports Take Too Long

A slow import uses up the maintenance window and tempts somebody to retry one that's still running.
Record how long each solution takes in test, then work through what you can change:

- **Whole Microsoft tables** added to change one view. Check this first.
- **A newly enabled language.** The first import of every solution afterward is slower. Do it before
  release day.
- **Several solutions where one would do.** DEPLOY uses two-stage upgrades when more than one is
  configured, which are slower than the single-stage kind it uses for one.

Two costs come with ALM4Dataverse. It always overwrites unmanaged changes on managed imports, and it
publishes all customizations at the end. Microsoft's
[performance advice](https://learn.microsoft.com/en-us/power-platform/alm/performance-recommendations)
is to avoid both for managed solutions. You can't turn either off, so allow for them in the window.

If an import exceeds the limit, check whether it's [still running](recovery-and-operations.md#when-an-import-times-out)
before you raise `importTimeoutSeconds` or try again.
