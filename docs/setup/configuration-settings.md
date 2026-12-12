# Organization and Power Platform settings

Both setup applications provide one optional **Configure organization and Power Platform
settings** step. It manages `organizationSettings`, `orgDbOrgSettings`,
`powerPlatformSettings`, and their `postDeploy` counterparts in `alm-config.psd1`. You do
not have to visit the step before applying; each configured setting appears as a
selectable subitem on the setup map, and **Add setting** starts the picker directly from
that map.

The picker combines a maintained catalog with the settings reported by the
connected DEV environment. The maintained catalog maps the community
OrgDbOrgSettings XML, including its organization-attribute entries, and adds
organization-table columns and newer OrgDbOrgSettings that were validated against
current environments. Entries that current environments reject are excluded; a
setting that still depends on an environment capability, such as Email
Engagement, stays listed and the platform reports its own constraint when it is
applied. At runtime, every writable organization-table column and every setting
reported by DEV are added to the picker. Type to filter the list, then edit the
value before saving. Existing settings can be edited, removed, or moved between
the pre-deployment and post-deployment phases. Power Platform entries are
available to add only when DEV metadata exposes them.

Selecting a configured setting opens a read-only form showing its name and current
value, with a direct Edit action. Remove, typed-value editing and moving the setting
between deployment phases remain available below the field.

Power Platform settings are applied through the Power Platform API. The deployment
identity needs a tenant-scoped Power Platform RBAC role; see
[Assign roles to service principals](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment).

Enter Boolean values as `$true` or `$false`, integer and number values without
quotes, and text values without surrounding quotes. An empty string is valid
when no value is required. Choose **Edit as a PowerShell data value or scriptblock**,
or accept the data-value choice after **Add setting**, to store a typed value or a
scriptblock. Setup parses the text as data and never executes it; scriptblocks receive
`$Context` at deployment time. `$(ENV_VAR)` may be the whole value or part of a
larger value; the environment variable must exist when deployment runs.

Values may contain an environment-variable placeholder as a complete value or
as part of a larger value:

```powershell
organizationSettings = @{
    isemailmonitoringallowed = '$(ALLOW_EMAIL_MONITORING)'
    customValue = 'prefix-$(CUSTOM_SUFFIX)'
}
```

`$(NAME)` is supported. The deployment process
requires every referenced variable to exist. An existing variable whose value
is empty is valid, so the same configuration can be used across environments.
Missing variables fail deployment before the setting is applied.

Use a filtered placeholder to transform the value, for example to URL-encode a
link or make a variable optional:

```powershell
organizationSettings = @{
    yammernetworkpermalink = '$(YAMMER_LINK | url_encode)'
    optionalValue = '$(OPTIONAL_VALUE | default: ''fallback'')'
}
```

The filter syntax uses [DotLiquid](https://github.com/dotliquid/dotliquid)
filters. Multiple filters chain with `|`, such as
`$(NAME | strip | downcase)`. Filter arguments can use nested placeholders or
`env.` variables, for example
`$(NAME | replace: '$(OLD)', '$(NEW)')` or
`$(NAME | append: env.SUFFIX)`. The `replace`, `replace_first` and `remove`
filters use a .NET regular expression for their first argument; escape
metacharacters or pass the value through `env.NAME` when it is literal. A missing
variable still fails unless the chain contains `default`. Only standard DotLiquid
filters are accepted; an unknown filter fails deployment. The filtered value is
inserted literally; it is not expanded again as another placeholder or template.
Prefer `env.NAME` when a nested value may contain the quote character used around
the filter argument.

Use the normal maps for settings applied before deployment and the `postDeploy`
maps for settings applied after the post-deployment hook. Do not put secrets in
`alm-config.psd1`; store them in the provider's environment variables or
secrets facility.

![Organization and Power Platform settings menu](./screenshots/configuration-settings-menu.png)

![Existing setting form and actions](./screenshots/configuration-settings-item-menu.png)

![Searchable organization and Power Platform setting catalog](./screenshots/configuration-settings-catalog.png)
