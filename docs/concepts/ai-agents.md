# Working With AI Agents

An AI coding agent can draft a plug-in, a hook or a configuration change in minutes. It can also use
every account and credential available to the shell it runs in. **Let it propose changes to source,
and keep the accounts that can approve or deploy out of its reach.**

ALM4Dataverse doesn't host or restrict an agent. An external agent runs commands with its own
access, so the limits come from the accounts you give it and the rules on your Git platform.

## Decide What The Agent Can Reach

Ask one question first: **what would happen if you clicked "yes" by mistake?** If the answer is a
change to production, fix the permissions before you ask people to concentrate harder.

| Access | Recommended default | When to change it |
| --- | --- | --- |
| Application repository | Write to a working branch | Never let it push straight to a branch that deploys |
| Development environment | Read, using a separate identity | Allow writes for a specific task, in an environment you can rebuild |
| Test and production | None | Read-only access for a defined investigation, with no customer data |
| Deployment identities and secrets | None | Don't |
| Deployment approval | None | Don't |

Check these before you rely on that table:

- **Existing sign-ins count.** An agent in your terminal can use your GitHub, Azure, GitLab and Power
  Platform sign-ins. On Azure DevOps, `alm4d approval approve` submits an approval as the signed-in
  user. If you're an approver, don't run an agent in that session. Use a separate workspace and
  account.
- **Instructions aren't access control.** Telling an agent to stay in development, or putting that
  in `AGENTS.md`, doesn't stop a command from reaching production.
- **A network rule may not separate environments.** Environments in the same cloud share the Power
  Platform API host. [Separate identities](identities-and-access.md) do separate them.
- **Source changes can become deployment access.** Someone who can change a hook, workflow, pipeline
  or `alm-config.psd1` on a deployment branch can change what runs with deployment credentials.

Test the boundary instead of assuming it. Ask the agent to read production's table definitions. The
attempt should fail because its identity has no access, not because the agent declined.

## Tell It Which Files It Can Change

A clean diff can still disappear. EXPORT deletes and re-creates `solutions/<unique-name>/` from
development, so an agent's edit to a form or flow in that folder is lost at the next EXPORT unless
the same change is made in Dataverse.

- **Source projects, hooks and tests:** good work for an agent. Map compiled output [into the
  solution](../usage/adding-dataverse-components.md).
- **Forms, flows and tables:** make the change in development, then EXPORT it.
- **Configuration:** use guided setup or the CLI, which validate the change before writing it.
- **Generated workflow and pipeline files:** change the configuration and regenerate them.

Setup adds an `AGENTS.md` containing these rules to the application repository. Add your own
conventions to it; setup won't overwrite it.

## Approve A Plan, Not A Prompt

For related configuration changes, have the agent stage them and create a plan. Read the target,
file changes, actions and warnings yourself, then apply that plan by its ID. If the target has
changed, the CLI refuses the plan and you review a new one. [Using the CLI from
agents](../cli/agents.md) has the commands and result codes.

The plan ID ties your decision to one set of changes. It doesn't prove that a person made the
decision:

- An agent that can run `apply` can also supply `--yes`. Record the approved ID somewhere it can't
  write, or apply the plan yourself.
- A single change plans and applies in one step. Use a change set when you want to review it first.
- `ready` means the CLI can proceed, not that the change is a good idea.
- Applying a plan isn't production approval. The change still needs review, a build and an [approval
  by somebody else](approvals-and-releases.md).

Don't ask for confirmation of every harmless step. People who see fifty routine prompts will click
through the fifty-first. Limit what a wrong click can do, let checks handle routine mistakes, and
stop for decisions such as a new target, an identity change or a data migration.

## Review What It Changed

Agents make writing faster. Reviewing, testing and releasing take as long as before, so that's where
work will queue. Keep each change small enough to review properly, and treat the person who directed
the agent as its author. They shouldn't be the only reviewer.

Ask:

1. **What should change for the user?** Compare that with the diff, not with the agent's summary.
2. **What else can trigger it?** Suppose the request is "email the customer when an order ships",
   and the flow runs on every edit to a shipped order. All checks pass. Correcting a typo tomorrow
   sends the email again. Ask for a test that ships an order, edits it and counts one email.
3. **Did it change the tests to make them pass?** Read changed assertions as carefully as changed
   code.
4. **Does it assume something about one environment?** Look for hard-coded IDs and for columns,
   roles or connections that exist only in development.
5. **Does it touch hooks, pipeline files, identities or shared code?** Require a reviewer who
   understands deployment, even for one line. Your Git platform can enforce this with required
   reviewers for those paths.
6. **What happens if it fails halfway or runs twice?** Hooks run again on every retry.

### Let Checks Catch The Routine Mistakes

[Static analysis](../setup/static-analysis.md), [tests](testing.md), Solution Checker and BUILD
validation don't get tired or persuaded by a confident explanation. You decide which ones block a
merge; ALM4Dataverse doesn't add that branch rule for you.

An agent may also "fix" a warning by hiding it. A [warning
suppression](../config/configuration-warnings.md#suppressing-warnings) needs a reason and can be
limited to one solution. It has no expiry date, so put the owner and review date in the reason and
check the list regularly. For a warning nobody should bypass, add its ID to `warningErrors`, and
review changes to that list too.

## Treat Agent Tools As Dependencies

An MCP server or editor extension runs with access to your files, and sometimes to your
environments. Before your team uses one:

- check who publishes it and what it can read, run or send;
- pin a reviewed version, and review it again when it asks for new permissions;
- limit a Dataverse tool to named environment URLs and an identity with only the roles it needs;
- bind a local server to loopback and require a token, so other machines can't call it;
- keep secrets and customer records out of prompts, screenshots and logs.

[Builds and the supply chain](builds-and-supply-chain.md) covers the code that runs inside a
release.

## Bring In A Team New To Source-Based Work

Agents let people produce code before they've learned to release it safely. The hard parts are
usually which copy is authoritative, why a change works locally but not in BUILD, and which
environment a script is connected to. Teach those with a real but reversible change:

1. Pick something small, such as a field label or a test, in an application with a working release.
2. Work in a branch and follow the change through EXPORT, review, BUILD and deployment to test.
3. Break a check on purpose, read the message and fix it.
4. Find the build in test and explain the diff to the reviewer.

Someone who can do that without help is ready to take the next low-impact change alone. Match
support to both the person and the risk:

| Change | New to source-based work | Experienced |
| --- | --- | --- |
| **Low impact** | Starter project, fast checks and somebody to ask | Normal review |
| **High impact**, such as a production identity or a destructive upgrade | Split it, pair with an experienced owner and agree the recovery plan first | Normal review, plus extra validation and approval |

Use [scaffold commands](../cli/scaffold.md) for starter projects with analyzers and tests already
configured. Give the person who helps newcomers time to do it.

Bring in one team at a time. Move to the next when a second person can build the application from
source, a bad change fails for the right reason and the team has recovered from a failed release. If
reviews queue up or more defects reach users, pause. Don't measure progress by the amount of code
produced.

## If An Agent Targets The Wrong Environment

Stop it before you approve anything else. Keep its proposed changes and output. If an action had
already started, check the target and run history before anyone retries, because the first attempt
may still be running. For a CLI action reported as `unconfirmed`, follow [apply
outcomes](../cli/agents.md#handle-apply-outcomes).

Then fix the access that made it possible. A better prompt isn't the fix. Revoke any credential the
agent didn't need, and use the platform's audit records, not the agent's account of events, to
establish what it did.
