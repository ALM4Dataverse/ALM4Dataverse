function Get-AlmDeploymentLookupId {
    <#
    .SYNOPSIS
        Normalizes Dataverse lookup values to the target record ID.
    .DESCRIPTION
        Get-DataverseRecord can return lookup columns as identifiers or as objects
        with an Id property. Verification comparisons use the underlying ID without
        exposing the lookup wrapper in the receipt.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowNull()][object]$Value
    )

    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($key in @('Id', 'id')) {
            if ($Value.Contains($key) -and $null -ne $Value[$key]) { return $Value[$key] }
        }
        return $Value
    }
    # DataverseEntityReference is a value type with an Id property, so inspect the
    # property before the value-type shortcut would return the wrapper unchanged.
    $idProperty = $Value.PSObject.Properties['Id']
    if ($null -ne $idProperty -and $null -ne $idProperty.Value) { return $idProperty.Value }
    if ($Value -is [string] -or $Value -is [guid] -or $Value -is [ValueType]) { return $Value }
    return $Value
}

function Get-AlmDeploymentVerificationSolutionCheck {
    <#
    .SYNOPSIS
        Verifies installed solution versions against the selected packages.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter()][AllowEmptyCollection()][object[]]$Solutions = @()
    )

    $findings = [System.Collections.Generic.List[object]]::new()
    $null = $Context
    foreach ($solution in @($Solutions)) {
        $name = [string]$solution.Name
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        $file = [string]$solution.File
        if ([string]::IsNullOrWhiteSpace($file) -or -not (Test-Path -LiteralPath $file -PathType Leaf)) {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.solution.$name" -Category 'Solutions' -Status 'Unassessable' -Message "Solution package for '$name' is not present in the artifact, so installed version cannot be compared." -Remediation 'Rebuild the artifact and confirm the solution package is included.'))
            continue
        }
        try {
            $expectedVersion = Get-AlmSolutionPackageVersion -PackagePath $file
        }
        catch {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.solution.$name" -Category 'Solutions' -Status 'Unassessable' -Message "Solution package for '$name' could not be read for version verification." -Remediation 'Rebuild the artifact with a valid solution package.'))
            continue
        }
        try {
            $installed = @(Get-DataverseRecord -TableName solution -FilterValues @{ uniquename = $name } -Columns @('uniquename', 'version', 'solutionid'))
        }
        catch {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.solution.$name" -Category 'Solutions' -Status 'Unassessable' -Message "Installed solution '$name' could not be read for verification." -Remediation 'Verify the solution record in the target environment.'))
            continue
        }
        if ($installed.Count -ne 1) {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.solution.$name" -Category 'Solutions' -Status 'Blocked' -Message "Installed solution '$name' was not found exactly once after deployment." -Remediation 'Inspect the deployment logs and solution import result.'))
            continue
        }
        $actualVersion = [string]$installed[0].version
        if ($actualVersion -ne $expectedVersion) {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.solution.$name" -Category 'Solutions' -Status 'Blocked' -Message "Installed solution '$name' version '$actualVersion' does not match build version '$expectedVersion'." -Remediation 'Check whether the solution import completed or was skipped, then redeploy.'))
        }
        else {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.solution.$name" -Category 'Solutions' -Status 'Passed' -Message "Installed solution '$name' matches version '$expectedVersion'."))
        }
    }
    return @($findings.ToArray())
}

function Get-AlmDeploymentVerificationRuntimeValueCheck {
    <#
    .SYNOPSIS
        Verifies applied environment variables, required definitions and connection-reference bindings.
    .DESCRIPTION
        Checks supplied DataverseEnvVar_* values against the target and validates them
        with the deployed definition metadata. Definitions marked required that were
        not supplied as overrides are checked for an effective non-empty value, because
        Dataverse does not validate empty environment-variable values.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][hashtable]$ConnectionReferences,
        [Parameter(Mandatory)][hashtable]$EnvironmentVariables,
        [Parameter()][AllowEmptyCollection()][object[]]$EnvironmentVariableDefinitions = @()
    )

    $findings = [System.Collections.Generic.List[object]]::new()
    $packageDefinitionsByName = @{}
    foreach ($definition in @($EnvironmentVariableDefinitions)) {
        if ($null -eq $definition) { continue }
        $metadata = Get-AlmEnvironmentVariableDefinitionMetadata -Definition $definition
        if (-not [string]::IsNullOrWhiteSpace($metadata.SchemaName) -and -not $packageDefinitionsByName.ContainsKey($metadata.SchemaName)) {
            $packageDefinitionsByName[$metadata.SchemaName] = $metadata
        }
    }
    if ($EnvironmentVariables.Count -gt 0 -or $packageDefinitionsByName.Count -gt 0) {
        try {
            $definitions = @(Get-DataverseRecord -TableName environmentvariabledefinition -Columns @('environmentvariabledefinitionid', 'schemaname', 'defaultvalue', 'type', 'isrequired', 'hint', 'learnmoreurl', 'inputcontrolconfig'))
            $values = @(Get-DataverseRecord -TableName environmentvariablevalue -Columns @('environmentvariabledefinitionid', 'schemaname', 'value'))
            $checkedNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($name in @($EnvironmentVariables.Keys | Sort-Object)) {
                [void]$checkedNames.Add([string]$name)
                $definition = @($definitions | Where-Object { [string]$_.schemaname -ieq [string]$name })
                if ($definition.Count -ne 1) {
                    $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariable.$name" -Category 'Runtime values' -Status 'Blocked' -Message "Environment variable '$name' is not defined exactly once in the target." -Remediation 'Create or correct the environment-variable definition and redeploy.'))
                    continue
                }
                $definitionId = [string](Get-AlmDeploymentLookupId -Value $definition[0].environmentvariabledefinitionid)
                $currentValue = @($values | Where-Object { [string](Get-AlmDeploymentLookupId -Value $_.environmentvariabledefinitionid) -ieq $definitionId })
                $actual = if ($currentValue.Count -eq 1 -and $null -ne $currentValue[0].value) { [string]$currentValue[0].value } elseif ($currentValue.Count -eq 0) { [string]$definition[0].defaultvalue } else { $null }
                if ($null -eq $actual) {
                    $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariable.$name" -Category 'Runtime values' -Status 'Unassessable' -Message "Environment variable '$name' has multiple current values and cannot be verified." -Remediation 'Review the current value in the target environment.'))
                }
                elseif ($actual -cne [string]$EnvironmentVariables[$name]) {
                    $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariable.$name" -Category 'Runtime values' -Status 'Blocked' -Message "Environment variable '$name' does not have the configured value after deployment." -Remediation 'Check the solution import and environment-variable input value, then redeploy.'))
                }
                else {
                    $targetMetadata = Get-AlmEnvironmentVariableDefinitionMetadata -Definition $definition[0]
                    $validationMetadata = if ($targetMetadata.Config.HasConfiguration) {
                        $targetMetadata
                    }
                    elseif ($packageDefinitionsByName.ContainsKey([string]$name)) {
                        $packageDefinitionsByName[[string]$name]
                    }
                    else {
                        $targetMetadata
                    }
                    $validation = Test-AlmEnvironmentVariableValue -Definition $validationMetadata -Value $actual -Name ([string]$name)
                    if ($validation.Status -eq 'Invalid') {
                        $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariableValue.$name" -Category 'Runtime values' -Status 'Blocked' -Message "Environment variable '$name' value is invalid: $($validation.Message)" -Remediation 'Correct the environment-variable definition validation or the supplied value, then redeploy.'))
                    }
                    elseif ($validation.Status -eq 'Unassessable') {
                        $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariableValue.$name" -Category 'Runtime values' -Status 'Unassessable' -Message "Environment variable '$name' validation settings could not be assessed: $($validation.Reason)" -Remediation 'Review the inputcontrolconfig metadata for this environment variable.'))
                    }
                    else {
                        $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariable.$name" -Category 'Runtime values' -Status 'Passed' -Message "Environment variable '$name' has the configured value."))
                    }
                }
            }
            $reportedRequiredNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($definitionName in @($packageDefinitionsByName.Keys | Sort-Object)) {
                if ($checkedNames.Contains($definitionName) -or -not $reportedRequiredNames.Add($definitionName)) { continue }
                $packageDefinition = $packageDefinitionsByName[$definitionName]
                if (-not $packageDefinition.IsRequired) { continue }
                $targetDefinition = @($definitions | Where-Object { [string]$_.schemaname -ieq [string]$definitionName })
                if ($targetDefinition.Count -ne 1) {
                    $status = if ($targetDefinition.Count -eq 0) { 'Blocked' } else { 'Unassessable' }
                    $message = if ($targetDefinition.Count -eq 0) { "Required environment variable '$definitionName' was not defined in the target after deployment." } else { "Required environment variable '$definitionName' matched multiple target definitions and cannot be verified." }
                    $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariableRequired.$definitionName" -Category 'Runtime values' -Status $status -Message $message -Remediation 'Check the solution import result and the target environment-variable definitions, then redeploy.'))
                    continue
                }
                $targetDefinitionId = [string](Get-AlmDeploymentLookupId -Value $targetDefinition[0].environmentvariabledefinitionid)
                $matchingValues = @($values | Where-Object { [string](Get-AlmDeploymentLookupId -Value $_.environmentvariabledefinitionid) -ieq $targetDefinitionId })
                $effectiveValue = if ($matchingValues.Count -eq 1 -and $null -ne $matchingValues[0].value) {
                    [string]$matchingValues[0].value
                }
                elseif ($matchingValues.Count -eq 0) {
                    $targetDefault = [string]$targetDefinition[0].defaultvalue
                    if ([string]::IsNullOrWhiteSpace($targetDefault)) { [string]$packageDefinition.DefaultValue } else { $targetDefault }
                }
                else { $null }
                if ($null -eq $effectiveValue) {
                    $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariableRequired.$definitionName" -Category 'Runtime values' -Status 'Unassessable' -Message "Required environment variable '$definitionName' has multiple current values and cannot be verified." -Remediation 'Review the current value in the target environment.'))
                }
                elseif ([string]::IsNullOrWhiteSpace($effectiveValue)) {
                    $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariableRequired.$definitionName" -Category 'Runtime values' -Status 'Blocked' -Message "Required environment variable '$definitionName' has no non-empty value after deployment." -Remediation "Set DataverseEnvVar_$definitionName for the target environment and redeploy."))
                }
                else {
                    $targetMetadata = Get-AlmEnvironmentVariableDefinitionMetadata -Definition $targetDefinition[0]
                    $validationMetadata = if ($targetMetadata.Config.HasConfiguration) { $targetMetadata } else { $packageDefinition }
                    $validation = Test-AlmEnvironmentVariableValue -Definition $validationMetadata -Value $effectiveValue -Name $definitionName
                    if ($validation.Status -eq 'Invalid') {
                        $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariableValue.$definitionName" -Category 'Runtime values' -Status 'Blocked' -Message "Environment variable '$definitionName' value is invalid: $($validation.Message)" -Remediation "Set DataverseEnvVar_$definitionName to a value that satisfies the definition, then redeploy."))
                    }
                    elseif ($validation.Status -eq 'Unassessable') {
                        $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariableValue.$definitionName" -Category 'Runtime values' -Status 'Unassessable' -Message "Environment variable '$definitionName' validation settings could not be assessed: $($validation.Reason)" -Remediation 'Review the inputcontrolconfig metadata for this environment variable.'))
                    }
                    else {
                        $findings.Add((New-AlmDeploymentFinding -Id "verification.environmentVariableRequired.$definitionName" -Category 'Runtime values' -Status 'Passed' -Message "Required environment variable '$definitionName' has a non-empty value."))
                    }
                }
            }
        }
        catch {
            $findings.Add((New-AlmDeploymentFinding -Id 'verification.environmentVariables' -Category 'Runtime values' -Status 'Unassessable' -Message "Environment-variable values could not be read for verification: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" -Remediation 'Verify environment variables in the target environment.'))
        }
    }
    if ($ConnectionReferences.Count -gt 0) {
        try {
            $targets = @(Get-DataverseRecord -TableName connectionreference -Columns @('connectionreferencelogicalname', 'connectionid'))
            foreach ($name in @($ConnectionReferences.Keys | Sort-Object)) {
                $foundReferences = @($targets | Where-Object { [string]$_.connectionreferencelogicalname -ieq [string]$name })
                if ($foundReferences.Count -ne 1) {
                    $findings.Add((New-AlmDeploymentFinding -Id "verification.connectionReference.$name" -Category 'Runtime values' -Status 'Blocked' -Message "Connection reference '$name' was not found exactly once after deployment." -Remediation 'Check the connection reference definition in the target.'))
                    continue
                }
                if ([string](Get-AlmDeploymentLookupId -Value $foundReferences[0].connectionid) -cne [string](Get-AlmDeploymentLookupId -Value $ConnectionReferences[$name])) {
                    $findings.Add((New-AlmDeploymentFinding -Id "verification.connectionReference.$name" -Category 'Runtime values' -Status 'Blocked' -Message "Connection reference '$name' does not point at the configured target connection." -Remediation 'Check the connection-reference input and redeploy.'))
                }
                else {
                    $findings.Add((New-AlmDeploymentFinding -Id "verification.connectionReference.$name" -Category 'Runtime values' -Status 'Passed' -Message "Connection reference '$name' points at the configured connection."))
                }
            }
        }
        catch {
            $findings.Add((New-AlmDeploymentFinding -Id 'verification.connectionReferences' -Category 'Runtime values' -Status 'Unassessable' -Message "Connection-reference bindings could not be read for verification: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" -Remediation 'Verify connection references in the target environment.'))
        }
    }
    return @($findings.ToArray())
}

function Get-AlmDeploymentVerificationProcessCheck {
    <#
    .SYNOPSIS
        Verifies processes are active and owned by the configured service account.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Solutions = @(),
        [Parameter()][hashtable]$ServiceAccountUsers = @{}
    )

    $findings = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in @($Solutions)) {
        $name = [string]$solution.Name
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        if (-not $ServiceAccountUsers.ContainsKey($name)) {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.processes.$name" -Category 'Processes' -Status 'Unassessable' -Message "Process ownership for solution '$name' cannot be verified without the resolved service account user." -Remediation 'Check the process owner in the target environment.'))
            continue
        }
        $user = $ServiceAccountUsers[$name]
        try {
            $processes = @(Get-DataverseRecord -TableName workflow -FilterValues @{'solution.uniquename' = $name} -Links @{'workflow.solutionid' = 'solution.solutionid'} -Columns @('name', 'workflowid', 'statecode', 'ownerid'))
            $failed = 0
            foreach ($process in $processes) {
                $ownerMatches = [string](Get-AlmDeploymentLookupId -Value $process.ownerid) -eq [string](Get-AlmDeploymentLookupId -Value $user.Id)
                $active = $process.statecode -eq 1 -or [string]$process.statecode -eq 'Active'
                if (-not $ownerMatches -or -not $active) {
                    $failed++
                }
            }
            if ($failed -gt 0) {
                $findings.Add((New-AlmDeploymentFinding -Id "verification.processes.$name" -Category 'Processes' -Status 'Blocked' -Message "$failed process(es) in solution '$name' are not active under the configured service account." -Remediation 'Check process activation and ownership in the target environment, then redeploy.'))
            }
            else {
                $findings.Add((New-AlmDeploymentFinding -Id "verification.processes.$name" -Category 'Processes' -Status 'Passed' -Message "Processes in solution '$name' are active under the configured service account ($($processes.Count) checked)."))
            }
        }
        catch {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.processes.$name" -Category 'Processes' -Status 'Unassessable' -Message "Processes for solution '$name' could not be read for verification: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" -Remediation 'Review process state in the target environment.'))
        }
    }
    return @($findings.ToArray())
}

function Get-AlmDeploymentVerificationDataCheck {
    <#
    .SYNOPSIS
        Verifies configured data records exist in the target where feasible.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactsPath
    )

    $findings = [System.Collections.Generic.List[object]]::new()
    $entries = @(Get-AlmDataEntry -Config $Config)
    foreach ($entry in $entries) {
        $label = if (-not [string]::IsNullOrWhiteSpace([string]$entry.Name)) { [string]$entry.Name } elseif (-not [string]::IsNullOrWhiteSpace([string]$entry.TableName)) { [string]$entry.TableName } else { [string]$entry.Path }
        $entryPath = Join-Path $ArtifactsPath ([string]$entry.Path)
        if (-not (Test-Path -LiteralPath $entryPath -PathType Container)) {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.data.$label" -Category 'Data' -Status 'Skipped' -Message "Data folder for '$label' is not packaged; nothing to verify."))
            continue
        }
        if ($null -ne $entry.OnDelete -and $entry.OnDelete -is [scriptblock]) {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.data.$label" -Category 'Data' -Status 'Unassessable' -Message "Data entry '$label' uses a scriptblock deletion handler, so presence cannot be verified automatically." -Remediation 'Verify the records in the target environment.'))
            continue
        }
        $jsonFiles = @(Get-ChildItem -LiteralPath $entryPath -Filter '*.json' -File -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '[\\/]deletions[\\/]' })
        if ($jsonFiles.Count -eq 0) {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.data.$label" -Category 'Data' -Status 'Unassessable' -Message "Data folder for '$label' has no JSON records to verify." -Remediation 'Confirm the data folder content and verify records in the target.'))
            continue
        }
        $keySets = [System.Collections.Generic.List[string[]]]::new()
        if ($null -ne $entry.MatchOn -and @($entry.MatchOn).Count -gt 0) {
            $outer = @($entry.MatchOn)
            if ($outer[0] -is [string]) {
                $keySets.Add([string[]]@($outer | ForEach-Object { [string]$_ }))
            }
            else {
                foreach ($set in $outer) {
                    $normalizedSet = [System.Collections.Generic.List[string]]::new()
                    if ($set -is [string]) {
                        $normalizedSet.Add([string]$set)
                    }
                    else {
                        foreach ($column in @($set)) { $normalizedSet.Add([string]$column) }
                    }
                    if ($normalizedSet.Count -gt 0) { $keySets.Add([string[]]$normalizedSet.ToArray()) }
                }
            }
        }
        elseif ($null -ne $entry.IdProperties -and @($entry.IdProperties).Count -gt 0) {
            $keySets.Add([string[]]@($entry.IdProperties | ForEach-Object { [string]$_ }))
        }
        else { $keySets.Add([string[]]@('Id')) }
        $missing = 0
        $checked = 0
        $unassessable = $false
        foreach ($file in $jsonFiles) {
            try {
                $record = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
            }
            catch {
                $unassessable = $true
                break
            }
            if ($record -isnot [System.Collections.IDictionary]) { $unassessable = $true; break }
            $candidateFilters = [System.Collections.Generic.List[hashtable]]::new()
            foreach ($keySet in $keySets) {
                $filter = @{}
                foreach ($keyName in $keySet) {
                    $actualKey = @($record.Keys | Where-Object { [string]$_ -ieq $keyName } | Select-Object -First 1)
                    if ($actualKey.Count -eq 0) { $filter = @{}; break }
                    $filter[$keyName] = $record[$actualKey[0]]
                }
                if ($filter.Count -gt 0) { $candidateFilters.Add($filter) }
            }
            if ($candidateFilters.Count -eq 0) { $unassessable = $true; break }
            $foundRecord = $false
            foreach ($filter in $candidateFilters) {
                try {
                    $found = @(Get-DataverseRecord -TableName ([string]$entry.TableName) -FilterValues $filter)
                }
                catch {
                    $unassessable = $true
                    break
                }
                if ($found.Count -gt 0) {
                    $foundRecord = $true
                    break
                }
            }
            if ($unassessable) { break }
            $checked++
            if (-not $foundRecord) { $missing++ }
        }
        if ($unassessable) {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.data.$label" -Category 'Data' -Status 'Unassessable' -Message "Data entry '$label' could not be fully verified from its configured files." -Remediation 'Verify the records in the target environment.'))
        }
        elseif ($missing -gt 0) {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.data.$label" -Category 'Data' -Status 'Blocked' -Message "$missing of $checked configured record(s) for '$label' were not found in the target after deployment." -Remediation 'Check the data deployment logs and target records, then redeploy.'))
        }
        else {
            $findings.Add((New-AlmDeploymentFinding -Id "verification.data.$label" -Category 'Data' -Status 'Passed' -Message "Configured data records for '$label' are present ($checked checked)."))
        }
    }
    return @($findings.ToArray())
}

function Invoke-AlmDeploymentVerification {
    <#
    .SYNOPSIS
        Runs built-in post-deployment checks and verification hooks.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter()][AllowEmptyCollection()][object[]]$Solutions = @(),
        [Parameter()][hashtable]$ServiceAccountUsers = @{},
        [Parameter()][hashtable]$ConnectionReferences = @{},
        [Parameter()][hashtable]$EnvironmentVariables = @{},
        [Parameter()][AllowEmptyCollection()][object[]]$EnvironmentVariableDefinitions = @()
    )

    $findings = [System.Collections.Generic.List[object]]::new()
    if (-not $Context.Settings.Verification) {
        $findings.Add((New-AlmDeploymentFinding -Id 'verification.disabled' -Category 'Verification' -Status 'Skipped' -Message 'Post-deployment verification is disabled by deploymentAssurance.verification.'))
        $Context.Verification = [ordered]@{ Status = 'Skipped'; Findings = @($findings.ToArray()); Hooks = @() }
        return @($findings.ToArray())
    }

    foreach ($finding in @(Get-AlmDeploymentVerificationSolutionCheck -Context $Context -Solutions $Solutions)) { $findings.Add($finding) }
    foreach ($finding in @(Get-AlmDeploymentVerificationRuntimeValueCheck -ConnectionReferences $ConnectionReferences -EnvironmentVariables $EnvironmentVariables -EnvironmentVariableDefinitions $EnvironmentVariableDefinitions)) { $findings.Add($finding) }
    foreach ($finding in @(Get-AlmDeploymentVerificationProcessCheck -Solutions $Solutions -ServiceAccountUsers $ServiceAccountUsers)) { $findings.Add($finding) }
    foreach ($finding in @(Get-AlmDeploymentVerificationDataCheck -Config $Config -ArtifactsPath $ArtifactsPath)) { $findings.Add($finding) }

    $hookResults = @(Invoke-AlmDeploymentVerificationHook -Context $Context -Config $Config)
    foreach ($hook in $hookResults) {
        $status = if ($hook.Status -eq 'Passed') { 'Passed' } else { 'Blocked' }
        $findings.Add((New-AlmDeploymentFinding -Id "verification.hook.$($hook.Path)" -Category 'Verification hook' -Status $status -Message $(if ($status -eq 'Passed') { "Verification hook '$($hook.Path)' passed." } else { [string]$hook.Message }) -Remediation $(if ($status -eq 'Passed') { '' } else { 'Correct the failed check reported by the verification hook and retry.' })))
    }

    $blocked = @($findings | Where-Object Status -eq 'Blocked').Count -gt 0
    $unassessable = @($findings | Where-Object Status -eq 'Unassessable').Count -gt 0
    $status = if ($blocked) { 'Failed' } elseif ($unassessable) { 'PartiallyAssessed' } else { 'Passed' }
    $Context.Verification = [ordered]@{
        Status   = $status
        Findings = @($findings.ToArray())
        Hooks    = @($hookResults)
    }
    return @($findings.ToArray())
}
