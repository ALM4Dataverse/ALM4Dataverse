#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Interactively configures ALM4Dataverse GitLab CI projects and environments.
.DESCRIPTION
    Guided setup requires Git and access to manage the selected GitLab project.
    It can create or select an application project, edit the shared project path and
    ref, branches, deployment environments, solutions, deployment strategy, job
    runners and advanced settings, then preview and publish the generated files and
    .gitlab-ci.yml. When you choose to configure environment credentials, it prompts
    for an existing Entra application (client ID and tenant ID), the Dataverse
    environment URL (or Power Platform environment ID) and licensed service account
    for each target, writes environment-scoped GitLab project variables, and can add a
    GitLab federated identity credential when an Azure CLI session can see the
    application. It does not create Entra applications, Dataverse application users or
    Dataverse roles. Changes across GitLab, Entra ID and Dataverse are not rolled back
    together.
    ApplyConfig skips Azure sign-in and requires Git and GitLab project access. It
    reads the selected existing project's committed alm-config.psd1, shows the
    generated file changes for review, and lets you choose a direct commit or a merge
    request, or publish a merge request without prompts when Commit is also specified.
    ApplyConfig does not edit settings or provision GitLab environments, variables or
    other resources.
    Interactive setup opens the guided wizard in a local browser window unless
    NoBrowser is specified. Console forces the console menu, and environments that
    cannot show the browser page fall back to it automatically.
.PARAMETER TenantId
    Azure tenant identifier used as the default when configuring existing Entra
    applications. Ignored when ApplyConfig is specified.
.PARAMETER UseDeviceAuthentication
    Selects device-code sign-in instead of opening a separate sign-in browser when
    setup needs an interactive sign-in.
.PARAMETER ALM4DataverseRef
    Upstream template ref. Releases inject a default; repository development resolves
    the current branch/commit after Git is available, with stable as a fallback.
.PARAMETER Console
    Forces the console menu instead of the browser setup.
.PARAMETER NoBrowser
    Starts browser setup without launching a browser.
.PARAMETER Port
    Optional fixed loopback port for the browser setup. Zero chooses an available port.
.PARAMETER Web
    Deprecated. Setup opens the browser setup by default.
.PARAMETER ApplyConfig
    Read the committed alm-config.psd1 from an existing project, review the generated
    changes and publish them without Azure sign-in or running the configuration editors.
.PARAMETER PreviewOnly
    With ApplyConfig, display the generated change summary without publishing.
.PARAMETER Commit
    With ApplyConfig and RepositoryFullName, publish the generated changes as a
    timestamped merge request without interactive prompts. Requires a token that can
    push branches and open merge requests.
.PARAMETER ConfiguredSharedRepository
    Used by the application launcher with RepositoryFullName and ALM4DataverseRef.
    Keeps the shared source fixed during guided setup and checks it against committed configuration.
.PARAMETER TargetRef
    Supplied by the CLI with ConfiguredSharedRepository for setup --upgrade-to or --pin-to.
    Guided setup writes this shared ref with the generated files at Apply. Not used with ApplyConfig.
.PARAMETER SharedRepository
    Optional group/project path to preselect as the shared source in guided setup.
.PARAMETER SharedRepositoryRef
    Optional branch, tag or commit to preselect for SharedRepository.
.PARAMETER UpstreamRepository
    Optional GitHub upstream repository (owner/repository or github.com URL) for
    SharedRepositoryOnly or CreateSharedRepositoryOnly.
.PARAMETER UpstreamRef
    Optional branch, tag or commit to use as the upstream target.
.PARAMETER SharedRepositoryOnly
    Runs guided setup to assess and update one existing shared project copy without
    an application project.
.PARAMETER CreateSharedRepositoryOnly
    Runs guided setup to create and seed one shared project copy without an
    application project.
.PARAMETER RepositoryFullName
    GitLab group/project path of an existing application project. Supplying it without
    an apply/commit mode targets that project in guided setup and clones it into a
    temporary working tree; no caller checkout is required. Unattended ApplyConfig
    runs also use it.
.PARAMETER NewRepository
    Skips the new/existing project choice for a launcher-selected new target while
    retaining the prompts for the new project's destination details.
.PARAMETER AccessToken
    Optional GitLab access token. When omitted, setup reads GITLAB_TOKEN, GL_TOKEN,
    GITLAB_PAT or the GitLab CLI session.
.PARAMETER GitLabUrl
    Optional GitLab instance base URL. Defaults to ALM_GITLAB_URL, GITLAB_URL,
    CI_SERVER_URL or https://gitlab.com.
.PARAMETER LauncherMode
    Full runs the normal setup wizard. SignIn verifies GitLab authentication and exits.
    ListRepositories reports accessible projects without prompting or starting a wizard.
    CheckPrerequisites reports Git and GitLab CLI availability without starting setup.
.PARAMETER LauncherResultPath
    Required with launcher-only operations. Receives the operation result JSON.
.PARAMETER Dashboard
    PREVIEW: Authenticate, select an existing project, and show its project dashboard.
.PARAMETER DashboardDemo
    PREVIEW: Show a disconnected dashboard example.
.PARAMETER AllowRemoteConnections
    Direct remote HTTP browser access is disabled because it exposes the setup token
    without encryption.
.PARAMETER RemoteAddress
    Retained for compatibility; direct remote browser access is disabled.
.EXAMPLE
    .\setup-gitlab.ps1 -TenantId 'contoso.onmicrosoft.com' -ALM4DataverseRef 'stable'
    Starts interactive setup using the specified tenant and template ref.
.EXAMPLE
    .\setup-gitlab.ps1 -ApplyConfig
    Reviews and publishes the selected existing project's committed alm-config.psd1 changes.
.EXAMPLE
    .\setup-gitlab.ps1 -ApplyConfig -PreviewOnly
    Previews the changes produced by the selected existing project's committed alm-config.psd1.
.EXAMPLE
    .\setup-gitlab.ps1 -ApplyConfig -RepositoryFullName 'group/project' -Commit
    Publishes the generated changes as a merge request without prompts.
.NOTES
    Development loads helper fragments from setup/. Release preparation embeds those
    fragments so the downloaded installer can run without a repository checkout.
#>
[CmdletBinding()]
param(
    [Parameter()][string]$TenantId,
    [Parameter()][switch]$UseDeviceAuthentication,
    [Parameter()][string]$ALM4DataverseRef,
    [Parameter()][switch]$ApplyConfig,
    [Parameter()][switch]$SharedRepositoryOnly,
    [Parameter()][switch]$CreateSharedRepositoryOnly,
    [Parameter()][switch]$Console,
    [Parameter()][switch]$NoBrowser,
    [Parameter()][ValidateRange(0, 65535)][int]$Port = 0,
    [Parameter()][switch]$Web,
    [Parameter()][switch]$PreviewOnly,
    [Parameter()][switch]$Dashboard,
    [Parameter()][switch]$DashboardDemo,
    [Parameter()][switch]$AllowRemoteConnections,
    [Parameter()][string]$RemoteAddress,
    [Parameter()][switch]$Commit,
    [Parameter()][string]$AccessToken,
    [Parameter()][string]$GitLabUrl,
    [Parameter()][string]$RepositoryFullName,
    [Parameter()][switch]$NewRepository,
    [Parameter()][string]$ConfiguredSharedRepository,
    [Parameter()][string]$TargetRef,
    [Parameter()][string]$SharedRepository,
    [Parameter()][string]$SharedRepositoryRef,
    [Parameter()][string]$UpstreamRepository,
    [Parameter()][string]$UpstreamRef,
    [Parameter()][ValidateSet('Full', 'SignIn', 'ListRepositories', 'CheckPrerequisites')][string]$LauncherMode = 'Full',
    [Parameter()][string]$LauncherResultPath
)

$script:SetupUseDeviceAuthentication = [bool]$UseDeviceAuthentication
$useConfiguredSource = -not [string]::IsNullOrWhiteSpace($ConfiguredSharedRepository)
$usePreferredSharedSource = -not [string]::IsNullOrWhiteSpace($SharedRepository)
if ($usePreferredSharedSource -and $SharedRepository -notmatch '^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$') {
    throw 'SharedRepository must be a GitLab group/project path, including nested groups.'
}
if ($useConfiguredSource -and (-not $RepositoryFullName -or -not $ALM4DataverseRef -or $Commit)) {
    throw 'ConfiguredSharedRepository requires RepositoryFullName and ALM4DataverseRef and cannot be used with Commit.'
}
if (-not [string]::IsNullOrWhiteSpace($TargetRef) -and (-not $useConfiguredSource -or $ApplyConfig)) {
    throw 'TargetRef requires ConfiguredSharedRepository and cannot be used with ApplyConfig.'
}
if (-not [string]::IsNullOrWhiteSpace($TargetRef) -and (
        $TargetRef.Length -gt 200 -or
        $TargetRef -notmatch '^[A-Za-z0-9][A-Za-z0-9._/+-]*$' -or
        $TargetRef.Contains('..') -or
        $TargetRef.Contains('@{') -or
        $TargetRef.EndsWith('/') -or
        $TargetRef.EndsWith('.')
    )) {
    throw 'TargetRef must be a valid branch, tag or commit.'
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
if (-not $ALM4DataverseRef) {
    $injectedRef = '__ALM4DATAVERSE_REF__'
    if ($injectedRef -like '__*') {
        $resolveDevRefAfterGitIsAvailable = $true
        Write-Host "Development mode: Will resolve ALM4DataverseRef from current branch/commit after Git is available (fallback: 'stable')." -ForegroundColor Yellow
        $ALM4DataverseRef = 'stable'
    }
    else {
        $ALM4DataverseRef = $injectedRef
    }
}

$script:SetupDefaultHelpDocRelativePath = 'docs/setup/automated-setup.md'

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ($PreviewOnly -and -not $ApplyConfig) { throw 'PreviewOnly requires ApplyConfig.' }
if ($Commit -and -not $ApplyConfig) { throw 'Commit requires ApplyConfig.' }
if ($Commit -and $PreviewOnly) { throw 'Commit cannot be combined with PreviewOnly.' }
if ($Web -and ($Commit -or $PreviewOnly)) { throw 'Web requires interactive setup and cannot be combined with Commit or PreviewOnly.' }
if ($Console -and $Web) { throw 'Console cannot be combined with the deprecated Web switch.' }
if ($Commit -and [string]::IsNullOrWhiteSpace($RepositoryFullName)) { throw 'Commit requires RepositoryFullName so the project can be resolved without prompts.' }

$launcherOperation = $LauncherMode -ne 'Full'
if ($launcherOperation -and [string]::IsNullOrWhiteSpace($LauncherResultPath)) { throw 'Launcher operations require LauncherResultPath.' }
if ($launcherOperation -and ($ApplyConfig -or $Commit -or $PreviewOnly -or $useConfiguredSource -or $usePreferredSharedSource)) {
    throw 'Launcher operations cannot be combined with ApplyConfig, Commit, PreviewOnly, ConfiguredSharedRepository or SharedRepository.'
}
$guidedExistingRepository = (
    -not [string]::IsNullOrWhiteSpace($RepositoryFullName) -and
    -not $ApplyConfig -and -not $Commit -and -not $PreviewOnly -and -not $useConfiguredSource
)
if ($NewRepository -and (
        $launcherOperation -or $ApplyConfig -or $Commit -or $PreviewOnly -or
        $Dashboard -or $DashboardDemo -or $useConfiguredSource -or $guidedExistingRepository
    )) {
    throw 'NewRepository can only be used for full guided setup without an existing project target.'
}
if ($guidedExistingRepository -and $RepositoryFullName -notmatch '^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$') {
    throw 'RepositoryFullName must use group/project format, including nested groups.'
}
if ($SharedRepositoryOnly -and (
        $CreateSharedRepositoryOnly -or $launcherOperation -or $ApplyConfig -or $Commit -or $PreviewOnly -or
        $Dashboard -or $DashboardDemo -or $NewRepository -or $useConfiguredSource -or $guidedExistingRepository
    )) {
    throw 'SharedRepositoryOnly cannot be combined with CreateSharedRepositoryOnly, ApplyConfig, Commit, PreviewOnly, Dashboard, NewRepository, ConfiguredSharedRepository or an application project target.'
}
if ($CreateSharedRepositoryOnly -and (
        $SharedRepositoryOnly -or $launcherOperation -or $ApplyConfig -or $Commit -or $PreviewOnly -or
        $Dashboard -or $DashboardDemo -or $NewRepository -or $useConfiguredSource -or $guidedExistingRepository
    )) {
    throw 'CreateSharedRepositoryOnly cannot be combined with SharedRepositoryOnly, ApplyConfig, Commit, PreviewOnly, Dashboard, NewRepository, ConfiguredSharedRepository or an application project target.'
}

$headlessMode = ($Commit -or $PreviewOnly) -and $ApplyConfig -and -not [string]::IsNullOrWhiteSpace($RepositoryFullName)

$script:SetupRepositoryRoot = if ($PSScriptRoot) { $PSScriptRoot } else { $null }
$setupCommonPath = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot 'setup/setup-common.ps1' } else { $null }
if ($setupCommonPath -and (Test-Path -LiteralPath $setupCommonPath)) {
    . $setupCommonPath
}
else {
    __SETUP_COMMON_LIB__
}

$setupGitLabBootstrapPath = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot 'setup/setup-gitlab-bootstrap.ps1' } else { $null }
if ($setupGitLabBootstrapPath -and (Test-Path -LiteralPath $setupGitLabBootstrapPath)) {
    . $setupGitLabBootstrapPath
}
else {
    __SETUP_GITLAB_BOOTSTRAP_LIB__
}

$setupGitLabPath = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot 'setup/gitlab/repository-api.ps1' } else { $null }
if ($setupGitLabPath -and (Test-Path -LiteralPath $setupGitLabPath)) {
    foreach ($relativePath in @('setup/gitlab/repository-api.ps1', 'setup/gitlab/pipeline-generation.ps1', 'setup/gitlab/branch-aware-setup.ps1', 'setup/gitlab/dashboard.ps1')) {
        . (Join-Path $script:SetupRepositoryRoot $relativePath)
    }
}
else {
    __SETUP_GITLAB_LIB__
}

if (-not [string]::IsNullOrWhiteSpace($GitLabUrl)) { $env:ALM_GITLAB_URL = $GitLabUrl.TrimEnd('/') }
if (-not [string]::IsNullOrWhiteSpace($AccessToken)) { $env:GITLAB_TOKEN = $AccessToken.Trim() }

if ($LauncherMode -eq 'CheckPrerequisites') {
    $result = Get-SetupLauncherPrerequisite -Provider gitlab
    Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
    return
}
if ($LauncherMode -eq 'SignIn') {
    $token = Get-GitLabToken -Optional
    $signedIn = -not [string]::IsNullOrWhiteSpace($token)
    $account = ''
    if ($signedIn) {
        try { $account = [string](Get-OptionalObjectPropertyValue -InputObject (Get-GitLabCurrentUser) -PropertyName 'username') } catch { $account = '' }
    }
    $result = New-SetupLauncherOperationResult -Operation SignIn -Provider gitlab -SignedIn:$signedIn -Account $account -ErrorMessage $(if ($signedIn) { '' } else { 'Set GITLAB_TOKEN or run glab auth login.' })
    Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
    return
}
if ($LauncherMode -eq 'ListRepositories') {
    $token = Get-GitLabToken -Optional
    if ([string]::IsNullOrWhiteSpace($token)) {
        $result = New-SetupLauncherOperationResult -Operation ListRepositories -Provider gitlab -SignedIn:$false
        Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
        return
    }
    $account = ''
    try { $account = [string](Get-OptionalObjectPropertyValue -InputObject (Get-GitLabCurrentUser) -PropertyName 'username') } catch { $account = '' }
    $repositories = @(Get-GitLabAccessibleRepository | ForEach-Object {
            [ordered]@{ id = $_.pathWithNamespace; name = $_.pathWithNamespace; organization = ($_.pathWithNamespace -split '/')[0]; project = ''; repository = $_.name; defaultBranch = $_.defaultBranch; webUrl = $_.webUrl }
        })
    $result = New-SetupLauncherOperationResult -Operation ListRepositories -Provider gitlab -SignedIn:$true -Account $account -Repositories $repositories
    Write-SetupLauncherOperationResult -Path $LauncherResultPath -Payload $result
    return
}

$interfaceSelection = Resolve-SetupInterfaceMode -Console:$Console -Web:$Web -Unattended:$headlessMode
$webMode = $interfaceSelection.Mode -eq 'Web'
if ($Web) { Write-Host 'The -Web switch is deprecated. Setup opens the browser by default; use -Console to force the console menu.' -ForegroundColor Yellow }
if (-not $webMode -and -not [string]::IsNullOrWhiteSpace($interfaceSelection.Reason)) { Write-Host $interfaceSelection.Reason -ForegroundColor Yellow }

if ($webMode) {
    try {
        Initialize-SetupWebHost -Provider 'GitLab' -ProductVersion 'Development' -Title 'GitLab CI setup' -Reference $ALM4DataverseRef -DefaultHelpDocRelativePath $script:SetupDefaultHelpDocRelativePath -NoBrowser:$NoBrowser -Port $Port -BrowserAccess $interfaceSelection.BrowserAccess -AllowRemoteConnections:$AllowRemoteConnections -RemoteAddress $RemoteAddress | Out-Null
    }
    catch {
        $webMode = $false
        Write-Warning "The browser setup could not start: $($_.Exception.Message) Continuing in the console; use -Console to choose it deliberately."
        Close-SetupWebHost
    }
}

if ($DashboardDemo) {
    try {
        $demoRefresh = { Get-SetupDashboardDemoSnapshot }
        if ($webMode) { Invoke-SetupDashboardWeb -Refresh $demoRefresh -Title 'PREVIEW: Demo Contoso-ALM dashboard' }
        else { Invoke-SetupDashboardConsole -Refresh $demoRefresh -Title 'PREVIEW: Demo Contoso-ALM dashboard' }
    }
    finally { Close-SetupWebHost }
    return
}

try {
    Write-Section -Message 'Initialising setup'
    $TempModuleRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'ALM4Dataverse\Modules'
    New-DirectoryIfMissing -Path $TempModuleRoot
    $delim = Get-ModulePathDelimiter
    if (-not ($env:PSModulePath -split [Regex]::Escape($delim) | Where-Object { $_ -eq $TempModuleRoot })) {
        $env:PSModulePath = "$TempModuleRoot$delim$env:PSModulePath"
    }
    $script:ALM4DataverseVersion = '__ALM4DATAVERSE_VERSION__'
    if ($script:ALM4DataverseVersion -like '__*') { $script:ALM4DataverseVersion = if ($useConfiguredSource) { 'Configured source' } else { 'Development' } }
    if ($webMode) { Publish-SetupWebIdentity -ProductVersion $script:ALM4DataverseVersion -Reference $ALM4DataverseRef }

    $rnwoodDataverseVersion = '__RNWOOD_DATAVERSE_VERSION__'
    if ($rnwoodDataverseVersion -like '__*') {
        $configPath = Join-Path $PSScriptRoot 'alm-config-defaults.psd1'
        if (Test-Path $configPath) {
            $config = Import-PowerShellDataFile -Path $configPath
            $rnwoodDataverseVersion = $config.scriptDependencies.'Rnwood.Dataverse.Data.PowerShell'
        }
        else { throw "This script appears to be running in development mode but alm-config-defaults.psd1 was not found at $configPath." }
    }
    $upstreamRepo = '__UPSTREAM_REPO__'
    if ($upstreamRepo -like '__*') {
        $upstreamRepo = if ($PSScriptRoot) { $PSScriptRoot } else { 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' }
    }
    $requiredModules = @{ 'Rnwood.Dataverse.Data.PowerShell' = $rnwoodDataverseVersion }
    foreach ($modName in $requiredModules.Keys) {
        $version = $requiredModules[$modName]
        if (-not (Get-Module -ListAvailable -Name $modName | Where-Object { $_.Version -eq [version]$version })) {
            Install-Module -Name $modName -RequiredVersion $version -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
        }
        Import-Module -Name $modName -RequiredVersion $version -Force -ErrorAction Stop
    }

    $gitBinDir = Install-PortableGit -Destination $TempModuleRoot
    if ($gitBinDir -and ($env:PATH -split [Regex]::Escape([System.IO.Path]::PathSeparator)) -notcontains $gitBinDir) {
        $env:PATH = "$gitBinDir$([System.IO.Path]::PathSeparator)$env:PATH"
    }
    if ($resolveDevRefAfterGitIsAvailable) {
        $gitBranch = (& git rev-parse --abbrev-ref HEAD 2>$null)
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($gitBranch) -and $gitBranch -ne 'HEAD') {
            $ALM4DataverseRef = $gitBranch.Trim()
        }
    }

    $copyRoot = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot 'copy-to-your-repo' } else { $null }
    if (-not $copyRoot -or -not (Test-Path -LiteralPath $copyRoot)) {
        $upstreamClone = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-Templates-" + [guid]::NewGuid().ToString('n'))
        & git clone --depth 1 --branch $ALM4DataverseRef $upstreamRepo $upstreamClone 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Failed to clone ALM4Dataverse templates.' }
        $copyRoot = Join-Path $upstreamClone 'copy-to-your-repo'
    }

    $token = Get-GitLabToken
    if ([string]::IsNullOrWhiteSpace($token)) { throw 'A GitLab access token is required.' }

    if ($ApplyConfig) {
        $projectPath = $RepositoryFullName
        if ([string]::IsNullOrWhiteSpace($projectPath)) {
            $projects = @(Get-GitLabAccessibleRepository)
            if ($projects.Count -eq 0) { throw 'No accessible GitLab projects were found.' }
            $selection = Read-GitLabProjectSelection -Projects $projects -Title 'Select the GitLab project to apply configuration to' -HelpRef $ALM4DataverseRef
            if ($null -eq $selection -or $selection -ge $projects.Count) { throw 'No GitLab project selected.' }
            $projectPath = $projects[$selection].pathWithNamespace
        }
        $project = Get-GitLabProject -ProjectPath $projectPath
        $defaultBranch = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'default_branch')
        if ([string]::IsNullOrWhiteSpace($defaultBranch)) { $defaultBranch = 'main' }
        $cloneRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4dataverse-gitlab-apply-" + [guid]::NewGuid().ToString('n'))
        try {
            Invoke-GitLabClone -ProjectPath $projectPath -Destination $cloneRoot -Ref $defaultBranch
            $result = Invoke-GitLabApplyConfig -ProjectPath $projectPath -CloneRoot $cloneRoot -CopyRoot $copyRoot -DefaultBranch $defaultBranch -PreviewOnly:$PreviewOnly -Commit:$Commit
            Write-Host $result.Message -ForegroundColor Green
        }
        finally {
            if (Test-Path -LiteralPath $cloneRoot) { Remove-Item -LiteralPath $cloneRoot -Recurse -Force -ErrorAction SilentlyContinue }
        }
        return
    }

    if ($Dashboard) {
        $projectPath = $RepositoryFullName
        if ([string]::IsNullOrWhiteSpace($projectPath)) {
            $projects = @(Get-GitLabAccessibleRepository)
            if ($projects.Count -eq 0) { throw 'No accessible GitLab projects were found.' }
            $selection = Read-GitLabProjectSelection -Projects $projects -Title 'Select the GitLab project to inspect' -HelpRef $ALM4DataverseRef
            if ($null -eq $selection -or $selection -ge $projects.Count) { throw 'No GitLab project selected.' }
            $projectPath = $projects[$selection].pathWithNamespace
        }
        $project = Get-GitLabProject -ProjectPath $projectPath
        $defaultBranch = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'default_branch')
        if ([string]::IsNullOrWhiteSpace($defaultBranch)) { $defaultBranch = 'main' }
        $cloneRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4dataverse-gitlab-dashboard-" + [guid]::NewGuid().ToString('n'))
        try {
            Invoke-GitLabClone -ProjectPath $projectPath -Destination $cloneRoot -Ref $defaultBranch
            $refresh = { Get-GitLabDashboardSnapshot -ProjectPath $projectPath -RepositoryRoot $cloneRoot }
            if ($webMode) { Invoke-SetupDashboardWeb -Refresh $refresh -Title "GitLab project $projectPath" }
            else { Invoke-SetupDashboardConsole -Refresh $refresh -Title "GitLab project $projectPath" }
        }
        finally {
            if (Test-Path -LiteralPath $cloneRoot) { Remove-Item -LiteralPath $cloneRoot -Recurse -Force -ErrorAction SilentlyContinue }
        }
        return
    }

    if ($SharedRepositoryOnly -or $CreateSharedRepositoryOnly) {
        $sharedPath = if ($SharedRepository) { $SharedRepository } else { Read-TextWithDefault -Prompt 'Shared GitLab project path (group/project)' -DefaultValue 'ALM4Dataverse/ALM4Dataverse' }
        $sharedRef = if ($SharedRepositoryRef) { $SharedRepositoryRef } else { 'main' }
        $existing = Get-GitLabProject -ProjectPath $sharedPath -AllowNotFound
        if ($CreateSharedRepositoryOnly) {
            if ($null -ne $existing) { throw "GitLab project '$sharedPath' already exists." }
            $null = New-GitLabProject -ProjectPath $sharedPath -Visibility 'private'
            $upstreamName = if ($UpstreamRepository) { $UpstreamRepository } else { 'ALM4Dataverse/ALM4Dataverse' }
            $upstreamName = $upstreamName -replace '^https?://github\.com/', '' -replace '\.git$', ''
            $upstreamRef = if ($UpstreamRef) { $UpstreamRef } else { 'stable' }
            $seedRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4dataverse-gitlab-seed-" + [guid]::NewGuid().ToString('n'))
            try {
                & git clone --depth 1 --branch $upstreamRef "https://github.com/$upstreamName.git" $seedRoot 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "Could not clone upstream '$upstreamName' at '$upstreamRef'." }
                $targetUrl = "$(Get-GitLabBaseUrl)/$sharedPath.git"
                $null = & git -C $seedRoot remote add gitlab $targetUrl 2>&1
                Set-GitLabCloneCredential -RepositoryPath $seedRoot
                $null = & git -C $seedRoot push --quiet gitlab "HEAD:refs/heads/$sharedRef" 2>&1
                if ($LASTEXITCODE -ne 0) { throw "Could not seed shared project '$sharedPath' branch '$sharedRef'." }
            }
            finally {
                if (Test-Path -LiteralPath $seedRoot) { Remove-Item -LiteralPath $seedRoot -Recurse -Force -ErrorAction SilentlyContinue }
            }
            Write-Host "Created and seeded shared GitLab project '$sharedPath' branch '$sharedRef'." -ForegroundColor Green
            return
        }
        if ($null -eq $existing) { throw "Shared GitLab project '$sharedPath' was not found." }
        Write-Host "Shared GitLab project '$sharedPath' is available at ref '$sharedRef'." -ForegroundColor Green
        return
    }

    $projectPath = $RepositoryFullName
    $createNewProject = [bool]$NewRepository
    if (-not $createNewProject -and [string]::IsNullOrWhiteSpace($projectPath)) {
        $projects = @(Get-GitLabAccessibleRepository)
        $selection = Read-GitLabProjectSelection -Projects $projects -Title 'Select the GitLab project for this application' -IncludeCreateNew -HelpRef $ALM4DataverseRef
        if ($null -eq $selection) { throw 'No GitLab project selected.' }
        if ($selection -ge $projects.Count) {
            $createNewProject = $true
        }
        else {
            $projectPath = $projects[$selection].pathWithNamespace
        }
    }
    if ($createNewProject) {
        $projectPath = Read-TextWithDefault -Prompt 'New GitLab project path (group/project)' -DefaultValue ''
        $visibilityIndex = Read-GitLabVisibilitySelection -HelpRef $ALM4DataverseRef
        $visibility = if ($visibilityIndex -eq 2) { 'public' } elseif ($visibilityIndex -eq 1) { 'internal' } else { 'private' }
        $null = New-GitLabProject -ProjectPath $projectPath -Visibility $visibility -InitializeWithReadme
    }
    $project = Get-GitLabProject -ProjectPath $projectPath
    $defaultBranch = [string](Get-OptionalObjectPropertyValue -InputObject $project -PropertyName 'default_branch')
    if ([string]::IsNullOrWhiteSpace($defaultBranch)) { $defaultBranch = 'main' }
    $cloneRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4dataverse-gitlab-setup-" + [guid]::NewGuid().ToString('n'))
    try {
        try {
            Invoke-GitLabClone -ProjectPath $projectPath -Destination $cloneRoot -Ref $defaultBranch
        }
        catch {
            if (Test-Path -LiteralPath $cloneRoot) { Remove-Item -LiteralPath $cloneRoot -Recurse -Force -ErrorAction SilentlyContinue }
            $null = New-Item -ItemType Directory -Path $cloneRoot -Force
            $null = & git init --quiet $cloneRoot 2>&1
            $null = & git -C $cloneRoot remote add origin "$(Get-GitLabBaseUrl)/$projectPath.git" 2>&1
            Set-GitLabCloneCredential -RepositoryPath $cloneRoot
            $null = & git -C $cloneRoot symbolic-ref HEAD "refs/heads/$defaultBranch" 2>&1
        }
        $sharedRepo = if ($ConfiguredSharedRepository) { $ConfiguredSharedRepository } elseif ($SharedRepository) { $SharedRepository } else { 'ALM4Dataverse/ALM4Dataverse' }
        $sharedRef = if (-not [string]::IsNullOrWhiteSpace($TargetRef)) { $TargetRef } elseif ($SharedRepositoryRef) { $SharedRepositoryRef } else { $ALM4DataverseRef }
        $setupCallerTemplateVersion = Get-AlmCallerTemplateVersion -RepositoryRoot $cloneRoot
        if (-not [string]::IsNullOrWhiteSpace($TargetRef)) {
            $targetVersionState = Resolve-AlmSetupVersionState -Ref $TargetRef -CallerTemplateVersion $setupCallerTemplateVersion -RequiredCapability 'gitlab'
            if (-not $targetVersionState.Supported) {
                throw "ALM4Dataverse '$TargetRef' cannot generate GitLab CI pipelines. Use a supported GitLab-capable release or the moving shared branch, then retry setup."
            }
            if ($TargetRef -match '^[a-fA-F0-9]{40}$') {
                $targetVersionState.Warnings = @($targetVersionState.Warnings) + "Setup can't check the template version of commit '$TargetRef'. Files are generated with template version $(Get-AlmSharedTemplateVersion), so use setup from the same commit or release."
            }
            $targetTemplateMismatch = Get-AlmSetupTemplateVersionMismatchMessage -VersionState $targetVersionState
            if ($targetTemplateMismatch) { throw $targetTemplateMismatch }
        }
        elseif (-not $useConfiguredSource) {
            $versionPreflight = Invoke-SetupVersionPreflight `
                -Ref $sharedRef `
                -CallerTemplateVersion $setupCallerTemplateVersion `
                -RequiredCapability 'gitlab' `
                -NonInteractive:([bool]$headlessMode)
            if (-not $versionPreflight.VersionState.Supported -and $versionPreflight.Action -eq 'Keep') {
                throw "ALM4Dataverse '$sharedRef' cannot generate GitLab CI pipelines. $(Get-AlmUnsupportedVersionMessage -Ref $sharedRef)"
            }
            if ($versionPreflight.Changed) {
                $sharedRef = [string]$versionPreflight.Ref
                Write-Host "Selected shared GitLab reference: $sharedRef (compatibility profile $($versionPreflight.VersionState.Label))" -ForegroundColor Green
            }
            $preflightTemplateMismatch = Get-AlmSetupTemplateVersionMismatchMessage -VersionState $versionPreflight.VersionState
            if ($preflightTemplateMismatch) { throw $preflightTemplateMismatch }
        }
        else {
            $versionState = Resolve-AlmSetupVersionState -Ref $sharedRef -CallerTemplateVersion $setupCallerTemplateVersion -RequiredCapability 'gitlab'
            if (-not $versionState.Supported) {
                throw "ALM4Dataverse '$sharedRef' cannot generate GitLab CI pipelines. Use a supported GitLab-capable release or the moving shared branch, then retry setup."
            }
            $versionTemplateMismatch = Get-AlmSetupTemplateVersionMismatchMessage -VersionState $versionState
            if ($versionTemplateMismatch) { throw $versionTemplateMismatch }
        }
        $overrideSharedSource = $useConfiguredSource -or $usePreferredSharedSource -or -not [string]::IsNullOrWhiteSpace($TargetRef)
        Invoke-GitLabGuidedSetup -ProjectPath $projectPath -CloneRoot $cloneRoot -CopyRoot $copyRoot -DefaultBranch $defaultBranch -TenantId $TenantId -SharedRepository $sharedRepo -SharedRef $sharedRef -PreviewOnly:$PreviewOnly -OverrideSharedSource:$overrideSharedSource
    }
    finally {
        if (Test-Path -LiteralPath $cloneRoot) { Remove-Item -LiteralPath $cloneRoot -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
catch {
    if ($webMode) { Show-SetupWebFailure -Title 'GitLab setup failed' -ErrorRecord $_ }
    throw
}
finally {
    if ($webMode) { Close-SetupWebHost }
}
