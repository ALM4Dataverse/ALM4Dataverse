# Configure Dynamics 365 apps

Use the optional **Configure Dynamics 365 apps** step to select app packages that
deployments must keep at a minimum version. The step shows configured apps in a
table with their selected DEV version and minimum required version. Add one
installed package at a time, or select a configured app to view and edit its
settings.

![Selected Dynamics 365 app packages and their minimum versions](./screenshots/d365-apps-configuration.png)

If more than one configured branch has a DEV environment, setup first asks which
branch to use for app discovery. The selected app list is stored in the shared
`d365Apps` section of `alm-config.psd1`.

![Choosing the branch whose DEV environment supplies the app list](./screenshots/d365-apps-source-branch.png)

Existing entries remain editable when no branch has a DEV environment, but adding
apps requires a configured DEV environment.

Choose **Add an app** to see a table of packages installed in the selected DEV
environment. Select a package to add it without a pinned minimum. The configured
apps table has a direct **Remove** action for each app; selecting an app opens its
settings:

![Choosing an installed app package from DEV](./screenshots/d365-apps-add-app.png)

![Dynamics 365 app minimum-version form and additional actions](./screenshots/d365-apps-app-actions.png)

- Select **Minimum required version** to edit it. The version prompt defaults to
  the current DEV version when available. Enter two to four numeric parts, such
  as `1.2.3.4`. The installed DEV version is shown for reference.
- **Use DEV version at EXPORT** removes an explicit minimum. The next EXPORT from
  DEV records that app's installed version in `alm-config.psd1`.
- **Remove app** removes the package from the requirements list.

An explicitly pinned minimum is retained by EXPORT. If an app has no pinned minimum,
run EXPORT from its DEV environment before BUILD; BUILD requires every configured
app to have a concrete minimum version.

Setup finds the selected branch's DEV environment and reads the app packages installed
there, using the endpoints of the configured
[`cloud`](../config/alm-config.md#cloud-selection). Your signed-in user needs permission
to view environments in the Power Platform admin center and view installed app packages
in that DEV environment. If setup cannot show the package list, check that you are signed
in to the right cloud, that the selected branch has a DEV environment, and that your
account can view that environment and its installed packages, then retry. Existing
entries remain editable without a DEV environment; only adding new apps needs one.

For the configuration shape and deployment behavior, see
[Dynamics 365 apps in the ALM configuration reference](../config/alm-config.md#dynamics-365-apps)
and [deploying](../usage/deploying.md).
