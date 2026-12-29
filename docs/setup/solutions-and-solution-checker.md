# Solutions And Solution Checker

In **Configure solutions**, choose a branch with a DEV environment, add unmanaged
solutions and order them by dependency. The selected solutions appear as rows in the menu
table. Select a row to open **Advanced settings** and other actions, or use the row's
**Remove**, **Move up** and **Move down** controls to change the list directly. In the
console, select a row and choose the matching action from its menu. The editor supports
managed or unmanaged deployment, a
service-account configuration key, Code App paths and publish method, Power Pages Code
Site paths, managed identity records, and per-solution
Solution Checker overrides. The advanced editor shows each current value in a read-only
form with its own Edit action; Done remains below the fields. Existing mappings and
unrelated checker settings are retained. Code App and Code Site paths are validated;
[component mappings](component-mappings.md) can also discover and edit them.

Not sure where to split your solutions, or whether to split them at all? See
[Solutions](../concepts/solutions.md). Before you export one, check that it
[includes only what you own](../concepts/solution-layers.md#include-only-what-you-own).

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | Always. A release needs at least the list of solutions to export and deploy. |
| Where is it in setup? | **Configure solutions**, and **Configure Solution Checker** for its options |
| Which setting is it? | `solutions` and `solutionCheck` |
| Which command? | [`solution`](../cli/solution.md), [`solution-check`](../cli/solution-check.md) |
| What should you know first? | Order matters. A solution must come after the ones it depends on. |

## Configure from the CLI

```powershell
./alm4d.ps1 solution add MySolution --code-app code-apps/customer-portal
./alm4d.ps1 solution set MySolution --service-account-key MySolutionServiceAccountUpn
./alm4d.ps1 solution move MySolution --after ContosoCore
```

[`alm4d solution`](../cli/solution.md) doesn't edit managed identities or a solution's checker overrides.
Use guided setup for those.

## Solution settings

Setup and the CLI write these properties to the `solutions` list in `alm-config.psd1`:

```powershell
solutions = @(
    @{
        name                      = 'MySolution'
        deployUnmanaged           = $false  # Optional
        serviceAccountUpnConfigKey = 'MySolutionServiceAccountUpn'  # Optional
        codeApps                  = @('code-apps/customer-portal')  # Optional
        codeAppPublishMethod     = 'solution'  # Optional: 'solution' (default) or 'pac'
    }
)
```

- `name` (required): Dataverse unique solution name, not display name; must match `solutions/<name>` in source control.
- `deployUnmanaged` (optional, default: false): Boolean indicating whether to deploy the unmanaged version instead of managed. Environment Analysis selects the same package for each solution and reports its kind and path.
- `unmanagedCleanup` (optional, default: `'Remove'`): What an unmanaged import does with target components missing from the package: `'Remove'` or `'Delete'`. See [Unmanaged cleanup](#unmanaged-cleanup).
- `serviceAccountUpnConfigKey` (optional, default: 'DataverseServiceAccountUpn'): Name of the environment configuration key containing the service account UPN to use when activating processes in this solution
- `codeApps` (optional): One or more code app project directories, relative to the repository root, to build and publish with this solution. Each project must contain `package.json`, `package-lock.json` (or `npm-shrinkwrap.json`), and `power.config.json`. BUILD and IMPORT run `npm ci` followed by `npm run build`, then include only `power.config.json` and the configured `buildPath` output in the artifacts. Project metadata, dependencies, `.git`, and linked/reparse paths are not deployment inputs and are never copied. Runtime files are rejected, case-insensitively, when their names are `.env` or `.env.*`, `.npmrc`, `credentials.json` or `serviceAccount.json`; start with `id_rsa`, `id_ecdsa` or `id_ed25519` (alone or followed by `.`, `_` or `-`); have a `private-key`, `private_key`, `privatekey`, `client-secret`, `client_secret` or `clientsecret` base name; or use the `.p8`, `.jks`, `.cert`, `.cer`, `.crt`, `.der`, `.pem`, `.key`, `.pfx` or `.p12` extension. This is a filename policy, not arbitrary secret-content detection. The dependency installer ensures the configured `nodeVersion` and npm are available only when BUILD/IMPORT has at least one code app. Do not also list code app directories in `assets`. An empty list means the solution has no Code Apps; Environment Analysis reports that as not configured.
- `codeAppPublishMethod` (optional, default: `'solution'`): `'solution'` patches each built app's files and package URIs into its existing Code App component in the solution ZIP before any solution is imported. The app must already be present as a root component in that solution, with a matching `appDisplayName` in its `power.config.json`; otherwise deployment fails before importing any solution. `'pac'` retains the `pac code push` method after import.
- `codeSites` (optional): One or more Power Pages single-page-application project directories, relative to the repository root, built and uploaded with `pac pages upload-code-site`. See [Power Pages code sites](classic-power-pages.md#power-pages-code-sites).
- `solutionCheck` (optional): Per-solution PAC checker settings merged with global `solutionCheck` settings (see below). Set `solutionCheck.enabled = $false` to skip checking a specific solution.
- `mappings` (optional): Ordered SolutionPackager mapping entries used during BUILD and EXPORT; each entry may include the build command that produces its source during BUILD; see [Build Processing](component-mappings.md#mapping-reference).

### Unmanaged cleanup

**Unmanaged cleanup** chooses what happens to components in a target unmanaged solution
that are missing from the imported package. **Remove** is the default and only unlinks
their solution membership; **Delete** also deletes unshared components when a safe live
delete operation resolves. Components in another solution are always only unlinked.
The option requires an ALM4Dataverse version that supports stale unmanaged component
cleanup; setup hides it for older versions. It has no effect on managed deployments, where an
[upgrade](../concepts/solutions.md#install-update-or-upgrade) removes components instead. Components in another solution, system or
managed metadata, and anything whose shared membership, layers, dependencies or delete
target cannot be verified are never deleted; only this solution's membership is removed.

![Unmanaged cleanup choices in the advanced solution settings](screenshots/solution-unmanaged-cleanup.png)

Deployment prints the plan before staging, writes `unmanaged-cleanup-report.json` and checks
that the removal worked. Environment Analysis previews it.

### Managed and unmanaged packages

`BUILD` packs both managed and unmanaged packages. `DEPLOY` selects the package using `deployUnmanaged`; `IMPORT` always selects unmanaged packages for every solution. Environment Analysis selects the same package as DEPLOY and reports the package kind and path in its JSON and Markdown reports; a direct analysis run can also pass `-UseUnmanagedSolutions` to force unmanaged selection like IMPORT. Use [managed deployment outside development](../concepts/solutions.md#use-managed-solutions-outside-development) unless you have a specific reason not to.

### Code App publishing

The default `'solution'` method avoids calling the Power Platform API during deployment.
This is useful when the pipeline identity does not have the broader Power Platform API
RBAC assignment required by PAC's push operation. Dataverse application-user roles alone
don't grant access to that API, and the documented RBAC assignment is not scoped to a
single environment. If using `codeAppPublishMethod = 'pac'`, authorize the identity with
an appropriate Power Platform API RBAC role (rather than relying on Entra application
permissions alone), following Microsoft's [authentication guidance](https://learn.microsoft.com/en-us/power-platform/admin/programmability-authentication-v2)
and [RBAC role assignment tutorial](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment).

BUILD and IMPORT install locked dependencies and run each configured app's
`npm run build` script before packaging it. DEPLOY uses that built output from the
selected artifact. With the default `'solution'` method, it updates the app files and
manifest in the solution package before import. With `'pac'`, deployment runs
`pac code push` after publishing Dataverse customizations, targeting the current
environment and the owning solution. PAC uses the authentication established by the
normal connection step.
Dataverse `canvasapp` row CRUD can update metadata, but the `assets` file column is marked
non-creatable and non-updatable; direct row updates cannot publish or replace the app's
code.

### Process owners

The service account is a real Dataverse user used to own and activate processes, not the
application user used to authenticate.

> [!NOTE]
> Supply the selected key in the runner
> environment; deployment uppercases it before reading it. For example,
> `serviceAccountUpnConfigKey = 'ContosoFlowOwner'` requires `CONTOSOFLOWOWNER`. This matters
> on Linux, where environment variables are case-sensitive. See the
> [Azure DevOps variable reference](../config/azdo-environment-variable-group.md),
> [GitHub variable reference](../config/github-secrets.md) or
> [GitLab variable reference](../config/gitlab-variables.md).

### Managed identities

Managed identity settings require ALM4Dataverse v1.37.1 or a branch that follows automatic
updates and includes support for them. When the configured version does not support them,
setup hides this editor and version validation reports any configured `managedIdentities`
entries as unsupported for that version.

The **Managed identities** editor lists the identities configured for the solution. Each
entry must match a managed identity record that is already a component of the exported
solution. Use `$(VARIABLE_NAME)` placeholders for application and tenant IDs so deployment
can replace the development identity with the target environment's values. Select
**Review required environment values and warnings** inside the editor to see the
environment values deployment must provide and any validation warnings, such as a literal
application ID or a missing solution record. See
[Deploy plug-in managed identities](../usage/managed-identities.md) for record
requirements, validation rules and certificate options.

![Managed identities editor](screenshots/solution-managed-identities.png)

## Solution Checker

`BUILD` can run `pac solution check` against packed solution zip files and fail the build based on a configurable severity threshold.

The optional **Configure Solution Checker** step edits global checker settings: whether
checking runs, geography, failure threshold, rule set, excluded files, rule overrides and
concurrency. Its read-only form shows effective values and whether each is inherited;
choose Edit beside a setting to change it. Per-solution settings inherit global values
unless overridden. Clear an override to inherit again; reset global settings to return to
shipped defaults.

If you do not review the checker step, setup turns Solution Checker on automatically when
BUILD validation is enabled for any branch, and leaves it off otherwise. Once you review
the step, setup saves the values you choose. Preview shows the effective checker
configuration.

From the CLI, change the global settings with `alm4d solution-check set`:

```powershell
./alm4d.ps1 solution-check set --enabled on --geo Europe --fail-threshold Critical --max-parallel 4
```

- Global settings are defined in top-level `solutionCheck`.
- Per-solution settings are defined in `solutions[].solutionCheck`.
- They are merged, so you can set shared defaults globally and only override what differs per solution.
- Arrays (`excludedFiles`, `ruleLevelOverride`) are merged by concatenation.
- `ruleSet = 'none'` means `--ruleSet` is omitted.

### Global settings in the config file

```powershell
solutionCheck = @{
    enabled = $true
    geo = 'Europe'
    failThreshold = 'Critical'
    ruleSet = 'Solution Checker'
    excludedFiles = @(
        'CanvasApps/**/*.msapp'
    )
    ruleLevelOverride = @(
        @{ Id = 'meta-remove-dup-reg'; OverrideLevel = 'Medium' }
    )
    maxParallel = 4
}
```

### Per-solution overrides in the config file

```powershell
solutions = @(
    @{
        name = 'ContosoCore'
        solutionCheck = @{
            enabled = $true
            failThreshold = 'High'
            ruleSet = 'none'
        }
    },
    @{
        name = 'LegacySolution'
        solutionCheck = @{
            enabled = $false
        }
    }
)
```

### Checker settings

| Setting | Scope | Description |
| --- | --- | --- |
| `enabled` | Global + Solution | Enables/disables checker. Build runs checks only for solutions where merged `enabled` is `$true`. |
| `geo` | Global + Solution | PAC checker geography, e.g. `Europe`, `UnitedStates`, `Japan`. |
| `failThreshold` | Global + Solution | Build fails when findings include this severity or higher. Values: `Critical`, `High`, `Medium`, `Low`, `Informational`. Default: `Critical`. |
| `ruleSet` | Global + Solution | PAC rule set (for example `Solution Checker`, `AppSource Certification`, or GUID). Use `none` to omit `--ruleSet`. |
| `excludedFiles` | Global + Solution | One or more glob patterns. Patterns are expanded to concrete file paths before calling PAC `--excludedFiles`. |
| `ruleLevelOverride` | Global + Solution | Rule override definitions. Supported formats: JSON file path, hashtable, or array of rule override objects. |
| `maxParallel` | Global | Maximum number of solutions checked in parallel. Default: `4`. |

The other shipped defaults are `enabled = $false`, `geo = 'Europe'`, `ruleSet = 'Solution Checker'`, `excludedFiles = @()`, and `ruleLevelOverride = @()`. Severities are ordered `Critical`, `High`, `Medium`, `Low`, `Informational`. `maxParallel` is a global setting, even when a per-solution hashtable includes that key.

Relative exclusion patterns are resolved from `solutions/<name>` using PowerShell file
matching; unmatched patterns produce warnings.

> [!TIP]
> Prefer inline rule-override objects when portability matters. A JSON override path is
> passed to PAC as supplied, so it must be valid from the build's working directory.

### Authentication behavior for solution check

BUILD initializes one PAC profile before running enabled checks. The sign-in mode
matches the pipeline identity:

- A configured `AZURE_CLIENT_SECRET` uses the client ID and tenant service principal.
- GitHub Actions OIDC uses `--githubFederated` with the client ID and tenant.
- Azure DevOps federation without a federated-token file uses `--azureDevOpsFederated`.
- GitLab OIDC materializes the job's `ALM_OIDC_TOKEN` into
  `AZURE_FEDERATED_TOKEN_FILE`; PAC uses `--managedIdentity` with that token file.
- Otherwise PAC uses `--managedIdentity`, which reads Default Azure Credential
  (for example Azure CLI sign-in, managed identity, or a workload identity token file).

If no non-interactive Azure identity context is available, solution check fails with a
clear error. BUILD validation is the usual way a GitHub Actions or GitLab CI run receives
the environment-scoped identity.

> [!NOTE]
> The connection step also initializes PAC auth unconditionally so future PAC-based operations can reuse the same behavior.

### Reports and failure visibility

When solution checks run, build output includes `solution-check/` artifacts:

- `solution-check/summary.md`
- `solution-check/solution-check-summary.json`
- per-solution logs and PAC output folders

Azure DevOps and GitHub build templates upload a dedicated `solution-check-report` artifact for easy viewing. GitLab build jobs include `solution-check/` under the BUILD `artifacts/` job artifact and include the report in the job summary.
