# Advanced Settings

The setup map's **Advanced** step lets you configure:

- The versions of PowerShell modules, PAC CLI, Node.js, Azure CLI, Bicep CLI,
  Terraform and NuGet packages that jobs install. See
  [runtime and dependency versions](runtime-dependencies.md).
- How build versions are numbered, how much export and build work runs in parallel,
  the import timeout, the fallback BUILD validation baseline and the **Package Deployer
  (PREVIEW)** switch. See
  [build, export and deployment tuning](build-export-tuning.md) and
  [Package Deployer preview](build-export-tuning.md#package-deployer-preview).
- **Security assignments**: security role, column security profile and team membership
  rules applied to each environment during deployment. See
  [Configure security assignments](../usage/security-assignments.md).
- **Configuration ownership**: which configuration settings setup keeps unchanged and
  which it does not manage. Preview shows the same report; see
  [configuration ownership](../config/alm-config.md#configuration-ownership).
- **Environment value sources**: read non-sensitive variables from a repository JSON file
  and secrets from Azure Key Vault instead of GitHub, Azure DevOps or GitLab storage. See
  [environment value sources](../usage/environment-value-sources.md).
- **Warning suppressions and error-level warnings**, which list configured suppressions
  (requiring a justification when adding or editing one) and warning IDs promoted to
  BUILD errors in browser or console setup; see
  [suppressing warnings](../config/configuration-warnings.md#suppressing-warnings),
  [escalating warnings to errors](../config/configuration-warnings.md#escalating-warnings-to-errors)
  and the [`alm4d warning` commands](../cli/warning.md).
- **Static analysis**: configure recommended npm ESLint and .NET analyzer checks,
  excluded project folders and ecosystem overrides in a table-and-form editor with
  row actions. Setup never edits project files. See
  [recommended static analysis](static-analysis.md).
- **Configure deployment order**, which manages item `dependsOn` dependencies and named
  hook steps with dependencies. The effective plan is read-only, and defaults stay in
  place unless changed; see
  [configure deployment order](deployment-ordering.md).
- Bicep and Terraform modules packaged and deployed with the application. See
  [infrastructure modules](../usage/adding-azure-resources.md).

GitHub also offers **GitHub OIDC subject format** when workload identity federation (WIF)
is used. Immutable subjects are recommended, but changing this repository-wide setting
can break other applications that trust legacy subjects. Review those applications before
Apply; see [GitHub credentials](../config/github-secrets.md).

GitHub's **Configure GitHub deployment strategy** controls where credentials are stored,
how DEPLOY promotes builds and whether repository variables use an environment prefix.
Approval through GitHub environments requires environment storage; repository-variable
storage falls back to manual gate-tag promotion. Changing storage does not move existing
credentials, so review the branch environments before Apply. See
[approach comparison](../config/github-secrets.md#approach-comparison).

See [Automated Setup](automated-setup.md) for the first-run journey.

## Warning suppressions and error-level warnings

**Advanced > Warning suppressions** shows configured warning suppressions and warnings
promoted to errors in tables with row **Remove** actions. Select a suppression row to
edit its warning ID, scope or justification, or select its **Remove** action to delete it.
Select an error-level warning row to change its warning ID or stop treating it as an
error, or select **Add a warning suppression** or **Add an error-level warning** to
suppress a warning or make a rule fail BUILD as an error. Suppression additions and
edits require a justification. See
[configuration warnings](../config/configuration-warnings.md#suppressing-warnings) and
[escalating warnings to errors](../config/configuration-warnings.md#escalating-warnings-to-errors).

![Warning suppressions and error-level warnings editor](screenshots/warning-suppressions-editor.png)

![Editing or removing a configured warning suppression](screenshots/warning-suppression-actions.png)

![Editing the justification for a warning suppression](screenshots/warning-suppression-edit.png)

![Choosing a warning ID to suppress](screenshots/warning-suppression-add.png)

![Choosing a warning ID to treat as an error](screenshots/warning-error-add.png)

![Removing an error-level warning rule](screenshots/warning-error-actions.png)

## Job runners

The Advanced setup menu also includes **Configure job runners**. It sets the
platform default and optional overrides for build, export, import, and
deployment jobs. GitHub supports hosted or self-hosted labels and optional
container images. Azure DevOps supports hosted images, self-hosted pools,
demands, and optional container images. GitLab uses runner tags and an optional job
image. When `usePackageDeployer` is enabled,
BUILD and DEPLOY jobs must use Windows runners (and PowerShell 7 on `PATH`);
generated GitHub workflows default to `windows-latest` unless you configure an
explicit override there, and generated GitLab jobs use the `windows` tag by default.
Setup warns for non-Windows or unconfirmed BUILD/DEPLOY
runners (ALM-118) and for settings limited by the preview (ALM-119). IMPORT never
uses Package Deployer, skips package generation, and keeps the script deployment
path on its configured runner. Other Package Deployer build or deployment attempts
stop with a clear Windows requirement error.

![GitHub Advanced settings with runner configuration](screenshots/github-advanced-settings.png)

![GitHub runner configuration editor](screenshots/github-runner-configuration.png)

![Azure DevOps Advanced settings with runner configuration](screenshots/azdo-advanced-settings.png)

![Azure DevOps runner configuration editor](screenshots/azdo-runner-configuration.png)

Each platform can define a `default`, then override only selected job scopes in
`jobs`. Supported scopes are `build`, `export`, `import`, and `deployment`. A
missing setting preserves the existing hosted-runner defaults.

From the CLI, [`alm4d runner`](../cli/runner.md) sets one scope at a time. Setup and the CLI write the
`runner` setting in `alm-config.psd1`:

```powershell
runner = @{
    GitHub = @{
        default = @{
            runsOn = @('ubuntu-latest')
        }
        jobs = @{
            deployment = @{
                runsOn = @('self-hosted', 'linux', 'x64', 'dataverse-deployment')
            }
        }
    }
    azDO = @{
        default = @{
            pool = @{
                vmImage = 'windows-2022'
            }
        }
        jobs = @{
            deployment = @{
                pool = @{
                    name = 'Contoso-Production'
                    demands = @('Agent.OS -equals Linux')
                }
            }
        }
    }
    GitLab = @{
        default = @{
            tags = @('windows')
            image = 'mcr.microsoft.com/powershell:latest'
        }
        jobs = @{
            deployment = @{
                tags = @('windows', 'dataverse-deployment')
            }
        }
    }
}
```

GitHub `runsOn` labels must all match the selected self-hosted runner. Azure
DevOps uses either `pool.vmImage` for a Microsoft-hosted agent or `pool.name`
for a self-hosted pool; do not specify both. `pool.demands` restricts which
agents in a self-hosted pool may run the job. GitLab `tags` must match a runner
available to the project; the default is `windows`. GitLab `image` optionally selects
the job image.

GitHub and Azure DevOps also accept an optional `container.image` in a default or job
override. This selects a job container; it does not replace the host runner or
agent pool. The image must be available to the selected platform and runner,
and must include the tools required by the jobs it runs, such as PowerShell,
Git, .NET, Azure CLI, and PAC CLI for the standard ALM4Dataverse workflows.
