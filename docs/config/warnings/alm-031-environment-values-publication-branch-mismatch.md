# ALM-031: Environment values file is on a different branch than publication

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

During setup publication, an environment's repository variables file is configured on a branch other than the branch setup is publishing to. Setup leaves that other file untouched and warns so you can update it separately.

## Potential impact

The branch that receives the setup change and the branch that deployments read are different. The target branch keeps using older values or platform storage, so deployments may continue with stale environment values until you update the file on the configured branch.

## Solution

In guided setup, open **Advanced > Configure environment value sources** and point this environment's variables file to the publication branch, or update the variables file on the configured branch separately. Alternatively edit `environmentValueSources.environments.<name>.variables.file.branch` in `alm-config.psd1`.

**Why BUILD cannot assess this offline:** the publication branch and pull request target come from the live Git platform and the current setup publication operation, not from repository configuration files. BUILD does not perform publication and marks the rule unassessed.

See [environment value sources](../../usage/environment-value-sources.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an accepted warning.

**Verify the fix.** Check which branch will receive the setup change and which branch deployment reads. Verify the published file on the branch actually selected at run time.
