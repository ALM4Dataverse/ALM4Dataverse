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

function Get-AnalysisConfiguredSolutionMapping {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][string]$Source
    )

    if ($null -eq $Config -or $Config['solutions'] -isnot [array]) {
        return @()
    }

    $solution = @(
        $Config['solutions'] |
            Where-Object { [string]$_.name -ieq $SolutionName }
    ) | Select-Object -First 1
    if ($null -eq $solution -or $solution -isnot [System.Collections.IDictionary] -or
        $solution['mappings'] -isnot [array]) {
        return @()
    }

    $mappings = [System.Collections.Generic.List[object]]::new()
    for ($index = 0; $index -lt $solution['mappings'].Count; $index++) {
        $mapping = $solution['mappings'][$index]
        if ($mapping -isnot [System.Collections.IDictionary]) { continue }
        $type = [string]$mapping['type']
        $sourcePath = [string]$mapping['source']
        $destination = [string]$mapping['destination']
        if ([string]::IsNullOrWhiteSpace($type) -or
            [string]::IsNullOrWhiteSpace($sourcePath) -or
            [string]::IsNullOrWhiteSpace($destination)) {
            continue
        }
        $mappings.Add([pscustomobject]@{
                Type        = $type
                Source      = $sourcePath
                Destination = $destination
                ConfigPath  = "solutions.$SolutionName.mappings[$index]"
                SourceName  = $Source
            })
    }
    return @($mappings.ToArray())
}

function ConvertTo-AnalysisPackagePath {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$Path = '')

    $normalized = $Path.Replace('\', '/').Trim()
    while ($normalized.StartsWith('./', [StringComparison]::Ordinal)) {
        $normalized = $normalized.Substring(2)
    }
    return $normalized.Trim('/')
}

function Test-AnalysisPackageMappingPath {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)]$Mapping
    )

    $packagePath = ConvertTo-AnalysisPackagePath -Path $Path
    $destination = ConvertTo-AnalysisPackagePath -Path ([string]$Mapping.Destination)
    if ([string]::IsNullOrWhiteSpace($packagePath) -or [string]::IsNullOrWhiteSpace($destination)) {
        return $false
    }
    if ([string]$Mapping.Type -ieq 'Folder' -and $destination -notmatch '[*?]') {
        return $packagePath.StartsWith("$destination/", [StringComparison]::OrdinalIgnoreCase)
    }

    $pattern = [regex]::Escape($destination).
        Replace('\*\*', '.*').
        Replace('\*', '[^/]*').
        Replace('\?', '[^/]')
    return [regex]::IsMatch($packagePath, "^$pattern$", [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
}

function Get-AnalysisPackagePathToken {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter()][AllowEmptyString()][string[]]$Paths = @())

    $tokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($path in $Paths) {
        foreach ($segment in ($path.Replace('\', '/') -split '/')) {
            if ([string]::IsNullOrWhiteSpace($segment) -or $segment -match '[*?%]') { continue }
            $token = $segment.Trim('{}')
            [void]$tokens.Add($token)
            $stem = [System.IO.Path]::GetFileNameWithoutExtension($token)
            if (-not [string]::IsNullOrWhiteSpace($stem)) {
                [void]$tokens.Add($stem.Trim('{}'))
            }
        }
    }
    return [string[]]@($tokens)
}

function Get-AnalysisMappedPackageUpdate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Changes,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Components,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Mappings
    )

    $mappedFilesByComponent = @{}
    $unmappedFiles = [System.Collections.Generic.List[object]]::new()
    $unsupportedItems = [System.Collections.Generic.List[object]]::new()

    foreach ($change in $Changes) {
        $matchingMappings = @(
            foreach ($mapping in $Mappings) {
                if (Test-AnalysisPackageMappingPath -Path ([string]$change.Path) -Mapping $mapping) {
                    $mapping
                }
            }
        )
        $uniqueMappings = @(
            $matchingMappings |
                Group-Object { "$($_.Type)|$($_.Source)|$($_.Destination)" } |
                ForEach-Object { $_.Group[0] }
        )
        if ($uniqueMappings.Count -eq 0) {
            $unmappedFiles.Add($change)
            continue
        }
        if ($uniqueMappings.Count -ne 1) {
            $unmappedFiles.Add($change)
            $unsupportedItems.Add([pscustomobject]@{
                    Type       = 'SolutionPackageMapping'
                    ConfigPath = [string]$uniqueMappings[0].ConfigPath
                    Name       = [string]$change.Path
                    Reason     = 'More than one configured solution mapping covers this changed package file.'
                })
            continue
        }

        $mapping = $uniqueMappings[0]
        $pathTokens = Get-AnalysisPackagePathToken -Paths @(
            [string]$mapping.Source
            [string]$mapping.Destination
            [string]$change.Path
        )
        $matchingComponents = @(
            foreach ($component in $Components) {
                $componentTokens = @(
                    [string]$component.Name
                    ([string]$component.ObjectId).Trim('{}')
                ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
                if (@($componentTokens | Where-Object { $pathTokens -contains $_ }).Count -gt 0) {
                    $component
                }
            }
        )
        if ($matchingComponents.Count -ne 1) {
            $unmappedFiles.Add($change)
            $unsupportedItems.Add([pscustomobject]@{
                    Type       = 'SolutionPackageMapping'
                    ConfigPath = [string]$mapping.ConfigPath
                    Name       = [string]$change.Path
                    Reason     = 'The mapping and package metadata do not identify exactly one existing component.'
                })
            continue
        }

        $component = $matchingComponents[0]
        $componentKey = "$($component.Type)|$($component.Key)"
        if (-not $mappedFilesByComponent.ContainsKey($componentKey)) {
            $mappedFilesByComponent[$componentKey] = [pscustomobject]@{
                Component = $component
                Files     = [System.Collections.Generic.List[object]]::new()
            }
        }
        $mappedFilesByComponent[$componentKey].Files.Add($change)
    }

    $mappedUpdates = @(
        foreach ($componentKey in @($mappedFilesByComponent.Keys | Sort-Object)) {
            $mapped = $mappedFilesByComponent[$componentKey]
            $component = $mapped.Component
            [pscustomobject]@{
                TypeId     = [string]$component.Type
                Name       = Get-AnalysisComponentTypeName -TypeId ([string]$component.Type)
                Count      = 1
                Components = @([string]$component.Name)
                Files      = @($mapped.Files.ToArray())
                Status     = 'Updated'
                Comparison = 'The mapping paths identify one existing manifest component for the changed package files.'
                Reason     = 'This is a package comparison only; the report does not simulate a solution import.'
            }
        }
    )

    $unassessedUpdates = [System.Collections.Generic.List[object]]::new()
    if ($unmappedFiles.Count -gt 0) {
        $componentGroups = @($Components | Group-Object Type)
        if ($componentGroups.Count -eq 0) {
            $unassessedUpdates.Add([pscustomobject]@{
                    TypeId     = ''
                    Name       = 'Unidentified component'
                    Count      = 0
                    Components = @()
                    Files      = @($unmappedFiles.ToArray())
                    Status     = 'UpdatesNotCompared'
                    Comparison = 'Changed package files could not be linked to an existing component.'
                    Reason     = 'The mappings or package metadata do not identify a unique existing component.'
                })
        }
        else {
            foreach ($typeGroup in $componentGroups) {
                $unassessedUpdates.Add([pscustomobject]@{
                        TypeId     = [string]$typeGroup.Name
                        Name       = Get-AnalysisComponentTypeName -TypeId ([string]$typeGroup.Name)
                        Count      = $typeGroup.Count
                        Components = @($typeGroup.Group | ForEach-Object { [string]$_.Name })
                        Files      = @($unmappedFiles.ToArray())
                        Status     = 'UpdatesNotCompared'
                        Comparison = 'Changed package files may belong to one or more listed components; the report cannot identify which component was updated.'
                        Reason     = 'Changed package files cannot be mapped reliably to these individual root components.'
                    })
            }
        }
    }

    [pscustomobject]@{
        MappedUpdates     = $mappedUpdates
        UnassessedUpdates = @($unassessedUpdates.ToArray())
        UnsupportedItems  = @($unsupportedItems.ToArray())
    }
}

function Get-AnalysisArtifactConfiguration {
    <#
    .SYNOPSIS
        Loads a build artifact configuration through the same merged path DEPLOY uses.
    .DESCRIPTION
        Requires alm-config.psd1 in the artifact root and merges it with the shared
        defaults. When the artifact packages its own alm/alm-config-defaults.psd1
        snapshot, that build's fork defaults are used; otherwise the defaults beside
        the running shared scripts apply. Returns the merged hashtable without logging
        configuration values.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][string]$ArtifactsPath)

    $configPath = Join-Path $ArtifactsPath 'alm-config.psd1'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "BUILD artifact configuration was not found: $configPath"
    }
    $arguments = @{
        BaseDirectory = $ArtifactsPath
        LogConfig     = $false
    }
    $artifactDefaultsPath = Join-Path $ArtifactsPath 'alm/alm-config-defaults.psd1'
    if (Test-Path -LiteralPath $artifactDefaultsPath -PathType Leaf) {
        $arguments['DefaultsPath'] = $artifactDefaultsPath
    }
    return Get-AlmConfig @arguments
}

function Get-AnalysisSolutionName {
    [OutputType([object[]])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $configPath = Join-Path $ArtifactsPath 'alm-config.psd1'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "BUILD artifact configuration was not found: $configPath"
    }
    $resolvedConfig = if ($null -ne $Config) { $Config } else { Get-AnalysisArtifactConfiguration -ArtifactsPath $ArtifactsPath }
    if (-not $resolvedConfig.Contains('solutions') -or $resolvedConfig['solutions'] -isnot [array]) {
        throw "BUILD artifact configuration '$configPath' must contain a solutions array."
    }

    return @(
        foreach ($solution in $resolvedConfig['solutions']) {
            $name = [string]$solution.name
            if ([string]::IsNullOrWhiteSpace($name)) {
                throw "BUILD artifact configuration '$configPath' contains a solution without a name."
            }
            $name
        }
    )
}

function Get-AnalysisSolutionPackageSelection {
    <#
    .SYNOPSIS
        Resolves the package DEPLOY imports for a solution in a build artifact.
    .DESCRIPTION
        Uses the artifact's merged configuration and the shared package selector so
        per-solution deployUnmanaged and the global UseUnmanagedSolutions override
        match DEPLOY. Returns the absolute Path and artifact-relative RelativePath for
        reporting. A solution absent from that build's configuration defaults to the
        managed package name unless the global override is set.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config,
        [Parameter()][switch]$UseUnmanagedSolutions
    )

    $resolvedConfig = if ($null -ne $Config) { $Config } else { Get-AnalysisArtifactConfiguration -ArtifactsPath $ArtifactsPath }
    $solutionConfig = $null
    if ($resolvedConfig.Contains('solutions') -and $resolvedConfig['solutions'] -is [array]) {
        $solutionConfig = @(
            $resolvedConfig['solutions'] |
                Where-Object { $_ -is [System.Collections.IDictionary] -and [string]$_['name'] -ieq $SolutionName }
        ) | Select-Object -First 1
    }
    if ($null -eq $solutionConfig) {
        $solutionConfig = @{ name = $SolutionName }
    }
    $selection = Get-AlmSolutionPackageSelection -SolutionConfig $solutionConfig -UseUnmanagedSolutions:$UseUnmanagedSolutions
    return [pscustomobject]@{
        Name            = $SolutionName
        Kind            = $selection.Kind
        DeployUnmanaged = $selection.DeployUnmanaged
        FileName        = $selection.FileName
        RelativePath    = "solutions/$($selection.FileName)"
        Path            = Join-Path $ArtifactsPath "solutions/$($selection.FileName)"
    }
}

function Get-AnalysisPackagePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config,
        [Parameter()][switch]$UseUnmanagedSolutions
    )
    return (Get-AnalysisSolutionPackageSelection `
            -ArtifactsPath $ArtifactsPath `
            -SolutionName $SolutionName `
            -Config $Config `
            -UseUnmanagedSolutions:$UseUnmanagedSolutions).Path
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

    # msdyn_solutionid is a lookup and is not used for matching. Leaving it out
    # avoids resolving a lookup target from summary metadata that can be incomplete.
    $columns = if ($TableName -eq 'msdyn_solutioncomponentsummary') {
        @(
            'msdyn_componenttype', 'msdyn_componenttypename', 'msdyn_componentlogicalname',
            'msdyn_primaryentityname', 'msdyn_primaryidattribute', 'msdyn_objectid',
            'msdyn_displayname', 'msdyn_name', 'msdyn_uniquename'
        )
    }
    else {
        @(
            'msdyn_componenttype', 'msdyn_componentlogicalname', 'msdyn_primaryentityname',
            'msdyn_subtype', 'msdyn_total'
        )
    }
    # Use the simple query form because module 4.1.0's FetchXml path failed against
    # the TEST environment. Only pass FilterValues when there is a condition to apply:
    # an empty hashtable becomes an empty filter group that Dataverse rejects.
    $queryParameters = @{
        Connection = $Connection
        TableName  = $TableName
        Columns    = $columns
        Top        = 5000
    }
    if ($TableName -eq 'msdyn_solutioncomponentsummary' -and
        -not [string]::IsNullOrWhiteSpace($SolutionId)) {
        $queryParameters['FilterValues'] = @{ msdyn_solutionid = $SolutionId }
    }
    return @(Get-DataverseRecord @queryParameters)
}

function Get-AnalysisOptionalMsdynComponentRow {
    <#
    .SYNOPSIS
        Reads optional summary rows, warning and continuing when unavailable.
    .DESCRIPTION
        Summary tables only enrich component mappings; missing or unreadable rows must
        not stop the generic identity comparison from running.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]$Connection,
        [Parameter(Mandatory)][ValidateSet('msdyn_solutioncomponentsummary', 'msdyn_solutioncomponentcountsummary')][string]$TableName,
        [Parameter()][AllowEmptyString()][string]$SolutionId = ''
    )

    try {
        return @(Get-AnalysisMsdynComponentRow -Connection $Connection -TableName $TableName -SolutionId $SolutionId)
    }
    catch {
        Write-AlmCiWarning "Optional component summary table '$TableName' could not be read ($($_.Exception.Message)); continuing without summary enrichment."
        return @()
    }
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
    return @(Get-DataverseRecord `
            -Connection $Connection `
            -TableName 'solutioncomponentdefinition' `
            -Columns $columns `
            -Top 5000)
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


function Get-AnalysisSolutionImpact {
    <#
    .SYNOPSIS
        Compares solution packages, live component identities and package content.
    .DESCRIPTION
        Returns per-solution drift and deployment-impact findings, component mapping
        coverage, Code App findings, and unsupported component records.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$BaselineArtifactsPath,
        [Parameter(Mandatory)][string]$CandidateArtifactsPath,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$SolutionNames,
        [Parameter(Mandatory)]$Connection,
        [Parameter(Mandatory)][string]$TemporaryDirectory,
        [Parameter(Mandatory)][System.Collections.IDictionary]$CandidateConfiguration,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BaselineConfiguration,
        [Parameter()][switch]$UseUnmanagedSolutions,
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.HashSet[string]]$AvailableEntityNames,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$EntityMetadata,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$ComponentTypeCountRows,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$ComponentDefinitionRows
    )

    $solutionReports = [System.Collections.Generic.List[object]]::new()
    $codeAppImpacts = [System.Collections.Generic.List[object]]::new()
    $codeAppStatuses = [System.Collections.Generic.List[string]]::new()
    $solutionUnsupportedItems = [System.Collections.Generic.List[object]]::new()
    $resolvedBaselineConfiguration = $BaselineConfiguration
    if ($null -eq $resolvedBaselineConfiguration -and -not [string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
        $resolvedBaselineConfiguration = Get-AnalysisArtifactConfiguration -ArtifactsPath $BaselineArtifactsPath
    }
    $allComponentSummaryRowCount = 0
    foreach ($solutionName in $solutionNames) {
        $baselinePackage = if ([string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
            $null
        }
        else {
            Get-AnalysisSolutionPackageSelection `
                -ArtifactsPath $BaselineArtifactsPath `
                -SolutionName $solutionName `
                -Config $resolvedBaselineConfiguration `
                -UseUnmanagedSolutions:$UseUnmanagedSolutions
        }
        $candidatePackage = Get-AnalysisSolutionPackageSelection `
            -ArtifactsPath $CandidateArtifactsPath `
            -SolutionName $solutionName `
            -Config $CandidateConfiguration `
            -UseUnmanagedSolutions:$UseUnmanagedSolutions
        $baselinePath = if ($null -ne $baselinePackage) { $baselinePackage.Path } else { '' }
        $candidatePath = $candidatePackage.Path
        $baselineSnapshot = if (-not [string]::IsNullOrWhiteSpace($baselinePath) -and (Test-Path -LiteralPath $baselinePath -PathType Leaf)) {
            Get-AnalysisPackageSnapshot -Path $baselinePath
        }
        else {
            $null
        }
        $solutionMappings = @(
            @(Get-AnalysisConfiguredSolutionMapping -Config $resolvedBaselineConfiguration -SolutionName $solutionName -Source 'Baseline') +
            @(Get-AnalysisConfiguredSolutionMapping -Config $CandidateConfiguration -SolutionName $solutionName -Source 'Candidate')
        )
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
        $mappedComponentUpdates = [System.Collections.Generic.List[object]]::new()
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
                    Get-AnalysisOptionalMsdynComponentRow `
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
                                Comparison  = 'Some package components do not have IDs that can be matched to the current environment.'
                                Reason      = 'The package does not provide usable IDs for every component in this managed solution.'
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
        # A managed build package and an unmanaged live export have different package
        # formats, so their file hashes are not comparable for candidate changes.
        $liveToCandidatePackageAvailable = $livePackageAvailable -and $candidatePackage.Kind -eq 'Unmanaged'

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
                        Comparison = 'These components could not be identified well enough to match them to the current environment.'
                        Reason = 'The solution package does not provide a usable ID or schema name for these components. Package file differences are listed separately.'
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
                    $packageUpdates = Get-AnalysisMappedPackageUpdate `
                        -Changes $componentContentChanges `
                        -Components $sharedComponents `
                        -Mappings $solutionMappings
                    $mappedComponentUpdates.AddRange([object[]]$packageUpdates.MappedUpdates)
                    $unassessedComponentUpdates.AddRange([object[]]$packageUpdates.UnassessedUpdates)
                    $solutionUnsupportedItems.AddRange([object[]]$packageUpdates.UnsupportedItems)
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
                if ($liveToCandidatePackageAvailable) {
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
                        $packageUpdates = Get-AnalysisMappedPackageUpdate `
                            -Changes $componentContentChanges `
                            -Components $sharedComponents `
                            -Mappings $solutionMappings
                        $mappedComponentUpdates.AddRange([object[]]$packageUpdates.MappedUpdates)
                        $unassessedComponentUpdates.AddRange([object[]]$packageUpdates.UnassessedUpdates)
                        $solutionUnsupportedItems.AddRange([object[]]$packageUpdates.UnsupportedItems)
                    }
                }
                $candidateVersion = $null
                $installedVersion = $null
                if ([version]::TryParse([string]$candidateSnapshot.Version, [ref]$candidateVersion) -and
                    [version]::TryParse([string]$liveSolution.version, [ref]$installedVersion) -and
                    $candidateVersion -lt $installedVersion) {
                    $possibleRisks.Add([pscustomobject]@{
                            Kind   = 'CandidateVersionOlderThanInstalled'
                            Reason = 'The proposed package version is lower than the installed solution version.'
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
                    Reason = 'The last deployed build does not contain this solution, so changes since that deployment cannot be checked.'
                })
        }
        if ($null -eq $candidateSnapshot -and $null -ne $baselineSnapshot) {
            $possibleRisks.Add([pscustomobject]@{
                    Kind   = 'SolutionRemovedFromCandidate'
                    Reason = 'The proposed build does not contain this previously packaged solution.'
                })
        }
        if ($null -eq $candidateSnapshot -and $null -eq $baselineSnapshot) {
            $possibleRisks.Add([pscustomobject]@{
                    Kind   = 'SolutionPackageMissing'
                    Reason = 'Neither build contains the configured solution package, so it could not be compared.'
                })
        }

        $codeAppImpact = Get-AnalysisCodeAppPackageImpact `
            -Config $candidateConfiguration `
            -SolutionName $solutionName `
            -BaselineSnapshot $baselineSnapshot `
            -CandidateSnapshot $candidateSnapshot `
            -LiveSnapshot $liveSnapshot `
            -LivePackageAvailable:$liveToCandidatePackageAvailable
        $codeAppStatuses.Add([string]$codeAppImpact.Status)
        $codeAppImpacts.AddRange([object[]]$codeAppImpact.Operations)
        $solutionUnsupportedItems.AddRange([object[]]$codeAppImpact.UnsupportedItems)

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
                BaselinePackageKind     = if ($null -ne $baselinePackage) { [string]$baselinePackage.Kind } else { '' }
                BaselinePackagePath     = if ($null -ne $baselinePackage) { [string]$baselinePackage.RelativePath } else { '' }
                CandidatePackageKind    = [string]$candidatePackage.Kind
                CandidatePackagePath    = [string]$candidatePackage.RelativePath
                ConfirmedFindings       = @($confirmedFindings.ToArray())
                PossibleRisks           = @($possibleRisks.ToArray())
                UnsupportedComponentTypes = @($unsupportedComponentTypes)
                UnassessedComponentUpdates = @($unassessedComponentUpdates.ToArray())
                MappedComponentUpdates = @($mappedComponentUpdates.ToArray())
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
                PackageKind = [string]$solutionReport.CandidatePackageKind
                PackagePath = [string]$solutionReport.CandidatePackagePath
                PossibleRisks = @($solutionReport.PossibleRisks | Where-Object { $_.Kind -ne 'LivePackageContentDiffersFromBaseline' })
            }
        }
    )
    $driftFindingCount = 0
    $driftRiskCount = 0
    foreach ($solutionReport in $driftSolutionReports) {
        $driftFindingCount += @($solutionReport.ConfirmedFindings).Count
        $driftRiskCount += @($solutionReport.PossibleRisks).Count
    }
    $impactRiskCount = 0
    foreach ($solutionReport in $impactSolutionReports) {
        $impactRiskCount += @($solutionReport.PossibleRisks).Count
    }
    $allManifestComponentMappings = @(
        foreach ($solutionReport in $solutionReports) {
            foreach ($mapping in $solutionReport.ComponentMappings) {
                if ($mapping.Source -in @('Baseline', 'Candidate')) {
                    $mapping
                }
            }
        }
    )
    $allComparableManifestComponentCount = @(
        $allManifestComponentMappings | Where-Object IdentityStatus -eq 'Comparable'
    ).Count
    $allTargetComparedCount = @(
        $allManifestComponentMappings | Where-Object TargetComparisonStatus -eq 'Compared'
    ).Count
    $overallIdentityCoveragePercent = if ($allManifestComponentMappings.Count -eq 0) {
        100.0
    }
    else {
        100.0 * $allComparableManifestComponentCount / $allManifestComponentMappings.Count
    }
    $overallTargetComparisonCoveragePercent = if ($allManifestComponentMappings.Count -eq 0) {
        100.0
    }
    else {
        100.0 * $allTargetComparedCount / $allManifestComponentMappings.Count
    }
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
    $configuredCodeAppStatuses = @($codeAppStatuses.ToArray() | Where-Object { $_ -ne 'NotConfigured' })
    $unassessedCodeAppCount = @($configuredCodeAppStatuses | Where-Object { $_ -eq 'NotAssessed' }).Count
    $codeAppStatus = if ($configuredCodeAppStatuses.Count -eq 0) {
        'NotConfigured'
    }
    elseif ($unassessedCodeAppCount -eq $configuredCodeAppStatuses.Count) {
        'NotAssessed'
    }
    elseif ($unassessedCodeAppCount -gt 0 -or @($configuredCodeAppStatuses | Where-Object { $_ -eq 'PartiallyAssessed' }).Count -gt 0) {
        'PartiallyAssessed'
    }
    else {
        'Assessed'
    }
    [pscustomobject]@{
        Solutions = $solutionReports
        CodeApps = $codeAppImpacts
        CodeAppStatus = $codeAppStatus
        UnsupportedItems = $solutionUnsupportedItems
        DriftSolutions = $driftSolutionReports
        ImpactSolutions = $impactSolutionReports
        DriftStatus = $driftStatus
        HasUnassessedSolutionImpact = $hasUnassessedSolutionImpact
        DriftFindingCount = $driftFindingCount
        DriftRiskCount = $driftRiskCount
        ImpactRiskCount = $impactRiskCount
        ManifestMappings = $allManifestComponentMappings
        ComparableManifestComponentCount = $allComparableManifestComponentCount
        IdentityCoveragePercent = $overallIdentityCoveragePercent
        TargetComparedCount = $allTargetComparedCount
        TargetComparisonCoveragePercent = $overallTargetComparisonCoveragePercent
        ComponentSummaryRowCount = $allComponentSummaryRowCount
    }
}