# Approval commands

Review and act on pending deployment approvals for the selected target.

Approving and rejecting are planned actions and follow the normal confirmation rules. Use `--pending` with `approval list` to filter the queue. For GitLab, approve or reject pending deployments in the GitLab environment UI; `approval approve` and `approval reject` report that direct submission is not implemented.

`approve` and `reject` work only for Azure DevOps, where they act as the signed-in user. On GitHub they
return `unsupported_provider_feature`; approve or reject the deployment on the workflow run's page instead.
GitLab also returns `unsupported_provider_feature`; approve or reject the deployment in the GitLab
environment interface. On GitLab, review pending environment deployments and approvals in the project's
**Deployments** and protected-environment screens. Don't run an
AI agent in a session that belongs to a deployment approver. See
[what an agent can reach](../concepts/ai-agents.md#decide-what-the-agent-can-reach).

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d approval approve` | Action | Required | Not required | Yes | Plan approval of a pending deployment. |
| `alm4d approval list` | Read | Required | Required | No | List pending deployment approvals. |
| `alm4d approval reject` | Action | Required | Not required | Yes | Plan rejection of a pending deployment. |
| `alm4d approval show` | Read | Required | Required | No | Show a pending deployment approval. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d approval approve` | `<approval-id>` (required): pending deployment approval to approve. | none |
| `alm4d approval list` | none | `--pending` (switch): show only pending approvals (the default for this command). |
| `alm4d approval reject` | `<approval-id>` (required): pending deployment approval to reject. | `--reason <text>`: optional comment recorded with the rejection. |
| `alm4d approval show` | `<approval-id>` (required): pending deployment approval to show. | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
