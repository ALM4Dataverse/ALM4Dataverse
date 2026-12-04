# Provider Limitations

- GitHub environment and approval availability depends on your plan; see
  [GitHub plan limitations](github-manual-setup.md#github-licence-limitations).
- Azure DevOps requires the setup account, organization and Dataverse environments to
  use the same Entra tenant. Only commercial Azure Cloud is supported. Generated
  pipelines use Microsoft-hosted `windows-2022` agents; self-hosted agents require
  manual template changes.
