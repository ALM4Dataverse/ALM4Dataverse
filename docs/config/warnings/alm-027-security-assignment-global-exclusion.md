# ALM-027: Security assignments exclude every environment

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

`securityAssignments.excludeEnvironments` contains the `*` pattern. That pattern matches
every target environment, so no security assignment rule ever runs.

Remove the `*` pattern, or narrow the exclusions to the specific environment name or
prefix patterns that should be skipped in guided setup or `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` alone. See
[security assignments](../../usage/security-assignments.md) for the configuration
contract.

**Verify the fix.** Check the exclusions against an actual target name. Confirm that an intended assignment runs in test and remains excluded where required.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
