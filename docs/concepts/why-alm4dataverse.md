# Why ALM4Dataverse

ALM4Dataverse builds one numbered package from reviewed source and promotes it through your
environments on GitHub Actions, Azure DevOps or GitLab CI. That suits applications with several solutions,
compiled code, configuration data or scripts that must release together. If yours is a single
solution with none of those, you may not need it.

The project's maintainers wrote this comparison. Check the claims that matter to you against [what
it does and what stays with you](responsibilities.md) and a trial on one of your own applications.

## The Short Answer

- **Choose Power Platform Pipelines** if each release is one solution, makers should deploy it from Power Apps,
  and your targets can be Managed Environments.
- **Choose ALM4Dataverse** if a release needs several solutions, code, data or scripts together, or if somebody
  must review the source first. You get this without writing or maintaining pipelines.
- **Build your own** if you need something ALM4Dataverse can't do, and you have people to maintain it for years.

> [!IMPORTANT]
> **Check approvals before you choose a platform.** For GitHub private repositories, GitHub enforces required reviewers only on
> Enterprise Cloud. On Pro or Team, ALM4Dataverse can check that a build passed the previous stage, but nothing stops
> one person from releasing alone. Azure DevOps includes approval checks. On GitLab, protected-environment
> approval rules depend on your edition or plan. See [choosing between
> them](../setup/platform-limitations.md#choosing-between-github-azure-devops-and-gitlab).

## Choose A Route

| What you need | Power Platform Pipelines | ALM4Dataverse | Your own shared pipelines |
| --- | --- | --- | --- |
| **Who starts a release** | Makers, from inside Power Apps | Anyone you allow to run a workflow, pipeline or GitLab job | Whatever you design |
| **What one release carries** | One solution, with its connection references and environment variables | Several solutions in dependency order, plus data, compiled code, scripts and other configured items | Whatever you build |
| **Source review before release** | Separate; the solution comes from the development environment | The package is built from a commit; you configure the pull-request rules | You build the packaging step |
| **Production approval** | Extensions and delegated deployments | Azure DevOps checks, GitHub required reviewers if your plan includes them, or GitLab protected-environment approval rules if your edition includes them | The same platform controls |
| **What makers do differently** | Choose a stage and deploy | Export to Git, then follow [the team's release route](how-your-team-works.md) | Whatever you design |
| **Target requirements** | Managed Environments with premium use rights | No Managed Environments requirement | No Managed Environments requirement |
| **What you maintain** | Pipeline host and permissions | Git platform, identities, hooks and shared-version updates | All of that, and the release code itself |
| **Who supports it** | Microsoft | An open-source project and your team | Your team |

Start with the simplest route that carries everything in your release. Move when a release needs
something that route can't carry, not because the organization is large.

## When Something Simpler Is Enough

**Use [Power Platform Pipelines](https://learn.microsoft.com/en-us/power-platform/alm/pipelines)**
when each release is one solution, its environments are in one tenant and makers should deploy it
themselves. It already promotes the same exported solution through each stage, so it solves the
"which ZIP did we test?" problem. Its extensions can call other automation, but you'd have to build
the part that ties compiled code, data and scripts to the same build. Check the [licensing
difference](../faqs.md#do-i-need-managed-environments-or-premium-power-platform-licenses) before
comparing cost.

**Use manual export and import** for a prototype you're willing to lose. The operator chooses the
file, settings and target each time, and a successful import in the history doesn't show which
source produced the file or whether anybody tested it.

**[Dataverse Git
integration](https://learn.microsoft.com/en-us/power-platform/alm/git-integration/overview)** is
source control, not a release route. ALM4Dataverse has its own EXPORT, which deletes and re-creates
each `solutions/<unique-name>/` folder. Don't let both write to the same folder.

## What ALM4Dataverse Adds

You describe the application in guided setup or with the CLI, and the result is kept in one reviewable
file, `alm-config.psd1`. The shared implementation does the parts that are
tedious to write and easy to get wrong:

- numbers each build, keeps the package unchanged and packages the deployment scripts it was built
  with;
- orders solutions and chooses [install, update or
  upgrade](../usage/deploying.md#deployment-sequence) from the versions in the target;
- applies each target's [connections and values](settings-and-connections.md), then assigns and
  activates processes;
- carries [configuration data and hooks](data-and-migration.md) in the same package;
- records which build last deployed successfully to each environment.

It doesn't write your tests, decide who may approve, provide backups or undo a failed release. If
one of those is the problem you're trying to solve, adopting it won't help until you've assigned
[somebody to own it](principles.md#give-each-control-one-owner).

## What Building Your Own Costs

Importing a solution is one command. A dependable release also needs branch-to-environment mapping,
build numbering, dependency ordering, target settings, process ownership, repeatable data changes
and evidence of what ran. Then somebody has to upgrade all of it as tools and platform features
change.

Before you estimate the work, decide what your implementation must do when:

- a newer build succeeds while an older one is waiting for approval;
- the runner stops during an import that continues in Dataverse;
- somebody runs the same deployment twice;
- the target already has a newer version, or an unfinished upgrade;
- the approved package has expired from storage.

Building your own is reasonable when you need approval behavior, a cloud or a tenant arrangement
that ALM4Dataverse doesn't support, or when you already have a shared implementation that handles
these cases. In that case, a migration needs to save more than it costs. Whichever you choose, keep
one shared implementation. Twenty copied pipelines become twenty codebases, and every fix has to be
made and tested in each.

## When ALM4Dataverse Is The Wrong Choice

Choose something else when:

- makers need to deploy with a button in Power Apps and nobody will look after a Git platform;
- policy requires a vendor support contract;
- nobody on the team can read and debug the PowerShell it runs;
- you use Azure DevOps and its organization is in a different Microsoft Entra tenant from your
  Dataverse environments;
- you depend on a sovereign cloud and can't do the testing yourself. Only the public cloud has been
  [tested end to end](../setup/platform-limitations.md#cloud-selection);
- a control you must have is missing from [the responsibilities page](responsibilities.md) and a
  [hook](../usage/writing-hooks.md) can't supply it.

## Run It Beside Another Route

You don't have to move every application. Simple maker-led apps can stay on Power Platform Pipelines
while others use ALM4Dataverse. Give each solution and target **one release path**. If two routes
can deploy the same solution to production, neither history tells you what's installed, and one can
undo the other's work.

Move one application at a time. Before you turn on the new production deployment, disable the old
trigger and remove the old route's production access. Keep its history for as long as your audit
rules require.

## Run It Across Many Repositories

Each application repository holds its configuration, source, data and hooks, plus small generated
workflow or pipeline files. The release code stays in the shared repository. This keeps a fix in one
place, but it **doesn't reach a pinned application until that application moves its pin**.

- **Name an owner for the shared version.** They review releases, test them and tell application
  teams when to move. Application teams own their configuration, hooks, target values and release
  decisions.
- **Pilot, then roll out.** Test an install, an upgrade and a repeated deployment on one
  representative application. Then [update the others](../usage/updating.md#update-an-application)
  through reviewed changes.
- **Keep a list of every application's pin.** `alm4d version status` reports one repository at a
  time. For a repository that can't move, record why, who owns the exception and when it ends.
- **Use configuration or hooks before a fork.** A fork can hold [organization-wide
  defaults](../config/alm-config.md#advanced-fork-configuration), but you then have to merge every
  upstream release.
- **Count your shared copies on Azure DevOps and GitLab.** Setup imports or clones one into each
  project, and each needs updating.

See [Versioning And Pinning](versioning-and-pinning.md) for how to choose a pin.

### Share A Base Solution

When several applications need the same tables, connector or security roles, don't copy them into
each repository. Give the base solution its own repository and release it as a product:

1. Install a released, managed version in each consuming team's development environment. Consumers
   build on it and never edit it.
2. Record the minimum base version each application needs, and check it before deployment. A
   `preDeploy` hook can do this. ALM4Dataverse orders solutions within one repository, not releases
   across repositories.
3. Deploy the base first, with changes that existing consumers can accept. Test the oldest supported
   consumer against the new base, because production will run that pair between the two releases.
4. Add a replacement column in one release and remove the old one after every consumer has stopped
   using it.

Dataverse won't remove a component while another managed solution depends on it, so one slow team
can block the cleanup. Agree how long the old component will stay before you announce the new one.

## Ship To Customers

ALM4Dataverse assumes you control the environments you deploy to. When customers install your
solution, they choose when to upgrade, and you can't repair their environments by hand. Test an
upgrade from every version you support, make migrations run unattended, and set managed properties
before the first release because they're easier to loosen later than to tighten.

BUILD can produce a [package that a customer
deploys](../usage/package-deployer.md#deploy-a-package-as-a-customer-or-external-recipient) (**PREVIEW**).
It isn't a Microsoft Marketplace submission. For that, follow Microsoft's [Marketplace
package](https://learn.microsoft.com/en-us/power-platform/developer/marketplace/create-package-app)
and certification steps.

## If Maintenance Stops

ALM4Dataverse is MIT-licensed community software without a Microsoft support contract. Look at its
[releases and contributors](https://github.com/ALM4Dataverse/ALM4Dataverse) and decide whether
that's enough. Then reduce what you'd have to solve in a hurry:

- [Create a shared copy you control](../usage/shared-repository.md#create-a-shared-repository) and pin a
  tested version. On GitHub, applications can use the public repository directly, so you might not
  have a copy yet. GitLab applications clone a shared GitLab project, so keep a controlled copy to
  survive a share, fork or pin problem.
- Remember that a copy doesn't include everything. Jobs also install PowerShell modules, the Power
  Platform CLI and, on Azure DevOps, Marketplace extensions. GitLab jobs clone the shared project into
  `alm`; each job installs its own .NET, Python and tool dependencies into the runner user's cache.
- Have somebody practice diagnosing a failed deployment before a real one depends on it.

## How To Leave

Your source, solution packages and history remain usable without ALM4Dataverse. The release behavior
doesn't come with them.

| You keep | You replace |
| --- | --- |
| Git history and unpacked solution source | EXPORT and the build |
| Standard managed and unmanaged solution ZIPs in retained builds | Ordering, upgrades, target settings and process activation |
| Configuration data as JSON files | The import that matches and writes the records |
| Hook scripts | The context and timing they rely on |

Rehearse this once in a disposable environment: take a retained build, import its solutions with
`pac`, and list what's missing from the working app. That list is your real exit cost. When you do
leave, prove the new route twice outside production, then switch over as described in [Run It Beside
Another Route](#run-it-beside-another-route).

## Try It On One Application

Choose an application that includes the difficult part: a second solution, compiled code or a data
change. Follow the [GitHub](../getting-started/quickstart-github.md), [Azure
DevOps](../getting-started/quickstart-azdo.md) or [GitLab CI](../getting-started/quickstart-gitlab.md)
quickstart with a pinned release. Deploy to test, deploy the same build again and practice one
recovery. If that saves less work than your current route costs, keep the current route.
