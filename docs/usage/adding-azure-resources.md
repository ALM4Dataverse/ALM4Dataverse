# Adding Azure Resources

Use Bicep or Terraform to version Azure resources alongside the Dataverse
components that depend on them. ALM4Dataverse validates local modules during
BUILD and deploys configured modules automatically during DEPLOY, before
solution imports. For Dataverse components, see [Adding Dataverse components](adding-dataverse-components.md).

> **Concepts first:** [Plan for partial deployment](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/adjacent/azure-infrastructure/). An Azure write can survive a failed solution import.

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

Add a module through **Advanced > Bicep and Terraform modules** or edit
`alm-config.psd1`. A scope is explicit for every module. Parameter values name
environment variables, not their values. Mark a parameter optional only when
the module declares a default:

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

Required variables fail when absent. An absent optional variable is omitted so
the module default applies; a present empty value is passed through and must
still match the parameter type. Bicep string values are passed literally; for
other types, supply JSON such as `true`, `42`, `[1,2]`, or `{"name":"example"}`.
See the [Bicep parameter reference](../config/alm-config.md#bicep-and-terraform-modules)
for details. Configure
target-specific values as CI variables or secrets. See [GitHub secrets](../config/github-secrets.md)
and [Azure DevOps variable groups](../config/azdo-environment-variable-group.md#secret-values).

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
`.pem` and `.cer`. The [assets reference](../config/alm-config.md#assets) lists the full
set of filtered names and extensions. Other asset files are copied as-is.
Never include variable files, saved plans, credentials, or other secrets in an
asset. Check module folders too: filename filtering is not a substitute for
keeping sensitive files out of the repository and build artifact.

## Build and deploy

BUILD runs Bicep validation and `terraform init -backend=false` plus
`terraform validate`. DEPLOY runs Bicep through Azure CLI and runs Terraform
`init` followed by `apply -auto-approve`. Deployment is not transactional:
resources changed before a later failure remain changed. Review access, state,
locking and approval policy before enabling production deployments.

The same artifact is promoted through environments. The deployment identity
needs the Azure Resource Manager permissions required by the configured scope
in addition to its Dataverse permissions. For GitHub Actions, the federated
application used by OIDC must be able to see the target subscription in its
Azure CLI context and have a suitable role, such as Contributor, at the
subscription or resource-group scope. Environment variables must be available
to BUILD and each deployment target; hooks cannot provide missing values after
validation.

Custom hooks remain available for other application-specific work, but a hook is
not required to deploy configured infrastructure modules. See the [module setup
guide](../setup/infrastructure-modules.md), [configuration reference](../config/alm-config.md#bicep-and-terraform-modules),
[Building releases](building-releases.md), and [Deploying](deploying.md).
