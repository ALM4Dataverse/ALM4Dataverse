# Advanced Guided Setup

## Alternative launch options

If you have reviewed and trust the release, you can run one command instead of
downloading the script first:

<details>
<summary>GitHub Actions</summary>

```powershell
iex ((irm https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-github.ps1).TrimStart((([char]0xFEFF).ToString() + 'ï»¿').ToCharArray()))
```

</details>

<details>
<summary>Azure DevOps</summary>

```powershell
iex ((irm https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-azdo.ps1).TrimStart((([char]0xFEFF).ToString() + 'ï»¿').ToCharArray()))
```

</details>

Released scripts embed their helpers. Scripts downloaded from the source repository
need their adjacent files. For tenant and shared-ref options, see
[setup parameters](../config/pipelines.md#setup-script-parameters).

## Shared repository updates

The shared repository contains the automation used by the application. Setup checks
whether it matches the ref being run. A newly created repository is aligned immediately;
an existing one that matches or is ahead needs no action. Otherwise, choose an offered
update strategy. Failed checks can be retried.

Choose **Fast-forward** when appropriate. **Rebase** preserves divergent work but can
conflict; setup aborts a failed rebase before reporting it. **Reset** force-aligns the
shared repository to the running ref and can discard divergent history. GitHub performs
the selected update at Apply; Azure DevOps performs it immediately so preview uses the
updated templates. Creation of a shared repository also happens before preview.

To receive a pull request for each new upstream release, enable
[upstream release tracking](../usage/updating.md#track-upstream-releases).

## Authentication options

For each DEV or deployment environment, setup selects an application identity and a
licensed service account. These are different identities: the application authenticates
automation, while the service account owns processes. A newly entered or reused
service-account UPN is checked against the
[Microsoft criteria for enabling a user in a Dataverse environment](https://learn.microsoft.com/power-platform/admin/create-users#enable-or-disable-user-accounts):
it must be an enabled Entra ID user with an eligible Dynamics 365 or Power Platform
licence and, if the environment has a security group, a direct member of it. Global and
Power Platform administrators are exempt from the licence and group checks. Setup reads
this from Microsoft Graph and the Power Platform API using your signed-in account. If a
check fails or cannot be made, setup shows the findings and lets you edit the account or
continue with it as entered. The licence check matches service plan names and cannot see
a per-app plan allocated to the environment, so treat it as a warning.

Best practice is a different application identity and a different service account for
each Dataverse environment, so a compromise or licence change in one cannot affect
another. Setup does not block reuse, but it warns as soon as you choose an application
or service account that another environment already uses, offering to choose again or
keep it. The same warning stays on the branch and environment step of the setup menu
and under the environment plan table until each environment has its own identities. It
also warns about any application that authenticates with a client secret, because
workload identity federation (WIF) is strongly recommended. When you choose **Apply
changes** and any warning remains, setup lists them and lets you go back or continue.

Setup can create an application, reuse one, or show instructions to create one manually.
Azure DevOps can also create or reuse a service connection. WIF and client secrets are
alternatives; WIF is recommended. Setup checks permissions before offering app creation
or credential changes. Secret rotation is deferred until Apply, and existing secret
values cannot be retrieved.

When using an existing application, setup checks the application, enterprise application,
Dataverse permission and usable credentials. If there are problems, you can continue,
recheck, or enter another application ID. Follow the manual instructions shown by setup
when necessary. WIF requires the exact issuer and subject for the selected repository
and environment or service connection: do not copy one from another repository.

See the [GitHub app registration and validation reference](../config/github-secrets.md#app-registration-permissions)
or [Azure DevOps service connection reference](../config/azdo-environment-service-connection.md).

## Solutions and Solution Checker

In **Configure solutions**, choose a branch with a DEV environment, add unmanaged
solutions and order them by dependency. Select a solution to move or remove it, or open
its **Advanced settings**. The editor supports managed or unmanaged deployment, a
service-account configuration key, Code App paths and publish method, and per-solution
Solution Checker overrides. Existing mappings and unrelated checker settings are retained.
Code App paths are validated; [component mappings](component-mappings.md) can also
discover and edit them.

The optional **Configure Solution Checker** step edits global checker settings: whether
checking runs, geography, failure threshold, rule set, excluded files, rule overrides and
concurrency. Per-solution settings inherit global values unless overridden. Clear an
override to inherit again; reset global settings to return to shipped defaults.

If you do not review the checker step, setup sets `solutionCheck.enabled` according to
whether BUILD validation is enabled for any branch. Once you review it, setup writes the
values you save. Preview shows the effective checker configuration. See the
[solutions](../config/alm-config.md#solutions) and
[Solution Checker](../config/alm-config.md#solution-check-pac-solution-check)
references for supported values.

## Advanced settings

The setup map's **Advanced** step provides:

- Runtime and dependency version editors; see
  [runtime and dependency versions](runtime-dependencies.md).
- Version base, branch overrides, export and build concurrency, collision guard,
  import timeout and the legacy BUILD validation baseline; see
  [build, export and deployment tuning](build-export-tuning.md).
- **Configuration ownership**, which reports preserved and unsupported keys. Preview
  includes the same report; see
  [configuration ownership](../config/alm-config.md#configuration-ownership).

GitHub also offers **GitHub OIDC subject format** when WIF is used. Immutable subjects
are recommended, but changing this repository-wide setting can break other applications
that trust legacy subjects. Review those applications before Apply; see
[GitHub credentials](../config/github-secrets.md).

GitHub's **Configure GitHub deployment strategy** controls credential storage, DEPLOY
promotion and repository variable prefixes. Environment approval requires environment
storage; repository-variable storage falls back to tag promotion. Changing storage does
not move existing credentials, so review the branch environments before Apply. See
[approach comparison](../config/github-secrets.md#approach-comparison).

## Bicep and Terraform modules

The **Bicep and Terraform modules** step in the Advanced settings menu lets you
maintain the top-level `modules` list in `alm-config.psd1`. Use **Add a module**,
then choose Bicep or Terraform and choose whether the module comes from a repository
path or a module source. Repository paths use the same folder and file browser as
component mappings, including search, breadcrumbs, refresh, and typed-path fallback.
Module sources are entered as the registry or Git source address supported by the
selected module type.

The module editor also provides a nested parameter editor. Add, update, or remove
each exposed module parameter and enter the name of the environment variable that
will provide its value.

Setup validates the declaration but never reads those environment variables. BUILD
and deployment resolve them later, fail when a declared variable is absent, and
accept a variable that is present with an empty value. Keep secrets out of
`alm-config.psd1`.

These options supplement [Automated Setup](automated-setup.md). Most are unnecessary
for a first setup; the linked configuration references explain every supported option.

## Apply a committed config

Use `-ApplyConfig` when `alm-config.psd1` has been reviewed and committed on the default
branch and you want to regenerate workflows or pipelines without the guided editors.
This mode selects existing resources and reads the committed configuration; it does not
create provider resources or offer the settings editors. It packages configured data folders. Add
`-PreviewOnly` to inspect changes without publishing.

<details>
<summary>GitHub Actions</summary>

```powershell
.\setup-github.ps1 -ApplyConfig
```

The **APPLY-CONFIG** workflow opens a pull request. Because GitHub's built-in Actions
token cannot update workflow files, changed workflows are placed in
`replace-github-workflows/`: merge the pull request, replace `.github/workflows` with
that folder, and commit. BUILD fails until this is done. Setup enables the repository
setting that allows Actions to create pull requests. A workstation run with
`-ApplyConfig -Commit` uses your sign-in and opens a pull request. See
[apply configuration](../config/github-secrets.md#apply-configuration).

</details>

<details>
<summary>Azure DevOps</summary>

```powershell
.\setup-azdo.ps1 -ApplyConfig
```

The pipeline pushes an `apply-config` branch and opens a pull request as the project's
Build Service identity. Guided setup grants the required repository permissions;
`-ApplyConfig` does not. If pull-request creation fails, the pipeline fails after pushing
the branch and publishes the generated files as the `apply-config-files` artifact.

</details>

See [setup metadata and branch environments](../config/alm-config.md#setup-metadata-and-branch-environments).

## Provider limitations

- GitHub environment and approval availability depends on your plan; see
  [GitHub plan limitations](github-manual-setup.md#github-licence-limitations).
- Azure DevOps requires the setup account, organization and Dataverse environments to
  use the same Entra tenant. Only commercial Azure Cloud is supported. Generated
  pipelines use Microsoft-hosted `windows-2022` agents; self-hosted agents require
  manual template changes.
