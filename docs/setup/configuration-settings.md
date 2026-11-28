# Organization and Power Platform settings

Both setup applications provide one **Configure organization and Power Platform
settings** step. It manages `organizationSettings`, `orgDbOrgSettings`,
`powerPlatformSettings`, and their `postDeploy` counterparts in `alm-config.psd1`.

The picker combines the maintained organization-table catalog with the settings
reported by the connected DEV environment. Type to filter the list, then edit
the value before saving. Existing settings can be edited, removed, or moved
between the pre-deployment and post-deployment phases. OrgDbOrgSettings entries
come from the maintained community catalog and are supplemented with settings
reported by DEV; Power Platform entries are available to add only when DEV
metadata exposes them.

Enter Boolean values as `$true` or `$false`, integer and number values without
quotes, and text values without surrounding quotes. An empty string is valid
when no value is required. `$(ENV_VAR)` may be the whole value or part of a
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

Use the normal maps for settings applied before deployment and the `postDeploy`
maps for settings applied after the post-deployment hook. Do not put secrets in
`alm-config.psd1`; store them in the provider's environment variables or
secrets facility.

![Organization and Power Platform settings menu](./screenshots/configuration-settings-menu.png)

![Existing setting actions](./screenshots/configuration-settings-item-menu.png)

![Searchable organization and Power Platform setting catalog](./screenshots/configuration-settings-catalog.png)
