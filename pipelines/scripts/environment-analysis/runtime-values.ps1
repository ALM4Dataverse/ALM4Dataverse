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
    param(
        [Parameter(Mandatory)]$Connection,
        [Parameter()][AllowEmptyCollection()][object[]]$EnvironmentVariableDefinitions = @()
    )

    $environmentVariables = @{}
    foreach ($item in Get-ChildItem Env:) {
        if ($item.Name -match '^DataverseEnvVar_(?<Name>.+)$') {
            if ([string]::IsNullOrWhiteSpace([string]$item.Value)) { continue }
            $environmentVariables[$Matches.Name] = [string]$item.Value
        }
    }
    # Use the same resolver as DEPLOY so JSON-only and conflicting connection-reference
    # inputs produce the effective target values deployment will apply.
    $connectionReferences = Get-AlmConnectionReferenceMap

    $packageDefinitionsByName = @{}
    foreach ($packageDefinition in @($EnvironmentVariableDefinitions)) {
        if ($null -eq $packageDefinition) { continue }
        $metadata = Get-AlmEnvironmentVariableDefinitionMetadata -Definition $packageDefinition
        if (-not [string]::IsNullOrWhiteSpace($metadata.SchemaName) -and -not $packageDefinitionsByName.ContainsKey($metadata.SchemaName)) {
            $packageDefinitionsByName[$metadata.SchemaName] = $metadata
        }
    }
    $operations = [System.Collections.Generic.List[object]]::new()
    if ($environmentVariables.Count -gt 0 -or $packageDefinitionsByName.Count -gt 0) {
        $definitions = @(Get-DataverseRecord -Connection $Connection -TableName 'environmentvariabledefinition' -Columns @('environmentvariabledefinitionid','schemaname','defaultvalue','type','isrequired','hint','learnmoreurl','inputcontrolconfig'))
        $values = @(Get-DataverseRecord -Connection $Connection -TableName 'environmentvariablevalue' -Columns @('environmentvariablevalueid','environmentvariabledefinitionid','schemaname','value'))
        $reportedNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($name in @($environmentVariables.Keys | Sort-Object)) {
            [void]$reportedNames.Add([string]$name)
            $matchingDefinitions = @($definitions | Where-Object { [string]$_.schemaname -ieq [string]$name })
            $packageDefinition = if ($packageDefinitionsByName.ContainsKey([string]$name)) { $packageDefinitionsByName[[string]$name] } else { $null }
            $operation = ''; $reason = ''
            if ($matchingDefinitions.Count -gt 1) {
                $operation = 'Unassessed'; $reason = "Expected one target environment-variable definition; found $($matchingDefinitions.Count)."
            }
            elseif ($matchingDefinitions.Count -eq 0 -and $null -eq $packageDefinition) {
                $operation = 'Unassessed'; $reason = 'Expected one target environment-variable definition; found 0.'
            }
            elseif ($matchingDefinitions.Count -eq 0) {
                $validation = Test-AlmEnvironmentVariableValue -Definition $packageDefinition -Value ([string]$environmentVariables[$name]) -Name ([string]$name)
                if ($validation.Status -eq 'Invalid') {
                    $operation = 'Invalid'; $reason = "The proposed value is invalid: $($validation.Message)"
                }
                elseif ($validation.Status -eq 'Unassessable') {
                    $operation = 'Unassessed'; $reason = "The proposed value could not be validated: $($validation.Reason)"
                }
                else {
                    $operation = 'Unassessed'; $reason = 'Target environment-variable definition is not present yet; the solution will create it with this value.'
                }
            }
            else {
                $definition = $matchingDefinitions[0]
                $validationDefinition = if ($null -ne $packageDefinition) { $packageDefinition } else { Get-AlmEnvironmentVariableDefinitionMetadata -Definition $definition }
                $validation = Test-AlmEnvironmentVariableValue -Definition $validationDefinition -Value ([string]$environmentVariables[$name]) -Name ([string]$name)
                if ($validation.Status -eq 'Invalid') {
                    $operation = 'Invalid'; $reason = "The proposed value is invalid: $($validation.Message)"
                }
                elseif ($validation.Status -eq 'Unassessable') {
                    $operation = 'Unassessed'; $reason = "The proposed value could not be validated: $($validation.Reason)"
                }
                else {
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
            }
            if ($operation) { $operations.Add([pscustomobject]@{ Type='EnvironmentVariable'; Name=[string]$name; Operation=$operation; ValuesOmitted=$true; Reason=$reason }) }
        }
        foreach ($definitionName in @($packageDefinitionsByName.Keys | Sort-Object)) {
            $packageDefinition = $packageDefinitionsByName[$definitionName]
            if ($null -ne $packageDefinition.Config -and -not $packageDefinition.Config.IsValid -and -not $reportedNames.Contains($definitionName)) {
                [void]$reportedNames.Add($definitionName)
                $operations.Add([pscustomobject]@{
                        Type          = 'EnvironmentVariable'
                        Name          = [string]$definitionName
                        Operation     = 'Unassessed'
                        ValuesOmitted = $true
                        Reason        = "The environment-variable definition metadata could not be assessed: $($packageDefinition.Config.ParseError)"
                    })
            }
            if (-not $packageDefinition.IsRequired) { continue }
            if (-not [string]::IsNullOrWhiteSpace($packageDefinition.DefaultValue)) { continue }
            if (($environmentVariables.ContainsKey($definitionName) -and -not [string]::IsNullOrWhiteSpace([string]$environmentVariables[$definitionName])) -or -not $reportedNames.Add($definitionName)) { continue }
            $operations.Add([pscustomobject]@{
                    Type          = 'EnvironmentVariable'
                    Name          = [string]$definitionName
                    Operation     = 'Missing'
                    ValuesOmitted = $true
                    Reason        = "The solution marks this environment variable as required with no default value, and no DataverseEnvVar_$definitionName value was supplied."
                })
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
    $relevantPackageDefinitionCount = @($packageDefinitionsByName.Values | Where-Object { $_.IsRequired -or $_.HasValidationRules -or ($null -ne $_.Config -and -not $_.Config.IsValid) }).Count
    $candidateCount = $environmentVariables.Count + $connectionReferences.Count + $relevantPackageDefinitionCount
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
