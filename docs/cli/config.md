# Configuration commands

Inspect, validate, diff, explain and classify the settings in `alm-config.psd1` without editing them.

Unknown and preserved keys stay visible. Validation is client-side and does not replace platform or Dataverse checks performed during plan and apply.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d config diff` | Read | Required | Not required | No | Show uncommitted configuration changes. |
| `alm4d config explain` | Read | Required | Not required | No | Explain one configuration key. |
| `alm4d config ownership` | Read | Required | Not required | No | Classify configured and unknown keys. |
| `alm4d config show` | Read | Required | Not required | No | Show alm-config.psd1 values. |
| `alm4d config validate` | Read | Required | Not required | No | Validate the configuration. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d config diff` | none | none |
| `alm4d config explain` | `<key>` (required): configuration key path to explain, for example `export.parallel` or `solutions`. | none |
| `alm4d config ownership` | `[filter]` (optional): substring filter applied to ownership paths and descriptions. | none |
| `alm4d config show` | none | `--effective` (switch): show the merged effective configuration, including shared defaults, instead of only the application file. |
| `alm4d config validate` | none | none |

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
