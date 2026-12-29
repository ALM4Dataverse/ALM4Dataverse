# Settings And Connections

One build goes to every environment, but each environment needs its own addresses, connections and
secrets. If those values travel inside the build, a development URL or account reaches production.
If they're missing or wrong in the target, the solution imports and the app still doesn't work.

This page helps you decide where each value belongs, prepare the connections a release depends on,
and check that the values took effect.

## Decide Where Each Value Lives

| Value | Travels in the build | Set for each target | Who creates it |
| --- | --- | --- | --- |
| Environment variable definition and default | Yes | No | Makers, in the solution |
| Environment variable value | No | [Environment values](../setup/dataverse-runtime-values.md) | Your team |
| Connection reference | Yes | The ID of the connection to use | Makers, in the solution |
| Connection | No | It exists in one environment only | Whoever signs in to it |
| Process owner for flows | No | The [service account](../setup/authentication-options.md#service-account) | Your team |
| Organization and Power Platform settings | Yes, in `alm-config.psd1`. Per-target values use placeholders | [Configuration settings](../setup/configuration-settings.md) | Your team |
| Role and team assignments | Yes, as rules. The users and teams must exist in the target | [Security assignments](../usage/security-assignments.md) | Your team, then DEPLOY |

Then decide where your team keeps the per-target values:

- **GitHub, Azure DevOps or GitLab variables and secrets are the recommended default.** Each target
  has its own, and they can hold secrets. A reviewer won't see a change to them in a pull request.
  On GitLab they are environment-scoped project variables.
- **A repository JSON file** suits non-sensitive values that you want reviewed like code. Everything
  in it stays in Git history. Keep it on a branch that doesn't build, so changing a value doesn't
  affect build versions.
- **Azure Key Vault** suits secrets that your organization already rotates and audits there. Every
  deployment then depends on being able to reach the vault.

You can choose differently for variables and secrets, and for each environment. See
[Environment value sources](../usage/environment-value-sources.md). Don't keep the same value in two
places. Precedence rules pick one without telling you that they disagree.

### Keep Real Values Out Of The Solution

A default is for a value that's safe in any environment, such as a batch size. Don't use one for a
production address, or for a development address that would be harmful in production. If the default
is a real endpoint, a target with a missing value uses it and nothing looks wrong.

Leave the current value out of the exported solution too. Setup and BUILD warn with
[ALM-043](../config/warnings/alm-043-environment-variable-current-value-included.md) when one is
included. Mark a variable **Required** and give it no default when an environment can't work without
its own value.

## Understand Connections And Connection References

A **connection** is a signed-in account for one connector, in one environment. It holds the
credential and the consent. A **connection reference** is a solution component that points to a
connection. Flows use the reference, so you can change the account without editing every action.

The reference moves with the solution. The connection never does. DEPLOY points each reference to the
connection ID you supply for that target. It doesn't create the connection, sign in to it, share it
or renew it.

Before you export, check that every flow action uses a connection reference. A flow that was built
outside a solution can still use a connection directly. See [Flows](../components/flows.md).

## Prepare The Target Connection

Do this in each environment before the first deployment that needs it.

1. **Put the connector in place.** Deploy a [custom connector](../components/custom-connectors.md)
   before the solution whose references use it. Check that the environment's data policies allow every
   connector the app uses.
2. **Create the connection as the service account.** Sign in as the account that will own the flows
   and complete the consent. Microsoft allows OAuth connections to be shared
   [only with a service principal](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/create-connection-reference#share-connections-with-another-user-so-flows-can-be-enabled),
   so you can't create one as yourself and share it with the service account later.
3. **Share it with the deployment application user**, with **Can use** permission. Whoever turns on a
   flow must be allowed to use all its connections, and DEPLOY does that as the application user. See
   [Prepare connections and ownership](../components/flows.md#prepare-connections-and-ownership).
4. **Supply the connection ID.** Copy it from the connection in the target environment. The ID of the
   connection reference record is a different value and won't work. See
   [Connection IDs and record IDs](../setup/dataverse-runtime-values.md#connection-ids-and-record-ids).
5. **Prove the account can do the job.** See the next section.
6. **Record who renews it.** Write down the account, its owner, what expires and when. Consent and
   passwords expire without any change to your source.

### Test Permission Before Go-Live

A connection that signs in successfully can still lack permission to do its work. Suppose Contoso's
supplier app sends approved suppliers to a finance system. The production connection shows as
connected, DEPLOY succeeds and the flow turns on. The first approval then fails because the finance
account can read suppliers but can't create them.

Test the same kind of operation the flow performs, with the same account, in the receiving system. If
the flow creates records, reading one proves nothing. Ask the owner of the receiving system to agree
a test record in advance and to confirm it arrived. If you can't write a test record to production,
have them confirm the account's permission and watch the first real transaction together.

## Recognize Common Connection Problems

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Import stops because a connection reference is required but not provided | A new reference has no connection ID for this target | Create the connection, then add its ID to the target's environment values |
| Import or activation reports an invalid or missing connection | The ID came from another environment, or it's the ID of the reference record | Copy the connection ID from the target environment |
| The flow can't be turned on, with `ConnectionAuthorizationFailed` | The identity that turns it on can't use one of its connections | Create the connections as the service account and share them with the deployment application user |
| The flow runs against the wrong site or system | Two references for the same connector have their IDs swapped, or an environment variable has the wrong value | Match each reference by its logical name, not its display name, and check the variables |
| A reference to a custom connector can't be resolved | The connector wasn't in the target before the solution that uses it | Put the connector in its own solution and deploy it first |
| The flow worked for months, then every run fails | A person owned the connection and left, or consent or a password expired | Reconnect as the service account and record the next renewal date |
| Runs start and one action is refused | The account signs in but lacks permission in the receiving system | Grant that permission there. Redeploying won't help |

## Check Values Before Import

Before a release that adds or changes a setting, confirm that:

- every new connection reference has a connection ID for this target
- every new environment variable has a value for this target
- each secret is delivered to the deployment as well as stored. GitHub, Azure DevOps and GitLab do
  not pass secrets on automatically. Setup
  [adds the mapping](../setup/dataverse-runtime-values.md#where-values-are-stored) for values it manages
- the values belong to this environment and weren't copied from the last one
- custom connectors and data policies are ready.

ALM4Dataverse helps in three places:

- **Guided setup** lists the values that the selected solutions need and warns when a required one is
  missing. It can't tell whether a value is the right one.
- **DEPLOY** always rejects malformed values before it changes anything. Turn on
  [preflight](../usage/deployment-assurance.md#preflight) (**PREVIEW**) to also check values against
  their definitions and stop when a **Required** variable has neither a value nor a default.
- **[Environment Analysis](../usage/environment-analysis.md)** (**PREVIEW**) compares the values
  you're about to deploy with those in the target, without showing them in the report.

None of these signs in to a connection or tests what its account can do. That stays with you.

> [!IMPORTANT]
> Leaving a value out doesn't clear it. When the target already has a value for a variable or
> reference, DEPLOY keeps it and the import succeeds. An old address can stay in use this way for
> many releases. To replace a value, supply the new one.

## Follow A Setting To The Running Flow

A value in Dataverse isn't proof that the app uses it. For a setting that matters, follow it all the
way. Suppose the supplier app has a variable named `contoso_FinanceEndpoint`:

1. **Check that DEPLOY applied it.** Turn on
   [verification](../usage/deployment-assurance.md#verification) (**PREVIEW**), which compares
   applied variables and connection references with the ones you supplied. Without it, look at the
   variable in the target environment.
2. **Check that the flow picked it up.** When a value is changed directly in an environment, a flow
   keeps using the old one until it's
   [saved, or turned off and on again](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/environmentvariables-power-automate#limitations).
   Expect the same when you change a value and redeploy a solution version that's already installed.
   DEPLOY skips the import and writes changed variable values straight to the target. Turn the affected
   flows off and on, and check any changed connection reference in the target yourself.
3. **Run one real transaction.** Approve a test supplier and find the matching record in the finance
   system. A successful flow run in the wrong finance system also looks green.

Microsoft says an updated value can take
[up to an hour](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/environmentvariables#if-a-value-is-changed-when-does-the-new-value-get-used-in-canvas-apps-and-cloud-flows)
to reach apps and flows. Allow for that before you decide a deployment failed.

## Protect Secrets

First choose where the running app reads the secret:

- **A Dataverse environment variable of type Secret** holds a reference to an Azure Key Vault secret,
  not the secret itself. Use this for flows, custom connectors and Copilot Studio agents. Dataverse
  and the users who work with the variable
  [need access to the vault](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/environmentvariables-azure-key-vault-secrets).
- **A [managed identity](../usage/managed-identities.md)** lets a plug-in reach Azure with no stored
  secret.
- **A connection** keeps its own credential. Prefer it to passing a password through a flow.

> [!WARNING]
> Don't put a password or key in an ordinary text environment variable. Anyone who can read the
> variable in Dataverse can read the value, and the standard Basic User role includes access to
> environment variables. Storing it as a GitHub, Azure DevOps or GitLab secret protects it only until
> DEPLOY writes it to Dataverse. Setup treats only variables of type Secret as sensitive. GitLab masks
> secrets only when the value meets GitLab masking rules; otherwise it stores them as protected
> variables that maintainers can read.

Reading a deployment secret from Key Vault through
[environment value sources](../usage/environment-value-sources.md#azure-key-vault-secrets) is a
separate choice. It controls where the pipeline gets a value, not how Dataverse stores it.

### Keep Values Out Of Evidence

Release records should show which setting was applied to which environment, whether it matched and who
approved it. They shouldn't contain the value. ALM4Dataverse leaves secret values and connection IDs
out of [deployment receipts](../usage/deployment-assurance.md#receipts-and-recovery).

Your own hooks, tests and tickets don't have that protection. Don't print environment variables from
a hook to debug it, and check screenshots and flow run histories before attaching them. In a flow
that reads a secret, turn on **Secure Inputs** and **Secure Outputs** so the value stays out of the
run history. If a secret does leak, replace it first and clean up the record afterwards.
