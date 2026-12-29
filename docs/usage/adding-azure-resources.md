# Adding Azure Resources

Use Bicep or Terraform to version Azure resources alongside the Dataverse
components that depend on them. ALM4Dataverse validates local modules during
BUILD and deploys configured modules automatically during DEPLOY, before
solution imports. For Dataverse components, see [Adding Dataverse components](adding-dataverse-components.md).

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | Your solution depends on Azure resources, such as a function app, that you describe in Bicep or Terraform. |
| Where is it in setup? | **Advanced > Bicep and Terraform modules** |
| Which setting is it? | `modules` |
| Which command? | [`infrastructure-module`](../cli/infrastructure-module.md) |
| What should you know first? | If a later step fails, the Azure change stays. Nothing undoes it. |

## Plan For Partial Deployment

Azure and Dataverse don't share a transaction. Suppose DEPLOY updates a function app and the solution
import then fails. The new function stays, and the old solution is now calling it. Nothing undoes the
Azure change for you.

Design each release so that this state still works:

- **Add before you remove.** Release the new resource, setting or API version first and keep the old one
  working. Remove the old one in a later release, after every target runs the solution that no longer
  needs it.
- **Make a second run safe.** After a failure, fix the cause and
  [deploy again](deploying.md#retry-redeploy-and-recovery). The modules run again, so they must accept
  resources that already exist.
- **Move a module only for a reason.** Modules run before solution import by default, which suits resources
  the solution needs. Use [`dependsOn`](../setup/deployment-ordering.md) for one that needs something from
  the solution first.
- **Look at the effect before approving.** [Environment Analysis](environment-analysis.md) (**PREVIEW**) can
  show what Bicep or Terraform would change. It's information for the approver, not a saved plan that
  DEPLOY then applies.

If a resource has a different owner or is shared by several applications, release it from its own
repository instead. A Dataverse deployment shouldn't be able to change it.

## Plan and develop

Choose the Azure subscription, deployment scope, resource group and permissions
for each target. Develop against a disposable subscription and review changes
through branches and pull requests. See Microsoft's
[Bicep documentation](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/)
and [CLI deployment guide](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/deploy-cli),
or HashiCorp's [Terraform Azure tutorials](https://developer.hashicorp.com/terraform/tutorials/azure-get-started).

Keep local infrastructure files under a repository path such as
`infrastructure/`. Terraform entries must be root configurations, not only
registry module addresses, and must define a protected remote
[backend](https://developer.hashicorp.com/terraform/language/backend) with
locking and separate state for each target. State can contain secrets; never
commit it or package it as an asset.

## Configure a module

Add a module through **Advanced > Bicep and Terraform modules**, with
[`alm4d infrastructure-module`](../cli/infrastructure-module.md), or in `alm-config.psd1`. **Scaffold Bicep
module** and **Scaffold Terraform module** create a starter folder; they refuse one that
already contains files.

![Prompt for a new infrastructure module folder](../setup/screenshots/module-scaffold-folder.png)

```powershell
modules = @(
    @{
        type = 'bicep'
        path = 'infrastructure/main.bicep'
        scope = @{
            type = 'resourceGroup'
            subscriptionId = 'AZURE_SUBSCRIPTION_ID'
            resourceGroup = 'AZURE_RESOURCE_GROUP'
        }
        parameters = @{
            location = @{ env = 'AZURE_LOCATION'; optional = $true }
            environmentName = 'TARGET_ENVIRONMENT'
        }
    }
)
```

- `type` is `bicep` or `terraform`.
- `path` is a repository-local file or folder. Registry and other source references are not
  supported, because DEPLOY uses the files BUILD packaged.
- `scope` is required. `subscriptionId` and `resourceGroup` hold environment-variable names,
  not Azure values, and the variables must be present and non-empty. Management-group and
  location settings are configuration values.
- `parameters` maps each module parameter to the environment variable that supplies it. Mark
  one optional only when the module declares a default.
- `dependsOn` is optional; see [deployment order](../setup/deployment-ordering.md).

Required variables fail when absent. An absent optional variable is omitted so
the module default applies; a present empty value is passed through and must
still match the parameter type. Bicep string values are passed literally; for
other types, supply JSON such as `true`, `42`, `[1,2]`, or `{"name":"example"}`.
See [Bicep parameter types](#bicep-parameter-types). Configure
target-specific values as CI variables or secrets. See [GitHub secrets](../config/github-secrets.md),
[Azure DevOps variable groups](../config/azdo-environment-variable-group.md#secret-values) or
[GitLab variables and secrets](../config/gitlab-variables.md).

The shared dependency installer manages Azure CLI, Bicep CLI and Terraform for
configured modules, and BUILD records the resolved versions in the artifact lock
file. Local module paths are copied into the artifact automatically. Files outside
those paths are not: list each local dependency in `assets`, preserving its
repository-relative location. For example, a Bicep file at
`infrastructure/main.bicep` that references `./shared.bicep` needs
`'infrastructure/shared.bicep'` in `assets`. A Terraform root at
`infrastructure/app` using `../shared` needs `'infrastructure/shared'` in
`assets`. BUILD stages these assets before validation; DEPLOY uses the same layout.

When Terraform modules are configured, BUILD excludes Terraform state files (for example
`terraform.tfstate` and its `.backup` copies) and `.terraform` directories from assets
and automatically packaged data folders, including explicitly listed paths. Assets inside
a Terraform module path also exclude `.git`, `.aws` and `.azure` directories, variable
and plan files such as `terraform.tfvars` and `tfplan`, environment files such as `.env`
and `.npmrc`, credential files and private keys, and certificate files such as `.pfx`,
`.pem` and `.cer`. See [assets](writing-hooks.md#assets) for the full
set of filtered names and extensions. Other asset files are copied as-is.
Never include variable files, saved plans, credentials, or other secrets in an
asset. Check module folders too: filename filtering is not a substitute for
keeping sensitive files out of the repository and build artifact.

### Bicep parameter types

For Bicep, DEPLOY reads parameter types from the compiled template. Environment
values for `string` and `secureString` are literal, including values such as
`true` or `123`. Use JSON for other types: for example, `42` for `int`, `true`
or `false` for `bool`, `[1,2]` for `array`, and `{"name":"example"}` for
`object` or `secureObject`. Nullable non-string parameters also accept JSON
`null`. Invalid values, undeclared parameters, and missing template-required
parameters fail deployment without reporting their values. Secret-bearing
parameter files are access-restricted and removed after deployment. Resolved module
scope and parameter values stay local to deployment or plan-only analysis; hooks receive
the merged configuration with unresolved module declarations and environment-variable
names, and default hook diagnostics redact resolved module values.

### Terraform scope inputs

Terraform modules receive the resolved scope through the reserved
`TF_VAR_alm_scope_type`, `TF_VAR_alm_subscription_id`,
`TF_VAR_alm_resource_group`, `TF_VAR_alm_location`, and
`TF_VAR_alm_management_group_id` inputs. Use the corresponding Terraform
variables when the module needs the declared target; `ARM_SUBSCRIPTION_ID` and
the authenticated `ARM_TENANT_ID` are also set for Azure.
The names `alm_scope_type`, `alm_subscription_id`, `alm_resource_group`,
`alm_location`, and `alm_management_group_id` are reserved and cannot be used
as module parameter names.

### Tool downloads

When infrastructure modules are configured, Bicep and Terraform archives are downloaded
only after their vendor-published SHA-256 digests have been checked. The verified tools
are cached under the runner user's `.alm4dataverse/tools` directory.

## Build and deploy

> [!IMPORTANT]
> DEPLOY runs Terraform with `apply -auto-approve`. Approving a release does not approve a saved Terraform plan. If you must apply the exact reviewed plan, leave that module out of this deployment and use a separate gated infrastructure job. Changes to Azure survive a later failure in Dataverse.

BUILD runs Bicep validation and `terraform init -backend=false` plus
`terraform validate`. DEPLOY runs Bicep through Azure CLI and runs Terraform
`init` followed by `apply -auto-approve`. Deployment is not transactional:
resources changed before a later failure remain changed. Review access, state,
locking and approval policy before enabling production deployments.

The same artifact is promoted through environments. The deployment identity
needs the Azure Resource Manager permissions required by the configured scope
in addition to its Dataverse permissions. For GitHub Actions and GitLab CI, the federated
application used by OIDC must be able to see the target subscription in its
Azure CLI context and have a suitable role, such as Contributor, at the
subscription or resource-group scope. GitLab jobs materialize the job's `ALM_OIDC_TOKEN`
into `AZURE_FEDERATED_TOKEN_FILE`; configure the federated credential for the project
branch. Environment variables must be available
to BUILD and each deployment target; hooks cannot provide missing values after
validation.

Custom hooks remain available for other application-specific work, but a hook is
not required to deploy configured infrastructure modules.
