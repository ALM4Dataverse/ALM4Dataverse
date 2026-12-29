# Approvals And Releases

Before a deployment changes an environment people depend on, you need two answers. Should this change
go there? Is the package that arrives the one that was tested? Approval answers the first. Promoting
one build answers the second.

Start with this default: test one numbered build, have someone other than its author approve that
exact build for production, deploy it, then check that the application works.

## Promote One Build

BUILD creates a numbered package once, and [DEPLOY](../usage/deploying.md) installs that package in
each target without rebuilding it. Rebuild between test and production and a new commit, dependency
or tool version can slip in, so the test result no longer describes what you released.

| Fixed in the build | Supplied by each target |
| --- | --- |
| Solutions, configuration data, hooks and other assets | Connection IDs and environment-variable values |
| Deployment scripts, settings and dependency versions | Credentials and the process owner |
| Version, source commit and run ID | What is already installed, which decides between an install, update, upgrade or skip |

The right-hand column is why a build that worked in test can still fail in production. Approvers
need to know which of those values differ and whether anyone has checked them.

Always name the build. On GitHub, a blank `build-run-name` selects the latest successful build, which
can change between the approval and the deployment. If a newer candidate replaces the one that was
approved, ask again.

## Choose Gates That Match The Risk

A gate earns its place when it stops a particular failure. Give a development or validation
environment no approval. Gate production, and gate acceptance testing if a surprise deployment would
interrupt the people using it.

| Gate | Question it answers | What it doesn't tell you |
| --- | --- | --- |
| Build checks | Did the package build and pass its configured checks? | Whether it's right for this target |
| [Preflight](../usage/deployment-assurance.md#preflight) | Are access, values and prerequisites in place? | Whether they produce the behavior you want |
| Manual approval | Does an accountable person accept this change here, now? | Whether the import will succeed |
| Deployment lock | Is another run already changing this environment? | Whether an earlier import that timed out has stopped |
| Release window | Is this an acceptable time? | Whether the build is ready |

Don't add an approval nobody can meaningfully refuse. Three people approving without reading the
request give you less protection than one who does.

## What Each Platform Enforces

ALM4Dataverse orders the stages and deploys the build you select. The approval itself is enforced by
Azure DevOps, GitHub or GitLab, so check the rule on the real production target.

| Setup | What stops an unapproved deployment | What to check |
| --- | --- | --- |
| Azure DevOps | An approval check on the `Environment-<name>` variable group. It applies to any pipeline that uses the group. | Automated setup creates an approvers team containing only you. Any one member can approve, including the person who started the run. |
| GitHub, `environment-approval` | Required reviewers on the GitHub environment | They're available for public repositories. For private ones you need GitHub Enterprise. Free, Pro and Team don't include them. |
| GitHub, `manual-gate-tag` | Nothing requires a second person. Someone starts each stage by hand, and DEPLOY checks that the same build succeeded in the previous environment. | Who can run DEPLOY, change workflows or create tags. Any of them can get past this gate. |
| GitLab, `environment-approval` | Protected-environment approval rules on the GitLab deployment environment | Approval rules depend on your GitLab edition or plan. Without rules, the deployment job starts without an independent approval gate. |
| GitLab, `manual` | Nothing requires a second person; each deployment job is started by hand in a web pipeline or by an API dispatch. | Who can run pipelines, change `.gitlab-ci.yml` or configure protected environments. Any of them can get past this gate. |

> [!WARNING]
> `environment-approval` doesn't create an approval. If the GitHub environments have no protection
> rules, every successful BUILD on that branch deploys through all stages, including production.
> On GitLab, protected-environment rules must also be configured in GitLab; without them an
> environment-approval deployment job starts without an approval gate.

Then make the rule fit your policy:

- **Azure DevOps:** replace the initial approver, and turn off approvers approving their own runs if
  you need a second person. See [approvals and checks](https://learn.microsoft.com/en-us/azure/devops/pipelines/process/approvals?view=azure-devops).
- **GitHub:** choose the reviewers, select **Prevent self-review**, and decide whether administrators
  may bypass the rules. See [deployments and environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments).
- **GitHub without required reviewers:** use [manual gate tags](../setup/github-manual-setup.md#manual-gate-tag-promotion)
  for order, and record the decision elsewhere. If your policy needs an enforced independent
  approval, use a plan that has it or choose Azure DevOps. See
  [platform limitations](../setup/platform-limitations.md).
- **GitLab:** configure protected environments and approval rules in **Settings > CI/CD > Protected
  environments**, and choose `environment-approval` promotion. Rules depend on your GitLab plan. See
  [GitLab manual setup](../setup/gitlab-manual-setup.md).

Before you rely on any of these, reject a deployment to a test target and confirm that nothing ran.

## Separate Approval From Deployment

The person who approves a release shouldn't also be the only person who can change the workflow, the
hooks, the credentials or the approval rule. In a small team one person may have to hold both roles.
That's a risk to accept knowingly and write down.

- Give the right to change approval rules to someone who doesn't write the releases.
- Require review for changes to pipelines, hooks and configuration. See
  [who can change the checks](source-control.md#who-can-change-the-checks).
- Use a separate deployment identity for production. See
  [identities and access](identities-and-access.md).
- Make emergency access temporary, and review what was done with it.

## What To Put In An Approval Request

An approver should be able to answer from the request alone. Include:

- the application, target, exact build and the build it replaces;
- what changed since that build, with a link to the reviewed list;
- what was tested, in which environment and by whom;
- anything removed or migrated, and how you'd recover;
- target settings that differ from test;
- what nobody has proved yet, and who will check it.

The last item matters most. For example:

> **Contoso Suppliers, production: build `1.0.184-main` replacing `1.0.171-main`.** Adds structured
> payment terms; five changes, all reviewed. In the migration rehearsal, all
> 412 suppliers matched to a term. The old text column stays until the next release. **Not proved:** the
> production finance connection has only been checked, not used. The service owner will follow the
> first new supplier through to finance.

## Choose A Release Cadence

Release as often as your team can test, approve and support, on a rhythm people can predict. The
usual limit is acceptance testing or support cover, not deployment time.

| Situation | Cadence that usually fits |
| --- | --- |
| One team, small changes, easy to fix forward | Release each change when it's ready |
| Shared acceptance testing, or users who need notice | A regular release every week or two |
| Several applications that must change together, or a regulated service | A scheduled release train |

Agree when work must be ready, when testing closes, who approves and who can call an extra release.
Don't deploy when nobody is available to watch it. Check Microsoft's own release schedule too,
because platform changes reach your environments whether or not you release.

ALM4Dataverse doesn't run a release calendar. In `environment-approval` mode and on Azure DevOps, a
successful BUILD starts DEPLOY, and only a configured approval or check holds a stage until you're
ready. On GitLab, the deployment job starts from the pipeline and GitLab protected-environment rules
hold it until approval.

### Release Trains

A release train leaves on a fixed date with whatever is ready. Anything else waits for the next one.

1. **Set the entry rule.** Only reviewed changes with a passing build and test evidence get on.
2. **Fix one build at the cutoff.** A change after that means a new build and a repeat of the tests
   it affects.
3. **Rehearse it whole.** Test upgrades, migrations and shared dependencies together, in the order
   they'll run in production.
4. **Decide.** Dropping a change or delaying the train is cheaper than a release nobody trusts.
   Dropping one means a new build, unless it can be [switched off](#deploy-now-release-later).
5. **Watch it, then record it.** Note what shipped, what was left behind and what went wrong.

Keep trains frequent and small. Six months of changes is hard to test, hard to recover and likely to
be postponed as a whole. If people keep asking for exceptions, the gap between trains is too long.

## Freezes And Hotfixes

A calendar entry doesn't stop a deployment. During a freeze, such as a financial year end, make the
platform refuse:

- **Azure DevOps:** have approvers hold the request, or add a **Business hours** check to limit when
  a stage can start.
- **GitHub with required reviewers:** have reviewers hold or reject the deployment. A wait timer
  only adds a delay; it isn't a release window.
- **GitHub without them:** restrict who can run DEPLOY, or disable the DEPLOY workflow until the freeze
  ends.
- **GitLab:** require protected-environment approval for the deployment job, remove deploy access from
  protected environments, or use a runner tag that cannot run during the freeze.

Test the freeze by trying every route into the environment: an automatic deployment, a manual run,
another branch, another repository and a direct import by an administrator. The least restricted one
sets your real protection.

A hotfix uses the same path, faster. Fix it on a short-lived branch, build once, run the checks you
agreed in advance, get a named person's expedited approval, promote that build and merge the fix back.
Importing a zip by hand feels quicker, but leaves production different from Git, and the next
release can remove the fix. See [the hotfix branch](../usage/branching-strategies.md#hotfix-branch).

## Deployed Is Not The Same As Working

Three different things can be true after a deployment, and people often report them as one:

- **The run finished.** Every step completed and the `deployed/<environment>` tag moved.
- **The release is installed.** The solution versions, connections, values, process owners and data
  in the target are the ones you intended.
- **The application works.** A real user can finish a real task, and it arrives in the other system.

Turn on [post-deployment verification](../usage/deployment-assurance.md#verification) for the second.
You supply the tests for the third; see [testing](testing.md).

They can disagree in the other direction too. If the runner times out or someone cancels the run,
Dataverse can carry on importing. A red run doesn't mean nothing changed, so
[find out what completed](../usage/deploying.md#retry-redeploy-and-recovery) before anyone retries.
Name one person who decides whether to retry, fix forward or restore, and use
[recovery and operations](recovery-and-operations.md) to choose.

## When Two Repositories Deploy To One Environment

Generated deployments to the same target wait for each other, but only within certain boundaries:

- **GitHub:** the lock covers one repository. Two repositories can deploy to the same Dataverse
  environment at the same time. While one run is in progress, GitHub keeps only the newest waiting run
  and drops older ones, so check that the build you meant to release actually ran.
- **GitLab:** GitLab serializes jobs per runner, but two pipelines targeting the same environment can
  still run concurrently when another runner or project is involved. Protected environments, protected
  branches and environment-scoped variables limit who can deploy; coordinate outside GitLab when
  different projects target one Dataverse environment.
- **Azure DevOps:** the lock is an **Exclusive lock** check on the `Environment-<name>` variable group.
  Repositories in the same project that use the same group wait their turn. Pipelines in another
  project, or using a differently named group, don't.

Neither lock knows about a manual import, Power Platform Pipelines or an import that outlived its
run. If the locks can't see each other, give one person or schedule control of the environment. Try
starting both releases together in test before you find out in production.

Decide the order as well. ALM4Dataverse orders the solutions inside one repository. If one
application depends on another's, releasing the shared one first is up to you. See
[solutions](solutions.md).

## Deploy Now, Release Later

A feature flag is a setting that turns new behavior on or off without another deployment. It lets
you deploy when the package is ready and release when the users are.

Use one when training, communication or another team would otherwise hold up a finished change, or
when you want a small group to try it first. Don't use one to avoid testing. A flag can't undo a
table change, a data migration or an email that has already gone out.

### Where A Flag Lives

Power Platform has no single flag service for apps, flows and agents. ALM4Dataverse doesn't add one,
but it can deploy the setting your components read.

| Flag | Good for | Watch for |
| --- | --- | --- |
| [Dataverse environment variable](../setup/dataverse-runtime-values.md) | One on/off value for the whole environment | Changing the value on GitHub, Azure DevOps or GitLab does nothing until the next DEPLOY. If you change it in Dataverse instead, the next DEPLOY puts the configured value back. |
| [Row in a configuration table](../usage/versioning-configuration-data.md) | Switching by team, role or region without a deployment | You build the table, its security and the checks that read it. DEPLOY can overwrite the switch. |
| External service, such as [Azure App Configuration](https://learn.microsoft.com/en-us/azure/azure-app-configuration/concept-feature-management) | Flags shared with applications outside Power Platform | Another dependency to connect, pay for and handle when it's unavailable. |

Default to an environment variable. Move to a table when different users need different answers, or
when somebody must be able to switch it off without waiting for a deployment.

> [!IMPORTANT]
> If administrators change a flag row in production, leave its on/off column out of the `data` entry
> with `columns` or `excludeColumns`, and make the column default to off. New targets then get the row
> switched off, and later deployments leave the administrator's choice alone. If you include the
> column, EXPORT copies its development value and every DEPLOY applies it.

Whichever you choose, restrict who can change it, turn on auditing and treat a change in production
as a production change. A flag isn't a security control. Users who shouldn't have the feature still
need security roles that stop them.

### Roll It Out

1. Deploy with the flag off. Check that the old behavior still works, because that's what everybody
   will use.
2. Turn it on for a small group and use it for real work.
3. Widen it while you watch errors, support requests and the business result.
4. Practice turning it off with the app open. An app or flow can keep the old value until it's reopened
   or runs again. If that takes an hour, the flag can't be your five-minute emergency stop.

Decide beforehand what happens to records created while the feature was on. Keep schema changes
additive, so both the old and new behavior work against the same tables. See
[data and migration](data-and-migration.md).

### Retire It

Every flag doubles the paths through part of your application. Give each one an owner, a default for
when it can't be read, and a removal date or release. When everyone has the new behavior, remove the
check and the old path in one release, then the setting itself.

A permanent switch that stops an integration in an emergency is different. Keep it, document it and
test it regularly, but don't mix it with flags that are meant to go away.
