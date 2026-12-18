function Get-AlmCmrConnectionReferenceVariableName {
    <#
    .SYNOPSIS
        Builds the provider variable name for an app key's connection references.
    .DESCRIPTION
        Shared by setup and pipeline scripts so the variable name rules cannot drift.
        Characters outside letters, digits and underscores are replaced with underscores.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$AppKey)

    $keySegment = $AppKey -replace '[^A-Za-z0-9_]', '_'
    return "CMR_CONNECTION_REF_${keySegment}"
}

function ConvertFrom-AlmCmrConnectionReferenceMap {
    <#
    .SYNOPSIS
        Parses and validates one CMR_CONNECTION_REF_<app-key> JSON value.
    .DESCRIPTION
        Returns an object with Map and Issues. Errors never include supplied values.
        The caller decides whether to throw or collect findings.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$VariableName,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Text
    )

    $map = @{}
    $issues = [System.Collections.Generic.List[string]]::new()
    if ([string]::IsNullOrWhiteSpace($Text)) {
        return [pscustomobject]@{ Map = $map; Issues = @() }
    }
    try {
        $root = ConvertFrom-Json -InputObject $Text -AsHashtable -ErrorAction Stop
    }
    catch {
        $issues.Add("$VariableName is not valid JSON; supplied values were not logged.")
        return [pscustomobject]@{ Map = $map; Issues = @($issues.ToArray()) }
    }
    if ($root -isnot [System.Collections.IDictionary]) {
        $issues.Add("$VariableName must be a JSON object; supplied values were not logged.")
        return [pscustomobject]@{ Map = $map; Issues = @($issues.ToArray()) }
    }
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $root.GetEnumerator()) {
        $referenceName = ([string]$entry.Key).Trim()
        if ([string]::IsNullOrWhiteSpace($referenceName)) {
            $issues.Add("$VariableName contains an empty connection reference name.")
            continue
        }
        if (-not $seen.Add($referenceName)) {
            $issues.Add("$VariableName contains connection reference '$referenceName' more than once.")
            continue
        }
        if ($entry.Value -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$entry.Value)) {
            $issues.Add("$VariableName entry for reference '$referenceName' must be a non-empty target connection ID string.")
            continue
        }
        $map[$referenceName] = ([string]$entry.Value).Trim()
    }
    return [pscustomobject]@{ Map = $map; Issues = @($issues.ToArray()) }
}

function Test-AlmCmrRoleNameShape {
    <#
    .SYNOPSIS
        Checks the documented CMR role-name shape before live definition lookup.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Role)

    return (-not [string]::IsNullOrWhiteSpace($Role)) -and ($Role.Trim() -match '^(?:MicrosoftApp|Repository)[A-Za-z0-9]+$')
}
