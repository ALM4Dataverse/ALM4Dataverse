# ALM-029: Security assignment removes other roles

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A security role rule uses `mode = 'Replace'`. Replace removes every other direct role for that principal in the selected business unit, including roles you did not list, such as Basic User.

## Potential impact

Users or teams can lose roles they need after deployment. A supposed additive change can remove existing access across the business unit, including baseline access such as Basic User.

## Solution

In guided setup, open **Advanced > Security assignments**, edit this rule and include every role that must remain, or change the mode to `Add` when roles should only be added. Alternatively edit `mode` and `roles` in `securityAssignments` in `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` alone. See [security assignments](../../usage/security-assignments.md) for replace behavior.

**Verify the fix.** Compare direct roles in the affected business unit before and after a test deployment. Verify unrelated roles survive if you intended an additive change. Check inherited team access separately.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
