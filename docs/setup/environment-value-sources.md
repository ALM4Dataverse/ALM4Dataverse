# Environment Value Sources

GitHub and Azure DevOps variables and secrets are the recommended default for per-environment
values. On GitHub they live in environment variables and secrets (or prefixed repository
variables and explicitly mapped repository secrets); on Azure DevOps they live in encrypted
variable groups. Guided setup and the shared runtime also let you configure **variables**
and **secrets** separately, globally for every environment and with optional
per-environment overrides. The behaviour — repository file format, Key Vault convention,
precedence, reserved names and runtime loading — is in
[Environment value sources](../usage/environment-value-sources.md).

In guided setup, open **Advanced** and select **Configure environment value sources**,
or use `alm4d value-source show/set/remove` from the CLI. The main screen shows the
default variables source, the default secrets source, and any environment overrides in a
form and table. Default GitHub or Azure DevOps storage is marked as recommended.

![Advanced settings with Configure environment value sources](./screenshots/github-advanced-settings.png)

![Environment variables and secrets storage screen showing the default sources and an environment override](./screenshots/environment-value-sources-editor.png)

## Variables source editor

Switch the source, edit the file path, and choose a branch for the values file. Setup
defaults to the repository default branch and recommends a separate values branch;
choosing the current branch shows the warning `ALM-030` described in
[configuration warnings](../config/configuration-warnings.md). See
[Variables Sources](../usage/environment-value-sources.md#variables-sources).

![Default variables source editor with repository file path and branch fields](./screenshots/environment-value-sources-variables-editor.png)

![Variables file branch choice with current branch marked not recommended](./screenshots/environment-value-sources-variables-branch.png)

## Key Vault secrets editor

Pick an accessible vault or enter a name manually, configure the secret-name convention,
and edit per-variable mappings: use the convention, pick a secret from the vault list,
enter a name or template manually with placeholders, or disable the variable. See
[Azure Key Vault Secrets](../usage/environment-value-sources.md#azure-key-vault-secrets).

![Default secrets source editor with Key Vault name, convention template and fallback settings](./screenshots/environment-value-sources-secrets-editor.png)

![Key Vault secret mapping screen listing sensitive runtime variables and their mappings](./screenshots/environment-value-sources-keyvault-secrets.png)
