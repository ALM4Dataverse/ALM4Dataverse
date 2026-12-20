# Platform Limitations

- GitHub environment and approval availability depends on your plan; see
  [GitHub plan limitations](github-manual-setup.md#github-licence-limitations).
- Azure DevOps requires the setup account, organization and Dataverse environments to
  use the same Entra tenant, and targets the commercial Azure public cloud.
- Generated Azure DevOps pipelines use Microsoft-hosted `windows-2022` agents by
  default. You can configure hosted, self-hosted or container job runners in guided
  setup under **Advanced > Configure job runners** or in `alm-config.psd1`; see
  [job runners](../config/alm-config.md#job-runners) and
  [advanced settings](advanced-settings.md#job-runners).
