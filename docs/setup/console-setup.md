# Console Mode Setup

Console mode follows the same setup steps and offers the same choices as the browser
wizard. Start with [Automated Setup](automated-setup.md), then run the downloaded script
with `-Console`:

```powershell
.\setup-github.ps1 -Console
```

For Azure DevOps, use `.\setup-azdo.ps1 -Console` instead.

Select menu items and answer prompts in the terminal. Return to the setup map after each
step; complete the required steps before applying. Use the displayed help and navigation
choices to get guidance or return to an earlier prompt. Preview and Apply have the same
effects and limitations as in browser mode. The console [project dashboard](project-dashboard.md#configuration-warnings-and-errors)
shows configuration warnings and errors above the branch list and offers **Review
warnings and errors** in its menu.

For unattended runs, `-PreviewOnly` shows the changes without publishing and `-Commit`
publishes them without interactive prompts; both need the setup script parameters described
in [setup script parameters](../config/pipelines.md#setup-script-parameters). Setup also
uses the console automatically for a remote shell without a local browser, or if the
browser page cannot start. Azure Cloud Shell and Dev Containers can open the browser
through a forwarded port; see [Cloud Shell and Dev Container instructions](automated-setup.md#run-in-azure-cloud-shell).
To run a reviewed release without saving the script first, see
[alternative launch options](alternative-launch-options.md).
