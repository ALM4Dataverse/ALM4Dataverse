# Maintainer Scripts

See the [maintainer guide](../../.github/contributing/maintainers.md) for prerequisites, release
preparation/publication, test boundaries, and dependency-update operation.

## Files

| Script | Purpose |
| --- | --- |
| [check-outdated-dependencies.ps1](check-outdated-dependencies.ps1) | Query PowerShell Gallery for newer configured module versions; output `outdated-deps.json` and `has_updates`. |
| [update-dependency-prs.ps1](update-dependency-prs.ps1) | Consume that file, update Git branches, and create/update remote PRs. Not an offline check. |
| [test-dependency-workflow.ps1](test-dependency-workflow.ps1) | Offline dependency-data/update-pattern smoke checks. |
| [test-documentation.ps1](test-documentation.ps1) | Local links/anchors, fenced example syntax, and reference-name coverage. |

The [Track Upstream Release workflow](../workflows/track-upstream-release.yml) runs scripts
from [scripts/upstream-release](../../scripts/upstream-release), which the Azure DevOps
pipeline shares; see [track upstream releases](../../docs/usage/shared-repository.md#track-upstream-releases)
and its [implementation notes](../../.github/contributing/maintainers.md#upstream-release-tracking).

## Automated Dependency Update Workflow

The [workflow](../workflows/update-dependencies.yml) runs daily at **02:00 UTC** or from
**Actions > Update Script Dependencies > Run workflow**. It checks `scriptDependencies`,
not the PAC CLI version. New branches use `deps/update-<module>-to-<version>`; existing
matching open PR branches are reused. Commits use `chore(deps): update <module> to <version>`.
See [dependency coverage](../../.github/contributing/maintainers.md#dependency-coverage) for every
dependency surface and its documented intentional exclusions.

> [!CAUTION]
> The PR script rebases and pushes with `--force-with-lease`. Run it only in its intended
> automation/disposable checkout with authorized GitHub credentials, not as a local test.
> See [dependency maintenance](../../.github/contributing/maintainers.md#dependency-updates).

## Testing

Run from the repository root in PowerShell 7.2 or newer. Install the pinned tools
as described in [PowerShell development](../../.github/contributing/powershell.md#local-validation).

```powershell
& ./scripts/Test-PowerShell.ps1
```

The Pester suites include dependency checks, deployment options, generated/copied
workflow guards, environment mapping, parallel export and documentation validation.
The documentation script remains available for focused checks.

> [!NOTE]
> These checks do not contact Dataverse, authenticate to Azure, or create remote resources.
> They do not replace hosted integration tests or prove custom hooks are safe to replay.
