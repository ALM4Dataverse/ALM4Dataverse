# Release Principles

Most Power Platform release failures come from a decision nobody made: who may change production,
which package was tested, or what happens when an upgrade stops halfway. These principles give you a
default for each, the shortcut that breaks it and the first thing to fix. Use them to choose your
controls, then [assess one real change](#assess-one-real-change) to see which ones you actually
have.

## The Principles

### Change Production Only Through A Release

Reviewed source should describe what's in production. If somebody edits production directly, source
is wrong, and the next release can remove the fix or be hidden by it.

- **Look for:** makers with standing write access, or unmanaged layers nobody can explain.
- **Fix first:** remove the standing access, and make the [urgent-fix
  route](approvals-and-releases.md) quicker than the shortcut. If it's slower, people will go around
  it.

DEPLOY can overwrite direct edits. It can't tell you which ones were worth keeping.

### Build Once And Promote That Build

Deploy the exact package that passed testing. If you export or pack again for production, users get
a package nobody has tested, even when the version number matches.

- **Look for:** `CRM_v2_managed_FINAL.zip` in a chat message, or an export or pack step for each
  environment.
- **Fix first:** put the source in Git and [promote a numbered build](builds-and-supply-chain.md).

BUILD and DEPLOY work this way by default. You decide how long to keep each package, and how to stop
people deploying a different one by hand.

### Deploy Managed Solutions Downstream

Use unmanaged solutions in development and managed solutions everywhere else. Unmanaged imports into
test or production hide each other's changes, and components you delete from source stay behind.

- **Look for:** unmanaged solutions outside development.
- **Fix first:** plan the [move to managed](solutions.md) and block new unmanaged changes.

DEPLOY uses managed packages unless you set `deployUnmanaged` on a solution. If a component needs
that exception, record who owns it and when you'll review it.

### Keep Target Values And Secrets Out Of Source

A package that contains a production URL or connection ID only works in one place. A secret in Git
is worse: deleting the line leaves it in the history.

- **Look for:** connection IDs, environment URLs, `.env` files or passwords anywhere in the
  repository history.
- **Fix first:** rotate the secret, then [supply values for each
  target](settings-and-connections.md) at deployment.

### Keep Release Boundaries Small And Deliberate

Put components in one solution when the same people change and release them together. One giant
solution makes a label change redeploy everything. Dozens of unplanned ones create circular
dependencies and fail on a clean install.

- **Look for:** releases blocked by somebody else's unfinished work, or an install order nobody can
  explain.
- **Fix first:** [choose boundaries](solutions.md) by owner and release schedule before you split
  anything.

### Give Each Identity Only The Access It Needs

One service principal for every environment means one leaked credential reaches production. A
personal account adds a second problem: releases stop when that person leaves.

- **Look for:** the same application ID in every environment, long-lived secrets or a named person's
  sign-in in a pipeline.
- **Fix first:** use [one identity per environment](identities-and-access.md), with workload
  identity federation where you can.

Guided setup warns when environments share an identity or use a client secret. It doesn't stop you.

### Approve A Specific Build Before It Deploys

An approval should name the build, the target, the evidence and the known risks. If it runs after
the import, approves itself or shows only a green tick, nobody has accepted the risk.

- **Look for:** approvals given in seconds, or an approver who can't say what changed.
- **Fix first:** put the [approval](approvals-and-releases.md) before deployment and keep it for
  decisions a person can judge. Automate the rest.

GitHub, Azure DevOps or GitLab enforces the approval. ALM4Dataverse's manual gate tags on GitHub and
manual promotion on GitLab enforce order only.

### Release Everything The App Needs

A solution doesn't carry its reference rows, connections, role assignments or external services. The
import can succeed while the app is unusable.

- **Look for:** manual steps after each deployment, or fixes that start with "somebody forgot to".
- **Fix first:** list [everything outside the solution](data-and-migration.md), with an owner and an
  order for each item.

### Prove The App Works, Not The Import

A successful deployment says the automated steps finished. Suppose Contoso's supplier flow is on,
has the right owner and can sign in to finance, but the production account isn't allowed to create
suppliers. Test used a different account, so every check passes and finance receives nothing.

- **Look for:** users who find problems before the team does.
- **Fix first:** define the business outcome and [test it](testing.md). Check what production's own
  accounts can do before go-live, give the first real use a named person and a time, and [alert when
  the outcome doesn't arrive](recovery-and-operations.md).

### Plan Recovery Before You Need It

An older package isn't a backup. It might not install over the newer one, and it can't restore data
that an upgrade deleted.

- **Look for:** "we'll redeploy the last version" as the whole recovery plan.
- **Fix first:** decide what you'd [fix forward and what needs a
  restore](recovery-and-operations.md), who can authorize it and how much data you can lose. Then
  time a rehearsal.

## Give Each Control One Owner

Many people can do the work, but one named person should answer for each control. In a small team,
one person can own several rows. An empty row is where the control will lapse.

| Control | Usual owner | Evidence that it's working |
| --- | --- | --- |
| Publisher and solution boundaries | Solution architect or technical lead | One documented purpose and owner per solution |
| Branch protection and review | Development lead | Rules on every branch that deploys, including changes to hooks and pipeline files |
| Shared version, hooks and pins | Platform or release engineer | A tested version, and a reviewed change each time it moves |
| Environments and access | Power Platform administrator | Current access list and capacity |
| Identities, secrets and target values | Platform administrator with security | Separate identities, and values checked in each target |
| Tests and production approval | Quality lead and release manager, one named for each | Results tied to the exact build, and the approver's name |
| Backup, restore and incidents | Service owner | A timed restore, not only a retention setting |
| AI tools and their access | Platform lead with security | Approved tools and [limited credentials](ai-agents.md) |

An AI tool can't own a control. Name the person responsible for its access and its changes.

[Responsibilities And Limits](responsibilities.md) shows which work the automation does and which
stays with you.

## Assess One Real Change

Interviews tell you how the process is meant to work. Instead, pick an application that matters and
one recent change that reached production, then follow it from request to release. Accept records,
not recollection. If the evidence is missing, that's the finding.

| Ask | If you can't show it, start with |
| --- | --- |
| Which commit produced the build in production? | [Builds](builds-and-supply-chain.md) |
| Was that the package that passed testing? | [Builds](builds-and-supply-chain.md) |
| Could you rebuild a development environment from source today? | [Source control](source-control.md) |
| Who can change or deploy to production, including by hand? | [Identities and access](identities-and-access.md) |
| Who approved it, and what did they know? | [Approvals and releases](approvals-and-releases.md) |
| What proved that the business process worked afterwards? | [Testing](testing.md) |
| Does production still match that build? | [Environment Analysis](../usage/environment-analysis.md) (**PREVIEW**) and a manual check |
| When did somebody last complete a restore? | [Recovery and operations](recovery-and-operations.md) |

Judge each control separately. A team that can reproduce every build but has never restored a backup
has good builds and unproven recovery. An average score would hide the part that can hurt it.

## Fix The Weakest Control First

Start with the gap that could do the most damage this month. If several look equally bad, this order
avoids building on something that isn't there yet:

1. **Separate and record.** Split development from production, limit production access and put
   source in Git. You're done when a reviewed change reaches test from source.
2. **Build once.** Create a numbered package and move target values out of it. You're done when test
   and production receive the same build.
3. **Decide and check.** Add production approval and a test of the business outcome. You're done
   when a deliberately bad change is stopped.
4. **Recover.** Rehearse a failed release. You're done when somebody other than the author has
   brought the service back.

After each release, use what went wrong to choose the next improvement. Remove a gate that has never
changed a decision.
