# ALM-041: Unmapped HTML web resource

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A solution contains an HTML web resource (`.html` or `.htm` file) in its checked-in
solution source or `customizations.xml`, and no `mappings` entry in the solution
configuration covers it. HTML web resources often contain page source that is edited or
built outside this repository, so without a mapping the source may only exist inside the
exported solution package.

Add a `mappings` entry for the web resource in guided setup (**Configure plug-ins, Code
Apps and web resources**) or `alm-config.psd1`, or remove the resource from the solution
if it is not maintained in this repository. A folder or file mapping whose source or
destination matches the resource name or its folder prefix satisfies the rule.

BUILD reads the configuration and checked-in solution files without connecting to
Dataverse. Setup uses the same rule and also includes these files in its component
mapping candidates.

**Verify the fix.** Check that the packaged HTML and its referenced scripts refer to the same build. Open the resource in a fresh test session.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings). To fail the
build instead, add `ALM-041` to `warningErrors` as described in
[configuration warnings](../configuration-warnings.md#escalating-warnings-to-errors).
