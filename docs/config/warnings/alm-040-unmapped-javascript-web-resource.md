# ALM-040: JavaScript web resource has no mapped source code

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A solution contains a JavaScript web resource (`.js`, `.mjs` or `.cjs` file) in its checked-in solution source or `customizations.xml`, and no `mappings` entry in the solution configuration covers it. JavaScript web resources often contain source code edited or built outside this repository.

## Potential impact

The JavaScript source may exist only inside the exported solution package. A later export or deploy can overwrite changes made separately, and BUILD cannot reproduce the packaged script from source. Bug fixes can be lost without a clear history.

## Solution

In guided setup, open **Configure plug-ins, Code Apps and web resources** and map the web resource to its source file or folder. To create a new starter, choose **Scaffold web resource project**; setup adds the mapping automatically. Alternatively add a `mappings` entry in `alm-config.psd1`, or remove the resource from the solution if it is not maintained in this repository. A folder or file mapping whose source or destination matches the resource name or its folder prefix satisfies the rule.

BUILD reads the configuration and checked-in solution files without connecting to Dataverse. Guided setup uses the same rule and also includes these files in its component mapping candidates.

**Verify the fix.** Build the JavaScript bundle from a clean checkout. Compare the packaged web resource with the output, then inspect the script loaded by the form.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings). To fail the
build instead, add `ALM-040` to `warningErrors` as described in
[configuration warnings](../configuration-warnings.md#escalating-warnings-to-errors).
