# Configure deployment assurance

> [!NOTE]
> **PREVIEW:** Deployment assurance is still being evaluated. See
> [Preview And Experimental Features](../usage/preview-features.md) and the
> [deployment assurance contract](../usage/deployment-assurance.md) for limits.

This preview capability is part of the COMPARE/drift experience. The optional
**Configure deployment assurance** step in guided setup controls preflight checks,
post-deployment verification and opt-in backup checkpoints. All three are off by
default and must be enabled explicitly. The step is available in both GitHub Actions
and Azure DevOps setup flows, and requires a supported version profile with the
deployment assurance capability; older pinned versions show the step as unavailable.
Nothing is written until you preview and apply the repository change. Behaviour,
receipts and verification hooks are in [Deployment assurance](../usage/deployment-assurance.md).

## Options

The editor shows a short form and uses the committed configuration as its
starting point:

![Guided setup map with the deployment assurance step](./screenshots/deployment-assurance-step.png)

![Deployment assurance editor showing preflight, verification and backup options](./screenshots/deployment-assurance-editor.png)

- **Preflight checks** sets `deploymentAssurance.preflight` (default `$false`).
- **Post-deployment verification** sets `deploymentAssurance.verification` (default `$false`).
- **Backup environments** sets `deploymentAssurance.backup.environments`. Leave it empty to keep backups off.

## Validation and apply

Setup validates the Boolean settings, rejects duplicate or empty backup
environment names, and rejects names that are not a configured deployment
environment. The same rules apply in apply and in `alm4d config validate`. Use
`alm4d assurance show` and `alm4d assurance set` for the equivalent CLI
configuration commands.
