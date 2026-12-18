#!/usr/bin/env pwsh
#Requires -Version 7.2

$modulePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Alm4Dataverse.Cli.psd1'
Import-Module $modulePath -Force
$launcherArguments = [string[]]@($args)
$result = Invoke-Alm4dCli -Arguments $launcherArguments
foreach ($line in @($result.Output)) {
    if ($null -ne $line) { Write-Output ([string]$line) }
}
if ($env:ALM4D_LAUNCHER_NO_EXIT -eq '1') { return $result.ExitCode }
exit $result.ExitCode
