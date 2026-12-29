# Troubleshooting

Start with the **first failing step**, not only the final job result. Each BUILD, EXPORT,
IMPORT, DEPLOY and COMPARE job writes a Markdown summary with its result, target, build
identity, artifacts or tags, and next action; warnings and errors appear as annotations
where the platform supports them. Record the operation, platform, branch/SHA, build
identity, target environment, and relevant error text. Do not post access tokens, client
secrets, connection strings, or exported personal data in an issue.

For what each check covers and where it should have caught a problem, see
[Quality And Validation](quality-and-validation.md). For configuration warning IDs,
fixes, and suppression rules, see
[Configuration Warnings](../config/configuration-warnings.md).

## Is it safe to try again?

| Observation | Next decision |
| --- | --- |
| No GitHub deployment appeared | Check the [promotion mode](deploying.md#choose-a-build-and-target). Manual gate-tag mode waits for an operator even at the first stage. |
| No GitLab deployment ran | Check that the pipeline ref is a configured branch owning the environment, `ALM_ENVIRONMENT` matches the job's environment, and `ALM_OPERATION=deploy` for automatic dispatch. In manual promotion start the `deploy-<environment>` job; in environment promotion supply `ALM_ENVIRONMENT` in a web pipeline. Check that the runner tags or image match an available runner. |
| A release timed out | Hold further writes. Check the run summary and Dataverse solution history. A canceled job doesn't cancel a server-side import. |
| A deployment failed verification | Read the [receipt](deployment-assurance.md#receipts-and-recovery) if available. The target may already have changed. Check hook effects and downstream records. |
| COMPARE failed | Check whether the report identifies confirmed drift or whether the run itself failed. Environment Analysis is **PREVIEW**: results may be incomplete or incorrect. Don't infer that DEPLOY ran. |
| The run succeeded but a user reports missing work | Compare the target version, owner and activation with the intended build. Check the destination for a delivery receipt before replaying anything. |

A failed deployment of build 184 and a pointer to build 171 can coexist with a successful import of 184.
If a flow or hook sends data to another system, check what that system already received before you send
anything again. To choose between a retry, a corrected build and a restore, see
[choose a recovery route](../concepts/recovery-and-operations.md#choose-a-recovery-route). For a run that
succeeded while work stopped, see
[green but broken](../concepts/recovery-and-operations.md#when-the-deployment-is-green-but-work-has-stopped).

## Setup Or Resource Authorization

| Symptom | Check |
| --- | --- |
| Setup fails after creating some resources | Inspect what already exists before rerunning. Setup does not undo changes that have already succeeded. Preserve custom workflow or pipeline files and existing checks. |
| Cannot associate security role because the role's Business Unit is not the same as the user's Business Unit | Set the environment's service account business unit to the Dataverse business unit that owns the service-account user, or leave it empty for the root business unit. Rerun setup so it moves the user into that business unit and assigns its System Administrator role. |
| Azure DevOps resource not found/authorized | Check the shared repository alias/name, service connection, `Environment-<name>` group, deployment environment, and their pipeline permissions. |
| Azure DevOps DEPLOY cannot resolve BUILD | Set the `build` resource `source` to the full BUILD pipeline name including its folder. Confirm branch filters and artifact read access. |
| A hosted job will not start or expires early | Check purchased/granted runner capacity and the platform's job limit. An import timeout cannot extend the hosted job limit. |
| GitHub environment unavailable or approval absent | Check repository visibility and plan support. Manual promotion does not remove the supplied jobs' dependence on GitHub environments. |
| GitLab job waits or is refused | Check protected-environment approval rules and whether the branch is protected for protected variables. If a hidden job is missing, check `rules` branch names and `rules:when` for the pipeline source. |

References: [Azure DevOps permissions](../setup/azdo-manual-setup.md#9-pipeline-permissions),
[GitHub prerequisites](../setup/automated-setup.md), [GitLab CI manual setup](../setup/gitlab-manual-setup.md),
and [import timeouts](../setup/build-export-tuning.md#import-timeout).

## Authentication And Target Settings

1. Confirm the Dataverse URL and tenant/client IDs refer to the intended environment and app.
2. Confirm the app has an enabled Dataverse application user with the required security roles.
3. For a secret, verify expiry and that the **secret value**, not its identifier, is configured.
4. For workload identity federation (WIF) with OpenID Connect (OIDC), compare the actual issuer, audience, and subject with the Entra credential. Environment names, casing, escaping, and branch/ref context matter.
5. Check value delivery separately from value storage: a configured secret is not automatically exposed to a script.

> [!NOTE]
> **Advanced: value delivery.** On GitHub, align the job's `environment` with the action's
> `environment-name` and select secrets in `secrets-json`. Nonempty selected secrets
> override existing runtime values; supported direct variables precede prefixed fallbacks.
> Do not print entire variable/secret JSON documents for diagnosis.
>
> On Azure DevOps, secrets reach scripts only when their names are listed in the
> template's `secretVariables` parameter for that pipeline or stage. The runner normalizes
> nonsecret names; deployment resolves its supported settings case-insensitively through
> uppercase names.
>
> On GitLab, environment-scoped project variables reach only jobs that attach that
> GitLab environment. Masked or protected secret variables must meet the project's
> protection rules; jobs load repository variables files through the GitLab repository
> files API when needed.

References: [GitHub mapping and OIDC](../config/github-secrets.md),
[Azure DevOps authentication](../config/azdo-environment-service-connection.md),
[target variables](../config/azdo-environment-variable-group.md), and
[GitLab variables and secrets](../config/gitlab-variables.md).

## EXPORT Or IMPORT Uses The Wrong Development Target

GitHub and GitLab use `Dev-<full-branch-name>`; Azure DevOps uses
`Dev-<Build.SourceBranchName>`, the last path component. For `feature/customer-import`,
these are `Dev-feature/customer-import` and `Dev-customer-import` respectively. Check
all matching credentials/groups and avoid Azure DevOps branches with duplicate leaf names.

EXPORT writes directly to the selected branch. A protected branch or concurrent push
can reject its commit after the Dataverse solution version has already changed. Inspect
both source and environment state; do not force-push over someone else's changes.

IMPORT uses source from the selected branch; it does not retrieve a numbered release or
merge unsaved maker work. See [branching](branching-strategies.md), [EXPORT](exporting-changes.md),
and [IMPORT](importing-changes.md).

## GitHub BUILD Or DEPLOY Did Not Trigger

- A push using `GITHUB_TOKEN` does not normally trigger another push workflow. EXPORT sends a repository-dispatch event explicitly after it pushes changes.
- Dispatch-driven workflows must be present on the default branch. Check the dispatch event token, payload branch/SHA, branch conditions, and action `trigger-branch` together.
- In manual gate-tag mode, start each deployment stage manually with the **same exact build** and a named target. This is not an automatic chain.
- For a later deployment stage in `manual-gate-tag` mode, complete the predecessor stage for the same build first. If a manually triggered job is skipped because an earlier dependency did not run, regenerate the workflow from `alm-config.psd1` with setup so it uses the current condition instead of hand-editing job conditions.
- A missing predecessor gate means that build has not completed the required prior target. Do not create a tag to bypass that check.

Check job permissions against the [action reference](../config/pipelines.md). Regenerate
stale or customized workflows by re-running setup from `alm-config.psd1` instead of
patching them by hand.

## GitLab BUILD Or DEPLOY Did Not Trigger

- Check that the pipeline runs on a configured branch and that rules match
  `CI_COMMIT_REF_NAME`. In a web pipeline, `ALM_OPERATION` is empty unless you set it;
  start the generated `build` / `export` / `import` manual job or supply the operation.
- A push triggers `build` or `build-validation` on configured branches when
  `ALM_OPERATION` is empty. Check that runner tags or the job image match an available
  runner.
- Deployment jobs require `ALM_ENVIRONMENT` and a branch that owns that environment.
  `ALM_BRANCH` selects the source branch when it differs from the pipeline ref.
- If `.gitlab-ci.yml` reports `ALM4D_OUTDATED_WORKFLOW`, run the `apply-config` job or
  `setup-gitlab.ps1 -ApplyConfig` with the current shared tooling.

## Packaging, Hooks, Or Checker Failure

| Symptom | Check |
| --- | --- |
| BUILD says "No exported files were found for these configured solutions" | This is expected right after setup, or after you add a solution. Run EXPORT on that branch; BUILD then starts automatically. If you don't want the solution, remove it in the **Configure solutions** step of guided setup, with `alm4d solution remove`, or from `solutions` in `alm-config.psd1`. If you have already exported it, check that `solutions[].name` matches the Dataverse unique name, not the display name. |
| Asset or deployment hook is missing | Include it in `assets`; a hook path alone does not copy it into the build. Use `$PSScriptRoot` or `Context.BaseDirectory` deliberately. |
| Module/PAC installation fails | Check access to package feeds, requested versions, runner compatibility, and the artifact's dependency lock. A cache is an optimization, not an offline guarantee. |
| Checker fails | Read `solution-check-report`, `summary.md`, per-solution logs, and the aggregate JSON. Check authentication, rule/region settings, exclusions, and `failThreshold`. |
| A hook behaves differently in BUILD validation or IMPORT | Both run deployment hooks against their own target. `Context.UseUnmanagedSolutions` is true only for IMPORT; nothing in the context distinguishes BUILD validation from DEPLOY. Check the target's settings, its identity, and whether the hook is safe to repeat. See [identifying the target](writing-hooks.md#identify-the-target). |

> [!IMPORTANT]
> Fix source/configuration and build a new package. Do not silently alter an already
> promoted Release asset or treat a failed build's diagnostic artifact as a valid release.

## Solution Import, Upgrade, Or Process Activation

| Symptom | Check before retrying |
| --- | --- |
| Same-version import skipped | Compare source/package and installed versions. A redeploy still runs surrounding hooks; it does not force the package to import again. |
| Missing solution dependency | Order configured solutions with dependencies first and install required external or first-party dependencies. |
| Pending/holding solution or conflicting import | Check Dataverse solution history and active operations. Determine whether staging or upgrade completed before taking recovery action. |
| Timeout or cancellation | The server-side import may still be running. Raising a timeout does not make concurrent retries safe. |
| Process owner not found or activation fails | Verify `DataverseServiceAccountUpn` or the solution's custom owner key, enabled user, roles/licenses, and access to target connections. The deployment application user needs [access to those connections](../components/flows.md#prepare-connections-and-ownership) too. |
| Connection reference or environment value is wrong | Check logical/schema names, actual target connection IDs, secret delivery, and whether import was skipped. Configuration does not create connections. |
| Managed identity plug-in fails, or deployment cannot verify the FIC | Check the signed component type (package versus assembly), the managed layer, the record's application ID, and the printed issuer/audience/subject. See [managed identity troubleshooting](managed-identities.md#troubleshooting). |
| Migration cannot find an old component | Single-solution `Auto` import can upgrade before `dataMigrations`. Plan a separate migration release when both old and new schema are needed. |

> [!WARNING]
> Retry only after the previous Dataverse operation has finished and the target state
> is understood. Inspect hook side effects as well as solution history. An older package
> is not a guaranteed reversal of upgrades or data changes;
> see [recovery](deploying.md#retry-redeploy-and-recovery).

## Security Assignments

| Symptom | Check |
|---|---|
| Deployment stops before changing security | A principal, role, profile, or business unit is missing or ambiguous. The error names the rule index. |
| `ALM_ENVIRONMENT_NAME` is required | `excludeEnvironments` is configured but the operation has no environment name. Use the generated workflow or pipeline, or set the name explicitly. |
| A default team was rejected | Set `principal.systemManaged = $true`. `Replace` is not supported on a default team. |
| Replace removed `Basic User` | Include `Basic User` in `roles` when it should stay. |
| Team membership was rejected | Only regular owner teams are supported. Manage Entra group-team membership in Entra ID. |
| Data-created team is missing | Confirm the `data` team entry ran and the name and business unit match. |

See [Security assignments](security-assignments.md).

## Missing Build Or Baseline

Use the exact successful BUILD identity and correct branch. GitHub DEPLOY prefers
Release assets and can fall back to a retained Actions artifact. Azure DevOps uses the
selected pipeline artifact. GitLab selects the BUILD job artifact from the numeric BUILD
pipeline ID or the latest successful BUILD on the branch. An identity tag alone is not a
downloadable package.

> [!NOTE]
> **Advanced: baseline pointers.** For a branch with `buildValidation.baselineRelease = '@PROD'`, inspect
> the annotated `deployed/PROD` pointer. No pointer means candidate-only validation with
> a warning. A pointer to an unavailable/invalid build is a different failure: restore
> the required artifact/Release or intentionally update the baseline configuration.
> On GitLab, DEPLOY reads only pointer metadata for its summary, so an expired previous
> artifact does not block a new deployment; COMPARE and BUILD validation still need the
> baseline artifact to exist.

GitHub cleanup protects active annotated deployment Release pointers, but fixed old
baselines can age out. GitHub baseline validation needs the Release asset, not just its
metadata tag. Azure DevOps and GitLab retention are separate. Review [retention](building-releases.md#github-release-cleanup)
before changing or deleting deployment pointers.

## Reporting A Reproducible Problem

Include the ALM4Dataverse ref, runner OS/PowerShell version, operation, exact error,
sanitized configuration, and whether the same source/build worked previously. Describe
target state without sharing secrets or sensitive data. Distinguish an offline syntax
check from a real hosted pipeline or Dataverse reproduction.
