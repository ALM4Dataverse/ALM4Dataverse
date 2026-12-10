if (-not ('AlmTestRealCommand' -as [type])) {
    Add-Type -TypeDefinition @'
public static class AlmTestRealCommand
{
    // CommandInfo per command name, captured before the test suite mocks it.
    public static readonly System.Collections.Generic.Dictionary<string, object> Captured = new System.Collections.Generic.Dictionary<string, object>();
}
'@
}

function Get-PesterRealCommand {
    <#
    .SYNOPSIS
        Returns the real implementation of a command for a mock to delegate to.
    .DESCRIPTION
        Pester 6 fails a mock whose parameter filters all decline a call instead of calling
        the original command, and a module-qualified call inside a mock body now reaches
        that mock again and recurses. Capture the command before the first mock for it is
        defined, then delegate the calls a scenario does not simulate.

        The capture lives in a process-wide static because a mock body runs in the scope of
        its caller. Production scripts are invoked with '&', which gives them their own
        script scope, so a '$script:' capture made by the test file is not visible there and
        a '$global:' one is rejected by PSAvoidGlobalVars.
    .PARAMETER Name
        Command name to capture, for example 'Test-Path' or 'Set-Content'.
    .OUTPUTS
        System.Management.Automation.CommandInfo for the real command.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name
    )

    if (-not [AlmTestRealCommand]::Captured.ContainsKey($Name)) {
        [AlmTestRealCommand]::Captured[$Name] = Microsoft.PowerShell.Core\Get-Command -Name $Name -CommandType Cmdlet
    }
    [AlmTestRealCommand]::Captured[$Name]
}

function Invoke-PesterRealCommand {
    <#
    .SYNOPSIS
        Runs the captured real command with the parameters of the current mock call.
    .DESCRIPTION
        Use inside a mock body as the catch-all behavior for the calls a test does not
        simulate, for example:
        'Mock Set-Content { Invoke-PesterRealCommand -Name Set-Content -Parameters $PesterBoundParameters }'.
        The parameters are passed explicitly because '$PesterBoundParameters' inside this
        function describes this call, not the mocked one.
    .PARAMETER Name
        Command name previously captured by Get-PesterRealCommand.
    .PARAMETER Parameters
        Bound parameters of the mocked call, normally '$PesterBoundParameters'.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][hashtable]$Parameters
    )

    & ([AlmTestRealCommand]::Captured[$Name]) @Parameters
}
