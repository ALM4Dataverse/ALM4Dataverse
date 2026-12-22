# ALM-031: Environment values file is on another branch

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

During setup publication, an environment's repository variables file is configured on a
branch other than the branch setup is publishing to. Setup leaves that other file
untouched and warns so you can update it separately; otherwise the target branch keeps
using older values or platform storage.

Update the variables file on the configured branch separately, or change the configured
branch to the publication branch in guided setup or `alm-config.psd1`.

**Why BUILD cannot assess this offline:** the publication branch and pull request target
are resolved from the live Git platform and the current setup publication operation, not
stored in repository configuration files. BUILD does not perform publication and marks
the rule unassessed. Guided setup evaluates it while it writes environment variable files
with `PublishBranch`.

See [environment value sources](../../usage/environment-value-sources.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an
accepted warning.

**Verify the fix.** Check which branch will receive the setup change and which branch deployment reads. Verify the published file on the branch actually selected at runtime.
