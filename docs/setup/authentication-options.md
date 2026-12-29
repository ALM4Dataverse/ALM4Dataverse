# Authentication Options

For each DEV or deployment environment, setup configures two different identities:

- **Application identity** (Entra app registration and its service principal): signs in
  to Dataverse and runs automation through a Dataverse application user. That user needs
  security roles, normally System Administrator and System Customizer.
- **Service account** (process owner): a real, licensed Dataverse user who owns and
  activates flows and other processes after deployment. It is separate from the
  application identity.

Using a different application identity and a different service account for each Dataverse
environment is best practice, so a compromise or license change in one cannot affect
another. Setup does not block reuse, but it warns as soon as you choose an application or
service account that another environment already uses, offering to choose again or keep
it. The same warning stays on the branch and environment step of the setup menu and under
the environment plan table until each environment has its own identities. Setup also
warns when an application authenticates with a client secret, because workload identity
federation (WIF) is strongly recommended. When you choose **Apply changes** and any
warning remains, setup lists them and lets you go back or continue. These checks are
live-only warnings `ALM-034` to `ALM-038` in
[configuration warnings](../config/configuration-warnings.md).

See [Identities and access](../concepts/identities-and-access.md) for what each identity does, how
much access it needs and who prepares it.

Both identities need access to the connections your flows use. DEPLOY turns flows on as the
application user, so [share each connection with it](../components/flows.md#prepare-connections-and-ownership).

## Service Account

Choose an existing licensed user in the environment. Optionally choose the Dataverse
business unit that contains the service account; leave it empty for the root business
unit. Setup creates or moves the user into that business unit and assigns the System
Administrator role from it.

A newly entered or reused service-account UPN is checked against the
[Microsoft criteria for enabling a user in a Dataverse environment](https://learn.microsoft.com/power-platform/admin/create-users#enable-or-disable-user-accounts).
Setup expects an enabled Entra ID user with a suitable Dynamics 365 or Power Platform
license and, when the environment has a security group, a direct member of that group.
Global and Power Platform administrators are exempt from the license and group checks.
Setup reads this information from Microsoft Graph and the Power Platform API using your
signed-in account. The check is best effort: if it fails or cannot run, setup shows the
findings and lets you edit the account or continue with what you entered. Because the
license check matches service plan names, it may not recognize a per-app plan assigned to
the environment, so treat its findings as a warning.

## Application Identity

Setup can create an application, reuse an existing one, or show instructions to create
one manually. Azure DevOps can also create or reuse a service connection. Choose one
authentication method:

- **Workload identity federation (WIF, recommended):** the CI platform and Entra exchange
  a short-lived token, so no client secret is stored. WIF requires the exact issuer and
  subject for the selected repository and environment or service connection: do not
  copy one from another repository. On GitLab, the federated credential subject names
  the branch while environment-scoped variables select the application. See the
  [GitHub federated credential setup](../config/github-secrets.md#entra-id-federated-credential-setup),
  [Azure DevOps service connection reference](../config/azdo-environment-service-connection.md)
  or [GitLab variables and secrets](../config/gitlab-variables.md#workload-identity-federation-recommended).
- **Client secret:** the application signs in with a stored secret. Track its expiry and
  rotate it before it expires; existing secret values cannot be retrieved.

Setup checks permissions before offering app creation or credential changes. Secret
rotation is deferred until Apply. When using an existing application, setup checks the
application, enterprise application (service principal), Dataverse permission and usable
credentials. If there are problems, you can continue, recheck, or enter another
application ID. Follow the manual instructions shown by setup when necessary.

See the [GitHub app registration and validation reference](../config/github-secrets.md#app-registration-permissions)
or [Azure DevOps service connection reference](../config/azdo-environment-service-connection.md).
