function Get-AnalysisSharePointPnpImpact {
    <#
    .SYNOPSIS
        Inventories configured SharePoint PnP template files.
    .DESCRIPTION
        This inventory does not connect to SharePoint or compare templates with a
        live site. Every configured template is reported as not compared.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactsPath
    )

    $sets = @(Get-AlmSharePointPnpConfiguration -Config $Config -BaseDirectory $ArtifactsPath -RequireTemplates)
    if ($sets.Count -eq 0) {
        return [pscustomobject]@{
            Status          = 'NotConfigured'
            Sets            = @()
            UnsupportedItems = @()
        }
    }

    $setReports = [System.Collections.Generic.List[object]]::new()
    $unsupportedItems = [System.Collections.Generic.List[object]]::new()
    for ($index = 0; $index -lt $sets.Count; $index++) {
        $set = $sets[$index]
        $setPath = Join-Path $ArtifactsPath $set.Path
        $templates = @(
            Get-ChildItem -LiteralPath $setPath -Filter '*.xml' -File -ErrorAction Stop |
                Sort-Object Name |
                ForEach-Object {
                    $relativePath = Join-Path $set.Path $_.Name
                    $relativePath = $relativePath.Replace('\', '/')
                    [pscustomobject]@{
                        Name   = $_.Name
                        Path   = $relativePath
                        Status = 'NotCompared'
                        Reason = 'The report lists these template files but does not check the SharePoint site.'
                    }
                }
        )
        $setReports.Add([pscustomobject]@{
                Name      = $set.Name
                Path      = ([string]$set.Path).Replace('\', '/')
                Status    = 'NotCompared'
                Templates = $templates
            })
        foreach ($template in $templates) {
            $unsupportedItems.Add([pscustomobject]@{
                    Type       = 'SharePointPnPTemplate'
                    ConfigPath = "sharepointpnp.sets[$index]"
                    Name       = "$($set.Name)/$($template.Name)"
                    Status     = 'NotCompared'
                    Reason     = $template.Reason
                })
        }
    }

    [pscustomobject]@{
        Status           = 'NotCompared'
        Sets             = @($setReports.ToArray())
        UnsupportedItems = @($unsupportedItems.ToArray())
    }
}
