# Configure Dynamics 365 apps

Use the optional **Configure Dynamics 365 apps** step to select app packages that
deployments must keep at a minimum version. The step uses the setup menu: add one
installed package at a time, then select an app to pin or remove it.

![Selected Dynamics 365 app packages and their minimum versions](./screenshots/d365-apps-configuration.png)

If more than one configured branch has a DEV environment, setup first asks which
branch to use for app discovery. The selected app list is stored in the shared
`d365Apps` section of `alm-config.psd1`.

![Choosing the branch whose DEV environment supplies the app list](./screenshots/d365-apps-source-branch.png)

Existing entries remain editable when no branch has a DEV environment, but adding
apps requires a configured DEV environment.

Choose **Add an app** to list packages installed in the selected DEV environment.
The list shows each package's unique name and current version. Selecting a package
adds it without a pinned minimum. Select an app in the configuration menu to open
its actions:

![Choosing an installed app package from DEV](./screenshots/d365-apps-add-app.png)

![Dynamics 365 app version and removal actions](./screenshots/d365-apps-app-actions.png)

- **Set minimum version** opens a version prompt, defaulted to the current DEV
  version when available. Enter two to four numeric parts, such as `1.2.3.4`.
- **Use DEV version at EXPORT** removes an explicit minimum. The next EXPORT from
  DEV records that app's installed version in `alm-config.psd1`.
- **Remove app** removes the package from the requirements list.

An explicitly pinned minimum is retained by EXPORT. If an app has no pinned minimum,
run EXPORT from its DEV environment before BUILD; BUILD requires every configured
app to have a concrete minimum version.

Setup reads installed packages through the Power Platform API. The signed-in setup
user needs access to list environments and read app packages, including
`EnvironmentManagement.Environments.Read` and
`AppManagement.ApplicationPackages.Read`. If setup cannot read the package list,
verify API access and the selected branch's DEV environment, then retry.

For the configuration shape and deployment behavior, see
[Dynamics 365 apps in the ALM configuration reference](../config/alm-config.md#dynamics-365-apps)
and [deploying](../usage/deploying.md).
