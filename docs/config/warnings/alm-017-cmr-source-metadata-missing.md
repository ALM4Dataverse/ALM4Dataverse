# ALM-017: CMR source metadata missing

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A configured CMR app (`cmrApps`) has no exported source metadata file at
`cmr-apps/<key>/ms.config.json` in the repository. Guided setup and BUILD cannot check
the app's CMR connection reference prerequisites from metadata that has not been
exported.

Export the CMR app source so `cmr-apps/<key>/ms.config.json` is present, or remove the
stale `cmrApps` entry from `alm-config.psd1` when the app is no longer managed in this
repository.

The condition is evaluated from `alm-config.psd1` and checked-in repository files. See
[Copilot Managed Runtime apps](../../usage/copilot-managed-runtime-apps.md) for the source layout.

**Verify the fix.** After EXPORT, check that the configured app key matches the folder containing `ms.config.json`. Don't substitute another app's metadata.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
