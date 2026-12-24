# ALM-116: .NET project has no tests

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A detected .NET project is not covered by tests that the check can find. The check looks for a detected test project that references it, or common test attributes such as `[Fact]`, `[Theory]`, `[Test]`, `[TestCase]`, `[TestMethod]` or `[DataTestMethod]` in its source files. Malformed project files are skipped here and reported by `ALM-106` or `ALM-107`.

## Potential impact

Changes to the project can break existing behavior without an automated check catching it before deployment. Plug-in, workflow or client defects may only appear in a target environment.

## Solution

In guided setup, open **Advanced > Static analysis** and exclude this project folder if it is not expected to have tests. Alternatively edit `staticAnalysis.exclude` in `alm-config.psd1`, or suppress this warning with a justification.

New plug-in projects created with the guided setup or `alm4d scaffold plugin` include a test project that references the plug-in. For an existing project, create a test project that references it, for example:

```xml
<ProjectReference Include="..\src\MyProject\MyProject.csproj" />
```

Reference a test SDK and test framework in the test project, then run `dotnet test` against the solution.

This is a repository-file check: it cannot prove that tests are missing or that existing tests pass.

**Verify the fix.** Restore packages in a clean checkout, run `dotnet test` for the solution and confirm that the test project appears in the discovered tests.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings). Add
`ALM-116` to `warningErrors` to make matching findings fail BUILD.

## Related pages

- [Recommended static analysis](../../concepts/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Quality and validation](../../usage/quality-and-validation.md)
- [Configuration warnings](../configuration-warnings.md)
