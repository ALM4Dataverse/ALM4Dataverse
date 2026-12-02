<#
.SYNOPSIS
    Captures the current setup helper screens as PNGs and an interactive walkthrough GIF.
.PARAMETER Scene
    Captures one named scene instead of the full screenshot set. A single scene does
    not generate the walkthrough GIF.
.PARAMETER ListScenes
    Lists available scene names without loading capture dependencies.
.PARAMETER SkipAnimation
    Captures the full PNG set without generating the walkthrough GIF.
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
    Chromium renders it. The walkthrough drives the same page through real setup
    inputs, then creates setup-walkthrough.gif. Checkpoints stay on screen for six
    seconds, and typed text appears one character at a time. Captions sit over a
    semi-transparent white footer beneath a raised green divider. The tool downloads
    its pinned NuGet packages and Playwright browser on first use. It requires
    PowerShell 7.6 or newer on .NET 10 or newer, Node.js with npm, and a platform
    monospaced font: Consolas on Windows, Noto Sans Mono on Linux, or Menlo on macOS.
    Full captures require ffmpeg with drawtext and fontconfig support; use
    -SkipAnimation for PNG-only captures. Console captures keep the PTY-backed
    Terminal.Avalonia path and need no Node.js.
.NOTES
    Provider API calls are stubbed and all displayed values are reserved examples.
    No GitHub, Azure DevOps, Entra ID, or Dataverse resources are accessed.
#>
[CmdletBinding()]
param(
    [Parameter()][string]$Scene,
    [Parameter()][switch]$ListScenes,
    [Parameter()][switch]$SkipAnimation,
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
$script:CaptureWalkthroughRelativePath = 'docs/setup/screenshots/setup-walkthrough.gif'
$script:CaptureWalkthroughWidth = 1200
$script:CaptureWalkthroughHeight = 880
$script:CaptureWalkthroughContentWidth = 1160
$script:CaptureWalkthroughContentHeight = 720
$script:CaptureWalkthroughFooterHeight = 200
$script:CaptureWalkthroughOutputFrameRate = 6
$script:CaptureWalkthroughDwellSeconds = 6
$script:CaptureWalkthroughTypingFrameDurationSeconds = 1.0 / $script:CaptureWalkthroughOutputFrameRate
$script:CaptureWebPlaywrightVersion = '1.56.1'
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
        @{ Id = 'Avalonia'; Version = '12.1.2' },
        @{ Id = 'Avalonia.Fonts.Inter'; Version = '12.1.2' },
        @{ Id = 'Avalonia.HarfBuzz'; Version = '12.1.2' },
        @{ Id = 'Avalonia.Headless'; Version = '12.1.2' },
        @{ Id = 'Avalonia.Remote.Protocol'; Version = '12.1.2' },
        @{ Id = 'Avalonia.Skia'; Version = '12.1.2' },
        @{ Id = 'HarfBuzzSharp'; Version = '8.3.1.3' },
        @{ Id = 'MicroCom.Runtime'; Version = '0.11.6' },
        @{ Id = 'SkiaSharp'; Version = '3.119.4' },
        @{ Id = 'Terminal.Avalonia'; Version = '0.4.5' },
        @{ Id = 'Terminal.Emulation'; Version = '0.4.5' },
        @{ Id = 'Terminal.Pty'; Version = '0.4.5' }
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
            ExpectedText = 'Configure an existing repository'
            Rows = 36
            Interactions = @()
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
            ExpectedText = 'Use existing fork: example-org/ALM4Dataverse'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-apply-changes'
            Provider = 'azdo'
            ExpectedText = 'Apply changes - Ready'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-apply-changes'
            Provider = 'github'
            ExpectedText = 'Apply changes - Ready'
            Rows = 32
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
            ExpectedText = 'main'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-menu-existing-repository'
            Provider = 'common'
            ExpectedText = 'Deployment: PROD -'
            Rows = 84
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-menu-unavailable-shared-repository'
            Provider = 'common'
            ExpectedText = 'Unavailable:'
            Rows = 84
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-menu-new-repository'
            Provider = 'common'
            ExpectedText = 'main'
            Rows = 44
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-menu-existing-repository'
            Provider = 'common'
            ExpectedText = 'Deployment: PROD -'
            Rows = 48
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-menu-unavailable-shared-repository'
            Provider = 'common'
            ExpectedText = 'Unavailable:'
            Rows = 48
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'github-build-validation'
            Provider = 'github'
            ExpectedText = 'Contoso Test'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Edit a branch mapping'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = 'Select branch mapping to edit'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Edit BUILD validation'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = "Enable Dataverse deployment validation during BUILD for branch 'main'"; Input = "y`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Edit a branch mapping' }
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
                [pscustomobject]@{ WaitForText = 'Edit a branch mapping'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = 'Select branch mapping to edit'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Edit BUILD validation'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = "Enable Dataverse deployment validation during BUILD for branch 'main'"; Input = "y`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Edit a branch mapping' }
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
                [pscustomobject]@{ WaitForText = 'Edit a branch mapping'; Input = "$arrowDown`r" }
                [pscustomobject]@{ WaitForText = 'Select branch mapping to edit'; Input = "`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Edit a branch mapping' }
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
                [pscustomobject]@{ WaitForText = 'Edit a branch mapping'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = 'Select branch mapping to edit'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Edit DEV environment'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment - Not enabled'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment (recommended)'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment - Enabled'; Input = "$([char]27)[B`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Edit a branch mapping' }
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
            ExpectedText = 'Fail threshold:'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'solution-checker-enabled-menu'
            Provider = 'common'
            ExpectedText = 'Solution checking enabled'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Fail threshold:'; Input = "$enter" }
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
                [pscustomobject]@{ WaitForText = 'Fail threshold:'; Input = "$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Fail threshold:'; Input = "$arrowDown$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Fail threshold:'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Fail threshold:'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Fail threshold:'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Fail threshold:'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Fail threshold:'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Fail threshold:'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Max parallel:' }
            )
            WebWaitText = 'Maximum concurrent solution checks'
        },
        [pscustomobject]@{
            Name = 'solution-checker-reset'
            Provider = 'common'
            ExpectedText = 'Fail threshold: Critical (default)'
            Rows = 40
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Fail threshold:'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Reset to shipped defaults' }
            )
            WebWaitText = 'Fail threshold: Critical (default)'
        },
        [pscustomobject]@{
            Name = 'solution-checker-solution-menu'
            Provider = 'common'
            ExpectedText = 'Clear the per-solution override'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a solution'; Input = "$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Remove solution'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package:'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Solution check override' }
            )
            WebWaitText = 'Solution check override (current:'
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
            ExpectedText = 'Deploy unmanaged package:'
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
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package:'; Input = $enter }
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
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package:'; Input = "$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package:'; Input = "$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package:'; Input = "$arrowDown$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package:'; Input = "$arrowDown$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package:'; Input = "$arrowDown$arrowDown$arrowDown$enter" }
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
                [pscustomobject]@{ WaitForText = 'Deploy unmanaged package:'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$enter" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Contoso Sales (contoso_sales)' }
                [ordered]@{ clickText = 'Advanced settings' }
                [ordered]@{ clickText = 'Solution check override' }
            )
            WebWaitText = 'Solution check override (current:'
        },
        [pscustomobject]@{
            Name = 'component-mapping-menu'
            Provider = 'common'
            ExpectedText = 'Refresh repository and solution components'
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
            ExpectedText = 'Edit a configured mapping'
            Rows = 44
            Interactions = @()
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
            Name = 'data-advanced-settings'
            Provider = 'common'
            ExpectedText = 'Data scheduling settings'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add a data entry'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown`r" }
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
                [pscustomobject]@{ WaitForText = 'Add a data entry'; Input = "$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown$arrowDown`r" },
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
            Name = 'assets-and-hooks-menu'
            Provider = 'common'
            ExpectedText = 'Configure assets and hooks'
            Rows = 40
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'assets-and-hooks-editor'
            Provider = 'common'
            ExpectedText = 'Edit assets (1 configured)'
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
                [ordered]@{ waitText = 'Edit a data entry'; timeoutMs = 15000 }
                [ordered]@{ clickText = 'Edit a data entry' }
                [ordered]@{ waitText = 'categories (contoso_category)'; timeoutMs = 15000 }
                [ordered]@{ clickText = 'categories (contoso_category) -> data/contoso_category' }
            )
            WebWaitText = 'Table: contoso_category'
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
            ExpectedText = 'Table: contoso_setting'
            Rows = 40
            Interactions = @()
            WebViewportHeight = 1100
            WebActions = @(
                [ordered]@{ clickText = 'Configure data' }
            )
            WebWaitText = 'Table: contoso_setting'
        },
        [pscustomobject]@{
            Name = 'github-advanced-settings'
            Provider = 'github'
            ExpectedText = 'GitHub OIDC subject format'
            Rows = 40
            Interactions = @()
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
            ExpectedText = 'Advanced Azure DevOps settings'
            Rows = 40
            Interactions = @()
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
            Name = 'branch-mapping'
            Provider = 'common'
            ExpectedText = 'develop'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-dev-menu'
            Provider = 'azdo'
            ExpectedText = 'Edit DEV environment'
            Rows = 32
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Edit a branch mapping'; Input = "$arrowDown`r" }
                [pscustomobject]@{ WaitForText = 'Select branch mapping to edit'; Input = "`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Edit a branch mapping' }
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
                [pscustomobject]@{ WaitForText = 'Edit a branch mapping'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = 'Select branch mapping to edit'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Edit DEV environment'; Input = "$arrowDown`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment - Not enabled'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment (recommended)'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Enable DEV environment - Enabled'; Input = "$([char]27)[B`r" }
            )
            WebActions = @(
                [ordered]@{ clickText = 'Edit a branch mapping' }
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
            Interactions = @(
                [pscustomobject]@{ WaitForText = 'Add an environment'; Input = "`r" },
                [pscustomobject]@{ WaitForText = 'Dataverse environment'; Input = "`r" }
            )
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
            ExpectedText = 'Modified: alm-config.psd1'
            Rows = 32
            Interactions = @()
        },
        [pscustomobject]@{
            Name = 'azdo-setup-change-review'
            Provider = 'common'
            ExpectedText = 'Modified: alm-config.psd1'
            Rows = 32
            Interactions = @()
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
        'branch-strategy'
        'branch-name'
        'branch-mapping'
        'environment-detail-menu'
        'solutions-configuration'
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

function Get-CaptureWalkthroughStep {
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

    $enter = "`r"
    $arrowDown = "$([char]27)[B"

    return @(
        [pscustomobject]@{
            SceneName = 'setup-mode-choice'
            ExpectedText = 'v0.0.0'
            CaptionLines = @(
                'Launch setup.'
                'Choose a new or existing application repo.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Configure an existing repository'
                    Input = $enter
                }
            )
            CaptureInitialFrame = $true
            CaptureFinalFrame = $false
            HasPromptHelp = $false
        },
        [pscustomobject]@{
            SceneName = 'azdo-authentication'
            ExpectedText = 'Example organization'
            CaptionLines = @(
                'Authenticate with Azure DevOps or GitHub'
                'and Azure for Dataverse access.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Use existing Azure login: automation@example.invalid'
                    Input = $enter
                }
            )
            CaptureInitialFrame = $true
            # A single mocked organization renders as a bare '[y/n]' confirmation,
            # which is not the authentication screen this step documents.
            CaptureFinalFrame = $false
        },
        [pscustomobject]@{
            SceneName = 'azdo-project-selection'
            ExpectedText = 'Create a new repository'
            CaptionLines = @(
                'Select an existing project/repo'
                'or create a new one.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Example project'
                    Input = $enter
                }
            )
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
        },
        [pscustomobject]@{
            SceneName = 'azdo-main-repository-selection'
            ExpectedText = "Created repository 'contoso-dataverse'."
            CaptionLines = @(
                'Name the application repository separately'
                'from the shared ALM4Dataverse repository.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Create a new repository'
                    Input = $enter
                },
                [pscustomobject]@{
                    WaitForText = 'Enter the name for the new main repository >'
                    Input = "contoso-dataverse`r"
                }
            )
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
            HasPromptHelp = $false
        },
        [pscustomobject]@{
            SceneName = 'azdo-shared-repository-selection'
            ExpectedText = "Created shared repository 'ALM4Dataverse'."
            CaptionLines = @(
                'Choose the ALM4Dataverse template repository'
                'so it can be updated independently.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Create a new repository'
                    Input = "$([char]27)[B`r"
                },
                [pscustomobject]@{
                    WaitForText = 'Enter the name for the shared repository >'
                    Input = "ALM4Dataverse`r"
                },
                [pscustomobject]@{
                    WaitForText = "Create shared repository 'ALM4Dataverse'"
                    Input = "y`r"
                }
            )
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
            HasPromptHelp = $false
        },
        [pscustomobject]@{
            SceneName = 'azdo-shared-repository-update'
            ExpectedText = 'Fast-forward'
            CaptionLines = @(
                'Choose an update strategy only when the shared repo differs.'
                'When it is current, setup shows no action needed.'
            )
            Interactions = @()
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
        },
        [pscustomobject]@{
            SceneName = 'branch-strategy'
            ExpectedText = 'develop'
            CaptionLines = @(
                'Choose a branch strategy (allows isolation of changes and pull requests)'
                'or start simple with just a main branch.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Choose a branching strategy for this repository'
                    Input = $arrowDown
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Choose a branching strategy for this repository'
                    Input = $enter
                }
            )
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
        },
        [pscustomobject]@{
            SceneName = 'azdo-dev-environment-selection'
            ExpectedText = 'UAT'
            CaptionLines = @(
                'For each branch, select the DEV'
                'environment (optional) and its deployment targets.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Choose a branching strategy for this repository'
                    Input = $arrowDown
                },
                [pscustomobject]@{
                    WaitForText = 'Choose a branching strategy for this repository'
                    Input = $enter
                },
                [pscustomobject]@{
                    WaitForText = 'Enable DEV environment - Not enabled'
                    Input = $enter
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Enable DEV environment (recommended)'
                    Input = $enter
                },
                [pscustomobject]@{
                    WaitForText = 'Enable DEV environment - Enabled'
                    Input = "$arrowDown$enter"
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = "Select the DEV environment for branch 'main'"
                    Input = $enter
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Dataverse environment - Contoso Development'
                    Input = "$arrowDown$arrowDown$arrowDown$enter"
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Credentials - WIF - Example deployment credential'
                    Input = "$arrowDown$arrowDown$arrowDown$arrowDown$enter"
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Service account - automation@example.invalid'
                    Input = $enter
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = "Select a deployment environment for branch 'main'"
                    Input = $enter
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Enable DEV environment - Not enabled'
                    Input = $enter
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Enable DEV environment (recommended)'
                    Input = $enter
                },
                [pscustomobject]@{
                    WaitForText = 'Enable DEV environment - Enabled'
                    Input = "$arrowDown$enter"
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = "Select the DEV environment for branch 'develop'"
                    Input = $enter
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Dataverse environment - Contoso Development'
                    Input = "$arrowDown$arrowDown$arrowDown$enter"
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Credentials - WIF - Example deployment credential'
                    Input = "$arrowDown$arrowDown$arrowDown$arrowDown$enter"
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Service account - automation@example.invalid'
                    Input = $enter
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = "Select a deployment environment for branch 'develop'"
                    Input = $arrowDown
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = "Select a deployment environment for branch 'develop'"
                    Input = $enter
                }
            )
            CaptureInitialFrame = $false
            CaptureFinalFrame = $true
        },
        [pscustomobject]@{
            SceneName = 'azdo-deployment-short-name'
            ExpectedText = 'Enter a short name for this environment >'
            CaptionLines = @(
                'Give each deployment environment a concise short name.'
                'test, uat, prod etc.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Enter a short name for this environment >'
                    Input = 'TEST'
                }
            )
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
        },
        [pscustomobject]@{
            SceneName = 'branch-mapping'
            ExpectedText = 'develop'
            CaptionLines = @(
                'Map each branch to the environments it can deploy to.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Configure deployment branch mappings'
                    Input = $arrowDown
                },
                [pscustomobject]@{
                    WaitForText = 'Configure deployment branch mappings'
                    Input = $enter
                }
            )
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
        },
        [pscustomobject]@{
            SceneName = 'azdo-authentication-type'
            ExpectedText = 'AuthType'
            CaptionLines = @(
                'Choose authentication type for each environment.'
                'Workload identity federation avoids secrets.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Select Service Principal credentials'
                    Input = $enter
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Select authentication type for the new service connection'
                    Input = $enter
                }
            )
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
            HasPromptHelp = $false
        },
        [pscustomobject]@{
            SceneName = 'azdo-setup-change-review'
            ExpectedText = 'Up/Down=scroll'
            CaptionLines = @(
                'Preview the generated file changes'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Modified: alm-config.psd1'
                    Input = $arrowDown
                    CaptureAfter = $true
                },
                [pscustomobject]@{
                    WaitForText = 'Modified: pipelines/BUILD.yml'
                    Input = $enter
                }
            )
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
            HasPromptHelp = $false
        },
        [pscustomobject]@{
            SceneName = 'azdo-apply-changes'
            ExpectedText = 'Azure DevOps ALM4Dataverse setup menu'
            CaptionLines = @(
                'Apply the changes when ready.'
            )
            Interactions = @(
                [pscustomobject]@{
                    WaitForText = 'Apply changes - Ready'
                    Input = $enter
                }
            )
            CaptureInitialFrame = $true
            CaptureFinalFrame = $false
            HasPromptHelp = $false
        },
        [pscustomobject]@{
            SceneName = 'azdo-manual-instructions'
            ExpectedText = 'Grant admin consent'
            CaptionLines = @(
                'Create the app manually with in-console instructions,'
                'then paste the application (client) ID.'
            )
            Interactions = @()
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
        },
        [pscustomobject]@{
            SceneName = 'validation-missing-credentials'
            ExpectedText = 'no usable client secret or federated identity credential'
            CaptionLines = @(
                'Existing apps are validated with details of any problems.'
                'Continue, recheck, or enter a different application ID.'
            )
            Interactions = @()
            CaptureInitialFrame = $true
            CaptureFinalFrame = $true
        },
        [pscustomobject]@{
            SceneName = 'github-menu-existing-repository'
            ExpectedText = 'Deployment: PROD -'
            CaptionLines = @(
                'Available for both Azure DevOps and GitHub Actions!'
            )
            Interactions = @()
            CaptureInitialFrame = $false
            CaptureFinalFrame = $true
        }
    )
}

function Test-CaptureWalkthroughEnabled {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][string]$SceneName,
        [Parameter()][switch]$SkipAnimation
    )

    return [string]::IsNullOrWhiteSpace($SceneName) -and -not $SkipAnimation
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
        [Parameter()][string]$AuthType
    )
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
        DeploymentEnvironments = @($productionEnvironment)
    }
    [pscustomobject]@{
        BranchName = 'develop'
        DevEnvironmentConfiguration = $developBranchDevEnvironment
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
    # and ownership so the walkthrough can finish the detail menu after picking Dataverse.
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
        -HelpDocRelativePath $(if ($provider -eq 'github') { 'docs/setup/automated-setup.md' } else { 'docs/setup/automated-setup.md' }) `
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
        default { 'GitHub' }
    }
    $captureWebHost = Initialize-SetupWebHost `
        -Provider $captureWebProvider `
        -ProductVersion $script:ALM4DataverseVersion `
        -Title $(if ($captureWebProvider -eq 'Azure DevOps') { 'Azure DevOps setup' } else { 'GitHub Actions setup' }) `
        -Reference $script:ALM4DataverseRef `
        -DefaultHelpDocRelativePath $script:SetupDefaultHelpDocRelativePath `
        -NoBrowser
    if (-not [string]::IsNullOrWhiteSpace($captureSection)) {
        Write-Section -Message $captureSection
    }
    Publish-SetupWebIdentity -ProductVersion $script:ALM4DataverseVersion -Reference $script:ALM4DataverseRef
    [Console]::Out.WriteLine("CAPTURE-WEB-URL:$($captureWebHost.Url)")
    [Console]::Out.Flush()
}

function Invoke-CaptureDataPrompt {
    param([Parameter(Mandatory)][scriptblock]$Action)

    $dataPromptSteps = @(
        [pscustomobject]@{
            Name = 'Configure data'
            Summary = '1 entry: contoso_setting -> data/contoso_setting'
            IsComplete = $true
            Action = $Action
        }
    )
    Invoke-SetupWizard `
        -Title 'GitHub Actions ALM4Dataverse setup' `
        -Steps $dataPromptSteps `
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

switch ($scene) {
    'setup-mode-choice' {
        Select-FromMenu `
            -Title 'New or existing repository' `
            -ShowProductBrand `
            -Items @('Set up a new application repository', 'Configure an existing repository') `
            -PromptGuidanceLines @(
                'Choose whether this run should create a new application repository or configure one that already exists.'
                ) `
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef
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
            -PromptGuidanceDocRelativePath 'docs/config/azdo-environment-service-connection.md' `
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
                "The repository differs from the ALM4Dataverse ref 'stable'.",
                'Rebase preserves local commits, reset force-aligns to the upstream ref, and leave keeps the current history.',
                'The selected update runs now so the preview uses the updated template source.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md' `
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
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md' `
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
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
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
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'github-shared-workflow-repository' {
        Select-FromMenu `
            -Title 'Select shared workflow repository' `
            -Items @(
                'Create a new repository'
                'Use existing fork: example-org/ALM4Dataverse'
                'Use existing repository: example-org/alm-templates'
            ) `
            -PromptGuidanceLines @(
                'Choose or create a repository that will host the reusable ALM4Dataverse workflow templates.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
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
        Invoke-SetupWizard `
            -Title 'Azure DevOps ALM4Dataverse setup' `
            -Steps $completedSteps `
            -PreviewAction {} `
            -ApplyAction {} | Out-Null
    }
    'github-apply-warnings' {
        Confirm-SetupWizardApplyWarning `
            -Warning @(
                "Deployment app 'Example deployment app' is used by environments TEST and PROD. Best practice is a different deployment app for each environment.",
                "Service account 'service@example.com' is used by environments TEST and PROD. Best practice is a different service account for each environment."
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
                Summary = 'PAC CLI: shared default; Node.js: shared default; Modules: shared defaults; NuGet: shared defaults; OIDC subjects: immutable; Version 1.0; export parallel (max 2/4); build parallel (max 2, collision guard on); import timeout 10800s'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
        )
        Invoke-SetupWizard `
            -Title 'GitHub Actions ALM4Dataverse setup' `
            -Steps $completedSteps `
            -PreviewAction {} `
            -ApplyAction {} | Out-Null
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
            -PromptGuidanceDocRelativePath 'docs/config/alm-config.md' `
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
            -PromptGuidanceDocRelativePath 'docs/config/alm-config.md' `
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
            -PromptGuidanceDocRelativePath 'docs/config/alm-config.md' `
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
            -PromptGuidanceDocRelativePath 'docs/config/alm-config.md' `
            -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'solutions-configuration' {
        $configurationSceneData = Get-CaptureSolutionSceneData
        Select-OrderedSolution `
            -AvailableSolutions @($configurationSceneData.Solutions) `
            -InitiallySelectedSolutions @($configurationSceneData.Solutions[0], $configurationSceneData.Solutions[1]) `
            -SolutionSettings $configurationSceneData.Settings `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository') `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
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
        Invoke-SetupWizard `
            -Title 'GitHub Actions ALM4Dataverse setup' `
            -Steps $solutionSteps `
            -PreviewAction {} `
            -ApplyAction {} | Out-Null
    }
    { $_ -in @('solution-actions-menu', 'solution-advanced-settings', 'solution-deploy-mode', 'solution-service-account-menu', 'solution-service-account', 'solution-code-app-paths-menu', 'solution-code-app-paths', 'solution-code-app-publish-method', 'solution-check-override', 'solution-checker-solution-menu') } {
        $solutionSceneData = Get-CaptureSolutionSceneData
        Select-OrderedSolution `
            -AvailableSolutions @($solutionSceneData.Solutions) `
            -InitiallySelectedSolutions @($solutionSceneData.Solutions) `
            -SolutionSettings $solutionSceneData.Settings `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository') `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-menu' {
        $solution = @{ name = 'ContosoApp'; mappings = @(@{ type = 'Folder'; source = 'webresources/contoso'; destination = 'WebResources\Contoso' }); codeApps = @('code-apps/portal') }
        $candidate = [pscustomobject]@{ Kind = 'Code App'; SolutionName = 'ContosoApp'; DisplayName = 'Customer Portal'; MatchTokens = @('Customer Portal') }
        Invoke-SetupComponentMappingEditor `
            -SolutionEntries @($solution) `
            -Candidates @($candidate) `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository') `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-main-menu' {
        $steps = @(
            [pscustomobject]@{ Name = 'Choose branches and environments'; Summary = 'main'; IsComplete = $true; Action = {} }
            [pscustomobject]@{ Name = 'Configure solutions'; Summary = '1 solution: ContosoApp'; IsComplete = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configure plug-ins, Code Apps and web resources'
                Summary = '1 unmapped: 1 code app'
                Warning = '1 suitable solution component is not mapped.'
                IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{ Name = 'Configure data'; Summary = 'Not configured'; Action = {} }
        )
        Invoke-SetupWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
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
        ) -PromptGuidanceDocRelativePath 'docs/config/alm-config.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-type' {
        Select-FromMenu -Title 'Mapping type for Web resource bundle' -Items @(
            'FileToFile - one source file to one solution file'
            'Folder - map a source folder'
            'FileToPath - map matching files into a solution folder'
        ) -PromptGuidanceDocRelativePath 'docs/config/alm-config.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-destination' {
        Read-TextWithDefault -Prompt 'Solution package destination' -DefaultValue 'WebResources\contoso_/portal' -PromptGuidanceLines @(
            'Use the path from the unpacked solution, relative to solutions/<name>.'
            'Folder mappings target a folder; FileToFile mappings target a file.'
        ) -PromptGuidanceDocRelativePath 'docs/config/alm-config.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-build-command' {
        Read-YesNo -Prompt 'Configure a BUILD command for this mapping?' -PromptGuidanceLines @(
            'The command runs before BUILD packs the solution.'
            'EXPORT never runs mapping build commands.'
        ) -PromptGuidanceDocRelativePath 'docs/config/alm-config.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-code-app-publish-method' {
        Select-FromMenu -Title "Publish method for Code App 'Customer Portal'" -Items @(
            'Patch the solution package before import (recommended)'
            'Use PAC code push after import'
        ) -PromptGuidanceDocRelativePath 'docs/config/alm-config.md' -PromptGuidanceRef $script:ALM4DataverseRef | Out-Null
    }
    'component-mapping-edit' {
        $solution = @{ name = 'ContosoApp'; mappings = @(@{ type = 'Folder'; source = 'webresources/contoso'; destination = 'WebResources\Contoso' }); codeApps = @() }
        Invoke-SetupComponentMappingEditor `
            -SolutionEntries @($solution) `
            -Candidates @() `
            -RepositoryRoot (Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-repository') `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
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
            -HelpDocRelativePath 'docs/config/alm-config.md' `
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
        Invoke-SetupWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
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
            -HelpDocRelativePath 'docs/config/alm-config.md' `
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
        if ($captureMode -eq 'Web') { Invoke-CaptureDataPrompt $action } else { & $action }
    }
    { $_ -in @('assets-and-hooks-menu', 'assets-and-hooks-editor', 'assets-and-hooks-asset-source', 'assets-and-hooks-hook-stage') } {
        $captureAssetRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'alm4dataverse-capture-assets'
        New-Item -ItemType Directory -Path (Join-Path $captureAssetRoot 'scripts') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $captureAssetRoot 'scripts/postDeploy.ps1') -Value 'param($Context)'
        Set-Content -LiteralPath (Join-Path $captureAssetRoot 'scripts/preDeploy.ps1') -Value 'param($Context)'
        $captureAssetConfiguration = [pscustomobject]@{
            Assets = @('scripts')
            Hooks  = [ordered]@{ postDeploy = @('scripts/postDeploy.ps1', 'scripts/preDeploy.ps1') }
        }
    }
    'assets-and-hooks-menu' {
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
        Invoke-SetupWizard -Title 'GitHub Actions ALM4Dataverse setup' -Steps $steps -PreviewAction {} -ApplyAction {} | Out-Null
    }
    'assets-and-hooks-editor' {
        Invoke-SetupDeploymentAssetAndHookEditor `
            -RepositoryRoot $captureAssetRoot `
            -Configuration $captureAssetConfiguration `
            -HelpDocRelativePath 'docs/setup/assets-and-hooks.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'assets-and-hooks-asset-source' {
        Read-SetupDeploymentRepositoryPath `
            -RepositoryRoot $captureAssetRoot `
            -Title 'Choose an asset file or folder' `
            -HelpDocRelativePath 'docs/setup/assets-and-hooks.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    'assets-and-hooks-hook-stage' {
        Invoke-SetupDeploymentHookStageMenu `
            -Stage 'postDeploy' `
            -RepositoryRoot $captureAssetRoot `
            -Configuration $captureAssetConfiguration `
            -HelpDocRelativePath 'docs/setup/assets-and-hooks.md' `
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
    'data-entry-deletion' {
        $action = {
            Read-SetupDataDeletionMode `
                -ExistingEntry @{ tableName = 'contoso_setting'; onDelete = 'delete' } `
                -Name 'contoso_setting' `
                -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') { Invoke-CaptureDataPrompt $action } else { & $action }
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
        if ($captureMode -eq 'Web') { Invoke-CaptureDataPrompt $action } else { & $action }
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
        if ($captureMode -eq 'Web') { Invoke-CaptureDataPrompt $action } else { & $action }
    }
    'data-entry-text' {
        $action = {
            Read-SetupDataEntryText `
                -Entry @{ tableName = 'contoso_setting'; idProperties = @('contoso_name') } `
                -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                -HelpRef $script:ALM4DataverseRef | Out-Null
        }
        if ($captureMode -eq 'Web') { Invoke-CaptureDataPrompt $action } else { & $action }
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
        if ($captureMode -eq 'Web') { Invoke-CaptureDataPrompt $action } else { & $action }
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
            Invoke-SetupWizard `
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
                Name = 'GitHub OIDC subject format'
                Summary = 'Legacy subjects'
                IsComplete = $true
IsOptional = $true
                Action = {}
            }
            [pscustomobject]@{
                Name = 'PAC CLI version'
                Summary = 'Shared default (2.16.1)'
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
            New-SetupBuildExportTuningWizardStep -Scope Version -Name 'Version base and branch overrides' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Export -Name 'Export concurrency' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Build -Name 'Build concurrency and version collision guard' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Import -Name 'Import timeout' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
        )
        Invoke-SetupWizard `
            -Title 'Advanced GitHub settings' `
            -Steps $advancedSteps `
            -ApplyAction { return $true } `
            -ApplyActionName 'Back to setup' `
            -ReturnToCaller `
            -HelpDocRelativePath 'docs/config/github-secrets.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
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
                Name = 'PAC CLI version'
                Summary = 'Shared default (2.16.1)'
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
            New-SetupBuildExportTuningWizardStep -Scope Version -Name 'Version base and branch overrides' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Export -Name 'Export concurrency' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Build -Name 'Build concurrency and version collision guard' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
            New-SetupBuildExportTuningWizardStep -Scope Import -Name 'Import timeout' -WizardState $tuningState -HelpRef $script:ALM4DataverseRef
        )
        Invoke-SetupWizard `
            -Title 'Advanced Azure DevOps settings' `
            -Steps $advancedSteps `
            -ApplyAction { return $true } `
            -ApplyActionName 'Back to setup' `
            -ReturnToCaller `
            -HelpDocRelativePath 'docs/setup/automated-setup.md' `
            -HelpRef $script:ALM4DataverseRef | Out-Null
    }
    { $_ -in @('runtime-dependency-pac-cli', 'runtime-dependency-node', 'runtime-dependency-modules', 'runtime-dependency-nuget') } {
        $captureDependencyDefaults = [pscustomobject]@{
            IsAvailable        = $true
            PacCliVersion      = '2.16.1'
            NodeVersion        = '26'
            ScriptDependencies = [ordered]@{
                'Rnwood.Dataverse.Data.PowerShell' = '3.5.5'
                'Az.Accounts'                      = '5.5.0'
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
            Invoke-SetupWizard `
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
            Invoke-SetupWizard `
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
            -DocRelativePath 'docs/setup/automated-setup.md' `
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
                'Configure environment settings',
                'Configure plug-ins, Code Apps and web resources',
                'Configure data',
                'Configure assets and hooks',
                'Advanced'
            )
        }
        else {
            @(
                $branchStepName,
                'Configure solutions',
                'Configure environment settings',
                'Configure plug-ins, Code Apps and web resources',
                'Configure data',
                'Configure assets and hooks',
                'Advanced'
            )
        }
        $branchSummaries = if ($isExistingRepository) {
            @{
                'Configure solutions' = 'develop: Core, Sales'
                'Configure plug-ins, Code Apps and web resources' = '1 mapping'
                'Configure data' = '2 entries: categories, contoso_setting'
                'Configure assets and hooks' = '1 asset; 1 hook stage: postDeploy'
                'Advanced' = if ($isGitHubSetup) {
                    'PAC CLI: shared default; Node.js: shared default; Modules: shared defaults; NuGet: shared defaults; OIDC subjects: immutable; Version 1.0; export parallel (max 2/4); build parallel (max 2, collision guard on); import timeout 10800s'
                }
                else {
                    'PAC CLI: shared default; Node.js: shared default; Modules: shared defaults; NuGet: shared defaults; Version 1.0; export parallel (max 2/4); build parallel (max 2, collision guard on); import timeout 10800s'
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
        $sampleMappingSolutions = if ($isExistingRepository) {
            @(@{ name = 'Core'; mappings = @(@{ type = 'Folder'; source = 'webresources/core'; destination = 'WebResources/Core' }); codeApps = @() })
        }
        else {
            @($sampleSolutionData.Solutions)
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
                "Seed from 'stable' during setup"
            }
            Action = {}
            IsComplete = -not $isSharedRepositoryUnavailable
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
                elseif ($stepName -eq 'Configure solutions') {
                    Add-Member `
                        -InputObject $step `
                        -NotePropertyName 'SubItems' `
                        -NotePropertyValue @(Get-SetupSolutionMenuItems -SolutionData $sampleSolutionData)
                    Add-Member -InputObject $step -NotePropertyName 'IsOptional' -NotePropertyValue $true
                    if (-not $isExistingRepository) {
                        Add-Member -InputObject $step -NotePropertyName 'Warning' -NotePropertyValue 'Recommended: add at least one solution.'
                    }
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
        $setupSteps = @($sharedRepositoryStep, $sharedRepositoryVersionStep) + @($strategyStep | Where-Object { $null -ne $_ }) + @($publicationStep) + $branchSteps
        Invoke-SetupWizard `
            -Title $setupTitle `
            -Steps $setupSteps `
            -PreviewAction {} `
            -ApplyAction {} `
            -IsNewRepository:($scene -like '*new-repository')
    }
    { $_ -in @('github-setup-change-review', 'azdo-setup-change-review') } {
        # Build the review menu from the same file-change shape the real review uses so
        # selecting a file still opens its diff for the walkthrough capture.
        $isGitHubReview = $scene -eq 'github-setup-change-review'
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
        $reviewMenuItems = @($fileChanges | ForEach-Object { "$($_.Status): $($_.Path)" })
        $reviewMenuItems += 'Done reviewing'
        $selection = Select-FromMenu `
            -Title 'Review setup changes' `
            -Items $reviewMenuItems `
            -ActionItems @('Done reviewing') `
            -ActionSectionTitle '---' `
            -PromptGuidanceLines @(
                'Each file is listed with its add, modify, or delete status.'
                'Select a file to view its diff, then choose Done reviewing to return.'
            ) `
            -PromptGuidanceDocRelativePath $(if ($isGitHubReview) { 'docs/setup/automated-setup.md' } else { 'docs/setup/automated-setup.md' }) `
            -PromptGuidanceRef $script:ALM4DataverseRef
        if ($null -ne $selection -and $selection -ge 0 -and $selection -lt $fileChanges.Count) {
            Show-SetupSideBySideDiff -Title 'Repository file changes' -FileChanges @($fileChanges[$selection])
        }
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
            -Ref $script:ALM4DataverseRef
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
    'github-deployment-environment-selection' {
        Select-DataverseEnvironment -Prompt "Select a Dataverse environment for branch 'main'" -ExcludeUrl $developmentEnvironment.Url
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
            -HelpDocRelativePath 'docs/setup/automated-setup.md' `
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
            -InitialEnvironments @() `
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
            -PromptGuidanceDocRelativePath 'docs/config/alm-config.md' `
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

function Get-CaptureFfmpegExecutable {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $ffmpegCommand = Get-Command -Name 'ffmpeg' -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($null -eq $ffmpegCommand) {
        throw 'Full screenshot capture requires ffmpeg with drawtext and fontconfig support. Install ffmpeg or rerun with -SkipAnimation.'
    }

    return $ffmpegCommand.Source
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

        Write-Output "Installing Playwright $($script:CaptureWebPlaywrightVersion) for browser screenshots..."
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
        Write-Output 'Downloading the pinned Playwright Chromium build for browser screenshots...'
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

function Get-CaptureWalkthroughWebAction {
    <#
    .SYNOPSIS
        Translates one recorded scenario interaction into browser steps.
    .DESCRIPTION
        Console scenarios describe keystrokes. In the browser the same choice is a
        click on the matching option or button, typed text fills the prompt field, and
        a confirmation becomes a Yes or No button.
    .PARAMETER Interaction
        Walkthrough interaction with WaitForText and Input.
    .PARAMETER FramePattern
        Screenshot pattern written for every typed character.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Interaction,
        [Parameter(Mandatory)][AllowEmptyString()][string]$FramePattern
    )

    $inputText = [string]$Interaction.Input
    $target = [string]$Interaction.WaitForText
    if ($inputText -match '^(\x1b\[[A-D])*\r$') {
        return @([ordered]@{ clickText = $target })
    }

    if ($inputText -match '^[yY]$' -or $inputText -match '^[yY]\r$') {
        return @([ordered]@{ clickRole = 'button'; name = 'Yes'; exact = $true })
    }
    if ($inputText -match '^[nN]$' -or $inputText -match '^[nN]\r$') {
        return @([ordered]@{ clickRole = 'button'; name = 'No'; exact = $true })
    }

    if ($inputText.EndsWith("`r")) {
        $typedText = $inputText.Substring(0, $inputText.Length - 1)
        return @(
            [ordered]@{ typeText = $typedText; framePattern = $FramePattern }
            [ordered]@{ clickRole = 'button'; name = 'Continue'; exact = $true }
        )
    }

    return @([ordered]@{ typeText = $inputText; framePattern = $FramePattern })
}

function Invoke-CaptureWebWalkthrough {
    <#
    .SYNOPSIS
        Builds the README walkthrough GIF from the real browser setup.
    .DESCRIPTION
        Each walkthrough step captures the same browser screen its guide documents,
        including the clicks that reach a detail step, and the frames reuse the scene
        captions with the standard footer.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$FfmpegExecutable,
        [Parameter(Mandatory)][pscustomobject]$Runtime
    )

    $steps = @(Get-CaptureWalkthroughStep)
    $scenes = @(Get-CaptureScene)
    foreach ($step in $steps) {
        if ($null -eq ($scenes | Where-Object { $_.Name -eq $step.SceneName } | Select-Object -First 1)) {
            throw "Setup walkthrough references unknown screenshot scene '$($step.SceneName)'."
        }
    }

    $logoPath = Join-Path $RepositoryRoot 'logo.png'
    if (-not (Test-Path -LiteralPath $logoPath -PathType Leaf)) {
        throw "Setup walkthrough logo '$logoPath' was not found."
    }

    $fontFamilyName = Get-CaptureFontFamily
    $temporaryDirectory = Join-Path ([System.IO.Path]::GetTempPath()) (
        'alm4dataverse-setup-walkthrough-' + [guid]::NewGuid().ToString('N')
    )
    [System.IO.Directory]::CreateDirectory($temporaryDirectory) | Out-Null
    try {
        $frameNumber = 0
        $frameManifestLines = [System.Collections.Generic.List[string]]::new()
        $frameManifestLines.Add('ffconcat version 1.0')
        $introFramePath = Join-Path $temporaryDirectory ('frame-{0:D3}.png' -f $frameNumber)
        Invoke-CaptureWalkthroughFrame `
            -FfmpegExecutable $FfmpegExecutable `
            -FontFamilyName $fontFamilyName `
            -WorkingDirectory $temporaryDirectory `
            -OutputPath $introFramePath `
            -LogoPath $logoPath `
            -Title 'ALM4Dataverse  - automated setup' `
            -Subtitle 'the easiest way to get powerful ALM for Dataverse/D365/Power Platform set up in minutes'
        $frameManifestLines.Add("file '$([System.IO.Path]::GetFileName($introFramePath))'")
        $frameManifestLines.Add(
            [string]::Format(
                [System.Globalization.CultureInfo]::InvariantCulture,
                'duration {0:0.#########}',
                $script:CaptureWalkthroughDwellSeconds
            )
        )

        $stepNumber = 0
        foreach ($step in $steps) {
            $stepNumber++
            $scene = @($scenes | Where-Object { $_.Name -eq $step.SceneName })[0]
            $checkpointPath = Join-Path $temporaryDirectory ('checkpoint-{0:D3}.png' -f $stepNumber)
            $sceneWorkingDirectory = Join-Path $temporaryDirectory ('step-{0:D3}' -f $stepNumber)
            Invoke-CaptureWebScene `
                -Scene $scene `
                -RepositoryRoot $RepositoryRoot `
                -OutputPath $checkpointPath `
                -Runtime $Runtime `
                -WorkingDirectory $sceneWorkingDirectory

            $frameNumber++
            $framePath = Join-Path $temporaryDirectory ('frame-{0:D3}.png' -f $frameNumber)
            Invoke-CaptureWalkthroughFrame `
                -FfmpegExecutable $FfmpegExecutable `
                -FontFamilyName $fontFamilyName `
                -WorkingDirectory $temporaryDirectory `
                -OutputPath $framePath `
                -SourceImagePath $checkpointPath `
                -CaptionLines $step.CaptionLines
            $frameManifestLines.Add("file '$([System.IO.Path]::GetFileName($framePath))'")
            $frameManifestLines.Add(
                [string]::Format(
                    [System.Globalization.CultureInfo]::InvariantCulture,
                    'duration {0:0.#########}',
                    $script:CaptureWalkthroughDwellSeconds
                )
            )
        }

        if ($frameNumber -lt 1) {
            throw 'No frames were captured for the setup walkthrough.'
        }
        $lastFramePath = Join-Path $temporaryDirectory ('frame-{0:D3}.png' -f $frameNumber)
        $frameManifestLines.Add("file '$([System.IO.Path]::GetFileName($lastFramePath))'")
        [System.IO.File]::WriteAllLines(
            (Join-Path $temporaryDirectory 'walkthrough-frames.ffconcat'),
            $frameManifestLines,
            [System.Text.UTF8Encoding]::new($false)
        )

        $temporaryGifPath = Join-Path $temporaryDirectory 'setup-walkthrough.gif'
        $paletteFilter = '[0:v]fps={0},split[palette_source][frame_source];[palette_source]palettegen=stats_mode=diff[palette];[frame_source][palette]paletteuse=dither=bayer:bayer_scale=3[gif]' -f `
            $script:CaptureWalkthroughOutputFrameRate
        Invoke-CaptureProcess `
            -ExecutablePath $FfmpegExecutable `
            -Arguments @(
                '-hide_banner', '-loglevel', 'error', '-y',
                '-f', 'concat',
                '-safe', '0',
                '-i', 'walkthrough-frames.ffconcat',
                '-filter_complex', $paletteFilter,
                '-map', '[gif]',
                '-loop', '0',
                $temporaryGifPath
            ) `
            -WorkingDirectory $temporaryDirectory `
            -Operation 'setup walkthrough GIF encoding'

        $temporaryGif = Get-Item -LiteralPath $temporaryGifPath -ErrorAction Stop
        if ($temporaryGif.Length -le 0) {
            throw 'FFmpeg created an empty setup walkthrough GIF.'
        }

        $outputPath = Join-Path $RepositoryRoot $script:CaptureWalkthroughRelativePath
        Move-Item -LiteralPath $temporaryGifPath -Destination $outputPath -Force
        $relativeOutputPath = [System.IO.Path]::GetRelativePath($RepositoryRoot, $outputPath).Replace('\', '/')
        Write-Output "Captured $relativeOutputPath."
    }
    finally {
        if (Test-Path -LiteralPath $temporaryDirectory -PathType Container) {
            try {
                Remove-Item -LiteralPath $temporaryDirectory -Recurse -Force -ErrorAction Stop
            }
            catch {
                Write-Warning "Could not remove temporary walkthrough files from '$temporaryDirectory': $($_.Exception.Message)"
            }
        }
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
            -Version '0.4.5' `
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

    if ($PSCmdlet.ParameterSetName -eq 'Scene') {
        $ptyOptions.Command = Get-CapturePowerShellExecutable
        # A local name is required: $Arguments is a typed [string[]] parameter, so a
        # case-variant assignment would coerce the list to a fixed-size array.
        $sceneArguments = [System.Collections.Generic.List[string]]::new()
        [void]$sceneArguments.Add('-NoLogo')
        [void]$sceneArguments.Add('-NoProfile')
        [void]$sceneArguments.Add('-Command')
        # Provider variants share the source scene body but render their own header.
        $sceneBodyName = if ($Scene.PSObject.Properties['BodyName']) { [string]$Scene.BodyName } else { $Scene.Name }
        [void]$sceneArguments.Add((Get-CaptureHarness -RepositoryRoot $RepositoryRoot -Provider $Scene.Provider -SceneName $sceneBodyName))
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

function Invoke-CaptureWalkthroughFrame {
    [CmdletBinding(DefaultParameterSetName = 'Scene')]
    param(
        [Parameter(Mandatory)][string]$FfmpegExecutable,
        [Parameter(Mandatory)][string]$FontFamilyName,
        [Parameter(Mandatory)][string]$WorkingDirectory,
        [Parameter(Mandatory)][string]$OutputPath,
        [Parameter(Mandatory, ParameterSetName = 'Intro')][string]$LogoPath,
        [Parameter(Mandatory, ParameterSetName = 'Intro')][string]$Title,
        [Parameter(Mandatory, ParameterSetName = 'Intro')][string]$Subtitle,
        [Parameter(Mandatory, ParameterSetName = 'Scene')][string]$SourceImagePath,
        [Parameter(Mandatory, ParameterSetName = 'Scene')][ValidateNotNullOrEmpty()][string[]]$CaptionLines
    )

    if ($PSCmdlet.ParameterSetName -eq 'Intro') {
        $titlePath = Join-Path $WorkingDirectory 'walkthrough-title.txt'
        $subtitlePath = Join-Path $WorkingDirectory 'walkthrough-subtitle.txt'
        $utf8WithoutBom = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllText($titlePath, $Title, $utf8WithoutBom)
        [System.IO.File]::WriteAllText($subtitlePath, $Subtitle, $utf8WithoutBom)

        $backgroundInput = 'color=c=0xffffff:s={0}x{1}:r=1' -f `
            $script:CaptureWalkthroughWidth, $script:CaptureWalkthroughHeight
        $filter = "[1:v]scale=760:-1[logo];[0:v][logo]overlay=(W-w)/2:240,drawbox=x=390:y=470:w=420:h=4:color=0x2ea96b:t=fill,drawtext=font='$FontFamilyName':textfile='walkthrough-title.txt':fontcolor=0x101820:fontsize=38:x=(w-text_w)/2:y=520,drawtext=font='$FontFamilyName':textfile='walkthrough-subtitle.txt':fontcolor=0x4b5563:fontsize=18:x=(w-text_w)/2:y=580[intro]"
        $arguments = @(
            '-hide_banner', '-loglevel', 'error', '-y',
            '-f', 'lavfi', '-i', $backgroundInput,
            '-i', $LogoPath,
            '-filter_complex', $filter,
            '-map', '[intro]',
            '-frames:v', '1',
            '-update', '1',
            $OutputPath
        )
        $operation = 'setup walkthrough intro frame'
    }
    else {
        $captionPath = Join-Path $WorkingDirectory 'walkthrough-caption.txt'
        [System.IO.File]::WriteAllLines(
            $captionPath,
            $CaptionLines,
            [System.Text.UTF8Encoding]::new($false)
        )

        $paddingX = [int](($script:CaptureWalkthroughWidth - $script:CaptureWalkthroughContentWidth) / 2)
        $footerDividerY = $script:CaptureWalkthroughHeight - $script:CaptureWalkthroughFooterHeight
        $captionY = $script:CaptureWalkthroughContentHeight + 4
        $filter = 'scale={0}:{1}:force_original_aspect_ratio=decrease,pad={0}:{1}:(ow-iw)/2:(oh-ih)/2:color=0xffffff,pad={2}:{3}:{4}:0:color=0xffffff,drawbox=x=0:y={6}:w={2}:h={5}:color=0xffffff@0.85:t=fill,drawbox=x=0:y={6}:w={2}:h=5:color=0x2ea96b:t=fill,drawtext=font=''{7}'':textfile=''walkthrough-caption.txt'':fontcolor=0x101820:fontsize=26:x=(w-text_w)/2:y={8}:line_spacing=4' -f `
            $script:CaptureWalkthroughContentWidth,
            $script:CaptureWalkthroughContentHeight,
            $script:CaptureWalkthroughWidth,
            $script:CaptureWalkthroughHeight,
            $paddingX,
            $script:CaptureWalkthroughFooterHeight,
            $footerDividerY,
            $FontFamilyName,
            $captionY
        $arguments = @(
            '-hide_banner', '-loglevel', 'error', '-y',
            '-i', $SourceImagePath,
            '-vf', $filter,
            '-frames:v', '1',
            '-update', '1',
            $OutputPath
        )
        $operation = 'setup walkthrough scene frame'
    }

    Invoke-CaptureProcess `
        -ExecutablePath $FfmpegExecutable `
        -Arguments $arguments `
        -WorkingDirectory $WorkingDirectory `
        -Operation $operation
    if (-not (Test-Path -LiteralPath $OutputPath -PathType Leaf)) {
        throw "FFmpeg did not create the setup walkthrough frame '$OutputPath'."
    }
}

function Invoke-CaptureWalkthrough {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ScreenshotDirectory,
        [Parameter(Mandatory)][string]$FfmpegExecutable,
        [Parameter(Mandatory)][string]$FontFamilyName,
        [Parameter()][string]$ConPtyLibraryPath
    )

    $steps = @(Get-CaptureWalkthroughStep)
    $availableSceneNames = @(Get-CaptureScene | ForEach-Object Name)
    foreach ($step in $steps) {
        if ($step.SceneName -notin $availableSceneNames) {
            throw "Setup walkthrough references unknown screenshot scene '$($step.SceneName)'."
        }
    }

    $logoPath = Join-Path $RepositoryRoot 'logo.png'
    if (-not (Test-Path -LiteralPath $logoPath -PathType Leaf)) {
        throw "Setup walkthrough logo '$logoPath' was not found."
    }

    $temporaryDirectory = Join-Path ([System.IO.Path]::GetTempPath()) (
        'alm4dataverse-setup-walkthrough-' + [guid]::NewGuid().ToString('N')
    )
    [System.IO.Directory]::CreateDirectory($temporaryDirectory) | Out-Null
    try {
        $frameNumber = 0
        $frameManifestLines = [System.Collections.Generic.List[string]]::new()
        $frameManifestLines.Add('ffconcat version 1.0')
        $introFramePath = Join-Path $temporaryDirectory ('frame-{0:D3}.png' -f $frameNumber)
        Invoke-CaptureWalkthroughFrame `
            -FfmpegExecutable $FfmpegExecutable `
            -FontFamilyName $FontFamilyName `
            -WorkingDirectory $temporaryDirectory `
            -OutputPath $introFramePath `
            -LogoPath $logoPath `
            -Title 'ALM4Dataverse  - automated setup' `
            -Subtitle 'the easiest way to get powerful ALM for Dataverse/D365/Power Platform set up in minutes'
        $frameManifestLines.Add("file '$([System.IO.Path]::GetFileName($introFramePath))'")
        $frameManifestLines.Add(
            [string]::Format(
                [System.Globalization.CultureInfo]::InvariantCulture,
                'duration {0:0.#########}',
                $script:CaptureWalkthroughDwellSeconds
            )
        )

        $stepNumber = 0
        foreach ($step in $steps) {
            $stepNumber++
            $screenshotPath = Join-Path $ScreenshotDirectory "$($step.SceneName).png"
            if (-not (Test-Path -LiteralPath $screenshotPath -PathType Leaf)) {
                throw "Setup walkthrough screenshot '$screenshotPath' was not found. Run a full screenshot capture first."
            }

            $sceneDefinition = @(Resolve-CaptureScene -SceneName $step.SceneName)[0]
            $expectedText = if ($step.PSObject.Properties['ExpectedText']) {
                [string]$step.ExpectedText
            }
            else {
                [string]$sceneDefinition.ExpectedText
            }
            $interactions = if ($step.PSObject.Properties['Interactions']) {
                @($step.Interactions)
            }
            else {
                @($sceneDefinition.Interactions)
            }
            $captureInitialFrame = if ($step.PSObject.Properties['CaptureInitialFrame']) {
                [bool]$step.CaptureInitialFrame
            }
            else {
                $true
            }
            $captureFinalFrame = if ($step.PSObject.Properties['CaptureFinalFrame']) {
                [bool]$step.CaptureFinalFrame
            }
            else {
                $true
            }
            $hasPromptHelp = $true
            if ($sceneDefinition.PSObject.Properties['HasPromptHelp']) {
                $hasPromptHelp = [bool]$sceneDefinition.HasPromptHelp
            }
            if ($step.PSObject.Properties['HasPromptHelp']) {
                $hasPromptHelp = [bool]$step.HasPromptHelp
            }

            $walkthroughScene = [pscustomobject]@{
                Name = $sceneDefinition.Name
                Provider = $sceneDefinition.Provider
                ExpectedText = $expectedText
                Rows = $sceneDefinition.Rows
                Interactions = $interactions
                CaptureInitialFrame = $captureInitialFrame
                CaptureFinalFrame = $captureFinalFrame
                HasPromptHelp = $hasPromptHelp
            }
            $frameOutputDirectory = Join-Path $temporaryDirectory ('scene-{0:D3}' -f $stepNumber)
            $sceneOutputPath = Join-Path $temporaryDirectory ('scene-output-{0:D3}.png' -f $stepNumber)
            Invoke-CaptureScene `
                -Scene $walkthroughScene `
                -RepositoryRoot $RepositoryRoot `
                -OutputPath $sceneOutputPath `
                -FontFamilyName $FontFamilyName `
                -ConPtyLibraryPath $ConPtyLibraryPath `
                -FrameOutputDirectory $frameOutputDirectory

            $capturedFrames = @(
                Get-ChildItem -LiteralPath $frameOutputDirectory -Filter 'checkpoint-*.png' -File |
                    Sort-Object Name
            )
            if ($capturedFrames.Count -eq 0) {
                throw "No terminal checkpoints were captured for walkthrough scene '$($step.SceneName)'."
            }

            foreach ($capturedFrame in $capturedFrames) {
                $typingMarkerPath = [System.IO.Path]::ChangeExtension($capturedFrame.FullName, '.typing.txt')
                $isTypingFrame = Test-Path -LiteralPath $typingMarkerPath -PathType Leaf
                $frameDurationSeconds = if ($isTypingFrame) {
                    $script:CaptureWalkthroughTypingFrameDurationSeconds
                }
                else {
                    $script:CaptureWalkthroughDwellSeconds
                }

                $frameNumber++
                $framePath = Join-Path $temporaryDirectory ('frame-{0:D3}.png' -f $frameNumber)
                Invoke-CaptureWalkthroughFrame `
                    -FfmpegExecutable $FfmpegExecutable `
                    -FontFamilyName $FontFamilyName `
                    -WorkingDirectory $temporaryDirectory `
                    -OutputPath $framePath `
                    -SourceImagePath $capturedFrame.FullName `
                    -CaptionLines $step.CaptionLines
                $frameManifestLines.Add("file '$([System.IO.Path]::GetFileName($framePath))'")
                $frameManifestLines.Add(
                    [string]::Format(
                        [System.Globalization.CultureInfo]::InvariantCulture,
                        'duration {0:0.#########}',
                        $frameDurationSeconds
                    )
                )
            }
        }

        if ($frameNumber -lt 1) {
            throw 'No frames were captured for the setup walkthrough.'
        }
        $lastFramePath = Join-Path $temporaryDirectory ('frame-{0:D3}.png' -f $frameNumber)
        $frameManifestLines.Add("file '$([System.IO.Path]::GetFileName($lastFramePath))'")
        [System.IO.File]::WriteAllLines(
            (Join-Path $temporaryDirectory 'walkthrough-frames.ffconcat'),
            $frameManifestLines,
            [System.Text.UTF8Encoding]::new($false)
        )

        $temporaryGifPath = Join-Path $temporaryDirectory 'setup-walkthrough.gif'
        $paletteFilter = '[0:v]fps={0},split[palette_source][frame_source];[palette_source]palettegen=stats_mode=diff[palette];[frame_source][palette]paletteuse=dither=bayer:bayer_scale=3[gif]' -f `
            $script:CaptureWalkthroughOutputFrameRate
        $arguments = @(
            '-hide_banner', '-loglevel', 'error', '-y',
            '-f', 'concat',
            '-safe', '0',
            '-i', 'walkthrough-frames.ffconcat',
            '-filter_complex', $paletteFilter,
            '-map', '[gif]',
            '-loop', '0',
            $temporaryGifPath
        )
        Invoke-CaptureProcess `
            -ExecutablePath $FfmpegExecutable `
            -Arguments $arguments `
            -WorkingDirectory $temporaryDirectory `
            -Operation 'setup walkthrough GIF encoding'

        $temporaryGif = Get-Item -LiteralPath $temporaryGifPath -ErrorAction Stop
        if ($temporaryGif.Length -le 0) {
            throw 'FFmpeg created an empty setup walkthrough GIF.'
        }

        $outputPath = Join-Path $RepositoryRoot $script:CaptureWalkthroughRelativePath
        Move-Item -LiteralPath $temporaryGifPath -Destination $outputPath -Force
        $relativeOutputPath = [System.IO.Path]::GetRelativePath($RepositoryRoot, $outputPath).Replace('\', '/')
        Write-Output "Captured $relativeOutputPath."
    }
    finally {
        if (Test-Path -LiteralPath $temporaryDirectory -PathType Container) {
            try {
                Remove-Item -LiteralPath $temporaryDirectory -Recurse -Force -ErrorAction Stop
            }
            catch {
                Write-Warning "Could not remove temporary walkthrough files from '$temporaryDirectory': $($_.Exception.Message)"
            }
        }
    }
}

function Save-CaptureSceneFrame {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Capture,
        [Parameter(Mandatory)][pscustomobject]$Scene,
        [Parameter(Mandatory)][string]$OutputPath,
        [Parameter()][switch]$TypingFrame
    )

    Wait-ForTerminalText -Terminal $Capture.Terminal -ExpectedText 'ALM4Dataverse Setup -' | Out-Null
    if (-not ($Scene.PSObject.Properties['HasPromptHelp'] -and -not $Scene.HasPromptHelp)) {
        Wait-ForTerminalText -Terminal $Capture.Terminal -ExpectedText 'F1 for help' | Out-Null
    }
    Start-Sleep -Milliseconds 750
    Invoke-CaptureDispatcherQueue
    Invoke-CaptureRenderTick
    Invoke-CaptureDispatcherQueue
    Save-CaptureFrame -Window $Capture.Window -OutputPath $OutputPath
    if ($TypingFrame) {
        [System.IO.File]::WriteAllText(
            [System.IO.Path]::ChangeExtension($OutputPath, '.typing.txt'),
            'typing',
            [System.Text.UTF8Encoding]::new($false)
        )
    }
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
        [Parameter(Mandatory)][int]$LineHeight
    )

    $bitmapType = Get-CaptureType -TypeName 'Avalonia.Media.Imaging.Bitmap'
    $bitmap = [System.Activator]::CreateInstance($bitmapType, [object[]]@($SourcePath))
    $writeable = $null
    try {
        $width = [int]$bitmap.PixelSize.Width
        $sourceHeight = [int]$bitmap.PixelSize.Height
        $statusHeight = [Math]::Min($LineHeight, $sourceHeight)
        $contentBlockHeight = [Math]::Min($sourceHeight - $statusHeight, ($ContentRows + 2) * $LineHeight)
        if ($contentBlockHeight -le 0 -or $statusHeight -le 0) {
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
            -LineHeight $LineHeight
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
        [Parameter()][string]$FrameOutputDirectory,
        [Parameter()][int]$Height = 0,
        [Parameter()][switch]$MeasureContentRows
    )

    $capture = Open-CaptureTerminalWindow -Rows $Scene.Rows -FontFamilyName $FontFamilyName -Height $Height
    try {
        Connect-CaptureTerminal `
            -Terminal $capture.Terminal `
            -Scene $Scene `
            -RepositoryRoot $RepositoryRoot `
            -ConPtyLibraryPath $ConPtyLibraryPath

        $captureCheckpoints = -not [string]::IsNullOrWhiteSpace($FrameOutputDirectory)
        $captureInitialFrame = $true
        $captureFinalFrame = $true
        if ($Scene.PSObject.Properties['CaptureInitialFrame']) {
            $captureInitialFrame = [bool]$Scene.CaptureInitialFrame
        }
        if ($Scene.PSObject.Properties['CaptureFinalFrame']) {
            $captureFinalFrame = [bool]$Scene.CaptureFinalFrame
        }
        $interactions = @($Scene.Interactions)
        $checkpointNumber = 0
        if ($captureCheckpoints) {
            [System.IO.Directory]::CreateDirectory($FrameOutputDirectory) | Out-Null
            if ($interactions.Count -gt 0) {
                Wait-ForTerminalText -Terminal $capture.Terminal -ExpectedText $interactions[0].WaitForText | Out-Null
                if ($captureInitialFrame) {
                    $checkpointNumber++
                    Save-CaptureSceneFrame `
                        -Capture $capture `
                        -Scene $Scene `
                        -OutputPath (Join-Path $FrameOutputDirectory ('checkpoint-{0:D3}.png' -f $checkpointNumber))
                }
            }
        }

        for ($interactionIndex = 0; $interactionIndex -lt $interactions.Count; $interactionIndex++) {
            $interaction = $interactions[$interactionIndex]
            if (-not $captureCheckpoints -or $interactionIndex -gt 0) {
                Wait-ForTerminalText -Terminal $capture.Terminal -ExpectedText $interaction.WaitForText | Out-Null
            }
            # Let the prompt finish its redraw before sending navigation keys; a
            # key sent during the redraw can be dropped and change the selection.
            Start-Sleep -Milliseconds 250
            if ($captureCheckpoints) {
                $inputActions = @(Get-CaptureInputAction -InputText ([string]$interaction.Input))
                foreach ($inputAction in $inputActions) {
                    if (-not $capture.Terminal.SendText($inputAction.InputText)) {
                        throw "Could not send input to screenshot scene '$($Scene.Name)'."
                    }
                    if ($inputAction.IsTypingCharacter) {
                        Start-Sleep -Milliseconds 250
                        Invoke-CaptureDispatcherQueue
                        $checkpointNumber++
                        Save-CaptureSceneFrame `
                            -Capture $capture `
                            -Scene $Scene `
                            -OutputPath (Join-Path $FrameOutputDirectory ('checkpoint-{0:D3}.png' -f $checkpointNumber)) `
                            -TypingFrame
                    }
                }
            }
            elseif (-not $capture.Terminal.SendText($interaction.Input)) {
                throw "Could not send input to screenshot scene '$($Scene.Name)'."
            }

            if ($captureCheckpoints) {
                Start-Sleep -Milliseconds 150
                Invoke-CaptureDispatcherQueue
                $nextExpectedText = if ($interactionIndex -lt ($interactions.Count - 1)) {
                    $interactions[$interactionIndex + 1].WaitForText
                }
                else {
                    $Scene.ExpectedText
                }
                Wait-ForTerminalText -Terminal $capture.Terminal -ExpectedText $nextExpectedText | Out-Null
                if (
                    $interactionIndex -lt ($interactions.Count - 1) -and
                    $interaction.PSObject.Properties['CaptureAfter'] -and
                    $interaction.CaptureAfter
                ) {
                    $checkpointNumber++
                    Save-CaptureSceneFrame `
                        -Capture $capture `
                        -Scene $Scene `
                        -OutputPath (Join-Path $FrameOutputDirectory ('checkpoint-{0:D3}.png' -f $checkpointNumber))
                }
            }
        }

        Wait-ForTerminalText -Terminal $capture.Terminal -ExpectedText $Scene.ExpectedText | Out-Null
        if ($MeasureContentRows) {
            Start-Sleep -Milliseconds 750
            Invoke-CaptureDispatcherQueue
            Invoke-CaptureRenderTick
            Invoke-CaptureDispatcherQueue
            Save-CaptureFrame -Window $capture.Window -OutputPath $OutputPath
            return Get-CaptureConsoleContentRowCount -Lines @($capture.Terminal.ReadScreenText())
        }
        if ($captureCheckpoints -and $captureFinalFrame) {
            $checkpointNumber++
            Save-CaptureSceneFrame `
                -Capture $capture `
                -Scene $Scene `
                -OutputPath (Join-Path $FrameOutputDirectory ('checkpoint-{0:D3}.png' -f $checkpointNumber))
        }
        Save-CaptureSceneFrame -Capture $capture -Scene $Scene -OutputPath $OutputPath
    }
    finally {
        $capture.Terminal.Dispose()
        $capture.Window.Close()
        Invoke-CaptureDispatcherQueue
    }
}

function Invoke-CaptureScreenshotSet {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][pscustomobject[]]$Scenes,
        [Parameter(Mandatory)][string]$OutputDirectory,
        [Parameter()][string]$FfmpegExecutable,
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

        if (-not [string]::IsNullOrWhiteSpace($FfmpegExecutable)) {
            Invoke-CaptureWebWalkthrough `
                -RepositoryRoot $RepositoryRoot `
                -FfmpegExecutable $FfmpegExecutable `
                -Runtime $webRuntime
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

    if (-not [string]::IsNullOrWhiteSpace($FfmpegExecutable)) {
        Invoke-CaptureWalkthrough `
            -RepositoryRoot $RepositoryRoot `
            -ScreenshotDirectory $OutputDirectory `
            -FfmpegExecutable $FfmpegExecutable `
            -FontFamilyName $fontFamilyName `
            -ConPtyLibraryPath $runtime.ConPtyLibraryPath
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
$ffmpegExecutable = $null
if (Test-CaptureWalkthroughEnabled -SceneName $Scene -SkipAnimation:($SkipAnimation -or $FullHeight)) {
    $ffmpegExecutable = Get-CaptureFfmpegExecutable
}

Invoke-CaptureScreenshotSet `
    -RepositoryRoot $repositoryRoot `
    -Scenes $selectedScenes `
    -OutputDirectory $outputDirectory `
    -FfmpegExecutable $ffmpegExecutable `
    -Console:$Console `
    -FullHeight:$FullHeight `
    -LineHeight $script:CaptureTerminalLineHeight
