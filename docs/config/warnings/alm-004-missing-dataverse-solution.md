# ALM-004: No solution configured for Dataverse deployment

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The repository has no `solutions` entries, and `requiresDataverse` is not `$false`
(it defaults to `$true`). Guided setup recommends adding at least one solution before
relying on Dataverse deployment.

Add a solution in guided setup or `alm-config.psd1`. When the repository deliberately
deploys no Dataverse solutions, set `requiresDataverse = $false`.

BUILD evaluates this from `alm-config.psd1` alone, without connecting to Dataverse.

**Verify the fix.** Check the selected branch after adding a solution. Confirm the next build contains that solution, or confirm the application genuinely runs without Dataverse before changing its requirement.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
