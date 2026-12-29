# Builds And Supply Chain

A build turns one reviewed commit into one numbered package. Everything after that depends on it:
approval means something only if the package people tested is the package that reaches production.
The job that builds or deploys it also holds credentials that can change your environments, so
whoever can change what that job runs can often do whatever the job can do.

This page helps you decide what to pin, what to keep, and who may change the automation. For the
operating steps, see [Building Releases](../usage/building-releases.md).

## What A Build Must Guarantee

**Build once, then deploy that package everywhere.** Don't export, compile or repack between test
and production. ALM4Dataverse enforces its part of this: DEPLOY uses the selected BUILD's packages,
hooks, scripts and dependency versions, and only the target's credentials and values change.

It follows that any change to an input needs a new build: a hook, a mapping, a shared default or a
pinned module, as well as a solution. If production needs a one-line hook fix, build it and take it
through test again. Editing the approved package leaves you with something nobody tested.

A build also has to be complete. A deployment hook runs from the package, not from your repository,
so a file it reads but nobody packaged fails in the target, after the deployment has started. List
hook scripts and the files they read [as assets](../usage/writing-hooks.md#register-and-package-it).

Some things must stay out:

| Keep out of the package | Where it belongs |
| --- | --- |
| Secrets, tokens and private signing keys | The Git platform's secret storage or Azure Key Vault |
| Connection IDs, environment-variable values and target URLs | [Each target's settings](settings-and-connections.md) |
| Customer or personal data | Nowhere in source control; package only deliberate reference records |
| Terraform state | Its own protected backend |

BUILD refuses to publish symbolic links and Terraform state. It doesn't scan arbitrary files for
secrets, so review assets and hook output as carefully as code.

## Three Versions, Three Questions

"Which version is in production?" has more than one correct answer. Agree which identifier people
quote in approvals and incident notes.

| Identifier | Example | What it answers |
| --- | --- | --- |
| Solution version | `1.4.0.9` | Which version of this one solution is installed? Dataverse stores it, and DEPLOY compares it with the package. |
| Build version | `2.1.184-main` | Which package is this? One build can contain several solutions at different versions. |
| Run ID or Release tag | `v2.1.184-main` | Which exact package do I select in DEPLOY, and which run produced it? |

**Quote the build version or Release tag, not a solution version.** Two builds can contain the same
solution version while their data, hooks or assets differ. Promote by that explicit identity too:
"latest successful" can mean a different build on Tuesday than it did when test signed off on
Monday.

BUILD does stop two different packages from claiming the same solution version. If its
[version collision guard](../usage/building-releases.md#solution-version-collision-guard) fails,
increment the solution version. Don't delete the claim tag to get past it. Gaps in solution versions
are normal, because a claim stays in place even if the build later fails.

## Evidence That Outlives The Run

Months later, someone may ask what was deployed, who approved it and whether it worked. Pipeline
runs and their artifacts expire, and tags aren't packages: `deployed/PROD` still tells you which
build was deployed after the files are gone.

| Evidence | GitHub | Azure DevOps | GitLab |
| --- | --- | --- | --- |
| Package and Solution Checker report | Release assets until cleanup; Actions artifacts for 90 days | Pipeline artifacts, for as long as retention keeps the run | BUILD job artifacts and release assets, kept according to job artifact retention |
| Deployment receipt and UI test report | Actions artifacts for 30 days | Pipeline artifacts, for as long as retention keeps the run | Job artifacts for 30 days |
| Approval and run logs | Kept under your GitHub retention settings | Kept under your Azure DevOps retention settings | Kept under your GitLab project retention settings |
| Build and deployment identity | Git tags, until someone deletes them | Git tags, until someone deletes them | Git tags, releases and the `deployed/<environment>` pointer, until someone deletes them |

The GitHub periods are what the workflows request; your organization's policy can shorten them.
GitLab job artifacts and releases expire or are removed according to project retention settings.

> [!WARNING]
> **The previous production build isn't protected on GitHub.** Release cleanup keeps the newest ten
> builds per branch by default, plus the build each environment currently points to. Once a newer
> build is deployed, the one it replaced can be deleted as soon as ten newer builds exist on its
> branch. If you'd need it for recovery or as a fixed baseline, raise the limit or copy the package
> somewhere else first. See [Release cleanup](../usage/building-releases.md#github-release-cleanup).
> GitLab retained BUILD artifacts expire by project retention, and DEPLOY reads only the
> `deployed/<environment>` tag metadata so an expired previous artifact does not block a new deploy.

Decide how long you must be able to answer those questions, then set retention or copy the evidence
to match. For each production release, keep:

- the package, its source commit, and the build version or Release tag;
- the reports from the checks you ran, and a note of any you skipped;
- the deployment receipt, and the approval if your platform won't keep it long enough;
- the result of acceptance testing, because a receipt shows that automation finished, not that users
  can do their work.

Don't put secret values or personal data in any of it.

### Before You Approve A Package

Check that the build succeeded with the checks you expect, because Solution Checker and deployment
validation are both optional. Compare its source commit with the changes you reviewed. Then confirm
the package is still there. If it has expired, find a retained copy, or build again and repeat
testing and approval. A rebuild of the same commit is a new package.

ALM4Dataverse doesn't sign packages or publish a provenance attestation. If policy requires proof
that a package wasn't altered, add that step yourself, and store the package's SHA-256 digest
somewhere that the people who can replace the package can't edit. A digest kept beside the package
proves very little.

## Pin What Runs

Without pins, a build can pass on Friday and fail on Monday with no source change. Worse, it can
pass both times and produce something different. **For production, pin everything you can to an exact
version, and update on a schedule.**

| What | How to pin it | Shipped position |
| --- | --- | --- |
| Shared ALM4Dataverse code | A release tag, or a full commit SHA for the strongest pin | You choose. See [versioning and pinning](versioning-and-pinning.md). |
| PAC CLI, PowerShell modules and NuGet libraries | Exact versions in [runtime dependencies](../setup/runtime-dependencies.md) | Exact defaults. Avoid `''` and `'prerelease'`, which float. |
| Azure CLI, Bicep and Terraform | Exact versions in the same place | Exact defaults. |
| Node.js | An exact `nodeVersion` | The default is a major version, so new patches arrive on their own. |
| npm packages | A committed lock file | BUILD requires one for Code Apps and code sites and installs with `npm ci`. Do the same in your own build commands. |
| .NET SDK and NuGet packages for plug-ins | `global.json` and a NuGet lock file | Up to your projects. |
| GitHub actions | A full commit SHA, because tags can move | Third-party actions inside the shared actions are pinned. Pin any you add. |
| Azure DevOps tasks | Major version in YAML | The shared templates do this. Minor updates still arrive. |
| GitLab job images | A digest or explicit tag where your runner policy allows it | Setup pins none; validate the image supplies the tools a job needs. |

BUILD records the versions it resolved in the package's
[dependency lock](../setup/runtime-dependencies.md#the-dependency-lock), and DEPLOY installs those.
So changing a pin affects new builds only. The lock doesn't record the Node.js version, the .NET SDK
or the runner image; if you need them later, print them in a hook and keep the log.

> [!NOTE]
> On GitHub, `CLEANUP-RELEASES.yml` calls the shared cleanup workflow at `main`, even when your
> `ref` is pinned, and it can write to your repository. If that matters to you, change its `uses:`
> line to a reviewed tag or commit. Check it again after re-running setup, which copies the file
> afresh.

### What You Can't Pin

Hosted runner images, Dataverse itself and other cloud services change on their own schedule. Even a
label that names an operating system version, such as `windows-2022`, gets updated software.

When a build breaks with no source change, compare the runner image and tool versions in the log
with the last good run, then install the tool you need explicitly instead of relying on the image.
You don't need to rebuild an already approved release just because the image moved. If image drift
keeps hurting, run jobs in [your own container image](../setup/advanced-settings.md#job-runners)
referenced by digest. You then have to patch it.

### Update On Purpose

A pin that nobody revisits becomes an unpatched vulnerability, and an urgent upgrade across two years
of changes is a bad time to find out what broke. Use Dependabot or Renovate to propose updates as
pull requests, and treat each as a code change: read the release notes, look for new permissions, and
run it through a build and a test deployment. [ALM-117](../config/warnings/alm-117-dependency-update-configuration-missing.md)
warns when a repository has no update configuration for a technology it uses.

Each action, module and package is also one more publisher you trust with your credentials. Before
you add one, ask whether a few lines of script would do.

## Limit What A Job Can Do

Everything a BUILD runs shares its access: hooks, build commands, and any script an npm package runs
while installing. When deployment validation is on, that includes the validation environment's
identity. Assume a bad dependency could use whatever the job holds, then make that as little as
possible.

- **Give each environment its own identity.** A compromised validation build then can't touch
  production. This is the control that matters most; see
  [identities and access](identities-and-access.md).
- **Prefer workload identity federation to client secrets.** The job gets a short-lived token instead
  of a password someone can copy. The trust is tied to a particular GitHub environment, Azure DevOps
  service connection or GitLab project and branch, so review it when you rename or add one.
- **Pass only the secrets a job needs.** GitHub jobs receive only the secrets named in `secrets-json`,
  Azure DevOps jobs only those listed in `secretVariables`, and GitLab jobs only environment-scoped
  project variables and variables visible to that job. Keep those lists short.
- **On Azure DevOps, authorize pipelines one at a time.** Don't open a production
  [service connection](../config/azdo-environment-service-connection.md#pipeline-access) or
  [variable group](../config/azdo-environment-variable-group.md#permissions-and-checks) to every
  pipeline in the project.
- **On GitHub, restrict which branches can use an environment.** The generated workflows declare their
  [token permissions](../config/pipelines.md#workflow-settings-and-permissions) per job. BUILD needs
  `contents: write` to create tags and Releases, and it runs for pushes to every branch, so the token
  alone doesn't separate a feature branch from `main`. Check that
  [your GitHub plan](../setup/github-manual-setup.md#github-licence-limitations) supports environment
  branch rules.
- **On GitLab, limit who can run pipelines and change `.gitlab-ci.yml`.** Protect deployment branches
  and environments. Environment-scoped variables and protected environments keep production values
  away from ordinary branches; project member roles control who can edit CI configuration, variables
  and merge requests.

## Protect Code That Has Deployment Rights

A reviewer who reads the solution diff but skips a two-line hook change has approved code that runs as
the deployment identity. Give these the same protection as production access:

- `alm-config.psd1`, hooks and assets;
- generated workflow and pipeline files;
- the shared repository `ref`, and the shared repository itself if you keep a copy.

**The Git platform enforces this, and you have to turn it on.** Setup generates workflows and
pipelines, but it doesn't add branch protection or required reviewers. At a minimum:

1. Require a pull request with at least one other reviewer on every branch that deploys.
2. Add those paths to `CODEOWNERS` on GitHub, to a path-filtered required reviewer policy on Azure
   DevOps, or to GitLab merge request approval rules, so that someone who understands them has to look.
3. Limit who can move or delete `deployed/*`, `alm4dv/*` and version tags, and who can delete Releases
   or pipeline runs. BUILD and DEPLOY identities still need to write their tags.
4. Keep the right to approve a deployment separate from the right to change what the deployment runs.

In a copy of the shared repository, a change to a branch that applications follow reaches all of them
on their next run. Protect it at least as strictly as your most sensitive application. An approval
gate can't make up for any of this; see [approvals and releases](approvals-and-releases.md).

## Trust The Runner

**Use hosted runners unless you need private network access or tools they can't provide.** Each job
gets a clean machine, so nothing is left behind for the next one.

A self-hosted runner keeps its disk between jobs unless you rebuild it. Credentials, caches, source
and Terraform state from a production deployment can still be there when someone else's feature branch
builds. If you need one:

- use separate runners for production deployment and for ordinary builds, and set them
  [per job type](../setup/advanced-settings.md#job-runners);
- rebuild or clean them between jobs, including temporary folders;
- patch them, because nobody else will.

> [!CAUTION]
> Never run code from an untrusted pull request on a runner, or in a job, that can reach deployment
> credentials. The generated GitHub BUILD has no `pull_request` trigger. GitLab pipelines run from
> pushes or merge-request refs according to the generated branch rules; keep production variables
> environment-scoped and protected. If you add pull request validation, run it without environment
> secrets. See GitHub's
> [secure use reference](https://docs.github.com/en/actions/reference/security/secure-use).
