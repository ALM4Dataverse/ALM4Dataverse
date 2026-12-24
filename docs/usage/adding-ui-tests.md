# Adding Playwright UI Tests

ALM4Dataverse packages your Playwright project in BUILD. [Choose the test stages and accounts](../setup/playwright-tests.md) before relying on a green run. Tests are off by default.

| Stage | What the run exercises |
| --- | --- |
| `preExport` | The development app after the pre-export hook, before capture. |
| `preDeploy` | The existing target after the pre-deploy hook, before solution import. A pass cannot validate the incoming package. |
| `postDeploy` | The newly deployed app after post-deployment settings. Select this explicitly to test the change. |
| `standalone` | The selected development app on demand through the manual test job. |

When enabled, the default `runOn` selection is `preExport` and `preDeploy`. Select environments too. Review [report and failure behavior](#reports-and-failure-behavior) before using the results as a gate.

> **Concepts first:** browser tests are the end-to-end layer of a test portfolio —
> few, high-value journeys run as representative personas, with flakiness treated as a
> defect. See [testing and validation](https://alm4dataverse.github.io/enterprise-alm-for-power-platform/stable/testing-validation/) in the Enterprise
> ALM guide for where this layer sits beside unit and integration tests.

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

## Account slots

A slot is a name such as `maker`, `approver` or `reader`. Every environment fills the
same slots with its own users. `playwright.accountAuthentication` selects one method
for all slots:

- **Password** requires a username and password. A TOTP secret is optional only for
  accounts without MFA; **password-only accounts are strongly discouraged**. Enable
  MFA and configure an authenticator app TOTP seed. See
  [OATH/TOTP token setup](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-mfa-manage-oath-tokens).
- **Certificate** requires a username and a Base64 PFX certificate. The PFX password
  is optional. See
  [certificate-based authentication setup](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-certificate-based-authentication)
  and
  [configure certificate authorities](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-configure-certificate-authorities).

Both methods need a dedicated test account. Follow
[Set up test accounts](../config/alm-config.md#set-up-test-accounts) for the Microsoft
Entra ID configuration, including enabling MFA or certificate-based authentication and
mapping the certificate to the account. Strongly prefer TOTP MFA or certificate
authentication over password-only access.

> [!IMPORTANT]
> The scaffold never overwrites existing files. A project created before certificate
> support needs the current `alm/auth.setup.ts` and `alm/accounts.ts`, or the
> certificate handling merged into its own helper, before `accountAuthentication` is
> set to `Certificate`.

The scaffolded sign-in helper handles the standard Entra ID username, password, TOTP,
certificate and "Stay signed in?" prompts. It also reports the Entra ID error text when
an account or credential is rejected. Tenant branding or a custom sign-in policy can
change the fields; update the selectors in `alm/auth.setup.ts` if needed. Push
notifications and number matching cannot be completed unattended.

## Test sign-in from setup

Guided setup's **Test account sign-in** action runs the local auth project for one
slot or all slots. It uses the values entered in the current setup run, so existing
secrets that were not re-entered cannot be tested. Missing Node.js, dependencies,
browsers or project files, and failed sign-ins, are warnings only; they never block
setup.

![Choosing the environment for an account sign-in test](../setup/screenshots/playwright-tests-account-test.png)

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
artifacts and the stage results also appear on the pipeline's **Tests** tab.

`playwright.failOperation = $true` stops EXPORT or DEPLOY; `$false` reports and
continues. A manual DEV run always fails the workflow or pipeline when tests fail.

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
- Store passwords, TOTP seeds, certificates and PFX passwords only in GitHub or Azure
  DevOps secret storage.
- Never log, screenshot or commit `.auth` files, credentials, certificates or TOTP
  seeds.
- Exclude production unless the team explicitly accepts the risk; opt-in is the
  default.
- Rotate TOTP seeds, passwords, certificates and PFX passwords like any other
  automation secret.

See the [configuration reference](../config/alm-config.md#playwright-ui-tests) and
[setup guide](../setup/playwright-tests.md).
