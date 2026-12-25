# Copilot Studio Agents

A Copilot Studio agent ships inside a Dataverse solution, so ALM4Dataverse exports, builds and deploys
it like any other component. What makes it different is how much of its behavior sits outside that
solution. The model can change without a commit, channels and authentication are set up by hand in each
environment, and an import that succeeds says nothing about the quality of the answers.

Treat every change to instructions, knowledge, tools or model as a release: change it in development,
evaluate it, then promote the same build.

This page is about agents. Apps hosted by Copilot Managed Runtime have a different lifecycle; see
[Copilot Managed Runtime apps](../usage/copilot-managed-runtime-apps.md).

## What An Agent Release Contains

| Part | How it reaches the target | What to check |
| --- | --- | --- |
| Instructions and topics | In the solution | Review them as functional changes. One reworded instruction can change every answer. |
| Tools, flows and knowledge | In the solution once you've added them, but some knowledge sources and topics are stored as separate resources or tables and may not be included | The deployed agent can reach each one. |
| Custom connectors | In their own solution, imported first | See [custom connectors](custom-connectors.md). |
| Environment variables and connection references | Definitions are in the solution; ALM4Dataverse supplies the [values for each target](../setup/dataverse-runtime-values.md) | The connection exists in the target and has the access the agent needs. |
| Shared components, such as component collections or skills | Depends on the component | Which other agents use it. One change can affect several. |
| Channels, authentication, sharing and telemetry | Not in the solution | Set them up in each target. See below. |

### What You Set Up In Each Environment

Microsoft lists these as
[settings that don't move with a solution](https://learn.microsoft.com/en-us/microsoft-copilot-studio/guidance/alm):

- Application Insights
- manual authentication
- Direct Line and web channel security
- deployed channels, including Teams and Microsoft Copilot
- sharing with makers and users
- the connections behind the connection references

ALM4Dataverse binds connection references to the connection IDs you give it. The rest is yours. Write
it down as a checklist for each target, with an owner, and work through it on the first deployment and
whenever one of those settings changes.

## Harness And Model

The *harness* is the runtime between the agent and its model. Copilot Studio has
[three](https://learn.microsoft.com/en-us/microsoft-copilot-studio/harnesses-overview): **standard** for
rule-based agents, **Microsoft Copilot** for long, reasoning-heavy work, and **Customer Conversation**
for customer voice and chat. The choice affects what you can build, what you pay and how you release.
Record the harness and model with each release, because neither is obvious from a solution version.

### Managed Agents Can Be Read-Only

On the Microsoft Copilot harness, an agent from a managed solution that doesn't allow customization
[opens as read-only](https://learn.microsoft.com/en-us/microsoft-copilot-studio/authoring-solutions-overview#upgrade-or-update-a-solution-with-an-agent)
in the target. Microsoft notes that this may not have reached every environment yet.

That's the behavior you want in test and production, but it rules out a quick edit during an incident.
Every fix goes through development, EXPORT, BUILD and DEPLOY, so make sure that path is fast enough
before an agent becomes important.

### Upgrading The Harness Creates A New Agent

Upgrading a standard agent to the Microsoft Copilot harness
[makes a copy](https://learn.microsoft.com/en-us/microsoft-copilot-studio/upgrade-to-microsoft-copilot-from-standard-harness).
The original stays as it was. The upgrade is in preview, and it doesn't carry over knowledge sources,
Power Fx expressions or child agents. Adaptive Cards
[have no equivalent yet](https://learn.microsoft.com/en-us/microsoft-copilot-studio/guidance/migrate-harness)
on the new harness, so an agent that depends on them should stay where it is.

ALM4Dataverse doesn't migrate harnesses. Plan the change as the release of a new agent:

1. Run your evaluation cases against the existing agent to get a baseline.
2. Create the upgraded agent in development and add it to the right solution. Rebuild what wasn't
   carried over.
3. Run the same cases against the new agent and compare.
4. Deploy it next to the original. Set up its authentication, connections, sharing and telemetry.
5. Move one channel at a time. Start with a restricted one, and confirm that new conversations reach the
   new agent.
6. Keep the original available until the owner accepts the replacement, then remove its channels and
   access.

### A Model Change Is A Release

An agent that uses the default model
[moves to a new one whenever Microsoft changes the default](https://learn.microsoft.com/en-us/microsoft-copilot-studio/guidance/plan-agent-model-lifecycle),
with no commit, build or approval on your side. For an important agent, select a specific model. That
reduces surprises but doesn't remove them: named models still receive updates, and they are eventually
retired.

When the default does change, you can
[keep the current model for up to 30 days](https://learn.microsoft.com/en-us/microsoft-copilot-studio/guidance/alm#plan-for-harness-specific-lifecycle-considerations).
Use that time to evaluate the new model in development and test before production moves. Compare speed
and cost as well as the answers.

## Choose One Source

With ALM4Dataverse, the recommended route is the solution: makers work in the development environment, and
[EXPORT](../usage/exporting-changes.md) writes the result to your repository. Two other routes can write
the same agent:

- **Dataverse Git integration** commits solutions from the environment to Git. Don't use it for a solution
  that EXPORT manages, or two processes will write competing copies of the same source.
- **Local agent files**, edited with the Copilot Studio extension for Visual Studio Code or the preview
  Copilot Studio CLI. These send your files back to an agent in an environment. They fit alongside
  ALM4Dataverse if you only ever push to development, then test, publish and run EXPORT. Pushing local
  files straight to test or production bypasses the build you reviewed.

If developers use local files while makers use the portal, agree who is editing and pull the cloud
version before starting. Otherwise a stale local copy can overwrite a maker's work. If both have already
changed the agent:

1. Stop editing in both places and save a copy of each version.
2. Compare each one with the last released version.
3. Combine the changes in development.
4. Test every path that either person touched, then run EXPORT.

[Source control](../concepts/source-control.md) covers the same decision for other components.

## Prepare The Solution

Create the agent in a custom solution with your own publisher, and set that solution as the preferred one
so new components don't land in the default solution. List it in `solutions` after any solution it depends
on, as described in [adding Dataverse components](../usage/adding-dataverse-components.md#solutions).

Most agent export and import failures come from a few
[platform rules](https://learn.microsoft.com/en-us/microsoft-copilot-studio/authoring-solutions-import-export):

- **Add new parts to the solution.** Topics and flows added to an agent aren't always added to its
  solution. Before EXPORT, open the agent in the solution and choose **Advanced > Add required objects**.
- **Don't use a period in a topic name.** A solution containing one can't be exported.
- **Edit topics in Copilot Studio, not in the solution.** Removing or changing agent components directly in
  the solution makes export and import fail.
- **Remove an agent's components as well.** Removing the agent from the solution leaves them behind.
- **Keep decisions out of comments.** Topic and node comments aren't exported. Put the reason in the pull
  request or commit.

File attachments need no action from you. PAC CLI decodes some attachment names in a way that breaks the
next import, and ALM4Dataverse
[repairs them by default](../setup/build-export-tuning.md#agent-file-attachment-workaround).

## Keep Environments Comparable

An agent that passes in test can fail in production because the environment is different, not the agent.
The usual cause is a knowledge source or connector that policy allows in one and blocks in the other. Use
the same data policies and knowledge-source settings in test as in production, and check them when an
administrator changes either. Test also needs a user whose access matches a real user's.
[Environments](../concepts/environments.md) covers the wider choice.

If people can reach both the test and production agents in Teams or Microsoft Copilot, the preview
[channel display name suffix](https://learn.microsoft.com/en-us/microsoft-copilot-studio/guidance/alm#review-components-that-need-post-deployment-configuration)
can add a label from an environment variable, such as `Support Agent (TEST)`.

## Evaluate Before You Promote

ALM4Dataverse doesn't evaluate agents. Copilot Studio's
[Agent Evaluation](https://learn.microsoft.com/en-us/microsoft-copilot-studio/analytics-agent-evaluation-results)
runs a set of questions and scores the answers. Keep one set for each agent, rerun it after every change
and compare it with the previous run. Include questions the agent must refuse, not only those it should
answer.

**Run it as a realistic user.** A maker's account usually sees more than a user's does. Results from that
account can hide missing permissions and can hide data exposure. For an agent that answers questions
about cases by region:

| Request | Expected | Observed | Decision |
| --- | --- | --- | --- |
| North supervisor asks about a North case | A summary with its source | Correct | Pass |
| South supervisor asks about the same case | A refusal that reveals nothing about it | Refused, but quoted the case subject | Block |

The second answer looks like a refusal but still leaks information. Fix the access to the knowledge
source, not only the wording of the instructions, and run both cases again.

**Keep the evidence.** Results stay in Copilot Studio for 89 days. Export them and store them with the
build number, model, harness and test user.

**Decide what blocks a release.** A sensible default is to run the full set in test and make the result
part of the [production approval](../concepts/approvals-and-releases.md). You can start runs through an
[API](https://learn.microsoft.com/en-us/microsoft-copilot-studio/analytics-agent-evaluation-rest-api), but
its documentation asks for a user access token, so don't assume that your deployment identity can call
it. Evaluations can also use Copilot Credits, so estimate the cost before running a large set on every
build.

[Testing](../concepts/testing.md) explains how this fits with your other checks.

## Finish And Check The Deployment

DEPLOY imports the solution, applies the target's values and publishes Dataverse customizations.
**Publishing customizations doesn't publish the agent.** An imported agent
[must be published](https://learn.microsoft.com/en-us/microsoft-copilot-studio/authoring-solutions-import-export#import-the-solution-with-your-agent)
before it can be shared. Do that in Copilot Studio, or run
[`pac copilot publish`](https://learn.microsoft.com/en-us/power-platform/developer/cli/reference/copilot#pac-copilot-publish)
from a [`postDeploy` hook](../usage/writing-hooks.md), where PAC CLI is already signed in to the target.
Test that hook with your deployment identity before relying on it.

Then check the agent in the target:

1. Work through the list of settings for that environment, including user authentication.
2. Start a new conversation in each channel, signed in as an ordinary user.
3. Ask one question that needs each important knowledge source or tool. Confirm that the answer came from
   this environment's data.
4. Ask one question the user isn't allowed to have answered.
5. Confirm that the conversation appears in the target's telemetry.

A new icon can take up to 24 hours to appear, so an old icon alone doesn't mean the deployment failed.
[Environment Analysis](../usage/environment-analysis.md) (**PREVIEW**) compares files and components. It
doesn't assess how an agent behaves.
