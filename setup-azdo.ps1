#!/usr/bin/env pwsh
<#
.SYNOPSIS
Interactively configures Azure DevOps repositories, pipelines and Dataverse environments.
.DESCRIPTION
Requires an interactive Windows PowerShell 5.1 session on Windows or PowerShell 7 on
Windows or Linux, and identities allowed to administer the selected Azure DevOps project
and Dataverse environments. Downloads pinned modules and portable Git on Windows; on
Linux, uses system Git from PATH. Authenticates, then offers branch-aware setup and
publication choices. Remote resource provisioning can occur before repository changes
are published; cancelling publication does not roll back those resources.
ApplyConfig reads the selected existing repository's committed alm-config.psd1,
reviews generated changes and publishes them without editing settings or provisioning
Azure DevOps pipelines, permissions or environment resources. Existing shared-repository
history updates are deferred until Apply; selecting a strategy and Preview only record
and display the plan, and a Rebase or Reset backup branch is created during Apply
immediately before rewriting history.
Interactive setup opens the guided wizard in a local browser window unless NoBrowser
is specified. Console forces the console menu, and environments that cannot show the
browser page fall back to it automatically. Azure Cloud Shell keeps the wizard and
prints the port to expose with the Cloud Shell Web preview menu; development containers
forward the setup port and print the address to open.
.NOTES
Selected mutation helpers support ShouldProcess; the interactive installer as a whole
does not provide a dry run.
.PARAMETER TenantId
Optional tenant hint for the initial Azure DevOps token acquisition.
.PARAMETER PreferredUsername
Azure account selected in Power Platform Toolbox. Reuses this cached account without prompting again.
.PARAMETER UseDeviceAuthentication
Selects device-code sign-in instead of opening a separate sign-in browser when setup
needs an interactive sign-in. By default, setup uses browser sign-in when available
and device code on hosts without a usable browser.
.PARAMETER ALM4DataverseRef
Upstream template ref. Releases supply a default; development resolves a local branch or
commit after Git is available, falling back to stable.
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
changes and publish them without running the configuration editors.
.PARAMETER PreviewOnly
With ApplyConfig, display the generated change summary and select individual file
diffs to view without publishing. Selected diffs are written without paging.
Supplying AccessToken, OrganizationName, ProjectName and RepositoryName makes the
run unattended (used by the APPLY-CONFIG caller's preview option).
.PARAMETER ConfiguredSharedRepository
Used by the application launcher with OrganizationName, ProjectName, RepositoryName
and ALM4DataverseRef. Keeps the shared source fixed and checks it against committed configuration.
.PARAMETER TargetRef
    Used by the alm4d CLI with ConfiguredSharedRepository when an upgrade or pin was requested.
    Guided setup starts from the committed version and writes this one with the regenerated files at Apply.
.PARAMETER SharedRepository
Optional Azure DevOps repository name to preselect as the shared workflow repository.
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
apply or commit modes, launcher operations, dashboard, NewRepository or a target
RepositoryName. OrganizationName and ProjectName may be supplied to preselect the
Azure DevOps project.
.PARAMETER CreateSharedRepositoryOnly
Runs guided setup to create and seed one shared repository copy without an
application repository. Cannot be combined with SharedRepositoryOnly, apply or
commit modes, launcher operations, dashboard, NewRepository or a target
RepositoryName. OrganizationName and ProjectName may be supplied to preselect the
Azure DevOps project.
.PARAMETER SharedSourceProvider
Provider hosting the template source used to seed or update the Azure Repos shared repository.
GitHub sources are mirrored into the selected Azure Repos shared repository.
.PARAMETER SharedSourceRepository
GitHub owner/repository to use as the template source. Requires SharedSourceProvider GitHub.
.PARAMETER SharedSourceRef
Branch, tag or commit to use from SharedSourceRepository.
.PARAMETER OrganizationName
Azure DevOps organization for the target project. Supplying it with ProjectName
and RepositoryName without an apply/commit mode targets an existing repository in
guided setup and clones it into a temporary working tree.
.PARAMETER ProjectName
Azure DevOps project for the target repository. Supplying all three target
parameters targets an existing repository in guided setup.
.PARAMETER RepositoryName
Azure DevOps application repository. Supplying all three target parameters
targets an existing repository in guided setup.
.PARAMETER NewRepository
Skips the new/existing repository choice for a launcher-selected new target while
retaining the prompts for the organization, project, and new repository name.
.PARAMETER LauncherMode
Full runs the normal setup wizard. SignIn starts the browser host, signs in to
Azure, writes LauncherResultPath and exits. ListRepositories reports cached sign-in
state and accessible repositories without prompting or starting a wizard.
ListSharedRefs lists branches and tags for SharedRepository in the supplied
organization and project using cached sign-in.
CheckPrerequisites reports Git availability without starting setup or installing the
prerequisite.
.PARAMETER LauncherResultPath
Required with LauncherMode SignIn or ListRepositories. Receives the operation result
JSON; the file is separate from the browser setup handshake.
.PARAMETER Dashboard
PREVIEW: Authenticate, select an existing repository, and show its project dashboard.
This read-only path does not provision setup resources. The dashboard can also be opened
from the setup menu.
.PARAMETER AllowRemoteConnections
Direct remote HTTP browser access is disabled because it exposes the setup token without
encryption. Use Azure Cloud Shell Web preview or VS Code port forwarding instead.
.PARAMETER RemoteAddress
Retained for compatibility; direct remote browser access is disabled.
.EXAMPLE
.\setup-azdo.ps1 -TenantId contoso.onmicrosoft.com -ALM4DataverseRef stable
.EXAMPLE
.\setup-azdo.ps1 -ApplyConfig
.EXAMPLE
.\setup-azdo.ps1 -ApplyConfig -PreviewOnly
#>
[CmdletBinding()]
param(
    [Parameter()]
    [string]$TenantId,

    [Parameter()]
    [string]$PreferredUsername,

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
    [switch]$AllowRemoteConnections,

    [Parameter()]
    [string]$RemoteAddress,

    [Parameter()]
    [switch]$Commit,

    [Parameter()]
    [string]$AccessToken,

    [Parameter()]
    [string]$OrganizationName,

    [Parameter()]
    [string]$ProjectName,

    [Parameter()]
    [string]$RepositoryName,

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
    [ValidateSet('GitHub', 'AzureDevOps')]
    [string]$SharedSourceProvider = 'AzureDevOps',

    [Parameter()]
    [string]$SharedSourceRepository,

    [Parameter()]
    [string]$SharedSourceRef,

    [Parameter()]
    [ValidateSet('Full', 'SignIn', 'ListRepositories', 'ListSharedRefs', 'CheckPrerequisites')]
    [string]$LauncherMode = 'Full',

    [Parameter()]
    [string]$LauncherResultPath
)

$script:SetupUseDeviceAuthentication = [bool]$UseDeviceAuthentication
$script:SetupPreferredUsername = $PreferredUsername
$useConfiguredSource = -not [string]::IsNullOrWhiteSpace($ConfiguredSharedRepository)
$useGitHubSharedSource = $SharedSourceProvider -eq 'GitHub'
$usePreferredSharedSource = -not $useGitHubSharedSource -and -not [string]::IsNullOrWhiteSpace($SharedRepository)
if ($useGitHubSharedSource) {
    if ([string]::IsNullOrWhiteSpace($SharedSourceRepository) -or [string]::IsNullOrWhiteSpace($SharedSourceRef)) {
        throw 'GitHub shared sources require SharedSourceRepository and SharedSourceRef.'
    }
    if ($SharedSourceRepository -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') {
        throw 'SharedSourceRepository must use GitHub owner/repository format.'
    }
    if ($SharedSourceRepository.Length -gt 200 -or $SharedSourceRepository.Contains('..')) {
        throw 'SharedSourceRepository is not a valid GitHub repository name.'
    }
    if (-not [string]::IsNullOrWhiteSpace($SharedRepository) -or -not [string]::IsNullOrWhiteSpace($SharedRepositoryRef)) {
        throw 'SharedSourceRepository cannot be combined with SharedRepository or SharedRepositoryRef.'
    }
    if (
        $SharedSourceRef.Length -gt 200 -or
        $SharedSourceRef -notmatch '^[A-Za-z0-9][A-Za-z0-9._/+-]*$' -or
        $SharedSourceRef.Contains('..') -or
        $SharedSourceRef.Contains('@{') -or
        $SharedSourceRef.EndsWith('/') -or
        $SharedSourceRef.EndsWith('.')
    ) {
        throw 'SharedSourceRef must be a valid branch, tag or commit.'
    }
}
elseif (-not [string]::IsNullOrWhiteSpace($SharedSourceRepository) -or -not [string]::IsNullOrWhiteSpace($SharedSourceRef)) {
    throw 'SharedSourceRepository and SharedSourceRef require SharedSourceProvider GitHub.'
}
if ($useConfiguredSource -and (-not $OrganizationName -or -not $ProjectName -or -not $RepositoryName -or -not $ALM4DataverseRef -or $Commit)) {
    throw 'ConfiguredSharedRepository requires OrganizationName, ProjectName, RepositoryName and ALM4DataverseRef and cannot be used with Commit.'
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
if ($usePreferredSharedSource -and (
    $SharedRepository.Length -gt 200 -or
    $SharedRepository -match '[\x00-\x1f/\\]' -or
    $SharedRepository.Contains('..')
)) {
    throw 'SharedRepository must be a valid Azure DevOps repository name.'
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

# ALM4DataverseRef default handling - injected during release, fallback for development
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

$missingResourceParameters = @(@($AccessToken, $OrganizationName, $ProjectName, $RepositoryName) | Where-Object { [string]::IsNullOrWhiteSpace([string]$_) })
if ($Commit -and $missingResourceParameters.Count -gt 0) {
    throw 'Commit requires AccessToken, OrganizationName, ProjectName and RepositoryName so setup can resolve resources without prompts.'
}

$launcherOperation = $LauncherMode -ne 'Full'
if ($launcherOperation -and [string]::IsNullOrWhiteSpace($LauncherResultPath)) {
    throw 'Launcher operations require LauncherResultPath.'
}
if ($LauncherMode -in @('SignIn', 'ListRepositories', 'CheckPrerequisites') -and ($ApplyConfig -or $Commit -or $PreviewOnly -or $useConfiguredSource -or $usePreferredSharedSource)) {
    throw 'LauncherMode SignIn, ListRepositories and CheckPrerequisites cannot be combined with ApplyConfig, Commit, PreviewOnly, ConfiguredSharedRepository or SharedRepository.'
}
if ($LauncherMode -eq 'ListSharedRefs' -and ($ApplyConfig -or $Commit -or $PreviewOnly -or $useConfiguredSource -or
    [string]::IsNullOrWhiteSpace($OrganizationName) -or [string]::IsNullOrWhiteSpace($ProjectName) -or
    [string]::IsNullOrWhiteSpace($SharedRepository))) {
    throw 'LauncherMode ListSharedRefs requires OrganizationName, ProjectName and SharedRepository and cannot be combined with ApplyConfig, Commit, PreviewOnly or ConfiguredSharedRepository.'
}

# Supplying all three target parameters without an apply/commit mode targets that
# existing project repository in guided setup. Setup clones it into a temporary
# working tree, so the caller does not need a local checkout.
$providedTargetParameters = @(@($OrganizationName, $ProjectName, $RepositoryName) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
$guidedExistingRepository = (
    -not $launcherOperation -and
    -not $SharedRepositoryOnly -and
    -not $CreateSharedRepositoryOnly -and
    $providedTargetParameters.Count -gt 0 -and
    -not $ApplyConfig -and
    -not $Commit -and
    -not $PreviewOnly -and
    -not $useConfiguredSource
)
if ($SharedRepositoryOnly -and (
        $CreateSharedRepositoryOnly -or $launcherOperation -or $ApplyConfig -or $Commit -or $PreviewOnly -or
        $Dashboard -or $NewRepository -or $useConfiguredSource -or
        -not [string]::IsNullOrWhiteSpace($RepositoryName)
    )) {
    throw 'SharedRepositoryOnly cannot be combined with CreateSharedRepositoryOnly, ApplyConfig, Commit, PreviewOnly, Dashboard, NewRepository, ConfiguredSharedRepository or an application repository name.'
}
if ($CreateSharedRepositoryOnly -and (
        $SharedRepositoryOnly -or $launcherOperation -or $ApplyConfig -or $Commit -or $PreviewOnly -or
        $Dashboard -or $NewRepository -or $useConfiguredSource -or
        -not [string]::IsNullOrWhiteSpace($RepositoryName)
    )) {
    throw 'CreateSharedRepositoryOnly cannot be combined with SharedRepositoryOnly, ApplyConfig, Commit, PreviewOnly, Dashboard, NewRepository, ConfiguredSharedRepository or an application repository name.'
}
if ($NewRepository -and (
        $launcherOperation -or $ApplyConfig -or $Commit -or $PreviewOnly -or
        $Dashboard -or $useConfiguredSource -or $providedTargetParameters.Count -gt 0
    )) {
    throw 'NewRepository can only be used for full guided setup without an existing repository target.'
}
if ($guidedExistingRepository -and $providedTargetParameters.Count -ne 3) {
    throw 'Remote repository setup requires OrganizationName, ProjectName and RepositoryName together.'
}

# Fully supplied resource parameters make ApplyConfig run unattended for Commit
# and PreviewOnly (the apply-config caller uses this); without them, setup stays interactive.
$headlessMode = ($Commit -or $PreviewOnly) -and $ApplyConfig -and $missingResourceParameters.Count -eq 0

# Release preparation embeds the ordered helper source into this installer.
# Version numbers and the ALM4Dataverse ref are injected during release.

# Keep the user-facing setup steps aligned with docs/setup/automated-setup.md.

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
    $result = Get-SetupLauncherPrerequisite -Provider azdo
    Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
    return
}

$setupAzDoBootstrapPath = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot 'setup/setup-azdo-bootstrap.ps1' } else { $null }
if ($setupAzDoBootstrapPath -and (Test-Path -LiteralPath $setupAzDoBootstrapPath)) {
    . $setupAzDoBootstrapPath
}
else {
    __SETUP_AZDO_BOOTSTRAP_LIB__
}

$interfaceSelection = Resolve-SetupInterfaceMode -Console:$Console -Web:$Web -Unattended:$headlessMode
$webMode = $interfaceSelection.Mode -eq 'Web'
if ($LauncherMode -in @('ListRepositories', 'ListSharedRefs')) {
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
            -Provider 'Azure DevOps' `
            -ProductVersion 'Development' `
            -Title 'Azure DevOps setup' `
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
        throw "This script appears to be running in development mode but alm-config-defaults.psd1 was not found at $configPath. Download setup-azdo.ps1 from a reviewed release at https://github.com/ALM4Dataverse/ALM4Dataverse/releases"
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
    'VSTeam'                           = '7.15.2'
    'Rnwood.Dataverse.Data.PowerShell' = $rnwoodDataverseVersion
}

# Resolve exact module versions before importing; shared helpers handle dependency compatibility.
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

# Install portable Git on Windows or use system Git on non-Windows systems.
$gitBinDir = Install-PortableGit -Destination $TempModuleRoot

# Add Git to PATH for this session
if (-not ($env:PATH -split [Regex]::Escape($delim) | Where-Object { $_ -eq $gitBinDir })) {
    $env:PATH = "$gitBinDir$delim$env:PATH"
}

# Verify Git is now available
$git = Get-Command git -ErrorAction SilentlyContinue
if (-not $git) {
    throw "Git was installed but is still not available in PATH"
}

Write-Host "Git is now available: $($git.Source)"
Write-Host "Version: $(git --version)"

if ($resolveDevRefAfterGitIsAvailable -and $LauncherMode -eq 'Full') {
    $ALM4DataverseRef = Resolve-DevelopmentDefaultAlm4DataverseRef -PrimaryRepositoryPath $upstreamRepo -FallbackRef $ALM4DataverseRef
    Write-Host "Development mode: Resolved ALM4DataverseRef to '$ALM4DataverseRef'" -ForegroundColor Yellow
}

$sharedTemplateGitSource = $upstreamRepo
$sharedTemplateRef = $ALM4DataverseRef
if ($useGitHubSharedSource) {
    $sharedTemplateGitSource = "https://github.com/$SharedSourceRepository.git"
    $sharedTemplateRef = $SharedSourceRef
}

$documentationRepository = if ($useGitHubSharedSource) {
    $SharedSourceRepository
}
else {
    Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source $upstreamRepo -Fallback 'ALM4Dataverse/ALM4Dataverse'
}
$documentationRef = if ($useGitHubSharedSource) { $SharedSourceRef } else { $ALM4DataverseRef }
Set-Alm4DataverseDocumentationSource -Repository $documentationRepository -Ref $documentationRef
if ($webMode) {
    Publish-SetupWebIdentity -Reference $documentationRef -Repository $documentationRepository
}

$setupAzDoSourcePath = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot "setup/setup-azdo.ps1" } else { $null }
if ($setupAzDoSourcePath -and (Test-Path -LiteralPath $setupAzDoSourcePath -PathType Leaf)) {
    . $setupAzDoSourcePath
}
else {
    __SETUP_AZDO_LIB__
}

if ($LauncherMode -eq 'ListRepositories') {
    try {
        $result = Get-AzDoLauncherRepositories -TenantId $TenantId -PreferredUsername $PreferredUsername
    }
    catch {
        $result = New-SetupLauncherOperationResult `
            -Operation ListRepositories `
            -Provider azdo `
            -SignedIn:$false `
            -ErrorMessage $_.Exception.Message
    }
    Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
    return
}

if ($LauncherMode -eq 'ListSharedRefs') {
    try {
        $result = Get-AzDoLauncherRepositoryRefs `
            -TenantId $TenantId `
            -PreferredUsername $PreferredUsername `
            -OrganizationName $OrganizationName `
            -ProjectName $ProjectName `
            -SharedRepository $SharedRepository
    }
    catch {
        $result = [ordered]@{
            schemaVersion = 1
            product       = 'ALM4Dataverse'
            operation     = 'ListSharedRefs'
            provider      = 'azdo'
            signedIn      = $true
            account       = $null
            refs          = @()
            error         = $_.Exception.Message
        }
    }
    Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
    return
}

if ($LauncherMode -eq 'SignIn') {
    $result = $null
    try {
        Write-Section -Message 'Sign in to Azure DevOps'
        $account = Connect-AzDoLauncherAccount -TenantId $TenantId
        $result = New-SetupLauncherOperationResult -Operation SignIn -Provider azdo -SignedIn:$true -Account $account
        Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
        Register-SetupLauncherTerminalState -Finished -Result ([ordered]@{
                repositoryUrl = $null
                provider      = 'azdo'
                applied       = $false
                summary       = if ([string]::IsNullOrWhiteSpace($account)) { 'Signed in to Azure DevOps.' } else { "Signed in to Azure DevOps as $account." }
            })
    }
    catch {
        $message = $_.Exception.Message
        $result = New-SetupLauncherOperationResult -Operation SignIn -Provider azdo -SignedIn:$false -ErrorMessage $message
        Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
        Register-SetupLauncherTerminalState -ErrorMessage $message
        if ($webMode) {
            Show-SetupWebFailure -Title 'Azure DevOps sign-in failed' -ErrorRecord $_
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
    $null = Invoke-AzDoSharedRepositoryCreateOnlySetup `
        -UpstreamGitSource $sharedTemplateGitSource `
        -Reference $sharedTemplateRef `
        -PreferredSharedRepositoryName $SharedRepository `
        -PreferredUpstreamRepository $UpstreamRepository `
        -PreferredUpstreamRef $UpstreamRef `
        -OrganizationName $OrganizationName `
        -ProjectName $ProjectName `
        -TenantId $TenantId `
        -PreferredUsername $PreferredUsername `
        -WebMode:$webMode
    return
}

if ($script:sharedRepositoryOnlyMode) {
    $null = Invoke-AzDoSharedRepositoryOnlySetup `
        -UpstreamGitSource $sharedTemplateGitSource `
        -Reference $sharedTemplateRef `
        -PreferredSharedRepositoryName $SharedRepository `
        -PreferredSharedRepositoryRef $SharedRepositoryRef `
        -PreferredUpstreamRepository $UpstreamRepository `
        -PreferredUpstreamRef $UpstreamRef `
        -OrganizationName $OrganizationName `
        -ProjectName $ProjectName `
        -TenantId $TenantId `
        -PreferredUsername $PreferredUsername `
        -WebMode:$webMode
    return
}

#region Azure DevOps Setup

















#endregion

#region Dataverse Environment Selection Helper







#endregion

#region Pipeline Setup

































































# Authentication and project selection finish before the configuration menu. The main
# menu starts with shared-repository selection, followed by version reconciliation.
$startupSteps = @(
    [pscustomobject]@{
        Name = 'Authenticate with Azure DevOps'
        HelpDocRelativePath = 'docs/setup/automated-setup.md#before-you-start'
        LockAfterCompletion = $true
        Action = {
            $authentication = Initialize-AzDoAuthentication -TenantId $TenantId -PreferredUsername $PreferredUsername
            $script:adoAuthResult = $authentication.AuthResult
            $script:adoAccessToken = $authentication.AccessToken
            $script:secureToken = $authentication.SecureToken
        }
    }
    [pscustomobject]@{
        Name = 'Select Azure DevOps organization'
        HelpDocRelativePath = 'docs/setup/azdo-organisation-requirements.md'
        LockAfterCompletion = $true
        Action = {
            $organization = Initialize-AzDoOrganization -OrganizationName $(if ($useConfiguredSource -or $guidedExistingRepository) { $OrganizationName })
            if (-not $organization) {
                Request-SetupWizardBack
            }
            $script:orgName = $organization.Name
            $script:orgUri = $organization.Uri
        }
    }
    [pscustomobject]@{
        Name = 'Select project and application repository'
        HelpDocRelativePath = 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories'
        LockAfterCompletion = $true
        Action = {
            $script:initialization = Initialize-AzDoProjectAndRepository `
                -ApplyConfig:$ApplyConfig `
                -ExistingSetupMode:($existingSetupMode -or $Dashboard) `
                -NewRepository:$NewRepository `
                -DashboardOnly:$Dashboard `
                -SharedTemplateGitSource $sharedTemplateGitSource `
                -SharedTemplateRef $sharedTemplateRef `
                -DeferSharedRepositorySelection:($existingSetupMode -and -not $ApplyConfig -and -not $usePreferredSharedSource -and -not $Dashboard) `
                -PreferredSharedRepositoryName $SharedRepository `
                -PreferredSharedRepositoryRef $SharedRepositoryRef `
                -ProjectName $(if ($useConfiguredSource -or $guidedExistingRepository) { $ProjectName }) `
                -RepositoryName $(if ($useConfiguredSource -or $guidedExistingRepository) { $RepositoryName }) `
                -SkipSharedRepositoryVersionUpdate
            if (-not $script:initialization) {
                Request-SetupWizardBack
            }
        }
    }
)

try {
    if ($headlessMode) {
        $authentication = Initialize-AzDoAuthentication -TenantId $TenantId -HeadlessAccessToken $AccessToken
        $script:adoAuthResult = $authentication.AuthResult
        if ([string]::IsNullOrWhiteSpace([string]$script:adoAuthResult.TenantId)) {
            # Apply-config pipelines pass an access token but no tenant parameter;
            # the token's tenant claim keeps downstream setup calls bindable.
            $script:adoAuthResult.TenantId = Get-AzDoAccessTokenTenantId -AccessToken $AccessToken
        }
        $script:adoAccessToken = $authentication.AccessToken
        $script:secureToken = $authentication.SecureToken
        $organization = Initialize-AzDoOrganization -OrganizationName $OrganizationName
        $script:orgName = $organization.Name
        $script:orgUri = $organization.Uri
        $script:initialization = Initialize-AzDoProjectAndRepository `
            -ApplyConfig:$ApplyConfig `
            -ExistingSetupMode:($existingSetupMode -or $Dashboard) `
            -NewRepository:$NewRepository `
            -DashboardOnly:$Dashboard `
            -SharedTemplateGitSource $sharedTemplateGitSource `
            -SharedTemplateRef $sharedTemplateRef `
            -SkipSharedRepositoryVersionUpdate `
            -PreferredSharedRepositoryName $SharedRepository `
            -PreferredSharedRepositoryRef $SharedRepositoryRef `
            -ProjectName $ProjectName `
            -RepositoryName $RepositoryName
        if (-not $script:initialization) {
            throw 'Azure DevOps project and repository resolution failed in headless mode.'
        }
    }
    else {
        Invoke-SetupWizard `
            -Title 'Azure DevOps setup prerequisites' `
            -Steps $startupSteps `
            -HelpDocRelativePath 'docs/getting-started/prepare.md' `
            -HelpRef $ALM4DataverseRef | Out-Null
    }
}
catch {
    if ($_.Exception.Message -eq 'Setup cancelled before changes were applied.' -or (Test-IsSetupWizardBackException -Exception $_.Exception)) {
        Write-Host 'Azure DevOps setup cancelled before branch configuration.' -ForegroundColor Yellow
        if ($webMode) {
            Show-SetupWebStopScreen -Title 'Azure DevOps setup cancelled' -Message 'Setup stopped before branch configuration. No changes were applied.'
        }
        return
    }
    if ($webMode) {
        Show-SetupWebFailure -Title 'Azure DevOps setup failed' -ErrorRecord $_
        Close-SetupWebHost
        return
    }
    throw
}

$initialSetupSteps = @()

# Normal setup may provision resources before branch review; ApplyConfig only reads existing resources.
$initialization = $script:initialization
if (-not $initialization) {
    return
}

$selectedProject = $initialization.SelectedProject
$mainRepo = $initialization.MainRepo
$mainRepoWorkingTree = $initialization.MainRepoWorkingTree
$mainRepoWorkingRoot = $initialization.MainRepoWorkingRoot
$azDevOpsAccessToken = $initialization.AzDevOpsAccessToken
$sharedRepoName = $initialization.SharedRepoName
$sharedRepositoryRef = $initialization.SharedRepositoryRef
$isNewRepository = [bool]$initialization.MainRepoIsNew
$existingConfiguration = Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $mainRepoWorkingRoot 'alm-config.psd1')
if ($useConfiguredSource) {
    Assert-AlmConfiguredSetupSource -Configuration $existingConfiguration -Provider azDO -Repository $ConfiguredSharedRepository -Reference $ALM4DataverseRef
    if ($initialization.SharedRepositorySelectionError -or $sharedRepoName -ne $ConfiguredSharedRepository -or $sharedRepositoryRef -cne $ALM4DataverseRef) {
        throw "Could not resolve configured shared repository '$ConfiguredSharedRepository' at '$ALM4DataverseRef': $($initialization.SharedRepositorySelectionError)"
    }
}
if ($ApplyConfig) {
    [void](Assert-AlmSetupConfigurationForApply -Configuration $existingConfiguration -Provider azDO)
    Show-SetupConfigurationOwnershipForPath -ConfigPath (Join-Path $mainRepoWorkingRoot 'alm-config.psd1') -Heading 'Configuration ownership'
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

$dashboardRefresh = {
    $warningConfigurationHandler = Get-Variable -Name 'SetupDashboardGetWarningConfiguration' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    $dashboardConfig = if ($null -ne $warningConfigurationHandler) {
        & $warningConfigurationHandler
    }
    else {
        Get-AlmConfigForSetup -ConfigPath (Join-Path $mainRepoWorkingRoot 'alm-config.psd1')
    }
    $dashboardDefaultBranch = [string]$mainRepo.defaultBranch -replace '^refs/heads/', ''
    if ([string]::IsNullOrWhiteSpace($dashboardDefaultBranch)) { $dashboardDefaultBranch = 'main' }
    Get-AzDoDashboardSnapshot `
        -Organization $orgName `
        -Project ([string]$selectedProject.Name) `
        -Repository $mainRepo `
        -AccessToken $azDevOpsAccessToken `
        -Configuration $dashboardConfig `
        -DefaultBranch $dashboardDefaultBranch `
        -RepositoryRoot $mainRepoWorkingRoot
}
$dashboardAction = {
    param($action)
    $snapshot = & $dashboardRefresh
    $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'branch')
    $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'environment')
    $actionParameter = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'parameter')
    $approvalId = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'approvalId')
    $runId = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'runId')
    if ([string]$action.operation -eq 'warnings') {
        $warningsHandler = Get-Variable -Name 'SetupDashboardOpenWarnings' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if ($null -eq $warningsHandler) {
            throw 'Configuration warnings and errors are available from guided setup. Open the dashboard from the setup menu to review them.'
        }
        & $warningsHandler
        return
    }
    if ([string]$action.operation -eq 'approve') {
        Assert-AzDoDashboardApprovalIdentity `
            -Snapshot $snapshot `
            -Branch $branchName `
            -Environment $environmentName `
            -ApprovalId $approvalId `
            -RunId $runId
    }
    if ([string]$action.operation -eq 'settings') {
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
        return
    }
    if ([string]$action.operation -eq 'deploy') {
        $branchSnapshot = @($snapshot.Branches | Where-Object { [string]$_.Name -eq $branchName }) | Select-Object -First 1
        if ($null -eq $branchSnapshot) {
            throw "The dashboard no longer has branch '$branchName'. Refresh the dashboard and try again."
        }
        $stagesToSkip = @(
            @(Get-OptionalObjectPropertyValue -InputObject $branchSnapshot -PropertyName 'Environments') |
                Where-Object {
                    $environment = $_
                    -not [bool](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'IsDevelopment') -and
                    [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Name') -ne $environmentName
                } |
                ForEach-Object {
                    Get-AzDoDashboardEnvironmentStageName -EnvironmentName ([string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Name'))
                }
        )
        Invoke-AzDoDashboardAction `
            -Organization $orgName `
            -Project ([string]$selectedProject.Name) `
            -RepositoryName ([string]$mainRepo.Name) `
            -Branch $branchName `
            -AccessToken $azDevOpsAccessToken `
            -Operation deploy `
            -Environment $environmentName `
            -BuildRunId $actionParameter `
            -StagesToSkip $stagesToSkip
        return
    }
    Invoke-AzDoDashboardAction `
        -Organization $orgName `
        -Project ([string]$selectedProject.Name) `
        -RepositoryName ([string]$mainRepo.Name) `
        -Branch $branchName `
        -AccessToken $azDevOpsAccessToken `
        -Operation ([string]$action.operation) `
        -CommitMessage $(if ([string]$action.operation -eq 'export') { $actionParameter } else { $null }) `
        -SelectedCommit $(if ([string]$action.operation -eq 'import') { $actionParameter } else { $null }) `
        -ApprovalId $approvalId `
        -Environment $environmentName
}
if ($Dashboard) {
    try {
        if ($webMode) {
            Invoke-SetupDashboardWeb -Refresh $dashboardRefresh -Title "PREVIEW: Azure DevOps $orgName/$($selectedProject.Name)" -ActionHandler $dashboardAction
        }
        else {
            Invoke-SetupDashboardConsole -Refresh $dashboardRefresh -Title "PREVIEW: Azure DevOps $orgName/$($selectedProject.Name)" -ActionHandler $dashboardAction
        }
    }
    finally {
        if ($mainRepoWorkingRoot -and (Test-Path -LiteralPath $mainRepoWorkingRoot)) {
            try { Remove-Item -LiteralPath $mainRepoWorkingRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the main repository clone; continuing cleanup.' }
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
            Invoke-SetupDashboardWeb -Refresh $dashboardRefresh -Title "PREVIEW: Azure DevOps $orgName/$($selectedProject.Name)" -ActionHandler $dashboardAction
        }
        else {
            Invoke-SetupDashboardConsole -Refresh $dashboardRefresh -Title "PREVIEW: Azure DevOps $orgName/$($selectedProject.Name)" -ActionHandler $dashboardAction
        }
    }
}

if ($webMode) {
    $repositoryUrlName = [System.Uri]::EscapeDataString([string]$mainRepo.Name)
    Publish-SetupWebRepository `
        -Name "$orgName/$($selectedProject.Name)/$($mainRepo.Name)" `
        -Url "https://dev.azure.com/$orgName/$($selectedProject.Name)/_git/$repositoryUrlName"
}

Write-Section `
    -Message "Ensuring main repository contains pipeline YAMLs"

$repoPublishResults = @()
$script:yamlFiles = @(
    'pipelines/BUILD.yml',
    'pipelines/EXPORT.yml',
    'pipelines/IMPORT.yml'
)

Push-Location $mainRepoWorkingRoot
try {
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'

        & git checkout $script:mainRepoBranch 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            & git checkout -b $script:mainRepoBranch 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to check out branch '$script:mainRepoBranch' in the working tree."
            }
        }

        & git -c "http.extraheader=AUTHORIZATION: bearer $azDevOpsAccessToken" fetch origin '+refs/heads/*:refs/remotes/origin/*' --prune 2>&1 | Out-Null
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}
finally {
    Pop-Location
}


$localCopyRoot = $null
if ($PSScriptRoot) {
    $candidateCopyRoot = Join-Path $PSScriptRoot 'copy-to-your-repo'
    if (Test-Path -LiteralPath $candidateCopyRoot -PathType Container) {
        $localCopyRoot = $candidateCopyRoot
    }
}

$script:sharedRepositoryState = [ordered]@{
    Repository = $null
    Name = ''
    Ref = ''
    Reference = ''
    SourceProvider = $SharedSourceProvider
    CopyRoot = $localCopyRoot
    ClonePath = $null
    UsesLocalCopyRoot = [bool]$localCopyRoot
    ValidationError = [string](Get-OptionalObjectPropertyValue -InputObject $initialization -PropertyName 'SharedRepositorySelectionError')
    UpdateKind = 'Unknown'
    PendingUpdate = $false
    UpdateStatus = ''
    UpdateStrategy = ''
    CanFastForward = $false
    IsAhead = $false
    CreatedDuringSetup = $false
    VersionUpdatedDuringSetup = $false
    CreateBackupBeforeUpdate = $false
    BackupChoiceConfirmed = $false
    BackupBranchCreatedDuringSetup = $false
    BackupBranchName = ''
    BackupSourceBranch = ''
    AppliedUpdateRepositoryId = ''
    AppliedUpdateReference = ''
    AppliedUpdateStrategy = ''
}
[void](Set-AzDoSharedRepositoryState `
    -RepositoryState $script:sharedRepositoryState `
    -Initialization $initialization `
    -AccessToken $azDevOpsAccessToken `
    -UpstreamGitSource $upstreamRepo `
    -SharedSourceProvider $SharedSourceProvider `
    -SharedSourceRepository $SharedSourceRepository `
    -SharedSourceRef $SharedSourceRef)
$sharedRepoName = [string]$script:sharedRepositoryState.Name
if ([string]::IsNullOrWhiteSpace($sharedRepoName)) {
    $sharedRepoName = 'ALM4Dataverse'
}
$sharedRepositoryRef = [string]$script:sharedRepositoryState.Ref
$copyRoot = [string]$script:sharedRepositoryState.CopyRoot
$sharedRepoClone = [string]$script:sharedRepositoryState.ClonePath

$sharedRepositoryRefNames = [string[]]@()
if (-not $useGitHubSharedSource -and -not $Dashboard) {
    try {
        $sharedRepositoryRefNames = [string[]]@(Get-AzDoSharedRepositoryRefName -Repository $script:sharedRepositoryState.Repository -AccessToken $azDevOpsAccessToken)
    }
    catch {
        Write-Warning "$($_.Exception.Message) Setup can't check that the selected version exists there."
    }
    $recordedReleaseRef = Resolve-AzDoRecordedReleaseRef -RefNames $sharedRepositoryRefNames -Ref $sharedRepositoryRef
    if ($recordedReleaseRef -cne $sharedRepositoryRef) {
        if ($ApplyConfig) {
            Write-Warning "alm-config.psd1 has ref '$sharedRepositoryRef', which Azure DevOps reads as a branch that doesn't exist. Change it to '$recordedReleaseRef', then apply again."
        }
        else {
            Write-Host "Correcting the shared repository reference from '$sharedRepositoryRef' to the release tag '$recordedReleaseRef'." -ForegroundColor Yellow
            $sharedRepositoryRef = $recordedReleaseRef
            $script:sharedRepositoryState.Ref = $recordedReleaseRef
        }
    }
}

$setupCallerTemplateVersionForRef = if ($mainRepoWorkingRoot) { Get-AlmCallerTemplateVersion -RepositoryRoot $mainRepoWorkingRoot } else { '' }
if (-not $ApplyConfig -and -not $useConfiguredSource -and -not $Dashboard) {
    $versionPreflight = Invoke-SetupVersionPreflight `
        -Ref $sharedRepositoryRef `
        -CallerTemplateVersion $setupCallerTemplateVersionForRef `
        -NonInteractive:([bool]$headlessMode)
    if (-not $versionPreflight.VersionState.Supported -and $versionPreflight.Action -eq 'Keep') {
        throw (Get-AlmUnsupportedVersionMessage -Ref $sharedRepositoryRef)
    }
    if ($versionPreflight.Changed) {
        $versionPreflight.Ref = ConvertTo-AlmSharedVersionRef -Provider azDO -Ref $versionPreflight.Ref
        if (-not $useGitHubSharedSource -and $versionPreflight.Ref -like 'refs/tags/*') {
            Assert-AzDoSharedRepositoryTag -RefNames $sharedRepositoryRefNames -Ref $versionPreflight.Ref -RepositoryName $sharedRepoName
            if ($sharedRepoClone) { Switch-AzDoSharedRepositoryCloneToTag -ClonePath $sharedRepoClone -TagRef $versionPreflight.Ref }
        }
        $sharedRepositoryRef = $versionPreflight.Ref
        $sharedTemplateRef = $versionPreflight.Ref
        $ALM4DataverseRef = $versionPreflight.Ref
        if (-not $useGitHubSharedSource) {
            $documentationRef = $ALM4DataverseRef
        }
        $script:sharedRepositoryState.Ref = $sharedRepositoryRef
        Write-Host "Selected shared repository reference: $sharedRepositoryRef (compatibility profile $($versionPreflight.VersionState.Label))" -ForegroundColor Green
    }
    $script:setupVersionState = $versionPreflight.VersionState
}
else {
    if (-not [string]::IsNullOrWhiteSpace($TargetRef)) {
        $TargetRef = ConvertTo-AlmSharedVersionRef -Provider azDO -Ref $TargetRef
        Assert-AzDoSharedRepositoryTag -RefNames $sharedRepositoryRefNames -Ref $TargetRef -RepositoryName $sharedRepoName
        $sharedRepositoryRef = $TargetRef
        $sharedTemplateRef = $TargetRef
        $ALM4DataverseRef = $TargetRef
        if (-not $useGitHubSharedSource) {
            $documentationRef = $ALM4DataverseRef
        }
        $script:sharedRepositoryState.Ref = $sharedRepositoryRef
        Write-Host "Selected shared repository reference: $sharedRepositoryRef" -ForegroundColor Green
    }
    $setupCallerTemplateVersionForRef = Get-AlmSetupTemplateVersionForRef -RepositoryRoot $mainRepoWorkingRoot -Ref $sharedRepositoryRef
    $script:setupVersionState = Resolve-AlmSetupVersionState -Ref $sharedRepositoryRef -CallerTemplateVersion $setupCallerTemplateVersionForRef
    if (-not [string]::IsNullOrWhiteSpace($TargetRef) -and $TargetRef -match '^[a-fA-F0-9]{40}$') {
        $script:setupVersionState.Warnings = @($script:setupVersionState.Warnings) + "Setup can't check the template version of commit '$TargetRef'. Files are generated with template version $(Get-AlmSharedTemplateVersion), so use setup from the same commit or release."
    }
}

# Guided setup writes generated pipeline files that embed this tool's shared template
# version. A pinned release that uses a different template version would reject those
# files on their first run, so stop before generation instead of writing broken callers.
if (-not $ApplyConfig -and -not $Dashboard) {
    $templateVersionMismatch = Get-AlmSetupTemplateVersionMismatchMessage -VersionState $script:setupVersionState
    if ($templateVersionMismatch) {
        throw $templateVersionMismatch
    }
}

Set-Alm4DataverseDocumentationSource -Repository $documentationRepository -Ref $documentationRef
if ($webMode) {
    Publish-SetupWebIdentity -Reference $documentationRef -Repository $documentationRepository
}

# The comparison runs automatically on entry for existing repositories and after the
# shared repository changes. Selecting the strategy step refreshes it again.
$refreshSharedRepositoryUpdateState = {
    if ($ApplyConfig -or $useConfiguredSource) {
        return
    }

    $script:sharedRepositoryState.Reference = $sharedTemplateRef
    $selectionError = [string]$script:sharedRepositoryState.ValidationError
    $repository = $script:sharedRepositoryState.Repository
    if (-not [string]::IsNullOrWhiteSpace($selectionError) -or $null -eq $repository) {
        $script:sharedRepositoryState.UpdateKind = 'Unavailable'
        $script:sharedRepositoryState.PendingUpdate = $false
        $script:sharedRepositoryState.UpdateStatus = if ([string]::IsNullOrWhiteSpace($selectionError)) {
            'No shared repository is configured.'
        }
        else {
            $selectionError
        }
        $script:sharedRepositoryState.UpdateStrategy = ''
        $script:sharedRepositoryState.CreateBackupBeforeUpdate = $false
        $script:sharedRepositoryState.BackupChoiceConfirmed = $false
        return
    }

    if (
        [bool]$script:sharedRepositoryState.CreatedDuringSetup -and
        [bool]$script:sharedRepositoryState.VersionUpdatedDuringSetup
    ) {
        $script:sharedRepositoryState.UpdateStrategy = 'Seed'
        return
    }

    # Keep facts from an update that Apply already completed when the selected repository
    # and target reference still match; changing either one clears them for a fresh plan.
    $selectedRepositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'Id')
    [void](Update-AzDoSharedRepositoryAppliedUpdateState `
        -RepositoryState $script:sharedRepositoryState `
        -RepositoryId $selectedRepositoryId `
        -Reference $sharedTemplateRef)

    $repositoryRemoteUrl = [string](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'remoteUrl')
    if ([string]::IsNullOrWhiteSpace($repositoryRemoteUrl)) {
        $script:sharedRepositoryState.UpdateKind = 'Error'
        $script:sharedRepositoryState.PendingUpdate = $false
        $script:sharedRepositoryState.UpdateStatus = 'Check failed: Could not determine the shared repository remote URL.'
        $script:sharedRepositoryState.UpdateStrategy = ''
        $script:sharedRepositoryState.CreateBackupBeforeUpdate = $false
        $script:sharedRepositoryState.BackupChoiceConfirmed = $false
        return
    }

    $updateState = Get-AzDoSharedRepositoryUpdateState `
        -ProjectName $selectedProject.Name `
        -RepositoryId ([string](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'Id')) `
        -RepositoryName ([string]$script:sharedRepositoryState.Name) `
        -RepositoryRemoteUrl $repositoryRemoteUrl `
        -UpstreamGitSource $sharedTemplateGitSource `
        -Reference $sharedTemplateRef `
        -AccessToken $azDevOpsAccessToken `
        -ContinueOnError

    $previousStrategy = [string]$script:sharedRepositoryState.UpdateStrategy
    $script:sharedRepositoryState.UpdateKind = [string]$updateState.UpdateKind
    $script:sharedRepositoryState.PendingUpdate = [bool]$updateState.PendingUpdate
    $script:sharedRepositoryState.UpdateStatus = [string]$updateState.UpdateStatus
    $script:sharedRepositoryState.CanFastForward = [bool]$updateState.CanFastForward
    $script:sharedRepositoryState.IsAhead = [bool]$updateState.IsAhead
    if ([bool]$updateState.PendingUpdate) {
        $allowedStrategies = switch ([string]$updateState.UpdateKind) {
            'Seed' { @('Seed', 'LeaveUnchanged') }
            'FastForward' { @('FastForward', 'LeaveUnchanged') }
            'Diverged' { @('Rebase', 'Reset', 'LeaveUnchanged') }
            default { @() }
        }
        $nextStrategy = if (-not [string]::IsNullOrWhiteSpace($previousStrategy) -and $allowedStrategies -contains $previousStrategy) {
            $previousStrategy
        }
        else {
            ''
        }
        $script:sharedRepositoryState.UpdateStrategy = $nextStrategy
        if ($nextStrategy -notin @('Rebase', 'Reset')) {
            $script:sharedRepositoryState.CreateBackupBeforeUpdate = $false
            $script:sharedRepositoryState.BackupChoiceConfirmed = $false
        }
    }
    else {
        $script:sharedRepositoryState.UpdateStrategy = 'None'
        $script:sharedRepositoryState.CreateBackupBeforeUpdate = $false
        $script:sharedRepositoryState.BackupChoiceConfirmed = $false
    }
}
& $refreshSharedRepositoryUpdateState

$initialSetupSteps += [pscustomobject]@{
    Name = 'Select shared repository'
    HelpDocRelativePath = 'docs/usage/shared-repository.md#shared-repository-locations'
    Summary = {
        if ([string]::IsNullOrWhiteSpace([string]$script:sharedRepositoryState.ValidationError)) {
            "$($script:sharedRepositoryState.Name) ($($script:sharedRepositoryState.Ref))"
        }
        else {
            "Unavailable: $($script:sharedRepositoryState.ValidationError)"
        }
    }
    Warning = {
        if ($script:setupVersionState) {
            @($script:setupVersionState.Warnings | ForEach-Object { "Version: $_" })
        }
    }
    Action = {
        if ($ApplyConfig) {
            throw 'The shared repository cannot be changed while applying committed configuration.'
        }

        $updatedInitialization = Initialize-AzDoProjectAndRepository `
            -SharedRepositoryOnly `
            -SelectedProjectForSharedRepository $selectedProject `
            -MainRepoForSharedRepository $mainRepo `
            -MainRepoWorkingTreeForSharedRepository $mainRepoWorkingTree `
            -MainRepoWorkingRootForSharedRepository $mainRepoWorkingRoot `
            -AccessTokenForSharedRepository $azDevOpsAccessToken `
            -PreferredSharedRepositoryName ([string]$script:sharedRepositoryState.Name) `
            -PreferredSharedRepositoryRef ([string]$script:sharedRepositoryState.Ref) `
            -SharedTemplateGitSource $sharedTemplateGitSource `
            -SharedTemplateRef $sharedTemplateRef `
            -SkipSharedRepositoryVersionUpdate
        [void](Set-AzDoSharedRepositoryState `
            -RepositoryState $script:sharedRepositoryState `
            -Initialization $updatedInitialization `
            -AccessToken $azDevOpsAccessToken `
            -UpstreamGitSource $upstreamRepo `
            -SharedSourceProvider $SharedSourceProvider `
            -SharedSourceRepository $SharedSourceRepository `
            -SharedSourceRef $SharedSourceRef)
        Set-Alm4DataverseDocumentationSource -Repository $documentationRepository -Ref $documentationRef
        if ($webMode) {
            Publish-SetupWebIdentity -Reference $documentationRef -Repository $documentationRepository
        }
        & $refreshSharedRepositoryUpdateState
    }
    IsComplete = [string]::IsNullOrWhiteSpace([string]$script:sharedRepositoryState.ValidationError)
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
            Get-AzDoSharedRepositoryUpdateSummary `
                -RepositoryState $script:sharedRepositoryState `
                -Reference $sharedTemplateRef
        }
    }
    Action = {
        if ($ApplyConfig) {
            throw 'The shared repository version cannot be updated while applying committed configuration.'
        }

        # Clear any previous plan before prompting. A Back or Escape during the
        # strategy or backup prompt must leave the step incomplete rather than
        # retaining a stale strategy that was never confirmed.
        $script:sharedRepositoryState.UpdateStrategy = ''
        $script:sharedRepositoryState.CreateBackupBeforeUpdate = $false
        $script:sharedRepositoryState.BackupChoiceConfirmed = $false
        # Preview uses the template source prepared during selection. The chosen strategy
        # and backup branch are recorded here and applied only after Apply is confirmed.
        & $refreshSharedRepositoryUpdateState
        $updateKind = [string]$script:sharedRepositoryState.UpdateKind
        if ($updateKind -in @('Error', 'Unavailable')) {
            Write-Host $script:sharedRepositoryState.UpdateStatus -ForegroundColor Red
            Request-SetupWizardBack
        }

        if (-not [bool]$script:sharedRepositoryState.PendingUpdate) {
            $script:sharedRepositoryState.UpdateStrategy = if ($updateKind -eq 'Seed' -and [bool]$script:sharedRepositoryState.CreatedDuringSetup -and [bool]$script:sharedRepositoryState.VersionUpdatedDuringSetup) { 'Seed' } else { 'None' }
            Write-Host "Shared repository: $($script:sharedRepositoryState.UpdateStatus)" -ForegroundColor Green
            return
        }

        $repositoryName = [string]$script:sharedRepositoryState.Name
        if ([bool]$script:sharedRepositoryState.CreatedDuringSetup -and $updateKind -eq 'Seed') {
            $updateStrategy = 'Seed'
            Write-Host "New shared repository '$repositoryName' was seeded from '$sharedTemplateRef' without an update-strategy prompt." -ForegroundColor Green
        }
        else {
            $menuItems = switch ($updateKind) {
                'Seed' {
                    @(
                        "Seed '$repositoryName' from '$sharedTemplateRef'"
                        "Leave '$repositoryName' empty"
                    )
                }
                'FastForward' {
                    @(
                        "Fast-forward '$repositoryName' to '$sharedTemplateRef'"
                        "Leave '$repositoryName' unchanged"
                    )
                }
                default {
                    @(
                        "Rebase '$repositoryName' onto '$sharedTemplateRef'"
                        "Reset '$repositoryName' to '$sharedTemplateRef' (force push)"
                        "Leave '$repositoryName' unchanged"
                    )
                }
            }
            $strategies = switch ($updateKind) {
                'Seed' { @('Seed', 'LeaveUnchanged') }
                'FastForward' { @('FastForward', 'LeaveUnchanged') }
                default { @('Rebase', 'Reset', 'LeaveUnchanged') }
            }

            $selection = Select-FromMenu `
                -Title "Choose how to update shared repository '$repositoryName'" `
                -Items $menuItems `
                -PromptGuidanceLines @(
                    "The repository differs from the selected ALM4Dataverse version '$sharedTemplateRef'.",
                    'Rebase preserves local commits, reset force-aligns to the selected source ref, and leave keeps the current history.',
                    'The selected update runs when you choose Apply changes.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                -PromptGuidanceRef $ALM4DataverseRef
            if ($null -eq $selection) {
                Request-SetupWizardBack
            }

            $updateStrategy = [string]$strategies[$selection]
        }
        $createBackup = $false
        $backupChoiceConfirmed = $false
        if ($updateStrategy -in @('Rebase', 'Reset')) {
            $repository = $script:sharedRepositoryState.Repository
            $defaultBranchRef = [string](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'defaultBranch')
            $backupSourceBranch = if (-not [string]::IsNullOrWhiteSpace($defaultBranchRef)) {
                ConvertFrom-GitRefToBranchName -Ref $defaultBranchRef
            }
            elseif (-not [string]::IsNullOrWhiteSpace([string]$script:sharedRepositoryState.Ref)) {
                [string]$script:sharedRepositoryState.Ref
            }
            else {
                'main'
            }
            if ([string]::IsNullOrWhiteSpace($backupSourceBranch)) {
                $backupSourceBranch = 'main'
            }
            $createBackup = Confirm-AzDoSharedRepositoryBackup `
                -RepositoryName $repositoryName `
                -DefaultBranch $backupSourceBranch `
                -UpdateStrategy $updateStrategy `
                -DocumentationRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                -DocumentationRef $ALM4DataverseRef
            $backupChoiceConfirmed = $true
        }
        if ($updateStrategy -notin @('None', 'LeaveUnchanged')) {
            # A newly chosen plan replaces any earlier completed update, so the preview
            # must show the new history change instead of a stale Already applied row.
            [void](Update-AzDoSharedRepositoryAppliedUpdateState `
                -RepositoryState $script:sharedRepositoryState `
                -Clear)
        }
        $script:sharedRepositoryState.UpdateStrategy = $updateStrategy
        $script:sharedRepositoryState.CreateBackupBeforeUpdate = $createBackup
        $script:sharedRepositoryState.BackupChoiceConfirmed = $backupChoiceConfirmed

        Set-Alm4DataverseDocumentationSource -Repository $documentationRepository -Ref $documentationRef
        if ($webMode) {
            Publish-SetupWebIdentity -Reference $documentationRef -Repository $documentationRepository
        }

        Write-Host "Shared repository update strategy: $(Get-AzDoSharedRepositoryUpdateSummary -RepositoryState $script:sharedRepositoryState -Reference $sharedTemplateRef)." -ForegroundColor Green
    }
    IsComplete = {
        $ApplyConfig -or $useConfiguredSource -or (
            [string]::IsNullOrWhiteSpace([string]$script:sharedRepositoryState.ValidationError) -and
            [string]$script:sharedRepositoryState.UpdateKind -notin @('Error', 'Unavailable', 'Unknown') -and (
                -not [bool]$script:sharedRepositoryState.PendingUpdate -or
                -not [string]::IsNullOrWhiteSpace([string]$script:sharedRepositoryState.UpdateStrategy)
            )
        )
    }
    IsLocked = {
        [bool](
            $ApplyConfig -or $useConfiguredSource -or (
                $script:sharedRepositoryState.CreatedDuringSetup -and
                $script:sharedRepositoryState.UpdateKind -notin @('Error', 'Unavailable', 'Unknown') -and
                -not $script:sharedRepositoryState.PendingUpdate
            )
        )
    }
}

try {
    Invoke-WithErrorHandling -OperationName "Preparing main repository working tree" -ScriptBlock {
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            Sync-CopyToYourRepoIntoGitRepo `
                -SourceRoot $copyRoot `
                -TargetRoot $mainRepoWorkingRoot `
                -SharedRepositoryName $sharedRepoName `
                -SharedRepositoryRef $sharedRepositoryRef
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
    } -StatusMessage 'Preparing the main repository working tree...' -CaptureOutputInPanel | Out-Null
}
catch {
    $clonePaths = @($sharedRepoClone, [string](Get-OptionalObjectPropertyValue -InputObject $script:sharedRepositoryState -PropertyName 'ClonePath')) |
        Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
        Select-Object -Unique
    foreach ($clonePath in $clonePaths) {
        if (Test-Path -LiteralPath $clonePath) {
            try { Remove-Item -LiteralPath $clonePath -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the shared repository clone; continuing cleanup.' }
        }
    }
    if ($webMode) {
        Show-SetupWebFailure -Title 'Azure DevOps setup failed' -ErrorRecord $_
        Close-SetupWebHost
        return
    }
    throw
}

#endregion

#region Dev Environment and Solutions Selection







#endregion

#region Deployment Environments Selection



















































# Keep publication in the retryable Apply action so a failure returns to the wizard
# with branch choices intact. Earlier branch publications are not rolled back.
$providerOptions = [ordered]@{
    azDOUseAlm4DataverseExtension = [bool]$script:useAlm4DataverseExtension
    InstalledExtensionsDuringSetup = @(
        Get-OptionalObjectPropertyValue -InputObject $script:initialization -PropertyName 'InstalledExtensionsDuringSetup'
    )
    runner = Get-SetupRunnerConfiguration -Configuration $existingConfiguration
}
$preApplyAction = $null
if (-not $ApplyConfig -and -not $useConfiguredSource) {
    # Applying the selected shared-repository update only after the user confirms Apply
    # keeps Preview and cancellation side-effect free for an existing shared repository.
    $preApplyAction = {
        $null = Invoke-AzDoSharedRepositorySetupPreApply `
            -RepositoryState $script:sharedRepositoryState `
            -ProjectName ([string]$selectedProject.Name) `
            -AccessToken $azDevOpsAccessToken `
            -SharedTemplateGitSource $sharedTemplateGitSource `
            -SharedTemplateRef $sharedTemplateRef `
            -UpstreamGitSource $upstreamRepo `
            -SharedSourceProvider $SharedSourceProvider `
            -SharedSourceRepository $SharedSourceRepository `
            -SharedSourceRef $SharedSourceRef
    }
}

try {
    $postApplyAction = $null
    if (-not $ApplyConfig) {
        $postApplyAction = {
            param($setupResult)
            Invoke-AzDoSetupPostApply `
                -SetupResult $setupResult `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepo `
                -SharedRepository $script:sharedRepositoryState.Repository `
                -OrganizationName $orgName
        }
    }

    $azDoSetupResult = Invoke-AzDoBranchAwareSetup `
        -MainRepoWorkingRoot $mainRepoWorkingRoot `
        -MainRepo $mainRepo `
        -SelectedProject $selectedProject `
        -OrganizationName $orgName `
        -TenantId $adoAuthResult.TenantId `
        -DefaultBranch $script:mainRepoBranch `
        -AccessToken $azDevOpsAccessToken `
        -CopyRoot $copyRoot `
        -SharedRepositoryName $sharedRepoName `
        -SharedRepositoryRef $sharedRepositoryRef `
        -UseAlm4DataverseExtension $script:useAlm4DataverseExtension `
        -ALM4DataverseRef $ALM4DataverseRef `
        -ProviderOptions $providerOptions `
        -PrerequisiteSteps $initialSetupSteps `
        -SharedRepositoryState $script:sharedRepositoryState `
        -PostApplyAction $postApplyAction `
        -PreApplyAction $preApplyAction `
        -ApplyConfig:$ApplyConfig `
        -IsNewRepository:$isNewRepository `
        -PreviewOnly:$PreviewOnly `
        -SkipChangeReview:$headlessMode `
        -Commit:$Commit
}
catch {
    if (
        $_.Exception.Message -in @('Setup cancelled before changes were applied.', 'Setup exited without applying changes.') -or
        (Test-IsSetupWizardBackException -Exception $_.Exception)
    ) {
        Write-Host 'Azure DevOps setup exited before applying changes.' -ForegroundColor Yellow
        $actionOutcomeReport = Get-SetupReviewOutcomeReport
        if ($webMode) {
            Show-SetupWebStopScreen `
                -Title 'Azure DevOps setup stopped' `
                -Message 'Setup exited before applying changes. Changes completed during setup are not rolled back.' `
                -ActionOutcomes @($actionOutcomeReport.Items) `
                -OutcomeMessage $actionOutcomeReport.Message
        }
        else {
            Show-SetupActionOutcomeSummary `
                -ActionOutcomes @($actionOutcomeReport.Items) `
                -OutcomeMessage $actionOutcomeReport.Message
        }
        if ($mainRepoWorkingRoot -and (Test-Path -LiteralPath $mainRepoWorkingRoot)) {
            try { Remove-Item -LiteralPath $mainRepoWorkingRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the main repository clone; continuing cleanup.' }
        }
        return
    }
    if ($webMode) {
        Show-SetupWebFailure -Title 'Azure DevOps setup failed' -ErrorRecord $_
        Close-SetupWebHost
        return
    }
    $actionOutcomeReport = Get-SetupReviewOutcomeReport
    Show-SetupActionOutcomeSummary `
        -ActionOutcomes @($actionOutcomeReport.Items) `
        -OutcomeMessage $actionOutcomeReport.Message
    throw
}
finally {
    $clonePaths = @($sharedRepoClone, [string](Get-OptionalObjectPropertyValue -InputObject $script:sharedRepositoryState -PropertyName 'ClonePath')) |
        Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
        Select-Object -Unique
    foreach ($clonePath in $clonePaths) {
        if (Test-Path -LiteralPath $clonePath) {
            try { Remove-Item -LiteralPath $clonePath -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the shared repository clone; continuing cleanup.' }
        }
    }
}

$branchStates = @($azDoSetupResult.BranchStates)
$solutionSourceBranch = $azDoSetupResult.SolutionSourceBranch
$buildValidationEnabled = @($branchStates | Where-Object { $_.BuildValidationEnabled }).Count -gt 0
$enabledBuildBranchStates = @($branchStates | Where-Object { $_.BuildValidationEnabled })
$repoPublishResults = @($azDoSetupResult.PublishResults)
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

#endregion

if ($mainRepoWorkingRoot -and (Test-Path $mainRepoWorkingRoot)) {
    try { Remove-Item -LiteralPath $mainRepoWorkingRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the main repository clone; continuing cleanup.' }
}

if ($PreviewOnly) {
    return
}

Set-Alm4DataverseDocumentationSource -Repository $documentationRepository -Ref $documentationRef
Set-SetupReviewOutcomePublicationResult -PublishResults $repoPublishResults
$actionOutcomeReport = Get-SetupReviewOutcomeReport
Show-SetupCompletionScreen `
    -Heading 'Azure DevOps setup completed successfully!' `
    -AccessLabel 'Open your Azure DevOps project' `
    -AccessUrl "https://dev.azure.com/$orgName/$($selectedProject.Name)/_build" `
    -SummaryValues ([ordered]@{
        'Azure DevOps project'   = $selectedProject.Name
        'Main repository'        = $mainRepo.Name
        'Shared repository'      = $(if ([string]::IsNullOrWhiteSpace([string]$script:sharedRepositoryState.Name)) { $sharedRepoName } else { [string]$script:sharedRepositoryState.Name })
        'Configured branches'    = [string]$branchStates.Count
        'Solution source branch' = $(if ([string]::IsNullOrWhiteSpace($solutionSourceBranch)) { '<none>' } else { $solutionSourceBranch })
        'Publish mode'           = (Get-AzDoPublishSummaryText -PublishResults $repoPublishResults)
        'BUILD validation'       = $(if ($buildValidationEnabled) { 'Enabled' } else { 'Disabled' })
        'BUILD validation environments' = $(if ($enabledBuildBranchStates.Count -gt 0) { @($enabledBuildBranchStates | ForEach-Object { "$($_.BranchName): $($_.BuildValidationEnvironmentName)" }) -join '; ' } else { '<none>' })
        'Configured environments' = [string]$allConfiguredEnvironments.Count
    }) `
    -ActionOutcomes @($actionOutcomeReport.Items) `
    -OutcomeMessage $actionOutcomeReport.Message `
    -NextStepLinks @(Get-SetupFirstReleaseNextStep -PublishResult @($repoPublishResults))
}
catch {
    if ($webMode) {
        Show-SetupWebFailure -Title 'Azure DevOps setup failed' -ErrorRecord $_
    }
    throw
}
finally {
    if ($webMode) {
        Close-SetupWebHost
    }
}
