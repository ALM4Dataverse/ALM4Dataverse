# ALM-116: .NET project tests not detected

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A detected .NET project does not appear to be covered by tests. The rule discovers
projects matching `staticAnalysis.ecosystems.dotnet.projectFilePattern` outside
ignored and excluded directories. Test projects are never warned about.

## Why it appears

The production project is not a test project and has no test evidence:

- No detected test project references it through a `ProjectReference`. A test
  project is recognized through `IsTestProject`, `Microsoft.NET.Test.Sdk` or a
  common test framework package such as xUnit, NUnit, MSTest, TUnit, bUnit or the
  Playwright .NET test packages.
- Its source files contain no common test attributes such as `[Fact]`, `[Theory]`,
  `[Test]`, `[TestCase]`, `[TestMethod]` or `[DataTestMethod]`.

Malformed project files are skipped here because the static analysis rules
`ALM-106` and `ALM-107` already report them. This advisory warning is assessed by
BUILD and guided setup from checked-in files. Project folders excluded with
`staticAnalysis.exclude` are not evaluated.

## How to fix it

Add a test project that references this project, for example:

```xml
<ProjectReference Include="..\src\MyProject\MyProject.csproj" />
```

Reference a test SDK and test framework in the test project, then run
`dotnet test` against the solution. If the project is not expected to have tests,
exclude its folder with `staticAnalysis.exclude` in `alm-config.psd1`, or suppress
this warning globally by adding a `warningSuppressions` entry with id `ALM-116`
and a justification. Add `ALM-116` to `warningErrors` to make matching findings
fail BUILD.

**Verify the fix.** Restore packages in a clean checkout, run `dotnet test` for the
solution and confirm that the test project appears in the discovered tests.

## Related pages

- [Recommended static analysis](../../concepts/static-analysis.md)
- [ALM configuration reference](../alm-config.md#recommended-static-analysis)
- [Quality and validation](../../usage/quality-and-validation.md)
- [Configuration warnings](../configuration-warnings.md)
