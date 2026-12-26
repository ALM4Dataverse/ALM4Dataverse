#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Interactively configures ALM4Dataverse GitHub Actions repositories and identities.
.DESCRIPTION
    Normal setup requires Git and access to manage the selected GitHub repositories,
    Entra app registrations and Dataverse users/roles. ApplyConfig skips Azure sign-in
    but still requires Git and GitHub repository access. Downloads missing setup
    dependencies and a Windows GitHub CLI when necessary. Prompts for authentication,
    shared workflow source, branch/environment mappings, validation and publication
    plans.
    Can create repositories, apps, secrets, federated trusts and administrator users,
    then commit/push workflow changes directly or through pull requests.
    ApplyConfig reads the selected existing repository's committed alm-config.psd1,
    reviews generated changes and publishes them without Azure sign-in, editing settings
    or provisioning GitHub environments, secrets or other provider resources.
    Individual helpers support ShouldProcess, but the full wizard is not a dry run
    and changes across services are not rolled back together.
    Interactive setup opens the guided wizard in a local browser window unless
    NoBrowser is specified. Console forces the console menu, and environments that
    cannot show the browser page fall back to it automatically. Azure Cloud Shell
    keeps the wizard and prints the port to expose with the Cloud Shell Web preview
    menu; development containers forward the setup port and print the address to open.
.PARAMETER TenantId
    Azure tenant identifier for provider setup. Ignored when ApplyConfig is specified.
.PARAMETER UseDeviceAuthentication
    Selects device-code sign-in instead of opening a separate sign-in browser when
    setup needs an interactive sign-in. By default, setup uses browser sign-in when
    available and device code on hosts without a usable browser.
.PARAMETER ALM4DataverseRef
    Upstream template ref. Releases inject a default; repository development resolves
    the current branch/commit after Git is available, with stable as a fallback.
.PARAMETER Console
    Forces the console menu instead of the browser setup, for example when the browser
    page cannot be reached or the terminal is preferred.
.PARAMETER NoBrowser
    Starts browser setup without launching a browser, for example when controlling the
    local setup page through automation.
.PARAMETER Port
    Optional fixed loopback port for the browser setup. Zero chooses an available port.
    Use a fixed port when a launcher or firewall needs a predictable address.
.PARAMETER Web
    Deprecated. Setup opens the browser setup by default, so this switch changes
    nothing; use Console to force the console menu.
.PARAMETER ApplyConfig
    Read the committed alm-config.psd1 from an existing repository, review the generated
    changes and publish them without Azure sign-in or running the configuration editors.
.PARAMETER PreviewOnly
    With ApplyConfig, display the generated change summary and select individual file
    diffs to view without publishing. Selected diffs are written without paging.
    Supplying RepositoryFullName makes the run unattended (used by the APPLY-CONFIG
    caller's preview option).
.PARAMETER ConfiguredSharedRepository
    Used by the application launcher with RepositoryFullName and ALM4DataverseRef.
    Keeps the shared source fixed during guided setup and checks it against committed configuration.
.PARAMETER TargetRef
    Used by the alm4d CLI with ConfiguredSharedRepository when an upgrade or pin was requested.
    Guided setup starts from the committed version and writes this one with the regenerated files at Apply.
.PARAMETER SharedRepository
    Optional owner/repository in owner/name format to preselect as the shared workflow source in guided setup.
.PARAMETER SharedRepositoryRef
    Optional branch, tag or commit to preselect for SharedRepository.
.PARAMETER UpstreamRepository
    Optional GitHub upstream repository (owner/repository or github.com URL) for
    SharedRepositoryOnly or CreateSharedRepositoryOnly. Skips the upstream prompt and
    lists its releases for the version choice. Private upstreams use a GitHub login or
    prompt for a read token.
.PARAMETER UpstreamRef
    Optional branch, tag or commit to use as the upstream target for
    SharedRepositoryOnly or CreateSharedRepositoryOnly instead of selecting a release.
.PARAMETER SharedRepositoryOnly
    Runs guided setup to assess and update one existing shared repository copy without
    an application repository. Cannot be combined with CreateSharedRepositoryOnly,
    apply or commit modes, launcher operations, dashboard, NewRepository or an
    application repository target.
.PARAMETER CreateSharedRepositoryOnly
    Runs guided setup to create and seed one shared repository copy without an
    application repository. Cannot be combined with SharedRepositoryOnly, apply or
    commit modes, launcher operations, dashboard, NewRepository or an application
    repository target.
.PARAMETER RepositoryFullName
    GitHub owner/name of an existing application repository. Supplying it without an
    apply/commit mode targets that repository in guided setup and clones it into a
    temporary working tree; no caller checkout is required. Unattended ApplyConfig
    runs also use it.
.PARAMETER NewRepository
    Skips the new/existing repository choice for a launcher-selected new target while
    retaining the prompts for the new repository's destination details.
.PARAMETER LauncherMode
    Full runs the normal setup wizard. SignIn starts the browser host, signs in to
    GitHub only, writes LauncherResultPath and exits. ListRepositories reports cached
    sign-in state and accessible repositories without prompting or starting a wizard.
    CheckPrerequisites reports Git and GitHub CLI availability without starting setup
    or installing either prerequisite.
.PARAMETER LauncherResultPath
    Required with launcher-only operations. Receives the operation result JSON; the file
    is separate from the browser setup handshake.
.PARAMETER SwitchAccount
    Offer existing GitHub CLI accounts before adding or selecting another account.
.PARAMETER Dashboard
    PREVIEW: Authenticate, select an existing repository, and show its project dashboard.
    The dashboard can also be opened from the setup menu.
.PARAMETER DashboardDemo
    PREVIEW: Show a disconnected dashboard example with realistic main, develop and hotfix
    branch state. No provider authentication or repository access is used.
.PARAMETER AllowRemoteConnections
    Direct remote HTTP browser access is disabled because it exposes the setup token
    without encryption. Use Azure Cloud Shell Web preview or VS Code port forwarding.
.PARAMETER RemoteAddress
    Retained for compatibility; direct remote browser access is disabled.
.EXAMPLE
    .\setup-github.ps1 -TenantId 'contoso.onmicrosoft.com' -ALM4DataverseRef 'stable'
    Starts interactive setup using the specified tenant and template ref.
.EXAMPLE
    .\setup-github.ps1 -ApplyConfig
    Applies the selected existing repository's committed alm-config.psd1 to its workflows.
.EXAMPLE
    .\setup-github.ps1 -ApplyConfig -PreviewOnly
    Previews the changes produced by the selected existing repository's committed alm-config.psd1.
.NOTES
    Development loads helper fragments from setup/. Release preparation embeds those
    fragments so the downloaded installer can run without a repository checkout.
#>
[CmdletBinding()]
param(
    [Parameter()]
    [string]$TenantId,

    [Parameter()]
    [switch]$UseDeviceAuthentication,

    [Parameter()]
    [string]$ALM4DataverseRef,

    [Parameter()]
    [switch]$ApplyConfig,

    [Parameter()]
    [switch]$SharedRepositoryOnly,

    [Parameter()]
    [switch]$CreateSharedRepositoryOnly,

    [Parameter()]
    [switch]$Console,

    [Parameter()]
    [switch]$NoBrowser,

    [Parameter()]
    [ValidateRange(0, 65535)]
    [int]$Port = 0,

    [Parameter()]
    [switch]$Web,

    [Parameter()]
    [switch]$PreviewOnly,

    [Parameter()]
    [switch]$Dashboard,

    [Parameter()]
    [switch]$DashboardDemo,

    [Parameter()]
    [switch]$AllowRemoteConnections,

    [Parameter()]
    [string]$RemoteAddress,

    [Parameter()]
    [switch]$Commit,

    [Parameter()]
    [string]$RepositoryFullName,

    [Parameter()]
    [switch]$NewRepository,

    [Parameter()]
    [string]$ConfiguredSharedRepository,

    [Parameter()]
    [string]$TargetRef,

    [Parameter()]
    [string]$SharedRepository,

    [Parameter()]
    [string]$SharedRepositoryRef,

    [Parameter()]
    [string]$UpstreamRepository,

    [Parameter()]
    [string]$UpstreamRef,

    [Parameter()]
    [ValidateSet('Full', 'SignIn', 'ListRepositories', 'CheckPrerequisites')]
    [string]$LauncherMode = 'Full',

    [Parameter()]
    [string]$LauncherResultPath,

    [Parameter()]
    [switch]$SwitchAccount
)

$script:SetupUseDeviceAuthentication = [bool]$UseDeviceAuthentication
$useConfiguredSource = -not [string]::IsNullOrWhiteSpace($ConfiguredSharedRepository)
$usePreferredSharedSource = -not [string]::IsNullOrWhiteSpace($SharedRepository)
if (($PSBoundParameters.ContainsKey('SharedRepository') -and $null -ne $SharedRepository) -or $usePreferredSharedSource) {
    if ($SharedRepository -notmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$') {
        throw 'SharedRepository must be a GitHub owner/repository name in owner/name format.'
    }
}
if ($useConfiguredSource -and (-not $RepositoryFullName -or -not $ALM4DataverseRef -or $Commit)) {
    throw 'ConfiguredSharedRepository requires RepositoryFullName and ALM4DataverseRef and cannot be used with Commit.'
}
if (-not [string]::IsNullOrWhiteSpace($TargetRef) -and (-not $useConfiguredSource -or $ApplyConfig)) {
    throw 'TargetRef requires ConfiguredSharedRepository and cannot be used with ApplyConfig.'
}
if ($usePreferredSharedSource -and $useConfiguredSource) {
    throw 'SharedRepository cannot be combined with ConfiguredSharedRepository.'
}
if ($usePreferredSharedSource -and ($ApplyConfig -or $Commit)) {
    throw 'SharedRepository cannot be combined with ApplyConfig or Commit.'
}
if (-not $usePreferredSharedSource -and -not [string]::IsNullOrWhiteSpace($SharedRepositoryRef)) {
    throw 'SharedRepositoryRef requires SharedRepository.'
}
if ($usePreferredSharedSource -and -not [string]::IsNullOrWhiteSpace($SharedRepositoryRef) -and (
    $SharedRepositoryRef.Length -gt 200 -or
    $SharedRepositoryRef -notmatch '^[A-Za-z0-9][A-Za-z0-9._/+-]*$' -or
    $SharedRepositoryRef.Contains('..') -or
    $SharedRepositoryRef.Contains('@{') -or
    $SharedRepositoryRef.EndsWith('/') -or
    $SharedRepositoryRef.EndsWith('.')
)) {
    throw 'SharedRepositoryRef must be a valid branch, tag or commit.'
}
$hasUpstreamSelection = -not [string]::IsNullOrWhiteSpace($UpstreamRepository) -or -not [string]::IsNullOrWhiteSpace($UpstreamRef)
if ($hasUpstreamSelection -and -not ($SharedRepositoryOnly -or $CreateSharedRepositoryOnly)) {
    throw 'UpstreamRepository and UpstreamRef require SharedRepositoryOnly or CreateSharedRepositoryOnly.'
}
if (-not [string]::IsNullOrWhiteSpace($UpstreamRepository) -and (
        $UpstreamRepository.Length -gt 300 -or
        ($UpstreamRepository -notmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$' -and
            $UpstreamRepository -notmatch 'github\.com[:/]+[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}(?:\.git)?/?$')
    )) {
    throw 'UpstreamRepository must be a GitHub owner/repository name or github.com URL.'
}
if (-not [string]::IsNullOrWhiteSpace($UpstreamRef) -and (
        $UpstreamRef.Length -gt 200 -or
        $UpstreamRef -notmatch '^[A-Za-z0-9][A-Za-z0-9._/+-]*$' -or
        $UpstreamRef.Contains('..') -or
        $UpstreamRef.Contains('@{') -or
        $UpstreamRef.EndsWith('/') -or
        $UpstreamRef.EndsWith('.')
    )) {
    throw 'UpstreamRef must be a valid branch, tag or commit.'
}

$resolveDevRefAfterGitIsAvailable = $false

# Release builds supply a pinned ref; development defers branch/commit discovery
# until Git has been checked, retaining stable as the fallback.
if (-not $ALM4DataverseRef) {
    $injectedRef = '__ALM4DATAVERSE_REF__'
    if ($injectedRef -like '__*') {
        # Placeholders not replaced - development mode.
        # We resolve this after Git is available to support local branch/commit selection.
        $resolveDevRefAfterGitIsAvailable = $true
        Write-Host "Development mode: Will resolve ALM4DataverseRef from current branch/commit after Git is available (fallback: 'stable')." -ForegroundColor Yellow
        $ALM4DataverseRef = 'stable'
    } else {
        $ALM4DataverseRef = $injectedRef
    }
}

$script:SetupDefaultHelpDocRelativePath = 'docs/setup/automated-setup.md'

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # Suppress progress bars

if ($PreviewOnly -and -not $ApplyConfig) {
    throw 'PreviewOnly requires ApplyConfig.'
}

if ($Commit -and -not $ApplyConfig) {
    throw 'Commit requires ApplyConfig.'
}

if ($Commit -and $PreviewOnly) {
    throw 'Commit cannot be combined with PreviewOnly.'
}

if ($Web -and ($Commit -or $PreviewOnly)) {
    throw 'Web requires interactive setup and cannot be combined with Commit or PreviewOnly.'
}

if ($Console -and $Web) {
    throw 'Console cannot be combined with the deprecated Web switch.'
}

if ($Commit -and [string]::IsNullOrWhiteSpace($RepositoryFullName)) {
    throw 'Commit requires RepositoryFullName so the repository can be resolved without prompts.'
}

$launcherOperation = $LauncherMode -ne 'Full'
if ($launcherOperation -and [string]::IsNullOrWhiteSpace($LauncherResultPath)) {
    throw 'Launcher operations require LauncherResultPath.'
}
if ($launcherOperation -and ($ApplyConfig -or $Commit -or $PreviewOnly -or $useConfiguredSource -or $usePreferredSharedSource)) {
    throw 'Launcher operations cannot be combined with ApplyConfig, Commit, PreviewOnly, ConfiguredSharedRepository or SharedRepository.'
}

# A repository supplied without an apply/commit mode targets that existing repository
# in guided setup. It still clones into a temporary working tree; no local checkout is
# required from the caller.
$guidedExistingRepository = (
    -not [string]::IsNullOrWhiteSpace($RepositoryFullName) -and
    -not $ApplyConfig -and
    -not $Commit -and
    -not $PreviewOnly -and
    -not $useConfiguredSource
)
if ($NewRepository -and (
        $launcherOperation -or $ApplyConfig -or $Commit -or $PreviewOnly -or
        $Dashboard -or $DashboardDemo -or $useConfiguredSource -or $guidedExistingRepository
    )) {
    throw 'NewRepository can only be used for full guided setup without an existing repository target.'
}
if ($guidedExistingRepository -and $RepositoryFullName -notmatch '^[^/\s]+/[^/\s]+$') {
    throw 'RepositoryFullName must use owner/repository format.'
}
if ($SharedRepositoryOnly -and (
        $CreateSharedRepositoryOnly -or $launcherOperation -or $ApplyConfig -or $Commit -or $PreviewOnly -or
        $Dashboard -or $DashboardDemo -or $NewRepository -or $useConfiguredSource -or
        $guidedExistingRepository
    )) {
    throw 'SharedRepositoryOnly cannot be combined with CreateSharedRepositoryOnly, ApplyConfig, Commit, PreviewOnly, Dashboard, NewRepository, ConfiguredSharedRepository or an application repository target.'
}
if ($CreateSharedRepositoryOnly -and (
        $SharedRepositoryOnly -or $launcherOperation -or $ApplyConfig -or $Commit -or $PreviewOnly -or
        $Dashboard -or $DashboardDemo -or $NewRepository -or $useConfiguredSource -or
        $guidedExistingRepository
    )) {
    throw 'CreateSharedRepositoryOnly cannot be combined with SharedRepositoryOnly, ApplyConfig, Commit, PreviewOnly, Dashboard, NewRepository, ConfiguredSharedRepository or an application repository target.'
}

# A supplied repository name makes ApplyConfig run unattended for Commit and
# PreviewOnly (the apply-config caller uses this); without it, setup stays interactive.
$headlessMode = ($Commit -or $PreviewOnly) -and $ApplyConfig -and -not [string]::IsNullOrWhiteSpace($RepositoryFullName)

# Dot-sourced helper fragments share this script's state; release preparation embeds
# the same source so the published installer remains a single file.
$script:SetupRepositoryRoot = if ($PSScriptRoot) { $PSScriptRoot } else { $null }
$setupCommonPath = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot 'setup/setup-common.ps1' } else { $null }
if ($setupCommonPath -and (Test-Path -LiteralPath $setupCommonPath)) {
    . $setupCommonPath
}
else {
    __SETUP_COMMON_LIB__
}

if ($LauncherMode -eq 'CheckPrerequisites') {
    $result = Get-SetupLauncherPrerequisite -Provider github
    Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
    return
}

$interfaceSelection = Resolve-SetupInterfaceMode -Console:$Console -Web:$Web -Unattended:$headlessMode
$webMode = $interfaceSelection.Mode -eq 'Web'
if ($LauncherMode -eq 'ListRepositories') {
    # Repository listing is a headless request. It must not leave a wizard host alive.
    $webMode = $false
}
if ($Web) {
    Write-Host 'The -Web switch is deprecated. Setup opens the browser by default; use -Console to force the console menu.' -ForegroundColor Yellow
}
if (-not $webMode -and -not [string]::IsNullOrWhiteSpace($interfaceSelection.Reason)) {
    Write-Host $interfaceSelection.Reason -ForegroundColor Yellow
}

if ($webMode) {
    try {
        Initialize-SetupWebHost `
            -Provider 'GitHub' `
            -ProductVersion 'Development' `
            -Title 'GitHub Actions setup' `
            -Reference $ALM4DataverseRef `
            -DefaultHelpDocRelativePath $script:SetupDefaultHelpDocRelativePath `
            -NoBrowser:$NoBrowser `
            -Port $Port `
            -BrowserAccess $interfaceSelection.BrowserAccess `
            -AllowRemoteConnections:$AllowRemoteConnections `
            -RemoteAddress $RemoteAddress | Out-Null
    }
    catch {
        # Setup must not lose the run because the browser page cannot start; the
        # console menus cover the same steps.
        $webMode = $false
        Write-Warning "The browser setup could not start: $($_.Exception.Message) Continuing in the console; use -Console to choose it deliberately."
        Close-SetupWebHost
    }
}

if ($DashboardDemo) {
    try {
        $demoRefresh = { Get-SetupDashboardDemoSnapshot }
        if ($webMode) {
            Invoke-SetupDashboardWeb -Refresh $demoRefresh -Title 'PREVIEW: Demo Contoso-ALM dashboard'
        }
        else {
            Invoke-SetupDashboardConsole -Refresh $demoRefresh -Title 'PREVIEW: Demo Contoso-ALM dashboard'
        }
    }
    finally {
        Close-SetupWebHost
    }
    return
}

try {
#region Initialization

Write-Section `
    -Message "Initialising setup"

$TempModuleRoot = Join-Path ([System.IO.Path]::GetTempPath()) "ALM4Dataverse\Modules"
New-DirectoryIfMissing -Path $TempModuleRoot

$delim = Get-ModulePathDelimiter
if (-not ($env:PSModulePath -split [Regex]::Escape($delim) | Where-Object { $_ -eq $TempModuleRoot })) {
    $env:PSModulePath = "$TempModuleRoot$delim$env:PSModulePath"
}

Write-Host "Using temp module root: $TempModuleRoot"

# The product version is distinct from the upstream template ref.
$script:ALM4DataverseVersion = '__ALM4DATAVERSE_VERSION__'
if ($script:ALM4DataverseVersion -like '__*') {
    $script:ALM4DataverseVersion = if ($useConfiguredSource) { 'Configured source' } else { 'Development' }
}

if ($webMode) {
    Publish-SetupWebIdentity -ProductVersion $script:ALM4DataverseVersion -Reference $ALM4DataverseRef
}

# Version numbers are injected during release process
# For development/testing, fall back to reading from config file if placeholders are present
$rnwoodDataverseVersion = '__RNWOOD_DATAVERSE_VERSION__'
if ($rnwoodDataverseVersion -like '__*') {
    # Placeholders not replaced - must be running from repository for development
    $configPath = Join-Path $PSScriptRoot 'alm-config-defaults.psd1'
    if (Test-Path $configPath) {
        Write-Host "Development mode: Reading version from $configPath" -ForegroundColor Yellow
        $config = Import-PowerShellDataFile -Path $configPath
        $rnwoodDataverseVersion = $config.scriptDependencies.'Rnwood.Dataverse.Data.PowerShell'
    } else {
        throw "This script appears to be running in development mode but alm-config-defaults.psd1 was not found at $configPath. Download setup-github.ps1 from a reviewed release at https://github.com/ALM4Dataverse/ALM4Dataverse/releases"
    }
}

# Upstream repository URL is injected during release process
# For development/testing, use local workspace path or fallback to GitHub
$upstreamRepo = '__UPSTREAM_REPO__'
if ($upstreamRepo -like '__*') {
    # Placeholders not replaced - must be running from repository for development
    if ($PSScriptRoot) {
        Write-Host "Development mode: Using local workspace path as upstream repo" -ForegroundColor Yellow
        $upstreamRepo = $PSScriptRoot
    } else {
        Write-Host "Development mode: Using default GitHub URL as upstream repo" -ForegroundColor Yellow
        $upstreamRepo = 'https://github.com/ALM4Dataverse/ALM4Dataverse.git'
    }
}

$requiredModules = @{
    'Rnwood.Dataverse.Data.PowerShell' = $rnwoodDataverseVersion
}

# Resolve exact dependency versions before import; do not silently use a newer
# module already installed in the session's search path.
foreach ($modName in $requiredModules.Keys) {
    $version = $requiredModules[$modName]
    if (-not (Get-ModuleAvailableExact -Name $modName -RequiredVersion $version)) {
        Save-ModuleExact -Name $modName -RequiredVersion $version -Destination $TempModuleRoot
    }
}

foreach ($modName in $requiredModules.Keys) {
    $version = $requiredModules[$modName]
    Import-RequiredModuleVersion -Name $modName -RequiredVersion $version -Destination $TempModuleRoot
}

$setupGitHubBootstrapPath = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot 'setup/setup-github-bootstrap.ps1' } else { $null }
if ($setupGitHubBootstrapPath -and (Test-Path -LiteralPath $setupGitHubBootstrapPath)) {
    . $setupGitHubBootstrapPath
}
else {
    __SETUP_GITHUB_BOOTSTRAP_LIB__
}

# Resolve GitHub CLI from PATH, or download a temporary copy on Windows when it is
# not installed.
$ghCmd = Get-Command gh -ErrorAction SilentlyContinue
if (-not $ghCmd) {
    $ghBinDir = Install-PortableGitHubCli -Destination $TempModuleRoot
    if (-not ($env:PATH -split [Regex]::Escape($delim) | Where-Object { $_ -eq $ghBinDir })) {
        $env:PATH = "$ghBinDir$delim$env:PATH"
    }
    $ghCmd = Get-Command gh -ErrorAction SilentlyContinue
}
if (-not $ghCmd) {
    throw "GitHub CLI is still not available in PATH."
}

# Verify Git is available
$gitCmd = Get-Command git -ErrorAction SilentlyContinue
if (-not $gitCmd) {
    Write-Host ""
    Write-Host "Git is required but was not found." -ForegroundColor Red
    Write-Host "Please install it from https://git-scm.com/ and re-run this script." -ForegroundColor Red
    Write-Host ""
    throw "Git not found."
}

Write-Host "GitHub CLI: $($ghCmd.Source)"
Write-Host "Git: $($gitCmd.Source)"

# Setup must never block on a credential prompt. The cloned repositories use the
# authenticated GitHub CLI helper; make a missing login fail with a clear error
# instead of falling into a terminal or desktop credential prompt.
$env:GIT_TERMINAL_PROMPT = '0'
$env:GCM_INTERACTIVE = 'never'

if ($resolveDevRefAfterGitIsAvailable -and $LauncherMode -eq 'Full') {
    $ALM4DataverseRef = Resolve-DevelopmentDefaultAlm4DataverseRef -PrimaryRepositoryPath $upstreamRepo -FallbackRef $ALM4DataverseRef
    Write-Host "Development mode: Resolved ALM4DataverseRef to '$ALM4DataverseRef'" -ForegroundColor Yellow
}

if ($webMode) {
    Publish-SetupWebIdentity -Reference $ALM4DataverseRef
}

#region GitHub CLI Operations

$setupGitHubSourcePath = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot "setup/setup-github.ps1" } else { $null }
if ($setupGitHubSourcePath -and (Test-Path -LiteralPath $setupGitHubSourcePath -PathType Leaf)) {
    . $setupGitHubSourcePath
}
else {
    __SETUP_GITHUB_LIB__
}

$upstreamWorkflowRepoFullName = Resolve-GitHubRepoFullNameFromSource -Source $upstreamRepo -Fallback 'ALM4Dataverse/ALM4Dataverse'
$upstreamGitSource = Resolve-UpstreamGitRemoteSource -ConfiguredSource $upstreamRepo -GitHubFullName $upstreamWorkflowRepoFullName
Set-Alm4DataverseDocumentationSource -Repository $upstreamWorkflowRepoFullName -Ref $ALM4DataverseRef
if ($webMode) {
    Publish-SetupWebIdentity -ProductVersion $script:ALM4DataverseVersion -Reference $ALM4DataverseRef -Repository $upstreamWorkflowRepoFullName
}































































#endregion

#region Entra ID Operations









#endregion

#region Dataverse Operations



















#endregion

#region Repository Setup









































#endregion

# ---------------------------------------------------------------------
#  MAIN SETUP FLOW
# ---------------------------------------------------------------------





if ($LauncherMode -eq 'ListRepositories') {
    try {
        $result = Get-GitHubLauncherRepositories
    }
    catch {
        $result = New-SetupLauncherOperationResult `
            -Operation ListRepositories `
            -Provider github `
            -SignedIn:$false `
            -ErrorMessage $_.Exception.Message
    }
    Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
    return
}

if ($LauncherMode -eq 'SignIn') {
    $result = $null
    try {
        Write-Section -Message 'Sign in to GitHub'
        $account = Connect-GitHubLauncherAccount -SwitchAccount:$SwitchAccount
        $result = New-SetupLauncherOperationResult -Operation SignIn -Provider github -SignedIn:$true -Account $account
        Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
        Register-SetupLauncherTerminalState -Finished -Result ([ordered]@{
                repositoryUrl = $null
                provider      = 'github'
                applied       = $false
                summary       = "Signed in to GitHub as $account."
            })
    }
    catch {
        $message = $_.Exception.Message
        $result = New-SetupLauncherOperationResult -Operation SignIn -Provider github -SignedIn:$false -ErrorMessage $message
        Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
        Register-SetupLauncherTerminalState -ErrorMessage $message
        if ($webMode) {
            Show-SetupWebFailure -Title 'GitHub sign-in failed' -ErrorRecord $_
        }
    }
    finally {
        if ($webMode) {
            Close-SetupWebHost
        }
    }
    return
}

if ($SharedRepositoryOnly) {
    $script:sharedRepositoryOnlyMode = $true
    $script:createSharedRepositoryOnlyMode = $false
    $script:existingSetupMode = $false
}
elseif ($CreateSharedRepositoryOnly) {
    $script:sharedRepositoryOnlyMode = $false
    $script:createSharedRepositoryOnlyMode = $true
    $script:existingSetupMode = $false
}
elseif ($NewRepository) {
    $script:existingSetupMode = $false
    $script:sharedRepositoryOnlyMode = $false
    $script:createSharedRepositoryOnlyMode = $false
}
elseif ($guidedExistingRepository) {
    $script:existingSetupMode = $true
    $script:sharedRepositoryOnlyMode = $false
    $script:createSharedRepositoryOnlyMode = $false
}
elseif ($ApplyConfig -or $useConfiguredSource -or $Dashboard) {
    $script:existingSetupMode = $true
    $script:sharedRepositoryOnlyMode = $false
    $script:createSharedRepositoryOnlyMode = $false
}
else {
    $setupModeChoice = Select-FromMenu `
        -Title 'New or existing repository' `
        -ShowProductBrand `
        -Items @('Set up a new application repository', 'Configure an existing repository', 'Create a shared repository only', 'Update a shared repository only') `
        -PromptGuidanceLines @(
            'Choose whether this run should create a new application repository, configure one that already exists, create a shared repository copy, or only assess and update an existing shared repository copy without an application repository.'
        ) `
        -PromptGuidanceDocRelativePath 'docs/getting-started/prepare.md' `
        -PromptGuidanceRef $ALM4DataverseRef
    if ($null -eq $setupModeChoice) {
        return
    }
    $script:existingSetupMode = $setupModeChoice -eq 1
    $script:createSharedRepositoryOnlyMode = $setupModeChoice -eq 2
    $script:sharedRepositoryOnlyMode = $setupModeChoice -eq 3
}

if ($script:createSharedRepositoryOnlyMode) {
    $null = Invoke-GitHubSharedRepositoryCreateOnlySetup `
        -UpstreamFullName $upstreamWorkflowRepoFullName `
        -UpstreamGitSource $upstreamGitSource `
        -Reference $ALM4DataverseRef `
        -DefaultOwner 'ALM4Dataverse' `
        -PreferredRepositoryFullName $SharedRepository `
        -PreferredUpstreamRepository $UpstreamRepository `
        -PreferredUpstreamRef $UpstreamRef `
        -TenantId $TenantId `
        -WebMode:$webMode
    return
}

if ($script:sharedRepositoryOnlyMode) {
    $null = Invoke-GitHubSharedRepositoryOnlySetup `
        -UpstreamFullName $upstreamWorkflowRepoFullName `
        -UpstreamGitSource $upstreamGitSource `
        -Reference $ALM4DataverseRef `
        -DefaultOwner 'ALM4Dataverse' `
        -PreferredRepositoryFullName $SharedRepository `
        -PreferredReference $SharedRepositoryRef `
        -PreferredUpstreamRepository $UpstreamRepository `
        -PreferredUpstreamRef $UpstreamRef `
        -TenantId $TenantId `
        -WebMode:$webMode
    return
}

$authenticationStepName = if ($ApplyConfig) { 'Authenticate with GitHub' } else { 'Authenticate with GitHub and Azure' }
$startupSteps = @(
    [pscustomobject]@{
        Name = $authenticationStepName
        HelpDocRelativePath = 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories'
        LockAfterCompletion = $true
        Action = {
            $script:githubAuthentication = Initialize-GitHubSetupAuthentication -TenantId $TenantId -ApplyConfig:$ApplyConfig
            $script:TenantId = $script:githubAuthentication.TenantId
        }
    }
    [pscustomobject]@{
        Name = 'Select and inspect application repository'
        HelpDocRelativePath = 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories'
        LockAfterCompletion = $true
        Action = {
            $script:githubRepositoryContext = Initialize-GitHubApplicationRepositoryContext `
                -TenantId $script:TenantId `
                -ApplyConfig:$ApplyConfig `
                -ExistingSetupMode:$script:existingSetupMode `
                -NewSetupMode:(-not $script:existingSetupMode) `
                -RepoFullName $(if ($useConfiguredSource -or $guidedExistingRepository) { $RepositoryFullName }) `
                -Dashboard:$Dashboard
        }
    }
)

try {
    if ($headlessMode) {
        $script:githubAuthentication = Initialize-GitHubSetupAuthentication -TenantId $TenantId -ApplyConfig:$ApplyConfig -Headless
        $script:TenantId = $script:githubAuthentication.TenantId
        $script:githubRepositoryContext = Initialize-GitHubApplicationRepositoryContext -TenantId $script:TenantId -ApplyConfig:$ApplyConfig -RepoFullName $RepositoryFullName
    }
    else {
        Invoke-SetupWizard `
            -Title 'GitHub setup prerequisites' `
            -Steps $startupSteps `
            -HelpDocRelativePath 'docs/getting-started/prepare.md' `
            -HelpRef $ALM4DataverseRef | Out-Null
    }
}
catch {
    if ($_.Exception.Message -eq 'Setup cancelled before changes were applied.' -or (Test-IsSetupWizardBackException -Exception $_.Exception)) {
        Write-Host 'GitHub setup cancelled before branch configuration.' -ForegroundColor Yellow
        if ($webMode) {
            Show-SetupWebStopScreen -Title 'GitHub setup cancelled' -Message 'Setup stopped before branch configuration. No changes were applied.'
        }
        return
    }
    if ($webMode) {
        Show-SetupWebFailure -Title 'GitHub setup failed' -ErrorRecord $_
        Close-SetupWebHost
        return
    }
    throw
}

$initialSetupSteps = @()

$TenantId = $script:githubAuthentication.TenantId
$repoOwner = $script:githubRepositoryContext.RepoOwner
$repoName = $script:githubRepositoryContext.RepoName
$repoFullName = $script:githubRepositoryContext.RepoFullName

if ($webMode -and -not [string]::IsNullOrWhiteSpace([string]$repoFullName)) {
    Publish-SetupWebRepository -Name $repoFullName -Url "https://github.com/$repoFullName"
}
$repoIdentity = $script:githubRepositoryContext.RepoIdentity
$repoOwnerId = $script:githubRepositoryContext.RepoOwnerId
$repoId = $script:githubRepositoryContext.RepoId
$useImmutableWifSubject = $script:githubRepositoryContext.UseImmutableWifSubject
$defaultBranch = $script:githubRepositoryContext.DefaultBranch
$cloneRoot = $script:githubRepositoryContext.CloneRoot
$existingSetupState = $script:githubRepositoryContext.ExistingSetupState
$isNewRepository = [bool]$script:githubRepositoryContext.IsNewRepository

$dashboardRefresh = {
    $warningConfigurationHandler = Get-Variable -Name 'SetupDashboardGetWarningConfiguration' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    $dashboardConfig = if ($null -ne $warningConfigurationHandler) {
        & $warningConfigurationHandler
    }
    else {
        Get-AlmConfigForSetup -ConfigPath (Join-Path $cloneRoot 'alm-config.psd1')
    }
    Get-GitHubDashboardSnapshot -Repository $repoFullName -DefaultBranch $defaultBranch -Configuration $dashboardConfig -RepositoryRoot $cloneRoot
}
$dashboardAction = {
    param($action)
    $operation = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'operation')
    if ($operation -in @('export', 'import')) {
        $actionParameter = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'parameter')
        Invoke-GitHubDashboardAction `
            -Repository $repoFullName `
            -Branch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'branch')) `
            -Operation $operation `
            -ExportCommitMessage $(if ($operation -eq 'export') { $actionParameter } else { $null }) `
            -SelectedCommit $(if ($operation -eq 'import') { $actionParameter } else { $null })
    }
    elseif ($operation -eq 'deploy') {
        Invoke-GitHubDashboardAction `
            -Repository $repoFullName `
            -Branch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'branch')) `
            -Environment ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'environment')) `
            -Build ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'parameter')) `
            -Ref $defaultBranch `
            -Operation deploy
    }
    elseif ($operation -eq 'compare') {
        Invoke-GitHubDashboardAction `
            -Repository $repoFullName `
            -Branch ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'branch')) `
            -Environment ([string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'environment')) `
            -Ref $defaultBranch `
            -Operation compare
    }
    elseif ($operation -eq 'settings') {
        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'branch')
        $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'environment')
        $target = if ([string]::IsNullOrWhiteSpace($environmentName)) {
            [pscustomobject]@{ Kind = 'Branch'; BranchName = $branchName }
        }
        elseif ([bool](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'isDevelopment')) {
            [pscustomobject]@{ Kind = 'DevEnvironment'; BranchName = $branchName; EnvironmentName = $environmentName }
        }
        else {
            [pscustomobject]@{ Kind = 'DeploymentEnvironment'; BranchName = $branchName; EnvironmentName = $environmentName }
        }
        $settingsHandler = Get-Variable -Name 'SetupDashboardOpenSettings' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if ($null -eq $settingsHandler) {
            throw 'Branch and environment settings are available from guided setup. Open the dashboard from the setup menu to edit them.'
        }
        & $settingsHandler $target
    }
    elseif ($operation -eq 'warnings') {
        $warningsHandler = Get-Variable -Name 'SetupDashboardOpenWarnings' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if ($null -eq $warningsHandler) {
            throw 'Configuration warnings and errors are available from guided setup. Open the dashboard from the setup menu to review them.'
        }
        & $warningsHandler
    }
    elseif ($operation -eq 'approve') {
        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'branch')
        $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'environment')
        $requestedRunId = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'runId')
        $requestedEnvironmentId = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'environmentId')
        if ([string]::IsNullOrWhiteSpace($requestedRunId) -or [string]::IsNullOrWhiteSpace($requestedEnvironmentId)) {
            throw "The selected GitHub approval for '$branchName/$environmentName' did not include its run and environment IDs. Refresh the dashboard and try again."
        }
        $snapshot = & $dashboardRefresh
        $environment = @($snapshot.Branches | Where-Object Name -eq $branchName | ForEach-Object Environments | Where-Object Name -eq $environmentName) | Select-Object -First 1
        $pendingDeployments = @(Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'PendingDeployments')
        $pendingDeployments = @($pendingDeployments | Where-Object {
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'RunId') -eq $requestedRunId -and
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'EnvironmentId') -eq $requestedEnvironmentId
            })
        if ($pendingDeployments.Count -ne 1) {
            throw "Could not uniquely identify the pending GitHub deployment for '$branchName/$environmentName'. Refresh the dashboard and try again."
        }
        Invoke-GitHubDashboardAction `
            -Repository $repoFullName `
            -Branch $branchName `
            -Operation approve `
            -RunId ([string](Get-OptionalObjectPropertyValue -InputObject $pendingDeployments[0] -PropertyName 'RunId')) `
            -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $pendingDeployments[0] -PropertyName 'EnvironmentId'))
    }
    else {
        throw "GitHub dashboard operation '$operation' is not supported."
    }
}
if ($Dashboard) {
    try {
        if ($webMode) {
            Invoke-SetupDashboardWeb -Refresh $dashboardRefresh -Title "PREVIEW: GitHub $repoFullName" -ActionHandler $dashboardAction
        }
        else {
            Invoke-SetupDashboardConsole -Refresh $dashboardRefresh -Title "PREVIEW: GitHub $repoFullName" -ActionHandler $dashboardAction
        }
    }
    finally {
        if ($cloneRoot -and (Test-Path -LiteralPath $cloneRoot)) {
            try { Remove-Item -LiteralPath $cloneRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the repository clone; continuing cleanup.' }
        }
        if ($webMode) {
            Close-SetupWebHost
        }
    }
    return
}
$initialSetupSteps += [pscustomobject]@{
    Name = 'PREVIEW: Show project dashboard'
    IsOptional = $true
    IsLocked = $isNewRepository
    WebMenuAction = $true
    WebMenuActionDisabledReason = 'The project dashboard is available only for existing repositories.'
    Summary = { 'PREVIEW feature: view branch, environment and deployment status' }
    Action = {
        if ($webMode) {
            Invoke-SetupDashboardWeb -Refresh $dashboardRefresh -Title "PREVIEW: GitHub $repoFullName" -ActionHandler $dashboardAction
        }
        else {
            Invoke-SetupDashboardConsole -Refresh $dashboardRefresh -Title "PREVIEW: GitHub $repoFullName" -ActionHandler $dashboardAction
        }
    }
}

$existingConfiguration = Get-OptionalObjectPropertyValue -InputObject $existingSetupState -PropertyName 'ExistingConfiguration'
if ($useConfiguredSource) {
    Assert-AlmConfiguredSetupSource -Configuration $existingConfiguration -Provider GitHub -Repository $ConfiguredSharedRepository -Reference $ALM4DataverseRef
}
if ($ApplyConfig) {
    [void](Assert-AlmSetupConfigurationForApply -Configuration $existingConfiguration -Provider GitHub)
    Show-SetupConfigurationOwnershipForPath -ConfigPath (Join-Path $cloneRoot 'alm-config.psd1') -Heading 'Configuration ownership'
}
else {
    $initialSetupSteps += [pscustomobject]@{
        Name = 'Select cloud'
        Help = Get-SetupStepHelpText -Name 'Select cloud'
        HelpDocRelativePath = 'docs/setup/platform-limitations.md#cloud-selection'
        Summary = { Get-SetupCloudConfigurationSummary -Cloud (Get-SetupCloudConfiguration) }
        Action = {
            $null = Invoke-SetupCloudConfigurationEditor `
                -CurrentCloud (Get-SetupCloudConfiguration) `
                -HelpDocRelativePath 'docs/setup/platform-limitations.md#cloud-selection' `
                -HelpRef $ALM4DataverseRef
        }
        IsComplete = $true
    }
}

# ---------------------------------------------------------------------
Write-Section `
    -Message "Preparing Shared Workflow Repository Selection"

Write-Host "Upstream workflow source: $upstreamWorkflowRepoFullName" -ForegroundColor DarkGray
Write-Host "Using ALM4Dataverse ref: $ALM4DataverseRef" -ForegroundColor DarkGray


$existingDevEnvironment = $existingSetupState.DevEnvironment
$existingDevEnvironmentUrl = $null

if ($existingDevEnvironment) {
    foreach ($urlPropertyName in @('Url', 'EnvironmentUrl', 'DataverseUrl', 'WebApplicationUrl')) {
        if ($existingDevEnvironment.PSObject.Properties.Name -contains $urlPropertyName) {
            $candidateUrl = ConvertTo-NormalizedEnvironmentUrl -Url $existingDevEnvironment.$urlPropertyName
            if (-not [string]::IsNullOrWhiteSpace($candidateUrl)) {
                $existingDevEnvironmentUrl = $candidateUrl
                break
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($existingDevEnvironmentUrl) -and $existingDevEnvironment.PSObject.Properties.Name -contains 'Endpoints' -and $existingDevEnvironment.Endpoints) {
        if ($existingDevEnvironment.Endpoints.ContainsKey('WebApplication')) {
            $existingDevEnvironmentUrl = ConvertTo-NormalizedEnvironmentUrl -Url $existingDevEnvironment.Endpoints['WebApplication']
        }
    }

}

if ($existingSetupState.SharedWorkflowRepository) {
    Write-Host "Existing shared workflow repository detected: $($existingSetupState.SharedWorkflowRepository)" -ForegroundColor DarkGray
}
if ($existingSetupState.SharedWorkflowReference) {
    Write-Host "Existing shared workflow ref detected: $($existingSetupState.SharedWorkflowReference)" -ForegroundColor DarkGray
}

# ---------------------------------------------------------------------
Write-Section -Message $(if ($ApplyConfig) { 'Reading shared workflow source from alm-config.psd1' } else { 'Selecting Shared Workflow Repository' })

$sharedWorkflowRepositoryValidationError = ''
$sharedWorkflowRepositoryNewlyCreated = $false
if ($ApplyConfig -or $useConfiguredSource) {
    $sharedWorkflowRepository = [string]$existingConfiguration.repository
    $sharedWorkflowReference = [string]$existingConfiguration.ref
}
elseif ($usePreferredSharedSource) {
    $repositoryValidationState = Get-GitHubSharedWorkflowRepositoryValidationState `
        -Repository $SharedRepository `
        -Reference $SharedRepositoryRef `
        -UpstreamFullName $upstreamWorkflowRepoFullName `
        -DefaultOwner $repoOwner `
        -UpstreamGitSource $upstreamGitSource `
        -ALM4DataverseRef $ALM4DataverseRef
    $sharedWorkflowRepository = [string]$repositoryValidationState.Repository
    $sharedWorkflowReference = [string]$repositoryValidationState.Reference
    $sharedWorkflowRepositoryValidationError = [string]$repositoryValidationState.ValidationError
    if (-not [string]::IsNullOrWhiteSpace($sharedWorkflowRepositoryValidationError)) {
        Write-Warning "$sharedWorkflowRepositoryValidationError Select the shared workflow repository menu step to choose an accessible repository."
    }
}
elseif ($existingSetupMode) {
    $repositoryValidationState = Get-GitHubSharedWorkflowRepositoryValidationState `
        -Repository ([string]$existingSetupState.SharedWorkflowRepository) `
        -Reference ([string]$existingSetupState.SharedWorkflowReference) `
        -UpstreamFullName $upstreamWorkflowRepoFullName `
        -DefaultOwner $repoOwner `
        -UpstreamGitSource $upstreamGitSource `
        -ALM4DataverseRef $ALM4DataverseRef
    $sharedWorkflowRepository = [string]$repositoryValidationState.Repository
    $sharedWorkflowReference = [string]$repositoryValidationState.Reference
    $sharedWorkflowRepositoryValidationError = [string]$repositoryValidationState.ValidationError
    if (-not [string]::IsNullOrWhiteSpace($sharedWorkflowRepositoryValidationError)) {
        Write-Warning "$sharedWorkflowRepositoryValidationError Select the shared workflow repository menu step to choose an accessible repository."
    }
}
else {
    $preferredSharedWorkflowRepository = [string]$existingSetupState.SharedWorkflowRepository
    if ([string]::IsNullOrWhiteSpace($preferredSharedWorkflowRepository)) {
        $sharedWorkflowRepo = Invoke-WithErrorHandling `
            -OperationName 'Selecting shared workflow repository' `
            -StatusMessage 'Selecting a shared workflow repository...' `
            -ScriptBlock {
                Initialize-GitHubSharedWorkflowFork `
                    -UpstreamFullName $upstreamWorkflowRepoFullName `
                    -DefaultOwner $repoOwner `
                    -UpstreamGitSource $upstreamGitSource `
                    -Reference $ALM4DataverseRef `
                    -SelectOnly
            }
    }
    else {
        try {
            $sharedWorkflowRepo = Invoke-WithErrorHandling `
                -OperationName "Accessing configured shared workflow repository '$preferredSharedWorkflowRepository'" `
                -StatusMessage "Accessing configured shared workflow repository '$preferredSharedWorkflowRepository'..." `
                -ScriptBlock {
                    Initialize-GitHubSharedWorkflowFork `
                        -UpstreamFullName $upstreamWorkflowRepoFullName `
                        -DefaultOwner $repoOwner `
                        -UpstreamGitSource $upstreamGitSource `
                        -Reference $ALM4DataverseRef `
                        -PreferredRepositoryFullName $preferredSharedWorkflowRepository `
                        -SelectOnly `
                        -UsePreferredRepository
                }
        }
        catch {
            if (Test-IsUserInterruptException -Exception $_.Exception) {
                throw
            }
            Write-Warning "Could not access configured shared workflow repository '$preferredSharedWorkflowRepository': $($_.Exception.Message) Select an accessible repository instead."
            $sharedWorkflowRepo = Invoke-WithErrorHandling `
                -OperationName 'Selecting a replacement shared workflow repository' `
                -StatusMessage 'Select an accessible shared workflow repository...' `
                -ScriptBlock {
                    Initialize-GitHubSharedWorkflowFork `
                        -UpstreamFullName $upstreamWorkflowRepoFullName `
                        -DefaultOwner $repoOwner `
                        -UpstreamGitSource $upstreamGitSource `
                        -Reference $ALM4DataverseRef `
                        -PreferredRepositoryFullName $preferredSharedWorkflowRepository `
                        -SelectOnly
                }
        }
    }

    $sharedWorkflowRepository = $sharedWorkflowRepo.nameWithOwner
    $sharedWorkflowReference = if ($sharedWorkflowRepository -ieq $upstreamWorkflowRepoFullName) {
        $ALM4DataverseRef
    }
    elseif (
        $sharedWorkflowRepository -ieq [string]$existingSetupState.SharedWorkflowRepository
    ) {
        [string]$existingSetupState.SharedWorkflowReference
    }
    else {
        $null
    }
    if ([string]::IsNullOrWhiteSpace($sharedWorkflowReference)) {
        $sharedWorkflowDefaultBranch = [string](Get-OptionalObjectPropertyValue `
                -InputObject (Get-OptionalObjectPropertyValue -InputObject $sharedWorkflowRepo -PropertyName 'defaultBranchRef') `
                -PropertyName 'name')
        $sharedWorkflowReference = Get-GitHubSharedWorkflowRepositoryReference `
            -Repository $sharedWorkflowRepository `
            -UpstreamRepository $upstreamWorkflowRepoFullName `
            -DefaultBranch $sharedWorkflowDefaultBranch `
            -UpstreamReference $ALM4DataverseRef
    }
    $sharedWorkflowRepositoryNewlyCreated = [bool](Get-OptionalObjectPropertyValue `
            -InputObject $sharedWorkflowRepo `
            -PropertyName 'NewlyCreated')
}

Write-Host "Shared workflow repository: $sharedWorkflowRepository" -ForegroundColor Green
Write-Host "Shared workflow reference: $sharedWorkflowReference" -ForegroundColor Green

$setupCallerTemplateVersionForRef = if ($cloneRoot) { Get-AlmCallerTemplateVersion -RepositoryRoot $cloneRoot } else { '' }
if (-not $ApplyConfig -and -not $useConfiguredSource -and -not $Dashboard) {
    $versionPreflight = Invoke-SetupVersionPreflight `
        -Ref $sharedWorkflowReference `
        -CallerTemplateVersion $setupCallerTemplateVersionForRef `
        -NonInteractive:([bool]$headlessMode)
    if (-not $versionPreflight.VersionState.Supported -and $versionPreflight.Action -eq 'Keep') {
        throw (Get-AlmUnsupportedVersionMessage -Ref $sharedWorkflowReference)
    }
    if ($versionPreflight.Changed) {
        $sharedWorkflowReference = $versionPreflight.Ref
        $ALM4DataverseRef = $versionPreflight.Ref
        Write-Host "Selected shared workflow reference: $sharedWorkflowReference (compatibility profile $($versionPreflight.VersionState.Label))" -ForegroundColor Green
    }
    $script:setupVersionState = $versionPreflight.VersionState
}
else {
    if (-not [string]::IsNullOrWhiteSpace($TargetRef)) {
        $sharedWorkflowReference = $TargetRef
        $ALM4DataverseRef = $TargetRef
        Write-Host "Selected shared workflow reference: $sharedWorkflowReference" -ForegroundColor Green
    }
    $setupCallerTemplateVersionForRef = Get-AlmSetupTemplateVersionForRef -RepositoryRoot $cloneRoot -Ref $sharedWorkflowReference
    $script:setupVersionState = Resolve-AlmSetupVersionState -Ref $sharedWorkflowReference -CallerTemplateVersion $setupCallerTemplateVersionForRef
    if (-not [string]::IsNullOrWhiteSpace($TargetRef) -and $TargetRef -match '^[a-fA-F0-9]{40}$') {
        $script:setupVersionState.Warnings = @($script:setupVersionState.Warnings) + "Setup can't check the template version of commit '$TargetRef'. Files are generated with template version $(Get-AlmSharedTemplateVersion), so use setup from the same commit or release."
    }
}

# Guided setup writes generated workflow files that embed this tool's shared template
# version. A pinned release that uses a different template version would reject those
# files on their first run, so stop before generation instead of writing broken callers.
if (-not $ApplyConfig -and -not $Dashboard) {
    $templateVersionMismatch = Get-AlmSetupTemplateVersionMismatchMessage -VersionState $script:setupVersionState
    if ($templateVersionMismatch) {
        throw $templateVersionMismatch
    }
}

$sharedDocumentationReference = if (-not [string]::IsNullOrWhiteSpace($sharedWorkflowReference)) { $sharedWorkflowReference } else { $ALM4DataverseRef }
if (-not [string]::IsNullOrWhiteSpace($sharedWorkflowRepository)) {
    Set-Alm4DataverseDocumentationSource -Repository $sharedWorkflowRepository -Ref $sharedDocumentationReference
}
else {
    Set-Alm4DataverseDocumentationSource -Ref $sharedDocumentationReference
}
if ($webMode) {
    Publish-SetupWebIdentity -Reference $sharedDocumentationReference -Repository $sharedWorkflowRepository
}

$script:sharedWorkflowRepositoryState = [ordered]@{
    Repository                      = $sharedWorkflowRepository
    Reference                       = $sharedWorkflowReference
    IsUpstreamRepository            = ($sharedWorkflowRepository -ieq $upstreamWorkflowRepoFullName)
    ValidationError                 = $sharedWorkflowRepositoryValidationError
    NewlyCreated                    = $sharedWorkflowRepositoryNewlyCreated
    UpdateKind                      = 'Unknown'
    PendingUpdate                   = $false
    UpdateStatus                    = ''
    UpdateStrategy                  = ''
    DefaultBranch                   = ''
    CreateBackupBeforeUpdate        = $false
    BackupChoiceConfirmed           = $false
    CanFastForward                  = $false
    IsAhead                         = $false
    MatchesCanonicalUpstreamDefault = $false
    Changed                         = $false
}

# The comparison runs automatically on entry for existing repositories and after the
# shared repository changes. Selecting the strategy step refreshes it again.
$refreshSharedWorkflowRepositoryUpdateState = {
    if (
        $ApplyConfig -or $useConfiguredSource -or
        [string]::IsNullOrWhiteSpace([string]$script:sharedWorkflowRepositoryState.Repository) -or
        -not [string]::IsNullOrWhiteSpace([string]$script:sharedWorkflowRepositoryState.ValidationError)
    ) {
        return
    }

    if ([bool]$script:sharedWorkflowRepositoryState.NewlyCreated) {
        [void](Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryState `
            -UpstreamFullName $upstreamWorkflowRepoFullName `
            -DefaultOwner $repoOwner `
            -UpstreamGitSource $upstreamGitSource `
            -Reference $ALM4DataverseRef `
            -AccessPolicyCheckOnly)
        $script:sharedWorkflowRepositoryState.UpdateKind = 'UpToDate'
        $script:sharedWorkflowRepositoryState.PendingUpdate = $false
        $script:sharedWorkflowRepositoryState.UpdateStatus = "Created and aligned to '$ALM4DataverseRef'."
        $script:sharedWorkflowRepositoryState.UpdateStrategy = 'None'
        return
    }

    [void](Update-GitHubSharedWorkflowRepositoryState `
        -RepositoryState $script:sharedWorkflowRepositoryState `
        -UpstreamFullName $upstreamWorkflowRepoFullName `
        -DefaultOwner $repoOwner `
        -UpstreamGitSource $upstreamGitSource `
        -Reference $ALM4DataverseRef `
        -CheckOnly `
        -ContinueOnCheckError)
}
& $refreshSharedWorkflowRepositoryUpdateState
$initialSetupSteps += [pscustomobject]@{
    Name = 'Select shared workflow repository'
    HelpDocRelativePath = 'docs/usage/shared-repository.md#shared-repository-locations'
    Summary = {
        if ([string]::IsNullOrWhiteSpace([string]$script:sharedWorkflowRepositoryState.ValidationError)) {
            "$($script:sharedWorkflowRepositoryState.Repository) ($($script:sharedWorkflowRepositoryState.Reference))"
        }
        else {
            "Unavailable: $($script:sharedWorkflowRepositoryState.ValidationError)"
        }
    }
    Warning = {
        if ($script:setupVersionState) {
            @($script:setupVersionState.Warnings | ForEach-Object { "Version: $_" })
        }
    }
    Action = {
        [void](Select-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryState `
            -UpstreamFullName $upstreamWorkflowRepoFullName `
            -DefaultOwner $repoOwner `
            -UpstreamGitSource $upstreamGitSource `
            -Reference $ALM4DataverseRef)
        $selectedRepository = [string]$script:sharedWorkflowRepositoryState.Repository
        $selectedReference = [string]$script:sharedWorkflowRepositoryState.Reference
        $script:sharedWorkflowRepository = $selectedRepository
        $script:sharedWorkflowReference = $selectedReference
        if (-not [string]::IsNullOrWhiteSpace($selectedRepository)) {
            $selectedDocumentationReference = if (-not [string]::IsNullOrWhiteSpace($selectedReference)) { $selectedReference } else { $ALM4DataverseRef }
            Set-Alm4DataverseDocumentationSource -Repository $selectedRepository -Ref $selectedDocumentationReference
            if ($webMode) {
                Publish-SetupWebIdentity -Reference $selectedDocumentationReference -Repository $selectedRepository
            }
        }
        & $refreshSharedWorkflowRepositoryUpdateState
    }
    IsComplete = [string]::IsNullOrWhiteSpace([string]$script:sharedWorkflowRepositoryState.ValidationError)
    IsLocked = [bool]($ApplyConfig -or $useConfiguredSource)
}
$initialSetupSteps += [pscustomobject]@{
    Name = 'Define shared repository update strategy'
    HelpDocRelativePath = 'docs/usage/shared-repository.md#choose-an-update-strategy'
    Summary = {
        if ($ApplyConfig) {
            'Skipped by -ApplyConfig'
        }
        elseif ($useConfiguredSource) {
            'Using the configured ALM4Dataverse version; no shared repository update.'
        }
        else {
            Get-GitHubSharedWorkflowRepositoryUpdateSummary `
                -RepositoryState $script:sharedWorkflowRepositoryState `
                -Reference $ALM4DataverseRef
        }
    }
    Action = {
        # Preview and Apply use the local template copy, so the repository is compared
        # here and reconciled by PreApplyAction only after the user applies. Clear any
        # earlier plan first so Back or Escape cannot leave an unconfirmed strategy.
        $script:sharedWorkflowRepositoryState.UpdateStrategy = ''
        $script:sharedWorkflowRepositoryState.CreateBackupBeforeUpdate = $false
        $script:sharedWorkflowRepositoryState.BackupChoiceConfirmed = $false
        & $refreshSharedWorkflowRepositoryUpdateState
        $updateKind = [string]$script:sharedWorkflowRepositoryState.UpdateKind
        if ($updateKind -eq 'Error') {
            Write-Host $script:sharedWorkflowRepositoryState.UpdateStatus -ForegroundColor Red
            Request-SetupWizardBack
        }

        if ($updateKind -eq 'Seed') {
            $script:sharedWorkflowRepositoryState.UpdateStrategy = 'Seed'
            Write-Host "The empty shared workflow repository will be seeded from '$ALM4DataverseRef' when you apply changes." -ForegroundColor Yellow
            return
        }

        if (-not [bool]$script:sharedWorkflowRepositoryState.PendingUpdate) {
            $script:sharedWorkflowRepositoryState.UpdateStrategy = 'None'
            Write-Host "Shared workflow repository: $($script:sharedWorkflowRepositoryState.UpdateStatus)" -ForegroundColor Green
            return
        }

        $selectedRepository = [string]$script:sharedWorkflowRepositoryState.Repository
        if ([bool]$script:sharedWorkflowRepositoryState.NewlyCreated) {
            $script:sharedWorkflowRepositoryState.UpdateStrategy = if ($updateKind -eq 'Align') { 'Reset' } else { 'FastForward' }
            $script:sharedWorkflowRepositoryState.CreateBackupBeforeUpdate = $false
            Write-Host "New shared workflow repository: $(Get-GitHubSharedWorkflowRepositoryUpdateSummary -RepositoryState $script:sharedWorkflowRepositoryState -Reference $ALM4DataverseRef)." -ForegroundColor Green
            return
        }

        $menuItems = switch ($updateKind) {
            'Align' {
                @(
                    "Reset '$selectedRepository' to '$ALM4DataverseRef' (force push)"
                    "Leave '$selectedRepository' unchanged"
                )
            }
            'FastForward' {
                @(
                    "Fast-forward '$selectedRepository' to '$ALM4DataverseRef'"
                    "Leave '$selectedRepository' unchanged"
                )
            }
            default {
                @(
                    "Rebase '$selectedRepository' onto '$ALM4DataverseRef'"
                    "Reset '$selectedRepository' to '$ALM4DataverseRef' (force push)"
                    "Leave '$selectedRepository' unchanged"
                )
            }
        }
        $strategies = switch ($updateKind) {
            'Align' { @('Reset', 'LeaveUnchanged') }
            'FastForward' { @('FastForward', 'LeaveUnchanged') }
            default { @('Rebase', 'Reset', 'LeaveUnchanged') }
        }

        $strategyDocumentationReference = if (-not [string]::IsNullOrWhiteSpace([string]$script:sharedWorkflowRepositoryState.Reference)) { [string]$script:sharedWorkflowRepositoryState.Reference } else { $ALM4DataverseRef }
        $selection = Select-FromMenu `
            -Title "Choose how to update shared workflow repository '$selectedRepository'" `
            -Items $menuItems `
            -PromptGuidanceLines @(
                "The repository differs from the ALM4Dataverse version '$ALM4DataverseRef'.",
                'Rebase preserves local commits, reset force-aligns to the upstream ref, and leave keeps the current history.',
                'The selected update runs when you choose Apply changes.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
            -PromptGuidanceRef $strategyDocumentationReference
        if ($null -eq $selection) {
            Request-SetupWizardBack
        }

        $selectedStrategy = [string]$strategies[$selection]
        $createBackup = $false
        $backupChoiceConfirmed = $false
        if ($selectedStrategy -in @('Rebase', 'Reset')) {
            $createBackup = Confirm-GitHubSharedWorkflowBackup `
                -RepositoryFullName $selectedRepository `
                -DefaultBranch ([string]$script:sharedWorkflowRepositoryState.DefaultBranch) `
                -UpdateStrategy $selectedStrategy
            $backupChoiceConfirmed = $true
        }
        $script:sharedWorkflowRepositoryState.UpdateStrategy = $selectedStrategy
        $script:sharedWorkflowRepositoryState.CreateBackupBeforeUpdate = $createBackup
        $script:sharedWorkflowRepositoryState.BackupChoiceConfirmed = $backupChoiceConfirmed
        Write-Host "Shared workflow repository update strategy: $(Get-GitHubSharedWorkflowRepositoryUpdateSummary -RepositoryState $script:sharedWorkflowRepositoryState -Reference $ALM4DataverseRef)." -ForegroundColor Green
    }
    IsComplete = {
        $ApplyConfig -or $useConfiguredSource -or (
            [string]::IsNullOrWhiteSpace([string]$script:sharedWorkflowRepositoryState.ValidationError) -and
            [string]$script:sharedWorkflowRepositoryState.UpdateKind -ne 'Error' -and (
                -not [bool]$script:sharedWorkflowRepositoryState.PendingUpdate -or
                -not [string]::IsNullOrWhiteSpace([string]$script:sharedWorkflowRepositoryState.UpdateStrategy)
            )
        )
    }
    IsLocked = {
        [bool](
            $ApplyConfig -or $useConfiguredSource -or (
                $script:sharedWorkflowRepositoryState.NewlyCreated -and
                $script:sharedWorkflowRepositoryState.UpdateKind -eq 'UpToDate' -and
                -not $script:sharedWorkflowRepositoryState.PendingUpdate
            )
        )
    }
}

$existingConfiguration = Get-OptionalObjectPropertyValue -InputObject $existingSetupState -PropertyName 'ExistingConfiguration'
$enableEnvironmentApprovals = $false
if ($ApplyConfig) {
    $useGitHubEnvironments = if ($existingConfiguration.Contains('GitHubUseEnvironments')) {
        if ($existingConfiguration.GitHubUseEnvironments -isnot [bool]) {
            throw 'GitHubUseEnvironments in alm-config.psd1 must be a Boolean.'
        }
        [bool]$existingConfiguration.GitHubUseEnvironments
    }
    else {
        $true
    }

    $useRepositoryVariablePrefix = if ($existingConfiguration.Contains('GitHubUseRepositoryVariablePrefix')) {
        if ($existingConfiguration.GitHubUseRepositoryVariablePrefix -isnot [bool]) {
            throw 'GitHubUseRepositoryVariablePrefix in alm-config.psd1 must be a Boolean.'
        }
        [bool]$existingConfiguration.GitHubUseRepositoryVariablePrefix
    }
    else {
        $true
    }

    $useImmutableWifSubject = if ($existingConfiguration.Contains('GitHubUseImmutableWifSubject')) {
        if ($existingConfiguration.GitHubUseImmutableWifSubject -isnot [bool]) {
            throw 'GitHubUseImmutableWifSubject in alm-config.psd1 must be a Boolean.'
        }
        [bool]$existingConfiguration.GitHubUseImmutableWifSubject
    }
    else {
        $false
    }

    $deploymentPromotionMode = if ($existingConfiguration.Contains('GitHubDeploymentPromotionMode')) {
        [string]$existingConfiguration.GitHubDeploymentPromotionMode
    }
    else {
        'manual-gate-tag'
    }
    if ($deploymentPromotionMode -notin @('manual-gate-tag', 'environment-approval')) {
        throw "Unsupported GitHubDeploymentPromotionMode '$deploymentPromotionMode' in alm-config.psd1."
    }
    $enableEnvironmentApprovals = $deploymentPromotionMode -eq 'environment-approval'
    if ($enableEnvironmentApprovals -and -not $useGitHubEnvironments) {
        throw 'GitHubDeploymentPromotionMode selects environment-approval, but GitHubUseEnvironments is false.'
    }
}
else {
    # Preserve discovered credential storage only for normal interactive setup.
    $useGitHubEnvironments = $false
    $useRepositoryVariablePrefix = $existingSetupState.CredentialStorageScope -ne 'RepositoryUnprefixed'
    $deploymentPromotionMode = 'manual-gate-tag'

    $environmentCapabilities = Invoke-WithSpectreStatus -Status "Checking GitHub environment capabilities for '$repoFullName'..." -ScriptBlock {
        Get-GitHubEnvironmentCapability -Owner $repoOwner -Repo $repoName -ApprovalReviewerId $script:ghUserId
    }

    if ($existingSetupState.CredentialStorageScope -eq 'Environment' -and $environmentCapabilities.EnvironmentsAvailable) {
        $useGitHubEnvironments = $true
        if ($environmentCapabilities.ApprovalsAvailable) {
            $enableEnvironmentApprovals = $true
            $deploymentPromotionMode = 'environment-approval'
        }

        Write-Host 'Existing repository configuration already uses GitHub environments, so setup will preserve that as the baseline.' -ForegroundColor Green
    }
    elseif ($existingSetupState.CredentialStorageScope -in @('RepositoryPrefix', 'RepositoryUnprefixed')) {
        $useGitHubEnvironments = $false
        $enableEnvironmentApprovals = $false
        $deploymentPromotionMode = 'manual-gate-tag'
        if ($useRepositoryVariablePrefix) {
            Write-Host 'Existing repository configuration uses environment-prefixed repo-level credentials, so setup will preserve that as the baseline.' -ForegroundColor Green
        }
        else {
            Write-Host 'Existing repository configuration uses unprefixed repo-level credentials, so setup will preserve that as the baseline.' -ForegroundColor Green
        }
    }
    elseif ($environmentCapabilities.EnvironmentsAvailable) {
        $useGitHubEnvironments = $true
        if ($environmentCapabilities.ApprovalsAvailable) {
            $enableEnvironmentApprovals = $true
            $deploymentPromotionMode = 'environment-approval'

            Write-Host "GitHub environments and required reviewers are available. Setup will configure environment credentials and approval gates." -ForegroundColor Green
        }
        else {
            Write-Host "GitHub environments are available, but required reviewers are unavailable. Setup will use environment-scoped credentials and tag-based promotion." -ForegroundColor Yellow
        }
    }
    else {
        Write-Host "GitHub environments are unavailable for this repository. Setup will use repo-level credentials and tag-based promotion." -ForegroundColor Yellow
    }

    if (-not [string]::IsNullOrWhiteSpace($environmentCapabilities.Message)) {
        Write-Host $environmentCapabilities.Message -ForegroundColor DarkGray
    }

    $hasPersistedGitHubSettings = -not $ApplyConfig -and
        $existingConfiguration -is [System.Collections.IDictionary] -and
        [string](Get-OptionalObjectPropertyValue -InputObject $existingConfiguration -PropertyName 'provider') -ieq 'GitHub'
    if ($hasPersistedGitHubSettings) {
        if ($existingConfiguration.Contains('GitHubUseEnvironments')) {
            if ($existingConfiguration.GitHubUseEnvironments -isnot [bool]) {
                throw 'GitHubUseEnvironments in alm-config.psd1 must be a Boolean.'
            }
            $useGitHubEnvironments = [bool]$existingConfiguration.GitHubUseEnvironments
        }
        if ($useGitHubEnvironments -and -not $environmentCapabilities.EnvironmentsAvailable) {
            throw 'alm-config.psd1 enables GitHub environments, but this repository cannot use them. Update the GitHub settings or repository plan/permissions before continuing.'
        }

        if ($existingConfiguration.Contains('GitHubUseRepositoryVariablePrefix')) {
            if ($existingConfiguration.GitHubUseRepositoryVariablePrefix -isnot [bool]) {
                throw 'GitHubUseRepositoryVariablePrefix in alm-config.psd1 must be a Boolean.'
            }
            $useRepositoryVariablePrefix = [bool]$existingConfiguration.GitHubUseRepositoryVariablePrefix
        }

        if ($existingConfiguration.Contains('GitHubDeploymentPromotionMode')) {
            $configuredPromotionMode = [string]$existingConfiguration.GitHubDeploymentPromotionMode
            if ($configuredPromotionMode -notin @('manual-gate-tag', 'environment-approval')) {
                throw "Unsupported GitHubDeploymentPromotionMode '$configuredPromotionMode' in alm-config.psd1."
            }
            $deploymentPromotionMode = $configuredPromotionMode
            $enableEnvironmentApprovals = $configuredPromotionMode -eq 'environment-approval'
            if ($enableEnvironmentApprovals -and (-not $useGitHubEnvironments -or -not $environmentCapabilities.ApprovalsAvailable)) {
                throw 'alm-config.psd1 selects environment-approval promotion, but GitHub environments with required reviewers are unavailable.'
            }
        }

        if ($existingConfiguration.Contains('GitHubUseImmutableWifSubject')) {
            if ($existingConfiguration.GitHubUseImmutableWifSubject -isnot [bool]) {
                throw 'GitHubUseImmutableWifSubject in alm-config.psd1 must be a Boolean.'
            }
            $useImmutableWifSubject = [bool]$existingConfiguration.GitHubUseImmutableWifSubject
        }
    }
}

$providerOptions = [ordered]@{
    GitHubUseEnvironments               = [bool]$useGitHubEnvironments
    GitHubDeploymentPromotionMode       = [string]$deploymentPromotionMode
    GitHubUseRepositoryVariablePrefix   = [bool]$useRepositoryVariablePrefix
    GitHubUseImmutableWifSubject        = [bool]$useImmutableWifSubject
    runner                              = Get-SetupRunnerConfiguration -Configuration $existingConfiguration
}

$approvalsAvailable = if ($ApplyConfig) {
    $false
}
else {
    [bool](Get-OptionalObjectPropertyValue -InputObject $environmentCapabilities -PropertyName 'ApprovalsAvailable')
}
$branchCredentialsConfigured = @(
    $existingSetupState.BranchStates | Where-Object {
        (Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'DevEnvironmentConfiguration') -or
        @($_.DeploymentEnvironments).Count -gt 0
    }
).Count -gt 0
$initialSetupSteps += [pscustomobject]@{
    Name = 'Configure GitHub deployment strategy'
    HelpDocRelativePath = 'docs/setup/github-manual-setup.md#deployment-configuration'
    Summary = { Get-SetupGitHubDeploymentStrategySummary -ProviderOptions $providerOptions }
    Action = {
        [void](Invoke-SetupGitHubDeploymentStrategyEditor `
            -ProviderOptions $providerOptions `
            -ApprovalsAvailable $approvalsAvailable `
            -ApplyConfig:$ApplyConfig `
            -BranchCredentialsConfigured $branchCredentialsConfigured `
            -RepositoryDisplayName $repoFullName)
    }
    IsComplete = $true
    IsLocked = [bool]$ApplyConfig
}

Write-Host "DEPLOY workflow promotion mode: $deploymentPromotionMode" -ForegroundColor DarkGray

$postApplyAction = $null
if (-not $ApplyConfig) {
    $postApplyAction = {
        param($setupResult)
        Invoke-GitHubSetupPostApply `
            -SetupResult $setupResult `
            -RepoIdentity $repoIdentity `
            -TenantId $TenantId `
            -RepoOwner $repoOwner `
            -RepoName $repoName `
            -RepoFullName $repoFullName `
            -RepoOwnerId $repoOwnerId `
            -RepoId $repoId `
            -UseGitHubEnvironments ([bool]$providerOptions['GitHubUseEnvironments']) `
            -UseRepositoryVariablePrefix ([bool]$providerOptions['GitHubUseRepositoryVariablePrefix']) `
            -EnableEnvironmentApprovals ([string]$providerOptions['GitHubDeploymentPromotionMode'] -eq 'environment-approval') `
            -RequiredReviewerIds @(
                if ([string]$providerOptions['GitHubDeploymentPromotionMode'] -eq 'environment-approval' -and $script:ghUserId) {
                    $script:ghUserId
                }
            )
    }
}

$preApplyAction = $null
if (-not $ApplyConfig -and -not $useConfiguredSource) {
    # The shared workflow repository is reconciled only when the user applies, so
    # preview and the menu leave its content and access policy untouched.
    $preApplyAction = {
        $applyStrategy = [string]$script:sharedWorkflowRepositoryState.UpdateStrategy
        if (
            $applyStrategy -in @('Rebase', 'Reset') -and
            -not [bool]$script:sharedWorkflowRepositoryState.BackupChoiceConfirmed
        ) {
            throw "A backup decision must be confirmed before rewriting shared repository '$($script:sharedWorkflowRepositoryState.Repository)' with strategy '$applyStrategy'. Reopen setup and choose the update strategy again."
        }
        [void](Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryState `
            -UpstreamFullName $upstreamWorkflowRepoFullName `
            -DefaultOwner $repoOwner `
            -UpstreamGitSource $upstreamGitSource `
            -Reference $ALM4DataverseRef `
            -UpdateStrategy $applyStrategy `
            -CreateBackup ([bool]$script:sharedWorkflowRepositoryState.CreateBackupBeforeUpdate))
        $script:sharedWorkflowRepository = [string]$script:sharedWorkflowRepositoryState.Repository
        $script:sharedWorkflowReference = [string]$script:sharedWorkflowRepositoryState.Reference
    }
}

try {
    $githubSetupResult = Invoke-GitHubBranchAwareSetup `
        -CloneRoot $cloneRoot `
        -RepoOwner $repoOwner `
        -RepoName $repoName `
        -RepoFullName $repoFullName `
        -RepoIdentity $repoIdentity `
        -DefaultBranch $defaultBranch `
        -TenantId $TenantId `
        -ExistingSetupState $existingSetupState `
        -SharedWorkflowRepository $sharedWorkflowRepository `
        -SharedWorkflowReference $sharedWorkflowReference `
        -SharedWorkflowRepositoryState $script:sharedWorkflowRepositoryState `
        -UpstreamGitSource $upstreamGitSource `
        -ALM4DataverseRef $ALM4DataverseRef `
        -ProviderOptions $providerOptions `
        -PrerequisiteSteps $initialSetupSteps `
        -PostApplyAction $postApplyAction `
        -PreApplyAction $preApplyAction `
        -ApplyConfig:$ApplyConfig `
        -IsNewRepository:$isNewRepository `
        -PreviewOnly:$PreviewOnly `
        -SkipChangeReview:$headlessMode `
        -Commit:$Commit `
        -RequiredReviewerIds @(
            if ($script:ghUserId) { $script:ghUserId }
        )
}
catch {
    if (
        $_.Exception.Message -in @('Setup cancelled before changes were applied.', 'Setup exited without applying changes.') -or
        (Test-IsSetupWizardBackException -Exception $_.Exception)
    ) {
        Write-Host 'GitHub setup exited before applying changes.' -ForegroundColor Yellow
        $actionOutcomeReport = Get-SetupReviewOutcomeReport
        if ($webMode) {
            Show-SetupWebStopScreen `
                -Title 'GitHub setup stopped' `
                -Message 'Setup exited before applying changes. Changes completed during setup are not rolled back.' `
                -ActionOutcomes @($actionOutcomeReport.Items) `
                -OutcomeMessage $actionOutcomeReport.Message
        }
        else {
            Show-SetupActionOutcomeSummary `
                -ActionOutcomes @($actionOutcomeReport.Items) `
                -OutcomeMessage $actionOutcomeReport.Message
        }
        if ($cloneRoot -and (Test-Path -LiteralPath $cloneRoot)) {
            try { Remove-Item -LiteralPath $cloneRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the repository clone; continuing cleanup.' }
        }
        return
    }
    if ($webMode) {
        Show-SetupWebFailure -Title 'GitHub setup failed' -ErrorRecord $_
        Close-SetupWebHost
        return
    }
    $actionOutcomeReport = Get-SetupReviewOutcomeReport
    Show-SetupActionOutcomeSummary `
        -ActionOutcomes @($actionOutcomeReport.Items) `
        -OutcomeMessage $actionOutcomeReport.Message
    throw
}

$branchStates = @($githubSetupResult.BranchStates)
$solutionSourceBranch = $githubSetupResult.SolutionSourceBranch
$buildValidationEnabled = @($branchStates | Where-Object { $_.BuildValidationEnabled }).Count -gt 0
$enabledBuildBranchStates = @($branchStates | Where-Object { $_.BuildValidationEnabled })
$useImmutableWifSubject = [bool]$githubSetupResult.UseImmutableWifSubject
$repoPublishResults = @($githubSetupResult.PublishResults)
$allConfiguredEnvironments = @()
foreach ($branchState in @($branchStates)) {
    if ($branchState.DevEnvironmentConfiguration) {
        $allConfiguredEnvironments += $branchState.DevEnvironmentConfiguration
    }

    $allConfiguredEnvironments += @($branchState.DeploymentEnvironments)
    if ($branchState.BuildValidationEnabled -and $branchState.BuildValidationEnvironmentConfiguration) {
        $allConfiguredEnvironments += $branchState.BuildValidationEnvironmentConfiguration
    }
}

# Apply includes repository publication and provider configuration. Remove the clone
# after the retryable setup menu has completed successfully.
try { Remove-Item -LiteralPath $cloneRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the repository clone; continuing cleanup.' }

if ($PreviewOnly) {
    return
}

$completionDocumentationRepository = if ($script:sharedWorkflowRepositoryState -and -not [string]::IsNullOrWhiteSpace([string]$script:sharedWorkflowRepositoryState.Repository)) {
    [string]$script:sharedWorkflowRepositoryState.Repository
}
else {
    [string]$sharedWorkflowRepository
}
$completionDocumentationReference = if ($script:sharedWorkflowRepositoryState -and -not [string]::IsNullOrWhiteSpace([string]$script:sharedWorkflowRepositoryState.Reference)) {
    [string]$script:sharedWorkflowRepositoryState.Reference
}
elseif (-not [string]::IsNullOrWhiteSpace($sharedWorkflowReference)) {
    $sharedWorkflowReference
}
else {
    $ALM4DataverseRef
}
if (-not [string]::IsNullOrWhiteSpace($completionDocumentationRepository)) {
    Set-Alm4DataverseDocumentationSource -Repository $completionDocumentationRepository -Ref $completionDocumentationReference
}
else {
    Set-Alm4DataverseDocumentationSource -Ref $completionDocumentationReference
}

Set-SetupReviewOutcomePublicationResult -PublishResults $repoPublishResults
$actionOutcomeReport = Get-SetupReviewOutcomeReport
Show-SetupCompletionScreen `
    -Heading 'GitHub Actions setup completed successfully!' `
    -AccessLabel 'Open your GitHub Actions page' `
    -AccessUrl "https://github.com/$repoFullName/actions" `
    -SummaryValues ([ordered]@{
        'Repository'              = $repoFullName
        'Shared workflow source'  = $sharedWorkflowRepository
        'Configured branches'     = [string]$branchStates.Count
        'Solution source branch'  = $(if ([string]::IsNullOrWhiteSpace($solutionSourceBranch)) { '<none>' } else { $solutionSourceBranch })
        'Repository publish'      = (Get-GitHubPublishSummaryText -PublishResults $repoPublishResults)
        'Promotion mode'          = [string]$providerOptions['GitHubDeploymentPromotionMode']
        'Credential storage'      = $(if ([bool]$providerOptions['GitHubUseEnvironments']) { 'GitHub environments' } elseif ([bool]$providerOptions['GitHubUseRepositoryVariablePrefix']) { 'Environment-prefixed repository variables + environment secrets' } else { 'Unprefixed repository variables + environment secrets' })
        'BUILD validation'        = $(if ($buildValidationEnabled) { 'Enabled' } else { 'Disabled' })
        'BUILD validation environments' = $(if ($enabledBuildBranchStates.Count -gt 0) { @($enabledBuildBranchStates | ForEach-Object { "$($_.BranchName): $($_.BuildValidationEnvironmentName)" }) -join '; ' } else { '<none>' })
        'Configured environments' = [string]$allConfiguredEnvironments.Count
    }) `
    -ActionOutcomes @($actionOutcomeReport.Items) `
    -OutcomeMessage $actionOutcomeReport.Message `
    -NextStepLinks @(Get-SetupFirstReleaseNextStep -PublishResult @($repoPublishResults))
}
catch {
    if ($webMode) {
        Show-SetupWebFailure -Title 'GitHub setup failed' -ErrorRecord $_
    }
    throw
}
finally {
    if ($webMode) {
        Close-SetupWebHost
    }
}
