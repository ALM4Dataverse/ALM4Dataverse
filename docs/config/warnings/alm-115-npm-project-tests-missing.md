# ALM-115: npm project tests not detected

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A detected npm project does not appear to contain tests. The rule finds
`package.json` folders outside dependency, output and excluded directories. It
considers a project tested when it has common test files such as `*.test.*`,
`*.spec.*`, `*.cy.*` or files under `__tests__`, `test`, `tests`, `spec` or
`specs`, or when `package.json` defines a non-placeholder `scripts.test` command.
A workspace root that declares `workspaces` is skipped because its member packages
are checked separately.

## Why it appears

The project has neither a test file nor a usable test command. The check is a
repository-file heuristic: it cannot prove that tests are missing or that any
tests that exist pass, and it does not count the configured Playwright UI test
project for an individual npm project.

This advisory warning is assessed by BUILD and guided setup from checked-in files.
Project folders excluded with `staticAnalysis.exclude` are not evaluated.

## How to fix it

Add tests to the project or to a workspace package that owns its tests, and define a
real test command in `package.json`, for example:

```powershell
npm pkg set scripts.test="vitest run"
```

If the project is not expected to have tests, exclude its folder with
`staticAnalysis.exclude` in `alm-config.psd1`, or suppress this warning globally by
adding a `warningSuppressions` entry with id `ALM-115` and a justification. Add
`ALM-115` to `warningErrors` to make matching findings fail BUILD.

**Verify the fix.** Run the project's test command from a clean checkout after
restoring dependencies from the lock file and confirm that tests are discovered.

## Related pages

- [Recommended static analysis](../../concepts/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Quality and validation](../../usage/quality-and-validation.md)
- [Configuration warnings](../configuration-warnings.md)
