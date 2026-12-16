# Alternative Setup Launch Options

If you have reviewed and trust the release, you can run one command instead of
downloading the script first:

<details>
<summary>GitHub Actions</summary>

```powershell
iex ((irm https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-github.ps1).TrimStart([char]0xFEFF))
```

</details>

<details>
<summary>Azure DevOps</summary>

```powershell
iex ((irm https://github.com/ALM4Dataverse/ALM4Dataverse/releases/latest/download/setup-azdo.ps1).TrimStart([char]0xFEFF))
```

</details>

Released scripts embed their helpers. Scripts downloaded from the source repository
need their adjacent files. For tenant and shared-version options, see
[setup parameters](../config/pipelines.md#setup-script-parameters).

For the normal first-run journey, see [Automated Setup](automated-setup.md).
