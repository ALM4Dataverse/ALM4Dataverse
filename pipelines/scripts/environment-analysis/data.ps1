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

function Get-AnalysisDataRecordLookup {
    [OutputType([System.Collections.Hashtable])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Record,
        [Parameter()][AllowNull()]$MatchOn
    )

    $matchRules = @()
    if ($null -ne $MatchOn) { $matchRules = @($MatchOn) }
    if ($matchRules.Count -gt 0) {
        return @{ InputObject = $Record; MatchOn = $MatchOn }
    }

    $idField = Get-AnalysisRecordField -Record $Record -Name 'Id'
    $recordId = [guid]::Empty
    if (-not $idField.Found -or -not [guid]::TryParse([string]$idField.Value, [ref]$recordId)) {
        return $null
    }
    return @{ Id = $recordId }
}

function Get-AnalysisDataEntityInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Connection,
        [Parameter(Mandatory)][string]$TableName,
        [Parameter(Mandatory)][System.Collections.IDictionary]$MetadataCache
    )

    if ($MetadataCache.Contains($TableName)) {
        return $MetadataCache[$TableName]
    }

    $entities = @(
        Get-DataverseEntityMetadata `
            -Connection $Connection `
            -EntityName $TableName `
            -ExcludeRelationships `
            -ExcludePrivileges
    )
    $entityMatches = @($entities | Where-Object { [string]$_.LogicalName -ieq $TableName })
    $entity = if ($entityMatches.Count -eq 1) { $entityMatches[0] } else { $null }
    $MetadataCache[$TableName] = $entity
    return $entity
}

function Get-AnalysisDataColumnKind {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$ColumnName,
        [Parameter()][AllowNull()]$EntityMetadata,
        [Parameter()][AllowNull()]$CandidateValue,
        [Parameter()][AllowNull()]$TargetValue,
        [Parameter()][string]$FilesDirectory = '',
        [Parameter()][bool]$LookupConfigured = $false
    )

    $attribute = $null
    if ($null -ne $EntityMetadata) {
        $attributesProperty = $EntityMetadata.PSObject.Properties['Attributes']
        $allAttributes = if ($null -ne $attributesProperty) { @($attributesProperty.Value) } else { @() }
        $attributes = @(
            $allAttributes |
                Where-Object { $null -ne $_ -and [string]$_.LogicalName -ieq $ColumnName }
        )
        if ($attributes.Count -eq 1) {
            $attribute = $attributes[0]
        }
    }

    $attributeTypeName = ''
    if ($null -ne $attribute) {
        $typeNameProperty = $attribute.PSObject.Properties['AttributeTypeName']
        if ($null -ne $typeNameProperty -and $null -ne $typeNameProperty.Value) {
            $valueProperty = $typeNameProperty.Value.PSObject.Properties['Value']
            $attributeTypeName = if ($null -ne $valueProperty) {
                [string]$valueProperty.Value
            }
            else {
                [string]$typeNameProperty.Value
            }
        }
        if ([string]::IsNullOrWhiteSpace($attributeTypeName)) {
            $attributeTypeProperty = $attribute.PSObject.Properties['AttributeType']
            if ($null -ne $attributeTypeProperty) {
                $attributeTypeName = [string]$attributeTypeProperty.Value
            }
        }
    }

    $targets = @()
    $targetsProperty = if ($null -ne $attribute) { $attribute.PSObject.Properties['Targets'] } else { $null }
    if ($null -ne $targetsProperty -and $null -ne $targetsProperty.Value) {
        $targets = @($targetsProperty.Value | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }

    if ($targets.Count -gt 0 -or $attributeTypeName -match 'Lookup|Customer|Owner') {
        return [pscustomobject]@{ Kind = 'Lookup'; Targets = $targets }
    }
    if ($attributeTypeName -match 'FileType') {
        return [pscustomobject]@{ Kind = 'File'; Targets = @() }
    }
    if ($attributeTypeName -match 'ImageType' -or
        $CandidateValue -is [byte[]] -or $TargetValue -is [byte[]]) {
        return [pscustomobject]@{ Kind = 'Image'; Targets = @() }
    }
    if ($LookupConfigured) {
        return [pscustomobject]@{ Kind = 'Unsupported'; Targets = @() }
    }

    foreach ($value in @($CandidateValue, $TargetValue)) {
        if ($null -eq $value) { continue }
        if ($value.GetType().FullName -eq 'Microsoft.Xrm.Sdk.EntityReference' -or
            $null -ne $value.PSObject.Properties['LogicalName'] -or
            $null -ne $value.PSObject.Properties['KeyAttributes']) {
            return [pscustomobject]@{ Kind = 'Lookup'; Targets = $targets }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($FilesDirectory)) {
        $fileReference = Get-AnalysisDataFileReference -Value $CandidateValue
        if ($fileReference.Valid -and -not $fileReference.IsNull -and
            (Test-Path -LiteralPath (Join-Path $FilesDirectory $fileReference.Id.ToString('D')) -PathType Container)) {
            return [pscustomobject]@{ Kind = 'File'; Targets = @() }
        }
    }

    return [pscustomobject]@{ Kind = 'Value'; Targets = @() }
}

function Get-AnalysisDataFileReference {
    [CmdletBinding()]
    param([Parameter()][AllowNull()]$Value)

    if ($null -eq $Value -or ($Value -is [string] -and [string]::IsNullOrWhiteSpace($Value))) {
        return [pscustomobject]@{ Valid = $true; IsNull = $true; Id = [guid]::Empty }
    }

    $idValue = $Value
    if ($Value -isnot [guid] -and $Value -isnot [string]) {
        $idField = Get-AnalysisRecordField -Record $Value -Name 'Id'
        if (-not $idField.Found) {
            return [pscustomobject]@{ Valid = $false; IsNull = $false; Id = [guid]::Empty }
        }
        $idValue = $idField.Value
    }

    $fileId = [guid]::Empty
    if (-not [guid]::TryParse([string]$idValue, [ref]$fileId)) {
        return [pscustomobject]@{ Valid = $false; IsNull = $false; Id = [guid]::Empty }
    }
    return [pscustomobject]@{
        Valid  = $true
        IsNull = ($fileId -eq [guid]::Empty)
        Id     = $fileId
    }
}

function Get-AnalysisDataBytesHash {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][byte[]]$Bytes)

    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        return [Convert]::ToHexString($sha256.ComputeHash($Bytes))
    }
    finally {
        $sha256.Dispose()
    }
}

function Get-AnalysisDataImageContent {
    [CmdletBinding()]
    param([Parameter()][AllowNull()]$Value)

    if ($null -eq $Value -or ($Value -is [string] -and [string]::IsNullOrWhiteSpace($Value))) {
        return [pscustomobject]@{ Valid = $true; IsNull = $true; Bytes = [byte[]]::new(0) }
    }
    if ($Value -is [byte[]]) {
        return [pscustomobject]@{ Valid = $true; IsNull = $false; Bytes = $Value }
    }
    if ($Value -is [string]) {
        try {
            return [pscustomobject]@{
                Valid  = $true
                IsNull = $false
                Bytes  = [Convert]::FromBase64String($Value)
            }
        }
        catch [System.FormatException] {
            return [pscustomobject]@{ Valid = $false; IsNull = $false; Bytes = [byte[]]::new(0) }
        }
    }
    return [pscustomobject]@{ Valid = $false; IsNull = $false; Bytes = [byte[]]::new(0) }
}

function Get-AnalysisDataArtifactFileHash {
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()]$Value,
        [Parameter(Mandatory)][string]$FilesDirectory
    )

    $fileReference = Get-AnalysisDataFileReference -Value $Value
    if (-not $fileReference.Valid) {
        return [pscustomobject]@{ Comparable = $false; IsNull = $false; Hash = ''; Reason = 'The configured file column does not contain a usable file reference.' }
    }
    if ($fileReference.IsNull) {
        return [pscustomobject]@{ Comparable = $true; IsNull = $true; Hash = ''; Reason = '' }
    }

    $fileDirectory = Join-Path $FilesDirectory $fileReference.Id.ToString('D')
    if (-not (Test-Path -LiteralPath $fileDirectory -PathType Container)) {
        return [pscustomobject]@{ Comparable = $false; IsNull = $false; Hash = ''; Reason = 'The candidate file content is missing from its data artifact.' }
    }
    $files = @(Get-ChildItem -LiteralPath $fileDirectory -File -Force)
    if ($files.Count -ne 1) {
        return [pscustomobject]@{ Comparable = $false; IsNull = $false; Hash = ''; Reason = 'The candidate file reference does not identify exactly one artifact file.' }
    }

    $stream = [System.IO.File]::OpenRead($files[0].FullName)
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = [Convert]::ToHexString($sha256.ComputeHash($stream))
    }
    finally {
        $sha256.Dispose()
        $stream.Dispose()
    }
    return [pscustomobject]@{ Comparable = $true; IsNull = $false; Hash = $hash; Reason = '' }
}

function Get-AnalysisDataLookupKey {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][string]$KeyColumn
    )

    $tableName = ''
    $tableField = Get-AnalysisRecordField -Record $Value -Name 'LogicalName'
    if (-not $tableField.Found) {
        $tableField = Get-AnalysisRecordField -Record $Value -Name 'TableName'
    }
    if ($tableField.Found) { $tableName = [string]$tableField.Value }

    $keyField = Get-AnalysisRecordField -Record $Value -Name $KeyColumn
    if (-not $keyField.Found) {
        $keyAttributes = Get-AnalysisRecordField -Record $Value -Name 'KeyAttributes'
        if ($keyAttributes.Found -and $keyAttributes.Value -is [System.Collections.IDictionary] -and $keyAttributes.Value.Contains($KeyColumn)) {
            $keyField = [pscustomobject]@{ Found = $true; Value = $keyAttributes.Value[$KeyColumn] }
        }
    }
    if (-not $keyField.Found -and
        ($Value -is [string] -or $Value -is [guid] -or $Value.GetType().IsPrimitive -or $Value -is [decimal])) {
        $keyField = [pscustomobject]@{ Found = $true; Value = $Value }
    }
    if (-not $keyField.Found -or $null -eq $keyField.Value -or
        ($keyField.Value -is [string] -and [string]::IsNullOrWhiteSpace($keyField.Value))) {
        return [pscustomobject]@{ Found = $false; TableName = $tableName; Value = $null }
    }

    return [pscustomobject]@{ Found = $true; TableName = $tableName; Value = $keyField.Value }
}

function Get-AnalysisDataResolvedLookup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][string]$KeyColumn,
        [Parameter(Mandatory)][string[]]$Targets,
        [Parameter(Mandatory)]$Connection,
        [Parameter(Mandatory)][System.Collections.IDictionary]$MetadataCache
    )

    $key = Get-AnalysisDataLookupKey -Value $Value -KeyColumn $KeyColumn
    if (-not $key.Found) {
        return [pscustomobject]@{ Comparable = $false; TableName = ''; Id = [guid]::Empty; Reason = 'The lookup value does not contain the configured key.' }
    }
    $tableNames = [System.Collections.Generic.List[string]]::new()
    if ([string]::IsNullOrWhiteSpace([string]$key.TableName)) {
        foreach ($targetName in $Targets) {
            $tableNames.Add([string]$targetName)
        }
    }
    elseif ($Targets -contains [string]$key.TableName) {
        $tableNames.Add([string]$key.TableName)
    }
    else {
        return [pscustomobject]@{ Comparable = $false; TableName = ''; Id = [guid]::Empty; Reason = 'The lookup table is not one of the tables allowed by Dataverse metadata.' }
    }
    if ($tableNames.Count -eq 0) {
        return [pscustomobject]@{ Comparable = $false; TableName = ''; Id = [guid]::Empty; Reason = 'Dataverse metadata does not identify a lookup target table.' }
    }

    $resolvedMatches = [System.Collections.Generic.List[object]]::new()
    foreach ($tableName in $tableNames) {
        $targetMetadata = Get-AnalysisDataEntityInfo -Connection $Connection -TableName $tableName -MetadataCache $MetadataCache
        $primaryIdField = if ($null -ne $targetMetadata) {
            Get-AnalysisRecordField -Record $targetMetadata -Name 'PrimaryIdAttribute'
        }
        else {
            $null
        }
        if ($null -eq $targetMetadata -or $null -eq $primaryIdField -or
            -not $primaryIdField.Found -or
            [string]$primaryIdField.Value -ieq $KeyColumn -or
            $KeyColumn -ieq 'Id') {
            return [pscustomobject]@{ Comparable = $false; TableName = ''; Id = [guid]::Empty; Reason = 'The configured lookup key is not available as a stable alternate key.' }
        }

        $filter = @{}
        $filter[$KeyColumn] = $key.Value
        $lookupMatches = @(
            Get-DataverseRecord `
                -Connection $Connection `
                -TableName $tableName `
                -FilterValues @($filter) `
                -Top 2
        )
        if ($lookupMatches.Count -gt 1) {
            return [pscustomobject]@{ Comparable = $false; TableName = ''; Id = [guid]::Empty; Reason = 'The configured lookup key matches more than one target record.' }
        }
        if ($lookupMatches.Count -eq 1) {
            $idField = Get-AnalysisRecordField -Record $lookupMatches[0] -Name 'Id'
            $recordId = [guid]::Empty
            if (-not $idField.Found -or -not [guid]::TryParse([string]$idField.Value, [ref]$recordId)) {
                return [pscustomobject]@{ Comparable = $false; TableName = ''; Id = [guid]::Empty; Reason = 'The target record found by the configured lookup key has no usable record ID.' }
            }
            $resolvedMatches.Add([pscustomobject]@{ TableName = [string]$tableName; Id = $recordId })
        }
    }

    if ($resolvedMatches.Count -ne 1) {
        return [pscustomobject]@{ Comparable = $false; TableName = ''; Id = [guid]::Empty; Reason = 'The configured lookup key did not resolve to exactly one target record.' }
    }
    return [pscustomobject]@{
        Comparable = $true
        TableName  = [string]$resolvedMatches[0].TableName
        Id         = [guid]$resolvedMatches[0].Id
        Reason     = ''
    }
}

function Get-AnalysisDataActualLookup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][string[]]$Targets
    )

    $tableField = Get-AnalysisRecordField -Record $Value -Name 'LogicalName'
    if (-not $tableField.Found) {
        $tableField = Get-AnalysisRecordField -Record $Value -Name 'TableName'
    }
    $tableName = if ($tableField.Found) { [string]$tableField.Value } elseif ($Targets.Count -eq 1) { [string]$Targets[0] } else { '' }
    $idField = Get-AnalysisRecordField -Record $Value -Name 'Id'
    $recordId = [guid]::Empty
    if ([string]::IsNullOrWhiteSpace($tableName) -or
        $Targets -notcontains $tableName -or
        -not $idField.Found -or
        -not [guid]::TryParse([string]$idField.Value, [ref]$recordId)) {
        return [pscustomobject]@{ Comparable = $false; TableName = ''; Id = [guid]::Empty }
    }
    return [pscustomobject]@{ Comparable = $true; TableName = $tableName; Id = $recordId }
}

function Get-AnalysisDataColumnComparison {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)][AllowNull()]$CandidateValue,
        [Parameter(Mandatory)][AllowNull()]$TargetValue,
        [Parameter(Mandatory)][bool]$TargetFound,
        [Parameter(Mandatory)][string]$ColumnName,
        [Parameter()][AllowEmptyString()][string]$LookupKeyColumn = '',
        [Parameter()][string[]]$LookupTargets = @(),
        [Parameter(Mandatory)][string]$FilesDirectory,
        [Parameter(Mandatory)][string]$TableName,
        [Parameter(Mandatory)]$Connection,
        [Parameter(Mandatory)][System.Collections.IDictionary]$MetadataCache,
        [Parameter(Mandatory)][AllowNull()]$TargetRecord
    )

    if ($Kind -eq 'Value') {
        return [pscustomobject]@{
            Comparable = $true
            Changed    = (-not $TargetFound -or -not (Test-AnalysisDataValueEqual -Expected $CandidateValue -Actual $TargetValue))
            Reason     = ''
        }
    }
    if (-not $TargetFound) {
        return [pscustomobject]@{ Comparable = $false; Changed = $false; Reason = 'The target record did not include this column.' }
    }
    if ($Kind -eq 'Unsupported') {
        return [pscustomobject]@{ Comparable = $false; Changed = $false; Reason = 'The configured lookup column is not a supported Dataverse lookup.' }
    }
    if ($Kind -eq 'Lookup') {
        if ([string]::IsNullOrWhiteSpace($LookupKeyColumn)) {
            return [pscustomobject]@{ Comparable = $false; Changed = $false; Reason = 'No lookupColumns key is configured, so environment-specific record IDs cannot be compared.' }
        }
        if ($null -eq $CandidateValue -or $null -eq $TargetValue) {
            return [pscustomobject]@{
                Comparable = $true
                Changed    = ($null -ne $CandidateValue -or $null -ne $TargetValue)
                Reason     = ''
            }
        }
        $candidateLookup = Get-AnalysisDataResolvedLookup `
            -Value $CandidateValue `
            -KeyColumn $LookupKeyColumn `
            -Targets $LookupTargets `
            -Connection $Connection `
            -MetadataCache $MetadataCache
        if (-not $candidateLookup.Comparable) {
            return [pscustomobject]@{ Comparable = $false; Changed = $false; Reason = $candidateLookup.Reason }
        }
        $targetLookup = Get-AnalysisDataActualLookup -Value $TargetValue -Targets $LookupTargets
        if (-not $targetLookup.Comparable) {
            return [pscustomobject]@{ Comparable = $false; Changed = $false; Reason = 'The target lookup does not have a usable table and record identity.' }
        }
        return [pscustomobject]@{
            Comparable = $true
            Changed    = ($candidateLookup.TableName -ine $targetLookup.TableName -or $candidateLookup.Id -ne $targetLookup.Id)
            Reason     = ''
        }
    }
    if ($Kind -eq 'Image') {
        $candidateImage = Get-AnalysisDataImageContent -Value $CandidateValue
        $targetImage = Get-AnalysisDataImageContent -Value $TargetValue
        if (-not $candidateImage.Valid -or -not $targetImage.Valid) {
            return [pscustomobject]@{ Comparable = $false; Changed = $false; Reason = 'Image content is not in a supported byte-array or base64 format.' }
        }
        if ($candidateImage.IsNull -or $targetImage.IsNull) {
            return [pscustomobject]@{
                Comparable = $true
                Changed    = ($candidateImage.IsNull -ne $targetImage.IsNull)
                Reason     = ''
            }
        }
        return [pscustomobject]@{
            Comparable = $true
            Changed    = ((Get-AnalysisDataBytesHash -Bytes $candidateImage.Bytes) -cne (Get-AnalysisDataBytesHash -Bytes $targetImage.Bytes))
            Reason     = ''
        }
    }
    if ($Kind -eq 'File') {
        $candidateFile = Get-AnalysisDataArtifactFileHash -Value $CandidateValue -FilesDirectory $FilesDirectory
        if (-not $candidateFile.Comparable) {
            return [pscustomobject]@{ Comparable = $false; Changed = $false; Reason = $candidateFile.Reason }
        }
        $targetFileReference = Get-AnalysisDataFileReference -Value $TargetValue
        if (-not $targetFileReference.Valid) {
            return [pscustomobject]@{ Comparable = $false; Changed = $false; Reason = 'The target file column does not contain a usable file reference.' }
        }
        if ($candidateFile.IsNull -or $targetFileReference.IsNull) {
            return [pscustomobject]@{
                Comparable = $true
                Changed    = ($candidateFile.IsNull -ne $targetFileReference.IsNull)
                Reason     = ''
            }
        }
        $recordIdField = Get-AnalysisRecordField -Record $TargetRecord -Name 'Id'
        $recordId = [guid]::Empty
        if (-not $recordIdField.Found -or -not [guid]::TryParse([string]$recordIdField.Value, [ref]$recordId)) {
            return [pscustomobject]@{ Comparable = $false; Changed = $false; Reason = 'The target record ID is unavailable for downloading file content.' }
        }
        $targetBytes = [byte[]](
            Get-DataverseFileData `
                -Connection $Connection `
                -TableName $TableName `
                -Id $recordId `
                -ColumnName $ColumnName `
                -AsBytes
        )
        return [pscustomobject]@{
            Comparable = $true
            Changed    = ($candidateFile.Hash -cne (Get-AnalysisDataBytesHash -Bytes $targetBytes))
            Reason     = ''
        }
    }

    return [pscustomobject]@{ Comparable = $false; Changed = $false; Reason = "Unsupported data column type '$Kind'." }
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
        [Parameter(Mandatory)]$Connection,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $config = if ($null -ne $Config) { $Config } else { Get-AnalysisArtifactConfiguration -ArtifactsPath $ArtifactsPath }
    $entries = @(Get-AlmDataEntry -Config $config)
    $operations = [System.Collections.Generic.List[object]]::new()
    $unsupported = [System.Collections.Generic.List[object]]::new()
    $metadataCache = @{}

    foreach ($entry in $entries) {
        $entryPath = Join-Path $ArtifactsPath $entry.Path
        $filesPath = Join-Path $entryPath 'files'
        $deployParameters = $entry.DeployParameters
        $deleteParameters = $entry.DeleteParameters
        $noCreate = $deployParameters.ContainsKey('NoCreate') -and [bool]$deployParameters['NoCreate']
        $noUpdate = $deployParameters.ContainsKey('NoUpdate') -and [bool]$deployParameters['NoUpdate']
        $createOnly = $deployParameters.ContainsKey('CreateOnly') -and [bool]$deployParameters['CreateOnly']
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
        $lookupColumnMap = @{}
        if ($deployParameters.ContainsKey('LookupColumns') -and $deployParameters['LookupColumns'] -is [System.Collections.IDictionary]) {
            foreach ($column in $deployParameters['LookupColumns'].Keys) {
                $lookupColumnMap[[string]$column] = $deployParameters['LookupColumns'][$column]
            }
        }
        $deployMatchOn = if ($deployParameters.ContainsKey('MatchOn')) { $deployParameters['MatchOn'] } else { $entry.MatchOn }
        $deleteMatchOn = if ($deleteParameters.ContainsKey('MatchOn')) { $deleteParameters['MatchOn'] } else { $entry.MatchOn }
        $ignoreColumns = @()
        if ($deployParameters.ContainsKey('IgnoreProperties')) { $ignoreColumns += @($deployParameters['IgnoreProperties']) }
        if ($deployParameters.ContainsKey('NoUpdateColumns')) { $ignoreColumns += @($deployParameters['NoUpdateColumns']) }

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

        $candidateRecords = @(Get-DataverseRecordsFolder -InputPath $entryPath)
        $entityMetadata = if ($candidateRecords.Count -gt 0) {
            Get-AnalysisDataEntityInfo -Connection $Connection -TableName $entry.TableName -MetadataCache $metadataCache
        }
        else {
            $null
        }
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
                $recordIdentity = Get-AnalysisDataRecordIdentity -Record $record -Entry $entry -Index ($index + 1) -MatchOn $deployMatchOn
                $lookupParameters = Get-AnalysisDataRecordLookup -Record $record -MatchOn $deployMatchOn
                if ($null -eq $lookupParameters) {
                    $operations.Add([pscustomobject]@{
                            Operation      = 'Unassessed'
                            Table          = $entry.TableName
                            Record          = $recordIdentity
                            Source          = $entry.Path
                            ChangedColumns  = @()
                            Reason          = 'This record has no Dataverse ID and no match rules, so the target record cannot be resolved safely.'
                        })
                    continue
                }
                $query = @{
                    Connection = $Connection
                    TableName  = $entry.TableName
                }
                foreach ($key in $lookupParameters.Keys) { $query[$key] = $lookupParameters[$key] }
                $targetMatches = @(Get-DataverseRecord @query)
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
                    if (-not $noCreate) {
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

                if ($createOnly) {
                    $operations.Add([pscustomobject]@{
                            Operation      = 'Unassessed'
                            Table          = $entry.TableName
                            Record          = $recordIdentity
                            Source          = $entry.Path
                            ChangedColumns  = @()
                            Reason          = 'CreateOnly attempts to create a record even when a match exists, so the result cannot be predicted safely.'
                        })
                    continue
                }
                if ($noUpdate) {
                    continue
                }
                $specialColumns = [System.Collections.Generic.List[string]]::new()
                $specialChangedColumns = [System.Collections.Generic.List[string]]::new()
                $unassessedColumns = [System.Collections.Generic.List[string]]::new()
                foreach ($column in Get-AnalysisRecordFieldName -Record $record) {
                    if ($column -ieq 'Id' -or $ignoreColumns -icontains $column) { continue }
                    $candidateField = Get-AnalysisRecordField -Record $record -Name $column
                    $targetField = Get-AnalysisRecordField -Record $targetMatches[0] -Name $column
                    $hasLookupConfiguration = $lookupColumnMap.ContainsKey($column)
                    $columnKind = Get-AnalysisDataColumnKind `
                        -ColumnName $column `
                        -EntityMetadata $entityMetadata `
                        -CandidateValue $candidateField.Value `
                        -TargetValue $targetField.Value `
                        -FilesDirectory $filesPath `
                        -LookupConfigured $hasLookupConfiguration
                    if ($columnKind.Kind -eq 'Value') { continue }
                    $specialColumns.Add($column)
                    $lookupKeyColumn = ''
                    if ($hasLookupConfiguration -and $lookupColumnMap[$column] -is [string]) {
                        $lookupKeyColumn = [string]$lookupColumnMap[$column]
                    }
                    $comparison = Get-AnalysisDataColumnComparison `
                        -Kind ([string]$columnKind.Kind) `
                        -CandidateValue $candidateField.Value `
                        -TargetValue $targetField.Value `
                        -TargetFound $targetField.Found `
                        -ColumnName $column `
                        -LookupKeyColumn $lookupKeyColumn `
                        -LookupTargets ([string[]]$columnKind.Targets) `
                        -FilesDirectory $filesPath `
                        -TableName $entry.TableName `
                        -Connection $Connection `
                        -MetadataCache $metadataCache `
                        -TargetRecord $targetMatches[0]
                    if (-not $comparison.Comparable) {
                        $unassessedColumns.Add("$column`: $($comparison.Reason)")
                    }
                    elseif ($comparison.Changed) {
                        $specialChangedColumns.Add($column)
                    }
                }
                $changedColumns = @(
                    @(Get-AnalysisChangedDataColumn `
                            -Candidate $record `
                            -Target $targetMatches[0] `
                            -IgnoredColumns (@($ignoreColumns) + @($specialColumns.ToArray()))) +
                    @($specialChangedColumns.ToArray()) |
                        Sort-Object -Unique
                )
                if ($unassessedColumns.Count -gt 0) {
                    $operations.Add([pscustomobject]@{
                            Operation      = 'Unassessed'
                            Table          = $entry.TableName
                            Record          = Get-AnalysisDataRecordIdentity -Record $targetMatches[0] -Entry $entry -Index ($index + 1) -MatchOn $deployMatchOn
                            Source          = $entry.Path
                            ChangedColumns  = $changedColumns
                            Reason          = "Some columns could not be compared: $($unassessedColumns -join '; ')."
                        })
                    continue
                }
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
            $recordIdentity = Get-AnalysisDataRecordIdentity -Record $record -Entry $entry -Index ($index + 1) -MatchOn $deleteMatchOn
            $lookupParameters = Get-AnalysisDataRecordLookup -Record $record -MatchOn $deleteMatchOn
            if ($null -eq $lookupParameters) {
                $operations.Add([pscustomobject]@{
                        Operation      = 'Unassessed'
                        Table          = $entry.TableName
                        Record          = $recordIdentity
                        Source          = "$($entry.Path)/deletions"
                        ChangedColumns  = @()
                        Reason          = 'This deletion record has no Dataverse ID and no match rules, so the target record cannot be resolved safely.'
                    })
                continue
            }
            $query = @{
                Connection = $Connection
                TableName  = $entry.TableName
            }
            foreach ($key in $lookupParameters.Keys) { $query[$key] = $lookupParameters[$key] }
            $targetMatches = @(Get-DataverseRecord @query)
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
