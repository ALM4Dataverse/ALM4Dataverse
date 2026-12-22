# ALM-028: Security assignment targets system-managed team

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A security role, column security profile or team membership rule targets a team marked
`systemManaged = $true`, such as a default business-unit team. Assignments to that team
affect every user in the business unit.

Use a regular owner team or, where supported, an Entra ID group team unless assigning to
every user in the business unit is intended. Confirm the broad effect in guided setup or
edit the rule in `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` alone. See
[security assignments](../../usage/security-assignments.md) for broad-impact guidance.

**Verify the fix.** Check the target team type and business unit. Use a team you manage and verify that membership of the system-managed team was left alone.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
