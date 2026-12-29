@{
    # ALM for Dataverse configuration
    #
    # EASIEST WAY TO EDIT THIS FILE
    # From a clone of this application repository, open guided setup:
    #   ./alm4d.ps1 setup
    # It opens guided setup from the shared ALM4Dataverse version configured below,
    # validates changes, reports which keys setup preserves, and regenerates the
    # caller workflows or pipelines. To apply committed changes only, run:
    #   ./alm4d.ps1 setup --apply-config
    # Further steps: read "Re-Running Setup" and "Apply a Committed Configuration"
    # in docs/setup of the shared ALM4Dataverse repository version configured below.
    #
    # Paths in this file are relative to the directory this file is in (the repo root).
    #
    # FORK CONFIGURATION:
    # To customize defaults in a fork, edit alm-config-defaults.psd1
    # in the ALM4Dataverse repository root.
    # Fork configuration is merged with this file (this file's values take precedence).
    # Arrays append this file's items after defaults; hashtables are merged recursively.
    # Scalars, $false and '' override defaults; a $null or missing value keeps the default.
    # Shared default values are defined in alm-config-defaults.psd1. Refer to that file
    # for defaults; comments here describe behavior and accepted values.
    # This allows forks to add custom defaults without modifying this template.
    #
    # HOOK SCRIPT PATHS AND [ALM] REPLACEMENT:
    # Hook script paths can use the [alm] placeholder to reference the ALM4Dataverse
    # repository root. For example:
    #   '[alm]/custom-hooks/myScript.ps1' -> executes the script from the fork's copy of ALM4Dataverse
    # This is useful for running custom hook scripts provided by the ALM4Dataverse fork.
    # The placeholder is replaced with the absolute path to the ALM repo root before execution.

    # Provider: '' until setup selects 'GitHub', 'azDO' or 'GitLab'. Selects the setup
    # flow and the generated provider callers. Setup with -ApplyConfig requires this,
    # repository, ref, and at least one branch below.
    provider = ''
    # Shared ALM4Dataverse source repository, not the application repository. For
    # GitHub use 'owner/repository'; for GitLab use 'group/project' or a nested
    # 'group/subgroup/project'; for Azure DevOps use the shared repository name in the
    # selected project. Empty until setup.
    repository = ''
    # Shared source ref used by generated callers. Azure DevOps callers use
    # 'refs/heads/<ref>', so use a branch name there; GitHub and GitLab callers accept
    # a branch, tag, or commit SHA. Setup also uses this ref when it clones templates.
    ref = ''

    # GitHub-only options; ignored when provider is 'azDO' or 'GitLab'. Guided setup
    # edits them in the GitHub deployment strategy step; -ApplyConfig reads the
    # committed values.

    # Store environment values in GitHub environments and run deployment jobs in
    # those environments. Set $false to store non-sensitive values as repository
    # variables and client secrets in environment secrets when environment protection
    # rules are unavailable; deployment jobs still reference the configured
    # environments.
    GitHubUseEnvironments = $true

    # 'manual-gate-tag' or 'environment-approval'. manual-gate-tag promotes each
    # DEPLOY stage manually with the same build identity after a successful
    # BUILD. environment-approval dispatches deployment from BUILD and relies on
    # GitHub environment required reviewers between stages; it requires
    # GitHubUseEnvironments = $true.
    GitHubDeploymentPromotionMode = 'manual-gate-tag'

    # Used only without GitHub environments. Prefix repository variable names with
    # the environment name, for example 'TEST_'. Set $false when all environments
    # share one unprefixed set of repository variables.
    GitHubUseRepositoryVariablePrefix = $true

    # Include immutable owner and repository IDs in workload identity federation
    # subjects. This must match the repository's GitHub OIDC subject setting. Setup
    # configures the Entra federated credential to match; the GitHub repository
    # setting itself must be changed interactively, not by -ApplyConfig.
    GitHubUseImmutableWifSubject = $false

    # Azure DevOps-only option; ignored when provider is 'GitHub' or 'GitLab'. Use the
    # ALM4Dataverse extension Set Connection Variables task, which supports
    # client-secret and workload identity federation service connections. Set $false
    # to use the Power Platform Build Tools Set Connection Variables task; that mode
    # supports client-secret connections only and never offers WIF.
    azDOUseAlm4DataverseExtension = $true

    # GitLab-only options; ignored when provider is 'GitHub' or 'azDO'. Guided setup
    # edits them in the GitLab deployment strategy step; -ApplyConfig reads the
    # committed values.
    #
    # 'manual' runs each DEPLOY job manually with when: manual. 'environment-approval'
    # relies on protected environment approval rules before the job runs.
    GitLabDeploymentPromotionMode = 'manual'

    # Protect GitLab deployment environments so only authorized users can run
    # deployment jobs.
    GitLabUseProtectedEnvironments = $true

    # Optional provider-specific job runner settings. Each provider has a default
    # used by every job, with optional per-job overrides. Supported job scopes are
    # build, export, import and deployment. Omit runner to retain
    # the current hosted-runner defaults.
    #
    # GitHub uses runsOn labels and an optional job container. Azure DevOps uses a
    # hosted vmImage or a self-hosted pool name with optional demands, plus an
    # optional job container image. GitLab uses runner tags and an optional job image.
    #
    # runner = @{
    #     GitHub = @{
    #         default = @{
    #             runsOn = @('ubuntu-latest')
    #         }
    #         jobs = @{
    #             deployment = @{
    #                 runsOn = @('self-hosted', 'linux', 'x64', 'dataverse-deployment')
    #             }
    #             build = @{
    #                 container = @{
    #                     image = 'ghcr.io/contoso/dataverse-build:2026.01'
    #                 }
    #             }
    #         }
    #     }
    #     azDO = @{
    #         default = @{
    #             pool = @{
    #                 vmImage = 'ubuntu-latest'
    #             }
    #         }
    #         jobs = @{
    #             deployment = @{
    #                 pool = @{
    #                     name = 'Contoso-Production'
    #                     demands = @('Agent.OS -equals Linux')
    #                 }
    #             }
    #         }
    #     }
    #     GitLab = @{
    #         default = @{
    #             tags = @('windows')
    #             image = 'mcr.microsoft.com/powershell:latest'
    #         }
    #         jobs = @{
    #             deployment = @{
    #                 tags = @('windows', 'dataverse-deployment')
    #             }
    #         }
    #     }
    # }

    # Per-branch environments, keyed by the exact application branch name. Quote keys
    # that contain '/'. Environment names must match credentials configured in the
    # selected provider. Example:
    # main = @{
    #     # (optional) Provider environment used by DEV and EXPORT; '' or omitted
    #     # disables DEV/EXPORT generation for the branch.
    #     developmentEnvironment = 'Dev-main'
    #     # (optional) Ordered provider environment names, first to last. @() or
    #     # omitted generates no DEPLOY pipeline/workflow.
    #     deploymentEnvironments = @('TEST', 'PROD')
    #     # (optional) Subset of deploymentEnvironments checked by scheduled COMPARE
    #     # runs. Omit or use @() to disable scheduled analysis for this branch.
    #     scheduledAnalysisEnvironments = @('TEST')
    #     # (optional) BUILD validation for the branch.
    #     buildValidation = @{
    #         # Provider environment used for BUILD validation; '' or omitted
    #         # disables validation for the branch.
    #         environmentName = 'Build-main'
    #         # Optional baseline selector for this branch; accepted values match
    #         # buildValidation.baselineRelease below, and '' means no baseline.
    #         baselineRelease = '@TEST'
    #     }
    # }
    branches = @{}

    # Optional per-environment value sources. Provider storage is the recommended
    # default and applies when this map is empty. Non-sensitive variables and secrets
    # are configured separately, globally for every environment or per environment:
    #
    # environmentValueSources = @{
    #     # Default for all environments: 'provider' or 'repository'
    #     variables = @{
    #         mode = 'repository'
    #         file = @{
    #             path = 'environments/{environment}.values.json' # JSON object of names to strings
    #             # Branch holding deployment values. Keep it separate from branches that
    #             # build artifacts so changing a value does not invalidate artifact
    #             # versions or labels. Blank means current branch (not recommended).
    #             branch = 'main'
    #         }
    #     }
    #     # Default for all environments: 'provider' or 'keyVault'
    #     secrets = @{
    #         mode = 'keyVault'
    #         keyVault = @{
    #             name = 'contoso-{environmentPrefix}-kv'
    #             # Convention defaults: '{environmentPrefix}-{name}' with unprefixed
    #             # fallback enabled. Placeholders: {environment}, {environmentPrefix},
    #             # {name} (runtime name with '_' replaced by '-').
    #             convention = @{
    #                 enabled = $true
    #                 template = '{environmentPrefix}-{name}'
    #                 unprefixedFallback = $true
    #             }
    #             # Optional per-variable overrides also support placeholders. Map a
    #             # variable to $false to skip it from convention loading.
    #             secrets = @{
    #                 'DataverseEnvVar_contoso_ApiKey' = '{environmentPrefix}-custom-api-key'
    #             }
    #         }
    #     }
    #     # Optional per-environment overrides of the default variables/secrets blocks.
    #     environments = @{
    #         DEV = @{
    #             variables = @{ mode = 'provider' }  # use provider variables for DEV
    #         }
    #         'TEST-main' = @{
    #             variables = @{ mode = 'repository'; file = @{ path = 'environments/TEST.values.json'; branch = 'env-config' } }
    #             secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-test-kv' } }
    #         }
    #     }
    # }
    environmentValueSources = @{}

    # Optional SharePoint PnP provisioning template sets. BUILD packages each
    # configured path automatically; EXPORT and DEPLOY resolve the site URL from
    # the named process environment variable. The default enables EXPORT.
    # sharepointpnp = @{
    #     siteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
    #     sets = @(
    #         @{
    #             name = 'core-site'
    #             path = 'sharepoint/core-site'
    #             # Optional override; omitted uses the top-level default.
    #             # siteUrlEnvironmentVariable = 'SHAREPOINT_CORE_SITE_URL'
    #             # Set to $false to skip this set during EXPORT.
    #             # export = $false
    #         }
    #     )
    # }

    # Workspace-scoped Power BI and Fabric items, in the folder format produced
    # by Fabric Git integration: <item-name>.<ItemType> folders, plus an optional
    # parameter.yml. BUILD packages each configured folder and DEPLOY runs
    # fab deploy with the pinned fabricCliVersion.
    #
    # Target-specific values stay in the provider:
    # - workspaceIdEnvironmentVariable names a provider variable holding the
    #   target workspace GUID for each environment.
    # - parameter.yml can use $ENV:VARIABLE_NAME values in find_replace; those
    #   variables are supplied per environment by the provider.
    #
    # unpublish defaults to $false. To remove orphaned workspace items, set it
    # to $true and also specify itemTypes as an explicit safety scope.
    #
    # Example:
    # fabric = @{
    #     workspaces = @(
    #         @{
    #             name = 'sales'
    #             path = 'fabric/sales'
    #             workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'
    #             itemTypes = @(
    #                 'SemanticModel'
    #                 'Report'
    #                 'Notebook'
    #                 'DataPipeline'
    #                 'Lakehouse'
    #             )
    #             parameterFile = 'parameter.yml'
    #             unpublish = $false
    #         }
    #     )
    # }

    # Optional Fabric CLI override. Omitted uses the shared default in
    # alm-config-defaults.psd1.
    # fabricCliVersion = '1.9.0'

    # Solutions to process, in dependency order. An empty array is supported for
    # data-only or hook-only projects. Example entry:
    # @{
    #   # (required) Dataverse solution unique name, not the display name. It must be
    #   # unique in this array and match the solutions/<name>/ folder in this repository.
    #   name = 'ContosoCore'
    #   # (optional) Deploy the unmanaged package instead of the managed package. IMPORT
    #   # always uses unmanaged packages.
    #   deployUnmanaged = $false
    #   # (optional) Stale unmanaged component handling: 'Remove' (default) unlinks
    #   # components no longer present in the solution package; 'Delete' also deletes
    #   # unshared components whose resolved live delete operation is safe. Shared
    #   # components are always only unlinked from this solution.
    #   unmanagedCleanup = 'Remove'
    #   # (optional) Environment configuration key that contains the UPN of the Dataverse
    #   # user that owns and activates processes in this solution. Deployment uppercases
    #   # the key when reading the environment variable.
    #   serviceAccountUpnConfigKey = 'DataverseServiceAccountUpn'
    #   # (optional) Ordered SolutionPackager mappings used by BUILD and EXPORT. Earlier
    #   # mappings take precedence when rules overlap. The removed mappingFile and
    #   # solution-level buildCommands settings are not supported.
    #   mappings = @(
    #     @{
    #       # (required) 'Folder', 'FileToFile', or 'FileToPath' (case-insensitive).
    #       type = 'FileToFile'
    #       # (required) Source path, relative to the repository root. Absolute paths are
    #       # accepted. %VARIABLE% references are passed to the packager without existence
    #       # checks. BUILD checks that other FileToFile sources resolve to a file and
    #       # Folder/FileToPath sources to a folder.
    #       source = 'plugins/Contoso.Plugin/bin/Release/Contoso.Plugin.dll'
    #       # (required) Path or pattern inside the solution package, relative to
    #       # solutions/<name>; absolute paths and %VARIABLE% references are accepted.
    #       # Use a folder for Folder, a file name for FileToFile, and a file name or
    #       # pattern for FileToPath.
    #       destination = 'PluginAssemblies\Contoso.Plugin.dll'
    #       # (optional) Command run before BUILD packs this mapping; EXPORT never runs it.
    #       buildCommand = @{
    #         # (optional) Display name used in build logs.
    #         name = 'Build plugin'
    #         # (required) Non-empty executable name or path.
    #         executable = 'dotnet'
    #         # (optional) Array of strings passed as separate arguments.
    #         arguments = @('build', 'plugins/Contoso.Plugin/Contoso.Plugin.csproj', '--configuration', 'Release')
    #         # (optional) Path relative to the repository root; must exist.
    #         workingDirectory = '.'
    #         # (optional) Boolean. Consecutive commands with the same value are grouped;
    #         # $false creates a sequential barrier.
    #         parallel = $true
    #       }
    #     }
    #     @{ type = 'Folder'; source = 'webresources'; destination = 'WebResources' }
    #     @{ type = 'FileToPath'; source = 'custom-resources'; destination = 'Other\*.json' }
    #   )
    #   # (optional) Code app project paths relative to the repository root. Each project
    #   # must contain package.json, package-lock.json (or npm-shrinkwrap.json), and
    #   # power.config.json. BUILD/IMPORT run npm ci and npm run build, then include only
    #   # power.config.json and the configured buildPath output; project metadata,
    #   # dependencies, secrets, certificates and linked paths are excluded. Files inside
    #   # buildPath with secret- or key-like names fail the build: .env or .env.*; .npmrc;
    #   # credentials.json; serviceAccount.json; names starting with id_rsa, id_ecdsa or
    #   # id_ed25519 (alone or followed by '.', '_' or '-'); names with a private-key,
    #   # private_key, privatekey, client-secret, client_secret or clientsecret base name;
    #   # and .p8, .jks, .cert, .cer, .crt, .der, .pem, .key, .pfx or .p12 extensions.
    #   # Do not also list a code app directory in assets.
    #   codeApps = @('code-apps/customer-portal')
    #   # (optional) 'solution' replaces the existing Code App component in the solution
    #   # package before import, so the app must already be included in the solution.
    #   # 'pac' runs pac code push after import and requires a suitable Power Platform API
    #   # RBAC role; Dataverse application-user permissions alone don't grant access to
    #   # that API.
    #   # https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment
    #   codeAppPublishMethod = 'solution'
    #   # (optional) Power Pages SPA code site project paths relative to the repository
    #   # root, built (npm ci, npm run build) and uploaded with pac pages upload-code-site.
    #   # Each project needs package.json, package-lock.json (or npm-shrinkwrap.json) and
    #   # powerpages.config.json with siteName and compiledPath. Code sites have no
    #   # deployment profiles, so keep environment values out of the compiled bundle.
    #   codeSites = @('code-sites/contoso-spa')
    #   # (optional) Dataverse plug-in managed identity records transported by this
    #   # solution. The solution must contain the managedidentity component and bind it
    #   # to the plug-in package or assembly. A present array opts into validation:
    #   # every managedidentity in the solution needs one entry, and every entry must
    #   # match one. Use @() to assert the solution has none. The application and tenant
    #   # IDs are replaced in the solution package before import, so put per-environment
    #   # values in deployment variables. The certificate is a public .cer file; never
    #   # commit the .pfx. The generated deployment report prints the federated identity
    #   # credential issuer, audience and subject for each environment.
    #   managedIdentities = @(
    #     @{
    #       # (required) Primary name of the managedidentity record in the solution.
    #       name = 'contoso-keyvault'
    #       # (required) Target application (client) ID, literal GUID or $(ENV_VAR).
    #       applicationId = '$(CONTOSO_KEYVAULT_APP_ID)'
    #       # (optional) Target tenant ID. Defaults to $(AZURE_TENANT_ID).
    #       tenantId = '$(AZURE_TENANT_ID)'
    #       # (optional) Public signing certificate used to compute FIC values.
    #       certificatePath = 'certs/contoso-plugin-signing.cer'
    #       # (optional) 'TrustedIssuer' (default) or 'SelfSigned' (development only).
    #       certificateType = 'TrustedIssuer'
    #       # (optional) Patch the record's FIC format version. 2 is recommended.
    #       version = 2
    #       # (optional) Bound component used for post-import verification. Omit to
    #       # discover any bound package or assembly.
    #       component = @{
    #         type = 'PluginPackage'
    #         name = 'contoso_Contoso.Plugins'
    #       }
    #       # (optional) 'warn' (default), 'error' or 'off'.
    #       federatedCredentialCheck = 'warn'
    #     }
    #   )
    #   # (optional) Per-solution PAC checker settings merged with the global
    #   # solutionCheck settings below. Arrays concatenate; set enabled = $false to skip
    #   # checking this solution. maxParallel is global only.
    #   solutionCheck = @{
    #     enabled = $true
    #     ruleSet = 'none'
    #     excludedFiles = @(
    #       'CanvasApps/**/*.msapp'
    #     )
    #     ruleLevelOverride = @(
    #       @{ Id = 'meta-remove-dup-reg'; OverrideLevel = 'Medium' }
    #     )
    #     failThreshold = 'High'
    #   }
    # }
    solutions = @()

    # Classic Power Pages sites exchanged with pac pages download (EXPORT) and
    # pac pages upload (DEPLOY). Example entry:
    # classicPowerPagesSites = @(
    #   @{
    #     # (required) Unique label used in logs.
    #     name = 'ContosoPortal'
    #     # (required) Repository-relative folder holding the downloaded site.
    #     path = 'power-pages/contoso-portal'
    #     # (required) Site GUID in the development environment (see pac pages list).
    #     websiteId = '00000000-0000-0000-0000-000000000000'
    #     # (optional) 1 = standard data model (default), 2 = enhanced data model.
    #     modelVersion = 1
    #     # (optional) Environment name to deployment profile name. Each profile is the
    #     # file <path>/deployment-profiles/<name>.deployment.yml. '*' is the fallback;
    #     # without a match, a profile named after the lower-cased environment is used
    #     # when it exists, otherwise PAC's 'default'.
    #     deploymentProfiles = @{ '*' = 'default'; PROD = 'prod' }
    #   }
    # )
    # Organization-table columns applied before deployment.
    # Example: @{ IsCustomControlsInCanvasAppsEnabled = $true }
    # Column names: https://learn.microsoft.com/en-us/power-apps/developer/data-platform/reference/entities/organization
    # Schema names are normalized to the lowercase logical names required by the Dataverse settings cmdlet.
    # Use supported settings: https://learn.microsoft.com/en-us/power-apps/developer/data-platform/organization-table
    # Values may be static or trusted scriptblocks emitting exactly one value.
    # Strings may contain $(ENV_VAR) or $(ENV_VAR | filter) placeholders.
    # The variable must exist at deployment time; an existing empty value is valid.
    # Scriptblocks receive $Context = @{ HookType; BaseDirectory; Config; ArtifactsPath; UseUnmanagedSolutions }.
    organizationSettings = @{}

    # Organization-table columns applied after the postDeploy hook.
    # Example: @{ IsCustomControlsInCanvasAppsEnabled = $false }
    # Schema names are normalized to the lowercase logical names required by the Dataverse settings cmdlet.
    # Values may be static or trusted scriptblocks emitting exactly one value.
    # Strings may contain $(ENV_VAR) or $(ENV_VAR | filter) placeholders.
    # Scriptblocks receive $Context = @{ HookType; BaseDirectory; Config; ArtifactsPath; UseUnmanagedSolutions }.
    postDeployOrganizationSettings = @{}

    # OrgDbOrgSettings entries applied before deployment.
    # Example: @{ IsLockdownOfUnmanagedCustomizationEnabled = $false }
    # Setting names and types: https://github.com/seanmcne/OrgDbOrgSettings/blob/master/mspfedyn_/OrgDbOrgSettings/Solution/WebResources/mspfedyn_/OrgDbOrgSettings/Settings.xml
    # The setup settings picker also offers newer settings and the writable organization-table columns from DEV.
    # Values may be static or trusted scriptblocks emitting exactly one value.
    # Strings may contain $(ENV_VAR) or $(ENV_VAR | filter) placeholders.
    # Scriptblocks receive $Context = @{ HookType; BaseDirectory; Config; ArtifactsPath; UseUnmanagedSolutions }.
    orgDbOrgSettings = @{}

    # OrgDbOrgSettings entries applied after the postDeploy hook.
    # Example: @{ IsLockdownOfUnmanagedCustomizationEnabled = $true }
    # Values may be static or trusted scriptblocks emitting exactly one value.
    # Strings may contain $(ENV_VAR) or $(ENV_VAR | filter) placeholders.
    # Scriptblocks receive $Context = @{ HookType; BaseDirectory; Config; ArtifactsPath; UseUnmanagedSolutions }.
    postDeployOrgDbOrgSettings = @{}

    # Power Platform Environment Management API settings applied before deployment.
    # Example: @{ PowerApps_AllowCodeApps = $true }
    # No complete setting catalog is available; inspect the setting's request in the PPAC browser Network tab.
    # Power Platform settings require a tenant-scoped Power Platform RBAC role for the deployment identity.
    # AZURE_CLIENT_SECRET is used when configured; otherwise DefaultAzureCredential supports WIF, managed identity, and Azure CLI.
    # https://learn.microsoft.com/en-us/power-platform/admin/programmability-authentication-v2
    # https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment
    # API and setting model:
    # https://learn.microsoft.com/en-us/rest/api/power-platform/environmentmanagement/environment-management-settings
    # https://learn.microsoft.com/en-us/dotnet/api/microsoft.powerplatform.management.models.environmentmanagementsetting?view=power-platform-latest
    # Values may be static or trusted scriptblocks emitting exactly one value.
    # Strings may contain $(ENV_VAR) or $(ENV_VAR | filter) placeholders.
    # Scriptblocks receive $Context = @{ HookType; BaseDirectory; Config; ArtifactsPath; UseUnmanagedSolutions; EnvironmentId }.
    powerPlatformSettings = @{}

    # Power Platform Environment Management API settings applied after the postDeploy hook.
    # Example: @{ PowerApps_AllowCodeApps = $false }
    # Uses the same API, setting-name discovery, RBAC scope, and identity options as powerPlatformSettings.
    # Values may be static or trusted scriptblocks emitting exactly one value.
    # Scriptblocks receive $Context = @{ HookType; BaseDirectory; Config; ArtifactsPath; UseUnmanagedSolutions; EnvironmentId }.
    postDeployPowerPlatformSettings = @{}

    # Node.js version used only when BUILD or IMPORT includes configured codeApps or codeSites.
    # Omitted uses the shared default in alm-config-defaults.psd1. A major version
    # (for example '22') accepts an installed compatible release or installs the
    # latest stable patch; an exact version (for example '22.14.0') pins the release.
    # nodeVersion = '22'

    # BUILD SemVer settings. PATCH is the CI run number and every build keeps its
    # normalized branch name as a prerelease suffix (for example 1.0.42-main).
    # MAJOR.MINOR also maps to solution Major.Build; solution Minor tracks upgrades.
    buildVersion = @{
        # (required) MAJOR.MINOR used for branches without a specific entry.
        default = '1.0'

        # Keys are full, case-sensitive branch names; values are MAJOR.MINOR.
        # Values must be two non-negative integers without leading zeroes and must
        # fit in a 32-bit integer, for example '2.1'. BUILD and EXPORT fail when
        # the selected value is invalid.
        branches = @{
            main = '1.0'
            # 'develop' = '1.1'
            # 'release/1.x' = '1.0'
        }
    }

    # Export settings. Limits count package operations, including managed and
    # unmanaged packages of one solution; hooks are not throttled. Missing, null or
    # empty values use the defaults in alm-config-defaults.psd1; invalid types or
    # out-of-range limits fail.
    export = @{
        # Export managed and unmanaged packages concurrently; $false runs them
        # sequentially. An explicit $false is kept.
        parallel = $true

        # (1 to 8) Maximum simultaneous package exports.
        maxParallel = 2

        # (1 to 8) Shared limit for package exports and environment version updates.
        maxConcurrentOperations = 4
    }

    # Build settings. Code app/site builds, build commands and packing each use
    # maxParallel in their own stage, independently of solutionCheck.maxParallel.
    # Missing, null or empty values use the defaults in alm-config-defaults.psd1;
    # invalid types or out-of-range limits fail.
    build = @{
        # Run eligible code project builds, commands and packs concurrently within
        # each stage; $false runs each stage sequentially. An explicit $false is kept.
        parallel = $true

        # (1 to 8) Maximum concurrent code project builds, commands or packs within
        # each stage. Projects that share a path or declare an npm/workspace
        # dependency remain sequential.
        maxParallel = 2

        # Reject different solution package content sharing one version. Set $false
        # only to disable that check.
        versionCollisionGuard = $true
    }

    # Preview: build a Package Deployer package during BUILD and deploy managed
    # solutions through pac package deploy. Requires Windows runners, PAC's Windows
    # installer and at least one managed solution. Defaults to $false.
    # Uncomment the next line to enable it.
    # usePackageDeployer = $true

    # Temporary workarounds for upstream platform defects. Enabled by default;
    # set a workaround to $false only when the defect is fixed upstream or the
    # affected content is not used.
    workarounds = @{
        # Repair PAC CLI decoding percent-encoded botcomponent file attachment names
        # into folders or decoded characters during EXPORT, BUILD and deployment. This
        # covers spaces, commas, hashes and other encoded characters as well as %2F
        # path separators, including legacy decoded source before BUILD packs it.
        # Disable only if your solutions do not contain agent file
        # attachments or the upstream issues
        # https://github.com/microsoft/powerplatform-build-tools/issues/1528 and
        # https://github.com/microsoft/powerplatform-build-tools/issues/1253 are fixed.
        agentFileAttachmentPaths = $true
    }

    # Configuration and reference data versioned as JSON folders.
    #
    # 'data' must be an array; wrap a single entry in @(). Each item is either a
    # table logical name string (for example 'contoso_category', shorthand for
    # @{ tableName = 'contoso_category' }) or a hashtable with the properties below.
    # Unknown properties and duplicate job names or paths fail validation before any
    # export, build or deployment work starts; names and paths are compared
    # case-insensitively. An empty or missing array disables the feature.
    #
    # EXPORT writes each entry's records to its folder as JSON files and records
    # removed records in a 'deletions' subfolder. BUILD packages every existing data
    # folder without an 'assets' entry; a folder that does not exist yet is skipped,
    # so the configuration can be committed before the first export. DEPLOY, IMPORT
    # and BUILD validation upsert the entries after solutions are imported, then
    # process deletion markers, and then run the postDeploy hook. EXPORT runs before
    # the postExport hook. Entries deploy in the listed order, so list referenced
    # tables before the tables that look them up. Deletion markers are processed in
    # reverse order.
    #
    # Example entry:
    # @{
    #     # (required unless fetchXml supplies one) Table logical name, starting with a
    #     # letter and containing only letters, digits and '_'.
    #     tableName = 'contoso_setting'
    #     # (optional) String dependency identifier, defaulting to tableName. Must be
    #     # unique, start with a letter or digit, and contain only letters, digits, '_',
    #     # '.' and '-'. Set it when several entries use the same table.
    #     name = 'settings'
    #     # (optional) String or array of strings naming entries this entry waits for.
    #     # When omitted, the entry waits for every entry listed before it, so the plan
    #     # is serial. Use @() to make the entry independent; independent entries run
    #     # concurrently up to dataJobs.maxParallel (1 to 8). Missing names and
    #     # dependency cycles fail.
    #     dependsOn = @()
    #     # (optional) Repository- or artifact-relative folder, defaulting to
    #     # data/<tableName>. Must be unique and must not be rooted or contain empty,
    #     # '.' or '..' segments; backslashes are normalized to '/'.
    #     path = 'data/settings'
    #     # (optional, EXPORT) String or array of column names to export; defaults to
    #     # all non-system columns. Do not combine with excludeColumns or fetchXml.
    #     columns = @('contoso_name', 'contoso_value', 'contoso_categoryid')
    #     # (optional, EXPORT) String or array of columns to exclude. Do not combine
    #     # with columns or fetchXml.
    #     # excludeColumns = @('contoso_internal')
    #     # (optional, EXPORT) Hashtable or array of hashtables passed to
    #     # Get-DataverseRecord -FilterValues. Keys are 'column' or 'column:Operator';
    #     # values support literals, arrays (IN), $null (IS NULL) and grouped
    #     # 'and'/'or'/'not'/'xor' hashtables.
    #     filterValues = @(@{ 'contoso_name:Like' = 'App.%' })
    #     # (optional, EXPORT) Hashtable or array of hashtables passed to
    #     # Get-DataverseRecord -ExcludeFilterValues.
    #     # excludeFilterValues = @(@{ 'contoso_name:Like' = 'System.%' })
    #     # (optional, EXPORT) $true combines exclude filters with OR instead of the
    #     # default AND.
    #     # excludeFilterOr = $true
    #     # (optional, EXPORT) $true exports only active records.
    #     activeOnly = $true
    #     # (optional, EXPORT) String or array of order expressions; append '-' to a
    #     # column name to sort descending.
    #     orderBy = @('contoso_name')
    #     # (optional, EXPORT) Positive integer limiting the number of records.
    #     top = 100
    #     # (optional, EXPORT) String or array of columns used to name JSON files;
    #     # defaults to @('Id'). Use a natural key when IDs differ between environments.
    #     # When it is not Id and matchOn is omitted, the same columns become the default
    #     # matchOn. These columns must be exported.
    #     idProperties = @('contoso_name')
    #     # (optional, DEPLOY) Identifies existing target records. A flat list is one
    #     # match set; nested lists are fallback sets tried in order. Defaults to Id, or
    #     # to idProperties when those are not Id. Use @() to disable the
    #     # idProperties-derived default. These columns must be exported.
    #     matchOn = @('contoso_name')
    #     # (optional, DEPLOY) Hashtable of target lookup column names to referred-table
    #     # column names, passed to Set-DataverseRecord.
    #     lookupColumns = @{ 'contoso_categoryid' = 'contoso_categoryid' }
    #     # (optional, DEPLOY) String or array of properties not mapped to the target
    #     # record. Use it to break circular lookup assignments, then set those lookups
    #     # in a later entry.
    #     ignoreProperties = @('ownerid')
    #     # (optional, DEPLOY) String or array of columns written on create but not on
    #     # update.
    #     noUpdateColumns = @('contoso_value')
    #     # (optional, DEPLOY) $true never creates missing target records.
    #     # noCreate = $true
    #     # (optional, DEPLOY) $true never updates existing target records.
    #     # noUpdate = $true
    #     # (optional, DEPLOY) $true always attempts to create records without checking
    #     # for existing matches.
    #     # createOnly = $true
    #     # (optional, DEPLOY) $true uses alternate-key upsert. Requires a single matchOn
    #     # set that is an alternate key; do not combine it with noCreate, noUpdate or
    #     # createOnly.
    #     # upsert = $true
    #     # (optional) Removed-record behavior: 'delete' (default), 'deactivate', 'none',
    #     # or a scriptblock receiving ($Records, $Entry, $Context). 'none' neither
    #     # writes nor processes deletion markers. A scriptblock disables parallel
    #     # deletion so it can use the shared context.
    #     onDelete = 'deactivate'
    #     # (optional) Hashtable with statecode and/or statuscode applied by
    #     # onDelete = 'deactivate'; defaults to @{ statecode = 1 } and is rejected for
    #     # other onDelete modes.
    #     deleteState = @{ statecode = 1; statuscode = 'Inactive' }
    #     # (optional) Extra Get-DataverseRecord parameters. Scriptblocks receive the
    #     # export context (SourceDirectory, ArtifactStagingDirectory, TempDirectory,
    #     # EnvironmentName) plus HookType, BaseDirectory and Config. Reserved keys:
    #     # TableName, Connection, FetchXml.
    #     exportParameters = @{
    #         PageSize = 500
    #     }
    #     # (optional) Extra Set-DataverseRecord parameters. Scriptblocks receive the
    #     # deployment context (ArtifactsPath, UseUnmanagedSolutions) plus HookType,
    #     # BaseDirectory and Config. Reserved keys: TableName, Connection, InputObject,
    #     # Id.
    #     deployParameters = @{
    #         Retries = 3
    #     }
    #     # (optional) Extra Remove-DataverseRecord parameters for the standard 'delete'
    #     # and 'deactivate' modes. Uses the deployment context. Reserved keys:
    #     # TableName, Connection, InputObject, Id, IfExists.
    #     deleteParameters = @{
    #         Retries = 3
    #     }
    # }
    #
    # FetchXML replaces columns, excludeColumns, filters, activeOnly, orderBy and top:
    # @{
    #     # (optional, EXPORT) Complete FetchXML string with a <fetch> root and exactly
    #     # one top-level <entity name="...">. The entity supplies tableName when
    #     # omitted and must match it when both are set. Do not combine it with the
    #     # simple query properties above. Request every column used by idProperties,
    #     # matchOn or noUpdateColumns.
    #     fetchXml = @'
    # <fetch>
    #   <entity name="queue">
    #     <attribute name="queueid" />
    #     <attribute name="name" />
    #     <attribute name="description" />
    #     <filter>
    #       <condition attribute="name" operator="like" value="Contoso%" />
    #     </filter>
    #     <order attribute="name" />
    #   </entity>
    # </fetch>
    # '@
    # }
    #
    # See the configuration reference in the shared repository for a task-focused
    # guide.
    data = @(
        # Minimal form; add hashtable entries as documented above.
        # 'contoso_category'
        # @{ tableName = 'contoso_category' }
    )

    # Environment-specific Dataverse security assignments applied after the
    # postDeploy hook and before post-deployment settings. Each rule targets one
    # user or team. Rules for one principal run in listed order; distinct
    # principals can run in parallel up to maxParallel.
    #
    # securityRoles supports Add, Replace and Remove. Replace is exact within one
    # business unit and removes other direct roles there, including Basic User
    # unless it is listed. It does not change other business units or roles
    # inherited from team membership.
    #
    # columnSecurityProfiles and teamMemberships are additive.
    #
    # excludeEnvironments uses case-insensitive wildcard patterns matched against
    # ALM_ENVIRONMENT_NAME, for example 'BUILD-*' or 'DEV-*'. An empty list means
    # no environment is excluded.
    #
    # securityAssignments = @{
    #     maxParallel = 2
    #     excludeEnvironments = @('BUILD-*')
    #     securityRoles = @(
    #         @{
    #             mode             = 'Add'
    #             roleBusinessUnit = 'Contoso'
    #             roles            = @('Contoso App User')
    #             principal        = @{ type = 'Team'; name = 'Contoso App Team' }
    #         }
    #         @{
    #             mode             = 'Replace'
    #             roleBusinessUnit = 'Contoso'
    #             roles            = @('Contoso App User', 'Contoso Reader', 'Basic User')
    #             principal        = @{ type = 'User'; name = 'maker@contoso.com' }
    #         }
    #     )
    #     columnSecurityProfiles = @(
    #         @{
    #             name      = 'Contoso Field Security'
    #             principal = @{ type = 'Team'; name = 'Contoso App Team' }
    #         }
    #     )
    #     teamMemberships = @(
    #         @{
    #             team      = @{ name = 'Contoso App Team'; businessUnit = 'Contoso' }
    #             principal = @{ type = 'User'; name = 'maker@contoso.com' }
    #         }
    #     )
    # }

    # Optional Bicep/Terraform modules deployed automatically after preDeploy.
    # Each item must set type, a repository path, and an explicit scope.
    # modules = @(
    #     @{
    #         type = 'bicep'
    #         path = 'infrastructure/main.bicep'
    #         scope = @{
    #             type = 'resourceGroup'
    #             subscriptionId = 'AZURE_SUBSCRIPTION_ID'
    #             resourceGroup = 'AZURE_RESOURCE_GROUP'
    #         }
    #         parameters = @{
    #             location = @{ env = 'AZURE_LOCATION'; optional = $true }
    #         }
    #     }
    # )
    modules = @()

    # Optional deployment item dependencies. Any configured module, data entry,
    # SharePoint PnP set, code site, classic Power Pages site or CMR app can declare
    # dependsOn. Supported references: data:<name>, module:<path>, sharepoint:<name>,
    # codeSite:<path>, classicSite:<name>, cmrApp:<key>, hook:<name>,
    # solution:<name>, solution:*, phase:<name>, or collection wildcards such as
    # data:*. Built-in safety rules always remain in force.
    #
    # Hook list entries may stay script path strings (or legacy hashtables with path
    # and optional skipWhenDataverseDisabled) or become named hashtables with name,
    # script, optional dependsOn and optional skipWhenDataverseDisabled. Named entries
    # must use unique names and accept the same dependency references. The script
    # receives HookType set to the stage name and StepName set to the entry name.
    #
    # Named hook scripts must also be packaged in assets or a data folder.

    # Dynamics 365 app packages required by this application. Use each package's
    # uniqueName from the Dynamics 365 Apps Matrix or Power Platform API. EXPORT
    # fills an omitted minimumVersion with the version installed in the connected
    # development environment. An explicit minimumVersion is retained as entered.
    # DEPLOY installs or upgrades packages before other deployment changes.
    # Guided setup can add, pin or remove app packages from this list.
    #
    # d365Apps = @(
    #     @{ uniqueName = 'msdyn_SalesApp' }
    #     @{ uniqueName = 'msdyn_CustomerService' ; minimumVersion = '1.0.0.0' }
    # )

    # Configuration data job scheduling. Defaults are defined in
    # alm-config-defaults.psd1.
    dataJobs = @{
        # (1 to 8) Maximum concurrent data jobs. Without dependsOn, each entry waits
        # for every entry listed before it, so the plan is fully serial. Add
        # dependsOn to opt into dependency-aware parallel execution; independent jobs
        # run concurrently up to maxParallel. maxParallel = 1 forces sequential
        # execution.
        maxParallel = 2
    }

    # Extra files and folders to copy verbatim into build artifacts. Paths are
    # relative to the repository root and keep the same layout in the artifact. Files
    # and folders are supported; every path must exist or BUILD fails. Declarative
    # 'data' folders are packaged automatically, so list a path here only when it is
    # not a data entry (for example custom hook scripts). Listing a parent folder
    # that covers a data folder is allowed and not copied twice. Do not include
    # credentials or environment-specific secrets.
    assets = @()

    # Optional Playwright UI tests against the deployed application. Tests are off
    # by default and run only in the environments selected here. Account slots use
    # accountAuthentication to choose Password + TOTP or Certificate sign-in;
    # password-only accounts are strongly discouraged. Password slots become
    # ALM_TEST_<SLOT>_USERNAME, _PASSWORD and optional _TOTP_SECRET (strongly
    # recommended); certificate slots use _USERNAME, _CERTIFICATE (Base64 PFX) and
    # optional _CERTIFICATE_PASSWORD. Setup fills values per environment and never
    # writes secrets to this file.
    #
    # playwright = @{
    #     enabled               = $true
    #     path                  = 'tests/playwright'
    #     runOn                 = @('preExport', 'preDeploy')
    #     failOperation         = $true
    #     timeoutMinutes        = 30
    #     accounts              = @('maker', 'approver')
    #     accountAuthentication = 'Password'
    #     environmentMode       = 'OptIn'
    #     environments          = @('Dev-main', 'TEST')
    #     excludedEnvironments  = @()
    #     devWorkflow           = $true
    # }

    # Deployment assurance runs read-only preflight checks before mutation,
    # verifies built-in state after deployment and optionally takes a backup
    # checkpoint for listed DEPLOY environments. It is an opt-in preview
    # capability aligned with COMPARE/drift analysis; preflight and verification
    # are off unless enabled. Verification hooks run from
    # hooks.postDeployVerification after built-in checks.
    deploymentAssurance = @{
        preflight    = $false
        verification = $false
        backup       = @{
            # Configured deployment environment names that opt into backup.
            environments = @()
        }
    }

    # Hook scripts executed by the pipeline scripts.
    #
    # Each hook accepts a script path string or an array of script paths.
    # Relative paths resolve from the current pipeline working directory (the
    # repository root for BUILD/EXPORT and the artifact root for DEPLOY/IMPORT)
    # unless they use the [alm] placeholder above. Hooks are optional; leave them
    # empty (@()). Missing scripts and hook failures stop the operation; earlier
    # side effects are not rolled back.
    #
    # Hook scripts receive a -Context parameter with a hashtable containing:
    # - HookType: the type of hook being executed
    # - BaseDirectory: the base directory for the hook (source or artifacts root)
    # - Config: the loaded alm-config.psd1 configuration
    # - Additional context specific to the hook type (see details below)
    #
    # Hook-specific context:
    #
    # preBuild, postBuild:
    #   - SourceDirectory: path to the source directory
    #   - ArtifactStagingDirectory: path to the artifact staging directory
    #
    # preExport, postExport:
    #   - SourceDirectory: path to the source directory
    #   - ArtifactStagingDirectory: path to the artifact staging directory
    #   - TempDirectory: path to temporary directory for export operations
    #   - EnvironmentName: name of the Dataverse environment being exported from
    #
    # preExportSolution, parallelExportSolution, postExportSolution:
    #   - SourceDirectory, ArtifactStagingDirectory, TempDirectory, EnvironmentName
    #   - SolutionName, SolutionConfig, SolutionIndex
    #   - Connection: the cloned Dataverse connection for this hook; it is the default in parallel workers
    #   - OperationBudget and CancellationToken: available for parallel exports
    #
    # postExport additionally receives SolutionHookResults and
    # ParallelExportSolutionHookResults, keyed by solution name.
    #
    # All deployment hooks:
    #   - ArtifactsPath: path to the artifacts directory
    #   - UseUnmanagedSolutions: boolean indicating if unmanaged solutions are being deployed
    # preSolutionImport, postSolutionImport and postSolutionUpgrade additionally receive:
    #   - SolutionName and SolutionIndex (one-based configured solution order)
    # Named hashtable hook entries also receive StepName with their configured name.
    #
    # Hook scripts executed by the pipeline scripts. Each stage list accepts script
    # path strings, legacy hashtables with path and optional skipWhenDataverseDisabled,
    # or named hashtables with name, script, optional dependsOn and optional
    # skipWhenDataverseDisabled.
    # Deployment hooks support preDeploy, preImport, preSolutionImport,
    # postSolutionImport, postImport, dataMigrations, postSolutionUpgrade, afterUpgrade,
    # afterActivation, afterPublish, beforeData, afterData, afterSharePoint, postDeploy
    # and postDeployVerification.
    hooks = @{
        # Entries are script paths or hashtables with path and optional
        # skipWhenDataverseDisabled = $true. Marked hooks are skipped when
        # requiresDataverse is $false; unmarked hooks run in both modes.
        # Called by `pipelines/scripts/export.ps1` before exporting solutions.
        preExport  = @()

        # Called before each solution's export begins.
        preExportSolution = @()

        # Started alongside each solution's package exports; EXPORT waits for it
        # before unpacking that solution. Runs synchronously when export is sequential.
        parallelExportSolution = @()

        # Called after each solution is unpacked and compared. In parallel export mode,
        # hooks for different solutions run concurrently with the remaining exports.
        postExportSolution = @()

        # Called by `pipelines/scripts/export.ps1` after exporting/unpacking/version bump logic.
        # Declarative 'data' entries are exported before this hook runs.
        postExport = @()

        # Called by `pipelines/scripts/deploy.ps1` before staging/importing solutions.
        preDeploy  = @()

        # Called by `pipelines/scripts/deploy.ps1` after package preparation and before
        # staging solutions. Items assigned to this stage run after the hook.
        preImport = @()

        # Called before each solution is staged. Context includes SolutionName and SolutionIndex.
        preSolutionImport = @()

        # Called after each solution is staged. Context includes SolutionName and SolutionIndex.
        postSolutionImport = @()

        # Called after all solutions are staged and before dataMigrations.
        postImport = @()

        # Called after each managed solution upgrade. Context includes SolutionName and SolutionIndex.
        postSolutionUpgrade = @()

        # Called after all solution upgrades and before processes are activated.
        afterUpgrade = @()

        # Called after processes are activated and before publishing customizations.
        afterActivation = @()

        # Called after customizations are published and before Power Pages/code app uploads.
        afterPublish = @()

        # Called after Power Pages/code app uploads and before declarative data deployment.
        beforeData = @()

        # Called after declarative data deployment and before SharePoint PnP deployment.
        afterData = @()

        # Called after SharePoint PnP deployment and before CMR app deployment.
        afterSharePoint = @()

        # Called by `pipelines/scripts/deploy.ps1` after CMR app deployment. Configured
        # stage hooks run before items assigned to this stage; post-deployment settings
        # and verification run after.
        postDeploy = @()

        # Called by `pipelines/scripts/build.ps1` before packing solutions.
        preBuild   = @()

        # Called by `pipelines/scripts/deploy.ps1` after built-in verification
        # checks run. Receives Operation, TargetEnvironment, BuildIdentity,
        # DeploymentId, ReceiptPath and ArtifactsPath in addition to the
        # standard context keys. Failure fails deployment verification.
        postDeployVerification = @()

        # Called by `pipelines/scripts/build.ps1` after packing solutions/copying assets.
        postBuild  = @()

        # Called by `pipelines/scripts/deploy.ps1` after solutions are staged but before upgrades.
        # Use this for data migration scripts (e.g., moving data from one column to another before they disappear).
        dataMigrations = @()
    }

    # PowerShell modules installed before the scripts run, in addition to the modules
    # defined in alm-config-defaults.psd1. Keys are module names; values are version
    # specifiers: '' for the latest stable release, 'prerelease' for the latest
    # prerelease, or an exact version such as '2.12.1' or '1.0.0-beta.1'. Entries
    # override matching defaults; other defaults still apply. BUILD writes the
    # resolved module versions to scriptDependencies.lock.json in the artifact, and
    # later dependency installation uses that lock.
    scriptDependencies = @{
        # Example:
        # 'PnP.PowerShell' = '3.4.0'
    }

    # NuGet libraries used by the deployment runtime, downloaded from nuget.org and
    # cached under HOME/.alm4dataverse/tools/nuget. Values must be exact versions.
    # DotLiquid renders $(NAME | filter) placeholders such as url_encode and default.
    # nugetDependencies = @{
    #     DotLiquid = '2.3.260'
    # }

    # Power Apps CLI (pac) version installed and used by pipeline scripts.
    # Omitted uses the shared default in alm-config-defaults.psd1.
    # - '': latest stable release.
    # - 'prerelease': latest prerelease.
    # - an exact version, for example '2.17.1'.
    # BUILD records the exact installed version in scriptDependencies.lock.json,
    # and later dependency installs use that locked value.
    # pacCliVersion = '2.17.1'

    # Infrastructure CLI versions used by hooks and module deployment tooling.
    # Omitted values inherit the shared defaults. BUILD records resolved versions
    # in scriptDependencies.lock.json.
    # azureCliVersion = '2.94.1'
    # bicepCliVersion = '0.50.24'
    # terraformCliVersion = '1.17.3'

    # Cloud used by the Power Platform API, BAP, Dataverse discovery, CMR and its
    # managed Git URLs, Microsoft Graph identity provisioning, Azure CLI/Az
    # authentication and PAC. Guided setup can set this value; unattended runs read
    # ALM_CLOUD when this key is absent.
    # Supported values: 'public', 'test', 'preprod', 'usgov', 'usgovhigh',
    # 'usgovdod' and 'china'. The value must match the target environments.
    # Only 'public' has been tested; report results for other clouds.
    # cloud = 'public'
    #
    # Whether every configured Power Platform environment must include Dataverse.
    # Defaults to $true. Set to $false for repositories whose environments omit Dataverse; EXPORT, BUILD and
    # DEPLOY then allow CMR apps, SharePoint PnP templates, assets and supported hooks,
    # and reject the shared dataverseDependentModules settings list from
    # alm-config-defaults.psd1. Setup exposes this as the repository Dataverse requirement.
    # requiresDataverse = $true
    #
    # Experimental: Copilot Managed Runtime (CMR) apps.
    # EXPORT, BUILD and DEPLOY use the Power Platform API with the pipeline identity;
    # the CMR CLI is used only to pack the local client build output. DEPLOY writes
    # target connection references directly for any connector, so CMR apps work with
    # workload identity federation (WIF). Connection metadata comes from the exported
    # source app as the authoritative default; per-environment metadata can vary through
    # connectionReferenceOverrides, appSettings and configurationFiles. Set one
    # CMR_CONNECTION_REF_<app-key> provider variable per app whose connections are
    # shared, with a JSON object mapping connection reference names to target
    # connection IDs (characters outside letters, digits and underscores in the app
    # key become underscores). Missing required connection IDs fail deployment.
    # Optional CMR app entries are hashtables with a stable key, a sourceNamePattern
    # regular expression matched case-insensitively against app display names in the
    # current DEV environment, deploymentMode ('artifact' or 'source'), optional
    # displayName template, role assignment rules, connection reference metadata
    # overrides, app settings overrides and configuration files. A key string is
    # shorthand for a key whose sourceNamePattern matches that key exactly.
    # displayName supports $(ENV_VAR) and filtered $(ENV_VAR | filter) placeholders
    # resolved per target environment at DEPLOY, so the target app can be named per
    # environment (for example 'Customer Contacts - $(ALM_ENVIRONMENT_NAME)'). When
    # displayName is omitted, the matched source app name plus '(ALM4Dataverse)' is used.
    # roleAssignments is an array of rules using actual platform role names. App roles start
    # with MicrosoftApp (for example MicrosoftAppReader, MicrosoftAppContributor);
    # repository roles start with Repository (for example RepositoryContributor) and
    # apply only to source deployment mode. Each rule's principals accepts a static
    # string or list and/or $(ENV_VAR) placeholders resolved from provider variables
    # or secrets. Missing placeholder variables fail deployment; empty variables
    # contribute no principals. Unlisted roles are left untouched.
    # connectionReferenceOverrides is keyed by source connection reference name and can
    # override only existing metadata fields permitted by CMR: authenticationType,
    # connector allowedActions, and dataSets (datasetName rename plus existing data
    # source metadata fields such as tableName or allowedActions). Connector id,
    # displayName, dataSources and sharedConnectionId cannot be overridden. Values
    # support $(ENV_VAR) and filtered placeholders resolved per target environment.
    # appSettings deep-merges CMR ms.config.json appSettings overrides and also supports
    # placeholders. configurationFiles lists app-relative source paths (or hashtables
    # with path and buildPath) whose text placeholders resolve per target environment
    # at DEPLOY in both artifact and source deployment modes.
    # EXPORT stores source under cmr-apps/<key>. The source name pattern must match
    # exactly one app in each DEV environment, allowing an older display name to match.
    # Artifact mode requires an externally provided build target app (repoType 'none')
    # with AllowExternalArtifactDeployment enabled; create the target first and match its
    # display name when the pipeline identity cannot create apps.
    # cmrApps = @(
    #     @{
    #         key = 'customer-contacts'
    #         sourceNamePattern = '^Customer Contacts(?: \(Legacy\))?$' # Optional; defaults to the key
    #         displayName = 'Customer Contacts - $(ALM_ENVIRONMENT_NAME)' # Optional
    #         deploymentMode = 'artifact' # or 'source' to use a platform-managed target Git repository
    #         roleAssignments = @( # Optional desired role assignment rules
    #             @{ role = 'MicrosoftAppReader'; principals = @('alice@contoso.com', '$(CONTOSO_CMR_READERS)') }
    #             @{ role = 'MicrosoftAppContributor'; principals = @('$(CONTOSO_CMR_ADMINS)') }
    #             @{ role = 'RepositoryContributor'; principals = @('$(CONTOSO_CMR_ADMINS)') } # source mode only
    #         )
    #         connectionReferenceOverrides = @{ # Optional per-environment metadata overrides
    #             'shared-ref' = @{
    #                 dataSets = @{
    #                     current = @{
    #                         datasetName = '$(CONTOSO_CMR_DATASET)' # Optional target dataset rename
    #                         dataSources = @{
    #                             contact = @{ tableName = '$(CONTOSO_CMR_CONTACT_TABLE)' }
    #                         }
    #                     }
    #                 }
    #             }
    #         }
    #         appSettings = @{ # Optional ms.config.json appSettings overrides
    #             showHeader = '$(CONTOSO_CMR_SHOW_HEADER)'
    #         }
    #         configurationFiles = @( # Optional placeholder-resolved app config files
    #             'public/appsettings.json'
    #             @{ path = 'public/runtime.json'; buildPath = 'runtime.json' }
    #         )
    #     }
    # )
    #
    # Optional CMR CLI and Node.js overrides. CMR CLI 1.2.0 requires Node.js
    # 24.11 or newer. BUILD records resolved versions in scriptDependencies.lock.json.
    # cmrCliVersion = '1.2.0'
    # cmrNodeVersion = '24.24.0'

    # Client-side operation timeout in seconds for each solution import and
    # Dynamics 365 app installation. It also bounds parallel export, hook,
    # operation-budget and configuration-data worker waits. Omitted uses the
    # shared default in alm-config-defaults.psd1. Increase this value when large
    # solutions time out. The CI job timeout still applies, and a timed-out
    # client request does not prove that Dataverse has stopped importing; check
    # Solution history before retrying.
    # importTimeoutSeconds = 7200

    # Legacy BUILD validation baseline. Set baselines per branch with
    # branches.<branch>.buildValidation.baselineRelease instead. This value is a
    # fallback for branches whose entry has no baselineRelease key; setup may migrate
    # it into branch settings for repositories that predate the branches map. The
    # guided Advanced step edits this fallback, and apply never resets it.
    buildValidation = @{
        # Accepted values:
        # - '': deploy only the candidate build; no baseline.
        # - '@<environment-name>': use the most recently successful BUILD release
        #   recorded as deployed to that environment. If no pointer exists, BUILD
        #   warns and deploys only the candidate.
        # - Azure DevOps BUILD run ID or exact build number.
        # - GitHub BUILD run ID or GitHub release tag; a run ID resolves to its tag.
        # - GitLab BUILD pipeline ID or GitLab release tag; a pipeline ID downloads its build job artifact.
        baselineRelease = ''
    }

    # PAC solution check settings used by BUILD. Per-solution settings merge with
    # these global values; arrays concatenate. Defaults are defined in
    # alm-config-defaults.psd1.
    solutionCheck = @{
        # Run the checker for solutions whose merged value is $true. Other settings
        # are inherited from alm-config-defaults.psd1 unless overridden.
        enabled = $false

        # Checker geography, for example 'Europe', 'UnitedStates', or 'Japan'.
        # geo = 'UnitedStates'

        # Fail when the highest finding has this severity or higher. Values:
        # Critical, High, Medium, Low, Informational.
        # failThreshold = 'High'

        # 'Solution Checker', 'AppSource Certification', a rule-set GUID, or 'none' to
        # omit --ruleSet.
        # ruleSet = 'AppSource Certification'

        # String or array of glob patterns, resolved from solutions/<name>; unmatched
        # patterns warn. Rooted paths are accepted.
        # excludedFiles = @(
        #     'WebResources/**/*.png'
        # )

        # JSON file path, hashtable, or array of override objects, for example
        # @{ Id = '...'; OverrideLevel = 'Medium' }. A JSON file path is passed to PAC
        # as supplied. OverrideLevel uses the same severities as failThreshold.
        # ruleLevelOverride = @(
        #     @{ Id = 'meta-remove-dup-reg'; OverrideLevel = 'Medium' }
        # )

        # Global only. Maximum solutions checked in parallel.
        # maxParallel = 2
    }

    # Optional scoped suppressions for setup and BUILD configuration warnings.
    # Each entry requires a warning ID (or '*'), a scope ('global' or
    # 'solutions/<name>') and a non-empty justification. Setup's Advanced step and
    # docs/config/configuration-warnings.md explain the available IDs.
    # warningSuppressions = @(
    #     @{
    #         id = 'ALM-001'
    #         scope = 'solutions/ContosoApp'
    #         reason = 'Code App source is maintained in another repository.'
    #     }
    # )

    # Optional warning IDs that must fail BUILD as full errors instead of advisory
    # warnings. Use documented IDs from docs/config/configuration-warnings.md.
    # warningErrors = @('ALM-007')

    # Recommended static analysis checks. Guided setup edits these settings from the
    # Advanced > Static analysis menu and does not edit project files. Install the
    # @alm4dataverse/dataverse-analyzers npm package and import it from each npm
    # project's eslint.config.mjs, and install the ALM4Dataverse.DataverseAnalyzers
    # NuGet analyzer package in each .csproj. BUILD reports gaps as ALM-100 to ALM-114
    # configuration warnings. Ecosystem defaults (packages, ESLint config file names,
    # project files, MSBuild properties and accepted analysis modes) live in
    # alm-config-defaults.psd1 under staticAnalysis.ecosystems so forks can override or
    # disable them. Set staticAnalysis.ecosystems here to add application-specific
    # values; arrays merge with the shared defaults.
    # See docs/setup/static-analysis.md and docs/config/alm-config.md.
    staticAnalysis = @{
        # Repository-relative project directory wildcard patterns to leave out of the
        # check, for example 'legacy/*' or 'tools/old-app'. * matches across folders.
        # exclude = @(
        #     'legacy/*'
        # )

        # Optional ecosystem overrides. Shared ecosystem rules live in
        # alm-config-defaults.psd1; set enabled = $false here to skip one ecosystem.
        # The dotnet defaults require ALM4Dataverse.DataverseAnalyzers in every
        # project, in addition to the standard .NET analyzer settings. Override
        # requiredAnalyzerPackages there to change them.
        # ecosystems = @{
        #     npm = @{ enabled = $false }
        #     dotnet = @{ enabled = $false }
        # }
    }
}
