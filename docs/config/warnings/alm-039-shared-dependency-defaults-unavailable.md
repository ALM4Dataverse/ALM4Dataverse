# ALM-039: Shared dependency defaults are unavailable

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup.

Guided setup reads `alm-config-defaults.psd1` from the shared repository, at the branch, tag or commit you selected. It could not read the file there, so it can't show the shared tool and package versions or compare your own versions with them. The warning names the repository and version it tried. It doesn't appear before you select a shared repository.

## Potential impact

Setup shows shared versions as unavailable and can't warn you about a version that conflicts with them. If the file is really missing from the shared repository, BUILD also stops when it loads the configuration.

## Solution

1. Check that the account you signed in to setup with can read the shared repository.
2. Check that the selected branch, tag or commit exists there and has `alm-config-defaults.psd1` in its top folder.
3. If the file is missing, [update the shared repository](../../usage/shared-repository.md) or select another version.

The file has no `alm-config.psd1` setting. See [runtime dependency defaults](../alm-config.md) for the values it provides.

This check needs a connection to Azure DevOps, GitHub or GitLab. The other Advanced editors stay available. Setup tries again after a minute, or as soon as you select another repository or version. BUILD doesn't print this warning, because it loads the shared defaults first and stops with an error if it can't.

**Verify the fix.** Return to the setup menu after a minute and confirm that the warning has gone. Open **Advanced** and check that the runtime dependency steps show the shared versions.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
