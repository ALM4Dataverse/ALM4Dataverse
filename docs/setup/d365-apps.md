# Dynamics 365 Apps

Declare the Dynamics 365 app packages your application needs, and the lowest version of
each. DEPLOY installs or updates them before it changes anything else.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | Your solutions need Dynamics 365 apps, such as Sales, at a minimum version in every environment. |
| Where is it in setup? | **Configure Dynamics 365 apps** |
| Which setting is it? | `d365Apps` |
| Which command? | [`d365-app`](../cli/d365-app.md) |
| What should you know first? | It installs and updates. It doesn't remove an app or go back to an older version. |

## Configure in guided setup

Use the optional **Configure Dynamics 365 apps** step in GitHub or Azure DevOps guided setup.
GitLab guided setup does not expose this editor; edit `d365Apps` in `alm-config.psd1` or use
the `alm4d d365-app` commands, then run APPLY-CONFIG. GitLab jobs use the same deployment
identity and PowerShell 7 runtime for installing and updating apps.

![Selected Dynamics 365 app packages and their minimum versions](screenshots/d365-apps-configuration.png)

If more than one configured branch has a DEV environment, setup first asks which
branch to use for app discovery. The selected app list is stored in the shared
`d365Apps` section of `alm-config.psd1`.

![Choosing the branch whose DEV environment supplies the app list](screenshots/d365-apps-source-branch.png)

Existing entries remain editable when no branch has a DEV environment, but adding
apps requires a configured DEV environment.

Choose **Add an app** to see a table of packages installed in the selected DEV
environment. Select a package to add it without a pinned minimum. The configured
apps table has a direct **Remove** action for each app; selecting an app opens its
settings:

![Choosing an installed app package from DEV](screenshots/d365-apps-add-app.png)

![Dynamics 365 app minimum-version form and additional actions](screenshots/d365-apps-app-actions.png)

- Select **Minimum required version** to edit it. The version prompt defaults to
  the current DEV version when available. Enter two to four numeric parts, such
  as `1.2.3.4`. The installed DEV version is shown for reference.
- **Use DEV version at EXPORT** removes an explicit minimum. The next EXPORT from
  DEV records that app's installed version in `alm-config.psd1`.
- **Remove app** removes the package from the requirements list.

Setup finds the selected branch's DEV environment and reads the app packages installed
there, using the endpoints of the configured
[`cloud`](platform-limitations.md#cloud-selection). Your signed-in user needs permission
to view environments in the Power Platform admin center and view installed app packages
in that DEV environment. If setup cannot show the package list, check that you are signed
in to the right cloud, that the selected branch has a DEV environment, and that your
account can view that environment and its installed packages, then retry. Existing
entries remain editable without a DEV environment; only adding new apps needs one.

## Configure from the CLI

Use the package's unique name, not its display name. Leave out the version to let EXPORT record the one
installed in DEV:

```powershell
./alm4d.ps1 d365-app add msdyn_SalesApp
./alm4d.ps1 d365-app add msdyn_CustomerService --minimum-version 1.0.0.0
```

## Settings

Setup and the CLI write the list to `alm-config.psd1`:

```powershell
d365Apps = @(
    # EXPORT fills minimumVersion from the connected development environment.
    @{ uniqueName = 'msdyn_SalesApp' }

    # Keep an explicit lower bound instead of following the DEV version.
    @{ uniqueName = 'msdyn_CustomerService'; minimumVersion = '1.0.0.0' }
)
```

Versions must have two to four numeric parts, such as `1.0.0.4`. BUILD requires
every configured app to have a minimum version, so run EXPORT from DEV before
building after adding an entry without `minimumVersion`. The EXPORT pipeline commits
the updated config along with other export changes. Use the
[D365 Apps Matrix](https://github.com/sss-dclemente/sss-pptb/tree/main/tools/d365-apps)
or the [Power Platform app-management API](https://learn.microsoft.com/en-us/rest/api/power-platform/appmanagement/applications/get-environment-application-package)
to find package unique names.

## What DEPLOY does

DEPLOY checks all configured apps before making other deployment changes. An app
already at or above its minimum is left alone. If it is missing or below minimum,
DEPLOY installs the newest version the target environment offers, then waits for
the operation and verifies the installed version. The API does not select a
specific version: the available package must meet the configured minimum or
deployment stops before installing any app. Packages requiring a custom upgrade
path are not upgraded automatically. An app package installation cannot be rolled
back; an install failure can leave earlier app installations completed even though
the remaining deployment did not proceed. Installing a package can import or
upgrade its solutions and components. `importTimeoutSeconds` limits each app
installation operation as well as each solution import.

## Permissions

Environment resolution requires the pipeline identity to have the Power Platform API
`EnvironmentManagement.Environments.Read` permission. App package reads require
`AppManagement.ApplicationPackages.Read`. Deployment also requires
`AppManagement.ApplicationPackages.Install` and permission to administer the
target environment. Environment Analysis reads installed and available versions
without changing the target; missing API access is reported as unassessed. For user-context authentication, grant the corresponding delegated Power Platform
API permissions. ALM4Dataverse pipelines use a service principal; register it with
Power Platform and assign an RBAC role that grants the required access, following
Microsoft's [Power Platform API authentication](https://learn.microsoft.com/en-us/power-platform/admin/programmability-authentication-v2)
and [RBAC role assignment](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment)
guidance. The role also needs permission to administer apps in the target environment.
