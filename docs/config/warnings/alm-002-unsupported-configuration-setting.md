# ALM-002: Configuration setting is not recognized

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

`alm-config.psd1` contains a root setting or `hooks` stage that guided setup and the runtime do not recognize. The value is preserved when setup edits the file, but nothing reads or acts on it.

## Potential impact

The setting or hook stage has no effect. A misspelled key, a key from a newer ALM4Dataverse version than the one running, or a hook stage that never runs can make you believe a behavior is configured when it is not. The mistake survives later setup edits because unrecognized values are kept unchanged.

## Solution

Check the spelling against the [configuration reference](../alm-config.md) and the supported hook stages (`preBuild`, `postBuild`, `preExport`, `preExportSolution`, `parallelExportSolution`, `postExportSolution`, `postExport`, `preDeploy`, `preImport`, `preSolutionImport`, `postSolutionImport`, `postImport`, `dataMigrations`, `postSolutionUpgrade`, `afterUpgrade`, `afterActivation`, `afterPublish`, `beforeData`, `afterData`, `afterSharePoint`, `postDeploy` and `postDeployVerification`). Correct or remove the setting in `alm-config.psd1`. Guided setup preserves unrecognized settings and lists them in configuration ownership, so edit the file directly, or update ALM4Dataverse when the setting belongs to a newer version.

**Verify the fix.** Confirm the corrected key or hook stage appears in the configuration reference and is used by the operation you expect. A preserved misspelled key can still appear in the file without affecting a deployment.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings).
