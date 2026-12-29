# Run The Setup Script

Use the script when you can't use XrmToolBox, you prefer a command line, or you want to run setup in
Azure Cloud Shell. It opens the same [guided setup](automated-setup.md#guided-setup-steps) in your browser.

| Where you run it | What you need |
| --- | --- |
| Windows | Windows PowerShell 5.1 or PowerShell 7 |
| Linux | PowerShell 7 and Git |
| [Azure Cloud Shell](#run-in-azure-cloud-shell) | Nothing to install. Choose PowerShell |
| [Dev Container](#run-in-a-dev-container) | The container supplied with ALM4Dataverse |

Your computer needs network access to GitHub, Azure DevOps or GitLab and to Microsoft services. On Windows, GitHub
setup can download a temporary GitHub CLI if you don't have it. GitLab setup reads `GITLAB_TOKEN`, `GL_TOKEN` or
`GITLAB_PAT`, or asks the signed-in GitLab CLI for the token.

## Download, Check And Run

Choose a [release](https://github.com/ALM4Dataverse/ALM4Dataverse/releases) and replace `vX.Y.Z` with its tag. The
commands download the script and check that it matches the published checksum before running it. Work in an empty folder,
and read the script first if your organization requires it.

**GitHub Actions**

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
$assetName = 'setup-github.ps1'
$releaseBase = "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag"
Invoke-WebRequest "$releaseBase/$assetName" -OutFile "./$assetName"
Invoke-WebRequest "$releaseBase/SHA256SUMS" -OutFile './SHA256SUMS'
$expectedHash = (Get-Content './SHA256SUMS' | Where-Object { $_ -match "  $([regex]::Escape($assetName))$" } | Select-Object -First 1) -replace '  .*$', ''
if ((Get-FileHash "./$assetName" -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedHash) {
    throw "SHA256SUMS verification failed for $assetName."
}
.\setup-github.ps1
```

**Azure DevOps**

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
$assetName = 'setup-azdo.ps1'
$releaseBase = "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag"
Invoke-WebRequest "$releaseBase/$assetName" -OutFile "./$assetName"
Invoke-WebRequest "$releaseBase/SHA256SUMS" -OutFile './SHA256SUMS'
$expectedHash = (Get-Content './SHA256SUMS' | Where-Object { $_ -match "  $([regex]::Escape($assetName))$" } | Select-Object -First 1) -replace '  .*$', ''
if ((Get-FileHash "./$assetName" -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedHash) {
    throw "SHA256SUMS verification failed for $assetName."
}
.\setup-azdo.ps1
```

**GitLab CI**

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
$assetName = 'setup-gitlab.ps1'
$releaseBase = "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag"
Invoke-WebRequest "$releaseBase/$assetName" -OutFile "./$assetName"
Invoke-WebRequest "$releaseBase/SHA256SUMS" -OutFile './SHA256SUMS'
$expectedHash = (Get-Content './SHA256SUMS' | Where-Object { $_ -match "  $([regex]::Escape($assetName))$" } | Select-Object -First 1) -replace '  .*$', ''
if ((Get-FileHash "./$assetName" -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedHash) {
    throw "SHA256SUMS verification failed for $assetName."
}
.\setup-gitlab.ps1
```

Use the released script, not the file in the source repository. The released one includes everything it needs. For tenant
and version options, see [setup script parameters](../config/setup-script-parameters.md). For a self-hosted GitLab
instance, pass `-GitLabUrl https://gitlab.example.com` or set `ALM_GITLAB_URL`.

Then follow the [GitHub](../getting-started/quickstart-github.md#2-answer-the-main-questions),
[Azure DevOps](../getting-started/quickstart-azdo.md#2-answer-the-main-questions) or
[GitLab CI](../getting-started/quickstart-gitlab.md#2-configure-the-setup-overview) quickstart from step 2.

## Run In Azure Cloud Shell

1. Open [Azure Cloud Shell](https://shell.azure.com) and choose **PowerShell**.
2. [Download, check and run](#download-check-and-run) the script. Keep the shell open.
3. Setup prints a port number. Select **Web preview**, enter that port and choose **Open and browse**.

If the page won't open, stop setup and run the script again with `-Console`.

## Run In A Dev Container

Open the provided [Dev Container](../../.devcontainer/devcontainer.json), run setup and open the forwarded address from
the VS Code **Ports** panel. Sign in with the device code shown in the terminal. The container is not a security boundary.

## Use The Terminal Instead Of A Browser

Add `-Console` to use a text menu. It has the same steps, choices and effects as the browser wizard.

```powershell
.\setup-github.ps1 -Console
.\setup-azdo.ps1 -Console
.\setup-gitlab.ps1 -Console
```

Setup also uses the terminal by itself in a remote shell without a local browser, or if the browser page can't start.

## Run Without Prompts

`-PreviewOnly` shows the changes without publishing them, and `-Commit` publishes them without asking. Both need the
[setup script parameters](../config/setup-script-parameters.md). To make individual changes from a script, use
the [command line](../cli/overview.md) instead.

## Run A Trusted Release In One Command

These commands download the script and run it immediately, **without checking its checksum**. Use them only for a release
you've already reviewed.

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
iex (irm "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag/setup-github.ps1")
```

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
iex (irm "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag/setup-azdo.ps1")
```

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
iex (irm "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag/setup-gitlab.ps1")
```
