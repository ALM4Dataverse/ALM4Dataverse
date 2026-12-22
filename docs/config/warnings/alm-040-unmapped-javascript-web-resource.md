# ALM-040: Unmapped JavaScript web resource

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A solution contains a JavaScript web resource (`.js`, `.mjs` or `.cjs` file) in its
checked-in solution source or `customizations.xml`, and no `mappings` entry in the
solution configuration covers it. JavaScript web resources often contain source code
that was edited or built outside this repository, so without a mapping the source may
only exist inside the exported solution package.

Add a `mappings` entry for the web resource in guided setup (**Configure plug-ins, Code
Apps and web resources**) or `alm-config.psd1`, or remove the resource from the solution
if it is not maintained in this repository. A folder or file mapping whose source or
destination matches the resource name or its folder prefix satisfies the rule.

BUILD reads the configuration and checked-in solution files without connecting to
Dataverse. Setup uses the same rule and also includes these files in its component
mapping candidates.

**Verify the fix.** Build the JavaScript bundle from a clean checkout. Compare the packaged web resource with the output, then inspect the script loaded by the form.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings). To fail the
build instead, add `ALM-040` to `warningErrors` as described in
[configuration warnings](../configuration-warnings.md#escalating-warnings-to-errors).
