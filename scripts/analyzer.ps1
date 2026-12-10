function Invoke-EngineModuleScriptAnalyzer {
    <#
    .SYNOPSIS
        Runs the repository analyzer policy with command resolution limited to engine modules.
    .DESCRIPTION
        Rules that resolve command metadata, notably PSAvoidUsingCmdletAliases and
        PSShouldProcess, ask PowerShell about every command name they find. A name that
        no loaded module exports - every project-local function and test stub - makes
        PowerShell search each PSModulePath entry for a module that might export it.
        That search, not the rule logic, dominated a full-repository pass: about 147
        seconds with the caller's path and about 43 seconds with only $PSHOME/Modules.

        Limiting the path also makes findings reproducible, because they no longer
        depend on which modules a developer or CI runner happens to have installed.
        The validator and its policy tests share this function so both analyze the
        repository the same way. The caller's path is restored even when analysis
        throws, so a failure cannot change how later phases resolve modules.
    .PARAMETER Path
        Source file to analyze. The validator calls this once per tracked file so it
        can attribute every finding to its file, function and source text.
    .PARAMETER Settings
        PSScriptAnalyzer settings, normally the repository policy from
        scripts/powershell-validation.psd1.
    .OUTPUTS
        Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord, as
        returned by Invoke-ScriptAnalyzer.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][hashtable]$Settings
    )

    $savedModulePath = $env:PSModulePath
    $env:PSModulePath = Join-Path $PSHOME 'Modules'
    try {
        Invoke-ScriptAnalyzer -Path $Path -Settings $Settings
    }
    finally {
        $env:PSModulePath = $savedModulePath
    }
}
