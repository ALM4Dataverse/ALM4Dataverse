# Playwright UI Tests

Playwright tests can run against your deployed application during EXPORT or DEPLOY, or on
demand against a development environment. BUILD packages the project. Tests are off by
default and run only in the environments you choose.

| Stage | What the run exercises |
| --- | --- |
| `preExport` | The development app after the pre-export hook, before capture. |
| `preDeploy` | The existing target after the pre-deploy hook, before solution import. A pass cannot validate the incoming package. |
| `postDeploy` | The newly deployed app after post-deployment settings. Select this explicitly to test the change. |
| `standalone` | The selected development app on demand through the manual test job. |

The default `runOn` selection is `preExport` and `preDeploy`. Add `postDeploy` if you want to
test the change itself.

Browser tests cost more to maintain than other tests, so cover a few journeys whose failure would
hurt. [Testing](../concepts/testing.md) explains what they prove and which checks to run instead.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | A few journeys through your app are worth checking automatically in a real browser. |
| Where is it in setup? | **Configure UI tests** |
| Which setting is it? | `playwright` |
| Which command? | [`playwright`](../cli/playwright.md) |
| What should you know first? | Needs dedicated test accounts and somebody to maintain the tests. The default stages don't test the new version. |

## Before you start

- A Playwright project that signs in and tests your application. Setup can scaffold a
  starter project, but you must replace the example test with real checks.
- One or more dedicated test accounts in the same Microsoft Entra tenant. Each account
  needs a username and either a password with an authenticator app TOTP seed or a
  certificate. See [Set up test accounts](#set-up-test-accounts).
- Permission to write GitHub environment secrets/variables, Azure DevOps
  `Environment-<name>` variable-group values or GitLab environment-scoped protected project
  variables.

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

## Configure with guided setup

1. Sign in and open the setup map.
2. Choose **Configure UI tests**.
3. Turn **Enabled** on.
4. Choose **Authentication**. Strongly prefer **Password + TOTP** (a password and
   authenticator app seed) or **Certificate** (Microsoft Entra ID certificate-based
   authentication); do not use password-only accounts. This choice applies to every
   account slot.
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

![Playwright UI test editor showing stages, account slots and environment selection](../setup/screenshots/playwright-tests-editor.png)

When you choose certificate authentication, the account table shows the certificate
and PFX password variables instead of the password and TOTP variables.

![Playwright UI test editor with certificate authentication selected](../setup/screenshots/playwright-tests-certificate-editor.png)

The environment values are stored in platform storage, not `alm-config.psd1`. Names use
the slot name (`ALM_TEST_<slot>_USERNAME`, `ALM_TEST_<slot>_PASSWORD` and so on); see
[Set up test accounts](#set-up-test-accounts).

The [Playwright CLI commands](../cli/playwright.md) expose the same settings and account slots.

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

## Set up test accounts

Create dedicated test accounts in the same Microsoft Entra tenant as the
environments under test, with only the access the tests need. Set
`accountAuthentication` once for all slots, then fill every slot in each environment.

**Password and TOTP**

1. Create or choose a dedicated account and keep interactive access restricted to
   test use. Do not reuse a daily administrator account.
2. Enable MFA for the account. The recommended approach is a Conditional Access
   policy; per-user MFA also works. See
   [Enable per-user Microsoft Entra multifactor authentication](https://learn.microsoft.com/en-us/entra/identity/authentication/howto-mfa-userstates).
3. Register an authenticator app TOTP method for the account and capture the Base32
   setup key. Store that key as `ALM_TEST_<SLOT>_TOTP_SECRET`. Prefer this over a
   password-only account; password-only authentication is strongly discouraged. See
   [How to manage OATH tokens in Microsoft Entra ID](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-mfa-manage-oath-tokens),
   [OATH token concepts](https://learn.microsoft.com/en-us/entra/identity/authentication/concept-authentication-oath-tokens)
   and
   [Manage user authentication methods](https://learn.microsoft.com/en-us/entra/identity/authentication/howto-mfa-userdevicesettings).
4. Store the account password as `ALM_TEST_<SLOT>_PASSWORD` and avoid methods that
   need a human, such as push approval or number matching.

**Certificate**

1. Configure Microsoft Entra ID certificate-based authentication: trusted certificate
   authorities, username binding and the authentication policy that allows (or
   requires) certificates for the test account. Follow
   [Set up Microsoft Entra certificate-based authentication](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-certificate-based-authentication)
   and
   [Configure certificate authorities](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-configure-certificate-authorities).
   The [CBA overview](https://learn.microsoft.com/en-us/entra/identity/authentication/concept-certificate-based-authentication)
   explains the supported certificate fields and user bindings.
2. Issue a user certificate from a trusted authority and bind it to the test account,
   for example through the certificate's UPN subject alternative name or a configured
   `certificateUserIds` value.
3. Export the certificate and private key as a PFX file, then encode it as Base64:

   ```powershell
   $pfxBase64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes('C:\certs\test-account.pfx'))
   ```

4. Store the Base64 text as `ALM_TEST_<SLOT>_CERTIFICATE`. If the PFX has a password,
   store it as `ALM_TEST_<SLOT>_CERTIFICATE_PASSWORD`.
5. Keep the account's username available as `ALM_TEST_<SLOT>_USERNAME`. The helper uses
   it for diagnostics and for tenants that show the username page before the
   certificate option.

The scaffold presents the certificate to the public-cloud
`https://login.microsoftonline.com` and `https://certauth.login.microsoftonline.com`
origins. A sovereign-cloud tenant needs those origins adjusted in
`alm/auth.setup.ts`.

Some tenants still display a password option when CBA is enabled; that is a Microsoft
limitation, not an ALM4Dataverse requirement. See
[CBA limitations](https://learn.microsoft.com/en-us/entra/identity/authentication/concept-certificate-based-authentication-limitations).

## Account slots

A slot is a name such as `maker`, `approver` or `reader`. Every environment fills the
same slots with its own users. `accountAuthentication` selects one method for all
slots.

Password authentication stores `ALM_TEST_<SLOT>_PASSWORD` and an optional
`ALM_TEST_<SLOT>_TOTP_SECRET`. A slot without a TOTP seed is supported only for
accounts without MFA and is **strongly discouraged**: password-only accounts remove
the second factor and leave a reusable password in CI storage. Enable MFA and use an
authenticator app TOTP seed, or use certificate authentication. If the tenant prompts
for a code when no TOTP seed is configured, that slot fails with a clear sign-in error.

Certificate authentication stores `ALM_TEST_<SLOT>_CERTIFICATE` (the Base64 PFX) and an
optional `ALM_TEST_<SLOT>_CERTIFICATE_PASSWORD`. Both methods need
`ALM_TEST_<SLOT>_USERNAME`.

The scaffolded sign-in helper handles the standard Entra ID username, password, TOTP,
certificate and "Stay signed in?" prompts. It also reports the Entra ID error text when
an account or credential is rejected. Tenant branding or a custom sign-in policy can
change the fields; update the selectors in `alm/auth.setup.ts` if needed. Push
notifications and number matching cannot be completed unattended.

**Test account sign-in** in guided setup runs the local sign-in for one slot or all of them.
Failures there are warnings only.

![Choosing the environment for an account sign-in test](../setup/screenshots/playwright-tests-account-test.png)

## Settings reference

```powershell
playwright = @{
    enabled              = $true
    path                 = 'tests/playwright'
    runOn                = @('preExport', 'preDeploy')
    failOperation        = $true
    timeoutMinutes       = 30
    accounts             = @('maker', 'approver')
    accountAuthentication = 'Password'
    environmentMode      = 'OptIn'
    environments         = @('Dev-main', 'TEST')
    excludedEnvironments = @()
    devWorkflow          = $true
}
```

| Key | Type | Default | Meaning |
| --- | --- | --- | --- |
| `enabled` | Boolean | `$false` | Turns UI tests on. |
| `path` | String | `'tests/playwright'` | Repository-relative Playwright project containing `package.json`. BUILD packages source and lock files into the artifact for pre-deploy tests; `node_modules`, `.auth`, reports and test results are excluded. |
| `runOn` | Array | `@('preExport', 'preDeploy')` | Stages: `preExport`, `preDeploy`, `postDeploy`. `preExport` runs after the pre-export hook and before solutions are captured. `preDeploy` runs after the pre-deploy hook and before imports. `postDeploy` runs after post-deploy hooks and settings, so it validates the newly imported version. |
| `failOperation` | Boolean | `$true` | Stops EXPORT or DEPLOY when tests fail. When `$false`, reports are still produced and the operation continues with a warning. |
| `timeoutMinutes` | Number | `30` | Passed to Playwright as `globalTimeout`. Pipeline job limits still apply. |
| `accounts` | Array of slot names | `@()` | Named test accounts. Each slot becomes `ALM_TEST_<SLOT>_USERNAME` plus the credential names for the selected method. |
| `accountAuthentication` | String | `'Password'` | `Password` signs in with a password and, when available, a TOTP seed. `Certificate` uses Microsoft Entra ID certificate-based authentication with a Base64 PFX certificate. Both methods need a username. See [Set up test accounts](#set-up-test-accounts). |
| `environmentMode` | String | `'OptIn'` | `OptIn` runs only `environments`. `All` runs every environment except `excludedEnvironments`. |
| `environments` | Array | `@()` | Platform environment names included in `OptIn` mode. Matching is case-insensitive. DEV names are `Dev-<branch>`. |
| `excludedEnvironments` | Array | `@()` | Platform environment names skipped in `All` mode. |
| `devWorkflow` | Boolean | `$true` | Generates the manual DEV test workflow or pipeline. Requires at least one account slot. |

## Project layout

Guided setup can scaffold this layout under `tests/playwright`:

```text
tests/playwright/
  package.json
  package-lock.json
  eslint.config.mjs
  playwright.config.ts
  alm/
    auth.setup.ts
    accounts.ts
  tests/
    example.spec.ts
```

The scaffold includes lint and test scripts, the Dataverse ESLint analyzer preset and a
root `renovate.json` when the repository has no dependency update configuration.

`auth.setup.ts` signs in every configured account and saves its browser state.
`accounts.ts` exposes a fixture so one test can use several accounts:

```ts
import { test, expect } from '../alm/accounts';

test('maker submits and approver approves', async ({ accounts }) => {
  const maker = await accounts.page('maker');
  const approver = await accounts.page('approver');

  await maker.goto('/');
  // Submit a request as the maker.
  await approver.goto('/');
  // Approve it as the approver.
  expect(accounts.ids).toContain('maker');
});
```

The runner sets `ALM_TEST_ACCOUNTS` from the configured slots. It contains slot ids,
usernames, the authentication method and the names of the credential environment
variables, never their values. Each account uses `.auth/<slot>.json` in the test
folder; setup's scaffolded `.gitignore` excludes it.

## Libraries and page objects

The scaffold uses native Playwright locators, [`otpauth`](https://www.npmjs.com/package/otpauth)
for TOTP and Playwright `clientCertificates` for certificate authentication. The
helper waits for visible Entra ID fields, handles the alternate-verification link and
certificate prompts, reports the Entra ID error text, and saves storage state.
`playwright-m365-helpers` remains useful for its Canvas App frame, control, gallery,
input and connector helpers, but its `login()` helper is not used here because current
Entra ID pages expose a hidden off-screen password field that its selector clicks.

For broader Power Platform page objects, Microsoft publishes
[`power-platform-playwright-samples`](https://github.com/microsoft/power-platform-playwright-samples)
with a `ModelDrivenAppPage`, `CanvasAppPage`, `GenUxPage`, form/grid/commanding
components, waiters and Canvas flakiness helpers. It is a **Rush monorepo toolkit that
Microsoft says to clone and reference locally**, not a normal npm package. Do not install
the npm package named `power-platform-playwright-toolkit`: the registry currently serves
a `0.0.1-security` placeholder after malicious content was removed. Clone the Microsoft
repository, build the toolkit, and reference the built local package if you want it.

For certificate-based Entra authentication, the scaffold passes the account's PFX to
Chromium through Playwright's `clientCertificates` context option. This works with
[Microsoft Entra certificate-based authentication](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-certificate-based-authentication)
and needs a certificate that the tenant trusts and binds to the test account.
[`playwright-ms-auth`](https://www.npmjs.com/package/playwright-ms-auth) is an
alternative that also supports password and certificate credentials, Azure Key Vault
and cached storage state, but it does not generate TOTP codes.

## Reports and failure behavior

The runner writes an HTML report to `playwright-report/<stage>` and JUnit results to
`playwright-results/<stage>/results.xml` beside the project by default. Stages are
`preExport`, `preDeploy`, `postDeploy` and `standalone`, so deploy gates do not
overwrite each other.

The HTML report is the full interactive Playwright report, including traces for failed
tests. On GitHub Actions, every EXPORT, DEPLOY, IMPORT and TEST run attaches it as the
`playwright-report` artifact and adds a summary link to the run. Download the artifact,
extract it and open the stage folder's `index.html`; no Playwright installation is
needed. To browse traces locally instead, run `npx playwright show-trace
<path-to-trace.zip>`. On Azure DevOps, the HTML report and JUnit results are published
artifacts and the stage results also appear on the pipeline's **Tests** tab. On GitLab CI,
EXPORT, DEPLOY, IMPORT and TEST jobs publish `playwright-report/` and `playwright-results/`
artifacts and link them from the job summary.

`playwright.failOperation = $true` stops EXPORT or DEPLOY; `$false` reports and
continues. A manual DEV run always fails the workflow or pipeline when tests fail.

## Manual DEV run

Use the generated **TEST** workflow (GitHub Actions), **TEST** pipeline (Azure
DevOps) or GitLab `test` job (run a pipeline with `ALM_OPERATION=test`). Choose the
application branch whose `Dev-<branch>` environment should run,
and optionally enter a Playwright `--grep` filter. The run uploads an HTML report and
JUnit results, and fails when tests fail even if `failOperation` is `false`.

## Local run

Set the same values the pipeline uses:

```powershell
cd tests/playwright
npm ci
npx playwright install chromium
$env:ALM_TEST_BASE_URL = 'https://contoso-dev.crm.dynamics.com'
$env:ALM_TEST_ACCOUNTS = '[{"Id":"maker","Username":"maker@contoso.com","Authentication":"Password","PasswordEnvironmentVariable":"ALM_TEST_MAKER_PASSWORD","TotpEnvironmentVariable":"ALM_TEST_MAKER_TOTP_SECRET","StorageState":".auth/maker.json"}]'
$env:ALM_TEST_MAKER_PASSWORD = '<password>'
$env:ALM_TEST_MAKER_TOTP_SECRET = '<base32 seed>'
npm run test:ui
```

For certificate authentication, provide the PFX instead of a password:

```powershell
$env:ALM_TEST_ACCOUNTS = '[{"Id":"maker","Username":"maker@contoso.com","Authentication":"Certificate","CertificateEnvironmentVariable":"ALM_TEST_MAKER_CERTIFICATE","CertificatePasswordEnvironmentVariable":"ALM_TEST_MAKER_CERTIFICATE_PASSWORD","StorageState":".auth/maker.json"}]'
$env:ALM_TEST_MAKER_CERTIFICATE = '<base64 PFX>'
$env:ALM_TEST_MAKER_CERTIFICATE_PASSWORD = '<PFX password>'
npm run test:ui
```

Or use the shared entry point:

```powershell
pwsh ./pipelines/scripts/run-playwright-tests.ps1 `
  -BaseDirectory . `
  -Stage standalone `
  -EnvironmentName Dev-main `
  -BaseUrl 'https://contoso-dev.crm.dynamics.com'
```

## Security

- Use dedicated test accounts with the least privilege your tests need.
- Store passwords, TOTP seeds, certificates and PFX passwords only in GitHub, Azure
  DevOps or GitLab secret storage. On GitLab use environment-scoped masked variables; mark
  them protected only when every branch that needs them is protected.
- Never log, screenshot or commit `.auth` files, credentials, certificates or TOTP
  seeds.
- Exclude production unless the team explicitly accepts the risk; opt-in is the
  default.
- Rotate TOTP seeds, passwords, certificates and PFX passwords like any other
  automation secret.
