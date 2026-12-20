# Playwright commands

Show or edit Playwright UI test configuration and account slots. Passwords, TOTP seeds
and certificates are platform secrets and are never stored in `alm-config.psd1`.

## Commands

| Command | Kind | Target | Platform auth | Mutating | Purpose |
| --- | --- | --- | --- | --- | --- |
| `alm4d playwright account add` | Configuration | Required | Not required | Yes | Add a Playwright account slot. |
| `alm4d playwright account list` | Read | Required | Not required | No | List Playwright account slots and their platform variables. |
| `alm4d playwright account remove` | Configuration | Required | Not required | Yes | Remove a Playwright account slot. |
| `alm4d playwright set` | Configuration | Required | Not required | Yes | Set Playwright UI test configuration. |
| `alm4d playwright show` | Read | Required | Not required | No | Show Playwright UI test settings. |

## Arguments And Options

| Command | Positional arguments | Options |
| --- | --- | --- |
| `alm4d playwright account add` | `<slot>` (required): lower-case account slot name used to build `ALM_TEST_<SLOT>_...` platform variable names. | none |
| `alm4d playwright account list` | none | none |
| `alm4d playwright account remove` | `<slot>` (required): configured account slot to remove. Platform values for that slot are left in place and can be managed with `alm4d value`. | none |
| `alm4d playwright set` | none | `--enabled <on\|off>`: enable or disable UI tests. `--path <path>`: repository-relative Playwright project folder. `--run-on <stage>...`: stages from `preExport`, `preDeploy` and `postDeploy`. `--fail-operation <on\|off>`: block EXPORT or DEPLOY when tests fail. `--timeout-minutes <minutes>`: Playwright global timeout from 1 through 240. `--account-authentication <Password\|Certificate>`: credential method for all slots. `--environment-mode <OptIn\|All>`: environment selection mode. `--environments <name>...`: opt-in environment names. `--excluded-environments <name>...`: excluded environment names in `All` mode. `--dev-workflow <on\|off>`: generate the manual DEV test workflow or pipeline. |
| `alm4d playwright show` | none | none |

`playwright show` returns the effective settings with defaults applied. Use
`alm4d value set --environment <name> <variable-name>` to fill account usernames and
credentials in platform storage. The exact variable and secret names for each slot are
shown by `alm4d playwright account list`. For password authentication these are
`ALM_TEST_<SLOT>_USERNAME`, `ALM_TEST_<SLOT>_PASSWORD` and optional
`ALM_TEST_<SLOT>_TOTP_SECRET`. For certificate authentication they are
`ALM_TEST_<SLOT>_USERNAME`, `ALM_TEST_<SLOT>_CERTIFICATE` and optional
`ALM_TEST_<SLOT>_CERTIFICATE_PASSWORD`.

> [!WARNING]
> Strongly prefer **Password + TOTP** or **Certificate** authentication. Do not use
> password-only accounts: they remove the second factor and keep a reusable password
> in CI secret storage. See
> [Set up test accounts](../config/alm-config.md#set-up-test-accounts) and the
> Microsoft Entra guides for
> [OATH/TOTP tokens](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-mfa-manage-oath-tokens)
> and
> [certificate-based authentication](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-certificate-based-authentication).

The `--run-on`, `--environments` and `--excluded-environments` options are repeatable.
For example, `--run-on preExport --run-on preDeploy` selects both stages. Passing an
option replaces that list. Pass an empty `--environments` or
`--excluded-environments` value to clear the list.

## Shared Options And Behavior

See [Shared options and behavior](overview.md#shared-options-and-behavior) for target
selectors, output modes, on/off values, plans and change sets, version compatibility and
help.

## Related Pages

- [CLI overview](overview.md)
- [Using the CLI from agents](agents.md)
- [Playwright UI tests setup guide](../setup/playwright-tests.md)
- [Playwright UI tests configuration reference](../config/alm-config.md#playwright-ui-tests)
