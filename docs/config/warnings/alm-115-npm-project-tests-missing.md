# ALM-115: npm project has no tests

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A detected npm project has no tests that the check can find. The check looks for common test files such as `*.test.*`, `*.spec.*`, `*.cy.*` or files under `__tests__`, `test`, `tests`, `spec` or `specs`, or a non-placeholder `scripts.test` command in `package.json`. Workspace roots that declare `workspaces` are checked through their member packages.

## Potential impact

Changes to the project can break existing behavior without an automated check catching it before deployment. Regressions may only appear when users exercise the application in a target environment.

## Solution

In guided setup, open **Advanced > Static analysis** and exclude this project folder if it is not expected to have tests. Alternatively edit `staticAnalysis.exclude` in `alm-config.psd1`, or suppress this warning with a justification.

New projects created with the guided setup or `alm4d scaffold` npm starters include a starter test and a real `test` script. To add tests to an existing project, create test files in the project or a workspace package that owns its tests and define a real test command in `package.json`, for example:

```powershell
npm pkg set scripts.test="vitest run"
```

This is a repository-file check: it cannot prove that tests are missing or that existing tests pass, and it does not count the configured Playwright UI test project for an individual npm project.

**Verify the fix.** Run the project's test command from a clean checkout after restoring dependencies from the lock file and confirm that tests are discovered.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings). Add
`ALM-115` to `warningErrors` to make matching findings fail BUILD.

## Related pages

- [Recommended static analysis](../../concepts/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Quality and validation](../../usage/quality-and-validation.md)
- [Configuration warnings](../configuration-warnings.md)
