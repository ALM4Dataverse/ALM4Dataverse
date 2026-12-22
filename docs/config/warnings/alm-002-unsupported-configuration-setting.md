# ALM-002: Unsupported configuration setting

[Configuration warnings](../configuration-warnings.md) | This warning is reported by
BUILD and guided setup.

`alm-config.psd1` contains a root setting or `hooks` stage that neither guided setup nor
the runtime recognises. The value is preserved, so setup edits and exports do not delete
it, but the runtime cannot act on the setting.

Check the spelling against the [configuration reference](../alm-config.md). If the
setting is intended for a version that does not support it yet, update ALM4Dataverse.
Otherwise remove it. A hook stage must name one of the supported stages (`preBuild`,
`postBuild`, `preExport`, `preExportSolution`, `parallelExportSolution`,
`postExportSolution`, `postExport`, `preDeploy`, `dataMigrations`, `postDeploy` or
`postDeployVerification`).

**Verify the fix.** For example, a misspelled root key can survive a setup edit without affecting a deployment. Check the effective configuration and repeat the operation that reads the corrected setting.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
