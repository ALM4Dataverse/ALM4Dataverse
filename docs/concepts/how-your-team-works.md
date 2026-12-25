# How Your Team Works

ALM4Dataverse changes what your team does each week, not only how the final deployment runs. This page
shows a normal week, who does what, and the few rules that stop people losing each other's work.

Read it together before production depends on it. You don't need to know Git or PowerShell.

## The Route Every Change Takes

```mermaid
flowchart LR
    A[Build and<br>EXPORT] --> B[Review]
    B --> C[BUILD<br>one package]
    C --> D[Test]
    D --> E{Approve?}
    E -->|Yes| F[Production<br>same package]
    E -->|No| A
```

Makers keep working in Power Apps, Power Automate and Copilot Studio. What's new is that a change reaches
test or production only through this route.

## Six Rules, And Why They Exist

| Rule | Why |
| --- | --- |
| **1. Change the app only in development.** | A fix made directly in production isn't in Git. The next release can overwrite it, or it can hide the release's version. |
| **2. Finish or switch off work before you export.** | EXPORT takes every change in the configured solutions. You can't pick one maker's changes and leave another's. |
| **3. EXPORT before you merge, and IMPORT after.** | Git can combine two people's work. Dataverse can't. If development doesn't get the combined version back, the next EXPORT removes the other person's work without a warning. |
| **4. Deploy the build you tested.** | A second build can pick up a new commit or tool version, so your test result no longer describes it. |
| **5. Don't edit the `solutions` folder by hand.** | EXPORT deletes and rewrites it. Make the change in development. The exception is [resolving a conflict](../usage/branching-strategies.md#when-solution-source-conflicts). |
| **6. Check a failed run before you repeat it.** | Dataverse can keep importing after the job stops, and some steps may already have sent data to other systems. |

## A Normal Week

This example uses the setup that suits most teams: a `develop` branch for daily work, and `main` for releases.

**Monday to Wednesday: build.** Priya and Sam share the development environment. Priya adds a field to the
supplier form while Sam changes an approval flow. Each tells the other before starting, because they can't both
edit the same form. At the end of each day one of them publishes the changes and runs **EXPORT** on `develop`.
Exporting daily keeps a history they can compare against, and makes each review small.

**Wednesday: check.** BUILD runs after each export. The `develop` build goes to a test environment, and they try
both changes together.

**Thursday: review and test.** Priya opens a pull request from `develop` to `main`. Alex reviews it and merges.
That makes a new build from `main`, and **this** is the release candidate. It's deployed to user acceptance testing,
where Jo from the business completes a real supplier approval.

**Friday morning: release.** Priya asks for approval of that exact build. The request says what changed, what was
tested and what's still unproven. Morgan approves, the same build goes to production, and Jo checks the first real
supplier.

They release on a morning when people are around to notice a problem. Your rhythm can be different.
[Choose a release cadence](approvals-and-releases.md#choose-a-release-cadence) that matches how fast you can test.

## Who Does What

One person can hold several roles in a small team. Try to keep the author and the production approver separate.

| Role | Each week | Now and then |
| --- | --- | --- |
| **Maker or developer** | Builds in development, publishes, exports, describes the change | Resolves a conflict with a colleague |
| **Reviewer** | Reads the exported change before it reaches `main` | Asks why something was removed |
| **Tester or business owner** | Completes real tasks in test, then checks the first real use in production | Agrees what "working" means |
| **Approver** | Decides whether this build goes to production now | Refuses, and the release waits |
| **Release owner** | Watches deployments and investigates failures | Reruns setup, updates ALM4Dataverse, practices recovery |
| **Administrator** | Usually nothing | Provides environments, accounts, licenses and connections, and renews what expires |

[Release principles](principles.md#give-each-control-one-owner) lists the controls that need a named owner.

### If You're The Maker

- Say what you're about to change if you share the environment.
- Build inside your solution, and use connection references and environment variables from the start.
- Publish before you export. An unpublished flow change isn't included.
- Write a message that says why, such as `Add payment terms to supplier form`, not `changes`.
- If you add a connection or variable, tell the release owner **before** the release. Every environment needs its
  own.

### If You're The Reviewer

You don't have to read every line of XML. Look for:

- **Something you didn't expect.** A form nobody mentioned is usually a colleague's unfinished work.
- **A removal.** When the second number of a solution's version goes up, something was taken out. Removing a column
  [deletes its data](solutions.md#install-update-or-upgrade) in test and production.
- **A new connection reference or environment variable.** Ask whether test and production have a value for it.
- **A change to the automation itself:** `alm-config.psd1`, hooks, and the workflow or pipeline files. These run with administrator access.
- **Anything secret** in a flow, a setting or a data file.

### If You're The Approver

Approve a named build, not "the release". If you can't tell what changed, what was tested and what happens if it goes
wrong, ask. An approval nobody would ever refuse isn't protecting anything. See
[what to put in an approval request](approvals-and-releases.md#what-to-put-in-an-approval-request).

## What You Can't Do, And What To Do Instead

| You might want to | Why it doesn't work | Do this |
| --- | --- | --- |
| Release one feature from a shared development environment and leave another behind | EXPORT takes them both | Put the unfinished one [behind a switch](approvals-and-releases.md#deploy-now-release-later), or give features [their own branch and environment](../usage/branching-strategies.md#feature-branch-per-feature) |
| Undo a release by deploying last week's build | Dataverse may refuse the older version, and it can't bring back deleted data | [Fix forward or restore a backup](recovery-and-operations.md#choose-a-recovery-route) |
| Turn a flow off in production until further notice | The next deployment [turns it on again](../components/flows.md#what-deploy-turns-on) | Add an environment variable that the flow checks |
| Fix a small thing in production, just this once | The change isn't in Git, and later releases collide with it | Use the [urgent fix](#when-something-is-urgent) route |
| Separate two people's work by giving each their own solution | All unmanaged work in an environment changes the same components | Use separate environments |
| Let ALM4Dataverse create environments, connections or backups | It uses what's already there | Ask your administrator before the release that needs them |

## When Something Is Urgent

An urgent fix takes the same route, faster. Make it on a short-lived branch that starts from the version production is
running, with its own development environment. Review it, test it, release it, then bring it back into `develop`.
[Hotfix branch](../usage/branching-strategies.md#hotfix-branch) has the steps.

Practice this before you need it. If the proper route takes a day and changing production takes five minutes,
people will change production.

## Agree These Before You Start

- [ ] Who may export, and when it's safe in a shared environment
- [ ] Who reviews changes into `main`
- [ ] Who tests, using which real task
- [ ] Who approves production, and who covers when they're away
- [ ] Who may change `alm-config.psd1`, hooks and the generated files
- [ ] Who provides connections and values for each environment
- [ ] What happens when a release fails, and who decides
- [ ] Who has access to change production directly, and why they still need it

## When To Change How You Work

Start simple. Change when you feel one of these problems, not before.

| You notice | Consider |
| --- | --- |
| Finished work keeps waiting for unfinished work | [A branch and environment for each feature](../usage/branching-strategies.md#feature-branch-per-feature) |
| Imports fail in test because something is missing | [BUILD validation](../usage/building-releases.md#build-validation) in a spare environment |
| Testers repeat the same checks every release | [Automated UI tests](../usage/adding-ui-tests.md) |
| Two teams wait for each other | [Separate solutions or repositories](solutions.md) |
| People edit production directly | [Remove the access](solution-layers.md#block-direct-changes), after making the urgent route quick |

Next, choose your [branches](../usage/branching-strategies.md) and [environments](environments.md), and check what
[stays your responsibility](responsibilities.md).
