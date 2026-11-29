@{
    # ALM for Dataverse configuration
    #
    # Paths in this file are relative to the directory this file is in (the repo root).
    #
    # FORK CONFIGURATION:
    # To customize defaults in a fork, edit alm-config-defaults.psd1
    # in the ALM4Dataverse repository root.
    # Fork configuration is merged with this file (this file's values take precedence).
    # Arrays append this file's items after defaults; hashtables are merged recursively.
    # This allows forks to add custom defaults without modifying this template.
    #
    # HOOK SCRIPT PATHS AND [ALM] REPLACEMENT:
    # Hook script paths can use the [alm] placeholder to reference the ALM4Dataverse
    # repository root. For example:
    #   '[alm]/custom-hooks/myScript.ps1' -> executes the script from the fork's copy of ALM4Dataverse
    # This is useful for running custom hook scripts provided by the ALM4Dataverse fork.
    # The placeholder is replaced with the absolute path to the ALM repo root before execution.

    # Repository setup metadata. Setup writes provider as 'GitHub' or 'azDO';
    # repository uses the selected provider's format and ref identifies the shared source ref.
    provider = ''
    repository = ''
    ref = ''

    # GitHub setup options; ignored by Azure DevOps setup.
    GitHubUseEnvironments = $true
    GitHubDeploymentPromotionMode = 'manual-gate-tag'
    GitHubUseRepositoryVariablePrefix = $true
    GitHubUseImmutableWifSubject = $false

    # Azure DevOps setup options; ignored by GitHub setup.
    azDOUseAlm4DataverseExtension = $true

    # Branch-specific environment and BUILD validation configuration.
    # Environment names refer to credentials configured in the selected provider.
    branches = @{
        # main = @{
        #     developmentEnvironment = 'Dev-main'
        #     deploymentEnvironments = @('TEST', 'PROD')
        #     buildValidation = @{
        #         environmentName = 'Build-main'
        #         baselineRelease = '@TEST'
        #     }
        # }
    }

    # Solutions to process, in dependency order.
    # Each entry is a hashtable with keys
    # - name: unique solution name.
    # - deployUnmanaged: (optional) boolean indicating whether to deploy unmanaged version.
    # - mappings: (optional) ordered SolutionPackager directives used by BUILD and EXPORT.
    #   Each item can include a buildCommand that runs before packing during BUILD.
    # - serviceAccountUpnConfigKey: (optional) name of the environment configuration key containing
    #   the service account UPN to use when activating processes in this solution.
    #   The default is 'DataverseServiceAccountUpn'
    # - codeApps: (optional) code app project paths relative to the repository root.
    #   Each project is built using npm ci / npm run build. BUILD/IMPORT artifacts
    #   contain only power.config.json and the configured buildPath output; project
    #   metadata, dependencies, secrets, certificates and linked paths are excluded.
    #   Files inside buildPath with secret- or key-like names fail the build; the
    #   codeApps entry in docs/config/alm-config.md lists them. By default, built files
    #   replace the existing Code App component in this solution before import, so
    #   the app must already be included in the solution package. This avoids the
    #   broader Power Platform API RBAC assignment required by PAC push.
    # - codeAppPublishMethod: (optional, default 'solution') use 'pac' to push after
    #   import with PAC CLI. This requires a suitable tenant-scoped Power Platform API RBAC role;
    #   Dataverse application-user permissions alone don't grant access to that API.
    #   https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-rbac-role-assignment
    # - solutionCheck: (optional) per-solution PAC checker settings merged with global solutionCheck
    #   settings below. Use enabled = $false to skip checker for a specific solution.
    solutions = @(
        # Example:
        # @{
        #   name = 'ContosoCore'
        #   codeApps = @('code-apps/customer-portal')
        #   codeAppPublishMethod = 'solution' # Or 'pac' when the identity has API RBAC access
        #   mappings = @(
        #     @{
        #       type = 'FileToFile'
        #       source = 'plugins/Contoso.Plugin/bin/Release/Contoso.Plugin.dll'
        #       destination = 'PluginAssemblies\Contoso.Plugin.dll'
        #       buildCommand = @{
        #         name = 'Build plugin'
        #         executable = 'dotnet'
        #         arguments = @('build', 'plugins/Contoso.Plugin/Contoso.Plugin.csproj', '--configuration', 'Release')
        #         workingDirectory = '.'
        #       }
        #     }
        #     @{
        #       type = 'Folder'
        #       source = 'webresources'
        #       destination = 'WebResources'
        #     }
        #     @{
        #       type = 'FileToPath'
        #       source = 'custom-resources'
        #       destination = 'Other\*.json'
        #     }
        #   )
        #   solutionCheck = @{
        #     enabled = $true
        #     # Use 'none' to omit --ruleSet.
        #     ruleSet = 'none'
        #     # Globs are expanded to concrete files before calling pac.
        #     excludedFiles = @(
        #       'CanvasApps/**/*.msapp'
        #     )
        #     ruleLevelOverride = @(
        #       @{ Id = 'meta-remove-dup-reg'; OverrideLevel = 'Medium' }
        #     )
        #     failThreshold = 'High'
        #   }
        # }
    )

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
    # Power Platform RBAC roles are currently available only at tenant scope; assign an appropriate role to the authenticated identity:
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
    # Node.js version used only when BUILD or IMPORT includes configured codeApps.
    # A major version (for example '22') accepts an installed compatible release or installs the latest stable patch.
    # An exact version (for example '22.14.0') pins the release.
    # nodeVersion = '22'

    # BUILD SemVer settings. PATCH is the CI run number and every build keeps its
    # normalized branch name as a prerelease suffix (for example 1.0.42-main).
    # MAJOR.MINOR also maps to solution Major.Build; solution Minor tracks upgrades.
    buildVersion = @{
        # MAJOR.MINOR used for branches without a specific entry.
        default = '1.0'

        # Keys are full branch names; values are MAJOR.MINOR.
        branches = @{
            main = '1.0'
            # 'develop' = '1.1'
            # 'release/1.x' = '1.0'
        }
    }

    # Export limits count package operations, including managed and unmanaged
    # packages of one solution. Both limits accept 1..8; hooks are not throttled.
    # Missing/null/empty settings use defaults; explicit parallel = $false is kept.
    export = @{
        parallel = $true
        maxParallel = 2
        maxConcurrentOperations = 4
    }

    # Build-command and packing stages each use maxParallel (1..8), independently
    # of solutionCheck.maxParallel. parallel = $false makes both stages sequential.
    # The version guard prevents different solution contents sharing one version;
    # set to $false only to disable that collision check.
    build = @{
        parallel = $true
        maxParallel = 2
        versionCollisionGuard = $true
    }

    # Configuration and reference data versioned as JSON folders.
    #
    # EXPORT writes each entry's records, BUILD packages the folders without
    # listing them in 'assets', and DEPLOY/IMPORT upsert them after solutions are
    # imported. Entries deploy in the listed order; deletion markers are processed
    # in reverse order. See the configuration reference in the shared repository.
    data = @(
        # Minimal form: export every non-system column and track deletions.
        # @{ tableName = 'contoso_category' }

        # Parallel form: each entry opts out of the implicit previous-entry chain.
        # The last entry waits for both independent jobs.
        # @{ name = 'categories'; tableName = 'contoso_category'; dependsOn = @() }
        # @{ name = 'products'; tableName = 'contoso_product'; dependsOn = @() }
        # @{ tableName = 'contoso_setting'; dependsOn = @('categories', 'products') }

        # Common options. Omit 'path' to use 'data/<tableName>'.
        # @{
        #     tableName       = 'contoso_setting'
        #     path            = 'data/settings'
        #     columns         = @('contoso_name', 'contoso_value', 'contoso_categoryid')
        #     filterValues    = @(@{ 'contoso_name:Like' = 'App.%' })
        #     activeOnly      = $true
        #     idProperties    = @('contoso_name')
        #     matchOn         = @('contoso_name')
        #     noUpdateColumns = @('contoso_value')
        # }

        # FetchXML is an alternative to columns/filterValues/orderBy. It controls
        # the entity, attributes, filters, links and ordering itself, so combining
        # it with those properties is rejected. tableName is inferred from the
        # single top-level <entity name="..."> when omitted. Request every column
        # used by idProperties, matchOn or noUpdateColumns.
        # @{
        #     path         = 'data/contoso-queues'
        #     idProperties = @('name')
        #     matchOn      = @('name')
        #     fetchXml     = @'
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

        # onDelete controls removed records: 'delete' (default), 'deactivate',
        # 'none', or a scriptblock receiving ($Records, $Entry, $Context).
        # @{
        #     tableName   = 'contoso_sla_tier'
        #     onDelete    = 'deactivate'
        #     deleteState = @{ statecode = 1; statuscode = 'Inactive' }
        # }

        # exportParameters, deployParameters and deleteParameters pass additional
        # cmdlet parameters. Scriptblock values receive the operation context.
        # @{
        #     tableName        = 'team'
        #     idProperties     = @('name')
        #     ignoreProperties = @('administratorid')
        #     deployParameters = @{
        #         BypassBusinessLogicExecution = @('CustomSync', 'CustomAsync')
        #         Retries                      = 3
        #     }
        # }
    )

    # Configuration data job scheduling.
    # Without dependsOn, each entry waits for every entry listed before it, so the
    # default plan is fully serial. Add dependsOn to opt into dependency-aware
    # parallel execution; independent jobs run concurrently up to maxParallel.
    dataJobs = @{
        maxParallel = 2
    }

    # Extra folders/files to include in build artifacts (copied verbatim).
    # Declarative 'data' folders are packaged automatically; list a folder here
    # only when it is not a data entry (for example, a custom hook's scripts).
    assets = @()

    # Hook scripts executed by the pipeline scripts.
    #
    # Each hook is a list of script paths (relative to repo/artifact root).
    # Hooks are optional; leave them empty (@()) when not needed.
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
    # preDeploy, dataMigrations, postDeploy:
    #   - ArtifactsPath: path to the artifacts directory
    #   - UseUnmanagedSolutions: boolean indicating if unmanaged solutions are being deployed
    #
    hooks = @{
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

        # Called by `pipelines/scripts/deploy.ps1` after publish customizations.
        # Declarative 'data' entries are deployed before this hook runs.
        postDeploy = @()

        # Called by `pipelines/scripts/build.ps1` before packing solutions.
        preBuild   = @()

        # Called by `pipelines/scripts/build.ps1` after packing solutions/copying assets.
        postBuild  = @()

        # Called by `pipelines/scripts/deploy.ps1` after solutions are staged but before upgrades.
        # Use this for data migration scripts (e.g., moving data from one column to another before they disappear).
        dataMigrations = @()
    }

    # PowerShell modules required by the scripts in addition to the default modules.
    # or to override with specific versions.

    # Key = module name,
    # Value = version ('' = latest stable version, 'prerelease' = latest prerelease, or specific version).
    scriptDependencies = @{
        # Example:
        # 'PnP.PowerShell' = '1.12.0'
    }

    # NuGet libraries used by the deployment runtime, downloaded from nuget.org and
    # cached under HOME/.alm4dataverse/tools/nuget. Values must be exact versions.
    # DotLiquid renders $(NAME | filter) placeholders such as url_encode and default.
    # nugetDependencies = @{
    #     DotLiquid = '2.3.260'
    # }

    # Power Apps CLI version used by pipeline scripts.
    # Optional override. Defaults from ALM4Dataverse are used when omitted.
    # Supports: '' (latest stable), 'prerelease', or a specific version.
    # pacCliVersion = '2.13.1'

    # Timeout in seconds for each solution import operation (default: 10800).
    # Increase this value if solution imports time out in large or complex environments.
    # importTimeoutSeconds = 10800

    # Legacy BUILD validation baseline. Set baselines per branch with
    # branches.<branch>.buildValidation.baselineRelease instead. This value applies
    # only to branches whose entry has no baselineRelease key; setup migrates it
    # into branch settings for repositories that predate the branches map.
    # Empty string deploys only the current build; an Azure DevOps BUILD run ID
    # or build number, or GitHub BUILD run ID/release tag selects a fixed baseline.
    # '@environment-name' selects the most recently successful BUILD release
    # deployed to that environment.
    buildValidation = @{
        baselineRelease = ''
    }

    # PAC solution check settings used by BUILD.
    # Set enabled = $true globally or per-solution to activate checks.
    # Per-solution settings are merged with these global settings.
    #
    # Supported severities for failThreshold and OverrideLevel:
    # Critical, High, Medium, Low, Informational.
    #
    # ruleSet values:
    # - 'Solution Checker' (default)
    # - 'AppSource Certification'
    # - GUID
    # - 'none' (do not pass --ruleSet)
    #
    # solutionCheck = @{
    #     enabled = $true
    #     geo = 'Europe'
    #     failThreshold = 'Critical'
    #     ruleSet = 'Solution Checker'
    #     excludedFiles = @(
    #         'WebResources/**/*.png'
    #     )
    #     ruleLevelOverride = @(
    #         @{ Id = 'meta-remove-dup-reg'; OverrideLevel = 'Medium' }
    #     )
    #     maxParallel = 4
    # }
}
