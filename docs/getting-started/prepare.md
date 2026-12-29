# Prepare For Your First Deployment

Collect these things before you open setup. Most first attempts stop because a permission, a licensed
account or a connection isn't ready, and somebody else often has to provide it.

You'll set up two Dataverse environments: **development**, where you build, and **test**, where
ALM4Dataverse deploys. Leave production until test works.

> [!TIP]
> Choose a small app for your first try, ideally one with no flows. It still proves the whole route,
> and you can skip the [connections](#prepare-connections-for-test) part of this page.

## What You Need

| Have this ready | Who can usually help |
| --- | --- |
| **A development environment** containing your app in an unmanaged solution | You, or a Power Platform administrator |
| **A separate test environment** that nobody would miss if it broke. ALM4Dataverse doesn't create environments | Power Platform administrator |
| **System Administrator access for you** in both, so setup can add users and assign roles | Power Platform administrator |
| **A GitHub, Azure DevOps or GitLab account** that can create a repository, or manage an existing one. See [choose a platform](../setup/platform-limitations.md#choosing-between-github-azure-devops-and-gitlab) | Whoever runs GitHub, Azure DevOps or GitLab for your organization |
| **Permission to create an app registration** in Microsoft Entra ID, or one that somebody has created for each environment | Microsoft Entra administrator |
| **A licensed service account** in each environment. This is a real user account that will own your flows, not your own account and not the app registration | Microsoft 365 or Power Platform administrator |
| **The names of your solutions**, and which ones depend on others | You |
| **XrmToolBox** 1.2026.9.78 or later on a Windows computer, with the .NET 10 runtime and Microsoft Edge WebView2 Runtime. If you can't use it, [run the setup script](../setup/run-setup-script.md) instead | You, or your IT support |

On Azure DevOps, your organization and your Dataverse environments must be in the same Microsoft Entra
tenant. On GitHub, a private repository needs a paid plan, because the generated workflows use GitHub
environments. On GitLab, runner availability and protected-environment approval rules depend on your
GitLab edition and runner setup, and GitLab.com accounts need identity verification before CI jobs can
run. Check [platform pricing and limits](../setup/platform-pricing-and-limits.md) before you
create anything.

### Why Two Accounts?

The **app registration** signs in without a person and does the deployment. The **service account** owns
your flows afterward, because Power Automate needs a licensed user for that. If you use a colleague's
account and they leave, your flows stop. [Identities and access](../concepts/identities-and-access.md)
explains the difference and how much access each one gets.

## Prepare Connections For Test

Skip this if your app has no flows, custom connectors or other connection references.

Your solution carries the connection *reference* but never the connection. If test has no connection to
point at, the first deployment fails.

For each connector your app uses:

1. Sign in to [Power Apps](https://make.powerapps.com) **as the service account** and select the
   **test** environment.
2. Open **Connections** and create the connection. If you can't see it in the menu, look under **More**.
   Use a test mailbox, site or system, because flows are turned on during deployment and will do real work.
3. Open the new connection and copy its ID from the address bar. It's the part after the connector's
   name and before `/details`.
4. Keep the ID with the name of the connection reference it belongs to. Setup asks for both.

After setup creates the app registration, you'll also share each connection with it. The quickstart tells
you when.

Also write down the test value for each environment variable that has no default.

## Words You'll Meet

You don't need to know Git to finish the quickstart, but you'll see these words.

| Word | What it means here |
| --- | --- |
| **Repository** | The folder that holds your app's files and their full history, on GitHub, Azure DevOps or GitLab. |
| **Commit** | One saved set of changes, with a message saying what changed. |
| **Branch** | A named line of commits. `main` is normally the one you release from. |
| **Pull request** | A request to add changes to a branch, so somebody can review them first. |
| **Workflow** (GitHub) or **pipeline** (Azure DevOps or GitLab) | An automated job. ALM4Dataverse creates EXPORT, BUILD, DEPLOY and IMPORT for you. |
| **Environment** | Be careful with this one. A *Dataverse* environment holds your app. A *GitHub* or *GitLab* environment only holds settings and approval rules for a deployment. |
| **Build** | One numbered package made from one commit. The same package goes to test and then production. |

The [glossary](../concepts/glossary.md) has the rest.

## Next Step

Follow **one** quickstart: [GitHub Actions](quickstart-github.md), [Azure DevOps](quickstart-azdo.md)
or [GitLab CI](quickstart-gitlab.md).
To see it first, watch the
[one-minute walkthrough](https://youtu.be/H9ZIdWoJZZ4).
