# ALM-117: Dependency update configuration missing

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

A repository uses npm, NuGet, GitHub Actions, Dev Container, Docker or Terraform
files, but its checked-in dependency update configuration does not enable updates for
that technology.

## Why it appears

The rule detects technologies from checked-in files and checks for enabled
Dependabot or Renovate configuration:

- **Dependabot:** `.github/dependabot.yml` or `.github/dependabot.yaml` for GitHub.
  On Azure DevOps, `.github/dependabot.*` or `.azuredevops/dependabot.*` counts only
  when a checked-in pipeline invokes the `dependabot` task.
- **Renovate:** the standard Renovate configuration files or a `renovate` section in
  the root `package.json`.

An update entry must be active, have a valid schedule and directory, and cover the
detected file's directory. A Dependabot entry with `open-pull-requests-limit: 0`, a
Renovate configuration with `enabled = false`, an `enabledManagers` list that omits
the matching manager, or `ignorePaths` that excludes the file does not count.
Malformed configuration files cannot provide coverage.

The check is a repository-file advisory. It does not prove that the Renovate app or
a GitHub repository setting is enabled, and it does not evaluate every Renovate
`extends` or `packageRules` combination. Use `staticAnalysis.exclude` to skip a
legacy project folder from detection.

## How to fix it

Add or enable the matching ecosystem or manager in your checked-in dependency update
configuration. For example, cover npm and NuGet in `.github/dependabot.yml` on
GitHub:

```yaml
version: 2
updates:
  - package-ecosystem: "npm"
    directory: "/"
    schedule:
      interval: "weekly"
  - package-ecosystem: "nuget"
    directory: "/src/MyProject"
    schedule:
      interval: "weekly"
```

For Renovate, ensure the configuration is present and the matching manager is
enabled. If dependency updates are managed outside the repository, suppress this
warning globally by adding a `warningSuppressions` entry with id `ALM-117` and a
justification. Add `ALM-117` to `warningErrors` to make matching findings fail BUILD.

**Verify the fix.** Run BUILD or reopen guided setup and confirm that `ALM-117` is
no longer reported for every detected technology. Check the update tool's own
schedule or logs to confirm that it actually runs.

## Related pages

- [Quality and validation](../../usage/quality-and-validation.md)
- [Application repository layout](../../concepts/application-repository.md)
- [Configuration warnings](../configuration-warnings.md)
