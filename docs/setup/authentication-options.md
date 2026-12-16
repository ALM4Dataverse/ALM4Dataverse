# Authentication Options

For each DEV or deployment environment, setup selects an application identity and a
licensed service account. These are different identities: the application authenticates
automation, while the service account owns processes. Optionally choose the Dataverse
business unit that contains the service account; leave it empty for the root business
unit. Setup creates or moves the user into that business unit and assigns the System
Administrator role from it. A newly entered or reused service-account UPN is checked
against the
[Microsoft criteria for enabling a user in a Dataverse environment](https://learn.microsoft.com/power-platform/admin/create-users#enable-or-disable-user-accounts):
it must be an enabled Entra ID user with an eligible Dynamics 365 or Power Platform
licence and, if the environment has a security group, a direct member of it. Global and
Power Platform administrators are exempt from the licence and group checks. Setup reads
this from Microsoft Graph and the Power Platform API using your signed-in account. If a
check fails or cannot be made, setup shows the findings and lets you edit the account or
continue with it as entered. The licence check matches service plan names and cannot see
a per-app plan allocated to the environment, so treat it as a warning.

Best practice is a different application identity and a different service account for
each Dataverse environment, so a compromise or licence change in one cannot affect
another. Setup does not block reuse, but it warns as soon as you choose an application
or service account that another environment already uses, offering to choose again or
keep it. The same warning stays on the branch and environment step of the setup menu
and under the environment plan table until each environment has its own identities. It
also warns about any application that authenticates with a client secret, because
workload identity federation (WIF) is strongly recommended. When you choose **Apply
changes** and any warning remains, setup lists them and lets you go back or continue.

Setup can create an application, reuse one, or show instructions to create one manually.
Azure DevOps can also create or reuse a service connection. WIF and client secrets are
alternatives; WIF is recommended. Setup checks permissions before offering app creation
or credential changes. Secret rotation is deferred until Apply, and existing secret
values cannot be retrieved.

When using an existing application, setup checks the application, enterprise application,
Dataverse permission and usable credentials. If there are problems, you can continue,
recheck, or enter another application ID. Follow the manual instructions shown by setup
when necessary. WIF requires the exact issuer and subject for the selected repository
and environment or service connection: do not copy one from another repository.

See the [GitHub app registration and validation reference](../config/github-secrets.md#app-registration-permissions)
or [Azure DevOps service connection reference](../config/azdo-environment-service-connection.md).
