function Get-AlmLatestReleaseVersion {
    <#
    .SYNOPSIS
        Returns the newest ALM4Dataverse release this tool recognizes.
    .DESCRIPTION
        Set this to the version being released before pushing its tag. Setup and the CLI
        refuse newer releases because they cannot know what those releases support. The
        release tests fail for a tag newer than this value, so the release is not published.
        See "Version Profiles" in .github/contributing/maintainers.md.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return '1.59.1'
}

function Get-AlmVersionProfileCatalog {
    <#
    .SYNOPSIS
        Returns the declarative compatibility profiles understood by this tool.
    .DESCRIPTION
        Profiles describe target shared releases without loading or executing code from
        those refs. Capabilities gate setup editors, CLI commands and plan compilation.

        Each profile covers every release from FirstVersion to ReleaseVersion. The
        current profile covers the moving branches and every release from its
        FirstVersion to Get-AlmLatestReleaseVersion. When a change alters the
        capabilities or shared template version after a release, first copy the released
        values to a new fixed profile that ends at that release, then set the current
        FirstVersion to the next version. tests/SetupVersionProfiles.Tests.ps1 compares
        this catalog with every release tag.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    $coreCapabilities = @(
        'core', 'solutions', 'solution-mappings', 'configuration-data', 'infrastructure-modules',
        'build-tuning', 'runtime-dependencies', 'deployment', 'assets', 'hooks', 'environments-identities'
    )
    # Each set adds to the one before it, so a profile states only what its releases gained.
    $v127 = $coreCapabilities + @('classic-pages', 'sharepoint-pnp')
    $v137 = $v127 + @('d365-apps', 'runner-configuration', 'solution-check', 'managed-identities')
    $v141 = $v137 + @('environment-value-sources')
    $v143 = $v141 + @('fabric')
    $v144 = $v143 + @('playwright')
    $v146 = $v144 + @('deployment-assurance')
    $v148 = $v146 + @('workarounds')
    $v150 = $v148 + @('unmanaged-cleanup', 'configuration-warnings', 'static-analysis')
    $v151 = $v150 + @('deployment-order')
    $v154 = $v151 + @('dataverse-requirement', 'package-deployer')
    $v159 = $v154 + @('gitlab')

    $catalog = [ordered]@{}
    foreach ($release in @(
            @{ First = '1.26.1'; Last = '1.26.1'; Template = '2'; Capabilities = $coreCapabilities }
            @{ First = '1.27.0'; Last = '1.27.0'; Template = '3'; Capabilities = $v127 }
            @{ First = '1.28.0'; Last = '1.28.0'; Template = '6'; Capabilities = $v127 }
            @{ First = '1.37.1'; Last = '1.37.1'; Template = '8'; Capabilities = $v137 }
            @{ First = '1.38.0'; Last = '1.40.1'; Template = '8'; Capabilities = $v137 }
            @{ First = '1.41.0'; Last = '1.42.0'; Template = '9'; Capabilities = $v141 }
            @{ First = '1.43.0'; Last = '1.43.0'; Template = '10'; Capabilities = $v143 }
            @{ First = '1.44.0'; Last = '1.45.0'; Template = '11'; Capabilities = $v144 }
            @{ First = '1.46.0'; Last = '1.47.0'; Template = '12'; Capabilities = $v146 }
            @{ First = '1.48.0'; Last = '1.49.0'; Template = '12'; Capabilities = $v148 }
            @{ First = '1.49.1'; Last = '1.49.2'; Template = '13'; Capabilities = $v148 }
            @{ First = '1.50.0'; Last = '1.50.0'; Template = '13'; Capabilities = $v150 }
            @{ First = '1.51.0'; Last = '1.53.1'; Template = '13'; Capabilities = $v151 }
            @{ First = '1.54.0'; Last = '1.58.2'; Template = '15'; Capabilities = $v154 }
        )) {
        $catalog["v$($release.Last)"] = @{
            Label = "v$($release.Last)"; FirstVersion = $release.First; ReleaseVersion = $release.Last
            TemplateVersion = $release.Template; Floating = $false; Capabilities = @($release.Capabilities)
        }
    }
    $latestRelease = Get-AlmLatestReleaseVersion
    $catalog['current'] = @{
        Label = "v$latestRelease"; FirstVersion = '1.59.0'; ReleaseVersion = $latestRelease; TemplateVersion = '15'; Floating = $true
        Capabilities = @($v159)
        Aliases = @('main', 'master', 'stable', 'latest', 'current')
    }
    return $catalog
}

function ConvertTo-AlmReleaseVersion {
    <#
    .SYNOPSIS
        Reads the version from a release tag such as v1.2.3, or returns null for any other ref.
    #>
    [CmdletBinding()]
    [OutputType([version])]
    param([Parameter()][AllowEmptyString()][string]$Ref = '')

    $normalized = $Ref.Trim() -replace '^refs/tags/', ''
    if ($normalized -cnotmatch '^v(?<version>(0|[1-9]\d{0,8})(\.(0|[1-9]\d{0,8})){2,3})$') { return $null }
    return [version]$Matches['version']
}

function Find-AlmVersionProfileId {
    <#
    .SYNOPSIS
        Finds the catalog profile that covers a release version, or returns an empty string.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][version]$Version)

    $catalog = Get-AlmVersionProfileCatalog
    foreach ($profileId in @($catalog.Keys)) {
        $versionProfile = $catalog[$profileId]
        if ($Version -ge [version][string]$versionProfile.FirstVersion -and $Version -le [version][string]$versionProfile.ReleaseVersion) {
            return [string]$profileId
        }
    }
    return ''
}

function Test-AlmNewerReleaseRef {
    <#
    .SYNOPSIS
        Reports whether a ref is a release tag newer than this tool recognizes.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowEmptyString()][string]$Ref = '')

    $version = ConvertTo-AlmReleaseVersion -Ref $Ref
    return ($null -ne $version -and $version -gt [version](Get-AlmLatestReleaseVersion))
}

function Get-AlmUnsupportedVersionMessage {
    <#
    .SYNOPSIS
        Explains why a configured version is not supported and what to do about it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$Ref = '')

    if (Test-AlmNewerReleaseRef -Ref $Ref) {
        return "ALM4Dataverse '$Ref' is newer than this version of setup and the CLI, which supports releases up to v$(Get-AlmLatestReleaseVersion). Use setup or the CLI from the '$Ref' release."
    }
    return "The configured ALM4Dataverse version '$Ref' is not supported. Choose a supported version to upgrade and pin before setup can continue."
}

function Get-AlmVersionProfileAliases {
    [CmdletBinding()]
    [OutputType([object[]])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all aliases in the version profile catalog.')]
    param()
    $aliases = [System.Collections.Generic.List[string]]::new()
    foreach ($catalogProfile in (Get-AlmVersionProfileCatalog).Values) {
        if (-not $catalogProfile.ContainsKey('Aliases')) { continue }
        foreach ($alias in @($catalogProfile.Aliases)) { if ($alias) { $aliases.Add([string]$alias) } }
    }
    return @($aliases.ToArray())
}

function Test-AlmFloatingVersionRef {
    <#
    .SYNOPSIS
        Reports whether the configured ALM4Dataverse source is a moving branch rather than a fixed tag or commit.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowEmptyString()][string]$Ref = '')

    $normalized = $Ref.Trim() -replace '^refs/(heads|tags)/', ''
    if ([string]::IsNullOrWhiteSpace($normalized)) { return $true }
    if ($normalized -match '^[a-fA-F0-9]{40}$') { return $false }
    return ($null -eq (ConvertTo-AlmReleaseVersion -Ref $normalized))
}

function Resolve-AlmVersionProfile {
    <#
    .SYNOPSIS
        Resolves a configured ALM4Dataverse branch, tag, or commit (or a caller template version) to a declarative profile.
    .DESCRIPTION
        Never loads code from the target version. Unknown versions return Supported = false
        so the caller can fail closed instead of applying latest rules to an unknown release.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter()][AllowEmptyString()][string]$Ref = '',
        [Parameter()][AllowEmptyString()][string]$CallerTemplateVersion = '',
        [Parameter()][AllowEmptyString()][string]$RequiredCapability = ''
    )

    $catalog = Get-AlmVersionProfileCatalog
    $normalized = $Ref.Trim() -replace '^refs/(heads|tags)/', ''
    $floating = Test-AlmFloatingVersionRef -Ref $Ref
    $releaseVersion = ConvertTo-AlmReleaseVersion -Ref $normalized
    if ($null -ne $releaseVersion) {
        $profileId = Find-AlmVersionProfileId -Version $releaseVersion
        if ($profileId) {
            $versionProfile = $catalog[$profileId]
            $supportsRequiredCapability = [string]::IsNullOrWhiteSpace($RequiredCapability) -or
                (Test-AlmVersionProfileCapability -ProfileId $profileId -Capability $RequiredCapability)
            if ($supportsRequiredCapability) {
                return @{
                    Supported = $true; ProfileId = $profileId; Label = $normalized; ReleaseVersion = [string]$releaseVersion
                    TemplateVersion = [string]$versionProfile.TemplateVersion
                    Capabilities = @($versionProfile.Capabilities); Floating = $false; Ref = $Ref; PinOptions = @($normalized)
                }
            }
            return @{
                Supported = $false; ProfileId = ''; Label = ''; ReleaseVersion = [string]$releaseVersion
                TemplateVersion = [string]$versionProfile.TemplateVersion
                Capabilities = @(); Floating = $false; Ref = $Ref; PinOptions = @()
            }
        }
    }
    $releaseLabels = @(Get-AlmSupportedVersionProfiles | ForEach-Object { [string]$_.Label })
    foreach ($profileId in @($catalog.Keys)) {
        $versionProfile = $catalog[$profileId]
        if ($versionProfile.ContainsKey('Aliases') -and @($versionProfile.Aliases) -contains $normalized) {
            $supportsRequiredCapability = [string]::IsNullOrWhiteSpace($RequiredCapability) -or
                (Test-AlmVersionProfileCapability -ProfileId $profileId -Capability $RequiredCapability)
            if (-not $supportsRequiredCapability) {
                return @{
                    Supported = $false; ProfileId = ''; Label = ''; ReleaseVersion = [string]$versionProfile.ReleaseVersion
                    TemplateVersion = [string]$versionProfile.TemplateVersion
                    Capabilities = @(); Floating = $true; Ref = $Ref; PinOptions = @()
                }
            }
            return @{
                Supported = $true; ProfileId = $profileId; Label = [string]$versionProfile.Label; TemplateVersion = [string]$versionProfile.TemplateVersion
                ReleaseVersion = [string]$versionProfile.ReleaseVersion
                Capabilities = @($versionProfile.Capabilities); Floating = $true; Ref = $Ref; PinOptions = @($releaseLabels[-1])
            }
        }
    }
    # Caller template versions can identify the profile of a full commit SHA, which is
    # intrinsically fixed. Never infer a profile for an arbitrary tag or branch name:
    # an unrecognized ref must fail closed so setup asks the user to upgrade or pin.
    # Several profiles can share a template version. Use the oldest, because its
    # capabilities are the only ones that every commit with that template has. When the
    # caller asks for a platform-specific capability such as GitLab CI, select the
    # oldest profile with that template version that also supports the capability.
    if ($normalized -match '^[a-fA-F0-9]{40}$' -and -not [string]::IsNullOrWhiteSpace($CallerTemplateVersion)) {
        foreach ($profileId in @($catalog.Keys)) {
            $versionProfile = $catalog[$profileId]
            if ([string]$versionProfile.TemplateVersion -ne $CallerTemplateVersion) { continue }
            if (-not [string]::IsNullOrWhiteSpace($RequiredCapability) -and
                -not (Test-AlmVersionProfileCapability -ProfileId $profileId -Capability $RequiredCapability)) { continue }
            $pinOptions = @()
            $labelVersion = ConvertTo-AlmReleaseVersion -Ref ([string]$versionProfile.Label)
            if ($null -ne $labelVersion) {
                $labelProfileId = Find-AlmVersionProfileId -Version $labelVersion
                if ($labelProfileId -and ([string]::IsNullOrWhiteSpace($RequiredCapability) -or
                        (Test-AlmVersionProfileCapability -ProfileId $labelProfileId -Capability $RequiredCapability))) {
                    $pinOptions = @([string]$versionProfile.Label)
                }
            }
            return @{
                    Supported = $true; ProfileId = $profileId; Label = [string]$versionProfile.Label; TemplateVersion = [string]$versionProfile.TemplateVersion
                    ReleaseVersion = [string]$versionProfile.ReleaseVersion
                Capabilities = @($versionProfile.Capabilities); Floating = $false; Ref = $Ref; PinOptions = @($pinOptions)
            }
        }
    }
    return @{
        Supported = $false; ProfileId = ''; Label = ''; ReleaseVersion = ''; TemplateVersion = ''; Capabilities = @(); Floating = $floating; Ref = $Ref
        PinOptions = @($releaseLabels)
    }
}

function Test-AlmVersionProfileCapability {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ProfileId,
        [Parameter(Mandatory)][string]$Capability
    )
    $catalog = Get-AlmVersionProfileCatalog
    if (-not $catalog.Contains($ProfileId)) { return $false }
    if ($Capability -eq 'core') { return $true }
    return @($catalog[$ProfileId].Capabilities) -contains $Capability
}

function Get-AlmCommandCapability {
    <#
    .SYNOPSIS
        Maps a CLI command name or setup activity to the capability profile it requires.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$CommandName)

    $command = $CommandName.Trim().ToLowerInvariant()
    if ($command -match '^(classic-pages|classic power pages)(\s|$)') { return 'classic-pages' }
    if ($command -match '^(sharepoint|sharepoint pnp)(\s|$)') { return 'sharepoint-pnp' }
    if ($command -match '^(fabric|fabric workspace)(\s|$)') { return 'fabric' }
    if ($command -match '^playwright(\s|$)') { return 'playwright' }
    if ($command -match '^(d365-app|d365-apps|dynamics 365 apps)(\s|$)') { return 'd365-apps' }
    if ($command -match '^(cmr|cmr-apps)(\s|$)') { return 'runtime-dependencies' }
    if ($command -match '^solution(\s+mapping|\s+mappings|$)') { return 'solution-mappings' }
    if ($command -match '^(infrastructure-module|infrastructure modules|modules)(\s|$)') { return 'infrastructure-modules' }
    if ($command -match '^(data|configuration data)(\s|$)') { return 'configuration-data' }
    if ($command -match '^(tuning|build-tuning)(\s|$)') { return 'build-tuning' }
    if ($command -match '^(workaround|workarounds)(\s|$)') { return 'workarounds' }
    if ($command -match '^(runtime|runtime-dependencies)(\s|$)') { return 'runtime-dependencies' }
    if ($command -match '^(dataverse-requirement|dataverse requirement)(\s|$)') { return 'dataverse-requirement' }
    if ($command -match '^(asset|assets)(\s|$)') { return 'assets' }
    if ($command -match '^(hook|hooks)(\s|$)') { return 'hooks' }
    if ($command -match '^(runner)(\s|$)') { return 'runner-configuration' }
    if ($command -match '^(value-source|environment-value-sources)(\s|$)') { return 'environment-value-sources' }
    if ($command -match '^solution-check(\s|$)') { return 'solution-check' }
    if ($command -match '^(environment|identity|value)(\s|$)') { return 'environments-identities' }
    if ($command -match '^(assurance|deployment assurance)(\s|$)') { return 'deployment-assurance' }
    if ($command -match '^(warning|warning suppression|configuration warnings)(\s|$)') { return 'configuration-warnings' }
    if ($command -match '^(static-analysis|static analysis)(\s|$)') { return 'static-analysis' }
    if ($command -match '^(deployment-order|deployment order|deployment ordering)(\s|$)') { return 'deployment-order' }
    if ($command -match '^(deployment)(\s|$)') { return 'deployment' }
    if ($command -match '^(solution)(\s|$)') { return 'solutions' }
    return 'core'
}

function Get-AlmConfigKeyCapability {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Key)

    switch -Regex ($Key) {
        '^(solutions\.managedIdentities)$' { return 'managed-identities' }
        '^(solutions\.unmanagedCleanup)$' { return 'unmanaged-cleanup' }
        '^(classicPowerPagesSites)$' { return 'classic-pages' }
        '^(sharepointpnp)$' { return 'sharepoint-pnp' }
        '^(fabric|fabricCliVersion)$' { return 'fabric' }
        '^(playwright)$' { return 'playwright' }
        '^(d365Apps)$' { return 'd365-apps' }
        '^(modules)$' { return 'infrastructure-modules' }
        '^(data|dataJobs)$' { return 'configuration-data' }
        '^(buildVersion|export|build|buildValidation)$' { return 'build-tuning' }
        '^(workarounds)$' { return 'workarounds' }
        '^(usePackageDeployer)$' { return 'package-deployer' }
        '^(scriptDependencies|nugetDependencies|pacCliVersion|nodeVersion|azureCliVersion|bicepCliVersion|terraformCliVersion|cmrApps|cmrCliVersion|cmrNodeVersion)$' { return 'runtime-dependencies' }
        '^(requiresDataverse|dataverseDependentModules|dataverseDependentPowerShellModules)$' { return 'dataverse-requirement' }
        '^(assets)$' { return 'assets' }
        '^(hooks)$' { return 'hooks' }
        '^(runner)$' { return 'runner-configuration' }
        '^(solutionCheck)$' { return 'solution-check' }
        '^(environmentValueSources)$' { return 'environment-value-sources' }
        '^(solutions)$' { return 'solutions' }
        '^(branches)$' { return 'environments-identities' }
        '^(deploymentAssurance)$' { return 'deployment-assurance' }
        '^(warningSuppressions|warningErrors)$' { return 'configuration-warnings' }
        '^(staticAnalysis)$' { return 'static-analysis' }
        '^(GitHubDeploymentPromotionMode|GitHubUseEnvironments|GitHubUseRepositoryVariablePrefix|GitHubUseImmutableWifSubject|azDOUseAlm4DataverseExtension)$' { return 'deployment' }
        '^(GitLabDeploymentPromotionMode|GitLabUseProtectedEnvironments)$' { return 'gitlab' }
        default { return 'core' }
    }
}

function Get-AlmSetupCompatiblePinOptions {
    <#
    .SYNOPSIS
        Filters pin targets to release profiles this setup version can generate correctly.
    .DESCRIPTION
        Generated workflow and pipeline files embed the shared template version of the
        setup that writes them. Pinning to a release with a different template version
        would produce files that the pinned release's own templates reject, so that
        target is not offered. TemplateVersion defaults to the running setup version.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all compatible pin targets for a version state.')]
    param(
        [Parameter()][AllowEmptyCollection()][string[]]$PinOptions = @(),
        [Parameter()][AllowEmptyString()][string]$TemplateVersion = ''
    )

    if ([string]::IsNullOrWhiteSpace($TemplateVersion)) { $TemplateVersion = Get-AlmSharedTemplateVersion }
    $compatible = [System.Collections.Generic.List[string]]::new()
    foreach ($pinOption in $PinOptions) {
        if ([string]::IsNullOrWhiteSpace([string]$pinOption)) { continue }
        $pinProfile = Resolve-AlmVersionProfile -Ref ([string]$pinOption)
        if (-not $pinProfile.Supported -or $pinProfile.Floating) { continue }
        if ([string]$pinProfile.TemplateVersion -ne [string]$TemplateVersion) { continue }
        if ($compatible -notcontains [string]$pinOption) { $compatible.Add([string]$pinOption) }
    }
    return [string[]]@($compatible.ToArray())
}

function Get-AlmSetupTemplateVersionMismatchMessage {
    <#
    .SYNOPSIS
        Explains why the resolved version profile cannot be generated by this setup version.
    .DESCRIPTION
        Returns an empty string when the profile uses the running setup's shared template
        version. Full setup generation calls this before writing workflow and pipeline
        files, so a mismatched pin fails with an actionable message instead of producing
        files that the pinned release's templates reject on their first run.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][hashtable]$VersionState,
        [Parameter()][AllowEmptyString()][string]$TemplateVersion = ''
    )

    if ([string]::IsNullOrWhiteSpace($TemplateVersion)) { $TemplateVersion = Get-AlmSharedTemplateVersion }
    if (-not $VersionState.Supported -or [string]::IsNullOrWhiteSpace([string]$VersionState.TemplateVersion)) { return '' }
    if ([string]$VersionState.TemplateVersion -eq [string]$TemplateVersion) { return '' }
    $explanation = "ALM4Dataverse $($VersionState.Label) uses shared template version $($VersionState.TemplateVersion), but this setup generates template version $TemplateVersion."
    # Setup in v1.38.0 to v1.57.1 doesn't recognize its own version, so it can't be used instead.
    $release = ConvertTo-AlmReleaseVersion -Ref ([string]$VersionState.Label)
    if ($null -ne $release -and $release -ge [version]'1.38.0' -and $release -le [version]'1.57.1') { return "$explanation Choose a version that uses template version $TemplateVersion." }
    return "$explanation Run setup from the $($VersionState.Label) release to pin this repository to it, or choose a version that uses template version $TemplateVersion."
}

function Get-AlmSupportedVersionProfiles {
    <#
    .SYNOPSIS
        Lists the newest release of each version profile in ascending version order.
    .DESCRIPTION
        Callers present these immutable version tags as upgrade or pin targets. The
        latest release comes from the current profile, unless current already describes
        changes that no release contains yet.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all supported release profiles in the version catalog.')]
    param()

    $catalog = Get-AlmVersionProfileCatalog
    $profiles = [System.Collections.Generic.List[object]]::new()
    foreach ($profileId in @($catalog.Keys)) {
        $catalogProfile = $catalog[$profileId]
        if ([version][string]$catalogProfile.FirstVersion -gt [version][string]$catalogProfile.ReleaseVersion) { continue }
        $profiles.Add([pscustomobject]@{
                ProfileId       = [string]$profileId
                Label           = [string]$catalogProfile.Label
                FirstLabel      = "v$($catalogProfile.FirstVersion)"
                ReleaseVersion  = [version][string]$catalogProfile.ReleaseVersion
                TemplateVersion = [string]$catalogProfile.TemplateVersion
                Capabilities    = @($catalogProfile.Capabilities)
            })
    }
    return @($profiles | Sort-Object ReleaseVersion)
}

function Get-AlmVersionProfileUpgradeOptions {
    <#
    .SYNOPSIS
        Lists optional upgrade targets for a resolved version profile.
    .DESCRIPTION
        Returns newer supported release profiles in ascending order. An unrecognized ref
        can upgrade to every supported release. A moving branch, the newest release and a
        release newer than this tool have nothing to offer, so the options never include
        a downgrade. A commit is offered only the newest release, because its exact
        version is unknown and an intermediate release could be older than the commit.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all optional upgrade target profiles for a version profile.')]
    param(
        [Parameter(Mandatory)][hashtable]$VersionProfile,
        [Parameter()][AllowEmptyString()][string]$RequiredCapability = ''
    )

    $supportedProfiles = @(Get-AlmSupportedVersionProfiles)
    if (-not [string]::IsNullOrWhiteSpace($RequiredCapability)) {
        $supportedProfiles = @($supportedProfiles | Where-Object { Test-AlmVersionProfileCapability -ProfileId ([string]$_.ProfileId) -Capability $RequiredCapability })
    }
    if ($VersionProfile.Supported -and $VersionProfile.Floating) { return @() }
    $currentVersion = if ($VersionProfile.ContainsKey('ReleaseVersion') -and $VersionProfile.ReleaseVersion) { [version][string]$VersionProfile.ReleaseVersion }
    elseif ($VersionProfile.ContainsKey('Ref')) { ConvertTo-AlmReleaseVersion -Ref ([string]$VersionProfile.Ref) }
    if ($null -eq $currentVersion) { return @($supportedProfiles) }
    $newerProfiles = @($supportedProfiles | Where-Object { $_.ReleaseVersion -gt $currentVersion })
    if ($VersionProfile.ContainsKey('Ref') -and [string]$VersionProfile.Ref -match '^[a-fA-F0-9]{40}$') { return @($newerProfiles | Select-Object -Last 1) }
    return $newerProfiles
}

function Get-AlmSupportedVersionSummary {
    <#
    .SYNOPSIS
        Describes every supported release as a short list of versions and ranges.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return (@(Get-AlmSupportedVersionProfiles | ForEach-Object {
                if ($_.FirstLabel -eq $_.Label) { $_.Label } else { "$($_.FirstLabel) to $($_.Label)" }
            }) -join ', ')
}

function Get-AlmCallerTemplateVersion {
    <#
    .SYNOPSIS
        Reads the shared template version embedded in an application checkout.
    .DESCRIPTION
        Inspects generated GitHub workflows, Azure DevOps pipelines and the GitLab
        pipeline without executing setup code. Returns an empty string when no caller
        version is found.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyString()][string]$RepositoryRoot = ''
    )

    if ([string]::IsNullOrWhiteSpace($RepositoryRoot) -or -not (Test-Path -LiteralPath $RepositoryRoot -PathType Container)) {
        return ''
    }
    $files = @(
        Get-ChildItem -LiteralPath (Join-Path $RepositoryRoot '.github/workflows') -Filter '*.yml' -File -ErrorAction SilentlyContinue
        Get-ChildItem -LiteralPath (Join-Path $RepositoryRoot 'pipelines') -Filter '*.yml' -File -ErrorAction SilentlyContinue
        Get-ChildItem -LiteralPath $RepositoryRoot -Filter '.gitlab-ci.yml' -File -Force -ErrorAction SilentlyContinue
    )
    foreach ($file in $files) {
        $content = Get-Content -LiteralPath $file.FullName -Raw -ErrorAction SilentlyContinue
        $match = [regex]::Match($content, '(?im)(?:shared-template-version|shared_template_version|sharedTemplateVersion)\s*:\s*[''"]?(?<version>\d+)')
        if ($match.Success) { return [string]$match.Groups['version'].Value }
    }
    return ''
}

function Get-AlmVersionProfileFeatureLabel {
    <#
    .SYNOPSIS
        Returns a user-facing label for a compatibility capability.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Capability)

    switch ($Capability) {
        'classic-pages' { return 'Classic Power Pages sites' }
        'sharepoint-pnp' { return 'SharePoint PnP templates' }
        'fabric' { return 'Power BI and Fabric workspaces' }
        'playwright' { return 'Playwright UI tests' }
        'd365-apps' { return 'Dynamics 365 apps' }
        'solution-check' { return 'Solution Checker' }
        'solution-mappings' { return 'plug-ins, Code Apps and web resources' }
        'configuration-data' { return 'configuration data' }
        'infrastructure-modules' { return 'infrastructure modules' }
        'build-tuning' { return 'build and export tuning' }
        'environment-value-sources' { return 'environment value sources' }
        'runtime-dependencies' { return 'runtime dependencies' }
        'assets' { return 'deployment assets' }
        'hooks' { return 'hooks' }
        'runner-configuration' { return 'job runner configuration' }
        'managed-identities' { return 'managed identities' }
        'unmanaged-cleanup' { return 'stale unmanaged component cleanup' }
        'deployment-assurance' { return 'deployment assurance' }
        'workarounds' { return 'build workarounds' }
        'package-deployer' { return 'Package Deployer preview' }
        'gitlab' { return 'GitLab CI' }
        'configuration-warnings' { return 'configuration warning suppressions' }
        'static-analysis' { return 'static analysis checks' }
        'deployment-order' { return 'deployment ordering' }
        'dataverse-requirement' { return 'Dataverse requirement' }
        'environments-identities' { return 'environments and identities' }
        'deployment' { return 'deployment strategy' }
        'solutions' { return 'solutions' }
        default { return $Capability }
    }
}

function Get-AlmVersionProfileUnsupportedFeatures {
    <#
    .SYNOPSIS
        Lists the user-facing features unavailable in a version profile.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all user-facing features unavailable in a version profile.')]
    param([Parameter(Mandatory)][hashtable]$VersionProfile)

    if (-not $VersionProfile.Supported) { return [string[]]@() }
    $features = [System.Collections.Generic.List[string]]::new()
    foreach ($capability in @(
            'd365-apps', 'solution-check', 'solution-mappings', 'configuration-data',
            'infrastructure-modules', 'build-tuning', 'runtime-dependencies',
            'assets', 'hooks', 'sharepoint-pnp', 'fabric', 'playwright', 'classic-pages', 'runner-configuration',
            'managed-identities', 'deployment-assurance', 'workarounds', 'unmanaged-cleanup', 'configuration-warnings', 'static-analysis', 'deployment-order', 'dataverse-requirement', 'package-deployer', 'gitlab'
        )) {
        if (-not (Test-AlmVersionProfileCapability -ProfileId ([string]$VersionProfile.ProfileId) -Capability $capability)) {
            $features.Add((Get-AlmVersionProfileFeatureLabel -Capability $capability))
        }
    }
    return [string[]]@($features.ToArray())
}

function Get-SetupVersionCapabilityGateReason {
    <#
    .SYNOPSIS
        Explains why a setup feature is unavailable for the selected version profile.
    .PARAMETER VersionProfile
        Resolved compatibility profile for the selected ALM4Dataverse version.
    .PARAMETER Capability
        One or more capabilities required by the setup step.
    .PARAMETER FeatureName
        User-facing setup step or feature name.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][hashtable]$VersionProfile,
        [Parameter(Mandatory)][string[]]$Capability,
        [Parameter(Mandatory)][string]$FeatureName
    )

    $supportedProfiles = @(Get-AlmSupportedVersionProfiles)
    $latestLabel = if ($supportedProfiles.Count -gt 0) { [string]$supportedProfiles[-1].Label } else { '' }
    if (-not $VersionProfile.Supported) {
        if (Test-AlmNewerReleaseRef -Ref ([string]$VersionProfile.Ref)) {
            return "'$FeatureName' is unavailable. $(Get-AlmUnsupportedVersionMessage -Ref ([string]$VersionProfile.Ref))"
        }
        return "'$FeatureName' requires a supported ALM4Dataverse version. The configured version '$($VersionProfile.Ref)' is not recognized. Upgrade and pin a supported version before using this step."
    }
    foreach ($requiredCapability in $Capability) {
        if (Test-AlmVersionProfileCapability -ProfileId ([string]$VersionProfile.ProfileId) -Capability $requiredCapability) {
            continue
        }
        $firstSupporting = @($supportedProfiles | Where-Object {
                @($_.Capabilities) -contains $requiredCapability
            } | Select-Object -First 1)
        $availableFrom = if ($firstSupporting.Count -gt 0) { [string]$firstSupporting[0].FirstLabel } else { $latestLabel }
        $featureLabel = Get-AlmVersionProfileFeatureLabel -Capability $requiredCapability
        return "'$FeatureName' needs $featureLabel, which is not supported by ALM4Dataverse $($VersionProfile.Label). Upgrade the ALM4Dataverse version to $availableFrom or later to enable this step."
    }
    return ''
}

function Test-AlmSetupConfigurationValue {
    <#
    .SYNOPSIS
        Reports whether an imported configuration value represents real user configuration.
    .DESCRIPTION
        Empty arrays, empty maps, blank strings and false Booleans are treated as defaults
        or disabled values. Nested values are inspected recursively.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowNull()]$Value)

    if ($null -eq $Value) { return $false }
    if ($Value -is [string]) { return -not [string]::IsNullOrWhiteSpace($Value) }
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($entry in $Value.GetEnumerator()) {
            if (Test-AlmSetupConfigurationValue -Value $entry.Value) { return $true }
        }
        return $false
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        foreach ($item in $Value) {
            if (Test-AlmSetupConfigurationValue -Value $item) { return $true }
        }
        return $false
    }
    return $true
}

function Test-AlmSetupFeatureConfigured {
    <#
    .SYNOPSIS
        Reports whether alm-config.psd1 has non-default configuration for a feature capability.
    .PARAMETER Capability
        Feature capability associated with the setup step.
    .PARAMETER Configuration
        Imported alm-config.psd1 data.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Capability,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration
    )

    if ($null -eq $Configuration) { return $false }
    $testSolutionChecker = {
        param($Settings)
        if ($Settings -isnot [System.Collections.IDictionary]) { return $false }
        foreach ($key in $Settings.Keys) {
            if ([string]$key -ieq 'enabled') {
                if ($Settings[$key] -eq $true) { return $true }
                continue
            }
            if (Test-AlmSetupConfigurationValue -Value $Settings[$key]) { return $true }
        }
        return $false
    }

    switch ($Capability) {
        'd365-apps' {
            return ($Configuration.Contains('d365Apps') -and @($Configuration['d365Apps']).Count -gt 0)
        }
        'classic-pages' {
            return ($Configuration.Contains('classicPowerPagesSites') -and @($Configuration['classicPowerPagesSites']).Count -gt 0)
        }
        'fabric' {
            if ($Configuration.Contains('fabricCliVersion') -and (Test-AlmSetupConfigurationValue -Value $Configuration['fabricCliVersion'])) { return $true }
            if (-not $Configuration.Contains('fabric') -or $Configuration['fabric'] -isnot [System.Collections.IDictionary]) { return $false }
            $fabricConfiguration = $Configuration['fabric']
            if ($fabricConfiguration.Contains('workspaces') -and @($fabricConfiguration['workspaces']).Count -gt 0) { return $true }
            foreach ($key in $fabricConfiguration.Keys) {
                if ([string]$key -in @('workspaces')) { continue }
                if (Test-AlmSetupConfigurationValue -Value $fabricConfiguration[$key]) { return $true }
            }
            return $false
        }
        'sharepoint-pnp' {
            if (-not $Configuration.Contains('sharepointpnp') -or $Configuration['sharepointpnp'] -isnot [System.Collections.IDictionary]) { return $false }
            $pnpConfiguration = $Configuration['sharepointpnp']
            if ($pnpConfiguration.Contains('sets') -and @($pnpConfiguration['sets']).Count -gt 0) { return $true }
            foreach ($key in $pnpConfiguration.Keys) {
                if ([string]$key -in @('siteUrlEnvironmentVariable', 'sets')) { continue }
                if (Test-AlmSetupConfigurationValue -Value $pnpConfiguration[$key]) { return $true }
            }
            return $false
        }
        'runner-configuration' {
            return ($Configuration.Contains('runner') -and $Configuration['runner'] -is [System.Collections.IDictionary] -and $Configuration['runner'].Count -gt 0)
        }
        'environment-value-sources' {
            return ($Configuration.Contains('environmentValueSources') -and $Configuration['environmentValueSources'] -is [System.Collections.IDictionary] -and $Configuration['environmentValueSources'].Count -gt 0)
        }
        'playwright' {
            if (-not $Configuration.Contains('playwright') -or $Configuration['playwright'] -isnot [System.Collections.IDictionary]) { return $false }
            $playwrightConfiguration = $Configuration['playwright']
            if ($playwrightConfiguration.Contains('enabled') -and $playwrightConfiguration['enabled'] -eq $true) { return $true }
            if ($playwrightConfiguration.Contains('accounts') -and @($playwrightConfiguration['accounts']).Count -gt 0) { return $true }
            return $false
        }
        'solution-check' {
            if ($Configuration.Contains('solutionCheck') -and (& $testSolutionChecker $Configuration['solutionCheck'])) { return $true }
            if ($Configuration.Contains('solutions')) {
                foreach ($solution in @($Configuration['solutions'])) {
                    if ($solution -is [System.Collections.IDictionary] -and $solution.Contains('solutionCheck') -and (& $testSolutionChecker $solution['solutionCheck'])) { return $true }
                }
            }
            return $false
        }
        'solution-mappings' {
            if (-not $Configuration.Contains('solutions')) { return $false }
            foreach ($solution in @($Configuration['solutions'])) {
                if ($solution -isnot [System.Collections.IDictionary]) { continue }
                foreach ($key in @('mappings', 'codeApps', 'codeSites')) {
                    if ($solution.Contains($key) -and (Test-AlmSetupConfigurationValue -Value $solution[$key])) { return $true }
                }
            }
            return $false
        }
        'configuration-data' {
            if ($Configuration.Contains('data') -and @($Configuration['data']).Count -gt 0) { return $true }
            if ($Configuration.Contains('dataJobs') -and $Configuration['dataJobs'] -is [System.Collections.IDictionary]) {
                $dataJobs = $Configuration['dataJobs']
                return ($dataJobs.Contains('maxParallel') -and $null -ne $dataJobs['maxParallel'] -and [int]$dataJobs['maxParallel'] -ne 2)
            }
            return $false
        }
        'infrastructure-modules' {
            return ($Configuration.Contains('modules') -and @($Configuration['modules']).Count -gt 0)
        }
        'assets' {
            return ($Configuration.Contains('assets') -and @($Configuration['assets']).Count -gt 0)
        }
        'managed-identities' {
            if (-not $Configuration.Contains('solutions')) { return $false }
            foreach ($solution in @($Configuration['solutions'])) {
                if ($solution -is [System.Collections.IDictionary] -and $solution.Contains('managedIdentities') -and $null -ne $solution['managedIdentities']) {
                    return $true
                }
            }
            return $false
        }
        'unmanaged-cleanup' {
            if (-not $Configuration.Contains('solutions')) { return $false }
            foreach ($solution in @($Configuration['solutions'])) {
                if ($solution -is [System.Collections.IDictionary] -and $solution.Contains('unmanagedCleanup') -and (Test-AlmSetupConfigurationValue -Value $solution['unmanagedCleanup'])) {
                    return $true
                }
            }
            return $false
        }
        'deployment-assurance' {
            if ($Configuration.Contains('deploymentAssurance') -and (Test-AlmSetupConfigurationValue -Value $Configuration['deploymentAssurance'])) { return $true }
            if ($Configuration.Contains('hooks') -and $Configuration['hooks'] -is [System.Collections.IDictionary] -and $Configuration['hooks'].Contains('postDeployVerification') -and (Test-AlmSetupConfigurationValue -Value $Configuration['hooks']['postDeployVerification'])) { return $true }
            return $false
        }
        'workarounds' {
            if (-not $Configuration.Contains('workarounds') -or $Configuration['workarounds'] -isnot [System.Collections.IDictionary]) { return $false }
            $workarounds = $Configuration['workarounds']
            return ($workarounds.Contains('agentFileAttachmentPaths') -and $workarounds['agentFileAttachmentPaths'] -eq $false)
        }
        'package-deployer' {
            return ($Configuration.Contains('usePackageDeployer') -and $Configuration['usePackageDeployer'] -eq $true)
        }
        'gitlab' {
            if ($Configuration.Contains('provider') -and ([string]$Configuration['provider']) -ieq 'GitLab') { return $true }
            foreach ($key in @('GitLabDeploymentPromotionMode', 'GitLabUseProtectedEnvironments')) {
                if ($Configuration.Contains($key) -and (Test-AlmSetupConfigurationValue -Value $Configuration[$key])) { return $true }
            }
            return $false
        }
        'configuration-warnings' {
            return (($Configuration.Contains('warningSuppressions') -and (Test-AlmSetupConfigurationValue -Value $Configuration['warningSuppressions'])) -or
                ($Configuration.Contains('warningErrors') -and (Test-AlmSetupConfigurationValue -Value $Configuration['warningErrors'])))
        }
        'static-analysis' {
            return ($Configuration.Contains('staticAnalysis') -and (Test-AlmSetupConfigurationValue -Value $Configuration['staticAnalysis']))
        }
        'deployment-order' {
            $deploymentOrderOnlyStages = @(
                'preImport', 'preSolutionImport', 'postSolutionImport', 'postImport',
                'postSolutionUpgrade', 'afterUpgrade', 'afterActivation', 'afterPublish',
                'beforeData', 'afterData', 'afterSharePoint'
            )
            if ($Configuration.Contains('hooks') -and $Configuration['hooks'] -is [System.Collections.IDictionary]) {
                foreach ($stage in $Configuration['hooks'].Keys) {
                    $stageValue = $Configuration['hooks'][$stage]
                    if ([string]$stage -in $deploymentOrderOnlyStages -and (Test-AlmSetupConfigurationValue -Value $stageValue)) {
                        return $true
                    }
                    foreach ($entry in @($stageValue)) {
                        if ($entry -is [System.Collections.IDictionary] -and ($entry.Contains('name') -or $entry.Contains('script') -or $entry.Contains('dependsOn'))) {
                            return $true
                        }
                    }
                }
            }
            foreach ($key in @('modules', 'classicPowerPagesSites', 'cmrApps')) {
                if (-not $Configuration.Contains($key) -or $null -eq $Configuration[$key] -or $Configuration[$key] -is [string] -or $Configuration[$key] -is [System.Collections.IDictionary]) { continue }
                foreach ($entry in @($Configuration[$key])) {
                    if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('dependsOn') -and $null -ne $entry['dependsOn']) { return $true }
                }
            }
            if ($Configuration.Contains('data') -and $null -ne $Configuration['data'] -and $Configuration['data'] -isnot [string] -and $Configuration['data'] -isnot [System.Collections.IDictionary]) {
                foreach ($entry in @($Configuration['data'])) {
                    if ($entry -isnot [System.Collections.IDictionary] -or -not $entry.Contains('dependsOn') -or $null -eq $entry['dependsOn']) { continue }
                    $dataDependencies = $entry['dependsOn']
                    if ($dataDependencies -is [string]) { $dataDependencies = @($dataDependencies) }
                    if ($dataDependencies -is [System.Collections.IEnumerable] -and $dataDependencies -isnot [System.Collections.IDictionary]) {
                        foreach ($dependency in @($dataDependencies)) {
                            if ($dependency -is [string] -and $dependency.Contains(':')) { return $true }
                        }
                    }
                }
            }
            if ($Configuration.Contains('sharepointpnp') -and $Configuration['sharepointpnp'] -is [System.Collections.IDictionary] -and
                $Configuration['sharepointpnp'].Contains('sets')) {
                foreach ($entry in @($Configuration['sharepointpnp']['sets'])) {
                    if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('dependsOn') -and $null -ne $entry['dependsOn']) { return $true }
                }
            }
            if ($Configuration.Contains('solutions') -and $Configuration['solutions'] -isnot [System.Collections.IDictionary] -and $Configuration['solutions'] -isnot [string]) {
                foreach ($solution in @($Configuration['solutions'])) {
                    if ($solution -isnot [System.Collections.IDictionary] -or -not $solution.Contains('codeSites')) { continue }
                    $codeSites = $solution['codeSites']
                    if ($codeSites -is [string] -or $codeSites -is [System.Collections.IDictionary]) { continue }
                    foreach ($entry in @($codeSites)) {
                        if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('dependsOn') -and $null -ne $entry['dependsOn']) { return $true }
                    }
                }
            }
            return $false
        }
        'hooks' {
            if (-not $Configuration.Contains('hooks')) { return $false }
            return (Test-AlmSetupConfigurationValue -Value $Configuration['hooks'])
        }
        'runtime-dependencies' {
            foreach ($key in @('scriptDependencies', 'nugetDependencies')) {
                if ($Configuration.Contains($key) -and $Configuration[$key] -is [System.Collections.IDictionary] -and $Configuration[$key].Count -gt 0) { return $true }
            }
            foreach ($key in @('pacCliVersion', 'nodeVersion', 'azureCliVersion', 'bicepCliVersion', 'terraformCliVersion', 'cmrApps', 'cmrCliVersion', 'cmrNodeVersion', 'fabricCliVersion')) {
                if ($Configuration.Contains($key) -and (Test-AlmSetupConfigurationValue -Value $Configuration[$key])) { return $true }
            }
            return $false
        }
        'dataverse-requirement' {
            if ($Configuration.Contains('requiresDataverse') -and $null -ne $Configuration['requiresDataverse'] -and $Configuration['requiresDataverse'] -ne $true) { return $true }
            foreach ($key in @('dataverseDependentModules', 'dataverseDependentPowerShellModules')) {
                if ($Configuration.Contains($key) -and (Test-AlmSetupConfigurationValue -Value $Configuration[$key])) { return $true }
            }
            return $false
        }
        'build-tuning' {
            if ($Configuration.Contains('buildVersion') -and $Configuration['buildVersion'] -is [System.Collections.IDictionary]) {
                $buildVersion = $Configuration['buildVersion']
                if ($buildVersion.Contains('default') -and -not [string]::IsNullOrWhiteSpace([string]$buildVersion['default']) -and [string]$buildVersion['default'] -ne '1.0') { return $true }
                if ($buildVersion.Contains('branches') -and $buildVersion['branches'] -is [System.Collections.IDictionary] -and $buildVersion['branches'].Count -gt 0) { return $true }
            }
            if ($Configuration.Contains('export') -and $Configuration['export'] -is [System.Collections.IDictionary]) {
                $exportSettings = $Configuration['export']
                if ($exportSettings.Contains('parallel') -and $exportSettings['parallel'] -eq $false) { return $true }
                if ($exportSettings.Contains('maxParallel') -and $null -ne $exportSettings['maxParallel'] -and [int]$exportSettings['maxParallel'] -ne 2) { return $true }
                if ($exportSettings.Contains('maxConcurrentOperations') -and $null -ne $exportSettings['maxConcurrentOperations'] -and [int]$exportSettings['maxConcurrentOperations'] -ne 4) { return $true }
            }
            if ($Configuration.Contains('build') -and $Configuration['build'] -is [System.Collections.IDictionary]) {
                $buildSettings = $Configuration['build']
                if ($buildSettings.Contains('parallel') -and $buildSettings['parallel'] -eq $false) { return $true }
                if ($buildSettings.Contains('maxParallel') -and $null -ne $buildSettings['maxParallel'] -and [int]$buildSettings['maxParallel'] -ne 2) { return $true }
                if ($buildSettings.Contains('versionCollisionGuard') -and $buildSettings['versionCollisionGuard'] -eq $false) { return $true }
            }
            if ($Configuration.Contains('importTimeoutSeconds') -and $null -ne $Configuration['importTimeoutSeconds'] -and [int]$Configuration['importTimeoutSeconds'] -ne 10800) { return $true }
            return $false
        }
        default {
            return $false
        }
    }
}

function Get-AlmSetupVersionStepGate {
    <#
    .SYNOPSIS
        Returns the plain reason and configured-data warning for a version-gated setup step.
    .DESCRIPTION
        The reason explains why the step is unavailable. Warning is returned only when
        alm-config.psd1 has non-default configuration for the feature, so an unavailable
        optional step stays neutral text instead of adding a warning everywhere.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][hashtable]$VersionProfile,
        [Parameter(Mandatory)][string[]]$Capability,
        [Parameter(Mandatory)][string]$FeatureName,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration
    )

    $reason = Get-SetupVersionCapabilityGateReason -VersionProfile $VersionProfile -Capability $Capability -FeatureName $FeatureName
    $warning = ''
    if (-not [string]::IsNullOrWhiteSpace($reason)) {
        $configured = $false
        foreach ($capabilityName in $Capability) {
            if (Test-AlmSetupFeatureConfigured -Capability $capabilityName -Configuration $Configuration) {
                $configured = $true
                break
            }
        }
        if ($configured) {
            $warning = "$FeatureName has custom configuration in alm-config.psd1 that is not supported by ALM4Dataverse $($VersionProfile.Label). Upgrade the ALM4Dataverse version or remove that configuration before applying."
        }
    }
    return @{ Reason = $reason; Warning = $warning }
}

function Get-AlmSetupTemplateVersionForRef {
    <#
    .SYNOPSIS
        Returns the template version that identifies the version setup is about to configure.
    .DESCRIPTION
        Existing workflow and pipeline files describe the version in the committed
        configuration. When a different commit was chosen, they say nothing about it, so
        this setup's own template version is used: it's what setup will generate.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyString()][string]$RepositoryRoot = '',
        [Parameter()][AllowEmptyString()][string]$Ref = ''
    )

    if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) { return '' }
    if ($Ref -match '^[a-fA-F0-9]{40}$') {
        $configuration = Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $RepositoryRoot 'alm-config.psd1')
        if ($configuration -and $configuration['ref'] -and [string]$configuration['ref'] -ne $Ref) { return [string](Get-AlmSharedTemplateVersion) }
    }
    return [string](Get-AlmCallerTemplateVersion -RepositoryRoot $RepositoryRoot)
}

function Resolve-AlmSetupVersionState {
    <#
    .SYNOPSIS
        Resolves the configured ALM4Dataverse version into setup state, upgrade options and friendly warnings.
    .DESCRIPTION
        PinOptions include only release profiles the running setup can generate correctly.
        TemplateVersion overrides the running shared template version for tests and
        callers that need to evaluate a different setup release.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter()][AllowEmptyString()][string]$Ref = '',
        [Parameter()][AllowEmptyString()][string]$CallerTemplateVersion = '',
        [Parameter()][AllowEmptyString()][string]$TemplateVersion = '',
        [Parameter()][AllowEmptyString()][string]$RequiredCapability = ''
    )

    $versionProfile = Resolve-AlmVersionProfile -Ref $Ref -CallerTemplateVersion $CallerTemplateVersion -RequiredCapability $RequiredCapability
    $upgradeOptions = @(Get-AlmVersionProfileUpgradeOptions -VersionProfile $versionProfile -RequiredCapability $RequiredCapability)
    $pinOptions = @(Get-AlmSetupCompatiblePinOptions -PinOptions @($versionProfile.PinOptions) -TemplateVersion $TemplateVersion)
    if (-not [string]::IsNullOrWhiteSpace($RequiredCapability)) {
        $pinOptions = @($pinOptions | Where-Object {
                $pinVersion = ConvertTo-AlmReleaseVersion -Ref ([string]$_)
                if ($null -eq $pinVersion) { return $false }
                $pinProfileId = Find-AlmVersionProfileId -Version $pinVersion
                return ($pinProfileId -and (Test-AlmVersionProfileCapability -ProfileId $pinProfileId -Capability $RequiredCapability))
            })
    }
    $warnings = @()
    if ($versionProfile.Supported -and $versionProfile.Floating) {
        $pinTarget = if ($upgradeOptions.Count -gt 0) { [string]$upgradeOptions[-1].Label } elseif ($pinOptions.Count -gt 0) { [string]$pinOptions[0] } else { '' }
        $pinHint = if ($pinTarget) { " Pin to '$pinTarget' to use a fixed version instead." } else { '' }
        $warnings += "The repository follows the moving branch '$Ref'. Future updates to that branch apply automatically; workflows and pipelines that need a newer version will stop with an upgrade instruction.$pinHint"
    }
    elseif ($versionProfile.Supported -and $upgradeOptions.Count -gt 0) {
        $latest = [string]$upgradeOptions[-1].Label
        $warnings += "ALM4Dataverse $($versionProfile.Label) has an optional upgrade to $latest. Steps that need newer features stay unavailable until you upgrade."
    }
    elseif (-not $versionProfile.Supported) {
        $warnings += Get-AlmUnsupportedVersionMessage -Ref $Ref
    }
    $unsupportedFeatures = @(Get-AlmVersionProfileUnsupportedFeatures -VersionProfile $versionProfile)
    return @{
        Ref                = $Ref
        Supported          = [bool]$versionProfile.Supported
        Floating           = [bool]$versionProfile.Floating
        ProfileId          = [string]$versionProfile.ProfileId
        Label              = [string]$versionProfile.Label
        TemplateVersion    = [string]$versionProfile.TemplateVersion
        Capabilities       = @($versionProfile.Capabilities)
        PinOptions         = @($pinOptions)
        UpgradeOptions     = @($upgradeOptions)
        UnsupportedFeatures = @($unsupportedFeatures)
        CallerTemplateVersion = $CallerTemplateVersion
        Warnings           = @($warnings)
    }
}

function Get-AlmSetupVersionSummary {
    <#
    .SYNOPSIS
        Builds the short version summary shown in setup maps and preflight prompts.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][hashtable]$VersionState)

    if (-not $VersionState.Supported) {
        return "ALM4Dataverse '$($VersionState.Ref)' (unsupported version)"
    }
    $mode = if ($VersionState.Floating) { 'moving branch' } else { 'fixed version' }
    $summary = "$($VersionState.Label) ($mode, template version $($VersionState.TemplateVersion))"
    $upgrades = @($VersionState.UpgradeOptions)
    if ($upgrades.Count -gt 0) {
        $latest = [string]$upgrades[-1].Label
        $summary += "; optional upgrade to $latest"
    }
    if (@($VersionState.UnsupportedFeatures).Count -gt 0) {
        $summary += "; unavailable: $(@($VersionState.UnsupportedFeatures) -join ', ')"
    }
    return $summary
}

function ConvertTo-AlmSharedVersionRef {
    <#
    .SYNOPSIS
        Returns the alm-config.psd1 ref for a chosen version on the application's platform.
    .DESCRIPTION
        Azure DevOps treats a bare name as a branch, so a release tag needs its refs/tags/
        prefix there. GitHub resolves a bare tag name, so its value stays unchanged.
        Branches, commits and full refs are returned as they are.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Provider,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Ref
    )

    if ($Provider -eq 'azDO' -and $Ref -notmatch '^refs/' -and $null -ne (ConvertTo-AlmReleaseVersion -Ref $Ref)) { return "refs/tags/$Ref" }
    return $Ref
}

function Get-AlmSetupVersionChoices {
    <#
    .SYNOPSIS
        Lists the keep, pin and upgrade choices relevant to a version state.
    .DESCRIPTION
        Choice objects contain Label, Ref, Action and Highlight. The newest upgrade is
        marked Highlight so setup can show it without forcing it. Upgrade and pin targets
        whose release uses a different shared template version than this setup are omitted,
        because generating them here would produce files their own templates reject. If no
        upgrade matches, all are listed so an unrecognized version still has a way forward.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all keep, pin and upgrade choices for a setup version state.')]
    param(
        [Parameter(Mandatory)][hashtable]$VersionState,
        [Parameter()][AllowEmptyString()][string]$TemplateVersion = ''
    )

    $choices = [System.Collections.Generic.List[object]]::new()
    $upgrades = @($VersionState.UpgradeOptions)
    $compatibleLabels = @(Get-AlmSetupCompatiblePinOptions -PinOptions @($upgrades | ForEach-Object { [string]$_.Label }) -TemplateVersion $TemplateVersion)
    if ($compatibleLabels.Count -gt 0) { $upgrades = @($upgrades | Where-Object { $compatibleLabels -contains [string]$_.Label }) }
    $newestUpgradeLabel = if ($upgrades.Count -gt 0) { [string]$upgrades[-1].Label } else { '' }
    if ($VersionState.Supported -and $VersionState.Floating) {
        $choices.Add([pscustomobject]@{
                Label     = "Keep following branch '$($VersionState.Ref)' (automatic updates)"
                Ref       = [string]$VersionState.Ref
                Action    = 'KeepFloating'
                Highlight = $false
            })
    }
    for ($upgradeIndex = $upgrades.Count - 1; $upgradeIndex -ge 0; $upgradeIndex--) {
        $upgrade = $upgrades[$upgradeIndex]
        $latestNote = if ([string]$upgrade.Label -eq $newestUpgradeLabel) { ' (latest)' } else { '' }
        $choices.Add([pscustomobject]@{
                Label     = "Upgrade and pin to $($upgrade.Label)$latestNote"
                Ref       = [string]$upgrade.Label
                Action    = if ($VersionState.Supported) { 'Upgrade' } else { 'UpgradeRequired' }
                Highlight = [bool]([string]$upgrade.Label -eq $newestUpgradeLabel)
            })
    }
    if ($VersionState.Supported -and $VersionState.Floating) {
        $pinTargets = @()
        if ($newestUpgradeLabel) { $pinTargets += $newestUpgradeLabel }
        foreach ($pinOption in @($VersionState.PinOptions)) {
            if ($pinOption -and $pinTargets -notcontains [string]$pinOption) { $pinTargets += [string]$pinOption }
        }
        $pinTargets = @(Get-AlmSetupCompatiblePinOptions -PinOptions $pinTargets -TemplateVersion $TemplateVersion)
        foreach ($pinTarget in $pinTargets) {
            $choices.Add([pscustomobject]@{
                    Label     = "Pin to $pinTarget (fixed version)"
                    Ref       = $pinTarget
                    Action    = 'Pin'
                    Highlight = $false
                })
        }
    }
    # Setup can't generate files for a fixed version with another template version, so
    # keeping it isn't a choice.
    elseif ($VersionState.Supported -and $upgrades.Count -gt 0 -and -not (Get-AlmSetupTemplateVersionMismatchMessage -VersionState $VersionState -TemplateVersion $TemplateVersion)) {
        $choices.Add([pscustomobject]@{
                Label     = "Keep $($VersionState.Label) (no upgrade)"
                Ref       = [string]$VersionState.Ref
                Action    = 'Keep'
                Highlight = $false
            })
    }
    return @($choices.ToArray())
}

function Invoke-SetupVersionPreflight {
    <#
    .SYNOPSIS
        Offers optional upgrade and pin choices before guided setup configures the repository.
    .DESCRIPTION
        Uses the shared menu so browser and console setup show the same choices. The
        latest upgrade is highlighted but not selected automatically. Older fixed
        versions and moving branches always include a keep choice; an unrecognized
        version requires choosing a supported one. With SkipPrompt or NonInteractive, a
        supported fixed version keeps its current setting and a moving branch or unknown
        version returns unchanged so the caller can report the required choice.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Ref,
        [Parameter()][AllowEmptyString()][string]$CallerTemplateVersion = '',
        [Parameter()][AllowEmptyString()][string]$RequiredCapability = '',
        [Parameter()][switch]$SkipPrompt,
        [Parameter()][switch]$NonInteractive
    )

    $versionState = Resolve-AlmSetupVersionState -Ref $Ref -CallerTemplateVersion $CallerTemplateVersion -RequiredCapability $RequiredCapability
    $resolved = @{
        Ref                    = $Ref
        Changed                = $false
        Action                 = 'Keep'
        VersionState           = $versionState
        CallerTemplateVersion  = $CallerTemplateVersion
    }
    if ($SkipPrompt -or $NonInteractive) {
        return $resolved
    }
    if ([string]::IsNullOrWhiteSpace($Ref)) {
        # A repository without an existing configuration has no configured version yet.
        # Use the default shared branch so setup can continue to shared repository
        # selection instead of asking the user to upgrade an empty value.
        $unconfiguredState = Resolve-AlmSetupVersionState -Ref 'main' -CallerTemplateVersion $CallerTemplateVersion -RequiredCapability $RequiredCapability
        $unconfiguredState.Warnings = @()
        return @{
            Ref                   = 'main'
            Changed               = $true
            Action                = 'Keep'
            VersionState          = $unconfiguredState
            CallerTemplateVersion = $CallerTemplateVersion
        }
    }
    if (Test-AlmNewerReleaseRef -Ref $Ref) { throw (Get-AlmUnsupportedVersionMessage -Ref $Ref) }
    $choices = @(Get-AlmSetupVersionChoices -VersionState $versionState)
    if ($choices.Count -le 1 -and $choices.Count -gt 0 -and $choices[0].Action -eq 'Keep') {
        return $resolved
    }
    if ($choices.Count -eq 0) {
        return $resolved
    }

    $choiceLabels = @($choices | ForEach-Object { [string]$_.Label })
    $itemStyles = @{}
    foreach ($choice in $choices) {
        if ($choice.Highlight) { $itemStyles[[string]$choice.Label] = 'yellow' }
    }
    $guidanceLines = @()
    if ($versionState.Supported) {
        $guidanceLines += "This repository uses ALM4Dataverse $($versionState.Label) (template version $($versionState.TemplateVersion))."
    }
    else {
        $guidanceLines += "The configured ALM4Dataverse version '$Ref' is not supported."
    }
    $guidanceLines += @($versionState.Warnings)
    if (@($versionState.UnsupportedFeatures).Count -gt 0) {
        $guidanceLines += "Unavailable at $($versionState.Label): $(@($versionState.UnsupportedFeatures) -join ', ')."
    }
    if ($versionState.Supported -and -not $versionState.Floating -and @($versionState.UpgradeOptions).Count -gt 0) {
        $guidanceLines += if (@($choices | Where-Object { $_.Action -eq 'Keep' }).Count -gt 0) {
            'Keep the current version or choose an optional upgrade. Upgrading pins the selected version and regenerates workflows and pipelines when setup applies.'
        }
        else {
            'This setup cannot generate files for the current version. Choose an upgrade, which pins the selected version and regenerates workflows and pipelines when setup applies.'
        }
    }
    elseif ($versionState.Supported -and $versionState.Floating) {
        if (@($versionState.PinOptions).Count -gt 0) {
            $guidanceLines += 'Keep following the branch for automatic updates, or pin a fixed version for this repository.'
        }
        else {
            $guidanceLines += 'This setup cannot generate a fixed release with the same shared template version. Keep following the branch, or run setup from the release you want to pin.'
        }
    }
    else {
        $guidanceLines += 'Choose a supported version to upgrade and pin before continuing setup.'
    }

    $selection = Select-FromMenu `
        -Title 'Choose the ALM4Dataverse version for this repository' `
        -Items $choiceLabels `
        -ItemStyles $itemStyles `
        -PromptGuidanceLines $guidanceLines `
        -PromptGuidanceDocRelativePath 'docs/usage/updating.md#update-an-application' `
        -PromptGuidanceRef $Ref
    if ($null -eq $selection) {
        throw 'Setup cancelled before choosing the ALM4Dataverse version.'
    }
    $selectedChoice = $choices[[int]$selection]
    $resolved.Action = [string]$selectedChoice.Action
    if ($resolved.Action -in @('Upgrade', 'UpgradeRequired', 'Pin')) {
        $resolved.Ref = [string]$selectedChoice.Ref
        $resolved.Changed = $resolved.Ref -cne $Ref
        $resolved.VersionState = Resolve-AlmSetupVersionState -Ref $resolved.Ref -CallerTemplateVersion $CallerTemplateVersion -RequiredCapability $RequiredCapability
    }
    return $resolved
}

function Test-SetupVersionCapabilitySupported {
    <#
    .SYNOPSIS
        Reports whether the active setup compatibility profile supports a capability.
    .DESCRIPTION
        Setup stores the active profile in $script:SetupVersionProfile while guided setup
        runs. Outside setup, the current profile is assumed so standalone helpers keep
        their full feature set.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Capability)

    $activeProfile = Get-Variable -Name 'SetupVersionProfile' -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $activeProfile -or $null -eq $activeProfile.Value) {
        $activeProfile = Resolve-AlmVersionProfile -Ref 'main'
        $profileId = [string]$activeProfile.ProfileId
    }
    else {
        $profileId = [string]$activeProfile.Value.ProfileId
    }
    return (Test-AlmVersionProfileCapability -ProfileId $profileId -Capability $Capability)
}

function Get-AlmUnsupportedConfigKey {
    <#
    .SYNOPSIS
        Lists configured keys that the selected version profile does not support.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][hashtable]$VersionProfile
    )
    if ($null -eq $Config -or -not $VersionProfile.Supported) { return @() }
    $unsupported = @()
    $providerIsGitLab = $Config.Contains('provider') -and ([string]$Config['provider']) -ieq 'GitLab'
    foreach ($key in @($Config.Keys)) {
        $capability = Get-AlmConfigKeyCapability -Key ([string]$key)
        if ($capability -eq 'gitlab' -and -not $providerIsGitLab) { continue }
        if (-not (Test-AlmVersionProfileCapability -ProfileId ([string]$VersionProfile.ProfileId) -Capability $capability)) {
            $unsupported += [pscustomobject]@{ Key = [string]$key; Capability = $capability; Profile = [string]$VersionProfile.ProfileId }
        }
    }
    if (-not (Test-AlmVersionProfileCapability -ProfileId ([string]$VersionProfile.ProfileId) -Capability 'gitlab') -and $providerIsGitLab) {
        $unsupported += [pscustomobject]@{ Key = 'provider'; Capability = 'gitlab'; Profile = [string]$VersionProfile.ProfileId }
    }
    $managedIdentitiesCapability = Get-AlmConfigKeyCapability -Key 'solutions.managedIdentities'
    if (-not (Test-AlmVersionProfileCapability -ProfileId ([string]$VersionProfile.ProfileId) -Capability $managedIdentitiesCapability) -and
        (Test-AlmSetupFeatureConfigured -Capability $managedIdentitiesCapability -Configuration $Config)) {
        $unsupported += [pscustomobject]@{ Key = 'solutions.managedIdentities'; Capability = $managedIdentitiesCapability; Profile = [string]$VersionProfile.ProfileId }
    }
    $unmanagedCleanupCapability = Get-AlmConfigKeyCapability -Key 'solutions.unmanagedCleanup'
    if (-not (Test-AlmVersionProfileCapability -ProfileId ([string]$VersionProfile.ProfileId) -Capability $unmanagedCleanupCapability) -and
        (Test-AlmSetupFeatureConfigured -Capability $unmanagedCleanupCapability -Configuration $Config)) {
        $unsupported += [pscustomobject]@{ Key = 'solutions.unmanagedCleanup'; Capability = $unmanagedCleanupCapability; Profile = [string]$VersionProfile.ProfileId }
    }
    $deploymentAssuranceCapability = Get-AlmConfigKeyCapability -Key 'deploymentAssurance'
    if (-not (Test-AlmVersionProfileCapability -ProfileId ([string]$VersionProfile.ProfileId) -Capability $deploymentAssuranceCapability) -and
        $Config.Contains('hooks') -and $Config['hooks'] -is [System.Collections.IDictionary] -and
        $Config['hooks'].Contains('postDeployVerification') -and
        (Test-AlmSetupConfigurationValue -Value $Config['hooks']['postDeployVerification'])) {
        $unsupported += [pscustomobject]@{ Key = 'hooks.postDeployVerification'; Capability = $deploymentAssuranceCapability; Profile = [string]$VersionProfile.ProfileId }
    }
    if (-not (Test-AlmVersionProfileCapability -ProfileId ([string]$VersionProfile.ProfileId) -Capability 'deployment-order') -and
        (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration $Config)) {
        $unsupported += [pscustomobject]@{ Key = 'deploymentOrder'; Capability = 'deployment-order'; Profile = [string]$VersionProfile.ProfileId }
    }
    return @($unsupported)
}
