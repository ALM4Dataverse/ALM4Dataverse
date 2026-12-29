@{
    # Consumer configuration overrides scalars, recursively merges hashtables and
    # appends arrays. Keep shared defaults here rather than in copied repositories.

    # GitLab CI deployment promotion. 'manual' runs each DEPLOY job manually with
    # when: manual; 'environment-approval' relies on protected environment approval
    # rules before the job runs. Ignored for GitHub and Azure DevOps.
    GitLabDeploymentPromotionMode = 'manual'
    # Protect GitLab deployment environments so only authorized users can run
    # deployment jobs. Ignored for GitHub and Azure DevOps.
    GitLabUseProtectedEnvironments = $true

    scriptDependencies = @{
        # 4.1.1 includes the cloud-aware Dataverse environment discovery added in 4.1.0 and the 3.5.5 fixes.
        "Rnwood.Dataverse.Data.PowerShell" = "4.1.1"
        # Pin Az.Accounts to avoid Azure assembly conflicts with Dataverse PowerShell.
        "Az.Accounts" = "5.5.5"
    }

    # Power Apps CLI version used by pipeline scripts.
    # Supports: '' (latest stable), 'prerelease', or an exact version.
    pacCliVersion = '2.17.1'

    # Infrastructure command-line tools used by built-in module deployments.
    # Values are exact versions; BUILD records the installed versions in the lock file.
    azureCliVersion = '2.94.1'
    bicepCliVersion = '0.50.24'
    terraformCliVersion = '1.17.3'

    # NuGet libraries downloaded from nuget.org and cached under
    # HOME/.alm4dataverse/tools/nuget. Values must be exact versions; BUILD records
    # them in scriptDependencies.lock.json. DotLiquid renders $(NAME | filter)
    # placeholders in configured setting values.
    nugetDependencies = @{
        DotLiquid = '2.3.260'
    }

    # Node.js version required for BUILD/IMPORT when a solution configures codeApps.
    # Set a major version to use an installed compatible release or download the latest stable patch.
    nodeVersion = '26'

    # Microsoft cloud used by the Power Platform API, BAP, Dataverse discovery,
    # CMR, Azure CLI/Az authentication and PAC.
    # Valid values: public, test, preprod, usgov, usgovhigh, usgovdod, china.
    # Only public has been tested; report results for the other clouds.
    cloud = 'public'
    # Experimental CMR app automation. API operations use the Power Platform API
    # with the pipeline identity; the CLI is used only for local packing.
    # CMR CLI and Node.js versions used when cmrApps are configured.
    # CMR CLI 1.2.0 requires Node.js 24.11 or newer; Node 24 remains isolated from codeApps' nodeVersion.
    # cmrCliVersion accepts '' (latest stable), 'prerelease', or an exact npm version.
    cmrCliVersion = '1.2.0'
    cmrNodeVersion = '24.24.0'
    cmrApps = @()

    # Fabric CLI version used when Fabric workspaces are configured.
    # Accepts '' (latest stable), 'prerelease', or an exact version.
    # Exact pins are recommended so artifacts stay reproducible.
    fabricCliVersion = '1.9.0'

    # Workspace-scoped Power BI and Fabric items. Workspace GUIDs and values
    # used by parameter.yml $ENV: tokens come from each target's provider
    # environment configuration, never from this file.
    fabric = @{
        workspaces = @()
    }

    # Deployment assurance validates preflight inputs before mutation,
    # verifies the deployed state afterwards and optionally creates a
    # per-environment backup checkpoint before a DEPLOY. Backup is opt-in.
    deploymentAssurance = @{
        preflight    = $false
        verification = $false
        backup       = @{
            environments = @()
        }
    }

    # Whether every configured Power Platform environment must include Dataverse.
    # Set to $false for repositories whose environments omit Dataverse. EXPORT, BUILD and DEPLOY then allow
    # CMR apps and fail clearly when Dataverse-dependent features are configured.
    requiresDataverse = $true

    # Configuration modules that require Dataverse. When requiresDataverse is $false,
    # EXPORT, BUILD and DEPLOY reject non-empty values for these settings, and pipeline
    # tooling skips Dataverse-backed work. Add a setting here when a framework module
    # depends on Dataverse so non-Dataverse validation and reports stay complete.
    dataverseDependentModules = @(
        'solutions'
        'd365Apps'
        'usePackageDeployer'
        'data'
        'classicPowerPagesSites'
        'modules'
        'securityAssignments'
        'organizationSettings'
        'postDeployOrganizationSettings'
        'orgDbOrgSettings'
        'postDeployOrgDbOrgSettings'
        'powerPlatformSettings'
        'postDeployPowerPlatformSettings'
    )

    # PowerShell modules in scriptDependencies that are only needed when
    # requiresDataverse is $true. installdependencies.ps1 skips these modules when
    # Dataverse is off and still installs and loads the remaining configured modules
    # (for example PnP.PowerShell or hook dependencies). Az.Accounts stays enabled
    # because Dataverse-independent WIF token acquisition and hooks can use it.
    dataverseDependentPowerShellModules = @(
        'Rnwood.Dataverse.Data.PowerShell'
    )

    # Timeout in seconds for each solution import and Dynamics 365 app
    # installation. Also bounds parallel export/hook/operation-budget and
    # configuration-data worker waits. Increase this value when operations time
    # out in large or complex environments.
    importTimeoutSeconds = 10800
    organizationSettings = @{}
    postDeployOrganizationSettings = @{}
    orgDbOrgSettings = @{}
    postDeployOrgDbOrgSettings = @{}
    powerPlatformSettings = @{}
    postDeployPowerPlatformSettings = @{}

    # Configuration data exported to JSON folders, packaged by BUILD and deployed
    # after solution import. Application repositories add entries here; the empty
    # default keeps the feature off. See the template and configuration reference.
    data = @()

    # Maximum concurrent configuration data jobs. Entries only run in parallel
    # when they declare dependsOn; the default dependency chain stays serial.
    dataJobs = @{
        maxParallel = 2
    }

    # Infrastructure modules are declared by application repositories. Their
    # parameters are resolved from process environment variables during BUILD
    # and deployment; an existing empty environment value is valid.
    modules = @()

    # Optional Dynamics 365 app packages required by the application. EXPORT fills
    # omitted minimumVersion values from the connected development environment.
    d365Apps = @()

    # Branch release base used by BUILD SemVer and solution versions.
    # The MAJOR.MINOR pair is mapped to Dataverse solution Major.Build.
    buildVersion = @{
        default = '1.0'
        branches = @{}
    }

    # Package exports and version updates share an operation budget; hooks do not.
    # Both integer limits accept 1..8; parallel = $false retains sequential export.
    export = @{
        parallel = $true
        maxParallel = 2
        maxConcurrentOperations = 4
    }

    # Code app/site, build-command and packing stages each use this limit (1..8),
    # independently of checker concurrency. All code projects and build commands
    # finish before packing starts. The content guard prevents different solution
    # contents sharing one version.
    build = @{
        parallel = $true
        maxParallel = 2
        versionCollisionGuard = $true
    }

    # Preview: build a Package Deployer package during BUILD and deploy managed
    # solutions through it. Requires Windows runners, PAC's Windows installer and
    # at least one managed solution. See docs/config/alm-config.md.
    usePackageDeployer = $false

    # Playwright UI tests for the deployed application. Tests are opt-in per target
    # environment: list the provider environment names in environments, or set
    # environmentMode = 'All' to run everywhere. Account slots are named in
    # accounts; accountAuthentication selects Password + TOTP or certificate
    # sign-in, and setup stores their usernames and secrets in provider storage.
    # See docs/usage/adding-ui-tests.md.
    playwright = @{
        enabled            = $false
        path               = 'tests/playwright'
        runOn              = @()
        failOperation      = $true
        timeoutMinutes     = 30
        accounts           = @()
        accountAuthentication = 'Password'
        environmentMode    = 'OptIn'
        environments       = @()
        excludedEnvironments = @()
        devWorkflow        = $true
    }

    # Temporary workarounds for upstream platform defects. Enabled by default;
    # set a workaround to $false only when the defect is fixed upstream or the
    # affected content is not used.
    workarounds = @{
        # Repairs PAC CLI decoding percent-encoded botcomponent file attachment
        # names into folders or decoded characters during EXPORT, BUILD and
        # deployment, including legacy decoded source before BUILD packs it.
        # https://github.com/microsoft/powerplatform-build-tools/issues/1528
        # https://github.com/microsoft/powerplatform-build-tools/issues/1253
        agentFileAttachmentPaths = $true
    }

    # PAC solution check configuration used during BUILD.
    # Set enabled = $true globally or per-solution to activate checks.
    solutionCheck = @{
        enabled = $false

        # Geographic region for solution checker service.
        geo = 'Europe'

        # Build fails when the highest finding severity is >= this threshold.
        # Supported: Critical, High, Medium, Low, Informational
        failThreshold = 'Critical'

        # Rule set to run. Use 'none' to omit --ruleSet.
        # Examples: 'Solution Checker', 'AppSource Certification', '<GUID>'
        ruleSet = 'Solution Checker'

        # Globs resolved per solution to concrete files and passed to --excludedFiles.
        excludedFiles = @()

        # Rule level overrides. Can be a JSON file path, hashtable, or array.
        # Example item: @{ Id = 'meta-remove-dup-reg'; OverrideLevel = 'Medium' }
        ruleLevelOverride = @()

        # Maximum number of solutions to check in parallel.
        maxParallel = 4
    }

    # Recommended static analysis checks used by BUILD, grouped by ecosystem.
    # The setting is edited from the Advanced setup menu and projects own
    # their analyzer configuration. Ecosystem defaults are rules that forks and
    # applications can override or disable without changing the shared scripts.
    # See docs/config/alm-config.md and docs/setup/static-analysis.md.
    staticAnalysis = @{
        exclude = @()
        ecosystems = @{
            npm = @{
                enabled = $true
                requiredPackages = @(
                    '@alm4dataverse/dataverse-analyzers'
                    'eslint'
                    'typescript'
                )
                presetImport = '@alm4dataverse/dataverse-analyzers'
                eslintConfigFiles = @(
                    'eslint.config.mjs'
                    'eslint.config.js'
                    'eslint.config.cjs'
                    'eslint.config.mts'
                    'eslint.config.cts'
                    'eslint.config.ts'
                )
                lintScriptName = 'lint'
                lintScriptPattern = 'eslint'
            }
            dotnet = @{
                enabled = $true
                projectFilePattern = '*.csproj'
                buildPropsFile = 'Directory.Build.props'
                enableAnalyzersProperty = 'EnableNETAnalyzers'
                analysisModeProperty = 'AnalysisMode'
                analysisLevelProperty = 'AnalysisLevel'
                legacyAnalysisLevelProperty = 'EffectiveAnalysisLevel'
                acceptedAnalysisModes = @(
                    'Recommended'
                    'All'
                    'AllEnabledByDefault'
                )
                legacyAnalyzerPackage = 'Microsoft.CodeAnalysis.NetAnalyzers'
                legacyPackageConfigFile = 'packages.config'
                requiredAnalyzerPackages = @(
                    'ALM4Dataverse.DataverseAnalyzers'
                )
            }
        }
    }
}
