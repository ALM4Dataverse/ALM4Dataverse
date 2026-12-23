# ALM-039: Shared dependency defaults are unavailable

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup.

The shared `alm-config-defaults.psd1` file could not be read from the ALM4Dataverse checkout or shared runtime artifact. Omitted runtime dependency settings will not inherit their shared defaults, and reset actions in setup remove the application override instead of restoring a value.

## Potential impact

Tool and package versions that should come from shared defaults are missing or unpinned. Jobs may install different versions or fail to find required modules, and reset actions in guided setup cannot restore the intended shared value.

## Solution

Restore the ALM4Dataverse shared runtime, including `alm-config-defaults.psd1`, or reinstall the shared files, then reload guided setup. The file ships with the shared runtime and has no `alm-config.psd1` setting. See [runtime dependency defaults](../alm-config.md) for the values it provides.

Guided setup checks whether the shared defaults file can be read locally and keeps the other Advanced editors available. No network connection is needed. BUILD also checks this condition in the shared rule catalogue, but BUILD loads the shared defaults before repository diagnostics run: a missing or unreadable `alm-config-defaults.psd1` stops BUILD at configuration loading as an error before this advisory warning can be printed.

**Verify the fix.** Check access to the pinned shared repository and reference. Reload setup and confirm the defaults come from that version before accepting dependency changes.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
