# ALM-019: CMR configuration file missing

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A configured CMR app lists an entry under `configurationFiles` whose source path does not
exist under `cmr-apps/<key>` in the repository. Guided setup cannot inspect the file for
runtime value placeholders, and the app package would not include the configured source
file.

Add or export the missing file at `cmr-apps/<key>/<path>`, or correct the
`configurationFiles` entry in `alm-config.psd1` or guided setup.

The condition is evaluated from configuration and checked-in repository files. See
[Copilot Managed Runtime apps](../../usage/copilot-managed-runtime-apps.md) for the configuration source layout.

**Verify the fix.** Run the check on a clean checkout. Confirm that the declared file is tracked, uses the correct case and belongs to this app.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
