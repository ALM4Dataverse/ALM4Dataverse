<#
.SYNOPSIS
    Compares Dataverse solution packages with an environment without changing it.
.DESCRIPTION
    Compares the baseline BUILD artifact, candidate BUILD artifact and live
    environment for each configured solution. It reads installed solutions,
    solution components and component layers. Unmanaged solutions are exported
    for local package comparison. Managed solutions cannot be exported, so root
    component membership is compared by identity; package-content changes and
    roots without identities remain unassessed. Component types are cataloged
    from Dataverse metadata and manifest values, with table/name enrichment when
    summary records are available. Package-content differences are reported as
    possible drift because exports can contain environment-specific metadata.
    It also compares configured settings, supplied environment-variable and
    connection-reference values, and supported site and Code App content.
    Runtime values are never written to reports. The script never imports,
    publishes, updates or deletes Dataverse data.
.PARAMETER BaselineArtifactsPath
    Optional BUILD artifact directory representing the last successful deployment.
    Empty when no successful deployment pointer exists.
.PARAMETER CandidateArtifactsPath
    BUILD artifact directory being considered for deployment.
.PARAMETER EnvironmentName
    Short name used to identify the target in the report. When
    ALM_ENVIRONMENT_NAME is set, it must match.
.PARAMETER BaselineBuildId
    Optional BUILD run that was last deployed to this environment.
.PARAMETER CandidateBuildId
    Optional latest successful BUILD run being analyzed.
.PARAMETER BaselineState
    Baseline resolution state. Defaults to Available when a baseline artifact
    path is supplied, otherwise NoDeploymentRecorded.
.PARAMETER ReportPath
    JSON report output path. A Markdown job-summary report is written beside it.
    Defaults to environment-analysis-report.json.
.NOTES
    Requires a connected default Dataverse connection with read access to
    solution, solutioncomponent, component type/entity metadata and
    msdyn_componentlayer. When available, solutioncomponentdefinition and the
    optional msdyn summary tables provide type and instance enrichment.
    Entity metadata also maps component types whose label and ObjectTypeCode
    match an entity table. Unmanaged solutions require export permission.
    Manifest identities use type plus object ID, or type plus schema name when
    the ID is absent. Managed live comparison requires object IDs; roots
    without IDs are listed as not compared against the target. Roots without
    either identity are listed as unassessed. When declarative data is
    configured, the connection also needs read access to those tables. The
    analyzer never writes solution or data records. Power Platform settings
    require EnvironmentManagement.Settings.Read permission. Candidate runtime
    values must be supplied as DataverseEnvVar_* or DataverseConnRef_* process
    environment variables, or as DATAVERSE_CONNECTION_REFS JSON; solution-package
    defaults are not treated as target-specific runtime values.
.EXAMPLE
    .\analyze-environment.ps1 -BaselineArtifactsPath .\baseline -CandidateArtifactsPath .\candidate -EnvironmentName TEST
#>
[CmdletBinding()]
param(
    [Parameter()][AllowEmptyString()][string]$BaselineArtifactsPath = '',
    [Parameter(Mandatory)][string]$CandidateArtifactsPath,
    [Parameter(Mandatory)][string]$EnvironmentName,
    [Parameter()][AllowEmptyString()][string]$BaselineBuildId = '',
    [Parameter()][AllowEmptyString()][string]$CandidateBuildId = '',
    [Parameter()][ValidateSet('', 'Available', 'NoDeploymentRecorded')][string]$BaselineState = '',
    [Parameter()][string]$ReportPath = (Join-Path (Get-Location).Path 'environment-analysis-report.json')
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

function Get-AnalysisPackageSnapshot {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Solution package was not found: $Path"
    }

    $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $manifestEntry = @($archive.Entries | Where-Object { $_.FullName -ieq 'solution.xml' } | Select-Object -First 1)
        if ($manifestEntry.Count -eq 0) {
            throw "Solution package '$Path' does not contain solution.xml at its root."
        }

        $manifestStream = $manifestEntry[0].Open()
        try {
            $reader = [System.IO.StreamReader]::new($manifestStream)
            try {
                [xml]$manifest = $reader.ReadToEnd()
            }
            finally {
                $reader.Dispose()
            }
        }
        finally {
            $manifestStream.Dispose()
        }

        $solutionManifest = $manifest.SelectSingleNode("//*[local-name()='SolutionManifest']")
        if ($null -eq $solutionManifest) {
            throw "Solution package '$Path' has an invalid solution.xml manifest."
        }

        $components = @(
            foreach ($node in $manifest.SelectNodes("//*[local-name()='RootComponents']/*[local-name()='RootComponent']")) {
                $componentType = [string]$node.GetAttribute('type')
                $componentName = [string]$node.GetAttribute('schemaName')
                $componentId = [string]$node.GetAttribute('id')
                if ([string]::IsNullOrWhiteSpace($componentName)) {
                    $componentName = $componentId
                }
                if ($componentType -notmatch '^\d+$') {
                    throw "Solution package '$Path' contains a root component without a type."
                }
                $hasIdentity = -not [string]::IsNullOrWhiteSpace($componentName)
                $objectKey = if ([string]::IsNullOrWhiteSpace($componentId)) {
                    ''
                }
                else {
                    "$componentType|id:$($componentId.Trim('{}').ToLowerInvariant())"
                }
                [pscustomobject]@{
                    Type       = $componentType
                    Name       = $componentName
                    ObjectId   = $componentId
                    ObjectKey  = $objectKey
                    Key        = if ($objectKey) { $objectKey } elseif ($hasIdentity) { "$componentType|name:$($componentName.ToLowerInvariant())" } else { '' }
                    Comparable = $hasIdentity
                }
            }
        )
        $unsupportedRootComponents = @($components | Where-Object { -not $_.Comparable })

        $missingDependencies = @(
            foreach ($dependency in $manifest.SelectNodes("//*[local-name()='MissingDependencies']/*")) {
                [pscustomobject]@{
                    Type      = [string]$dependency.GetAttribute('type')
                    Name      = [string]$dependency.GetAttribute('schemaName')
                    Id        = [string]$dependency.GetAttribute('id')
                    Parent    = [string]$dependency.GetAttribute('parent')
                }
            }
        )

        $entryHashes = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($entry in $archive.Entries) {
            if ($entry.FullName.EndsWith('/')) {
                continue
            }
            if ($entryHashes.ContainsKey($entry.FullName)) {
                throw "Solution package '$Path' contains duplicate entry '$($entry.FullName)'."
            }
            $entryStream = $entry.Open()
            $sha256 = [System.Security.Cryptography.SHA256]::Create()
            try {
                $entryHashes.Add($entry.FullName, [Convert]::ToHexString($sha256.ComputeHash($entryStream)))
            }
            finally {
                $sha256.Dispose()
                $entryStream.Dispose()
            }
        }

        return [pscustomobject]@{
            Path                = $Path
            Version             = [string]$solutionManifest.Version
            Components          = @($components)
            UnsupportedComponents = @($unsupportedRootComponents)
            MissingDependencies = @($missingDependencies)
            EntryHashes         = $entryHashes
        }
    }
    finally {
        $archive.Dispose()
    }
}

function Compare-AnalysisComponent {
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Expected = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$Actual = @()
    )

    $expectedByKey = @{}
    foreach ($component in @($Expected | Where-Object { $_.Comparable -and -not [string]::IsNullOrWhiteSpace([string]$_.Key) })) {
        $expectedByKey[[string]$component.Key] = $component
    }
    $actualByKey = @{}
    foreach ($component in @($Actual | Where-Object { $_.Comparable -and -not [string]::IsNullOrWhiteSpace([string]$_.Key) })) {
        $actualByKey[[string]$component.Key] = $component
    }

    return [pscustomobject]@{
        Added = @(
            $actualByKey.Keys |
                Where-Object { -not $expectedByKey.ContainsKey($_) } |
                Sort-Object |
                ForEach-Object { $actualByKey[$_] }
        )
        Removed = @(
            $expectedByKey.Keys |
                Where-Object { -not $actualByKey.ContainsKey($_) } |
                Sort-Object |
                ForEach-Object { $expectedByKey[$_] }
        )
    }
}

function Get-AnalysisSharedComponent {
    [OutputType([object[]])]
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Expected = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$Actual = @()
    )

    $expectedKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($component in @($Expected | Where-Object { $_.Comparable -and -not [string]::IsNullOrWhiteSpace([string]$_.Key) })) {
        [void]$expectedKeys.Add([string]$component.Key)
    }
    return @(
        $Actual |
            Where-Object { $_.Comparable -and -not [string]::IsNullOrWhiteSpace([string]$_.Key) -and $expectedKeys.Contains([string]$_.Key) } |
            Sort-Object Type, Name
    )
}

function ConvertTo-AnalysisLiveComponent {
    [OutputType([object[]])]
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Components = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$PackageComponents = @()
    )

    $rootTypes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $namesByObjectKey = @{}
    foreach ($typeGroup in @($PackageComponents | Group-Object Type)) {
        if (@($typeGroup.Group | Where-Object { [string]::IsNullOrWhiteSpace([string]$_.ObjectKey) }).Count -gt 0) {
            continue
        }
        [void]$rootTypes.Add([string]$typeGroup.Name)
        foreach ($component in $typeGroup.Group) {
            $namesByObjectKey[[string]$component.ObjectKey] = [string]$component.Name
        }
    }

    return @(
        foreach ($component in $Components) {
            $typeId = [string]$component.componenttype
            if (-not $rootTypes.Contains($typeId)) { continue }
            $objectId = [string]$component.objectid
            if ([string]::IsNullOrWhiteSpace($objectId)) { continue }
            $objectKey = "$typeId|id:$($objectId.Trim('{}').ToLowerInvariant())"
            $name = if ($namesByObjectKey.ContainsKey($objectKey)) { $namesByObjectKey[$objectKey] } else { 'Unmapped root component' }
            [pscustomobject]@{
                Type       = $typeId
                Name       = $name
                ObjectId   = $objectId
                ObjectKey  = $objectKey
                Key        = $objectKey
                Comparable = $true
            }
        }
    )
}

function Compare-AnalysisPackageEntry {
    [OutputType([object[]])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.Generic.Dictionary[string, string]]$Expected,
        [Parameter(Mandatory)][System.Collections.Generic.Dictionary[string, string]]$Actual
    )

    $changes = [System.Collections.Generic.List[object]]::new()
    foreach ($path in @($Expected.Keys + $Actual.Keys | Sort-Object -Unique)) {
        if (-not $Expected.ContainsKey($path)) {
            $changes.Add([pscustomobject]@{ Path = $path; Change = 'Added' })
        }
        elseif (-not $Actual.ContainsKey($path)) {
            $changes.Add([pscustomobject]@{ Path = $path; Change = 'Removed' })
        }
        elseif ($Expected[$path] -cne $Actual[$path]) {
            $changes.Add([pscustomobject]@{ Path = $path; Change = 'Changed' })
        }
    }
    return @($changes.ToArray())
}

function Get-AnalysisSolutionName {
    [OutputType([object[]])]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ArtifactsPath)

    $configPath = Join-Path $ArtifactsPath 'alm-config.psd1'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "BUILD artifact configuration was not found: $configPath"
    }
    $config = Import-PowerShellDataFile -LiteralPath $configPath
    if ($config.solutions -isnot [array]) {
        throw "BUILD artifact configuration '$configPath' must contain a solutions array."
    }

    return @(
        foreach ($solution in $config.solutions) {
            $name = [string]$solution.name
            if ([string]::IsNullOrWhiteSpace($name)) {
                throw "BUILD artifact configuration '$configPath' contains a solution without a name."
            }
            $name
        }
    )
}

function Get-AnalysisPackagePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)][string]$SolutionName
    )
    return Join-Path $ArtifactsPath "solutions/$SolutionName.zip"
}

function Get-AnalysisRecordField {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Record,
        [Parameter(Mandatory)][string]$Name
    )

    if ($Record -is [System.Collections.IDictionary] -and $Record.Contains($Name)) {
        return [pscustomobject]@{ Found = $true; Value = $Record[$Name] }
    }

    $attributes = $Record.PSObject.Properties['Attributes']
    if ($null -ne $attributes -and $attributes.Value -is [System.Collections.IDictionary] -and $attributes.Value.Contains($Name)) {
        return [pscustomobject]@{ Found = $true; Value = $attributes.Value[$Name] }
    }

    $property = $Record.PSObject.Properties[$Name]
    if ($null -ne $property) {
        return [pscustomobject]@{ Found = $true; Value = $property.Value }
    }

    return [pscustomobject]@{ Found = $false; Value = $null }
}

function Get-AnalysisDataverseRecordUrl {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyString()][string]$EnvironmentUrl = '',
        [Parameter()][AllowEmptyString()][string]$TableName = '',
        [Parameter()][AllowNull()][object]$RecordId
    )

    $recordGuid = [guid]::Empty
    if ([string]::IsNullOrWhiteSpace($EnvironmentUrl) -or
        $TableName -notmatch '^[A-Za-z][A-Za-z0-9_]*$' -or
        -not [guid]::TryParse([string]$RecordId, [ref]$recordGuid)) {
        return ''
    }

    $environmentUri = $null
    if (-not [uri]::TryCreate($EnvironmentUrl, [System.UriKind]::Absolute, [ref]$environmentUri) -or
        $environmentUri.Scheme -ne 'https') {
        throw 'A valid HTTPS Dataverse URL is required to create record links.'
    }

    $uriBuilder = [System.UriBuilder]::new($environmentUri)
    $uriBuilder.Path = '/main.aspx'
    $uriBuilder.Query = "pagetype=entityrecord&etn=$([uri]::EscapeDataString($TableName))&id=$($recordGuid.ToString('D'))"
    return $uriBuilder.Uri.AbsoluteUri
}

function Get-AnalysisRecordFieldName {
    [OutputType([object[]])]
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Record)

    if ($Record -is [System.Collections.IDictionary]) {
        return @($Record.Keys | ForEach-Object { [string]$_ })
    }

    $attributes = $Record.PSObject.Properties['Attributes']
    if ($null -ne $attributes -and $attributes.Value -is [System.Collections.IDictionary]) {
        $names = [System.Collections.Generic.List[string]]::new()
        foreach ($name in $attributes.Value.Keys) { $names.Add([string]$name) }
        $id = $Record.PSObject.Properties['Id']
        if ($null -ne $id) { $names.Add('Id') }
        return @($names.ToArray() | Sort-Object -Unique)
    }

    return @(
        $Record.PSObject.Properties |
            Where-Object { $_.MemberType -in @('NoteProperty', 'Property', 'AliasProperty') } |
            ForEach-Object { [string]$_.Name }
    )
}

function Test-AnalysisDataValueEqual {
    [OutputType([bool])]
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()]$Expected,
        [Parameter()][AllowNull()]$Actual
    )

    if ($null -eq $Expected -or $null -eq $Actual) {
        return ($null -eq $Expected -and $null -eq $Actual)
    }

    if ($Actual -is [DateTime]) {
        $expectedDate = [DateTime]::MinValue
        if ([DateTime]::TryParse(
                [string]$Expected,
                [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::AssumeUniversal,
                [ref]$expectedDate
            )) {
            return $expectedDate.ToUniversalTime() -eq $Actual.ToUniversalTime()
        }
    }
    if ($Actual -is [guid]) {
        $expectedGuid = [guid]::Empty
        if ([guid]::TryParse([string]$Expected, [ref]$expectedGuid)) {
            return $expectedGuid -eq $Actual
        }
    }

    $actualTypeName = $Actual.GetType().FullName
    if ($actualTypeName -match 'Microsoft\.Xrm\.Sdk\.(Money|OptionSetValue)$') {
        return Test-AnalysisDataValueEqual -Expected $Expected -Actual $Actual.Value
    }
    if ($actualTypeName -eq 'Microsoft.Xrm.Sdk.EntityReference') {
        $expectedId = Get-AnalysisRecordField -Record $Expected -Name 'Id'
        if (-not $expectedId.Found) {
            $expectedId = [pscustomobject]@{ Found = $true; Value = $Expected }
        }
        $actualId = [guid]$Actual.Id
        $candidateId = [guid]::Empty
        if ([guid]::TryParse([string]$expectedId.Value, [ref]$candidateId)) {
            return $candidateId -eq $actualId
        }
        return $false
    }

    $expectedJson = ConvertTo-Json -InputObject $Expected -Depth 20 -Compress
    $actualJson = ConvertTo-Json -InputObject $Actual -Depth 20 -Compress
    return $expectedJson -ceq $actualJson
}

function Get-AnalysisDataRecordIdentity {
    [OutputType([string])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Record,
        [Parameter(Mandatory)]$Entry,
        [Parameter(Mandatory)][int]$Index,
        [Parameter()][AllowNull()]$MatchOn
    )

    $idField = Get-AnalysisRecordField -Record $Record -Name 'Id'
    if ($idField.Found -and $null -ne $idField.Value -and -not [string]::IsNullOrWhiteSpace([string]$idField.Value)) {
        return "Id=$($idField.Value)"
    }

    $firstMatchSet = @()
    if ($null -ne $MatchOn) {
        if ($MatchOn -is [string]) {
            $firstMatchSet = @($MatchOn)
        }
        elseif ($MatchOn -is [array] -and $MatchOn.Count -gt 0) {
            if ($MatchOn[0] -is [string]) {
                $firstMatchSet = @($MatchOn)
            }
            else {
                $firstMatchSet = @($MatchOn[0])
            }
        }
    }
    if ($firstMatchSet.Count -eq 0) {
        $firstMatchSet = @($Entry.IdProperties | Where-Object { $_ -ine 'Id' })
    }

    $identity = [System.Collections.Generic.List[string]]::new()
    foreach ($column in $firstMatchSet) {
        $field = Get-AnalysisRecordField -Record $Record -Name ([string]$column)
        if ($field.Found) {
            $identity.Add("$column=$($field.Value)")
        }
    }
    if ($identity.Count -gt 0) {
        return $identity -join ', '
    }

    return "$($Entry.TableName) record $Index"
}

function Get-AnalysisChangedDataColumn {
    [OutputType([object[]])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Candidate,
        [Parameter(Mandatory)]$Target,
        [Parameter()][string[]]$IgnoredColumns = @()
    )

    $ignored = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($column in @('Id') + @($IgnoredColumns)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$column)) { [void]$ignored.Add([string]$column) }
    }

    $changed = [System.Collections.Generic.List[string]]::new()
    foreach ($column in Get-AnalysisRecordFieldName -Record $Candidate) {
        if ($ignored.Contains($column)) { continue }
        $expected = Get-AnalysisRecordField -Record $Candidate -Name $column
        $actual = Get-AnalysisRecordField -Record $Target -Name $column
        if (-not $actual.Found -or -not (Test-AnalysisDataValueEqual -Expected $expected.Value -Actual $actual.Value)) {
            $changed.Add($column)
        }
    }
    return @($changed.ToArray() | Sort-Object -Unique)
}

function Test-AnalysisContainsScriptBlock {
    [OutputType([bool])]
    [CmdletBinding()]
    param([Parameter()][AllowNull()]$Value)

    if ($null -eq $Value) { return $false }
    if ($Value -is [scriptblock]) { return $true }
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($key in $Value.Keys) {
            if (Test-AnalysisContainsScriptBlock -Value $Value[$key]) { return $true }
        }
    }
    elseif ($Value -is [array]) {
        foreach ($item in $Value) {
            if (Test-AnalysisContainsScriptBlock -Value $item) { return $true }
        }
    }
    return $false
}

function Get-AnalysisDataImpact {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)]$Connection
    )

    $config = Import-PowerShellDataFile -LiteralPath (Join-Path $ArtifactsPath 'alm-config.psd1')
    $entries = @(Get-AlmDataEntry -Config $config)
    $operations = [System.Collections.Generic.List[object]]::new()
    $unsupported = [System.Collections.Generic.List[object]]::new()

    foreach ($entry in $entries) {
        $entryPath = Join-Path $ArtifactsPath $entry.Path
        $deployParameters = $entry.DeployParameters
        $deleteParameters = $entry.DeleteParameters
        $deployKeysSupported = @(
            'TableName', 'MatchOn', 'NoCreate', 'NoUpdate', 'CreateOnly', 'Upsert',
            'IgnoreProperties', 'NoUpdateColumns', 'LookupColumns', 'FileDirectory',
            'Verbose', 'Debug', 'ErrorAction', 'WarningAction', 'InformationAction', 'ProgressAction'
        )
        $unknownDeployKeys = @($deployParameters.Keys | Where-Object { $_ -notin $deployKeysSupported })
        $dynamicDeployParameters = Test-AnalysisContainsScriptBlock -Value $deployParameters
        $dynamicDeleteParameters = (Test-AnalysisContainsScriptBlock -Value $deleteParameters) -or
            (Test-AnalysisContainsScriptBlock -Value $entry.DeleteState)
        $unknownDeleteKeys = @($deleteParameters.Keys | Where-Object { $_ -notin @('TableName', 'MatchOn', 'IfExists', 'Verbose', 'Debug', 'ErrorAction', 'WarningAction', 'InformationAction', 'ProgressAction') })
        $customDeleteScript = $entry.OnDelete -is [scriptblock]
        $lookupColumns = @(
            if ($deployParameters.ContainsKey('LookupColumns') -and $deployParameters['LookupColumns'] -is [System.Collections.IDictionary]) {
                $deployParameters['LookupColumns'].Keys | ForEach-Object { [string]$_ }
            }
        )
        $deployMatchOn = if ($deployParameters.ContainsKey('MatchOn')) { $deployParameters['MatchOn'] } else { $entry.MatchOn }
        $deleteMatchOn = if ($deleteParameters.ContainsKey('MatchOn')) { $deleteParameters['MatchOn'] } else { $entry.MatchOn }
        $ignoreColumns = @()
        if ($deployParameters.ContainsKey('IgnoreProperties')) { $ignoreColumns += @($deployParameters['IgnoreProperties']) }
        if ($deployParameters.ContainsKey('NoUpdateColumns')) { $ignoreColumns += @($deployParameters['NoUpdateColumns']) }
        $ignoreColumns += $lookupColumns

        if ($dynamicDeployParameters -or $unknownDeployKeys.Count -gt 0) {
            $reason = if ($dynamicDeployParameters) {
                'Deployment parameter scriptblocks are not executed or evaluated during read-only analysis.'
            }
            else {
                "Custom deployParameters are not modeled: $($unknownDeployKeys -join ', ')."
            }
            $unsupported.Add([pscustomobject]@{
                    Type       = 'DataDeploymentParameters'
                    ConfigPath = "data.$($entry.Name).deployParameters"
                    Name       = $entry.Name
                    Reason     = $reason
                })
        }
        if ($lookupColumns.Count -gt 0) {
            $unsupported.Add([pscustomobject]@{
                    Type       = 'DataLookupColumns'
                    ConfigPath = "data.$($entry.Name).lookupColumns"
                    Name       = $entry.Name
                    Reason     = "Lookup resolution for configured columns ($($lookupColumns -join ', ')) is not compared."
                })
        }
        if ($customDeleteScript) {
            $unsupported.Add([pscustomobject]@{
                    Type       = 'DataDeletionHook'
                    ConfigPath = "data.$($entry.Name).onDelete"
                    Name       = $entry.Name
                    Reason     = 'Custom onDelete scriptblocks may perform arbitrary actions and are never executed or simulated.'
                })
        }
        if ($dynamicDeleteParameters) {
            $unsupported.Add([pscustomobject]@{
                    Type       = 'DataDeletionParameters'
                    ConfigPath = "data.$($entry.Name).deleteParameters"
                    Name       = $entry.Name
                    Reason     = 'Deletion parameter or state scriptblocks are not executed or evaluated during read-only analysis.'
                })
        }
        if ($unknownDeleteKeys.Count -gt 0) {
            $unsupported.Add([pscustomobject]@{
                    Type       = 'DataDeletionParameters'
                    ConfigPath = "data.$($entry.Name).deleteParameters"
                    Name       = $entry.Name
                    Reason     = "Custom deleteParameters are not modeled: $($unknownDeleteKeys -join ', ')."
                })
        }
        if (-not (Test-Path -LiteralPath $entryPath -PathType Container)) {
            continue
        }

        $filesPath = Join-Path $entryPath 'files'
        if (Test-Path -LiteralPath $filesPath -PathType Container) {
            $fileCount = @(Get-ChildItem -LiteralPath $filesPath -File -Recurse -Force).Count
            if ($fileCount -gt 0) {
                $unsupported.Add([pscustomobject]@{
                        Type       = 'DataFileColumns'
                        ConfigPath = "data.$($entry.Name).path/files"
                        Name       = $entry.Name
                        Reason     = "$fileCount file-column attachment(s) are not compared with target file contents."
                    })
            }
        }

        $candidateRecords = @(Get-DataverseRecordsFolder -InputPath $entryPath)
        if ($dynamicDeployParameters -or $unknownDeployKeys.Count -gt 0) {
            for ($index = 0; $index -lt $candidateRecords.Count; $index++) {
                $operations.Add([pscustomobject]@{
                        Operation      = 'Unassessed'
                        Table          = $entry.TableName
                        Record          = Get-AnalysisDataRecordIdentity -Record $candidateRecords[$index] -Entry $entry -Index ($index + 1) -MatchOn $deployMatchOn
                        Source          = $entry.Path
                        ChangedColumns  = @()
                        Reason          = $reason
                    })
            }
        }
        else {
            for ($index = 0; $index -lt $candidateRecords.Count; $index++) {
                $record = $candidateRecords[$index]
                $query = @{
                    Connection  = $Connection
                    TableName   = $entry.TableName
                    InputObject = $record
                }
                if ($null -ne $deployMatchOn) { $query['MatchOn'] = $deployMatchOn }
                $targetMatches = @(Get-DataverseRecord @query)
                $recordIdentity = Get-AnalysisDataRecordIdentity -Record $record -Entry $entry -Index ($index + 1) -MatchOn $deployMatchOn
                if ($targetMatches.Count -gt 1) {
                    $operations.Add([pscustomobject]@{
                            Operation      = 'Unassessed'
                            Table          = $entry.TableName
                            Record          = $recordIdentity
                            Source          = $entry.Path
                            ChangedColumns  = @()
                            Reason          = 'The configured match rules identify more than one target record.'
                        })
                    continue
                }
                if ($targetMatches.Count -eq 0) {
                    if (-not $deployParameters.ContainsKey('NoCreate')) {
                        $operations.Add([pscustomobject]@{
                                Operation      = 'Create'
                                Table          = $entry.TableName
                                Record          = $recordIdentity
                                Source          = $entry.Path
                                ChangedColumns  = @()
                                Reason          = ''
                            })
                    }
                    continue
                }

                if ($deployParameters.ContainsKey('NoUpdate') -or $deployParameters.ContainsKey('CreateOnly')) {
                    continue
                }
                if ($lookupColumns.Count -gt 0) {
                    $operations.Add([pscustomobject]@{
                            Operation      = 'Unassessed'
                            Table          = $entry.TableName
                            Record          = $recordIdentity
                            Source          = $entry.Path
                            ChangedColumns  = @()
                            Reason          = 'Configured lookup-column resolution prevents an exact update comparison.'
                        })
                    continue
                }

                $changedColumns = @(Get-AnalysisChangedDataColumn -Candidate $record -Target $targetMatches[0] -IgnoredColumns $ignoreColumns)
                if ($changedColumns.Count -gt 0) {
                    $targetIdentity = Get-AnalysisDataRecordIdentity -Record $targetMatches[0] -Entry $entry -Index ($index + 1) -MatchOn $deployMatchOn
                    $operations.Add([pscustomobject]@{
                            Operation      = 'Update'
                            Table          = $entry.TableName
                            Record          = $targetIdentity
                            RecordUrl       = Get-AnalysisDataverseRecordUrl `
                                -EnvironmentUrl $env:DATAVERSE_URL `
                                -TableName $entry.TableName `
                                -RecordId (Get-AnalysisRecordField -Record $targetMatches[0] -Name 'Id').Value
                            Source          = $entry.Path
                            ChangedColumns  = $changedColumns
                            Reason          = ''
                        })
                }
            }
        }

        if ($entry.OnDelete -eq 'none' -or -not (Test-Path -LiteralPath (Join-Path $entryPath 'deletions') -PathType Container)) {
            continue
        }
        $deletionRecords = @(Get-DataverseRecordsFolder -InputPath $entryPath -deletions)
        if ($customDeleteScript -or $dynamicDeleteParameters -or $unknownDeleteKeys.Count -gt 0) {
            $reason = if ($customDeleteScript) {
                'The configured onDelete scriptblock is not executed or simulated.'
            }
            elseif ($dynamicDeleteParameters) {
                'Dynamic deletion parameters or state are not evaluated during analysis.'
            }
            else {
                "Custom deleteParameters are not modeled: $($unknownDeleteKeys -join ', ')."
            }
            for ($index = 0; $index -lt $deletionRecords.Count; $index++) {
                $operations.Add([pscustomobject]@{
                        Operation      = 'Unassessed'
                        Table          = $entry.TableName
                        Record          = Get-AnalysisDataRecordIdentity -Record $deletionRecords[$index] -Entry $entry -Index ($index + 1) -MatchOn $deleteMatchOn
                        Source          = "$($entry.Path)/deletions"
                        ChangedColumns  = @()
                        Reason          = $reason
                    })
            }
            continue
        }

        for ($index = 0; $index -lt $deletionRecords.Count; $index++) {
            $record = $deletionRecords[$index]
            $query = @{
                Connection  = $Connection
                TableName   = $entry.TableName
                InputObject = $record
            }
            if ($null -ne $deleteMatchOn) { $query['MatchOn'] = $deleteMatchOn }
            $targetMatches = @(Get-DataverseRecord @query)
            $recordIdentity = Get-AnalysisDataRecordIdentity -Record $record -Entry $entry -Index ($index + 1) -MatchOn $deleteMatchOn
            if ($targetMatches.Count -gt 1) {
                $operations.Add([pscustomobject]@{
                        Operation      = 'Unassessed'
                        Table          = $entry.TableName
                        Record          = $recordIdentity
                        Source          = "$($entry.Path)/deletions"
                        ChangedColumns  = @()
                        Reason          = 'The configured delete match rules identify more than one target record.'
                    })
                continue
            }
            if ($targetMatches.Count -eq 0) { continue }

            $targetIdentity = Get-AnalysisDataRecordIdentity -Record $targetMatches[0] -Entry $entry -Index ($index + 1) -MatchOn $deleteMatchOn
            $operation = if ($entry.OnDelete -eq 'deactivate') { 'Deactivate' } else { 'Delete' }
            $changedColumns = if ($operation -eq 'Deactivate') { @($entry.DeleteState.Keys | ForEach-Object { [string]$_ }) } else { @() }
            $operations.Add([pscustomobject]@{
                    Operation      = $operation
                    Table          = $entry.TableName
                    Record          = $targetIdentity
                    RecordUrl       = Get-AnalysisDataverseRecordUrl `
                        -EnvironmentUrl $env:DATAVERSE_URL `
                        -TableName $entry.TableName `
                        -RecordId (Get-AnalysisRecordField -Record $targetMatches[0] -Name 'Id').Value
                    Source          = "$($entry.Path)/deletions"
                    ChangedColumns  = $changedColumns
                    Reason          = ''
                })
        }
    }

    $counts = [pscustomobject]@{
        Create      = @($operations | Where-Object Operation -eq 'Create').Count
        Update      = @($operations | Where-Object Operation -eq 'Update').Count
        Delete      = @($operations | Where-Object Operation -eq 'Delete').Count
        Deactivate  = @($operations | Where-Object Operation -eq 'Deactivate').Count
        Unassessed  = @($operations | Where-Object Operation -eq 'Unassessed').Count
    }
    [pscustomobject]@{
        Status            = if ($entries.Count -eq 0) { 'NotConfigured' } elseif ($unsupported.Count -gt 0 -or $counts.Unassessed -gt 0) { 'PartiallyAssessed' } else { 'Assessed' }
        ConfiguredEntryCount = $entries.Count
        ConfiguredPaths    = @($entries | ForEach-Object { [string]$_.Path })
        Counts             = $counts
        Operations         = @($operations.ToArray())
        UnsupportedItems   = @($unsupported.ToArray())
    }
}

function Get-AnalysisUnsupportedConfiguredComponent {
    [OutputType([object[]])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][object[]]$DataUnsupportedItems = @()
    )

    $items = [System.Collections.Generic.List[object]]::new()
    $addItem = {
        param($Type, $ConfigPath, $Name, $Reason)
        $items.Add([pscustomobject]@{
                Type       = [string]$Type
                ConfigPath = [string]$ConfigPath
                Name       = [string]$Name
                Status     = 'NotCompared'
                Reason     = [string]$Reason
            })
    }

    $dataPaths = @()
    if ($Config.Contains('data')) {
        $dataPaths = @(Get-AlmDataEntry -Config $Config | ForEach-Object { ([string]$_.Path -replace '\\', '/').Trim('/') })
    }
    if ($Config.Contains('assets')) {
        $assetIndex = 0
        foreach ($asset in @($Config['assets'])) {
            $assetIndex++
            $assetPath = ([string]$asset -replace '\\', '/').Trim('/')
            if ([string]::IsNullOrWhiteSpace($assetPath)) { continue }
            $isDataPath = @($dataPaths | Where-Object { $assetPath -ieq $_ -or $assetPath.StartsWith("$_/", [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
            if (-not $isDataPath) {
                & $addItem 'Asset' "assets[$($assetIndex - 1)]" $assetPath 'Arbitrary assets are copied outside the solution and declarative data comparisons.'
            }
        }
    }
    if ($Config.Contains('modules')) {
        $moduleIndex = 0
        foreach ($module in @($Config['modules'])) {
            $moduleIndex++
            $name = if ($module -is [System.Collections.IDictionary] -and $module.Contains('name')) { [string]$module['name'] } else { "module $moduleIndex" }
            & $addItem 'InfrastructureModule' "modules[$($moduleIndex - 1)]" $name 'Bicep/Terraform module plans and resulting infrastructure changes are not analyzed.'
        }
    }
    if ($Config.Contains('solutions')) {
        foreach ($solution in @($Config['solutions'])) {
            $solutionName = [string]$solution.name
            if ($solution -is [System.Collections.IDictionary] -and $solution.Contains('mappings')) {
                $mappingIndex = 0
                foreach ($mapping in @($solution['mappings'])) {
                    $mappingIndex++
                    $destination = if ($mapping -is [System.Collections.IDictionary] -and $mapping.Contains('destination')) { [string]$mapping['destination'] } else { "mapping $mappingIndex" }
                    & $addItem 'SolutionPackageMapping' "solutions.$solutionName.mappings[$($mappingIndex - 1)]" $destination 'Package files are compared, but their changes are not reliably attributed to individual updated components.'
                }
            }
        }
    }
    if ($Config.Contains('hooks') -and $Config['hooks'] -is [System.Collections.IDictionary]) {
        foreach ($hookType in @('preDeploy', 'dataMigrations', 'postDeploy')) {
            if (-not $Config['hooks'].Contains($hookType)) { continue }
            $hookIndex = 0
            foreach ($hook in @($Config['hooks'][$hookType])) {
                $hookIndex++
                if ([string]::IsNullOrWhiteSpace([string]$hook)) { continue }
                & $addItem 'DeploymentHook' "hooks.$hookType[$($hookIndex - 1)]" ([string]$hook) 'Hooks may perform arbitrary operations; analysis does not execute or simulate them.'
            }
        }
    }
    foreach ($unsupported in @($DataUnsupportedItems)) {
        & $addItem $unsupported.Type $unsupported.ConfigPath $unsupported.Name $unsupported.Reason
    }

    return @($items.ToArray())
}

function Get-AnalysisObjectValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowNull()]$InputObject,
        [Parameter(Mandatory)][string]$Name
    )

    if ($null -eq $InputObject) {
        return [pscustomobject]@{ Found = $false; Value = $null }
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in $InputObject.Keys) {
            if ([string]$key -ieq $Name) {
                return [pscustomobject]@{ Found = $true; Value = $InputObject[$key] }
            }
        }
    }
    foreach ($property in @($InputObject.PSObject.Properties)) {
        if ([string]$property.Name -ieq $Name) {
            return [pscustomobject]@{ Found = $true; Value = $property.Value }
        }
    }
    return [pscustomobject]@{ Found = $false; Value = $null }
}

function ConvertTo-AnalysisComparableValue {
    [CmdletBinding()]
    param([AllowNull()]$Value)

    return ConvertTo-Json -InputObject $Value -Depth 20 -Compress
}

function Get-AnalysisConfiguredSettingImpact {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)]$Connection
    )

    $operations = [System.Collections.Generic.List[object]]::new()
    $totalConfigured = 0
    $groups = @(
        [pscustomobject]@{
            Type = 'OrganizationSetting'
            Keys = @('organizationSettings', 'postDeployOrganizationSettings')
            Reader = 'Organization'
        }
        [pscustomobject]@{
            Type = 'OrgDbOrgSetting'
            Keys = @('orgDbOrgSettings', 'postDeployOrgDbOrgSettings')
            Reader = 'OrgDb'
        }
        [pscustomobject]@{
            Type = 'PowerPlatformSetting'
            Keys = @('powerPlatformSettings', 'postDeployPowerPlatformSettings')
            Reader = 'PowerPlatform'
        }
    )

    foreach ($group in $groups) {
        $configured = [ordered]@{}
        foreach ($mapName in $group.Keys) {
            if (-not $Config.Contains($mapName)) { continue }
            $map = $Config[$mapName]
            if ($map -isnot [System.Collections.IDictionary]) {
                throw "Setting map '$mapName' must be a hashtable during environment analysis."
            }
            foreach ($name in $map.Keys) {
                $configured[[string]$name] = [pscustomobject]@{
                    Value = $map[$name]
                    Source = $mapName
                }
            }
        }
        if ($configured.Count -eq 0) { continue }
        $totalConfigured += $configured.Count

        $currentSettings = $null
        $readFailure = $null
        try {
            switch ($group.Reader) {
                'Organization' {
                    $currentSettings = Get-DataverseOrganizationSettings -Connection $Connection
                }
                'OrgDb' {
                    $currentSettings = Get-DataverseOrganizationSettings -Connection $Connection -OrgDbOrgSettings
                }
                'PowerPlatform' {
                    $whoAmI = Get-DataverseWhoAmI
                    $organizationId = [string]$whoAmI.OrganizationId
                    if ([string]::IsNullOrWhiteSpace($organizationId)) {
                        throw 'Dataverse WhoAmI returned no organization ID; Power Platform settings cannot be read.'
                    }
                    $accessToken = Get-PowerPlatformApiAccessToken
                    $environmentId = Resolve-PowerPlatformEnvironmentId `
                        -OrganizationId $organizationId `
                        -AccessToken $accessToken `
                        -DataverseUrl $env:DATAVERSE_URL
                    $uri = "https://api.powerplatform.com/environmentmanagement/environments/$environmentId/settings?api-version=2024-10-01"
                    $response = Invoke-RestMethod -Uri $uri -Method Get -Headers @{
                        Authorization = "Bearer $accessToken"
                    } -ErrorAction Stop
                    $settingsProperty = Get-AnalysisObjectValue -InputObject $response -Name 'settings'
                    $currentSettings = if ($settingsProperty.Found) { $settingsProperty.Value } else { $response }
                }
            }
        }
        catch {
            $statusCode = 0
            $responseValue = Get-AnalysisObjectValue -InputObject $_.Exception -Name 'Response'
            if ($responseValue.Found -and $null -ne $responseValue.Value) {
                $statusValue = Get-AnalysisObjectValue -InputObject $responseValue.Value -Name 'StatusCode'
                if ($statusValue.Found) {
                    if ($statusValue.Value -is [System.Enum]) {
                        $statusCode = [int]$statusValue.Value
                    }
                    else {
                        $parsedStatusCode = 0
                        if ([int]::TryParse([string]$statusValue.Value, [ref]$parsedStatusCode)) {
                            $statusCode = $parsedStatusCode
                        }
                    }
                }
            }
            if ($group.Reader -eq 'PowerPlatform' -and $statusCode -eq 403) {
                $readFailure = 'The Power Platform settings API denied read access (HTTP 403). Grant the analysis identity the required EnvironmentManagement.Settings.Read permission.'
            }
            else {
                throw
            }
        }

        foreach ($name in $configured.Keys) {
            $configuredValue = $configured[$name]
            $value = $configuredValue.Value
            $operation = ''
            $reason = ''
            if (Test-AnalysisContainsScriptBlock -Value $value) {
                $operation = 'Unassessed'
                $reason = 'Setting scriptblocks are not executed or evaluated during read-only analysis.'
            }
            elseif ($value -is [string] -and $value -match '\{\{|\{%|\$\(') {
                $operation = 'Unassessed'
                $reason = 'Dynamic setting expressions are not evaluated during read-only analysis.'
            }
            elseif (-not [string]::IsNullOrWhiteSpace($readFailure)) {
                $operation = 'Unassessed'
                $reason = $readFailure
            }
            else {
                $current = Get-AnalysisObjectValue -InputObject $currentSettings -Name ([string]$name)
                if (-not $current.Found) {
                    $operation = 'Unassessed'
                    $reason = 'The target settings response did not contain this setting.'
                }
                elseif ((ConvertTo-AnalysisComparableValue -Value $current.Value) -cne
                    (ConvertTo-AnalysisComparableValue -Value $value)) {
                    $operation = 'Update'
                    $reason = 'The configured value differs from the current target value.'
                }
            }

            if ([string]::IsNullOrWhiteSpace($operation)) { continue }
            $operations.Add([pscustomobject]@{
                    Type = [string]$group.Type
                    Name = [string]$name
                    Operation = $operation
                    Source = [string]$configuredValue.Source
                    ValuesOmitted = $true
                    Reason = $reason
                })
        }
    }

    $unassessed = @($operations | Where-Object Operation -eq 'Unassessed').Count
    [pscustomobject]@{
        Status = if ($totalConfigured -eq 0) { 'NotConfigured' } elseif ($unassessed -gt 0) { 'PartiallyAssessed' } else { 'Assessed' }
        Operations = @($operations.ToArray())
        UnsupportedItems = @(
            foreach ($operation in $operations | Where-Object Operation -eq 'Unassessed') {
                [pscustomobject]@{
                    Type = [string]$operation.Type
                    ConfigPath = "$($operation.Source).$($operation.Name)"
                    Name = [string]$operation.Name
                    Reason = [string]$operation.Reason
                }
            }
        )
    }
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
        catch { throw 'DATAVERSE_CONNECTION_REFS is not valid JSON; candidate values were not logged.' }
        if ($jsonReferences -isnot [System.Collections.IDictionary]) { throw 'DATAVERSE_CONNECTION_REFS must be a JSON object; candidate values were not logged.' }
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
                $matchingValues = @($values | Where-Object { [string]$_.environmentvariabledefinitionid -ieq [string]$definition.environmentvariabledefinitionid })
                if ($matchingValues.Count -gt 1) { $operation = 'Unassessed'; $reason = 'The target has more than one current value for this environment variable.' }
                else {
                    $current = if ($matchingValues.Count -eq 1 -and $null -ne $matchingValues[0].value) { [string]$matchingValues[0].value } else { [string]$definition.defaultvalue }
                    if ($current -cne [string]$environmentVariables[$name]) { $operation = 'Update'; $reason = 'The candidate runtime value differs from the current target value.' }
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
            elseif ([string]$matchingReferences[0].connectionid -cne [string]$connectionReferences[$name]) { $operation = 'Update'; $reason = 'The candidate connection ID differs from the current target connection ID.' }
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
function Get-AnalysisDirectoryHashMap {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [switch]$ClassicPowerPagesContent)

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "Content directory was not found: $Path"
    }
    $root = [System.IO.Path]::GetFullPath($Path)
    $hashes = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($file in Get-ChildItem -LiteralPath $root -File -Recurse -Force) {
        if (($file.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Content directory contains a linked or reparse file: $($file.FullName)"
        }
        $relativePath = [System.IO.Path]::GetRelativePath($root, $file.FullName).Replace('\', '/')
        $segments = @($relativePath -split '/')
        if ($segments -contains '.git' -or
            ($ClassicPowerPagesContent -and $segments -contains 'deployment-profiles') -or
            ($ClassicPowerPagesContent -and $relativePath -match '^\.portalconfig/(?:manifest\.yml|.*-manifest\.yml)$')) {
            continue
        }
        $stream = [System.IO.File]::OpenRead($file.FullName)
        $sha256 = [System.Security.Cryptography.SHA256]::Create()
        try {
            $hashes.Add($relativePath, [Convert]::ToHexString($sha256.ComputeHash($stream)))
        }
        finally {
            $sha256.Dispose()
            $stream.Dispose()
        }
    }
    return $hashes
}

function Get-AnalysisConfiguredSiteImpact {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)]$Connection,
        [Parameter(Mandatory)][string]$TemporaryDirectory
    )

    $operations = [System.Collections.Generic.List[object]]::new()
    $unsupported = [System.Collections.Generic.List[object]]::new()
    $codeSites = [System.Collections.Generic.List[object]]::new()
    $classicSites = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in @($Config['solutions'])) {
        if ($solution -isnot [System.Collections.IDictionary]) { continue }
        $solutionName = [string]$solution['name']
        foreach ($relativePath in @($solution['codeSites'])) {
            try {
                $manifest = Get-CodeSiteRuntimeManifest -CodeSitePath (Join-Path $ArtifactsPath ([string]$relativePath))
                $codeSites.Add([pscustomobject]@{
                        Solution = $solutionName
                        ConfigPath = "solutions.$solutionName.codeSites"
                        SiteName = [string]$manifest.SiteName
                        CandidatePath = [string]$manifest.CompiledRoot
                    })
            }
            catch {
                $unsupported.Add([pscustomobject]@{
                        Type = 'CodeSite'
                        ConfigPath = "solutions.$solutionName.codeSites"
                        Name = [string]$relativePath
                        Reason = "The candidate code-site artifact could not be inspected: $($_.Exception.Message)"
                    })
            }
        }
    }
    if ($Config.Contains('classicPowerPagesSites')) {
        try {
            foreach ($site in @(Get-AlmClassicPowerPagesSite -Config $Config -BaseDirectory $ArtifactsPath)) {
                $classicSites.Add([pscustomobject]@{
                        ConfigPath = "classicPowerPagesSites.$($site.Name)"
                        SiteName = [string]$site.Name
                        CandidatePath = [string]$site.Path
                        ModelVersion = [int]$site.ModelVersion
                    })
            }
        }
        catch {
            $unsupported.Add([pscustomobject]@{
                    Type = 'ClassicPowerPagesSite'
                    ConfigPath = 'classicPowerPagesSites'
                    Name = 'Configured site content'
                    Reason = "The candidate classic Power Pages site configuration could not be inspected: $($_.Exception.Message)"
                })
        }
    }

    $codeTargets = if ($codeSites.Count -gt 0) {
        @(Get-DataverseRecord -Connection $Connection -TableName 'powerpagesite' -Columns @('powerpagesiteid', 'name'))
    }
    else { @() }
    $classicTargets = if ($classicSites.Count -gt 0) {
        @(Get-DataverseRecord -Connection $Connection -TableName 'mspp_website' -Columns @('mspp_websiteid', 'mspp_name'))
    }
    else { @() }

    $siteIndex = 0
    foreach ($site in (@($codeSites.ToArray()) + @($classicSites.ToArray()))) {
        $siteIndex++
        $isCodeSite = $null -eq $site.PSObject.Properties['ModelVersion']
        $type = if ($isCodeSite) { 'CodeSite' } else { 'ClassicPowerPagesSite' }
        $targets = if ($isCodeSite) { $codeTargets } else { $classicTargets }
        $nameColumn = if ($isCodeSite) { 'name' } else { 'mspp_name' }
        $idColumn = if ($isCodeSite) { 'powerpagesiteid' } else { 'mspp_websiteid' }
        $matchingSites = @($targets | Where-Object { [string]$_.$nameColumn -ieq [string]$site.SiteName })
        if ($matchingSites.Count -ne 1) {
            $reason = "Expected one target site named '$($site.SiteName)'; found $($matchingSites.Count). The development-environment site ID is not used as a target ID."
            $operations.Add([pscustomobject]@{ Type=$type; Name=$site.SiteName; Operation='Unassessed'; Path=''; Reason=$reason })
            $unsupported.Add([pscustomobject]@{ Type=$type; ConfigPath=$site.ConfigPath; Name=$site.SiteName; Reason=$reason })
            continue
        }

        $livePath = Join-Path $TemporaryDirectory "site-$siteIndex"
        try {
            if ($isCodeSite) {
                New-Item -ItemType Directory -Path $livePath -Force | Out-Null
                Invoke-PacPagesCommand -Arguments @(
                    'download-code-site', '--path', $livePath, '--webSiteId', [string]$matchingSites[0].$idColumn,
                    '--environment', $env:DATAVERSE_URL
                ) -Description "Read-only PAC download for Power Pages code site '$($site.SiteName)'"
                $candidateHashes = Get-AnalysisDirectoryHashMap -Path $site.CandidatePath
                $contentRoot = $livePath
                if (@(Get-ChildItem -LiteralPath $livePath -File -Force).Count -eq 0) {
                    $childDirectories = @(Get-ChildItem -LiteralPath $livePath -Directory -Force)
                    if ($childDirectories.Count -eq 1) { $contentRoot = $childDirectories[0].FullName }
                }
                $liveHashes = Get-AnalysisDirectoryHashMap -Path $contentRoot
            }
            else {
                $targetSite = [pscustomobject]@{
                    Name = [string]$site.SiteName
                    Path = $livePath
                    WebsiteId = [string]$matchingSites[0].$idColumn
                    ModelVersion = [int]$site.ModelVersion
                }
                $deleteManifestPath = Join-Path $site.CandidatePath '.portalconfig/manifest.yml'
                if ((Test-Path -LiteralPath $deleteManifestPath -PathType Leaf) -and
                    -not [string]::IsNullOrWhiteSpace((Get-Content -LiteralPath $deleteManifestPath -Raw))) {
                    $reason = 'PAC deletion-manifest entries are not yet translated into individual Dataverse record deletions.'
                    $operations.Add([pscustomobject]@{ Type=$type; Name=$site.SiteName; Operation='Unassessed'; Path='.portalconfig/manifest.yml'; Reason=$reason })
                    $unsupported.Add([pscustomobject]@{ Type=$type; ConfigPath=$site.ConfigPath; Name=$site.SiteName; Reason=$reason })
                }
                Export-ClassicPowerPagesSite -Site $targetSite -EnvironmentUrl $env:DATAVERSE_URL
                $candidateHashes = Get-AnalysisDirectoryHashMap -Path $site.CandidatePath -ClassicPowerPagesContent
                $liveHashes = Get-AnalysisDirectoryHashMap -Path $livePath -ClassicPowerPagesContent
            }
            foreach ($change in @(Compare-AnalysisPackageEntry -Expected $liveHashes -Actual $candidateHashes)) {
                $operation = switch ($change.Change) { 'Added' { 'Create' } 'Changed' { 'Update' } 'Removed' { 'Delete' } }
                $operations.Add([pscustomobject]@{
                        Type = $type
                        Name = [string]$site.SiteName
                        Operation = $operation
                        Path = [string]$change.Path
                        Reason = 'Read-only target content differs from the candidate build content.'
                    })
            }
        }
        catch {
            $exceptionType = $_.Exception.GetType().Name
            $reason = "Read-only site download or comparison failed ($exceptionType); the site is not reported as successfully compared."
            Write-Warning "Unable to compare $type '$($site.SiteName)' ($exceptionType); recording it as unassessed."
            $operations.Add([pscustomobject]@{ Type=$type; Name=$site.SiteName; Operation='Unassessed'; Path=''; Reason=$reason })
            $unsupported.Add([pscustomobject]@{ Type=$type; ConfigPath=$site.ConfigPath; Name=$site.SiteName; Reason=$reason })
        }
    }

    $isConfigured = $codeSites.Count -gt 0 -or $classicSites.Count -gt 0 -or $unsupported.Count -gt 0
    [pscustomobject]@{
        Status = if (-not $isConfigured) { 'NotConfigured' } elseif (@($operations | Where-Object Operation -eq 'Unassessed').Count -gt 0) { 'PartiallyAssessed' } else { 'Assessed' }
        Operations = @($operations.ToArray())
        UnsupportedItems = @($unsupported.ToArray())
    }
}

function Get-AnalysisCodeAppPackageImpact {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$SolutionName,
        $BaselineSnapshot,
        $CandidateSnapshot,
        $LiveSnapshot,
        [switch]$LivePackageAvailable
    )

    $operations = [System.Collections.Generic.List[object]]::new()
    $unsupported = [System.Collections.Generic.List[object]]::new()
    $configuredSolutions = @($Config['solutions'] | Where-Object {
            $_ -is [System.Collections.IDictionary] -and [string]$_['name'] -ieq $SolutionName
        })
    if ($configuredSolutions.Count -eq 0 -or -not $configuredSolutions[0].Contains('codeApps')) {
        return [pscustomobject]@{ Status = 'NotConfigured'; Operations = @(); UnsupportedItems = @() }
    }

    $configuredPaths = @($configuredSolutions[0]['codeApps'] | ForEach-Object { [string]$_ })
    if ($null -eq $CandidateSnapshot) {
        foreach ($path in $configuredPaths) {
            $unsupported.Add([pscustomobject]@{
                    Type = 'CodeApp'; ConfigPath = "solutions.$SolutionName.codeApps"; Name = $path
                    Reason = 'The candidate solution package is unavailable, so its Code App package cannot be compared.'
                })
        }
        return [pscustomobject]@{ Status = 'NotAssessed'; Operations = @(); UnsupportedItems = @($unsupported.ToArray()) }
    }

    $candidateFiles = @($CandidateSnapshot.EntryHashes.Keys | Where-Object { $_ -match '^CanvasApps/[^/]+_CodeAppPackages/' })
    if ($candidateFiles.Count -eq 0) {
        foreach ($path in $configuredPaths) {
            $unsupported.Add([pscustomobject]@{
                    Type = 'CodeApp'; ConfigPath = "solutions.$SolutionName.codeApps"; Name = $path
                    Reason = 'The candidate package contains no Code App package files for the configured project.'
                })
        }
        return [pscustomobject]@{ Status = 'NotAssessed'; Operations = @(); UnsupportedItems = @($unsupported.ToArray()) }
    }

    $expectedSnapshot = if ($LivePackageAvailable -and $null -ne $LiveSnapshot) { $LiveSnapshot } else { $BaselineSnapshot }
    $comparisonBasis = if ($LivePackageAvailable -and $null -ne $LiveSnapshot) { 'Live target package' } else { 'Last deployed BUILD package' }
    if ($null -eq $expectedSnapshot) {
        foreach ($path in $configuredPaths) {
            $unsupported.Add([pscustomobject]@{
                    Type = 'CodeApp'; ConfigPath = "solutions.$SolutionName.codeApps"; Name = $path
                    Reason = 'No live package or deployed baseline is available to compare Code App content.'
                })
        }
        return [pscustomobject]@{ Status = 'NotAssessed'; Operations = @(); UnsupportedItems = @($unsupported.ToArray()) }
    }

    $packageChanges = @(
        Compare-AnalysisPackageEntry -Expected $expectedSnapshot.EntryHashes -Actual $CandidateSnapshot.EntryHashes |
            Where-Object Path -match '^CanvasApps/[^/]+_CodeAppPackages/'
    )
    foreach ($change in $packageChanges) {
        $operation = switch ($change.Change) { 'Added' { 'Create' } 'Changed' { 'Update' } 'Removed' { 'Delete' } }
        $operations.Add([pscustomobject]@{
                Type = 'CodeApp'
                Solution = $SolutionName
                Name = [string]$change.Path
                Operation = $operation
                Path = [string]$change.Path
                ComparisonBasis = $comparisonBasis
                Reason = 'The Code App package file differs from the comparison package.'
            })
    }
    if (-not ($LivePackageAvailable -and $null -ne $LiveSnapshot)) {
        foreach ($path in $configuredPaths) {
            $unsupported.Add([pscustomobject]@{
                    Type = 'CodeApp'; ConfigPath = "solutions.$SolutionName.codeApps"; Name = $path
                    Reason = 'The target Canvas App package is not readable through the Dataverse API; listed Code App file changes compare the candidate with the deployed BUILD baseline.'
                })
        }
    }
    [pscustomobject]@{
        Status = if ($unsupported.Count -gt 0) { 'PartiallyAssessed' } else { 'Assessed' }
        Operations = @($operations.ToArray())
        UnsupportedItems = @($unsupported.ToArray())
    }
}

function Get-AnalysisComponentLayer {
    [OutputType([object[]])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Connection,
        [Parameter()][AllowEmptyCollection()][object[]]$Components = @()
    )

    $unmanagedLayers = [System.Collections.Generic.List[object]]::new()
    $seenComponentIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($component in @($Components)) {
        $componentId = [string]$component.objectid
        if ([string]::IsNullOrWhiteSpace($componentId) -or -not $seenComponentIds.Add($componentId)) {
            continue
        }

        $layers = @(Get-DataverseRecord `
                -Connection $Connection `
                -TableName 'msdyn_componentlayer' `
                -Columns @('msdyn_componentid', 'msdyn_solutioncomponentname', 'msdyn_solutionname', 'msdyn_order') `
                -FilterValues @{ msdyn_componentid = $componentId })
        foreach ($layer in $layers) {
            $solutionName = [string]$layer.msdyn_solutionname
            if ($solutionName -notmatch '^(?i:active|unmanaged)$') {
                continue
            }
            $unmanagedLayers.Add([pscustomobject]@{
                    ComponentName = [string]$layer.msdyn_solutioncomponentname
                    LayerName     = $solutionName
                    TypeId        = [string]$component.componenttype
                    ComponentId   = $componentId
                })
        }
    }

    return @($unmanagedLayers.ToArray() | Sort-Object ComponentName, LayerName -Unique)
}

function ConvertTo-AnalysisComponentFinding {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)]$Component
    )
    return [pscustomobject]@{
        Kind = $Kind
        Type = [string]$Component.Type
        TypeId = [string]$Component.Type
        Name = [string]$Component.Name
        ComponentId = [string]$Component.ObjectId
    }
}

function ConvertTo-AnalysisComponentTypeId {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Value)

    $number = [decimal]0
    $isNumeric = [decimal]::TryParse(
        [string]$Value,
        [Globalization.NumberStyles]::Number,
        [Globalization.CultureInfo]::InvariantCulture,
        [ref]$number
    )
    if (-not $isNumeric -or $number -lt 0 -or $number -ne [decimal]::Truncate($number)) {
        return ''
    }
    return ([int]$number).ToString([Globalization.CultureInfo]::InvariantCulture)
}

function Get-AnalysisComponentTypeName {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$TypeId)

    $componentTypeNames = @{
        '1' = 'Entity'; '2' = 'Attribute'; '3' = 'Relationship'; '4' = 'Attribute Picklist Value'
        '5' = 'Attribute Lookup Value'; '6' = 'View Attribute'; '7' = 'Localized Label'
        '8' = 'Relationship Extra Condition'; '9' = 'Option Set'; '10' = 'Entity Relationship'
        '11' = 'Entity Relationship Role'; '12' = 'Entity Relationship Relationships'
        '13' = 'Managed Property'; '14' = 'Entity Key'; '16' = 'Privilege'
        '17' = 'Privilege Object Type Code'; '18' = 'Index'; '20' = 'Role'
        '21' = 'Role Privilege'; '22' = 'Display String'; '23' = 'Display String Map'
        '24' = 'Form'; '25' = 'Organization'; '26' = 'Saved Query'; '29' = 'Workflow'
        '31' = 'Report'; '32' = 'Report Entity'; '33' = 'Report Category'
        '34' = 'Report Visibility'; '35' = 'Attachment'; '36' = 'Email Template'
        '37' = 'Contract Template'; '38' = 'KB Article Template'; '39' = 'Mail Merge Template'
        '44' = 'Duplicate Rule'; '45' = 'Duplicate Rule Condition'; '46' = 'Entity Map'
        '47' = 'Attribute Map'; '48' = 'Ribbon Command'; '49' = 'Ribbon Context Group'
        '50' = 'Ribbon Customization'; '52' = 'Ribbon Rule'; '53' = 'Ribbon Tab To Command Map'
        '55' = 'Ribbon Diff'; '59' = 'Saved Query Visualization'; '60' = 'System Form'
        '61' = 'Web Resource'; '62' = 'Site Map'; '63' = 'Connection Role'
        '64' = 'Complex Control'; '65' = 'Hierarchy Rule'; '66' = 'Custom Control'
        '68' = 'Custom Control Default Config'; '70' = 'Field Security Profile'
        '71' = 'Field Permission'; '90' = 'Plugin Type'; '91' = 'Plugin Assembly'
        '92' = 'SDK Message Processing Step'; '93' = 'SDK Message Processing Step Image'
        '95' = 'Service Endpoint'; '150' = 'Routing Rule'; '151' = 'Routing Rule Item'
        '152' = 'SLA'; '153' = 'SLA Item'; '154' = 'Convert Rule'; '155' = 'Convert Rule Item'
        '161' = 'Mobile Offline Profile'; '162' = 'Mobile Offline Profile Item'
        '165' = 'Similarity Rule'; '166' = 'Data Source Mapping'; '201' = 'SDK Message'
        '202' = 'SDK Message Filter'; '203' = 'SDK Message Pair'; '204' = 'SDK Message Request'
        '205' = 'SDK Message Request Field'; '206' = 'SDK Message Response'
        '207' = 'SDK Message Response Field'; '208' = 'Import Map'; '210' = 'Web Wizard'
        '300' = 'Canvas App'; '371' = 'Connector'; '372' = 'Connector'
        '380' = 'Environment Variable Definition'; '381' = 'Environment Variable Value'
        '400' = 'AI Project Type'; '401' = 'AI Project'; '402' = 'AI Configuration'
        '430' = 'Entity Analytics Configuration'; '431' = 'Attribute Image Configuration'
        '432' = 'Entity Image Configuration'; '10039' = 'Plug-in Package'
    }

    $normalizedTypeId = ConvertTo-AnalysisComponentTypeId -Value $TypeId
    if ([string]::IsNullOrWhiteSpace($normalizedTypeId)) {
        $normalizedTypeId = $TypeId
    }
    if ($null -ne $script:analysisComponentTypeCatalog -and $script:analysisComponentTypeCatalog.ContainsKey($normalizedTypeId)) {
        return [string]$script:analysisComponentTypeCatalog[$normalizedTypeId].Name
    }
    if ($componentTypeNames.ContainsKey($normalizedTypeId)) {
        return $componentTypeNames[$normalizedTypeId]
    }
    return "Unknown component type ($normalizedTypeId)"
}

function Register-AnalysisComponentType {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TypeId,
        [Parameter(Mandatory)][string]$Source,
        [Parameter()][string]$Name = '',
        [Parameter()][switch]$KnownToDataverse
    )

    $normalizedTypeId = ConvertTo-AnalysisComponentTypeId -Value $TypeId
    if ([string]::IsNullOrWhiteSpace($normalizedTypeId)) {
        return
    }
    if (-not $script:analysisComponentTypeCatalog.ContainsKey($normalizedTypeId)) {
        $typeName = if ([string]::IsNullOrWhiteSpace($Name)) {
            Get-AnalysisComponentTypeName -TypeId $normalizedTypeId
        }
        else {
            $Name
        }
        $script:analysisComponentTypeCatalog[$normalizedTypeId] = [pscustomobject]@{
            TypeId                  = $normalizedTypeId
            Name                    = $typeName
            KnownToDataverse        = [bool]$KnownToDataverse
            Sources                 = @($Source)
        }
        return
    }

    $entry = $script:analysisComponentTypeCatalog[$normalizedTypeId]
    if ([string]::IsNullOrWhiteSpace([string]$Name) -eq $false -and
        ([string]$entry.Name -like "Unknown component type*")) {
        $entry.Name = $Name
    }
    if ($KnownToDataverse) {
        $entry.KnownToDataverse = $true
    }
    $entry.Sources = @(@($entry.Sources) + $Source | Sort-Object -Unique)
}

function Get-AnalysisMsdynComponentRow {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]$Connection,
        [Parameter(Mandatory)][ValidateSet('msdyn_solutioncomponentsummary', 'msdyn_solutioncomponentcountsummary')][string]$TableName,
        [Parameter()][AllowEmptyString()][string]$SolutionId = ''
    )

    $columns = if ($TableName -eq 'msdyn_solutioncomponentsummary') {
        @(
            'msdyn_componenttype', 'msdyn_componenttypename', 'msdyn_componentlogicalname',
            'msdyn_primaryentityname', 'msdyn_primaryidattribute', 'msdyn_objectid',
            'msdyn_displayname', 'msdyn_name', 'msdyn_solutionid', 'msdyn_uniquename'
        )
    }
    else {
        @(
            'msdyn_componenttype', 'msdyn_componentlogicalname', 'msdyn_primaryentityname',
            'msdyn_solutionid', 'msdyn_subtype', 'msdyn_total'
        )
    }
    $attributesXml = ($columns | ForEach-Object { "<attribute name='$_' />" }) -join ''
    $filterXml = if ($TableName -eq 'msdyn_solutioncomponentsummary' -and
        -not [string]::IsNullOrWhiteSpace($SolutionId)) {
        $escapedSolutionId = [System.Security.SecurityElement]::Escape($SolutionId)
        "<filter><condition attribute='msdyn_solutionid' operator='eq' value='$escapedSolutionId' /></filter>"
    }
    else {
        ''
    }
    $fetchXml = "<fetch top='5000'><entity name='$TableName'>$attributesXml$filterXml</entity></fetch>"
    return @(Get-DataverseRecord -Connection $Connection -FetchXml $fetchXml)
}

function Get-AnalysisComponentDefinitionRow {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)]$Connection)

    $columns = @(
        'solutioncomponenttype', 'objecttypecode', 'name', 'primaryentityname',
        'rootcomponent', 'rootattributename', 'parentattributename',
        'groupparentcomponenttype', 'viewabledescendentcomponenttype',
        'componentxpath', 'isviewable', 'isdisplayable', 'ismetadata'
    )
    $attributesXml = ($columns | ForEach-Object { "<attribute name='$_' />" }) -join ''
    $fetchXml = "<fetch top='5000'><entity name='solutioncomponentdefinition'>$attributesXml</entity></fetch>"
    return @(Get-DataverseRecord -Connection $Connection -FetchXml $fetchXml)
}

function Get-AnalysisComponentMapping {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Component,
        [Parameter(Mandatory)][string]$Source,
        [Parameter()][AllowEmptyCollection()][object[]]$EntityMetadata = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$SummaryRows = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$TypeSummaryRows = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$DefinitionRows = @()
    )

    $typeId = [string]$Component.Type
    $objectId = [string]$Component.ObjectId
    $normalizedObjectId = $objectId.Trim('{}').ToLowerInvariant()
    $entity = $null
    if ($typeId -eq '1') {
        if (-not [string]::IsNullOrWhiteSpace($objectId)) {
            $entity = $EntityMetadata |
                Where-Object { ([string]$_.MetadataId).Trim('{}') -ieq $normalizedObjectId } |
                Select-Object -First 1
        }
        if ($null -eq $entity) {
            $entity = $EntityMetadata |
                Where-Object { [string]$_.LogicalName -ieq [string]$Component.Name } |
                Select-Object -First 1
        }
    }

    $summary = $null
    if (-not [string]::IsNullOrWhiteSpace($objectId)) {
        $summary = $SummaryRows |
            Where-Object {
                (ConvertTo-AnalysisComponentTypeId -Value $_.msdyn_componenttype) -eq $typeId -and
                ([string]$_.msdyn_objectid).Trim('{}') -ieq $normalizedObjectId
            } |
            Select-Object -First 1
    }
    if ($null -eq $summary -and -not [string]::IsNullOrWhiteSpace([string]$Component.Name)) {
        $summaryMatches = @(
            $SummaryRows |
                Where-Object {
                    (ConvertTo-AnalysisComponentTypeId -Value $_.msdyn_componenttype) -eq $typeId -and
                    @(
                        [string]$_.msdyn_displayname
                        [string]$_.msdyn_name
                        [string]$_.msdyn_uniquename
                    ) -contains [string]$Component.Name
                }
        )
        if ($summaryMatches.Count -eq 1) {
            $summary = $summaryMatches[0]
        }
    }

    $typeSummary = $null
    if ($null -eq $summary -and $null -eq $entity) {
        $typeSummaryTables = @(
            $TypeSummaryRows |
                Where-Object {
                    (ConvertTo-AnalysisComponentTypeId -Value $_.msdyn_componenttype) -eq $typeId -and
                    -not [string]::IsNullOrWhiteSpace([string]$_.msdyn_primaryentityname)
                } |
                ForEach-Object { [string]$_.msdyn_primaryentityname } |
                Sort-Object -Unique
        )
        if ($typeSummaryTables.Count -eq 1) {
            $typeSummary = $TypeSummaryRows |
                Where-Object {
                    (ConvertTo-AnalysisComponentTypeId -Value $_.msdyn_componenttype) -eq $typeId -and
                    [string]$_.msdyn_primaryentityname -ieq $typeSummaryTables[0]
                } |
                Select-Object -First 1
        }
    }

    $componentDefinition = $null
    if ($null -eq $summary -and $null -eq $typeSummary -and $null -eq $entity) {
        $definitionTables = @(
            $DefinitionRows |
                Where-Object {
                    (ConvertTo-AnalysisComponentTypeId -Value $_.solutioncomponenttype) -eq $typeId -and
                    -not [string]::IsNullOrWhiteSpace([string]$_.primaryentityname)
                } |
                ForEach-Object { [string]$_.primaryentityname } |
                Sort-Object -Unique
        )
        if ($definitionTables.Count -eq 1) {
            $componentDefinition = $DefinitionRows |
                Where-Object {
                    (ConvertTo-AnalysisComponentTypeId -Value $_.solutioncomponenttype) -eq $typeId -and
                    [string]$_.primaryentityname -ieq $definitionTables[0]
                } |
                Select-Object -First 1
        }
    }

    $componentTypeEntity = $null
    if ($null -eq $summary -and $null -eq $typeSummary -and
        $null -eq $componentDefinition -and $null -eq $entity) {
        $normalizedTypeName = [regex]::Replace(
            (Get-AnalysisComponentTypeName -TypeId $typeId),
            '[^a-zA-Z0-9]',
            ''
        ).ToLowerInvariant()
        $matchingEntities = @(
            foreach ($metadata in $EntityMetadata) {
                $objectTypeCodeProperty = $metadata.PSObject.Properties['ObjectTypeCode']
                if ($null -eq $objectTypeCodeProperty -or [string]$objectTypeCodeProperty.Value -cne $typeId) {
                    continue
                }
                $metadataNames = @()
                foreach ($nameProperty in @('LogicalName', 'SchemaName')) {
                    $property = $metadata.PSObject.Properties[$nameProperty]
                    if ($null -ne $property) {
                        $metadataNames += [string]$property.Value
                    }
                }
                $displayNameProperty = $metadata.PSObject.Properties['DisplayName']
                if ($null -ne $displayNameProperty -and $null -ne $displayNameProperty.Value) {
                    $localizedLabelProperty = $displayNameProperty.Value.PSObject.Properties['UserLocalizedLabel']
                    if ($null -ne $localizedLabelProperty -and $null -ne $localizedLabelProperty.Value) {
                        $labelProperty = $localizedLabelProperty.Value.PSObject.Properties['Label']
                        if ($null -ne $labelProperty) {
                            $metadataNames += [string]$labelProperty.Value
                        }
                    }
                }
                $normalizedMetadataNames = @(
                    $metadataNames |
                        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                        ForEach-Object { [regex]::Replace($_, '[^a-zA-Z0-9]', '').ToLowerInvariant() }
                )
                if ($normalizedMetadataNames -contains $normalizedTypeName) {
                    $metadata
                }
            }
        )
        if ($matchingEntities.Count -eq 1) {
            $componentTypeEntity = $matchingEntities[0]
        }
    }

    $tableName = if ($null -ne $entity) {
        [string]$entity.LogicalName
    }
    elseif ($null -ne $summary) {
        [string]$summary.msdyn_primaryentityname
    }
    elseif ($null -ne $componentDefinition) {
        [string]$componentDefinition.primaryentityname
    }
    elseif ($null -ne $typeSummary) {
        [string]$typeSummary.msdyn_primaryentityname
    }
    elseif ($null -ne $componentTypeEntity) {
        [string]$componentTypeEntity.LogicalName
    }
    else {
        ''
    }
    if ($null -eq $entity -and -not [string]::IsNullOrWhiteSpace($tableName)) {
        $entity = $EntityMetadata |
            Where-Object { [string]$_.LogicalName -ieq $tableName } |
            Select-Object -First 1
    }

    $primaryNameAttribute = if ($null -ne $entity) { [string]$entity.PrimaryNameAttribute } else { '' }
    $primaryIdAttribute = if ($null -ne $entity) { [string]$entity.PrimaryIdAttribute } else { '' }
    if ($null -ne $summary) {
        if ([string]::IsNullOrWhiteSpace($primaryIdAttribute)) {
            $primaryIdAttribute = [string]$summary.msdyn_primaryidattribute
        }
    }
    elseif ($null -ne $typeSummary) {
        if ([string]::IsNullOrWhiteSpace($primaryIdAttribute)) {
            $primaryIdAttribute = [string]$typeSummary.msdyn_primaryidattribute
        }
    }
    $mappingSource = if ($null -ne $entity -and $typeId -eq '1') {
        'EntityMetadata'
    }
    elseif ($null -ne $summary -and -not [string]::IsNullOrWhiteSpace($tableName)) {
        'msdyn_solutioncomponentsummary + EntityMetadata'
    }
    elseif ($null -ne $componentDefinition -and -not [string]::IsNullOrWhiteSpace($tableName)) {
        'solutioncomponentdefinition + EntityMetadata'
    }
    elseif ($null -ne $typeSummary -and -not [string]::IsNullOrWhiteSpace($tableName)) {
        'msdyn_solutioncomponentcountsummary + EntityMetadata'
    }
    elseif ($null -ne $componentTypeEntity -and -not [string]::IsNullOrWhiteSpace($tableName)) {
        'componenttype + EntityMetadata.ObjectTypeCode'
    }
    else {
        'Manifest identity'
    }

    [pscustomobject]@{
        Source                = $Source
        TypeId                = $typeId
        TypeName              = Get-AnalysisComponentTypeName -TypeId $typeId
        ComponentName         = [string]$Component.Name
        DataverseTable        = $tableName
        PrimaryNameAttribute  = $primaryNameAttribute
        PrimaryIdAttribute    = $primaryIdAttribute
        ComponentId           = $objectId
        RecordUrl             = if ($Source -eq 'Live') {
            Get-AnalysisDataverseRecordUrl `
                -EnvironmentUrl $env:DATAVERSE_URL `
                -TableName $tableName `
                -RecordId $objectId
        }
        else {
            ''
        }
        MappingSource         = $mappingSource
        MappingStatus         = if (-not [string]::IsNullOrWhiteSpace($tableName) -and -not [string]::IsNullOrWhiteSpace($primaryNameAttribute)) {
            'Mapped'
        }
        else {
            'IdentityOnly'
        }
        IdentityStatus        = if ($Component.Comparable) { 'Comparable' } else { 'MissingIdentity' }
        TargetComparisonStatus = 'NotEvaluated'
    }
}

function ConvertTo-AnalysisMarkdownCell {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$Text = '')

    return $Text.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('|', '\|').Replace("`r", ' ').Replace("`n", ' ')
}

function Get-AnalysisMarkdownRecordLink {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Item)

    $recordUrlProperty = $Item.PSObject.Properties['RecordUrl']
    if ($null -eq $recordUrlProperty -or [string]::IsNullOrWhiteSpace([string]$recordUrlProperty.Value)) {
        return '-'
    }
    return "[Open in Dataverse]($($recordUrlProperty.Value))"
}

function Get-AnalysisFindingDescription {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Finding)

    $name = if ($Finding.PSObject.Properties['Name']) { [string]$Finding.Name } else { '' }
    $type = if ($Finding.PSObject.Properties['Type']) { [string]$Finding.Type } else { '' }
    switch ([string]$Finding.Kind) {
        'UnmanagedLayer' { return "Unmanaged customization on '$($Finding.ComponentName)' in the '$($Finding.LayerName)' layer." }
        'InstalledVersionDiffersFromBaseline' { return "Installed version $($Finding.Actual) differs from deployed BUILD version $($Finding.Expected)." }
        'SolutionNotInstalled' { return 'The configured solution is not installed in this environment.' }
        'LiveComponentAddedSinceBaseline' { return "Live component '$name' (type $type) is not in the deployed baseline." }
        'LiveComponentMissingFromBaseline' { return "Baseline component '$name' (type $type) is not present in the live solution." }
        'ComponentAddedInCandidate' { return "Candidate adds component '$name' (type $type) compared with the deployed BUILD." }
        'ComponentRemovedInCandidate' { return "Candidate removes component '$name' (type $type) compared with the deployed BUILD." }
        'ComponentAddedByCandidate' { return "Candidate may add component '$name' (type $type) to the live environment." }
        'ComponentRemovedByCandidate' { return "Candidate may remove component '$name' (type $type) from the live environment." }
        'CandidateVersionOlderThanInstalled' { return 'Candidate solution version is older than the installed version.' }
        'MissingDependencyInCandidate' { return "Candidate is missing dependency '$($Finding.Name)' (type $($Finding.Type)), required by '$($Finding.Parent)'." }
        'NoBaselinePackage' { return 'No deployed package was found for this solution, so drift against a prior deployment cannot be assessed.' }
        'SolutionRemovedFromCandidate' { return 'The previously deployed solution is absent from the candidate BUILD.' }
        'SolutionPackageMissing' { return 'No package for this configured solution was found in the baseline or candidate BUILD.' }
        { $_ -in 'CandidatePackageContentDiffersFromBaseline', 'LivePackageContentDiffersFromBaseline', 'CandidatePackageContentDiffersFromLive' } {
            $files = @($Finding.Files)
            $paths = @($files | ForEach-Object { [string]$_.Path } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $fileSummary = if ($paths.Count -eq 0) { "$($files.Count) file(s)" } else { ($paths | Select-Object -First 3) -join ', ' }
            if ($paths.Count -gt 3) { $fileSummary += ", and $($paths.Count - 3) more" }
            $explanation = [string]$Finding.Reason
            if ([string]::IsNullOrWhiteSpace($explanation)) { $explanation = 'Package file differences are advisory and do not simulate an import.' }
            return "$explanation Files: $fileSummary."
        }
        default {
            $description = [string]$Finding.Reason
            if ([string]::IsNullOrWhiteSpace($description)) {
                $description = [regex]::Replace([string]$Finding.Kind, '(?<!^)([A-Z])', ' $1')
            }
            return $description
        }
    }
}

function Get-AnalysisMarkdownSummary {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Report)

    $lines = [System.Collections.Generic.List[string]]::new()
    $baselineId = [string]$Report.Builds.Baseline.Id
    if ([string]::IsNullOrWhiteSpace($baselineId)) { $baselineId = 'Not recorded' } else { $baselineId = "BUILD $baselineId" }
    $candidateId = [string]$Report.Builds.Candidate.Id
    if ([string]::IsNullOrWhiteSpace($candidateId)) { $candidateId = 'Unknown' } else { $candidateId = "BUILD $candidateId" }
    $driftSummary = switch ([string]$Report.Drift.Status) {
        'Assessed' { "**Assessed** - $($Report.Drift.ConfirmedFindingCount) confirmed" }
        'PartiallyAssessed' { "**Partially assessed** - $($Report.Drift.ConfirmedFindingCount) confirmed" }
        'NotAssessed' { '**Not assessed** - no deployed baseline' }
        default { "**$($Report.Drift.Status)**" }
    }
    $dataCounts = $Report.DeploymentImpact.Data.Counts
    $dataChanges = [int]$dataCounts.Create + [int]$dataCounts.Update + [int]$dataCounts.Delete + [int]$dataCounts.Deactivate
    $impactSummary = "**$($Report.DeploymentImpact.Status)** - $($Report.DeploymentImpact.PossibleRiskCount) possible risks; $dataChanges data record changes"

    $lines.Add("# Environment analysis: $(ConvertTo-AnalysisMarkdownCell ([string]$Report.EnvironmentName))")
    $lines.Add('')
    $lines.Add("> Read-only assessment generated $($Report.GeneratedAtUtc). No Dataverse changes were made.")
    $lines.Add('')
    $lines.Add('| Baseline (last deployed) | Candidate (latest successful) | Drift | Deployment impact |')
    $lines.Add('|---|---|---|---|')
    $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $baselineId) | $(ConvertTo-AnalysisMarkdownCell $candidateId) | $(ConvertTo-AnalysisMarkdownCell $driftSummary) | $(ConvertTo-AnalysisMarkdownCell $impactSummary) |")
    $lines.Add('')
    $lines.Add('**How to read this:** drift describes observed differences from the deployed baseline. Deployment impact lists possible candidate changes; it is advisory, not an import simulation.')
    $lines.Add('')
    $lines.Add('## Drift')
    $lines.Add('')
    if ([string]$Report.Drift.Status -eq 'NotAssessed') {
        $lines.Add('No deployed baseline is available, so environment drift could not be assessed.')
    }
    else {
        $lines.Add('Observed environment findings compared with the last deployed BUILD:')
        $lines.Add('')
        foreach ($solution in @($Report.Drift.Solutions)) {
            $lines.Add("### $(ConvertTo-AnalysisMarkdownCell ([string]$solution.Solution))")
            $lines.Add('')
            $findings = @($solution.ConfirmedFindings) + @($solution.PossibleRisks)
            if ($findings.Count -eq 0) {
                $lines.Add('No differences or advisory drift risks were reported.')
            }
            else {
                $lines.Add('| Finding | Brief explanation | Target record |')
                $lines.Add('|---|---|---|')
                foreach ($finding in $findings) {
                    $recordLink = Get-AnalysisMarkdownRecordLink -Item $finding
                    $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$finding.Kind)) | $(ConvertTo-AnalysisMarkdownCell (Get-AnalysisFindingDescription -Finding $finding)) | $recordLink |")
                }
            }
            $lines.Add('')
        }
    }
    $lines.Add('## Deployment impact')
    $lines.Add('')
    $lines.Add('Possible effects of deploying the candidate to this environment:')
    $lines.Add('')
    if ([string]$Report.DeploymentImpact.Status -eq 'NotAssessed') {
        $lines.Add('Candidate impact could not be assessed because no configured solution package was available.')
    }
    else {
        foreach ($solution in @($Report.DeploymentImpact.Solutions)) {
            $lines.Add("### $(ConvertTo-AnalysisMarkdownCell ([string]$solution.Solution))")
            $lines.Add('')
            if (@($solution.PossibleRisks).Count -eq 0) {
                $lines.Add('No candidate impact risks were reported.')
            }
            else {
                $lines.Add('| Potential change | Brief explanation |')
                $lines.Add('|---|---|')
                foreach ($risk in @($solution.PossibleRisks)) {
                    $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$risk.Kind)) | $(ConvertTo-AnalysisMarkdownCell (Get-AnalysisFindingDescription -Finding $risk)) |")
                }
            }
            $lines.Add('')
        }
    }
    $dataImpact = $Report.DeploymentImpact.Data
    $dataCounts = $dataImpact.Counts
    $lines.Add('### Configuration data')
    $lines.Add('')
    if ([string]$dataImpact.Status -eq 'NotConfigured') {
        $lines.Add('No declarative configuration data is configured.')
    }
    else {
        $lines.Add("Assessment: **$($dataImpact.Status)**. Only record identity keys and changed column names are shown; other record values are omitted.")
        $lines.Add('')
        $lines.Add('| Create | Update | Delete | Deactivate | Unassessed |')
        $lines.Add('|---:|---:|---:|---:|---:|')
        $lines.Add("| $($dataCounts.Create) | $($dataCounts.Update) | $($dataCounts.Delete) | $($dataCounts.Deactivate) | $($dataCounts.Unassessed) |")
        $lines.Add('')
        $dataOperations = @($dataImpact.Operations)
        if ($dataOperations.Count -eq 0) {
            $lines.Add('No declarative record changes were identified.')
        }
        else {
            $lines.Add('| Operation | Table | Record | Changed columns | Source | Explanation | Target record |')
            $lines.Add('|---|---|---|---|---|---|---|')
            foreach ($operation in $dataOperations) {
                $changedColumns = @($operation.ChangedColumns) -join ', '
                $recordLink = Get-AnalysisMarkdownRecordLink -Item $operation
                $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Operation)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Table)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Record)) | $(ConvertTo-AnalysisMarkdownCell $changedColumns) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Source)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Reason)) | $recordLink |")
            }
        }
    }
    $lines.Add('')
    $settingsImpact = $Report.DeploymentImpact.Settings
    $lines.Add('### Environment settings')
    $lines.Add('')
    $lines.Add("Assessment: **$($settingsImpact.Status)**. Setting values are never included in the report. Post-deployment maps take precedence over pre-deployment maps.")
    $lines.Add('')
    $settingOperations = @($settingsImpact.Operations)
    if ($settingOperations.Count -eq 0) {
        $lines.Add('No configured setting changes were identified.')
    }
    else {
        $lines.Add('| Type | Operation | Setting | Configuration source | Explanation |')
        $lines.Add('|---|---|---|---|---|')
        foreach ($operation in $settingOperations) {
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Type)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Operation)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Name)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Source)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Reason)) |")
        }
    }
    $runtimeImpact = $Report.DeploymentImpact.RuntimeValues
    $lines.Add('')
    $lines.Add('### Environment variables and connection references')
    $lines.Add('')
    $lines.Add("Assessment: **$($runtimeImpact.Status)**. Candidate values, current values, connection IDs and secret material are compared in memory and never written to the report.")
    $lines.Add('')
    $runtimeOperations = @($runtimeImpact.Operations)
    if ($runtimeOperations.Count -eq 0) {
        $lines.Add('No candidate runtime values were supplied for comparison.')
    }
    else {
        $lines.Add('| Type | Operation | Schema name | Explanation |')
        $lines.Add('|---|---|---|---|')
        foreach ($operation in $runtimeOperations) {
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Type)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Operation)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Name)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Reason)) |")
        }
    }
    $siteImpact = $Report.DeploymentImpact.Sites
    $lines.Add('')
    $lines.Add('### Power Pages sites')
    $lines.Add('')
    $lines.Add("Assessment: **$($siteImpact.Status)**. File paths are compared after a read-only PAC download; file contents and site IDs are omitted. Classic-site deletion manifests are listed as unassessed until their record deletions can be resolved.")
    $lines.Add('')
    $siteOperations = @($siteImpact.Operations)
    if ($siteOperations.Count -eq 0) {
        $lines.Add('No configured Power Pages site changes were identified.')
    }
    else {
        $lines.Add('| Type | Operation | Site | Content path | Explanation |')
        $lines.Add('|---|---|---|---|---|')
        foreach ($operation in $siteOperations) {
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Type)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Operation)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Name)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Path)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Reason)) |")
        }
    }
    $codeApps = $Report.DeploymentImpact.CodeApps
    $lines.Add('')
    $lines.Add('### Code Apps')
    $lines.Add('')
    $lines.Add("Assessment: **$($codeApps.Status)**. Code App package files are compared with the live exported solution when available, otherwise with the last deployed BUILD package; the report identifies the comparison basis.")
    $lines.Add('')
    $codeAppOperations = @($codeApps.Operations)
    if ($codeAppOperations.Count -eq 0) {
        $lines.Add('No Code App package file changes were identified.')
    }
    else {
        $lines.Add('| Operation | Package file | Comparison basis | Explanation |')
        $lines.Add('|---|---|---|---|')
        foreach ($operation in $codeAppOperations) {
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Operation)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Path)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.ComparisonBasis)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Reason)) |")
        }
    }
    $lines.Add('')
    $componentUpdates = @($Report.DeploymentImpact.ComponentUpdates)
    $lines.Add('### Solution component updates not compared')
    $lines.Add('')
    $lines.Add('Root-component additions and removals are compared by identity. Package file changes cannot yet be attributed reliably to individual component updates.')
    $lines.Add('')
    if ($componentUpdates.Count -eq 0) {
        $lines.Add('No shared root components have package-content changes requiring update attribution.')
    }
    else {
        $lines.Add('| Solution | Component type | Possible update candidates | Changed package files | Status |')
        $lines.Add('|---|---|---|---|---|')
        foreach ($update in $componentUpdates) {
            $components = @($update.Components) -join ', '
            $files = @($update.Files | ForEach-Object { [string]$_.Path }) -join ', '
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$update.Solution)) | $(ConvertTo-AnalysisMarkdownCell ("$($update.Name) ($($update.TypeId))")) | $(ConvertTo-AnalysisMarkdownCell $components) | $(ConvertTo-AnalysisMarkdownCell $files) | Not assessed |")
        }
    }
    $lines.Add('')
    $lines.Add('## Solution manifest component coverage')
    $lines.Add('')
    $knownTypeCount = [int]$Report.ComponentTypeCoverage.KnownTypeCount
    $observedTypeCount = [int]$Report.ComponentTypeCoverage.ObservedTypeCount
    $countSummaryRows = [int]$Report.ComponentTypeCoverage.CountSummaryRows
    $instanceSummaryRows = [int]$Report.ComponentTypeCoverage.InstanceSummaryRows
    $identityCount = [int]$Report.ComponentTypeCoverage.IdentityComparableCount
    $manifestCount = [int]$Report.ComponentTypeCoverage.ManifestRootComponentCount
    $identityCoverage = [math]::Round([double]$Report.ComponentTypeCoverage.IdentityCoveragePercent, 2)
    $targetComparedCount = [int]$Report.ComponentTypeCoverage.TargetComparedCount
    $targetUncomparedCount = [int]$Report.ComponentTypeCoverage.TargetUncomparedCount
    $targetComparisonCoverage = [math]::Round([double]$Report.ComponentTypeCoverage.TargetComparisonCoveragePercent, 2)
    $definitionRows = [int]$Report.ComponentTypeCoverage.DefinitionRows
    $lines.Add("The report catalogs $knownTypeCount component types from Dataverse metadata and $observedTypeCount types including those observed in manifests. It read $definitionRows `solutioncomponentdefinition` rows, $countSummaryRows `msdyn_solutioncomponentcountsummary` type rows and $instanceSummaryRows `msdyn_solutioncomponentsummary` instance rows for optional mapping enrichment. Manifest identity coverage is $identityCount of $manifestCount root entries ($identityCoverage%). Target comparison coverage is $targetComparedCount of $manifestCount entries ($targetComparisonCoverage%); $targetUncomparedCount entries could not be compared against the target. Package identities use type and object ID, or type and schema name when the ID is absent. Managed live comparison requires object IDs; entries without a usable identity are listed as unassessed.")
    $lines.Add('')
    $lines.Add('`msdyn_solutioncomponentsummary` enriches a component with its backing table and that table''s primary name column when the environment has a matching summary row. Missing enrichment does not exclude the component from identity comparison.')
    $lines.Add('')
    $componentMappings = @($Report.ComponentMappings)
    if ($componentMappings.Count -eq 0) {
        $lines.Add('No root components were listed in the available solution manifests.')
    }
    else {
        $lines.Add('| Solution | Source | Component type | Component | Dataverse table | Record name column | Identity / mapping | Target comparison | Target record |')
        $lines.Add('|---|---|---|---|---|---|---|---|---|')
        foreach ($mapping in $componentMappings) {
            $tableName = if ([string]::IsNullOrWhiteSpace([string]$mapping.DataverseTable)) { 'Not resolved' } else { [string]$mapping.DataverseTable }
            $nameAttribute = if ([string]::IsNullOrWhiteSpace([string]$mapping.PrimaryNameAttribute)) { 'Not resolved' } else { [string]$mapping.PrimaryNameAttribute }
            $coverage = "$($mapping.IdentityStatus); $($mapping.MappingStatus)"
            $recordLink = Get-AnalysisMarkdownRecordLink -Item $mapping
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$mapping.Solution)) | $(ConvertTo-AnalysisMarkdownCell ([string]$mapping.Source)) | $(ConvertTo-AnalysisMarkdownCell ("$($mapping.TypeName) ($($mapping.TypeId))")) | $(ConvertTo-AnalysisMarkdownCell ([string]$mapping.ComponentName)) | $(ConvertTo-AnalysisMarkdownCell $tableName) | $(ConvertTo-AnalysisMarkdownCell $nameAttribute) | $(ConvertTo-AnalysisMarkdownCell $coverage) | $(ConvertTo-AnalysisMarkdownCell ([string]$mapping.TargetComparisonStatus)) | $recordLink |")
        }
    }
    $lines.Add('## Unsupported component types')
    $lines.Add('')
    $lines.Add('These observed solution types have incomplete comparison support. Missing table/name enrichment does not prevent generic identity comparison; component content update attribution is listed above.')
    $lines.Add('')
    $unsupportedTypes = @($Report.UnsupportedComponentTypes)
    if ($unsupportedTypes.Count -eq 0) {
        $lines.Add('No unsupported component types were observed.')
    }
    else {
        $lines.Add('| Solution | Component type | Count | Observed in | Comparison |')
        $lines.Add('|---|---|---:|---|---|')
        foreach ($componentType in $unsupportedTypes) {
            $sources = @($componentType.Sources) -join ', '
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$componentType.Solution)) | $(ConvertTo-AnalysisMarkdownCell ("$($componentType.Name) ($($componentType.TypeId))")) | $($componentType.Count) | $(ConvertTo-AnalysisMarkdownCell $sources) | $(ConvertTo-AnalysisMarkdownCell ([string]$componentType.Comparison)) |")
        }
    }
    $lines.Add('')
    $configuredItems = @($Report.UnsupportedConfiguredComponents)
    $lines.Add('## Other configured items not fully compared')
    $lines.Add('')
    $lines.Add('These configured items still have unassessed effects. Successfully compared settings, runtime values, Code App package files and Power Pages site files are listed in the sections above.')
    $lines.Add('')
    if ($configuredItems.Count -eq 0) {
        $lines.Add('No additional configured deployment items were found.')
    }
    else {
        $lines.Add('| Type | Configuration path | Configured item | Why it is not compared |')
        $lines.Add('|---|---|---|---|')
        foreach ($item in $configuredItems) {
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$item.Type)) | $(ConvertTo-AnalysisMarkdownCell ([string]$item.ConfigPath)) | $(ConvertTo-AnalysisMarkdownCell ([string]$item.Name)) | $(ConvertTo-AnalysisMarkdownCell ([string]$item.Reason)) |")
        }
    }
    $lines.Add('')
    $lines.Add('The full machine-readable report is available as `environment-analysis-report.json`.')
    return $lines -join "`n"
}

$artifactDirectories = @($CandidateArtifactsPath)
if (-not [string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
    $artifactDirectories += $BaselineArtifactsPath
}
foreach ($directory in $artifactDirectories) {
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        throw "BUILD artifact directory was not found: $directory"
    }
}
if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
    throw 'EnvironmentName must not be empty.'
}
if ([string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
    throw 'DATAVERSE_URL is not set. Connect to the intended Dataverse environment before running environment analysis.'
}
if (-not [string]::IsNullOrWhiteSpace($env:ALM_ENVIRONMENT_NAME) -and $env:ALM_ENVIRONMENT_NAME -cne $EnvironmentName) {
    throw "EnvironmentName '$EnvironmentName' does not match ALM_ENVIRONMENT_NAME '$($env:ALM_ENVIRONMENT_NAME)'."
}

$baselineSolutions = if ([string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
    @()
}
else {
    @(Get-AnalysisSolutionName -ArtifactsPath $BaselineArtifactsPath)
}
$resolvedBaselineState = if (-not [string]::IsNullOrWhiteSpace($BaselineState)) {
    $BaselineState
}
elseif (-not [string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
    'Available'
}
else {
    'NoDeploymentRecorded'
}
$candidateSolutions = @(Get-AnalysisSolutionName -ArtifactsPath $CandidateArtifactsPath)
$solutionNames = @(
    @($baselineSolutions) + @($candidateSolutions) |
        Sort-Object -Unique |
        ForEach-Object { [string]$_ }
)
$connection = Get-DataverseConnection -GetDefault
if ($null -eq $connection) {
    throw 'No default Dataverse connection is available. Connect to the target before running environment analysis.'
}
$script:analysisComponentTypeCatalog = @{}
$componentTypeMetadata = Get-DataverseAttributeMetadata `
    -EntityName 'solutioncomponent' `
    -AttributeName 'componenttype' `
    -Connection $connection
$componentTypeOptions = @($componentTypeMetadata.OptionSet.Options)
if ($componentTypeOptions.Count -eq 0) {
    throw 'Dataverse returned no component type options for solutioncomponent.componenttype.'
}
foreach ($option in $componentTypeOptions) {
    Register-AnalysisComponentType `
        -TypeId ([string]$option.Value) `
        -Name ([string]$option.Label.UserLocalizedLabel.Label) `
        -Source 'solutioncomponent.componenttype metadata' `
        -KnownToDataverse
}
$entityMetadata = @(
    Get-DataverseEntityMetadata `
        -Connection $connection `
        -ExcludeAttributes `
        -ExcludeRelationships `
        -ExcludePrivileges
)
$availableEntityNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($entity in $entityMetadata) {
    if (-not [string]::IsNullOrWhiteSpace([string]$entity.LogicalName)) {
        [void]$availableEntityNames.Add([string]$entity.LogicalName)
    }
}
$componentTypeCountRows = @()
$componentDefinitionRows = @()
$allComponentSummaryRowCount = 0
if ($availableEntityNames.Contains('solutioncomponentdefinition')) {
    $componentDefinitionRows = @(
        Get-AnalysisComponentDefinitionRow -Connection $connection
    )
    foreach ($row in $componentDefinitionRows) {
        Register-AnalysisComponentType `
            -TypeId ([string]$row.solutioncomponenttype) `
            -Source 'solutioncomponentdefinition' `
            -Name ([string]$row.name)
    }
}
if ($availableEntityNames.Contains('msdyn_solutioncomponentcountsummary')) {
    $componentTypeCountRows = @(
        Get-AnalysisMsdynComponentRow -Connection $connection -TableName 'msdyn_solutioncomponentcountsummary'
    )
    foreach ($row in $componentTypeCountRows) {
        Register-AnalysisComponentType `
            -TypeId ([string]$row.msdyn_componenttype) `
            -Source 'msdyn_solutioncomponentcountsummary'
    }
}
$dataImpact = Get-AnalysisDataImpact -ArtifactsPath $CandidateArtifactsPath -Connection $connection
$candidateConfiguration = Import-PowerShellDataFile -LiteralPath (Join-Path $CandidateArtifactsPath 'alm-config.psd1')
$configuredSettingImpact = Get-AnalysisConfiguredSettingImpact -Config $candidateConfiguration -Connection $connection
$runtimeValueImpact = Get-AnalysisRuntimeValueImpact -Connection $connection
$unsupportedConfiguredComponents = [System.Collections.Generic.List[object]]::new()
$unsupportedConfiguredComponents.AddRange([object[]]@(
        Get-AnalysisUnsupportedConfiguredComponent -Config $candidateConfiguration -DataUnsupportedItems $dataImpact.UnsupportedItems
    ))
$unsupportedConfiguredComponents.AddRange([object[]]$configuredSettingImpact.UnsupportedItems)
$unsupportedConfiguredComponents.AddRange([object[]]$runtimeValueImpact.UnsupportedItems)

$temporaryDirectory = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-analysis-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $temporaryDirectory -Force | Out-Null
$solutionReports = [System.Collections.Generic.List[object]]::new()
$codeAppImpacts = [System.Collections.Generic.List[object]]::new()
try {
    $siteImpact = Get-AnalysisConfiguredSiteImpact `
        -Config $candidateConfiguration `
        -ArtifactsPath $CandidateArtifactsPath `
        -Connection $connection `
        -TemporaryDirectory $temporaryDirectory
    $unsupportedConfiguredComponents.AddRange([object[]]$siteImpact.UnsupportedItems)

    foreach ($solutionName in $solutionNames) {
        $baselinePath = if ([string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
            ''
        }
        else {
            Get-AnalysisPackagePath -ArtifactsPath $BaselineArtifactsPath -SolutionName $solutionName
        }
        $candidatePath = Get-AnalysisPackagePath -ArtifactsPath $CandidateArtifactsPath -SolutionName $solutionName
        $baselineSnapshot = if (-not [string]::IsNullOrWhiteSpace($baselinePath) -and (Test-Path -LiteralPath $baselinePath -PathType Leaf)) {
            Get-AnalysisPackageSnapshot -Path $baselinePath
        }
        else {
            $null
        }
        $candidateSnapshot = if (Test-Path -LiteralPath $candidatePath -PathType Leaf) {
            Get-AnalysisPackageSnapshot -Path $candidatePath
        }
        else {
            $null
        }
        foreach ($snapshot in @($baselineSnapshot, $candidateSnapshot)) {
            if ($null -eq $snapshot) { continue }
            foreach ($component in $snapshot.Components) {
                Register-AnalysisComponentType -TypeId ([string]$component.Type) -Source 'Solution manifest'
            }
        }

        $confirmedFindings = [System.Collections.Generic.List[object]]::new()
        $possibleRisks = [System.Collections.Generic.List[object]]::new()
        $unassessedComponentUpdates = [System.Collections.Generic.List[object]]::new()
        $componentMappings = [System.Collections.Generic.List[object]]::new()
        $componentSummaryRows = @()
        $liveSolution = Get-DataverseRecord `
            -Connection $connection `
            -TableName 'solution' `
            -Columns @('solutionid', 'uniquename', 'version', 'ismanaged') `
            -FilterValues @{ uniquename = [string]$solutionName } |
            Select-Object -First 1

        $liveSnapshot = $null
        $livePackageAvailable = $false
        $unmanagedLayers = @()
        $liveComponentTypes = @()
        $unsupportedManagedComponentTypes = [System.Collections.Generic.List[object]]::new()
        if ($null -eq $liveSolution) {
            $confirmedFindings.Add([pscustomobject]@{ Kind = 'SolutionNotInstalled'; Name = $solutionName })
        }
        else {
            $componentSummaryRows = @()
            if ($availableEntityNames.Contains('msdyn_solutioncomponentsummary')) {
                $componentSummaryRows = @(
                    Get-AnalysisMsdynComponentRow `
                        -Connection $connection `
                        -TableName 'msdyn_solutioncomponentsummary' `
                        -SolutionId ([string]$liveSolution.solutionid)
                )
                $allComponentSummaryRowCount += $componentSummaryRows.Count
                foreach ($row in $componentSummaryRows) {
                    Register-AnalysisComponentType `
                        -TypeId ([string]$row.msdyn_componenttype) `
                        -Source 'msdyn_solutioncomponentsummary' `
                        -Name ([string]$row.msdyn_componenttypename)
                }
            }
            $components = @(
                Get-DataverseRecord `
                    -Connection $connection `
                    -TableName 'solutioncomponent' `
                    -Columns @('componenttype', 'objectid') `
                    -FilterValues @{ solutionid = $liveSolution.solutionid }
            )
            $liveComponentTypes = @(
                $components |
                    Group-Object { [string]$_.componenttype } |
                    ForEach-Object {
                        [pscustomobject]@{
                            TypeId = [string]$_.Name
                            Count  = $_.Count
                        }
                    }
            )
            foreach ($type in $liveComponentTypes) {
                Register-AnalysisComponentType `
                    -TypeId ([string]$type.TypeId) `
                    -Source 'Live solutioncomponent inventory'
            }
            $unmanagedLayers = @(Get-AnalysisComponentLayer -Connection $connection -Components $components)
            foreach ($layer in $unmanagedLayers) {
                $confirmedFindings.Add([pscustomobject]@{
                        Kind          = 'UnmanagedLayer'
                        ComponentName = $layer.ComponentName
                        LayerName     = $layer.LayerName
                        TypeId        = $layer.TypeId
                        ComponentId   = $layer.ComponentId
                    })
            }

            if ([bool]$liveSolution.ismanaged) {
                $packageComponents = @()
                if ($null -ne $baselineSnapshot) { $packageComponents += @($baselineSnapshot.Components) }
                if ($null -ne $candidateSnapshot) { $packageComponents += @($candidateSnapshot.Components) }
                $liveRootComponents = @(ConvertTo-AnalysisLiveComponent -Components $components -PackageComponents $packageComponents)
                $liveSnapshot = [pscustomobject]@{
                    Path                  = ''
                    Version               = [string]$liveSolution.version
                    Components            = $liveRootComponents
                    UnsupportedComponents = @()
                    MissingDependencies   = @()
                    EntryHashes           = $null
                }
                foreach ($typeGroup in @($packageComponents | Group-Object Type)) {
                    if (@($typeGroup.Group | Where-Object { [string]::IsNullOrWhiteSpace([string]$_.ObjectKey) }).Count -gt 0) {
                        $unsupportedManagedComponentTypes.Add([pscustomobject]@{
                                TypeId      = [string]$typeGroup.Name
                                Name        = Get-AnalysisComponentTypeName -TypeId ([string]$typeGroup.Name)
                                Count       = $typeGroup.Count
                                Sources     = @('Baseline', 'Candidate', 'ManagedLiveInventory')
                                Status      = 'NotComparedInLive'
                                Comparison  = 'Package root object IDs are required to compare a managed solution with live components'
                                Reason      = 'Managed solutions cannot be exported for package comparison, and one or more root components lack an object ID.'
                            })
                    }
                }
            }
            else {
                $liveExportPath = Join-Path $temporaryDirectory "$solutionName.zip"
                Export-DataverseSolution -Connection $connection -SolutionName $solutionName -Managed:$false -OutFile $liveExportPath
                $liveSnapshot = Get-AnalysisPackageSnapshot -Path $liveExportPath
                $livePackageAvailable = $true
            }

            if ($null -ne $baselineSnapshot -and
                -not [string]::IsNullOrWhiteSpace($baselineSnapshot.Version) -and
                -not [string]::IsNullOrWhiteSpace([string]$liveSolution.version) -and
                [string]$baselineSnapshot.Version -cne [string]$liveSolution.version) {
                $confirmedFindings.Add([pscustomobject]@{
                        Kind     = 'InstalledVersionDiffersFromBaseline'
                        Expected = [string]$baselineSnapshot.Version
                        Actual   = [string]$liveSolution.version
                    })
            }
        }

        foreach ($source in @(
                [pscustomobject]@{ Name = 'Baseline'; Snapshot = $baselineSnapshot }
                [pscustomobject]@{ Name = 'Candidate'; Snapshot = $candidateSnapshot }
                [pscustomobject]@{ Name = 'Live'; Snapshot = $liveSnapshot }
            )) {
            if ($null -eq $source.Snapshot) { continue }
            foreach ($component in $source.Snapshot.Components) {
                $componentMappings.Add((Get-AnalysisComponentMapping `
                        -Component $component `
                        -Source ([string]$source.Name) `
                        -EntityMetadata $entityMetadata `
                        -SummaryRows $componentSummaryRows `
                        -TypeSummaryRows $componentTypeCountRows `
                        -DefinitionRows $componentDefinitionRows))
            }
        }
        $uncomparedManagedTypeIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($uncomparedType in $unsupportedManagedComponentTypes) {
            [void]$uncomparedManagedTypeIds.Add([string]$uncomparedType.TypeId)
        }
        foreach ($mapping in $componentMappings) {
            if ($mapping.Source -eq 'Live') {
                $mapping.TargetComparisonStatus = 'ObservedInLive'
            }
            elseif ($mapping.IdentityStatus -eq 'MissingIdentity') {
                $mapping.TargetComparisonStatus = 'MissingManifestIdentity'
            }
            elseif ($null -eq $liveSolution) {
                $mapping.TargetComparisonStatus = 'TargetSolutionNotInstalled'
            }
            elseif ([bool]$liveSolution.ismanaged -and $uncomparedManagedTypeIds.Contains([string]$mapping.TypeId)) {
                $mapping.TargetComparisonStatus = 'NotComparedInManagedLive'
            }
            else {
                $mapping.TargetComparisonStatus = 'Compared'
            }
        }
        $liveRecordUrls = @{}
        foreach ($mapping in $componentMappings | Where-Object Source -eq 'Live') {
            if ([string]::IsNullOrWhiteSpace([string]$mapping.ComponentId) -or
                [string]::IsNullOrWhiteSpace([string]$mapping.RecordUrl)) {
                continue
            }
            $componentKey = "$($mapping.TypeId)|$($mapping.ComponentId.Trim('{}').ToLowerInvariant())"
            $liveRecordUrls[$componentKey] = [string]$mapping.RecordUrl
        }
        foreach ($mapping in $componentMappings | Where-Object Source -ne 'Live') {
            if ([string]::IsNullOrWhiteSpace([string]$mapping.ComponentId)) {
                continue
            }
            $componentKey = "$($mapping.TypeId)|$($mapping.ComponentId.Trim('{}').ToLowerInvariant())"
            if ($liveRecordUrls.ContainsKey($componentKey)) {
                $mapping.RecordUrl = $liveRecordUrls[$componentKey]
            }
        }
        $manifestComponentMappings = @(
            $componentMappings |
                Where-Object { $_.Source -in @('Baseline', 'Candidate') }
        )
        $comparableManifestComponentCount = @(
            $manifestComponentMappings | Where-Object IdentityStatus -eq 'Comparable'
        ).Count
        $manifestIdentityCoveragePercent = if ($manifestComponentMappings.Count -eq 0) {
            100.0
        }
        else {
            100.0 * $comparableManifestComponentCount / $manifestComponentMappings.Count
        }
        $targetComparedComponentCount = @(
            $manifestComponentMappings | Where-Object TargetComparisonStatus -eq 'Compared'
        ).Count
        $targetComparisonCoveragePercent = if ($manifestComponentMappings.Count -eq 0) {
            100.0
        }
        else {
            100.0 * $targetComparedComponentCount / $manifestComponentMappings.Count
        }

        $baselineToCandidate = if ($null -ne $baselineSnapshot -and $null -ne $candidateSnapshot) {
            Compare-AnalysisComponent -Expected $baselineSnapshot.Components -Actual $candidateSnapshot.Components
        }
        else {
            [pscustomobject]@{ Added = @(); Removed = @() }
        }
        foreach ($component in $baselineToCandidate.Added) {
            $possibleRisks.Add((ConvertTo-AnalysisComponentFinding -Kind 'ComponentAddedInCandidate' -Component $component))
        }
        foreach ($component in $baselineToCandidate.Removed) {
            $possibleRisks.Add((ConvertTo-AnalysisComponentFinding -Kind 'ComponentRemovedInCandidate' -Component $component))
        }
        $unsupportedComponents = [System.Collections.Generic.List[object]]::new()
        foreach ($source in @(
                [pscustomobject]@{ Name = 'Baseline'; Snapshot = $baselineSnapshot }
                [pscustomobject]@{ Name = 'Candidate'; Snapshot = $candidateSnapshot }
                [pscustomobject]@{ Name = 'Live'; Snapshot = $liveSnapshot }
            )) {
            if ($null -eq $source.Snapshot) { continue }
            foreach ($component in @($source.Snapshot.UnsupportedComponents)) {
                $unsupportedComponents.Add([pscustomobject]@{
                        TypeId = [string]$component.Type
                        Name   = Get-AnalysisComponentTypeName -TypeId ([string]$component.Type)
                        Source = [string]$source.Name
                        Count  = 1
                    })
            }
        }
        $comparedTypes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($snapshot in @($baselineSnapshot, $candidateSnapshot, $liveSnapshot)) {
            if ($null -eq $snapshot) { continue }
            foreach ($component in @($snapshot.Components | Where-Object Comparable)) {
                [void]$comparedTypes.Add([string]$component.Type)
            }
        }
        foreach ($type in $liveComponentTypes) {
            if ([string]$type.TypeId -notmatch '^\d+$') {
                continue
            }
            if (-not $comparedTypes.Contains([string]$type.TypeId)) {
                $unsupportedComponents.Add([pscustomobject]@{
                        TypeId = [string]$type.TypeId
                        Name   = Get-AnalysisComponentTypeName -TypeId ([string]$type.TypeId)
                        Source = 'LiveSolutionComponents'
                        Count  = [int]$type.Count
                    })
            }
        }
        $unsupportedComponentTypes = @(
            $unsupportedComponents |
                Group-Object TypeId |
                ForEach-Object {
                    [pscustomobject]@{
                        TypeId = [string]$_.Name
                        Name   = [string]$_.Group[0].Name
                        Count  = [int](($_.Group | Measure-Object -Property Count -Sum).Sum)
                        Sources = @($_.Group.Source | Sort-Object -Unique)
                        Status = 'NotComparedByIdentity'
                        Comparison = 'Not compared by identity'
                        Reason = 'This component type is present in solutioncomponent inventory but has no comparable root-component identity. Package file differences are reported separately as possible risks.'
                    }
                } |
                Sort-Object { [int]$_.TypeId }
        )
        $unsupportedComponentTypes += @($unsupportedManagedComponentTypes.ToArray())
        $baselineComponentsForLiveComparison = @()
        $candidateComponentsForLiveComparison = @()
        if ($null -ne $baselineSnapshot) {
            $baselineComponentsForLiveComparison = @($baselineSnapshot.Components)
        }
        if ($null -ne $candidateSnapshot) {
            $candidateComponentsForLiveComparison = @($candidateSnapshot.Components)
        }
        if ($null -ne $liveSolution -and [bool]$liveSolution.ismanaged) {
            $baselineComponentsForLiveComparison = @(
                $baselineComponentsForLiveComparison |
                    Where-Object { -not $uncomparedManagedTypeIds.Contains([string]$_.Type) }
            )
            $candidateComponentsForLiveComparison = @(
                $candidateComponentsForLiveComparison |
                    Where-Object { -not $uncomparedManagedTypeIds.Contains([string]$_.Type) }
            )
        }
        if ($null -ne $baselineSnapshot -and $null -ne $candidateSnapshot) {
            $candidateEntryChanges = @(Compare-AnalysisPackageEntry -Expected $baselineSnapshot.EntryHashes -Actual $candidateSnapshot.EntryHashes)
            if ($candidateEntryChanges.Count -gt 0) {
                $possibleRisks.Add([pscustomobject]@{
                        Kind   = 'CandidatePackageContentDiffersFromBaseline'
                        Reason = 'Package-content changes are confirmed, but their effect in the target environment is not simulated.'
                        Files  = $candidateEntryChanges
                    })
            }
            if (-not $livePackageAvailable) {
                $componentContentChanges = @($candidateEntryChanges | Where-Object { $_.Path -ine 'solution.xml' })
                if ($componentContentChanges.Count -gt 0) {
                    $sharedComponents = @(Get-AnalysisSharedComponent -Expected $baselineSnapshot.Components -Actual $candidateSnapshot.Components)
                    foreach ($typeGroup in @($sharedComponents | Group-Object Type)) {
                        $unassessedComponentUpdates.Add([pscustomobject]@{
                                TypeId     = [string]$typeGroup.Name
                                Name       = Get-AnalysisComponentTypeName -TypeId ([string]$typeGroup.Name)
                                Count      = $typeGroup.Count
                                Components = @($typeGroup.Group | ForEach-Object { [string]$_.Name })
                                Files      = $componentContentChanges
                                Status     = 'UpdatesNotCompared'
                                Comparison = 'Root membership only; component updates not attributed'
                                Reason     = 'Changed package files cannot be mapped reliably to these individual root components.'
                            })
                    }
                }
            }
        }

        if ($null -ne $liveSnapshot) {
            if ($null -ne $baselineSnapshot) {
                $liveToBaseline = Compare-AnalysisComponent -Expected $baselineComponentsForLiveComparison -Actual $liveSnapshot.Components
                foreach ($component in $liveToBaseline.Added) {
                    $confirmedFindings.Add((ConvertTo-AnalysisComponentFinding -Kind 'LiveComponentAddedSinceBaseline' -Component $component))
                }
                foreach ($component in $liveToBaseline.Removed) {
                    $confirmedFindings.Add((ConvertTo-AnalysisComponentFinding -Kind 'LiveComponentMissingFromBaseline' -Component $component))
                }
                if ($livePackageAvailable) {
                    $entryChanges = @(Compare-AnalysisPackageEntry -Expected $baselineSnapshot.EntryHashes -Actual $liveSnapshot.EntryHashes)
                    if ($entryChanges.Count -gt 0) {
                        $possibleRisks.Add([pscustomobject]@{
                                Kind   = 'LivePackageContentDiffersFromBaseline'
                                Reason = 'Exported package content can include environment-specific metadata; inspect before treating this as drift.'
                                Files  = $entryChanges
                            })
                    }
                }
            }

            if ($null -ne $candidateSnapshot) {
                $liveToCandidate = Compare-AnalysisComponent -Expected $liveSnapshot.Components -Actual $candidateComponentsForLiveComparison
                foreach ($component in $liveToCandidate.Added) {
                    $possibleRisks.Add((ConvertTo-AnalysisComponentFinding -Kind 'ComponentAddedByCandidate' -Component $component))
                }
                foreach ($component in $liveToCandidate.Removed) {
                    $possibleRisks.Add((ConvertTo-AnalysisComponentFinding -Kind 'ComponentRemovedByCandidate' -Component $component))
                }
                $liveToCandidateEntries = @()
                if ($livePackageAvailable) {
                    $liveToCandidateEntries = @(Compare-AnalysisPackageEntry -Expected $liveSnapshot.EntryHashes -Actual $candidateSnapshot.EntryHashes)
                }
                if ($liveToCandidateEntries.Count -gt 0) {
                    $possibleRisks.Add([pscustomobject]@{
                            Kind   = 'CandidatePackageContentDiffersFromLive'
                            Reason = 'Package-content changes are not an import simulation and may include environment-specific metadata.'
                            Files  = $liveToCandidateEntries
                        })
                    $componentContentChanges = @($liveToCandidateEntries | Where-Object { $_.Path -ine 'solution.xml' })
                    if ($componentContentChanges.Count -gt 0) {
                            $sharedComponents = @(Get-AnalysisSharedComponent -Expected $liveSnapshot.Components -Actual $candidateComponentsForLiveComparison)
                        foreach ($typeGroup in @($sharedComponents | Group-Object Type)) {
                            $unassessedComponentUpdates.Add([pscustomobject]@{
                                    TypeId    = [string]$typeGroup.Name
                                    Name      = Get-AnalysisComponentTypeName -TypeId ([string]$typeGroup.Name)
                                    Count     = $typeGroup.Count
                                    Components = @($typeGroup.Group | ForEach-Object { [string]$_.Name })
                                    Files     = $componentContentChanges
                                    Status    = 'UpdatesNotCompared'
                                    Comparison = 'Root membership only; component updates not attributed'
                                    Reason    = 'Changed package files cannot be mapped reliably to these individual root components.'
                                })
                        }
                    }
                }
                $candidateVersion = $null
                $installedVersion = $null
                if ([version]::TryParse([string]$candidateSnapshot.Version, [ref]$candidateVersion) -and
                    [version]::TryParse([string]$liveSolution.version, [ref]$installedVersion) -and
                    $candidateVersion -lt $installedVersion) {
                    $possibleRisks.Add([pscustomobject]@{
                            Kind   = 'CandidateVersionOlderThanInstalled'
                            Reason = 'The candidate package version is lower than the installed solution version.'
                        })
                }
                foreach ($dependency in $candidateSnapshot.MissingDependencies) {
                    $possibleRisks.Add([pscustomobject]@{
                            Kind       = 'MissingDependencyInCandidate'
                            Type       = $dependency.Type
                            Name       = $dependency.Name
                            Parent     = $dependency.Parent
                        })
                }
            }
        }
        elseif ($null -ne $candidateSnapshot) {
            foreach ($component in $candidateSnapshot.Components) {
                $possibleRisks.Add((ConvertTo-AnalysisComponentFinding -Kind 'ComponentAddedByCandidate' -Component $component))
            }
            foreach ($dependency in $candidateSnapshot.MissingDependencies) {
                $possibleRisks.Add([pscustomobject]@{
                        Kind        = 'MissingDependencyInCandidate'
                        Type        = $dependency.Type
                        Name        = $dependency.Name
                        Parent      = $dependency.Parent
                    })
            }
        }

        if ($null -eq $baselineSnapshot -and $null -ne $candidateSnapshot) {
            $possibleRisks.Add([pscustomobject]@{
                    Kind   = 'NoBaselinePackage'
                    Reason = 'The baseline BUILD artifact does not contain this solution; drift against a prior deployment cannot be assessed.'
                })
        }
        if ($null -eq $candidateSnapshot -and $null -ne $baselineSnapshot) {
            $possibleRisks.Add([pscustomobject]@{
                    Kind   = 'SolutionRemovedFromCandidate'
                    Reason = 'The candidate BUILD artifact does not contain this previously packaged solution.'
                })
        }
        if ($null -eq $candidateSnapshot -and $null -eq $baselineSnapshot) {
            $possibleRisks.Add([pscustomobject]@{
                    Kind   = 'SolutionPackageMissing'
                    Reason = 'Neither BUILD artifact contains the configured solution package, so it could not be compared.'
                })
        }

        $codeAppImpact = Get-AnalysisCodeAppPackageImpact `
            -Config $candidateConfiguration `
            -SolutionName $solutionName `
            -BaselineSnapshot $baselineSnapshot `
            -CandidateSnapshot $candidateSnapshot `
            -LiveSnapshot $liveSnapshot `
            -LivePackageAvailable:$livePackageAvailable
        $codeAppImpacts.AddRange([object[]]$codeAppImpact.Operations)
        $unsupportedConfiguredComponents.AddRange([object[]]$codeAppImpact.UnsupportedItems)

        foreach ($finding in (@($confirmedFindings.ToArray()) + @($possibleRisks.ToArray()))) {
            $componentIdProperty = $finding.PSObject.Properties['ComponentId']
            $typeIdProperty = $finding.PSObject.Properties['TypeId']
            if ($null -eq $componentIdProperty -or $null -eq $typeIdProperty -or
                [string]::IsNullOrWhiteSpace([string]$componentIdProperty.Value)) {
                continue
            }
            $componentKey = "$($typeIdProperty.Value)|$(([string]$componentIdProperty.Value).Trim('{}').ToLowerInvariant())"
            if ($liveRecordUrls.ContainsKey($componentKey)) {
                $finding | Add-Member -NotePropertyName RecordUrl -NotePropertyValue $liveRecordUrls[$componentKey]
            }
        }
        foreach ($mapping in $componentMappings) {
            [void]$mapping.PSObject.Properties.Remove('ComponentId')
        }
        foreach ($finding in (@($confirmedFindings.ToArray()) + @($possibleRisks.ToArray()))) {
            [void]$finding.PSObject.Properties.Remove('ComponentId')
        }

        $solutionReports.Add([pscustomobject]@{
                Name                    = $solutionName
                Installed               = ($null -ne $liveSolution)
                InstalledVersion        = if ($null -ne $liveSolution) { [string]$liveSolution.version } else { '' }
                BaselineVersion         = if ($null -ne $baselineSnapshot) { [string]$baselineSnapshot.Version } else { '' }
                CandidateVersion        = if ($null -ne $candidateSnapshot) { [string]$candidateSnapshot.Version } else { '' }
                BaselineAvailable       = ($null -ne $baselineSnapshot)
                CandidateAvailable      = ($null -ne $candidateSnapshot)
                ConfirmedFindings       = @($confirmedFindings.ToArray())
                PossibleRisks           = @($possibleRisks.ToArray())
                UnsupportedComponentTypes = @($unsupportedComponentTypes)
                UnassessedComponentUpdates = @($unassessedComponentUpdates.ToArray())
                ComponentMappings      = @($componentMappings.ToArray())
                ComponentCoverage      = [pscustomobject]@{
                    ManifestRootComponentCount = $manifestComponentMappings.Count
                    IdentityComparableCount = $comparableManifestComponentCount
                    MissingIdentityCount = $manifestComponentMappings.Count - $comparableManifestComponentCount
                    IdentityCoveragePercent = $manifestIdentityCoveragePercent
                    TargetComparedCount = $targetComparedComponentCount
                    TargetUncomparedCount = $manifestComponentMappings.Count - $targetComparedComponentCount
                    TargetComparisonCoveragePercent = $targetComparisonCoveragePercent
                }
                UnmanagedLayerCount     = $unmanagedLayers.Count
            })
    }

    $driftSolutionReports = @(
        foreach ($solutionReport in $solutionReports) {
            [pscustomobject]@{
                Solution = $solutionReport.Name
                Status = if (-not [string]::IsNullOrWhiteSpace($BaselineArtifactsPath) -and $solutionReport.BaselineAvailable) {
                    'Assessed'
                }
                else {
                    'NotAssessed'
                }
                ConfirmedFindings = @($solutionReport.ConfirmedFindings)
                PossibleRisks = @($solutionReport.PossibleRisks | Where-Object { $_.Kind -eq 'LivePackageContentDiffersFromBaseline' })
            }
        }
    )
    $impactSolutionReports = @(
        foreach ($solutionReport in $solutionReports) {
            [pscustomobject]@{
                Solution = $solutionReport.Name
                Status = 'Assessed'
                PossibleRisks = @($solutionReport.PossibleRisks | Where-Object { $_.Kind -ne 'LivePackageContentDiffersFromBaseline' })
            }
        }
    )
    $driftStatus = if ([string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
        'NotAssessed'
    }
    elseif (@($driftSolutionReports | Where-Object { $_.Status -eq 'NotAssessed' }).Count -gt 0) {
        'PartiallyAssessed'
    }
    else {
        'Assessed'
    }
    $hasUnassessedSolutionImpact = @(
        $solutionReports |
            Where-Object { $_.UnsupportedComponentTypes.Count -gt 0 -or $_.UnassessedComponentUpdates.Count -gt 0 }
    ).Count -gt 0
    $impactStatus = if ($candidateSolutions.Count -eq 0 -and $dataImpact.ConfiguredEntryCount -eq 0) {
        'NotAssessed'
    }
    elseif ($dataImpact.Status -eq 'PartiallyAssessed' -or
        $configuredSettingImpact.Status -eq 'PartiallyAssessed' -or
        $runtimeValueImpact.Status -eq 'PartiallyAssessed' -or
        $siteImpact.Status -eq 'PartiallyAssessed' -or
        $unsupportedConfiguredComponents.Count -gt 0 -or
        $hasUnassessedSolutionImpact) {
        'PartiallyAssessed'
    }
    else {
        'Assessed'
    }
    $driftFindingCount = @($driftSolutionReports | ForEach-Object { $_.ConfirmedFindings }).Count
    $driftRiskCount = @($driftSolutionReports | ForEach-Object { $_.PossibleRisks }).Count
    $impactRiskCount = @($impactSolutionReports | ForEach-Object { $_.PossibleRisks }).Count
    $allManifestComponentMappings = @(
        $solutionReports |
            ForEach-Object { $_.ComponentMappings | Where-Object { $_.Source -in @('Baseline', 'Candidate') } }
    )
    $allComparableManifestComponentCount = @(
        $allManifestComponentMappings | Where-Object IdentityStatus -eq 'Comparable'
    ).Count
    $overallIdentityCoveragePercent = if ($allManifestComponentMappings.Count -eq 0) {
        100.0
    }
    else {
        100.0 * $allComparableManifestComponentCount / $allManifestComponentMappings.Count
    }
    $allTargetComparedCount = @(
        $allManifestComponentMappings | Where-Object TargetComparisonStatus -eq 'Compared'
    ).Count
    $overallTargetComparisonCoveragePercent = if ($allManifestComponentMappings.Count -eq 0) {
        100.0
    }
    else {
        100.0 * $allTargetComparedCount / $allManifestComponentMappings.Count
    }

    $report = [pscustomobject]@{
        SchemaVersion = 1
        GeneratedAtUtc = [DateTime]::UtcNow.ToString('o')
        EnvironmentName = $EnvironmentName
        ReadOnly = $true
        Builds = [pscustomobject]@{
            Baseline = [pscustomobject]@{
                State = $resolvedBaselineState
                Id    = $BaselineBuildId
            }
            Candidate = [pscustomobject]@{
                State = 'Available'
                Id    = $CandidateBuildId
            }
        }
        Drift = [pscustomobject]@{
            Status = $driftStatus
            ConfirmedFindingCount = $driftFindingCount
            PossibleRiskCount = $driftRiskCount
            Solutions = $driftSolutionReports
        }
        DeploymentImpact = [pscustomobject]@{
            Status = $impactStatus
            PossibleRiskCount = $impactRiskCount
            Solutions = $impactSolutionReports
            Data = $dataImpact
            Settings = $configuredSettingImpact
            RuntimeValues = $runtimeValueImpact
            Sites = $siteImpact
            CodeApps = [pscustomobject]@{
                Status = if (@($unsupportedConfiguredComponents | Where-Object Type -eq 'CodeApp').Count -gt 0) { 'PartiallyAssessed' } elseif ($codeAppImpacts.Count -gt 0) { 'Assessed' } else { 'NotConfigured' }
                Operations = @($codeAppImpacts.ToArray())
            }
            ComponentUpdates = @(
                foreach ($solutionReport in $solutionReports) {
                    foreach ($update in $solutionReport.UnassessedComponentUpdates) {
                        [pscustomobject]@{
                            Solution    = $solutionReport.Name
                            TypeId      = $update.TypeId
                            Name        = $update.Name
                            Count       = $update.Count
                            Components  = $update.Components
                            Files       = $update.Files
                            Sources     = @('Live', 'Candidate')
                            Status      = $update.Status
                            Comparison  = $update.Comparison
                            Reason      = $update.Reason
                        }
                    }
                }
            )
        }
        ConfirmedFindingCount = @($solutionReports | ForEach-Object { $_.ConfirmedFindings }).Count
        PossibleRiskCount = @($solutionReports | ForEach-Object { $_.PossibleRisks }).Count
        UnsupportedComponentTypes = @(
            foreach ($solutionReport in $solutionReports) {
                foreach ($componentType in $solutionReport.UnsupportedComponentTypes) {
                    [pscustomobject]@{
                        Solution = $solutionReport.Name
                        TypeId   = $componentType.TypeId
                        Name     = $componentType.Name
                        Count    = $componentType.Count
                        Sources  = $componentType.Sources
                        Status   = $componentType.Status
                        Comparison = $componentType.Comparison
                        Reason   = $componentType.Reason
                    }
                }
                foreach ($componentUpdate in $solutionReport.UnassessedComponentUpdates) {
                    [pscustomobject]@{
                        Solution    = $solutionReport.Name
                        TypeId      = $componentUpdate.TypeId
                        Name        = $componentUpdate.Name
                        Count       = $componentUpdate.Count
                        Sources     = @('Live', 'Candidate')
                        Status      = $componentUpdate.Status
                        Comparison  = $componentUpdate.Comparison
                        Reason      = $componentUpdate.Reason
                    }
                }
            }
        )
        UnsupportedConfiguredComponents = @($unsupportedConfiguredComponents.ToArray())
        ComponentTypeCatalog = @(
            $script:analysisComponentTypeCatalog.Values |
                Sort-Object { [int]$_.TypeId }
        )
        ComponentTypeCoverage = [pscustomobject]@{
            KnownTypeCount = @($script:analysisComponentTypeCatalog.Values | Where-Object KnownToDataverse).Count
            ObservedTypeCount = $script:analysisComponentTypeCatalog.Count
            CountSummaryRows = $componentTypeCountRows.Count
            DefinitionRows = $componentDefinitionRows.Count
            InstanceSummaryRows = $allComponentSummaryRowCount
            ManifestRootComponentCount = $allManifestComponentMappings.Count
            IdentityComparableCount = $allComparableManifestComponentCount
            MissingIdentityCount = $allManifestComponentMappings.Count - $allComparableManifestComponentCount
            IdentityCoveragePercent = $overallIdentityCoveragePercent
            TargetComparedCount = $allTargetComparedCount
            TargetUncomparedCount = $allManifestComponentMappings.Count - $allTargetComparedCount
            TargetComparisonCoveragePercent = $overallTargetComparisonCoveragePercent
            IdentityRule = 'Package identities use type plus object ID, or type plus schema name when the ID is absent. Managed live comparison requires object IDs. Components lacking both identities are listed as unassessed.'
        }
        ComponentMappings = @(
            foreach ($solutionReport in $solutionReports) {
                foreach ($mapping in $solutionReport.ComponentMappings) {
                    [pscustomobject]@{
                        Solution             = $solutionReport.Name
                        Source               = $mapping.Source
                        TypeId               = $mapping.TypeId
                        TypeName             = $mapping.TypeName
                        ComponentName        = $mapping.ComponentName
                        RecordUrl             = $mapping.RecordUrl
                        DataverseTable       = $mapping.DataverseTable
                        PrimaryNameAttribute = $mapping.PrimaryNameAttribute
                        PrimaryIdAttribute   = $mapping.PrimaryIdAttribute
                        MappingSource        = $mapping.MappingSource
                        MappingStatus        = $mapping.MappingStatus
                        IdentityStatus       = $mapping.IdentityStatus
                        TargetComparisonStatus = $mapping.TargetComparisonStatus
                    }
                }
            }
        )
        Solutions = @($solutionReports.ToArray())
    }

    $reportFullPath = [System.IO.Path]::GetFullPath($ReportPath)
    $reportDirectory = Split-Path -Parent $reportFullPath
    if (-not [string]::IsNullOrWhiteSpace($reportDirectory) -and -not (Test-Path -LiteralPath $reportDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $reportDirectory -Force | Out-Null
    }
    $json = ConvertTo-Json -InputObject $report -Depth 12
    [System.IO.File]::WriteAllText($reportFullPath, $json, [System.Text.UTF8Encoding]::new($false))
    $summaryFullPath = [System.IO.Path]::ChangeExtension($reportFullPath, '.md')
    $summary = Get-AnalysisMarkdownSummary -Report $report
    [System.IO.File]::WriteAllText($summaryFullPath, $summary, [System.Text.UTF8Encoding]::new($false))

    Write-Information "Environment analysis completed for '$EnvironmentName'." -InformationAction Continue
    Write-Information "Confirmed findings: $($report.ConfirmedFindingCount)" -InformationAction Continue
    Write-Information "Possible risks: $($report.PossibleRiskCount)" -InformationAction Continue
    Write-Information "JSON report: $reportFullPath" -InformationAction Continue
    Write-Information "Markdown job summary: $summaryFullPath" -InformationAction Continue
}
finally {
    if (Test-Path -LiteralPath $temporaryDirectory -PathType Container) {
        Remove-Item -LiteralPath $temporaryDirectory -Recurse -Force
    }
}
