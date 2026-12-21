# Static analysis commands

Show effective recommended static analysis check settings or update common checks and
exclusions in `alm-config.psd1`.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d static-analysis set` | Configuration | Required | Not required | Yes | Set static analysis check settings and exclusions. |
| `alm4d static-analysis show` | Read | Required | Not required | No | Show effective static analysis check settings. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d static-analysis set` | none | `--npm <on\|off>`: enable or disable JavaScript and TypeScript npm checks. `--dotnet <on\|off>`: enable or disable .NET analyzer checks. `--exclude <pattern>...`: repository-relative project directory pattern to skip; repeat to add patterns and replaces the configured list. `--clear-exclude`: remove configured exclusion patterns. `--reset`: remove all `staticAnalysis` overrides and use shared defaults. |
| `alm4d static-analysis show` | none | none |

`static-analysis show` returns effective settings merged with shared defaults and the
same summary used by guided setup. It does not run ESLint or inspect project files; run
BUILD to report `ALM-100` to `ALM-116` configuration warnings for project gaps.

`static-analysis set` updates the common application toggles and exclusions. Scalar
overrides, additional packages, preset files, config file names and accepted analysis
modes can be edited from **Advanced > Static analysis** in guided setup or directly in
the `staticAnalysis` block of `alm-config.psd1`; see the
[configuration reference](../config/alm-config.md#recommended-static-analysis) and the
[recommended static analysis setup guide](../setup/static-analysis.md).

These commands require a supported ALM4Dataverse version profile with the
`static-analysis` capability; older pinned versions report `feature_unsupported`.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
- [Configuration reference](../config/alm-config.md#recommended-static-analysis)
- [Recommended static analysis setup](../setup/static-analysis.md)
