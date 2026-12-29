# Testing

A green deployment proves that a package was imported and its automated steps finished. It doesn't
prove that an approval flow still runs, that a supplier manager sees the right records, or that
finance receives the right value. You need separate evidence for those, and most of it has to come
from tests your team writes.

This page helps you decide which checks a change needs and where to run them. For the checks that
ALM4Dataverse supplies and how to turn them on, see
[Quality And Validation](../usage/quality-and-validation.md).

## What Each Check Proves

Every check answers one question well and is silent on the rest. Choose by the question.

| Question | Check | What it can't tell you | Who supplies it |
| --- | --- | --- | --- |
| Does the code contain a known mistake? | Source analyzers | Whether the logic is right | You run them; BUILD checks they're configured |
| Does the packaged solution break a known rule? | Solution Checker | Whether it imports or behaves correctly | ALM4Dataverse, when enabled |
| Does this code do what we meant? | Unit tests with a fake Dataverse | How real Dataverse, security and step registration behave | You |
| Does the package install or upgrade? | Deployment validation in BUILD | Whether anyone can do their work afterward | ALM4Dataverse, when enabled |
| Do plug-ins, flows and rules work together? | Integration tests in a real environment | Whether users can finish a task | You |
| Can a user finish the task? | UI tests and exploratory testing | Load, or journeys nobody wrote | You write them; ALM4Dataverse can run Playwright tests |
| Can people see or change what they shouldn't? | Tests as each main role, including actions that must fail | Whether the access policy itself is right | You |
| Is it fast enough at real volume? | Load tests with realistic data | Traffic you didn't model | You |
| Is this what the business needs? | User acceptance testing | Long-term health | You |

Three of these mislead teams most often:

- **Solution Checker is static analysis.** Microsoft states that a pass
  [doesn't guarantee a successful import](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/use-powerapps-checker),
  because the checker knows nothing about the target environment. A target that is a Managed
  Environment can also
  [enforce its own check](https://learn.microsoft.com/en-us/power-platform/admin/managed-environment-solution-checker)
  and block an import, so match its rules in BUILD to find out early.
- **An empty target only proves a clean install.** Production is an upgrade, with records in it.
  Validate against the version production runs, and add realistic rows if the release changes data.
- **Testing as System Administrator hides security faults.** Missing privileges, wrong business unit
  scope and column security don't show up until a real user hits them.

## Choose Checks For The Change In Front Of You

Start with this baseline for every change: analyzers and unit tests for code you own, Solution Checker,
deployment validation as an upgrade, and a short acceptance check in a test environment. Then add
checks for what this change could break.

| If the change touches... | Add |
| --- | --- |
| Plug-in or client logic | A unit test for the rule, and one real operation in an environment to prove registration |
| Table columns or data migration | An upgrade from the production version with realistic rows, and [counts reconciled before and after](data-and-migration.md) |
| Security roles or sharing | A test as each affected role, including something it must be refused |
| Flows or connections | A real trigger that uses the process owner and connection, and a look at what arrived at the other end |
| A screen people use daily | A UI test for that journey, or an agreed manual script |
| Large tables, bulk jobs or integrations | A load test at expected volume; follow Microsoft's [performance testing guidance](https://learn.microsoft.com/en-us/power-platform/well-architected/performance-efficiency/performance-test) so that throttling doesn't distort it |

For example, Contoso adds a rule that a supplier can't be approved without payment terms, and sends
the terms to finance. The likely harm is a wrong payment, so the team unit tests the refusal,
upgrades a copy of production's version that contains suppliers, tries an approval as a supplier
manager, and checks the terms that reach the finance test system. A browser test of the whole app
would take longer and miss the finance error.

**Write down what testing couldn't cover.** Test usually has a different connection and account from
production, so someone should watch the first real supplier go through.

## Test Code Without Dataverse

Unit tests are the cheapest place to find a logic error: no shared environment, no waiting, and the
failure points at the code that changed. Dataverse supplies no test framework for server-side code, so
.NET tests use a fake: an in-memory Organization service that stores records and answers queries. Prefer
one to a mock with canned answers, because what a plug-in does depends on what the service returns.

- **[Fake4Dataverse](https://alm4dataverse.github.io/fake4dataverse/stable/)** is a sibling of
  ALM4Dataverse. It runs plug-ins through pipeline steps, can enforce security roles that you model,
  and has a tool to export table metadata from an environment for your tests to load. Start here if you have no
  tests yet.
- **FakeXrmEasy** is the long-established alternative. If your tests already use it and work, there's
  no need to migrate. Version 2 and later
  [needs a paid license for proprietary or SaaS use](https://alm4dataverse.github.io/fake4dataverse/stable/reference/comparison/).

Both are community tools that [Microsoft doesn't support](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/testing-tools-server).
Check that whichever you choose handles the requests your code makes.

To get tests you can trust:

- **Load real table metadata and validate against it.** Fake4Dataverse's `Strict` preset does this. A
  permissive fake accepts a misspelled column that Dataverse would reject.
- **Never seed from production data.** Export metadata, and make up the records.
- **Update metadata in the same pull request as the schema change.** Otherwise tests pass against
  tables that no longer exist.
- **Assert on results:** records created, messages thrown, changes that must not happen.
- **Keep tests independent** of the network, a live environment and each other.

> [!IMPORTANT]
> A passing unit test proves your logic, not its registration. The payment terms test still passes if
> the plug-in step is on the wrong message, or its filtering attributes leave out the column that
> changed. Do the operation once in a real environment.

Client scripts and code components need the same treatment with a JavaScript test runner. Projects that
setup scaffolds include a starter test for you to replace.

> [!WARNING]
> **BUILD doesn't run your unit tests or linters unless you tell it to.** That includes the starter
> tests. It only warns when it can't find any tests. See
> [Run Unit Tests And Linters In BUILD](../usage/quality-and-validation.md#run-unit-tests-and-linters-in-build).

## Use Analyzers For Mistakes You Can Predict

An analyzer rule turns a past incident into a check on every change. Use source analyzers and Solution
Checker together, because they look at different things. Analyzers read your code, and catch plug-ins
that keep state between calls or queries built from unescaped input. Solution Checker reads the packed
solution, and catches problems in registration, flows and formulas that never appear in your source.

The [Dataverse analyzers](https://alm4dataverse.github.io/dataverse-analyzers/stable/) cover .NET and
JavaScript, and [Recommended Static Analysis](../setup/static-analysis.md) shows how to add them. When
you introduce them to an existing codebase, keep the default errors and leave the rest as warnings
for a release or two. Then promote the ones that match your own recurring defects.

Require a reason for every suppression. If everyone suppresses the same rule, change its severity or
remove it, or people will learn to suppress the useful ones as well.

## Look After Test Data And Shared Environments

A failure that might be somebody else's deployment gets ignored. **Isolate the environment first, then
make it realistic.**

- **Deployment validation:** use a non-production environment you can afford to rebuild. BUILD
  updates it in place, never resets it, and runs your hooks there. Generated workflows and pipelines
  queue builds that share one, but each still inherits what the last one left. If branches keep
  tripping over each other, [give each its own](../usage/building-releases.md#dataverse-validation-environment).
- **Outbound actions:** a test environment with live connections can email real customers or call a
  paid service. Point connections at test endpoints before you turn flows on.
- **Test data:** generate it with a script, with a unique prefix per run, so you can assert on it and
  delete it. If you must copy production data, get privacy approval and mask it first.
- **Sample data in hooks:** the same deployment hook runs in validation, test and production. Make it
  [check the target](../usage/writing-hooks.md#identify-the-target) before adding sample rows.
- **Cleanup:** a canceled run may never reach its cleanup step. Mark rows with a run ID and expiry so
  a scheduled job can remove them, or reset the environment.

**When a check fails, fix the source and build again.** Editing the environment until the check passes
destroys the evidence and leaves the fault in the package. Retry the same package only when you've
shown that the cause was outside it, such as a service outage.

## Where Checks Run

Run each check at the earliest point where it can give a truthful answer.

| Point | Run here | If it fails |
| --- | --- | --- |
| Before you push | Compiler, analyzers, unit tests | Fix it before sharing |
| Pull request | The same, in a job, plus review | Don't merge |
| BUILD | Solution Checker and deployment validation | No release package; inspect the validation environment before running again |
| Test deployment | Integration, role and UI tests, then acceptance | Don't promote; fix and rebuild |
| Just before production | Read-only [preflight](../usage/deployment-assurance.md#preflight) (**PREVIEW**) and backup readiness | Nothing has changed yet, so correct the target settings and try again |
| Just after production | [Verification](../usage/deployment-assurance.md#verification) (**PREVIEW**) and a smoke test of the changed journey | The target has changed: follow [recovery](recovery-and-operations.md) |
| On a schedule | [Drift comparison](../usage/environment-analysis.md) (**PREVIEW**) and longer regression or load tests | Investigate the target; treat a needed change as a normal release |

Three details catch people out:

- **A pull request doesn't trigger the generated BUILD on GitHub or GitLab.** The generated
  GitHub workflow and GitLab branch rules check the pushed branch, not the merged result, so
  nothing blocks a merge until you require the check. See
  [Use BUILD As A Merge Gate](../usage/building-releases.md#use-build-as-a-merge-gate).
- **`preDeploy` UI tests exercise the old app.** They run before import, and they're on by default when
  you enable UI tests. Add `postDeploy` to test what you just released. See
  [Playwright UI tests](../usage/adding-ui-tests.md).
- **Checks should look, not fix.** Preflight belongs before any change, and verification should read the
  target rather than repeat what the deployment log says. A check that repairs the target so that it
  can pass is an unreviewed change.

## Keep The Gate Fast And Honest

- **Prove that each gate can fail.** Before you rely on one, push a deliberate failure and confirm it
  stops the merge or deployment.
- **Keep pull request checks to a few minutes.** Move anything slower to the test deployment or a
  schedule. If unit tests slow down, look for one that waits, or that quietly uses a live environment.
- **Treat a flaky test as a defect.** Fix it or remove it that week. Once people rerun failures without
  reading them, a real one goes through.
- **Keep the UI suite short.** UI tests cost the most to maintain. Cover the few journeys whose failure
  would hurt, and run them as the roles that use them. For new tests, use Playwright rather than Power
  Apps Test Engine, which Microsoft provides
  [a guide for migrating away from](https://learn.microsoft.com/en-us/power-platform/developer/playwright-samples/migration-guide).
- **Tie every gate to a failure it prevents.** If you can't name one, remove the gate. If a failure has
  no affordable check, plan monitoring or a manual step instead of assuming that a gate covers it.

Even a full set of passing checks leaves two questions open: whether you could recover if this release
went wrong, and whether to release at all. Test a restore separately, as described in
[recovery and operations](recovery-and-operations.md), and leave the decision to
[a person who can see the results](approvals-and-releases.md).
