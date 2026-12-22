# ALM-029: Security assignment Replace mode removes other roles

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A security role rule uses `mode = 'Replace'`. Replace removes every other direct role
for that principal in the selected business unit, including roles you did not list, such
as Basic User.

Confirm the replacement is intentional and include every role that should remain in the
rule. If roles should only be added, change the mode to `Add`. Edit the rule in guided
setup or `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` alone. See
[security assignments](../../usage/security-assignments.md) for replace semantics.

**Verify the fix.** Compare direct roles in the affected business unit before and after a test deployment. Verify unrelated roles survive if you intended an additive change. Check inherited team access separately.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
