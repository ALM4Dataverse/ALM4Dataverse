# Responsibilities And Limits

ALM4Dataverse automates moving Dataverse solutions from source control into
environments. It doesn't run your environments, decide whether your tests are sufficient or who may
release it. This page lists what you remain responsible for, so you can plan for it
before production depends on the automation.

If you're still choosing a release route, read [Why ALM4Dataverse](why-alm4dataverse.md). To find the
controls you're missing, [assess one real change](principles.md#assess-one-real-change) and
[name an owner for each control](principles.md#give-each-control-one-owner).

## What ALM4Dataverse Does

- Exports solutions from a development environment into source control (EXPORT).
- Builds a numbered package from a commit and keeps it unchanged (BUILD).
- Deploys that exact package to each target in order, applying that target's
  connections, environment-variable values and process ownership (DEPLOY).
- Updates a development environment from source (IMPORT). It does not reset the environment.
- Runs your hooks at fixed points in those operations.
- Records what was deployed where, using Git tags.

## What You Are Responsible For

### Environments And Recovery

- **Creating and managing Dataverse environments.** Setup connects to environments that
  already exist; it doesn't create, copy or reset them.
- **Backups and recovery.** Deploying an older build is not a guaranteed rollback:
  solution downgrades, removed components and data migrations may not reverse. Plan
  forward fixes and environment restores with
  [Recovery And Operations](recovery-and-operations.md), then use the
  [retry and redeploy procedure](../usage/deploying.md#retry-redeploy-and-recovery).
- **The BUILD validation environment.** Choose a disposable non-production target per branch, or share one and serialize access. BUILD changes the target without resetting it. A branch without a validation mapping can still produce a package. See [BUILD validation](../usage/building-releases.md#build-validation).

### Quality

- **Testing your application.** A successful deployment means the built-in checks and
  any verification hooks completed, not that the application works. Preflight and
  post-deployment verification check declared state and configured smoke tests; they
  do not replace functional or user acceptance testing. Solution Checker checks package
  quality, not behavior. See [Quality And Validation](../usage/quality-and-validation.md)
  for what each check covers and where it runs.
- **Reviewing changes before they reach a deployment branch.** The generated workflows and pipelines
  don't require pull requests or status checks. Configure branch policies or rulesets
  yourself; see [branching strategies](../usage/branching-strategies.md).
- **Static analysis configuration.** You install the recommended analyzer packages and
  keep project ESLint and MSBuild configuration aligned with them, including rule
  severities and justified suppressions. ALM4Dataverse reports missing recommended
  configuration as advisory warnings and can promote chosen warnings to errors, but it
  does not run ESLint or replace the analyzers, Solution Checker or application tests.
  See [recommended static analysis](../setup/static-analysis.md) and
  [configuration warnings](../config/configuration-warnings.md).
- **Making hooks safe to repeat.** Retries and redeployments run hooks again. See
  [writing hooks](../usage/writing-hooks.md).

For browser journeys you supply, [Playwright](../usage/adding-ui-tests.md) can exercise an app on selected targets. A passing test before import tells you about the old version. Check the new version separately.

### Access And Approval

- **Who can approve a deployment.** On Azure DevOps, setup creates an approvers team per
  target containing only you; add the right people. On GitHub, required reviewers depend
  on your plan, and the manual gate-tag fallback enforces order, not approval. On GitLab,
  protected environment approval rules depend on your plan; manual promotion gives
  ordered manual jobs without an independent approval gate. See
  [GitHub plan limitations](../setup/github-manual-setup.md#github-licence-limitations)
  and [GitLab manual setup](../setup/gitlab-manual-setup.md).
- **Protecting the automation.** Anyone who can change workflows, pipelines, hooks or
  `alm-config.psd1` on a deployment branch can change what runs with deployment
  credentials. Treat those changes as privileged.
- **What AI agents can reach.** An external coding agent uses the credentials available in
  its session, including yours. ALM4Dataverse doesn't restrict it. See
  [Working With AI Agents](ai-agents.md).
- **Application identity permissions.** Standard setup gives each application user the
  System Administrator and System Customizer roles required by Copilot Managed Runtime
  (CMR) app deployment.
  Use separate identities for production and non-production, and reduce roles if your
  organization requires it.

### Credentials And Settings

- **Secret storage and rotation.** Client secrets expire; workload identity federation
  avoids that. Store secrets only in the CI platform, never in the repository. See
  [credential rotation](../usage/updating.md#rotate-credentials-and-review-access).
- **Target-specific values.** Connection reference IDs, environment-variable values and
  custom secrets for each target are yours to supply and keep current.

### Platform And Costs

- **CI capacity and plan features.** Hosted-agent parallelism, Actions minutes, GitLab
  runner minutes and storage, and environment features depend on your Azure DevOps,
  GitHub or GitLab plan.
- **Build retention.** Old builds you might need to redeploy must still exist. Review
  [retention](../usage/building-releases.md#github-release-cleanup) on GitHub, pipeline
  retention on Azure DevOps, and job artifact and release retention on GitLab.
- **Hosted runner changes.** A build snapshots its deployment scripts and dependency
  versions, not the hosted runner image or the target environment's state.

### Shared Code

- **Choosing and upgrading the shared version.** Workflows and pipelines reference a specific ref of
  the shared code. Upgrade deliberately; see [updating](../usage/updating.md) and the
  [upgrade notes](../usage/upgrade-notes.md).
- **Re-running setup.** Setup keeps some customizations and replaces others; see
  [re-running setup](../usage/updating.md#re-run-setup-carefully).
