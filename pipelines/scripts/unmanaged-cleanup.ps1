#
# Cleans stale components from unmanaged solutions during deployment.
#
# Unmanaged imports are additive: removing a component from a solution in source
# control does not remove it from an environment. This module reads the candidate
# solution ZIP, compares it with the target solutioncomponent rows and plans an
# explicit Remove (solution membership only) or Delete (membership and backing
# record/metadata) action. Table children are reconciled from the package's table
# definitions; all other components are compared by their root identity.
#
# The component type to Dataverse table mapping and the delete primitive are
# resolved from live solutioncomponentdefinition, entity metadata and summary
# data. No component-type allowlist is used for deletion.
#
# Remove is the default mode. Delete only removes custom, unmanaged components that
# are not in another solution, have no blocking dependency or managed layer, and
# resolve to a live record or metadata delete primitive. Shared or system metadata
# and anything that cannot be verified are reported and left in place rather than
# guessed. Failed queries fail closed.
#

function Get-CleanupPropertyValue {
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$InputObject,
        [Parameter(Mandatory)][string]$PropertyName
    )
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        if ($InputObject.Contains($PropertyName)) { return $InputObject[$PropertyName] }
        return $null
    }
    $property = $InputObject.PSObject.Properties[$PropertyName]
    if ($null -eq $property) { return $null }
    return $property.Value
}

function Get-AlmUnmanagedCleanupMode {
    <#
    .SYNOPSIS
        Returns the validated unmanaged component cleanup mode for a solution.
    .DESCRIPTION
        Reads the optional unmanagedCleanup setting from a solution configuration
        entry. Missing, null or empty values use Remove. Only Remove and Delete are
        accepted; comparison is case-insensitive and the canonical spelling is
        returned.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$SolutionConfig
    )

    $configured = ''
    if ($null -ne $SolutionConfig -and $SolutionConfig.Contains('unmanagedCleanup') -and $null -ne $SolutionConfig['unmanagedCleanup']) {
        $configured = ([string]$SolutionConfig['unmanagedCleanup']).Trim()
    }
    if ([string]::IsNullOrWhiteSpace($configured)) {
        return 'Remove'
    }
    if ($configured -ieq 'Remove') {
        return 'Remove'
    }
    if ($configured -ieq 'Delete') {
        return 'Delete'
    }
    throw "Solution unmanagedCleanup value '$($SolutionConfig['unmanagedCleanup'])' is invalid. Use 'Remove' or 'Delete'."
}

function Get-AlmNormalizedComponentId {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Value)

    $text = ([string]$Value).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) { return '' }
    $parsed = [guid]::Empty
    if ([guid]::TryParse($text.Trim('{}'), [ref]$parsed)) {
        return $parsed.ToString('D').ToLowerInvariant()
    }
    $match = [regex]::Match($text, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
    if ($match.Success) {
        return ([guid]::Parse($match.Value)).ToString('D').ToLowerInvariant()
    }
    return ''
}

function Get-AlmSolutionFileComponentRecord {
    <#
    .SYNOPSIS
        Extracts candidate component identities from a solution package.
    .DESCRIPTION
        Reads root components directly from solution.xml so every root type and
        its ID/name/behavior is available regardless of the component type. Root
        components discovered by Get-DataverseSolutionFileComponent are merged in
        when present. Table children are extracted by that optional cmdlet; when it
        is unavailable or fails, ChildExtractionAvailable is false so the planner
        treats retained-table children as unassessable instead of assuming the
        candidate package has none.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][string]$SolutionFile)

    $roots = [System.Collections.Generic.List[object]]::new()
    $children = [System.Collections.Generic.List[object]]::new()
    $fullPath = [System.IO.Path]::GetFullPath($SolutionFile)
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        throw "Solution package was not found: $fullPath"
    }

    $archive = [System.IO.Compression.ZipFile]::OpenRead($fullPath)
    try {
        $entry = @($archive.Entries | Where-Object { $_.FullName -ieq 'solution.xml' } | Select-Object -First 1)
        if ($entry.Count -eq 0) {
            throw "Solution package '$fullPath' does not contain solution.xml at its root."
        }
        $reader = [System.IO.StreamReader]::new($entry[0].Open())
        try {
            [xml]$solutionXml = $reader.ReadToEnd()
        }
        finally {
            $reader.Dispose()
        }
    }
    finally {
        $archive.Dispose()
    }

    foreach ($node in $solutionXml.SelectNodes("//*[local-name()='RootComponents']/*[local-name()='RootComponent']")) {
        $typeValue = [string]$node.GetAttribute('type')
        if ($typeValue -notmatch '^\d+$') { continue }
        $behavior = 0
        $behaviorText = [string]$node.GetAttribute('behavior')
        if ($behaviorText -match '^\d+$') { $behavior = [int]$behaviorText }
        $idText = [string]$node.GetAttribute('id')
        $name = [string]$node.GetAttribute('schemaName')
        $roots.Add([pscustomobject]@{
                ComponentType = [int]$typeValue
                ObjectId      = $idText
                NormalizedId  = Get-AlmNormalizedComponentId -Value $idText
                Name          = $name
                Behavior      = $behavior
                IsSubcomponent = $false
            })
    }

    $fileComponentCommand = Get-Command -Name Get-DataverseSolutionFileComponent -ErrorAction SilentlyContinue
    $childExtractionAvailable = $null -ne $fileComponentCommand
    if ($null -ne $fileComponentCommand) {
        $extracted = @()
        try {
            $extracted = @(Get-DataverseSolutionFileComponent -SolutionFile $fullPath -IncludeSubcomponents)
        }
        catch {
            Write-Verbose "Could not extract solution package child components: $($_.Exception.Message)"
            $childExtractionAvailable = $false
        }
        foreach ($item in $extracted) {
            $typeValue = [string](Get-CleanupPropertyValue -InputObject $item -PropertyName 'ComponentType')
            if ($typeValue -notmatch '^\d+$') { continue }
            $identifier = [string](Get-CleanupPropertyValue -InputObject $item -PropertyName 'ObjectId')
            if ([string]::IsNullOrWhiteSpace($identifier)) { continue }
            $normalizedIdentifier = Get-AlmNormalizedComponentId -Value $identifier
            $isSubcomponentValue = Get-CleanupPropertyValue -InputObject $item -PropertyName 'IsSubcomponent'
            if (-not [bool]$isSubcomponentValue) {
                $missingRoot = $true
                foreach ($root in $roots) {
                    if ($root.ComponentType -ne [int]$typeValue) { continue }
                    if (-not [string]::IsNullOrWhiteSpace($normalizedIdentifier) -and $root.NormalizedId -eq $normalizedIdentifier) { $missingRoot = $false; break }
                    if (-not [string]::IsNullOrWhiteSpace([string]$root.Name) -and $root.Name -ieq $identifier) { $missingRoot = $false; break }
                }
                if ($missingRoot) {
                    $behavior = 0
                    $behaviorValue = [string](Get-CleanupPropertyValue -InputObject $item -PropertyName 'Behavior')
                    if ($behaviorValue -match '^\d+$') { $behavior = [int]$behaviorValue }
                    elseif ($behaviorValue -match '(?i)shell') { $behavior = 2 }
                    elseif ($behaviorValue -match '(?i)donotinclude|notinclude') { $behavior = 1 }
                    $roots.Add([pscustomobject]@{
                            ComponentType = [int]$typeValue
                            ObjectId      = $identifier
                            NormalizedId  = $normalizedIdentifier
                            Name          = $identifier
                            Behavior      = $behavior
                            IsSubcomponent = $false
                        })
                }
                continue
            }
            $parentTypeValue = [string](Get-CleanupPropertyValue -InputObject $item -PropertyName 'ParentComponentType')
            $parentType = 0
            if ($parentTypeValue -match '^\d+$') { $parentType = [int]$parentTypeValue }
            $children.Add([pscustomobject]@{
                    ComponentType   = [int]$typeValue
                    Identifier      = $identifier
                    NormalizedId    = $normalizedIdentifier
                    Name            = $identifier
                    ParentType      = $parentType
                    ParentTableName = [string](Get-CleanupPropertyValue -InputObject $item -PropertyName 'ParentTableName')
                })
        }
    }

    return [pscustomobject]@{
        Roots          = @($roots.ToArray())
        Children       = @($children.ToArray())
        ChildExtractionAvailable = $childExtractionAvailable
        SupportedChildTypes = @(2, 10, 14, 22, 26, 59, 60, 10192)
    }
}

function Get-AlmSolutionRecord {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SolutionName
    )
    $solutions = @(Get-DataverseRecord -TableName 'solution' -Columns @('solutionid', 'uniquename', 'ismanaged') -FilterValues @{ uniquename = $SolutionName })
    if ($solutions.Count -eq 0) { return $null }
    return $solutions[0]
}

function Get-AlmTargetComponentData {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][guid]$SolutionId,
        [Parameter()][AllowEmptyCollection()][object[]]$SummaryRows = @()
    )

    $rows = @(Get-DataverseRecord -TableName 'solutioncomponent' -Columns @(
            'solutioncomponentid', 'solutionid', 'componenttype', 'objectid',
            'rootsolutioncomponentid', 'rootcomponentbehavior', 'ismetadata'
        ) -FilterValues @{ solutionid = $SolutionId })

    $normalizedRows = [System.Collections.Generic.List[object]]::new()
    foreach ($row in $rows) {
        $objectId = [string](Get-CleanupPropertyValue -InputObject $row -PropertyName 'objectid')
        $typeValue = [string](Get-CleanupPropertyValue -InputObject $row -PropertyName 'componenttype')
        if ($typeValue -notmatch '^\d+$' -or [string]::IsNullOrWhiteSpace($objectId)) { continue }
        $rowId = [string](Get-CleanupPropertyValue -InputObject $row -PropertyName 'solutioncomponentid')
        $rootId = [string](Get-CleanupPropertyValue -InputObject $row -PropertyName 'rootsolutioncomponentid')
        $behaviorValue = Get-CleanupPropertyValue -InputObject $row -PropertyName 'rootcomponentbehavior'
        $behavior = 0
        if ($behaviorValue -is [System.ValueType] -or $behaviorValue -is [string]) {
            $parsedBehavior = 0
            if ([int]::TryParse([string]$behaviorValue, [ref]$parsedBehavior)) { $behavior = $parsedBehavior }
        }
        $normalizedRows.Add([pscustomobject]@{
                RowId          = $rowId
                ComponentType  = [int]$typeValue
                ObjectId       = $objectId
                NormalizedId   = Get-AlmNormalizedComponentId -Value $objectId
                RootId         = $rootId
                Behavior       = $behavior
                Aliases        = @()
                IsRoot         = [string]::IsNullOrWhiteSpace($rootId) -or $rootId -ieq $rowId
            })
    }

    $aliasByIdentity = @{}
    foreach ($summary in @($SummaryRows)) {
        $typeValue = [string](Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_componenttype')
        $typeParsed = 0
        if (-not [int]::TryParse($typeValue, [ref]$typeParsed)) { continue }
        $objectId = [string](Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_objectid')
        $normalizedId = Get-AlmNormalizedComponentId -Value $objectId
        $aliases = @(
            'msdyn_schemaname','msdyn_uniquename','msdyn_name','msdyn_displayname'
        ) | ForEach-Object { [string](Get-CleanupPropertyValue -InputObject $summary -PropertyName $_) } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            ForEach-Object { $_.ToLowerInvariant() }
        if ([string]::IsNullOrWhiteSpace($normalizedId)) { continue }
        $key = "$typeParsed|$normalizedId"
        if (-not $aliasByIdentity.ContainsKey($key)) {
            $aliasByIdentity[$key] = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        }
        foreach ($alias in $aliases) { [void]$aliasByIdentity[$key].Add($alias) }
    }
    foreach ($row in $normalizedRows) {
        $key = "$($row.ComponentType)|$($row.NormalizedId)"
        if ($aliasByIdentity.ContainsKey($key)) {
            $row.Aliases = @($aliasByIdentity[$key])
        }
    }

    return [pscustomobject]@{
        Rows    = @($normalizedRows.ToArray())
        Aliases = $aliasByIdentity
    }
}

function Get-AlmComponentSummaryRow {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][guid]$SolutionId)

    try {
        return @(Get-DataverseRecord -TableName 'msdyn_solutioncomponentsummary' -Columns @(
                'msdyn_componenttype', 'msdyn_componenttypename', 'msdyn_componentlogicalname',
                'msdyn_primaryentityname', 'msdyn_primaryidattribute', 'msdyn_objectid',
                'msdyn_displayname', 'msdyn_name', 'msdyn_uniquename', 'msdyn_schemaname'
            ) -FilterValues @{ msdyn_solutionid = $SolutionId } -Top 5000)
    }
    catch {
        Write-Verbose "Component summary rows are unavailable for cleanup mapping: $($_.Exception.Message)"
        return @()
    }
}

function Get-AlmComponentDefinitionRow {
    [CmdletBinding()]
    [OutputType([object[]])]
    param()
    try {
        return @(Get-DataverseRecord -TableName 'solutioncomponentdefinition' -Columns @(
                'solutioncomponenttype', 'objecttypecode', 'name', 'primaryentityname',
                'rootcomponent', 'rootattributename', 'parentattributename',
                'groupparentcomponenttype', 'viewabledescendentcomponenttype',
                'componentxpath', 'isviewable', 'isdisplayable', 'ismetadata'
            ))
    }
    catch {
        Write-Verbose "Solution component definitions are unavailable: $($_.Exception.Message)"
        return @()
    }
}

function Get-AlmEntityMetadataIndex {
    [CmdletBinding()]
    param()
    $clearCacheCommand = Get-Command -Name Clear-DataverseMetadataCache -ErrorAction SilentlyContinue
    if ($null -ne $clearCacheCommand) {
        try { Clear-DataverseMetadataCache } catch { Write-Verbose "Could not clear Dataverse metadata cache: $($_.Exception.Message)" }
    }
    try {
        $entities = @(Get-DataverseEntityMetadata -ExcludeAttributes -ExcludeRelationships -ExcludePrivileges)
    }
    catch {
        Write-Verbose "Entity metadata is unavailable for cleanup mapping: $($_.Exception.Message)"
        $entities = @()
    }
    $byName = @{}
    $byTypeCode = @{}
    $byMetadataId = @{}
    foreach ($entity in $entities) {
        $logicalName = [string](Get-CleanupPropertyValue -InputObject $entity -PropertyName 'LogicalName')
        if ([string]::IsNullOrWhiteSpace($logicalName)) { continue }
        $byName[$logicalName.ToLowerInvariant()] = $entity
        $typeCode = [string](Get-CleanupPropertyValue -InputObject $entity -PropertyName 'ObjectTypeCode')
        if ($typeCode -match '^\d+$') {
            if (-not $byTypeCode.ContainsKey($typeCode)) { $byTypeCode[$typeCode] = [System.Collections.Generic.List[object]]::new() }
            $byTypeCode[$typeCode].Add($entity)
        }
        $metadataId = Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $entity -PropertyName 'MetadataId')
        if (-not [string]::IsNullOrWhiteSpace($metadataId)) { $byMetadataId[$metadataId] = $entity }
    }
    return [pscustomobject]@{
        All         = @($entities)
        ByName      = $byName
        ByTypeCode  = $byTypeCode
        ByMetadataId = $byMetadataId
    }
}

function Resolve-AlmComponentTableMapping {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$ComponentType,
        [Parameter()][AllowNull()][string]$ObjectId,
        [Parameter()][AllowNull()][object]$Definition,
        [Parameter()][AllowNull()][object]$SummaryRow,
        [Parameter(Mandatory)]$EntityIndex,
        [Parameter()][AllowEmptyCollection()][object[]]$TypeSummaryRows = @()
    )

    $tableName = ''
    $primaryIdAttribute = ''
    $primaryNameAttribute = ''
    $mappingSource = ''
    $isMetadata = $null
    if ($null -ne $Definition) {
        $metadataValue = Get-CleanupPropertyValue -InputObject $Definition -PropertyName 'ismetadata'
        if ($null -ne $metadataValue) {
            if ($metadataValue -is [bool]) { $isMetadata = [bool]$metadataValue }
            elseif ([string]$metadataValue -match '^(1|true)$') { $isMetadata = $true }
            elseif ([string]$metadataValue -match '^(0|false)$') { $isMetadata = $false }
        }
    }

    if ($ComponentType -eq 1) {
        $normalizedId = Get-AlmNormalizedComponentId -Value $ObjectId
        $entity = $null
        if (-not [string]::IsNullOrWhiteSpace($normalizedId) -and $EntityIndex.ByMetadataId.ContainsKey($normalizedId)) {
            $entity = $EntityIndex.ByMetadataId[$normalizedId]
        }
        if ($null -ne $entity) {
            $tableName = [string](Get-CleanupPropertyValue -InputObject $entity -PropertyName 'LogicalName')
            $primaryIdAttribute = [string](Get-CleanupPropertyValue -InputObject $entity -PropertyName 'PrimaryIdAttribute')
            $primaryNameAttribute = [string](Get-CleanupPropertyValue -InputObject $entity -PropertyName 'PrimaryNameAttribute')
            $mappingSource = 'EntityMetadata'
        }
    }

    if ([string]::IsNullOrWhiteSpace($tableName) -and $null -ne $Definition) {
        $candidate = [string](Get-CleanupPropertyValue -InputObject $Definition -PropertyName 'primaryentityname')
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and $EntityIndex.ByName.ContainsKey($candidate.ToLowerInvariant())) {
            $tableName = $candidate
            $mappingSource = 'solutioncomponentdefinition'
        }
    }
    if ([string]::IsNullOrWhiteSpace($tableName) -and $null -ne $SummaryRow) {
        $candidate = [string](Get-CleanupPropertyValue -InputObject $SummaryRow -PropertyName 'msdyn_primaryentityname')
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and $EntityIndex.ByName.ContainsKey($candidate.ToLowerInvariant())) {
            $tableName = $candidate
            $mappingSource = 'msdyn_solutioncomponentsummary'
        }
    }
    if ([string]::IsNullOrWhiteSpace($tableName)) {
        $candidates = @(
            $TypeSummaryRows |
                Where-Object { [string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'msdyn_componenttype') -eq [string]$ComponentType } |
                ForEach-Object { [string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'msdyn_primaryentityname') } |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                Select-Object -Unique
        )
        if ($candidates.Count -eq 1 -and $EntityIndex.ByName.ContainsKey($candidates[0].ToLowerInvariant())) {
            $tableName = $candidates[0]
            $mappingSource = 'msdyn_solutioncomponentcountsummary'
        }
    }
    if ([string]::IsNullOrWhiteSpace($tableName)) {
        $allDefinitions = @(Get-AlmComponentDefinitionRow)
        $typeDefinitions = @($allDefinitions | Where-Object { [string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'solutioncomponenttype') -eq [string]$ComponentType })
        $tables = @($typeDefinitions | ForEach-Object { [string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'primaryentityname') } | Where-Object { $_ } | Select-Object -Unique)
        if ($tables.Count -eq 1 -and $EntityIndex.ByName.ContainsKey($tables[0].ToLowerInvariant())) {
            $tableName = $tables[0]
            $mappingSource = 'solutioncomponentdefinition'
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($tableName) -and $EntityIndex.ByName.ContainsKey($tableName.ToLowerInvariant())) {
        $entity = $EntityIndex.ByName[$tableName.ToLowerInvariant()]
        if ([string]::IsNullOrWhiteSpace($primaryIdAttribute)) {
            $primaryIdAttribute = [string](Get-CleanupPropertyValue -InputObject $entity -PropertyName 'PrimaryIdAttribute')
        }
        if ([string]::IsNullOrWhiteSpace($primaryNameAttribute)) {
            $primaryNameAttribute = [string](Get-CleanupPropertyValue -InputObject $entity -PropertyName 'PrimaryNameAttribute')
        }
    }
    if ([string]::IsNullOrWhiteSpace($primaryIdAttribute) -and $null -ne $SummaryRow) {
        $primaryIdAttribute = [string](Get-CleanupPropertyValue -InputObject $SummaryRow -PropertyName 'msdyn_primaryidattribute')
    }

    return [pscustomobject]@{
        TableName           = $tableName
        PrimaryIdAttribute  = $primaryIdAttribute
        PrimaryNameAttribute = $primaryNameAttribute
        MappingSource       = $mappingSource
        IsMetadata          = $isMetadata
    }
}

function Get-CleanupBooleanValue {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][object]$InputObject,
        [Parameter(Mandatory)][string]$PropertyName
    )
    $value = Get-CleanupPropertyValue -InputObject $InputObject -PropertyName $PropertyName
    if ($null -eq $value) { return $null }
    if ($value -is [bool]) { return $value }
    $text = ([string]$value).Trim()
    if ($text -match '^(1|true)$') { return $true }
    if ($text -match '^(0|false)$') { return $false }
    return $null
}

function Get-AlmMetadataDeletePrimitive {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$ComponentType,
        [Parameter(Mandatory)][string]$NormalizedId,
        [Parameter()][AllowNull()][object]$SummaryRow,
        [Parameter()][AllowNull()][object]$Definition,
        [Parameter(Mandatory)]$EntityIndex
    )

    if ($ComponentType -eq 1 -and $EntityIndex.ByMetadataId.ContainsKey($NormalizedId)) {
        $entity = $EntityIndex.ByMetadataId[$NormalizedId]
        $logicalName = [string](Get-CleanupPropertyValue -InputObject $entity -PropertyName 'LogicalName')
        if (-not [string]::IsNullOrWhiteSpace($logicalName)) {
            $isCustom = Get-CleanupBooleanValue -InputObject $entity -PropertyName 'IsCustomEntity'
            $isManaged = Get-CleanupBooleanValue -InputObject $entity -PropertyName 'IsManaged'
            if ($isCustom -ne $true -or $isManaged -eq $true) {
                return [pscustomobject]@{
                    Kind          = 'EntityMetadata'
                    EntityName    = $logicalName
                    Display       = "entity metadata '$logicalName'"
                    BlockedReason = "Entity metadata '$logicalName' is not a custom unmanaged table; deletion was not attempted."
                }
            }
            return [pscustomobject]@{ Kind = 'EntityMetadata'; EntityName = $logicalName; Display = "entity metadata '$logicalName'" }
        }
    }

    $entityName = ''
    if ($null -ne $SummaryRow) {
        $entityName = [string](Get-CleanupPropertyValue -InputObject $SummaryRow -PropertyName 'msdyn_primaryentityname')
    }
    if ([string]::IsNullOrWhiteSpace($entityName) -and $null -ne $Definition) {
        $entityName = [string](Get-CleanupPropertyValue -InputObject $Definition -PropertyName 'primaryentityname')
    }

    if ($ComponentType -eq 2 -and -not [string]::IsNullOrWhiteSpace($entityName)) {
        $attributeCommand = Get-Command -Name Get-DataverseAttributeMetadata -ErrorAction SilentlyContinue
        if ($null -ne $attributeCommand) {
            try {
                $attributes = @(Get-DataverseAttributeMetadata -EntityName $entityName)
                $attribute = @($attributes | Where-Object {
                        (Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $_ -PropertyName 'MetadataId')) -eq $NormalizedId
                    } | Select-Object -First 1)
                if ($attribute.Count -gt 0) {
                    $attributeName = [string](Get-CleanupPropertyValue -InputObject $attribute[0] -PropertyName 'LogicalName')
                    if (-not [string]::IsNullOrWhiteSpace($attributeName)) {
                        $isCustom = Get-CleanupBooleanValue -InputObject $attribute[0] -PropertyName 'IsCustomAttribute'
                        $isManaged = Get-CleanupBooleanValue -InputObject $attribute[0] -PropertyName 'IsManaged'
                        if ($isCustom -ne $true -or $isManaged -eq $true) {
                            return [pscustomobject]@{
                                Kind          = 'AttributeMetadata'
                                EntityName    = $entityName
                                AttributeName = $attributeName
                                Display       = "attribute metadata '$entityName.$attributeName'"
                                BlockedReason = "Attribute metadata '$entityName.$attributeName' is not a custom unmanaged column; deletion was not attempted."
                            }
                        }
                        return [pscustomobject]@{ Kind = 'AttributeMetadata'; EntityName = $entityName; AttributeName = $attributeName; Display = "attribute metadata '$entityName.$attributeName'" }
                    }
                }
            }
            catch {
                Write-Verbose "Could not resolve attribute metadata for cleanup: $($_.Exception.Message)"
            }
        }
    }

    if ($ComponentType -eq 10) {
        $relationshipCommand = Get-Command -Name Get-DataverseRelationshipMetadata -ErrorAction SilentlyContinue
        if ($null -ne $relationshipCommand) {
            try {
                $relationships = @(Get-DataverseRelationshipMetadata)
                $relationship = @($relationships | Where-Object {
                        (Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $_ -PropertyName 'MetadataId')) -eq $NormalizedId
                    } | Select-Object -First 1)
                if ($relationship.Count -gt 0) {
                    $schemaName = [string](Get-CleanupPropertyValue -InputObject $relationship[0] -PropertyName 'SchemaName')
                    if (-not [string]::IsNullOrWhiteSpace($schemaName)) {
                        $isCustom = Get-CleanupBooleanValue -InputObject $relationship[0] -PropertyName 'IsCustomRelationship'
                        $isManaged = Get-CleanupBooleanValue -InputObject $relationship[0] -PropertyName 'IsManaged'
                        if ($isCustom -ne $true -or $isManaged -eq $true) {
                            return [pscustomobject]@{
                                Kind          = 'RelationshipMetadata'
                                SchemaName    = $schemaName
                                Display       = "relationship metadata '$schemaName'"
                                BlockedReason = "Relationship metadata '$schemaName' is not a custom unmanaged relationship; deletion was not attempted."
                            }
                        }
                        return [pscustomobject]@{ Kind = 'RelationshipMetadata'; SchemaName = $schemaName; Display = "relationship metadata '$schemaName'" }
                    }
                }
            }
            catch {
                Write-Verbose "Could not resolve relationship metadata for cleanup: $($_.Exception.Message)"
            }
        }
    }

    if ($ComponentType -eq 9) {
        $optionSetCommand = Get-Command -Name Get-DataverseOptionSetMetadata -ErrorAction SilentlyContinue
        if ($null -ne $optionSetCommand) {
            try {
                $optionSets = @(Get-DataverseOptionSetMetadata)
                $optionSet = @($optionSets | Where-Object {
                        (Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $_ -PropertyName 'MetadataId')) -eq $NormalizedId
                    } | Select-Object -First 1)
                if ($optionSet.Count -gt 0) {
                    $name = [string](Get-CleanupPropertyValue -InputObject $optionSet[0] -PropertyName 'Name')
                    if (-not [string]::IsNullOrWhiteSpace($name)) {
                        $isCustom = Get-CleanupBooleanValue -InputObject $optionSet[0] -PropertyName 'IsCustomOptionSet'
                        $isManaged = Get-CleanupBooleanValue -InputObject $optionSet[0] -PropertyName 'IsManaged'
                        if ($isCustom -ne $true -or $isManaged -eq $true) {
                            return [pscustomobject]@{
                                Kind          = 'OptionSetMetadata'
                                Name          = $name
                                Display       = "option set metadata '$name'"
                                BlockedReason = "Option set metadata '$name' is not a custom unmanaged option set; deletion was not attempted."
                            }
                        }
                        return [pscustomobject]@{ Kind = 'OptionSetMetadata'; Name = $name; Display = "option set metadata '$name'" }
                    }
                }
            }
            catch {
                Write-Verbose "Could not resolve option set metadata for cleanup: $($_.Exception.Message)"
            }
        }
    }

    if ($ComponentType -eq 14 -and -not [string]::IsNullOrWhiteSpace($entityName)) {
        $keyCommand = Get-Command -Name Get-DataverseEntityKeyMetadata -ErrorAction SilentlyContinue
        if ($null -ne $keyCommand) {
            try {
                $keys = @(Get-DataverseEntityKeyMetadata -EntityName $entityName)
                $key = @($keys | Where-Object {
                        (Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $_ -PropertyName 'MetadataId')) -eq $NormalizedId
                    } | Select-Object -First 1)
                if ($key.Count -gt 0) {
                    $keyName = [string](Get-CleanupPropertyValue -InputObject $key[0] -PropertyName 'LogicalName')
                    if (-not [string]::IsNullOrWhiteSpace($keyName)) {
                        $parentEntity = if ($EntityIndex.ByName.ContainsKey($entityName.ToLowerInvariant())) { $EntityIndex.ByName[$entityName.ToLowerInvariant()] } else { $null }
                        $parentCustom = Get-CleanupBooleanValue -InputObject $parentEntity -PropertyName 'IsCustomEntity'
                        $parentManaged = Get-CleanupBooleanValue -InputObject $parentEntity -PropertyName 'IsManaged'
                        $keyManaged = Get-CleanupBooleanValue -InputObject $key[0] -PropertyName 'IsManaged'
                        if ($parentCustom -ne $true -or $parentManaged -eq $true -or $keyManaged -eq $true) {
                            return [pscustomobject]@{
                                Kind          = 'EntityKeyMetadata'
                                EntityName    = $entityName
                                KeyName       = $keyName
                                Display       = "entity key metadata '$entityName.$keyName'"
                                BlockedReason = "Entity key metadata '$entityName.$keyName' is not on a custom unmanaged table or is managed; deletion was not attempted."
                            }
                        }
                        return [pscustomobject]@{ Kind = 'EntityKeyMetadata'; EntityName = $entityName; KeyName = $keyName; Display = "entity key metadata '$entityName.$keyName'" }
                    }
                }
            }
            catch {
                Write-Verbose "Could not resolve entity key metadata for cleanup: $($_.Exception.Message)"
            }
        }
    }

    return $null
}

function Get-AlmUnmanagedCleanupPlan {
    # Compatibility entry point for callers that request the read-only plan.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][string]$SolutionFile,
        [Parameter()][ValidateSet('Remove', 'Delete')][string]$Mode = 'Remove'
    )
    return Get-AlmStaleComponentPlan -SolutionName $SolutionName -SolutionFile $SolutionFile -Mode $Mode
}

function Get-AlmStaleComponentPlan {
    <#
    .SYNOPSIS
        Builds a read-only stale component plan for one unmanaged solution.
    .OUTPUTS
        Plan object with Items, Mode, SolutionName and Summary counts.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][string]$SolutionFile,
        [Parameter()][ValidateSet('Remove', 'Delete')][string]$Mode = 'Remove'
    )

    $solution = Get-AlmSolutionRecord -SolutionName $SolutionName
    $plan = [pscustomobject]@{
        SolutionName    = $SolutionName
        Mode            = $Mode
        TargetInstalled = $false
        TargetManaged   = $false
        Items           = @()
        Summary         = [pscustomobject]@{
            Total = 0; Remove = 0; Delete = 0; Shared = 0; Skipped = 0
        }
    }
    if ($null -eq $solution) {
        return $plan
    }
    $plan.TargetInstalled = $true
    $isManagedValue = Get-CleanupPropertyValue -InputObject $solution -PropertyName 'ismanaged'
    if ($isManagedValue -is [bool] -and $isManagedValue) {
        $plan.TargetManaged = $true
        return $plan
    }
    if ([string]$isManagedValue -match '^(1|true)$') {
        $plan.TargetManaged = $true
        return $plan
    }
    $solutionIdText = [string](Get-CleanupPropertyValue -InputObject $solution -PropertyName 'solutionid')
    $solutionId = [guid]::Empty
    if (-not [guid]::TryParse($solutionIdText, [ref]$solutionId)) {
        return $plan
    }

    $summaryRows = @(Get-AlmComponentSummaryRow -SolutionId $solutionId)
    $targetData = Get-AlmTargetComponentData -SolutionId $solutionId -SummaryRows $summaryRows
    if (@($targetData.Rows).Count -eq 0) {
        return $plan
    }

    $candidate = Get-AlmSolutionFileComponentRecord -SolutionFile $SolutionFile
    $targetRows = @($targetData.Rows)
    $targetRoots = @($targetRows | Where-Object { $_.IsRoot })
    $targetChildren = [System.Collections.Generic.List[object]]::new()
    foreach ($child in @($targetRows | Where-Object { -not $_.IsRoot })) { $targetChildren.Add($child) }
    $rawRowKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($row in $targetRows) {
        if (-not [string]::IsNullOrWhiteSpace($row.NormalizedId)) {
            [void]$rawRowKeys.Add("$($row.ComponentType)|$($row.NormalizedId)")
        }
    }
    $entityIndex = Get-AlmEntityMetadataIndex

    foreach ($targetRoot in $targetRoots) {
        if ($targetRoot.ComponentType -ne 1 -or [string]::IsNullOrWhiteSpace($targetRoot.NormalizedId)) { continue }
        if (-not $entityIndex.ByMetadataId.ContainsKey($targetRoot.NormalizedId)) { continue }
        $entity = $entityIndex.ByMetadataId[$targetRoot.NormalizedId]
        $entityAliases = @(
            [string](Get-CleanupPropertyValue -InputObject $entity -PropertyName 'LogicalName')
            [string](Get-CleanupPropertyValue -InputObject $entity -PropertyName 'SchemaName')
        ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.ToLowerInvariant() }
        $targetRoot.Aliases = @(@($targetRoot.Aliases) + @($entityAliases) | Select-Object -Unique)
    }

    # Tables included with behavior 0 imply their child components in the
    # solution summary, while solutioncomponent only stores the root row. Add
    # those implied rows so stale children are compared and resolved by their
    # real object IDs.
    $summaryAttributeCache = @{}
    $summaryRelationshipCache = $null
    $summaryOptionSetCache = $null
    foreach ($summary in $summaryRows) {
        $typeValue = [string](Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_componenttype')
        $typeParsed = 0
        if (-not [int]::TryParse($typeValue, [ref]$typeParsed) -or $typeParsed -eq 1) { continue }
        $objectId = [string](Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_objectid')
        $normalizedId = Get-AlmNormalizedComponentId -Value $objectId
        if ([string]::IsNullOrWhiteSpace($normalizedId)) { continue }
        if ($rawRowKeys.Contains("$typeParsed|$normalizedId")) { continue }
        $primaryEntity = [string](Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_primaryentityname')
        if ([string]::IsNullOrWhiteSpace($primaryEntity)) { continue }
        $isKnownTableChild = $false
        $parentRoot = $null
        foreach ($root in $targetRoots) {
            if ($root.ComponentType -ne 1) { continue }
            if (@($root.Aliases) -contains $primaryEntity.ToLowerInvariant()) {
                $isKnownTableChild = $true
                $parentRoot = $root
                break
            }
        }
        if (-not $isKnownTableChild) { continue }
        $aliases = @(
            Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_schemaname'
            Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_uniquename'
            Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_name'
            Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_displayname'
        ) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { ([string]$_).ToLowerInvariant() }
        $isSystemComponent = $false
        if ($typeParsed -eq 2) {
            $tableKey = $parentRoot.ObjectId
            if (-not $summaryAttributeCache.ContainsKey($tableKey)) {
                try { $summaryAttributeCache[$tableKey] = @(Get-DataverseAttributeMetadata -EntityName $primaryEntity) }
                catch { $summaryAttributeCache[$tableKey] = @() }
            }
            $attribute = @($summaryAttributeCache[$tableKey] | Where-Object {
                    (Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $_ -PropertyName 'MetadataId')) -eq $normalizedId -or
                    ($aliases -contains ([string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'LogicalName')).ToLowerInvariant()) -or
                    ($aliases -contains ([string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'SchemaName')).ToLowerInvariant())
                } | Select-Object -First 1)
            if ($attribute.Count -gt 0) {
                $objectId = [string](Get-CleanupPropertyValue -InputObject $attribute[0] -PropertyName 'MetadataId')
                $normalizedId = Get-AlmNormalizedComponentId -Value $objectId
                $aliases += @(
                    [string](Get-CleanupPropertyValue -InputObject $attribute[0] -PropertyName 'LogicalName')
                    [string](Get-CleanupPropertyValue -InputObject $attribute[0] -PropertyName 'SchemaName')
                ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.ToLowerInvariant() }
                $customValue = Get-CleanupBooleanValue -InputObject $attribute[0] -PropertyName 'IsCustomAttribute'
                $managedValue = Get-CleanupBooleanValue -InputObject $attribute[0] -PropertyName 'IsManaged'
                $isSystemComponent = $customValue -eq $false -or $managedValue -eq $true
            }
        }
        elseif ($typeParsed -eq 10) {
            if ($null -eq $summaryRelationshipCache) {
                try { $summaryRelationshipCache = @(Get-DataverseRelationshipMetadata) }
                catch { $summaryRelationshipCache = @() }
            }
            $relationship = @($summaryRelationshipCache | Where-Object {
                    (Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $_ -PropertyName 'MetadataId')) -eq $normalizedId -or
                    ($aliases -contains ([string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'SchemaName')).ToLowerInvariant()) -or
                    ($aliases -contains ([string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'Name')).ToLowerInvariant())
                } | Select-Object -First 1)
            if ($relationship.Count -gt 0) {
                $objectId = [string](Get-CleanupPropertyValue -InputObject $relationship[0] -PropertyName 'MetadataId')
                $normalizedId = Get-AlmNormalizedComponentId -Value $objectId
                $aliases += @(
                    [string](Get-CleanupPropertyValue -InputObject $relationship[0] -PropertyName 'SchemaName')
                    [string](Get-CleanupPropertyValue -InputObject $relationship[0] -PropertyName 'Name')
                ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.ToLowerInvariant() }
                $customValue = Get-CleanupBooleanValue -InputObject $relationship[0] -PropertyName 'IsCustomRelationship'
                $managedValue = Get-CleanupBooleanValue -InputObject $relationship[0] -PropertyName 'IsManaged'
                $isSystemComponent = $customValue -eq $false -or $managedValue -eq $true
            }
        }
        elseif ($typeParsed -eq 9) {
            if ($null -eq $summaryOptionSetCache) {
                try { $summaryOptionSetCache = @(Get-DataverseOptionSetMetadata) }
                catch { $summaryOptionSetCache = @() }
            }
            $optionSet = @($summaryOptionSetCache | Where-Object {
                    (Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $_ -PropertyName 'MetadataId')) -eq $normalizedId -or
                    ($aliases -contains ([string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'Name')).ToLowerInvariant())
                } | Select-Object -First 1)
            if ($optionSet.Count -gt 0) {
                $objectId = [string](Get-CleanupPropertyValue -InputObject $optionSet[0] -PropertyName 'MetadataId')
                $normalizedId = Get-AlmNormalizedComponentId -Value $objectId
                $aliases += ([string](Get-CleanupPropertyValue -InputObject $optionSet[0] -PropertyName 'Name')).ToLowerInvariant()
                $customValue = Get-CleanupBooleanValue -InputObject $optionSet[0] -PropertyName 'IsCustomOptionSet'
                $managedValue = Get-CleanupBooleanValue -InputObject $optionSet[0] -PropertyName 'IsManaged'
                $isSystemComponent = $customValue -eq $false -or $managedValue -eq $true
            }
        }
        elseif ($typeParsed -eq 14) {
            try { $keys = @(Get-DataverseEntityKeyMetadata -EntityName $primaryEntity) } catch { $keys = @() }
            $key = @($keys | Where-Object {
                    (Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $_ -PropertyName 'MetadataId')) -eq $normalizedId -or
                    ($aliases -contains ([string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'LogicalName')).ToLowerInvariant())
                } | Select-Object -First 1)
            if ($key.Count -gt 0) {
                $objectId = [string](Get-CleanupPropertyValue -InputObject $key[0] -PropertyName 'MetadataId')
                $normalizedId = Get-AlmNormalizedComponentId -Value $objectId
                $aliases += ([string](Get-CleanupPropertyValue -InputObject $key[0] -PropertyName 'LogicalName')).ToLowerInvariant()
                $parentEntityMetadata = if ($entityIndex.ByName.ContainsKey($primaryEntity.ToLowerInvariant())) { $entityIndex.ByName[$primaryEntity.ToLowerInvariant()] } else { $null }
                $parentCustom = Get-CleanupBooleanValue -InputObject $parentEntityMetadata -PropertyName 'IsCustomEntity'
                $parentManaged = Get-CleanupBooleanValue -InputObject $parentEntityMetadata -PropertyName 'IsManaged'
                $keyManaged = Get-CleanupBooleanValue -InputObject $key[0] -PropertyName 'IsManaged'
                $isSystemComponent = $parentCustom -eq $false -or $parentManaged -eq $true -or $keyManaged -eq $true
            }
        }
        $targetChildren.Add([pscustomobject]@{
                RowId                = ''
                ComponentType        = $typeParsed
                ObjectId             = $objectId
                NormalizedId         = $normalizedId
                RootId               = [string]$parentRoot.RowId
                Behavior             = 0
                Aliases              = @($aliases | Select-Object -Unique)
                IsRoot               = $false
                HasExplicitMembership = $false
                ParentTableName      = $primaryEntity
                IsSystem             = $isSystemComponent
            })
    }

    $impliedComponentCommand = Get-Command -Name Get-DataverseSolutionComponent -ErrorAction SilentlyContinue
    if ($null -ne $impliedComponentCommand) {
        try {
            $impliedRows = @(Get-DataverseSolutionComponent -SolutionName $SolutionName -IncludeImpliedSubcomponents)
            $liveAttributeCache = @{}
            foreach ($implied in $impliedRows) {
                $isSubValue = Get-CleanupPropertyValue -InputObject $implied -PropertyName 'IsSubcomponent'
                if (-not [bool]$isSubValue) { continue }
                $typeText = [string](Get-CleanupPropertyValue -InputObject $implied -PropertyName 'ComponentType')
                $typeParsed = 0
                if (-not [int]::TryParse($typeText, [ref]$typeParsed) -or $typeParsed -eq 1) { continue }
                $parentTableName = [string](Get-CleanupPropertyValue -InputObject $implied -PropertyName 'ParentTableName')
                if ([string]::IsNullOrWhiteSpace($parentTableName)) { continue }
                $parentRoot = $null
                foreach ($root in $targetRoots) {
                    if ($root.ComponentType -ne 1) { continue }
                    if (@($root.Aliases) -contains $parentTableName.ToLowerInvariant() -or
                        (@($root.Aliases) -contains ($parentTableName.ToLowerInvariant() -replace '[^a-z0-9]', ''))) {
                        $parentRoot = $root
                        break
                    }
                }
                if ($null -eq $parentRoot) { continue }
                $identifier = [string](Get-CleanupPropertyValue -InputObject $implied -PropertyName 'ObjectId')
                if ([string]::IsNullOrWhiteSpace($identifier)) { continue }
                $resolvedId = $identifier
                $aliases = @($identifier.ToLowerInvariant())
                $resolvedName = $identifier
                $isSystemComponent = $false
                if ($typeParsed -eq 2) {
                    $tableKey = $parentRoot.ObjectId
                    if (-not $liveAttributeCache.ContainsKey($tableKey)) {
                        try { $liveAttributeCache[$tableKey] = @(Get-DataverseAttributeMetadata -EntityName $parentTableName) }
                        catch { $liveAttributeCache[$tableKey] = @() }
                    }
                    $attribute = @($liveAttributeCache[$tableKey] | Where-Object {
                            ([string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'LogicalName') -ieq $identifier) -or
                            ([string](Get-CleanupPropertyValue -InputObject $_ -PropertyName 'SchemaName') -ieq $identifier)
                        } | Select-Object -First 1)
                    if ($attribute.Count -eq 0) { continue }
                    $resolvedId = [string](Get-CleanupPropertyValue -InputObject $attribute[0] -PropertyName 'MetadataId')
                    $aliases += @(
                        [string](Get-CleanupPropertyValue -InputObject $attribute[0] -PropertyName 'LogicalName')
                        [string](Get-CleanupPropertyValue -InputObject $attribute[0] -PropertyName 'SchemaName')
                    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.ToLowerInvariant() }
                    $resolvedName = [string](Get-CleanupPropertyValue -InputObject $attribute[0] -PropertyName 'LogicalName')
                    $customValue = Get-CleanupBooleanValue -InputObject $attribute[0] -PropertyName 'IsCustomAttribute'
                    $managedValue = Get-CleanupBooleanValue -InputObject $attribute[0] -PropertyName 'IsManaged'
                    $isSystemComponent = $customValue -eq $false -or $managedValue -eq $true
                }
                elseif ($typeParsed -eq 10) {
                    try {
                        $relationship = @(Get-DataverseRelationshipMetadata -RelationshipName $identifier | Select-Object -First 1)
                    }
                    catch { $relationship = @() }
                    if ($relationship.Count -eq 0) { continue }
                    $resolvedId = [string](Get-CleanupPropertyValue -InputObject $relationship[0] -PropertyName 'MetadataId')
                    $aliases += @(
                        [string](Get-CleanupPropertyValue -InputObject $relationship[0] -PropertyName 'SchemaName')
                        [string](Get-CleanupPropertyValue -InputObject $relationship[0] -PropertyName 'Name')
                    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.ToLowerInvariant() }
                    $customValue = Get-CleanupBooleanValue -InputObject $relationship[0] -PropertyName 'IsCustomRelationship'
                    $managedValue = Get-CleanupBooleanValue -InputObject $relationship[0] -PropertyName 'IsManaged'
                    $isSystemComponent = $customValue -eq $false -or $managedValue -eq $true
                }
                elseif ($typeParsed -eq 14) {
                    try {
                        $key = @(Get-DataverseEntityKeyMetadata -EntityName $parentTableName -KeyName $identifier | Select-Object -First 1)
                    }
                    catch { $key = @() }
                    if ($key.Count -eq 0) { continue }
                    $resolvedId = [string](Get-CleanupPropertyValue -InputObject $key[0] -PropertyName 'MetadataId')
                    $parentEntityMetadata = if ($entityIndex.ByName.ContainsKey($parentTableName.ToLowerInvariant())) { $entityIndex.ByName[$parentTableName.ToLowerInvariant()] } else { $null }
                    $parentCustom = Get-CleanupBooleanValue -InputObject $parentEntityMetadata -PropertyName 'IsCustomEntity'
                    $parentManaged = Get-CleanupBooleanValue -InputObject $parentEntityMetadata -PropertyName 'IsManaged'
                    $keyManaged = Get-CleanupBooleanValue -InputObject $key[0] -PropertyName 'IsManaged'
                    $isSystemComponent = $parentCustom -eq $false -or $parentManaged -eq $true -or $keyManaged -eq $true
                }
                $normalizedId = Get-AlmNormalizedComponentId -Value $resolvedId
                if ([string]::IsNullOrWhiteSpace($normalizedId)) { $normalizedId = '' }
                $duplicate = @($targetChildren.ToArray() | Where-Object {
                        $_.ComponentType -eq $typeParsed -and (
                            (-not [string]::IsNullOrWhiteSpace($normalizedId) -and $_.NormalizedId -eq $normalizedId) -or
                            (@($_.Aliases) -contains $identifier.ToLowerInvariant())
                        )
                    }).Count -gt 0
                if ($duplicate) { continue }
                $targetChildren.Add([pscustomobject]@{
                        RowId                 = ''
                        ComponentType         = $typeParsed
                        ObjectId              = $resolvedId
                        NormalizedId          = $normalizedId
                        RootId                = [string]$parentRoot.RowId
                        Behavior              = 0
                        Aliases               = @($aliases | Select-Object -Unique)
                        IsRoot                = $false
                        HasExplicitMembership = $false
                        ParentTableName       = $parentTableName
                        DisplayName           = $resolvedName
                        IsSystem              = $isSystemComponent
                    })
            }
        }
        catch {
            Write-Verbose "Could not enumerate implied table children from the solution component summary: $($_.Exception.Message)"
        }
    }

    $candidateRoots = @($candidate.Roots)
    $rootMatch = @{}
    foreach ($targetRoot in $targetRoots) {
        $matched = $false
        foreach ($root in $candidateRoots) {
            if ($root.ComponentType -ne $targetRoot.ComponentType) { continue }
            if (-not [string]::IsNullOrWhiteSpace($root.NormalizedId) -and
                -not [string]::IsNullOrWhiteSpace($targetRoot.NormalizedId) -and
                $root.NormalizedId -eq $targetRoot.NormalizedId) {
                $matched = $true
                break
            }
            if (-not [string]::IsNullOrWhiteSpace($root.Name) -and
                @($targetRoot.Aliases) -contains $root.Name.ToLowerInvariant()) {
                $matched = $true
                break
            }
        }
        $rootMatch[$targetRoot] = $matched
    }

    $otherSolutionMembershipCache = @{}
    $stale = [System.Collections.Generic.List[object]]::new()
    $rootById = @{}
    foreach ($root in $targetRoots) {
        if (-not [string]::IsNullOrWhiteSpace($root.RowId)) { $rootById[$root.RowId] = $root }
    }

    foreach ($targetRoot in $targetRoots) {
        if (-not $rootMatch[$targetRoot]) {
            $stale.Add([pscustomobject]@{
                    Target              = $targetRoot
                    IsSubcomponent      = $false
                    ParentTableName     = ''
                    ParentComponentId   = ''
                    ParentRoot          = $null
                    HasExplicitMembership = $true
                    StaleReason         = 'NotInCandidateSolution'
                })
        }
    }

    foreach ($targetRoot in $targetRoots) {
        if ($targetRoot.ComponentType -ne 1 -or -not $rootMatch[$targetRoot]) { continue }
        $children = @($targetChildren.ToArray() | Where-Object {
                ($_.RootId -and $rootById.ContainsKey($_.RootId) -and $rootById[$_.RootId] -eq $targetRoot) -or
                ($_.ParentTableName -and (@($targetRoot.Aliases) -contains $_.ParentTableName.ToLowerInvariant()))
            })
        if ($children.Count -eq 0) { continue }
        $matchingRoot = @($candidateRoots | Where-Object {
                $_.ComponentType -eq 1 -and (
                    (-not [string]::IsNullOrWhiteSpace($_.NormalizedId) -and $_.NormalizedId -eq $targetRoot.NormalizedId) -or
                    (-not [string]::IsNullOrWhiteSpace($_.Name) -and @($targetRoot.Aliases) -contains $_.Name.ToLowerInvariant())
                )
            } | Select-Object -First 1)
        $candidateBehavior = 0
        $candidateTableName = ''
        if ($matchingRoot.Count -gt 0) {
            $candidateBehavior = [int]$matchingRoot[0].Behavior
            $candidateTableName = [string]$matchingRoot[0].Name
        }
        $candidateChildren = @()
        if ($candidateBehavior -eq 0) {
            $candidateChildren = @($candidate.Children | Where-Object {
                    $_.ParentType -eq 1 -and (
                        ([string]::IsNullOrWhiteSpace($_.ParentTableName)) -or
                        ($_.ParentTableName -ieq $candidateTableName) -or
                        (@($targetRoot.Aliases) -contains $_.ParentTableName.ToLowerInvariant())
                    )
                })
        }
        foreach ($child in $children) {
            if (-not [bool]$candidate.ChildExtractionAvailable) {
                $stale.Add([pscustomobject]@{
                        Target            = $child
                        IsSubcomponent    = $true
                        ParentTableName   = $candidateTableName
                        ParentComponentId = $targetRoot.ObjectId
                        ParentRoot        = $targetRoot
                        HasExplicitMembership = if ($child.PSObject.Properties['HasExplicitMembership']) { [bool]$child.HasExplicitMembership } else { $true }
                        StaleReason       = 'UnassessableChildExtractionUnavailable'
                    })
                continue
            }
            $childMatched = $false
            if ($candidateBehavior -eq 0) {
                foreach ($candidateChild in $candidateChildren) {
                    if ($candidateChild.ComponentType -ne $child.ComponentType) { continue }
                    if (-not [string]::IsNullOrWhiteSpace($candidateChild.NormalizedId) -and
                        $candidateChild.NormalizedId -eq $child.NormalizedId) {
                        $childMatched = $true
                        break
                    }
                    if (-not [string]::IsNullOrWhiteSpace($candidateChild.Name) -and
                        @($child.Aliases) -contains $candidateChild.Name.ToLowerInvariant()) {
                        $childMatched = $true
                        break
                    }
                }
            }
            if ($childMatched -or ($child.PSObject.Properties['IsSystem'] -and [bool]$child.IsSystem)) { continue }
            if ($child.ComponentType -notin @($candidate.SupportedChildTypes)) {
                $stale.Add([pscustomobject]@{
                        Target            = $child
                        IsSubcomponent    = $true
                        ParentTableName   = $candidateTableName
                        ParentComponentId = $targetRoot.ObjectId
                        ParentRoot        = $targetRoot
                        HasExplicitMembership = if ($child.PSObject.Properties['HasExplicitMembership']) { [bool]$child.HasExplicitMembership } else { $true }
                        StaleReason       = 'UnassessableChildComponentType'
                    })
                continue
            }
            $stale.Add([pscustomobject]@{
                    Target            = $child
                    IsSubcomponent    = $true
                    ParentTableName   = $candidateTableName
                    ParentComponentId = $targetRoot.ObjectId
                    ParentRoot        = $targetRoot
                    HasExplicitMembership = if ($child.PSObject.Properties['HasExplicitMembership']) { [bool]$child.HasExplicitMembership } else { $true }
                    StaleReason       = if ($candidateBehavior -eq 0) { 'NotInCandidateSolution' } else { 'CandidateExcludesSubcomponents' }
                })
        }
    }

    $definitions = @(Get-AlmComponentDefinitionRow)
    $definitionsByType = @{}
    foreach ($definition in $definitions) {
        $typeText = [string](Get-CleanupPropertyValue -InputObject $definition -PropertyName 'solutioncomponenttype')
        if ($typeText -notmatch '^\d+$') { continue }
        if (-not $definitionsByType.ContainsKey($typeText)) { $definitionsByType[$typeText] = [System.Collections.Generic.List[object]]::new() }
        $definitionsByType[$typeText].Add($definition)
    }
    $definitionsByTypeText = @{}
    foreach ($key in $definitionsByType.Keys) { $definitionsByTypeText[[string]$key] = $definitionsByType[$key] }
    $typeSummaryRows = @()
    try {
        $typeSummaryRows = @(Get-DataverseRecord -TableName 'msdyn_solutioncomponentcountsummary' -Columns @(
                'msdyn_componenttype', 'msdyn_componentlogicalname', 'msdyn_primaryentityname',
                'msdyn_solutionid', 'msdyn_subtype', 'msdyn_total'
            ))
    }
    catch {
        Write-Verbose "Component count summary is unavailable: $($_.Exception.Message)"
    }
    $summaryByKey = @{}
    foreach ($summary in $summaryRows) {
        $type = [string](Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_componenttype')
        $objectId = Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $summary -PropertyName 'msdyn_objectid')
        if (-not [string]::IsNullOrWhiteSpace($objectId)) { $summaryByKey["$type|$objectId"] = $summary }
    }

    $solutionNamesById = @{}
    try {
        foreach ($solutionRow in @(Get-DataverseRecord -TableName 'solution' -Columns @('solutionid', 'uniquename'))) {
            $solutionKey = Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $solutionRow -PropertyName 'solutionid')
            $solutionUniqueName = [string](Get-CleanupPropertyValue -InputObject $solutionRow -PropertyName 'uniquename')
            if (-not [string]::IsNullOrWhiteSpace($solutionKey)) { $solutionNamesById[$solutionKey] = $solutionUniqueName }
        }
    }
    catch {
        Write-Verbose "Could not read solution names for shared component checks: $($_.Exception.Message)"
    }
    $currentSolutionKey = Get-AlmNormalizedComponentId -Value $solutionId
    $ignoredContainerNames = @('Default', 'Active', 'System')

    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($staleEntry in $stale) {
        $target = $staleEntry.Target
        $typeText = [string]$target.ComponentType
        $defList = @(if ($definitionsByTypeText.ContainsKey($typeText)) { $definitionsByTypeText[$typeText] } else { @() })
        $definition = if ($defList.Count -eq 1) { $defList[0] } else { $null }
        $summaryKey = "$typeText|$($target.NormalizedId)"
        $summaryRow = $null
        if ($summaryByKey.ContainsKey($summaryKey)) { $summaryRow = $summaryByKey[$summaryKey] }
        if ($null -eq $summaryRow -and $staleEntry.IsSubcomponent -and -not [string]::IsNullOrWhiteSpace([string]$staleEntry.ParentTableName)) {
            $summaryRow = [pscustomobject]@{
                msdyn_componenttype       = $typeText
                msdyn_objectid            = $target.ObjectId
                msdyn_primaryentityname   = $staleEntry.ParentTableName
                msdyn_primaryidattribute  = ''
                msdyn_schemaname          = $target.Aliases | Select-Object -First 1
                msdyn_name                = $target.Aliases | Select-Object -First 1
            }
        }
        $mapping = Resolve-AlmComponentTableMapping `
            -ComponentType $target.ComponentType `
            -ObjectId $target.ObjectId `
            -Definition $definition `
            -SummaryRow $summaryRow `
            -EntityIndex $entityIndex `
            -TypeSummaryRows $typeSummaryRows

        $blockedDeleteReasons = [System.Collections.Generic.List[string]]::new()
        $shared = $false
        if ($staleEntry.IsSubcomponent -and $staleEntry.ParentRoot -and
            -not [string]::IsNullOrWhiteSpace([string]$staleEntry.ParentRoot.ObjectId)) {
            $parentMembershipKey = "1|$($staleEntry.ParentRoot.NormalizedId)"
            if (-not $otherSolutionMembershipCache.ContainsKey($parentMembershipKey)) {
                $parentShared = $false
                $parentCheckFailed = $false
                try {
                    $parentMemberships = @(Get-DataverseRecord -TableName 'solutioncomponent' -Columns @('solutionid', 'componenttype', 'objectid') -FilterValues @{ objectid = $staleEntry.ParentRoot.ObjectId })
                    foreach ($membership in $parentMemberships) {
                        $membershipSolutionId = Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $membership -PropertyName 'solutionid')
                        if ($membershipSolutionId -and $membershipSolutionId -ne $currentSolutionKey) {
                            $otherSolutionName = if ($solutionNamesById.ContainsKey($membershipSolutionId)) { [string]$solutionNamesById[$membershipSolutionId] } else { '' }
                            if ($otherSolutionName -and $otherSolutionName -in $ignoredContainerNames) { continue }
                            $parentShared = $true
                            break
                        }
                    }
                }
                catch {
                    Write-Verbose "Could not inspect parent table solution membership: $($_.Exception.Message)"
                    $parentCheckFailed = $true
                }
                $otherSolutionMembershipCache[$parentMembershipKey] = [pscustomobject]@{
                    Shared      = $parentShared
                    CheckFailed = $parentCheckFailed
                }
            }
            if ($otherSolutionMembershipCache[$parentMembershipKey].Shared) { $shared = $true }
            if ($otherSolutionMembershipCache[$parentMembershipKey].CheckFailed) {
                $blockedDeleteReasons.Add('Could not verify whether the parent table belongs to another solution; deletion was not attempted.')
            }
        }
        if (-not $shared -and -not [string]::IsNullOrWhiteSpace($target.NormalizedId)) {
            try {
                $memberships = @(Get-DataverseRecord -TableName 'solutioncomponent' -Columns @('solutionid', 'componenttype', 'objectid') -FilterValues @{ objectid = $target.ObjectId })
                foreach ($membership in $memberships) {
                    $membershipSolutionId = Get-AlmNormalizedComponentId -Value (Get-CleanupPropertyValue -InputObject $membership -PropertyName 'solutionid')
                    $membershipType = [string](Get-CleanupPropertyValue -InputObject $membership -PropertyName 'componenttype')
                    if ($membershipSolutionId -and $membershipSolutionId -ne $currentSolutionKey -and
                        ($membershipType -eq '' -or $membershipType -eq $typeText)) {
                        $otherSolutionName = if ($solutionNamesById.ContainsKey($membershipSolutionId)) { [string]$solutionNamesById[$membershipSolutionId] } else { '' }
                        if ($otherSolutionName -and $otherSolutionName -in $ignoredContainerNames) { continue }
                        $shared = $true
                        break
                    }
                }
            }
            catch {
                Write-Verbose "Could not inspect other solution membership: $($_.Exception.Message)"
                $blockedDeleteReasons.Add('Could not verify whether the component belongs to another solution; deletion was not attempted.')
            }
        }

        $hasManagedLayer = $false
        if (-not [string]::IsNullOrWhiteSpace($target.NormalizedId)) {
            try {
                $layers = @(Get-DataverseRecord -TableName 'msdyn_componentlayer' -Columns @('msdyn_componentid', 'msdyn_solutionname', 'msdyn_solutioncomponentname') -FilterValues @{ msdyn_componentid = $target.ObjectId })
                foreach ($layer in $layers) {
                    $layerName = [string](Get-CleanupPropertyValue -InputObject $layer -PropertyName 'msdyn_solutionname')
                    if (-not [string]::IsNullOrWhiteSpace($layerName) -and
                        $layerName -notmatch '^(?i:active|unmanaged)$' -and
                        $layerName -ine $SolutionName) {
                        $hasManagedLayer = $true
                        break
                    }
                }
            }
            catch {
                Write-Verbose "Could not inspect component layers: $($_.Exception.Message)"
                $blockedDeleteReasons.Add('Could not verify component layers; deletion was not attempted.')
            }
        }

        $hasDependency = $false
        if (Get-Command -Name Get-DataverseComponentDependency -ErrorAction SilentlyContinue) {
            try {
                $dependencies = @(Get-DataverseComponentDependency -ObjectId $target.ObjectId -ComponentType $target.ComponentType -RequiredBy)
                if ($dependencies.Count -gt 0) { $hasDependency = $true }
            }
            catch {
                Write-Verbose "Could not inspect component dependencies: $($_.Exception.Message)"
                $blockedDeleteReasons.Add('Could not verify component dependencies; deletion was not attempted.')
            }
        }
        elseif (-not $hasManagedLayer) {
            $blockedDeleteReasons.Add('The component dependency check is unavailable; deletion was not attempted.')
        }

        $primitive = $null
        if (-not $hasManagedLayer -and -not $hasDependency -and @($blockedDeleteReasons).Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($target.NormalizedId)) {
            if ($mapping.IsMetadata -ne $true -and -not [string]::IsNullOrWhiteSpace($mapping.TableName) -and
                -not [string]::IsNullOrWhiteSpace($mapping.PrimaryIdAttribute)) {
                try {
                    $row = @(Get-DataverseRecord -TableName $mapping.TableName -Columns @($mapping.PrimaryIdAttribute) -FilterValues @{ $mapping.PrimaryIdAttribute = $target.ObjectId } | Select-Object -First 1)
                    if ($row.Count -gt 0 -and $null -ne $row[0]) {
                        $primitive = [pscustomobject]@{
                            Kind        = 'Record'
                            TableName   = $mapping.TableName
                            RecordId    = $target.ObjectId
                            Display     = "record $($mapping.TableName)/$($target.ObjectId)"
                        }
                    }
                }
                catch {
                    Write-Verbose "Could not verify record row for cleanup: $($_.Exception.Message)"
                    $blockedDeleteReasons.Add('Could not verify the target record row; deletion was not attempted.')
                }
            }
            if ($null -eq $primitive -and ($mapping.IsMetadata -eq $true -or $target.ComponentType -in @(1, 2, 9, 10, 14))) {
                $primitive = Get-AlmMetadataDeletePrimitive `
                    -ComponentType $target.ComponentType `
                    -NormalizedId $target.NormalizedId `
                    -SummaryRow $summaryRow `
                    -Definition $definition `
                    -EntityIndex $entityIndex
                if ($null -ne $primitive -and $primitive.PSObject.Properties['BlockedReason'] -and -not [string]::IsNullOrWhiteSpace([string]$primitive.BlockedReason)) {
                    $blockedDeleteReasons.Add([string]$primitive.BlockedReason)
                    $primitive = $null
                }
            }
        }

        $hasExplicitMembership = if ($staleEntry.PSObject.Properties['HasExplicitMembership']) { [bool]$staleEntry.HasExplicitMembership } else { $true }
        $unassessableChild = $staleEntry.StaleReason -in @('UnassessableChildComponentType', 'UnassessableChildExtractionUnavailable')
        $blockedReason = ''
        if (-not $shared -and $null -ne $blockedDeleteReasons -and @($blockedDeleteReasons).Count -gt 0) {
            $blockedReason = (@($blockedDeleteReasons) | Select-Object -Unique) -join ' '
        }
        $blockDelete = $shared -or -not [string]::IsNullOrWhiteSpace($blockedReason)
        $action = if ($shared) { if ($hasExplicitMembership) { 'RemoveOnlyShared' } else { 'Skip' } }
        elseif ($Mode -eq 'Remove') { if ($hasExplicitMembership) { 'Remove' } else { 'Skip' } }
        elseif ($blockDelete) { if ($hasExplicitMembership) { 'RemoveOnly' } else { 'Skip' } }
        elseif ($null -ne $primitive -and -not $unassessableChild) { 'Delete' }
        else { if ($hasExplicitMembership) { 'RemoveOnly' } else { 'Skip' } }
        $reason = if ($unassessableChild) {
            if ($staleEntry.StaleReason -eq 'UnassessableChildExtractionUnavailable') {
                'The solution package child extractor is unavailable, so retained-table children were not assessed.'
            }
            else {
                'The package extractor does not understand this table child component type.'
            }
        }
        elseif ($shared -and -not $hasExplicitMembership -and $Mode -eq 'Delete') {
            'Table child is implied by a table that also belongs to another solution; only manual cleanup is safe.'
        }
        elseif ($Mode -eq 'Remove' -and -not $hasExplicitMembership) {
            'Table child is implied by the table behavior and has no separate solution membership to remove. Use Delete or remove it manually.'
        }
        elseif ($shared) {
            'Component belongs to another solution; only solution membership is removed.'
        }
        elseif ($blockDelete) {
            $blockedReason
        }
        elseif ($Mode -eq 'Delete' -and $null -eq $primitive) {
            if ($hasExplicitMembership) { 'No delete primitive was resolved for this component; only solution membership is removed.' } else { 'No delete primitive was resolved for this implied table child; no action was taken.' }
        }
        elseif ($hasDependency) {
            'A dependent component prevents deletion; only solution membership is removed.'
        }
        elseif ($hasManagedLayer) {
            'A managed layer exists underneath; only solution membership is removed.'
        }
        elseif ($null -ne $primitive -and $primitive.PSObject.Properties['BlockedReason'] -and -not [string]::IsNullOrWhiteSpace([string]$primitive.BlockedReason)) {
            [string]$primitive.BlockedReason
        }
        else {
            ''
        }

        $items.Add([pscustomobject]@{
                SolutionName      = $SolutionName
                ComponentType     = $target.ComponentType
                ObjectId          = $target.ObjectId
                NormalizedId      = $target.NormalizedId
                ComponentName     = $target.Aliases | Select-Object -First 1
                IsSubcomponent    = $staleEntry.IsSubcomponent
                HasExplicitMembership = $hasExplicitMembership
                ParentTableName   = $staleEntry.ParentTableName
                ParentComponentId = $staleEntry.ParentComponentId
                StaleReason       = $staleEntry.StaleReason
                DataverseTable    = $mapping.TableName
                PrimaryIdAttribute = $mapping.PrimaryIdAttribute
                PrimaryNameAttribute = $mapping.PrimaryNameAttribute
                MappingSource     = $mapping.MappingSource
                IsMetadata        = $mapping.IsMetadata
                Shared            = $shared
                HasManagedLayer   = $hasManagedLayer
                HasDependency     = $hasDependency
                DeletePrimitive   = $primitive
                Action            = $action
                Reason            = $reason
            })
    }

    $itemArray = @($items.ToArray())
    $plan.Items = $itemArray
    $plan.Summary = [pscustomobject]@{
        Total   = $itemArray.Count
        Remove  = @($itemArray | Where-Object { $_.Action -in @('Remove', 'RemoveOnlyShared', 'RemoveOnly') }).Count
        Delete  = @($itemArray | Where-Object Action -eq 'Delete').Count
        Shared  = @($itemArray | Where-Object Shared).Count
        Skipped = @($itemArray | Where-Object Action -eq 'Skip').Count
    }
    return $plan
}

function Write-AlmUnmanagedCleanupReport {
    <#
    .SYNOPSIS
        Writes a structured cleanup report to disk.
    .DESCRIPTION
        Creates the parent directory when needed and writes UTF-8 JSON without a
        byte-order mark. Callers must pass a path they are allowed to write.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)]$Report
    )
    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $directory = Split-Path -Parent $fullPath
    if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory -PathType Container)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
    $json = ConvertTo-Json -InputObject $Report -Depth 12
    [System.IO.File]::WriteAllText($fullPath, $json, [System.Text.UTF8Encoding]::new($false))
}

function Get-AlmUnmanagedCleanupPreview {
    <#
    .SYNOPSIS
        Builds the read-only unmanaged cleanup preview for Environment Analysis.
    .DESCRIPTION
        Plans cleanup for every candidate solution against the live target in both
        modes without changing Dataverse. Each item shows the configured mode's
        planned action plus the alternative mode action, mapping, shared/dependency/
        layer blockers, and unassessable reasons. Query or invalid-configuration
        failures are reported as NotAssessed for that solution instead of stopping
        the analysis.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$SolutionNames,
        [Parameter(Mandatory)][string]$CandidateArtifactsPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$CandidateConfiguration
    )

    $previews = [System.Collections.Generic.List[object]]::new()
    foreach ($solutionName in @($SolutionNames | Select-Object -Unique)) {
        $configEntry = $null
        if ($CandidateConfiguration['solutions'] -is [array]) {
            $matchingConfig = @($CandidateConfiguration['solutions'] | Where-Object { [string]$_['name'] -ieq $solutionName } | Select-Object -First 1)
            if ($matchingConfig.Count -gt 0) { $configEntry = $matchingConfig[0] }
        }
        $mode = 'Remove'
        $modeError = ''
        try { $mode = Get-AlmUnmanagedCleanupMode -SolutionConfig $configEntry }
        catch { $mode = ''; $modeError = [string]$_.Exception.Message }
        if (-not [string]::IsNullOrWhiteSpace($modeError)) {
            $previews.Add([pscustomobject]@{
                    Solution = $solutionName; Preview = $true; ConfiguredMode = ''
                    Status = 'NotAssessed'; TargetInstalled = $false; TargetManaged = $false
                    Reason = "The configured unmanagedCleanup setting is invalid: $modeError"
                    Items = @()
                })
            continue
        }
        $solutionFile = Join-Path $CandidateArtifactsPath "solutions/$solutionName.zip"
        if (-not (Test-Path -LiteralPath $solutionFile -PathType Leaf)) {
            $previews.Add([pscustomobject]@{
                    Solution = $solutionName; Preview = $true; ConfiguredMode = $mode
                    Status = 'NotAssessed'; TargetInstalled = $false; TargetManaged = $false
                    Reason = "Candidate solution package '$solutionName.zip' was not found in the artifact."
                    Items = @()
                })
            continue
        }
        try {
            $removePlan = Get-AlmUnmanagedCleanupPlan -SolutionName $solutionName -SolutionFile $solutionFile -Mode Remove
            $deletePlan = Get-AlmUnmanagedCleanupPlan -SolutionName $solutionName -SolutionFile $solutionFile -Mode Delete
            if ($deletePlan.TargetManaged) {
                $previews.Add([pscustomobject]@{
                        Solution = $solutionName; Preview = $true; ConfiguredMode = $mode
                        Status = 'NotApplicable'; TargetInstalled = $true; TargetManaged = $true
                        Reason = 'The target solution is managed; unmanaged cleanup applies to unmanaged solutions only.'
                        Items = @()
                    })
                continue
            }
            $deleteByKey = @{}
            foreach ($deleteItem in @($deletePlan.Items)) {
                $deleteByKey["$($deleteItem.ComponentType)|$($deleteItem.ObjectId)|$($deleteItem.IsSubcomponent)"] = $deleteItem
            }
            $items = [System.Collections.Generic.List[object]]::new()
            $hasUnassessable = $false
            foreach ($removeItem in @($removePlan.Items)) {
                $key = "$($removeItem.ComponentType)|$($removeItem.ObjectId)|$($removeItem.IsSubcomponent)"
                $deleteItem = if ($deleteByKey.ContainsKey($key)) { $deleteByKey[$key] } else { $null }
                $unassessable = $removeItem.StaleReason -in @('UnassessableChildComponentType', 'UnassessableChildExtractionUnavailable') -or
                    ($null -ne $deleteItem -and $deleteItem.StaleReason -in @('UnassessableChildComponentType', 'UnassessableChildExtractionUnavailable'))
                if ($unassessable) { $hasUnassessable = $true }
                $configuredAction = if ($mode -eq 'Delete' -and $null -ne $deleteItem) { $deleteItem.Action } else { $removeItem.Action }
                $configuredReason = if ($mode -eq 'Delete' -and $null -ne $deleteItem) { $deleteItem.Reason } else { $removeItem.Reason }
                $items.Add([pscustomobject]@{
                        ComponentType     = $removeItem.ComponentType
                        ObjectId          = $removeItem.ObjectId
                        ComponentName     = $removeItem.ComponentName
                        IsSubcomponent    = $removeItem.IsSubcomponent
                        HasExplicitMembership = $removeItem.HasExplicitMembership
                        ParentTableName   = $removeItem.ParentTableName
                        StaleReason       = $removeItem.StaleReason
                        DataverseTable    = $removeItem.DataverseTable
                        MappingSource     = $removeItem.MappingSource
                        Shared            = $removeItem.Shared
                        HasManagedLayer   = $removeItem.HasManagedLayer
                        HasDependency     = $removeItem.HasDependency
                        Unassessable      = $unassessable
                        RemoveAction      = $removeItem.Action
                        DeleteAction      = if ($null -ne $deleteItem) { $deleteItem.Action } else { 'Skip' }
                        DeletePrimitive   = if ($null -ne $deleteItem -and $deleteItem.Action -eq 'Delete' -and $null -ne $deleteItem.DeletePrimitive) { $deleteItem.DeletePrimitive.Kind } else { '' }
                        PlannedAction     = $configuredAction
                        Reason            = $configuredReason
                    })
            }
            $previews.Add([pscustomobject]@{
                    Solution        = $solutionName
                    Preview         = $true
                    ConfiguredMode  = $mode
                    Status          = if ($hasUnassessable) { 'PartiallyAssessed' } else { 'Assessed' }
                    TargetInstalled = [bool]$removePlan.TargetInstalled
                    TargetManaged   = $false
                    Reason          = if ($hasUnassessable) { 'Some stale component types could not be assessed.' } else { '' }
                    Items           = @($items.ToArray())
                })
        }
        catch {
            $previews.Add([pscustomobject]@{
                    Solution = $solutionName; Preview = $true; ConfiguredMode = $mode
                    Status = 'NotAssessed'; TargetInstalled = $false; TargetManaged = $false
                    Reason = "Cleanup preview could not be built: $($_.Exception.Message)"
                    Items = @()
                })
        }
    }

    $solutionPreviews = @($previews.ToArray())
    $overallStatus = if ($solutionPreviews.Count -eq 0) {
        'NotConfigured'
    }
    elseif (@($solutionPreviews | Where-Object { $_.Status -in @('NotAssessed', 'PartiallyAssessed') }).Count -gt 0) {
        'PartiallyAssessed'
    }
    elseif (@($solutionPreviews | Where-Object { $_.Status -eq 'NotApplicable' }).Count -eq $solutionPreviews.Count) {
        'NotApplicable'
    }
    else {
        'Assessed'
    }
    return [pscustomobject]@{
        Preview   = $true
        Status    = $overallStatus
        Solutions = $solutionPreviews
    }
}

function Invoke-AlmUnmanagedCleanup {
    <#
    .SYNOPSIS
        Cleans stale components from an unmanaged solution after import.
    .DESCRIPTION
        Uses a supplied read-only preflight plan or computes one from the candidate
        solution file and live target solution. Removes stale solution memberships
        and, in Delete mode, executes the resolved live delete primitive for
        unshared, unblocked components. Shared components are never deleted.
        Collects per-item outcomes, optionally writes a JSON report, and verifies
        the target solution no longer has removable stale components before
        returning. Failures are reported and then thrown after the report is saved.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][string]$SolutionFile,
        [Parameter()][ValidateSet('Remove', 'Delete')][string]$Mode = 'Remove',
        [Parameter()][AllowNull()]$Plan,
        [Parameter()][AllowEmptyString()][string]$ReportPath = '',
        [Parameter()][switch]$SkipVerification
    )

    if ($null -eq $Plan) {
        $Plan = Get-AlmStaleComponentPlan -SolutionName $SolutionName -SolutionFile $SolutionFile -Mode $Mode
    }
    if ($Plan.Items.Count -eq 0) {
        Write-Host "No stale components found for unmanaged solution '$SolutionName'."
        $emptyReport = [pscustomobject]@{
            SchemaVersion = 1
            GeneratedAtUtc = [DateTime]::UtcNow.ToString('o')
            SolutionName  = $SolutionName
            Mode          = $Mode
            Summary       = [pscustomobject]@{ Total = 0; Removed = 0; Deleted = 0; Unlinked = 0; Skipped = 0; Failed = 0 }
            Items         = @()
            Verification  = [pscustomobject]@{ Status = 'Passed'; RemainingStaleCount = 0; RemainingRemovableCount = 0; Items = @() }
        }
        if (-not [string]::IsNullOrWhiteSpace($ReportPath)) { Write-AlmUnmanagedCleanupReport -Path $ReportPath -Report $emptyReport }
        return $emptyReport
    }

    foreach ($item in $Plan.Items) {
        $item | Add-Member -NotePropertyName Outcome -NotePropertyValue 'Pending' -Force
        $item | Add-Member -NotePropertyName Error -NotePropertyValue '' -Force
    }

    Write-Host "Unmanaged solution '$SolutionName': $($Plan.Items.Count) stale component(s) (mode: $Mode)."
    foreach ($item in $Plan.Items) {
        $typeLabel = "$($item.ComponentType)"
        $nameText = if ([string]::IsNullOrWhiteSpace([string]$item.ComponentName)) { $item.ObjectId } else { "$($item.ComponentName) [$($item.ObjectId)]" }
        if ($item.Action -eq 'Skip') {
            Write-Host "  Skip stale component: type $typeLabel $nameText ($($item.Reason))"
            $item.Outcome = 'Skipped'
            continue
        }
        try {
            if ($item.HasExplicitMembership) {
                Write-Host "  Remove solution membership: type $typeLabel $nameText"
                $removeCommand = Get-Command -Name Remove-DataverseSolutionComponent -ErrorAction SilentlyContinue
                if ($null -eq $removeCommand) {
                    throw "Remove-DataverseSolutionComponent is required for unmanaged cleanup. Update the pinned Rnwood.Dataverse.Data.PowerShell module."
                }
                Remove-DataverseSolutionComponent -SolutionName $SolutionName -ComponentId $item.ObjectId -ComponentType $item.ComponentType -IfExists -Confirm:$false
            }
            else {
                Write-Host "  Implied table child has no separate membership: type $typeLabel $nameText"
            }

            if ($item.Action -ne 'Delete') {
                $item.Outcome = if ($item.Action -eq 'RemoveOnlyShared') { 'Unlinked' } else { 'Removed' }
                continue
            }
            $primitive = $item.DeletePrimitive
            Write-Host "  Delete $($primitive.Display)"
            switch ($primitive.Kind) {
                'Record' {
                    Remove-DataverseRecord -TableName $primitive.TableName -Id $primitive.RecordId -IfExists
                }
                'EntityMetadata' {
                    Remove-DataverseEntityMetadata -EntityName $primitive.EntityName -Confirm:$false
                }
                'AttributeMetadata' {
                    Remove-DataverseAttributeMetadata -EntityName $primitive.EntityName -AttributeName $primitive.AttributeName -Confirm:$false
                }
                'RelationshipMetadata' {
                    Remove-DataverseRelationshipMetadata -SchemaName $primitive.SchemaName -Confirm:$false
                }
                'OptionSetMetadata' {
                    Remove-DataverseOptionSetMetadata -Name $primitive.Name -IfExists -Confirm:$false
                }
                'EntityKeyMetadata' {
                    Remove-DataverseEntityKeyMetadata -EntityName $primitive.EntityName -KeyName $primitive.KeyName -Confirm:$false
                }
                default {
                    throw "No delete operation is implemented for primitive kind '$($primitive.Kind)'."
                }
            }
            $item.Outcome = 'Deleted'
        }
        catch {
            $item.Outcome = 'Failed'
            $item.Error = [string]$_.Exception.Message
            Write-Host "  Failed: type $typeLabel $nameText - $($item.Error)" -ForegroundColor Red
        }
    }

    $summary = [pscustomobject]@{
        Total    = @($Plan.Items).Count
        Removed  = @($Plan.Items | Where-Object Outcome -eq 'Removed').Count
        Deleted  = @($Plan.Items | Where-Object Outcome -eq 'Deleted').Count
        Unlinked = @($Plan.Items | Where-Object Outcome -eq 'Unlinked').Count
        Skipped  = @($Plan.Items | Where-Object Outcome -eq 'Skipped').Count
        Failed   = @($Plan.Items | Where-Object Outcome -eq 'Failed').Count
    }
    $verification = [pscustomobject]@{ Status = 'NotRun'; RemainingStaleCount = 0; RemainingRemovableCount = 0; Items = @() }
    if (-not $SkipVerification) {
        try {
            $remainingPlan = Get-AlmStaleComponentPlan -SolutionName $SolutionName -SolutionFile $SolutionFile -Mode $Mode
            $remainingRemovable = @($remainingPlan.Items | Where-Object { $_.Action -in @('Remove', 'RemoveOnly', 'RemoveOnlyShared', 'Delete') })
            $verification = [pscustomobject]@{
                Status                  = if ($remainingRemovable.Count -gt 0) { 'Failed' } else { 'Passed' }
                RemainingStaleCount     = @($remainingPlan.Items).Count
                RemainingRemovableCount = $remainingRemovable.Count
                Items                   = @($remainingPlan.Items)
            }
        }
        catch {
            $verification = [pscustomobject]@{
                Status                  = 'Failed'
                RemainingStaleCount     = -1
                RemainingRemovableCount = -1
                Error                   = [string]$_.Exception.Message
                Items                   = @()
            }
        }
    }

    $report = [pscustomobject]@{
        SchemaVersion  = 1
        GeneratedAtUtc = [DateTime]::UtcNow.ToString('o')
        SolutionName   = $SolutionName
        Mode           = $Mode
        Summary        = $summary
        Items          = @($Plan.Items)
        Verification   = $verification
    }
    if (-not [string]::IsNullOrWhiteSpace($ReportPath)) {
        Write-AlmUnmanagedCleanupReport -Path $ReportPath -Report $report
    }

    Write-Host "Cleanup summary for '$SolutionName': $($summary.Total) total, $($summary.Removed) removed, $($summary.Deleted) deleted, $($summary.Unlinked) unlinked, $($summary.Skipped) skipped, $($summary.Failed) failed. Verification: $($verification.Status)."
    if ($summary.Failed -gt 0) {
        $message = "Unmanaged cleanup failed for solution '$SolutionName': $($summary.Failed) component operation(s) failed. Review the cleanup report and pipeline log."
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new($message),
            'AlmUnmanagedCleanupFailed',
            [System.Management.Automation.ErrorCategory]::InvalidOperation,
            $report)
    }
    if ($verification.Status -eq 'Failed') {
        $message = "Unmanaged cleanup verification failed for solution '$SolutionName': $($verification.RemainingRemovableCount) removable stale component(s) remain."
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new($message),
            'AlmUnmanagedCleanupVerificationFailed',
            [System.Management.Automation.ErrorCategory]::InvalidOperation,
            $report)
    }
    return $report
}
