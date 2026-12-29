# Recovery And Operations

There's no undo button for a Dataverse deployment. Solutions, data and calls to other systems each
move forward, and an older build doesn't reverse them. Decide how you'd recover before you deploy,
while you still have time to take a backup, keep a package or postpone a risky step.

This page covers what you can reverse, how to choose a recovery route, and how to notice that
something is wrong when every deployment is green.

## Know What Can Be Undone

| Change | Can you reverse it? |
| --- | --- |
| A faulty component | Yes, by deploying a corrected build. |
| A solution upgrade | Not reliably. The target may refuse an older version or keep later components. |
| A removed column or table | The definition can come back in a new build. Its data can't, except from a backup. |
| Configuration rows deleted by a release | Put them back in source and deploy, or copy them from a restored backup. |
| Values changed by a migration hook | Only if you kept the old values. This is why you [remove the old column in a later release](data-and-migration.md#change-schema-in-steps). |
| Requests sent to another system | Not from here. You need that system's owner. |

Look hardest at removed data, overwritten values and requests already sent. No choice of build fixes
those, so protect them before production.

## Choose A Recovery Route

Start with a forward fix unless something in this table points elsewhere.

| Situation | Route | What it costs |
| --- | --- | --- |
| The run failed for a temporary reason and nothing is still running on the server | Retry the same build | Hooks run again, so they must be [safe to repeat](data-and-migration.md#make-hooks-safe-to-run-twice) |
| The app is usable but something is wrong | Fix it in source and deploy a new build | Time to build, test and approve. Keeps users' newer data |
| A setting, permission or connection is wrong | Correct it where it's stored, then prove one transaction works | A redeploy may skip an already installed version, so don't assume it reapplies everything |
| You want an earlier package | Redeploy it only after testing that route on a copy of the target | May be blocked, and never reverses data |
| Data is damaged or the environment is unusable | Restore a backup | Loses everything since the recovery point |

The procedure for the first and fourth rows is in [retry, redeploy and
recovery](../usage/deploying.md#retry-redeploy-and-recovery). For urgent changes, agree in advance
how a hotfix gets [approved and released](approvals-and-releases.md) out of hours.

## When An Import Times Out

A timeout means the runner stopped waiting. Dataverse may still be importing, and a second import on
top of the first is how a slow deployment becomes a broken one.

1. **Contain it.** Stop other deployments to that target. Pause processing that depends on the
   change.
2. **Find out what's running.** Solution history shows whether the import is still active. If it is,
   wait.
3. **Work out where it stopped.** Check installed versions, pending upgrades and which hooks ran.
   The `deployed/<environment>` tag still names the last *successful* build, so it won't tell you.
4. **Finish or change course.** Retry the same build if that's safe. If you need to restore, have
   the data owner agree the recovery point first.
5. **Prove one business transaction** from end to end before you reopen.

See [troubleshooting](../usage/troubleshooting.md#solution-import-upgrade-or-process-activation) for
individual symptoms.

## When The Deployment Is Green But Work Has Stopped

A successful deployment means the automation finished. It doesn't mean the app is doing its job.

Suppose Contoso deploys a change to its supplier app on Friday evening. Every step passes. The flow
that sends approved suppliers to finance is switched on and has the right owner. On Monday morning
finance asks where the new suppliers are. The flow has failed seven times: the account behind the
production connection can sign in, but nobody gave it permission to create suppliers.

Two reactions make this worse. Redeploying installs the same build with the same fault. Resubmitting
all seven runs creates duplicates, because two suppliers were typed in by hand while people waited.
Do this instead:

1. **Inspect.** Read the run history, the connection's account and what the receiving system said.
2. **Repair the cause.** Here, the finance system's owner grants the permission. Leave the failed
   runs alone.
3. **Reconcile both sides, record by record.** Two of the seven are already in finance.
4. **Send only what's missing.** Five suppliers, not seven.
5. **Follow one new record to the end** before you say it's fixed.

If you can't tell whether the other system accepted a request, hold the replay and ask. Restoring
Friday's backup would have lost Monday's work and left the permission missing.

### Give The First Real Use A Time And A Name

Test and production connections usually use different accounts, so testing in test can't prove
production access. Two habits close the gap:

- Before go-live, check that the production account can do the actual operation, not only sign in.
  See [settings and connections](settings-and-connections.md).
- Name the person who'll follow the first real transaction, and when. "We'll watch the first one"
  fails if the first one arrives on Saturday. If none has happened by the agreed time, they make one
  happen or tell the service owner it's still unproven.

The [deployment assurance](../usage/deployment-assurance.md) checks (**PREVIEW**, off by default)
cover installed versions, supplied values, and process ownership and activation. They can't see
permissions inside another system unless you write a verification hook that tests them.

## Backups And Restores

Power Platform backs up Dataverse environments automatically and keeps the backups for seven days.
For production managed environments you can extend that to 28. Seven days is short if a fault only
shows up at month end, so check your setting now. Microsoft's [backup and restore
guidance](https://learn.microsoft.com/en-us/power-platform/admin/backup-restore-environments) has
the current limits.

A restore is slower and rougher than most plans assume:

- **You can't restore directly over production.** You change the environment to a sandbox, restore,
  then change it back. Staying a sandbox puts backups older than seven days at risk.
- **It can take more than a day** for a large database, and needs free storage capacity.
- **Everything since the recovery point goes.** Somebody has to list what users and integrations did
  in that time and decide what to re-enter. Other systems won't have gone back with you.
- **The environment comes back in administration mode with solution flows off.** Connection
  references need new connections, custom connectors need checking, and canvas app IDs change.
- **ALM4Dataverse's record won't match.** The `deployed/<environment>` tag names the last build
  deployed, not the one you restored. Check installed versions, then deploy the build you want
  through DEPLOY.

If you only need some deleted rows, restore the backup to a *different* environment and copy the
rows back. Production keeps everything entered since.

A manual backup is a labeled point in time, and Microsoft says to allow 10 to 15 minutes before you
restore from it. Take one before an upgrade that removes something. ALM4Dataverse can request one
before DEPLOY changes a target through [backup
checkpoints](../usage/deployment-assurance.md#backup-checkpoints) (**PREVIEW**, off by default). It
never restores one for you.

> [!TIP]
> Restore a backup into a disposable environment once, before you need to. Time it, reconnect everything
> and write down who held each credential. For wider loss, such as a region outage, start with Microsoft's
> [business continuity guidance](https://learn.microsoft.com/en-us/power-platform/admin/business-continuity-disaster-recovery).

## Keep What Recovery Needs

- **The packages.** A Git tag identifies a build but doesn't contain it, and retention rules delete
  old packages. Keep each production build, and any baseline you test against, for longer than your
  recovery window. See [GitHub Release
  cleanup](../usage/building-releases.md#github-release-cleanup), or set retention in Azure DevOps
  and GitLab projects.
- **The evidence.** Keep run logs,
  [receipts](../usage/deployment-assurance.md#receipts-and-recovery) and approvals for as long as an
  incident review might need them.
- **The instructions.** Write down how to deploy a kept build, and who may approve it at 2 a.m.
  Store this where people can reach it if the environment is down.

## Agree Who Owns What

After go-live, problems fall into the gaps between teams. Put a name beside each row:

| Owner | Looks after |
| --- | --- |
| Application team | The repository, solutions, hooks, target values and tests. Fixing the app |
| Platform team | The shared ALM4Dataverse version, runners, retention and environment capacity |
| Security team | Data policies, administrative roles, access reviews and audit access |
| Service owner | What "working" means, alert thresholds, and the decision to restore |

One person can hold several of these. The usual gap is the service owner, because nobody notices the
role is empty until there's a decision to make. [Responsibilities and limits](responsibilities.md)
lists what ALM4Dataverse leaves to you.

When someone leaves, move their flows, connections, approvals and alerts to a successor *before* you
disable the account. Run each flow as the new owner and check that a test alert reaches them.

## Watch For Breakage Without A Deployment

Apps also stop working when nothing was deployed:

- **A data policy changes.** [Data
  policies](https://learn.microsoft.com/en-us/power-platform/admin/wp-data-loss-prevention) control
  which connectors can be used together, and tightening one can stop a live flow. Compare new
  connectors with the *production* policy before release, and test policy changes like any other
  change.
- **A credential expires or a permission is withdrawn.** Record expiry dates with an owner. See
  [rotating credentials](../usage/updating.md#rotate-credentials-and-review-access).
- **Somebody edits production.** Schedule [Environment Analysis](../usage/environment-analysis.md)
  (**PREVIEW**) to look for differences from the last deployed build. It can miss things. Preventing
  [direct changes](solution-layers.md) works better than finding them.

To trace who changed what, use [Dataverse
auditing](https://learn.microsoft.com/en-us/power-platform/admin/manage-dataverse-auditing) for
records, which you have to turn on, and the [Purview activity
logs](https://learn.microsoft.com/en-us/power-platform/admin/activity-logging-auditing/activity-logs-power-platform-admin)
for environment and policy changes.

## Alert On The Business Outcome

Send a small number of alerts to people who'll act on them: a failed production deployment, a
bypassed approval, an unexpected permission change, confirmed drift, or a credential about to
expire. A dashboard nobody opens isn't monitoring.

Those alerts all need something to fail. The harder case is silence: a flow that never triggered, or
a disabled one, reports no errors. Measure the result instead. For the supplier app, compare
approved suppliers with the references finance sends back, and alert when one has waited more than
an hour. Agree the threshold with the service owner.

Alert separately if that check itself stops reporting. No approvals over a weekend is normal, but a
dead monitor looks exactly the same.

ALM4Dataverse reports on deployments. It doesn't watch whether work is flowing between them, so this
check is yours to build.

## Measure A Few Things

Pick two or three measures that would change what you do:

- **Time from merge to production**, and how much of it is waiting for approval.
- **Share of production deployments that needed a fix afterward.**
- **Time to restore service**, counted from when users were affected, not from when you noticed.
- **Drift found in production.** If it keeps coming back, find out why people need to edit it
  directly.

Look at the trend across releases. Don't use these to score individuals, or people will stop
reporting problems.
