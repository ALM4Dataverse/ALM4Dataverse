# ALM-043: Environment variable includes an environment-specific value

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The solution source includes an environment-variable value component or a current value entry for an environment variable definition. Current values are specific to one environment and must never be committed or carried in the solution package.

## Potential impact

A development or test value is deployed to every environment, possibly overwriting the target's correct value. Sensitive values can leak through source control, and production may use the wrong endpoint, key or setting.

## Solution

Remove the environment variable value from the development solution or turn off exporting current values in the advanced solution settings, then export the solution again. In guided setup, open **Choose branches and environments** and set each environment's value, or provide each target value as `DataverseEnvVar_<schema-name>` through the configured environment value source. Alternatively set the value in the platform environment variables or edit `environmentValueSources` in `alm-config.psd1`.

**Verify the fix.** Confirm the solution source no longer contains `environmentvariablevalue.xml` or a current value entry, then run BUILD and confirm `ALM-043` is gone.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings). To fail the
build instead, add `ALM-043` to `warningErrors` as described in
[configuration warnings](../configuration-warnings.md#escalating-warnings-to-errors).
