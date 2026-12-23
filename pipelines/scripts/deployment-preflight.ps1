function Get-AlmSolutionPackageVersion {
    <#
    .SYNOPSIS
        Reads the four-part version from a solution package's solution.xml.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$PackagePath)

    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $archive = [System.IO.Compression.ZipFile]::OpenRead($PackagePath)
    try {
        $entry = @($archive.Entries | Where-Object { $_.FullName -ieq 'solution.xml' } | Select-Object -First 1)
        if ($entry.Count -eq 0) {
            throw "Solution package '$PackagePath' does not contain solution.xml at its root."
        }
        $reader = [System.IO.StreamReader]::new($entry[0].Open())
        try {
            [xml]$xml = $reader.ReadToEnd()
        }
        finally {
            $reader.Dispose()
        }
        $manifest = $xml.SelectSingleNode("//*[local-name()='SolutionManifest']")
        if ($null -eq $manifest) {
            throw "Solution package '$PackagePath' has an invalid solution.xml manifest."
        }
        return [string]$manifest.Version
    }
    finally {
        $archive.Dispose()
    }
}

function Get-AlmDeploymentPreflightConnectionReference {
    <#
    .SYNOPSIS
        Validates and returns effective connection-reference bindings for preflight.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $map = Get-AlmConnectionReferenceMap
    foreach ($name in @($map.Keys)) {
        if ([string]::IsNullOrWhiteSpace([string]$name) -or [string]::IsNullOrWhiteSpace([string]$map[$name])) {
            throw 'A connection reference has an empty name or value.'
        }
    }
    return $map
}

function Get-AlmDeploymentPreflightEnvironmentVariable {
    <#
    .SYNOPSIS
        Returns environment-variable overrides from DataverseEnvVar_ variables.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $environmentVariables = @{}
    foreach ($item in Get-ChildItem Env:) {
        if ($item.Name -like 'DataverseEnvVar_*') {
            $name = $item.Name.Substring(16)
            if ([string]::IsNullOrWhiteSpace($name) -or [string]::IsNullOrWhiteSpace([string]$item.Value)) {
                throw "Environment variable '$($item.Name)' must have a non-empty name and value."
            }
            $environmentVariables[$name] = [string]$item.Value
        }
    }
    return $environmentVariables
}

function Test-AlmDeploymentServiceAccountUpn {
    <#
    .SYNOPSIS
        Reports whether a value has basic user-principal-name syntax.
    .DESCRIPTION
        Used for pre-mutation validation when no target user lookup runs.
        Surrounding whitespace is rejected so validation and later Dataverse
        lookups read the same value. The syntax check is local and never proves
        the account exists, is enabled or is licensed.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowEmptyString()][AllowNull()][string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    if ($Value -cne $Value.Trim()) { return $false }
    return ($Value -match '^[^@\s]+@[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)+$')
}

function Get-AlmDeploymentServiceAccountRequirement {
    <#
    .SYNOPSIS
        Returns the service-account environment keys required for deployment.
    .DESCRIPTION
        Uses the selected solutions when supplied, otherwise the configured
        solutions. Each requirement keeps the configured key name for messages and
        the upper-cased environment variable name that deployment reads. Solutions
        without a custom serviceAccountUpnConfigKey use DataverseServiceAccountUpn.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][AllowEmptyCollection()][AllowNull()][object[]]$Solutions = @()
    )

    $requirements = [System.Collections.Generic.List[object]]::new()
    $solutionEntries = @($Solutions | Where-Object { $null -ne $_ })
    if ($solutionEntries.Count -gt 0) {
        foreach ($solution in $solutionEntries) {
            $name = if ($solution -is [System.Collections.IDictionary]) { [string]$solution['Name'] } else { [string]$solution.Name }
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            $configKey = if ($solution -is [System.Collections.IDictionary]) { [string]$solution['ServiceAccountUpnConfigKey'] } else { [string]$solution.ServiceAccountUpnConfigKey }
            if ([string]::IsNullOrWhiteSpace($configKey)) { $configKey = 'DataverseServiceAccountUpn' }
            $requirements.Add([pscustomobject]@{
                    SolutionName           = $name
                    ConfigKey              = $configKey
                    EnvironmentVariableName = $configKey.ToUpperInvariant()
                })
        }
    }
    elseif ($Config.Contains('solutions') -and $null -ne $Config['solutions']) {
        foreach ($solutionConfig in @($Config['solutions'])) {
            if ($solutionConfig -isnot [System.Collections.IDictionary]) { continue }
            $name = [string]$solutionConfig['name']
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            $configKey = 'DataverseServiceAccountUpn'
            if ($solutionConfig.Contains('serviceAccountUpnConfigKey') -and
                -not [string]::IsNullOrWhiteSpace([string]$solutionConfig['serviceAccountUpnConfigKey'])) {
                $configKey = [string]$solutionConfig['serviceAccountUpnConfigKey']
            }
            $requirements.Add([pscustomobject]@{
                    SolutionName           = $name
                    ConfigKey              = $configKey
                    EnvironmentVariableName = $configKey.ToUpperInvariant()
                })
        }
    }
    return @($requirements.ToArray())
}

function Assert-AlmDeploymentServiceAccountConfigured {
    <#
    .SYNOPSIS
        Requires each configured solution's service-account UPN before staging.
    .DESCRIPTION
        Enforces presence and basic UPN syntax for every selected solution's
        configured environment variable. Does nothing when requiresDataverse is
        false. With -RequireDefaultWhenUnconfigured, also requires
        DATAVERSESERVICEACCOUNTUPN when no solution requirement is present,
        matching the always-required GitHub deployment validation. A target user
        lookup is additional to this local check and runs during enabled preflight
        or process activation.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][AllowEmptyCollection()][AllowNull()][object[]]$Solutions = @(),
        [switch]$RequireDefaultWhenUnconfigured
    )

    if (-not (Test-AlmRequiresDataverse -Config $Config)) { return }
    $requirements = @(Get-AlmDeploymentServiceAccountRequirement -Config $Config -Solutions $Solutions)
    if ($requirements.Count -eq 0 -and $RequireDefaultWhenUnconfigured) {
        $requirements = @([pscustomobject]@{
                SolutionName           = ''
                ConfigKey              = 'DataverseServiceAccountUpn'
                EnvironmentVariableName = 'DATAVERSESERVICEACCOUNTUPN'
            })
    }
    foreach ($requirement in $requirements) {
        $upn = [Environment]::GetEnvironmentVariable($requirement.EnvironmentVariableName)
        $scope = if ([string]::IsNullOrWhiteSpace($requirement.SolutionName)) { '' } else { " for solution '$($requirement.SolutionName)'" }
        if ([string]::IsNullOrWhiteSpace($upn)) {
            throw "Service account UPN is not set in environment variable '$($requirement.EnvironmentVariableName)'$scope. Set $($requirement.EnvironmentVariableName) for the target environment."
        }
        if (-not (Test-AlmDeploymentServiceAccountUpn -Value $upn)) {
            throw "Service account UPN in environment variable '$($requirement.EnvironmentVariableName)'$scope is not a valid UPN (expected user@domain.tld without surrounding whitespace)."
        }
    }
}

function Invoke-AlmDeploymentPreflight {
    <#
    .SYNOPSIS
        Runs read-only deployment preflight checks and returns resolved inputs.
    .DESCRIPTION
        Checks credentials, service accounts, runtime values and connection
        references, solution state, and CMR readiness when available. Findings are
        returned together; the caller decides whether to throw before mutation.
        Resolved service-account users and runtime values are reused by deployment.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter()][AllowEmptyCollection()][object[]]$Solutions = @(),
        [Parameter()][AllowNull()][System.Collections.IDictionary]$EnvironmentContext = @{}
    )

    $findings = [System.Collections.Generic.List[object]]::new()
    $serviceAccountUsers = @{}
    $connectionReferences = @{}
    $environmentVariables = @{}
    $installedSolutions = @{}
    $environmentVariableDefinitions = [System.Collections.Generic.List[object]]::new()
    $environmentVariableValueComponents = [System.Collections.Generic.List[object]]::new()
    $unreadableEnvironmentVariablePackages = [System.Collections.Generic.List[object]]::new()
    $environmentVariableMetadataReadError = ''
    $addFinding = {
        param($Id, $Category, $Status, $Message, $Remediation = '')
        $findings.Add((New-AlmDeploymentFinding -Id $Id -Category $Category -Status $Status -Message $Message -Remediation $Remediation))
    }

    $selectedSolutions = @($Solutions | Where-Object { $null -ne $_ })
    foreach ($solution in $selectedSolutions) {
        $solutionName = [string](Get-AlmEnvironmentVariableMetadataValue -InputObject $solution -Name @('Name', 'name'))
        $packagePath = [string](Get-AlmEnvironmentVariableMetadataValue -InputObject $solution -Name @('File', 'file'))
        if ([string]::IsNullOrWhiteSpace($packagePath)) { continue }
        $package = Get-AlmEnvironmentVariableDefinitionFromSolutionPackage -Path $packagePath -SolutionName $solutionName
        if (-not $package.IsReadable) {
            $unreadableEnvironmentVariablePackages.Add([pscustomobject]@{
                    SolutionName = $solutionName
                    FileName     = [System.IO.Path]::GetFileName($packagePath)
                    ErrorMessage = [string]$package.ErrorMessage
                })
            continue
        }
        foreach ($definition in @($package.Definitions)) {
            if ([string]::IsNullOrWhiteSpace($definition.SolutionName) -and -not [string]::IsNullOrWhiteSpace($solutionName)) {
                $definition | Add-Member -NotePropertyName SolutionName -NotePropertyValue $solutionName -Force
            }
            $environmentVariableDefinitions.Add($definition)
        }
        foreach ($valueComponent in @($package.ValueComponents)) { $environmentVariableValueComponents.Add($valueComponent) }
    }
    if ($selectedSolutions.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($ArtifactsPath)) {
        try {
            $artifactMetadata = Get-AlmArtifactEnvironmentVariableDefinition -ArtifactsPath $ArtifactsPath -Config $Config -UseUnmanagedSolutions:([bool]$Context.UseUnmanagedSolutions)
            foreach ($definition in @($artifactMetadata.Definitions)) { $environmentVariableDefinitions.Add($definition) }
            foreach ($valueComponent in @($artifactMetadata.ValueComponents)) { $environmentVariableValueComponents.Add($valueComponent) }
            foreach ($unreadablePackage in @($artifactMetadata.UnreadablePackages)) { $unreadableEnvironmentVariablePackages.Add($unreadablePackage) }
        }
        catch {
            $environmentVariableMetadataReadError = [string]$_.Exception.Message
            Write-Verbose "Environment-variable definitions could not be read from artifact packages: $($_.Exception.Message)"
        }
    }

    if (-not $Context.Settings.Preflight) {
        & $addFinding 'preflight.disabled' 'Preflight' 'Skipped' 'Deployment preflight is disabled by deploymentAssurance.preflight.'
        # Keep the original deployment input validation even when optional preflight
        # checks are off so malformed maps still fail before any target change.
        $connectionReferences = Get-AlmDeploymentPreflightConnectionReference
        $environmentVariables = Get-AlmDeploymentPreflightEnvironmentVariable
        Assert-AlmDeploymentServiceAccountConfigured -Config $Config -Solutions $Solutions
        $Context.Preflight = [ordered]@{ Status = 'Skipped'; Findings = @($findings.ToArray()) }
        return [pscustomobject]@{
            Findings                         = @($findings.ToArray())
            ServiceAccountUsers              = $serviceAccountUsers
            ConnectionReferences             = $connectionReferences
            EnvironmentVariables             = $environmentVariables
            EnvironmentVariableDefinitions   = @($environmentVariableDefinitions.ToArray())
            EnvironmentVariableValueComponents = @($environmentVariableValueComponents.ToArray())
            InstalledSolutions               = $installedSolutions
        }
    }

    $requiresDataverse = Test-AlmRequiresDataverse -Config $Config
    if ($requiresDataverse) {
        try {
            $connection = Get-DataverseConnection -GetDefault
            if ($null -eq $connection) {
                & $addFinding 'preflight.credentials' 'Credentials' 'Blocked' 'A default Dataverse connection is required before deployment.' 'Run connect.ps1 or select the target environment before deploying.'
            }
            else {
                & $addFinding 'preflight.credentials' 'Credentials' 'Passed' 'Default Dataverse connection is available.'
            }
        }
        catch {
            & $addFinding 'preflight.credentials' 'Credentials' 'Blocked' "Could not resolve the default Dataverse connection: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" 'Run connect.ps1 or select the target environment before deploying.'
        }
    }

    try {
        $connectionReferences = Get-AlmDeploymentPreflightConnectionReference
        & $addFinding 'preflight.connectionReferences' 'Runtime values' 'Passed' "Connection reference inputs are valid ($($connectionReferences.Count) configured)."
    }
    catch {
        & $addFinding 'preflight.connectionReferences' 'Runtime values' 'Blocked' "Connection reference inputs are invalid: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" 'Correct the provider values and retry.'
    }

    try {
        $environmentVariables = Get-AlmDeploymentPreflightEnvironmentVariable
        & $addFinding 'preflight.environmentVariables' 'Runtime values' 'Passed' "Environment variable inputs are valid ($($environmentVariables.Count) configured)."
    }
    catch {
        & $addFinding 'preflight.environmentVariables' 'Runtime values' 'Blocked' "Environment variable inputs are invalid: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" 'Correct the provider values and retry.'
    }

    if ($requiresDataverse) {
        $ambiguousConnectionReferenceCount = 0
        $absentConnectionReferenceCount = 0
        if ($connectionReferences.Count -gt 0) {
            try {
                $targetReferences = @(Get-DataverseRecord -TableName connectionreference -Columns @('connectionreferencelogicalname', 'connectionid'))
                foreach ($name in @($connectionReferences.Keys)) {
                    $foundReferences = @($targetReferences | Where-Object { [string]$_.connectionreferencelogicalname -ieq [string]$name })
                    if ($foundReferences.Count -gt 1) {
                        $ambiguousConnectionReferenceCount++
                        & $addFinding "preflight.connectionReference.$name" 'Runtime values' 'Blocked' "Target connection reference '$name' was found more than once." 'Resolve duplicate connection-reference records in the target and retry.'
                    }
                    elseif ($foundReferences.Count -eq 0) {
                        $absentConnectionReferenceCount++
                        & $addFinding "preflight.connectionReference.$name" 'Runtime values' 'Unassessable' "Target connection reference '$name' is not present yet; the selected solution may create it during import." 'Confirm the selected solution includes the connection reference or create it in the target.'
                    }
                }
                if ($ambiguousConnectionReferenceCount -gt 0) {
                    & $addFinding 'preflight.connectionReferenceTargets' 'Runtime values' 'Blocked' "$ambiguousConnectionReferenceCount configured connection-reference name(s) matched multiple target records." 'Resolve duplicate connection-reference records in the target and retry.'
                }
                elseif ($absentConnectionReferenceCount -gt 0) {
                    & $addFinding 'preflight.connectionReferenceTargets' 'Runtime values' 'Unassessable' "$absentConnectionReferenceCount configured connection-reference target record(s) were not present before import." 'Confirm the selected solution creates them or create them in the target.'
                }
                else {
                    & $addFinding 'preflight.connectionReferenceTargets' 'Runtime values' 'Passed' 'Configured connection-reference names were checked against the target.'
                }
            }
            catch {
                & $addFinding 'preflight.connectionReferenceTargets' 'Runtime values' 'Unassessable' "Target connection-reference metadata could not be read: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" 'Verify the connection references exist in the target environment.'
            }
        }
        foreach ($unreadablePackage in @($unreadableEnvironmentVariablePackages)) {
            $unreadableName = [string](Get-AlmEnvironmentVariableMetadataValue -InputObject $unreadablePackage -Name @('SolutionName'))
            $unreadableFile = [string](Get-AlmEnvironmentVariableMetadataValue -InputObject $unreadablePackage -Name @('FileName'))
            $unreadableReason = [string](Get-AlmEnvironmentVariableMetadataValue -InputObject $unreadablePackage -Name @('ErrorMessage'))
            $label = if ([string]::IsNullOrWhiteSpace($unreadableName) -and [string]::IsNullOrWhiteSpace($unreadableFile)) { 'a selected solution package' } elseif ([string]::IsNullOrWhiteSpace($unreadableName)) { "solution package '$unreadableFile'" } else { "solution '$unreadableName'" }
            $findingSuffix = if ([string]::IsNullOrWhiteSpace($unreadableName)) { if ([string]::IsNullOrWhiteSpace($unreadableFile)) { 'unknown' } else { $unreadableFile } } else { $unreadableName }
            & $addFinding "preflight.environmentVariablePackage.$findingSuffix" 'Runtime values' 'Unassessable' "Environment-variable definitions could not be read from $label`: $unreadableReason" 'Confirm the solution package file is present and readable, then retry.'
        }
        if (-not [string]::IsNullOrWhiteSpace($environmentVariableMetadataReadError)) {
            & $addFinding 'preflight.environmentVariablePackages' 'Runtime values' 'Unassessable' "Environment-variable definitions could not be read from artifact packages: $(ConvertTo-AlmDeploymentSafeText -Text $environmentVariableMetadataReadError)" 'Confirm the solution package files are present and readable, then retry.'
        }
        $targetEnvironmentVariableDefinitions = @()
        $targetEnvironmentVariableMetadataAvailable = $false
        if ($environmentVariables.Count -gt 0 -or $environmentVariableDefinitions.Count -gt 0) {
            try {
                $targetEnvironmentVariableDefinitions = @(Get-DataverseRecord -TableName environmentvariabledefinition -Columns @('environmentvariabledefinitionid', 'schemaname', 'defaultvalue', 'type', 'isrequired', 'hint', 'learnmoreurl', 'inputcontrolconfig'))
                $targetEnvironmentVariableMetadataAvailable = $true
            }
            catch {
                if ($environmentVariables.Count -gt 0) {
                    & $addFinding 'preflight.environmentVariableTargets' 'Runtime values' 'Unassessable' "Target environment-variable metadata could not be read: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" 'Verify the environment-variable definitions exist in the target environment.'
                }
            }
        }
        $ambiguousEnvironmentVariableCount = 0
        $absentEnvironmentVariableCount = 0
        if ($environmentVariables.Count -gt 0 -and $targetEnvironmentVariableMetadataAvailable) {
            foreach ($name in @($environmentVariables.Keys | Sort-Object)) {
                $foundDefinitions = @($targetEnvironmentVariableDefinitions | Where-Object { [string]$_.schemaname -ieq [string]$name })
                if ($foundDefinitions.Count -gt 1) {
                    $ambiguousEnvironmentVariableCount++
                    & $addFinding "preflight.environmentVariable.$name" 'Runtime values' 'Blocked' "Target environment-variable definition '$name' was found more than once." 'Resolve duplicate environment-variable definitions in the target and retry.'
                }
                elseif ($foundDefinitions.Count -eq 0) {
                    $absentEnvironmentVariableCount++
                    & $addFinding "preflight.environmentVariable.$name" 'Runtime values' 'Unassessable' "Target environment-variable definition '$name' is not present yet; the selected solution may create it during import." 'Confirm the selected solution includes the definition or create it in the target.'
                }
            }
            if ($ambiguousEnvironmentVariableCount -gt 0) {
                & $addFinding 'preflight.environmentVariableTargets' 'Runtime values' 'Blocked' "$ambiguousEnvironmentVariableCount configured environment-variable name(s) matched multiple target definitions." 'Resolve duplicate environment-variable definitions in the target and retry.'
            }
            elseif ($absentEnvironmentVariableCount -gt 0) {
                & $addFinding 'preflight.environmentVariableTargets' 'Runtime values' 'Unassessable' "$absentEnvironmentVariableCount configured environment-variable definition(s) were not present before import." 'Confirm the selected solution creates them or create them in the target.'
            }
            else {
                & $addFinding 'preflight.environmentVariableTargets' 'Runtime values' 'Passed' 'Configured environment-variable definitions were checked against the target.'
            }
        }
        if ($environmentVariables.Count -gt 0) {
            $packageDefinitionsByName = @{}
            foreach ($definition in @($environmentVariableDefinitions)) {
                if ([string]::IsNullOrWhiteSpace($definition.SchemaName)) { continue }
                if (-not $packageDefinitionsByName.ContainsKey($definition.SchemaName)) {
                    $packageDefinitionsByName[$definition.SchemaName] = $definition
                }
            }
            foreach ($name in @($environmentVariables.Keys | Sort-Object)) {
                $packageDefinition = if ($packageDefinitionsByName.ContainsKey([string]$name)) { $packageDefinitionsByName[[string]$name] } else { $null }
                $foundTargetDefinitions = @($targetEnvironmentVariableDefinitions | Where-Object { [string]$_.schemaname -ieq [string]$name })
                $definitionMetadata = if ($null -ne $packageDefinition) {
                    $packageDefinition
                }
                elseif ($foundTargetDefinitions.Count -eq 1) {
                    Get-AlmEnvironmentVariableDefinitionMetadata -Definition $foundTargetDefinitions[0]
                }
                else {
                    $null
                }
                if ($null -eq $definitionMetadata) { continue }
                $validation = Test-AlmEnvironmentVariableValue -Definition $definitionMetadata -Value ([string]$environmentVariables[$name]) -Name ([string]$name)
                if ($validation.Status -eq 'Invalid') {
                    & $addFinding "preflight.environmentVariableValue.$name" 'Runtime values' 'Blocked' "Environment variable '$name' value is invalid: $($validation.Message)" "Set DataverseEnvVar_$name to a value that satisfies the environment variable definition, then retry."
                }
                elseif ($validation.Status -eq 'Unassessable') {
                    & $addFinding "preflight.environmentVariableValue.$name" 'Runtime values' 'Unassessable' "Environment variable '$name' validation settings could not be assessed: $($validation.Reason)" "Review the inputcontrolconfig metadata for '$name' or validate the value in the target environment."
                }
            }
        }
        if ($environmentVariableDefinitions.Count -gt 0) {
            $reportedMalformedDefinitionNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($definition in @($environmentVariableDefinitions | Sort-Object SchemaName, RelativePath)) {
                if ($null -ne $definition.Config -and -not $definition.Config.IsValid) {
                    $definitionName = if ([string]::IsNullOrWhiteSpace([string]$definition.SchemaName)) { [string]$definition.RelativePath } else { [string]$definition.SchemaName }
                    if ([string]::IsNullOrWhiteSpace($definitionName)) { $definitionName = 'unknown' }
                    if (-not $reportedMalformedDefinitionNames.Add($definitionName)) { continue }
                    & $addFinding "preflight.environmentVariableDefinition.$definitionName" 'Runtime values' 'Unassessable' "Environment variable definition '$definitionName' could not be read or its validation settings could not be assessed: $($definition.Config.ParseError)" "Re-export the environment variable definition or correct its inputcontrolconfig metadata, then retry."
                }
            }
            $reportedRequiredNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($definition in @($environmentVariableDefinitions | Sort-Object SchemaName)) {
                if ([string]::IsNullOrWhiteSpace($definition.SchemaName)) { continue }
                if (-not $definition.IsRequired) { continue }
                if (-not [string]::IsNullOrWhiteSpace($definition.DefaultValue)) { continue }
                if ($environmentVariables.ContainsKey($definition.SchemaName) -and -not [string]::IsNullOrWhiteSpace([string]$environmentVariables[$definition.SchemaName])) { continue }
                if (-not $reportedRequiredNames.Add([string]$definition.SchemaName)) { continue }
                $solutionLabel = if ([string]::IsNullOrWhiteSpace([string]$definition.SolutionName)) { 'the selected solution' } else { "solution '$($definition.SolutionName)'" }
                & $addFinding "preflight.environmentVariableRequired.$($definition.SchemaName)" 'Runtime values' 'Blocked' "Environment variable '$($definition.SchemaName)' is marked required in $solutionLabel but has no default value and no DataverseEnvVar_$($definition.SchemaName) override was provided." "Set DataverseEnvVar_$($definition.SchemaName) for the target environment."
            }
        }
    }

    if ($requiresDataverse) {
        foreach ($solution in @($Solutions)) {
            $solutionName = [string]$solution.Name
            if ([string]::IsNullOrWhiteSpace($solutionName)) { continue }
            $serviceAccountKey = 'DATAVERSESERVICEACCOUNTUPN'
            if (-not [string]::IsNullOrWhiteSpace([string]$solution.ServiceAccountUpnConfigKey)) {
                $serviceAccountKey = ([string]$solution.ServiceAccountUpnConfigKey).ToUpperInvariant()
            }
            $upn = [System.Environment]::GetEnvironmentVariable($serviceAccountKey)
            if ([string]::IsNullOrWhiteSpace($upn)) {
                & $addFinding "preflight.serviceAccount.$solutionName" 'Service account' 'Blocked' "Service account UPN is not set in environment variable '$serviceAccountKey' for solution '$solutionName'." "Set $serviceAccountKey for the target environment."
                continue
            }
            if (-not (Test-AlmDeploymentServiceAccountUpn -Value $upn)) {
                & $addFinding "preflight.serviceAccount.$solutionName" 'Service account' 'Blocked' "Service account UPN configured by '$serviceAccountKey' for solution '$solutionName' is not a valid UPN." "Set $serviceAccountKey to a valid UPN for the target environment."
                continue
            }
            try {
                $users = @(Get-DataverseRecord -tablename systemuser -filtervalues @{domainname = $upn} | Where-Object { $null -ne $_ })
                if ($users.Count -eq 0) {
                    & $addFinding "preflight.serviceAccount.$solutionName" 'Service account' 'Blocked' "Service account user configured by '$serviceAccountKey' was not found in Dataverse for solution '$solutionName'." 'Create the application user in the target or correct the configured UPN key.'
                }
                elseif ($users.Count -gt 1) {
                    & $addFinding "preflight.serviceAccount.$solutionName" 'Service account' 'Blocked' "Multiple Dataverse users match the service account configured by '$serviceAccountKey' for solution '$solutionName'." 'Resolve duplicate or ambiguous system users and configure an unambiguous account.'
                }
                else {
                    $serviceAccountUsers[$solutionName] = $users[0]
                    & $addFinding "preflight.serviceAccount.$solutionName" 'Service account' 'Passed' "Service account user is available for solution '$solutionName'."
                }
            }
            catch {
                & $addFinding "preflight.serviceAccount.$solutionName" 'Service account' 'Blocked' "Could not read the service account user for solution '$solutionName': $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" 'Check the Dataverse connection and service account user.'
            }
        }
    }

    if ($requiresDataverse) {
        try {
            $records = @(Get-DataverseRecord -TableName solution -Columns @('uniquename', 'version', 'solutionid'))
            foreach ($record in $records) {
                $installedSolutions[[string]$record.uniquename] = $record
            }
            & $addFinding 'preflight.solutionState' 'Solutions' 'Passed' 'Target solution state was read before deployment.'
        }
        catch {
            & $addFinding 'preflight.solutionState' 'Solutions' 'Unassessable' "Target solution state could not be read: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" 'Check solution state in the target before retrying.'
        }
        # Pending-upgrade state is not exposed by the solution entity columns the
        # deployment queries; Import-DataverseSolution and Invoke-DataverseSolutionUpgrade
        # remain the authoritative checks before staging or applying upgrades.
    }

    if ($Config.Contains('d365Apps') -and @($Config['d365Apps']).Count -gt 0) {
        & $addFinding 'preflight.d365Apps' 'Permissions' 'Passed' 'Dynamics 365 app requirements are configured and will be checked before installation.'
    }

    if ($Config.Contains('cmrApps') -and @($Config['cmrApps']).Count -gt 0 -and (Get-Command Invoke-CmrDeploymentPreflight -ErrorAction SilentlyContinue)) {
        try {
            $cmrResult = Invoke-CmrDeploymentPreflight -Config $Config -ArtifactsPath $ArtifactsPath -EnvironmentContext $EnvironmentContext
            foreach ($finding in @($cmrResult.Findings)) { $findings.Add($finding) }
        }
        catch {
            & $addFinding 'preflight.cmr' 'CMR' 'Blocked' "CMR preflight failed: $(ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message))" 'Correct the CMR configuration or target readiness and retry.'
        }
    }

    $blocked = @($findings | Where-Object Status -eq 'Blocked').Count -gt 0
    $unassessable = @($findings | Where-Object Status -eq 'Unassessable').Count -gt 0
    $status = if ($blocked) { 'Blocked' } elseif ($unassessable) { 'PartiallyAssessed' } else { 'Passed' }
    $Context.Preflight = [ordered]@{ Status = $status; Findings = @($findings.ToArray()) }
    return [pscustomobject]@{
        Findings                         = @($findings.ToArray())
        ServiceAccountUsers              = $serviceAccountUsers
        ConnectionReferences             = $connectionReferences
        EnvironmentVariables             = $environmentVariables
        EnvironmentVariableDefinitions   = @($environmentVariableDefinitions.ToArray())
        EnvironmentVariableValueComponents = @($environmentVariableValueComponents.ToArray())
        InstalledSolutions               = $installedSolutions
    }
}
