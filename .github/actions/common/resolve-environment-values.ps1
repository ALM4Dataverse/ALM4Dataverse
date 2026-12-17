<#
.SYNOPSIS
    Runs Resolve-AlmEnvironmentValues for a GitHub composite action step.
.DESCRIPTION
    Thin wrapper used by shared actions so the PowerShell live under pipelines/scripts
    stays shared with the Azure DevOps templates. The repository/config paths and
    environment name come from parameters supplied by the action step.
#>
[CmdletBinding()]
param(
    [Parameter()][string]$ConfigRoot = '.',
    [Parameter()][string]$RepositoryRoot = '',
    [Parameter()][AllowEmptyString()][string]$EnvironmentName = '',
    [Parameter()][AllowEmptyString()][string]$BranchName = '',
    [Parameter()][switch]$SkipVariables,
    [Parameter()][switch]$SkipSecrets
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../../pipelines/scripts/environment-values.ps1')
Resolve-AlmEnvironmentValues `
    -ConfigRoot $ConfigRoot `
    -RepositoryRoot $RepositoryRoot `
    -EnvironmentName $EnvironmentName `
    -BranchName $BranchName `
    -SkipVariables:$SkipVariables `
    -SkipSecrets:$SkipSecrets | Out-Null
