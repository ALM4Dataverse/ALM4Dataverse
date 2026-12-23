# ALM-042: Environment variable definition missing validation metadata

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A checked-in `environmentvariabledefinition.xml` file has none of the newer
environment-variable metadata: Required, hint text, Learn more URL, an input control
type or validation rules. Older solution exports do not carry these settings, so
target validation and input guidance cannot use them.

Open the environment variable in the maker portal, review the settings under
**Advanced**, and export the solution again. At minimum set Required on variables the
solution cannot run without, add a hint that shows an example value, and add a custom
validation error message whenever you use length, regular expression or numeric rules.

`environmentvariabledefinition.xml` can keep `<isrequired>0</isrequired>` from an older
export. That value alone does not satisfy this warning because the portal wrote it
before the new options existed.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings). To fail the
build instead, add `ALM-042` to `warningErrors` as described in
[configuration warnings](../configuration-warnings.md#escalating-warnings-to-errors).

**Verify the fix.** Export the solution again and confirm the definition carries the
new metadata elements, then run BUILD and confirm `ALM-042` is gone.
