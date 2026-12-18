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
    $addFinding = {
        param($Id, $Category, $Status, $Message, $Remediation = '')
        $findings.Add((New-AlmDeploymentFinding -Id $Id -Category $Category -Status $Status -Message $Message -Remediation $Remediation))
    }

    if (-not $Context.Settings.Preflight) {
        & $addFinding 'preflight.disabled' 'Preflight' 'Skipped' 'Deployment preflight is disabled by deploymentAssurance.preflight.'
        try { $connectionReferences = Get-AlmDeploymentPreflightConnectionReference } catch { $connectionReferences = @{} }
        try { $environmentVariables = Get-AlmDeploymentPreflightEnvironmentVariable } catch { $environmentVariables = @{} }
        $Context.Preflight = [ordered]@{ Status = 'Skipped'; Findings = @($findings.ToArray()) }
        return [pscustomobject]@{
            Findings                 = @($findings.ToArray())
            ServiceAccountUsers      = $serviceAccountUsers
            ConnectionReferences     = $connectionReferences
            EnvironmentVariables     = $environmentVariables
            InstalledSolutions       = $installedSolutions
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
        if ($connectionReferences.Count -gt 0) {
            try {
                $targetReferences = @(Get-DataverseRecord -TableName connectionreference -Columns @('connectionreferencelogicalname', 'connectionid'))
                foreach ($name in @($connectionReferences.Keys)) {
                    $foundReferences = @($targetReferences | Where-Object { [string]$_.connectionreferencelogicalname -ieq [string]$name })
                    if ($foundReferences.Count -ne 1) {
                        & $addFinding "preflight.connectionReference.$name" 'Runtime values' 'Blocked' "Target connection reference '$name' was not found exactly once." 'Create the connection reference in the target or correct the provider variable name.'
                    }
                }
                & $addFinding 'preflight.connectionReferenceTargets' 'Runtime values' 'Passed' 'Configured connection-reference names were checked against the target.'
            }
            catch {
                & $addFinding 'preflight.connectionReferenceTargets' 'Runtime values' 'Unassessable' "Target connection-reference metadata could not be read: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" 'Verify the connection references exist in the target environment.'
            }
        }
        if ($environmentVariables.Count -gt 0) {
            try {
                $definitions = @(Get-DataverseRecord -TableName environmentvariabledefinition -Columns @('schemaname'))
                foreach ($name in @($environmentVariables.Keys)) {
                    $foundDefinitions = @($definitions | Where-Object { [string]$_.schemaname -ieq [string]$name })
                    if ($foundDefinitions.Count -ne 1) {
                        & $addFinding "preflight.environmentVariable.$name" 'Runtime values' 'Blocked' "Target environment-variable definition '$name' was not found exactly once." 'Create the environment-variable definition in the target or correct the provider variable name.'
                    }
                }
            }
            catch {
                & $addFinding 'preflight.environmentVariableTargets' 'Runtime values' 'Unassessable' "Target environment-variable metadata could not be read: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" 'Verify the environment-variable definitions exist in the target environment.'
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
            try {
                $user = Get-DataverseRecord -tablename systemuser -filtervalues @{domainname = $upn}
                if ($null -eq $user) {
                    & $addFinding "preflight.serviceAccount.$solutionName" 'Service account' 'Blocked' "Service account user '$upn' was not found in Dataverse for solution '$solutionName'." 'Create the application user in the target or correct the configured UPN key.'
                }
                else {
                    $serviceAccountUsers[$solutionName] = $user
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
            & $addFinding 'preflight.pendingUpgrades' 'Solutions' 'Passed' 'Target solution state was read before deployment.'
        }
        catch {
            & $addFinding 'preflight.pendingUpgrades' 'Solutions' 'Unassessable' "Target solution state could not be read: $(ConvertTo-AlmDeploymentSafeText -Text ([string]$_.Exception.Message))" 'Check solution state in the target before retrying.'
        }
        foreach ($solution in @($Solutions)) {
            $solutionName = [string]$solution.Name
            if ([string]::IsNullOrWhiteSpace($solutionName)) { continue }
            $record = $installedSolutions[$solutionName]
            if ($null -ne $record) {
                foreach ($propertyName in @('pendingUpgrade', 'isPendingUpgrade', 'upgradeState', 'status')) {
                    $property = $record.PSObject.Properties[$propertyName]
                    if ($null -ne $property -and $property.Value -is [bool] -and $property.Value) {
                        & $addFinding "preflight.pendingUpgrade.$solutionName" 'Solutions' 'Blocked' "Solution '$solutionName' has a pending upgrade in the target." 'Apply or resolve the pending upgrade before deploying.'
                    }
                }
            }
        }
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
        Findings                 = @($findings.ToArray())
        ServiceAccountUsers      = $serviceAccountUsers
        ConnectionReferences     = $connectionReferences
        EnvironmentVariables     = $environmentVariables
        InstalledSolutions       = $installedSolutions
    }
}
