# ALM-034: Branch protection blocks direct updates

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

The repository default branch requires pull requests through GitHub branch protection or rulesets, Azure DevOps branch policies or GitLab protected branches. EXPORT and deployment commit directly to the branch they run on, so those operations are blocked when guided setup manages only the default branch, or when the default branch has a DEV environment whose exports commit directly to it.

## Potential impact

Exports and deployments fail when the pipeline tries to commit directly to the protected branch. Development changes cannot reach the protected branch through the current branch layout, so releases stall until the branches are rearranged.

## Solution

In guided setup, open **Choose branches and environments** and add a second branch such as `develop` for DEV and deployment work while keeping the default branch for releases. If the default branch has a DEV environment, move that environment to the second branch. Alternatively edit `branches` in `alm-config.psd1`.

**Why BUILD cannot assess this offline:** whether the default branch requires pull requests is a GitHub branch protection or ruleset setting, an Azure DevOps branch policy or a GitLab protected-branch setting, read through the live platform API rather than a repository file. BUILD has no platform connection and marks the rule unassessed.

See [branching strategies](../../usage/branching-strategies.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an accepted warning.

**Verify the fix.** Export to an integration branch. Confirm that a proposed change can reach the protected branch only through its required review.
