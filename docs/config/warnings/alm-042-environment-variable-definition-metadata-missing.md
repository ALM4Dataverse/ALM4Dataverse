# ALM-042: Environment variable has no input or validation settings

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A checked-in `environmentvariabledefinition.xml` file has none of the newer environment-variable settings: Required, hint text, Learn more URL, an input control type or validation rules. Older solution exports do not carry these settings, so target validation and entry guidance cannot use them.

## Potential impact

People entering values during deployment get no guidance or validation. Required values can be left blank, invalid values can be accepted, and the deployed application may fail or behave incorrectly because the environment values are incomplete or malformed.

## Solution

Guided setup reports this from the solution source and can only identify the affected definitions; it does not edit solution metadata. Open **Configure solutions** to confirm the solution is selected, then open the environment variable in the maker portal, review the settings under **Advanced**, and export the solution again. Set Required on variables the solution cannot run without, add a hint with an example value, and add a custom validation error message whenever you use length, regular expression or numeric rules. There is no `alm-config.psd1` setting for these options.

`environmentvariabledefinition.xml` can keep `<isrequired>0</isrequired>` from an older export. That value alone does not satisfy this warning because the portal wrote it before the new options existed.

**Verify the fix.** Export the solution again and confirm the definition carries the new settings, then run BUILD and confirm `ALM-042` is gone.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings). To fail the
build instead, add `ALM-042` to `warningErrors` as described in
[configuration warnings](../configuration-warnings.md#escalating-warnings-to-errors).
