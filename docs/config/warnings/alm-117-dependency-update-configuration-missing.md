# ALM-117: Dependency updates are not configured

[Configuration warnings](../configuration-warnings.md) | Reported by BUILD and guided setup.

The repository uses npm, NuGet, GitHub Actions, GitLab CI, Dev Container, Docker or Terraform files, but its checked-in dependency update configuration does not enable updates for that technology. The check reads Dependabot or Renovate configuration and checks that an active entry covers the detected files. On GitLab, Dependabot configuration is inactive; use Renovate configuration such as `.gitlab/renovate.json` or a root `renovate.json`.

## Potential impact

Dependencies can become outdated and miss security fixes or compatibility updates. Updating them later is more disruptive, and the gap only becomes visible when a vulnerability or breaking change needs attention.

## Solution

In guided setup, open **Advanced > Static analysis** and exclude this project folder if dependency updates are not expected there. Alternatively edit `staticAnalysis.exclude` in `alm-config.psd1`, or suppress this warning with a justification when updates are managed elsewhere.

Guided setup and `alm4d scaffold` add a root `renovate.json` with Renovate's recommended configuration when no dependency update configuration exists. Existing update configuration is preserved and the scaffold warns you to confirm it covers the new project. For an existing configuration, add or enable the matching ecosystem or manager in the repository's update configuration. On GitHub, Dependabot uses `.github/dependabot.yml`; for example, cover npm and NuGet:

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

On Azure DevOps, Dependabot configuration counts only when a checked-in pipeline invokes the `dependabot` task. On GitLab, use Renovate or GitLab dependency scanning; a GitHub Dependabot file is not active. For Renovate, use a standard Renovate config file or a `renovate` section in the root `package.json`, and ensure the matching manager is enabled. An entry with `open-pull-requests-limit: 0`, `enabled = false`, an `enabledManagers` list that omits the manager, or `ignorePaths` that excludes the file does not count. Malformed configuration files cannot provide coverage.

This is a repository-file advisory: it does not prove that the Renovate app or a platform setting is enabled, and it does not evaluate every Renovate `extends` or `packageRules` combination.

**Verify the fix.** Run BUILD or reopen guided setup and confirm that `ALM-117` is no longer reported for every detected technology. Check the update tool's own schedule or logs to confirm that it actually runs.

To hide an accepted warning, add a `warningSuppressions` entry as described in
[suppressing warnings](../configuration-warnings.md#suppressing-warnings). Add
`ALM-117` to `warningErrors` to make matching findings fail BUILD.

## Related pages

- [Quality and validation](../../usage/quality-and-validation.md)
- [Application repository layout](../../concepts/application-repository.md)
- [ALM configuration reference](../../setup/static-analysis.md)
- [Configuration warnings](../configuration-warnings.md)
