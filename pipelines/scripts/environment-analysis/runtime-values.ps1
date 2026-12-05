function Get-AnalysisRuntimeLookupId {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowNull()][object]$Value)

    if ($null -eq $Value) { return $null }
    $idField = Get-AnalysisObjectValue -InputObject $Value -Name 'Id'
    if ($idField.Found) { return $idField.Value }
    return $Value
}

function Get-AnalysisRuntimeValueImpact {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Connection)

    $environmentVariables = @{}
    $connectionReferences = @{}
    foreach ($item in Get-ChildItem Env:) {
        if ($item.Name -match '^DataverseEnvVar_(?<Name>.+)$') { $environmentVariables[$Matches.Name] = [string]$item.Value }
        elseif ($item.Name -match '^DataverseConnRef_(?<Name>.+)$') { $connectionReferences[$Matches.Name] = [string]$item.Value }
    }
    $referencesJson = $env:DATAVERSE_CONNECTION_REFS
    if ([string]::IsNullOrWhiteSpace($referencesJson)) { $referencesJson = $env:DATAVERSE_CONN_REFS }
    if (-not [string]::IsNullOrWhiteSpace($referencesJson)) {
        try { $jsonReferences = ConvertFrom-Json -InputObject $referencesJson -AsHashtable -ErrorAction Stop }
        catch { throw 'DATAVERSE_CONNECTION_REFS is not valid JSON; supplied values were not logged.' }
        if ($jsonReferences -isnot [System.Collections.IDictionary]) { throw 'DATAVERSE_CONNECTION_REFS must be a JSON object; supplied values were not logged.' }
        foreach ($name in $jsonReferences.Keys) { $connectionReferences[[string]$name] = [string]$jsonReferences[$name] }
    }

    $operations = [System.Collections.Generic.List[object]]::new()
    if ($environmentVariables.Count -gt 0) {
        $definitions = @(Get-DataverseRecord -Connection $Connection -TableName 'environmentvariabledefinition' -Columns @('environmentvariabledefinitionid','schemaname','defaultvalue','type'))
        $values = @(Get-DataverseRecord -Connection $Connection -TableName 'environmentvariablevalue' -Columns @('environmentvariablevalueid','environmentvariabledefinitionid','schemaname','value'))
        foreach ($name in $environmentVariables.Keys) {
            $matchingDefinitions = @($definitions | Where-Object { [string]$_.schemaname -ieq [string]$name })
            $operation = ''; $reason = ''
            if ($matchingDefinitions.Count -ne 1) { $operation = 'Unassessed'; $reason = "Expected one target environment-variable definition; found $($matchingDefinitions.Count)." }
            else {
                $definition = $matchingDefinitions[0]
                $definitionId = Get-AnalysisRuntimeLookupId -Value $definition.environmentvariabledefinitionid
                $matchingValues = @($values | Where-Object {
                        [string](Get-AnalysisRuntimeLookupId -Value $_.environmentvariabledefinitionid) -ieq [string]$definitionId
                    })
                if ($matchingValues.Count -gt 1) { $operation = 'Unassessed'; $reason = 'The target has more than one current value for this environment variable.' }
                else {
                    $current = if ($matchingValues.Count -eq 1 -and $null -ne $matchingValues[0].value) { [string]$matchingValues[0].value } else { [string]$definition.defaultvalue }
                    if ($current -cne [string]$environmentVariables[$name]) { $operation = 'Update'; $reason = 'The proposed value differs from the current environment value.' }
                }
            }
            if ($operation) { $operations.Add([pscustomobject]@{ Type='EnvironmentVariable'; Name=[string]$name; Operation=$operation; ValuesOmitted=$true; Reason=$reason }) }
        }
    }
    if ($connectionReferences.Count -gt 0) {
        $targets = @(Get-DataverseRecord -Connection $Connection -TableName 'connectionreference' -Columns @('connectionreferenceid','connectionreferencelogicalname','connectionid','connectorid'))
        foreach ($name in $connectionReferences.Keys) {
            $matchingReferences = @($targets | Where-Object { [string]$_.connectionreferencelogicalname -ieq [string]$name })
            $operation = ''; $reason = ''
            if ($matchingReferences.Count -ne 1) { $operation = 'Unassessed'; $reason = "Expected one target connection reference; found $($matchingReferences.Count)." }
            else {
                $currentConnectionId = Get-AnalysisRuntimeLookupId -Value $matchingReferences[0].connectionid
                if ([string]$currentConnectionId -cne [string]$connectionReferences[$name]) {
                    $operation = 'Update'
                    $reason = 'The supplied connection reference differs from the current environment connection.'
                }
            }
            if ($operation) { $operations.Add([pscustomobject]@{ Type='ConnectionReference'; Name=[string]$name; Operation=$operation; ValuesOmitted=$true; Reason=$reason }) }
        }
    }
    $candidateCount = $environmentVariables.Count + $connectionReferences.Count
    [pscustomobject]@{
        Status = if ($candidateCount -eq 0) { 'NotConfigured' } elseif (@($operations | Where-Object Operation -eq 'Unassessed').Count -gt 0) { 'PartiallyAssessed' } else { 'Assessed' }
        Operations = @($operations.ToArray())
        UnsupportedItems = @(
            foreach ($operation in $operations | Where-Object Operation -eq 'Unassessed') {
                [pscustomobject]@{ Type=[string]$operation.Type; ConfigPath="runtime.$($operation.Type).$($operation.Name)"; Name=[string]$operation.Name; Reason=[string]$operation.Reason }
            }
        )
    }
}
