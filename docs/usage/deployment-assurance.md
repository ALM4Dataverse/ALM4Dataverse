# Deployment assurance

Deployment assurance is an opt-in **PREVIEW** capability that brackets a deployment with
read-only preflight checks and post-deployment verification, publishes receipts and
summaries even on failure, and can take a backup checkpoint before DEPLOY changes a
target. All three parts are off by default. This page is the behaviour contract; for
the editor, see [Configure deployment assurance](../setup/deployment-assurance.md), and
for the configuration keys, see
[Deployment assurance](../config/alm-config.md#deployment-assurance). See
[Preview And Experimental Features](preview-features.md) for current preview limits.

> **Concepts first:** checks that only observe belong before mutation, and verification
> is independent observation after it — not the deployment log repeating itself. See
> [testing and validation](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/testing-validation/) in the Enterprise ALM guide.

## Deployment Assurance And Preflight

Deployment assurance is an opt-in preview capability aligned with COMPARE/drift
analysis. Set `deploymentAssurance.preflight = $true` to enable read-only
preflight checks before any target change. When enabled, DEPLOY checks
credentials, service accounts, runtime inputs, target solution state, settings
prerequisites and CMR readiness. Blocked checks fail before changes are applied
and produce a `failed_preflight` receipt; preflight is off by default.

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

Post-deployment verification is also off by default; set
`deploymentAssurance.verification = $true` to enable it. After deployment,
built-in verification checks installed solution versions, applied
environment-variable and connection-reference values, required environment-variable
definitions that were not supplied as overrides, process activation and
ownership, and configuration data where feasible, then runs any
`postDeployVerification` hooks. It validates effective values against definition
input control and validation settings so an empty required value, which Dataverse does
not reject, fails verification instead of passing silently. Verification failures report that changes
were applied but verification failed and prevent success tags from moving.
Managed-identity deployment assertions remain a separate mandatory gate after
post-deployment hooks regardless of the verification setting; their failures are
reported as verification failures when verification is enabled and as deployment
failures otherwise. Hook console output and exception text are not copied into receipts; the receipt
records hook status and a generic failure message only.
Deployment receipts and summaries are published from the artifact even when
deployment or verification fails. Opt-in backup checkpoints are configured
through `deploymentAssurance.backup.environments` and run only for DEPLOY; see the
[configuration reference](../config/alm-config.md#deployment-assurance) and the
[setup guide](../setup/deployment-assurance.md).

## Receipts and recovery

Each deployment writes a JSON receipt and readable summary under
`deployment-receipts/` in the artifact root. They record the outcome, whether
changes were applied, preflight and verification findings, backup reference/resource
URL and stage outcomes without secret values, connection IDs or principal identifiers.
DEPLOY publishes the summary and receipt artifact even when the deployment or
verification fails.

A backup checkpoint is not an automatic rollback. Restoring an environment is a
separate operation with its own permissions and consequences, and deployment
tags alone cannot restore data. Review the target's backup retention, cost and
restore prerequisites before opting an environment in.

For example, suppose production still points to build 183 after a failed attempt to deploy 184. Open 184's receipt and check whether changes were applied. A preflight rejection and a verification failure need different responses. For a verification failure, inspect the imported solution and external effects before any retry. If the runner stopped before writing evidence, check the target directly. See [recovery decisions](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/recovery/).

## Verification hooks

Register verification scripts in `hooks.postDeployVerification`: Hooks run after built-in checks and the mandatory managed-identity
assertion and receive the restricted context `HookType`, `BaseDirectory`,
`Operation`, `TargetEnvironment`, `BuildIdentity`, `DeploymentId`, `ReceiptPath`,
`ArtifactsPath` and `UseUnmanagedSolutions`; `Config` and resolved runtime values
are not passed. Hook console output and exception text are not stored in receipts;
only pass/fail status and a generic failure message are recorded. See
[Deployment assurance](../config/alm-config.md#deployment-assurance) and
[Writing hooks](../usage/writing-hooks.md).

## Configure in guided setup

The editor screens and validation rules are in
[Configure deployment assurance](../setup/deployment-assurance.md); the same settings are
available from [`alm4d assurance`](../cli/assurance.md) commands. A worked
`postDeployVerification` example is in
[deployment smoke test](../config/example-hooks/deployment-smoke-test.md).
