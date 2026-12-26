# Deployment Assurance

> [!NOTE]
> **PREVIEW:** Deployment assurance is still being evaluated. See
> [Preview And Experimental Features](preview-features.md) for limits.

Deployment assurance adds three checks around a deployment: read-only preflight before
anything changes, verification afterwards, and an optional backup checkpoint. All three are
off by default. DEPLOY writes a receipt whether or not you use them.

These checks read the target's state. They don't test whether your application works; see
[Testing](../concepts/testing.md) for what else to run around a deployment.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | You want DEPLOY to check the environment before and after a release, or to take a backup first. |
| Where is it in setup? | **Configure deployment assurance** |
| Which setting is it? | `deploymentAssurance` |
| Which command? | [`assurance`](../cli/assurance.md) |
| What should you know first? | **Preview**, and off by default. It checks the environment, not whether your app works. |

## Turn It On

Open the optional **Configure deployment assurance** step in guided setup, or use the CLI:

```powershell
./alm4d.ps1 assurance set --preflight on --verification on
```

![Deployment assurance editor showing preflight, verification and backup options](../setup/screenshots/deployment-assurance-editor.png)

Both store the choices in `alm-config.psd1`. These are the defaults:

```powershell
deploymentAssurance = @{
    preflight    = $false
    verification = $false
    backup       = @{
        environments = @()
    }
}
```

| Setting | What it does |
| --- | --- |
| `preflight` | DEPLOY runs read-only checks and stops before any change when one is blocked. |
| `verification` | DEPLOY checks the result afterwards. A failure says that changes were applied but verification failed. |
| `backup.environments` | Lists the exact deployment environment names to back up before DEPLOY changes them. |

Setup and `alm4d config validate` reject duplicate or empty names and names that aren't a
configured deployment environment. Older pinned versions show the step as unavailable.

## Preflight

With preflight on, DEPLOY checks credentials, service accounts, runtime inputs, target
solution state, settings prerequisites and CMR readiness. A blocked check stops the run before
changes are applied and produces a `failed_preflight` receipt.

Basic deployment input validation is independent of `deploymentAssurance.preflight`:
before connecting or staging any solution, deployment checks the required
authentication inputs, every configured service-account UPN and the
connection-reference and environment-variable override maps. A missing or malformed
value stops the run with no changes applied.

To inspect the same checks without creating a deployment attempt, enable preflight
and run **COMPARE** for the branch and environment. Its read-only report includes a
**Deployment preflight** section showing each check, finding, remediation and
status (`Passed`, `Warning`, `Blocked` or `Unassessable`). When preflight is
disabled, COMPARE omits that section. COMPARE does not create a backup, receipt,
tag or deployment record, and a passing result does not replace the preflight
that DEPLOY runs again immediately before mutation.

When preflight is enabled, DEPLOY also reads environment variable definitions from the
selected solution packages and the target. It validates each supplied
`DataverseEnvVar_*` value against the definition's input control and validation
settings, using the definition's custom error message or a readable generated message.
It blocks when a definition marked Required has no default value and no non-empty
override, and it reports malformed validation metadata or unreadable solution packages as
unassessable. Actual values are never written to findings, receipts or logs.

## Verification

With verification on, DEPLOY checks installed solution versions, applied
environment-variable and connection-reference values, required environment variables that
were not supplied, process activation and ownership, and configuration data where feasible.
It then runs any `postDeployVerification` hooks. Values are checked against their definitions,
because Dataverse doesn't reject an empty required value. A failure stops success tags from
moving.

Managed-identity assertions always run after post-deployment hooks, whatever this setting
says. Their failures are reported as verification failures when verification is on, and as
deployment failures otherwise.

### Verification hooks

Register scripts in `hooks.postDeployVerification`. They run last and receive a
[restricted context](writing-hooks.md#hook-context) without configuration or
resolved values. Receipts record only whether a hook passed and a generic failure message.
Start from the [deployment smoke test](../config/example-hooks/deployment-smoke-test.md).

## Backup checkpoints

Backup needs the Power Platform environment backup permission. It runs only for DEPLOY, not
for IMPORT, BUILD validation or COMPARE. A failed or denied backup stops the deployment before
it changes the target.

A backup checkpoint is not an automatic rollback. Restoring an environment is a
separate operation with its own permissions and consequences, and deployment
tags alone cannot restore data. Review the target's backup retention, cost and
restore prerequisites before opting an environment in.

## Receipts and recovery

Each deployment writes a JSON receipt and readable summary under
`deployment-receipts/` in the artifact root. They record the outcome, whether
changes were applied, preflight and verification findings, backup reference/resource
URL and stage outcomes without secret values, connection IDs or principal identifiers.
DEPLOY publishes the summary and receipt artifact even when the deployment or
verification fails.

For example, suppose production still points to build 171 after a failed attempt to deploy build
184. Open 184's receipt and check whether changes were applied. After a preflight rejection, nothing
changed: fix the cause and deploy again. After a verification failure, inspect the imported solution
and any effects on other systems before you retry. If the runner stopped before writing a receipt,
check the target directly. See
[Recovery And Operations](../concepts/recovery-and-operations.md#choose-a-recovery-route) to choose what to do next.
