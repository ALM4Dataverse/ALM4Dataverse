<#
.SYNOPSIS
    Captures the current setup helper screens as PNGs.
.PARAMETER Scene
    Captures one named scene instead of the full screenshot set.
.PARAMETER ListScenes
    Lists available scene names without loading capture dependencies.
.PARAMETER Console
    Captures the console setup UI in a terminal instead of the browser setup. The
    browser capture is the default because setup opens it by default. Console images
    default to docs/setup/screenshots/console so they cannot overwrite browser images.
.PARAMETER FullHeight
    Console only. Measures every scene at a tall terminal and recaptures it at the
    height needed to render all content and the prompt status bar.
.PARAMETER OutputDirectory
    Writes images to this directory instead of the provider default. Relative paths
    resolve from the repository root.
.DESCRIPTION
    Runs the real setup helper functions and captures the rendered browser setup
    under docs/setup/screenshots. Each scene starts the real loopback setup host with
    the helper calls that produce the documented prompt, and a pinned Playwright
    Chromium renders it. The tool downloads its pinned NuGet packages and Playwright
    browser on first use. It requires PowerShell 7.6 or newer on .NET 10 or newer,
    Node.js with npm, and a platform monospaced font: Consolas on Windows,
    Noto Sans Mono on Linux, or Menlo on macOS. Console captures keep the PTY-backed
    Terminal.Avalonia path and need no Node.js.
.NOTES
    Provider API calls are stubbed and all displayed values are reserved examples.
    No GitHub, Azure DevOps, Entra ID, or Dataverse resources are accessed.
#>
[CmdletBinding()]
param(
    [Parameter()][string]$Scene,
    [Parameter()][switch]$ListScenes,
    [Parameter()][switch]$Console,
    [Parameter()][switch]$FullHeight,
    [Parameter()][string]$OutputDirectory
)

if ($FullHeight -and -not $Console) {
    throw '-FullHeight captures the console UI and requires -Console.'
}

$script:CaptureTerminalWidth = 1600
$script:CaptureTerminalColumns = 100
$script:CaptureTerminalFontSize = 20
# Terminal.Avalonia renders a 20px font on roughly 28px rows. The capture window
# sizes explicitly so full-height captures can fit every row without scrolling.
$script:CaptureTerminalLineHeight = [int][Math]::Ceiling($script:CaptureTerminalFontSize * 1.4)
$script:CaptureConsolePreflightRows = 300
$script:CaptureConsoleHeightMarginRows = 5
$script:CaptureScreenshotRelativePath = 'docs/setup/screenshots'
$script:CaptureConsoleScreenshotRelativePath = 'docs/setup/screenshots/console'
$script:CaptureWebPlaywrightVersion = '1.66.1'
$script:CaptureWebDriverFileName = 'SetupCaptureWebDriver.cjs'
$script:CaptureWebViewportWidth = 1120
$script:CaptureWebViewportHeight = 720
$script:CaptureWebDeviceScaleFactor = 1.5
$script:CaptureWebPromptWaitTimeoutMs = 30000

function Get-CapturePlatformName {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][string]$Platform)

    if (-not [string]::IsNullOrWhiteSpace($Platform)) {
        return $Platform
    }

    if ($IsWindows) {
        return 'Windows'
    }
    if ($IsMacOS) {
        return 'macOS'
    }
    if ($IsLinux) {
        return 'Linux'
    }

    throw 'The screenshot capture tool supports Windows, macOS, and Linux only.'
}

function Get-CaptureFontFamily {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][string]$Platform)

    switch (Get-CapturePlatformName -Platform $Platform) {
        'Windows' { return 'Consolas' }
        'macOS' { return 'Menlo' }
        'Linux' { return 'Noto Sans Mono' }
        default { throw "No monospaced capture font is configured for '$Platform'." }
    }
}

function Get-CaptureArchitecture {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][string]$Architecture)

    if (-not [string]::IsNullOrWhiteSpace($Architecture)) {
        return $Architecture.ToLowerInvariant()
    }

    return [System.Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture.ToString().ToLowerInvariant()
}

function Get-CapturePackageSpecification {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][string]$Platform)

    $platformName = Get-CapturePlatformName -Platform $Platform
    $packages = [System.Collections.Generic.List[object]]::new()
    foreach ($package in @(
        @{ Id = 'Avalonia'; Version = '12.2.2' },
        @{ Id = 'Avalonia.Fonts.Inter'; Version = '12.2.2' },
        @{ Id = 'Avalonia.HarfBuzz'; Version = '12.2.2' },
        @{ Id = 'Avalonia.Headless'; Version = '12.2.2' },
        @{ Id = 'Avalonia.Remote.Protocol'; Version = '12.2.2' },
        @{ Id = 'Avalonia.Skia'; Version = '12.2.2' },
        @{ Id = 'HarfBuzzSharp'; Version = '8.3.1.3' },
        @{ Id = 'MicroCom.Runtime'; Version = '0.11.7' },
        @{ Id = 'SkiaSharp'; Version = '3.119.4' },
        @{ Id = 'Terminal.Avalonia'; Version = '0.4.7' },
        @{ Id = 'Terminal.Emulation'; Version = '0.4.7' },
        @{ Id = 'Terminal.Pty'; Version = '0.4.7' }
    )) {
        $packages.Add([pscustomobject]@{
            Id      = $package.Id
            Version = $package.Version
            Kind    = 'Managed'
        })
    }

    $nativeAssetPlatform = switch ($platformName) {
        'Windows' { 'Win32' }
        'macOS' { 'macOS' }
        'Linux' { 'Linux' }
        default { throw "No native package set is configured for '$platformName'." }
    }
    $packages.Add([pscustomobject]@{
        Id      = "HarfBuzzSharp.NativeAssets.$nativeAssetPlatform"
        Version = '8.3.1.3'
        Kind    = 'Native'
    })
    $packages.Add([pscustomobject]@{
        Id      = "SkiaSharp.NativeAssets.$nativeAssetPlatform"
        Version = '3.119.4'
        Kind    = 'Native'
    })

    return $packages.ToArray()
}

function Get-CaptureScene {
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

    $enter = "`r"
    $arrowDown = "$([char]27)[B"
    $scenes = @(
        [pscustomobject]@{
            Name = 'setup-mode-choice'
            Provider = 'common'
            ExpectedText = 'Update a shared repository only'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'shared-repository-only-create-menu'
            Provider = 'common'
            ExpectedText = 'Configure new shared repository'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'shared-repository-only-create-completion'
            Provider = 'common'
            ExpectedText = 'No application repository was changed'
            Rows = 44
            Interactions = @()
            WebWaitText = 'Configure an existing repository'
        },
        [pscustomobject]@{
            Name = 'shared-repository-only-menu'
            Provider = 'common'
            ExpectedText = 'Assess shared repository update'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'shared-repository-only-completion'
            Provider = 'common'
            ExpectedText = 'run APPLY-CONFIG'
            Rows = 44
            Interactions = @()
            WebWaitText = 'After this update'
        },
        [pscustomobject]@{
            Name = 'setup-completion'
            Provider = 'common'
            ExpectedText = 'Agree how your team will work'
            Rows = 60
            HasPromptHelp = $false
            Interactions = @()
            WebWaitText = 'Agree how your team will work'
        },
        [pscustomobject]@{
            Name = 'shared-upstream-repository-prompt'
            Provider = 'common'
            ExpectedText = 'Upstream GitHub repository (owner/repository)'
            Rows = 32
            Interactions = @()
            WebWaitText = 'Upstream GitHub repository (owner/repository)'
        },
        [pscustomobject]@{
            Name = 'shared-upstream-release-picker'
            Provider = 'common'
            ExpectedText = 'v1.37.0'
            Rows = 36
            Interactions = @()
            WebWaitText = 'v1.37.0'
        },
        [pscustomobject]@{
            Name = 'shared-upstream-authentication'
            Provider = 'common'
            ExpectedText = 'Use existing GitHub login: example-user'
            Rows = 32
            Interactions = @()
            WebWaitText = 'Use existing GitHub login: example-user'
        },
        [pscustomobject]@{
            Name = 'cloud-selection'
            Provider = 'common'
            ExpectedText = 'Select the cloud for Power Platform and Dataverse'
            Rows = 32
            Interactions = @()
            WebWaitText = 'Select the cloud for Power Platform and Dataverse'
        },
        [pscustomobject]@{
            Name = 'github-dashboard'
            Provider = 'common'
            ExpectedText = 'PREVIEW: Demo Contoso-ALM dashboard'
            Rows = 60
            Interactions = @()
            WebWaitText = 'Demo Contoso-ALM dashboard'
        },
        [pscustomobject]@{
            Name = 'github-dashboard-builds'
            Provider = 'common'
            ExpectedText = 'PREVIEW: Demo Contoso-ALM dashboard'
            Rows = 60
            Interactions = @()
            WebActions = @(
                [ordered]@{ typeText = 'hotfix'; selector = '#dashboard-branch-filter' }
                [ordered]@{ clickText = 'Release' }
            )
            WebWaitText = 'Deployments'
        },
        [pscustomobject]@{
            Name = 'github-dashboard-builds-expanded'
            Provider = 'common'
            ExpectedText = 'PREVIEW: Demo Contoso-ALM dashboard'
            Rows = 60
            Interactions = @()
            WebActions = @(
                [ordered]@{ typeText = 'hotfix'; selector = '#dashboard-branch-filter' }
                [ordered]@{ clickText = 'Release' }
                [ordered]@{ clickSelector = '[data-dashboard-omitted-group]' }
                [ordered]@{ clickText = '2 older releases hidden' }
            )
            WebWaitText = 'Hide '
        },
        [pscustomobject]@{
            Name = 'dashboard-warning-review'
            Provider = 'common'
            ExpectedText = 'Warnings and errors'
            Rows = 28
            Interactions = @()
            WebWaitText = 'Warnings and errors'
        },
        [pscustomobject]@{
            Name = 'dashboard-warning-suppress'
            Provider = 'common'
            ExpectedText = "Only solution 'ContosoApp'"
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Up/Down=move'; Input = "$enter" }
                [pscustomobject]@{ WaitForText = 'Suppress warning'; Input = "$enter" }
            )
            WebActions = @(
                [ordered]@{ clickSelector = '[data-row-action="Suppress"]' }
            )
            WebWaitText = "Only solution 'ContosoApp'"
        },
        [pscustomobject]@{
            Name = 'azdo-authentication'
            Provider = 'azdo'
            ExpectedText = 'Use existing Azure login: automation@example.invalid'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-project-selection'
            Provider = 'azdo'
            ExpectedText = 'Example project'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-main-repository-selection'
            Provider = 'azdo'
            ExpectedText = 'Create a new repository'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-shared-repository-selection'
            Provider = 'azdo'
            ExpectedText = 'Create a new repository'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-extension-mode'
            Provider = 'azdo'
            ExpectedText = '[y/n]'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-shared-repository-update'
            Provider = 'azdo'
            ExpectedText = 'Fast-forward'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-shared-repository-update'
            Provider = 'github'
            ExpectedText = 'Fast-forward'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-authentication'
            Provider = 'github'
            ExpectedText = 'Use existing GitHub login: example-user'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-application-repository'
            Provider = 'github'
            ExpectedText = 'Use existing repository: example-org/sample-app'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-shared-workflow-repository'
            Provider = 'github'
            ExpectedText = 'Use the shared ALM4Dataverse repository directly: ALM4Dataverse/ALM4Dataverse'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-shared-workflow-repository-existing'
            Provider = 'github'
            ExpectedText = 'Use current shared workflow repository: example-org/ALM4Dataverse'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'gitlab-setup-overview'
            Provider = 'gitlab'
            ExpectedText = 'GitLab setup for example-group/sample-app'
            Rows = 44
            Interactions = @()
            WebWaitText = 'GitLab setup for example-group/sample-app'
        },
        [pscustomobject]@{
            Name = 'gitlab-branch-editor'
            Provider = 'gitlab'
            ExpectedText = "Branch 'main'"
            Rows = 40
            Interactions = @()
            WebWaitText = "Branch 'main'"
        },
        [pscustomobject]@{
            Name = 'gitlab-environment-credentials'
            Provider = 'gitlab'
            ExpectedText = "GitLab environment credentials for 'TEST'"
            Rows = 40
            Interactions = @()
            WebWaitText = "GitLab environment credentials for 'TEST'"
        },
        [pscustomobject]@{
            Name = 'gitlab-deployment-strategy'
            Provider = 'gitlab'
            ExpectedText = 'Configure GitLab deployment strategy'
            Rows = 36
            Interactions = @()
            WebWaitText = 'Configure GitLab deployment strategy'
        },
        [pscustomobject]@{
            Name = 'gitlab-solutions-editor'
            Provider = 'gitlab'
            ExpectedText = 'Solutions in deployment order'
            Rows = 36
            Interactions = @()
            WebWaitText = 'Solutions in deployment order'
        },
        [pscustomobject]@{
            Name = 'gitlab-deployment-environment-editor'
            Provider = 'gitlab'
            ExpectedText = 'Deployment environments in promotion order'
            Rows = 36
            Interactions = @()
            WebWaitText = 'Deployment environments in promotion order'
        },
        [pscustomobject]@{
            Name = 'gitlab-deployment-environment-form'
            Provider = 'gitlab'
            ExpectedText = "Edit environment 'TEST'"
            Rows = 36
            Interactions = @()
            WebWaitText = "Edit environment 'TEST'"
        },
        [pscustomobject]@{
            Name = 'gitlab-solution-form'
            Provider = 'gitlab'
            ExpectedText = "Edit solution 'contoso_core'"
            Rows = 36
            Interactions = @()
            WebWaitText = "Edit solution 'contoso_core'"
        },
        [pscustomobject]@{
            Name = 'gitlab-authentication-picker'
            Provider = 'gitlab'
            ExpectedText = "Authentication for 'TEST'"
            Rows = 36
            Interactions = @()
            WebWaitText = "Authentication for 'TEST'"
        },
        [pscustomobject]@{
            Name = 'gitlab-promotion-picker'
            Provider = 'gitlab'
            ExpectedText = 'GitLab deployment promotion'
            Rows = 36
            Interactions = @()
            WebWaitText = 'GitLab deployment promotion'
        },
        [pscustomobject]@{
            Name = 'gitlab-project-selection'
            Provider = 'gitlab'
            ExpectedText = 'Select the GitLab project for this application'
            Rows = 36
            Interactions = @()
            WebWaitText = 'Select the GitLab project for this application'
        },
        [pscustomobject]@{
            Name = 'gitlab-project-create-confirmation'
            Provider = 'gitlab'
            ExpectedText = "Create GitLab project 'example-group/sample-app' now?"
            Rows = 32
            Interactions = @()
            WebWaitText = "Create GitLab project 'example-group/sample-app' now?"
        },
        [pscustomobject]@{
            Name = 'gitlab-setup-change-review'
            Provider = 'gitlab'
            ExpectedText = 'Set variable DATAVERSE_URL'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'gitlab-branch-remove-confirmation'
            Provider = 'gitlab'
            ExpectedText = "Remove branch 'main'?"
            Rows = 32
            Interactions = @()
            WebWaitText = "Remove branch 'main'?"
        },
        [pscustomobject]@{
            Name = 'azdo-apply-changes'
            Provider = 'azdo'
            ExpectedText = 'Apply changes (preview changes first) - Not ready'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-apply-changes'
            Provider = 'github'
            ExpectedText = 'Apply changes (preview changes first) - Not ready'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-apply-confirmation'
            Provider = 'common'
            ExpectedText = 'Apply these 20 reviewed actions now?'
            Rows = 34
            Interactions = @()
            WebViewportHeight = 1120
        },
        [pscustomobject]@{
            Name = 'azdo-apply-confirmation'
            Provider = 'common'
            ExpectedText = 'Apply these 24 reviewed actions now?'
            Rows = 34
            Interactions = @()
            WebViewportHeight = 1120
        },
        [pscustomobject]@{
            Name = 'entra-app-creation-confirmation'
            Provider = 'common'
            ExpectedText = "Create Entra app registration 'Example deployment app', its service principal, and a client secret now?"
            Rows = 24
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'entra-service-principal-confirmation'
            Provider = 'common'
            ExpectedText = "Create Entra service principal for application 'example-app' in tenant 'example.invalid' now?"
            Rows = 24
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'entra-secret-creation-confirmation'
            Provider = 'common'
            ExpectedText = "Create a new client secret for Entra application 'Example deployment app' (example-app) in tenant 'example.invalid' now?"
            Rows = 24
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-pull-request-permission-confirmation'
            Provider = 'common'
            ExpectedText = "Allow GitHub Actions to create and approve pull requests in 'example-org/sample-app' now?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-extension-install-confirmation'
            Provider = 'common'
            ExpectedText = "Extension 'ALM4Dataverse.alm4dataverse-azdo-extensions' not found. Install it now?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-repository-creation-confirmation'
            Provider = 'common'
            ExpectedText = "Create GitHub repository 'example-org/sample-app' now?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-shared-workflow-repository-creation-confirmation'
            Provider = 'common'
            ExpectedText = "Create public fork 'example-org/ALM4Dataverse' now?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-shared-history-confirmation'
            Provider = 'common'
            ExpectedText = "Reset shared workflow repository 'example-org/ALM4Dataverse' to 'v1.34.0' now?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-shared-history-backup-confirmation'
            Provider = 'common'
            ExpectedText = "Create a backup branch before rewriting shared workflow repository 'example-org/ALM4Dataverse'?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-project-creation-confirmation'
            Provider = 'common'
            ExpectedText = "Create Azure DevOps project 'Contoso ALM' in 'example-org' now?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-repository-creation-confirmation'
            Provider = 'common'
            ExpectedText = "Create Azure Repos repository 'Contoso ALM/contoso-dataverse' now?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-shared-repository-creation-confirmation'
            Provider = 'common'
            ExpectedText = "Create shared repository 'ALM4Dataverse' in project 'Contoso ALM' now?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-shared-history-confirmation'
            Provider = 'common'
            ExpectedText = "Reset Azure DevOps shared repository 'ALM4Dataverse' to 'v1.34.0' now?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-shared-history-backup-confirmation'
            Provider = 'common'
            ExpectedText = "Create a backup branch before rewriting shared repository 'ALM4Dataverse'?"
            Rows = 26
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-apply-warnings'
            Provider = 'github'
            ExpectedText = 'Warnings to review before applying'
            Rows = 22
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'publication-method-branch'
            Provider = 'common'
            ExpectedText = 'Which branch should receive'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'publication-method-mode'
            Provider = 'common'
            ExpectedText = 'How should the repository changes'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Which branch should receive'; Input = "`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = "Commit to 'main' (default branch)" }
            )
            WebWaitText = 'How should the repository changes'
        },
        [pscustomobject]@{
            Name = 'github-menu-new-repository'
            Provider = 'common'
            ExpectedText = 'Add a branch mapping'
            Rows = 44
            Interactions = @()
            WebWaitText = 'PREVIEW: Show project dashboard'
        },
        [pscustomobject]@{
            Name = 'github-menu-existing-repository'
            Provider = 'common'
            ExpectedText = 'msdyn_SalesApp'
            Rows = 84
            Interactions = @()
            WebWaitText = 'PREVIEW: Show project dashboard'
        },
        [pscustomobject]@{
            Name = 'github-menu-unavailable-shared-repository'
            Provider = 'common'
            ExpectedText = 'Unavailable:'
            Rows = 84
            Interactions = @()
            WebWaitText = 'PREVIEW: Show project dashboard'
        },
        [pscustomobject]@{
            Name = 'azdo-menu-new-repository'
            Provider = 'common'
            ExpectedText = 'Add a branch mapping'
            Rows = 44
            Interactions = @()
            WebWaitText = 'PREVIEW: Show project dashboard'
        },
        [pscustomobject]@{
            Name = 'azdo-menu-existing-repository'
            Provider = 'common'
            ExpectedText = 'msdyn_SalesApp'
            Rows = 48
            Interactions = @()
            WebWaitText = 'PREVIEW: Show project dashboard'
        },
        [pscustomobject]@{
            Name = 'azdo-menu-unavailable-shared-repository'
            Provider = 'common'
            ExpectedText = 'Unavailable:'
            Rows = 48
            Interactions = @()
            WebWaitText = 'PREVIEW: Show project dashboard'
        },
        [pscustomobject]@{
            Name = 'setup-version-upgrade-choice'
            Provider = 'common'
            ExpectedText = 'Upgrade and pin to v'
            Rows = 36
            Interactions = @()
            WebWaitText = 'Upgrade and pin to v'
        },
        [pscustomobject]@{
            Name = 'setup-version-floating-choice'
            Provider = 'common'
            ExpectedText = "Keep following branch 'main' (automatic updates)"
            Rows = 36
            Interactions = @()
            WebWaitText = "Keep following branch 'main' (automatic updates)"
        },
        [pscustomobject]@{
            Name = 'github-menu-version-gated'
            Provider = 'common'
            ExpectedText = 'Configure Dynamics 365 apps - Unavailable'
            Rows = 64
            Interactions = @()
            WebWaitText = 'Configure Dynamics 365 apps'
        },
        [pscustomobject]@{
            Name = 'azdo-menu-version-gated'
            Provider = 'common'
            ExpectedText = 'Configure Dynamics 365 apps - Unavailable'
            Rows = 64
            Interactions = @()
            WebWaitText = 'Configure Dynamics 365 apps'
        },
        [pscustomobject]@{
            Name = 'github-build-validation'
            Provider = 'github'
            ExpectedText = 'Contoso Test'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a branch mapping'; Input = "$arrowDown$arrowDown`r" },
                [pscustomobject]@{ WaitForText = "Enable Dataverse deployment validation during BUILD for branch 'main'"; Input = "y`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'main' }
                [ordered]@{ clickText = 'Edit BUILD validation' }
            )
            WebWaitText = 'Enable Dataverse deployment validation'
        },
        [pscustomobject]@{
            Name = 'azdo-build-validation'
            Provider = 'azdo'
            ExpectedText = 'Contoso Test'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a branch mapping'; Input = "$arrowDown$arrowDown`r" },
                [pscustomobject]@{ WaitForText = "Enable Dataverse deployment validation during BUILD for branch 'main'"; Input = "y`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'main' }
                [ordered]@{ clickText = 'Edit BUILD validation' }
            )
            WebWaitText = 'Enable Dataverse deployment validation'
        },
        [pscustomobject]@{
            Name = 'branch-strategy'
            Provider = 'common'
            ExpectedText = 'main only (recommended simple option)'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'branch-strategy-pull-requests-required'
            Provider = 'common'
            ExpectedText = 'not recommended: pull requests are required for main'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'branch-name'
            Provider = 'common'
            ExpectedText = 'Branch name'
            Rows = 32
            Interactions = @([pscustomobject]@{ WaitForText = 'Add a branch mapping'; Input = "`r" })
            WebActions = @(
                [ordered]@{ clickText = 'Add a branch mapping' }
            )
            WebWaitText = 'Branch name'
        },
        [pscustomobject]@{
            Name = 'github-dev-menu'
            Provider = 'github'
            ExpectedText = 'Edit DEV environment'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a branch mapping'; Input = "$arrowDown`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'main' }
                [ordered]@{ clickText = 'Edit DEV environment' }
            )
            WebWaitText = 'Enable DEV environment'
        },
        [pscustomobject]@{
            Name = 'github-dev-environment-selection'
            Provider = 'github'
            ExpectedText = 'Contoso Development'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a branch mapping'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = 'Edit DEV environment'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment - Not enabled'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment (recommended)'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment - Enabled'; Input = "$([char]27)[B`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'main' }
                [ordered]@{ clickText = 'Edit DEV environment' }
                [ordered]@{ waitText = 'Enable DEV environment' }
                [ordered]@{ clickText = 'Enable DEV environment' }
                [ordered]@{ clickText = 'Enable DEV environment (recommended)' }
                [ordered]@{ waitText = 'Dataverse environment' }
                [ordered]@{ clickText = 'Dataverse environment' }
            )
            WebWaitText = 'Contoso Development'
        },
        [pscustomobject]@{
            Name = 'github-credentials'
            Provider = 'github'
            ExpectedText = 'Reuse: Example deployment credential'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-manual-instructions'
            Provider = 'github'
            ExpectedText = 'Grant admin consent'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'validation-application-not-found'
            Provider = 'github'
            ExpectedText = 'No application with client ID'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'validation-missing-enterprise-app'
            Provider = 'github'
            ExpectedText = 'no enterprise application'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'validation-missing-credentials'
            Provider = 'github'
            ExpectedText = 'no usable client secret or federated identity credential'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'validation-expired-secret'
            Provider = 'github'
            ExpectedText = 'have expired'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'validation-wrong-federated-credential'
            Provider = 'github'
            ExpectedText = 'none use the GitHub Actions issuer'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'validation-check-failed'
            Provider = 'github'
            ExpectedText = 'Validation could not complete'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'validation-missing-dataverse-permission'
            Provider = 'github'
            ExpectedText = 'missing the Dataverse user_impersonation permission'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'validation-wrong-federated-subject'
            Provider = 'github'
            ExpectedText = 'not the required subject'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-authentication-type'
            Provider = 'github'
            ExpectedText = 'Workload Identity Federation (recommended, no secrets)'
            Rows = 32
            Interactions = @([pscustomobject]@{ WaitForText = 'Select App Registration credentials'; Input = "`r" })
            WebActions = @(
                [ordered]@{ clickText = 'Create new App Registration (Entra ID)' }
            )
            WebWaitText = 'Select authentication type for the new App Registration'
        },
        [pscustomobject]@{
            Name = 'github-service-account'
            Provider = 'github'
            ExpectedText = 'Reuse: automation@example.invalid'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'service-account-business-unit'
            Provider = 'common'
            ExpectedText = 'Keep business unit: Contoso Sales'
            Rows = 32
            Interactions = @()
            WebActions = @()
            WebWaitText = 'Keep business unit: Contoso Sales'
        },
        [pscustomobject]@{
            Name = 'service-account-business-unit-name'
            Provider = 'common'
            ExpectedText = 'Service account business unit name'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Use the root business unit (empty)'; Input = "$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Enter a named business unit' }
            )
            WebWaitText = 'Service account business unit name'
        },
        [pscustomobject]@{
            Name = 'solutions-dev-environment'
            Provider = 'github'
            ExpectedText = 'Use existing environment: Contoso Development'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'solutions-add-solution'
            Provider = 'common'
            ExpectedText = 'Select a solution to add'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-solutions-discovery-branch'
            Provider = 'github'
            ExpectedText = 'Select which configured branch should provide the DEV environment for solution discovery'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-solutions-discovery-branch'
            Provider = 'azdo'
            ExpectedText = 'Select the branch whose DEV environment should be used for solution selection'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'solutions-configuration'
            Provider = 'common'
            ExpectedText = 'Add a solution'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'd365-apps-source-branch'
            Provider = 'common'
            ExpectedText = 'main - Contoso Development'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'd365-apps-configuration'
            Provider = 'common'
            ExpectedText = 'Add an app'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'd365-apps-add-app'
            Provider = 'common'
            ExpectedText = 'Field Service'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'd365-apps-app-actions'
            Provider = 'common'
            ExpectedText = 'Minimum required version'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'solutions-main-menu'
            Provider = 'common'
            ExpectedText = 'Add solution'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'solution-checker-configuration'
            Provider = 'common'
            ExpectedText = 'Configure Solution Checker'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'solution-checker-global-menu'
            Provider = 'common'
            ExpectedText = 'Fail threshold'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'solution-checker-enabled-menu'
            Provider = 'common'
            ExpectedText = 'Solution checking enabled'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Enabled'; Input = "$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Enabled:' }
            )
            WebWaitText = 'Solution checking enabled'
        },
        [pscustomobject]@{
            Name = 'solution-checker-geo-prompt'
            Provider = 'common'
            ExpectedText = 'Solution Checker geography'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Enabled'; Input = "$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Geography:' }
            )
            WebWaitText = 'Solution Checker geography'
        },
        [pscustomobject]@{
            Name = 'solution-checker-threshold-menu'
            Provider = 'common'
            ExpectedText = 'Fail when findings reach this severity'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Enabled'; Input = "$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Fail threshold:' }
            )
            WebWaitText = 'Fail when findings reach this severity'
        },
        [pscustomobject]@{
            Name = 'solution-checker-ruleset-prompt'
            Provider = 'common'
            ExpectedText = 'Solution Checker rule set'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Enabled'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Rule set:' }
            )
            WebWaitText = 'Solution Checker rule set'
        },
        [pscustomobject]@{
            Name = 'solution-checker-excluded-files-menu'
            Provider = 'common'
            ExpectedText = 'Excluded files (current:'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Enabled'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Excluded files:' }
            )
            WebWaitText = 'Excluded files (current:'
        },
        [pscustomobject]@{
            Name = 'solution-checker-excluded-files-prompt'
            Provider = 'common'
            ExpectedText = 'Excluded file patterns'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Enabled'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Edit excluded file patterns'; Input = "$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Excluded files:' }
                [ordered]@{ clickText = 'Edit excluded file patterns' }
            )
            WebWaitText = 'Excluded file patterns'
        },
        [pscustomobject]@{
            Name = 'solution-checker-rule-overrides-menu'
            Provider = 'common'
            ExpectedText = 'Rule level overrides (current:'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Enabled'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Rule level overrides:' }
            )
            WebWaitText = 'Rule level overrides (current:'
        },
        [pscustomobject]@{
            Name = 'solution-checker-rule-overrides-prompt'
            Provider = 'common'
            ExpectedText = 'Rule level overrides (PowerShell'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Enabled'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Edit rule level overrides'; Input = "$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Rule level overrides:' }
                [ordered]@{ clickText = 'Edit rule level overrides' }
            )
            WebWaitText = 'Rule level overrides (PowerShell'
        },
        [pscustomobject]@{
            Name = 'solution-checker-max-parallel-prompt'
            Provider = 'common'
            ExpectedText = 'Maximum concurrent solution checks'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Enabled'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Max parallel:' }
            )
            WebWaitText = 'Maximum concurrent solution checks'
        },
        [pscustomobject]@{
            Name = 'solution-checker-reset'
            Provider = 'common'
            ExpectedText = 'Critical (default)'
            Rows = 40
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Enabled'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Reset to shipped defaults' }
            )
            WebWaitText = 'Critical (default)'
        },
        [pscustomobject]@{
            Name = 'solution-checker-solution-menu'
            Provider = 'common'
            ExpectedText = 'Clear the per-solution override'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Solution check override' }
            )
            WebWaitText = 'Solution check override (current:'
        },
        [pscustomobject]@{
            Name = 'solution-managed-identities'
            Provider = 'common'
            ExpectedText = 'contoso-keyvault'
            Rows = 40
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
            )
            WebWaitText = "Managed identities for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-editor'
            Provider = 'common'
            ExpectedText = 'Application ID:'
            Rows = 44
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
            )
            WebWaitText = "Managed identity for solution 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-name'
            Provider = 'common'
            ExpectedText = 'Managed identity record name'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
                [ordered]@{ clickText = 'Name' }
            )
            WebWaitText = "Managed identity record name for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-application-id'
            Provider = 'common'
            ExpectedText = 'Application (client) ID'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
                [ordered]@{ clickText = 'Application ID' }
            )
            WebWaitText = "Application (client) ID for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-tenant-id'
            Provider = 'common'
            ExpectedText = 'Tenant ID'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
                [ordered]@{ clickText = 'Tenant ID' }
            )
            WebWaitText = "Tenant ID for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-certificate'
            Provider = 'common'
            ExpectedText = 'Public signing certificate path'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
                [ordered]@{ clickText = 'Signing certificate' }
            )
            WebWaitText = "Public signing certificate path for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-certificate-type'
            Provider = 'common'
            ExpectedText = 'Self-signed certificate'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
                [ordered]@{ clickText = 'Certificate type' }
            )
            WebWaitText = "Certificate type for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-version'
            Provider = 'common'
            ExpectedText = 'Version 2 (recommended)'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
                [ordered]@{ clickText = 'Version' }
            )
            WebWaitText = "Managed identity version for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-component'
            Provider = 'common'
            ExpectedText = 'Discover any bound plug-in package or assembly'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
                [ordered]@{ clickText = 'Component' }
            )
            WebWaitText = "Bound component for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-component-name'
            Provider = 'common'
            ExpectedText = 'Component name'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
                [ordered]@{ clickText = 'Component' }
                [ordered]@{ clickText = 'Plug-in package' }
            )
            WebWaitText = "Component name for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-fic-check'
            Provider = 'common'
            ExpectedText = 'warn: report values and warn'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
                [ordered]@{ clickText = 'FIC check' }
            )
            WebWaitText = "Federated credential check for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-managed-identity-warnings'
            Provider = 'common'
            ExpectedText = 'Managed identity warnings for'
            Rows = 44
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Managed identities' }
                [ordered]@{ clickText = 'contoso-keyvault' }
                [ordered]@{ clickText = 'Review required environment values and warnings' }
            )
            WebWaitText = "Managed identity warnings for 'contoso_sales'"
        },
        [pscustomobject]@{
            Name = 'solution-advanced-settings-managed-identities'
            Provider = 'common'
            ExpectedText = 'Managed identities'
            Rows = 44
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
            )
            WebWaitText = "Advanced settings for 'Contoso Sales (contoso_sales)'"
        },
        [pscustomobject]@{
            Name = 'solution-actions-menu'
            Provider = 'common'
            ExpectedText = 'Remove solution'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
            )
            WebWaitText = "Manage solution 'Contoso Sales (contoso_sales)'"
        },
        [pscustomobject]@{
            Name = 'solution-advanced-settings'
            Provider = 'common'
            ExpectedText = 'Deploy unmanaged package'
            Rows = 40
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
            )
            WebWaitText = "Advanced settings for 'Contoso Sales (contoso_sales)'"
        },
        [pscustomobject]@{
            Name = 'solution-deploy-mode'
            Provider = 'common'
            ExpectedText = 'Use the managed package (recommended)'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = $enter }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Deploy unmanaged package' }
            )
            WebWaitText = "Deploy unmanaged package for 'Contoso Sales (contoso_sales)'"
        },
        [pscustomobject]@{
            Name = 'solution-service-account-menu'
            Provider = 'common'
            ExpectedText = 'Enter a configuration key'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = "$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Service account config key' }
            )
            WebWaitText = "Service account config key for 'Contoso Sales (contoso_sales)'"
        },
        [pscustomobject]@{
            Name = 'solution-service-account'
            Provider = 'common'
            ExpectedText = 'for example DataverseServiceAccountUpn'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = "$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Enter a configuration key'; Input = $enter }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Service account config key' }
                [ordered]@{ clickText = 'Enter a configuration key' }
            )
            WebWaitText = 'for example DataverseServiceAccountUpn'
        },
        [pscustomobject]@{
            Name = 'solution-code-app-paths-menu'
            Provider = 'common'
            ExpectedText = 'Add or edit code app paths'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = "$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Code app paths' }
            )
            WebWaitText = "Code app paths for 'Contoso Sales (contoso_sales)'"
        },
        [pscustomobject]@{
            Name = 'solution-code-app-paths'
            Provider = 'common'
            ExpectedText = 'Paths are relative to the repository root'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Add or edit code app paths'; Input = $enter }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Code app paths' }
                [ordered]@{ clickText = 'Add or edit code app paths' }
            )
            WebWaitText = 'Paths are relative to the repository root'
        },
        [pscustomobject]@{
            Name = 'solution-code-app-publish-method'
            Provider = 'common'
            ExpectedText = 'Patch the solution package before import (recommended)'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Code app publish method' }
            )
            WebWaitText = "Code app publish method for 'Contoso Sales (contoso_sales)'"
        },
        [pscustomobject]@{
            Name = 'solution-check-override'
            Provider = 'common'
            ExpectedText = 'Clear the per-solution override'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; SelectText = 'Solution check override' }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Solution check override' }
            )
            WebWaitText = 'Solution check override (current:'
        },
        [pscustomobject]@{
            Name = 'solution-unmanaged-cleanup'
            Provider = 'common'
            ExpectedText = 'Remove stale components from the solution only'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Unmanaged cleanup' }
            )
            WebWaitText = "Unmanaged cleanup mode for 'Contoso Sales (contoso_sales)'"
        },
        [pscustomobject]@{
            Name = 'component-mapping-menu'
            Provider = 'common'
            ExpectedText = 'Refresh repository and solution components'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-scaffold-plugin'
            Provider = 'common'
            ExpectedText = 'Plug-in project folder (repository-relative)'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-scaffold-web-resource'
            Provider = 'common'
            ExpectedText = 'Web resource project folder (repository-relative)'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-scaffold-web-resource-type'
            Provider = 'common'
            ExpectedText = 'Web resource project type'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-scaffold-code-app'
            Provider = 'common'
            ExpectedText = 'Code App project folder (repository-relative)'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-scaffold-code-site'
            Provider = 'common'
            ExpectedText = 'Code Site project folder (repository-relative)'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'solution-code-site-paths'
            Provider = 'common'
            ExpectedText = 'Add or edit code site paths'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Code site paths' }
            )
            WebWaitText = "Code site paths for 'Contoso Sales (contoso_sales)'"
        },
        [pscustomobject]@{
            Name = 'component-mapping-code-site'
            Provider = 'common'
            ExpectedText = 'Refresh repository and solution components'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-sites'
            Provider = 'common'
            ExpectedText = 'Add a classic Power Pages site'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-data-model'
            Provider = 'common'
            ExpectedText = 'Enhanced data model (2)'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-name'
            Provider = 'common'
            ExpectedText = 'Name for this Power Pages site'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-folder'
            Provider = 'common'
            ExpectedText = 'Refresh folder list from disk'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-list-sites'
            Provider = 'common'
            ExpectedText = 'List the Power Pages sites in the DEV environment?'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-site-choice'
            Provider = 'common'
            ExpectedText = 'Type a website id'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-website-id'
            Provider = 'common'
            ExpectedText = 'Website id (GUID) of the site in the DEV environment'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-profiles-question'
            Provider = 'common'
            ExpectedText = 'Set per-environment deployment profiles'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-profile'
            Provider = 'common'
            ExpectedText = "Deployment profile for Test ('ContosoPortal')"
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-edit-site'
            Provider = 'common'
            ExpectedText = 'Deployment profiles'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'classic-power-pages-remove'
            Provider = 'common'
            ExpectedText = 'Removing a site stops exporting and deploying it'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'solution-code-site-path-prompt'
            Provider = 'common'
            ExpectedText = 'Paths are relative to the repository root'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Add or edit code site paths'; Input = $enter }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Code site paths' }
                [ordered]@{ clickText = 'Add or edit code site paths' }
            )
            WebWaitText = 'Paths are relative to the repository root'
        },
        [pscustomobject]@{
            Name = 'component-mapping-code-site-folder'
            Provider = 'common'
            ExpectedText = 'Refresh folder list from disk'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-main-menu'
            Provider = 'common'
            ExpectedText = 'Configure plug-ins, Code Apps and web resources'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-source-location'
            Provider = 'common'
            ExpectedText = 'Browse files already in the repository'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-type'
            Provider = 'common'
            ExpectedText = 'Folder - map a source folder'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-destination'
            Provider = 'common'
            ExpectedText = 'Solution package destination'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-build-command'
            Provider = 'common'
            ExpectedText = 'Configure a BUILD command for this mapping?'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-code-app-publish-method'
            Provider = 'common'
            ExpectedText = 'Patch the solution package before import'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'component-mapping-edit'
            Provider = 'common'
            ExpectedText = 'Edit component'
            Rows = 44
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Available and configured components'; SelectText = 'webresources/contoso' }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Mapping: webresources/contoso -> WebResources\Contoso | Solution: ContosoApp | Status: Mapped' }
            )
            WebWaitText = 'Edit component'
        },
        [pscustomobject]@{
            Name = 'component-mapping-browser'
            Provider = 'common'
            ExpectedText = 'Refresh folder list from disk'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'data-configuration'
            Provider = 'common'
            ExpectedText = 'Add a data entry'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'data-cmt-schema'
            Provider = 'common'
            ExpectedText = 'Choose a CMT schema XML file'
            Rows = 40
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
            )
            WebWaitText = 'Choose a CMT schema XML file'
        },
        [pscustomobject]@{
            Name = 'data-advanced-settings'
            Provider = 'common'
            ExpectedText = 'Data scheduling settings'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a data entry'; SelectText = 'max parallel data jobs' }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
                [ordered]@{ waitText = 'Add a data entry'; timeoutMs = 15000 }
                [ordered]@{ clickText = 'Advanced settings - max parallel data jobs: 4' }
            )
            WebWaitText = 'Data scheduling settings'
        },
        [pscustomobject]@{
            Name = 'data-advanced-max-parallel'
            Provider = 'common'
            ExpectedText = 'Maximum concurrent data jobs (1 through 8)'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a data entry'; SelectText = 'max parallel data jobs' },
                [pscustomobject]@{ WaitForText = 'Data scheduling settings'; Input = "`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
                [ordered]@{ waitText = 'Add a data entry'; timeoutMs = 15000 }
                [ordered]@{ clickText = 'Advanced settings - max parallel data jobs: 4' }
                [ordered]@{ waitText = 'Data scheduling settings'; timeoutMs = 15000 }
                [ordered]@{ clickText = 'Max parallel data jobs' }
            )
            WebWaitText = 'Maximum concurrent data jobs (1 through 8)'
        },
        [pscustomobject]@{
            Name = 'assets-and-hooks-step'
            Provider = 'common'
            ExpectedText = 'Configure assets and hooks'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'playwright-tests-step'
            Provider = 'common'
            ExpectedText = 'Configure UI tests'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'playwright-tests-editor'
            Provider = 'common'
            ExpectedText = 'Playwright UI tests'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'playwright-tests-certificate-editor'
            Provider = 'common'
            ExpectedText = 'Playwright UI tests'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'playwright-tests-account-values'
            Provider = 'common'
            ExpectedText = 'Fill UI test account values'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'playwright-tests-account-test'
            Provider = 'common'
            ExpectedText = 'Test UI test account sign-in'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'playwright-tests-account-slot'
            Provider = 'common'
            ExpectedText = 'Select account slot to test'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'assets-and-hooks-menu'
            Provider = 'common'
            ExpectedText = 'Configure deployment assets and hooks'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'assets-and-hooks-editor'
            Provider = 'common'
            ExpectedText = 'Configured assets'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'assets-and-hooks-asset-source'
            Provider = 'common'
            ExpectedText = 'Choose an asset file or folder'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'assets-and-hooks-hook-stage'
            Provider = 'common'
            ExpectedText = 'Hook stage: postDeploy'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'assets-and-hooks-scaffold-script'
            Provider = 'common'
            ExpectedText = 'Hook script path (repository-relative)'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'deployment-assurance-step'
            Provider = 'common'
            ExpectedText = 'Configure deployment assurance'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'deployment-assurance-editor'
            Provider = 'common'
            ExpectedText = 'Assurance settings'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'dataverse-requirement-step'
            Provider = 'common'
            ExpectedText = 'Configure Dataverse requirement'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'dataverse-requirement-editor'
            Provider = 'common'
            ExpectedText = 'Requirement'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'dataverse-requirement-prompt'
            Provider = 'common'
            ExpectedText = 'Must every configured Power Platform environment include Dataverse?'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'cmr-step'
            Provider = 'common'
            ExpectedText = 'Configure Copilot Managed Runtime apps'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'cmr-editor'
            Provider = 'common'
            ExpectedText = 'CMR settings'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'cmr-app-editor'
            Provider = 'common'
            ExpectedText = 'App settings'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'cmr-connection-reference-overrides'
            Provider = 'common'
            ExpectedText = 'Connection reference overrides'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'cmr-dataset-overrides'
            Provider = 'common'
            ExpectedText = 'Dataset overrides'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'cmr-app-settings-overrides'
            Provider = 'common'
            ExpectedText = 'App settings overrides'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'cmr-configuration-files'
            Provider = 'common'
            ExpectedText = 'Configuration files'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'deployment-order-plan'
            Provider = 'common'
            ExpectedText = 'Configure deployment order'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'deployment-order-default-plan'
            Provider = 'common'
            ExpectedText = 'Configure deployment order'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'deployment-order-item-dependency'
            Provider = 'common'
            ExpectedText = 'Depends on for'
            Rows = 40
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickRole = 'button'; name = 'Edit Configuration data: items'; exact = $true }
            )
            WebWaitText = "Depends on for 'Configuration data: items'"
        },
        [pscustomobject]@{
            Name = 'deployment-order-add-step'
            Provider = 'common'
            ExpectedText = 'Named hook step name'
            Rows = 40
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Add named hook step' }
            )
            WebWaitText = 'Named hook step name'
        },
        [pscustomobject]@{
            Name = 'sharepoint-pnp-menu'
            Provider = 'common'
            ExpectedText = 'Configure SharePoint PnP templates'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'sharepoint-pnp-editor'
            Provider = 'common'
            ExpectedText = 'Default site setting'
            Rows = 36
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure SharePoint PnP templates' }
            )
            WebWaitText = 'Default site setting'
        },
        [pscustomobject]@{
            Name = 'sharepoint-pnp-default-variable'
            Provider = 'common'
            ExpectedText = 'Default SharePoint site URL environment variable'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure SharePoint PnP templates' }
            )
            WebWaitText = 'Default SharePoint site URL environment variable'
        },
        [pscustomobject]@{
            Name = 'sharepoint-pnp-add-set'
            Provider = 'common'
            ExpectedText = 'Template set name'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure SharePoint PnP templates' }
            )
            WebWaitText = 'Template set name'
        },
        [pscustomobject]@{
            Name = 'sharepoint-pnp-set-name'
            Provider = 'common'
            ExpectedText = 'Template set name'
            Rows = 32
            Interactions = @([pscustomobject]@{ WaitForText = "Edit template set 'core-site'"; Input = "`r" })
            WebActions = @(
                [ordered]@{ clickText = 'Configure SharePoint PnP templates' }
                [ordered]@{ waitText = "Edit template set 'core-site'"; timeoutMs = 15000 }
                [ordered]@{ clickText = 'Name' }
            )
            WebWaitText = 'Template set name'
        },
        [pscustomobject]@{
            Name = 'sharepoint-pnp-set'
            Provider = 'common'
            ExpectedText = "Repository path for 'core-site'"
            Rows = 32
            Interactions = @([pscustomobject]@{ WaitForText = "Edit template set 'core-site'"; Input = "$arrowDown`r" })
            WebActions = @(
                [ordered]@{ clickText = 'Configure SharePoint PnP templates' }
                [ordered]@{ waitText = "Edit template set 'core-site'"; timeoutMs = 15000 }
                [ordered]@{ clickText = 'Repository path' }
            )
            WebWaitText = "Repository path for 'core-site'"
        },
        [pscustomobject]@{
            Name = 'sharepoint-pnp-scaffold-folder'
            Provider = 'common'
            ExpectedText = 'Repository-relative template set folder to create'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'fabric-step'
            Provider = 'common'
            ExpectedText = 'Configure Power BI and Fabric workspaces'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'fabric-editor'
            Provider = 'common'
            ExpectedText = 'Fabric settings'
            Rows = 36
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure Power BI and Fabric workspaces' }
            )
            WebWaitText = 'Fabric settings'
        },
        [pscustomobject]@{
            Name = 'fabric-workspace'
            Provider = 'common'
            ExpectedText = "Repository path for 'sales'"
            Rows = 32
            Interactions = @([pscustomobject]@{ WaitForText = "Edit Fabric workspace 'sales'"; Input = "$arrowDown`r" })
            WebActions = @(
                [ordered]@{ clickText = 'Configure Power BI and Fabric workspaces' }
                [ordered]@{ waitText = "Edit Fabric workspace 'sales'"; timeoutMs = 15000 }
                [ordered]@{ clickText = 'Repository path' }
            )
            WebWaitText = "Repository path for 'sales'"
        },
        [pscustomobject]@{
            Name = 'fabric-add-workspace'
            Provider = 'common'
            ExpectedText = 'Fabric workspace name'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure Power BI and Fabric workspaces' }
            )
            WebWaitText = 'Fabric workspace name'
        },
        [pscustomobject]@{
            Name = 'fabric-workspace-name'
            Provider = 'common'
            ExpectedText = 'Fabric workspace name'
            Rows = 32
            Interactions = @([pscustomobject]@{ WaitForText = "Edit Fabric workspace 'sales'"; Input = "`r" })
            WebActions = @(
                [ordered]@{ clickText = 'Configure Power BI and Fabric workspaces' }
                [ordered]@{ waitText = "Edit Fabric workspace 'sales'"; timeoutMs = 15000 }
                [ordered]@{ clickText = 'Name' }
            )
            WebWaitText = 'Fabric workspace name'
        },
        [pscustomobject]@{
            Name = 'fabric-scaffold-path'
            Provider = 'common'
            ExpectedText = 'Repository-relative workspace folder path to create'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'configuration-settings-menu'
            Provider = 'common'
            ExpectedText = 'Manage organization and Power Platform settings'
            Rows = 32
            Interactions = @()
            WebActions = @()
        },
        [pscustomobject]@{
            Name = 'configuration-settings-item-menu'
            Provider = 'common'
            ExpectedText = 'Manage setting:'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'powerPlatformSettings:'; Input = "`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'powerPlatformSettings: PowerApps_AllowCodeApps = $true' }
            )
            WebWaitText = 'Manage setting:'
        },
        [pscustomobject]@{
            Name = 'configuration-settings-catalog'
            Provider = 'common'
            ExpectedText = 'Select a setting to add'
            Rows = 40
            ConsolePreflightRows = 1000
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Manage organization and Power Platform settings'
                    Input = "`r"
                }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Add setting' }
            )
            WebWaitText = 'Select a setting to add'
        },
        [pscustomobject]@{
            Name = 'environment-value-sources-editor'
            Provider = 'common'
            ExpectedText = 'Environment variables and secrets storage'
            Rows = 36
            Interactions = @()
            WebActions = @()
            WebWaitText = 'Environment variables and secrets storage'
        },
        [pscustomobject]@{
            Name = 'environment-value-sources-variables-editor'
            Provider = 'common'
            ExpectedText = 'Default variables source'
            Rows = 36
            Interactions = @()
            WebActions = @()
            WebWaitText = 'Default variables source'
        },
        [pscustomobject]@{
            Name = 'environment-value-sources-variables-branch'
            Provider = 'common'
            ExpectedText = 'Where should the per-environment values file live?'
            Rows = 36
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Branch: main' }
            )
            WebWaitText = 'Where should the per-environment values file live?'
        },
        [pscustomobject]@{
            Name = 'environment-value-sources-secrets-editor'
            Provider = 'common'
            ExpectedText = 'Default secrets source'
            Rows = 36
            Interactions = @()
            WebActions = @()
            WebWaitText = 'Default secrets source'
        },
        [pscustomobject]@{
            Name = 'environment-value-sources-keyvault-secrets'
            Provider = 'common'
            ExpectedText = 'Map Key Vault secrets to runtime variables'
            Rows = 36
            Interactions = @()
            WebActions = @()
            WebWaitText = 'Map Key Vault secrets to runtime variables'
        },
        [pscustomobject]@{
            Name = 'data-entry-add'
            Provider = 'common'
            ExpectedText = 'Table logical name'
            Rows = 40
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
                [ordered]@{ waitText = 'Add a data entry'; timeoutMs = 15000 }
                [ordered]@{ clickText = 'Add a data entry' }
            )
            WebWaitText = 'Table logical name'
        },
        [pscustomobject]@{
            Name = 'data-entry-edit'
            Provider = 'common'
            ExpectedText = 'Configure data entry'
            Rows = 40
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
                [ordered]@{ waitText = 'Configure configuration data'; timeoutMs = 15000 }
                [ordered]@{ clickText = 'categories' }
                [ordered]@{ waitText = 'Edit entry'; timeoutMs = 15000 }
                [ordered]@{ clickText = 'Edit entry' }
            )
            WebWaitText = 'Configure data entry'
        },
        [pscustomobject]@{
            Name = 'data-entry-deletion'
            Provider = 'common'
            ExpectedText = 'Deactivate removed target records'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
            )
            WebWaitText = "Removed records for 'contoso_setting'"
        },
        [pscustomobject]@{
            Name = 'data-entry-fetchxml'
            Provider = 'common'
            ExpectedText = 'FetchXML query'
            Rows = 40
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
            )
            WebWaitText = 'FetchXML query'
        },
        [pscustomobject]@{
            Name = 'data-entry-fetchxml-error'
            Provider = 'common'
            ExpectedText = 'FetchXML validation failed'
            Rows = 40
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'FetchXML query'
                    Input = "<fetch>`r  <entity name=`"queue`">`r    <attribute name=`"missing`" />`r  </entity>`r</fetch>`r.`r"
                }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
                [ordered]@{ waitText = 'FetchXML query'; timeoutMs = 15000 }
                [ordered]@{ clickRole = 'button'; name = 'Continue'; exact = $true }
            )
            WebWaitText = 'FetchXML validation failed'
        },
        [pscustomobject]@{
            Name = 'data-entry-text'
            Provider = 'common'
            ExpectedText = 'Advanced editing'
            Rows = 40
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
            )
            WebWaitText = 'Advanced editing'
        },
        [pscustomobject]@{
            Name = 'data-entry-menu'
            Provider = 'common'
            ExpectedText = 'Table'
            Rows = 40
            Interactions = @()
            WebViewportHeight = 1100
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
            )
            WebWaitText = 'Entry fields'
        },
        [pscustomobject]@{
            Name = 'github-advanced-settings'
            Provider = 'github'
            ExpectedText = 'Configure job runners'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-runner-configuration'
            Provider = 'github'
            ExpectedText = 'GitHub runner labels'
            Rows = 40
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure job runners' }
            )
            WebWaitText = 'GitHub runner labels'
        },
        [pscustomobject]@{
            Name = 'build-export-tuning-editor'
            Provider = 'common'
            ExpectedText = 'Maximum parallel exports'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Export concurrency' }
            )
            WebWaitText = 'Maximum parallel exports'
        },
        [pscustomobject]@{
            Name = 'security-assignments-menu'
            Provider = 'common'
            ExpectedText = 'Configure security assignments'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'build-export-tuning-build-editor'
            Provider = 'common'
            ExpectedText = 'Agent file attachment path workaround'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Build concurrency, workarounds and version collision guard' }
            )
            WebWaitText = 'Agent file attachment path workaround'
        },
        [pscustomobject]@{
            Name = 'warning-suppressions-editor'
            Provider = 'common'
            ExpectedText = 'Add a warning suppression'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Warning suppressions' }
            )
            WebWaitText = 'Configuration warning suppressions'
        },
        [pscustomobject]@{
            Name = 'static-analysis-editor'
            Provider = 'common'
            ExpectedText = 'Excluded project folders'
            Rows = 36
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Static analysis' }
            )
            WebWaitText = 'Configure static analysis'
        },
        [pscustomobject]@{
            Name = 'static-analysis-npm-editor'
            Provider = 'common'
            ExpectedText = 'Additional ESLint config files'
            Rows = 40
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'JavaScript and TypeScript checks' }
            )
            WebWaitText = 'Configure JavaScript and TypeScript (npm) checks'
        },
        [pscustomobject]@{
            Name = 'warning-suppression-actions'
            Provider = 'common'
            BodyName = 'warning-suppressions-editor'
            ExpectedText = 'Remove suppression'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a warning suppression'; Input = "$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Warning suppressions' }
                [ordered]@{ waitText = 'Configuration warning suppressions'; timeoutMs = 30000 }
                [ordered]@{ clickText = 'ALM-001' }
            )
            WebWaitText = 'Suppression ALM-001 (solutions/ContosoApp)'
        },
        [pscustomobject]@{
            Name = 'warning-suppression-edit'
            Provider = 'common'
            BodyName = 'warning-suppressions-editor'
            ExpectedText = 'Justification for suppressing this warning'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a warning suppression'; Input = "$enter" }
                [pscustomobject]@{ WaitForText = 'Remove suppression'; Input = "$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Warning suppressions' }
                [ordered]@{ waitText = 'Configuration warning suppressions'; timeoutMs = 30000 }
                [ordered]@{ clickText = 'ALM-001' }
                [ordered]@{ waitText = 'Suppression ALM-001 (solutions/ContosoApp)'; timeoutMs = 30000 }
                [ordered]@{ clickText = 'Justification' }
            )
            WebWaitText = 'Justification for suppressing this warning'
        },
        [pscustomobject]@{
            Name = 'warning-suppression-add'
            Provider = 'common'
            BodyName = 'warning-suppressions-editor'
            ExpectedText = 'Warning to suppress'
            Rows = 40
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a warning suppression'; Input = "$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Warning suppressions' }
                [ordered]@{ waitText = 'Configuration warning suppressions'; timeoutMs = 30000 }
                [ordered]@{ clickText = 'Add a warning suppression' }
            )
            WebWaitText = 'Warning to suppress'
        },
        [pscustomobject]@{
            Name = 'warning-error-actions'
            Provider = 'common'
            BodyName = 'warning-suppressions-editor'
            ExpectedText = 'Stop treating as an error'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a warning suppression'; Input = "$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Warning suppressions' }
                [ordered]@{ waitText = 'Configuration warning suppressions'; timeoutMs = 30000 }
                [ordered]@{ clickText = 'ALM-007' }
            )
            WebWaitText = 'Stop treating as an error'
        },
        [pscustomobject]@{
            Name = 'warning-error-add'
            Provider = 'common'
            BodyName = 'warning-suppressions-editor'
            ExpectedText = 'Warning to treat as an error'
            Rows = 40
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a warning suppression'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Warning suppressions' }
                [ordered]@{ waitText = 'Configuration warning suppressions'; timeoutMs = 30000 }
                [ordered]@{ clickText = 'Add an error-level warning' }
            )
            WebWaitText = 'Warning to treat as an error'
        },
        [pscustomobject]@{
            Name = 'github-oidc-identity'
            Provider = 'github'
            ExpectedText = 'Immutable subjects (recommended)'
            Rows = 32
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'GitHub OIDC subject format' }
            )
            WebWaitText = 'GitHub OIDC subject format for'
        },
        [pscustomobject]@{
            Name = 'azdo-advanced-settings'
            Provider = 'azdo'
            ExpectedText = 'Configure job runners'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-runner-configuration'
            Provider = 'azdo'
            ExpectedText = 'Azure DevOps runner type'
            Rows = 40
            Interactions = @()
            WebActions = @(
                [ordered]@{ clickText = 'Configure job runners' }
            )
            WebWaitText = 'Azure DevOps runner type'
        },
        [pscustomobject]@{
            Name = 'runtime-dependency-pac-cli'
            Provider = 'common'
            ExpectedText = 'PAC CLI version (current:'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'runtime-dependency-node'
            Provider = 'common'
            ExpectedText = 'Node.js version (current:'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'runtime-dependency-modules'
            Provider = 'common'
            ExpectedText = 'PowerShell module dependencies'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'module-configuration-editor'
            Provider = 'common'
            ExpectedText = 'Configured modules'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'module-scaffold-folder'
            Provider = 'common'
            ExpectedText = 'Infrastructure module folder (repository-relative)'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'module-scaffold-scope'
            Provider = 'common'
            ExpectedText = 'Deployment scope'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'module-advanced-menu'
            Provider = 'common'
            ExpectedText = 'Bicep and Terraform modules'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'module-location-editor'
            Provider = 'common'
            ExpectedText = 'Module location'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Module type'; Input = $enter }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Bicep' }
            )
            WebWaitText = 'Module location'
        },
        [pscustomobject]@{
            Name = 'module-path-browser'
            Provider = 'common'
            ExpectedText = 'Choose the module file or folder'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'module-parameter-editor'
            Provider = 'common'
            ExpectedText = 'Module parameters'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'runtime-dependency-nuget'
            Provider = 'common'
            ExpectedText = 'NuGet dependencies'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-deployment-environment-selection'
            Provider = 'github'
            ExpectedText = 'Contoso Test'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'deployment-short-name'
            Provider = 'github'
            ExpectedText = 'Enter a short name for this environment >'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'environment-detail-menu'
            Provider = 'common'
            ExpectedText = 'Contoso Test'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'deployment-environment-plan'
            Provider = 'common'
            ExpectedText = 'Contoso Test'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'scheduled-analysis-opt-in'
            Provider = 'common'
            ExpectedText = 'scheduled COMPARE runs'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'branch-mapping'
            Provider = 'common'
            ExpectedText = 'develop'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'branch-environment-selection'
            Provider = 'common'
            ExpectedText = 'PROD - Contoso Production'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'power-platform-environment-selection'
            Provider = 'common'
            ExpectedText = 'Contoso Portal (22222222-2222-2222-2222-222222222222) - no Dataverse'
            Rows = 32
            Interactions = @()
            WebWaitText = 'Enter a Power Platform environment ID'
        },
        [pscustomobject]@{
            Name = 'dataverse-runtime-values-menu'
            Provider = 'common'
            ExpectedText = 'Environment values: action needed (1 missing: DataverseEnvVar_contoso_APIKey)'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'dataverse-runtime-values-editor'
            Provider = 'common'
            ExpectedText = 'Environment values for'
            Rows = 36
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-dev-menu'
            Provider = 'azdo'
            ExpectedText = 'Edit DEV environment'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a branch mapping'; Input = "$arrowDown`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'main' }
                [ordered]@{ clickText = 'Edit DEV environment' }
            )
            WebWaitText = 'Enable DEV environment'
        },
        [pscustomobject]@{
            Name = 'azdo-dev-environment-selection'
            Provider = 'azdo'
            ExpectedText = 'Contoso Development'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a branch mapping'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = 'Edit DEV environment'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment - Not enabled'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment (recommended)'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment - Enabled'; Input = "$([char]27)[B`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'main' }
                [ordered]@{ clickText = 'Edit DEV environment' }
                [ordered]@{ waitText = 'Enable DEV environment' }
                [ordered]@{ clickText = 'Enable DEV environment' }
                [ordered]@{ clickText = 'Enable DEV environment (recommended)' }
                [ordered]@{ waitText = 'Dataverse environment' }
                [ordered]@{ clickText = 'Dataverse environment' }
            )
            WebWaitText = 'Contoso Development'
        },
        [pscustomobject]@{
            Name = 'azdo-credentials'
            Provider = 'azdo'
            ExpectedText = 'Reuse: Example deployment credential'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-authentication-type'
            Provider = 'azdo'
            ExpectedText = 'Workload Identity Federation (recommended, no secrets)'
            Rows = 32
            Interactions = @([pscustomobject]@{ WaitForText = 'Select Service Principal credentials'; Input = "`r" })
            WebActions = @(
                [ordered]@{ clickText = 'Create new App Registration (Entra ID)' }
            )
            WebWaitText = 'Select authentication type'
        },
        [pscustomobject]@{
            Name = 'azdo-manual-instructions'
            Provider = 'azdo'
            ExpectedText = 'Grant admin consent'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-validation-wrong-federated-credential'
            Provider = 'azdo'
            ExpectedText = 'none use the Azure DevOps issuer'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-validation-wrong-federated-subject'
            Provider = 'azdo'
            ExpectedText = 'not the required subject'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-service-account'
            Provider = 'azdo'
            ExpectedText = 'Reuse: automation@example.invalid'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-deployment-environment-selection'
            Provider = 'azdo'
            ExpectedText = 'Contoso Test'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-deployment-short-name'
            Provider = 'azdo'
            ExpectedText = 'Enter a short name for this environment >'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-deployment-environment-plan'
            Provider = 'azdo'
            ExpectedText = 'Contoso Test'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-setup-change-review'
            Provider = 'common'
            ExpectedText = 'Create variable AZURE_CLIENT_ID'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-setup-change-action-detail'
            Provider = 'common'
            ExpectedText = 'Target: example-org/sample-app/PROD'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Create variable AZURE_CLIENT_ID'
                    SelectText = 'Create variable AZURE_CLIENT_ID'
                }
            )
            WebActions = @([ordered]@{ clickText = 'Create variable AZURE_CLIENT_ID' })
            WebWaitText = 'Affected resource'
        },
        [pscustomobject]@{
            Name = 'azdo-setup-change-review'
            Provider = 'azdo'
            ExpectedText = 'Update variable DATAVERSEENVVAR_contoso_apiurl'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-setup-change-action-detail'
            Provider = 'azdo'
            ExpectedText = 'Target: Example project/Environment-PROD'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Update variable DATAVERSEENVVAR_contoso_apiurl'
                    SelectText = 'Update variable DATAVERSEENVVAR_contoso_apiurl'
                }
            )
            WebActions = @([ordered]@{ clickText = 'Update variable DATAVERSEENVVAR_contoso_apiurl' })
            WebWaitText = 'Affected resource'
        },
        [pscustomobject]@{
            Name = 'azdo-variable-group-seed-action-detail'
            Provider = 'azdo'
            ExpectedText = 'Target: Example project/Environment-PROD'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Create variable group'
                    SelectText = 'Create variable group'
                }
            )
            WebActions = @([ordered]@{ clickText = 'Create variable group' })
            WebWaitText = 'Affected resource'
        },
        [pscustomobject]@{
            Name = 'github-setup-action-results'
            Provider = 'common'
            ExpectedText = 'Setup action results'
            Rows = 60
            Interactions = @()
            WebWaitText = 'Setup action results'
            HasPromptHelp = $false
        },
        [pscustomobject]@{
            Name = 'azdo-setup-action-results'
            Provider = 'common'
            ExpectedText = 'Setup action results'
            Rows = 60
            Interactions = @()
            WebWaitText = 'Setup action results'
            HasPromptHelp = $false
        },
        [pscustomobject]@{
            Name = 'setup-action-results-stopped'
            Provider = 'common'
            ExpectedText = 'Setup stopped'
            Rows = 44
            Interactions = @()
            WebWaitText = 'Setup action results'
            HasPromptHelp = $false
        },
        [pscustomobject]@{
            Name = 'preview-dataverse-access-warning'
            Provider = 'common'
            ExpectedText = 'Warning: could not check Dataverse access'
            Rows = 32
            Interactions = @()
            WebWaitText = 'Warning: could not check Dataverse access'
        },
        [pscustomobject]@{
            Name = 'setup-change-side-by-side-diff'
            Provider = 'common'
            HasPromptHelp = $false
            ExpectedText = 'Up/Down=scroll'
            Rows = 32
            Interactions = @()
        }
    )

    # Guides share most setup screens, but the browser header names the provider, so
    # each provider gets its own copy of the shared screens.
    $sharedAzDoSceneNames = @(
        'setup-mode-choice'
        'shared-repository-only-create-menu'
        'shared-repository-only-create-completion'
        'shared-upstream-repository-prompt'
        'shared-upstream-release-picker'
        'shared-upstream-authentication'
        'branch-strategy'
        'branch-name'
        'branch-mapping'
        'branch-environment-selection'
        'environment-detail-menu'
        'service-account-business-unit'
        'service-account-business-unit-name'
        'solutions-configuration'
        'd365-apps-source-branch'
        'd365-apps-configuration'
        'd365-apps-add-app'
        'd365-apps-app-actions'
        'setup-change-side-by-side-diff'
        'validation-application-not-found'
        'validation-missing-dataverse-permission'
        'validation-missing-enterprise-app'
        'validation-missing-credentials'
        'validation-expired-secret'
        'validation-check-failed'
    )
    $sharedScenes = @($scenes)
    foreach ($sharedSceneName in $sharedAzDoSceneNames) {
        $sourceScene = @($sharedScenes | Where-Object { $_.Name -eq $sharedSceneName })
        if ($sourceScene.Count -ne 1) {
            throw "Shared screenshot scene '$sharedSceneName' must be defined exactly once."
        }
        $variant = $sourceScene[0].PSObject.Copy()
        $variant.Name = "azdo-$sharedSceneName"
        $variant.Provider = 'azdo'
        $variant | Add-Member -NotePropertyName 'BodyName' -NotePropertyValue $sharedSceneName -Force
        $scenes += $variant
    }

    return $scenes
}

function Resolve-CaptureScene {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][string]$SceneName)

    $scenes = @(Get-CaptureScene)
    if ([string]::IsNullOrWhiteSpace($SceneName)) {
        return $scenes
    }

    $selectedScenes = @($scenes | Where-Object { $_.Name -ieq $SceneName })
    if ($selectedScenes.Count -eq 0) {
        throw "Unknown screenshot scene '$SceneName'. Run with -ListScenes to see valid names."
    }

    return $selectedScenes
}

function Get-RepositoryRoot {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$StartPath)

    $directory = Get-Item -LiteralPath $StartPath -ErrorAction Stop
    if (-not $directory.PSIsContainer) {
        $directory = $directory.Directory
    }

    while ($null -ne $directory) {
        $setupCommonPath = Join-Path $directory.FullName 'setup/setup-common.ps1'
        $setupDocsPath = Join-Path $directory.FullName 'docs/setup'
        if ((Test-Path -LiteralPath $setupCommonPath -PathType Leaf) -and
            (Test-Path -LiteralPath $setupDocsPath -PathType Container)) {
            return $directory.FullName
        }
        $directory = $directory.Parent
    }

    throw "Could not locate the repository root above '$StartPath'."
}

function ConvertTo-PowerShellLiteral {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Value)

    return "'" + $Value.Replace("'", "''") + "'"
}

function Get-CaptureHarness {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$Provider,
        [Parameter(Mandatory)][string]$SceneName,
        [Parameter()][ValidateSet('Web', 'Console')][string]$Mode = 'Console',
        [Parameter()][AllowEmptyString()][string]$Section = ''
    )

    $harnessTemplate = @'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$repoRoot = {{REPO_ROOT}}
$provider = {{PROVIDER}}
$scene = {{SCENE}}
$captureMode = {{MODE}}
$captureSection = {{SECTION}}
. (Join-Path $repoRoot 'setup/setup-common.ps1')
$script:ALM4DataverseRef = 'stable'
$script:ALM4DataverseVersion = 'v0.0.0'
$script:SetupDefaultHelpDocRelativePath = switch ($provider) {
    'github' { 'docs/setup/automated-setup.md' }
    'azdo' { 'docs/setup/automated-setup.md' }
    'gitlab' { 'docs/setup/automated-setup.md' }
    default { 'docs/config/alm-config.md' }
}

if ($provider -ne 'common') {
    . (Join-Path $repoRoot "setup/setup-$provider.ps1")
}

function Get-VSTeamServiceEndpoint {
    [CmdletBinding()]
    param([Parameter()][string]$ProjectName)
    return @()
}

function Get-AuthToken {
    [CmdletBinding()]
    param(
        [Parameter()][string]$ResourceUrl,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$PreferredUsername,
        [Parameter()][switch]$ForceInteractive,
        [Parameter()][switch]$ListAccountsOnly
    )

    if ($ListAccountsOnly) {
        return @('automation@example.invalid')
    }

    return [pscustomobject]@{
        AccessToken = 'example-access-token'
        Username = 'automation@example.invalid'
    }
}

function Invoke-RestMethod {
    [CmdletBinding()]
    param(
        [Parameter()][string]$Uri,
        [Parameter()][System.Collections.IDictionary]$Headers,
        [Parameter()][string]$Method,
        [Parameter()][string]$Body
    )

    if ($Uri.Contains('/_apis/profile/profiles/me')) {
        return [pscustomobject]@{ publicAlias = 'example-member' }
    }
    if ($Uri.Contains('/_apis/accounts?')) {
        return [pscustomobject]@{
            value = @(
                [pscustomobject]@{
                    accountName = 'Example organization'
                    accountId = 'example-organization-id'
                    accountUri = 'https://dev.azure.com/example-organization'
                }
            )
        }
    }

    $dataverseRequiredResourceAccess = @(
        [pscustomobject]@{
            resourceAppId  = '00000007-0000-0000-c000-000000000000'
            resourceAccess = @(
                [pscustomobject]@{
                    id   = '78ce3f0f-a1ce-49c2-8cde-64b5c0896db4'
                    type = 'Scope'
                }
            )
        }
    )
    $validationScenarios = @{
        '00000000-0000-0000-0000-0000000000a1' = [pscustomobject]@{
            DisplayName             = 'Example missing application'
            HasApplication          = $false
            HasServicePrincipal     = $false
            PasswordCredentials     = @()
            FederatedCredentials    = @()
            RequiredResourceAccess  = @()
            FailApplicationRead     = $false
        }
        '00000000-0000-0000-0000-0000000000a2' = [pscustomobject]@{
            DisplayName             = 'Example app without enterprise application'
            HasApplication          = $true
            HasServicePrincipal     = $false
            RequiredResourceAccess  = $dataverseRequiredResourceAccess
            PasswordCredentials     = @(
                [pscustomobject]@{
                    displayName = 'current-secret'
                    endDateTime = (Get-Date).AddYears(1).ToString('o')
                }
            )
            FederatedCredentials    = @()
            FailApplicationRead     = $false
        }
        '00000000-0000-0000-0000-0000000000a3' = [pscustomobject]@{
            DisplayName             = 'Example app without credentials'
            HasApplication          = $true
            HasServicePrincipal     = $true
            RequiredResourceAccess  = $dataverseRequiredResourceAccess
            PasswordCredentials     = @()
            FederatedCredentials    = @()
            FailApplicationRead     = $false
        }
        '00000000-0000-0000-0000-0000000000a4' = [pscustomobject]@{
            DisplayName             = 'Example app with expired secret'
            HasApplication          = $true
            HasServicePrincipal     = $true
            RequiredResourceAccess  = $dataverseRequiredResourceAccess
            PasswordCredentials     = @(
                [pscustomobject]@{
                    displayName = 'expired-secret'
                    endDateTime = (Get-Date).AddDays(-1).ToString('o')
                }
            )
            FederatedCredentials    = @()
            FailApplicationRead     = $false
        }
        '00000000-0000-0000-0000-0000000000a5' = [pscustomobject]@{
            DisplayName             = 'Example app with wrong federated credentials'
            HasApplication          = $true
            HasServicePrincipal     = $true
            RequiredResourceAccess  = $dataverseRequiredResourceAccess
            PasswordCredentials     = @()
            FederatedCredentials    = @(
                [pscustomobject]@{
                    id        = 'federated-wrong-audience'
                    name      = 'wrong-audience'
                    issuer    = 'https://token.actions.githubusercontent.com'
                    audiences = @('api://WrongAudience')
                }
                [pscustomobject]@{
                    id        = 'federated-wrong-audience-azdo'
                    name      = 'wrong-audience-azdo'
                    issuer    = 'https://vstoken.dev.azure.com/example'
                    audiences = @('api://WrongAudience')
                }
                [pscustomobject]@{
                    id        = 'federated-wrong-issuer'
                    name      = 'wrong-issuer'
                    issuer    = 'https://example.invalid/token'
                    audiences = @('api://AzureADTokenExchange')
                }
            )
            FailApplicationRead     = $false
        }
        '00000000-0000-0000-0000-0000000000a6' = [pscustomobject]@{
            DisplayName             = 'Example unreadable application'
            HasApplication          = $true
            HasServicePrincipal     = $true
            RequiredResourceAccess  = $dataverseRequiredResourceAccess
            PasswordCredentials     = @()
            FederatedCredentials    = @()
            FailApplicationRead     = $true
        }
        '00000000-0000-0000-0000-0000000000a7' = [pscustomobject]@{
            DisplayName             = 'Example app without Dataverse permission'
            HasApplication          = $true
            HasServicePrincipal     = $true
            RequiredResourceAccess  = @()
            PasswordCredentials     = @(
                [pscustomobject]@{
                    displayName = 'current-secret'
                    endDateTime = (Get-Date).AddYears(1).ToString('o')
                }
            )
            FederatedCredentials    = @()
            FailApplicationRead     = $false
        }
        '00000000-0000-0000-0000-0000000000a8' = [pscustomobject]@{
            DisplayName             = 'Example app with wrong federated subject'
            HasApplication          = $true
            HasServicePrincipal     = $true
            RequiredResourceAccess  = $dataverseRequiredResourceAccess
            PasswordCredentials     = @()
            FederatedCredentials    = @(
                [pscustomobject]@{
                    id        = 'federated-wrong-subject-github'
                    name      = 'wrong-subject-github'
                    issuer    = 'https://token.actions.githubusercontent.com'
                    subject   = 'repo:example-owner/example-repository:environment:Other'
                    audiences = @('api://AzureADTokenExchange')
                }
                [pscustomobject]@{
                    id        = 'federated-wrong-subject-azdo'
                    name      = 'wrong-subject-azdo'
                    issuer    = 'https://vstoken.dev.azure.com/example'
                    subject   = 'sc://example-organization/Example project/Other'
                    audiences = @('api://AzureADTokenExchange')
                }
            )
            FailApplicationRead     = $false
        }
    }
    foreach ($scenarioId in $validationScenarios.Keys) {
        $scenario = $validationScenarios[$scenarioId]
        if ($Uri.Contains("/applications?`$filter=appId eq '$scenarioId'")) {
            if ($scenario.FailApplicationRead) {
                throw 'Microsoft Graph is unavailable for this example application.'
            }
            if (-not $scenario.HasApplication) {
                return [pscustomobject]@{ value = @() }
            }
            return [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        id                     = "$scenarioId-object"
                        appId                  = $scenarioId
                        displayName            = $scenario.DisplayName
                        passwordCredentials    = @($scenario.PasswordCredentials)
                        requiredResourceAccess = @($scenario.RequiredResourceAccess)
                    }
                )
            }
        }
        if ($Uri.Contains("/servicePrincipals?`$filter=appId eq '$scenarioId'")) {
            if ($scenario.HasServicePrincipal) {
                return [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            id          = "$scenarioId-service-principal"
                            appId       = "$scenarioId"
                            displayName = $scenario.DisplayName
                        }
                    )
                }
            }
            return [pscustomobject]@{ value = @() }
        }
        if ($Uri.Contains("/applications/$scenarioId-object/federatedIdentityCredentials")) {
            return [pscustomobject]@{ value = @($scenario.FederatedCredentials) }
        }
    }

    return [pscustomobject]@{ value = @() }
}

function Set-VSTeamAccount {
    [CmdletBinding()]
    param(
        [Parameter()][string]$Account,
        [Parameter()][System.Security.SecureString]$SecurePersonalAccessToken,
        [Parameter()][switch]$UseBearerToken,
        [Parameter()][switch]$Force
    )
}

function Set-VSTeamDefaultProject {
    [CmdletBinding()]
    param([Parameter()][string]$Project)
}

function Get-VSTeamProject {
    [CmdletBinding()]
    param()
    return @([pscustomobject]@{ Name = 'Example project'; Id = 'example-project' })
}

function Get-VSTeamGitRepository {
    [CmdletBinding()]
    param([Parameter()][string]$ProjectName)

    if ($ProjectName -ne 'Example project') {
        return @()
    }

    if ($script:scene -in @('azdo-project-selection', 'azdo-main-repository-selection')) {
        return @(
            [pscustomobject]@{
                Id = 'example-contoso-crm-repository'
                Name = 'contoso-crm'
                defaultBranch = 'refs/heads/main'
            }
        )
    }

    if ($script:scene -eq 'azdo-shared-repository-selection') {
        return @(
            [pscustomobject]@{
                Id = 'example-alm-template-repository'
                Name = 'ALM4Dataverse-templates'
                defaultBranch = 'refs/heads/main'
            }
        )
    }

    return @()
}

function Add-VSTeamGitRepository {
    [CmdletBinding()]
    param(
        [Parameter()][string]$ProjectName,
        [Parameter()][string]$Name
    )
    return [pscustomobject]@{
        Id = 'example-created-repository'
        Name = $Name
        defaultBranch = 'refs/heads/main'
    }
}

function New-EntraIdApplication {
    [CmdletBinding()]
    param(
        [Parameter()][string]$DisplayName,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$AuthType,
        [Parameter()][switch]$CreateNew,
        [Parameter()][ValidateSet('GitHub', 'AzureDevOps')][string]$Provider = 'GitHub'
    )
    $null = @($CreateNew, $Provider)
    return [pscustomobject]@{
        Name = $DisplayName
        ApplicationId = 'example-app'
        ApplicationObjectId = 'example-object'
        TenantId = $TenantId
        AuthType = $AuthType
        ClientSecret = $null
        IsExistingServiceConnection = $false
    }
}

function Get-SetupPowerPlatformEnvironmentCatalog {
    [CmdletBinding()]
    param(
        [Parameter()][switch]$ForceRefresh,
        [Parameter()][switch]$ShowStatus
    )
    $null = @($ForceRefresh, $ShowStatus)
    return @(
        [pscustomobject]@{
            PowerPlatformEnvironmentId = '11111111-1111-1111-1111-111111111111'
            FriendlyName               = 'Contoso Development'
            HasDataverse               = $true
            DataverseUrl               = 'https://contoso-development.crm.dynamics.com'
        },
        [pscustomobject]@{
            PowerPlatformEnvironmentId = '22222222-2222-2222-2222-222222222222'
            FriendlyName               = 'Contoso Portal'
            HasDataverse               = $false
            DataverseUrl               = ''
        },
        [pscustomobject]@{
            PowerPlatformEnvironmentId = '33333333-3333-3333-3333-333333333333'
            FriendlyName               = 'Contoso Test'
            HasDataverse               = $true
            DataverseUrl               = 'https://contoso-test.crm.dynamics.com'
        }
    )
}

$script:dataverseEnvironmentCatalog = @(
    [pscustomobject]@{
        FriendlyName = 'Contoso Development'
        UniqueName = 'contosodevelopment'
        Endpoints = @{ WebApplication = 'https://contoso-development.crm.dynamics.com' }
    },
    [pscustomobject]@{
        FriendlyName = 'Contoso Test'
        UniqueName = 'contosotest'
        Endpoints = @{ WebApplication = 'https://contoso-test.crm.dynamics.com' }
    },
    [pscustomobject]@{
        FriendlyName = 'Contoso UAT'
        UniqueName = 'contosouat'
        Endpoints = @{ WebApplication = 'https://contoso-uat.crm.dynamics.com' }
    },
    [pscustomobject]@{
        FriendlyName = 'Contoso Production'
        UniqueName = 'contosoproduction'
        Endpoints = @{ WebApplication = 'https://contoso-production.crm.dynamics.com' }
    }
)

$credential = [pscustomobject]@{
    Name = 'Example deployment credential'
    ApplicationId = 'example-app'
    ApplicationObjectId = $null
    TenantId = 'example.invalid'
    AuthType = 'WIF'
    ClientSecret = $null
    IsExistingServiceConnection = $false
}
$serviceAccount = 'automation@example.invalid'
$developmentEnvironment = [pscustomobject]@{
    ShortName = 'Dev-main'
    FriendlyName = 'Contoso Development'
    Url = 'https://contoso-development.crm.dynamics.com'
    Credentials = $credential
    ServiceAccountUPN = $serviceAccount
}
$testEnvironment = [pscustomobject]@{
    ShortName = 'TEST'
    FriendlyName = 'Contoso Test'
    Url = 'https://contoso-test.crm.dynamics.com'
    Credentials = $credential
    ServiceAccountUPN = $serviceAccount
}
$uatEnvironment = [pscustomobject]@{
    ShortName = 'UAT'
    FriendlyName = 'Contoso UAT'
    Url = 'https://contoso-uat.crm.dynamics.com'
    Credentials = $credential
    ServiceAccountUPN = $serviceAccount
}
$productionEnvironment = [pscustomobject]@{
    ShortName = 'PROD'
    FriendlyName = 'Contoso Production'
    Url = 'https://contoso-production.crm.dynamics.com'
    Credentials = $credential
    ServiceAccountUPN = $serviceAccount
}
$developBranchDevEnvironment = [pscustomobject]@{
    ShortName = 'Dev-develop'
    FriendlyName = $developmentEnvironment.FriendlyName
    Url = $developmentEnvironment.Url
    Credentials = $credential
    ServiceAccountUPN = $serviceAccount
}
$script:newRepositoryBranchMenuStates = @(
    [pscustomobject]@{
        BranchName = 'main'
        DeploymentEnvironments = @()
    }
)
$script:existingRepositoryBranchMenuStates = @(
    [pscustomobject]@{
        BranchName = 'main'
        DevEnvironmentConfiguration = $developmentEnvironment
        ExistingDevEnvironment = $null
        DeploymentEnvironments = @($productionEnvironment)
    }
    [pscustomobject]@{
        BranchName = 'develop'
        DevEnvironmentConfiguration = $developBranchDevEnvironment
        ExistingDevEnvironment = $null
        DeploymentEnvironments = @($testEnvironment)
    }
)
$emptyMainBranch = [pscustomobject]@{
    BranchName = 'main'
    DevEnvironmentConfiguration = $null
    ExistingDevEnvironment = $null
    Environments = @()
}
$devEnvironmentEditor = {
    param($allMappings, $mapping)

    $branchName = [string]$mapping.BranchName
    Write-Section -Message "DEV environment for branch '$branchName'"
    if ($provider -eq 'github') {
        Write-Host "Preparing GitHub environment 'Dev-$branchName' for the DEV Dataverse environment." -ForegroundColor Green
        Write-Host ''
    }

    # The menu scenes show every step unconfigured. Selection scenes prefill credentials
    # and ownership so a later scene can finish the detail menu after picking Dataverse.
    $initialConfiguration = if ($scene -in @('github-dev-menu', 'azdo-dev-menu')) {
        $mapping.DevEnvironmentConfiguration
    }
    else {
        [pscustomobject]@{
            ShortName         = "Dev-$branchName"
            Credentials       = $credential
            ServiceAccountUPN = $serviceAccount
        }
    }

    $selectPrompt = if ($provider -eq 'github') {
        "Select the DEV Dataverse environment for branch '$branchName'"
    }
    else {
        "Select the DEV environment for branch '$branchName'"
    }
    $environmentConfiguration = Invoke-SetupEnvironmentConfigurationWizard `
        -Title "Configure DEV environment for branch '$branchName'" `
        -InitialConfiguration $initialConfiguration `
        -InitialTargetName "Dev-$branchName" `
        -TargetNameStepName 'Target name' `
        -TargetNameIsFixed `
        -OptionalConfiguration:(-not $mapping.DevEnvironmentConfiguration) `
        -SelectDataverseEnvironmentAction {
            $selectedEnvironment = Select-DataverseEnvironment -Prompt $selectPrompt
            if ($null -eq $selectedEnvironment) {
                return $null
            }
            return [pscustomobject]@{
                FriendlyName = $selectedEnvironment.FriendlyName
                Url = $selectedEnvironment.Endpoints['WebApplication']
            }
        }.GetNewClosure() `
        -SelectCredentialsAction { $credential } `
        -SelectServiceAccountAction { $serviceAccount } `
        -SelectServiceAccountBusinessUnitAction { '' } `
        -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
        -HelpRef $script:ALM4DataverseRef
    if ($null -eq $environmentConfiguration) {
        return $null
    }
    return $environmentConfiguration
}.GetNewClosure()

$deploymentEnvironmentEditor = {
    param($allMappings, $mapping)

    $branchName = [string]$mapping.BranchName
    $selectedEnvironment = Select-DataverseEnvironment `
        -Prompt "Select a deployment environment for branch '$branchName'" `
        -ExcludeUrl ([string]$mapping.DevEnvironmentConfiguration.Url)
    if ($null -eq $selectedEnvironment) {
        throw "No deployment environment selected for branch '$branchName'."
    }

    $shortName = switch ([string]$selectedEnvironment.UniqueName) {
        'contosotest' { 'TEST' }
        'contosouat' { 'UAT' }
        'contosoproduction' { 'PROD' }
        default { throw "No deployment short name is configured for '$($selectedEnvironment.FriendlyName)'." }
    }
    return [pscustomobject]@{
        ShortName = $shortName
        FriendlyName = $selectedEnvironment.FriendlyName
        Url = $selectedEnvironment.Endpoints['WebApplication']
        Credentials = $credential
        ServiceAccountUPN = $serviceAccount
    }
}.GetNewClosure()

if ($captureMode -eq 'Web') {
    $captureWebProvider = switch ($provider) {
        'azdo' { 'Azure DevOps' }
        'gitlab' { 'GitLab' }
        default { 'GitHub' }
    }
    $captureWebTitle = switch ($captureWebProvider) {
        'Azure DevOps' { 'Azure DevOps setup' }
        'GitLab' { 'GitLab CI setup' }
        default { 'GitHub Actions setup' }
    }
    $captureWebHost = Initialize-SetupWebHost `
        -Provider $captureWebProvider `
        -ProductVersion $script:ALM4DataverseVersion `
        -Title $captureWebTitle `
        -Reference $script:ALM4DataverseRef `
        -DefaultHelpDocRelativePath $script:SetupDefaultHelpDocRelativePath `
        -NoBrowser `
        -NoLauncherHandshake
    if (-not [string]::IsNullOrWhiteSpace($captureSection)) {
        Write-Section -Message $captureSection
    }
    Publish-SetupWebIdentity -ProductVersion $script:ALM4DataverseVersion -Reference $script:ALM4DataverseRef
    [Console]::Out.WriteLine("CAPTURE-WEB-URL:$($captureWebHost.Url)")
    [Console]::Out.Flush()
}

function Get-CaptureStepHelpPage {
    # Reads each step's help page from the setup source, so captured links match real setup.
    $pages = @{}
    foreach ($path in @('setup/github/branch-aware-setup.ps1', 'setup/azdo/branch-aware-setup.ps1', 'setup-github.ps1', 'setup-azdo.ps1')) {
        $source = Get-Content -LiteralPath (Join-Path $repoRoot $path) -Raw
        foreach ($match in [regex]::Matches($source, "Name = '(?<name>[^']+)'\r?\n(?:\s+Help = [^\r\n]+\r?\n)?\s+HelpDocRelativePath = '(?<page>[^']+)'")) {
            $pages[$match.Groups['name'].Value] = $match.Groups['page'].Value
        }
    }
    return $pages
}

function Invoke-CaptureWizard {
    # Runs the real wizard with the help pages that the setup entry points pass to it.
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][array]$Steps,
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter(ValueFromRemainingArguments)][object[]]$RemainingArguments
    )

    $pages = Get-CaptureStepHelpPage
    foreach ($step in $Steps) {
        if ($step.PSObject.Properties.Name -notcontains 'HelpDocRelativePath' -and $pages.ContainsKey([string]$step.Name)) {
            $step | Add-Member -NotePropertyName HelpDocRelativePath -NotePropertyValue $pages[[string]$step.Name]
        }
    }
    if ([string]::IsNullOrWhiteSpace($HelpDocRelativePath)) {
        $script:existingSetupMode = $scene -notlike '*-menu-new-repository'
        $platform = if ($Title -like 'Azure DevOps*') { 'azdo' } else { 'github' }
        $HelpDocRelativePath = Get-SetupMainHelpDocPath -Platform $platform
    }
    $wizardArguments = @{}
    for ($index = 0; $index -lt $RemainingArguments.Count; $index++) {
        $name = ([string]$RemainingArguments[$index]).TrimStart('-').TrimEnd(':')
        $hasValue = $index + 1 -lt $RemainingArguments.Count -and -not ($RemainingArguments[$index + 1] -is [string] -and $RemainingArguments[$index + 1] -like '-*')
        $wizardArguments[$name] = if ($hasValue) { $index++; $RemainingArguments[$index] } else { $true }
    }
    Invoke-SetupWizard -Title $Title -Steps $Steps -HelpDocRelativePath $HelpDocRelativePath @wizardArguments
}

function Invoke-CaptureEditorPrompt {
    param(
        [Parameter(Mandatory)][scriptblock]$Action,
        [Parameter()][string]$StepName = 'Configure data',
        [Parameter()][string]$StepSummary = '1 entry: contoso_setting -> data/contoso_setting'
    )

    $editorPromptSteps = @(
        [pscustomobject]@{
            Name = $StepName
            Summary = $StepSummary
            IsComplete = $true
            Action = $Action
        }
    )
    Invoke-CaptureWizard `
        -Title 'GitHub Actions ALM4Dataverse setup' `
        -Steps $editorPromptSteps `
        -PreviewAction {} `
        -ApplyAction {} | Out-Null
}

function Get-CaptureSolutionCheckerSettings {
    [ordered]@{
        enabled           = $true
        failThreshold     = 'High'
        excludedFiles     = @('CanvasApps/**/*.msapp', 'WebResources/**/*.png')
        maxParallel       = 4
    }
}

function Get-CaptureSolutionSceneData {
    $solutions = @(
        [pscustomobject]@{ friendlyname = 'Contoso Core'; uniquename = 'contoso_core' }
        [pscustomobject]@{ friendlyname = 'Contoso Sales'; uniquename = 'contoso_sales' }
        [pscustomobject]@{ friendlyname = 'Contoso Service'; uniquename = 'contoso_service' }
    )
    $settings = @{
        contoso_core    = @{ name = 'contoso_core'; deployUnmanaged = $false }
        contoso_sales   = @{
            name                       = 'contoso_sales'
            deployUnmanaged            = $false
            serviceAccountUpnConfigKey = 'DataverseServiceAccountUpn'
            codeApps                   = @('code-apps/customer-portal')
            codeAppPublishMethod       = 'solution'
            solutionCheck              = @{ enabled = $true; ruleSet = 'none' }
        }
        contoso_service = @{ name = 'contoso_service'; deployUnmanaged = $true }
    }
    return [pscustomobject]@{ Solutions = $solutions; Settings = $settings }
}

function Invoke-CaptureD365AppsScene {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$SceneName)

    $branchStates = @(
        [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = [pscustomobject]@{
                Url = 'https://contoso-development.crm.dynamics.com'
                FriendlyName = 'Contoso Development'
            }
        }
        [pscustomobject]@{
            BranchName = 'develop'
            DevEnvironmentConfiguration = [pscustomobject]@{
                Url = 'https://contoso-test.crm.dynamics.com'
                FriendlyName = 'Contoso Test'
            }
        }
    )
    $applications = @(
        [ordered]@{ uniqueName = 'msdyn_SalesApp'; minimumVersion = '1.2.3.4' }
        [ordered]@{ uniqueName = 'msdyn_CustomerService' }
    )
    if ($SceneName -eq 'd365-apps-source-branch') {
        Invoke-SetupD365AppConfigurationEditor `
            -InitialApps $applications `
            -BranchStates $branchStates `
            -HelpDocRelativePath 'docs/setup/d365-apps.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
        return
    }

    $originalInventory = (Get-Item Function:\Get-SetupD365AppInventory).ScriptBlock
    [void](Set-Item Function:\Get-SetupD365AppInventory -Value {
        param(
            [Parameter()][string]$EnvironmentUrl,
            [Parameter()][string]$TenantId
        )

        [pscustomobject]@{
            EnvironmentId = 'example-environment-id'
            Packages = @(
                [pscustomobject]@{ UniqueName = 'msdyn_SalesApp'; DisplayName = 'Sales Hub'; Version = '1.2.3.4' }
                [pscustomobject]@{ UniqueName = 'msdyn_CustomerService'; DisplayName = 'Customer Service Hub'; Version = '2.3.4.5' }
                [pscustomobject]@{ UniqueName = 'msdyn_FieldService'; DisplayName = 'Field Service'; Version = '3.4.5.6' }
            )
        }
    })
    try {
        switch ($SceneName) {
            'd365-apps-configuration' {
                Invoke-SetupD365AppConfigurationEditor `
                    -InitialApps $applications `
                    -BranchStates @($branchStates[0]) `
                    -HelpDocRelativePath 'docs/setup/d365-apps.md' `
                    -HelpRef $script:ALM4DataverseRef | Out-Null
            }
            'd365-apps-add-app' {
                Invoke-SetupD365AppConfigurationEditor `
                    -InitialApps $applications `
                    -BranchStates @($branchStates[0]) `
                    -InitialAction Add `
                    -HelpDocRelativePath 'docs/setup/d365-apps.md' `
                    -HelpRef $script:ALM4DataverseRef | Out-Null
            }
            'd365-apps-app-actions' {
                Invoke-SetupD365AppConfigurationEditor `
                    -InitialApps $applications `
                    -BranchStates @($branchStates[0]) `
                    -InitialAppName 'msdyn_SalesApp' `
                    -HelpDocRelativePath 'docs/setup/d365-apps.md' `
                    -HelpRef $script:ALM4DataverseRef | Out-Null
            }
        }
    }
    finally {
        [void](Set-Item Function:\Get-SetupD365AppInventory -Value $originalInventory)
    }
}

switch ($scene) {
    'setup-version-upgrade-choice' {
        $null = Invoke-SetupVersionPreflight -Ref 'v1.26.1'
    }
    'setup-version-floating-choice' {
        $null = Invoke-SetupVersionPreflight -Ref 'main'
    }
    { $_ -in @('github-menu-version-gated', 'azdo-menu-version-gated') } {
        $isGitHubGated = $scene.StartsWith('github-', [StringComparison]::Ordinal)
        $gatedVersionState = Resolve-AlmSetupVersionState -Ref 'v1.26.1'
        $gatedStepReason = { param($FeatureName, [string[]]$Capability) Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.26.1') -Capability $Capability -FeatureName $FeatureName }
        $gatedSetupSteps = @(
            [pscustomobject]@{
                Name = if ($isGitHubGated) { 'Select shared workflow repository' } else { 'Select shared repository' }
                Summary = if ($isGitHubGated) { 'example-org/ALM4Dataverse (v1.26.1)' } else { 'ALM4Dataverse (v1.26.1)' }
                Warning = @($gatedVersionState.Warnings | ForEach-Object { "Version: $_" })
                Action = {}
                IsComplete = $true
            }
            [pscustomobject]@{
                Name = 'Configure Dataverse requirement'
                Summary = 'Requires Dataverse: Yes'
                UnavailableReason = (& $gatedStepReason 'Configure Dataverse requirement' @('dataverse-requirement'))
                Action = {}
                IsComplete = $true
            }
            [pscustomobject]@{
                Name = 'Choose branches and environments'
                Summary = 'main: Dev-main; TEST'
                Action = {}
                IsComplete = $true
            }
            [pscustomobject]@{
                Name = 'Configure solutions'
                Summary = '1 solution: ContosoCore'
                Action = {}
                IsOptional = $true
            }
            [pscustomobject]@{
                Name = 'Configure Dynamics 365 apps'
                Summary = 'Not configured'
                UnavailableReason = (& $gatedStepReason 'Configure Dynamics 365 apps' @('d365-apps'))
                Action = {}
                IsOptional = $true
            }
            [pscustomobject]@{
                Name = 'Configure Solution Checker'
                Summary = 'Not configured'
                UnavailableReason = (& $gatedStepReason 'Configure Solution Checker' @('solution-check'))
                Action = {}
                IsOptional = $true
            }
            [pscustomobject]@{
                Name = 'Configure data'
                Summary = '1 entry: contoso_setting'
                Action = {}
                IsOptional = $true
            }
            [pscustomobject]@{
                Name = 'Configure SharePoint PnP templates'
                Summary = 'Not configured'
                UnavailableReason = (& $gatedStepReason 'Configure SharePoint PnP templates' @('sharepoint-pnp'))
                Action = {}
                IsOptional = $true
            }
            [pscustomobject]@{
                Name = 'Configure classic Power Pages sites'
                Summary = 'Not configured'
                UnavailableReason = (& $gatedStepReason 'Configure classic Power Pages sites' @('classic-pages'))
                Action = {}
                IsOptional = $true
            }
            [pscustomobject]@{
                Name = 'Advanced'
                Summary = 'Configuration ownership; runtime dependencies; build, export and deployment tuning; Bicep/Terraform modules'
                Action = {}
                IsOptional = $true
            }
        )
        Invoke-CaptureWizard `
            -Title $(if ($isGitHubGated) { 'GitHub Actions ALM4Dataverse setup' } else { 'Azure DevOps ALM4Dataverse setup' }) `
            -Steps $gatedSetupSteps `
            -PreviewAction {} `
            -ApplyAction {}
    }
    'setup-mode-choice' {
        Select-FromMenu `
            -Title 'New or existing repository' `
            -ShowProductBrand `
            -Items @('Set up a new application repository', 'Configure an existing repository', 'Create a shared repository only', 'Update a shared repository only') `
            -PromptGuidanceLines @(
                'Choose whether this run should create a new application repository, configure one that already exists, create a shared repository copy, or only assess and update an existing shared repository copy without an application repository.'
                ) `
            -PromptGuidanceDocRelativePath 'docs/getting-started/prepare.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef
    }
    'shared-repository-only-create-menu' {
        $isAzDoCreation = $provider -eq 'azdo'
        $creationSteps = if ($isAzDoCreation) {
            @(
                [pscustomobject]@{ Name = 'Authenticate with Azure DevOps'; Summary = 'Signed in to Azure DevOps'; Action = {}; IsComplete = $true }
                [pscustomobject]@{ Name = 'Select Azure DevOps organization'; Summary = 'ExampleOrg'; Action = {}; IsComplete = $true }
                [pscustomobject]@{ Name = 'Configure new shared repository'; Summary = 'ExampleProject/ALM4Dataverse (new)'; Action = {}; IsComplete = $true }
            )
        }
        else {
            @(
                [pscustomobject]@{ Name = 'Authenticate with GitHub'; Summary = 'Signed in to GitHub'; Action = {}; IsComplete = $true }
                [pscustomobject]@{ Name = 'Configure new shared repository'; Summary = 'example-org/ALM4Dataverse (public fork)'; Action = {}; IsComplete = $true }
            )
        }
        Invoke-CaptureWizard `
            -Title $(if ($isAzDoCreation) { 'Azure DevOps shared repository creation' } else { 'GitHub shared repository creation' }) `
            -Steps $creationSteps `
            -PreviewAction { return $true } `
            -PreviewActionName 'Preview shared repository creation' `
            -RequirePreview `
            -ApplyAction { return $null } `
            -ApplyActionName 'Create shared repository' `
            -HelpDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository-only' | Out-Null
    }
    'shared-repository-only-create-completion' {
        $isAzDoCreation = $provider -eq 'azdo'
        if ($isAzDoCreation) {
            Show-SetupCompletionScreen `
                -Heading 'Shared repository created successfully!' `
                -AccessLabel 'Open the shared repository' `
                -AccessUrl 'https://dev.azure.com/ExampleOrg/ExampleProject/_git/ALM4Dataverse' `
                -SummaryValues ([ordered]@{
                    'Azure DevOps organization' = 'ExampleOrg'
                    'Azure DevOps project'      = 'ExampleProject'
                    'Shared repository'         = 'ALM4Dataverse'
                    'Shared branch'             = 'main'
                    'Template source'           = 'https://github.com/ALM4Dataverse/ALM4Dataverse.git'
                    'Target version'            = 'v1.2.3'
                    'Shared repository state'   = "Created and seeded from 'v1.2.3'."
                }) `
                -NextStepGuidance @(Get-SetupSharedRepositoryCreatedGuidance) `
                -NextStepLinks @(
                    @{ Label = 'Update the applications that use this copy'; Detail = 'An application on a fixed version does not change until you update it.'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/updating.md#update-an-application') },
                    @{ Label = 'Keep this copy up to date'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/shared-repository.md#keep-a-shared-copy-up-to-date') }
                )
        }
        else {
            Show-SetupCompletionScreen `
                -Heading 'Shared repository created successfully!' `
                -AccessLabel 'Open the shared repository' `
                -AccessUrl 'https://github.com/example-org/ALM4Dataverse' `
                -SummaryValues ([ordered]@{
                    'Shared repository'       = 'example-org/ALM4Dataverse'
                    'Repository type'         = 'Public fork'
                    'Shared branch'           = 'main'
                    'Shared reference'        = 'stable'
                    'Upstream repository'     = 'ALM4Dataverse/ALM4Dataverse'
                    'Target version'          = 'v1.2.3'
                    'Shared repository state' = "Created public fork and aligned to 'v1.2.3'."
                    'Actions access policy'   = "Verified 'public'"
                }) `
                -NextStepGuidance @(Get-SetupSharedRepositoryCreatedGuidance) `
                -NextStepLinks @(
                    @{ Label = 'Update the applications that use this copy'; Detail = 'An application on a fixed version does not change until you update it.'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/updating.md#update-an-application') },
                    @{ Label = 'Keep this copy up to date'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/shared-repository.md#keep-a-shared-copy-up-to-date') }
                )
        }
    }
    'shared-repository-only-menu' {
        Invoke-CaptureWizard `
            -Title 'GitHub shared repository setup' `
            -Steps @(
                [pscustomobject]@{ Name = 'Authenticate with GitHub'; Summary = 'Signed in to GitHub'; Action = {}; IsComplete = $true }
                [pscustomobject]@{ Name = 'Select shared repository'; Summary = 'example-org/ALM4Dataverse (main) <- contoso/shared-upstream (v1.37.0)'; Action = {}; IsComplete = $true }
                [pscustomobject]@{ Name = 'Assess shared repository update'; Summary = "Fast-forward from 'v1.37.0' is available."; Action = {}; IsComplete = $true }
                [pscustomobject]@{ Name = 'Define shared repository update strategy'; Summary = "Fast-forward to 'v1.37.0' on apply"; Action = {}; IsComplete = $true }
            ) `
            -PreviewAction { return $true } `
            -PreviewActionName 'Preview shared repository update' `
            -RequirePreview `
            -ApplyAction { return $null } `
            -ApplyActionName 'Apply shared repository update' `
            -HelpDocRelativePath 'docs/usage/shared-repository.md#update-a-shared-repository-only' | Out-Null
    }
    'shared-upstream-repository-prompt' {
        Read-SharedRepositoryUpstreamRepositoryName `
            -DetectedRepository 'contoso/shared-upstream' `
            -PreferredRepository '' `
            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#update-from-an-older-fork-or-a-private-upstream' `
            -PromptGuidanceRef $script:ALM4DataverseRef
    }
    'shared-upstream-release-picker' {
        $upstreamReleases = @(
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/shared-upstream' -Tag 'v1.37.0'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/shared-upstream' -Tag 'v1.38.0-beta.1'
            New-SharedRepositoryReleaseRecord -UpstreamRepository 'contoso/shared-upstream' -Tag 'v1.36.0'
        )
        $orderedReleases = @(Get-SharedRepositorySelectableRelease -Releases $upstreamReleases -CurrentTag 'v1.35.0')
        Select-SharedRepositoryUpstreamRelease `
            -Releases $orderedReleases `
            -Title "Select the upstream release to update 'example-org/ALM4Dataverse' to" `
            -PromptGuidanceLines @(
                "Current upstream release 'v1.35.0' was taken from the .github/upstream-release.json tracking metadata.",
                'Upstream releases after the current release are listed, including prereleases; the latest stable release is first.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#update-from-an-older-fork-or-a-private-upstream' `
            -PromptGuidanceRef $script:ALM4DataverseRef
    }
    'shared-upstream-authentication' {
        $originalAccountList = Get-Item Function:\Get-SharedRepositoryUpstreamGitHubAccountList -ErrorAction SilentlyContinue
        try {
            Set-Item Function:\Get-SharedRepositoryUpstreamGitHubAccountList -Value {
                [string[]]@('example-user')
            }
            Read-SharedRepositoryUpstreamGitHubAuthentication `
                -UpstreamRepository 'contoso/private-upstream' `
                -ErrorMessage "Could not list the releases of upstream repository 'contoso/private-upstream'. Response status code does not indicate success: 404 (Not Found)." `
                -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#update-from-an-older-fork-or-a-private-upstream' `
                -PromptGuidanceRef $script:ALM4DataverseRef
        }
        finally {
            if ($originalAccountList) { Set-Item Function:\Get-SharedRepositoryUpstreamGitHubAccountList -Value $originalAccountList.ScriptBlock }
        }
    }
    'shared-repository-only-completion' {
        Show-SetupCompletionScreen `
            -Heading 'Shared repository setup completed successfully!' `
            -AccessLabel 'Open the shared repository' `
            -AccessUrl 'https://github.com/example-org/ALM4Dataverse' `
            -SummaryValues ([ordered]@{
                'Shared repository'       = 'example-org/ALM4Dataverse'
                'Shared branch'           = 'main'
                'Shared reference'        = 'stable'
                'Upstream repository'     = 'ALM4Dataverse/ALM4Dataverse'
                'Target version'          = 'v1.2.3'
                'Assessment'              = "Updated to 'v1.2.3'."
                'Update strategy'         = 'FastForward'
                'Shared repository state' = "Updated with 'FastForward'"
                'Backup branch'           = 'None'
            }) `
            -NextStepGuidance @(Get-SetupSharedRepositoryConsumerGuidance) `
            -NextStepLinks @(
                @{ Label = 'Update the applications that use this copy'; Detail = 'An application on a fixed version does not change until you update it.'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/updating.md#update-an-application') },
                @{ Label = 'Read about shared repository update strategies'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy') }
            )
    }
    'setup-completion' {
        Show-SetupCompletionScreen `
            -Heading 'GitHub setup completed successfully!' `
            -AccessLabel 'Open your GitHub repository' `
            -AccessUrl 'https://github.com/example-org/sample-app' `
            -SummaryValues ([ordered]@{
                'Application repository'  = 'example-org/sample-app'
                'Configured branches'     = '1'
                'Solution source branch'  = 'main'
                'Configured environments' = '2'
            }) `
            -NextStepLinks @(Get-SetupFirstReleaseNextStep -PublishResult @(
                    [pscustomobject]@{ Mode = 'PullRequest'; TargetBranch = 'main'; PullRequestUrl = 'https://github.com/example-org/sample-app/pull/12' }
                ))
    }
    'cloud-selection' {
        $null = Invoke-SetupCloudConfigurationEditor `
            -CurrentCloud 'public' `
            -HelpDocRelativePath 'docs/setup/platform-limitations.md#cloud-selection' `
            -HelpRef $script:ALM4DataverseRef
    }
    'azdo-authentication' {
        $authentication = Initialize-AzDoAuthentication -TenantId 'example.invalid'
        $script:adoAccessToken = $authentication.AccessToken
        $script:secureToken = $authentication.SecureToken
        $organization = Initialize-AzDoOrganization
        $script:orgName = $organization.Name
    }
    'azdo-project-selection' {
        $script:adoAccessToken = [pscustomobject]@{ Token = 'example-access-token' }
        $script:orgName = 'Example organization'
        Initialize-AzDoProjectAndRepository -SkipSharedRepositoryVersionUpdate | Out-Null
    }
    'azdo-main-repository-selection' {
        Select-AzDoMainRepository `
            -ProjectName 'Example project' `
            -SharedRepositoryName 'ALM4Dataverse' | Out-Null
    }
    'azdo-shared-repository-selection' {
        Select-AzDoSharedRepository `
            -ProjectName 'Example project' `
            -ExcludeRepositoryName 'contoso-dataverse' | Out-Null
    }
    'azdo-extension-mode' {
        [void](Read-YesNo `
            -Prompt 'Use ALM4Dataverse AzDO extension? (required for Workload Identity Federation)' `
            -PromptGuidanceLines @(
                'The extension enables Workload Identity Federation and the ALM4Dataverse Set Connection Variables task.'
                'Disable it only to use the Power Platform Build Tools secret-based fallback path.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/azdo-organisation-requirements.md#alm4dataverse-azure-devops-extension' `
            -PromptGuidanceRef $script:ALM4DataverseRef)
    }
    'azdo-shared-repository-update' {
        Select-FromMenu `
            -Title "Choose how to update shared repository 'ALM4Dataverse'" `
            -Items @(
                "Fast-forward 'ALM4Dataverse' to 'stable'"
                "Leave 'ALM4Dataverse' unchanged"
            ) `
            -PromptGuidanceLines @(
                "The repository differs from the selected ALM4Dataverse version 'stable'.",
                'Rebase preserves local commits, reset force-aligns to the selected source ref, and leave keeps the current history.',
                'The selected update runs when you choose Apply changes.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'github-shared-repository-update' {
        Select-FromMenu `
            -Title "Choose how to update shared workflow repository 'example-org/ALM4Dataverse'" `
            -Items @(
                "Fast-forward 'example-org/ALM4Dataverse' to 'stable'"
                "Leave 'example-org/ALM4Dataverse' unchanged"
            ) `
            -PromptGuidanceLines @(
                "The repository differs from the ALM4Dataverse ref 'stable'.",
                'Rebase preserves local commits, reset force-aligns to the upstream ref, and leave keeps the current history.',
                'The selected update runs when you choose Apply changes.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'github-authentication' {
        Select-FromMenu `
            -Title 'GitHub authentication' `
            -Items @(
                'Use existing GitHub login: example-user'
                'Sign in with a different GitHub account'
            ) `
            -PromptGuidanceLines @(
                'Choose whether to continue with the currently authenticated GitHub account or switch to another one.'
                'Use the account that should own or manage workflow and repository settings for this setup.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#before-you-start' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'github-dashboard' {
        $dashboardRefresh = { Get-SetupDashboardDemoSnapshot }
        if ($captureMode -eq 'Web') {
            Invoke-SetupDashboardWeb `
                -Refresh $dashboardRefresh `
                -Title 'PREVIEW: Demo Contoso-ALM dashboard' | Out-Null
        }
        else {
            Invoke-SetupDashboardConsole `
                -Refresh $dashboardRefresh `
                -Title 'PREVIEW: Demo Contoso-ALM dashboard' | Out-Null
        }
    }
    'github-dashboard-builds' {
        $dashboardRefresh = { Get-SetupDashboardDemoSnapshot }
        if ($captureMode -eq 'Web') {
            Invoke-SetupDashboardWeb `
                -Refresh $dashboardRefresh `
                -Title 'PREVIEW: Demo Contoso-ALM dashboard' | Out-Null
        }
        else {
            Invoke-SetupDashboardConsole `
                -Refresh $dashboardRefresh `
                -Title 'PREVIEW: Demo Contoso-ALM dashboard' | Out-Null
        }
    }
    'github-dashboard-builds-expanded' {
        $dashboardRefresh = { Get-SetupDashboardDemoSnapshot }
        if ($captureMode -eq 'Web') {
            Invoke-SetupDashboardWeb `
                -Refresh $dashboardRefresh `
                -Title 'PREVIEW: Demo Contoso-ALM dashboard' | Out-Null
        }
        else {
            Invoke-SetupDashboardConsole `
                -Refresh $dashboardRefresh `
                -Title 'PREVIEW: Demo Contoso-ALM dashboard' | Out-Null
        }
    }
    { $_ -in @('dashboard-warning-review', 'dashboard-warning-suppress') } {
        $reviewIssues = @((Get-SetupDashboardDemoSnapshot).Issues)
        Set-SetupWizardContext `
            -Title 'GitHub Actions ALM4Dataverse setup' `
            -StepNames @('PREVIEW: Show project dashboard') `
            -CurrentStepIndex 0
        Invoke-SetupConfigurationWarningReview `
            -Issues $reviewIssues `
            -Suppress { return $true } `
            -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
            -HelpRef $script:ALM4DataverseRef
    }
    'github-application-repository' {
        Select-FromMenu `
            -Title 'Select the repository to set up ALM4Dataverse in' `
            -Items @(
                'Use existing repository: example-org/sample-app'
                'Use existing repository: example-org/contoso-crm'
            ) `
            -PromptGuidanceLines @(
                'Choose the application repository that will store your solutions, ALM configuration, and caller workflows.'
                'You do not need a separate repository for the shared workflow templates unless you maintain a fork.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'github-shared-workflow-repository' {
        Select-FromMenu `
            -Title 'Select shared workflow repository' `
            -Items @(
                'Use the shared ALM4Dataverse repository directly: ALM4Dataverse/ALM4Dataverse'
                'Use existing fork: example-org/ALM4Dataverse'
                'Create a new repository'
                'Use existing repository: example-org/alm-templates'
            ) `
            -PromptGuidanceLines @(
                'Use the shared ALM4Dataverse repository directly to avoid maintaining a separate copy.'
                'Enterprise teams should use a fork they control for change control and release management.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#shared-repository-locations' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'github-shared-workflow-repository-existing' {
        Select-FromMenu `
            -Title 'Select shared workflow repository' `
            -Items @(
                'Use current shared workflow repository: example-org/ALM4Dataverse'
                'Use the shared ALM4Dataverse repository directly: ALM4Dataverse/ALM4Dataverse'
                'Create a new repository'
                'Use existing repository: example-org/alm-templates'
            ) `
            -PromptGuidanceLines @(
                'Your configured repository remains the first choice.'
                'Enterprise teams should use a fork they control for change control and release management.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#shared-repository-locations' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-setup-overview' {
        $gitlabBranchState = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main'; Url = 'https://contoso-development.crm.dynamics.com'; Credentials = $null; ServiceAccountUPN = 'automation@example.invalid'; ServiceAccountBusinessUnit = '' }
            DeploymentEnvironments = @(
                [pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false }
                [pscustomobject]@{ ShortName = 'PROD'; ScheduledAnalysisEnabled = $true }
            )
            BuildValidationEnabled = $true
            BuildValidationEnvironmentName = 'Build-main'
            BuildValidationEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Build-main'; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' }
            BuildValidationBaselineRelease = '@TEST'
        }
        $gitlabState = [pscustomobject]@{
            BranchStates = @($gitlabBranchState)
            SolutionResult = [pscustomobject]@{ Solutions = @([ordered]@{ name = 'contoso_core'; deployUnmanaged = $false }, [ordered]@{ name = 'contoso_sales'; deployUnmanaged = $false }) }
            PromotionMode = 'manual'
            UseProtectedEnvironments = $true
            SharedRepository = 'example-group/ALM4Dataverse'
            SharedRef = 'stable'
            DataverseRequirement = [pscustomobject]@{ RequiresDataverse = $true }
            RunnerConfiguration = @{}
        }
        Read-GitLabSetupMainMenu -ProjectPath 'example-group/sample-app' -State $gitlabState -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-branch-editor' {
        $gitlabBranchState = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main'; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' }
            DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false }, [pscustomobject]@{ ShortName = 'PROD'; ScheduledAnalysisEnabled = $true })
            BuildValidationEnabled = $true
            BuildValidationEnvironmentName = 'Build-main'
            BuildValidationEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Build-main'; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' }
            BuildValidationBaselineRelease = '@TEST'
        }
        Read-GitLabBranchForm -BranchState $gitlabBranchState -DefaultBranch 'main' -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-environment-credentials' {
        Read-GitLabEnvironmentCredential `
            -EnvironmentName 'TEST' `
            -TenantId 'example.invalid' `
            -RequiresDataverse $true `
            -InitialValues @{
                DataverseUrl = 'https://contoso-test.crm.dynamics.com'
                ServiceAccountUPN = 'automation@example.invalid'
                ClientId = 'example-app-id'
                TenantId = 'example.invalid'
                Authentication = 'wif'
            } `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-project-create-confirmation' {
        Confirm-GitLabProjectCreation -ProjectPath 'example-group/sample-app' -Visibility 'private' -HelpRef $script:ALM4DataverseRef -DetailLines @(
            'The project is created immediately, before preview. If setup is later stopped, the project remains.'
        )
    }
    'gitlab-setup-change-review' {
        $branchState = [pscustomobject]@{
            BranchName = 'main'
            PendingCredentials = @([pscustomobject]@{
                    EnvironmentName = 'TEST'; Authentication = 'wif'; DataverseUrl = 'https://example-test.crm.dynamics.com'; PowerPlatformEnvironmentId = ''
                    ServiceAccountUPN = 'svc@example.invalid'; ServiceAccountBusinessUnit = ''; ClientId = 'example-app-id'; TenantId = 'example-tenant-id'; ClientSecret = $null
                })
        }
        Show-SetupChangeReview `
            -FileChanges @(
                [pscustomobject]@{ Path = '.gitlab-ci.yml'; Status = 'Added'; BeforeContent = $null; AfterContent = 'stages: [export, build, deploy]' }
                [pscustomobject]@{ Path = 'alm-config.psd1'; Status = 'Added'; BeforeContent = $null; AfterContent = "@{ provider = 'GitLab' }" }
            ) `
            -ResourceChanges @(Get-GitLabSetupResourceChange -ProjectPath 'example-group/sample-app' -BranchStates @($branchState) -ProtectEnvironment $true) `
            -ResourceChangeNote 'Setup changes nothing in GitLab or Entra ID until you apply.' `
            -PublicationTarget (Get-SetupReviewPublicationTarget -RepositoryName 'example-group/sample-app' -RepositoryUrl 'https://gitlab.com/example-group/sample-app' -PublishPlan ([pscustomobject]@{ Mode = 'Direct'; BranchName = 'main'; TargetBranch = 'main' })) `
            -SummaryAction { }
    }
    'gitlab-deployment-strategy' {
        Invoke-GitLabDeploymentStrategyEditor -PromotionMode 'manual' -UseProtectedEnvironments $true -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-solutions-editor' {
        Invoke-GitLabSolutionEditor -Solutions @([ordered]@{ name = 'contoso_core'; deployUnmanaged = $false }, [ordered]@{ name = 'contoso_sales'; deployUnmanaged = $false }) -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-deployment-environment-editor' {
        Invoke-GitLabDeploymentEnvironmentEditor -Environments @([pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false }, [pscustomobject]@{ ShortName = 'PROD'; ScheduledAnalysisEnabled = $true }) -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-deployment-environment-form' {
        Read-GitLabDeploymentEnvironmentForm -Environment ([pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false }) -Title "Edit environment 'TEST'" -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-solution-form' {
        Read-GitLabSolutionForm -Solution ([ordered]@{ name = 'contoso_core'; deployUnmanaged = $false }) -Title "Edit solution 'contoso_core'" -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-authentication-picker' {
        Select-GitLabAuthenticationMethod -CurrentChoice 'wif' -EnvironmentName 'TEST' -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-promotion-picker' {
        Select-GitLabPromotionMode -CurrentMode 'manual' -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-project-selection' {
        Read-GitLabProjectSelection -Projects @(
            [pscustomobject]@{ pathWithNamespace = 'example-group/sample-app'; defaultBranch = 'main'; visibility = 'private' }
            [pscustomobject]@{ pathWithNamespace = 'example-group/contoso-crm'; defaultBranch = 'main'; visibility = 'private' }
        ) -Title 'Select the GitLab project for this application' -IncludeCreateNew -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'gitlab-branch-remove-confirmation' {
        Read-YesNo -Prompt "Remove branch 'main'?" -DefaultNo | Out-Null
    }
    'azdo-apply-changes' {
        $completedSteps = @(
            [pscustomobject]@{
                Name = 'Choose branches and environments'
                SubItems = @(Get-SetupBranchMenuItem -BranchStates @($script:existingRepositoryBranchMenuStates))
                IsComplete = $true
                Action = {}
            }
        )
        Invoke-CaptureWizard `
            -Title 'Azure DevOps ALM4Dataverse setup' `
            -Steps $completedSteps `
            -PreviewAction {} `
            -ApplyAction {} `
            -RequirePreview | Out-Null
    }
    'github-apply-warnings' {
        Confirm-SetupWizardApplyWarning `
            -Warning @(
                "[ALM-035] The deployment service principal is used for more than one environment (TEST, PROD). Use a separate deployment identity for each environment.",
                "[ALM-036] The deployment service principal app1 for TEST, PROD uses a client secret instead of workload identity federation, so a stored credential can leak or expire."
            ) `
            -ApplyActionName 'Apply changes' | Out-Null
    }
    'github-apply-changes' {
        $completedSteps = @(
            [pscustomobject]@{
                Name = 'Choose branches and environments'
                SubItems = @(Get-SetupBranchMenuItem -BranchStates @($script:existingRepositoryBranchMenuStates))
                IsComplete = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Configure solutions'
                Summary = 'develop: Core, Sales'
                IsComplete = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Configure data'
                Summary = '2 entries: categories, contoso_setting'
                IsComplete = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Advanced'
                Summary = 'PAC CLI: shared default; Node.js: shared default; Modules: shared defaults; NuGet: shared defaults; OIDC subjects: immutable; Version 1.0; export parallel (max 2/4); build parallel (max 2, collision guard on, Package Deployer off, agent attachment paths on); import timeout 10800s'
                IsComplete = $true
                IsOptional = $true
                Action = {}
            }
        )
        Invoke-CaptureWizard `
            -Title 'GitHub Actions ALM4Dataverse setup' `
            -Steps $completedSteps `
            -PreviewAction {} `
            -ApplyAction {} `
            -RequirePreview | Out-Null
    }
    'github-apply-confirmation' {
        Confirm-SetupApplyPlan `
            -ProviderName 'GitHub Actions' `
            -TargetName 'example-org/sample-app' `
            -TenantId 'example.invalid' `
            -EnvironmentConfigurations @($developmentEnvironment, $testEnvironment, $productionEnvironment) `
            -FileChanges @(
                [pscustomobject]@{ Path = 'alm-config.psd1'; Status = 'Modified' }
                [pscustomobject]@{ Path = '.github/workflows/BUILD.yml'; Status = 'Modified' }
                [pscustomobject]@{ Path = '.github/workflows/DEPLOY-develop.yml'; Status = 'Deleted' }
                [pscustomobject]@{ Path = '.github/workflows/DEPLOY-main.yml'; Status = 'Added' }
            ) `
            -ResourceChanges @(
                [pscustomobject]@{
                    Action = 'Already applied'
                    Resource = 'Entra app registration'
                    Target = 'Example deployment app (example-app-id)'
                }
                [pscustomobject]@{
                    Action = 'Already applied'
                    Resource = 'Entra service principal'
                    Target = 'Example deployment app (example-app-id)'
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'GitHub repository OIDC setting'
                    Target = 'example-org/sample-app'
                }
                [pscustomobject]@{
                    Action = 'Rebase'
                    Resource = 'Shared workflow repository history'
                    Target = 'example-org/ALM4Dataverse'
                }
                [pscustomobject]@{
                    Action = 'Optional'
                    Resource = 'Shared workflow repository backup branch'
                    Target = 'example-org/ALM4Dataverse'
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'GitHub shared-workflow Actions access policy'
                    Target = 'example-org/ALM4Dataverse'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'GitHub environment'
                    Target = 'example-org/sample-app/PROD'
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'GitHub environment reviewers'
                    Target = 'example-org/sample-app/PROD'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'GitHub environment variable'
                    Target = 'example-org/sample-app/PROD'
                    Details = 'Set variable ''AZURE_CLIENT_ID'' to "example-app-id".'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'GitHub environment variable'
                    Target = 'example-org/sample-app/PROD'
                    Details = 'Set variable ''AZURE_TENANT_ID'' to "example.invalid".'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'GitHub environment variable'
                    Target = 'example-org/sample-app/PROD'
                    Details = 'Set variable ''DATAVERSE_URL'' to "https://contoso-production.crm.dynamics.com".'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'GitHub environment variable'
                    Target = 'example-org/sample-app/PROD'
                    Details = 'Set variable ''DATAVERSESERVICEACCOUNTUPN'' to "automation@example.invalid".'
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'GitHub environment secret'
                    Target = 'example-org/sample-app/PROD'
                    Details = 'Set secret ''AZURE_CLIENT_SECRET'' for Entra application ''example-app-id'' in tenant ''example.invalid''. Its value is hidden and cannot be compared with the current secret.'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Entra federated identity credential'
                    Target = 'example-org/sample-app/PROD'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Dataverse application user'
                    Target = 'PROD (https://contoso-production.crm.dynamics.com)'
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Dataverse System Administrator role'
                    Target = 'Application user / PROD (https://contoso-production.crm.dynamics.com)'
                    Details = "Assign the root-business-unit System Administrator role to existing application user 'example-app-id'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Dataverse service-account user'
                    Target = 'automation@example.invalid / PROD (https://contoso-production.crm.dynamics.com)'
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Dataverse System Administrator role'
                    Target = 'automation@example.invalid / PROD (https://contoso-production.crm.dynamics.com)'
                    Details = "Assign the root-business-unit System Administrator role to existing service-account user 'automation@example.invalid'."
                }
            ) `
            -PublicationTarget (Get-SetupReviewPublicationTarget `
                -RepositoryName 'example-org/sample-app' `
                -RepositoryUrl 'https://github.com/example-org/sample-app' `
                -PublishPlan ([pscustomobject]@{
                    Mode = 'PullRequest'
                    BranchName = 'setup/alm4dataverse-review'
                    TargetBranch = 'main'
                })) | Out-Null
    }
    'azdo-apply-confirmation' {
        Confirm-SetupApplyPlan `
            -ProviderName 'Azure DevOps' `
            -TargetName 'Example project/contoso-dataverse' `
            -TenantId 'example.invalid' `
            -EnvironmentConfigurations @($developmentEnvironment, $testEnvironment, $productionEnvironment) `
            -FileChanges @(
                [pscustomobject]@{ Path = 'alm-config.psd1'; Status = 'Modified' }
                [pscustomobject]@{ Path = 'pipelines/BUILD.yml'; Status = 'Modified' }
                [pscustomobject]@{ Path = 'pipelines/DEPLOY-develop.yml'; Status = 'Deleted' }
                [pscustomobject]@{ Path = 'pipelines/DEPLOY-main.yml'; Status = 'Added' }
            ) `
            -ResourceChanges @(
                [pscustomobject]@{
                    Action = 'Already applied'
                    Resource = 'Azure DevOps organization extension'
                    Target = 'ALM4Dataverse.alm4dataverse-azdo-extensions'
                }
                [pscustomobject]@{
                    Action = 'Reset'
                    Resource = 'Shared repository history'
                    Target = 'ALM4Dataverse@v1.34.0'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Shared repository backup branch'
                    Target = 'ALM4Dataverse'
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'Azure DevOps YAML pipeline'
                    Target = 'Example project/sample-app-DEPLOY-main'
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Azure DevOps Build Service permission'
                    Target = 'Example project/contoso-dataverse'
                }
                [pscustomobject]@{
                    Action = 'Authorize'
                    Resource = 'Azure DevOps pipeline repository permission'
                    Target = 'Example project/contoso-dataverse/sample-app-DEPLOY-main'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps service connection'
                    Target = 'Example project/PROD'
                }
                [pscustomobject]@{
                    Action = 'Authorize'
                    Resource = 'Azure DevOps pipeline service connection permission'
                    Target = 'Example project/PROD/sample-app-DEPLOY-main'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps environment'
                    Target = 'Example project/PROD'
                }
                [pscustomobject]@{
                    Action = 'Authorize'
                    Resource = 'Azure DevOps pipeline environment permission'
                    Target = 'Example project/PROD/sample-app-DEPLOY-main'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps variable group'
                    Target = 'Example project/Environment-PROD'
                    Details = 'Create variable group ''Environment-PROD'' with seed values: ''DATAVERSECONNREF_example_uniquename'' = "connectionid"; ''DATAVERSEENVVAR_example_uniquename'' = "value"; ''DataverseServiceAccountUPN'' = "automation@example.invalid". Runtime variable and secret changes are listed separately.'
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'Azure DevOps variable group variable'
                    Target = 'Example project/Environment-PROD'
                    Details = "Set runtime variable 'DATAVERSEENVVAR_contoso_apiurl' to `"https://api.contoso.example/v1`" for Dataverse URL 'https://contoso-production.crm.dynamics.com'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps variable group secret'
                    Target = 'Example project/Environment-PROD'
                    Details = "Set runtime secret 'CONTOSO_API_KEY'; its value is hidden and cannot be compared with the existing value."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps ExclusiveLock check'
                    Target = 'Example project/Environment-PROD'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps approval check'
                    Target = 'Example project/Environment-PROD'
                }
                [pscustomobject]@{
                    Action = 'Authorize'
                    Resource = 'Azure DevOps pipeline variable group permission'
                    Target = 'Example project/Environment-PROD/sample-app-DEPLOY-main'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Entra federated identity credential'
                    Target = 'Example project/PROD'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Dataverse application user'
                    Target = 'PROD (https://contoso-production.crm.dynamics.com)'
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Dataverse System Administrator role'
                    Target = 'Application user / PROD (https://contoso-production.crm.dynamics.com)'
                    Details = "Assign the root-business-unit System Administrator role to existing application user 'example-app-id'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Dataverse service-account user'
                    Target = 'automation@example.invalid / PROD (https://contoso-production.crm.dynamics.com)'
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Dataverse System Administrator role'
                    Target = 'automation@example.invalid / PROD (https://contoso-production.crm.dynamics.com)'
                    Details = "Assign the root-business-unit System Administrator role to existing service-account user 'automation@example.invalid'."
                }
            ) `
            -PublicationTarget (Get-SetupReviewPublicationTarget `
                -RepositoryName 'Example project/contoso-dataverse' `
                -RepositoryUrl 'https://dev.azure.com/example-org/Example%20project/_git/contoso-dataverse' `
                -ProjectUrl 'https://dev.azure.com/example-org/Example%20project' `
                -PublishPlan ([pscustomobject]@{
                    Mode = 'Direct'
                    BranchName = 'main'
                    TargetBranch = 'main'
                })) | Out-Null
    }
    'github-shared-history-backup-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create a backup branch before rewriting shared workflow repository 'example-org/ALM4Dataverse'?" `
                -PromptGuidanceLines @(
                    "The backup will be created on 'example-org/ALM4Dataverse' from branch 'main' when you apply changes.",
                    'It preserves only the shared workflow repository history before a Rebase or Reset.',
                    'It does not back up application-repository files, secrets, Entra changes, or Dataverse roles.'
                ) `
                -DefaultNo)
    }
    'azdo-shared-history-backup-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create a backup branch before rewriting shared repository 'ALM4Dataverse'?" `
                -PromptGuidanceLines @(
                    "The backup will be created on 'ALM4Dataverse' from branch 'main' when you apply changes.",
                    "It preserves only the shared repository's current history before the 'Reset' operation.",
                    'It does not back up application-repository files, secrets, Entra changes, or Dataverse roles.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'entra-app-creation-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create Entra app registration 'Example deployment app', its service principal, and a client secret now?" `
                -PromptGuidanceLines @(
                    'Tenant: example.invalid.',
                    'These Entra resources are created immediately, before preview, and remain if setup is later stopped.',
                    'A client secret will be generated; its value cannot be read back or backed up.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'entra-service-principal-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create Entra service principal for application 'example-app' in tenant 'example.invalid' now?" `
                -PromptGuidanceLines @(
                    'This creates an enterprise application (service principal) immediately, before preview.',
                    'The service principal remains if setup is later stopped.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'entra-secret-creation-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create a new client secret for Entra application 'Example deployment app' (example-app) in tenant 'example.invalid' now?" `
                -PromptGuidanceLines @(
                    'If absent, the enterprise application (service principal) is also created. The new secret is generated immediately, before preview; the previous secret is not removed.',
                    'Its value cannot be read back or backed up, and the secret remains if setup is later stopped.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'github-pull-request-permission-confirmation' {
        [void](Read-YesNo `
                -Prompt "Allow GitHub Actions to create and approve pull requests in 'example-org/sample-app' now?" `
                -PromptGuidanceLines @(
                    'This immediately changes the repository Actions permission before Preview.',
                    'The existing default workflow-token permissions are preserved; the new setting also allows Actions to approve pull-request reviews.',
                    'The permission remains enabled if setup is later stopped.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'azdo-extension-install-confirmation' {
        [void](Read-YesNo `
                -Prompt "Extension 'ALM4Dataverse.alm4dataverse-azdo-extensions' not found. Install it now?" `
                -PromptGuidanceLines @(
                    "This installs Azure DevOps extension 'ALM4Dataverse.alm4dataverse-azdo-extensions' in organization 'example-org' immediately, before preview.",
                    'The extension remains installed if setup is later stopped.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/azdo-organisation-requirements.md#alm4dataverse-azure-devops-extension' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'github-repository-creation-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create GitHub repository 'example-org/sample-app' now?" `
                -PromptGuidanceLines @(
                    'Visibility: private.',
                    'Repository creation happens immediately, before preview. If setup is later stopped, the repository remains.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'github-shared-workflow-repository-creation-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create public fork 'example-org/ALM4Dataverse' now?" `
                -PromptGuidanceLines @(
                    'Creating the shared workflow repository is an immediate write; it is not deferred until Apply.',
                    'Choose No to return to the repository selection menu without creating anything.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'github-shared-history-confirmation' {
        [void](Read-YesNo `
                -Prompt "Reset shared workflow repository 'example-org/ALM4Dataverse' to 'v1.34.0' now?" `
                -PromptGuidanceLines @(
                    'This immediately discards divergent shared workflow history and force-pushes the selected ref.',
                    'The operation is not rolled back if setup later fails or is stopped.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'github-shared-history-backup-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create a backup branch before rewriting shared workflow repository 'example-org/ALM4Dataverse'?" `
                -PromptGuidanceLines @(
                    "The backup will be created on 'example-org/ALM4Dataverse' from branch 'main' when you apply changes.",
                    'It preserves only the shared workflow repository history before a Rebase or Reset.',
                    'It does not back up application-repository files, secrets, Entra changes, or Dataverse roles.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'azdo-project-creation-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create Azure DevOps project 'Contoso ALM' in 'example-org' now?" `
                -PromptGuidanceLines @(
                    'Process template: Agile.',
                    'Project creation happens immediately, before preview. If setup is later stopped, the project remains.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'azdo-repository-creation-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create Azure Repos repository 'Contoso ALM/contoso-dataverse' now?" `
                -PromptGuidanceLines @(
                    'Repository creation happens immediately, before preview.',
                    'The reviewed setup files will be published only after preview and final confirmation.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'azdo-shared-repository-creation-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create shared repository 'ALM4Dataverse' in project 'Contoso ALM' now?" `
                -PromptGuidanceLines @(
                    'Creating the shared repository is an immediate write; it is not deferred until Apply.',
                    'Choose No to enter a different repository name.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'azdo-shared-history-confirmation' {
        [void](Read-YesNo `
                -Prompt "Reset Azure DevOps shared repository 'ALM4Dataverse' to 'v1.34.0' now?" `
                -PromptGuidanceLines @(
                    'This immediately discards divergent history from the shared repository and force-pushes the selected ref.',
                    'The operation is not rolled back if setup later fails or is stopped.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'azdo-shared-history-backup-confirmation' {
        [void](Read-YesNo `
                -Prompt "Create a backup branch before rewriting shared repository 'ALM4Dataverse'?" `
                -PromptGuidanceLines @(
                    "The backup will be created on 'ALM4Dataverse' from branch 'main' when you apply changes.",
                    "It preserves only the shared repository's current history before the 'Reset' operation.",
                    'It does not back up application-repository files, secrets, Entra changes, or Dataverse roles.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                -PromptGuidanceRef $script:ALM4DataverseRef `
                -DefaultNo)
    }
    'solutions-dev-environment' {
        Select-DataverseEnvironment `
            -Prompt 'Select your DEV environment' `
            -PreferredUrl 'https://contoso-development.crm.dynamics.com' `
            -PromptGuidanceLines @(
                'Choose the DEV environment that contains the unmanaged solutions to export and build from source control.'
                'Use the environment that reflects the customization baseline your team wants to manage.'
                'Solutions are later stored in dependency order in alm-config.psd1.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/solutions-and-solution-checker.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'solutions-add-solution' {
        Select-FromMenu `
            -Title 'Select a solution to add' `
            -Items @(
                'Contoso Core (contoso_core)'
                'Contoso Sales (contoso_sales)'
                'Contoso Service (contoso_service)'
            ) `
            -PromptGuidanceLines @(
                'Choose the next unmanaged solution to add to the list.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/solutions-and-solution-checker.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'github-solutions-discovery-branch' {
        Select-FromMenu `
            -Title 'Select which configured branch should provide the DEV environment for solution discovery' `
            -Items @(
                "Use branch 'main' (Contoso Development) for solution discovery"
                "Use branch 'develop' (Contoso Test) for solution discovery"
            ) `
            -PromptGuidanceLines @(
                'Choose the branch whose DEV environment should be used for solution discovery.'
                'Use the branch that currently reflects your source-controlled customization baseline.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/solutions-and-solution-checker.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'azdo-solutions-discovery-branch' {
        Select-FromMenu `
            -Title 'Select the branch whose DEV environment should be used for solution selection' `
            -Items @(
                'main - Contoso Development'
                'develop - Contoso Test'
            ) `
            -PromptGuidanceLines @(
                'Choose which branch should provide the DEV environment for solution discovery.'
                'Use the branch that best represents the solution baseline you want in source control.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/solutions-and-solution-checker.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'solutions-configuration' {
        $configurationSceneData = Get-CaptureSolutionSceneData
        Select-OrderedSolution `
            -AvailableSolutions @($configurationSceneData.Solutions) `
            -InitiallySelectedSolutions @($configurationSceneData.Solutions[0], $configurationSceneData.Solutions[1]) `
            -SolutionSettings $configurationSceneData.Settings `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository') `
            -HelpDocRelativePath 'docs/setup/solutions-and-solution-checker.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    { $_ -in @('d365-apps-source-branch', 'd365-apps-configuration', 'd365-apps-add-app', 'd365-apps-app-actions') } {
        Invoke-CaptureD365AppsScene -SceneName $scene
    }
    'solutions-main-menu' {
        $solutionData = [pscustomobject]@{
            Solutions = @(
                @{
                    name                       = 'contoso_core'
                    _friendlyName              = 'Contoso Core'
                    deployUnmanaged            = $true
                    serviceAccountUpnConfigKey = 'DataverseServiceAccountUpn'
                }
                @{
                    name                 = 'contoso_sales'
                    _friendlyName        = 'Contoso Sales'
                    codeApps             = @('code-apps/customer-portal')
                    codeAppPublishMethod = 'solution'
                    solutionCheck        = @{ enabled = $false }
                }
            )
        }
        $solutionSteps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configure solutions'
                IsOptional = $true
                SubItems = { Get-SetupSolutionMenuItems -SolutionData $solutionData }
                Action = {}
            }
            [pscustomobject]@{ Name = 'Configure Solution Checker'; Summary = (Get-SolutionCheckerSettingsSummary -Settings (Get-CaptureSolutionCheckerSettings)); IsOptional = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure plug-ins, Code Apps and web resources'; Summary = 'None detected (optional)'; IsOptional = $true; Action = {} }
        )
        Invoke-CaptureWizard `
            -Title 'GitHub Actions ALM4Dataverse setup' `
            -Steps $solutionSteps `
            -PreviewAction {} `
            -ApplyAction {} | Out-Null
    }
    { $_ -in @('solution-actions-menu', 'solution-advanced-settings', 'solution-deploy-mode', 'solution-unmanaged-cleanup', 'solution-service-account-menu', 'solution-service-account', 'solution-code-app-paths-menu', 'solution-code-app-paths', 'solution-code-site-paths', 'solution-code-site-path-prompt', 'solution-code-app-publish-method', 'solution-check-override', 'solution-checker-solution-menu', 'solution-managed-identities', 'solution-managed-identity-editor', 'solution-managed-identity-name', 'solution-managed-identity-application-id', 'solution-managed-identity-tenant-id', 'solution-managed-identity-certificate', 'solution-managed-identity-certificate-type', 'solution-managed-identity-version', 'solution-managed-identity-component', 'solution-managed-identity-component-name', 'solution-managed-identity-fic-check', 'solution-managed-identity-warnings', 'solution-advanced-settings-managed-identities') } {
        $solutionSceneData = Get-CaptureSolutionSceneData
        if ($scene -eq 'solution-unmanaged-cleanup') {
            $solutionSceneData.Settings['contoso_sales']['unmanagedCleanup'] = 'Delete'
        }
        $managedIdentitySceneNames = @(
            'solution-managed-identities'
            'solution-managed-identity-editor'
            'solution-managed-identity-name'
            'solution-managed-identity-application-id'
            'solution-managed-identity-tenant-id'
            'solution-managed-identity-certificate'
            'solution-managed-identity-certificate-type'
            'solution-managed-identity-version'
            'solution-managed-identity-component'
            'solution-managed-identity-component-name'
            'solution-managed-identity-fic-check'
            'solution-managed-identity-warnings'
            'solution-advanced-settings-managed-identities'
        )
        if ($scene -in $managedIdentitySceneNames) {
            $solutionSceneData.Settings['contoso_sales']['managedIdentities'] = @(
                @{
                    name            = 'contoso-keyvault'
                    applicationId   = '$(CONTOSO_KEYVAULT_APP_ID)'
                    certificatePath = 'certs/contoso-signing.cer'
                    component       = @{
                        type = 'PluginPackage'
                        name = 'contoso_Contoso.Plugins'
                    }
                }
            )
        }
        Select-OrderedSolution `
            -AvailableSolutions @($solutionSceneData.Solutions) `
            -InitiallySelectedSolutions @($solutionSceneData.Solutions) `
            -SolutionSettings $solutionSceneData.Settings `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository') `
            -HelpDocRelativePath 'docs/setup/solutions-and-solution-checker.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-menu' {
        $solution = @{ name = 'ContosoApp'; mappings = @(@{ type = 'Folder'; source = 'webresources/contoso'; destination = 'WebResources\Contoso' }); codeApps = @('code-apps/portal') }
        $candidate = [pscustomobject]@{ Kind = 'Code App'; SolutionName = 'ContosoApp'; DisplayName = 'Customer Portal'; MatchTokens = @('Customer Portal') }
        Invoke-SetupComponentMappingEditor `
            -SolutionEntries @($solution) `
            -Candidates @($candidate) `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository') `
            -HelpDocRelativePath 'docs/setup/component-mappings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-scaffold-plugin' {
        Read-TextWithDefault `
            -Prompt 'Plug-in project folder (repository-relative)' `
            -DefaultValue 'plugins/Contoso.Plugins' `
            -PromptGuidanceLines @('Use a new folder such as plugins/Contoso.Plugins. Existing files are never overwritten.') `
            -PromptGuidanceDocRelativePath 'docs/setup/component-mappings.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-scaffold-web-resource' {
        Read-TextWithDefault `
            -Prompt 'Web resource project folder (repository-relative)' `
            -DefaultValue 'webresources/contoso' `
            -PromptGuidanceLines @('Use a new folder such as webresources/contoso. Existing files are never overwritten.') `
            -PromptGuidanceDocRelativePath 'docs/setup/component-mappings.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-scaffold-web-resource-type' {
        Select-FromMenu `
            -Title 'Web resource project type' `
            -Items @('Bundled Vite project (recommended)', 'Static HTML, JavaScript and CSS files') `
            -PromptGuidanceLines @('Bundled projects build during BUILD and map the dist output.') `
            -PromptGuidanceDocRelativePath 'docs/setup/component-mappings.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-scaffold-code-app' {
        Read-TextWithDefault `
            -Prompt 'Code App project folder (repository-relative)' `
            -DefaultValue 'code-apps/contoso-code-app' `
            -PromptGuidanceLines @('Use a new folder such as code-apps/contoso-code-app. Existing files are never overwritten.') `
            -PromptGuidanceDocRelativePath 'docs/setup/component-mappings.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-scaffold-code-site' {
        Read-TextWithDefault `
            -Prompt 'Code Site project folder (repository-relative)' `
            -DefaultValue 'code-sites/contoso-portal' `
            -PromptGuidanceLines @('Use a new folder such as code-sites/contoso-portal. Existing files are never overwritten.') `
            -PromptGuidanceDocRelativePath 'docs/setup/component-mappings.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-code-site' {
        $solution = @{ name = 'ContosoApp'; mappings = @(); codeApps = @(); codeSites = @() }
        $candidate = [pscustomobject]@{ Kind = 'Code Site'; SolutionName = 'ContosoApp'; DisplayName = 'Contoso Portal'; MatchTokens = @('Contoso Portal') }
        Invoke-SetupComponentMappingEditor `
            -SolutionEntries @($solution) `
            -Candidates @($candidate) `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository') `
            -HelpDocRelativePath 'docs/setup/component-mappings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'classic-power-pages-sites' {
        $captureRepositoryRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository'
        New-Item -ItemType Directory -Path (Join-Path $captureRepositoryRoot 'power-pages/contoso-portal/deployment-profiles') -Force | Out-Null
        # The validator requires every mapped profile file, so the sample site has one for each mapping.
        foreach ($profileName in 'default', 'test', 'prod') {
            Set-Content -LiteralPath (Join-Path $captureRepositoryRoot "power-pages/contoso-portal/deployment-profiles/$profileName.deployment.yml") -Value 'adx_sitesetting: []'
        }
        $site = @{ name = 'ContosoPortal'; path = 'power-pages/contoso-portal'; websiteId = '00000000-0000-0000-0000-000000000001'; modelVersion = 1; deploymentProfiles = @{ '*' = 'default'; Test = 'test'; Prod = 'prod' } }
        Invoke-SetupClassicPowerPagesSiteEditor `
            -RepositoryRoot $captureRepositoryRoot `
            -Site @($site) `
            -EnvironmentName @('Dev', 'Test', 'Prod') `
            -HelpDocRelativePath 'docs/setup/classic-power-pages.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'classic-power-pages-data-model' {
        Select-FromMenu -Title 'Data model of this site' -Items @('Standard data model (1) - the classic model', 'Enhanced data model (2)') `
            -PromptGuidanceLines @('This is passed to pac pages download as --modelVersion. Most classic sites use the standard data model.') `
            -PromptGuidanceDocRelativePath 'docs/setup/classic-power-pages.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    { $_ -like 'classic-power-pages-*' -and $_ -notin @('classic-power-pages-sites', 'classic-power-pages-data-model') } {
        $captureRepositoryRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository'
        New-Item -ItemType Directory -Path (Join-Path $captureRepositoryRoot 'power-pages/contoso-portal') -Force | Out-Null
        $fieldArguments = @{
            RepositoryRoot = $captureRepositoryRoot
            EnvironmentName = @('Test', 'Prod')
            HelpDocRelativePath = 'docs/setup/classic-power-pages.md'
            HelpRef = $script:ALM4DataverseRef
        }
        $entry = [ordered]@{ name = 'ContosoPortal'; path = 'power-pages/contoso-portal' }
        switch ($scene) {
            'classic-power-pages-name' { [void](Read-SetupClassicPowerPagesSiteField -Entry ([ordered]@{}) -Field Name @fieldArguments) }
            'classic-power-pages-folder' { [void](Read-SetupClassicPowerPagesSiteField -Entry ([ordered]@{ name = 'ContosoPortal' }) -Field Path @fieldArguments) }
            'classic-power-pages-list-sites' {
                Read-YesNo -Prompt 'List the Power Pages sites in the DEV environment?' | Out-Null
            }
            'classic-power-pages-site-choice' {
                Select-FromMenu -Title 'Choose the site to export' -Items @(
                    'Contoso Portal (00000000-0000-0000-0000-000000000001) - standard data model'
                    'Contoso Partners (00000000-0000-0000-0000-000000000002) - enhanced data model'
                    'Type a website id'
                ) -PromptGuidanceLines @('Sites are read from the DEV environment. Code sites are excluded because they are configured per solution.') `
                    -PromptGuidanceDocRelativePath 'docs/setup/classic-power-pages.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
            }
            'classic-power-pages-website-id' { [void](Read-SetupClassicPowerPagesSiteField -Entry ([ordered]@{ name = 'ContosoPortal' }) -Field WebsiteId @fieldArguments) }
            'classic-power-pages-profiles-question' {
                Read-YesNo -Prompt "Set per-environment deployment profiles for 'ContosoPortal'?" -DefaultNo | Out-Null
            }
            'classic-power-pages-profile' { [void](Read-SetupClassicPowerPagesSiteField -Entry $entry -Field Profiles @fieldArguments) }
            'classic-power-pages-edit-site' {
                $site = [ordered]@{
                    name = 'ContosoPortal'
                    path = 'power-pages/contoso-portal'
                    websiteId = '00000000-0000-0000-0000-000000000001'
                    modelVersion = 2
                    deploymentProfiles = @{ Test = 'test'; Prod = 'prod' }
                }
                $siteRow = (Get-SetupClassicPowerPagesSiteTable -Site @($site)).Rows[0]
                $fieldLabels = @('Name', 'Folder', 'Website id', 'Data model', 'Deployment profiles')
                $fieldValues = @($siteRow.Cells[0], $siteRow.Cells[1], $site['websiteId'], $siteRow.Cells[2], $siteRow.Cells[3])
                $fieldItems = @(
                    for ($fieldIndex = 0; $fieldIndex -lt $fieldLabels.Count; $fieldIndex++) {
                        "$($fieldLabels[$fieldIndex]): $($fieldValues[$fieldIndex])"
                    }
                ) + @('Remove site', 'Done')
                Select-FromMenu -Title 'Edit site: ContosoPortal' -Items $fieldItems `
                    -MenuSections @(
                        [pscustomobject]@{
                            Title = 'Site fields'
                            StartIndex = 0
                            ItemCount = $fieldLabels.Count
                            IsAction = $false
                            Layout = 'Form'
                            Columns = @('Field', 'Value')
                            Rows = @(
                                for ($fieldIndex = 0; $fieldIndex -lt $fieldLabels.Count; $fieldIndex++) {
                                    [pscustomobject]@{ Cells = @($fieldLabels[$fieldIndex], $fieldValues[$fieldIndex]) }
                                }
                            )
                        }
                        [pscustomobject]@{ Title = 'More options'; StartIndex = $fieldLabels.Count; ItemCount = 2; IsAction = $true }
                    ) -PreserveExistingContent -SkipPromptGuidance | Out-Null
            }
            'classic-power-pages-remove' {
                $site = [ordered]@{ name = 'ContosoPortal'; path = 'power-pages/contoso-portal'; modelVersion = 1 }
                Select-FromMenu -Title "Manage site: $(Get-SetupClassicPowerPagesSiteMenuLabel -Site $site)" -Items @('Edit site', 'Remove site') `
                    -PromptGuidanceLines @('Removing a site stops exporting and deploying it. Its folder is left in the repository.') `
                    -PromptGuidanceDocRelativePath 'docs/setup/classic-power-pages.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
            }
        }
    }
    'component-mapping-code-site-folder' {
        $captureRepositoryRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository'
        New-Item -ItemType Directory -Path (Join-Path $captureRepositoryRoot 'code-sites/contoso-portal') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $captureRepositoryRoot 'code-sites/contoso-portal/powerpages.config.json') -Value '{"siteName":"Contoso Portal","compiledPath":"dist"}'
        Set-Content -LiteralPath (Join-Path $captureRepositoryRoot 'code-sites/contoso-portal/package.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $captureRepositoryRoot 'code-sites/contoso-portal/package-lock.json') -Value '{}'
        Select-SetupRepositoryPath `
            -RepositoryRoot $captureRepositoryRoot `
            -InitialRelativePath 'code-sites' `
            -Title "Code Site 'Contoso Portal'" `
            -RepositoryBranch '' `
            -HelpDocRelativePath 'docs/setup/component-mappings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-main-menu' {
        $steps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; Summary = '1 solution: ContosoApp'; IsComplete = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configure plug-ins, Code Apps and web resources'
                Summary = '1 component with no mapped source code: 1 code app'
                Warning = '1 solution component has no mapped source code (ALM-001).'
                IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{ Name = 'Configure data'; Summary = 'Not configured'; Action = {} }
        )
        Invoke-CaptureWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
    }
    'component-mapping-source-location' {
        Select-FromMenu -Title "Locate source files for Code App 'Customer Portal'" -Items @(
            'Browse files already in the repository'
            'I will add files to the repository now, then refresh'
            'Enter a repository-relative path manually'
            'Enter an absolute path or %VARIABLE% reference'
            'Skip this mapping for now'
        ) -PromptGuidanceLines @(
            'Setup works in a temporary clone of the selected repository.'
            'You can add files there or push them to the configured branch, then refresh the browser.'
            'Absolute and %VARIABLE% sources are passed to already-built output and are not checked until BUILD.'
        ) -PromptGuidanceDocRelativePath 'docs/setup/component-mappings.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-type' {
        Select-FromMenu -Title 'Mapping type for Web resource bundle' -Items @(
            'FileToFile - one source file to one solution file'
            'Folder - map a source folder'
            'FileToPath - map matching files into a solution folder'
        ) -PromptGuidanceDocRelativePath 'docs/setup/component-mappings.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-destination' {
        Read-TextWithDefault -Prompt 'Solution package destination' -DefaultValue 'WebResources\contoso_/portal' -PromptGuidanceLines @(
            'Use the path from the unpacked solution, relative to solutions/<name>.'
            'Folder mappings target a folder; FileToFile mappings target a file.'
        ) -PromptGuidanceDocRelativePath 'docs/setup/component-mappings.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-build-command' {
        Read-YesNo -Prompt 'Configure a BUILD command for this mapping?' -PromptGuidanceLines @(
            'The command runs before BUILD packs the solution.'
            'EXPORT never runs mapping build commands.'
        ) -PromptGuidanceDocRelativePath 'docs/setup/component-mappings.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-code-app-publish-method' {
        Select-FromMenu -Title "Publish method for Code App 'Customer Portal'" -Items @(
            'Patch the solution package before import (recommended)'
            'Use PAC code push after import'
        ) -PromptGuidanceDocRelativePath 'docs/setup/component-mappings.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-edit' {
        $solution = @{ name = 'ContosoApp'; mappings = @(@{ type = 'Folder'; source = 'webresources/contoso'; destination = 'WebResources\Contoso' }); codeApps = @() }
        Invoke-SetupComponentMappingEditor `
            -SolutionEntries @($solution) `
            -Candidates @() `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository') `
            -HelpDocRelativePath 'docs/setup/component-mappings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-browser' {
        $captureRepositoryRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository'
        New-Item -ItemType Directory -Path (Join-Path $captureRepositoryRoot 'code-apps/portal') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $captureRepositoryRoot 'code-apps/portal/power.config.json') -Value '{"appDisplayName":"Customer Portal"}'
        Set-Content -LiteralPath (Join-Path $captureRepositoryRoot 'code-apps/portal/package.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $captureRepositoryRoot 'code-apps/portal/package-lock.json') -Value '{}'
        Select-SetupRepositoryPath `
            -RepositoryRoot $captureRepositoryRoot `
            -InitialRelativePath 'code-apps' `
            -Title 'Select Code App project folder' `
            -RepositoryBranch '' `
            -HelpDocRelativePath 'docs/setup/component-mappings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'solution-checker-configuration' {
        $steps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; Summary = 'main: contoso_core, contoso_sales'; IsComplete = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configure Solution Checker'
                Summary = (Get-SolutionCheckerSettingsSummary -Settings (Get-CaptureSolutionCheckerSettings))
                IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{ Name = 'Configure environment settings'; Summary = 'No organization or Power Platform settings configured'; IsOptional = $true; Action = {} }
        )
        Invoke-CaptureWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
    }
    { $_ -in @(
            'solution-checker-global-menu'
            'solution-checker-enabled-menu'
            'solution-checker-geo-prompt'
            'solution-checker-threshold-menu'
            'solution-checker-ruleset-prompt'
            'solution-checker-excluded-files-menu'
            'solution-checker-excluded-files-prompt'
            'solution-checker-rule-overrides-menu'
            'solution-checker-rule-overrides-prompt'
            'solution-checker-max-parallel-prompt'
            'solution-checker-reset'
        ) } {
        Invoke-SetupSolutionCheckerSettingsEditor `
            -InitialSettings (Get-CaptureSolutionCheckerSettings) `
            -Scope Global `
            -HelpDocRelativePath 'docs/setup/solutions-and-solution-checker.md#solution-checker' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'data-configuration' {
        $dataEntries = @(
            @{ name = 'categories'; tableName = 'contoso_category'; dependsOn = @() }
            @{ tableName = 'contoso_setting'; idProperties = @('contoso_name'); onDelete = 'deactivate' }
        )
        Invoke-SetupDataConfigurationEditor `
            -Entries $dataEntries `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    { $_ -in @('data-advanced-settings', 'data-advanced-max-parallel') } {
        $dataEntries = @(
            @{ name = 'categories'; tableName = 'contoso_category'; dependsOn = @() }
            @{ tableName = 'contoso_setting'; idProperties = @('contoso_name'); onDelete = 'deactivate' }
        )
        $dataJobSettings = Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 4 } }
        $action = {
            Invoke-SetupDataConfigurationEditor `
                -Entries $dataEntries `
                -JobSettings $dataJobSettings `
                -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') { Invoke-CaptureEditorPrompt $action } else { & $action }
    }
    { $_ -in @('assets-and-hooks-step', 'assets-and-hooks-menu', 'assets-and-hooks-editor', 'assets-and-hooks-asset-source', 'assets-and-hooks-hook-stage') } {
        $captureAssetRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-assets'
        New-Item -ItemType Directory -Path (Join-Path $captureAssetRoot 'scripts') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $captureAssetRoot 'scripts/postDeploy.ps1') -Value 'param($Context)'
        Set-Content -LiteralPath (Join-Path $captureAssetRoot 'scripts/preDeploy.ps1') -Value 'param($Context)'
        $captureAssetConfiguration = [pscustomobject]@{
            Assets = @('scripts')
            Hooks  = [ordered]@{
                postDeploy = @(
                    'scripts/postDeploy.ps1'
                    [ordered]@{ path = 'scripts/preDeploy.ps1'; skipWhenDataverseDisabled = $true }
                )
            }
        }
    }
    { $_ -in @('deployment-assurance-step', 'deployment-assurance-editor') } {
        $captureAssuranceConfiguration = Get-SetupDeploymentAssuranceConfiguration -Config @{
            deploymentAssurance = @{
                preflight    = $true
                verification = $true
                backup       = @{ environments = @('TEST') }
            }
        }
        $captureAssuranceEnvironments = @('Dev-main', 'TEST', 'PROD')
    }
    { $_ -in @('dataverse-requirement-step', 'dataverse-requirement-editor', 'dataverse-requirement-prompt') } {
        $script:captureDataverseRequirementConfiguration = Get-SetupDataverseRequirementConfiguration -Config @{
            requiresDataverse = $false
        }
    }
    { $_ -in @('cmr-step', 'cmr-editor', 'cmr-app-editor', 'cmr-connection-reference-overrides', 'cmr-dataset-overrides', 'cmr-app-settings-overrides', 'cmr-configuration-files') } {
        $script:captureCmrConfiguration = Get-SetupCmrConfiguration -Config @{
            cmrCliVersion     = '1.2.0'
            cmrNodeVersion    = '24.24.0'
            cmrApps           = @(
                @{
                    key                          = 'contoso-portal'
                    sourceNamePattern            = '^Contoso Portal(?: \(Legacy\))?$'
                    deploymentMode               = 'source'
                    displayName                  = 'Contoso Portal - $(ALM_ENVIRONMENT_NAME)'
                    roleAssignments              = @(
                        @{ role = 'MicrosoftAppReader'; principals = @('alice@contoso.com', '$(CONTOSO_CMR_READERS)') }
                        @{ role = 'RepositoryContributor'; principals = @('$(CONTOSO_CMR_ADMINS)') }
                    )
                    connectionReferenceOverrides = @{
                        'shared-ref' = @{
                            authenticationType = 'ServicePrincipalOauth'
                            allowedActions     = @('$(CONTOSO_CMR_ACTION)')
                            dataSets           = @{
                                current = @{
                                    datasetName = '$(CONTOSO_CMR_DATASET)'
                                    dataSources = @{
                                        contact = @{ tableName = '$(CONTOSO_CMR_CONTACT_TABLE)'; allowedActions = @('get') }
                                    }
                                }
                            }
                        }
                    }
                    appSettings                  = @{ showHeader = '$(CONTOSO_CMR_SHOW_HEADER)' }
                    configurationFiles           = @(@{ path = 'public/appsettings.json'; buildPath = 'appsettings.json' })
                }
            )
        }
        $script:captureCmrDefaults = [pscustomobject]@{
            CmrCliVersion  = '1.2.0'
            CmrNodeVersion = '24.24.0'
        }
    }
    { $_ -in @('fabric-step', 'fabric-editor', 'fabric-workspace', 'fabric-add-workspace', 'fabric-workspace-name') } {
        $captureFabricConfiguration = Get-SetupFabricConfiguration -Config @{
            fabric = @{
                workspaces = @(
                    @{
                        name = 'sales'
                        path = 'fabric/sales'
                        workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'
                        itemTypes = @('SemanticModel', 'Report', 'Notebook', 'Lakehouse')
                        parameterFile = 'parameter.yml'
                        unpublish = $false
                    }
                )
            }
        }
        $captureFabricDefaults = [pscustomobject]@{ FabricCliVersion = '1.9.0' }
    }
    { $_ -in @('deployment-order-plan', 'deployment-order-default-plan', 'deployment-order-item-dependency', 'deployment-order-add-step') } {
        $captureOrderRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-order'
        New-Item -ItemType Directory -Path (Join-Path $captureOrderRoot 'hooks'), (Join-Path $captureOrderRoot 'data/items'), (Join-Path $captureOrderRoot 'infrastructure'), (Join-Path $captureOrderRoot 'sharepoint/core-site') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $captureOrderRoot 'hooks/existing.ps1') -Value 'param($Context)'
        Set-Content -LiteralPath (Join-Path $captureOrderRoot 'hooks/seed.ps1') -Value 'param($Context)'
        Set-Content -LiteralPath (Join-Path $captureOrderRoot 'infrastructure/main.bicep') -Value 'param location string'
        $captureOrderHooks = if ($scene -eq 'deployment-order-default-plan') {
            [pscustomobject]@{ Assets = @('hooks'); Hooks = [ordered]@{} }
        }
        else {
            Get-SetupDeploymentAssetAndHookConfiguration -Config @{
                assets = @('hooks')
                hooks  = @{ preImport = @('hooks/existing.ps1', @{ name = 'seed-reference'; script = 'hooks/seed.ps1'; dependsOn = @() }) }
            }
        }
        $captureOrderWizardState = [pscustomobject]@{
            RepositoryRoot = $captureOrderRoot
            DataEntries = if ($scene -eq 'deployment-order-default-plan') {
                @(@{ name = 'items'; path = 'data/items' })
            }
            else {
                @(@{ name = 'items'; path = 'data/items'; dependsOn = @('phase:solutionsStaged') })
            }
            Modules = [pscustomobject]@{ Modules = @(@{ type = 'bicep'; path = 'infrastructure/main.bicep' }); ShapeError = '' }
            SharePointPnp = [pscustomobject]@{
                SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
                Sets = if ($scene -eq 'deployment-order-default-plan') {
                    @([ordered]@{ name = 'core-site'; path = 'sharepoint/core-site'; siteUrlEnvironmentVariable = ''; export = $true })
                }
                else {
                    @([ordered]@{ name = 'core-site'; path = 'sharepoint/core-site'; siteUrlEnvironmentVariable = ''; export = $true; dependsOn = @('data:items') })
                }
            }
            ClassicPowerPagesSites = @()
            SolutionData = [pscustomobject]@{ Solutions = @(@{ name = 'ContosoApp' }) }
            CmrApps = @()
            ConfigurationSettings = [ordered]@{}
            AssetsAndHooks = $captureOrderHooks
            DataEntriesChanged = $false
            ModulesChanged = $false
            SharePointPnpChanged = $false
            ClassicPowerPagesSitesChanged = $false
            AssetsAndHooksChanged = $false
            DeploymentOrderChanged = $false
        }
        $action = {
            Invoke-SetupDeploymentOrderEditor `
                -WizardState $captureOrderWizardState `
                -RepositoryRoot $captureOrderRoot `
                -DataPath @('data/items') `
                -HelpDocRelativePath 'docs/setup/deployment-ordering.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        & $action
    }
    { $_ -in @('sharepoint-pnp-menu', 'sharepoint-pnp-editor', 'sharepoint-pnp-default-variable', 'sharepoint-pnp-add-set', 'sharepoint-pnp-set-name', 'sharepoint-pnp-set') } {
        $captureSharePointPnpConfiguration = Get-SetupSharePointPnpConfiguration -Config @{
        sharepointpnp = @{
            siteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
            sets = @(
                @{
                    name = 'core-site'
                    path = 'sharepoint/core-site'
                }
            )
        }
        }
    }
    { $_ -in @('playwright-tests-step', 'playwright-tests-editor', 'playwright-tests-certificate-editor', 'playwright-tests-account-values', 'playwright-tests-account-test', 'playwright-tests-account-slot') } {
        $capturePlaywrightConfiguration = [ordered]@{
            enabled              = $true
            path                 = 'tests/playwright'
            runOn                = @('preExport', 'preDeploy')
            failOperation        = $true
            timeoutMinutes       = 30
            accounts             = @('maker', 'approver')
            accountAuthentication = 'Password'
            environmentMode      = 'OptIn'
            environments         = @('Dev-main', 'TEST')
            excludedEnvironments = @()
            devWorkflow          = $true
        }
        $capturePlaywrightTargets = @(
            [pscustomobject]@{
                Name          = 'Dev-main'
                Url           = 'https://contoso-dev.crm.dynamics.com'
                Configuration = [pscustomobject]@{ ShortName = 'Dev-main'; Url = 'https://contoso-dev.crm.dynamics.com'; DataverseRuntimeValues = @{} }
            }
            [pscustomobject]@{
                Name          = 'TEST'
                Url           = 'https://contoso-test.crm.dynamics.com'
                Configuration = [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://contoso-test.crm.dynamics.com'; DataverseRuntimeValues = @{} }
            }
        )
    }
    'playwright-tests-editor' {
        Invoke-SetupPlaywrightTestEditor `
            -Configuration $capturePlaywrightConfiguration `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-playwright') `
            -BranchStates @() `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'playwright-tests-certificate-editor' {
        $capturePlaywrightConfiguration.accountAuthentication = 'Certificate'
        Invoke-SetupPlaywrightTestEditor `
            -Configuration $capturePlaywrightConfiguration `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-playwright') `
            -BranchStates @() `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'playwright-tests-account-values' {
        Select-SetupPlaywrightAccountValuesTargetEnvironment `
            -Targets $capturePlaywrightTargets `
            -Accounts @('maker', 'approver') `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'playwright-tests-account-test' {
        Select-SetupPlaywrightTestTargetEnvironment `
            -Targets $capturePlaywrightTargets `
            -Accounts @('maker', 'approver') `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'playwright-tests-account-slot' {
        Select-SetupPlaywrightTestAccountSlot `
            -Accounts @('maker', 'approver') `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'playwright-tests-step' {
        $steps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; Summary = '1 solution: ContosoApp'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure data'; Summary = 'Not configured'; IsOptional = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configure UI tests'
                IsOptional = $true
                Summary = { Get-SetupPlaywrightTestSummary -Configuration $capturePlaywrightConfiguration }
                Action = {}
            }
            [pscustomobject]@{ Name = 'Preview changes'; Summary = 'Review generated files'; Action = {} }
        )
        Invoke-CaptureWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
    }
    'assets-and-hooks-step' {
        $steps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; Summary = '1 solution: ContosoApp'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure data'; Summary = 'Not configured'; IsOptional = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configure assets and hooks'
                IsOptional = $true
                Summary = { Get-SetupDeploymentAssetAndHookSummary -Configuration $captureAssetConfiguration }
                SubItems = { Get-SetupDeploymentAssetAndHookMenuItems -Configuration $captureAssetConfiguration }
                Action = {}
            }
            [pscustomobject]@{ Name = 'Preview changes'; Summary = 'Review generated files'; Action = {} }
        )
        Invoke-CaptureWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
    }
    'sharepoint-pnp-scaffold-folder' {
        Read-TextWithDefault `
            -Prompt 'Repository-relative template set folder to create' `
            -DefaultValue 'sharepoint/site' `
            -PromptGuidanceLines @('Use a new folder. Existing files are never overwritten.') `
            -PromptGuidanceDocRelativePath 'docs/usage/sharepoint-pnp-templates.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'fabric-scaffold-path' {
        Read-TextWithDefault `
            -Prompt 'Repository-relative workspace folder path to create' `
            -DefaultValue 'fabric/sales' `
            -PromptGuidanceLines @('Use a new folder. Existing files are never overwritten.') `
            -PromptGuidanceDocRelativePath 'docs/usage/powerbi-fabric.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'sharepoint-pnp-menu' {
        $steps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; Summary = '1 solution: ContosoApp'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure assets and hooks'; Summary = 'Not configured'; IsOptional = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configure SharePoint PnP templates'
                IsOptional = $true
                Summary = { Get-SetupSharePointPnpSummary -Configuration $captureSharePointPnpConfiguration }
                SubItems = { Get-SetupSharePointPnpMenuItems -Configuration $captureSharePointPnpConfiguration }
                Action = {}
            }
            [pscustomobject]@{ Name = 'Preview changes'; Summary = 'Review generated files'; Action = {} }
        )
        Invoke-CaptureWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
    }
    'fabric-step' {
        $steps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; Summary = '1 solution: ContosoApp'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure assets and hooks'; Summary = 'Not configured'; IsOptional = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configure Power BI and Fabric workspaces'
                IsOptional = $true
                Summary = { Get-SetupFabricSummary -Configuration $captureFabricConfiguration -Defaults $captureFabricDefaults }
                SubItems = { Get-SetupFabricMenuItems -Configuration $captureFabricConfiguration }
                Action = {}
            }
            [pscustomobject]@{ Name = 'Preview changes'; Summary = 'Review generated files'; Action = {} }
        )
        Invoke-CaptureWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
    }
    { $_ -in @('fabric-editor', 'fabric-workspace', 'fabric-add-workspace', 'fabric-workspace-name') } {
        $initialEditTarget = switch ($scene) {
            'fabric-add-workspace' { [pscustomobject]@{ Kind = 'Add' } }
            { $_ -in @('fabric-workspace', 'fabric-workspace-name') } { [pscustomobject]@{ Kind = 'Workspace'; Index = 0 } }
            default { $null }
        }
        $action = {
            Invoke-SetupFabricEditor `
                -Configuration $captureFabricConfiguration `
                -InitialEditTarget $initialEditTarget `
                -Defaults $captureFabricDefaults `
                -HelpDocRelativePath 'docs/usage/powerbi-fabric.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') {
            Invoke-CaptureEditorPrompt -Action $action -StepName 'Configure Power BI and Fabric workspaces' -StepSummary '1 Fabric workspace(s); CLI 1.9.0'
        } else { & $action }
    }
    { $_ -in @('sharepoint-pnp-editor', 'sharepoint-pnp-default-variable', 'sharepoint-pnp-add-set', 'sharepoint-pnp-set-name', 'sharepoint-pnp-set') } {
        $initialEditTarget = switch ($scene) {
            'sharepoint-pnp-default-variable' { [pscustomobject]@{ Kind = 'DefaultVariable' } }
            'sharepoint-pnp-add-set' { [pscustomobject]@{ Kind = 'Add' } }
            { $_ -in @('sharepoint-pnp-set-name', 'sharepoint-pnp-set') } { [pscustomobject]@{ Kind = 'Set'; Name = 'core-site'; Index = 0 } }
            default { $null }
        }
        $action = {
            Invoke-SetupSharePointPnpEditor `
                -Configuration $captureSharePointPnpConfiguration `
                -InitialEditTarget $initialEditTarget `
                -HelpDocRelativePath 'docs/usage/sharepoint-pnp-templates.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') {
            Invoke-CaptureEditorPrompt -Action $action -StepName 'Configure SharePoint PnP templates' -StepSummary '1 template set; default URL variable SHAREPOINT_SITE_URL'
        } else { & $action }
    }
    'assets-and-hooks-editor' {
        $initialEditTarget = [pscustomobject]@{ Kind = 'Assets' }
        Invoke-SetupDeploymentAssetAndHookEditor `
            -RepositoryRoot $captureAssetRoot `
            -Configuration $captureAssetConfiguration `
            -InitialEditTarget $initialEditTarget `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'assets-and-hooks-menu' {
        Invoke-SetupDeploymentAssetAndHookEditor `
            -RepositoryRoot $captureAssetRoot `
            -Configuration $captureAssetConfiguration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'assets-and-hooks-asset-source' {
        Read-SetupDeploymentRepositoryPath `
            -RepositoryRoot $captureAssetRoot `
            -Title 'Choose an asset file or folder' `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'assets-and-hooks-hook-stage' {
        Invoke-SetupDeploymentHookStageMenu `
            -Stage 'postDeploy' `
            -RepositoryRoot $captureAssetRoot `
            -Configuration $captureAssetConfiguration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'assets-and-hooks-scaffold-script' {
        Read-TextWithDefault `
            -Prompt 'Hook script path (repository-relative)' `
            -DefaultValue 'hooks/postdeploy.ps1' `
            -PromptGuidanceLines @('Use a new .ps1 or .pwsh path. Existing files are never overwritten.') `
            -PromptGuidanceDocRelativePath 'docs/usage/writing-hooks.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'deployment-assurance-step' {
        $steps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; Summary = '1 solution: ContosoApp'; IsComplete = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configure deployment assurance'
                IsOptional = $true
                Summary = { Get-SetupDeploymentAssuranceSummary -Configuration $captureAssuranceConfiguration }
                Action = {}
            }
            [pscustomobject]@{ Name = 'Preview changes'; Summary = 'Review generated files'; Action = {} }
        )
        Invoke-CaptureWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
    }
    'deployment-assurance-editor' {
        Invoke-SetupDeploymentAssuranceEditor `
            -Configuration $captureAssuranceConfiguration `
            -KnownEnvironments $captureAssuranceEnvironments `
            -HelpDocRelativePath 'docs/usage/deployment-assurance.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'dataverse-requirement-step' {
        $steps = @(
            [pscustomobject]@{
                Name = 'Configure Dataverse requirement'
                Help = Get-SetupStepHelpText -Name 'Configure Dataverse requirement'
                IsComplete = $true
                Summary = { Get-SetupDataverseRequirementSummary -Configuration $script:captureDataverseRequirementConfiguration }
                Action = {}
            }
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; Summary = '1 solution: ContosoApp'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Preview changes'; Summary = 'Review generated files'; Action = {} }
        )
        Invoke-CaptureWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
    }
    'dataverse-requirement-editor' {
        Invoke-SetupDataverseRequirementEditor `
            -Configuration $script:captureDataverseRequirementConfiguration `
            -HelpDocRelativePath 'docs/setup/dataverse-requirement.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'dataverse-requirement-prompt' {
        Read-YesNo `
            -Prompt 'Must every configured Power Platform environment include Dataverse?' `
            -PromptGuidanceLines @('No keeps Dataverse-dependent features off and allows Dataverse-independent features such as CMR apps. Yes requires Dataverse in every configured environment.') `
            -PromptGuidanceDocRelativePath 'docs/setup/dataverse-requirement.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef `
            -DefaultNo | Out-Null
    }
    'cmr-step' {
        $steps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; Summary = '1 solution: ContosoApp'; IsComplete = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configure Copilot Managed Runtime apps'
                IsOptional = $true
                Summary = { Get-SetupCmrSummary -Configuration $script:captureCmrConfiguration -Defaults $script:captureCmrDefaults }
                Action = {}
            }
            [pscustomobject]@{ Name = 'Preview changes'; Summary = 'Review generated files'; Action = {} }
        )
        Invoke-CaptureWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
    }
    'cmr-editor' {
        Invoke-SetupCmrEditor `
            -Configuration $script:captureCmrConfiguration `
            -Defaults $script:captureCmrDefaults `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'cmr-app-editor' {
        Invoke-SetupCmrEditor `
            -Configuration $script:captureCmrConfiguration `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'App'; Index = 0 }) `
            -Defaults $script:captureCmrDefaults `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'cmr-connection-reference-overrides' {
        $captureCmrApp = @($script:captureCmrConfiguration.Apps)[0]
        Invoke-SetupCmrConnectionReferenceOverridesEditor `
            -App $captureCmrApp `
            -AppKey 'contoso-portal' `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'cmr-dataset-overrides' {
        $captureCmrApp = @($script:captureCmrConfiguration.Apps)[0]
        $captureCmrOverride = @($captureCmrApp.connectionReferenceOverrides.Values)[0]
        Invoke-SetupCmrDataSetOverridesEditor `
            -ReferenceOverride $captureCmrOverride `
            -AppKey 'contoso-portal' `
            -ReferenceName 'shared-ref' `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'cmr-app-settings-overrides' {
        $captureCmrApp = @($script:captureCmrConfiguration.Apps)[0]
        Invoke-SetupCmrAppSettingsEditor `
            -App $captureCmrApp `
            -AppKey 'contoso-portal' `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'cmr-configuration-files' {
        $captureCmrApp = @($script:captureCmrConfiguration.Apps)[0]
        Invoke-SetupCmrConfigurationFilesEditor `
            -App $captureCmrApp `
            -AppKey 'contoso-portal' `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'configuration-settings-menu' {
        Invoke-SetupConfigurationSettingsEditor `
            -InitialSettings @{ powerPlatformSettings = @{ PowerApps_AllowCodeApps = '$true' } } `
            -HelpDocRelativePath 'docs/setup/configuration-settings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'configuration-settings-item-menu' {
        Invoke-SetupConfigurationSettingsEditor `
            -InitialSettings @{ powerPlatformSettings = @{ PowerApps_AllowCodeApps = '$true' } } `
            -HelpDocRelativePath 'docs/setup/configuration-settings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'configuration-settings-catalog' {
        Invoke-SetupConfigurationSettingsEditor `
            -InitialSettings @{} `
            -HelpDocRelativePath 'docs/setup/configuration-settings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    { $_ -in @('environment-value-sources-editor', 'environment-value-sources-variables-editor', 'environment-value-sources-variables-branch', 'environment-value-sources-secrets-editor', 'environment-value-sources-keyvault-secrets') } {
        $captureSources = [ordered]@{
            variables = [ordered]@{
                mode = 'repository'
                file = [ordered]@{ path = 'environments/{environment}.values.json'; branch = 'main' }
            }
            secrets = [ordered]@{
                mode = 'keyVault'
                keyVault = [ordered]@{
                    name = 'contoso-{environmentPrefix}-kv'
                    convention = [ordered]@{ enabled = $true; template = '{environmentPrefix}-{name}'; unprefixedFallback = $true }
                    secrets = [ordered]@{ 'DataverseEnvVar_contoso_ApiKey' = '{environmentPrefix}-custom-api-key' }
                }
            }
            environments = [ordered]@{
                PROD = [ordered]@{ variables = [ordered]@{ mode = 'provider' } }
            }
        }
        $captureTarget = switch ($scene) {
            'environment-value-sources-variables-editor' { [pscustomobject]@{ Kind = 'VariablesSource'; EnvironmentName = 'TEST-main' } }
            'environment-value-sources-variables-branch' { [pscustomobject]@{ Kind = 'VariablesSource'; EnvironmentName = 'TEST-main' } }
            'environment-value-sources-secrets-editor' { [pscustomobject]@{ Kind = 'SecretsSource'; EnvironmentName = 'TEST-main' } }
            'environment-value-sources-keyvault-secrets' { [pscustomobject]@{ Kind = 'KeyVaultMappings'; EnvironmentName = 'TEST-main' } }
            default { $null }
        }
        Invoke-SetupEnvironmentValueSourceEditor `
            -InitialSources $captureSources `
            -EnvironmentNames @('DEV', 'TEST-main', 'PROD') `
            -SecretVariableNames @('DataverseEnvVar_contoso_ApiKey', 'DataverseEnvVar_contoso_ApiSecret') `
            -DefaultBranch 'main' `
            -InitialEditTarget $captureTarget `
            -KeyVaultNameProvider { @('contoso-alm-kv', 'contoso-test-kv') } `
            -KeyVaultSecretNameProvider { @('TEST-MAIN-DataverseEnvVar-contoso-ApiKey', 'TEST-MAIN-DataverseEnvVar-contoso-ApiSecret') } `
            -HelpDocRelativePath 'docs/usage/environment-value-sources.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'data-entry-deletion' {
        $action = {
            Read-SetupDataDeletionMode `
                -ExistingEntry @{ tableName = 'contoso_setting'; onDelete = 'delete' } `
                -Name 'contoso_setting' `
                -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') { Invoke-CaptureEditorPrompt $action } else { & $action }
    }
    'data-cmt-schema' {
        $captureCmtRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-cmt'
        New-Item -ItemType Directory -Path (Join-Path $captureCmtRoot 'config') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $captureCmtRoot 'config/contoso-settings-schema.xml') -Value '<entities />'
        Set-Content -LiteralPath (Join-Path $captureCmtRoot 'contoso-schema.xml') -Value '<entities />'
        $action = {
            Invoke-SetupDataConfigurationEditor `
                -Entries @(@{ name = 'categories'; tableName = 'contoso_category'; dependsOn = @() }) `
                -RepositoryRoot $captureCmtRoot `
                -RepositoryBranch 'main' `
                -InitialEditTarget ([pscustomobject]@{ Kind = 'ConvertCmtSchema' }) `
                -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') { Invoke-CaptureEditorPrompt $action } else { & $action }
    }
    'data-entry-fetchxml' {
        $sampleFetchXml = "<fetch>`n  <entity name=`"queue`">`n    <attribute name=`"name`" />`n  </entity>`n</fetch>"
        $action = {
            Read-SetupDataFetchXml `
                -ExistingFetchXml $sampleFetchXml `
                -TableName 'queue' `
                -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') { Invoke-CaptureEditorPrompt $action } else { & $action }
    }
    'data-entry-fetchxml-error' {
        $sampleFetchXml = "<fetch>`n  <entity name=`"queue`">`n    <attribute name=`"name`" />`n  </entity>`n</fetch>"
        $action = {
            Read-SetupDataFetchXml `
                -ExistingFetchXml $sampleFetchXml `
                -TableName 'queue' `
                -ValidateFetchXml { throw 'The attribute name does not exist on the queue table.' } `
                -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') { Invoke-CaptureEditorPrompt $action } else { & $action }
    }
    'data-entry-text' {
        $action = {
            Read-SetupDataEntryText `
                -Entry @{ tableName = 'contoso_setting'; idProperties = @('contoso_name') } `
                -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') { Invoke-CaptureEditorPrompt $action } else { & $action }
    }
    'data-entry-menu' {
        $sampleTables = @(
            [pscustomobject]@{ LogicalName = 'contoso_category'; DisplayName = 'Category' }
            [pscustomobject]@{ LogicalName = 'contoso_setting'; DisplayName = 'Configuration Setting' }
        )
        $action = {
            Read-SetupDataEntry `
                -ExistingEntry @{
                    tableName = 'contoso_setting'
                    name = 'settings'
                    path = 'data/settings'
                    columns = @('contoso_name', 'contoso_value')
                    idProperties = @('contoso_name')
                    onDelete = 'deactivate'
                    dependsOn = @()
                } `
                -OtherEntries @() `
                -AvailableTables $sampleTables `
                -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') { Invoke-CaptureEditorPrompt $action } else { & $action }
    }
    { $_ -in @('data-entry-add', 'data-entry-edit') } {
        $dataEntry = @{ name = 'categories'; tableName = 'contoso_category'; dependsOn = @() }
        $dataEntries = @($dataEntry)
        $availableTables = @(
            [pscustomobject]@{ LogicalName = 'account'; DisplayName = 'Account' }
            [pscustomobject]@{ LogicalName = 'contact'; DisplayName = 'Contact' }
            [pscustomobject]@{ LogicalName = 'contoso_category'; DisplayName = 'Category' }
            [pscustomobject]@{ LogicalName = 'contoso_setting'; DisplayName = 'Configuration Setting' }
            [pscustomobject]@{ LogicalName = 'queue'; DisplayName = 'Queue' }
            [pscustomobject]@{ LogicalName = 'team'; DisplayName = 'Team' }
        )
        $initialEditTarget = if ($scene -eq 'data-entry-edit') {
            [pscustomobject]@{
                Kind  = 'DataEntry'
                Label = Get-SetupDataEntryLabel -Entry $dataEntry
            }
        }
        else {
            [pscustomobject]@{ Kind = 'AddDataEntry' }
        }
        if ($captureMode -eq 'Web') {
            $dataSteps = @(
                [pscustomobject]@{
                    Name = 'Configure data'
                    Summary = '1 entry: categories -> data/contoso_category'
                    IsComplete = $true
                    Action = {
                        Invoke-SetupDataConfigurationEditor `
                            -Entries $dataEntries `
                            -AvailableTables $availableTables `
                            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                            -HelpRef $script:ALM4DataverseRef | Out-Null
                    }
                }
            )
            Invoke-CaptureWizard `
                -Title 'GitHub Actions ALM4Dataverse setup' `
                -Steps $dataSteps `
                -PreviewAction {} `
                -ApplyAction {} | Out-Null
        }
        else {
            Invoke-SetupDataConfigurationEditor `
                -Entries $dataEntries `
                -AvailableTables $availableTables `
                -InitialEditTarget $initialEditTarget `
                -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
    }
    'github-advanced-settings' {
        $tuningState = [pscustomobject]@{
            BuildExportTuning        = [ordered]@{
                'buildVersion.branches' = [ordered]@{ develop = '1.5' }
                'export.maxParallel'    = 3
            }
            BuildExportTuningChanged = $false
        }
        $advancedSteps = @(
            [pscustomobject]@{
                Name = 'Configure job runners'
                Summary = 'Provider defaults'
                IsComplete = $true
                IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'GitHub OIDC subject format'
                Summary = 'Legacy subjects'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'PAC CLI version'
                Summary = 'Shared default (2.17.1)'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Node.js version'
                Summary = 'Shared default (26)'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'PowerShell module dependencies'
                Summary = '2 shared module(s)'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'NuGet dependencies'
                Summary = '1 shared package(s)'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Bicep and Terraform modules'
                Summary = '1 module(s) configured'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Configuration ownership'
                Summary = (Get-SetupConfigurationOwnershipSummary -Ownership @(
                    Get-SetupConfigurationOwnership -Configuration @{
                        provider = 'GitHub'
                        repository = 'example-org/alm-templates'
                        ref = 'stable'
                        GitHubUseEnvironments = $true
                        GitHubDeploymentPromotionMode = 'manual-gate-tag'
                        GitHubUseRepositoryVariablePrefix = $true
                        branches = @{}
                        solutions = @()
                        data = @()
                    }))
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Static analysis'
                Summary = (Get-SetupStaticAnalysisSummary -Configuration @{ exclude = @('legacy/*') })
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Configure environment value sources'
                Summary = 'Variables: repository file environments/{environment}.values.json; Secrets: Azure Key Vault contoso-{environmentPrefix}-kv'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Configure deployment order'
                Summary = 'Default deployment order'
                IsComplete = $true
                IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Warning suppressions'
                Summary = 'No suppressed warnings'
                IsComplete = $true
                IsOptional = $true
                Action = {}
            }
            New-SetupBuildExportTuningWizardStep -Scope Version -Name 'Version base and branch overrides' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Export -Name 'Export concurrency' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Build -Name 'Build concurrency, workarounds and version collision guard' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Import -Name 'Import timeout' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
        )
        Invoke-CaptureWizard `
            -Title 'Advanced GitHub settings' `
            -Steps $advancedSteps `
            -ApplyAction { return $true } `
            -ApplyActionName 'Back to setup' `
            -ReturnToCaller `
            -HelpDocRelativePath 'docs/setup/advanced-settings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    { $_ -in @('github-runner-menu', 'github-runner-configuration') } {
        $runnerPrompt = {
            Invoke-SetupRunnerConfigurationEditor `
                -Provider GitHub `
                -InitialConfiguration ([ordered]@{
                    GitHub = [ordered]@{
                        default = [ordered]@{
                            runsOn = @('self-hosted', 'linux', 'x64')
                            container = [ordered]@{ image = 'ghcr.io/example/alm-runner:1.0' }
                        }
                        jobs = [ordered]@{
                            deployment = [ordered]@{
                                runsOn = @('self-hosted', 'linux', 'x64', 'deployment')
                            }
                        }
                    }
                }) `
                -HelpDocRelativePath 'docs/setup/advanced-settings.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') {
            $runnerSteps = @(
                [pscustomobject]@{
                    Name = 'Configure job runners'
                    Summary = 'GitHub default; 1 job override'
                    IsComplete = $true
                    IsOptional = $true
                    Action = $runnerPrompt
                }
            )
            Invoke-CaptureWizard `
                -Title 'Advanced GitHub settings' `
                -Steps $runnerSteps `
                -ApplyAction { return $true } `
                -ApplyActionName 'Back to setup' `
                -ReturnToCaller `
                -HelpDocRelativePath 'docs/setup/advanced-settings.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        else {
            & $runnerPrompt
        }
    }
    'azdo-advanced-settings' {
        $tuningState = [pscustomobject]@{
            BuildExportTuning        = [ordered]@{
                'buildVersion.branches' = [ordered]@{ develop = '1.5' }
                'export.maxParallel'    = 3
            }
            BuildExportTuningChanged = $false
        }
        $advancedSteps = @(
            [pscustomobject]@{
                Name = 'Configure job runners'
                Summary = 'Provider defaults'
                IsComplete = $true
                IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'PAC CLI version'
                Summary = 'Shared default (2.17.1)'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Node.js version'
                Summary = 'Shared default (26)'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'PowerShell module dependencies'
                Summary = '2 shared module(s)'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'NuGet dependencies'
                Summary = '1 shared package(s)'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Bicep and Terraform modules'
                Summary = '1 module(s) configured'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Configuration ownership'
                Summary = (Get-SetupConfigurationOwnershipSummary -Ownership @(
                    Get-SetupConfigurationOwnership -Configuration @{
                        provider = 'azDO'
                        repository = 'ALM4Dataverse'
                        ref = 'stable'
                        azDOUseAlm4DataverseExtension = $true
                        branches = @{}
                        solutions = @()
                        data = @()
                    }))
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Static analysis'
                Summary = (Get-SetupStaticAnalysisSummary -Configuration @{ exclude = @('legacy/*') })
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Configure environment value sources'
                Summary = 'Variables: repository file environments/{environment}.values.json; Secrets: Azure Key Vault contoso-{environmentPrefix}-kv'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Configure deployment order'
                Summary = 'Default deployment order'
                IsComplete = $true
                IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'Warning suppressions'
                Summary = 'No suppressed warnings'
                IsComplete = $true
                IsOptional = $true
                Action = {}
            }
            New-SetupBuildExportTuningWizardStep -Scope Version -Name 'Version base and branch overrides' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Export -Name 'Export concurrency' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Build -Name 'Build concurrency, workarounds and version collision guard' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Import -Name 'Import timeout' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
        )
        Invoke-CaptureWizard `
            -Title 'Advanced Azure DevOps settings' `
            -Steps $advancedSteps `
            -ApplyAction { return $true } `
            -ApplyActionName 'Back to setup' `
            -ReturnToCaller `
            -HelpDocRelativePath 'docs/setup/advanced-settings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    { $_ -in @('azdo-runner-menu', 'azdo-runner-configuration') } {
        $runnerPrompt = {
            Invoke-SetupRunnerConfigurationEditor `
                -Provider azDO `
                -InitialConfiguration ([ordered]@{
                    azDO = [ordered]@{
                        default = [ordered]@{
                            pool = [ordered]@{ vmImage = 'ubuntu-latest' }
                            container = [ordered]@{ image = 'ubuntu:24.04' }
                        }
                        jobs = [ordered]@{
                            deployment = [ordered]@{
                                pool = [ordered]@{
                                    name = 'Example-Production'
                                    demands = @('Agent.OS -equals Linux')
                                }
                            }
                        }
                    }
                }) `
                -HelpDocRelativePath 'docs/setup/advanced-settings.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') {
            $runnerSteps = @(
                [pscustomobject]@{
                    Name = 'Configure job runners'
                    Summary = 'Azure DevOps default; 1 job override'
                    IsComplete = $true
                    IsOptional = $true
                    Action = $runnerPrompt
                }
            )
            Invoke-CaptureWizard `
                -Title 'Advanced Azure DevOps settings' `
                -Steps $runnerSteps `
                -ApplyAction { return $true } `
                -ApplyActionName 'Back to setup' `
                -ReturnToCaller `
                -HelpDocRelativePath 'docs/setup/advanced-settings.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        else {
            & $runnerPrompt
        }
    }
    { $_ -in @('runtime-dependency-pac-cli', 'runtime-dependency-node', 'runtime-dependency-modules', 'runtime-dependency-nuget') } {
        $captureDependencyDefaults = [pscustomobject]@{
            IsAvailable        = $true
            PacCliVersion      = '2.17.1'
            NodeVersion        = '26'
            ScriptDependencies = [ordered]@{
                'Rnwood.Dataverse.Data.PowerShell' = '4.1.1'
                'Az.Accounts'                      = '5.5.5'
            }
            NuGetDependencies  = [ordered]@{ DotLiquid = '2.3.260' }
        }
        $captureDependencies = [pscustomobject]@{
            PacCliVersion                = '2.15.0'
            NodeVersion                  = '22'
            ScriptDependencies           = [ordered]@{ 'PnP.PowerShell' = '1.12.0' }
            NuGetDependencies            = [ordered]@{ 'Newtonsoft.Json' = '13.0.3' }
            ScriptDependenciesShapeError = ''
            NuGetDependenciesShapeError  = ''
        }
        $dependencyItem = switch ($scene) {
            'runtime-dependency-pac-cli' { 'PacCliVersion' }
            'runtime-dependency-node' { 'NodeVersion' }
            'runtime-dependency-modules' { 'ScriptDependencies' }
            'runtime-dependency-nuget' { 'NuGetDependencies' }
        }
        Invoke-SetupRuntimeDependencyEditor `
            -Item $dependencyItem `
            -Configuration $captureDependencies `
            -Defaults $captureDependencyDefaults `
            -HelpDocRelativePath 'docs/setup/runtime-dependencies.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'module-configuration-editor' {
        $captureModules = [pscustomobject]@{
            Modules = @(
                [ordered]@{
                    type = 'bicep'
                    path = 'infrastructure/main.bicep'
                    scope = [ordered]@{
                        type = 'resourceGroup'
                        subscriptionId = 'AZURE_SUBSCRIPTION_ID'
                        resourceGroup = 'AZURE_RESOURCE_GROUP'
                    }
                    parameters = [ordered]@{ location = 'AZURE_LOCATION' }
                }
            )
            ShapeError = ''
        }
        Invoke-SetupModuleEditor `
            -Configuration $captureModules `
            -HelpDocRelativePath 'docs/usage/adding-azure-resources.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'module-scaffold-folder' {
        Read-TextWithDefault `
            -Prompt 'Infrastructure module folder (repository-relative)' `
            -DefaultValue 'infrastructure/main' `
            -PromptGuidanceLines @('Use a new folder such as infrastructure/main. Existing files are not overwritten.') `
            -PromptGuidanceDocRelativePath 'docs/usage/adding-azure-resources.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'module-scaffold-scope' {
        Select-FromMenu `
            -Title 'Deployment scope' `
            -Items @('resourceGroup', 'subscription', 'managementGroup', 'tenant') `
            -PromptGuidanceDocRelativePath 'docs/usage/adding-azure-resources.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'security-assignments-menu' {
        $captureSecurityAssignments = [ordered]@{
            maxParallel = 2
            excludeEnvironments = @('BUILD-*')
            securityRoles = @(
                [ordered]@{
                    mode = 'Add'
                    roleBusinessUnit = 'Contoso'
                    roles = @('Contoso App User')
                    principal = [ordered]@{ type = 'Team'; name = 'Contoso App Team' }
                }
                [ordered]@{
                    mode = 'Replace'
                    roleBusinessUnit = 'Contoso'
                    roles = @('Contoso App User', 'Basic User')
                    principal = [ordered]@{ type = 'User'; name = 'maker@contoso.com' }
                }
            )
            columnSecurityProfiles = @(
                [ordered]@{
                    name = 'Contoso Field Security'
                    principal = [ordered]@{ type = 'Team'; name = 'Contoso App Team' }
                }
            )
            teamMemberships = @(
                [ordered]@{
                    team = [ordered]@{ name = 'Contoso App Team'; businessUnit = 'Contoso' }
                    principal = [ordered]@{ type = 'User'; name = 'maker@contoso.com' }
                }
            )
        }
        Invoke-SetupSecurityAssignmentEditor `
            -Configuration $captureSecurityAssignments `
            -EnvironmentUrl '' `
            -HelpDocRelativePath 'docs/usage/security-assignments.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'module-advanced-menu' {
        $captureModuleState = [pscustomobject]@{
            Modules = [pscustomobject]@{
                Modules = @(
                    [ordered]@{
                        type = 'bicep'
                        path = 'infrastructure/main.bicep'
                        parameters = [ordered]@{ location = 'AZURE_LOCATION' }
                    }
                )
                ShapeError = ''
            }
            ModulesChanged = $false
            RepositoryRoot = ''
            RepositoryBranch = 'main'
        }
        Invoke-CaptureWizard `
            -Title 'Advanced setup' `
            -Steps @(New-SetupModuleWizardStep -WizardState $captureModuleState -HelpRef $script:ALM4DataverseRef) `
            -ApplyAction { return $true } `
            -ApplyActionName 'Back to setup' `
            -ReturnToCaller `
            -HelpDocRelativePath 'docs/setup/advanced-settings.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'module-location-editor' {
        Read-SetupModuleEntry `
            -HelpDocRelativePath 'docs/usage/adding-azure-resources.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'module-path-browser' {
        $captureModuleRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-module-capture-repository'
        New-Item -ItemType Directory -Path (Join-Path $captureModuleRoot 'infrastructure') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $captureModuleRoot 'infrastructure/main.bicep') -Value 'param location string'
        Select-SetupRepositoryPath `
            -RepositoryRoot $captureModuleRoot `
            -InitialRelativePath 'infrastructure' `
            -Title 'Choose the module file or folder' `
            -AllowFiles `
            -RepositoryBranch '' `
            -HelpDocRelativePath 'docs/usage/adding-azure-resources.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'module-parameter-editor' {
        $captureParameters = [ordered]@{
            location = 'AZURE_LOCATION'
            environmentName = 'TARGET_ENVIRONMENT'
        }
        Invoke-SetupModuleParameterEditor `
            -Parameters $captureParameters `
            -HelpDocRelativePath 'docs/usage/adding-azure-resources.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'build-export-tuning-editor' {
        $tuningPrompt = {
            Invoke-SetupBuildExportTuningEditor `
                -Settings ([ordered]@{
                    'export.maxParallel' = 3
                }) `
                -Scope Export `
                -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') {
            $tuningSteps = @(
                [pscustomobject]@{
                    Name = 'Export concurrency'
                    IsComplete = $true
                    Summary = 'Parallel; max parallel 3; 4 concurrent operations'
                    Action = $tuningPrompt
                }
            )
            Invoke-CaptureWizard `
                -Title 'Advanced GitHub settings' `
                -Steps $tuningSteps `
                -ApplyAction { return $true } `
                -ApplyActionName 'Back to setup' `
                -ReturnToCaller `
                -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        else {
            & $tuningPrompt
        }
    }
    'build-export-tuning-build-editor' {
        $tuningPrompt = {
            Invoke-SetupBuildExportTuningEditor `
                -Settings ([ordered]@{
                    'build.maxParallel' = 3
                    usePackageDeployer  = $true
                }) `
                -Scope Build `
                -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') {
            $tuningSteps = @(
                [pscustomobject]@{
                    Name = 'Build concurrency, workarounds and version collision guard'
                    IsComplete = $true
                    Summary = 'Parallel; max parallel 3; collision guard on; Package Deployer on; agent attachment paths on'
                    Action = $tuningPrompt
                }
            )
            Invoke-CaptureWizard `
                -Title 'Advanced GitHub settings' `
                -Steps $tuningSteps `
                -ApplyAction { return $true } `
                -ApplyActionName 'Back to setup' `
                -ReturnToCaller `
                -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        else {
            & $tuningPrompt
        }
    }
    { $_ -in @('static-analysis-editor', 'static-analysis-npm-editor') } {
        $staticAnalysisPrompt = if ($scene -eq 'static-analysis-npm-editor') {
            {
                Invoke-SetupStaticAnalysisEcosystemEditor `
                    -Configuration ([ordered]@{
                        ecosystems = [ordered]@{
                            npm = [ordered]@{
                                requiredPackages  = @('eslint-plugin-custom')
                                eslintConfigFiles = @('eslint.config.custom.mjs')
                            }
                        }
                    }) `
                    -Scope Npm `
                    -HelpDocRelativePath 'docs/setup/static-analysis.md' `
                    -HelpRef $script:ALM4DataverseRef | Out-Null
            }
        }
        else {
            {
                Invoke-SetupStaticAnalysisEditor `
                    -InitialConfiguration ([ordered]@{
                        exclude = @('legacy/*', 'tools/old-app')
                    }) `
                    -HelpDocRelativePath 'docs/setup/static-analysis.md' `
                    -HelpRef $script:ALM4DataverseRef | Out-Null
            }
        }
        if ($captureMode -eq 'Web') {
            $stepName = if ($scene -eq 'static-analysis-npm-editor') { 'JavaScript and TypeScript checks' } else { 'Static analysis' }
            $staticAnalysisSteps = @(
                [pscustomobject]@{
                    Name       = $stepName
                    IsComplete = $true
                    IsOptional = $true
                    Summary    = if ($scene -eq 'static-analysis-npm-editor') { 'npm checks on; 3 override(s)' } else { 'npm checks on; .NET checks on; 2 excluded project folder(s)' }
                    Action     = $staticAnalysisPrompt
                }
            )
            Invoke-CaptureWizard `
                -Title 'Advanced GitHub settings' `
                -Steps $staticAnalysisSteps `
                -ApplyAction { return $true } `
                -ApplyActionName 'Back to setup' `
                -ReturnToCaller `
                -HelpDocRelativePath 'docs/setup/static-analysis.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        else {
            & $staticAnalysisPrompt
        }
    }
    'warning-suppressions-editor' {
        $suppressionPrompt = {
            Invoke-SetupWarningSuppressionEditor `
                -InitialSuppressions @(
                    [ordered]@{
                        id     = 'ALM-001'
                        scope  = 'solutions/ContosoApp'
                        reason = 'Code App source is maintained in another repository.'
                    }
                ) `
                -InitialErrors @('ALM-007') `
                -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') {
            $suppressionSteps = @(
                [pscustomobject]@{
                    Name       = 'Warning suppressions'
                    IsComplete = $true
                    IsOptional = $true
                    Summary    = '1 suppressed warning; 1 warning treated as error'
                    Action     = $suppressionPrompt
                }
            )
            Invoke-CaptureWizard `
                -Title 'Advanced GitHub settings' `
                -Steps $suppressionSteps `
                -ApplyAction { return $true } `
                -ApplyActionName 'Back to setup' `
                -ReturnToCaller `
                -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        else {
            & $suppressionPrompt
        }
    }
    'github-oidc-identity' {
        $oidcPrompt = {
            Select-FromMenu `
                -Title "GitHub OIDC subject format for 'example-org/sample-app'" `
                -Items @(
                    'Immutable subjects (recommended)'
                    'Legacy subjects'
                ) `
                -PromptGuidanceLines @(
                    'Applies when at least one ALM4Dataverse credential uses workload identity federation.'
                    'Immutable owner/repository IDs reduce the risk of trust being reused after a name is recycled.'
                    'Risk: other workflows or applications in this repository that trust legacy subjects may stop authenticating until their cloud credentials are updated.'
                    'Changelog: https://github.blog/changelog/2026-04-23-immutable-subject-claims-for-github-actions-oidc-tokens/#opt-in-for-existing-repositories'
                ) `
                -PromptGuidanceDocRelativePath 'docs/config/github-secrets.md' `
                -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') {
            $advancedSteps = @(
                [pscustomobject]@{
                    Name = 'GitHub OIDC subject format'
                    Summary = 'Legacy subjects'
                    IsComplete = $true
IsOptional = $true
                    Action = $oidcPrompt
                }
            )
            Invoke-CaptureWizard `
                -Title 'Advanced GitHub settings' `
                -Steps $advancedSteps `
                -ApplyAction { return $true } `
                -ApplyActionName 'Back to setup' `
                -ReturnToCaller `
                -HelpDocRelativePath 'docs/config/github-secrets.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        else {
            & $oidcPrompt
        }
    }
    { $_ -in @('publication-method-branch', 'publication-method-mode') } {
        $publicationBranchStates = @(
            [pscustomobject]@{ BranchName = 'main' }
            [pscustomobject]@{ BranchName = 'develop' }
        )
        Get-SetupSingleBranchPublishPlan `
            -ProviderName 'repository' `
            -RepositoryName 'example-org/contoso-crm' `
            -DefaultBranch 'main' `
            -BranchStates $publicationBranchStates `
            -DefaultCommitMessage 'Add ALM4Dataverse GitHub Actions workflows for all configured branches' `
            -DefaultPullRequestDescription 'This pull request adds the ALM4Dataverse GitHub Actions workflows and repository configuration for all configured branches.' `
            -DocRelativePath 'docs/setup/automated-setup.md#5-preview-and-apply' `
            -Ref $script:ALM4DataverseRef | Out-Null
    }
    { $_ -in @('github-menu-new-repository', 'github-menu-existing-repository', 'github-menu-unavailable-shared-repository', 'azdo-menu-new-repository', 'azdo-menu-existing-repository', 'azdo-menu-unavailable-shared-repository') } {
        $isGitHubSetup = $scene.StartsWith('github-', [StringComparison]::Ordinal)
        $isSharedRepositoryUnavailable = $scene -like '*unavailable-shared-repository'
        $isExistingRepository = $scene -like '*existing-repository' -or $isSharedRepositoryUnavailable
        $branchStepName = 'Choose branches and environments'
        $branchStates = if ($isExistingRepository) {
            $script:existingRepositoryBranchMenuStates
        }
        else {
            $script:newRepositoryBranchMenuStates
        }
        $setupTitle = if ($isGitHubSetup) {
            'GitHub Actions ALM4Dataverse setup'
        }
        else {
            'Azure DevOps ALM4Dataverse setup'
        }
        $stepNames = if ($isGitHubSetup) {
            @(
                $branchStepName,
                'Configure solutions',
                'Configure Dynamics 365 apps',
                'Configure environment settings',
                'Configure plug-ins, Code Apps and web resources',
                'Configure data',
                'Configure assets and hooks',
                'Configure SharePoint PnP templates',
                'Configure Power BI and Fabric workspaces',
                'Configure classic Power Pages sites',
                'Advanced'
            )
        }
        else {
            @(
                $branchStepName,
                'Configure solutions',
                'Configure Dynamics 365 apps',
                'Configure environment settings',
                'Configure plug-ins, Code Apps and web resources',
                'Configure data',
                'Configure assets and hooks',
                'Configure SharePoint PnP templates',
                'Configure Power BI and Fabric workspaces',
                'Configure classic Power Pages sites',
                'Advanced'
            )
        }
        $sampleD365Apps = if ($isExistingRepository) {
            @(
                [ordered]@{ uniqueName = 'msdyn_SalesApp'; minimumVersion = '1.2.3.4' }
                [ordered]@{ uniqueName = 'msdyn_CustomerService' }
            )
        }
        else {
            @()
        }
        $branchSummaries = if ($isExistingRepository) {
            @{
                'Configure solutions' = 'develop: Core, Sales'
                'Configure Dynamics 365 apps' = Get-SetupD365AppConfigurationSummary `
                    -Applications $sampleD365Apps `
                    -SourceBranch 'develop'
                'Configure plug-ins, Code Apps and web resources' = '1 mapping'
                'Configure data' = '2 entries: categories, contoso_setting'
                'Configure assets and hooks' = '1 asset; 1 hook stage: postDeploy'
                'Configure SharePoint PnP templates' = '1 template set; default URL variable SHAREPOINT_SITE_URL'
                'Configure Power BI and Fabric workspaces' = '1 Fabric workspace(s); CLI 1.9.0'
                'Configure classic Power Pages sites' = '1 site: ContosoPortal'
                'Advanced' = if ($isGitHubSetup) {
                    'PAC CLI: shared default; Node.js: shared default; Modules: shared defaults; NuGet: shared defaults; OIDC subjects: immutable; Version 1.0; export parallel (max 2/4); build parallel (max 2, collision guard on, Package Deployer off, agent attachment paths on); import timeout 10800s'
                }
                else {
                    'PAC CLI: shared default; Node.js: shared default; Modules: shared defaults; NuGet: shared defaults; Version 1.0; export parallel (max 2/4); build parallel (max 2, collision guard on, Package Deployer off, agent attachment paths on); import timeout 10800s'
                }
            }
        }
        else {
            @{}
        }
        $sampleSettings = if ($isExistingRepository) {
            Get-SetupConfigurationSettingMaps -Configuration @{
                organizationSettings = @{ isemailmonitoringallowed = '$ORG_EMAIL_MONITORING' }
                powerPlatformSettings = @{ PowerApps_AllowCodeApps = '$true' }
            }
        }
        else {
            Get-SetupConfigurationSettingMaps -Configuration @{}
        }
        $sampleSolutionData = if ($isExistingRepository) {
            [pscustomobject]@{
                Solutions = @(
                    @{ name = 'Core' }
                    @{ name = 'Sales' }
                )
            }
        }
        else {
            [pscustomobject]@{ Solutions = @() }
        }
        $sampleDataEntries = if ($isExistingRepository) {
            @(
                @{ tableName = 'contoso_category' }
                @{ tableName = 'contoso_setting' }
            )
        }
        else {
            @()
        }
        $sampleAssetAndHookConfiguration = if ($isExistingRepository) {
            [pscustomobject]@{
                Assets = @('scripts')
                Hooks  = [ordered]@{ postDeploy = @('scripts/postDeploy.ps1') }
            }
        }
        else {
            [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{} }
        }
        $sampleSharePointPnpConfiguration = Get-SetupSharePointPnpConfiguration -Config @{
            sharepointpnp = @{
                siteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
                sets = @(
                    @{
                        name = 'core-site'
                        path = 'sharepoint/core-site'
                    }
                )
            }
        }
        $sampleFabricConfiguration = Get-SetupFabricConfiguration -Config @{
            fabric = @{
                workspaces = @(
                    @{
                        name = 'sales'
                        path = 'fabric/sales'
                        workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'
                        itemTypes = @('SemanticModel', 'Report')
                        parameterFile = 'parameter.yml'
                        unpublish = $false
                    }
                )
            }
        }
        $sampleMappingSolutions = if ($isExistingRepository) {
            @(@{ name = 'Core'; mappings = @(@{ type = 'Folder'; source = 'webresources/core'; destination = 'WebResources/Core' }); codeApps = @(); codeSites = @('code-sites/contoso-portal') })
        }
        else {
            @($sampleSolutionData.Solutions)
        }
        $cloudStep = [pscustomobject]@{
            Name = 'Select cloud'
            Help = Get-SetupStepHelpText -Name 'Select cloud'
            Summary = 'Public cloud (public)'
            Action = {}
            IsComplete = $true
        }
        $sharedRepositoryStep = [pscustomobject]@{
            Name = if ($isGitHubSetup) { 'Select shared workflow repository' } else { 'Select shared repository' }
            Summary = if ($isSharedRepositoryUnavailable) {
                if ($isGitHubSetup) {
                    "Unavailable: Could not access configured repository 'example-org/old-templates'."
                }
                else {
                    "Unavailable: Repository 'old-templates' was not found in project 'Example project'."
                }
            }
            elseif ($isGitHubSetup) {
                'example-org/alm-templates (stable)'
            }
            else {
                'alm-templates (stable)'
            }
            Action = {}
            IsComplete = -not $isSharedRepositoryUnavailable
        }
        $sharedRepositoryVersionStep = [pscustomobject]@{
            Name = 'Define shared repository update strategy'
            Summary = if ($isSharedRepositoryUnavailable) {
                'Update strategy unavailable until a shared repository is selected'
            }
            elseif ($isExistingRepository) {
                "No action needed. Already up to date with 'stable'."
            }
            else {
                "Seed from 'stable' on apply"
            }
            Action = {}
            IsComplete = -not $isSharedRepositoryUnavailable
        }
        $dataverseRequirementStep = [pscustomobject]@{
            Name = 'Configure Dataverse requirement'
            Help = Get-SetupStepHelpText -Name 'Configure Dataverse requirement'
            Summary = 'Requires Dataverse: Yes'
            Action = {}
            IsComplete = $true
        }
        $strategyStep = if ($isGitHubSetup) {
            [pscustomobject]@{
                Name = 'Configure GitHub deployment strategy'
                Summary = 'GitHub environments; manual-gate-tag'
                Action = {}
                IsComplete = $true
            }
        }
        else {
            $null
        }
        $publicationStep = [pscustomobject]@{
            Name = 'Choose publication method'
            Summary = 'main: direct commit for all branches'
            Action = {}
            IsComplete = $true
        }
        $branchSteps = @(
            foreach ($stepName in $stepNames) {
                $stepSummary = if ($branchSummaries.ContainsKey($stepName)) {
                    $branchSummaries[$stepName]
                }
                else {
                    'Not configured'
                }
                $step = [pscustomobject]@{
                    Name = $stepName
                    Help = Get-SetupStepHelpText -Name $stepName
                    Summary = $stepSummary
                    Action = {}
                }
                if ($stepName -eq $branchStepName) {
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupBranchMenuItem -BranchStates @($branchStates))
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'IsComplete' `
                        -NotePropertyValue (Test-BranchEnvironmentConfigurationComplete -BranchStates @($branchStates))
                }
                elseif ($stepName -eq 'Configure environment settings') {
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupConfigurationSettingMenuItems -Settings $sampleSettings)
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                }
                elseif ($stepName -eq 'Configure assets and hooks') {
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupDeploymentAssetAndHookMenuItems -Configuration $sampleAssetAndHookConfiguration)
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                }
                elseif ($stepName -eq 'Configure SharePoint PnP templates') {
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupSharePointPnpMenuItems -Configuration $sampleSharePointPnpConfiguration)
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                }
                elseif ($stepName -eq 'Configure Power BI and Fabric workspaces') {
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupFabricMenuItems -Configuration $sampleFabricConfiguration)
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                }
                elseif ($stepName -eq 'Configure classic Power Pages sites') {
                    $sampleClassicSites = if ($isExistingRepository) { @(@{ name = 'ContosoPortal'; path = 'power-pages/contoso-portal' }) } else { @() }
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupClassicPowerPagesSiteMenuItems -Site $sampleClassicSites)
                    Add-Member -InputObject $step -NotePropertyName 'Summary' -NotePropertyValue (Get-SetupClassicPowerPagesSiteSummary -Site $sampleClassicSites) -Force
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                }
                elseif ($stepName -eq 'Configure solutions') {
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupSolutionMenuItems -SolutionData $sampleSolutionData)
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                    if (-not $isExistingRepository) {
                        Add-Member -InputObject $step -NotePropertyName 'Warning' -NotePropertyValue '[ALM-004] No solution is selected for Dataverse deployment, so BUILD has nothing to package or deploy.'
                    }
                }
                elseif ($stepName -eq 'Configure Dynamics 365 apps') {
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupD365AppMenuItem -Applications $sampleD365Apps)
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                }
                elseif ($stepName -eq 'Configure plug-ins, Code Apps and web resources') {
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupComponentMappingMenuItems -SolutionEntries $sampleMappingSolutions)
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                }
                elseif ($stepName -eq 'Configure data') {
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupDataMenuItems -Entries $sampleDataEntries)
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                }
                elseif ($stepName -eq 'Advanced') {
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                }
                $step
            }
        )
        $setupSteps = @($cloudStep, $sharedRepositoryStep, $sharedRepositoryVersionStep) +
            @($strategyStep | Where-Object { $null -ne $_ }) +
            @($dataverseRequirementStep) +
            $branchSteps +
            @($publicationStep)
        $setupSteps += [pscustomobject]@{
            Name = 'PREVIEW: Show project dashboard'
            IsOptional = $true
            IsLocked = -not $isExistingRepository
            WebMenuAction = $true
            WebMenuActionDisabledReason = 'The project dashboard is available only for existing repositories.'
            Summary = 'PREVIEW feature: view branch, environment and deployment status'
            Action = {}
        }
        Invoke-CaptureWizard `
            -Title $setupTitle `
            -Steps $setupSteps `
            -PreviewAction {} `
            -ApplyAction {} `
            -IsNewRepository:($scene -like '*new-repository')
    }
    { $_ -in @(
            'github-setup-change-review',
            'azdo-setup-change-review',
            'github-setup-change-action-detail',
            'azdo-setup-change-action-detail',
            'azdo-variable-group-seed-action-detail'
        ) } {
        # Show a complete file and resource plan; detail scenes open a selected action.
        $isGitHubReview = $scene -like 'github-*'
        $workflowRoot = if ($isGitHubReview) { '.github/workflows' } else { 'pipelines' }
        $fileChanges = @(
            [pscustomobject]@{
                Path = 'alm-config.psd1'
                Status = 'Modified'
                BeforeContent = "provider = 'azDO'`nsolutions = @()"
                AfterContent = "provider = 'azDO'`nsolutions = @('contoso_core', 'contoso_sales')"
            }
            [pscustomobject]@{
                Path = "$workflowRoot/BUILD.yml"
                Status = 'Modified'
                BeforeContent = "resources:`n  repositories:`n  - repository: ALM4Dataverse`n    ref: 'refs/heads/stable'`nstages:`n- template: pipelines/templates/build.yml@ALM4Dataverse`n  parameters:`n    buildEnvironmentName: ''"
                AfterContent = "resources:`n  repositories:`n  - repository: ALM4Dataverse`n    ref: 'refs/heads/stable'`nstages:`n- template: pipelines/templates/build.yml@ALM4Dataverse`n  parameters:`n    buildEnvironmentName: ''`n    buildValidationEnvironments: {'main': 'Build-main'}"
            }
            [pscustomobject]@{
                Path = "$workflowRoot/DEPLOY-develop.yml"
                Status = 'Deleted'
                BeforeContent = "stages:`n- template: pipelines/templates/deploy.yml@ALM4Dataverse"
                AfterContent = ''
            }
            [pscustomobject]@{
                Path = "$workflowRoot/DEPLOY-main.yml"
                Status = 'Added'
                BeforeContent = ''
                AfterContent = "stages:`n- template: pipelines/templates/deploy.yml@ALM4Dataverse"
            }
        )
        $targetName = if ($isGitHubReview) { 'example-org/sample-app' } else { 'Example project/contoso-dataverse' }
        $resourceChanges = if ($isGitHubReview) {
            @(
                [pscustomobject]@{
                    Action = 'Already applied'
                    Resource = 'Entra app registration'
                    Target = 'Example deployment app (example-app-id)'
                    Details = "Created in tenant 'example.invalid' before Preview; it remains if setup is stopped."
                }
                [pscustomobject]@{
                    Action = 'Already applied'
                    Resource = 'Entra service principal'
                    Target = 'Example deployment app (example-app-id)'
                    Details = "Created in tenant 'example.invalid' before Preview; it remains if setup is stopped."
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'GitHub repository OIDC setting'
                    Target = $targetName
                    Details = 'Enable immutable subject claims while preserving the existing claim-selection mode.'
                }
                [pscustomobject]@{
                    Action = 'Rebase'
                    Resource = 'Shared workflow repository history'
                    Target = 'example-org/ALM4Dataverse@v1.34.0'
                    Details = "Rebase the shared repository onto 'v1.34.0'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Shared workflow repository backup branch'
                    Target = 'example-org/ALM4Dataverse'
                    Details = 'During Apply, create a backup branch from the current default branch before the Rebase. The backup preserves only this shared repository''s history.'
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'GitHub shared-workflow Actions access policy'
                    Target = 'example-org/ALM4Dataverse'
                    Details = 'Change the private repository access level to organization so other repositories owned by example-org can use its composite actions.'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'GitHub environment'
                    Target = "$targetName/PROD"
                    Details = "Create deployment environment 'PROD' in '$targetName'."
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'GitHub environment reviewers'
                    Target = "$targetName/PROD"
                    Details = 'Set the required reviewers to the selected production approver.'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'GitHub environment variable'
                    Target = "$targetName/PROD"
                    Details = 'Set variable ''AZURE_CLIENT_ID'' to "example-app-id".'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'GitHub environment variable'
                    Target = "$targetName/PROD"
                    Details = 'Set variable ''AZURE_TENANT_ID'' to "example.invalid".'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'GitHub environment variable'
                    Target = "$targetName/PROD"
                    Details = 'Set variable ''DATAVERSE_URL'' to "https://contoso-production.crm.dynamics.com".'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'GitHub environment variable'
                    Target = "$targetName/PROD"
                    Details = 'Set variable ''DATAVERSESERVICEACCOUNTUPN'' to "automation@example.invalid".'
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'GitHub environment secret'
                    Target = "$targetName/PROD"
                    Details = 'Set secret ''AZURE_CLIENT_SECRET'' for Entra application ''example-app-id'' in tenant ''example.invalid''. Its value is hidden and cannot be compared with the current secret.'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Entra federated identity credential'
                    Target = "$targetName/PROD"
                    Details = "Configure application 'example-app-id' in tenant 'example.invalid' for GitHub environment 'PROD'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Dataverse application user'
                    Target = 'PROD (https://contoso-production.crm.dynamics.com)'
                    Details = "Create the application user for Entra application 'example-app-id' in tenant 'example.invalid'."
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Dataverse System Administrator role'
                    Target = 'Application user / PROD (https://contoso-production.crm.dynamics.com)'
                    Details = "Assign the root-business-unit System Administrator role to existing application user 'example-app-id'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Dataverse service-account user'
                    Target = 'automation@example.invalid / PROD (https://contoso-production.crm.dynamics.com)'
                    Details = 'Create the licensed service-account user in the production Dataverse environment.'
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Dataverse System Administrator role'
                    Target = 'automation@example.invalid / PROD (https://contoso-production.crm.dynamics.com)'
                    Details = "Assign the root-business-unit System Administrator role to existing service-account user 'automation@example.invalid'."
                }
            )
        }
        else {
            @(
                [pscustomobject]@{
                    Action = 'Already applied'
                    Resource = 'Azure DevOps organization extension'
                    Target = 'ALM4Dataverse.alm4dataverse-azdo-extensions'
                    Details = 'Installed before Preview; it remains if setup is stopped.'
                }
                [pscustomobject]@{
                    Action = 'Reset'
                    Resource = 'Shared repository history'
                    Target = 'ALM4Dataverse@v1.34.0'
                    Details = "During Apply, reset the shared repository to 'v1.34.0' (force push)."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Shared repository backup branch'
                    Target = 'ALM4Dataverse'
                    Details = "During Apply, create a backup branch from the current default branch immediately before the Reset rewrite. The backup preserves only this shared repository's history."
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'Azure DevOps YAML pipeline'
                    Target = 'Example project/sample-app-DEPLOY-main'
                    Details = "Retarget the pipeline to 'pipelines/DEPLOY-main.yml' in repository 'contoso-dataverse' on branch 'main'."
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Azure DevOps Build Service permission'
                    Target = 'Example project/contoso-dataverse'
                    Details = 'Grant Build Service Contribute, CreateBranch, and PullRequestContribute on the application repository.'
                }
                [pscustomobject]@{
                    Action = 'Authorize'
                    Resource = 'Azure DevOps pipeline repository permission'
                    Target = 'Example project/contoso-dataverse/sample-app-DEPLOY-main'
                    Details = "Authorize pipeline 'sample-app-DEPLOY-main' to access repository 'contoso-dataverse'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps service connection'
                    Target = 'Example project/PROD'
                    Details = "Create the WIF service connection for Dataverse URL 'https://contoso-production.crm.dynamics.com' using Entra application 'example-app-id' in tenant 'example.invalid'."
                }
                [pscustomobject]@{
                    Action = 'Authorize'
                    Resource = 'Azure DevOps pipeline service connection permission'
                    Target = 'Example project/PROD/sample-app-DEPLOY-main'
                    Details = "Authorize pipeline 'sample-app-DEPLOY-main' to use service connection 'PROD'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps environment'
                    Target = 'Example project/PROD'
                    Details = "Create the deployment environment 'PROD' and authorize pipeline 'sample-app-DEPLOY-main'."
                }
                [pscustomobject]@{
                    Action = 'Authorize'
                    Resource = 'Azure DevOps pipeline environment permission'
                    Target = 'Example project/PROD/sample-app-DEPLOY-main'
                    Details = "Authorize pipeline 'sample-app-DEPLOY-main' to use environment 'PROD'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps variable group'
                    Target = 'Example project/Environment-PROD'
                    Details = 'Create variable group ''Environment-PROD'' with seed values: ''DATAVERSECONNREF_example_uniquename'' = "connectionid"; ''DATAVERSEENVVAR_example_uniquename'' = "value"; ''DataverseServiceAccountUPN'' = "automation@example.invalid". Runtime variable and secret changes are listed separately.'
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'Azure DevOps variable group variable'
                    Target = 'Example project/Environment-PROD'
                    Details = "Set runtime variable 'DATAVERSEENVVAR_contoso_apiurl' to `"https://api.contoso.example/v1`" for Dataverse URL 'https://contoso-production.crm.dynamics.com'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps variable group secret'
                    Target = 'Example project/Environment-PROD'
                    Details = "Set runtime secret 'CONTOSO_API_KEY'; its value is hidden and cannot be compared with the existing value."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps ExclusiveLock check'
                    Target = 'Example project/Environment-PROD'
                    Details = 'Add an ExclusiveLock check to serialize use of the environment variable group.'
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps approval check'
                    Target = 'Example project/Environment-PROD'
                    Details = "Create the deployment-approver team and add an Approval check for pipeline 'sample-app-DEPLOY-main'."
                }
                [pscustomobject]@{
                    Action = 'Authorize'
                    Resource = 'Azure DevOps pipeline variable group permission'
                    Target = 'Example project/Environment-PROD/sample-app-DEPLOY-main'
                    Details = "Authorize pipeline 'sample-app-DEPLOY-main' to use variable group 'Environment-PROD'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Entra federated identity credential'
                    Target = 'Example project/PROD'
                    Details = "Configure application 'example-app-id' in tenant 'example.invalid' for the Azure DevOps service connection."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Dataverse application user'
                    Target = 'PROD (https://contoso-production.crm.dynamics.com)'
                    Details = "Create the application user for Entra application 'example-app-id' in tenant 'example.invalid'."
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Dataverse System Administrator role'
                    Target = 'Application user / PROD (https://contoso-production.crm.dynamics.com)'
                    Details = "Assign the root-business-unit System Administrator role to existing application user 'example-app-id'."
                }
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Dataverse service-account user'
                    Target = 'automation@example.invalid / PROD (https://contoso-production.crm.dynamics.com)'
                    Details = 'Create the licensed service-account user in the production Dataverse environment.'
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Dataverse System Administrator role'
                    Target = 'automation@example.invalid / PROD (https://contoso-production.crm.dynamics.com)'
                    Details = "Assign the root-business-unit System Administrator role to existing service-account user 'automation@example.invalid'."
                }
            )
        }
        $publicationPlan = if ($isGitHubReview) {
            [pscustomobject]@{
                Mode = 'PullRequest'
                BranchName = 'setup/alm4dataverse-review'
                TargetBranch = 'main'
                PullRequestTitle = 'Add ALM4Dataverse workflows'
            }
        }
        else {
            [pscustomobject]@{
                Mode = 'Direct'
                BranchName = 'main'
                TargetBranch = 'main'
            }
        }
        $publicationTarget = Get-SetupReviewPublicationTarget `
            -RepositoryName $targetName `
            -RepositoryUrl $(if ($isGitHubReview) { 'https://github.com/example-org/sample-app' } else { 'https://dev.azure.com/example-org/Example%20project/_git/contoso-dataverse' }) `
            -ProjectUrl $(if ($isGitHubReview) { '' } else { 'https://dev.azure.com/example-org/Example%20project' }) `
            -PublishPlan $publicationPlan
        $summaryAction = {
            Show-KeyValueSummaryTable -Heading 'Setup summary' -Values ([ordered]@{
                'Repository/project' = $targetName
                'Entra tenant' = 'example.invalid'
                'DEV environment' = 'Dev-main (https://contoso-development.crm.dynamics.com)'
                'Deployment environment' = 'PROD (https://contoso-production.crm.dynamics.com)'
            })
        }
        Show-SetupChangeReview `
            -FileChanges $fileChanges `
            -ResourceChanges $resourceChanges `
            -PublicationTarget $publicationTarget `
            -SummaryAction $summaryAction
    }
    { $_ -in @(
            'github-setup-action-results',
            'azdo-setup-action-results',
            'setup-action-results-stopped'
        ) } {
        $actionOutcomes = if ($scene -eq 'azdo-setup-action-results') {
            @(
                [pscustomobject]@{
                    Type = 'Extension'
                    Icon = 'settings'
                    DisplayName = 'Azure DevOps organization extension ALM4Dataverse.alm4dataverse-azdo-extensions'
                    GroupName = 'Azure DevOps organization'
                    GroupIcon = 'project'
                    Label = 'Create Azure DevOps organization extension'
                    Target = 'ALM4Dataverse.alm4dataverse-azdo-extensions'
                    Summary = 'Install the extension selected during setup.'
                    Details = 'Installed before Preview.'
                    Outcome = 'Completed during setup'
                    Links = @()
                }
                [pscustomobject]@{
                    Type = 'Variable group'
                    Icon = 'settings'
                    DisplayName = 'Azure DevOps variable group Environment-PROD'
                    ParentName = 'Azure DevOps variable group Environment-PROD'
                    ParentIcon = 'settings'
                    OperationName = 'Create variable group'
                    GroupName = 'Azure DevOps project: Example project'
                    GroupIcon = 'project'
                    Label = 'Create Azure DevOps variable group'
                    Target = 'Example project/Environment-PROD'
                    Summary = 'Create the production variable group and its checks.'
                    Details = 'The group contains non-secret variable names and protected secret values.'
                    Outcome = 'Completed'
                    Links = @([pscustomobject]@{ Label = 'Open project'; Url = 'https://dev.azure.com/example-org/Example%20project' })
                }
                [pscustomobject]@{
                    Type = 'File'
                    Icon = 'file'
                    DisplayName = 'File pipelines/BUILD.yml'
                    ParentName = 'Branch: main (commit to branch)'
                    ParentIcon = 'branch'
                    OperationName = 'Update pipelines/BUILD.yml'
                    GroupName = 'Azure DevOps repository: Example project/contoso-dataverse'
                    GroupIcon = 'repo'
                    Label = 'Update pipelines/BUILD.yml'
                    Target = 'Example project/contoso-dataverse / main'
                    Summary = "Commit this file update to branch 'main'."
                    Details = "Commit file changes to branch 'main'."
                    Outcome = 'Completed'
                    Links = @()
                }
            )
        }
        else {
            @(
                [pscustomobject]@{
                    Type = 'App registration'
                    Icon = 'identity'
                    DisplayName = 'Entra app registration example-app-id'
                    ParentName = 'Entra app registration example-app-id'
                    ParentIcon = 'identity'
                    OperationName = 'Create app registration'
                    GroupName = 'GitHub repository: example-org/sample-app'
                    GroupIcon = 'repo'
                    Label = 'Create Entra app registration'
                    Target = 'example-app-id / tenant example.invalid'
                    Summary = 'Create the app registration used for GitHub federation.'
                    Details = 'Created before Preview; it is not rolled back if setup stops.'
                    Outcome = 'Completed during setup'
                    Links = @()
                }
                [pscustomobject]@{
                    Type = 'Environment'
                    Icon = 'environment'
                    DisplayName = 'GitHub environment PROD'
                    ParentName = 'GitHub environment PROD'
                    ParentIcon = 'environment'
                    OperationName = 'Create environment'
                    GroupName = 'GitHub repository: example-org/sample-app'
                    GroupIcon = 'repo'
                    Label = 'Create GitHub environment'
                    Target = 'example-org/sample-app/PROD'
                    Summary = 'Create the production deployment environment.'
                    Details = 'Configure the selected reviewers and environment-scoped values.'
                    Outcome = if ($scene -eq 'setup-action-results-stopped') { 'Not run' } else { 'Completed' }
                    Links = @([pscustomobject]@{ Label = 'Open repository environment settings'; Url = 'https://github.com/example-org/sample-app/settings/environments' })
                }
                [pscustomobject]@{
                    Type = 'File'
                    Icon = 'file'
                    DisplayName = 'File .github/workflows/BUILD.yml'
                    ParentName = 'Branch: setup/alm4dataverse-review (commit to branch)'
                    ParentIcon = 'branch'
                    OperationName = 'Update .github/workflows/BUILD.yml'
                    GroupName = 'GitHub repository: example-org/sample-app'
                    GroupIcon = 'repo'
                    Label = 'Update .github/workflows/BUILD.yml'
                    Target = 'example-org/sample-app / setup/alm4dataverse-review'
                    Summary = "Commit this file update to branch 'setup/alm4dataverse-review'."
                    Details = "Commit file changes to branch 'setup/alm4dataverse-review'."
                    Outcome = if ($scene -eq 'setup-action-results-stopped') { 'Outcome not confirmed' } else { 'Completed' }
                    Links = @([pscustomobject]@{ Label = 'Open repository'; Url = 'https://github.com/example-org/sample-app' })
                }
                [pscustomobject]@{
                    Type = 'Pull request'
                    Icon = 'branch'
                    DisplayName = 'Pull request'
                    ParentName = 'Branch: setup/alm4dataverse-review (commit to branch)'
                    ParentIcon = 'branch'
                    OperationName = 'Open or update pull request'
                    GroupName = 'GitHub repository: example-org/sample-app'
                    GroupIcon = 'repo'
                    Label = 'Open or update pull request'
                    Target = 'setup/alm4dataverse-review -> main'
                    Summary = if ($scene -eq 'setup-action-results-stopped') { "Open or update a pull request from 'setup/alm4dataverse-review' into 'main'." } else { "TODO: Merge the open pull request into 'main' so the setup changes take effect." }
                    Details = 'The pull request contains the reviewed repository file changes.'
                    Outcome = if ($scene -eq 'setup-action-results-stopped') { 'Outcome not confirmed' } else { 'Todo for you' }
                    Links = @(
                        [pscustomobject]@{ Label = 'Open repository'; Url = 'https://github.com/example-org/sample-app' }
                        [pscustomobject]@{ Label = 'Open pull request to merge'; Url = 'https://github.com/example-org/sample-app/pull/128' }
                    )
                }
            )
        }

        $outcomeMessage = if ($scene -eq 'setup-action-results-stopped') {
            'Setup stopped after an execution failure. Completed changes may remain; review the target before retrying.'
        }
        else {
            'Completed actions are shown alongside changes performed before Preview.'
        }
        if ($scene -eq 'setup-action-results-stopped') {
            if ($captureMode -eq 'Console') {
                Write-SetupDashboard -Message 'Setup stopped' -IncludeTrailingSpacer
                Show-SetupActionOutcomeSummary -ActionOutcomes $actionOutcomes -OutcomeMessage $outcomeMessage
            }
            else {
                Show-SetupWebStopScreen `
                    -Title 'GitHub setup stopped' `
                    -Message 'Repository publication failed before setup could finish.' `
                    -ActionOutcomes $actionOutcomes `
                    -OutcomeMessage $outcomeMessage
            }
        }
        else {
            $providerName = if ($scene -eq 'azdo-setup-action-results') { 'Azure DevOps' } else { 'GitHub Actions' }
            $completedTarget = if ($scene -eq 'azdo-setup-action-results') { 'Example project/contoso-dataverse' } else { 'example-org/sample-app' }
            $completedActionCount = if ($scene -eq 'azdo-setup-action-results') { '3' } else { '4' }
            $accessUrl = if ($scene -eq 'azdo-setup-action-results') {
                'https://dev.azure.com/example-org/Example%20project/_build'
            }
            else {
                'https://github.com/example-org/sample-app/actions'
            }
            if ($captureMode -eq 'Console') {
                Show-SetupCompletionScreen `
                    -Heading "$providerName setup completed successfully!" `
                    -AccessLabel 'Open setup target' `
                    -AccessUrl $accessUrl `
                    -SummaryValues ([ordered]@{ Target = $completedTarget; Actions = $completedActionCount }) `
                    -ActionOutcomes $actionOutcomes `
                    -OutcomeMessage $outcomeMessage
            }
            else {
                Show-SetupWebCompletionScreen `
                    -Heading "$providerName setup completed successfully!" `
                    -AccessLabel 'Open setup target' `
                    -AccessUrl $accessUrl `
                    -SummaryValues ([ordered]@{ Target = $completedTarget; Actions = $completedActionCount }) `
                    -ActionOutcomes $actionOutcomes `
                    -OutcomeMessage $outcomeMessage
            }
        }
    }
    'preview-dataverse-access-warning' {
        function script:Get-SetupDataversePrincipalChanges {
            throw 'HTTP 403 Forbidden: the signed-in account cannot read users and roles in this environment.'
        }
        Get-SetupDataversePrincipalChangePlan `
            -EnvironmentUrl 'https://contoso-production.crm.dynamics.com' `
            -EnvironmentName 'PROD' `
            -ApplicationId 'example-app' `
            -ServiceAccountUPN 'automation@example.invalid' `
            -TenantId 'example.invalid' | Out-Null
    }
    'setup-change-side-by-side-diff' {
        Show-SetupSideBySideDiff -Title 'Repository file changes' -FileChanges @(
            [pscustomobject]@{
                Path = 'pipelines/BUILD.yml'
                Status = 'Modified'
                BeforeContent = "resources:`n  repositories:`n  - repository: ALM4Dataverse`n    ref: 'refs/heads/stable'`nstages:`n- template: pipelines/templates/build.yml@ALM4Dataverse`n  parameters:`n    buildEnvironmentName: ''"
                AfterContent = "resources:`n  repositories:`n  - repository: ALM4Dataverse`n    ref: 'refs/heads/stable'`nstages:`n- template: pipelines/templates/build.yml@ALM4Dataverse`n  parameters:`n    buildEnvironmentName: ''`n    buildValidationEnvironments: {'main': 'Build-main'}"
            }
        )
    }
    'branch-strategy' {
        Select-BranchEnvironmentMapping -InitialBranchMappings @() -IsNewRepository -Ref $script:ALM4DataverseRef
    }
    'branch-strategy-pull-requests-required' {
        Select-BranchEnvironmentMapping -InitialBranchMappings @() -IsNewRepository -PullRequestsRequired $true -DefaultBranch 'main' -Ref $script:ALM4DataverseRef
    }
    'branch-name' {
        $mainBranch = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = $developmentEnvironment
            ExistingDevEnvironment = $developmentEnvironment
            Environments = @($testEnvironment)
        }
        Select-BranchEnvironmentMapping `
            -EnvironmentConfigurations @($developmentEnvironment, $testEnvironment, $uatEnvironment, $productionEnvironment) `
            -InitialBranchMappings @($mainBranch) `
            -Ref $script:ALM4DataverseRef
    }
    'branch-mapping' {
        $mainBranch = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = $developmentEnvironment
            ExistingDevEnvironment = $developmentEnvironment
            Environments = @($testEnvironment)
        }
        $developBranch = [pscustomobject]@{
            BranchName = 'develop'
            DevEnvironmentConfiguration = ([pscustomobject]@{
                ShortName = 'Dev-develop'
                FriendlyName = 'Contoso Development'
                Url = 'https://contoso-development.crm.dynamics.com'
                Credentials = $credential
                ServiceAccountUPN = $serviceAccount
            })
            ExistingDevEnvironment = $null
            Environments = @($uatEnvironment)
        }
        Select-BranchEnvironmentMapping `
            -EnvironmentConfigurations @($developmentEnvironment, $testEnvironment, $uatEnvironment, $productionEnvironment) `
            -InitialBranchMappings @($mainBranch, $developBranch) `
            -EditDevEnvironmentScriptBlock $devEnvironmentEditor `
            -EditDeploymentEnvironmentsScriptBlock $deploymentEnvironmentEditor `
            -Ref $script:ALM4DataverseRef
    }
    'branch-environment-selection' {
        Select-MultipleFromMenu `
            -Title "Assign deployment environments to 'develop'" `
            -Items @(
                'TEST - Contoso Test'
                'UAT - Contoso UAT'
                'PROD - Contoso Production'
            ) `
            -SelectedItems @('UAT - Contoso UAT') `
            -PromptGuidanceLines @(
                'Choose which configured environments should run in the develop deployment workflow.',
                'Each deployment environment can be assigned to only one branch.'
            )
    }
    'dataverse-runtime-values-menu' {
        $runtimeValueRequirements = @(
            [pscustomobject]@{
                Kind = 'Environment variable'
                RuntimeName = 'DataverseEnvVar_contoso_APIKey'
                DisplayName = 'API key'
                IsSensitive = $true
                HasDefaultValue = $false
            }
        )
        $branchState = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = [pscustomobject]@{
                ShortName = 'Dev-main'
                FriendlyName = 'Contoso Development'
                Url = 'https://contoso-development.crm.dynamics.com'
            }
            BuildValidationEnabled = $false
            Environments = @([pscustomobject]@{
                    ShortName = 'TEST'
                    FriendlyName = 'Contoso Test'
                    Url = 'https://contoso-test.crm.dynamics.com'
                })
        }
        $steps = @(
            [pscustomobject]@{
                Name = 'Choose branches and environments'
                Help = 'Set up branches and target environments.'
                IsComplete = $true
                SubItems = {
                    Get-SetupBranchMenuItem `
                        -BranchStates @($branchState) `
                        -DataverseRuntimeValueRequirements $runtimeValueRequirements
                }.GetNewClosure()
                Warning = {
                    Get-SetupDataverseRuntimeValueWarning `
                        -BranchStates @($branchState) `
                        -Requirements $runtimeValueRequirements
                }.GetNewClosure()
                Action = {}
            }
        )
        Invoke-CaptureWizard `
            -Title 'ALM4Dataverse setup' `
            -Steps $steps `
            -PreviewAction {} `
            -ApplyAction {} `
            -HelpDocRelativePath 'docs/setup/dataverse-runtime-values.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'dataverse-runtime-values-editor' {
        $environmentConfiguration = [pscustomobject]@{
            ShortName = 'TEST'
            DataverseRuntimeValues = @{
                DataverseConnRef_contoso_sharedsharepointonline = [pscustomobject]@{
                    Value = '00000000-0000-0000-0000-000000000001'
                    IsConfigured = $true
                    IsSensitive = $false
                }
                DataverseEnvVar_contoso_APIEndpoint = [pscustomobject]@{
                    Value = 'https://api.test.example.invalid'
                    IsConfigured = $true
                    IsSensitive = $false
                }
                DataverseEnvVar_contoso_APIKey = [pscustomobject]@{
                    Value = $null
                    IsConfigured = $false
                    IsSensitive = $true
                }
                CONTOSO_CMR_READERS = [pscustomobject]@{
                    Value = 'reader@contoso.com'
                    IsConfigured = $true
                    IsSensitive = $false
                }
            }
        }
        $requirements = @(
            [pscustomobject]@{
                Kind = 'Connection reference'
                RuntimeName = 'DataverseConnRef_contoso_sharedsharepointonline'
                DisplayName = 'SharePoint'
                IsSensitive = $false
                HasDefaultValue = $false
            }
            [pscustomobject]@{
                Kind = 'Environment variable'
                RuntimeName = 'DataverseEnvVar_contoso_APIEndpoint'
                DisplayName = 'API endpoint'
                IsSensitive = $false
                HasDefaultValue = $true
                IsRequired = $true
                Hint = 'https://api.test.example.invalid'
                LearnMoreUrl = 'https://contoso.example.invalid/docs/api-endpoint'
                InputControlConfig = '{"control":{"customerrormessage":"Enter the API endpoint URL"},"validation":{"regex":"^https://[a-z0-9.-]+/v1$"}}'
            }
            [pscustomobject]@{
                Kind = 'Environment variable'
                RuntimeName = 'DataverseEnvVar_contoso_APIKey'
                DisplayName = 'API key'
                IsSensitive = $true
                HasDefaultValue = $false
            }
            [pscustomobject]@{
                Kind = 'CMR'
                RuntimeName = 'CONTOSO_CMR_READERS'
                DisplayName = "Principal placeholder for CMR role 'MicrosoftAppReader' on 'Contacts'"
                IsSensitive = $false
                HasDefaultValue = $false
            }
        )
        Invoke-SetupDataverseRuntimeValueEditor `
            -EnvironmentConfiguration $environmentConfiguration `
            -Requirements $requirements `
            -HelpDocRelativePath 'docs/setup/dataverse-runtime-values.md' `
            -HelpRef $script:ALM4DataverseRef
    }
    { $_ -in @('github-dev-menu', 'github-dev-environment-selection', 'azdo-dev-menu') } {
        Select-BranchEnvironmentMapping `
            -InitialBranchMappings @($emptyMainBranch) `
            -IsNewRepository `
            -EditDevEnvironmentScriptBlock $devEnvironmentEditor `
            -Ref $script:ALM4DataverseRef
    }
    'azdo-dev-environment-selection' {
        Select-BranchEnvironmentMapping `
            -InitialBranchMappings @($emptyMainBranch) `
            -IsNewRepository `
            -EditDevEnvironmentScriptBlock $devEnvironmentEditor `
            -EditDeploymentEnvironmentsScriptBlock $deploymentEnvironmentEditor `
            -Ref $script:ALM4DataverseRef
    }
    { $_ -in @('github-build-validation', 'azdo-build-validation') } {
        $buildValidationEditor = {
            param($allMappings, $mapping)

            $branchName = [string]$mapping.BranchName
            Write-Section -Message "BUILD validation for branch '$branchName'"
            $enableBuildValidation = Read-YesNo `
                -Prompt "Enable Dataverse deployment validation during BUILD for branch '$branchName'?" `
                -DefaultNo
            if (-not $enableBuildValidation) {
                return [pscustomobject]@{
                    BuildValidationEnabled = $false
                    BuildValidationEnvironmentName = ''
                    BuildValidationBaselineRelease = ''
                    BuildValidationEnvironmentConfiguration = $null
                    ExistingBuildValidationEnvironment = $null
                }
            }

            $selectedEnvironment = Select-DataverseEnvironment `
                -Prompt "Select the Dataverse environment for BUILD validation on branch '$branchName'"
            return [pscustomobject]@{
                BuildValidationEnabled = $true
                BuildValidationEnvironmentName = "Build-$branchName"
                BuildValidationBaselineRelease = ''
                BuildValidationEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = "Build-$branchName"
                    FriendlyName = $selectedEnvironment.FriendlyName
                    Url = $selectedEnvironment.Endpoints['WebApplication']
                    Credentials = $credential
                    ServiceAccountUPN = $serviceAccount
                }
                ExistingBuildValidationEnvironment = $null
            }
        }.GetNewClosure()

        Select-BranchEnvironmentMapping `
            -InitialBranchMappings @($emptyMainBranch) `
            -IsNewRepository `
            -EditBuildValidationScriptBlock $buildValidationEditor `
            -Ref $script:ALM4DataverseRef
    }
    'github-credentials' {
        Get-GitHubCredentialsForEnvironment `
            -ExistingCredentials @($credential) `
            -TenantId 'example.invalid' `
            -RepoName 'example-repository' `
            -EnvironmentName 'Dev-main'
    }
    'github-manual-instructions' {
        $wifSubject = New-GitHubEnvironmentWifSubject `
            -RepoOwner 'example-owner' `
            -RepoName 'example-repository' `
            -RepoFullName 'example-owner/example-repository' `
            -RepoOwnerId 123456 `
            -RepoId 456789 `
            -EnvironmentName 'Dev-main' `
            -UseImmutableSubject $false
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'GitHub' `
            -ShowCreationInstructions `
            -WorkloadIdentityFederationSubject $wifSubject
    }
    'validation-application-not-found' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId '00000000-0000-0000-0000-0000000000a1'
    }
    'validation-missing-enterprise-app' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId '00000000-0000-0000-0000-0000000000a2'
    }
    'validation-missing-credentials' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId '00000000-0000-0000-0000-0000000000a3'
    }
    'validation-expired-secret' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId '00000000-0000-0000-0000-0000000000a4'
    }
    'validation-wrong-federated-credential' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId '00000000-0000-0000-0000-0000000000a5'
    }
    'validation-check-failed' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId '00000000-0000-0000-0000-0000000000a6'
    }
    'validation-missing-dataverse-permission' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId '00000000-0000-0000-0000-0000000000a7'
    }
    'validation-wrong-federated-subject' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId '00000000-0000-0000-0000-0000000000a8' `
            -WorkloadIdentityFederationSubject 'repo:example-owner@123456/example-repository@456789:environment:Dev-main'
    }
    'github-authentication-type' {
        Get-GitHubCredentialsForEnvironment `
            -TenantId 'example.invalid' `
            -RepoName 'example-repository' `
            -EnvironmentName 'Dev-main'
    }
    'github-service-account' {
        Get-DataverseServiceAccountUPN `
            -ExistingServiceAccounts @($serviceAccount) `
            -EnvironmentName 'Dev-main'
    }
    'service-account-business-unit' {
        Read-ServiceAccountBusinessUnit `
            -EnvironmentName 'Dev-main' `
            -ExistingValue 'Contoso Sales'
    }
    'service-account-business-unit-name' {
        Read-ServiceAccountBusinessUnit `
            -EnvironmentName 'Dev-main' `
            -ExistingValue ''
    }
    'github-deployment-environment-selection' {
        Select-DataverseEnvironment -Prompt "Select a Dataverse environment for branch 'main'" -ExcludeUrl $developmentEnvironment.Url
    }
    'power-platform-environment-selection' {
        Select-SetupPowerPlatformEnvironment `
            -Prompt "Select the DEV Power Platform environment for branch 'main'" `
            -ExcludeEnvironmentId '22222222-2222-2222-2222-222222222221' `
            -PromptGuidanceLines @(
                'Choose the Power Platform environment used for development, CMR app export and deployment.'
                'Environments without Dataverse can be selected for Dataverse-independent repositories.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'deployment-short-name' {
        Read-TextWithDefault -Prompt 'Enter a short name for this environment' -DefaultValue ''
    }
    'environment-detail-menu' {
        $deploymentConfigurationUnderEdit = [pscustomobject]@{
            ShortName = 'TEST'
            FriendlyName = 'Contoso Test'
            Url = 'https://contoso-test.crm.dynamics.com'
            Credentials = $credential
            ServiceAccountUPN = ''
            ServiceAccountBusinessUnit = ''
        }
        Invoke-SetupEnvironmentConfigurationWizard `
            -Title "Configure deployment environment for branch 'main'" `
            -SelectDataverseEnvironmentAction {
                [pscustomobject]@{ FriendlyName = 'Contoso Test'; Url = 'https://contoso-test.crm.dynamics.com' }
            } `
            -InitialConfiguration $deploymentConfigurationUnderEdit `
            -TargetNameStepName 'Short name' `
            -SelectTargetNameAction { 'TEST' } `
            -SelectCredentialsAction { $credential } `
            -SelectServiceAccountAction { $serviceAccount } `
            -SelectServiceAccountBusinessUnitAction { '' } `
            -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
            -HelpRef $script:ALM4DataverseRef
    }
    'deployment-environment-plan' {
        Select-ConfiguredDeploymentEnvironment `
            -InitialEnvironments @($testEnvironment, $productionEnvironment) `
            -Heading "Target deployment environments for branch 'main'" `
            -Title "Manage deployment environments for branch 'main'" `
            -AddEnvironmentScriptBlock { param($currentSelections) return $null } `
            -EditEnvironmentScriptBlock { param($currentSelections, $environment, $index) return $null } `
            -Ref $script:ALM4DataverseRef
    }
    'scheduled-analysis-opt-in' {
        Set-DeploymentEnvironmentScheduledAnalysis `
            -EnvironmentConfigurations @([pscustomobject]@{
                ShortName = 'TEST'
                ScheduledAnalysisEnabled = $false
            }) `
            -Ref $script:ALM4DataverseRef
    }
    'azdo-credentials' {
        Get-PowerPlatformSCCredential `
            -ExistingCredentials @($credential) `
            -TenantId 'example.invalid' `
            -ProjectName 'Example project' `
            -EnvironmentName 'Dev-main'
    }
    'azdo-authentication-type' {
        Get-PowerPlatformSCCredential `
            -TenantId 'example.invalid' `
            -ProjectName 'Example project' `
            -EnvironmentName 'Dev-main'
    }
    'azdo-manual-instructions' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'AzureDevOps' `
            -ShowCreationInstructions
    }
    'azdo-validation-wrong-federated-credential' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'AzureDevOps' `
            -ApplicationId '00000000-0000-0000-0000-0000000000a5'
    }
    'azdo-validation-wrong-federated-subject' {
        Read-SetupEntraIdApplicationCredential `
            -TenantId 'example.invalid' `
            -ProviderName 'AzureDevOps' `
            -ApplicationId '00000000-0000-0000-0000-0000000000a8' `
            -WorkloadIdentityFederationIssuer 'https://vstoken.dev.azure.com/example' `
            -WorkloadIdentityFederationSubject 'sc://example-organization/Example project/Dev-main'
    }
    'azdo-service-account' {
        Get-DataverseServiceAccountUPN `
            -ExistingServiceAccounts @($serviceAccount) `
            -EnvironmentName 'Dev-main'
    }
    'azdo-deployment-environment-selection' {
        Get-DataverseEnvironmentsSelection `
            -ExcludedUrl $developmentEnvironment.Url `
            -ProjectName 'Example project' `
            -InitialEnvironments @($testEnvironment, $productionEnvironment) `
            -TenantId 'example.invalid' `
            -UseAlm4DataverseExtension $false
    }
    'azdo-deployment-short-name' {
        Read-TextWithDefault `
            -Prompt 'Enter a short name for this environment' `
            -DefaultValue '' `
            -PromptGuidanceLines @(
                'Use a concise name such as TEST, UAT, or PROD.',
                'This label appears in setup summaries and must be unique within the branch.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/branching-strategies.md#branch-and-environment-names' `
            -PromptGuidanceRef $script:ALM4DataverseRef
    }
    'azdo-deployment-environment-plan' {
        Select-ConfiguredDeploymentEnvironment `
            -InitialEnvironments @($testEnvironment, $productionEnvironment) `
            -Heading "Target Deployment Environments for branch 'main'" `
            -Title 'Manage deployment environments' `
            -AddEnvironmentScriptBlock { param($currentSelections) return $null } `
            -EditEnvironmentScriptBlock { param($currentSelections, $environment, $index) return $null } `
            -Ref $script:ALM4DataverseRef
    }
    default {
        throw "No setup scene is defined for '$scene'."
    }
}
'@

    return $harnessTemplate.
        Replace('{{REPO_ROOT}}', (ConvertTo-PowerShellLiteral -Value $RepositoryRoot)).
        Replace('{{PROVIDER}}', (ConvertTo-PowerShellLiteral -Value $Provider)).
        Replace('{{SCENE}}', (ConvertTo-PowerShellLiteral -Value $SceneName)).
        Replace('{{MODE}}', (ConvertTo-PowerShellLiteral -Value $Mode)).
        Replace('{{SECTION}}', $(if ([string]::IsNullOrWhiteSpace($Section)) { "''" } else { ConvertTo-PowerShellLiteral -Value $Section }))
}

function Get-CaptureCacheRoot {
    [CmdletBinding()]
    param([Parameter()][string]$Platform)

    if ((Get-CapturePlatformName -Platform $Platform) -eq 'Windows') {
        $localApplicationData = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::LocalApplicationData)
        return Join-Path $localApplicationData 'ALM4Dataverse/SetupScreenshotCapture'
    }

    return Join-Path $HOME '.cache/alm4dataverse/setup-screenshot-capture'
}

function Get-CaptureGlobalNuGetPackagesRoot {
    [CmdletBinding()]
    param()

    if (-not [string]::IsNullOrWhiteSpace($env:NUGET_PACKAGES)) {
        return $env:NUGET_PACKAGES
    }

    return Join-Path $HOME '.nuget/packages'
}

function Get-CapturePowerShellExecutable {
    [CmdletBinding()]
    param()

    $powerShellCommand = Get-Command -Name 'pwsh' -CommandType Application -ErrorAction Stop |
        Select-Object -First 1
    return $powerShellCommand.Source
}

function Get-CaptureNodeExecutable {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $nodeCommand = Get-Command -Name 'node' -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($null -eq $nodeCommand) {
        throw 'Browser screenshots require Node.js on PATH so the pinned Playwright renderer can run. Install Node.js, or rerun with -Console to capture the console setup.'
    }

    return $nodeCommand.Source
}

function Get-CaptureNpmExecutable {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $npmNames = if ($IsWindows) { @('npm.cmd', 'npm') } else { @('npm') }
    foreach ($npmName in $npmNames) {
        $npmCommand = Get-Command -Name $npmName -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($null -ne $npmCommand) {
            return $npmCommand.Source
        }
    }

    throw 'Browser screenshots require npm on PATH to install the pinned Playwright renderer. Install Node.js with npm, or rerun with -Console to capture the console setup.'
}

function Install-CaptureWebRuntime {
    <#
    .SYNOPSIS
        Installs the pinned Playwright renderer and its Chromium build on first use.
    .DESCRIPTION
        Reuses a cached npm package directory and Playwright's own browser cache so
        later captures start immediately. The browser is only downloaded when its
        executable is missing.
    .PARAMETER CacheRoot
        Root directory owned by the capture tool.
    .OUTPUTS
        PSCustomObject with NodeExecutable and PackageDirectory.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$CacheRoot
    )

    $nodeExecutable = Get-CaptureNodeExecutable
    $npmExecutable = Get-CaptureNpmExecutable
    $webRoot = Join-Path $CacheRoot 'web'
    $packageDirectory = Join-Path $webRoot ('playwright-' + $script:CaptureWebPlaywrightVersion)
    $packageJsonPath = Join-Path $packageDirectory 'package.json'
    [System.IO.Directory]::CreateDirectory($packageDirectory) | Out-Null

    $playwrightModulePath = Join-Path $packageDirectory 'node_modules/playwright'
    if (-not (Test-Path -LiteralPath $playwrightModulePath -PathType Container)) {
        if (-not (Test-Path -LiteralPath $packageJsonPath -PathType Leaf)) {
            [System.IO.File]::WriteAllText(
                $packageJsonPath,
                "{`n  `"name`": `"alm4dataverse-setup-capture`",`n  `"private`": true`n}`n",
                [System.Text.UTF8Encoding]::new($false)
            )
        }

        Write-Host "Installing Playwright $($script:CaptureWebPlaywrightVersion) for browser screenshots..."
        Invoke-CaptureProcess `
            -ExecutablePath $npmExecutable `
            -Arguments @('install', '--no-audit', '--no-fund', '--silent', "playwright@$($script:CaptureWebPlaywrightVersion)") `
            -WorkingDirectory $packageDirectory `
            -Operation 'Playwright renderer installation'
    }

    $executableCheck = 'const { chromium } = require("playwright"); process.stdout.write(chromium.executablePath());'
    $executablePath = Invoke-CaptureProcessWithOutput `
        -ExecutablePath $nodeExecutable `
        -Arguments @('-e', $executableCheck) `
        -WorkingDirectory $packageDirectory `
        -Operation 'Playwright browser discovery'
    if (-not (Test-Path -LiteralPath $executablePath.Trim() -PathType Leaf)) {
        Write-Host 'Downloading the pinned Playwright Chromium build for browser screenshots...'
        $escapedCliPath = (Join-Path $packageDirectory 'node_modules/playwright/cli.js')
        Invoke-CaptureProcess `
            -ExecutablePath $nodeExecutable `
            -Arguments @($escapedCliPath, 'install', 'chromium') `
            -WorkingDirectory $packageDirectory `
            -Operation 'Playwright Chromium installation'

        $executablePath = Invoke-CaptureProcessWithOutput `
            -ExecutablePath $nodeExecutable `
            -Arguments @('-e', $executableCheck) `
            -WorkingDirectory $packageDirectory `
            -Operation 'Playwright browser discovery'
        if (-not (Test-Path -LiteralPath $executablePath.Trim() -PathType Leaf)) {
            throw "Playwright could not provide a Chromium executable at '$($executablePath.Trim())'. Rerun the browser download or use -Console to capture the console setup."
        }
    }

    return [pscustomobject]@{
        NodeExecutable   = $nodeExecutable
        PackageDirectory = $packageDirectory
    }
}

function Invoke-CaptureProcessWithOutput {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$ExecutablePath,
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$WorkingDirectory,
        [Parameter(Mandatory)][string]$Operation
    )

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $ExecutablePath
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true
    foreach ($argument in $Arguments) {
        [void]$startInfo.ArgumentList.Add($argument)
    }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    try {
        if (-not $process.Start()) {
            throw "Could not start the capture process for '$Operation'."
        }

        $standardOutputTask = $process.StandardOutput.ReadToEndAsync()
        $standardErrorTask = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        $standardOutput = $standardOutputTask.GetAwaiter().GetResult()
        $standardError = $standardErrorTask.GetAwaiter().GetResult()
        if ($process.ExitCode -ne 0) {
            throw "Capture process failed during '$Operation' with exit code $($process.ExitCode). $($standardError.Trim())"
        }

        return $standardOutput
    }
    finally {
        $process.Dispose()
    }
}

function Invoke-CaptureWebSceneHostStart {
    <#
    .SYNOPSIS
        Starts the real browser setup for one scene and returns its URL.
    .DESCRIPTION
        Runs the generated setup harness in web mode, so the scene's real helper
        calls publish the prompt the browser renders. The harness blocks on that
        prompt until the caller stops it.
    .OUTPUTS
        PSCustomObject with Process, Url and HarnessPath.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scene,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$WorkingDirectory
    )

    [System.IO.Directory]::CreateDirectory($WorkingDirectory) | Out-Null
    $harnessPath = Join-Path $WorkingDirectory ("harness-{0}.ps1" -f ($Scene.Name -replace '[^A-Za-z0-9._-]', '-'))
    $section = if ($Scene.PSObject.Properties['WebSection']) { [string]$Scene.WebSection } else { '' }
    $bodyName = if ($Scene.PSObject.Properties['BodyName']) { [string]$Scene.BodyName } else { $Scene.Name }
    $harness = Get-CaptureHarness -RepositoryRoot $RepositoryRoot -Provider $Scene.Provider -SceneName $bodyName -Mode 'Web' -Section $section
    [System.IO.File]::WriteAllText($harnessPath, $harness, [System.Text.UTF8Encoding]::new($false))

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = Get-CapturePowerShellExecutable
    $startInfo.WorkingDirectory = $RepositoryRoot
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true
    foreach ($argument in @('-NoLogo', '-NoProfile', '-File', $harnessPath)) {
        [void]$startInfo.ArgumentList.Add($argument)
    }
    foreach ($entry in (Get-CaptureTerminalEnvironment).GetEnumerator()) {
        $startInfo.Environment[[string]$entry.Key] = [string]$entry.Value
    }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    $url = $null
    try {
        if (-not $process.Start()) {
            throw "Could not start the browser setup for screenshot scene '$($Scene.Name)'."
        }

        # Only one pending read may exist per stream, so keep re-arming it on this
        # thread; standard error is drained as one task and only read on failure.
        $errorTask = $process.StandardError.ReadToEndAsync()
        $lineTask = $process.StandardOutput.ReadLineAsync()
        $deadline = [DateTime]::UtcNow.AddSeconds(120)
        while ([DateTime]::UtcNow -lt $deadline) {
            if (-not $lineTask.Wait(100)) {
                if ($process.HasExited) {
                    break
                }
                continue
            }

            $line = $lineTask.Result
            if ($null -eq $line) {
                break
            }
            if ($line -match '^CAPTURE-WEB-URL:(.+)$') {
                $url = $Matches[1].Trim()
                break
            }
            $lineTask = $process.StandardOutput.ReadLineAsync()
        }

        if ([string]::IsNullOrWhiteSpace($url)) {
            $details = ''
            if ($errorTask.Wait(2000)) {
                $details = $errorTask.Result.Trim()
            }
            throw "The browser setup for screenshot scene '$($Scene.Name)' did not publish a URL. $details"
        }

        return [pscustomobject]@{
            Process     = $process
            Url         = $url
            HarnessPath = $harnessPath
        }
    }
    catch {
        if (-not $process.HasExited) {
            $process.Kill($true)
        }
        $process.Dispose()
        throw
    }
}

function Close-CaptureWebSceneHost {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$SceneHost
    )

    $process = $SceneHost.Process
    try {
        if (-not $process.HasExited) {
            $process.Kill($true)
        }
        $process.WaitForExit(10000) | Out-Null
    }
    catch {
        Write-Verbose "The browser setup process for the screenshot scene did not stop cleanly: $($_.Exception.Message)"
    }
    finally {
        $process.Dispose()
    }
}

function Invoke-CaptureWebJob {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Job,
        [Parameter(Mandatory)][string]$WorkingDirectory,
        [Parameter(Mandatory)][pscustomobject]$Runtime
    )

    [System.IO.Directory]::CreateDirectory($WorkingDirectory) | Out-Null
    $jobPath = Join-Path $WorkingDirectory 'capture-job.json'
    $jobJson = ConvertTo-Json -InputObject $Job -Depth 8
    [System.IO.File]::WriteAllText($jobPath, $jobJson, [System.Text.UTF8Encoding]::new($false))
    $driverPath = Join-Path $PSScriptRoot $script:CaptureWebDriverFileName
    $playwrightModuleDirectory = Join-Path $Runtime.PackageDirectory 'node_modules/playwright'
    Invoke-CaptureProcess `
        -ExecutablePath $Runtime.NodeExecutable `
        -Arguments @($driverPath, $jobPath) `
        -WorkingDirectory $Runtime.PackageDirectory `
        -Operation 'browser screenshot capture' `
        -Environment ([ordered]@{ SETUP_CAPTURE_PLAYWRIGHT_MODULE = $playwrightModuleDirectory })
}

function ConvertTo-CaptureWebJobStep {
    <#
    .SYNOPSIS
        Builds the Playwright steps for one documented setup surface.
    .PARAMETER Scene
        Scene whose prompt must appear before the frame is captured.
    .PARAMETER FramePath
        PNG written once the prompt is visible.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scene,
        [Parameter(Mandatory)][string]$FramePath
    )

    $steps = [System.Collections.Generic.List[object]]::new()
    $steps.Add([ordered]@{ waitForPrompt = $true; timeoutMs = $script:CaptureWebPromptWaitTimeoutMs })

    # Console scenes describe keystrokes. A scene documents a deeper browser screen
    # only when it declares the clicks and waits that reach it.
    $webActions = if ($Scene.PSObject.Properties['WebActions']) { @($Scene.WebActions) } else { @() }
    foreach ($action in $webActions) {
        $steps.Add($action)
        $steps.Add([ordered]@{ waitMs = 250 })
    }

    $waitText = if ($Scene.PSObject.Properties['WebWaitText']) { [string]$Scene.WebWaitText } else { '' }
    if (-not [string]::IsNullOrWhiteSpace($waitText)) {
        $steps.Add([ordered]@{ waitText = $waitText; timeoutMs = $script:CaptureWebPromptWaitTimeoutMs })
    }
    $steps.Add([ordered]@{ waitMs = 400 })
    $steps.Add([ordered]@{ screenshot = $FramePath })
    return @($steps)
}

function Invoke-CaptureWebScene {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scene,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$OutputPath,
        [Parameter(Mandatory)][pscustomobject]$Runtime,
        [Parameter(Mandatory)][string]$WorkingDirectory
    )

    $sceneHost = Invoke-CaptureWebSceneHostStart -Scene $Scene -RepositoryRoot $RepositoryRoot -WorkingDirectory $WorkingDirectory
    try {
        $viewportWidth = if ($Scene.PSObject.Properties['WebViewportWidth']) {
            [int]$Scene.WebViewportWidth
        }
        else {
            $script:CaptureWebViewportWidth
        }
        $viewportHeight = if ($Scene.PSObject.Properties['WebViewportHeight']) {
            [int]$Scene.WebViewportHeight
        }
        else {
            $script:CaptureWebViewportHeight
        }
        $job = [ordered]@{
            url              = $sceneHost.Url
            viewport         = [ordered]@{ width = $viewportWidth; height = $viewportHeight }
            deviceScaleFactor = $script:CaptureWebDeviceScaleFactor
            steps            = @(ConvertTo-CaptureWebJobStep -Scene $Scene -FramePath $OutputPath)
        }
        Invoke-CaptureWebJob -Job $job -WorkingDirectory $WorkingDirectory -Runtime $Runtime
    }
    finally {
        Close-CaptureWebSceneHost -SceneHost $sceneHost
    }
}

function Assert-CaptureRuntimePrerequisite {
    [CmdletBinding()]
    param(
        [Parameter()][version]$PowerShellVersion = $PSVersionTable.PSVersion,
        [Parameter()][string]$FrameworkDescription = [System.Runtime.InteropServices.RuntimeInformation]::FrameworkDescription
    )

    if ($PowerShellVersion -lt [version]'7.6') {
        throw 'Screenshot capture requires PowerShell 7.6 or newer, which runs on .NET 10 or newer.'
    }
    if ($FrameworkDescription -notmatch '^\.NET (10|11)\.') {
        throw "Screenshot capture requires .NET 10 or newer; the current runtime is '$FrameworkDescription'."
    }
}

function Get-NuGetPackageDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$PackageCacheRoot,
        [Parameter()][string]$GlobalPackageRoot = (Get-CaptureGlobalNuGetPackagesRoot)
    )

    $lowerId = $Id.ToLowerInvariant()
    $packageRelativePath = Join-Path $lowerId $Version
    foreach ($root in @($GlobalPackageRoot, $PackageCacheRoot)) {
        if ([string]::IsNullOrWhiteSpace($root)) {
            continue
        }

        $candidate = Join-Path $root $packageRelativePath
        if ((Test-Path -LiteralPath $candidate -PathType Container) -and
            @(Get-ChildItem -LiteralPath $candidate -Filter '*.nuspec' -File -ErrorAction SilentlyContinue).Count -gt 0) {
            return $candidate
        }
    }

    $packageDirectory = Join-Path $PackageCacheRoot $packageRelativePath
    $downloadDirectory = Join-Path $PackageCacheRoot 'downloads'
    [System.IO.Directory]::CreateDirectory($downloadDirectory) | Out-Null
    [System.IO.Directory]::CreateDirectory($packageDirectory) | Out-Null
    $archivePath = Join-Path $downloadDirectory "$lowerId.$Version.nupkg"
    $packageUri = "https://api.nuget.org/v3-flatcontainer/$lowerId/$Version/$lowerId.$Version.nupkg"

    try {
        Invoke-WebRequest -Uri $packageUri -OutFile $archivePath -ErrorAction Stop
    }
    catch {
        throw "Could not download NuGet package '$Id' version '$Version': $($_.Exception.Message)"
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    try {
        [System.IO.Compression.ZipFile]::ExtractToDirectory($archivePath, $packageDirectory, $true)
    }
    catch {
        throw "Could not extract NuGet package '$Id' version '$Version': $($_.Exception.Message)"
    }

    if (@(Get-ChildItem -LiteralPath $packageDirectory -Filter '*.nuspec' -File -ErrorAction SilentlyContinue).Count -eq 0) {
        throw "NuGet package '$Id' version '$Version' did not contain a package specification."
    }

    return $packageDirectory
}

function Get-CaptureManagedAssetDirectory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$PackageDirectory)

    $libraryRoot = Join-Path $PackageDirectory 'lib'
    foreach ($framework in @('net10.0', 'net9.0', 'net8.0', 'net7.0', 'net6.0', 'netstandard2.1', 'netstandard2.0')) {
        $candidate = Join-Path $libraryRoot $framework
        if (Test-Path -LiteralPath $candidate -PathType Container) {
            return $candidate
        }
    }

    throw "NuGet package '$PackageDirectory' has no compatible managed library assets."
}

function Get-CaptureNativeAssetDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PackageDirectory,
        [Parameter(Mandatory)][string]$Platform,
        [Parameter()][string]$Architecture
    )

    $platformName = Get-CapturePlatformName -Platform $Platform
    $architectureName = Get-CaptureArchitecture -Architecture $Architecture
    $runtimeNames = switch ($platformName) {
        'Windows' { @("win-$architectureName") }
        'macOS' { @("osx-$architectureName", 'osx') }
        'Linux' {
            @(
                [System.Runtime.InteropServices.RuntimeInformation]::RuntimeIdentifier.ToLowerInvariant(),
                "linux-$architectureName",
                "linux-musl-$architectureName"
            )
        }
        default { throw "No native runtime identifiers are configured for '$platformName'." }
    }

    foreach ($runtimeName in $runtimeNames | Select-Object -Unique) {
        $candidate = Join-Path (Join-Path $PackageDirectory 'runtimes') (Join-Path $runtimeName 'native')
        if (Test-Path -LiteralPath $candidate -PathType Container) {
            return $candidate
        }
    }

    throw "NuGet package '$PackageDirectory' has no native assets for $platformName/$architectureName."
}

function Install-CaptureRuntimeAsset {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CacheRoot,
        [Parameter(Mandatory)][string]$RuntimeDirectory,
        [Parameter(Mandatory)][string]$Platform,
        [Parameter()][string]$Architecture,
        [Parameter()][string]$GlobalPackageRoot = (Get-CaptureGlobalNuGetPackagesRoot)
    )

    $platformName = Get-CapturePlatformName -Platform $Platform
    $architectureName = Get-CaptureArchitecture -Architecture $Architecture
    $packageCacheRoot = Join-Path $CacheRoot 'packages'
    [System.IO.Directory]::CreateDirectory($RuntimeDirectory) | Out-Null
    $managedAssemblyPaths = [System.Collections.Generic.List[string]]::new()

    foreach ($package in Get-CapturePackageSpecification -Platform $platformName) {
        $packageDirectory = Get-NuGetPackageDirectory `
            -Id $package.Id `
            -Version $package.Version `
            -PackageCacheRoot $packageCacheRoot `
            -GlobalPackageRoot $GlobalPackageRoot

        if ($package.Kind -eq 'Managed') {
            $assetDirectory = Get-CaptureManagedAssetDirectory -PackageDirectory $packageDirectory
            $managedAssets = @(Get-ChildItem -LiteralPath $assetDirectory -Filter '*.dll' -File)
            if ($managedAssets.Count -eq 0) {
                throw "NuGet package '$($package.Id)' has no managed DLLs in '$assetDirectory'."
            }

            foreach ($asset in $managedAssets) {
                $destination = Join-Path $RuntimeDirectory $asset.Name
                Copy-Item -LiteralPath $asset.FullName -Destination $destination -Force
                if (-not $managedAssemblyPaths.Contains($destination)) {
                    $managedAssemblyPaths.Add($destination)
                }
            }
        }
        else {
            $assetDirectory = Get-CaptureNativeAssetDirectory `
                -PackageDirectory $packageDirectory `
                -Platform $platformName `
                -Architecture $architectureName
            $nativeAssets = @(Get-ChildItem -LiteralPath $assetDirectory -File)
            if ($nativeAssets.Count -eq 0) {
                throw "NuGet package '$($package.Id)' has no native files in '$assetDirectory'."
            }

            foreach ($asset in $nativeAssets) {
                Copy-Item -LiteralPath $asset.FullName -Destination (Join-Path $RuntimeDirectory $asset.Name) -Force
            }
        }
    }

    $conPtyLibraryPath = $null
    if ($platformName -eq 'Windows') {
        $ptyPackageDirectory = Get-NuGetPackageDirectory `
            -Id 'Terminal.Pty' `
            -Version '0.4.7' `
            -PackageCacheRoot $packageCacheRoot `
            -GlobalPackageRoot $GlobalPackageRoot
        $conPtySourceDirectory = Join-Path $ptyPackageDirectory (Join-Path 'buildTransitive/conpty' $architectureName)
        foreach ($fileName in @('conpty.dll', 'OpenConsole.exe')) {
            $sourcePath = Join-Path $conPtySourceDirectory $fileName
            if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
                throw "NuGet package 'Terminal.Pty' is missing '$sourcePath'."
            }
        }

        $conPtyTargetDirectory = Join-Path $RuntimeDirectory (Join-Path 'conpty' $architectureName)
        [System.IO.Directory]::CreateDirectory($conPtyTargetDirectory) | Out-Null
        Get-ChildItem -LiteralPath $conPtySourceDirectory -File | Copy-Item -Destination $conPtyTargetDirectory -Force
        $conPtyLibraryPath = Join-Path $conPtyTargetDirectory 'conpty.dll'
    }

    return [pscustomobject]@{
        RuntimeDirectory = $RuntimeDirectory
        ManagedAssemblyPaths = $managedAssemblyPaths.ToArray()
        ConPtyLibraryPath = $conPtyLibraryPath
    }
}

function Get-CaptureType {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$TypeName)

    foreach ($assembly in [System.AppDomain]::CurrentDomain.GetAssemblies()) {
        $type = $assembly.GetType($TypeName, $false)
        if ($null -ne $type) {
            return $type
        }
    }

    throw "Capture dependency type '$TypeName' was not loaded."
}

function Initialize-CaptureAvaloniaRuntime {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$ManagedAssemblyPaths,
        [Parameter(Mandatory)][string]$FontFamilyName
    )

    foreach ($assemblyPath in $ManagedAssemblyPaths) {
        [System.Reflection.Assembly]::LoadFrom($assemblyPath) | Out-Null
    }

    $appBuilderType = Get-CaptureType -TypeName 'Avalonia.AppBuilder'
    $applicationType = Get-CaptureType -TypeName 'Avalonia.Application'
    $configureMethod = $appBuilderType.GetMethods([System.Reflection.BindingFlags]'Public,Static') |
        Where-Object { $_.Name -eq 'Configure' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 0 } |
        Select-Object -First 1
    if ($null -eq $configureMethod) {
        throw 'Avalonia AppBuilder did not expose a parameterless generic Configure method.'
    }

    $builder = $configureMethod.MakeGenericMethod($applicationType).Invoke($null, @())
    $skiaExtensions = Get-CaptureType -TypeName 'Avalonia.SkiaApplicationExtensions'
    $skiaMethod = $skiaExtensions.GetMethod('UseSkia', [System.Reflection.BindingFlags]'Public,Static')
    $skiaMethod.Invoke($null, @($builder)) | Out-Null

    $headlessOptionsType = Get-CaptureType -TypeName 'Avalonia.Headless.AvaloniaHeadlessPlatformOptions'
    $headlessOptions = [System.Activator]::CreateInstance($headlessOptionsType)
    $headlessOptions.ShouldRenderOnUIThread = $true
    $headlessOptions.UseHeadlessDrawing = $false
    $headlessExtensions = Get-CaptureType -TypeName 'Avalonia.Headless.AvaloniaHeadlessPlatformExtensions'
    $headlessMethod = $headlessExtensions.GetMethod('UseHeadless', [System.Reflection.BindingFlags]'Public,Static')
    $headlessMethod.Invoke($null, @($builder, $headlessOptions)) | Out-Null
    $builder.SetupWithoutStarting() | Out-Null

    $fontFamilyType = Get-CaptureType -TypeName 'Avalonia.Media.FontFamily'
    $fontFamily = [System.Activator]::CreateInstance($fontFamilyType, [object[]]@($FontFamilyName))
    $typefaceType = Get-CaptureType -TypeName 'Avalonia.Media.Typeface'
    $fontStyleType = Get-CaptureType -TypeName 'Avalonia.Media.FontStyle'
    $fontWeightType = Get-CaptureType -TypeName 'Avalonia.Media.FontWeight'
    $fontStretchType = Get-CaptureType -TypeName 'Avalonia.Media.FontStretch'
    $typefaceConstructor = $typefaceType.GetConstructor([System.Type[]]@(
        $fontFamilyType, $fontStyleType, $fontWeightType, $fontStretchType
    ))
    if ($null -eq $typefaceConstructor) {
        throw 'Avalonia did not expose the expected Typeface constructor.'
    }

    $typeface = $typefaceConstructor.Invoke([object[]]@(
        $fontFamily,
        $fontStyleType.GetField('Normal').GetValue($null),
        $fontWeightType.GetField('Normal').GetValue($null),
        $fontStretchType.GetField('Normal').GetValue($null)
    ))
    $fontManagerType = Get-CaptureType -TypeName 'Avalonia.Media.FontManager'
    $fontManager = $fontManagerType.GetProperty('Current').GetValue($null)
    $glyphTypeface = $null
    if (-not $fontManager.TryGetGlyphTypeface($typeface, [ref]$glyphTypeface) -or
        $glyphTypeface.FamilyName -ine $FontFamilyName) {
        throw "The required monospaced font '$FontFamilyName' is not available to Avalonia."
    }
}

function Invoke-CaptureDispatcherQueue {
    [CmdletBinding()]
    param()

    $dispatcherType = Get-CaptureType -TypeName 'Avalonia.Threading.Dispatcher'
    $dispatcher = $dispatcherType.GetProperty('UIThread').GetValue($null)
    $dispatcher.RunJobs()
}

function Invoke-CaptureRenderTick {
    [CmdletBinding()]
    param()

    $headlessPlatformType = Get-CaptureType -TypeName 'Avalonia.Headless.AvaloniaHeadlessPlatform'
    $headlessPlatformType.GetMethod('ForceRenderTimerTick', [System.Reflection.BindingFlags]'Public,Static').Invoke($null, @([int]3)) | Out-Null
}

function Get-CaptureTerminalEnvironment {
    [CmdletBinding()]
    param()

    $comparer = if ($IsWindows) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
    $environment = [System.Collections.Generic.Dictionary[string, string]]::new($comparer)
    $allowedNames = @(
        'PATH', 'PSModulePath', 'HOME', 'USERPROFILE', 'SystemRoot', 'WINDIR',
        'TEMP', 'TMP', 'TMPDIR', 'APPDATA', 'LOCALAPPDATA', 'LANG', 'LC_ALL',
        'DOTNET_ROOT', 'DOTNET_ROOT_X64', 'DOTNET_MULTILEVEL_LOOKUP',
        'DOTNET_ROLL_FORWARD', 'LD_LIBRARY_PATH'
    )
    foreach ($name in $allowedNames) {
        $value = [System.Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            $environment[$name] = $value
        }
    }
    $environment['TERM'] = 'xterm-256color'
    $environment['COLORTERM'] = 'truecolor'

    return $environment
}

function Open-CaptureTerminalWindow {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$Rows,
        [Parameter(Mandatory)][string]$FontFamilyName,
        [Parameter()][int]$Height = 0
    )

    $terminalType = Get-CaptureType -TypeName 'Terminal.Avalonia.TerminalControl'
    $terminal = [System.Activator]::CreateInstance($terminalType)
    $fontFamilyType = Get-CaptureType -TypeName 'Avalonia.Media.FontFamily'
    $terminal.FontFamily = [System.Activator]::CreateInstance($fontFamilyType, [object[]]@($FontFamilyName))
    $terminal.FontSize = $script:CaptureTerminalFontSize
    $terminal.ShowScrollbar = $false

    $windowType = Get-CaptureType -TypeName 'Avalonia.Controls.Window'
    $window = [System.Activator]::CreateInstance($windowType)
    $window.Width = $script:CaptureTerminalWidth
    $window.Height = if ($Height -gt 0) { $Height } else { $Rows * 20 }
    $window.CanResize = $false
    $window.WindowDecorations = [System.Enum]::Parse($windowType.GetProperty('WindowDecorations').PropertyType, 'None')
    $window.ShowInTaskbar = $false
    $brushesType = Get-CaptureType -TypeName 'Avalonia.Media.Brushes'
    $window.Background = $brushesType.GetProperty('Black').GetValue($null)
    $window.Content = $terminal
    $window.Show() | Out-Null
    Invoke-CaptureDispatcherQueue

    return [pscustomobject]@{
        Terminal = $terminal
        Window = $window
    }
}

function Connect-CaptureTerminal {
    <#
    .SYNOPSIS
        Starts a PTY-backed terminal for a screenshot scene or a live command.
    .DESCRIPTION
        The Scene set runs the generated setup harness with the capture environment
        allowlist used for reproducible screenshots. The Command set runs any
        executable with an optional full environment so live verification can use
        the caller's identity, module paths and service tokens. Columns and rows
        default to the screenshot layout; the Command set can override them.
    .PARAMETER AdditionalEnvironment
        Command set only. Entries override the capture environment allowlist; the
        caller is responsible for not exposing secrets in recorded output.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Scene')]
    param(
        [Parameter(Mandatory)][object]$Terminal,
        [Parameter(Mandatory, ParameterSetName = 'Scene')][pscustomobject]$Scene,
        [Parameter(Mandatory, ParameterSetName = 'Command')][string]$Command,
        [Parameter(ParameterSetName = 'Command')][string[]]$Arguments = @(),
        [Parameter(ParameterSetName = 'Command')][string]$WorkingDirectory,
        [Parameter(ParameterSetName = 'Command')][System.Collections.IDictionary]$Environment,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][string]$ConPtyLibraryPath,
        [Parameter()][int]$Columns = 0,
        [Parameter()][int]$Rows = 0
    )

    $ptyOptionsType = Get-CaptureType -TypeName 'Terminal.Pty.PtyOptions'
    $ptyOptions = [System.Activator]::CreateInstance($ptyOptionsType)
    $harnessPath = $null

    if ($PSCmdlet.ParameterSetName -eq 'Scene') {
        $ptyOptions.Command = Get-CapturePowerShellExecutable
        # A local name is required: $Arguments is a typed [string[]] parameter, so a
        # case-variant assignment would coerce the list to a fixed-size array.
        $sceneArguments = [System.Collections.Generic.List[string]]::new()
        [void]$sceneArguments.Add('-NoLogo')
        [void]$sceneArguments.Add('-NoProfile')
        # Provider variants share the source scene body but render their own header.
        $sceneBodyName = if ($Scene.PSObject.Properties['BodyName']) { [string]$Scene.BodyName } else { $Scene.Name }
        $harness = Get-CaptureHarness -RepositoryRoot $RepositoryRoot -Provider $Scene.Provider -SceneName $sceneBodyName
        if ($harness.Length -gt 8000) {
            # Windows limits a command line to about 32K characters and the harness embeds every scene body.
            $harnessPath = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4dataverse-capture-scene-$([guid]::NewGuid().ToString('N')).ps1")
            [System.IO.File]::WriteAllText($harnessPath, $harness, [System.Text.UTF8Encoding]::new($true))
            [void]$sceneArguments.Add('-File')
            [void]$sceneArguments.Add($harnessPath)
        }
        else {
            [void]$sceneArguments.Add('-Command')
            [void]$sceneArguments.Add($harness)
        }
        $ptyOptions.Arguments = $sceneArguments
        $ptyOptions.WorkingDirectory = $RepositoryRoot
        $ptyOptions.Environment = Get-CaptureTerminalEnvironment
        $ptyOptions.Columns = $script:CaptureTerminalColumns
        $ptyOptions.Rows = $Scene.Rows
    }
    else {
        $ptyOptions.Command = $Command
        $ptyOptions.Arguments = [string[]]$Arguments
        $ptyOptions.WorkingDirectory = if ([string]::IsNullOrWhiteSpace($WorkingDirectory)) { $RepositoryRoot } else { $WorkingDirectory }

        $terminalEnvironment = Get-CaptureTerminalEnvironment
        if ($null -ne $Environment) {
            foreach ($name in $Environment.Keys) {
                $terminalEnvironment[[string]$name] = [string]$Environment[$name]
            }
        }
        $ptyOptions.Environment = $terminalEnvironment
        $ptyOptions.Columns = if ($Columns -gt 0) { $Columns } else { $script:CaptureTerminalColumns }
        $ptyOptions.Rows = if ($Rows -gt 0) { $Rows } else { 40 }
    }

    if (-not [string]::IsNullOrWhiteSpace($ConPtyLibraryPath)) {
        $ptyOptions.ConPtyLibraryPath = $ConPtyLibraryPath
    }

    $startMethod = $Terminal.GetType().GetMethod('Start')
    $startMethod.Invoke($Terminal, [object[]]@($ptyOptions, $null)) | Out-Null
    return $harnessPath
}

function Wait-ForTerminalText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Terminal,
        [Parameter(Mandatory)][string]$ExpectedText,
        [Parameter()][int]$TimeoutSeconds = 20
    )

    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    $screenText = ''
    while ([DateTime]::UtcNow -lt $deadline) {
        Invoke-CaptureDispatcherQueue
        $screenText = [string]::Join([Environment]::NewLine, $Terminal.ReadScreenText())
        if ($screenText.Contains($ExpectedText, [StringComparison]::Ordinal)) {
            return $screenText
        }

        Start-Sleep -Milliseconds 25
    }

    $connectionState = "IsRunning=$($Terminal.IsRunning); HasExited=$($Terminal.HasExited); DisconnectReason='$($Terminal.DisconnectReason)'; ScreenVersion=$($Terminal.ScreenVersion)"
    throw "Timed out waiting for '$ExpectedText'. $connectionState Current terminal screen:$([Environment]::NewLine)$screenText"
}

function Wait-ForCaptureTerminalSettled {
    <#
    .SYNOPSIS
        Waits until the terminal has stopped redrawing.
    .DESCRIPTION
        A scene's expected text can appear before the rest of the screen. A fixed
        pause can save a half-drawn screen when the computer is busy.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Terminal,
        [Parameter()][int]$QuietPolls = 10,
        [Parameter()][int]$MaximumPolls = 200
    )

    $previousVersion = $Terminal.ScreenVersion
    $quiet = 0
    for ($poll = 0; $poll -lt $MaximumPolls -and $quiet -lt $QuietPolls; $poll++) {
        Start-Sleep -Milliseconds 100
        Invoke-CaptureDispatcherQueue
        $currentVersion = $Terminal.ScreenVersion
        if ($currentVersion -eq $previousVersion) { $quiet++ } else { $quiet = 0 }
        $previousVersion = $currentVersion
    }
}

function Test-CaptureTerminalStatusBar {
    <#
    .SYNOPSIS
        Checks whether the terminal shows the prompt's key help line.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines = @())

    return @($Lines | Where-Object { $_ -match 'Ctrl\+C=exit' }).Count -gt 0
}

function Test-CaptureTerminalPromptReady {
    <#
    .SYNOPSIS
        Checks whether the console shows the menu or input line, not only its guidance.
    .DESCRIPTION
        Setup draws the guidance and key help first. The highlighted menu row or the
        input line can follow a moment later.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines = @())

    $keyHelp = @($Lines | Where-Object { $_ -match 'Ctrl\+C=exit' }) | Select-Object -Last 1
    if ([string]::IsNullOrWhiteSpace($keyHelp)) {
        return $false
    }
    $pattern = if ($keyHelp -match 'Up/Down=move') { '^\W*>\s*\S' }
    elseif ($keyHelp -match 'Y/N=choose') { '\[y/n\]' }
    else { '^\s*\w.*>\s' }
    return @($Lines | Where-Object { $_ -match $pattern }).Count -gt 0
}

function Test-CaptureTerminalMenuItemSelected {
    <#
    .SYNOPSIS
        Checks whether the highlighted menu row contains the requested label.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines = @(),
        [Parameter(Mandatory)][string]$Text
    )

    foreach ($line in $Lines) {
        if ($line -match '^\W*>\s*(?<label>.*)$' -and
            $Matches.label.Contains($Text, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

function Select-CaptureTerminalMenuItem {
    <#
    .SYNOPSIS
        Moves down a console menu to a labelled item and selects it.
    .DESCRIPTION
        Selecting by label keeps a scene correct when setup adds or reorders menu
        items. A fixed number of key presses would open a different item.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Terminal,
        [Parameter(Mandatory)][string]$Text,
        [Parameter()][int]$MaximumMoves = 60
    )

    for ($move = 0; $move -le $MaximumMoves; $move++) {
        Invoke-CaptureDispatcherQueue
        if (Test-CaptureTerminalMenuItemSelected -Lines @($Terminal.ReadScreenText()) -Text $Text) {
            if (-not $Terminal.SendText("`r")) {
                throw "Could not select the menu item '$Text'."
            }
            return
        }
        $startVersion = $Terminal.ScreenVersion
        if (-not $Terminal.SendText("$([char]27)[B")) {
            throw "Could not move to the menu item '$Text'."
        }
        # Wait until the redraw has started and settled. Reading a half-drawn menu
        # would send one move too many and select the item below.
        $previousVersion = $startVersion
        for ($poll = 0; $poll -lt 20; $poll++) {
            Start-Sleep -Milliseconds 150
            Invoke-CaptureDispatcherQueue
            $currentVersion = $Terminal.ScreenVersion
            if ($currentVersion -ne $startVersion -and $currentVersion -eq $previousVersion) {
                break
            }
            $previousVersion = $currentVersion
        }
    }
    throw "The menu item '$Text' was not found."
}

function Save-CaptureFrame {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Window,
        [Parameter(Mandatory)][string]$OutputPath
    )

    $headlessWindowExtensions = Get-CaptureType -TypeName 'Avalonia.Headless.HeadlessWindowExtensions'
    $frameMethod = $headlessWindowExtensions.GetMethod('GetLastRenderedFrame', [System.Reflection.BindingFlags]'Public,Static')
    $frame = $frameMethod.Invoke($null, @($Window))
    if ($null -eq $frame) {
        throw 'Avalonia did not render a terminal frame.'
    }

    $pngOptionsType = Get-CaptureType -TypeName 'Avalonia.Media.Imaging.PngBitmapEncoderOptions'
    $pngOptions = $pngOptionsType.GetProperty('Default').GetValue($null)
    $frame.Save($OutputPath, $pngOptions)
}

function Invoke-CaptureProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ExecutablePath,
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$WorkingDirectory,
        [Parameter(Mandatory)][string]$Operation,
        [Parameter()][System.Collections.IDictionary]$Environment
    )

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $ExecutablePath
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true
    foreach ($argument in $Arguments) {
        [void]$startInfo.ArgumentList.Add($argument)
    }
    if ($null -ne $Environment) {
        foreach ($name in $Environment.Keys) {
            $startInfo.Environment[[string]$name] = [string]$Environment[$name]
        }
    }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    try {
        if (-not $process.Start()) {
            throw "Could not start the capture process for '$Operation'."
        }

        $standardOutputTask = $process.StandardOutput.ReadToEndAsync()
        $standardErrorTask = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        $standardOutput = $standardOutputTask.GetAwaiter().GetResult()
        $standardError = $standardErrorTask.GetAwaiter().GetResult()
        if ($process.ExitCode -ne 0) {
            $details = $standardError.Trim()
            if (-not [string]::IsNullOrWhiteSpace($standardOutput)) {
                if (-not [string]::IsNullOrWhiteSpace($details)) {
                    $details += [Environment]::NewLine
                }
                $details += $standardOutput.Trim()
            }

            throw "Capture process failed during '$Operation' with exit code $($process.ExitCode). $details"
        }
    }
    finally {
        $process.Dispose()
    }
}

function Save-CaptureSceneFrame {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Capture,
        [Parameter(Mandatory)][pscustomobject]$Scene,
        [Parameter(Mandatory)][string]$OutputPath
    )

    if (-not ($Scene.PSObject.Properties['HasPromptHelp'] -and -not $Scene.HasPromptHelp)) {
        Wait-ForTerminalText -Terminal $Capture.Terminal -ExpectedText 'F1 for help' | Out-Null
    }
    Wait-ForCaptureTerminalSettled -Terminal $Capture.Terminal
    Invoke-CaptureRenderTick
    Invoke-CaptureDispatcherQueue
    Save-CaptureFrame -Window $Capture.Window -OutputPath $OutputPath
}

function Get-CaptureInputAction {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$InputText)

    $actions = [System.Collections.Generic.List[object]]::new()

    for ($index = 0; $index -lt $InputText.Length; $index++) {
        $characterCode = [int]$InputText[$index]
        $inputAction = [string]$InputText[$index]
        $isTypingCharacter = $true

        if ($characterCode -eq 27) {
            $isTypingCharacter = $false
            if ($InputText.Length -ge ($index + 3)) {
                $arrowSequence = $InputText.Substring($index, 3)
                if ($arrowSequence -in @(
                        "$([char]27)[A",
                        "$([char]27)[B",
                        "$([char]27)[C",
                        "$([char]27)[D"
                    )) {
                    $inputAction = $arrowSequence
                    $index += 2
                }
            }
        }
        elseif ($characterCode -in @(3, 8, 9, 10, 13, 127)) {
            $isTypingCharacter = $false
            if (
                $characterCode -eq 13 -and
                ($index + 1) -lt $InputText.Length -and
                [int]$InputText[$index + 1] -eq 10
            ) {
                $inputAction += [string]$InputText[$index + 1]
                $index++
            }
        }

        $actions.Add([pscustomobject]@{
            InputText = $inputAction
            IsTypingCharacter = $isTypingCharacter
        })
    }

    return $actions.ToArray()
}

function Get-CaptureConsoleContentRowCount {
    <#
    .SYNOPSIS
        Counts the rendered terminal rows above the prompt status bar.
    .DESCRIPTION
        ReadScreenText returns content followed by the key help line. Blank rows
        before the status bar are layout, not content, and the status bar is placed
        by the terminal window rather than the setup output. Returning the content
        height lets full-height capture size the window before the scene starts.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter()][AllowEmptyCollection()][string[]]$Lines = @())

    if ($Lines.Count -eq 0) {
        return 0
    }

    $lastIndex = -1
    for ($index = $Lines.Count - 1; $index -ge 0; $index--) {
        if (-not [string]::IsNullOrWhiteSpace([string]$Lines[$index])) {
            $lastIndex = $index
            break
        }
    }
    if ($lastIndex -lt 0) {
        return 0
    }

    if ([string]$Lines[$lastIndex] -match 'Ctrl\+C=exit') {
        $lastIndex--
    }
    while ($lastIndex -ge 0 -and [string]::IsNullOrWhiteSpace([string]$Lines[$lastIndex])) {
        $lastIndex--
    }

    return $lastIndex + 1
}

function Save-CaptureConsoleFullHeightFrame {
    <#
    .SYNOPSIS
        Crops a tall console render to its content and keeps the prompt status bar.
    .DESCRIPTION
        The capture terminal renders at a fixed tall size so every scene fits without
        scrolling. This composes the content rows from the top of that frame with the
        status bar from its bottom, producing an image whose height matches the scene.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$OutputPath,
        [Parameter(Mandatory)][int]$ContentRows,
        [Parameter(Mandatory)][int]$LineHeight,
        [Parameter()][switch]$NoStatusBar
    )

    $bitmapType = Get-CaptureType -TypeName 'Avalonia.Media.Imaging.Bitmap'
    $bitmap = [System.Activator]::CreateInstance($bitmapType, [object[]]@($SourcePath))
    $writeable = $null
    try {
        $width = [int]$bitmap.PixelSize.Width
        $sourceHeight = [int]$bitmap.PixelSize.Height
        $statusHeight = if ($NoStatusBar) { 0 } else { [Math]::Min($LineHeight, $sourceHeight) }
        $contentBlockHeight = [Math]::Min($sourceHeight - $statusHeight, ($ContentRows + 2) * $LineHeight)
        if ($contentBlockHeight -le 0 -or (-not $NoStatusBar -and $statusHeight -le 0)) {
            throw "Console frame '$SourcePath' does not contain both scene content and a status bar."
        }

        $pixelSizeType = Get-CaptureType -TypeName 'Avalonia.PixelSize'
        $pixelSize = [System.Activator]::CreateInstance($pixelSizeType, [object[]]@($width, ($contentBlockHeight + $statusHeight)))
        $vectorType = Get-CaptureType -TypeName 'Avalonia.Vector'
        $dpi = [System.Activator]::CreateInstance($vectorType, [object[]]@(96.0, 96.0))
        $writeableType = Get-CaptureType -TypeName 'Avalonia.Media.Imaging.WriteableBitmap'
        $writeable = [System.Activator]::CreateInstance(
            $writeableType,
            [object[]]@($pixelSize, $dpi, $bitmap.Format, $bitmap.AlphaFormat))
        $rectangleType = Get-CaptureType -TypeName 'Avalonia.PixelRect'
        $locked = $writeable.Lock()
        try {
            $contentRect = [System.Activator]::CreateInstance($rectangleType, [object[]]@(0, 0, $width, $contentBlockHeight))
            $bitmap.CopyPixels(
                $contentRect,
                $locked.Address,
                ($locked.RowBytes * $contentBlockHeight),
                $locked.RowBytes)
            if (-not $NoStatusBar) {
                $statusRect = [System.Activator]::CreateInstance(
                    $rectangleType,
                    [object[]]@(0, ($sourceHeight - $statusHeight), $width, $statusHeight))
                $statusAddress = [IntPtr]::Add($locked.Address, $locked.RowBytes * $contentBlockHeight)
                $bitmap.CopyPixels(
                    $statusRect,
                    $statusAddress,
                    ($locked.RowBytes * $statusHeight),
                    $locked.RowBytes)
            }
        }
        finally {
            $locked.Dispose()
        }
        $pngOptionsType = Get-CaptureType -TypeName 'Avalonia.Media.Imaging.PngBitmapEncoderOptions'
        $pngOptions = $pngOptionsType.GetProperty('Default').GetValue($null)
        $writeable.Save($OutputPath, $pngOptions)
    }
    finally {
        if ($null -ne $writeable) { $writeable.Dispose() }
        $bitmap.Dispose()
    }
}

function Invoke-CaptureFullHeightScene {
    <#
    .SYNOPSIS
        Captures one console scene at the height needed to show all of its content.
    .DESCRIPTION
        Runs the scene once in a tall terminal, measures its content rows and crops
        the rendered frame so the image contains every row plus the status bar.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scene,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$OutputPath,
        [Parameter(Mandatory)][string]$FontFamilyName,
        [Parameter(Mandatory)][int]$LineHeight,
        [Parameter()][string]$ConPtyLibraryPath
    )

    $preflightRows = if ($Scene.PSObject.Properties['ConsolePreflightRows']) {
        [int]$Scene.ConsolePreflightRows
    }
    else {
        $script:CaptureConsolePreflightRows
    }
    $Scene.Rows = $preflightRows
    $fullFramePath = "$OutputPath.full.png"
    try {
        $contentRows = Invoke-CaptureScene `
            -Scene $Scene `
            -RepositoryRoot $RepositoryRoot `
            -OutputPath $fullFramePath `
            -FontFamilyName $FontFamilyName `
            -ConPtyLibraryPath $ConPtyLibraryPath `
            -Height ($preflightRows * $LineHeight) `
            -MeasureContentRows
        if ($contentRows -le 0) {
            throw "Scene '$($Scene.Name)' rendered no console content."
        }
        if (($contentRows + $script:CaptureConsoleHeightMarginRows) -ge $preflightRows) {
            throw "Scene '$($Scene.Name)' needs more than $preflightRows console rows; increase the preflight height."
        }

        Save-CaptureConsoleFullHeightFrame `
            -SourcePath $fullFramePath `
            -OutputPath $OutputPath `
            -ContentRows $contentRows `
            -LineHeight $LineHeight `
            -NoStatusBar:($Scene.PSObject.Properties['HasStatusBar'] -and -not $Scene.HasStatusBar)
    }
    finally {
        if (Test-Path -LiteralPath $fullFramePath -PathType Leaf) {
            Remove-Item -LiteralPath $fullFramePath -Force
        }
    }
}

function Invoke-CaptureScene {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scene,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$OutputPath,
        [Parameter(Mandatory)][string]$FontFamilyName,
        [Parameter()][string]$ConPtyLibraryPath,
        [Parameter()][int]$Height = 0,
        [Parameter()][switch]$MeasureContentRows
    )

    $capture = Open-CaptureTerminalWindow -Rows $Scene.Rows -FontFamilyName $FontFamilyName -Height $Height
    $harnessPath = $null
    try {
        $harnessPath = Connect-CaptureTerminal `
            -Terminal $capture.Terminal `
            -Scene $Scene `
            -RepositoryRoot $RepositoryRoot `
            -ConPtyLibraryPath $ConPtyLibraryPath

        $interactions = @($Scene.Interactions)
        for ($interactionIndex = 0; $interactionIndex -lt $interactions.Count; $interactionIndex++) {
            $interaction = $interactions[$interactionIndex]
            Wait-ForTerminalText -Terminal $capture.Terminal -ExpectedText $interaction.WaitForText | Out-Null
            # Let the prompt finish its redraw before sending navigation keys; a
            # key sent during the redraw can be dropped and change the selection.
            Start-Sleep -Milliseconds 250
            if ($interaction.PSObject.Properties['SelectText']) {
                Select-CaptureTerminalMenuItem -Terminal $capture.Terminal -Text $interaction.SelectText
                continue
            }
            if (-not $capture.Terminal.SendText($interaction.Input)) {
                throw "Could not send input to screenshot scene '$($Scene.Name)'."
            }
        }

        Wait-ForTerminalText -Terminal $capture.Terminal -ExpectedText $Scene.ExpectedText | Out-Null
        if ($MeasureContentRows) {
            # Finish screens have no prompt, so they stop when the process exits.
            for ($poll = 0; $poll -lt 150; $poll++) {
                Invoke-CaptureDispatcherQueue
                if ($capture.Terminal.HasExited -or
                    (Test-CaptureTerminalPromptReady -Lines @($capture.Terminal.ReadScreenText()))) {
                    break
                }
                Start-Sleep -Milliseconds 100
            }
            Wait-ForCaptureTerminalSettled -Terminal $capture.Terminal
            Invoke-CaptureRenderTick
            Invoke-CaptureDispatcherQueue
            Save-CaptureFrame -Window $capture.Window -OutputPath $OutputPath
            $Scene | Add-Member -NotePropertyName HasStatusBar -Force -NotePropertyValue (
                Test-CaptureTerminalStatusBar -Lines @($capture.Terminal.ReadScreenText()))
            return Get-CaptureConsoleContentRowCount -Lines @($capture.Terminal.ReadScreenText())
        }
        Save-CaptureSceneFrame -Capture $capture -Scene $Scene -OutputPath $OutputPath
    }
    finally {
        $capture.Terminal.Dispose()
        $capture.Window.Close()
        Invoke-CaptureDispatcherQueue
        if (-not [string]::IsNullOrWhiteSpace($harnessPath) -and (Test-Path -LiteralPath $harnessPath -PathType Leaf)) {
            Remove-Item -LiteralPath $harnessPath -Force
        }
    }
}

function Invoke-CaptureScreenshotSet {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][pscustomobject[]]$Scenes,
        [Parameter(Mandatory)][string]$OutputDirectory,
        [Parameter()][switch]$Console,
        [Parameter()][switch]$FullHeight,
        [Parameter()][int]$LineHeight = 0
    )

    [System.IO.Directory]::CreateDirectory($OutputDirectory) | Out-Null

    if (-not $Console) {
        $webCacheRoot = Get-CaptureCacheRoot
        $webRuntime = Install-CaptureWebRuntime -CacheRoot $webCacheRoot
        foreach ($scene in $Scenes) {
            $outputPath = Join-Path $OutputDirectory "$($scene.Name).png"
            $sceneWorkingDirectory = Join-Path $webCacheRoot (Join-Path 'web-work' $scene.Name)
            Invoke-CaptureWebScene `
                -Scene $scene `
                -RepositoryRoot $RepositoryRoot `
                -OutputPath $outputPath `
                -Runtime $webRuntime `
                -WorkingDirectory $sceneWorkingDirectory
            $relativeOutputPath = [System.IO.Path]::GetRelativePath($RepositoryRoot, $outputPath).Replace('\', '/')
            Write-Output "Captured $relativeOutputPath."
        }

        return
    }

    Assert-CaptureRuntimePrerequisite
    if ($FullHeight -and $LineHeight -le 0) {
        $LineHeight = $script:CaptureTerminalLineHeight
    }
    $platformName = Get-CapturePlatformName
    $architectureName = Get-CaptureArchitecture
    $fontFamilyName = Get-CaptureFontFamily -Platform $platformName
    $cacheRoot = Get-CaptureCacheRoot -Platform $platformName
    $runtimeDirectory = Join-Path $cacheRoot (Join-Path 'runtime' (Join-Path $platformName.ToLowerInvariant() $architectureName))
    $runtime = Install-CaptureRuntimeAsset `
        -CacheRoot $cacheRoot `
        -RuntimeDirectory $runtimeDirectory `
        -Platform $platformName `
        -Architecture $architectureName
    Initialize-CaptureAvaloniaRuntime -ManagedAssemblyPaths $runtime.ManagedAssemblyPaths -FontFamilyName $fontFamilyName
    [System.IO.Directory]::CreateDirectory($OutputDirectory) | Out-Null

    foreach ($scene in $Scenes) {
        $outputPath = Join-Path $OutputDirectory "$($scene.Name).png"
        if ($FullHeight) {
            Invoke-CaptureFullHeightScene `
                -Scene $scene `
                -RepositoryRoot $RepositoryRoot `
                -OutputPath $outputPath `
                -FontFamilyName $fontFamilyName `
                -ConPtyLibraryPath $runtime.ConPtyLibraryPath `
                -LineHeight $LineHeight
        }
        else {
            Invoke-CaptureScene `
                -Scene $scene `
                -RepositoryRoot $RepositoryRoot `
                -OutputPath $outputPath `
                -FontFamilyName $fontFamilyName `
                -ConPtyLibraryPath $runtime.ConPtyLibraryPath
        }
        $relativeOutputPath = [System.IO.Path]::GetRelativePath($RepositoryRoot, $outputPath).Replace('\', '/')
        Write-Output "Captured $relativeOutputPath."
    }
}

if ($MyInvocation.InvocationName -eq '.') {
    return
}

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repositoryRoot = Get-RepositoryRoot -StartPath $PSScriptRoot
$selectedScenes = @(Resolve-CaptureScene -SceneName $Scene)
if ($ListScenes) {
    $selectedScenes.Name
    return
}

$outputRelativePath = if (-not [string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory
}
elseif ($Console) {
    $script:CaptureConsoleScreenshotRelativePath
}
else {
    $script:CaptureScreenshotRelativePath
}
$outputDirectory = if ([System.IO.Path]::IsPathRooted($outputRelativePath)) {
    $outputRelativePath
}
else {
    Join-Path $repositoryRoot $outputRelativePath
}

Invoke-CaptureScreenshotSet `
    -RepositoryRoot $repositoryRoot `
    -Scenes $selectedScenes `
    -OutputDirectory $outputDirectory `
    -Console:$Console `
    -FullHeight:$FullHeight `
    -LineHeight $script:CaptureTerminalLineHeight
