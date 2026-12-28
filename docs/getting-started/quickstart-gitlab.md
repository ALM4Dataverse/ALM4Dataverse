# Quickstart: GitLab CI

Take one app from development to test with GitLab CI. You'll use a guided wizard in XrmToolBox, so you
don't write any pipelines yourself. Allow about an hour once
[everything you need is ready](prepare.md).

Using GitHub Actions or Azure DevOps instead? Follow the
[GitHub Actions quickstart](quickstart-github.md) or
[Azure DevOps quickstart](quickstart-azdo.md).

> [!IMPORTANT]
> Use development and test only. Setup can create accounts and give them administrator roles in the
> environments you choose, so check each environment name before you confirm it.

## 1. Open Setup

1. Finish the checklist in [Prepare for your first deployment](prepare.md).
2. In XrmToolBox, open the **Tool Library** and install
   [ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/).
3. Open it from the **Tools** tab. You don't need to connect to Dataverse first.
4. Under **Start a new setup**, choose **GitLab CI** and **New repository**. Use **Existing repository**
   if you already have an empty one.
5. Sign in when asked. Setup reads `GITLAB_TOKEN`, `GL_TOKEN` or `GITLAB_PAT`, or asks the signed-in
   GitLab CLI for the token. For a self-hosted GitLab instance, pass `-GitLabUrl` or set
   `ALM_GITLAB_URL`.

![The tool in XrmToolBox, with choices for the platform, repository and version](images/xrmtoolbox-setup-launcher.png)

Not on Windows, or can't use XrmToolBox? [Run the setup script](../setup/run-setup-script.md). It opens
the same wizard in your browser. If your organization doesn't allow either, use
[GitLab CI manual setup](../setup/gitlab-manual-setup.md).

## 2. Answer The Main Questions

Setup shows a map of steps and tells you which is next. For a first deployment, use these answers and
leave everything marked optional alone, except **Configure solutions**.

| Step | What to choose |
| --- | --- |
| **Select cloud** | Keep **Public cloud**, unless your organization uses a government or national cloud. |
| **Select shared project** | Let setup create a shared GitLab project, or choose an existing project path such as `group/ALM4Dataverse`. The generated jobs clone it into `alm`; your app stays in its own project. |
| **Configure GitLab deployment strategy** | Keep the suggested manual promotion choices. You'll start each deployment yourself. Available approvals depend on your GitLab plan. |
| **Configure Dataverse requirement** | Keep **Yes**. |
| **Choose branches and environments** | Choose **main only**, then add your environments as described next. |
| **Configure solutions** | Add your solutions. Put a solution above any others that depend on it. |

### Add Development And Test

Under `main`, open **DEV**, turn it on and choose your development environment. Then choose **Add a
deployment environment**, select your test environment and give it a short name such as `TEST`.
GitLab development environments use the name `Dev-main`; leave BUILD validation off for now.

![The steps for the development environment: environment, credentials and service account](../setup/screenshots/github-dev-menu.png)

For each one, setup asks for:

- **Credentials.** Let setup create an app registration, or enter the one you were given. Keep
  **Workload Identity Federation**, so there's no password to store. GitLab proves the deployment
  identity with a short-lived OIDC token and a federated credential for the project and environment.
- **Service account.** Enter the licensed account that will own your flows.

If you're asked about BUILD validation, leave it off for now.

![Choosing how the deployment signs in, with workload identity federation recommended](../setup/screenshots/github-authentication-type.png)

> [!WARNING]
> Setup asks before it creates an app registration, project or secret, and creates it as soon as you
> agree. Canceling setup later doesn't remove it.

### Add Your Solutions

Open **Configure solutions**, choose **Add a solution** and pick yours from development. Use the arrows
to put them in order.

![Two solutions in dependency order, with the shared one first](../setup/screenshots/solutions-configuration.png)

## 3. Enter Test's Connections And Values

Skip this if your app has no connection references or environment variables.

After you choose your solutions, setup finds the connections and values they need. In **Choose branches
and environments**, open **Environment values** under `TEST`. An amber warning means something is
missing.

Enter the connection IDs and values you [collected earlier](prepare.md#prepare-connections-for-test).

![Environment values for test, showing which connections and variables are configured or missing](../setup/screenshots/dataverse-runtime-values-editor.png)

You'll see the same item under **DEV**. You need those values before you first run IMPORT, not for this
exercise.

## 4. Preview And Apply

1. Choose **Preview changes**. Nothing changes yet. Check that every environment address is the one you meant.
2. Choose **Apply changes** and confirm.
3. Read the results. If setup opened a merge request, merge it before you continue.

If Apply stops partway, fix the problem it reports and apply again. It doesn't undo what it already
finished.

Check that `.gitlab-ci.yml` and `alm-config.psd1` reached the intended branch, and confirm the
generated jobs use a GitLab runner tag available to your project. The default is `windows`.

### Share The Connections

If your app has connections, do this before you deploy. DEPLOY turns your flows on as the app
registration, so it needs permission to use them.

Sign in to [Power Apps](https://make.powerapps.com) as the service account and select the test
environment. Open each connection, choose **Share**, and add the app registration for test with **Can
use** permission.

## 5. Export Your App

EXPORT copies your solutions from development into the repository.

1. In development, save and publish your changes. EXPORT takes **everything** in your configured
   solutions, including a colleague's unfinished work.
2. In your GitLab project, open **Build > Pipelines**, choose **Run pipeline** on `main`, and add
   variables `ALM_OPERATION=export` and `ALM_COMMIT_MESSAGE=Initial export`. Run the pipeline.
3. Open the project's **Code** page. You should see a `solutions` folder containing your app.

If EXPORT can't write to `main` because the branch requires merge requests, don't remove the
protection. Rerun setup and use
[main and develop](../usage/branching-strategies.md#main-and-develop).

## 6. Check The Build

EXPORT starts **BUILD** automatically for its commit. When it finishes, open **Deploy > Releases** and
find the build release, for example `v1.0.42-main`. Copy that name or the BUILD pipeline ID from
**Build > Pipelines**.

A build is one numbered package. Test and production both get this exact package.

## 7. Deploy To Test

1. In **Build > Pipelines**, run a pipeline on `main` with `ALM_OPERATION=deploy`, `ALM_ENVIRONMENT=TEST`
   and `ALM_BUILD_ID` set to the BUILD pipeline ID. You can also set only `ALM_ENVIRONMENT=TEST` and
   start the generated manual `deploy-test` job in a web pipeline.
2. If setup uses `environment-approval`, GitLab pauses the deployment until an authorized user approves
   it. Otherwise the job runs when you start it.
3. Wait for the job to finish.

> [!NOTE]
> If you chose `environment-approval` in setup, configure protected environment approval rules in
> **Settings > CI/CD > Protected environments**. Without approval rules, manual promotion enforces
> order only.

If it fails, read the first step with an error and look it up in
[troubleshooting](../usage/troubleshooting.md) before you try again.

**Then check that the app works.** Sign in to test as an ordinary user and complete one real task. If
the app sends something to another system, confirm that it arrived there. A green run proves the steps
finished, not that your app works.

You now have a repeatable release. Try it once more: change a label in development, then repeat steps 5
to 7.

## 8. Before You Use It For Real

You chose `main` only because it's the quickest way to learn. It has no review step, and most teams need
one.

1. **Agree how your team will work.** Read [How your team works](../concepts/how-your-team-works.md)
   together. It covers who does what each week, and the few rules that prevent lost work.
2. **Add a review step.** Rerun setup and move your development environment to a `develop` branch, as
   described in [main and develop](../usage/branching-strategies.md#main-and-develop). Then
   [protect `main`](../concepts/source-control.md#protect-the-path-to-production).
3. **Add production.** [Rerun setup](../setup/automated-setup.md#re-running-setup) and add it after
   test, with its own app registration and service account.
   [Prepare its connections](prepare.md#prepare-connections-for-test) too.
4. **Check that somebody must approve.** On GitLab, protected-environment approval rules depend on your
   plan. Without them, ALM4Dataverse's manual promotion enforces job order, not an independent approval.
   See [what each platform enforces](../concepts/approvals-and-releases.md#what-each-platform-enforces).
   Then reject one test deployment, to prove that the approval really stops it.
5. **Plan for a bad release.** An older build isn't a dependable way back. Decide
   [how you'd recover](../concepts/recovery-and-operations.md) before you need to.
6. **Release the build you tested.** Run the deploy pipeline again with production as the target and
   **the same BUILD pipeline ID** you tested.

To add data, plug-ins, web resources or other parts to your release, see
[what a release can carry](../usage/adding-dataverse-components.md).
