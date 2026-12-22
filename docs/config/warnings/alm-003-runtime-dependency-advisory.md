# ALM-003: Runtime dependency advisory

[Configuration warnings](../configuration-warnings.md) | This warning is reported by
BUILD and guided setup.

A tool version, PowerShell module or NuGet package setting is valid but has a consequence
worth reviewing. BUILD and setup derive the warning from `alm-config.psd1` and the shared
`alm-config-defaults.psd1`; no download or network check is needed.

The warning covers these cases:

- A tool version (`pacCliVersion`, `nodeVersion`, `azureCliVersion`, `bicepCliVersion` or
  `terraformCliVersion`) overrides the shared default. Every job that runs the dependency
  installer uses the override, and a first use may download that version.
- A module or NuGet package is not in the shared defaults, so each job installs or
  downloads it, or it overrides the shared default version.
- A PowerShell module uses a floating selector such as `''` or `prerelease`. The selected
  release must still meet the shared minimum, and the exact version is recorded only when
  BUILD writes `scriptDependencies.lock.json`.
- Neither the application nor the shared defaults pin PAC CLI, so each job resolves the
  latest stable release. If Node.js is not pinned by either source, BUILD and IMPORT fail
  when a solution configures Code Apps and UI tests that require Node.js cannot run.

To remove the advisory, remove the application override so the shared default applies, or
reset the item in guided setup. If the override is intentional, no action is required.
Invalid version syntax is an error handled by BUILD and `installdependencies.ps1`, not
this warning.

**Verify the fix.** Compare the next build's dependency lock with the intended pin. An unchanged package from a previous build cannot demonstrate a new pin.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
