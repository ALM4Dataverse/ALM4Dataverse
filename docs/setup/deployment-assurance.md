# Configure deployment assurance

This preview capability is part of the COMPARE/drift experience. The optional
**Configure deployment assurance** step in guided setup controls preflight checks,
post-deployment verification and opt-in backup checkpoints. All three are off by
default and must be enabled explicitly. The step is available in both GitHub Actions
and Azure DevOps setup flows, and requires a supported version profile with the
deployment assurance capability; older pinned versions show the step as unavailable.
Nothing is written until you preview and apply the repository change.

## Options

The editor shows a short form and uses the committed configuration as its
starting point:

![Guided setup map with the deployment assurance step](./screenshots/deployment-assurance-step.png)

![Deployment assurance editor showing preflight, verification and backup options](./screenshots/deployment-assurance-editor.png)

- **Preflight checks** sets `deploymentAssurance.preflight` (default `$false`).
  When enabled, DEPLOY checks credentials, service accounts, runtime values, solution state
  and CMR readiness before changing the target. COMPARE shows the same read-only
  findings for the proposed build in its report without creating a deployment attempt or
  changing the environment; when off, COMPARE omits the preflight section.
- **Post-deployment verification** sets `deploymentAssurance.verification`
  (default `$false`). When enabled, DEPLOY checks installed solution versions, applied runtime
  values, process activation and ownership, configuration data where feasible,
  and runs verification hooks. A failure reports that changes were applied but
  verification failed. Managed-identity deployment assertions also always run as
  a separate mandatory gate; when verification is enabled their failure is reported
  as verification failed.
- **Backup environments** sets `deploymentAssurance.backup.environments`.
  Leave it empty to keep backups off. Enter a comma-separated list of configured
  deployment environment names to opt those environments into a backup
  checkpoint before DEPLOY changes them. IMPORT and BUILD validation never take
  a backup checkpoint.

## Result and recovery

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

## Verification hooks

Add a verification script to `hooks.postDeployVerification` in the assets and
hooks step. Hooks run after built-in checks and the mandatory managed-identity
assertion and receive the restricted context `HookType`, `BaseDirectory`,
`Operation`, `TargetEnvironment`, `BuildIdentity`, `DeploymentId`, `ReceiptPath`,
`ArtifactsPath` and `UseUnmanagedSolutions`; `Config` and resolved runtime values
are not passed. Hook console output and exception text are not stored in receipts;
only pass/fail status and a generic failure message are recorded. See
[Deployment assurance](../config/alm-config.md#deployment-assurance) and
[Writing hooks](../usage/writing-hooks.md).

## Validation and apply

Setup validates the Boolean settings, rejects duplicate or empty backup
environment names, and rejects names that are not a configured deployment
environment. The same rules apply in apply and in `alm4d config validate`. Use
`alm4d assurance show` and `alm4d assurance set` for the equivalent CLI
configuration commands.
