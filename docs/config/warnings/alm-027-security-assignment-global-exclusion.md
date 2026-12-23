# ALM-027: Security assignments apply to no environments

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

`securityAssignments.excludeEnvironments` contains the `*` pattern. That pattern matches every target environment, so no security assignment rule ever runs.

## Potential impact

None of the configured security role, column security profile or team membership rules are applied in any environment. Users and teams may be missing required access, and the configuration appears to define security assignments that silently have no effect.

## Solution

In guided setup, open **Advanced > Security assignments** and remove the `*` exclusion or narrow it to the specific environment names or patterns that should be skipped. Alternatively edit `securityAssignments.excludeEnvironments` in `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` alone. See [security assignments](../../usage/security-assignments.md) for the configuration contract.

**Verify the fix.** Check the exclusions against an actual target name. Confirm that an intended assignment runs in a test environment and remains excluded where required.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
