# Advanced Settings

The setup map's **Advanced** step provides:

- Runtime and dependency version editors; see
  [runtime and dependency versions](runtime-dependencies.md).
- Version base, branch overrides, export and build concurrency, collision guard,
  import timeout and the legacy BUILD validation baseline; see
  [build, export and deployment tuning](build-export-tuning.md).
- **Configuration ownership**, which reports preserved and unsupported keys. Preview
  includes the same report; see
  [configuration ownership](../config/alm-config.md#configuration-ownership).
- Bicep and Terraform module configuration; see
  [infrastructure modules](infrastructure-modules.md).

GitHub also offers **GitHub OIDC subject format** when WIF is used. Immutable subjects
are recommended, but changing this repository-wide setting can break other applications
that trust legacy subjects. Review those applications before Apply; see
[GitHub credentials](../config/github-secrets.md).

GitHub's **Configure GitHub deployment strategy** controls credential storage, DEPLOY
promotion and repository variable prefixes. Environment approval requires environment
storage; repository-variable storage falls back to tag promotion. Changing storage does
not move existing credentials, so review the branch environments before Apply. See
[approach comparison](../config/github-secrets.md#approach-comparison).

See [Automated Setup](automated-setup.md) for the first-run journey.
