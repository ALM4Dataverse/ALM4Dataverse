# Quickstart: GitLab CI

Take one app from development to test with GitLab CI. You'll use a guided wizard in XrmToolBox, so you
don't write any pipelines yourself. Allow about an hour once
[everything you need is ready](prepare.md).

Using GitHub Actions or Azure DevOps instead? Follow the
[GitHub Actions quickstart](quickstart-github.md) or
[Azure DevOps quickstart](quickstart-azdo.md).

> [!IMPORTANT]
> Use development and test only. Setup can create projects, variables, protected environments
> and federated credentials in the resources you choose, so check each environment name before
> you confirm it. Setup does not create Entra applications, Dataverse application users or
> Dataverse roles; prepare those first.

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

Not on Windows, or can't use XrmToolBox? [Run the setup script](../setup/run-setup-script.md). It opens
the same wizard in your browser. If your organization doesn't allow either, use
[GitLab CI manual setup](../setup/gitlab-manual-setup.md).

## 2. Configure The Setup Overview

GitLab guided setup opens an overview with tables for configured branches and solutions and a form
of setup options. Select a row or an action in the table to edit it. For a first deployment, keep
the default **Shared repository** (`ALM4Dataverse/ALM4Dataverse`) unless your team gave you another
GitLab project path, and keep the default **Shared ref**, manual promotion and protected
environments.

![GitLab setup overview with configured branches, solutions and setup options](../setup/screenshots/gitlab-setup-overview.png)

### Add Main, Development And Test

In the **Configured branches** table, choose **Add branch**:

1. Enter `main` as the **Branch name**. The development environment is fixed as `Dev-main`.
2. Choose **Edit deployment environments**, then **Add environment** and enter `TEST`. Keep
   scheduled analysis off for now and finish the environment editor.
3. Leave **BUILD validation** disabled for this quickstart.
4. Choose **Save branch**.

When the branch editor offers **Configure environment variables and credentials**, choose it to
enter the values for `Dev-main` and `TEST`. For each environment, setup shows a credentials form:

- Enter the **Dataverse URL** of the environment and the **Service account UPN** that will own your
  flows. Leave the business unit blank unless your organization uses one.
- Enter the **Entra application (client) ID** and **Entra tenant ID** of an app registration you
  created for this environment, or the one you were given. Prepare the app registration, grant the
  Dataverse `user_impersonation` permission and add a Dataverse application user with the required
  role before setup; see [Prepare application identities](../setup/gitlab-manual-setup.md#1-prepare-application-identities).
- Keep **Workload identity federation** as the authentication method, so there's no password to
  store. GitLab proves the deployment identity with a short-lived OIDC token and a federated
  credential for the project and branch. When you are signed in to the Azure CLI, setup can add
  that federated credential; otherwise add it yourself with the issuer, audience and subject shown
  in the [GitLab variables and secrets reference](../config/gitlab-variables.md#authentication).
- Select **Save credentials** in the form. Nothing is written to GitLab or Entra ID yet; setup does
  that when you apply your changes. If you exit setup first, you'll need to enter the values again.

Setup does not create Entra applications, Dataverse application users or Dataverse roles.

### Add Your Solutions

In the **Solutions in deployment order** table, choose **Add solution** and enter the solution
unique name. Use the table row actions to move a solution above any others that depend on it.
Repeat for each solution you want to release.

> [!WARNING]
> If you create a new GitLab project in setup, it's created as soon as you confirm. Canceling setup
> later doesn't remove it. Variables, environments and federated credentials wait until you apply.

Use **Setup options** to change the shared project or ref, deployment promotion mode, protected
environments, Dataverse requirement or job runner tags. **Advanced settings** opens the shared
editors for runtime dependencies, build and export tuning, configuration settings and the other
optional features.

## 3. Enter Test's Connections And Values

Skip this if your app has no connection references or environment variables.

After you choose your solutions, setup finds the connections and values they need. GitLab guided
setup uses GitLab environment-scoped project variables instead of a dedicated values editor. Add
the connection IDs and values you [collected earlier](prepare.md#prepare-connections-for-test) as
project variables scoped to the `Dev-main` and `TEST` GitLab environments, or with
`alm4d value set --environment TEST ...`. Use the
[GitLab variables checklist](../setup/gitlab-variables.md) for the variable names. You need those
values before your first run of IMPORT, not for this exercise.

## 4. Preview And Apply

1. Choose **Preview changes**. If setup asks, choose the target branch, then choose whether to commit
   directly or open a merge request. Nothing changes yet. Check the list of files, and the GitLab
   variables, environments and federated credentials that setup will write. Select an item to see its
   details; secret values aren't shown. Then choose **Done reviewing**.
2. Choose **Apply changes** and confirm. Setup publishes the way you chose for the preview. To choose
   differently, run **Preview changes** again.
3. Read the results. If setup couldn't add a federated credential, it names the environment and gives
   the values to add yourself. If setup opened a merge request, merge it before you continue.

Setup writes the variables and credentials first, then publishes the files. If a variable can't be
written, fix the problem it reports and choose **Retry**. If publishing fails, run setup again. Setup
doesn't undo what it already finished.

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

> [!NOTE]
> Setup's own commit can start a BUILD before your first export. That run fails with "No exported files were found",
> which is expected. Run EXPORT and use the BUILD that follows it.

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
   and `ALM_BUILD_ID` set to the BUILD pipeline ID. In manual promotion you can also set only
   `ALM_ENVIRONMENT=TEST` and start the generated manual `deploy-test` job in a web pipeline.
   In environment-approval promotion, a web pipeline that supplies `ALM_ENVIRONMENT=TEST` starts
   `deploy-test` and pauses at the protected environment approval rules.
2. If setup uses `environment-approval`, GitLab pauses the deployment until an authorized user approves
   it. Otherwise the job runs when you start it.
3. Wait for the job to finish.

> [!NOTE]
> If you chose `environment-approval` in setup, configure protected environment approval rules in
> **Settings > CI/CD > Protected environments**. Without approval rules, environment promotion starts
> the job without an approval gate. Manual promotion requires you to start the deployment job, and
> also enforces order only; protected environments can add approval to either mode.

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
