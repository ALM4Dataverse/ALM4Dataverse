# Deploy Plug-in Managed Identities

Dataverse plug-ins can call Azure resources without stored credentials by using a
[Power Platform managed identity](https://learn.microsoft.com/en-us/power-platform/admin/managed-identity-overview).

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | A plug-in calls an Azure resource that accepts Microsoft Entra ID, and you don't want to store a secret. |
| Where is it in setup? | **Configure solutions**, then the solution's **Advanced settings** and **Managed identities** |
| Which setting is it? | `managedIdentities` on a [solution](../setup/solutions-and-solution-checker.md#solution-settings) |
| Which command? | [`solution`](../cli/solution.md) |
| What should you know first? | Plug-ins only, not flows or connectors. Each environment needs its own trust and Azure access. |

## Decide Whether You Need One

Use a managed identity when a plug-in calls an Azure resource that accepts Microsoft Entra ID, such
as Key Vault or Storage. It replaces a key or client secret in the plug-in's configuration, so there
is no secret to leak or rotate.

You take on other work instead: a signing certificate that expires, a federated credential in each
environment and an Azure role for each identity. Check these cases first:

- **The service doesn't accept Entra ID.** A managed identity can't sign in to it directly. The
  plug-in can use one to read that service's key from Key Vault.
- **A flow or custom connector makes the call.** This feature covers plug-ins only. Use a
  [connection](../concepts/settings-and-connections.md) there.
- **The plug-in only uses Dataverse.** It already has Dataverse access and needs no other identity.

The managed identity is used while the plug-in runs. Keep it separate from the
[application identity](../concepts/identities-and-access.md) that deploys the solution, so plug-in
code never holds deployment rights.

## What Each Environment Needs


The platform combines five pieces:

| Piece | Where it lives | Same in every environment? |
| --- | --- | --- |
| Authenticode-signed plug-in assembly or package | Build artifact | Yes |
| App registration or user-assigned managed identity (UAMI) | Microsoft Entra ID | Often no, for least privilege |
| Federated identity credential (FIC) | Microsoft Entra ID | No; the subject includes the environment ID and certificate hashes |
| `managedidentity` record bound to the component | Dataverse | No; it holds the target application ID |
| Azure RBAC on the target resource | Azure | No |

ALM4Dataverse automates the Dataverse side and reports the exact Entra values each
environment needs. It does not create Azure resources or role assignments. Managed
identity deployment is available in ALM4Dataverse v1.37.1 and later supported releases,
and on supported moving branches (`main`, `master`, `stable`, `latest` or `current`).
Earlier fixed versions such as `v1.28.0` do not support it: guided setup disables the
Managed identities editor and deployment reports configured `managedIdentities` entries
as unsupported. Upgrade the shared version before using this feature.

## Prerequisites

- A plug-in package or assembly that is signed with a certificate. Microsoft recommends a
  trusted issuer certificate for production.
- An Entra app registration or user-assigned managed identity in the same tenant as
  Dataverse.
- Permission to add the `managedidentity` record to the solution in DEV and to export the
  solution.
- Permission to add a federated identity credential and Azure role assignment in each
  target environment.
- PowerShell 7.2 or newer for the pipeline. GitHub deployments run on Ubuntu; Azure DevOps
  deployment stages run on Windows. GitLab jobs run on runners selected by your
  `runner.GitLab` tags or image; Package Deployer needs a Windows runner.

## Step 1: Choose the identity model

**Shared identity.** Use one application ID in every environment and add one FIC per
environment. This is the simplest setup, but development plug-ins get the same Azure access as
production. Use it only when that is acceptable.

**Per-environment identity (recommended).** Use a different application ID in each environment. Add one
`managedIdentities` entry per solution and set the application ID from a deployment
variable. ALM4Dataverse patches the exported value before import. This follows least
privilege and keeps production access out of non-production environments.

Both models use the same configuration. `applicationId` is always required, so the target
identity is explicit in every environment.

## Step 2: Create the identity

Create a user-assigned managed identity or an app registration following Microsoft's
[setup guide](https://learn.microsoft.com/en-us/power-platform/admin/set-up-managed-identity#step-1-create-an-app-registration-or-user-assigned-managed-identity).
Record the application (client) ID and tenant ID.

Do not add the FIC yet. The subject depends on the Dataverse environment and the signing
certificate, so it is created after the first deployment report.

## Step 3: Sign the plug-in

The plug-in package or assembly must have an Authenticode signature. Sign it after the
build and before it is packed into the solution. Add the signing command to the mapping's
build command, or sign it in the project's MSBuild target. Sign the exact file that the mapping
copies. Signing another copy leaves the one in the solution unsigned.

Strong naming is a different kind of signing. It identifies a .NET assembly and doesn't satisfy this
requirement.

```powershell
# Windows plug-in assembly
signtool sign /f $env:PLUGIN_SIGNING_PFX /p $env:PLUGIN_SIGNING_PASSWORD `
  /fd SHA256 /t http://timestamp.digicert.com plugins/Contoso.Plugin/bin/Release/Contoso.Plugin.dll

# NuGet plug-in package
dotnet nuget sign plugins/Contoso.Plugins/bin/Release/Contoso.Plugins.1.0.0.nupkg `
  --certificate-path $env:PLUGIN_SIGNING_PFX `
  --certificate-password $env:PLUGIN_SIGNING_PASSWORD `
  --timestamper http://timestamp.digicert.com
```

> [!NOTE]
> A timestamped signature differs each time you sign, even when the code hasn't changed. Rebuilding
> the same solution version then produces different package content, and the
> [version collision guard](building-releases.md#solution-version-collision-guard) fails BUILD.
> Increment the solution version before you rebuild.

Keep the private key in the pipeline secret store. Commit only the public certificate
(`.cer`, `.crt` or `.der`) that ALM4Dataverse uses to compute FIC values. The feature
rejects `.pfx` and `.p12` paths.

## Step 4: Create the Dataverse record in DEV

Create the `managedidentity` record and bind it to its plug-in component with the PAC
CLI while you are developing:

```powershell
pac managed-identity create `
  --component-id '00000000-0000-0000-0000-000000000000' `
  --component-type PluginPackage `
  --application-id '00000000-0000-0000-0000-000000000000' `
  --tenant-id '00000000-0000-0000-0000-000000000000' `
  --environment 'https://org.crm.dynamics.com'
```

Add the `managedidentity` record to the unmanaged solution if the command did not add
it, then export the solution. The exported source contains the DEV application ID;
ALM4Dataverse replaces it during deployment. Use the solution's unique name when adding
the record to the solution.

For a package, bind the package, not the underlying assembly. The link does not carry
between the two component types.

### Alternative: create the record with the Web API

Use the Web API directly only when the PAC command is unavailable. Create the record and
add it to the unmanaged solution in the same request by using the
`MSCRM.SolutionUniqueName` optional header. This avoids creating the record in the default
solution and forgetting to add it.

```http
POST https://<org>.crm.dynamics.com/api/data/v9.0/managedidentities
MSCRM.SolutionUniqueName: ContosoPlugins
Content-Type: application/json

{
  "name": "contoso-keyvault",
  "applicationid": "<dev-application-client-id>",
  "credentialsource": 2,
  "subjectscope": 1,
  "identitytype": 0,
  "tenantid": "<tenant-id>",
  "version": 2
}
```

| Field | Required value | Meaning |
| --- | --- | --- |
| `name` | Record name | Must match the `name` in the `managedIdentities` configuration. |
| `applicationid` | Application (client) ID | Development environment application ID; replaced for each target during deployment. |
| `tenantid` | Tenant ID | Entra tenant ID. |
| `credentialsource` | `2` | Managed identity (`IsManaged`). The feature validates this value. |
| `subjectscope` | `1` | Environment scope. The feature validates this value. |
| `identitytype` | `0` | App Registration. The feature validates this value. |
| `version` | `0`, `1` or `2` | FIC format version. Use `2` unless maintaining a legacy record. |

Bind the record to the plug-in package. Use the `pluginpackages` endpoint for a package,
or `pluginassemblies` for a traditional assembly:

```http
PATCH https://<org>.crm.dynamics.com/api/data/v9.0/pluginpackages(<package-id>)
Content-Type: application/json

{
  "managedidentityid@odata.bind": "/managedidentities(<managed-identity-id>)"
}
```

## Step 5: Configure the solution

In guided setup, open **Configure solutions** and select the solution. Choose **Advanced settings**, then
**Managed identities**, and add an identity. Setup checks that the record is in the exported solution and
lists the values each environment must supply. It leaves the solution's other settings alone.

The CLI can't edit managed identities. To maintain the file yourself, merge this property into the
solution's existing entry in `solutions`:

```powershell
@{
    name = 'ContosoPlugins'
    managedIdentities = @(
        @{
            name             = 'contoso-keyvault'
            applicationId    = '$(CONTOSO_KEYVAULT_APP_ID)'
            tenantId         = '$(AZURE_TENANT_ID)'
            certificatePath  = 'certs/contoso-plugin-signing.cer'
            certificateType  = 'TrustedIssuer'
            version          = 2
            component        = @{
                type = 'PluginPackage'
                name = 'contoso_Contoso.Plugins'
            }
            federatedCredentialCheck = 'warn'
        }
    )
}
```

Do not version `managedidentity` records as configuration data. A data
upsert writes through the Web API and creates an unmanaged layer; use this setting
so the record arrives as part of the solution.

`component` is optional. When omitted, deployment verifies that the record is bound to at
least one package or assembly. Supplying it gives a more precise error and a deterministic
PAC verification target.

`federatedCredentialCheck = 'error'` requires `certificatePath` and a resolvable
environment ID; use `warn` when the deployment identity cannot call the Power Platform API
or the preview PAC verification command.

`version` is optional. Omit it to keep the value exported from DEV. Setting `version = 2`
patches a legacy record; update the FIC in the same change because the expected subject
changes.

| Property | Required | Meaning |
| --- | --- | --- |
| `name` | Yes | Primary name of the `managedidentity` record in the solution. Names must be unique. |
| `applicationId` | Yes | Target Entra application (client) ID. A literal GUID or one `$(ENV_VAR)` placeholder. |
| `tenantId` | No | Target tenant ID. Defaults to `$(AZURE_TENANT_ID)` at deployment. |
| `certificatePath` | No | Public signing certificate used to compute FIC values. Use a `.cer`, `.crt` or `.der` file; `.pfx`/`.p12` is rejected. |
| `certificateType` | No | `TrustedIssuer` (default) or `SelfSigned` (development only). |
| `version` | No | Patch the record's FIC format version (`0`, `1` or `2`). Omit to keep the exported value. Version 2 is recommended. |
| `component.type` | No | `PluginPackage` or `PluginAssembly`. Omit to verify any bound component. |
| `component.name` | With type | Package `uniquename` or assembly simple name. |
| `federatedCredentialCheck` | No | `warn` (default), `error` or `off`. Controls FIC reporting and the optional PAC verification. |

A present `managedIdentities` array opts the solution into strict validation. Every
`managedidentity` component in the solution must have one entry, and every entry must
match one component. Use `managedIdentities = @()` to assert that a solution contains
none. Omitting the key leaves the feature off. Removing an entry while the solution still
contains the record fails deployment; remove the component from the solution in DEV and
export again. Deployment never deletes identities or bindings.

Because strict validation covers every `managedidentity` in the solution, a solution that
also contains a service endpoint or another consumer type should keep the key absent until
those component types are supported. The current component types are `PluginPackage` and
`PluginAssembly`.

## Step 6: Set environment values

Set the application ID variable in every deployment target.

**GitHub Actions**

- `CONTOSO_KEYVAULT_APP_ID`: the target environment's application (client) ID.
- `AZURE_TENANT_ID`: usually already set by the deployment identity configuration.

**Azure DevOps**

- Add the variable to the environment variable group.
- `AZURE_TENANT_ID` is usually supplied by the service connection or variable group.

**GitLab CI**

- Add the variable with `environment_scope` set to the target GitLab environment.
- `AZURE_TENANT_ID` is supplied by the same environment-scoped variables.

The values are not secrets. They are public identifiers, but keeping them in the target
environment prevents a development identity from reaching production.

### Setup warnings

Guided setup reviews the exported solution source and the current configuration before it
writes changes. The **Managed identities** editor and the solutions step warn when:

- a `$(VARIABLE_NAME)` must be set in each development or deployment environment;
- `applicationId` is a literal GUID, so every environment shares one identity;
- `federatedCredentialCheck = 'error'` is set without `certificatePath`;
- the configured record is not in `solutions/<name>/managedidentities`;
- the record exists but the configured component is not bound to it;
- the solution source contains a managed identity while `managedIdentities` is absent, or
  `@()` is asserted while a record exists.

Setup cannot verify GitHub, Azure DevOps or GitLab variable values or Entra resources; it lists
the values you must provide and leaves the runtime checks to BUILD and DEPLOY. Select **Review required
environment values and warnings** in the editor to see the full list. The managed
identity and Entra warnings are catalogued from `ALM-005` to `ALM-016` and from `ALM-035`
to `ALM-038`, with the live-only offline reasons in
[configuration warnings](../config/configuration-warnings.md).

## Step 7: Build and deploy

BUILD validates the solution package, checks the record and binding, and writes
`managed-identities.json` with certificate hashes. It fails when:

- the solution has a `managedidentity` component without a matching entry;
- an entry names a record that is not in the solution;
- the record is not bound to the configured component;
- `credentialsource` is not `2` or `subjectscope` is not `1`;
- the public certificate is missing or is a private-key container.

DEPLOY and IMPORT resolve the target values, patch the solution package, import it, and
verify the result. The deployment log includes the patch:

```text
Managed identity 'contoso-keyvault' in 'ContosoPlugins': applicationid {dev-id} -> {test-id}
```

After import it prints:

```text
Managed identity 'contoso-keyvault' in solution 'ContosoPlugins' federated identity credential
Issuer:   https://login.microsoftonline.com/<tenant-id>/v2.0
Audience: api://AzureADTokenExchange
Subject:  /eid1/c/pub/t/<encoded-tenant>/a/qzXoWDkuqUa3l6zM5mM0Rw/n/plugin/e/<environment-id>/i/<issuer-hash>/s/<subject-hash>
Certificate thumbprint: <thumbprint>
```

Use those values to create the FIC.

## Step 8: Create the federated identity credential

In the Azure portal, open the app registration or user-assigned managed identity, choose
**Certificates & secrets** > **Federated credentials** > **Add credential**, and select
**Other issuer**. Enter the issuer, audience and subject from the deployment report.

Or use Azure CLI. For a user-assigned managed identity:

```powershell
az identity federated-credential create `
  --name contoso-keyvault-test `
  --identity-name contoso-keyvault `
  --resource-group contoso-rg `
  --issuer 'https://login.microsoftonline.com/<tenant-id>/v2.0' `
  --subject '<subject-from-deployment>' `
  --audience 'api://AzureADTokenExchange'
```

For an app registration, use `az ad app federated-credential create` with the application
object ID and a parameters file containing `issuer`, `subject`, `audiences` and `name`.

The FIC name is arbitrary. Include the solution, identity and environment in the name so
rotation and audit are easier.

## Step 9: Grant Azure access

Assign the identity the least role it needs on the target resource. For example, grant
`Key Vault Secrets User` on the specific vault, not at subscription scope. Grant the role
to the application or UAMI object, not to the deployment service principal.

## Step 10: Validate

1. Confirm the deployment job completed and printed the expected FIC values.
2. Trigger the plug-in and confirm it acquires a token and reaches the Azure resource.
3. Confirm the target environment's `managedidentity` record and plug-in component are
   managed, not an unmanaged layer.
4. Confirm the FIC exists and matches the deployment report.
5. Repeat the target deployment with a new certificate before the old certificate expires,
   then remove the old FIC.

## Troubleshooting

| Symptom | Cause | Action |
| --- | --- | --- |
| `AADSTS700213: No matching federated identity record found` | The subject or issuer does not match the certificate and environment. | Re-run the deployment and copy the printed values exactly. Confirm the FIC is on the same application ID and the record uses `version = 2`. |
| `AADSTS70050: The Federated Managed Identity path is not properly formatted` | Version 1 subject with a non-ASCII or comma-containing certificate name. | Use version 2 and a FIC built from the version 2 subject. |
| `Plugin assembly must be signed with valid certificate to associate to Managed Identity` | The assembly is unsigned, or an existing unsigned assembly is being replaced and bound in one deployment. | Sign the assembly. Deploy the signed assembly once without changing the binding, then deploy the binding in the next release. |
| Plug-in fails with `ManagedIdentityServiceProviderAcquireToken` before `Execute` runs | The identity is bound to the assembly instead of the package, or the FIC is missing. | Bind `PluginPackage` for package deployments and create the FIC from the deployment report. |
| Deployment says the record is not managed | An unmanaged layer or manually created record overrides the managed solution component. | Remove the unmanaged record/layer, then redeploy the managed solution. |
| Deployment says the FIC values are unavailable | The manifest has no certificate metadata. | Add `certificatePath` for the public signing certificate and rebuild. |
| Deployment cannot resolve the Power Platform environment ID | The deployment identity cannot call the Power Platform API. | Set `ALM_DATAVERSE_ENVIRONMENT_ID` to the target Power Platform environment GUID, or use `federatedCredentialCheck = 'warn'`. |
| PAC verification is unavailable | PAC managed-identity commands are preview and may not work on Linux or for UAMI. | Keep `warn`, verify manually in the Azure portal, or use `ALM_DATAVERSE_ENVIRONMENT_ID` and the printed values. |

## Security notes

- Never commit a `.pfx`, `.p12`, certificate password or client secret. The feature rejects
  private-key certificate paths in configuration.
- `applicationid` and `tenantid` are public identifiers, but they are still environment
  configuration. Do not commit production values to a shared branch.
- Prefer a separate identity per environment, or at minimum separate production and
  non-production identities.
- Grant Azure roles on the narrowest resource scope.
- Certificate rotation changes the FIC subject. Create the new FIC before removing the old
  one.

## Limitations

- Public cloud is assumed. Sovereign cloud FIC values are not supported by this repository
  today.
- The supported identity type is App Registration (`identitytype = 0`), including a
  user-assigned managed identity's app registration. Agent identities are not covered.
- The supported component types are `PluginPackage` and `PluginAssembly`. Service endpoints
  and other managed identity consumers are not covered. A solution that contains one of
  those consumers should keep `managedIdentities` absent until the type is supported.
- The feature does not create Azure resources, federated identity credentials or role
  assignments. It reports the values and optionally verifies the credential.
- Removing a managed identity is a source change. Remove it from the solution in DEV and
  export again; deployment never deletes a record or binding.
- Editing a packed solution file is necessary to substitute environment-specific values.
  The change is limited to the existing `managedidentity` elements, but Microsoft's
  supported-customizations guidance does not explicitly cover this deployment pattern.
