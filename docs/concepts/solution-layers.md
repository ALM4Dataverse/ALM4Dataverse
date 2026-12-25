# Solution Layers

You deployed the fix, the import succeeded, the version is right, and users still see the old form.
Usually the pipeline did its job. Something above your solution is winning.

Dataverse doesn't merge an import into one copy of your application. It keeps each solution's version of a
component as a separate layer and works out what users see from the stack. Once you know which
layer is on top, most "the deployment didn't work" mysteries become short conversations.

## How Layers Stack

**Every component has its own stack, in every environment.** There's no single stack for a solution.
One view can show your latest release while the form beside it doesn't.

```mermaid
flowchart TB
    U["Unmanaged layer<br/>all direct edits and unmanaged imports, in one layer"]
    A["Managed: application solution"]
    B["Managed: base solution"]
    S["System layer<br/>supplied by Microsoft"]
    U --- A --- B --- S
```

From the bottom up:

1. **The system layer** has what the platform needs to work.
2. **Managed layers** come next, one for each managed solution that includes the component. The last
   solution installed sits above those installed before it.
3. **The unmanaged layer** is always on top. There's only one per component. Every direct edit and every unmanaged
   solution shares it, so it can't tell you which of them made a change.

A component has a layer from a solution only if that solution includes it. Many components have just one.

### The Top Layer Wins, With Exceptions

For most components, including views, columns, flows and web resources, the highest layer decides what runs.
The layers underneath are still there and still get updated. Nobody sees them.

Model-driven apps, forms and site maps merge instead. A form can show your new section *and* a
field someone added directly in production. If two layers can't be merged, Dataverse puts the leftovers on a
form tab named **Conflicts Tab**. So for these, checking only the top layer isn't enough. Open the
form a real user gets.

Security roles have their own rules. Importing a custom role replaces its privileges, so a
privilege added by hand in production disappears. Microsoft describes
[each merge rule](https://learn.microsoft.com/en-us/power-platform/alm/how-managed-solutions-merged).

## What Each Action Does To The Stack

| Action | Effect on layers |
| --- | --- |
| Install a managed solution | Adds a layer for each component it includes, above managed layers already there |
| Update | Changes that solution's layers. Components missing from the package keep theirs |
| Stage an upgrade | Puts a pending layer on top within that solution. **Its behavior is live before the upgrade is applied** |
| Apply an upgrade | Combines the solution's layers into a new base and removes components the package dropped |
| Uninstall a managed solution | Removes its layers. The next one down takes over. If there isn't one, the component goes, with its data |
| Edit directly, or import unmanaged | Creates or changes the unmanaged layer |
| Remove active customizations | Deletes the unmanaged layer and shows the managed one below. Can't be undone |

The staged upgrade matters when you deploy several solutions together. Between staging and applying,
new behavior runs beside old components. If the deployment stops there, the target isn't still on the
old release. Finish or resolve the pending upgrade; see [recovery](recovery-and-operations.md).

An import doesn't change another solution's layers. That's why updating a base solution may change
nothing you can see: the application solution above it still has its own version of that component.

Which operation runs is a separate question; see [install, update or upgrade](solutions.md#install-update-or-upgrade).

## Decide Who Owns Each Layer

- **The base team** owns shared tables, roles and connectors, and ships them as a managed solution.
- **The application team** installs that managed base in development, customizes on top in its own unmanaged
  solution, and ships that as managed. Base first, then application, in every target.
- **Nobody owns the unmanaged layer in test or production.** It should be empty.

If the base team wants to stop others changing a component, it can set
[managed properties](https://learn.microsoft.com/en-us/power-platform/alm/managed-properties-alm)
before shipping. Leave a component customizable if applications are meant to extend it.

Avoid two solutions both changing the same component. The winner then depends on installation order,
which can differ between an environment built last year and one built this morning. Give the
component one owner and let the other solution depend on it.

## Include Only What You Own

Adding a component to your solution gives it a layer, *even if you changed nothing*. Add the whole
`account` table to change one column and you also ship your copies of its views. Those can sit
above the finance team's customized ones and hide them.

When you add an existing table, the maker portal asks how much of it to include:

| Portal choice | What travels | Use it for |
| --- | --- | --- |
| **Include all objects** | The table, its settings and every column, view, form and relationship | A table you created that the target gets only from you |
| **Edit objects** | Only the components you select | Changes to a Microsoft table or one another solution owns. This is the usual choice |
| **Include table metadata** | The table's own settings, such as auditing, without its components | When you've deliberately changed those settings |
| None of these | A minimal reference to the table | When you only need the table present, with or without selected components |

You can combine selected objects with either of the last two.

Two mistakes cause most of the trouble:

- **Too much:** all objects for a table that already exists in the target. Imports slow down and other
  teams' work gets hidden. You can't narrow it later without removing the table from the
  solution and adding it again. Don't delete the table itself.
- **Too little:** selected objects from a table the target has never had. The import fails with a
  missing dependency.

You can review this in a pull request. In `solutions/<name>/Other/Solution.xml`, each root component has
a `behavior` number: `0` includes all subcomponents, `1` leaves them out unless selected, and `2` is the minimal
shell. A Microsoft table with `behavior="0"` deserves a question. Changing the number can
also make EXPORT raise the solution's Minor version, which means an upgrade on the next deployment.

Microsoft's [table segmentation guidance](https://learn.microsoft.com/en-us/power-platform/alm/segmented-solutions-alm)
covers the choices in the portal.

## When Someone Edits Test Or Production

A maker corrects a web resource directly in production on Tuesday. That creates an unmanaged layer.
On Friday you deploy a managed release that includes the same web resource. Who wins?

It depends on one import option, **overwrite unmanaged customizations**:

- **Without it**, Tuesday's edit stays on top and hides your release. This is the default for
  `pac solution import`, and Power Platform Pipelines doesn't overwrite either.
- **With it**, your release wins and Tuesday's edit is gone. ALM4Dataverse always sets this for managed
  imports, and there's no setting to turn it off.

So with ALM4Dataverse, the usual risk isn't a hidden release. It's an emergency fix that vanishes without
warning because nobody put it in source.

Overwriting has limits, and direct changes can survive a deployment when:

- the component merges, such as a form, site map, ribbon or app
- another managed solution sits above yours for that component
- your package doesn't include the component
- the installed version matches, so the import is skipped
- the solution is deployed unmanaged

[What DEPLOY does with unmanaged changes](../usage/deploying.md#unmanaged-changes-in-the-target) is the
reference for each case.

### Handle One You Find

1. **Look before you deploy or remove anything.** It may be the only thing keeping production working.
2. **Find out why it's there.** Ask who made it and what broke.
3. **Put it in source.** Make the change in development, EXPORT it, and review it like any other.
   If you don't want it, record that decision.
4. **Rehearse on a copy.** Deploy the build and open the component as a real user.
5. **Deploy, then check the layers again.** If an unmanaged layer remains, use **Remove active
   customizations** in the maker portal. Removing one can lose data that belongs to that
   customization, so do it only after step 4 works.

If the unmanaged layer is the only layer, there's nothing beneath it to reveal. The component was created
directly in that environment. Add it to your solution or delete it deliberately.

The [`unmanagedCleanup` setting](../setup/solutions-and-solution-checker.md#unmanaged-cleanup) won't
help here. It tidies components missing from an *unmanaged* import. It doesn't remove an unmanaged
layer above a managed solution.

## Block Direct Changes

Prevention costs less than reconciliation. Once test and production receive only managed solutions:

1. Remove customizer and administrator roles from people who don't need them there.
2. Turn on Dataverse's
   [**Block unmanaged customizations**](https://learn.microsoft.com/en-us/power-platform/alm/block-unmanaged-customizations).
   It rejects unmanaged imports, new components and edits to managed ones. People can still change
   environment variable values and turn cloud flows on and off.
3. Keep an emergency route that's quicker than asking for an exception. If a hotfix takes three
   days, people will find another way.

Check the platform's exceptions before you switch it on. While the block is on, Microsoft says these
don't work: publishing a Copilot Studio agent, turning classic workflows on or off, changing service-level agreements
and automatic record creation rules, adding work queue items, and installing some Dynamics 365
apps. Dataflows ignore the block and [still create unmanaged layers](../components/dataflows.md).

Some of those can affect a deployment too, because DEPLOY activates workflows. You can lift the
block before the import and restore it afterward with
[organization settings](../usage/adding-dataverse-components.md#organization-wide-settings). The
restore runs near the end, so **a deployment that fails partway can leave the block off**. Check it after any
failure. If normal operation needs one of the exceptions, the block may not suit that environment.

The setting doesn't remove layers that already exist, and an administrator can switch it off. Keep
checking for drift.

## What To Inspect

When users see something unexpected, open the component in the maker portal and choose
**Advanced** > **See solution layers**. The order tells you where to look next:

| What you see | What it means |
| --- | --- |
| **Unmanaged layer** at the top | A direct edit or unmanaged import. [Handle it](#handle-one-you-find) |
| Another managed solution above yours | Two solutions include the component. Decide which one owns it |
| Your solution at the top, but the wrong behavior | Look elsewhere: an old build, a different form for that role, browser cache or a setting |
| A layer ending in `_Upgrade` | An upgrade was staged but not applied |
| No layer from your solution | The component isn't in your package |

Before a release, check a few components that would hurt if they were wrong, in the real target. Test
won't show you production's direct edits.

[Environment Analysis](../usage/environment-analysis.md) (**PREVIEW**) reports active unmanaged layers and
version differences, and can run daily. Its results can be incomplete, so confirm important findings
in the environment.
