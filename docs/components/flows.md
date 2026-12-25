# Cloud And Desktop Flows

A solution carries the definition of a flow. It doesn't carry the connections, the account it runs
under or, for a desktop flow, the machine. DEPLOY binds connections, sets the owner and turns flows on,
but the first useful proof is a real run that reaches the right destination.

| Question | Cloud flow | Desktop flow |
| --- | --- | --- |
| What travels in the solution? | The last published version, connection references and environment variables | The flow and its desktop flow binaries |
| What doesn't? | Connections, consent, sharing, run history and callback URLs | Machines, machine groups, Windows accounts and target applications |
| What do you prepare in each target? | Connections, their sharing and a licensed process owner | All of that, plus a registered machine with the right applications and enough unattended capacity |
| What does DEPLOY do? | Binds, assigns and turns on | Imports it, then does the same for the cloud flow that calls it |
| How do you know it works? | One test event produces one result at the destination | One unattended run completes under the production identity |

## Build Flows In A Solution

Create cloud flows inside the solution from the start. Some flows created elsewhere
[can't be added later](https://learn.microsoft.com/en-us/power-automate/overview-solution-flows). Create
the cloud flow that starts a desktop flow there too.

Before you run EXPORT:

- **Publish the flow.** A solution export contains the last published version.
  [Drafts are left out](https://learn.microsoft.com/en-us/power-automate/drafts-versioning), so an
  unpublished fix never reaches test.
- **Use connection references for every action.** An older flow may still point directly at a
  connection. The flow checker offers to remove those connections so you can pick references instead.
- **Keep each reference in the flow's solution.** Power Automate can reuse one from another solution,
  which creates a dependency you didn't plan.
- **Move URLs, mailboxes and list names into environment variables.** Use Key Vault-backed secret
  variables for credentials.

## Prepare Connections And Ownership

Create and authorize a separate connection in each target, then
[enter its connection ID](../setup/dataverse-runtime-values.md) for the reference. Supplying an ID doesn't
create a connection or give anyone permission to use it.

Two identities matter:

- The **application identity** runs DEPLOY and turns the flow on. Microsoft requires whoever
  [turns a flow on](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/create-connection-reference#share-connections-with-another-user-so-flows-can-be-enabled)
  to own, or have permission to use, every connection in it.
- The **service account** owns the flow afterward. Use a licensed account that belongs to the team,
  never a maker who might leave.

The usual arrangement is for the service account to create the connections and share them with the
application user, with **Can use** permission. OAuth connections can be shared explicitly only with a
service principal, so sharing them with an ordinary user account isn't an alternative.
[Identities and access](../concepts/identities-and-access.md) explains why the two accounts are separate.

## What DEPLOY Turns On

After importing solutions, DEPLOY looks for processes in each one that are off or have the wrong owner.
It assigns them to the [configured service account](../setup/solutions-and-solution-checker.md#process-owners)
and turns them on. If one can't be turned on, the deployment fails.

> [!WARNING]
> **DEPLOY turns on flows that somebody turned off.** If support disables a flow in production to stop
> duplicate messages, the next deployment to that environment starts it again. This applies to IMPORT and
> BUILD validation as well as DEPLOY.

If a flow must stay off in an environment, add an environment variable that its trigger condition or
first action checks. Turning it off in an `afterActivation` hook also works, but
[deployment verification](../usage/deployment-assurance.md#verification) will report the inactive flow
as a failure if you've enabled it.

Allow for these effects too:

- **Flows start before configuration data arrives.** They're turned on before DEPLOY loads `data`
  entries and runs `postDeploy` hooks. A flow that needs a settings record must cope when it isn't there,
  or that data must [run earlier](../setup/deployment-ordering.md).
- **Test and validation environments run real actions.** Point their connections and variables at test
  mailboxes, lists and services before the first import.
- **A changed value may not reach a running flow.** If the solution version is already installed,
  DEPLOY skips the import but still writes changed environment-variable values. A flow that's already on
  can keep the old one until you
  [save it or turn it off and on again](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/environmentvariables-power-automate).
  Check changed connection references in the target yourself. See
  [when a changed value reaches the target](../setup/dataverse-runtime-values.md#when-a-changed-value-reaches-the-target).
- **Trigger URLs are different in each environment.** Update the systems that call an HTTP-triggered
  flow, and treat the URL as a secret.

## Desktop Flows Need A Machine

The runtime is part of the release even though ALM4Dataverse doesn't deploy it. Have these ready before
DEPLOY, because the calling cloud flow can start as soon as it's turned on:

- **A machine or machine group for each environment.** Separate groups stop development runs taking
  production capacity. Adding a machine to a group
  [breaks connections that point at the machine](https://learn.microsoft.com/en-us/power-automate/desktop-flows/manage-machine-groups),
  so decide on the group first and connect to that.
- **A desktop flow connection.** It joins the machine to a Windows account. The application user needs
  access to both. A service principal can own the connection, but Microsoft supports
  [creating it only through an API call](https://learn.microsoft.com/en-us/power-automate/desktop-flows/alm/alm-connection).
- **A session that can start.** Windows 10 and 11 can't start an
  [unattended run](https://learn.microsoft.com/en-us/power-automate/desktop-flows/run-unattended-desktop-flows)
  while anyone has an active session, even a locked one.
- **The same screen and applications as test.** Unattended runs can use a different resolution from the
  one used for recording. Record application versions, resolution, locale and time zone, because a browser
  update can break a selector without any solution change.
- **Every binary in the solution.** Use **Advanced** > **Add required objects** on the desktop flow
  before EXPORT, and check that the target
  [uses the same schema version](https://learn.microsoft.com/en-us/power-automate/desktop-flows/alm-schema).

Pass URLs, file paths and account names into the desktop flow as inputs. Don't leave a development
server name in a recorded step. A read-only `preDeploy` [hook](../usage/writing-hooks.md) can stop the
release if the machine group is offline.

Use maintenance mode while changing machines. It queues new runs, but it doesn't stop one that's already
running.

## Check A Real Run

For a cloud flow, create a clearly marked test record. Find its run, confirm the expected account and
check that exactly one result arrived. A flow that's on has proved only that it could be turned on.

For a desktop flow, send one test case to the production machine group under the unattended account.
Check the queue, the Windows session and the record it created. Do this before restarting the schedule.

## When Something Goes Wrong

| Symptom | Check first |
| --- | --- |
| DEPLOY can't turn on a flow | Whether every connection is valid and shared with the application user. `ConnectionAuthorizationFailed` means that one isn't. |
| The flow is on but never runs | Trigger conditions, then a fresh test record. An old record may not trigger it. |
| It runs against the wrong system | The connection ID and environment-variable value, and whether the flow has been restarted since the value changed. |
| Two messages arrive | A second active copy of the flow, a repeated trigger, or a retry after a timeout. |
| A desktop flow stays queued | Machine status, unattended capacity, maintenance mode and signed-in sessions. |
| A desktop flow can't find a button | Screen resolution and application version on that machine. |

> [!CAUTION]
> Before you replay a failed run, find out what it finished. An invoice may have been posted even though
> the response timed out. Redeploying a solution can't take back an email or a posted transaction. See
> [recovery and operations](../concepts/recovery-and-operations.md).
