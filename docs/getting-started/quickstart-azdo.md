# Quickstart: Azure DevOps

This is the shortest path from nothing to a first deployment with Azure DevOps. It uses
automated setup and defaults throughout; each step links to the detail if you need it.
For GitHub Actions, use the [GitHub quickstart](quickstart-github.md).

Expect about an hour, most of it answering setup prompts and waiting for the first
EXPORT, BUILD and DEPLOY.

## Before You Start

- An Azure DevOps organization and permission to create or configure a project,
  repositories, pipelines, variable groups and service connections. Creating a project or
  installing extensions can require organization-level permissions. See
  [organization requirements](../setup/azdo-organisation-requirements.md) and
  [platform pricing and runner limits](../setup/platform-pricing-and-limits.md) for
  hosted pipeline capacity.
- A development Dataverse environment and at least one non-production deployment
  environment, with permission to create application users and assign security roles.
- Permission to create an Entra app registration, or an existing app registration you
  can use for each environment. A separate identity for production is recommended.
- A licensed Dataverse user in each environment to own and activate processes (the
  service account). This is separate from the application identity.
- The unique names of the unmanaged solutions in development, in dependency order.
- On Windows, [ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/)
  from the XrmToolBox Tool Library. Alternatively use Windows PowerShell 5.1 or
  PowerShell 7 on Windows, or PowerShell 7 and Git on Linux, with internet access. You
  can also run setup in
  [Azure Cloud Shell](../setup/automated-setup.md#run-in-azure-cloud-shell).

## Choose A Setup Route

Both routes end the same way: the pipelines in `pipelines/` are generated
automatically from `alm-config.psd1` — you never edit them by hand. The difference is who
creates everything else.

| | Automated setup | Manual setup |
| --- | --- | --- |
| Who does the work | One guided wizard, opened in ALM4Dataverse Setup and Dashboard in XrmToolBox or run with the script in PowerShell locally or in Azure Cloud Shell with internet access | You create the project, repositories, connections, groups, environments and approvals yourself, step by step |
| `alm-config.psd1` | Setup writes it from your answers | You write and commit it yourself |
| Pipelines | Generated from `alm-config.psd1` by setup at the end | Generated from `alm-config.psd1` by the APPLY-CONFIG pipeline (or `-ApplyConfig` locally) |
| Choose when | Recommended: use ALM4Dataverse Setup and Dashboard in XrmToolBox on Windows, or run the script on any computer or Azure Cloud Shell | Running PowerShell locally is restricted, or you want to create each resource yourself |

The automated route is the default. Its prerequisites and guided steps are in
[Azure DevOps automated setup](../setup/automated-setup.md); the manual route's
prerequisites and steps are in
[Azure DevOps manual setup](../setup/azdo-manual-setup.md).

New to the vocabulary? The [glossary](../concepts/glossary.md) explains the terms used
below.

> [!IMPORTANT]
> For this exercise, use development and test only. Some creation prompts take
> effect before Preview and survive cancellation. Check [what changes immediately](../setup/automated-setup.md#before-you-start)
> before confirming. Verify which roles the deployment identity will receive.

## 1. Run Setup

On Windows, install
[ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/)
from the XrmToolBox Tool Library and open it from the **Tools** tab. You do not need to
connect to Dataverse first. The tool runs the same guided wizard inside XrmToolBox and can
open the project dashboard for a saved target.

Power Platform ToolBox Desktop support is coming soon while the marketplace listing waits
for approval; see [Run Setup](../setup/automated-setup.md#run-setup) for the side-loading
link and the requirements.

Alternatively, open PowerShell in an empty working folder, download the released setup
script from a reviewed release tag, and read it before running it. Replace `vX.Y.Z` with
the tag you reviewed rather than relying on a moving latest release. This example also
verifies the download against the release's `SHA256SUMS` before running it:

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
$assetName = 'setup-azdo.ps1'
$releaseBase = "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag"
Invoke-WebRequest "$releaseBase/$assetName" -OutFile "./$assetName"
Invoke-WebRequest "$releaseBase/SHA256SUMS" -OutFile './SHA256SUMS'
$expectedHash = (Get-Content './SHA256SUMS' | Where-Object { $_ -match "  $([regex]::Escape($assetName))$" } | Select-Object -First 1) -replace '  .*$', ''
if ((Get-FileHash "./$assetName" -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedHash) {
    throw "SHA256SUMS verification failed for $assetName."
}
.\setup-azdo.ps1
```

The script opens a guided wizard in your browser. Pass `-Console` to use the console menu
instead. In Azure Cloud Shell, setup prints the port to expose through the **Web preview**
menu and the wizard opens in the new tab.

You can also run setup in [Azure Cloud Shell](../setup/automated-setup.md#run-in-azure-cloud-shell);
choose PowerShell and download and run the script as described there.

Follow the [guided setup steps](../setup/automated-setup.md#guided-setup). For a first
deployment, keep the ALM4Dataverse Azure DevOps extension enabled. The extension is
required for workload identity federation (WIF), which lets Azure DevOps sign in to Entra
without storing a client secret and is the recommended authentication choice. Choose your
solutions in dependency order, your test environment first, and skip BUILD validation for
now; you can enable it later (see
[BUILD validation](../usage/building-releases.md#build-validation)). At the end, setup
lists what it changed. If it opened pull requests, review and complete them before
continuing.

Check that the generated files have reached the intended branch. Save and publish your maker changes. Coordinate with anyone else using development: EXPORT captures all configured solutions.

## 2. Export Your Solutions

This exercise uses a writable `main`. EXPORT pushes directly, without a pull request.
If `main` already requires review, use [the integration branch pattern](../usage/branching-strategies.md#main-and-develop) instead. Export to `develop`, review the diff and merge into `main` before following the deployment steps. Don't disable branch protection.

In your project, open **Pipelines**, select **EXPORT**, choose **Run pipeline** on
`main` and enter a commit message such as `Initial export`.

EXPORT copies the solutions from development into `solutions/` and commits them. Inspect the commit and check the solution changes. If nothing changed, there may be no new build. See
[exporting changes](../usage/exporting-changes.md).

## 3. Check The Build

EXPORT's commit triggers **BUILD**. A successful BUILD publishes a pipeline artifact
numbered with the build version, for example `1.0.42-main`. That package is what every
environment will receive, unchanged.

If BUILD fails, open the failing step and look it up in
[troubleshooting](../usage/troubleshooting.md).

## 4. Deploy To Test

With the default resource trigger, a successful BUILD on `main` starts **DEPLOY-main**. Each deployment stage waits for
approval from the `<environment> deployment approvers` team that setup created, which
initially contains only you. Approve the stage, then open the application in your test
environment and check that it works.

To deploy a different build, run DEPLOY-main manually and pick the build under
**Resources**; see [deploying](../usage/deploying.md).

Record the deployed build and solution version. As a test user, complete one business task, such as closing a case. Confirm that the notification reaches the **test** mailbox exactly once. If the run failed, [check what completed before retrying](../usage/troubleshooting.md#solution-import-upgrade-or-process-activation).

## 5. Add Production

First decide [who must review changes](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/branches-and-reviews/).
If approval must precede entry to `main`, move routine exports to an integration branch,
protect `main` and rehearse a reviewed merge. Require checks on the intended commit.
Keep control of the release rules separate from production approval. Prove a rejected
approval stops a test deployment before relying on that control in production.

When test deployments are working:

1. [Re-run setup for your existing repository](../setup/automated-setup.md#re-running-setup)
   and add your production environment. Use a separate application
   identity for production.
2. Check the approval and exclusive lock on the production `Environment-<name>` variable group. Replace the initial approver membership with the agreed production approvers and check the rules for self-approval.
3. For an existing run that already includes production, review its build identity before approving. If production was added later, run the regenerated **DEPLOY-main** manually and select the exact tested BUILD run under **Resources**. Confirm the selected package is still eligible for the new target.

## Next Steps

- Understand what ALM4Dataverse does and doesn't do for you:
  [responsibilities and limits](../concepts/responsibilities.md).
- Learn what each file in your repository is for:
  [application repository layout](../concepts/application-repository.md).
- Keep project analyzers aligned with the recommended baseline:
  [recommended static analysis](../concepts/static-analysis.md).
- Supply connection references, environment-variable values and secrets per target:
  [Azure DevOps variable groups](../config/azdo-environment-variable-group.md).
- Choose how branches map to environments:
  [branching strategies](../usage/branching-strategies.md).
- Add configuration data, plug-ins, web resources or Code Apps:
  [writing hooks](../usage/writing-hooks.md) and
  [adding Dataverse components](../usage/adding-dataverse-components.md).
