# Environments

Your release process can't be safer than the environments it runs through. If people build in test,
test stops telling you anything about production. If two teams share a validation target, a failed
build may be somebody else's fault.

Start with three Dataverse environments: development, test and production. Add another only when you
can name the problem it solves.

ALM4Dataverse deploys to environments you already have. It never creates, copies, resets, licenses or
deletes one. A GitHub environment or GitLab environment, or an Azure DevOps service connection and
variable group, holds the settings and controls for a target. Creating one of those doesn't give you
a Dataverse environment. GitLab environments use environment-scoped project variables and optional
protected-environment approval rules.

## Give Each Environment One Job

The names don't matter much. What matters is that everyone knows what must never happen in each one.

| Environment | What it's for | What must never happen there |
| --- | --- | --- |
| Development | Makers change unmanaged solutions, then [EXPORT](../usage/exporting-changes.md) to one branch | It's used as a release target, or as the only copy of the work |
| Build validation | [BUILD](../usage/building-releases.md#dataverse-validation-environment) proves the package imports | People rely on its data, or test in it |
| Test and user acceptance | Testers check a numbered build with realistic data | Someone fixes a problem directly instead of in development |
| Production | The live service | Direct customization, or a build that skipped test |

Use sandbox environments for everything between development and production. A small team can run
integration checks and user acceptance in one test environment, provided the data stays stable and
neither group blocks the other.

Add a pre-production environment when test can't answer a real question, such as whether the
upgrade works against production's data volumes or integrations. Keep it on the same release as
production. If it gets ahead, it stops being a rehearsal.

Keep the default environment out of the release path. Everyone in the tenant can make things in it,
and you can't take manual backups of it. Microsoft explains how to
[secure the default environment](https://learn.microsoft.com/en-us/power-platform/guidance/adoption/secure-default-environment)
and [route makers to their own](https://learn.microsoft.com/en-us/power-platform/admin/default-environment-routing).

## Shared Or Isolated Development

Give each active branch its own development environment when you can. EXPORT takes every change to the
configured solutions, whoever made it. In a shared environment, your export includes the half-finished
form your colleague started this morning. A separate unmanaged solution doesn't isolate anyone
either, because all unmanaged work edits the same components.

| Choose | When | What it costs |
| --- | --- | --- |
| One shared environment | A few makers who talk daily and release together | You have to agree when to export, and unfinished work can hold up a release |
| One per branch | Features overlap, or one may ship without the other | More environments to provision, license, connect and retire |

Starting shared is fine. Move when makers overwrite each other, or when finished work keeps waiting
for unfinished work.

A shared environment still belongs to one branch at a time. Exporting it to two branches puts the
same mixture in both. Queuing the runs doesn't help: it stops them colliding, but doesn't separate
the changes.

To start an isolated environment from source, provision it, set its connections and values, then run
[IMPORT](../usage/importing-changes.md). IMPORT updates an environment but doesn't empty it, so
one reused from an old branch can still contain leftovers. Decide who retires each environment and
when, or old ones will quietly use up your storage. [Branching strategies](../usage/branching-strategies.md)
covers how branches map to environments.

## Keep A Separate Build Validation Environment

A package can build cleanly and still fail to import because a dependency is missing. BUILD
validation finds that before the build reaches testers. It's optional, and worth setting up as soon as
more than one person contributes.

Choose a sandbox that nobody would miss:

- **BUILD changes it and never resets it.** Imports, hooks and data steps all run there for real.
- **It can't be development.** A managed solution can't be imported over its own unmanaged original.
- **Give each branch its own if builds overlap.** Two branches deploying different versions to one target
  can break each other's results. If you must share, make sure the runs queue.
- **Keep connections pointed at test systems.** A validation run that emails suppliers is still an email.

A new environment proves only a first install. To test the upgrade production will get, set a
[baseline release](../usage/building-releases.md#optional-baseline-release) so BUILD installs the
production version first.

## When Two Applications Share A Target

Sharing is normal in production, where applications often use the same tables. It needs an owner.
Contoso's supplier and finance teams release from separate repositories into one test environment. The
supplier team resets it to clear a failed upgrade and wipes finance's only month-end rehearsal.

Agree these before the first shared release:

- Who may reset, copy over or restore it, and who has to be asked first.
- Which application owns each shared table and environment-wide setting. If both repositories set
  the same organization setting, the last deployment wins.
- How deployments take turns. Generated controls queue runs within one repository, GitHub or Azure
  DevOps project. GitLab uses runners and protected environments; they can't see somebody importing
  by hand or a pipeline elsewhere.
- Who retests the other application. Its package may be unchanged, but its behavior might not be. See
  [solution layers](solution-layers.md).

Prefer separate development environments even when the applications meet in test.

## Know What Reset, Copy And Restore Do

These are Power Platform admin tasks. ALM4Dataverse doesn't notice when they happen, so its
`deployed/<environment>` tag keeps naming a build that may no longer be there.

| Operation | What catches people out |
| --- | --- |
| [Reset](https://learn.microsoft.com/en-us/power-platform/admin/reset-environment) | Permanently removes the apps, flows, connections, data and backups. Sandbox and developer environments only |
| [Copy](https://learn.microsoft.com/en-us/power-platform/admin/copy-environment) | Overwrites the target. A full copy brings production data with it, and components outside solutions may be missing |
| [Restore](https://learn.microsoft.com/en-us/power-platform/admin/backup-restore-environments) | Takes the data back with the solutions. See [recovery and operations](recovery-and-operations.md#backups-and-restores) |

A copy needs the same tenant and region, and both environments must be managed or both unmanaged.
It can't overwrite production. Afterward the target is in administration mode with flows off,
connection references need new connections, and custom connectors have new identifiers.

Before anyone turns background operations back on, find everything that still points at live systems:
email, integrations, plug-ins and web addresses. Mask or remove personal data your testers
shouldn't see.

After any of the three, check the environment's URL, its [application user](identities-and-access.md) and
its [connections and values](settings-and-connections.md) against your pipeline. Then deploy the build
you want.

## Decide Whether To Use Managed Environments

ALM4Dataverse doesn't need [Managed Environments](https://learn.microsoft.com/en-us/power-platform/admin/managed-environment-overview).
Choose them for the governance features: sharing limits, usage insights, environment groups and
production backups kept for up to 28 days. Don't confuse them with managed *solutions*, which are a
packaging format.

Count users before you switch one on. Everyone who runs an app or flow there needs a
[qualifying license](https://learn.microsoft.com/en-us/power-platform/admin/managed-environment-licensing),
even for a standard app. From February 2027, Microsoft will block people without one from opening
apps. A Developer Plan doesn't cover running apps in a Managed Environment.

### Check Your Developer Environments Now

Microsoft is removing **unmanaged developer environments**. You haven't been able to create one since
November 15, 2026. Existing ones are being marked **Suspended**, a warning that doesn't stop them working, and deletion
starts on January 15, 2027. An administrator then has 28 days to recover one. Dates vary by region.

If EXPORT uses one, export and push its work now. Then convert it to a managed environment, with the
licenses that needs, or move to a sandbox and run IMPORT. Dataverse for Teams environments are being
retired too, with deletion from October 30, 2027. Check Microsoft's
[current dates](https://learn.microsoft.com/en-us/power-platform/important-changes-coming).

## Get Region And Type Right At Creation

- **Region.** Microsoft updates regions in sequence, and a solution may not import into an environment
  on an older version than the one it came from. Put development in the same region as production, or
  one that's [updated later](https://learn.microsoft.com/en-us/power-platform/alm/environment-strategy-alm).
  With several production regions, development must be no newer than any of them.
- **Dynamics 365 apps.** You choose whether to enable them when you
  [create the environment](https://learn.microsoft.com/en-us/power-platform/admin/create-environment),
  and can't change it later. A test environment without them can't rehearse a Dynamics 365 release.
- **Security group.** Restrict access from the start, especially where real data will be copied in.
