# Playwright UI Tests

Optional Playwright tests can run against your deployed application during EXPORT or
DEPLOY, or on demand against a development environment. Tests are off by default and
run only in the environments you choose.

## Before you start

- A Playwright project that signs in and tests your application. Setup can scaffold a
  starter project, but you must replace the example test with real checks.
- One or more dedicated test accounts in the same Microsoft Entra tenant. Each account
  needs a username and either a password with an authenticator app TOTP seed or a
  certificate. See [Set up test accounts](../config/alm-config.md#set-up-test-accounts)
  and the Microsoft Entra guides for
  [OATH/TOTP tokens](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-mfa-manage-oath-tokens)
  and
  [certificate-based authentication](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-certificate-based-authentication).
- Permission to write GitHub environment secrets/variables or Azure DevOps
  `Environment-<name>` variable-group values.

> [!WARNING]
> **Do not use password-only test accounts.** Strongly prefer **Password + TOTP** or
> **Certificate** authentication. A password-only account skips the second factor and
> keeps a reusable password in CI secret storage, so a leak gives immediate access.
> When you use password authentication, enable MFA for the account and provide the
> authenticator app TOTP seed. Automated password sign-in supports TOTP codes; push
> notifications, number matching, FIDO keys and other interactive MFA methods cannot
> run unattended. Certificate sign-in needs a tenant policy and certificate that
> Microsoft Entra ID accepts for the account; see
> [Configure certificate authorities](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-configure-certificate-authorities).
> Conditional Access policies can also block hosted agents. Use dedicated
> non-production accounts and exclude production unless you accept that risk.

![Guided setup map showing the Configure UI tests step](./screenshots/playwright-tests-step.png)

## Configure with guided setup

1. Sign in and open the setup map.
2. Choose **Configure UI tests**.
3. Turn **Enabled** on.
4. Choose **Authentication**. Strongly prefer **Password + TOTP** (a password and
   authenticator app seed) or **Certificate** (Microsoft Entra ID certificate-based
   authentication); do not use password-only accounts. This choice applies to every
   account slot. See
   [OATH/TOTP token setup](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-mfa-manage-oath-tokens)
   and
   [certificate-based authentication setup](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-certificate-based-authentication).
5. Review the test folder. The default is `tests/playwright`.
6. Choose whether tests run before EXPORT, before DEPLOY, after DEPLOY, or a
   combination. Most teams start with before EXPORT and before DEPLOY.
7. Keep **Fail operation when tests fail** on unless you only want reports.
8. Add account slots. Use short lower-case names such as `maker`, `approver` or
   `reader`. Each slot can use different credentials in every environment.
9. Choose **Environments**. Opt-in is the default. Select the DEV and deployment
   environments that should run the tests, or switch to all environments and list
   exclusions.
10. Choose **Fill account values per environment**. For password authentication enter
    each slot's username, password and optional TOTP seed. For certificate
    authentication enter the username, Base64 PFX certificate and optional PFX
    password. Leave a secret blank to keep an existing value.
11. Optionally choose **Test account sign-in**, select an environment and one slot or
    all slots. Setup runs the local Playwright auth project. Missing values, Node.js,
    dependencies, a browser or a failed sign-in only produce a warning; setup is never
    blocked. Existing secret values that were not re-entered in this run cannot be
    tested. Configuration warnings and the live-only account value check are listed in
    [configuration warnings](../config/configuration-warnings.md).
12. Choose **Scaffold Playwright project** if the folder does not exist yet.
13. Return to the setup map, preview, and apply.

![Playwright UI test editor showing stages, account slots and environment selection](./screenshots/playwright-tests-editor.png)

When you choose certificate authentication, the account table shows the certificate
and PFX password variables instead of the password and TOTP variables.

![Playwright UI test editor with certificate authentication selected](./screenshots/playwright-tests-certificate-editor.png)

The environment values are stored in platform storage, not `alm-config.psd1`. Names use
the slot name (`ALM_TEST_<slot>_USERNAME`, `ALM_TEST_<slot>_PASSWORD` and so on); the
full naming scheme and slot semantics are single-sourced in
[Set up test accounts](../config/alm-config.md#set-up-test-accounts).

## What setup generates

- The `playwright` section in `alm-config.psd1`.
- A starter project when you choose the scaffold action. It uses native Playwright
  sign-in helpers, [`otpauth`](https://www.npmjs.com/package/otpauth) for optional
  TOTP, and Playwright `clientCertificates` for certificate sign-in. The helper handles
  the current Entra ID visible-field, alternate-verification and certificate prompts.
  The scaffold also includes `eslint.config.mjs`, the Dataverse analyzer preset, lint
  and test scripts, and a root `renovate.json` when no dependency update configuration
  exists, so a newly scaffolded project does not raise static-analysis or dependency
  update warnings.
- A manual **TEST** workflow or pipeline that runs against `Dev-<branch>` without
  exporting. It maps only the credential secrets for the selected authentication
  method.
- Platform variables and secrets for every configured environment.

The generated test workflow or pipeline is owned by setup. Apply again after changing account slots
or environments. Removing the feature removes only a generated `TEST.yml` that carries
the setup notice.

> [!IMPORTANT]
> Scaffolding never overwrites an existing project. If you scaffolded before
> certificate sign-in was available, update `alm/auth.setup.ts` and `alm/accounts.ts`
> from the current starter before choosing **Certificate**. Scaffold into a temporary
> folder to copy the current files, or merge the certificate handling into your
> existing helper.

## Configure from the CLI

`alm4d` exposes the same settings and account slots without the interactive wizard.
Use `alm4d value set` to store each slot's username, password, TOTP seed or
certificate in platform storage. See the
[Playwright CLI commands](../cli/playwright.md) for every option and platform variable name.

## Run locally

Run the same values the pipeline uses from your local machine by following
[Local run](../usage/adding-ui-tests.md#local-run) in the UI-test guide. For the result
each stage proves and publishes, see
[Reports and failure behavior](../usage/adding-ui-tests.md#reports-and-failure-behavior).

## Manual DEV run

Use the generated **TEST** workflow (GitHub Actions) or **TEST** pipeline (Azure
DevOps). Choose the application branch whose `Dev-<branch>` environment should run,
and optionally enter a Playwright `--grep` filter. The run uploads an HTML report and
JUnit results, and fails when tests fail even if `failOperation` is `false`.

## Verify the result

A failed `preExport` or `preDeploy` test stops the operation before it changes
solutions when `failOperation` is on, every run publishes its HTML and JUnit reports,
and secrets never appear in reports or `alm-config.psd1`. Stage semantics are in
[Reports and failure behavior](../usage/adding-ui-tests.md#reports-and-failure-behavior).

For the configuration reference, see
[Playwright UI tests](../config/alm-config.md#playwright-ui-tests). For test-author
details, see [Adding Playwright UI tests](../usage/adding-ui-tests.md).
