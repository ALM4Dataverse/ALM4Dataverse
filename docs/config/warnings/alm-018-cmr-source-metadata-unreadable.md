# ALM-018: Copilot Managed Runtime app source metadata cannot be read

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A configured Copilot Managed Runtime app has `cmr-apps/<key>/ms.config.json`, but the file is not a valid JSON object. Guided setup and BUILD cannot inspect the app's connection reference requirements until the file can be read.

## Potential impact

Setup and deployment cannot check required connection references or placeholders for the app. The app may deploy without needed prerequisites or fail during deployment because its requirements are unknown.

## Solution

In guided setup, open **Configure Copilot Managed Runtime apps** and confirm the app entry, or remove it if the app is no longer managed here. Re-export the app from the development environment so `ms.config.json` is valid JSON, or repair the checked-in file if it was edited manually. Alternatively edit `cmrApps` in `alm-config.psd1`.

BUILD evaluates this from checked-in repository files; no network connection is needed. See [Copilot Managed Runtime apps](../../usage/copilot-managed-runtime-apps.md) for the source layout.

**Verify the fix.** Parse the file as JSON and check for merge markers. Compare with a fresh source export before retrying BUILD.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
