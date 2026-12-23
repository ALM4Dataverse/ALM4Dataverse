# ALM-017: Copilot Managed Runtime app source metadata is missing

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A configured Copilot Managed Runtime app (`cmrApps`) has no exported source metadata file at `cmr-apps/<key>/ms.config.json` in the repository. Guided setup and BUILD cannot check the app's connection reference requirements from metadata that has not been exported.

## Potential impact

The app's required connection references and placeholders cannot be checked before deployment. The app package may be incomplete or deploy with missing prerequisites, and deployment may fail or behave differently from the development environment.

## Solution

In guided setup, open **Configure Copilot Managed Runtime apps** and confirm the app entry is correct. Export the app from the development environment so `cmr-apps/<key>/ms.config.json` is committed, or remove the stale entry in **Configure Copilot Managed Runtime apps**. Alternatively edit `cmrApps` in `alm-config.psd1`.

BUILD evaluates this from `alm-config.psd1` and checked-in repository files. See [Copilot Managed Runtime apps](../../usage/copilot-managed-runtime-apps.md) for the source layout.

**Verify the fix.** After export, check that the configured app key matches the folder containing `ms.config.json`. Do not substitute another app's metadata.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
