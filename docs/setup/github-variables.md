# Configure A GitHub Environment

Use this checklist when adding or changing a development, validation, or deployment
environment. The [GitHub secrets and variables reference](../config/github-secrets.md)
contains the complete names, formats, aliases, precedence, and OIDC subjects.
For initial installation, start with [GitHub setup](automated-setup.md).
To enter or edit selected solutions' and CMR apps' environment values in guided setup, see
[Dataverse and CMR environment values](dataverse-runtime-values.md).

## 1. Choose The Environment Name

| Purpose | Name used by the supplied workflows |
| --- | --- |
| EXPORT and IMPORT | `Dev-<branch>`, using the full GitHub branch name |
| BUILD deployment validation | The job's configured validation environment, for example `Build` |
| DEPLOY | The target name configured on that stage, for example `TEST-main` or `PROD` |

> [!IMPORTANT]
> The workflow job's `environment` and the action's `environment-name` must agree when
> using environment-scoped credentials. A GitHub environment is a set of CI settings;
> `DATAVERSE_URL` determines which actual Dataverse environment is changed.

## 2. Prepare The Dataverse Identities

Create or select an Entra app registration and add it as an application user in the
target Dataverse environment, with the required solution-operation permissions.
Separately, identify the user account that will own and activate processes.
Ensure that user exists, is enabled, and has the necessary licenses, roles, and
access to the connections used by the flows.

## 3. Choose Authentication And Storage

Prefer WIF/OIDC, with a federated credential matching the job's actual subject.
Alternatively, create an expiring client secret and record a rotation owner/date.
Both methods can use environment values or explicitly mapped repository values.

Check [plan restrictions](github-manual-setup.md#github-licence-limitations) first.
Repository values do not remove the shipped jobs' dependency on GitHub environments.

### Environment Values

In **Settings > Environments > your environment**, add these values as variables or
secrets:

| Name | Type | What it is and where to find it |
| --- | --- | --- |
| `AZURE_CLIENT_ID` | Variable | Application (client) ID of the Entra app registration for this target. Find it on the app registration's **Overview** page in Microsoft Entra ID. |
| `AZURE_TENANT_ID` | Variable | Directory (tenant) ID of the Entra tenant. Find it on the app registration's **Overview** page. |
| `DATAVERSE_URL` | Variable | URL of the target Dataverse environment, such as `https://contoso-test.crm.dynamics.com`. Find it in the Power Platform admin center on the environment's details page. |
| `DATAVERSESERVICEACCOUNTUPN` | Variable | User Principal Name of the licensed service-account user who owns and activates processes in this target. |
| `DATAVERSESERVICEACCOUNTBUSINESSUNIT` | Variable (optional) | Name of the Dataverse business unit for the service account when it should not be in the root business unit. Leave it unset for root; guided setup removes it when the business unit is empty because GitHub rejects empty variable values. |
| `DataverseConnRef_<schema-name>` | Variable | Connection ID of the connection in the target environment for each connection reference. [Copy it from the connection's address in Power Apps](dataverse-runtime-values.md#connection-ids-and-record-ids). Do not use the Dataverse connection-reference record ID. |
| `DataverseEnvVar_<schema-name>` | Variable | Non-sensitive value for each Dataverse environment-variable definition. |
| `AZURE_CLIENT_SECRET` | Secret (client-secret authentication only) | Secret value for the app registration. Do not add it when using WIF. |
| Sensitive Dataverse environment values | Secret | Each sensitive environment-variable value, saved as an individual secret and mapped to its runtime name in `secrets-json`. |

**Variables vs secrets:** variables hold non-sensitive settings that actions can read
from the environment. Secrets hold sensitive values, and GitHub Actions does not pass
them to workflows automatically: every secret an action needs must be named explicitly in
the workflow's `secrets-json` mapping, which maps the stored secret to the runtime name.
See the [mapping example](../config/github-secrets.md#per-solution-environment-variable-values).
Existing secret values cannot be displayed or read back by setup or GitHub. When setup
regenerates workflows, it preserves existing `secrets-json` mappings.

### Repository Values (Optional Environment Prefix)

In **Settings > Secrets and variables > Actions**, non-sensitive settings can be named
with or without the environment-derived prefix, for example `TEST_MAIN_` for `TEST-main`.
When both are defined, the environment-prefixed value takes precedence.
Use the [repository variable reference](../config/github-secrets.md#approach-3-repository-variables-and-secrets)
for exact names and supported aliases. Store secrets either in the selected GitHub
environment or as prefixed repository secrets explicitly mapped to unprefixed runtime names.

> [!NOTE]
> Secrets are not automatically discovered or migrated. GitHub cannot return stored
> secret values for setup to transfer to another location; map them explicitly.

## 4. Configure Protection And Concurrency

Where supported, configure required reviewers and deployment branch/tag restrictions.
Otherwise, use [manual gate-tag promotion](github-manual-setup.md#manual-gate-tag-promotion)
and restrict who can edit or run the workflows. A manual trigger is not independent
approval, and a [gate tag](../config/git-tags.md#deployment-pointers-and-gates) records
promotion order rather than permission or approval.

Generated EXPORT, IMPORT and DEPLOY workflows, plus BUILD validation jobs, set
concurrency groups for jobs that can mutate the same Dataverse environment: DEPLOY uses
one group per deployment environment, BUILD validation uses its selected validation
environment group, and EXPORT and IMPORT share the branch's `Dev-<branch>` group with
`cancel-in-progress: false`. Keep the generated fields rather than editing workflows
directly; change guided setup or regenerate them after updating the shared version.
Keep BUILD validation on a non-production environment without production approval rules.

> [!CAUTION]
> Review `cancel-in-progress` carefully: stopping a runner does not necessarily stop
> a Dataverse import. A replacement job could otherwise overlap with that operation.
> The generated workflows keep `cancel-in-progress: false` for that reason.

## 5. Verify Before Promotion

1. Check that the Dataverse URL and application identity are for the intended target.
2. Authorize the app user, process owner, and connection access in Dataverse.
3. Confirm variable prefixes, explicit secret mappings, and the WIF subject or secret expiry.
4. Run an appropriate non-production IMPORT, BUILD validation, or DEPLOY.
5. Verify the logs identify the expected organization and that flows activate correctly.
6. Confirm approvals and predecessor gates behave as intended before enabling production promotion.

Keep secrets out of logs, screenshots, commits, and artifacts. For the full runtime
mapping, see [GitHub secrets and variables](../config/github-secrets.md).
