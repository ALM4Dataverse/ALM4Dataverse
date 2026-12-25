# Canvas Apps

A canvas app deploys inside a solution like any other component. What catches teams out is everything
around it: who the app is shared with, which connections it uses, and source files that look editable
but aren't.

| Question | Answer |
| --- | --- |
| What travels in the solution? | The app, its components, and the environment variables and connection references you add with it. |
| What doesn't? | Connections, consent, app sharing, and access to the data behind the app. |
| What do you prepare in each target? | Connection IDs, environment-variable values, security roles and the groups that will use the app. |
| What does DEPLOY do? | Imports the app and applies the target's values. It doesn't share the app or open it. |
| How do you know it works? | Someone with an ordinary user's role opens the app, reads the right data and saves a record. |

## Get The App Ready To Export

Build the app in a solution. The separate
[canvas app package](https://learn.microsoft.com/en-us/power-apps/maker/canvas-apps/export-import-app-package)
isn't designed for ALM and shouldn't be your release route.

Before you run EXPORT:

1. **Publish the app in Power Apps Studio.** Users see the published version, so that's the one to test
   and release. Saving isn't enough.
2. **Add what the app depends on.** Tables, flows, environment variables and connection references must
   be in this solution or in one deployed earlier. Put any custom connector
   [in its own solution](custom-connectors.md).
3. **Replace fixed locations.** Use
   [data source environment variables](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/environmentvariables-data-source-canvas-apps)
   for SharePoint sites, lists and similar sources. An existing app doesn't start using them by itself:
   remove the data source and add it again through the environment variable.
4. **Look for hard-coded links.** App IDs and environment URLs differ in each environment, so a link to
   this app from a flow, email or Teams message needs a value for each target.

## Source Files Are For Review

EXPORT unpacks each `.msapp` file into folders so that you can see changes in Git, and BUILD packs them
again. The `.pa.yaml` files under `Src` show screens, controls and formulas, and they're the files to
read in a pull request. The JSON files beside them can change between saves without a meaningful
difference in the app.

> [!WARNING]
> **Don't edit or merge the `.pa.yaml` files by hand.** Power Apps
> [doesn't use them when it loads an app](https://learn.microsoft.com/en-us/power-apps/maker/canvas-apps/power-apps-yaml),
> so a change can look right in the pull request and never reach a user. Make the change in Studio and
> export it again.

This also means that Git can't combine two makers' changes to the same app. Agree who is editing it. If
two branches do change it, keep one version and repeat the other change in Studio.

Microsoft supports outside edits only through Power Platform Git integration, which writes its own
layout. Don't point Git integration and EXPORT at the same folder.

Check the round trip once before you depend on it. Change a label and a validation rule in Studio,
publish, then run EXPORT, BUILD and DEPLOY to test. Confirm as an ordinary user that the label is new
and the rule still stops an invalid record.

## Connections Work Differently From Flows

[Canvas apps use connection references only for implicitly shared connections](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/create-connection-reference),
such as SQL Server authentication. For connectors that sign in with OAuth, including SharePoint and
Office 365, users connect as themselves. That changes what you prepare:

| Connection type | Prepare in the target |
| --- | --- |
| Implicitly shared | Create the connection and [set its ID](../setup/dataverse-runtime-values.md) for the connection reference. Every user of the app works through that one account, so give it the least access it needs. |
| Signs in as the user | Give each user access to the SharePoint site, mailbox or other source. Tell them to expect a consent prompt when they first open the app. |

**Custom connectors are the awkward case.** Canvas apps don't recognize connection references on
custom connectors. After import, Microsoft's workaround is to edit the app in the target, then remove
and add the connector again. In a managed environment that edit creates an unmanaged layer, which
[a later managed DEPLOY can overwrite](../usage/deploying.md#unmanaged-changes-in-the-target). Where
you can, have the app start a cloud flow that calls the connector, because
[flows](flows.md) do bind through the reference.

## After Deployment

1. **Share the app** with Microsoft Entra groups rather than named people. ALM4Dataverse doesn't do this
   for you.
2. **Give those people access to the data.** Sharing an app doesn't provide access to every source
   behind it. [Security assignments](../usage/security-assignments.md) can apply Dataverse roles in each
   target.
3. **Test as one of them.** An app maker or System Administrator will miss absent roles and consent
   prompts. Open the app, confirm it reads the target's data, then complete one real task.

[Playwright tests](../usage/adding-ui-tests.md) can repeat the main journey with a test account after each
deployment.

## When Something Goes Wrong

| Symptom | Check first |
| --- | --- |
| Users don't see the change | Was the app published in Studio before EXPORT? Did DEPLOY skip a solution version that was already installed? |
| The app shows development data | A data source that was added without an environment variable, or a wrong value for this target. |
| Makers can use it but users can't | App sharing, Dataverse roles and access to the external source, in that order. |
| A custom connector stops working after a release | Whether DEPLOY replaced the edit that reconnected it in the target. |
| A formula edited in Git had no effect | Make the edit in Studio. The YAML is only for review. |
