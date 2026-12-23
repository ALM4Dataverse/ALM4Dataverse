# ALM-044: Settings that need Dataverse are configured while Dataverse is disabled

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The repository sets `requiresDataverse = $false`, but one or more settings that need Dataverse are still configured. The warning lists the configured settings in the order declared by `dataverseDependentModules` in [`alm-config-defaults.psd1`](../../../alm-config-defaults.psd1).

## Potential impact

EXPORT, BUILD and DEPLOY reject the configuration, so no package can be exported, built or deployed until the settings and the Dataverse requirement agree. The repository also says it does not need Dataverse even though it relies on Dataverse components or settings, which can mislead anyone reviewing or maintaining it.

## Solution

In guided setup, open **Configure Dataverse requirement** and set **Requires Dataverse** to **Yes** if this repository needs Dataverse, then review the listed settings. Alternatively edit `alm-config.psd1`: remove the listed settings, or set `requiresDataverse = $true` so the dependency is declared. See [Dataverse requirement](../alm-config.md#dataverse-requirement) for the full behavior.

The default dependent settings are:

- `solutions`
- `d365Apps`
- `data`
- `classicPowerPagesSites`
- `modules`
- `securityAssignments`
- `organizationSettings`, `postDeployOrganizationSettings`, `orgDbOrgSettings`, `postDeployOrgDbOrgSettings`, `powerPlatformSettings` and `postDeployPowerPlatformSettings`

Empty arrays, empty strings and empty setting maps are not configured values and do not trigger the warning. An empty `securityAssignments` map with only the setup defaults (empty rule and exclusion arrays and `maxParallel = 1`) also does not trigger the warning; configured rules, exclusions, overrides or extra properties do. CMR apps, SharePoint PnP template sets, assets and hooks are Dataverse-independent and remain allowed. Mark an individual hook with `skipWhenDataverseDisabled = $true` when it needs Dataverse context and must be skipped.

Guided setup evaluates the warning from the current draft as you edit the repository, and BUILD evaluates it from the merged configuration and shared defaults without a Dataverse connection. The runtime still treats these combinations as validation errors: EXPORT, BUILD and DEPLOY stop with a list of the incompatible settings before making changes.

**Verify the fix.** Reopen the setup step or rebuild and confirm the `ALM-044` warning is gone and the incompatible settings are absent from `alm-config.psd1`, or that `requiresDataverse` is `$true`.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
