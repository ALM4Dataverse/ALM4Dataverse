# ALM-016: Managed identity environment variable required

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

A managed identity entry uses a single `$(VARIABLE_NAME)` placeholder for its
application or tenant ID. Guided setup lists the variable name that must be set in each
configured development and deployment environment, and identifies the environment
targets it found.

Set each listed variable in the environment value source configured for this repository,
or in the GitHub environment variables or Azure DevOps variable groups used by the
target environments. Reach the same value source at deployment time wherever the
placeholder is resolved.

**Why BUILD cannot assess this offline:** the value is stored in GitHub environment
variables or Azure DevOps variable groups (or another configured live value source), not
in the application repository. Whether a target environment already contains the
variable cannot be determined from checked-in files, so BUILD does not guess and marks
the rule unassessed. Guided setup lists the required variable names from configuration
(and environment names from the current setup state) as a reminder; it does not verify
the stored values.

See [managed identities](../../usage/managed-identities.md) for per-environment setup and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an
accepted warning.

**Verify the fix.** Check the variable in the affected environment, not only in development. Validate that the resolved application or tenant matches that target without printing the value.
