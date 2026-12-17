function Get-AnalysisFabricImpact {
    <#
    .SYNOPSIS
        Inventories configured Fabric workspace item folders without changing them.
    .DESCRIPTION
        Reads the candidate artifact using the same workspace configuration validation
        as BUILD and DEPLOY. Item folders and parameter files are listed, but this
        report does not connect to Fabric, deploy items, or compare workspace
        definitions with the live target. Every workspace is reported as not compared.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactsPath
    )

    $workspaces = @(Get-AlmFabricConfiguration -Config $Config -BaseDirectory $ArtifactsPath -RequirePaths -RequireParameterFiles)
    if ($workspaces.Count -eq 0) {
        return [pscustomobject]@{
            Status           = 'NotConfigured'
            Workspaces       = @()
            UnsupportedItems = @()
        }
    }

    $workspaceReports = [System.Collections.Generic.List[object]]::new()
    $unsupportedItems = [System.Collections.Generic.List[object]]::new()
    for ($index = 0; $index -lt $workspaces.Count; $index++) {
        $workspace = $workspaces[$index]
        $workspacePath = Join-Path $ArtifactsPath $workspace.Path
        $itemTypes = @($workspace.ItemTypes)
        $itemFolders = @(
            Get-ChildItem -LiteralPath $workspacePath -Directory -ErrorAction Stop |
                Where-Object { $_.Name -match '^.+\.[A-Za-z][A-Za-z0-9]*$' } |
                Sort-Object Name |
                ForEach-Object {
                    $folderType = ''
                    if ($_.Name -match '^.+\.(?<type>[A-Za-z][A-Za-z0-9]*)$') { $folderType = $Matches['type'] }
                    [pscustomobject]@{
                        Name   = $_.Name
                        Type   = $folderType
                        Path   = (Join-Path $workspace.Path $_.Name).Replace('\', '/')
                        Status = 'NotCompared'
                        Reason = 'The report lists this item folder but does not inspect or compare Fabric workspace definitions.'
                    }
                }
        )
        if ($itemTypes.Count -gt 0) {
            $itemFolders = @(
                $itemFolders | Where-Object {
                    $folderName = [string]$_.Name
                    @($itemTypes | Where-Object { $folderName -match ('^.+\.' + [regex]::Escape($_) + '$') }).Count -gt 0
                }
            )
        }
        $workspaceReports.Add([pscustomobject]@{
                Name          = $workspace.Name
                Path          = $workspace.Path
                ItemTypes     = $itemTypes
                ParameterFile = $workspace.ParameterFile
                Unpublish     = [bool]$workspace.Unpublish
                Status        = 'NotCompared'
                Reason        = 'Fabric workspace items are deployed outside Dataverse. The report lists packaged item folders but does not inspect the target workspace or compare item definitions.'
                Items         = $itemFolders
            })
        $unsupportedItems.Add([pscustomobject]@{
                Type       = 'FabricWorkspace'
                ConfigPath = "fabric.workspaces[$index]"
                Name       = "$($workspace.Name) ($($workspace.Path))"
                Status     = 'NotCompared'
                Reason     = 'Fabric workspace items are deployed outside Dataverse. The report lists packaged item folders but does not inspect the target workspace or compare item definitions.'
            })
    }

    [pscustomobject]@{
        Status           = 'NotCompared'
        Workspaces       = @($workspaceReports.ToArray())
        UnsupportedItems = @($unsupportedItems.ToArray())
    }
}
