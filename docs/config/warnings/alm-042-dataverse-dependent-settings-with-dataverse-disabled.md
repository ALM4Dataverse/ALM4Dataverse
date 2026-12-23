# ALM-042: Dataverse-dependent settings with Dataverse disabled

[Configuration warnings](../configuration-warnings.md) | This warning is reported by
BUILD and guided setup.

The repository sets `requiresDataverse = $false`, but one or more settings that need
Dataverse are still configured. The warning lists the configured settings in the order
declared by `dataverseDependentModules` in
[`alm-config-defaults.psd1`](../../../alm-config-defaults.psd1).

The default dependent settings are:

- `solutions`
- `d365Apps`
- `data`
- `classicPowerPagesSites`
- `modules`
- `securityAssignments`
- `organizationSettings`, `postDeployOrganizationSettings`, `orgDbOrgSettings`,
  `postDeployOrgDbOrgSettings`, `powerPlatformSettings` and
  `postDeployPowerPlatformSettings`

Empty arrays, empty strings and empty setting maps are not configured values and do not
trigger the warning. An empty `securityAssignments` map with only the setup defaults
(empty rule and exclusion arrays and `maxParallel = 1`) also does not trigger the
warning; configured rules, exclusions, overrides or extra properties do. CMR apps,
SharePoint PnP template sets, assets and hooks are
Dataverse-independent and remain allowed. Mark an individual hook with
`skipWhenDataverseDisabled = $true` when it needs Dataverse context and must be skipped.

Guided setup evaluates the warning from the current draft as you edit the repository,
and BUILD evaluates it from the merged configuration and shared defaults without a
Dataverse connection. The runtime still treats these combinations as validation errors:
EXPORT, BUILD and DEPLOY stop with a list of the incompatible settings before making
changes.

To fix the warning, remove the listed settings from `alm-config.psd1`, or set
**Requires Dataverse** to **Yes** in
[Configure Dataverse requirement](../../setup/dataverse-requirement.md) or set
`requiresDataverse = $true`. See
[Dataverse requirement](../alm-config.md#dataverse-requirement) for the full behavior.

**Verify the fix.** Reopen the setup step or rebuild and confirm the `ALM-042` warning is
gone and the incompatible settings are absent from `alm-config.psd1`.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
