# Glossary

Terms used throughout the ALM4Dataverse documentation. Several common words, such as
"environment", have more than one meaning here; this page says which is which.

## Pairs People Mix Up

- **Update and upgrade**: a managed update keeps components you removed from the solution. An
  upgrade deletes them, including the data in a deleted column. See [solutions](solutions.md).
- **Connection and connection reference**: a connection is signed in and belongs to one
  environment. A connection reference is the solution component that points to it. See
  [settings and connections](settings-and-connections.md).
- **Application user and process owner**: the application user deploys. The process owner is the
  licensed account that owns the flows afterward. See
  [identities and access](identities-and-access.md).
- **Validation and testing**: validation asks whether a package installs. Testing asks whether it
  does the right thing. See [testing](testing.md).
- **Approval and success**: approval is a person accepting a risk before deployment. Success is
  a machine reporting that it finished. See [approvals and releases](approvals-and-releases.md).
- **Redeploy and rollback**: redeploying installs an old package again. It may not remove newer
  components, and it never brings data back. Dataverse has no general rollback. See
  [recovery and operations](recovery-and-operations.md).
- **Configuration data and data migration**: configuration rows ship with every release. Migrated
  records move once and belong to the business. See [data and migration](data-and-migration.md).
- **Pipeline**: an Azure Pipelines pipeline, or Microsoft's Power Platform Pipelines product. These
  docs mean the first unless they name the second. GitHub calls its equivalent a workflow. See
  [why ALM4Dataverse](why-alm4dataverse.md).
- **Build validation**: here, installing a candidate package in a real Dataverse environment.
  Azure DevOps uses the same words for a branch policy that runs a pipeline before merge.

## Environments

- **Dataverse environment**: a Power Platform environment with a Dataverse database,
  identified by its URL, for example `https://contoso-test.crm.dynamics.com`. EXPORT reads
  from it; DEPLOY and IMPORT change it. ALM4Dataverse never creates one.
- **Target**: the Dataverse environment an operation changes, together with the CI
  settings that point at it.
- **GitHub environment**: a named set of GitHub Actions variables, secrets and protection
  rules, such as `Dev-main` or `PROD`. Its `DATAVERSE_URL` variable selects the Dataverse
  environment.
- **Azure DevOps environment**: a pipeline resource that records deployment history and
  can hold approval checks. It holds no credentials or settings; those live in a service
  connection and a variable group with the same name.
- **GitLab environment**: a named deployment target with its own environment-scoped
  project variables and optional protection approval rules. Its `DATAVERSE_URL`
  variable selects the Dataverse environment.
- **Development environment**: the Dataverse environment makers use for a branch, named
  `Dev-<branch>` by convention. See
  [branch and environment names](../usage/branching-strategies.md#branch-and-environment-names).
- **Environment value source**: where a per-environment value is read from at deployment -
  GitHub, Azure DevOps or GitLab variables/secrets, a repository JSON file (variables), or
  Azure Key Vault (secrets) - declared in `environmentValueSources`. See
  [Environment value sources](../usage/environment-value-sources.md).
- **BUILD validation environment**: an optional non-production Dataverse environment that
  BUILD deploys every candidate package to. It is updated in place and is not reset.
  Branches can use separate validation environments or deliberately share one; serialize
  builds that could update the same environment.

## Identities

- **Setup identity**: your own account, used only while running the setup scripts.
- **Entra app registration** (application identity): the application definition you
  register in Microsoft Entra ID. Pipelines authenticate as it using a client secret or
  workload identity federation.
- **Service principal**: the instance of an app registration in your Entra tenant that
  receives permissions and signs in. Documentation usually says "application identity"
  for the app registration and service principal together.
- **Application user**: the Dataverse user record for the application identity in each
  environment. It needs a security role, normally System Administrator, to import solutions.
- **Service account** (process owner): a real, licensed Dataverse user, identified by
  `DataverseServiceAccountUpn`, who owns and activates flows and workflows after
  deployment. It is not the application user.
- **WIF / OIDC**: workload identity federation. The CI platform presents a short-lived
  token that Entra trusts, so no client secret is stored. Recommended where available.
  GitLab CI issues its job `id_token` as `ALM_OIDC_TOKEN` and the shared scripts
  materialize it into `AZURE_FEDERATED_TOKEN_FILE`.

## Operations

- **EXPORT**: copies the configured solutions (and optional data) from a development
  environment into the branch, increments changed solution versions, and commits.
- **BUILD**: packs a source commit into a numbered, deployable package (the artifact),
  optionally running Solution Checker and deployment validation.
- **DEPLOY**: installs an existing successful build's artifact into one or more targets,
  in order. It never rebuilds.
- **IMPORT**: builds the current branch and installs it unmanaged into the development
  environment, to seed or synchronize it.
- **Hook**: a PowerShell script you register to run at a fixed point in an operation.
  See [Writing hooks](../usage/writing-hooks.md).
- **Recommended static analysis**: the project-owned analyzer packages and settings that
  BUILD checks for detected npm and .NET projects, reported as `ALM-100` to `ALM-114`
  configuration warnings when missing. See
  [recommended static analysis](../setup/static-analysis.md).
- **COMPARE / Environment Analysis**: the read-only **PREVIEW** operation comparing an
  environment with its last deployed and proposed builds. It reports drift and deployment
  impact, marks areas it cannot assess, and changes nothing. See
  [Environment Analysis](../usage/environment-analysis.md).
- **Deployment assurance**: opt-in **PREVIEW** preflight checks before DEPLOY mutates a
  target, verification afterwards, receipts published even on failure, and optional
  backup checkpoints. See [Deployment assurance](../usage/deployment-assurance.md).
- **Preflight**: read-only checks run before a change, covering credentials, identities,
  runtime values, solution state and readiness. A failed preflight leaves a receipt
  without partial changes.
- **Deployment receipt**: the JSON record and summary DEPLOY writes under
  `deployment-receipts/`, recording outcome, findings and stage results without secret
  values or identifiers.

## Packages And Versions

- **Artifact** (build package): the output of BUILD. It contains packed solutions,
  assets, the configuration, a snapshot of the shared deployment scripts, and a
  dependency lock. On GitHub it is also attached to a prerelease as `artifacts.zip`.
  On GitLab CI it is stored as the BUILD job artifact; successful branch builds also
  publish a tagged GitLab release.
- **Build identity**: the exact build being deployed, such as an Azure DevOps run,
  GitHub Release tag, BUILD name or run ID, or GitLab BUILD pipeline ID or release tag.
  Promote by build identity, not solution version.
- **BUILD version**: the SemVer version of a build, such as `1.0.42-main` for build 42
  from `main`. It combines the branch's `MAJOR.MINOR` base, the CI run number as `PATCH`,
  and the branch name as a suffix. The branch suffix is always kept, even when the build
  is promoted to production.
- **Solution version**: the four-part Dataverse version of one solution, such as
  `1.4.0.7`. EXPORT increments it; one build can contain solutions at different versions.
- **Managed / unmanaged**: BUILD packs both. DEPLOY installs managed by default; IMPORT
  always installs unmanaged.
- **Update / upgrade**: DEPLOY updates a solution in place when its Major.Minor version is
  unchanged, and stages an upgrade otherwise. Upgrades can remove components and data.
- **Assets**: extra repository folders copied into the artifact, typically data and the
  deployment hooks that use it.
- **Mapping**: a SolutionPackager rule that injects a file built from source, such as a
  plug-in assembly or web resource, into a solution when it is packed.
- **Floating / pinned ref**: a shared-repository `ref` that moves (`stable`, `main`) or is
  fixed to a release tag or commit. Pinned refs make upgrades deliberate; floating refs
  follow the shared implementation. See
  [Versioning and pinning](versioning-and-pinning.md).
- **Compatibility profile**: the version-profile capability set a pinned shared version
  supports. Setup gates features the selected version cannot understand.
- **Shared template version**: the generated workflow and pipeline contract version. Bump
  it when templates change incompatibly, and regenerate the workflows and pipelines with
  `-ApplyConfig`.

## Solutions And Data

- **Solution layer**: one level in a component's stack in an environment. Users normally see the
  top one. See [solution layers](solution-layers.md).
- **Unmanaged layer**: the single layer at the top that holds every direct edit, whoever made it.
- **Drift**: a difference between what the last release installed and what is there now.
- **Root component behavior**: the setting that decides whether a table travels with everything
  in it or only the parts you chose.
- **Natural key**: a business value that identifies the same row in every environment, where the
  record ID doesn't.
- **Idempotent**: safe to run twice. The second run changes nothing.
- **Reconciliation**: proving that what arrived matches what left by comparing records, not by
  trusting the job status.
- **Expand, migrate, contract**: add the new structure, move the data, and remove the old
  structure in a later release. See [data and migration](data-and-migration.md).

## Tools And Acronyms

- **PREVIEW / EXPERIMENTAL**: status labels for features still being evaluated. A
  **PREVIEW** feature may produce incomplete or incorrect results; an **EXPERIMENTAL**
  feature is optional and may require separate setup or change significantly. See
  [Preview And Experimental Features](../usage/preview-features.md).

- **ALM (application lifecycle management)**: how you plan, build, release and operate an
  application through every change.
- **Harness**: the part of Copilot Studio between the model and your agent's configuration.
  Changing it changes behavior. See [Copilot Studio agents](../components/copilot-studio.md).
- **SolutionPackager**: the Microsoft tool that unpacks a Dataverse solution into source
  files and packs those files back into a solution package.
- **PAC / Power Platform CLI**: the Microsoft command-line tool (`pac`) used to export
  and import solutions, work with Power Pages sites and package solution projects.
- **FetchXML**: the XML query language used by Dataverse to choose which records a
  configuration data export reads and which records a deployment changes.
- **UPN**: User Principal Name, the sign-in name of a Microsoft Entra ID user, such as
  `svc-dataverse@contoso.com`.
- **Fabric workspace**: a Microsoft Fabric container for items such as semantic models,
  reports, notebooks and lakehouses, deployed from Git-format folders with target
  workspace IDs supplied per environment. See
  [Deploying Power BI and Fabric Workspaces](../usage/powerbi-fabric.md).
- **Playwright account slot**: a named test identity (`ALM_TEST_<slot>_…` variables) used
  by Playwright UI tests in an environment, by password+TOTP or certificate. See
  [Adding Playwright UI Tests](../usage/adding-ui-tests.md).
- **CMR deployment mode**: `artifact` uploads built output to an externally provided
  target app; `source` pushes source to a platform-managed Git repository. See
  [Copilot Managed Runtime apps](../usage/copilot-managed-runtime-apps.md).
- **CMR**: Copilot Managed Runtime, Microsoft's managed hosting runtime for apps built
  through Copilot Studio, the CMR SDK/CLI and third-party builders. ALM4Dataverse support
  is experimental; see [Copilot Managed Runtime apps](../usage/copilot-managed-runtime-apps.md).

## Tags And Promotion

- **Deployment pointer**: the movable Git tag `deployed/<environment>`, recording the last
  build successfully deployed to a target. Used to select BUILD validation baselines.
- **Baseline**: a previous build that BUILD validation installs before the candidate, to
  test the upgrade path a real target will take.
- **Gate tag**: in GitHub `manual-gate-tag` promotion, a tag recording that a build
  succeeded in a stage. The next stage requires it. It records order, not approval. In
  GitLab `manual` promotion, manual jobs and pipeline runs record stage order; protected
  environments provide approval when available.
- **Reservation / content claim**: append-only tags that stop two branches using the same
  solution version, or one version identifying different package content. See the
  [Git tag catalog](../config/git-tags.md).

## Repositories

- **Application repository**: your repository, holding solution source, `alm-config.psd1`,
  data, hooks and small workflow or pipeline files. See [application repository layout](application-repository.md).
- **Shared repository**: ALM4Dataverse itself, or your fork, holding the reusable scripts,
  templates and actions. Azure DevOps imports a copy into your project; GitLab CI clones
  a shared GitLab project into every job; GitHub workflows reference the shared repository
  directly.
- **Generated workflow or pipeline**: a small file in your application repository that
  starts an operation and passes its settings to the shared implementation.
