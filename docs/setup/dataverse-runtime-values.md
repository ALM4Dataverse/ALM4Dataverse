# Dataverse Environment Values

Guided setup discovers connection references and environment-variable definitions in
the solutions you select. It does not read existing Dataverse values. You provide the
target-specific values for each configured environment, including DEV, BUILD validation,
and deployment targets.

## Find And Edit Values

Open **Choose branches and environments**. Each configured environment has an indented
**Environment variable and connection reference values** item beneath it. The item shows
how many required values are missing. If any are missing, the item shows an amber warning
icon and says **action needed**. Before applying changes, setup lists each warning and
lets you return to review it or continue anyway. The warning remains until the required
values are saved by the provider.
Select the item to view or edit the connection references and environment variables
required by the selected solutions.

Connection references always need a target connection ID. An environment variable with
a default value is optional; setup still lets you override it for a target. Values are
independent for each environment. When you change the selected solutions, setup refreshes
the list of values to manage. Values for deselected solutions are removed from provider
storage when you apply. Clear a non-sensitive override to remove it from provider storage
and use the solution default.

![Environment menu with a missing Dataverse value](./screenshots/dataverse-runtime-values-menu.png)

![Selected solution Dataverse values](./screenshots/dataverse-runtime-values-editor.png)

## Where Values Are Stored

Setup writes non-sensitive values to provider variables and sensitive environment-variable
values to provider secrets. Values are never written to `alm-config.psd1` or generated
pipeline files.

- **GitHub:** values are saved to the target GitHub environment. Setup generates the
  explicit `secrets-json` mappings needed to pass sensitive values to the actions.
  Without GitHub environments, the repository-variable prefix setting controls
  whether non-sensitive Dataverse values are target-specific or shared across targets.
  Enable the prefix when targets need independent values.
- **Azure DevOps:** values are saved to the target `Environment-<name>` variable group.
  Setup adds selected sensitive variable names to the generated callers' `secretVariables`
  lists so Azure DevOps exposes them to the deployment tasks.

Sensitive values are entered with masked input. Setup can confirm that a provider secret
exists, but it cannot display its contents. Choose to keep an existing secret or replace
it. For the exact variable names and manual configuration options, see the
[GitHub secrets and variables reference](../config/github-secrets.md) and
[Azure DevOps variable-group reference](../config/azdo-environment-variable-group.md).

Use the connection ID from the target environment, not the Dataverse connection-reference
record ID. Confirm each value belongs to the intended target before applying setup.
