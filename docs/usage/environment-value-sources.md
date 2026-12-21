# Environment value sources

GitHub or Azure DevOps variables and secrets are the recommended default for per-environment
values. You can instead read variables from a repository JSON file and secrets from
Azure Key Vault, separately for variables and secrets, globally for every environment
and with optional per-environment overrides. This page is the behaviour contract —
sources, precedence, reserved names and runtime loading. For the editor screens, see
[Environment Value Sources](../setup/environment-value-sources.md) in guided setup; for
the commands, see [`alm4d value-source`](../cli/value-source.md).

> **Concepts first:** where a value lives decides who can change it, how that change is
> reviewed, and how it rotates. See
> [Environment-specific settings, values and secrets](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/settings-and-secrets/)
> in the Enterprise ALM guide before choosing a source.

## Variables Sources

Choose between GitHub or Azure DevOps variables (default) and a repository JSON file. Guided
setup defaults to the repository default branch and recommends storing
deployment values on a branch separate from the branches that build artifacts; choosing
the current branch shows warning `ALM-030` because changing values there can invalidate
artifact versions and labels. See
[configuration warnings](../config/configuration-warnings.md).


Choosing the branch shows the recommended separate-branch option and marks the current
branch as not recommended:


```powershell
environmentValueSources = @{
    variables = @{
        mode = 'repository'
        file = @{
            path = 'environments/{environment}.values.json'
            branch = 'main'
        }
    }
}
```

- `mode`: `'provider'` (default) or `'repository'`.
- `file.path`: repository-relative JSON file containing a flat object of runtime variable
  names to string, number, or boolean values. Store only non-sensitive values here.
- `file.branch`: branch in the same application repository. Store per-environment values on
  a branch separate from the branches that build artifacts so changing a value does not
  invalidate artifact versions or labels. Leaving it blank uses the current running branch;
  that mode is not recommended and setup warns when you choose it.
- `{environment}` (raw name) and `{environmentPrefix}` (uppercased with hyphens, for
  example `TEST-MAIN`) are expanded in `path` and `branch`.
- JSON keys may carry the environment prefix (`TEST_MAIN_DATAVERSE_URL` for `TEST-main`);
  prefixed keys take precedence over unprefixed keys. Multiple environments can share one
  file; setup writes environment-prefixed keys for each environment in a shared file.
- Pipeline credential and control names such as `ALM_*`, `AZURE_*`, `ARM_*`, `GITHUB_*`,
  `RUNNER_*`, `PATH` or `PSModulePath` are reserved and are rejected from value sources.
  Example:

```json
{
  "DATAVERSE_URL": "https://example-test.crm.dynamics.com",
  "TEST_MAIN_DataverseEnvVar_contoso_APIEndpoint": "https://api.test.example.com"
}
```

Setup updates repository variables files during Apply. Changes follow the normal direct
commit or pull-request publication choice. If a file names a different branch than the
publication branch, setup warns and leaves that branch untouched and keeps GitHub or Azure
DevOps values for that environment rather than deleting them. For a pull-request
publication, GitHub or Azure DevOps variables and secrets remain in place until the pull
request is merged so the target branch continues to work with its current configuration. When setup opens a pull request, the
completion action list shows merging it as a **TODO for you** item with a link to the pull
request.

## Azure Key Vault Secrets

Choose between GitHub or Azure DevOps secrets (default) and Azure Key Vault, with a secret-name
convention and optional per-variable mappings.


```powershell
environmentValueSources = @{
    secrets = @{
        mode = 'keyVault'
        keyVault = @{
            name = 'contoso-{environmentPrefix}-kv'
            convention = @{
                enabled = $true
                template = '{environmentPrefix}-{name}'
                unprefixedFallback = $true
            }
            secrets = @{
                'DataverseEnvVar_contoso_ApiKey' = '{environmentPrefix}-custom-api-key'
                'UnwantedSecret' = $false
            }
        }
    }
}
```

- `keyVault.name` supports `{environment}` and `{environmentPrefix}`. A single shared vault
  works because environment-prefixed secret names separate environments, or use a
  per-environment vault name template.
- `convention.enabled` (default `$true`) loads vault secrets by name pattern. When it is
  disabled, only explicit mappings are loaded and the unprefixed fallback is not used.
- `convention.template` defaults to `{environmentPrefix}-{name}` and must contain `{name}`
  exactly once. Placeholders: `{environment}`, `{environmentPrefix}`, and `{name}` (runtime
  variable name with underscores replaced by hyphens).
- `convention.unprefixedFallback` (default `$true`) also loads unprefixed `{name}` secrets
  as lower-priority fallbacks. Environment-prefixed matches win.
- `keyVault.secrets` optionally maps a runtime variable to a vault secret name template or
  `$false` to exclude it from convention loading. Explicit mappings take precedence over
  convention matches. Placeholders are expanded per variable. Runtime names owned by
  pipeline credentials or control variables are reserved and rejected; a variable marked
  `$false` keeps any existing GitHub or Azure DevOps secret during setup Apply because no
  vault secret replaces it. GitHub or Azure DevOps variables and secrets are also kept
  when setup publishes through a pull request, until the pull request is merged.
- Setup writes sensitive Dataverse values it manages using the configured vault name,
  convention template, and explicit mappings; reading or writing a value with the
  convention disabled requires an explicit mapping for that runtime variable.
- The pipeline identity needs **Key Vault Secrets User** (or equivalent data-plane read
  access) on the vault. Platform authentication credentials stay in GitHub or Azure DevOps
  storage so Azure login can run before Key Vault secrets are read. Setup acquires Key Vault
  tokens for the cloud's Key Vault resource audience (`https://vault.azure.net` for the public
  cloud) while addressing the configured vault for REST calls. Secret values loaded from
  Key Vault must be single-line so they can be masked safely in build logs.

In guided setup you can pick a vault from the signed-in Azure CLI session (or enter
its name manually) and edit each mapping: use the convention, pick a secret, enter a
name or template, or disable the variable. See the
[setup guide](../setup/environment-value-sources.md).


## Per-Environment Overrides

Global defaults apply to every environment. Override only what differs for an environment:

```powershell
environmentValueSources = @{
    variables = @{
        mode = 'repository'
        file = @{ path = 'environments/{environment}.values.json' }
    }
    secrets = @{
        mode = 'keyVault'
        keyVault = @{ name = 'contoso-alm-kv' }
    }
    environments = @{
        DEV = @{
            variables = @{ mode = 'provider' }
        }
        'TEST-main' = @{
            variables = @{
                mode = 'repository'
                file = @{ path = 'environments/TEST.values.json'; branch = 'env-config' }
            }
            secrets = @{
                mode = 'keyVault'
                keyVault = @{
                    name = 'contoso-test-kv'
                    convention = @{
                        template = '{environmentPrefix}-{name}'
                        unprefixedFallback = $false
                    }
                }
            }
        }
    }
}
```

Missing values inside an override inherit the global default.

## Runtime Loading

Shared workflows and pipelines load configured values at the start of each job: variables
files before authentication validation, and Key Vault secrets after Azure login with values
masked in logs. Environment Analysis uses the same values so its comparison sees the
configured target values without including them in the report.

## Limitations

- The variables file must live in the application repository (optionally on another
  branch). Reading from a different repository is not currently supported.
- Platform authentication secrets such as `AZURE_CLIENT_SECRET` continue to use GitHub or
  Azure DevOps storage so Azure login can run before Key Vault secrets are loaded.

## Configure in guided setup

The editor screens are in [Environment Value Sources](../setup/environment-value-sources.md);
the same settings are available from [`alm4d value-source`](../cli/value-source.md) commands.
