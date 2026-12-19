# Alternative Setup Launch Options

On Windows, the recommended route is
[ALM4Dataverse Setup and Dashboard](https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/)
from the XrmToolBox Tool Library; see [Automated Setup](automated-setup.md#in-xrmtoolbox-recommended-on-windows).

If you have reviewed and trust a specific release, you can download and run its setup
script in one command instead of saving the script first. Choose that release tag and
replace `vX.Y.Z` in the commands below. These commands fetch the script from the pinned
tag and run it immediately without a separate checksum check, so only use them after
reviewing the release or its source code; download and verify the asset against
`SHA256SUMS` first if you need that assurance. A moving latest-release URL is
intentionally not used because it can change.

<details>
<summary>GitHub Actions</summary>

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
iex (irm "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag/setup-github.ps1")
```

</details>

<details>
<summary>Azure DevOps</summary>

```powershell
$releaseTag = 'vX.Y.Z' # Replace with the reviewed release tag.
iex (irm "https://github.com/ALM4Dataverse/ALM4Dataverse/releases/download/$releaseTag/setup-azdo.ps1")
```

</details>

Released scripts embed their helpers. Scripts downloaded from the source repository
need their adjacent files. For tenant and shared-version options, see
[setup parameters](../config/pipelines.md#setup-script-parameters).

For the normal first-run journey, see [Automated Setup](automated-setup.md).
