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
effects and limitations as in browser mode.

Setup also uses the console automatically for unattended `-Commit` and `-PreviewOnly`
runs, for a remote shell without a local browser, or if the browser page cannot start.
Azure Cloud Shell and Dev Containers can use the browser through a forwarded port; see
[launch options](automated-setup.md#run-in-azure-cloud-shell).
