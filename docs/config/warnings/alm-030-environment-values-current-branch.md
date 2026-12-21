# ALM-030: Environment values file uses the current branch

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A repository variables source (`environmentValueSources.variables`) uses repository file
mode with no branch set. Leaving the branch blank or omitting it uses the current
running branch, which mixes deployment values with the artifact source branches; a value
change can invalidate artifact versions and labels.

Set `environmentValueSources.variables.file.branch` (or the environment override's
`variables.file.branch`) to a branch separate from the branches that build artifacts, in
guided setup or `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` alone. See
[environment value sources](../../usage/environment-value-sources.md#variables-sources)
for the branch behavior and placeholders.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
