# Organization and Power Platform settings

Both setup applications provide one optional **Configure organization and Power Platform
settings** step. It manages `organizationSettings`, `orgDbOrgSettings`,
`powerPlatformSettings`, and their `postDeploy` counterparts in `alm-config.psd1`. You do
not have to visit the step before applying; each configured setting appears as a
selectable subitem on the setup map, and **Add setting** starts the picker directly from
that map.

The picker combines a built-in catalog of common organization and OrgDbOrgSettings
entries with the settings reported by the connected DEV environment. Every writable
organization-table column and every setting reported by DEV is included. Entries that
current environments reject are excluded; a setting that depends on an environment
capability, such as Email Engagement, stays listed, and the platform reports its own
constraint when it is applied. Type to filter the list, then edit the value before
saving. Existing settings can be edited, removed, or moved between the pre-deployment
and post-deployment phases. Power Platform entries are available to add only when DEV
metadata exposes them.

Selecting a configured setting opens a read-only form showing its name and current
value, with a direct Edit action. Remove, typed-value editing and moving the setting
between deployment phases remain available below the field.

Power Platform settings are applied through the Power Platform API. The deployment
identity needs a tenant-scoped Power Platform RBAC role; see
[Assign roles to service principals](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment).

Enter Boolean values as `$true` or `$false`, integer and number values without
quotes, and text values without surrounding quotes. An empty string is valid when no
value is required. Choose **Edit as a PowerShell data value or scriptblock**, or accept
the data-value choice after **Add setting**, to store a typed value or a scriptblock.
Setup parses the text as data and never executes it; scriptblocks receive `$Context` at
deployment time.

For example, set a value per environment with an environment-variable placeholder:

```powershell
organizationSettings = @{
    isemailmonitoringallowed = '$(ALLOW_EMAIL_MONITORING)'
}
```

A placeholder such as `$(ENV_VAR)` can be the whole value or part of a larger value. Every
referenced variable must exist when deployment runs. An existing variable whose value is
empty is valid, so the same configuration can be used across environments; a missing
variable fails deployment before the setting is applied.

## Advanced Value Filters

To transform a placeholder value or make a variable optional, add a
[DotLiquid](https://github.com/dotliquid/dotliquid) filter after `|`, for example
`$(YAMMER_LINK | url_encode)` or `$(OPTIONAL_VALUE | default: ''fallback'')`. Filters
can chain with `|`, accept nested placeholders or `env.` variables, and only standard
DotLiquid filters are accepted; an unknown filter fails deployment. The `replace`,
`replace_first` and `remove` filters treat their first argument as a .NET regular
expression. A missing variable still fails unless the chain contains `default`, and the
filtered value is inserted literally without being expanded again. Prefer `env.NAME`
when a nested value may contain the quote character used around a filter argument. See
[organization and Power Platform settings](../config/alm-config.md#organization-and-power-platform-settings)
for the full syntax and supported filters.

Use the normal maps for settings applied before deployment and the `postDeploy`
maps for settings applied after the post-deployment hook. Do not put secrets in
`alm-config.psd1`; store them in the provider's environment variables or
secrets facility.

![Organization and Power Platform settings menu](./screenshots/configuration-settings-menu.png)

![Existing setting form and actions](./screenshots/configuration-settings-item-menu.png)

![Searchable organization and Power Platform setting catalog](./screenshots/configuration-settings-catalog.png)
