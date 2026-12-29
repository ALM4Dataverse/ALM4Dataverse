# Project Dashboard (PREVIEW)

> [!WARNING]
> **PREVIEW:** The project dashboard is a preview feature. Reports and approvals may be
> incomplete or incorrect. Verify important information on the platform before acting
> on it. See [Preview And Experimental Features](../usage/preview-features.md) for all
> preview capabilities and their limits.

Open the dashboard in
[ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/)
from XrmToolBox: choose **Dashboard** beside a saved target, or select an existing folder
or repository and choose **Open dashboard**. A remote repository opens directly; with a
local folder, choose the existing repository to show. The dashboard opens in the same
XrmToolBox tab.

**Power Platform ToolBox Desktop is coming soon.** The same **ALM4Dataverse Setup and
Dashboard** tool is waiting for marketplace approval. Until it is approved, you can
[sideload it into Power Platform ToolBox](https://alm4dataverse.github.io/alm4dataverse-toolbox/stable/power-platform-toolbox-sideload/).

You can also open the dashboard from guided setup after signing in and selecting an
application repository: choose **PREVIEW: Show project dashboard** from the setup menu.
To open it directly, run the platform setup script with `-Dashboard`, for example
`.\setup-github.ps1 -Dashboard`, `.\setup-azdo.ps1 -Dashboard` or
`.\setup-gitlab.ps1 -Dashboard`. The dashboard uses the
browser setup by default; add `-Console` to use the terminal view.

The dashboard reads the configured branches in the repository's `alm-config.psd1` and
shows their commit summaries, configured environments, running jobs, recent successful
deployments, later failures and pending deployment approvals. Each branch is shown as an
operations lane: recent commits, the development environment, then deployment
environments in promotion order, with active jobs beside the environment they affect.
The board uses the full browser width so wide screens can show every environment without
squeezing the cards.

## Configuration warnings and errors

When the repository configuration has active findings from the shared configuration
warning catalogue, the dashboard shows a warning bar above the branch board with the number
of warnings and errors. Warnings promoted to errors through `warningErrors` make the bar
red and are counted separately from advisory warnings. Suppressed findings and live-only
rules that cannot be assessed from repository files are not counted.

Choose **Review warnings and errors** from the bar to open the configuration warnings
review in guided setup. It lists each finding's severity, warning ID, message and the
setup step that edits it. Select a row to open its actions: **Open setup step** jumps into
that part of setup, **Suppress warning** hides an accepted warning, and **Done** returns
to the table. The row's secondary **Suppress** action opens the same suppression prompt
directly from the table. Choose whether to suppress the warning only for the affected
solution (the default) or everywhere (`global`), then enter a non-empty justification. The
finding disappears from the review and the dashboard bar updates. If a warning has no
solution scope, its suppression applies globally without a scope choice. Suppressing an
error-level warning first asks you to stop treating it as an error by removing its
`warningErrors` rule; the suppression is kept in your setup changes and is written when
you preview or apply, so cancelling setup leaves `alm-config.psd1` unchanged. Closing the
review with **Done** returns to the dashboard. When the selected ALM4Dataverse version does not
support configuration warning suppressions, the review still lists findings and setup steps
but omits the suppression actions. The review is available when the dashboard is opened
from guided setup. A direct `-Dashboard` launch remains read-only and reports that guided
setup is needed. The console dashboard shows the same bar as a summary above the branch
list and offers **Review warnings and errors** in its menu.

See [configuration warnings](../config/configuration-warnings.md) for the rule catalogue,
suppressions and error-level rules.

![Configuration warnings review listing severity, rule, finding and setup step with edit and suppress actions](screenshots/dashboard-warning-review.png)

![Suppression scope prompt opened from the warnings table](screenshots/dashboard-warning-suppress.png)

## Actions

Open the dashboard **from guided setup** for the actions below. A direct `-Dashboard` launch is read-only. Confirm the target and build in the underlying run before acting.

- **Configuration warnings and errors:** **Review warnings and errors** opens the warning
  review for the repository configuration and lets you jump into the setup step for a
  finding. See [configuration warnings and errors](#configuration-warnings-and-errors).
- **Development environments:** confirmed EXPORT and IMPORT actions dispatch the
  configured platform pipeline. EXPORT opens a dialog for its commit message. IMPORT opens
  a dialog with the branch commits and defaults to the most recent commit.
- **Pending deployments:** approve after confirmation when the dashboard can uniquely
  identify the run and environment. Ambiguous Azure DevOps approvals remain unmapped
  rather than being attached to the wrong deployment.
- **Compare:** development and deployment environment cards offer a read-only **Compare**
  action that starts the configured `COMPARE` workflow or pipeline for that branch and
  environment. Environment Analysis is a **PREVIEW** feature: it never deploys and may
  report incomplete or incorrect results. A **Daily** marker shows when that environment is included
  in scheduled analysis. The **Last** label shows the most recent analysis run; open a failed run to distinguish confirmed drift from an execution failure. Deployment-impact risks alone don't fail the run. A missing report isn't evidence of a clean environment.
- **View by:** switch the board from **Environment** to **Release**. Release view shows
  one row per build and one column per deployment environment, so you can see which
  environments have that build, which are waiting for approval, and which still run an
  earlier build. Older builds are kept when they are an environment's last attempted
  build. Builds omitted from the compact view appear as expandable groups in their
  chronological position; select a group to reveal its builds. A build that was deployed
  before but is no longer current stays marked **Deployed** and says which newer build
  superseded it. Pending cells can be approved, and cells on another build can deploy
  that build again. [Redeployment is not rollback](../usage/deploying.md#retry-redeploy-and-recovery).

When the dashboard is opened from the setup menu, every branch and environment has a
settings button that opens the matching branch and environment editor in guided setup.
Dashboard refreshes and actions keep the
current board visible and show progress in a stable status line rather than covering or
shifting the page. Choose **Refresh dashboard** to reload platform state or **Return to
setup** to continue.

Opening the Azure DevOps or GitLab dashboard directly reads an existing repository without
installing extensions or updating the shared workflow repository.

For a disconnected preview, run `.\setup-github.ps1 -DashboardDemo`; it shows a realistic
`main`, `develop` and `hotfix` board without signing in or contacting a repository.

Direct remote HTTP access with `-AllowRemoteConnections` is disabled because it would
expose the setup token without encryption. Use Azure Cloud Shell Web preview or VS Code
port forwarding for access from another machine; these keep the local listener behind the
platform's authenticated encrypted tunnel.

![PREVIEW project dashboard showing the configuration warning bar, branch, commit and environment status](screenshots/github-dashboard.png)

![Release coverage showing each build against the branch's deployment environments](screenshots/github-dashboard-builds.png)

For setting up an application repository, see [Automated Setup](automated-setup.md).
