# ALM-034: Pull-request-required branch blocks direct commits

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

The repository default branch requires pull requests through GitHub branch protection
or rulesets, or Azure DevOps branch policies. EXPORT and deployment commit directly to
the branch they run on, so those operations will be blocked when:

- setup only manages the default branch; or
- the default branch has a DEV environment whose exports commit directly to it.

Add a second branch such as `develop` and use it for DEV and deployment work while
keeping the default branch for releases, or adjust the branch mapping in guided setup.

**Why BUILD cannot assess this offline:** whether the default branch requires pull
requests is a GitHub branch protection/ruleset or Azure DevOps branch policy setting
read through the live platform API, not a repository file. BUILD has no platform
connection and does not guess when that fact is unavailable, so the rule is marked
unassessed.

See [branching strategies](../../usage/branching-strategies.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an
accepted warning.

**Verify the fix.** Export to an integration branch. Confirm that a proposed change can reach the protected branch only through its required review.
