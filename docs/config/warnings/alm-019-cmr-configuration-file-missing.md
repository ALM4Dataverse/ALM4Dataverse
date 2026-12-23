# ALM-019: Copilot Managed Runtime app configuration file is missing

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A configured Copilot Managed Runtime app lists an entry under `configurationFiles` whose source path does not exist under `cmr-apps/<key>` in the repository. Guided setup cannot inspect the file for runtime value placeholders, and the app package would not include the configured source file.

## Potential impact

The app package is missing a configuration file that the app expects. Placeholders in that file are not validated or supplied per environment, so the deployed app may fail to start or connect to the wrong resources.

## Solution

In guided setup, open **Configure Copilot Managed Runtime apps** and correct or remove the configuration file entry. Export the app from the development environment or add the missing file at `cmr-apps/<key>/<path>`. Alternatively edit `configurationFiles` in `alm-config.psd1`.

The condition is evaluated from configuration and checked-in repository files. See [Copilot Managed Runtime apps](../../usage/copilot-managed-runtime-apps.md) for the configuration source layout.

**Verify the fix.** Run the check on a clean checkout. Confirm the declared file is tracked, uses the correct case and belongs to this app.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
