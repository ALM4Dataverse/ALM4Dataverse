# ALM-003: Tool or package version differs from the shared default

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A tool version, PowerShell module or NuGet package setting is valid, but it differs from the shared default, is not listed in the shared defaults, or uses a floating version. The same warning also appears when PAC CLI or Node.js is not pinned by either the application configuration or the shared defaults.

## Potential impact

Jobs that install dependencies may download or install a different version than other repositories use. A version override can change build or deployment behavior without an obvious change in this repository, and an unpinned PAC CLI resolves the latest stable release on each job. If Node.js is not pinned, BUILD and IMPORT fail when a solution uses Code Apps, and UI tests that need Node.js cannot run. A module using a floating selector can move to a newer release while still meeting the shared minimum.

## Solution

In guided setup, open **Advanced > Runtime dependencies** and reset the item to inherit the shared default, or set the version you intend. Alternatively edit `pacCliVersion`, `nodeVersion`, `azureCliVersion`, `bicepCliVersion`, `terraformCliVersion`, `scriptDependencies` or `nugetDependencies` in `alm-config.psd1`. If the override is intentional, no action is required.

Invalid version syntax is a configuration validation error handled by BUILD and `installdependencies.ps1`, not this warning.

BUILD and setup evaluate this from `alm-config.psd1` and the shared `alm-config-defaults.psd1`; no download or network check is needed.

**Verify the fix.** Compare the next build's dependency lock with the intended pin. An unchanged package from a previous build cannot demonstrate a new pin.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
