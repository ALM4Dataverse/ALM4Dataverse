# ALM-043: Environment variable definition includes current value

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The solution source includes an environment-variable value component or a current
value entry for an environment variable definition. Current values are
environment-specific and must never be committed or carried in the solution package;
they belong to the target environment and are supplied as `DataverseEnvVar_<schema-name>`
platform variables or secrets.

Remove the environment variable value from the solution export or turn off exporting
the current value, then export the solution again. Provide each environment's value
through guided setup, the configured environment value source, or a
`DataverseEnvVar_<schema-name>` value on the runner.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings). To fail the
build instead, add `ALM-043` to `warningErrors` as described in
[configuration warnings](../configuration-warnings.md#escalating-warnings-to-errors).

**Verify the fix.** Confirm the solution source no longer contains
`environmentvariablevalue.xml` or an `EnvironmentVariableValue` entry, then run BUILD
and confirm `ALM-043` is gone.
