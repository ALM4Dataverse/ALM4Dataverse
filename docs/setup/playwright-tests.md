# Playwright UI Tests

Optional Playwright tests can run against your deployed application during EXPORT or
DEPLOY, or on demand against a development environment. Tests are off by default and
run only in the environments you choose.

## Before you start

- A Playwright project that signs in and tests your application. Setup can scaffold a
  starter project, but you must replace the example test with real checks.
- One or more dedicated test accounts in the same Microsoft Entra tenant. Each account
  needs a username, password and, where MFA applies, an authenticator app TOTP seed.
- Permission to write GitHub environment secrets/variables or Azure DevOps
  `Environment-<name>` variable-group values.

> [!WARNING]
> Automated sign-in supports TOTP codes. Push notifications, number matching, FIDO keys
> and other interactive MFA methods cannot run unattended. Conditional Access policies
> can also block hosted agents. Use dedicated non-production accounts and exclude
> production unless you accept that risk.

![Guided setup map showing the Configure UI tests step](./screenshots/playwright-tests-step.png)

## Configure with guided setup

1. Sign in and open the setup map.
2. Choose **Configure UI tests**.
3. Turn **Enabled** on.
4. Review the test folder. The default is `tests/playwright`.
5. Choose whether tests run before EXPORT, before DEPLOY, after DEPLOY, or a
   combination. Most teams start with before EXPORT and before DEPLOY.
6. Keep **Fail operation when tests fail** on unless you only want reports.
7. Add account slots. Use short lower-case names such as `maker`, `approver` or
   `reader`. Each slot can use different credentials in every environment.
8. Choose **Environments**. Opt-in is the default. Select the DEV and deployment
   environments that should run the tests, or switch to all environments and list
   exclusions.
9. Choose **Fill account values per environment** and enter each slot's username,
   password and TOTP seed. Leave a secret blank to keep an existing value.
10. Optionally choose **Test account sign-in**, select an environment and one slot or
    all slots. Setup runs the local Playwright auth project. Missing values, Node.js,
    dependencies, a browser or a failed sign-in only produce a warning; setup is never
    blocked. Existing secret values that were not re-entered in this run cannot be
    tested.
11. Choose **Scaffold Playwright project** if the folder does not exist yet.
12. Return to the setup map, preview, and apply.

![Playwright UI test editor showing stages, account slots and environment selection](./screenshots/playwright-tests-editor.png)

The environment values are stored in provider storage, not `alm-config.psd1`:

| Provider | Username | Password | TOTP seed |
| --- | --- | --- | --- |
| GitHub | Environment variable | Environment secret | Environment secret |
| Azure DevOps | Variable-group variable | Variable-group secret | Variable-group secret |

Names use the slot name, for example `ALM_TEST_MAKER_USERNAME`,
`ALM_TEST_MAKER_PASSWORD` and `ALM_TEST_MAKER_TOTP_SECRET`. Setup also writes
`DATAVERSE_URL` for Azure DevOps test runs; GitHub already stores it.

## What setup generates

- The `playwright` section in `alm-config.psd1`.
- A starter project when you choose the scaffold action. It uses native Playwright
  sign-in helpers and [`otpauth`](https://www.npmjs.com/package/otpauth) for optional
  TOTP. The sign-in helper handles the current Entra ID visible-field and alternate
  verification prompts.
- A manual **TEST** workflow or pipeline that runs against `Dev-<branch>` without
  exporting. It maps only the configured test-account secrets.
- Provider variables and secrets for every configured environment.

The generated test caller is owned by setup. Apply again after changing account slots
or environments. Removing the feature removes only a generated `TEST.yml` that carries
the setup notice.

## Run locally

From the test folder:

```powershell
npm ci
npx playwright install chromium
$env:ALM_TEST_BASE_URL = 'https://contoso-dev.crm.dynamics.com'
$env:ALM_TEST_ACCOUNTS = '[{"Id":"maker","Username":"maker@contoso.com","PasswordEnvironmentVariable":"ALM_TEST_MAKER_PASSWORD","TotpEnvironmentVariable":"ALM_TEST_MAKER_TOTP_SECRET","StorageState":".auth/maker.json"}]'
$env:ALM_TEST_MAKER_PASSWORD = '<password>'
$env:ALM_TEST_MAKER_TOTP_SECRET = '<base32 seed>'
npm run test:ui
```

Never commit `.auth`, reports, `node_modules` or secrets. The scaffolded `.gitignore`
covers the generated folders.

## Manual DEV run

Use the generated **TEST** workflow (GitHub Actions) or **TEST** pipeline (Azure
DevOps). Choose the application branch whose `Dev-<branch>` environment should run,
and optionally enter a Playwright `--grep` filter. The run uploads an HTML report and
JUnit results, and fails when tests fail even if `failOperation` is `false`.

## Verify the result

- EXPORT stops before changing solutions when a pre-export test fails.
- DEPLOY stops before importing solutions when a pre-deploy test fails.
- The BUILD artifact contains the test project for pre-deploy runs.
- The run's artifact/report shows the Playwright HTML report and JUnit results.
- Secrets never appear in the report, transcript or `alm-config.psd1`.

For the configuration reference, see
[Playwright UI tests](../config/alm-config.md#playwright-ui-tests). For test-author
details, see [Adding Playwright UI tests](../usage/adding-ui-tests.md).
