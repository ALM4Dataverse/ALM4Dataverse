# ALM-028: Security assignment targets a system team

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A security role, column security profile or team membership rule targets a team marked `systemManaged = $true`, such as a default business-unit team. Assignments to that team affect every user in the business unit.

## Potential impact

The assignment gives roles, profiles or membership to every user in the business unit, not only the people you intended. That can grant broader access than expected and is difficult to undo safely after deployment.

## Solution

In guided setup, open **Advanced > Security assignments** and choose a regular owner team or an Entra ID group team unless every user in the business unit should receive the assignment. Alternatively edit the rule's `principal` in `securityAssignments` in `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` alone. See [security assignments](../../usage/security-assignments.md) for broad-impact guidance.

**Verify the fix.** Check the target team type and business unit. Use a team you manage and verify that the system-managed team's membership was left alone.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
