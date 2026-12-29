# Organization And Power Platform Settings

Set the environment-wide switches that are not solution components. Choose them in guided setup or with
the [`alm4d setting`](../cli/setting.md) commands. Deployment applies them at two points, so you can relax
a setting during import and tighten it afterwards.

| Key | Setting type | When applied |
| --- | --- | --- |
| `organizationSettings` | Organization-table columns | At the start of deployment, before the `preDeploy` hook. |
| `orgDbOrgSettings` | OrgDbOrgSettings entries | At the start of deployment, before the `preDeploy` hook. |
| `postDeployOrganizationSettings` | Organization-table columns | After the `postDeploy` hook, as the last deployment work. |
| `postDeployOrgDbOrgSettings` | OrgDbOrgSettings entries | After the `postDeploy` hook, as the last deployment work. |
| `powerPlatformSettings` | Power Platform environment-management settings | At the start of deployment, before the `preDeploy` hook. |
| `postDeployPowerPlatformSettings` | Power Platform environment-management settings | After the `postDeploy` hook, as the last deployment work. |

Setup and the CLI store each choice under the matching key in `alm-config.psd1`. Do not put secrets
there; use the platform's variables, secrets or GitLab environment-scoped project variables.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | A Dataverse or Power Platform setting must be the same after every deployment. |
| Where is it in setup? | **Configure environment settings** |
| Which setting is it? | Six maps, listed above |
| Which command? | [`setting`](../cli/setting.md) |
| What should you know first? | The values apply on every deployment, so a manual change in the environment is overwritten. |

## Configure in guided setup

Open the optional **Configure environment settings** step and choose **Add setting**.

The picker combines a built-in catalog of common organization and OrgDbOrgSettings
entries with the settings reported by the connected DEV environment. Every writable
organization-table column and every setting reported by DEV is included. Entries that
current environments reject are excluded; a setting that depends on an environment
capability, such as Email Engagement, stays listed, and the platform reports its own
constraint when it is applied. Type to filter the list, then edit the value before
saving. Existing settings can be edited, removed, or moved between the pre-deployment
and post-deployment phases. Power Platform entries are available to add only when DEV
metadata exposes them.

Enter Boolean values as `$true` or `$false`, integer and number values without
quotes, and text values without surrounding quotes. An empty string is valid when no
value is required. Choose **Edit as a PowerShell data value or scriptblock**, or accept
the data-value choice after **Add setting**, to store a typed value or a scriptblock.
Setup parses the text as data and never executes it; scriptblocks receive `$Context` at
deployment time.

![Organization and Power Platform settings menu](screenshots/configuration-settings-menu.png)

![Searchable organization and Power Platform setting catalog](screenshots/configuration-settings-catalog.png)

## Configure from the CLI

`--phase` chooses the setting type and when it applies. Leave it out for an organization-table setting
applied before deployment:

```powershell
./alm4d.ps1 setting set IsCustomControlsInCanvasAppsEnabled --value '$true'
./alm4d.ps1 setting set PowerApps_AllowCodeApps --phase power-platform --value '$true'
./alm4d.ps1 setting set IsLockdownOfUnmanagedCustomizationEnabled --phase orgdb --value '$false'
./alm4d.ps1 setting set IsLockdownOfUnmanagedCustomizationEnabled --phase post-deploy-orgdb --value '$true'
```

<details>
<summary>Config file equivalent</summary>

```powershell
organizationSettings = @{
    IsCustomControlsInCanvasAppsEnabled = $true
}

orgDbOrgSettings = @{
    IsLockdownOfUnmanagedCustomizationEnabled = $false
}

postDeployOrgDbOrgSettings = @{
    IsLockdownOfUnmanagedCustomizationEnabled = $true
}

powerPlatformSettings = @{
    PowerApps_AllowCodeApps = $true
}
```

</details>

This example enables Power Apps component framework (PCF) controls in canvas apps,
temporarily allows unmanaged customizations during deployment, then blocks them after
successful deployment, and enables Code Apps. The setting keys and types must match the
target feature's documentation.

## Values and placeholders

Each map is optional. Values can be static PowerShell values, strings containing
`$(ENV_VAR)` or `$(ENV_VAR | filter)` placeholders, or scriptblocks that accept a
`$Context` argument and emit exactly one value. Placeholders may be embedded in a
larger value. The simple `$(ENV_VAR)` form inserts the variable unchanged and fails when
it is missing. The filtered form renders the variable with
[DotLiquid](https://github.com/dotliquid/dotliquid) filters, for example
`$(YAMMER_LINK | url_encode)` or `$(NAME | strip | downcase)`. Filter arguments can
contain nested `$(OTHER)` placeholders or Liquid `env.OTHER` references. A missing
variable still fails unless the filter chain contains `default`, such as
`$(OPTIONAL | default: 'fallback')`. An existing empty variable is accepted by the simple
form and is replaced by `default` in the filtered form.

### Placeholder filters

Filtered placeholders keep the simple token as their first value and add a Liquid
filter chain:

```powershell
organizationSettings = @{
    yammernetworkpermalink = '$(YAMMER_LINK | url_encode)'
    maxuploadfilesize = '$(MAX_UPLOAD_SIZE)'
    customValue = 'prefix-$(NAME | strip | downcase)'
}
```

The standard DotLiquid filters include `url_encode`, `url_decode`, `upcase`,
`downcase`, `strip`, `replace`, `append`, `prepend`, `default` and `base64_encode`.
Filter arguments can use a nested placeholder or an `env.` variable:

```powershell
organizationSettings = @{
    value = '$(NAME | replace: ''-'', ''_'')'
    valueWithSuffix = '$(NAME | append: env.SUFFIX)'
    optionalValue = '$(OPTIONAL | default: ''fallback'')'
}
```

A nested `$(...)` token is expanded before the filter runs. Values are data: an
environment variable whose value contains `$(...)` or `{{ ... }}` is inserted
literally and is not expanded or rendered again. DotLiquid's `replace`,
`replace_first` and `remove` filters treat their first argument as a .NET regular
expression; escape regular-expression metacharacters or use `env.NAME` for such
values. When a nested value is placed inside quotes in the filter chain, it must
not contain the surrounding quote character; prefer `env.NAME` for such values.

The simple form fails deployment when the variable is missing. The filtered form
also fails unless the chain contains `default`, which makes the variable optional
and replaces a missing or empty value. Only standard DotLiquid filters are
accepted; an unknown filter name fails deployment instead of silently doing
nothing. DotLiquid is configured through `nugetDependencies`; the default
downloads version `2.3.260` from nuget.org.

### Scriptblocks

Scriptblocks receive a hashtable with this shape:

```powershell
@{
    HookType = 'preDeploy' # 'postDeploy' for post-deployment maps
    BaseDirectory = $ArtifactsPath
    Config = $solutionsConfig
    ArtifactsPath = $ArtifactsPath
    UseUnmanagedSolutions = $UseUnmanagedSolutions
}
```

`BaseDirectory` and `ArtifactsPath` are the artifact directory paths; `Config` is
the merged configuration hashtable; `UseUnmanagedSolutions` is a Boolean. Power
Platform setting scriptblocks additionally receive `EnvironmentId`, the resolved
environment ID as a string.
Scriptblocks are trusted PowerShell executed in the deployment process; use them to
compute setting values, not as a security boundary. A scriptblock error or invalid
number of output values fails deployment. Updates already applied aren't rolled back.

## Find a setting name

Organization-table setting keys can use the SchemaName casing shown in Microsoft's
reference; deployment converts them to the lowercase logical names required by Dataverse.
OrgDbOrgSettings names keep their documented casing. Microsoft lists organization-table
columns in the [Organization table reference](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/reference/entities/organization)
and describes supported setting updates in [Read and update environment settings](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/organization-table).
Power Platform environment-management settings are sent to the Power Platform API using
the pipeline's authenticated Azure identity.

For OrgDbOrgSettings, setup uses the [community-maintained settings XML](https://github.com/seanmcne/OrgDbOrgSettings/blob/master/mspfedyn_/OrgDbOrgSettings/Solution/WebResources/mspfedyn_/OrgDbOrgSettings/Settings.xml)
as its maintained catalog, maps its organization-attribute entries to
`organizationSettings`, adds newer settings validated against current
environments, and excludes entries that current environments reject. Setup also
supplements the catalog with the writable property set from the DEV environment
at runtime. Use Microsoft's [environment database settings guidance](https://learn.microsoft.com/en-us/power-platform/admin/environment-database-settings)
as an additional reference. The third-party list may not include newer settings;
verify each name and its type against current feature guidance before using it.

Setup reads the current Power Platform environment-management settings from the
DEV environment at runtime; unavailable or unsupported settings are therefore
not fabricated by setup. To discover a name that is not currently returned by
DEV, change the setting manually in the Power Platform admin center (PPAC) and
inspect the request and payload in your browser's developer tools Network tab. See
Microsoft's
[Environment Management Settings API](https://learn.microsoft.com/en-us/rest/api/power-platform/environmentmanagement/environment-management-settings)
and [EnvironmentManagementSetting model reference](https://learn.microsoft.com/en-us/dotnet/api/microsoft.powerplatform.management.models.environmentmanagementsetting?view=power-platform-latest)
and [Power Platform API authentication guidance](https://learn.microsoft.com/en-us/power-platform/admin/programmability-authentication-v2).
Power Platform settings use the Power Platform API and require a tenant-scoped
Power Platform RBAC role for the deployment identity. See the
[service-principal RBAC tutorial](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment).

## Identity and scope

When `AZURE_CLIENT_SECRET` is configured, that service-principal credential is used;
otherwise the Dataverse module's `DefaultAzureCredential` supports workload identity
federation, managed identity, Azure CLI, and other configured Azure identities.

Organization settings are applied by `DEPLOY`, `IMPORT`, and BUILD deployment
validation because all three use the standard deployment script. This can change the
validation environment and must be considered when choosing settings and targets.
