# Identities And Access

Several accounts are involved in one release: yours, the one that deploys, the one that owns the
flows and the ones that sign in to other systems. When one account does several of these jobs, a
leaked credential or one person leaving can stop deployments and business processes together.

This page helps you decide which identity does what, how much access each one gets, and who gains or
loses access when you release.

## Know Which Identity Does Which Job

| Identity | What it does | What it needs | What breaks when it's wrong |
| --- | --- | --- | --- |
| **Setup identity** | Your own account, while you run setup | Rights in Entra ID, GitHub, Azure DevOps or GitLab, and Dataverse | Setup can't create or check something. Running pipelines aren't affected |
| **Application identity**, which appears in Dataverse as an **application user** | Signs in from the pipeline, imports solutions, applies settings and turns flows on | A Dataverse security role in each environment, permission to use the flows' connections, plus extra API roles for some features | The deployment fails |
| **Service account** (process owner) | Owns the flows and other processes after deployment | A license, a security role and access to the connections | Flows can't be turned on, or stop running later |
| **Connection owner** | The account a connection signs in as. Normally the service account | Permission in the receiving system | The deployment succeeds and the flow's action is refused |

Plug-ins that call Azure can have a fifth: a [managed identity](../usage/managed-identities.md) used
only while the plug-in runs. Give it access to the Azure resource and nothing else. Don't reuse the
application identity for this, because a plug-in would then hold deployment rights.

Keep the application identity and service account separate. Setup expects the process owner to be a
licensed user, which an application user isn't, and a user's password doesn't belong in a pipeline.

Use a dedicated service account, not a colleague's. A flow owned by a person depends on their license,
their password and their job. Name someone to look after the account itself. See
[Authentication options](../setup/authentication-options.md) to choose both identities.

## Use Separate Identities For Each Environment

Give every environment its own application identity and its own service account. If development and
production share one, anything that can use the development credential can also change production, and
a license or password change made for one affects the other.

Setup warns about sharing with
[ALM-035](../config/warnings/alm-035-environment-identity-shared.md) but doesn't block it. If you
can't separate everything yet, separate production first.

Don't rely on network rules for this. Power Platform API calls for all your environments go to the same
host, so a firewall can't tell development from production. What separates them is which identity has
an application user and role in each environment. Check it by using the development identity to connect
to production. It should be refused.

Keep the production identity out of developer tools and
[AI agent sessions](ai-agents.md). It should be usable only from the deployment job.

## Choose How Pipelines Sign In

| | Workload identity federation (WIF) | Client secret |
| --- | --- | --- |
| What's stored | Nothing secret. Entra ID trusts a short-lived token from the pipeline | A password for the application, in GitHub, Azure DevOps or GitLab |
| What can leak | No reusable credential | A credential that works from anywhere until it's revoked |
| What stops it working | A rename or other change that alters the trusted name, because it must match exactly | The secret expires |
| Use it | By default | When WIF isn't available |

Choose WIF unless something rules it out. On Azure DevOps it needs the ALM4Dataverse extension, which is
the default, and a [service connection](../config/azdo-environment-service-connection.md).
Repositories set to
[deploy without Dataverse](../setup/dataverse-requirement.md) on Azure DevOps use client secrets.

WIF removes the stored secret. It doesn't limit who can use the identity: any job allowed to use the
GitHub environment, Azure DevOps service connection or GitLab environment can sign in. GitLab ID
tokens use a branch-scoped subject, so add the federated credential for each branch that runs jobs in
that environment. Someone who can change workflows, pipelines, hooks or `alm-config.psd1` on a
deployment branch can change what runs with that access.
Protect the branch and restrict the environment as described in [Access and
approval](responsibilities.md#access-and-approval).

## Decide How Much Access Deployment Needs

Standard setup gives the application user the **System Administrator** and **System Customizer** roles.
Imports, plug-in registration, process ownership and security assignments touch many tables, and
these roles cover them.

Some features also call the Power Platform API, where Dataverse roles don't count. They need a separate
Power Platform role, and that role can cover more than one environment:

- [Power Platform settings](../setup/configuration-settings.md)
- [Dynamics 365 app installs](../setup/d365-apps.md#permissions)
- [Code Apps published with `pac`](../setup/solutions-and-solution-checker.md#code-app-publishing).
  The default publish method avoids this.

Leave a feature off if you don't need it, and you avoid the wider access too.

### Try A Narrower Role

ALM4Dataverse doesn't supply or test a reduced role. If your organization requires one:

1. Use a disposable environment and a separate application identity.
2. Give it only the proposed role, then run a clean install and an upgrade with the real solutions.
   Include plug-ins, configuration data, hooks and security assignments.
3. Record each failed operation and the missing privilege, then add only that privilege.
4. Repeat when you turn on another feature. A role that worked for last month's release can fail on
   the first new component type.

Rerunning setup checks for the two standard roles and plans to add them back, so review the planned
changes before you apply. If the role can't be reduced, put your effort into separate production
identities, protected branches and independent
[approval](approvals-and-releases.md) of production deployments.

### Watch The Service Account's Access

Setup also gives the service account **System Administrator** in its business unit. Any Dataverse
connection that signs in as this account has the same access, so a flow can change records that the
person who triggered it can't. Where that matters, use a separate connection account with a narrower
role for that connection reference. [Test the
flow](settings-and-connections.md#test-permission-before-go-live) with that account before go-live.

## Rotate And Revoke

**Client secrets.** Record who owns each one and when it expires, with a reminder well before that
date. An expired secret breaks a pipeline that nobody has changed. To rotate without an outage:

1. Add a new secret to the application.
2. Update the matching GitHub environment, Azure DevOps service connection or GitLab
   environment-scoped project variable.
3. Prove it works with a job that signs in to that environment. A
   [COMPARE](../usage/environment-analysis.md) run (**PREVIEW**) signs in without changing anything.
4. Remove the old secret.

**Federated credentials.** There's nothing to rotate. If a rename changes the issuer or
subject, add a credential with the new values, then remove the old one. Remove
the credentials of retired environments too.

**Service accounts and connections.** Changing a password or resetting sign-in can break the
connections the account owns. Reconnect them, then run a flow that uses each one.

If a credential leaks, revoke it before you fix the pipeline. Then check the Entra ID sign-in logs and the
environment's audit history for anything it did. A failed deployment costs less than leaving the
credential usable while you prepare a replacement.

## Prepare What Setup And DEPLOY Can't

Some access needs a person with authority, and deployment credentials shouldn't have it. Arrange
these before the first release to each environment:

| Task | Usually done by |
| --- | --- |
| Admin consent in Entra ID, and roles for the Power Platform API | Entra ID or Power Platform administrator |
| A license for the service account, and membership of the environment's security group | License or identity administrator |
| [Connections](settings-and-connections.md#prepare-the-target-connection), consent and sharing | The service account's owner |
| Permission for each connection's account in the receiving system | The owner of that system |
| Entra ID security groups, Dataverse teams and business units | Identity or environment administrator |
| Azure access for plug-ins and Key Vault | Azure administrator |
| Deployment approvers | The release owner, in GitHub, Azure DevOps or GitLab |

Setup can create the application, its application user, the service account's Dataverse user and
their roles when your own account is allowed to, for GitHub and Azure DevOps. GitLab setup uses an
existing Entra application and Dataverse application user; prepare those and their roles first. It
shows manual steps when it can't create something.

## Decide Who Gains Or Loses Access

A solution carries security role and column security profile definitions. It doesn't say who has
them, because users and teams differ in every environment. If nobody assigns a new role, the release
succeeds and users can't open the new feature.

Choose the simplest option that fits:

1. **Assign roles to a Microsoft Entra group team.** Prefer this for people. You assign the role to the team
   once, and joining or leaving the group changes access without a deployment.
2. **Use [security assignments](../usage/security-assignments.md)** when a release must give a named
   user or team a role, a column security profile or owner-team membership, and you want the change
   reviewed. The same names must exist in every target.
3. **Leave it to an administrator** when access is a local decision that doesn't change with
   releases.

### Add Or Replace

`Add` leaves existing roles alone. It's the safe default, but access builds up: deleting a rule later
doesn't remove the role it granted. Use `Remove` for that.

`Replace` makes your list the only direct roles that user or team has in one business unit. It also
removes a role that an administrator added there last week.

Neither changes roles that a user gets through a team. Suppose a supplier manager at Contoso has
Supplier Reader directly and belongs to a team with Supplier Approver. Replacing their direct roles with
Supplier Reader changes nothing about approvals. They keep that access until they leave the team.

> [!CAUTION]
> Every user in a business unit belongs to its default team. A role or profile assigned to that team
> reaches all of them, including people who join later.

### Check Effective Access

Test with an account that has the same roles and teams as a real user. System Administrator can do
everything, so testing as an administrator proves nothing about access. Check both directions: the
supplier manager can edit payment terms, and can't open another region's bank details. Repeat the
second check whenever a release changes a role definition, because a wider role reaches everyone who
already has it as soon as the solution is imported.
