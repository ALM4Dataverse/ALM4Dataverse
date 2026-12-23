# ALM-004: No solution selected for Dataverse deployment

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The repository has no `solutions` entries, and `requiresDataverse` is not `$false` (it defaults to `$true`). The configuration expects Dataverse deployment but no solution is selected to build or deploy.

## Potential impact

BUILD has no solution to package and deployment has nothing to promote. Pipelines may finish with no deployment while appearing successful, or fail later when another step expects a solution. If the repository is not meant to deploy Dataverse solutions, the configuration does not say so.

## Solution

In guided setup, open **Configure solutions** and add the solutions this repository deploys. Alternatively edit `solutions` in `alm-config.psd1`, or set `requiresDataverse = $false` when this repository deliberately deploys no Dataverse solutions.

BUILD evaluates this from `alm-config.psd1` alone, without connecting to Dataverse.

**Verify the fix.** Check the selected branch after adding a solution and confirm the next build contains that solution. If you set `requiresDataverse = $false`, confirm the application runs without Dataverse before changing its requirement.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
