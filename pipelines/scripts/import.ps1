<#
.SYNOPSIS
    Imports Dataverse solutions and other artifacts to dev environments from source control.
.DESCRIPTION
    This script first builds the latest version of artifacts based on the source directory.
    It then deploys the packed solutions to the connected Dataverse environment using the deploy script.
    For a repository with requiresDataverse = $false, both steps handle Dataverse-independent features (including CMR apps,
    SharePoint PnP templates and Fabric workspaces) and no Dataverse connection is required.

    This is used to "import" the latest source code changes into a Dataverse environment.
.PARAMETER SourceDirectory
    The root directory containing the solution folders and alm-config.psd1 file.
.PARAMETER ArtifactStagingDirectory
    The directory where the built artifacts will be placed.
.NOTES
    Requires installed build dependencies and a default Dataverse connection.
    Packs solutions and runs enabled solution checks before deployment, but skips
    the remote solution-version content claim because the unmanaged package is
    temporary and is deployed directly rather than published as a release artifact.
    Forces unmanaged imports, avoiding managed upgrade behavior, but still runs
    deployment hooks, process reassignment/activation and publishing. Package Deployer
    applies only to DEPLOY, so IMPORT also skips Package Deployer package generation
    and uses the script-based path even when usePackageDeployer is enabled.
.EXAMPLE
    .\pipelines\scripts\import.ps1 -SourceDirectory . -ArtifactStagingDirectory .\artifacts
#>
param(
    [Parameter(Mandatory=$true)]
    [string]$SourceDirectory,

    [Parameter(Mandatory=$true)]
    [string]$ArtifactStagingDirectory
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot 'common.ps1')

Write-AlmCiSection "Importing"

# Build and deploy use the same configuration. Dataverse-backed repositories
# import their solutions; otherwise they build and deploy Dataverse-independent features.
# Step 1: Build/pack the solutions
Start-AlmCiGroup "Step 1: Packing solutions"
$buildFailure = $null
try {
    & "$PSScriptRoot/build.ps1" `
        -SourceDirectory $SourceDirectory `
        -ArtifactStagingDirectory $ArtifactStagingDirectory `
        -SkipVersionCollisionGuard `
        -SkipPackageDeployer
    if (-not $?) { throw 'Build/pack step failed.' }
}
catch {
    $buildFailure = $_
}
finally {
    Stop-AlmCiGroup
}
if ($null -ne $buildFailure) {
    Write-AlmCiError "Build/pack step failed: $($buildFailure.Exception.Message)"
    throw $buildFailure
}

Start-AlmCiGroup "Step 2: Deploying"
$deployFailure = $null
try {
    # Deploy the packed solutions using the deploy script.
    & "$PSScriptRoot/deploy.ps1" `
        -ArtifactsPath "$ArtifactStagingDirectory" `
        -UseUnmanagedSolutions `
        -Operation IMPORT
    if (-not $?) { throw 'Deploy step failed.' }
}
catch {
    $deployFailure = $_
}
finally {
    Stop-AlmCiGroup
}
if ($null -ne $deployFailure) {
    Write-AlmCiError "Deploy step failed: $($deployFailure.Exception.Message)"
    throw $deployFailure
}
Write-AlmCiSection "Import completed successfully!"
