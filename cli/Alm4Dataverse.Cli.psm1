#Requires -Version 7.2

Set-StrictMode -Version Latest

class Alm4dCliException : System.Exception {
    [int]$ExitCode
    [string]$Code
    [string]$Hint
    [object]$Details

    Alm4dCliException([int]$exitCode, [string]$code, [string]$message, [string]$hint = '', [object]$details = $null) : base($message) {
        $this.ExitCode = $exitCode
        $this.Code = $code
        $this.Hint = $hint
        $this.Details = $details
    }
}

$script:Alm4dCliRoot = $PSScriptRoot
$script:Alm4dRepoRoot = Split-Path -Parent $PSScriptRoot
$script:Alm4dVersion = '1.0.0'
$script:Alm4dOutputSchemaVersion = '1.0'
$script:Alm4dCommands = [System.Collections.Generic.List[object]]::new()

# Reuse the setup readers, writers, catalogs and validation helpers rather than
# maintaining a second implementation of the configuration rules.
. (Join-Path $script:Alm4dRepoRoot 'pipelines/scripts/common.ps1')
. (Join-Path $script:Alm4dRepoRoot 'setup/setup-common.ps1')

foreach ($file in @(
        'Private/00-Core.ps1',
        'Private/10-Targets.ps1',
        'Private/20-Config.ps1',
        'Private/30-Lifecycle.ps1',
        'Private/40-ConfigCommands.ps1',
        'Private/50-Operations.ps1',
        'Private/60-SharedUpdate.ps1',
        'Private/90-Registry.ps1'
    )) {
    . (Join-Path $PSScriptRoot $file)
}

if ($env:ALM4D_CLI_TESTING -eq '1') {
    # Tests mock the provider adapters in module scope. Exporting the prefixed
    # internal functions only under this opt-in keeps the production command surface
    # to the two entry points while allowing Pester module mocks to resolve them.
    $testFunctions = @(Get-ChildItem function: | Where-Object { $_.Name -like '*Alm4d*' } | ForEach-Object { $_.Name })
    Export-ModuleMember -Function $testFunctions
}
else {
    Export-ModuleMember -Function @('Invoke-Alm4dCli', 'Get-Alm4dCommandCatalog')
}
