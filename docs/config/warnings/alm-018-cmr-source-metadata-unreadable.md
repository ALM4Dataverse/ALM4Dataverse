# ALM-018: CMR source metadata unreadable

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A configured CMR app has `cmr-apps/<key>/ms.config.json`, but the file is not a valid
JSON object. Guided setup and BUILD cannot inspect the app's connection reference
prerequisites until the metadata can be read.

Re-export the CMR app from the development environment so the metadata file is replaced
with valid JSON, or repair the checked-in `ms.config.json` if it was edited manually.

The condition is evaluated from checked-in repository files; no network connection is
needed. See [Copilot Managed Runtime apps](../../usage/copilot-managed-runtime-apps.md) for the source layout.

**Verify the fix.** Parse the file as JSON and check for merge markers. Compare with a fresh source export before retrying BUILD.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
