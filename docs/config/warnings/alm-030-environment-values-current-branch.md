# ALM-030: Environment values file points at the current branch

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A repository variables source (`environmentValueSources.variables`) uses repository file mode with no branch set. Leaving the branch blank or omitting it uses the current running branch, which mixes deployment values with the artifact source branches.

## Potential impact

A value change on a branch can invalidate artifact versions and labels, and different branches can resolve different deployment values. A deployment may use values meant for another environment or branch, making deployments harder to trace and reproduce.

## Solution

In guided setup, open **Advanced > Configure environment value sources**, edit the variables source and choose a branch separate from the branches that build artifacts. Alternatively set `environmentValueSources.variables.file.branch` (or the environment override's `variables.file.branch`) in `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` alone. See [environment value sources](../../usage/environment-value-sources.md#variables-sources) for the branch behavior and placeholders.

**Verify the fix.** Compare the selected file on two branches. Confirm that changing the working branch cannot silently substitute development values for the intended release.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
