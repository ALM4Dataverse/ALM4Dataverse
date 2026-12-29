<#
.SYNOPSIS
    Shared configuration diagnostics used by SETUP and BUILD.

.DESCRIPTION
    This module contains repository-only facts, matching rules and findings. It has
    no UI, connection, authentication or build-tool dependencies so SETUP can pass
    live Dataverse facts while BUILD supplies checked-in solution facts only.
    Callers render findings in their own interface; this module never writes logs.
#>

function Get-AlmDiagnosticPropertyValue {
    <#
    .SYNOPSIS
        Reads a dictionary or object property without throwing when it is absent.
    .DESCRIPTION
        Returns $null for missing properties, making fact and configuration shapes
        safe to inspect under strict mode.
    #>
    param(
        [Parameter()][AllowNull()]$InputObject,
        [Parameter(Mandatory)][string]$PropertyName
    )

    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        if ($InputObject.Contains($PropertyName)) { return $InputObject[$PropertyName] }
        return $null
    }
    $property = $InputObject.PSObject.Properties[$PropertyName]
    if ($null -ne $property) { return $property.Value }
    return $null
}

function Get-AlmDiagnosticConfigurationSolution {
    <#
    .SYNOPSIS
        Returns the non-null configured solution entries from a configuration map.
    #>
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    if ($null -eq $Configuration -or -not $Configuration.Contains('solutions')) { return @() }
    return @(@($Configuration['solutions']) | Where-Object { $null -ne $_ })
}

function Test-AlmDiagnosticDataverseDependentSettingValueConfigured {
    <#
    .SYNOPSIS
        Tests whether a Dataverse-dependent setting contains a configured value.
    .DESCRIPTION
        Empty strings, empty collections and empty dictionaries do not count as
        configured. Guided setup writes a normalized securityAssignments map whose
        empty collections and default maxParallel = 1 have no Dataverse effect, so
        those defaults are ignored while configured rules, exclusions, overrides and
        preserved extra properties still count as configured. Mirrors the check in
        Assert-AlmDataverseIndependentConfiguration.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$SettingName,
        [Parameter()][AllowNull()]$Value
    )

    if ($null -eq $Value) { return $false }
    if ($SettingName -ieq 'securityAssignments' -and $Value -is [System.Collections.IDictionary]) {
        foreach ($key in @($Value.Keys)) {
            $name = [string]$key
            $entry = $Value[$key]
            if ($name -in @('securityRoles', 'columnSecurityProfiles', 'teamMemberships', 'excludeEnvironments')) {
                if ($null -ne $entry -and @($entry).Count -gt 0) { return $true }
                continue
            }
            if ($name -ieq 'maxParallel') {
                $parallel = 0
                if ($null -ne $entry -and [int]::TryParse([string]$entry, [ref]$parallel) -and $parallel -eq 1) {
                    continue
                }
                return $true
            }
            return $true
        }
        return $false
    }
    if ($Value -is [string]) { return -not [string]::IsNullOrWhiteSpace($Value) }
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [System.Collections.IDictionary]) { return $Value.Count -gt 0 }
    if ($Value -is [System.Collections.IEnumerable]) { return @($Value).Count -gt 0 }
    return $true
}

function Get-AlmDataverseDependentConfiguredSetting {
    <#
    .SYNOPSIS
        Lists Dataverse-dependent settings that contain configured values.
    .DESCRIPTION
        Uses the same emptiness rules as Assert-AlmDataverseIndependentConfiguration:
        empty strings, empty collections and empty dictionaries do not count as
        configured values. Normalized empty securityAssignments defaults also do not
        count, matching what guided setup writes for cleared rules. Shared by the
        ALM-044 rule and setup warning so both report the same setting names in
        declaration order.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the configured dependent setting names as one collection.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$ApplicationConfiguration,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$DependentModules = @()
    )

    $configured = [System.Collections.Generic.List[string]]::new()
    if ($null -eq $ApplicationConfiguration) { return [string[]]@() }
    foreach ($moduleName in @($DependentModules)) {
        $keyName = [string]$moduleName
        if ([string]::IsNullOrWhiteSpace($keyName)) { continue }
        $matchedKey = $null
        foreach ($candidateKey in @($ApplicationConfiguration.Keys)) {
            if ([string]$candidateKey -ieq $keyName) {
                $matchedKey = $candidateKey
                break
            }
        }
        if ($null -eq $matchedKey) { continue }
        $value = $ApplicationConfiguration[$matchedKey]
        if (Test-AlmDiagnosticDataverseDependentSettingValueConfigured -SettingName $keyName -Value $value) {
            $configured.Add($keyName)
        }
    }
    return [string[]]@($configured.ToArray())
}

function Get-AlmDiagnosticSolutionName {
    <#
    .SYNOPSIS
        Resolves a configured or Dataverse solution name using the supported aliases.
    #>
    param([Parameter()][AllowNull()][object]$Solution)

    if ($null -eq $Solution) { return '' }
    if ($Solution -is [string]) { return $Solution.Trim() }
    foreach ($propertyName in @('name', 'UniqueName', 'uniquename', 'FriendlyName', 'friendlyname')) {
        $value = Get-AlmDiagnosticPropertyValue -InputObject $Solution -PropertyName $propertyName
        if ($null -ne $value -and -not [string]::IsNullOrWhiteSpace([string]$value)) {
            return ([string]$value).Trim()
        }
    }
    return ''
}

function Get-AlmDiagnosticXmlDocument {
    <#
    .SYNOPSIS
        Safely loads a solution XML file without DTD or external entity resolution.
    .DESCRIPTION
        Returns $null when the file is missing or cannot be parsed, so an unfamiliar
        solution format is treated as unavailable evidence rather than a warning.
    #>
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try {
        $settings = New-Object System.Xml.XmlReaderSettings
        $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver = $null
        $reader = [System.Xml.XmlReader]::Create($Path, $settings)
        try {
            $document = New-Object System.Xml.XmlDocument
            $document.XmlResolver = $null
            $document.Load($reader)
            return $document
        }
        finally {
            $reader.Dispose()
        }
    }
    catch {
        return $null
    }
}

function Get-AlmDiagnosticXmlChildNode {
    <#
    .SYNOPSIS
        Lists direct child elements with a matching local name.
    #>
    param(
        [Parameter(Mandatory)]$Node,
        [Parameter(Mandatory)][string]$LocalName
    )

    return @($Node.ChildNodes | Where-Object {
            $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -ieq $LocalName
        })
}

function Get-AlmDiagnosticXmlChildText {
    <#
    .SYNOPSIS
        Reads the trimmed text of the first matching direct child element.
    #>
    param(
        [Parameter(Mandatory)]$Node,
        [Parameter(Mandatory)][string]$LocalName
    )

    $child = Get-AlmDiagnosticXmlChildNode -Node $Node -LocalName $LocalName | Select-Object -First 1
    if ($null -eq $child) { return '' }
    return ([string]$child.InnerText).Trim()
}

function Test-AlmSolutionFileComponentPresent {
    <#
    .SYNOPSIS
        Tests whether a component destination is already checked into a solution folder.
    #>
    param(
        [Parameter(Mandatory)][string]$SolutionPath,
        [Parameter(Mandatory)][string]$RelativePath
    )

    return Test-Path -LiteralPath (Join-Path $SolutionPath ($RelativePath -replace '[\\/]', [System.IO.Path]::DirectorySeparatorChar)) -PathType Leaf
}

function Add-AlmSolutionFileCodeAppCandidate {
    <#
    .SYNOPSIS
        Adds one Code App candidate from a CanvasApp XML node.
    .DESCRIPTION
        Accepts both customizations.xml CanvasApp nodes and standalone
        CanvasApps/<name>.meta.xml documents. Only CanvasAppType 4 is a Code App.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Candidates,
        [Parameter(Mandatory)]$Node,
        [Parameter(Mandatory)][string]$SolutionName
    )

    $canvasType = 0
    if (-not [int]::TryParse((Get-AlmDiagnosticXmlChildText -Node $Node -LocalName 'CanvasAppType'), [ref]$canvasType)) { return }
    if ($canvasType -ne 4) { return }
    $schemaName = Get-AlmDiagnosticXmlChildText -Node $Node -LocalName 'Name'
    $displayName = Get-AlmDiagnosticXmlChildText -Node $Node -LocalName 'DisplayName'
    if ([string]::IsNullOrWhiteSpace($displayName)) { $displayName = $schemaName }
    if ([string]::IsNullOrWhiteSpace($displayName)) { return }
    $Candidates.Add([pscustomobject]@{
            Id                 = ''
            SolutionId         = ''
            SolutionName       = $SolutionName
            Kind               = 'Code App'
            Name               = $schemaName
            DisplayName        = $displayName
            Destination        = ''
            MatchTokens        = @($displayName, $schemaName)
            ComponentType      = 300
            IsMapped           = $false
            Mapping            = $null
            Source             = 'SolutionFile'
            ProvidedInSolution = $false
        })
}

function Add-AlmSolutionFileWebResourceCandidate {
    <#
    .SYNOPSIS
        Adds grouped web-resource candidates for one solution's XML document.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Candidates,
        [Parameter(Mandatory)]$Document,
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][string]$SolutionPath
    )

    $groups = @{}
    $containers = @($Document.SelectNodes("//*[local-name()='WebResources']"))
    foreach ($container in $containers) {
        foreach ($node in @(Get-AlmDiagnosticXmlChildNode -Node $container -LocalName 'WebResource')) {
            $resourceName = Get-AlmDiagnosticXmlChildText -Node $node -LocalName 'Name'
            $resourceTypeText = Get-AlmDiagnosticXmlChildText -Node $node -LocalName 'WebResourceType'
            $resourceType = 0
            if (-not [int]::TryParse($resourceTypeText, [ref]$resourceType)) { continue }
            if ([string]::IsNullOrWhiteSpace($resourceName) -or $resourceType -notin @(1, 2, 3)) { continue }
            $normalizedName = $resourceName.Replace('\', '/')
            $slashIndex = $normalizedName.LastIndexOf('/')
            $groupName = if ($slashIndex -gt 0) { $normalizedName.Substring(0, $slashIndex) } else { $normalizedName }
            $key = $groupName.ToLowerInvariant()
            if (-not $groups.ContainsKey($key)) {
                $groups[$key] = [System.Collections.Generic.List[object]]::new()
            }
            $groups[$key].Add([pscustomobject]@{
                    Name        = $normalizedName
                    GroupName   = $groupName
                    DisplayName = Get-AlmDiagnosticXmlChildText -Node $node -LocalName 'DisplayName'
                })
        }
    }

    $scriptWebResourceExtensions = @('.js', '.mjs', '.cjs', '.html', '.htm')
    foreach ($group in @($groups.Values)) {
        $items = @($group)
        if ($items.Count -eq 0) { continue }
        $first = $items[0]
        $destination = "WebResources\$($first.GroupName.Replace('/', '\'))"
        $matchTokens = @($items | ForEach-Object { $_.Name; $_.GroupName } | Select-Object -Unique)
        $displayName = if ([string]::IsNullOrWhiteSpace([string]$first.DisplayName)) { $first.GroupName } else { [string]$first.DisplayName }
        $scriptWebResourceOnly = @($items | Where-Object {
                [System.IO.Path]::GetExtension(($_.Name -replace '\\', '/')).ToLowerInvariant() -notin $scriptWebResourceExtensions
            }).Count -eq 0
        $Candidates.Add([pscustomobject]@{
                Id                     = ''
                SolutionId             = ''
                SolutionName           = $SolutionName
                Kind                   = 'Web resource bundle'
                Name                   = [string]$first.GroupName
                DisplayName            = "$displayName ($($items.Count) resource$(if ($items.Count -eq 1) { '' } else { 's' }))"
                Destination            = $destination
                MatchTokens            = $matchTokens
                ComponentType          = 61
                IsMapped               = $false
                Mapping                = $null
                Source                 = 'SolutionFile'
                ProvidedInSolution     = Test-Path -LiteralPath (Join-Path $SolutionPath ($destination -replace '[\\/]', [System.IO.Path]::DirectorySeparatorChar))
                ScriptWebResourceOnly  = $scriptWebResourceOnly
            })
    }
}

function Get-AlmSolutionScriptWebResourceCandidate {
    <#
    .SYNOPSIS
        Finds JavaScript and HTML web resources stored in checked-in solution files.
    .DESCRIPTION
        Reads WebResource entries from unpacked solution XML and scans the solution folder
        for checked-in .js, .mjs, .cjs, .html and .htm files. Each candidate keeps the
        resource name and path tokens so a configured mappings entry can cover it.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionEntries = @()
    )

    $candidates = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in @($SolutionEntries)) {
        if ($null -eq $solution) { continue }
        $solutionName = Get-AlmDiagnosticSolutionName -Solution $solution
        if ([string]::IsNullOrWhiteSpace($solutionName)) { continue }
        $solutionPath = Join-Path (Join-Path $RepositoryRoot 'solutions') $solutionName
        if (-not (Test-Path -LiteralPath $solutionPath -PathType Container)) { continue }

        $records = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $addCandidate = {
            param([string]$Kind, [string]$ResourceName, [string]$DisplayName, [string]$RelativePath = '')
            $normalizedName = ([string]$ResourceName).Trim().Replace('\', '/').Trim('/')
            if ([string]::IsNullOrWhiteSpace($normalizedName)) { return }
            $key = "$Kind|$normalizedName"
            if (-not $records.ContainsKey($key)) {
                $record = [pscustomobject]@{
                    SolutionName = $solutionName
                    Kind         = $Kind
                    Name         = $normalizedName
                    DisplayName  = if ([string]::IsNullOrWhiteSpace($DisplayName)) { [System.IO.Path]::GetFileName($normalizedName) } else { $DisplayName }
                    Destination  = "WebResources\$($normalizedName.Replace('/', '\'))"
                    Tokens       = [System.Collections.Generic.List[string]]::new()
                }
                $records[$key] = $record
                $candidates.Add($record)
            }
            else {
                $record = $records[$key]
            }
            foreach ($token in @($normalizedName, $RelativePath)) {
                $normalizedToken = ([string]$token).Trim().Replace('\', '/').Trim('/')
                if (-not [string]::IsNullOrWhiteSpace($normalizedToken) -and -not $record.Tokens.Contains($normalizedToken)) {
                    $record.Tokens.Add($normalizedToken)
                }
            }
            $slashIndex = $normalizedName.LastIndexOf('/')
            if ($slashIndex -gt 0) {
                $groupName = $normalizedName.Substring(0, $slashIndex)
                if (-not $record.Tokens.Contains($groupName)) { $record.Tokens.Add($groupName) }
            }
        }

        $documents = [System.Collections.Generic.List[object]]::new()
        foreach ($customizationsRelativePath in @('customizations.xml', 'Other/Customizations.xml', 'Other/customizations.xml')) {
            $document = Get-AlmDiagnosticXmlDocument -Path (Join-Path $solutionPath $customizationsRelativePath)
            if ($null -ne $document -and -not $documents.Contains($document)) { $documents.Add($document) }
        }
        foreach ($document in $documents) {
            foreach ($container in @($document.SelectNodes("//*[local-name()='WebResources']"))) {
                foreach ($node in @(Get-AlmDiagnosticXmlChildNode -Node $container -LocalName 'WebResource')) {
                    $resourceName = Get-AlmDiagnosticXmlChildText -Node $node -LocalName 'Name'
                    if ([string]::IsNullOrWhiteSpace($resourceName)) { continue }
                    $extension = [System.IO.Path]::GetExtension(($resourceName -replace '\\', '/')).ToLowerInvariant()
                    $kind = switch ($extension) {
                        '.js' { 'JavaScript web resource' }
                        '.mjs' { 'JavaScript web resource' }
                        '.cjs' { 'JavaScript web resource' }
                        '.html' { 'HTML web resource' }
                        '.htm' { 'HTML web resource' }
                        default { '' }
                    }
                    if ([string]::IsNullOrWhiteSpace($kind)) { continue }
                    $displayName = Get-AlmDiagnosticXmlChildText -Node $node -LocalName 'DisplayName'
                    & $addCandidate $kind $resourceName $displayName ''
                }
            }
        }

        foreach ($file in @(Get-ChildItem -LiteralPath $solutionPath -Recurse -File -ErrorAction SilentlyContinue)) {
            $extension = $file.Extension.ToLowerInvariant()
            $kind = switch ($extension) {
                '.js' { 'JavaScript web resource' }
                '.mjs' { 'JavaScript web resource' }
                '.cjs' { 'JavaScript web resource' }
                '.html' { 'HTML web resource' }
                '.htm' { 'HTML web resource' }
                default { '' }
            }
            if ([string]::IsNullOrWhiteSpace($kind)) { continue }
            $relativePath = [System.IO.Path]::GetRelativePath($solutionPath, $file.FullName).Replace('\', '/')
            $resourceName = if ($relativePath -match '^(?i:WebResources)/(.+)$') { $Matches[1] } else { $relativePath }
            & $addCandidate $kind $resourceName $file.Name $relativePath
        }
    }

    return @(
        foreach ($record in @($candidates.ToArray() | Sort-Object SolutionName, Kind, Name)) {
            [pscustomobject]@{
                Id                 = ''
                SolutionId         = ''
                SolutionName       = [string]$record.SolutionName
                Kind               = [string]$record.Kind
                Name               = [string]$record.Name
                DisplayName        = [string]$record.DisplayName
                Destination        = [string]$record.Destination
                MatchTokens        = @($record.Tokens.ToArray())
                ComponentType      = if ($record.Kind -eq 'JavaScript web resource') { 3 } else { 1 }
                IsMapped           = $false
                Mapping            = $null
                Source             = 'SolutionFile'
                ProvidedInSolution = $false
            }
        }
    )
}

function Get-AlmSolutionFileComponentCandidate {
    <#
    .SYNOPSIS
        Builds component candidates from checked-in unpacked solution files.
    .DESCRIPTION
        Reads both unpacked layouts: a root customizations.xml and the component-file
        layout produced by EXPORT (Other/Customizations.xml, CanvasApps/*.meta.xml and
        PluginAssemblies/**/*.dll.data.xml). Components already present at their
        solution destination are marked ProvidedInSolution so the shared rule does not
        ask for a mapping that is unnecessary. Missing or unrecognised files contribute
        no candidates.
    .PARAMETER RepositoryRoot
        Application repository root containing the solutions folder.
    .PARAMETER SolutionEntries
        Configured or discovered solution records with a name property.
    .OUTPUTS
        Component candidate objects using the same shape as live discovery.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionEntries = @()
    )

    $candidates = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in @($SolutionEntries)) {
        if ($null -eq $solution) { continue }
        $solutionName = Get-AlmDiagnosticSolutionName -Solution $solution
        if ([string]::IsNullOrWhiteSpace($solutionName)) { continue }
        $solutionPath = Join-Path (Join-Path $RepositoryRoot 'solutions') $solutionName
        if (-not (Test-Path -LiteralPath $solutionPath -PathType Container)) { continue }
        $document = $null
        foreach ($customizationsRelativePath in @('customizations.xml', 'Other/Customizations.xml', 'Other/customizations.xml')) {
            $document = Get-AlmDiagnosticXmlDocument -Path (Join-Path $solutionPath $customizationsRelativePath)
            if ($null -ne $document) { break }
        }

        if ($null -ne $document) {
            foreach ($canvasContainer in @($document.SelectNodes("//*[local-name()='CanvasApps']"))) {
                foreach ($canvasApp in @(Get-AlmDiagnosticXmlChildNode -Node $canvasContainer -LocalName 'CanvasApp')) {
                    Add-AlmSolutionFileCodeAppCandidate `
                        -Candidates $candidates `
                        -Node $canvasApp `
                        -SolutionName $solutionName
                }
            }

            Add-AlmSolutionFileWebResourceCandidate -Candidates $candidates -Document $document -SolutionName $solutionName -SolutionPath $solutionPath

            foreach ($assemblyContainer in @($document.SelectNodes("//*[local-name()='PluginAssemblies']"))) {
                foreach ($assembly in @(Get-AlmDiagnosticXmlChildNode -Node $assemblyContainer -LocalName 'PluginAssembly')) {
                    $assemblyName = Get-AlmDiagnosticXmlChildText -Node $assembly -LocalName 'Name'
                    if ([string]::IsNullOrWhiteSpace($assemblyName)) { continue }
                    $destination = "PluginAssemblies\$assemblyName.dll"
                    $candidates.Add([pscustomobject]@{
                            Id                 = ''
                            SolutionId         = ''
                            SolutionName       = $solutionName
                            Kind               = 'Plug-in assembly'
                            Name               = $assemblyName
                            DisplayName        = $assemblyName
                            Destination        = $destination
                            MatchTokens        = @($assemblyName)
                            ComponentType      = 91
                            IsMapped           = $false
                            Mapping            = $null
                            Source             = 'SolutionFile'
                            ProvidedInSolution = Test-AlmSolutionFileComponentPresent -SolutionPath $solutionPath -RelativePath $destination
                        })
                }
            }
        }

        # EXPORT's unpacked layout stores component metadata beside component files
        # instead of inside customizations.xml.
        $canvasAppsPath = Join-Path $solutionPath 'CanvasApps'
        if (Test-Path -LiteralPath $canvasAppsPath -PathType Container) {
            foreach ($file in @(Get-ChildItem -LiteralPath $canvasAppsPath -File -Filter '*.meta.xml')) {
                $canvasDocument = Get-AlmDiagnosticXmlDocument -Path $file.FullName
                if ($null -eq $canvasDocument -or $null -eq $canvasDocument.DocumentElement -or $canvasDocument.DocumentElement.LocalName -ine 'CanvasApp') { continue }
                Add-AlmSolutionFileCodeAppCandidate `
                    -Candidates $candidates `
                    -Node $canvasDocument.DocumentElement `
                    -SolutionName $solutionName
            }
        }

        $pluginAssembliesPath = Join-Path $solutionPath 'PluginAssemblies'
        if (Test-Path -LiteralPath $pluginAssembliesPath -PathType Container) {
            foreach ($file in @(Get-ChildItem -LiteralPath $pluginAssembliesPath -Recurse -File -Filter '*.dll.data.xml')) {
                $assemblyDocument = Get-AlmDiagnosticXmlDocument -Path $file.FullName
                if ($null -eq $assemblyDocument -or $null -eq $assemblyDocument.DocumentElement -or $assemblyDocument.DocumentElement.LocalName -ine 'PluginAssembly') { continue }
                $fullName = [string]$assemblyDocument.DocumentElement.GetAttribute('FullName')
                $assemblyName = if ([string]::IsNullOrWhiteSpace($fullName)) { '' } else { ($fullName -split ',')[0].Trim() }
                $fileNodePath = Get-AlmDiagnosticXmlChildText -Node $assemblyDocument.DocumentElement -LocalName 'FileName'
                if ([string]::IsNullOrWhiteSpace($assemblyName) -and -not [string]::IsNullOrWhiteSpace($fileNodePath)) {
                    $assemblyName = [System.IO.Path]::GetFileNameWithoutExtension($fileNodePath)
                }
                if ([string]::IsNullOrWhiteSpace($assemblyName)) { continue }
                $provided = $false
                if (-not [string]::IsNullOrWhiteSpace($fileNodePath)) {
                    $relativeFile = $fileNodePath.TrimStart('/', '\') -replace '/', [System.IO.Path]::DirectorySeparatorChar
                    $provided = Test-Path -LiteralPath (Join-Path $solutionPath $relativeFile) -PathType Leaf
                }
                if (-not $provided) {
                    $provided = @(Get-ChildItem -LiteralPath $pluginAssembliesPath -Recurse -File -Filter "$assemblyName*.dll" -ErrorAction SilentlyContinue).Count -gt 0
                }
                $destination = "PluginAssemblies\$assemblyName.dll"
                $candidates.Add([pscustomobject]@{
                        Id                 = ''
                        SolutionId         = ''
                        SolutionName       = $solutionName
                        Kind               = 'Plug-in assembly'
                        Name               = $assemblyName
                        DisplayName        = $assemblyName
                        Destination        = $destination
                        MatchTokens        = @($assemblyName)
                        ComponentType      = 91
                        IsMapped           = $false
                        Mapping            = $null
                        Source             = 'SolutionFile'
                        ProvidedInSolution = $provided
                    })
            }
        }
    }

    return @(Merge-AlmSolutionComponentCandidate -Candidates @($candidates.ToArray()))
}

function Merge-AlmSolutionComponentCandidate {
    <#
    .SYNOPSIS
        Combines live and solution-file candidates without duplicate warnings.
    .DESCRIPTION
        Candidates with the same solution, kind and identity are merged into one
        record. Match tokens are unioned and ProvidedInSolution is retained from any
        source, while fields from the first provider remain authoritative.
        ScriptWebResourceOnly is retained from any source as well, so ALM-001 keeps
        deferring a script-only web-resource bundle to ALM-040 or ALM-041 whichever
        source supplied the first candidate.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowEmptyCollection()][object[]]$Candidates = @())

    $merged = [System.Collections.Generic.List[object]]::new()
    $indexByKey = @{}
    foreach ($candidate in @($Candidates)) {
        if ($null -eq $candidate) { continue }
        $solutionName = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'SolutionName')
        $kind = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Kind')
        $identity = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Name')
        if ([string]::IsNullOrWhiteSpace($identity)) {
            $identity = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'DisplayName')
        }
        $key = "$($solutionName.ToLowerInvariant())|$($kind.ToLowerInvariant())|$($identity.ToLowerInvariant())"
        if ([string]::IsNullOrWhiteSpace($identity) -or -not $indexByKey.ContainsKey($key)) {
            $copy = $candidate.PSObject.Copy()
            if ($null -eq (Get-AlmDiagnosticPropertyValue -InputObject $copy -PropertyName 'ProvidedInSolution')) {
                $copy | Add-Member -NotePropertyName ProvidedInSolution -NotePropertyValue ([bool](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'ProvidedInSolution')) -Force
            }
            if ($null -eq (Get-AlmDiagnosticPropertyValue -InputObject $copy -PropertyName 'ScriptWebResourceOnly')) {
                $copy | Add-Member -NotePropertyName ScriptWebResourceOnly -NotePropertyValue ([bool](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'ScriptWebResourceOnly')) -Force
            }
            $merged.Add($copy)
            if (-not [string]::IsNullOrWhiteSpace($identity)) { $indexByKey[$key] = $copy }
            continue
        }

        $existing = $indexByKey[$key]
        $tokens = [System.Collections.Generic.List[string]]::new()
        foreach ($token in @((Get-AlmDiagnosticPropertyValue -InputObject $existing -PropertyName 'MatchTokens'))) {
            if (-not [string]::IsNullOrWhiteSpace([string]$token) -and $tokens -notcontains [string]$token) { $tokens.Add([string]$token) }
        }
        foreach ($token in @((Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'MatchTokens'))) {
            if (-not [string]::IsNullOrWhiteSpace([string]$token) -and $tokens -notcontains [string]$token) { $tokens.Add([string]$token) }
        }
        $existing | Add-Member -NotePropertyName MatchTokens -NotePropertyValue ([string[]]$tokens.ToArray()) -Force
        if ([bool](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'ProvidedInSolution')) {
            $existing | Add-Member -NotePropertyName ProvidedInSolution -NotePropertyValue $true -Force
        }
        if ([bool](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'ScriptWebResourceOnly')) {
            $existing | Add-Member -NotePropertyName ScriptWebResourceOnly -NotePropertyValue $true -Force
        }
    }

    return @($merged.ToArray() | Sort-Object SolutionName, Kind, Name)
}

function Test-AlmComponentMappingTokenMatch {
    <#
    .SYNOPSIS
        Tests whether one component token matches a mapping path.
    .DESCRIPTION
        Bare tokens match a whole path segment or file stem. Tokens containing a
        separator are web-resource prefixes and must match on segment boundaries.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowEmptyString()][string]$PathText,
        [Parameter()][AllowEmptyString()][string]$Token
    )

    $normalizedToken = $Token.Replace('\', '/').Trim('/').ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($normalizedToken)) { return $false }
    $normalizedPath = $PathText.Replace('\', '/').ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($normalizedPath)) { return $false }

    if ($normalizedToken.Contains('/')) {
        return [regex]::IsMatch($normalizedPath, '(^|/)' + [regex]::Escape($normalizedToken) + '(/|$)')
    }

    foreach ($segment in $normalizedPath.Split('/', [System.StringSplitOptions]::RemoveEmptyEntries)) {
        if ($segment -eq $normalizedToken -or $segment.StartsWith($normalizedToken + '.')) {
            return $true
        }
    }
    return $false
}

function Test-AlmComponentMappingCandidate {
    <#
    .SYNOPSIS
        Tests whether a component candidate is represented by a solution configuration.
    .DESCRIPTION
        Code Apps match codeApps projects through power.config.json appDisplayName.
        Code Sites match codeSites projects through powerpages.config.json siteName.
        Other candidates match mapping source or destination tokens. Returns an
        object with IsMapped and the matching configured value or mapping.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]$Candidate,
        [Parameter(Mandatory)]$Solution,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $kind = [string](Get-AlmDiagnosticPropertyValue -InputObject $Candidate -PropertyName 'Kind')
    $displayName = [string](Get-AlmDiagnosticPropertyValue -InputObject $Candidate -PropertyName 'DisplayName')

    if ($kind -eq 'Code App') {
        foreach ($configuredPath in @((Get-AlmDiagnosticPropertyValue -InputObject $Solution -PropertyName 'codeApps'))) {
            $path = [string]$configuredPath
            if ([string]::IsNullOrWhiteSpace($path)) { continue }
            $powerConfigPath = Join-Path (Join-Path $RepositoryRoot $path) 'power.config.json'
            if (-not (Test-Path -LiteralPath $powerConfigPath -PathType Leaf)) { continue }
            try {
                $powerConfig = Get-Content -LiteralPath $powerConfigPath -Raw | ConvertFrom-Json
            }
            catch {
                continue
            }
            if ([string](Get-AlmDiagnosticPropertyValue -InputObject $powerConfig -PropertyName 'appDisplayName') -ieq $displayName) {
                return [pscustomobject]@{ IsMapped = $true; Value = $path }
            }
        }
        return [pscustomobject]@{ IsMapped = $false; Value = $null }
    }

    if ($kind -eq 'Code Site') {
        foreach ($configuredPath in @((Get-AlmDiagnosticPropertyValue -InputObject $Solution -PropertyName 'codeSites'))) {
            $path = if ($configuredPath -is [System.Collections.IDictionary]) {
                [string](Get-AlmDiagnosticPropertyValue -InputObject $configuredPath -PropertyName 'path')
            }
            else {
                [string]$configuredPath
            }
            if ([string]::IsNullOrWhiteSpace($path)) { continue }
            $siteConfigPath = Join-Path (Join-Path $RepositoryRoot $path) 'powerpages.config.json'
            if (-not (Test-Path -LiteralPath $siteConfigPath -PathType Leaf)) { continue }
            try {
                $siteConfig = Get-Content -LiteralPath $siteConfigPath -Raw | ConvertFrom-Json
            }
            catch {
                continue
            }
            if ([string](Get-AlmDiagnosticPropertyValue -InputObject $siteConfig -PropertyName 'siteName') -ieq $displayName) {
                return [pscustomobject]@{ IsMapped = $true; Value = $path }
            }
        }
        return [pscustomobject]@{ IsMapped = $false; Value = $null }
    }

    $mappings = @((Get-AlmDiagnosticPropertyValue -InputObject $Solution -PropertyName 'mappings') | Where-Object { $null -ne $_ })
    foreach ($mapping in $mappings) {
        $destination = [string](Get-AlmDiagnosticPropertyValue -InputObject $mapping -PropertyName 'destination')
        $source = [string](Get-AlmDiagnosticPropertyValue -InputObject $mapping -PropertyName 'source')
        foreach ($token in @((Get-AlmDiagnosticPropertyValue -InputObject $Candidate -PropertyName 'MatchTokens'))) {
            if ((Test-AlmComponentMappingTokenMatch -PathText $destination -Token ([string]$token)) -or
                (Test-AlmComponentMappingTokenMatch -PathText $source -Token ([string]$token))) {
                return [pscustomobject]@{ IsMapped = $true; Value = $mapping }
            }
        }
    }
    return [pscustomobject]@{ IsMapped = $false; Value = $null }
}

function Get-AlmComponentMappingStatus {
    <#
    .SYNOPSIS
        Returns mapping status for every supplied component candidate.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Candidates = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionEntries = @(),
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $candidates = @($Candidates | Where-Object { $null -ne $_ })
    foreach ($candidate in @($candidates)) {
        $solutionName = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'SolutionName')
        $solution = @($SolutionEntries | Where-Object {
                (Get-AlmDiagnosticSolutionName -Solution $_) -ieq $solutionName
            } | Select-Object -First 1)
        $mapping = if ($solution.Count -gt 0) { Test-AlmComponentMappingCandidate -Candidate $candidate -Solution $solution[0] -RepositoryRoot $RepositoryRoot } else { [pscustomobject]@{ IsMapped = $false; Value = $null } }
        $provided = [bool](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'ProvidedInSolution')
        [pscustomobject]@{
            Candidate          = $candidate
            IsMapped           = ([bool]$mapping.IsMapped -or $provided)
            Mapping            = $mapping.Value
            ProvidedInSolution = $provided
        }
    }
}

function Get-AlmDiagnosticPlaceholderName {
    <#
    .SYNOPSIS
        Returns the variable name from a single $(NAME) placeholder, or blank.
    #>
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    $match = [regex]::Match($Value, '^\$\((?<name>[A-Za-z_][A-Za-z0-9_]*)\)$')
    if ($match.Success) { return $match.Groups['name'].Value }
    return ''
}

function Test-AlmDiagnosticManagedIdentityIdentifierShape {
    <#
    .SYNOPSIS
        Tests whether a managed identity application or tenant ID is a GUID or placeholder.
    #>
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    $parsedGuid = [guid]::Empty
    if ([guid]::TryParse($Value, [ref]$parsedGuid)) { return $true }
    return $Value -match '^\$\([A-Za-z_][A-Za-z0-9_]*\)$'
}

function ConvertTo-AlmDiagnosticGuidString {
    <#
    .SYNOPSIS
        Normalizes a solution GUID attribute when it parses as a GUID.
    #>
    param([Parameter()][AllowNull()]$Value)

    if ($null -eq $Value) { return '' }
    $parsedGuid = [guid]::Empty
    if ([guid]::TryParse([string]$Value, [ref]$parsedGuid)) { return $parsedGuid.ToString() }
    return ([string]$Value).Trim()
}

function Get-AlmSolutionManagedIdentitySource {
    <#
    .SYNOPSIS
        Reads managed identity records and component bindings from an unpacked solution.
    .DESCRIPTION
        Uses checked-in XML only and never executes solution content. BUILD and setup
        share this parser so their managed identity warnings describe the same source.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $solutionRoot = Join-Path (Join-Path $RepositoryRoot 'solutions') $SolutionName
    $records = [System.Collections.Generic.List[object]]::new()
    $components = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $solutionRoot -PathType Container)) {
        return [pscustomobject]@{
            Exists     = $false
            Path       = $solutionRoot
            Records    = @()
            Components = @()
        }
    }

    $solutionDirectories = @(Get-ChildItem -LiteralPath $solutionRoot -Directory -ErrorAction SilentlyContinue)
    $identityDirectory = $solutionDirectories | Where-Object { $_.Name -ieq 'managedidentities' } | Select-Object -First 1
    $packageDirectory = $solutionDirectories | Where-Object { $_.Name -ieq 'pluginpackages' } | Select-Object -First 1
    $assemblyDirectory = $solutionDirectories | Where-Object { $_.Name -ieq 'PluginAssemblies' } | Select-Object -First 1

    if ($null -ne $identityDirectory) {
        foreach ($file in @(Get-ChildItem -LiteralPath $identityDirectory.FullName -File -Filter '*.meta.xml' -ErrorAction SilentlyContinue)) {
            $document = Get-AlmDiagnosticXmlDocument -Path $file.FullName
            if ($null -eq $document -or $null -eq $document.DocumentElement -or $document.DocumentElement.LocalName -ine 'managedidentity') { continue }
            $root = $document.DocumentElement
            $records.Add([pscustomobject]@{
                    Name     = Get-AlmDiagnosticXmlChildText -Node $root -LocalName 'name'
                    Id       = ConvertTo-AlmDiagnosticGuidString -Value $root.GetAttribute('managedidentityid')
                    FilePath = $file.FullName
                })
        }
    }

    if ($null -ne $packageDirectory) {
        foreach ($file in @(Get-ChildItem -LiteralPath $packageDirectory.FullName -Recurse -File -Filter 'pluginpackage.xml' -ErrorAction SilentlyContinue)) {
            $document = Get-AlmDiagnosticXmlDocument -Path $file.FullName
            if ($null -eq $document -or $null -eq $document.DocumentElement -or $document.DocumentElement.LocalName -ine 'pluginpackage') { continue }
            $root = $document.DocumentElement
            $packageName = $root.GetAttribute('uniquename')
            if ([string]::IsNullOrWhiteSpace($packageName)) { $packageName = Get-AlmDiagnosticXmlChildText -Node $root -LocalName 'uniquename' }
            if ([string]::IsNullOrWhiteSpace($packageName)) { $packageName = Get-AlmDiagnosticXmlChildText -Node $root -LocalName 'name' }
            $identityNode = $root.SelectSingleNode(".//*[local-name()='managedidentityid']")
            $identityId = if ($null -ne $identityNode) { ([string]$identityNode.InnerText).Trim() } else { '' }
            $components.Add([pscustomobject]@{
                    Type       = 'PluginPackage'
                    Name       = $packageName
                    SimpleName = $packageName
                    IdentityId = ConvertTo-AlmDiagnosticGuidString -Value $identityId
                })
        }
    }

    if ($null -ne $assemblyDirectory) {
        foreach ($file in @(Get-ChildItem -LiteralPath $assemblyDirectory.FullName -Recurse -File -Filter '*.data.xml' -ErrorAction SilentlyContinue)) {
            $document = Get-AlmDiagnosticXmlDocument -Path $file.FullName
            if ($null -eq $document -or $null -eq $document.DocumentElement -or $document.DocumentElement.LocalName -ine 'PluginAssembly') { continue }
            $root = $document.DocumentElement
            $fullName = $root.GetAttribute('FullName')
            $simpleName = if ([string]::IsNullOrWhiteSpace($fullName)) { '' } else { ($fullName -split ',')[0].Trim() }
            if ([string]::IsNullOrWhiteSpace($simpleName)) {
                $fileName = Get-AlmDiagnosticXmlChildText -Node $root -LocalName 'FileName'
                if (-not [string]::IsNullOrWhiteSpace($fileName)) {
                    $simpleName = [System.IO.Path]::GetFileNameWithoutExtension($fileName)
                }
            }
            $components.Add([pscustomobject]@{
                    Type       = 'PluginAssembly'
                    Name       = $fullName
                    SimpleName = $simpleName
                    IdentityId = ConvertTo-AlmDiagnosticGuidString -Value (Get-AlmDiagnosticXmlChildText -Node $root -LocalName 'ManagedIdentityId')
                })
        }
    }

    return [pscustomobject]@{
        Exists     = $true
        Path       = $solutionRoot
        Records    = @($records.ToArray())
        Components = @($components.ToArray())
    }
}

function Get-AlmManagedIdentityDiagnosticCatalog {
    <#
    .SYNOPSIS
        Builds the managed identity evaluation facts for configured solutions.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $catalog = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in @(Get-AlmDiagnosticConfigurationSolution -Configuration $Configuration)) {
        $solutionName = Get-AlmDiagnosticSolutionName -Solution $solution
        if ([string]::IsNullOrWhiteSpace($solutionName)) { continue }
        $configurationValue = $null
        $hasSetting = $false
        if ($solution -is [System.Collections.IDictionary]) {
            foreach ($key in @($solution.Keys)) {
                if ([string]$key -ine 'managedIdentities' -or $null -eq $solution[$key]) { continue }
                $configurationValue = $solution[$key]
                $hasSetting = $true
                break
            }
        }
        else {
            $property = $solution.PSObject.Properties['managedIdentities']
            if ($null -ne $property -and $null -ne $property.Value) {
                $configurationValue = $property.Value
                $hasSetting = $true
            }
        }
        $identities = @(@($configurationValue) | Where-Object { $_ -is [System.Collections.IDictionary] })
        $catalog.Add([pscustomobject]@{
                SolutionName  = $solutionName
                SolutionEntry = $solution
                HasSetting    = $hasSetting
                Identities    = $identities
                Source        = Get-AlmSolutionManagedIdentitySource -SolutionName $solutionName -RepositoryRoot $RepositoryRoot
            })
    }
    return @($catalog.ToArray())
}

function Get-AlmDiagnosticCmrMetadataFact {
    <#
    .SYNOPSIS
        Reads CMR source metadata state for configured apps from repository files.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$ApplicationConfiguration,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) { return @() }
    $configuredApps = Get-AlmDiagnosticPropertyValue -InputObject $ApplicationConfiguration -PropertyName 'cmrApps'
    if ($null -eq $configuredApps) { return @() }
    if ($configuredApps -is [string]) { $rawApps = @($configuredApps) }
    elseif ($configuredApps -is [System.Collections.IDictionary]) { $rawApps = @($configuredApps) }
    elseif ($configuredApps -is [System.Collections.IEnumerable]) { $rawApps = @($configuredApps) }
    else { return @() }

    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($app in $rawApps) {
        $key = if ($app -is [string]) { $app } else { [string](Get-AlmDiagnosticPropertyValue -InputObject $app -PropertyName 'key') }
        if ([string]::IsNullOrWhiteSpace($key) -or $key -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { continue }
        $displayName = if ($app -is [string]) { '' } else { [string](Get-AlmDiagnosticPropertyValue -InputObject $app -PropertyName 'displayName') }
        if ([string]::IsNullOrWhiteSpace($displayName)) { $displayName = $key }

        $metadataRelativePath = "cmr-apps/$key/ms.config.json"
        $metadataPath = Join-Path (Join-Path (Join-Path $RepositoryRoot 'cmr-apps') $key) 'ms.config.json'
        $metadataState = 'Present'
        if (-not (Test-Path -LiteralPath $metadataPath -PathType Leaf)) {
            $metadataState = 'Missing'
        }
        else {
            try {
                $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                if ($metadata -isnot [System.Collections.IDictionary]) { throw 'Expected a JSON object.' }
            }
            catch {
                $metadataState = 'Unreadable'
            }
        }

        $missingFiles = [System.Collections.Generic.List[string]]::new()
        $configurationFiles = Get-AlmDiagnosticPropertyValue -InputObject $app -PropertyName 'configurationFiles'
        if ($null -ne $configurationFiles) {
            $fileEntries = if ($configurationFiles -is [System.Array]) { @($configurationFiles) } else { @($configurationFiles) }
            foreach ($entry in $fileEntries) {
                $sourcePath = if ($entry -is [string]) {
                    $entry
                }
                elseif ($entry -is [System.Collections.IDictionary]) {
                    [string](Get-AlmDiagnosticPropertyValue -InputObject $entry -PropertyName 'path')
                }
                else { '' }
                if ([string]::IsNullOrWhiteSpace($sourcePath)) { continue }
                $normalizedPath = $sourcePath.Trim().Replace('\', '/')
                $fullPath = Join-Path (Join-Path (Join-Path $RepositoryRoot 'cmr-apps') $key) $normalizedPath
                if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) { $missingFiles.Add($normalizedPath) }
            }
        }
        $entries.Add([pscustomobject]@{
                AppKey                 = $key
                DisplayName            = $displayName
                MetadataRelativePath   = $metadataRelativePath
                MetadataState          = $metadataState
                MissingConfigurationFiles = @($missingFiles.ToArray())
            })
    }
    return @($entries.ToArray())
}

function Get-AlmPlaywrightDiagnosticConfiguration {
    <#
    .SYNOPSIS
        Normalizes raw playwright settings for shared diagnostics.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][object]$Configuration)

    $enabled = [bool](Get-AlmDiagnosticPropertyValue -InputObject $Configuration -PropertyName 'enabled')
    $rawPath = Get-AlmDiagnosticPropertyValue -InputObject $Configuration -PropertyName 'path'
    $path = if ($null -ne $rawPath -and -not [string]::IsNullOrWhiteSpace([string]$rawPath)) {
        ([string]$rawPath).Trim().Replace('\', '/').TrimEnd('/')
    }
    else { 'tests/playwright' }
    $rawRunOn = Get-AlmDiagnosticPropertyValue -InputObject $Configuration -PropertyName 'runOn'
    $runOn = @(@($rawRunOn) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    $accounts = @(@(Get-AlmDiagnosticPropertyValue -InputObject $Configuration -PropertyName 'accounts') |
            Where-Object { $null -ne $_ } | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    $environmentMode = if ([string](Get-AlmDiagnosticPropertyValue -InputObject $Configuration -PropertyName 'environmentMode') -eq 'All') { 'All' } else { 'OptIn' }
    $environments = @(@(Get-AlmDiagnosticPropertyValue -InputObject $Configuration -PropertyName 'environments') |
            Where-Object { $null -ne $_ } | ForEach-Object { ([string]$_).Trim() } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    $excludedEnvironments = @(@(Get-AlmDiagnosticPropertyValue -InputObject $Configuration -PropertyName 'excludedEnvironments') |
            Where-Object { $null -ne $_ } | ForEach-Object { ([string]$_).Trim() } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    $authentication = if ([string](Get-AlmDiagnosticPropertyValue -InputObject $Configuration -PropertyName 'accountAuthentication') -eq 'Certificate') { 'Certificate' } else { 'Password' }
    return [pscustomobject]@{
        Enabled              = $enabled
        Path                 = $path
        RunOn                = $runOn
        Accounts             = $accounts
        EnvironmentMode      = $environmentMode
        Environments         = $environments
        ExcludedEnvironments = $excludedEnvironments
        Authentication       = $authentication
    }
}

function Get-AlmEnvironmentIdentityReuseFinding {
    <#
    .SYNOPSIS
        Evaluates shared deployment identities and client-secret use from live environment facts.
    .DESCRIPTION
        The supplied environments are setup records containing Credentials. Credentials
        come from the platform connection or environment storage, so the rule reports
        NotAssessed in BUILD when that live fact is unavailable.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][object[]]$EnvironmentConfigurations)

    $findings = [System.Collections.Generic.List[object]]::new()
    $identities = @{}
    $secretPrincipals = @{}
    foreach ($environment in @($EnvironmentConfigurations)) {
        if ($null -eq $environment) { continue }
        $url = [string](Get-AlmDiagnosticPropertyValue -InputObject $environment -PropertyName 'Url')
        $environmentId = [string](Get-AlmDiagnosticPropertyValue -InputObject $environment -PropertyName 'PowerPlatformEnvironmentId')
        $shortName = [string](Get-AlmDiagnosticPropertyValue -InputObject $environment -PropertyName 'ShortName')
        $key = if (-not [string]::IsNullOrWhiteSpace($url)) { $url.Trim().TrimEnd('/').ToLowerInvariant() }
        elseif (-not [string]::IsNullOrWhiteSpace($environmentId)) { $environmentId.Trim().ToLowerInvariant() }
        else { $shortName.ToLowerInvariant() }
        if ([string]::IsNullOrWhiteSpace($key)) { continue }
        $label = if (-not [string]::IsNullOrWhiteSpace($shortName)) { $shortName } else { $url }

        $credentials = Get-AlmDiagnosticPropertyValue -InputObject $environment -PropertyName 'Credentials'
        $applicationId = [string](Get-AlmDiagnosticPropertyValue -InputObject $credentials -PropertyName 'ApplicationId')
        $tenantId = [string](Get-AlmDiagnosticPropertyValue -InputObject $credentials -PropertyName 'TenantId')
        $upn = ([string](Get-AlmDiagnosticPropertyValue -InputObject $environment -PropertyName 'ServiceAccountUPN')).Trim()
        $candidates = @()
        if (-not [string]::IsNullOrWhiteSpace($applicationId)) {
            $candidates += [pscustomobject]@{ Id = "sp|$($applicationId.ToLowerInvariant())|$($tenantId.ToLowerInvariant())"; Text = "deployment service principal $applicationId" }
            if ([string](Get-AlmDiagnosticPropertyValue -InputObject $credentials -PropertyName 'AuthType') -eq 'Secret') {
                $secretKey = "$($applicationId.ToLowerInvariant())|$($tenantId.ToLowerInvariant())"
                if (-not $secretPrincipals.ContainsKey($secretKey)) {
                    $secretPrincipals[$secretKey] = [pscustomobject]@{ ApplicationId = $applicationId; Environments = [ordered]@{} }
                }
                $secretPrincipals[$secretKey].Environments[$key] = $label
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($upn)) {
            $candidates += [pscustomobject]@{ Id = "sa|$($upn.ToLowerInvariant())"; Text = "service account $upn" }
        }
        foreach ($candidate in $candidates) {
            if (-not $identities.ContainsKey($candidate.Id)) {
                $identities[$candidate.Id] = [pscustomobject]@{ Text = $candidate.Text; Environments = [ordered]@{} }
            }
            $identities[$candidate.Id].Environments[$key] = $label
        }
    }

    foreach ($identity in @($identities.Values | Sort-Object Text)) {
        if ($identity.Environments.Count -le 1) { continue }
        $environmentNames = @($identity.Environments.Values) -join ', '
        $findings.Add([pscustomobject]@{
                Code             = 'ALM-035'
                Title            = 'One deployment identity is shared across environments'
                Severity         = 'Warning'
                SolutionName     = ''
                ComponentKind    = 'Deployment identity'
                ComponentName    = $identity.Text
                Message          = "The $($identity.Text) is used for more than one environment ($environmentNames). Use a separate deployment identity for each environment."
                Fix              = 'In guided setup, open Choose branches and environments and give each environment its own deployment service principal or service account, or update the GitHub environment or Azure DevOps service connection credentials; alternatively configure separate credentials for each environment.'
                Source           = 'Environment'
                DocumentationUrl = Get-AlmConfigurationWarningDocumentationUrl -Code 'ALM-035'
            })
    }
    foreach ($principal in @($secretPrincipals.Values | Sort-Object ApplicationId)) {
        $environmentNames = @($principal.Environments.Values) -join ', '
        $findings.Add([pscustomobject]@{
                Code             = 'ALM-036'
                Title            = 'Deployment service principal uses a client secret'
                Severity         = 'Warning'
                SolutionName     = ''
                ComponentKind    = 'Deployment identity'
                ComponentName    = $principal.ApplicationId
                Message          = "The deployment service principal $($principal.ApplicationId) for $environmentNames uses a client secret instead of workload identity federation, so a stored credential can leak or expire."
                Fix              = 'In guided setup, open Choose branches and environments and switch the deployment identity credential to workload identity federation, then add the matching Entra ID federated credential; alternatively update the platform credential and Entra ID configuration.'
                Source           = 'Environment'
                DocumentationUrl = Get-AlmConfigurationWarningDocumentationUrl -Code 'ALM-036'
            })
    }
    return @($findings.ToArray())
}

function Get-AlmDiagnosticRunnerLabelPlatform {
    <#
    .SYNOPSIS
        Classifies one runner label, hosted image or operating-system demand value.
    .DESCRIPTION
        Recognises common GitHub and Azure DevOps Windows and non-Windows platform
        names. Custom labels that contain neither a Windows nor another platform token
        return an empty string so Package Deployer can warn that Windows cannot be
        confirmed rather than guessing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Label)

    if ([string]::IsNullOrWhiteSpace($Label)) { return '' }
    $normalized = $Label.Trim().Trim("'", '"').ToLowerInvariant()
    if ($normalized -in @('windows', 'windows-nt', 'windows_nt', 'windowsnt', 'win', 'win32', 'win64')) {
        return 'Windows'
    }
    if ($normalized -match '^windows(?:[-_.]|$)' -or $normalized -match '(?:^|[-_.])windows(?:[-_.]|$)') {
        return 'Windows'
    }
    if ($normalized -in @('ubuntu', 'linux', 'macos', 'macosx', 'osx', 'darwin', 'freebsd')) {
        return 'Other'
    }
    if ($normalized -match '^(?:ubuntu|linux|macos|macosx|osx|darwin|freebsd)(?:[-_.]|$)' -or
        $normalized -match '(?:^|[-_.])(?:ubuntu|linux|macos|macosx|osx|darwin|freebsd)(?:[-_.]|$)') {
        return 'Other'
    }
    return ''
}

function Get-AlmDiagnosticAzurePipelineDemandPlatform {
    <#
    .SYNOPSIS
        Reads the operating system from one Azure DevOps agent demand.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Demand)

    if ([string]::IsNullOrWhiteSpace($Demand)) { return '' }
    $match = [regex]::Match($Demand, '(?i)\bAgent\.OS\b\s*(?:-equals|=)\s*[''"]?(?<value>[^\s''"]+)')
    if (-not $match.Success) { return '' }
    return Get-AlmDiagnosticRunnerLabelPlatform -Label $match.Groups['value'].Value
}

function Get-AlmPackageDeployerRunnerSelection {
    <#
    .SYNOPSIS
        Resolves effective BUILD and DEPLOY runner selections for Package Deployer.
    .DESCRIPTION
        Returns one record for each relevant provider and job scope when Package
        Deployer is enabled. Defaults and overrides are combined the same way as the
        setup generator so diagnostics inspect the runner that will actually be used.
        Malformed runner shapes are skipped here because validation reports them.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the BUILD and DEPLOY runner selections for the requested scope.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    $application = Get-AlmDiagnosticApplicationConfiguration -Configuration $Configuration
    $enabled = Get-AlmDiagnosticPropertyValue -InputObject $application -PropertyName 'usePackageDeployer'
    if (-not ($enabled -is [bool] -and $enabled)) { return @() }
    $runner = Get-AlmDiagnosticPropertyValue -InputObject $application -PropertyName 'runner'
    if ($runner -isnot [System.Collections.IDictionary]) { return @() }

    $activeProvider = ([string](Get-AlmDiagnosticPropertyValue -InputObject $application -PropertyName 'provider')).Trim()
    $providers = if ($activeProvider -ieq 'GitHub') { @('GitHub') }
    elseif ($activeProvider -ieq 'azDO') { @('azDO') }
    elseif ($activeProvider -ieq 'GitLab') { @('GitLab') }
    else { @('GitHub', 'azDO', 'GitLab') }

    $selections = [System.Collections.Generic.List[object]]::new()
    foreach ($provider in $providers) {
        $providerConfiguration = Get-AlmDiagnosticPropertyValue -InputObject $runner -PropertyName $provider
        if ($providerConfiguration -isnot [System.Collections.IDictionary]) { continue }
        $defaultConfiguration = Get-AlmDiagnosticPropertyValue -InputObject $providerConfiguration -PropertyName 'default'
        if ($defaultConfiguration -isnot [System.Collections.IDictionary]) { $defaultConfiguration = @{} }
        $jobsConfiguration = Get-AlmDiagnosticPropertyValue -InputObject $providerConfiguration -PropertyName 'jobs'
        if ($jobsConfiguration -isnot [System.Collections.IDictionary]) { $jobsConfiguration = @{} }

        foreach ($scope in @('build', 'deployment')) {
            $overrideConfiguration = Get-AlmDiagnosticPropertyValue -InputObject $jobsConfiguration -PropertyName $scope
            if ($overrideConfiguration -isnot [System.Collections.IDictionary]) { $overrideConfiguration = @{} }
            $effective = [ordered]@{}
            foreach ($source in @($defaultConfiguration, $overrideConfiguration)) {
                foreach ($key in $source.Keys) { $effective[[string]$key] = $source[$key] }
            }
            $selections.Add([pscustomobject]@{
                    Provider            = $provider
                    Scope               = $scope
                    Effective           = $effective
                    DefaultConfiguration = $defaultConfiguration
                    OverrideConfiguration = $overrideConfiguration
                    ProviderPath        = "runner.$provider"
                })
        }
    }
    return @($selections.ToArray())
}

function Get-AlmPackageDeployerRunnerFinding {
    <#
    .SYNOPSIS
        Evaluates ALM-118 findings for Package Deployer BUILD and DEPLOY runners.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)]$Context)

    $findings = [System.Collections.Generic.List[object]]::new()
    foreach ($selection in @(Get-AlmPackageDeployerRunnerSelection -Configuration $Context.Configuration)) {
        $provider = [string]$selection.Provider
        $providerLabel = if ($provider -eq 'azDO') { 'Azure DevOps' } elseif ($provider -eq 'GitLab') { 'GitLab' } else { 'GitHub' }
        $scope = [string]$selection.Scope
        $basePath = [string]$selection.ProviderPath
        $override = $selection.OverrideConfiguration
        $defaults = $selection.DefaultConfiguration
        $effective = $selection.Effective
        $status = 'Supported'
        $settingPath = ''
        $display = ''
        $fix = ''

        if ($provider -eq 'GitLab') {
            $hasTags = $effective.Contains('tags')
            $hasImage = $effective.Contains('image')
            if (-not $hasTags -and -not $hasImage) { continue }
            $tags = @(if ($hasTags) {
                    $effective['tags'] | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
                })
            $image = if ($hasImage) { ([string]$effective['image']).Trim() } else { '' }
            $tagPath = if ($override.Contains('tags')) { "$basePath.jobs.$scope.tags" } elseif ($defaults.Contains('tags')) { "$basePath.default.tags" } else { "$basePath.tags" }
            $imagePath = if ($override.Contains('image')) { "$basePath.jobs.$scope.image" } elseif ($defaults.Contains('image')) { "$basePath.default.image" } else { "$basePath.image" }
            $tagPlatforms = @($tags | ForEach-Object { Get-AlmDiagnosticRunnerLabelPlatform -Label $_ } | Where-Object { $_ })
            $tagWindows = @($tagPlatforms | Where-Object { $_ -eq 'Windows' }).Count -gt 0
            $tagOther = @($tagPlatforms | Where-Object { $_ -eq 'Other' }).Count -gt 0
            $imagePlatform = if ($image) { Get-AlmDiagnosticRunnerLabelPlatform -Label $image } else { '' }
            $display = if ($tags.Count -gt 0) { "tags @('$($tags -join "', '")')" } else { "image '$image'" }
            if ($tagOther -and -not $tagWindows) { $status = 'Unsupported'; $settingPath = $tagPath }
            elseif ($imagePlatform -eq 'Other' -and -not $tagWindows) { $status = 'Unsupported'; $settingPath = $imagePath }
            elseif (-not $tagWindows -and $imagePlatform -ne 'Windows') { $status = 'Unknown'; $settingPath = if ($tags.Count -gt 0) { $tagPath } else { $imagePath } }
            if ($status -eq 'Unsupported') {
                $fix = "In guided setup, open Advanced > Configure job runners and set $settingPath to a Windows runner tag or image such as 'windows' or 'mcr.microsoft.com/windows/servercore:ltsc2022'; alternatively edit $settingPath in alm-config.psd1."
            }
            elseif ($status -eq 'Unknown') {
                $fix = "In guided setup, open Advanced > Configure job runners and add a Windows runner tag such as 'windows' to $settingPath, or use a Windows image; alternatively edit $settingPath in alm-config.psd1 so the runner platform is confirmed."
            }
        }
        elseif ($provider -eq 'GitHub') {
            $hasRunsOn = $effective.Contains('runsOn')
            if (-not $hasRunsOn) { continue }
            $labels = @($effective['runsOn'] | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($override.Contains('runsOn')) { $settingPath = "$basePath.jobs.$scope.runsOn" }
            elseif ($defaults.Contains('runsOn')) { $settingPath = "$basePath.default.runsOn" }
            else { $settingPath = "$basePath.runsOn" }
            $display = if ($labels.Count -gt 0) { "runsOn @('$($labels -join "', '")')" } else { 'an empty runsOn label list' }
            $platforms = @($labels | ForEach-Object { Get-AlmDiagnosticRunnerLabelPlatform -Label $_ } | Where-Object { $_ })
            $hasWindows = @($platforms | Where-Object { $_ -eq 'Windows' }).Count -gt 0
            $hasOther = @($platforms | Where-Object { $_ -eq 'Other' }).Count -gt 0
            if ($hasWindows -and -not $hasOther) { continue }
            if ($hasOther -and -not $hasWindows) { $status = 'Unsupported' }
            else { $status = 'Unknown' }
            if ($status -eq 'Unsupported') {
                $fix = "In guided setup, open Advanced > Configure job runners and set $settingPath to a Windows runner; alternatively set it to @('windows-latest') or self-hosted Windows labels such as 'self-hosted', 'windows' without Linux or macOS labels."
            }
            else {
                $fix = "In guided setup, open Advanced > Configure job runners and add a Windows label such as 'windows' to $settingPath, or use @('windows-latest'); alternatively edit $settingPath in alm-config.psd1 so the runner platform is confirmed."
            }
        }
        else {
            $hasPool = $effective.Contains('pool')
            if (-not $hasPool) { continue }
            $pool = $effective['pool']
            if ($pool -isnot [System.Collections.IDictionary]) { continue }
            $usingOverride = $override.Contains('pool')
            $poolPath = if ($usingOverride) { "$basePath.jobs.$scope.pool" } else { "$basePath.default.pool" }
            if ($pool.Contains('vmImage')) {
                $image = ([string]$pool['vmImage']).Trim()
                $display = if ([string]::IsNullOrWhiteSpace($image)) { "vmImage ''" } else { "vmImage '$image'" }
                $settingPath = "$poolPath.vmImage"
                $platform = Get-AlmDiagnosticRunnerLabelPlatform -Label $image
                if ($platform -eq 'Windows') { continue }
                $status = if ($platform -eq 'Other') { 'Unsupported' } else { 'Unknown' }
                if ($status -eq 'Unsupported') {
                    $fix = "In guided setup, open Advanced > Configure job runners and set $settingPath to a Windows image such as 'windows-2022', or use a self-hosted pool with the demand 'Agent.OS -equals Windows_NT'; alternatively edit $settingPath in alm-config.psd1."
                }
                else {
                    $fix = "In guided setup, open Advanced > Configure job runners and set $settingPath to a Windows image such as 'windows-2022', or use a self-hosted pool with the demand 'Agent.OS -equals Windows_NT' so the runner platform is confirmed; alternatively edit $settingPath in alm-config.psd1."
                }
            }
            elseif ($pool.Contains('name')) {
                $name = ([string]$pool['name']).Trim()
                $settingPath = "$poolPath.name"
                $demands = @(Get-AlmDiagnosticPropertyValue -InputObject $pool -PropertyName 'demands' | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                $display = if ([string]::IsNullOrWhiteSpace($name)) { "pool ''" } else { "pool '$name'" }
                if ($demands.Count -gt 0) { $display += " with demands '$($demands -join ', ')'" } else { $display += ' without an Agent.OS demand' }
                $platforms = @($demands | ForEach-Object { Get-AlmDiagnosticAzurePipelineDemandPlatform -Demand $_ } | Where-Object { $_ })
                $hasWindows = @($platforms | Where-Object { $_ -eq 'Windows' }).Count -gt 0
                $hasOther = @($platforms | Where-Object { $_ -eq 'Other' }).Count -gt 0
                if ($hasWindows -and -not $hasOther) { continue }
                if ($hasOther -and -not $hasWindows) { $status = 'Unsupported' } else { $status = 'Unknown' }
                if ($status -eq 'Unsupported') {
                    $fix = "In guided setup, open Advanced > Configure job runners and remove the non-Windows Agent.OS demand from $poolPath.demands and use 'Agent.OS -equals Windows_NT', or set pool.vmImage to a Windows image; alternatively edit the runner in alm-config.psd1."
                }
                else {
                    $fix = "In guided setup, open Advanced > Configure job runners and add the demand 'Agent.OS -equals Windows_NT' to $poolPath.demands or set pool.vmImage to a Windows image so the runner platform is confirmed; alternatively edit the runner in alm-config.psd1."
                }
            }
            else { continue }
        }
        if ($status -eq 'Supported') { continue }

        $reasonText = if ($status -eq 'Unsupported') { 'which is not Windows' } else { 'which cannot be confirmed as Windows' }
        $message = "Package Deployer needs a Windows runner, but the $providerLabel $scope runner uses $display, $reasonText."
        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Runner' -ComponentName $settingPath `
                    -Message $message -Fix $fix -ExtraProperties @{ RunnerStatus = $status; RunnerProvider = $provider; RunnerScope = $scope }))
    }
    return @($findings.ToArray())
}

function Get-AlmPackageDeployerFeatureFinding {
    <#
    .SYNOPSIS
        Evaluates ALM-119 findings for features limited by the Package Deployer preview.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)]$Context)

    $application = Get-AlmDiagnosticApplicationConfiguration -Configuration $Context.Configuration
    $enabled = Get-AlmDiagnosticPropertyValue -InputObject $application -PropertyName 'usePackageDeployer'
    if (-not ($enabled -is [bool] -and $enabled)) { return @() }
    $findings = [System.Collections.Generic.List[object]]::new()

    $solutions = @(Get-AlmDiagnosticConfigurationSolution -Configuration $Context.Configuration)
    foreach ($solution in $solutions) {
        $deployUnmanaged = Get-AlmDiagnosticPropertyValue -InputObject $solution -PropertyName 'deployUnmanaged'
        if ($deployUnmanaged -ne $true) { continue }
        $name = Get-AlmDiagnosticSolutionName -Solution $solution
        if ([string]::IsNullOrWhiteSpace($name)) { $name = 'unnamed solution' }
        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $name -ComponentKind 'Package Deployer' -ComponentName $name `
                    -Message "Package Deployer only deploys managed packages, but solution '$name' has deployUnmanaged set to `$true, so DEPLOY and BUILD validation fall back to script-based deployment." `
                    -Fix "In guided setup, open Configure solutions, edit this solution and turn off unmanaged package deployment; alternatively set deployUnmanaged = `$false in alm-config.psd1 or set usePackageDeployer = `$false." `
                    -ExtraProperties @{ Scope = "solutions/$name" }))
    }

    $requiresDataverse = Get-AlmDiagnosticPropertyValue -InputObject $application -PropertyName 'requiresDataverse'
    if ($solutions.Count -eq 0 -and ($requiresDataverse -isnot [bool] -or $requiresDataverse)) {
        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Package Deployer' -ComponentName 'solutions' `
                    -Message 'Package Deployer is enabled, but no solution is configured, so BUILD cannot create the package.' `
                    -Fix 'In guided setup, open Configure solutions and add the managed solution to deploy; alternatively add at least one solution under solutions in alm-config.psd1, or set usePackageDeployer = $false.' `
                    -ExtraProperties @{ Scope = 'solutions' }))
    }

    $pacCliVersion = Get-AlmDiagnosticPropertyValue -InputObject $application -PropertyName 'pacCliVersion'
    if ($pacCliVersion -is [string] -and $pacCliVersion.Trim() -ieq 'prerelease') {
        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Runtime dependency' -ComponentName 'pacCliVersion' `
                    -Message "Package Deployer uses pacCliVersion 'prerelease', but the Windows Power Platform CLI MSI launcher does not support prerelease versions." `
                    -Fix "In guided setup, open Advanced > Runtime dependencies and set PAC CLI to the latest stable release or an exact version; alternatively set pacCliVersion to '' or an exact version such as '2.17.1' in alm-config.psd1, or set usePackageDeployer = `$false." `
                    -ExtraProperties @{ Scope = 'pacCliVersion' }))
    }

    foreach ($selection in @(Get-AlmPackageDeployerRunnerSelection -Configuration $Context.Configuration)) {
        $container = Get-AlmDiagnosticPropertyValue -InputObject $selection.Effective -PropertyName 'container'
        if ($container -isnot [System.Collections.IDictionary]) { continue }
        $image = ([string](Get-AlmDiagnosticPropertyValue -InputObject $container -PropertyName 'image')).Trim()
        if ([string]::IsNullOrWhiteSpace($image)) { continue }
        $provider = [string]$selection.Provider
        $providerLabel = if ($provider -eq 'azDO') { 'Azure DevOps' } elseif ($provider -eq 'GitLab') { 'GitLab' } else { 'GitHub' }
        $scope = [string]$selection.Scope
        $basePath = [string]$selection.ProviderPath
        $settingPath = if ($selection.OverrideConfiguration.Contains('container')) { "$basePath.jobs.$scope.container.image" }
        elseif ($selection.DefaultConfiguration.Contains('container')) { "$basePath.default.container.image" }
        else { "$basePath.container.image" }
        $containerNote = if ($provider -eq 'GitHub') { ' GitHub-hosted Windows runners do not support job containers.' } elseif ($provider -eq 'GitLab') { ' GitLab job images replace the runner shell environment.' } else { '' }
        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Runner' -ComponentName $settingPath `
                    -Message "Package Deployer needs a Windows host, but the $providerLabel $scope runner uses job container '$image'.$containerNote" `
                    -Fix "In guided setup, open Advanced > Configure job runners and remove the container for BUILD and DEPLOY; alternatively remove $settingPath in alm-config.psd1, or verify the job container provides the required Windows tools on a supported self-hosted runner." `
                    -ExtraProperties @{ Scope = $settingPath; RunnerProvider = $provider; RunnerScope = $scope }))
    }

    return @($findings.ToArray())
}
function Get-AlmConfigurationWarningDocumentationUrl {
    <#
    .SYNOPSIS
        Returns the canonical documentation link for one warning ID.
    .DESCRIPTION
        Resolves the ALM4Dataverse documentation ref from an explicit Ref, the
        repository's shared source ref, or the active setup ref. It falls back to
        stable rather than a floating branch so links match the deployed version.
    #>
    param(
        [Parameter(Mandatory)][string]$Code,
        [Parameter()][AllowEmptyString()][string]$Ref = ''
    )

    $relativePath = switch ($Code) {
        'ALM-001' { 'warnings/alm-001-unmapped-solution-component.md' }
        'ALM-002' { 'warnings/alm-002-unsupported-configuration-setting.md' }
        'ALM-003' { 'warnings/alm-003-runtime-dependency-advisory.md' }
        'ALM-004' { 'warnings/alm-004-missing-dataverse-solution.md' }
        'ALM-005' { 'warnings/alm-005-managed-identity-setting-missing.md' }
        'ALM-006' { 'warnings/alm-006-managed-identity-assertion-failed.md' }
        'ALM-007' { 'warnings/alm-007-managed-identity-name-missing.md' }
        'ALM-008' { 'warnings/alm-008-managed-identity-shared-application-id.md' }
        'ALM-009' { 'warnings/alm-009-managed-identity-application-id-invalid.md' }
        'ALM-010' { 'warnings/alm-010-managed-identity-error-check-without-certificate.md' }
        'ALM-011' { 'warnings/alm-011-managed-identity-record-missing.md' }
        'ALM-012' { 'warnings/alm-012-managed-identity-component-unbound.md' }
        'ALM-013' { 'warnings/alm-013-managed-identity-assembly-binding.md' }
        'ALM-014' { 'warnings/alm-014-managed-identity-record-unconfigured.md' }
        'ALM-015' { 'warnings/alm-015-managed-identity-source-missing.md' }
        'ALM-016' { 'warnings/alm-016-managed-identity-environment-variable.md' }
        'ALM-017' { 'warnings/alm-017-cmr-source-metadata-missing.md' }
        'ALM-018' { 'warnings/alm-018-cmr-source-metadata-unreadable.md' }
        'ALM-019' { 'warnings/alm-019-cmr-configuration-file-missing.md' }
        'ALM-020' { 'warnings/alm-020-playwright-no-account-slots.md' }
        'ALM-021' { 'warnings/alm-021-playwright-no-environments.md' }
        'ALM-022' { 'warnings/alm-022-playwright-invalid-path.md' }
        'ALM-023' { 'warnings/alm-023-playwright-folder-missing.md' }
        'ALM-024' { 'warnings/alm-024-playwright-package-missing.md' }
        'ALM-025' { 'warnings/alm-025-playwright-no-stages.md' }
        'ALM-026' { 'warnings/alm-026-playwright-environment-account-value-missing.md' }
        'ALM-027' { 'warnings/alm-027-security-assignment-global-exclusion.md' }
        'ALM-028' { 'warnings/alm-028-security-assignment-system-managed-team.md' }
        'ALM-029' { 'warnings/alm-029-security-assignment-replace-mode.md' }
        'ALM-030' { 'warnings/alm-030-environment-values-current-branch.md' }
        'ALM-031' { 'warnings/alm-031-environment-values-publication-branch-mismatch.md' }
        'ALM-032' { 'warnings/alm-032-runtime-values-missing.md' }
        'ALM-033' { 'warnings/alm-033-runtime-values-not-assessed.md' }
        'ALM-034' { 'warnings/alm-034-branch-protection-requires-pull-requests.md' }
        'ALM-035' { 'warnings/alm-035-environment-identity-shared.md' }
        'ALM-036' { 'warnings/alm-036-environment-identity-client-secret.md' }
        'ALM-037' { 'warnings/alm-037-service-account-validation.md' }
        'ALM-038' { 'warnings/alm-038-federated-credential-setup.md' }
        'ALM-039' { 'warnings/alm-039-shared-dependency-defaults-unavailable.md' }
        'ALM-040' { 'warnings/alm-040-unmapped-javascript-web-resource.md' }
        'ALM-041' { 'warnings/alm-041-unmapped-html-web-resource.md' }
        'ALM-042' { 'warnings/alm-042-environment-variable-definition-metadata-missing.md' }
        'ALM-043' { 'warnings/alm-043-environment-variable-current-value-included.md' }
        'ALM-044' { 'warnings/alm-044-dataverse-dependent-settings-with-dataverse-disabled.md' }

        'ALM-100' { 'warnings/alm-100-static-analysis-npm-dependency-missing.md' }
        'ALM-101' { 'warnings/alm-101-static-analysis-npm-lint-script-missing.md' }
        'ALM-102' { 'warnings/alm-102-static-analysis-eslint-config-missing.md' }
        'ALM-103' { 'warnings/alm-103-static-analysis-eslint-preset-not-imported.md' }
        'ALM-104' { 'warnings/alm-104-static-analysis-invalid-package-json.md' }
        'ALM-105' { 'warnings/alm-105-static-analysis-dotnet-analyzer-package-missing.md' }
        'ALM-106' { 'warnings/alm-106-static-analysis-invalid-project-file.md' }
        'ALM-107' { 'warnings/alm-107-static-analysis-invalid-packages-config.md' }
        'ALM-108' { 'warnings/alm-108-static-analysis-dotnet-analyzers-disabled.md' }
        'ALM-109' { 'warnings/alm-109-static-analysis-dotnet-enable-analyzers-missing.md' }
        'ALM-110' { 'warnings/alm-110-static-analysis-dotnet-analysis-mode-insufficient.md' }
        'ALM-111' { 'warnings/alm-111-static-analysis-dotnet-analysis-mode-missing.md' }
        'ALM-112' { 'warnings/alm-112-static-analysis-dotnet-analysis-level-insufficient.md' }
        'ALM-113' { 'warnings/alm-113-static-analysis-legacy-analysis-level-missing.md' }
        'ALM-114' { 'warnings/alm-114-static-analysis-legacy-analyzer-package-missing.md' }
        'ALM-115' { 'warnings/alm-115-npm-project-tests-missing.md' }
        'ALM-116' { 'warnings/alm-116-dotnet-project-tests-missing.md' }
        'ALM-117' { 'warnings/alm-117-dependency-update-configuration-missing.md' }
        'ALM-118' { 'warnings/alm-118-package-deployer-runner.md' }
        'ALM-119' { 'warnings/alm-119-package-deployer-limitation.md' }
        default { '' }
    }
    $documentationRef = $Ref
    if ([string]::IsNullOrWhiteSpace($documentationRef)) {
        foreach ($variableName in @('Alm4DataverseDocumentationRef', 'ALM4DataverseRef')) {
            try {
                $candidateRef = [string](Get-Variable -Name $variableName -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                if (-not [string]::IsNullOrWhiteSpace($candidateRef)) {
                    $documentationRef = $candidateRef
                    break
                }
            }
            catch {
                continue
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($documentationRef)) {
        $environmentRef = [Environment]::GetEnvironmentVariable('ALM4DATAVERSE_DOCUMENTATION_REF')
        if (-not [string]::IsNullOrWhiteSpace($environmentRef)) { $documentationRef = $environmentRef }
    }
    if ([string]::IsNullOrWhiteSpace($documentationRef)) { $documentationRef = 'stable' }
    $encodedRef = (@($documentationRef.Trim().Split('/')) | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
    $targetPath = if ([string]::IsNullOrWhiteSpace($relativePath)) { 'docs/config/configuration-warnings.md' } else { "docs/config/$relativePath" }
    return "https://github.com/ALM4Dataverse/ALM4Dataverse/blob/$encodedRef/$targetPath"
}

function Get-AlmConfigurationOwnershipDefinition {
    <#
    .SYNOPSIS
        Returns the root alm-config.psd1 settings recognised by the runtime and setup.
    .DESCRIPTION
        Shared by setup ownership reporting and BUILD diagnostics so an unsupported
        setting warning cannot use a different key list from guided setup.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the ownership definitions as one collection.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    return [ordered]@{
        'provider'                         = 'Managed'
        'repository'                       = 'Managed'
        'ref'                              = 'Managed'
        'GitHubUseEnvironments'            = 'Managed'
        'GitHubDeploymentPromotionMode'    = 'Managed'
        'GitHubUseRepositoryVariablePrefix' = 'Managed'
        'GitHubUseImmutableWifSubject'     = 'Managed'
        'GitLabDeploymentPromotionMode'    = 'Managed'
        'GitLabUseProtectedEnvironments'   = 'Managed'
        'azDOUseAlm4DataverseExtension'    = 'Managed'
        'playwright'                       = 'Managed'
        'runner'                            = 'Managed'
        'environmentValueSources'          = 'Managed'
        'branches'                         = 'Managed'
        'solutions'                        = 'Managed'
        'modules'                          = 'Managed'
        'd365Apps'                         = 'Managed'
        'data'                             = 'Managed'
        'dataJobs'                         = 'Managed'
        'deploymentAssurance'              = 'Managed'
        'securityAssignments'              = 'Managed'
        'assets'                           = 'Managed'
        'classicPowerPagesSites'           = 'Managed'
        'hooks'                            = 'Managed'
        'organizationSettings'             = 'Managed'
        'postDeployOrganizationSettings'   = 'Managed'
        'orgDbOrgSettings'                 = 'Managed'
        'postDeployOrgDbOrgSettings'       = 'Managed'
        'powerPlatformSettings'            = 'Managed'
        'postDeployPowerPlatformSettings'  = 'Managed'
        'scriptDependencies'               = 'Managed'
        'nugetDependencies'                = 'Managed'
        'pacCliVersion'                    = 'Managed'
        'nodeVersion'                      = 'Managed'
        'cloud'                         = 'Managed'
        'requiresDataverse'               = 'Managed'
        'dataverseDependentModules'       = 'Preserved'
        'dataverseDependentPowerShellModules' = 'Preserved'
        'cmrApps'                          = 'Managed'
        'cmrCliVersion'                    = 'Managed'
        'cmrNodeVersion'                   = 'Managed'
        'azureCliVersion'                  = 'Managed'
        'bicepCliVersion'                  = 'Managed'
        'terraformCliVersion'              = 'Managed'
        'buildVersion'                     = 'Managed'
        'export'                           = 'Managed'
        'build'                            = 'Managed'
        'usePackageDeployer'             = 'Managed'
        'workarounds'                      = 'Managed'
        'sharepointpnp'                    = 'Managed'
        'fabric'                           = 'Managed'
        'fabricCliVersion'                 = 'Managed'
        'importTimeoutSeconds'             = 'Managed'
        'buildValidation'                  = 'Managed'
        'solutionCheck'                    = 'Managed'
        'warningSuppressions'              = 'Managed'
        'warningErrors'                    = 'Managed'
        # Static analysis checks are edited from Advanced setup while project ESLint
        # and MSBuild files remain owned by the application projects.
        'staticAnalysis'                   = 'Managed'
    }
}

function Get-AlmConfigurationHookStageName {
    <#
    .SYNOPSIS
        Returns the hook stages invoked by the runtime.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    return [string[]]@(
        'preBuild'
        'postBuild'
        'preExport'
        'preExportSolution'
        'parallelExportSolution'
        'postExportSolution'
        'postExport'
        'preDeploy'
        'preImport'
        'preSolutionImport'
        'postSolutionImport'
        'postImport'
        'dataMigrations'
        'postSolutionUpgrade'
        'afterUpgrade'
        'afterActivation'
        'afterPublish'
        'beforeData'
        'afterData'
        'afterSharePoint'
        'postDeploy'
        'postDeployVerification'
    )
}

function Get-AlmDiagnosticApplicationConfiguration {
    <#
    .SYNOPSIS
        Returns application-supplied configuration without bundled defaults.
    #>
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    if ($null -eq $Configuration) { return @{} }
    if ($Configuration.Contains('_main') -and $Configuration['_main'] -is [System.Collections.IDictionary]) {
        return $Configuration['_main']
    }
    return $Configuration
}

function Get-AlmRuntimeDependencyVersionError {
    <#
    .SYNOPSIS
        Validates one runtime dependency selector using the setup/installer contract.
    #>
    param([Parameter(Mandatory)][string]$Kind, [Parameter()][AllowNull()][AllowEmptyString()][string]$Value)

    $trimmed = if ($null -eq $Value) { '' } else { $Value.Trim() }
    switch ($Kind) {
        'PacCliVersion' {
            if ($trimmed -eq '' -or $trimmed -eq 'prerelease') { return $null }
            if ($trimmed -match '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?$') { return $null }
            return "PAC CLI version '$Value' is invalid."
        }
        'NodeVersion' {
            $normalized = $trimmed -replace '^[vV]', ''
            if ($normalized -match '^\d+$' -or $normalized -match '^\d+\.\d+\.\d+$') { return $null }
            return "Node.js version '$Value' is invalid."
        }
        { $_ -in @('AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion') } {
            if ($trimmed -match '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?$') { return $null }
            return "$Kind '$Value' is invalid."
        }
        'ScriptDependency' {
            if ($trimmed -eq '' -or $trimmed -eq 'prerelease') { return $null }
            if ($trimmed -match '^\d+(?:\.\d+){1,3}(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?$') { return $null }
            return "PowerShell module version '$Value' is invalid."
        }
        'NuGetDependency' {
            if ($trimmed -match '^\d+(?:\.\d+){1,3}(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?(?:\+[0-9A-Za-z][0-9A-Za-z\.-]*)?$') { return $null }
            return "NuGet package version '$Value' is invalid."
        }
    }
}

function ConvertTo-AlmRuntimeDependencyNumericVersion {
    # Returns the comparable numeric part, or $null for selectors and invalid values.
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    try { return [version](($Value.Trim() -split '-', 2)[0]) }
    catch { return $null }
}

function Get-AlmRuntimeDependencyWarningFinding {
    <#
    .SYNOPSIS
        Evaluates repository-decidable runtime dependency advisories.
    .DESCRIPTION
        Reads application overrides and shared defaults only. Invalid versions are
        build/installer errors handled elsewhere; this rule emits advisory findings for
        valid overrides, floating selectors and values missing from shared defaults.
    #>
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$ApplicationConfiguration,
        [Parameter(Mandatory)][System.Collections.IDictionary]$SharedDefaults
    )

    $documentationRef = if ($ApplicationConfiguration.Contains('ref') -and $null -ne $ApplicationConfiguration['ref']) { [string]$ApplicationConfiguration['ref'] } else { '' }
    $findings = [System.Collections.Generic.List[object]]::new()
    $add = {
        param([string]$Key, [string]$Message)
        $findings.Add([pscustomobject]@{
                Code              = 'ALM-003'
                Title             = 'Tool or package version differs from the shared default'
                Severity          = 'Warning'
                SolutionName      = ''
                ComponentKind     = 'Runtime dependency'
                ComponentName     = $Key
                Message           = $Message
                Fix               = "In guided setup, open Advanced > Runtime dependencies and reset this value to use the shared default, or update $Key in alm-config.psd1."
                Source            = 'Configuration'
                DocumentationUrl  = Get-AlmConfigurationWarningDocumentationUrl -Code 'ALM-003' -Ref $documentationRef
            })
    }

    foreach ($tool in @(
            @{ Key = 'pacCliVersion'; Kind = 'PacCliVersion'; Label = 'PAC CLI' }
            @{ Key = 'nodeVersion'; Kind = 'NodeVersion'; Label = 'Node.js' }
            @{ Key = 'azureCliVersion'; Kind = 'AzureCliVersion'; Label = 'Azure CLI' }
            @{ Key = 'bicepCliVersion'; Kind = 'BicepCliVersion'; Label = 'Bicep CLI' }
            @{ Key = 'terraformCliVersion'; Kind = 'TerraformCliVersion'; Label = 'Terraform CLI' }
        )) {
        $hasOverride = $ApplicationConfiguration.Contains($tool.Key) -and $null -ne $ApplicationConfiguration[$tool.Key]
        if ($hasOverride) {
            $value = [string]$ApplicationConfiguration[$tool.Key]
            if ($null -ne (Get-AlmRuntimeDependencyVersionError -Kind $tool.Kind -Value $value)) { continue }
            $defaultValue = if ($SharedDefaults.Contains($tool.Key)) { [string]$SharedDefaults[$tool.Key] } else { '' }
            if ($value.Trim() -ne $defaultValue.Trim()) {
                $overrideDisplay = if ([string]::IsNullOrWhiteSpace($value)) { "'' (latest stable)" } else { "'$value'" }
                $message = if ($tool.Kind -eq 'NodeVersion') {
                    "Node.js is set to $overrideDisplay, which differs from the shared default '$defaultValue'. Only BUILD and IMPORT install it when solutions use Code Apps, and the first job may download it when the tools cache misses."
                }
                elseif ($tool.Kind -eq 'PacCliVersion') {
                    "PAC CLI is set to $overrideDisplay, which differs from the shared default '$defaultValue'. BUILD records the installed version in scriptDependencies.lock.json, and jobs that install dependencies may download it when the tools cache misses."
                }
                else {
                    "$($tool.Label) is set to $overrideDisplay, which differs from the shared default '$defaultValue'. Every job that installs dependencies uses this version, and BUILD records the resolved version in scriptDependencies.lock.json."
                }
                & $add $tool.Key $message
            }
        }
        elseif (($tool.Kind -in @('PacCliVersion', 'NodeVersion')) -and (-not $SharedDefaults.Contains($tool.Key) -or [string]::IsNullOrWhiteSpace([string]$SharedDefaults[$tool.Key]))) {
            $message = if ($tool.Kind -eq 'NodeVersion') {
                'No Node.js version is set in the configuration or shared defaults. BUILD and IMPORT fail when a solution uses Code Apps, and UI tests that need Node.js cannot run.'
            }
            else {
                'No PAC CLI version is set in the configuration or shared defaults, so each job uses the latest stable release.'
            }
            & $add $tool.Key $message
        }
    }

    foreach ($mapEntry in @(
            @{ Key = 'scriptDependencies'; Kind = 'ScriptDependency'; Label = 'PowerShell module' }
            @{ Key = 'nugetDependencies'; Kind = 'NuGetDependency'; Label = 'NuGet package' }
        )) {
        if (-not $ApplicationConfiguration.Contains($mapEntry.Key) -or $ApplicationConfiguration[$mapEntry.Key] -isnot [System.Collections.IDictionary]) { continue }
        $defaults = if ($SharedDefaults.Contains($mapEntry.Key) -and $SharedDefaults[$mapEntry.Key] -is [System.Collections.IDictionary]) { $SharedDefaults[$mapEntry.Key] } else { @{} }
        foreach ($name in @($ApplicationConfiguration[$mapEntry.Key].Keys)) {
            $entryName = [string]$name
            $value = [string]$ApplicationConfiguration[$mapEntry.Key][$name]
            if ([string]::IsNullOrWhiteSpace($entryName)) { continue }
            if ($null -ne (Get-AlmRuntimeDependencyVersionError -Kind $mapEntry.Kind -Value $value)) { continue }
            if (-not $defaults.Contains($entryName)) {
                $message = if ($mapEntry.Kind -eq 'ScriptDependency') {
                    "PowerShell module '$entryName' is not in the shared defaults. Every job that installs dependencies downloads or installs it, and BUILD records the resolved version in scriptDependencies.lock.json."
                }
                else {
                    "NuGet package '$entryName' is not in the shared defaults. Every job downloads it unless the tools cache already has that exact version."
                }
                & $add $mapEntry.Key $message
                continue
            }
            $sharedValue = [string]$defaults[$entryName]
            if ($mapEntry.Kind -eq 'ScriptDependency' -and ($value.Trim() -eq '' -or $value.Trim() -eq 'prerelease' -or $null -eq (ConvertTo-AlmRuntimeDependencyNumericVersion -Value $value))) {
                $selectorDisplay = if ([string]::IsNullOrWhiteSpace($value)) { "''" } else { "'$($value.Trim())'" }
                & $add $mapEntry.Key "PowerShell module '$entryName' uses the floating version $selectorDisplay. The selected release must still meet the shared minimum '$sharedValue', and the exact version is recorded only when BUILD writes scriptDependencies.lock.json."
                continue
            }
            if ($value.Trim() -ne $sharedValue.Trim()) {
                $message = if ($mapEntry.Kind -eq 'ScriptDependency') {
                    "PowerShell module '$entryName' is set to '$value', which differs from the shared default '$sharedValue'. Every job that installs dependencies uses this version, and the tools cache is keyed by version."
                }
                else {
                    "NuGet package '$entryName' is set to '$value', which differs from the shared default '$sharedValue'. The first job with the new version downloads it because the tools cache is keyed by version."
                }
                & $add $mapEntry.Key $message
            }
        }
    }

    return @($findings.ToArray())
}

function ConvertTo-AlmWarningSuppressionEntry {
    <#
    .SYNOPSIS
        Validates and canonicalizes one configured warningSuppressions table entry.
    .OUTPUTS
        PSCustomObject with Entry (normalized or $null) and Issue (validation text or '').
    #>
    param([Parameter()][AllowNull()]$Entry)

    if ($Entry -isnot [System.Collections.IDictionary]) {
        return [pscustomobject]@{ Entry = $null; Issue = 'must be a hashtable and is ignored.' }
    }
    $rawId = ([string](Get-AlmDiagnosticPropertyValue -InputObject $Entry -PropertyName 'id')).Trim()
    $knownIds = @(Get-AlmConfigurationDiagnosticRuleDefinition | ForEach-Object { [string]$_.Code })
    $id = if ($rawId -eq '*') { '*' } else { @($knownIds | Where-Object { $_ -ieq $rawId } | Select-Object -First 1) }
    if (-not $id) {
        return [pscustomobject]@{ Entry = $null; Issue = "has invalid warning ID '$rawId'. Use a documented ALM-NNN ID or '*'." }
    }
    $reason = ([string](Get-AlmDiagnosticPropertyValue -InputObject $Entry -PropertyName 'reason')).Trim()
    if ([string]::IsNullOrWhiteSpace($reason)) {
        return [pscustomobject]@{ Entry = $null; Issue = 'requires a non-empty justification and is ignored.' }
    }
    $rawScope = ([string](Get-AlmDiagnosticPropertyValue -InputObject $Entry -PropertyName 'scope')).Trim()
    $scope = if ([string]::IsNullOrWhiteSpace($rawScope) -or $rawScope -eq '*' -or $rawScope -ieq 'global') { 'global' }
    elseif ($rawScope -match '^(?i:solutions/)([^/\\]+)$') {
        $solutionName = [string]$Matches[1]
        if ($solutionName -eq $solutionName.Trim() -and -not [string]::IsNullOrWhiteSpace($solutionName)) { "solutions/$solutionName" } else { '' }
    }
    else { '' }
    if ([string]::IsNullOrWhiteSpace($scope)) {
        return [pscustomobject]@{ Entry = $null; Issue = "has invalid scope '$rawScope'. Use global or solutions/<name>." }
    }
    return [pscustomobject]@{
        Entry = [pscustomobject]@{ Id = [string]$id; Scope = $scope; Reason = $reason }
        Issue = ''
    }
}

function Get-AlmWarningSuppression {
    <#
    .SYNOPSIS
        Returns valid warning suppressions from application configuration.
    .DESCRIPTION
        Each suppression requires a documented warning ID (or '*'), a scope and a
        non-blank reason. Invalid entries are ignored so a hand-edited file cannot
        silently hide a warning without a justification.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    $application = Get-AlmDiagnosticApplicationConfiguration -Configuration $Configuration
    if (-not $application.Contains('warningSuppressions') -or $null -eq $application['warningSuppressions']) { return @() }
    $raw = $application['warningSuppressions']
    if ($raw -is [string] -or $raw -isnot [System.Collections.IEnumerable] -or $raw -is [System.Collections.IDictionary]) { return @() }
    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @($raw)) {
        $validated = ConvertTo-AlmWarningSuppressionEntry -Entry $entry
        if ($null -ne $validated.Entry) { $entries.Add($validated.Entry) }
    }
    return @($entries.ToArray())
}

function Get-AlmWarningSuppressionIssue {
    <#
    .SYNOPSIS
        Returns configuration validation issues for warningSuppressions entries.
    .DESCRIPTION
        The root value must be an array. Invalid entries are ignored by setup and
        BUILD but are reported here as warnings so hand-edited mistakes stay visible.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    $application = Get-AlmDiagnosticApplicationConfiguration -Configuration $Configuration
    if (-not $application.Contains('warningSuppressions') -or $null -eq $application['warningSuppressions']) { return @() }
    $issues = [System.Collections.Generic.List[object]]::new()
    $raw = $application['warningSuppressions']
    if ($raw -is [string] -or $raw -isnot [System.Collections.IList]) {
        $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'warningSuppressions'; Message = 'warningSuppressions must be an array of hashtables.' })
        return @($issues.ToArray())
    }
    $index = 0
    foreach ($entry in @($raw)) {
        $entryIndex = $index
        $index++
        $validated = ConvertTo-AlmWarningSuppressionEntry -Entry $entry
        if (-not [string]::IsNullOrWhiteSpace([string]$validated.Issue)) {
            $issues.Add([pscustomobject]@{
                    Severity = 'warning'
                    Path     = "warningSuppressions[$entryIndex]"
                    Message  = "warningSuppressions[$entryIndex] $($validated.Issue)"
                })
        }
    }
    return @($issues.ToArray())
}

function Test-AlmWarningSuppressed {
    <#
    .SYNOPSIS
        Tests whether one finding is matched by a valid suppression entry.
    #>
    param(
        [Parameter(Mandatory)]$Finding,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    foreach ($suppression in @($Suppressions)) {
        if ($suppression.Id -ne '*' -and $suppression.Id -ne [string]$Finding.Code) { continue }
        if ($suppression.Scope -eq 'global') { return $suppression }
        $solutionName = [string]$Finding.SolutionName
        if ([string]::IsNullOrWhiteSpace($solutionName)) { continue }
        if ($suppression.Scope -ieq "solutions/$solutionName") { return $suppression }
    }
    return $null
}

function New-AlmConfigurationDiagnosticFinding {
    <#
    .SYNOPSIS
        Creates one warning finding with the shared catalogue metadata.
    .PARAMETER ExtraProperties
        Additional finding fields consumed by setup, such as IdentityName or Scope.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory finding object and changes no state.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]$Context,
        [Parameter()][AllowEmptyString()][string]$SolutionName = '',
        [Parameter(Mandatory)][string]$ComponentKind,
        [Parameter()][AllowEmptyString()][string]$ComponentName = '',
        [Parameter(Mandatory)][string]$Message,
        [Parameter(Mandatory)][string]$Fix,
        [Parameter()][AllowEmptyString()][string]$Source = 'Configuration',
        [Parameter()][AllowNull()][System.Collections.IDictionary]$ExtraProperties = $null
    )

    $documentationRef = ''
    if ($Context.Configuration -is [System.Collections.IDictionary]) {
        $applicationForRef = Get-AlmDiagnosticApplicationConfiguration -Configuration $Context.Configuration
        $documentationRef = [string](Get-AlmDiagnosticPropertyValue -InputObject $applicationForRef -PropertyName 'ref')
    }
    $finding = [pscustomobject]@{
        Code             = [string]$Context.Rule.Code
        Title            = [string]$Context.Rule.Title
        Severity         = 'Warning'
        SolutionName     = $SolutionName
        ComponentKind    = $ComponentKind
        ComponentName    = $ComponentName
        Message          = $Message
        Fix              = $Fix
        Source           = $Source
        DocumentationUrl = Get-AlmConfigurationWarningDocumentationUrl -Code ([string]$Context.Rule.Code) -Ref $documentationRef
    }
    if ($null -ne $ExtraProperties) {
        foreach ($propertyName in $ExtraProperties.Keys) {
            $finding | Add-Member -NotePropertyName ([string]$propertyName) -NotePropertyValue $ExtraProperties[$propertyName] -Force
        }
    }
    return $finding
}

function Get-AlmConfigurationDiagnosticRuleDefinition {
    <#
    .SYNOPSIS
        Returns the shared diagnostic rule catalog.
    .DESCRIPTION
        Each rule declares the facts it requires and evaluates them into findings.
        A missing fact marks the rule NotAssessed instead of producing a warning.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

    $rules = [System.Collections.Generic.List[object]]::new()
    $rules.AddRange([object[]]@(
        [pscustomobject]@{
            Code          = 'ALM-001'
            Title         = 'Solution component has no mapped source code'
            RequiredFacts = @('ComponentCandidates')
            Evaluate      = {
                param($Context)

                $findings = [System.Collections.Generic.List[object]]::new()
                $solutions = @(Get-AlmDiagnosticConfigurationSolution -Configuration $Context.Configuration)
                $candidates = @($Context.Facts['ComponentCandidates'] | Where-Object { $null -ne $_ })
                $statuses = @(Get-AlmComponentMappingStatus -Candidates $candidates -SolutionEntries $solutions -RepositoryRoot $Context.RepositoryRoot)
                foreach ($status in $statuses) {
                    if ($status.IsMapped) { continue }
                    $candidate = $status.Candidate
                    if ([bool](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'ProvidedInSolution')) { continue }
                    $kind = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Kind')
                    if ($kind -in @('JavaScript web resource', 'HTML web resource')) { continue }
                    if ([bool](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'ScriptWebResourceOnly')) { continue }
                    $solutionName = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'SolutionName')
                    $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'DisplayName')
                    if ([string]::IsNullOrWhiteSpace($name)) {
                        $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Name')
                    }
                    if ([string]::IsNullOrWhiteSpace($name)) { $name = 'unknown component' }

                    $message = switch ($kind) {
                        'Code App' { "Code App '$name' in solution '$solutionName' does not have source code mapped." }
                        'Code Site' { "Code Site '$name' in solution '$solutionName' does not have source code mapped." }
                        default { "$kind '$name' in solution '$solutionName' does not have source code mapped." }
                    }
                    $fix = switch ($kind) {
                        'Code App' { "In guided setup, open Configure plug-ins, Code Apps and web resources and add the Code App source project to the solution; alternatively add its path to the solution's codeApps in alm-config.psd1." }
                        'Code Site' { "In guided setup, open Configure plug-ins, Code Apps and web resources and add the Code Site source project to the solution; alternatively add its path to the solution's codeSites in alm-config.psd1." }
                        default { "In guided setup, open Configure plug-ins, Code Apps and web resources and map the component to its source; alternatively add a mappings entry in alm-config.psd1." }
                    }
                    $findings.Add([pscustomobject]@{
                            Code           = $Context.Rule.Code
                            Title          = $Context.Rule.Title
                            Severity       = 'Warning'
                            SolutionName   = $solutionName
                            ComponentKind  = $kind
                            ComponentName  = $name
                            Message        = $message
                            Fix            = $fix
                            Source         = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Source')
                            DocumentationUrl = Get-AlmConfigurationWarningDocumentationUrl -Code $Context.Rule.Code -Ref ([string](Get-AlmDiagnosticPropertyValue -InputObject (Get-AlmDiagnosticApplicationConfiguration -Configuration $Context.Configuration) -PropertyName 'ref'))
                        })
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-002'
            Title         = 'Configuration setting is not recognized'
            RequiredFacts = @()
            Evaluate      = {
                param($Context)

                $findings = [System.Collections.Generic.List[object]]::new()
                $application = Get-AlmDiagnosticApplicationConfiguration -Configuration $Context.Configuration
                $definitions = Get-AlmConfigurationOwnershipDefinition
                foreach ($key in @($application.Keys | Sort-Object)) {
                    $keyName = [string]$key
                    if ($keyName.StartsWith('_') -or $definitions.Contains($keyName)) { continue }
                    $findings.Add([pscustomobject]@{
                            Code             = $Context.Rule.Code
                            Title            = $Context.Rule.Title
                            Severity         = 'Warning'
                            SolutionName     = ''
                            ComponentKind    = 'Configuration'
                            ComponentName    = $keyName
                            Message          = "Configuration setting '$keyName' is not recognized, so it has no effect."
                            Fix              = "Correct or remove '$keyName' in alm-config.psd1. Guided setup preserves unrecognized settings unchanged."
                            Source           = 'Configuration'
                            DocumentationUrl = Get-AlmConfigurationWarningDocumentationUrl -Code $Context.Rule.Code -Ref ([string](Get-AlmDiagnosticPropertyValue -InputObject (Get-AlmDiagnosticApplicationConfiguration -Configuration $Context.Configuration) -PropertyName 'ref'))
                        })
                }
                if ($application.Contains('hooks') -and $application['hooks'] -is [System.Collections.IDictionary]) {
                    $knownStages = if ($null -ne $Context.Facts -and $Context.Facts.Contains('HookStages') -and $null -ne $Context.Facts['HookStages']) {
                        @($Context.Facts['HookStages'] | ForEach-Object { [string]$_ })
                    }
                    else {
                        @(Get-AlmConfigurationHookStageName)
                    }
                    foreach ($stage in @($application['hooks'].Keys | Sort-Object)) {
                        $stageName = [string]$stage
                        if ($stageName -in $knownStages) { continue }
                        $findings.Add([pscustomobject]@{
                                Code             = $Context.Rule.Code
                                Title            = $Context.Rule.Title
                                Severity         = 'Warning'
                                SolutionName     = ''
                                ComponentKind    = 'Hook stage'
                                ComponentName    = $stageName
                                Message          = "Hook stage 'hooks.$stageName' is not recognized, so it never runs."
                                Fix              = "Correct or remove hooks.$stageName in alm-config.psd1 so it matches a supported hook stage. Guided setup preserves unrecognized hook stages unchanged."
                                Source           = 'Configuration'
                                DocumentationUrl = Get-AlmConfigurationWarningDocumentationUrl -Code $Context.Rule.Code -Ref ([string](Get-AlmDiagnosticPropertyValue -InputObject (Get-AlmDiagnosticApplicationConfiguration -Configuration $Context.Configuration) -PropertyName 'ref'))
                            })
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-003'
            Title         = 'Tool or package version differs from the shared default'
            RequiredFacts = @('ApplicationConfiguration', 'SharedDefaults')
            Evaluate      = {
                param($Context)
                return @(Get-AlmRuntimeDependencyWarningFinding `
                        -ApplicationConfiguration $Context.Facts['ApplicationConfiguration'] `
                        -SharedDefaults $Context.Facts['SharedDefaults'])
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-004'
            Title         = 'No solution selected for Dataverse deployment'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $solutions = @(Get-AlmDiagnosticConfigurationSolution -Configuration $Context.Configuration)
                if ($solutions.Count -gt 0) { return @() }
                $requiresDataverse = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'requiresDataverse'
                if ($requiresDataverse -is [bool] -and -not $requiresDataverse) { return @() }
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context `
                        -ComponentKind 'Solution selection' `
                        -ComponentName 'solutions' `
                        -Message 'No solution is selected for Dataverse deployment, so BUILD has nothing to package or deploy.' `
                        -Fix 'In guided setup, open Configure solutions and add the solutions this repository deploys; alternatively edit solutions in alm-config.psd1, or set requiresDataverse = $false when this repository does not need Dataverse.')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-005'
            Title         = 'Solution managed identities are not configured'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentitySettingMissing'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    if ($null -eq $entry -or -not [bool]$entry.Source.Exists -or @($entry.Source.Records).Count -eq 0 -or [bool]$entry.HasSetting) { continue }
                    $recordNames = @($entry.Source.Records | ForEach-Object { [string]$_.Name } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                    $message = 'Solution ''{0}'' contains managed identity ''{1}'', but the solution has no managed identity configuration.' -f $entry.SolutionName, ($recordNames -join ''', ''')
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                -ComponentKind 'Managed identity' -ComponentName ($recordNames -join ', ') -Message $message `
                                -Fix 'In guided setup, open Configure solutions, edit this solution and add each exported managed identity; alternatively add a managedIdentities entry for each record in alm-config.psd1. Set managedIdentities = @() only when the solution should contain none.' `
                                -ExtraProperties @{ IdentityName = '' }))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-006'
            Title         = 'Managed identities in the solution are excluded by configuration'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentityAssertionFailed'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    if ($null -eq $entry -or -not [bool]$entry.Source.Exists -or @($entry.Source.Records).Count -eq 0) { continue }
                    if (-not [bool]$entry.HasSetting -or @($entry.Identities).Count -gt 0) { continue }
                    $recordNames = @($entry.Source.Records | ForEach-Object { [string]$_.Name } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                    $message = 'The configuration says the solution has no managed identities, but it contains ''{0}''.' -f ($recordNames -join ''', ''')
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                -ComponentKind 'Managed identity' -ComponentName ($recordNames -join ', ') -Message $message `
                                -Fix 'In guided setup, open Configure solutions, edit this solution and add a managed identities entry for each listed record; alternatively update managedIdentities in alm-config.psd1. Remove the stale managed identity record in DEV and export the solution again if it is no longer needed.' `
                                -ExtraProperties @{ IdentityName = '' }))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-007'
            Title         = 'Managed identity entry has no name'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentityNameMissing'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    foreach ($identity in @($entry.Identities)) {
                        $identityName = ([string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'name')).Trim()
                        if (-not [string]::IsNullOrWhiteSpace($identityName)) { continue }
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                    -ComponentKind 'Managed identity' -ComponentName 'unnamed identity' `
                                    -Message ('A managed identity entry for solution ''{0}'' has no name.' -f $entry.SolutionName) `
                                    -Fix 'In guided setup, open Configure solutions, edit this solution and give the managed identity entry the name of its record under solutions/<name>/managedidentities; alternatively set name in alm-config.psd1.' `
                                    -ExtraProperties @{ IdentityName = '' }))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-008'
            Title         = 'One managed identity is shared across environments'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentitySharedApplicationId'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    foreach ($identity in @($entry.Identities)) {
                        $identityName = ([string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'name')).Trim()
                        $identityLabel = if ([string]::IsNullOrWhiteSpace($identityName)) { 'unnamed identity' } else { $identityName }
                        $applicationId = [string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'applicationId')
                        $parsedGuid = [guid]::Empty
                        if (-not [guid]::TryParse($applicationId, [ref]$parsedGuid)) { continue }
                        $message = 'Managed identity ''{0}'' uses one fixed application ID, so every environment shares the same identity.' -f $identityLabel
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                    -ComponentKind 'Managed identity' -ComponentName $identityLabel -Message $message `
                                    -Fix 'In guided setup, open Configure solutions, edit this solution and replace applicationId with a single $(VARIABLE_NAME) placeholder; alternatively edit applicationId in alm-config.psd1. Set a different application ID for each environment.' `
                                    -ExtraProperties @{ IdentityName = $identityLabel }))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-009'
            Title         = 'Managed identity application ID is invalid'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentityApplicationIdInvalid'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    foreach ($identity in @($entry.Identities)) {
                        $identityName = ([string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'name')).Trim()
                        $identityLabel = if ([string]::IsNullOrWhiteSpace($identityName)) { 'unnamed identity' } else { $identityName }
                        $applicationId = [string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'applicationId')
                        $parsedGuid = [guid]::Empty
                        if ([guid]::TryParse($applicationId, [ref]$parsedGuid)) { continue }
                        if (Test-AlmDiagnosticManagedIdentityIdentifierShape -Value $applicationId) { continue }
                        $message = 'Managed identity ''{0}'' has an invalid application ID. Use a GUID or a single $(VARIABLE_NAME) placeholder.' -f $identityLabel
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                    -ComponentKind 'Managed identity' -ComponentName $identityLabel -Message $message `
                                    -Fix 'In guided setup, open Configure solutions, edit this solution and set applicationId to a GUID for one environment or a single $(VARIABLE_NAME) placeholder for per-environment values; alternatively edit applicationId in alm-config.psd1.' `
                                    -ExtraProperties @{ IdentityName = $identityLabel }))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-010'
            Title         = 'Managed identity credential check requires a certificate'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentityErrorCheckWithoutCertificate'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    foreach ($identity in @($entry.Identities)) {
                        $identityName = ([string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'name')).Trim()
                        $identityLabel = if ([string]::IsNullOrWhiteSpace($identityName)) { 'unnamed identity' } else { $identityName }
                        $checkMode = [string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'federatedCredentialCheck')
                        if ([string]::IsNullOrWhiteSpace($checkMode)) { $checkMode = 'warn' }
                        $certificatePath = [string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'certificatePath')
                        if ($checkMode -ne 'error' -or -not [string]::IsNullOrWhiteSpace($certificatePath)) { continue }
                        $message = 'Managed identity ''{0}'' will fail its federated credential check because no certificate is configured.' -f $identityLabel
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                    -ComponentKind 'Managed identity' -ComponentName $identityLabel -Message $message `
                                    -Fix 'In guided setup, open Configure solutions, edit this solution and add the public certificatePath, or change federatedCredentialCheck to warn or off; alternatively make the same change in alm-config.psd1.' `
                                    -ExtraProperties @{ IdentityName = $identityLabel }))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-011'
            Title         = 'Configured managed identity is not in the solution'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentityRecordMissing'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    if (-not [bool]$entry.Source.Exists) { continue }
                    foreach ($identity in @($entry.Identities)) {
                        $identityName = ([string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'name')).Trim()
                        if ([string]::IsNullOrWhiteSpace($identityName)) { continue }
                        if (@($entry.Source.Records | Where-Object { [string]$_.Name -ieq $identityName }).Count -gt 0) { continue }
                        $message = 'Managed identity ''{0}'' is not in the exported solution ''{1}''.' -f $identityName, $entry.SolutionName
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                    -ComponentKind 'Managed identity' -ComponentName $identityName -Message $message `
                                    -Fix 'In guided setup, open Configure solutions and correct the entry name if it is wrong; otherwise create the managed identity record in DEV, bind it to the intended component and export the solution again. Alternatively edit the entry name in alm-config.psd1.' `
                                    -ExtraProperties @{ IdentityName = $identityName }))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-012'
            Title         = 'Managed identity is not linked to its component'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentityComponentUnbound'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    if (-not [bool]$entry.Source.Exists) { continue }
                    foreach ($identity in @($entry.Identities)) {
                        $identityName = ([string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'name')).Trim()
                        if ([string]::IsNullOrWhiteSpace($identityName)) { continue }
                        $recordMatches = @($entry.Source.Records | Where-Object { [string]$_.Name -ieq $identityName })
                        if ($recordMatches.Count -eq 0) { continue }
                        $identityId = [string]$recordMatches[0].Id
                        $bound = @($entry.Source.Components | Where-Object { [string]$_.IdentityId -eq $identityId })
                        $component = Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'component'
                        $componentType = if ($component -is [System.Collections.IDictionary]) { [string](Get-AlmDiagnosticPropertyValue -InputObject $component -PropertyName 'type') } else { '' }
                        $componentName = if ($component -is [System.Collections.IDictionary]) { [string](Get-AlmDiagnosticPropertyValue -InputObject $component -PropertyName 'name') } else { '' }
                        $message = ''
                        if (-not [string]::IsNullOrWhiteSpace($componentType)) {
                            $componentMatches = @($bound | Where-Object {
                                    [string]$_.Type -ieq $componentType -and
                                    ([string]$_.Name -ieq $componentName -or [string]$_.SimpleName -ieq $componentName)
                                })
                            if ($componentMatches.Count -gt 0) { continue }
                            $message = 'Managed identity ''{0}'' is not linked to {1} ''{2}'' in the solution.' -f $identityName, $componentType, $componentName
                        }
                        elseif ($bound.Count -eq 0) {
                            $message = 'Managed identity ''{0}'' is not linked to any plug-in package or assembly in the solution.' -f $identityName
                        }
                        else { continue }
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                    -ComponentKind 'Managed identity' -ComponentName $identityName -Message $message `
                                    -Fix 'In guided setup, open Configure solutions and correct the component type or name if it is wrong; otherwise bind the managed identity to its plug-in package or assembly in DEV and export the solution again. Alternatively edit the component entry in alm-config.psd1.' `
                                    -ExtraProperties @{ IdentityName = $identityName }))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-013'
            Title         = 'Managed identity is also linked to a plug-in assembly'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentityAssemblyBinding'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    if (-not [bool]$entry.Source.Exists) { continue }
                    foreach ($identity in @($entry.Identities)) {
                        $component = Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'component'
                        if ($component -isnot [System.Collections.IDictionary]) { continue }
                        $componentType = [string](Get-AlmDiagnosticPropertyValue -InputObject $component -PropertyName 'type')
                        if ($componentType -ine 'PluginPackage') { continue }
                        $componentName = [string](Get-AlmDiagnosticPropertyValue -InputObject $component -PropertyName 'name')
                        $identityName = ([string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'name')).Trim()
                        if ([string]::IsNullOrWhiteSpace($identityName)) { continue }
                        $recordMatches = @($entry.Source.Records | Where-Object { [string]$_.Name -ieq $identityName })
                        if ($recordMatches.Count -eq 0) { continue }
                        $identityId = [string]$recordMatches[0].Id
                        $assemblyMatches = @($entry.Source.Components | Where-Object {
                                [string]$_.Type -ieq 'PluginAssembly' -and
                                [string]$_.SimpleName -ieq $componentName -and
                                [string]$_.IdentityId -eq $identityId
                            })
                        if ($assemblyMatches.Count -eq 0) { continue }
                        $message = 'Managed identity ''{0}'' is also linked to plug-in assembly ''{1}'', but the link does not carry from the plug-in package to the assembly.' -f $identityName, $componentName
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                    -ComponentKind 'Managed identity' -ComponentName $identityName -Message $message `
                                    -Fix 'In DEV, keep the managed identity link on the plug-in package, remove the unintended plug-in assembly link and export the solution again. No guided setup or alm-config.psd1 change is normally needed.' `
                                    -ExtraProperties @{ IdentityName = $identityName }))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-014'
            Title         = 'Solution managed identity has no configuration entry'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentityRecordUnconfigured'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    if (-not [bool]$entry.HasSetting -or @($entry.Identities).Count -eq 0) { continue }
                    $configuredNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                    foreach ($identity in @($entry.Identities)) {
                        $name = ([string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'name')).Trim()
                        if (-not [string]::IsNullOrWhiteSpace($name)) { [void]$configuredNames.Add($name) }
                    }
                    foreach ($record in @($entry.Source.Records)) {
                        $recordName = [string]$record.Name
                        if ([string]::IsNullOrWhiteSpace($recordName) -or $configuredNames.Contains($recordName)) { continue }
                        $message = 'Solution ''{0}'' contains managed identity ''{1}'', but no configuration entry describes it, so deployment would keep the development application ID.' -f $entry.SolutionName, $recordName
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                    -ComponentKind 'Managed identity' -ComponentName $recordName -Message $message `
                                    -Fix 'In guided setup, open Configure solutions, edit this solution and add a managed identities entry for this record, including its component and per-environment application ID; alternatively add it to managedIdentities in alm-config.psd1. If the record is stale, remove it from the solution in DEV and export again.' `
                                    -ExtraProperties @{ IdentityName = $recordName }))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-015'
            Title         = 'Managed identity solution source is missing'
            RequiredFacts = @('ManagedIdentityCatalog')
            SetupCode     = 'ManagedIdentitySourceMissing'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    if ([bool]$entry.Source.Exists -or -not [bool]$entry.HasSetting -or @($entry.Identities).Count -eq 0) { continue }
                    $message = 'The source folder for solution ''{0}'' is missing, so its managed identities cannot be checked or deployed.' -f $entry.SolutionName
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                -ComponentKind 'Managed identity' -ComponentName $entry.SolutionName -Message $message `
                                -Fix 'Export the solution from DEV so its source is committed under solutions/<name>. If the configuration entry is out of date, rename or remove it in guided setup (Configure solutions) or alm-config.psd1.' `
                                -ExtraProperties @{ IdentityName = '' }))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-016'
            Title         = 'Managed identity variable is not set for an environment'
            RequiredFacts = @('ManagedIdentityCatalog', 'ManagedIdentityEnvironmentNames')
            SetupCode     = 'ManagedIdentityEnvironmentVariable'
            LiveOnly      = $true
            LiveReason    = 'Whether GitHub, Azure DevOps or GitLab environment variables already contain the required managed identity values is not stored in the repository; setup lists the variables to provide but cannot verify those values offline.'
            Evaluate      = {
                param($Context)
                $environmentNames = @($Context.Facts['ManagedIdentityEnvironmentNames'] | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
                $targetText = if ($environmentNames.Count -gt 0) { $environmentNames -join ', ' } else { 'every deployment environment' }
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['ManagedIdentityCatalog'])) {
                    $requiredVariables = [ordered]@{}
                    foreach ($identity in @($entry.Identities)) {
                        $identityName = ([string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'name')).Trim()
                        $identityLabel = if ([string]::IsNullOrWhiteSpace($identityName)) { 'unnamed identity' } else { $identityName }
                        $applicationId = [string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'applicationId')
                        $tenantId = [string](Get-AlmDiagnosticPropertyValue -InputObject $identity -PropertyName 'tenantId')
                        $applicationVariable = Get-AlmDiagnosticPlaceholderName -Value $applicationId
                        if (-not [string]::IsNullOrWhiteSpace($applicationVariable)) {
                            if (-not $requiredVariables.Contains($applicationVariable)) { $requiredVariables[$applicationVariable] = [System.Collections.Generic.List[string]]::new() }
                            $requiredVariables[$applicationVariable].Add($identityLabel)
                        }
                        $tenantVariable = if ([string]::IsNullOrWhiteSpace($tenantId)) { 'AZURE_TENANT_ID' } else { Get-AlmDiagnosticPlaceholderName -Value $tenantId }
                        if (-not [string]::IsNullOrWhiteSpace($tenantVariable) -and $tenantVariable -ine 'AZURE_TENANT_ID') {
                            if (-not $requiredVariables.Contains($tenantVariable)) { $requiredVariables[$tenantVariable] = [System.Collections.Generic.List[string]]::new() }
                            $requiredVariables[$tenantVariable].Add($identityLabel)
                        }
                    }
                    foreach ($variableName in $requiredVariables.Keys) {
                        $identityLabels = @($requiredVariables[$variableName] | Select-Object -Unique)
                        $identityText = if ($identityLabels.Count -eq 1) {
                            'managed identity ''{0}''' -f $identityLabels[0]
                        }
                        else {
                            'managed identities {0}' -f (@($identityLabels | ForEach-Object { '''{0}''' -f $_ }) -join ', ')
                        }
                        $message = '{0} is required for {2} in {1} and must be set there.' -f $variableName, $targetText, $identityText
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $entry.SolutionName `
                                    -ComponentKind 'Managed identity' -ComponentName $variableName -Message $message `
                                    -Fix ('In guided setup, open Choose branches and environments and set {0} for each listed environment; alternatively set it in the configured environment value source or add it to the platform environment values.' -f $variableName) `
                                    -ExtraProperties @{ IdentityName = ($identityLabels -join ', ') }))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-017'
            Title         = 'Copilot Managed Runtime app source metadata is missing'
            RequiredFacts = @('CmrMetadata')
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($app in @($Context.Facts['CmrMetadata'])) {
                    if ($null -eq $app -or $app.MetadataState -ne 'Missing') { continue }
                    $message = 'Copilot Managed Runtime app ''{0}'' has no exported source metadata at ''{1}'', so its connection reference requirements cannot be checked.' -f $app.DisplayName, $app.MetadataRelativePath
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'CMR app' -ComponentName $app.AppKey -Message $message `
                                -Fix ('In guided setup, open Configure Copilot Managed Runtime apps and confirm the app entry; export the app from DEV so cmr-apps/<key>/ms.config.json is committed, or remove the stale entry in guided setup or cmrApps in alm-config.psd1. Expected path: {0}' -f $app.MetadataRelativePath) -Source 'Repository'))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-018'
            Title         = 'Copilot Managed Runtime app source metadata cannot be read'
            RequiredFacts = @('CmrMetadata')
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($app in @($Context.Facts['CmrMetadata'])) {
                    if ($null -eq $app -or $app.MetadataState -ne 'Unreadable') { continue }
                    $message = 'Source metadata for Copilot Managed Runtime app ''{0}'' at ''{1}'' could not be read, so its connection reference requirements cannot be checked.' -f $app.DisplayName, $app.MetadataRelativePath
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'CMR app' -ComponentName $app.AppKey -Message $message `
                                -Fix ('Re-export the app from DEV so {0} is valid JSON, or repair the checked-in file. In guided setup, use Configure Copilot Managed Runtime apps to confirm or remove the app entry; alternatively edit cmrApps in alm-config.psd1.' -f $app.MetadataRelativePath) -Source 'Repository'))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-019'
            Title         = 'Copilot Managed Runtime app configuration file is missing'
            RequiredFacts = @('CmrMetadata')
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($app in @($Context.Facts['CmrMetadata'])) {
                    if ($null -eq $app) { continue }
                    foreach ($relativePath in @($app.MissingConfigurationFiles)) {
                        $message = 'Copilot Managed Runtime app ''{0}'' lists configuration file ''{1}'', but cmr-apps/{2}/{1} does not exist.' -f $app.DisplayName, $relativePath, $app.AppKey
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'CMR app' -ComponentName $app.AppKey -Message $message `
                                    -Fix ('In guided setup, open Configure Copilot Managed Runtime apps and correct or remove the configuration file entry; alternatively edit configurationFiles in alm-config.psd1. Export the app from DEV or add the missing file at cmr-apps/{0}/{1}.' -f $app.AppKey, $relativePath) -Source 'Repository'))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-020'
            Title         = 'UI tests have no test account slots'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $raw = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'playwright'
                if ($null -eq $raw) { return @() }
                $settings = Get-AlmPlaywrightDiagnosticConfiguration -Configuration $raw
                if (-not $settings.Enabled -or @($settings.Accounts).Count -gt 0) { return @() }
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Playwright UI tests' -ComponentName 'accounts' `
                        -Message 'UI tests are enabled but no test account slots are configured, so the tests cannot sign in.' `
                        -Fix 'In guided setup, open Configure UI tests and add at least one account slot with its environment values; alternatively add playwright.accounts in alm-config.psd1, or set playwright.enabled to $false.')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-021'
            Title         = 'UI tests have no selected environments'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $raw = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'playwright'
                if ($null -eq $raw) { return @() }
                $settings = Get-AlmPlaywrightDiagnosticConfiguration -Configuration $raw
                if (-not $settings.Enabled -or $settings.EnvironmentMode -ne 'OptIn' -or @($settings.Environments).Count -gt 0) { return @() }
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Playwright UI tests' -ComponentName 'environments' `
                        -Message 'UI tests are enabled, but no environments are selected to run them.' `
                        -Fix 'In guided setup, open Configure UI tests and select at least one environment or choose All; alternatively set playwright.environments or environmentMode in alm-config.psd1, or disable UI tests.')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-022'
            Title         = 'UI test folder path is invalid'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $raw = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'playwright'
                if ($null -eq $raw) { return @() }
                $settings = Get-AlmPlaywrightDiagnosticConfiguration -Configuration $raw
                if (-not $settings.Enabled) { return @() }
                $path = [string]$settings.Path
                $unsafe = [System.IO.Path]::IsPathRooted($path) -or @($path.Split('/') | Where-Object { $_ -in @('.', '..') }).Count -gt 0
                if (-not $unsafe) { return @() }
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Playwright UI tests' -ComponentName 'path' `
                        -Message ('The UI test folder path ''{0}'' must be a relative path inside the repository.' -f $path) `
                        -Fix 'In guided setup, open Configure UI tests and set the test folder to a repository-relative folder such as tests/playwright; alternatively edit playwright.path in alm-config.psd1.')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-023'
            Title         = 'UI test folder does not exist'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $raw = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'playwright'
                if ($null -eq $raw) { return @() }
                $settings = Get-AlmPlaywrightDiagnosticConfiguration -Configuration $raw
                if (-not $settings.Enabled) { return @() }
                $path = [string]$settings.Path
                if ([System.IO.Path]::IsPathRooted($path) -or @($path.Split('/') | Where-Object { $_ -in @('.', '..') }).Count -gt 0) { return @() }
                $repositoryRoot = if ($Context.Facts.Contains('PlaywrightRepositoryRoot')) { [string]$Context.Facts['PlaywrightRepositoryRoot'] } else { [string]$Context.RepositoryRoot }
                if ([string]::IsNullOrWhiteSpace($repositoryRoot)) { return @() }
                $testPath = Join-Path $repositoryRoot ($path -replace '/', [System.IO.Path]::DirectorySeparatorChar)
                if (Test-Path -LiteralPath $testPath -PathType Container) { return @() }
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Playwright UI tests' -ComponentName 'path' `
                        -Message ('The UI test folder ''{0}'' does not exist in the repository.' -f $path) `
                        -Fix 'In guided setup, open Configure UI tests and choose Scaffold Playwright project to create a starter, or set the folder to an existing project; alternatively edit playwright.path in alm-config.psd1.' -Source 'Repository')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-024'
            Title         = 'UI test project has no package.json'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $raw = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'playwright'
                if ($null -eq $raw) { return @() }
                $settings = Get-AlmPlaywrightDiagnosticConfiguration -Configuration $raw
                if (-not $settings.Enabled) { return @() }
                $path = [string]$settings.Path
                if ([System.IO.Path]::IsPathRooted($path) -or @($path.Split('/') | Where-Object { $_ -in @('.', '..') }).Count -gt 0) { return @() }
                $repositoryRoot = if ($Context.Facts.Contains('PlaywrightRepositoryRoot')) { [string]$Context.Facts['PlaywrightRepositoryRoot'] } else { [string]$Context.RepositoryRoot }
                if ([string]::IsNullOrWhiteSpace($repositoryRoot)) { return @() }
                $testPath = Join-Path $repositoryRoot ($path -replace '/', [System.IO.Path]::DirectorySeparatorChar)
                if (-not (Test-Path -LiteralPath $testPath -PathType Container) -or (Test-Path -LiteralPath (Join-Path $testPath 'package.json') -PathType Leaf)) { return @() }
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Playwright UI tests' -ComponentName 'package.json' `
                        -Message ('The UI test folder ''{0}'' has no package.json.' -f $path) `
                        -Fix 'In guided setup, open Configure UI tests and choose Scaffold Playwright project, or add package.json to the configured folder; alternatively edit playwright.path in alm-config.psd1.' -Source 'Repository')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-025'
            Title         = 'UI tests have no stages selected'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $raw = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'playwright'
                if ($null -eq $raw) { return @() }
                $settings = Get-AlmPlaywrightDiagnosticConfiguration -Configuration $raw
                if (-not $settings.Enabled -or @($settings.RunOn).Count -gt 0) { return @() }
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Playwright UI tests' -ComponentName 'runOn' `
                        -Message 'UI tests are enabled, but no run stages are selected. The runtime falls back to preExport and preDeploy, which do not test the newly imported version.' `
                        -Fix 'In guided setup, open Configure UI tests and select at least one stage (preExport, preDeploy or postDeploy); alternatively edit playwright.runOn in alm-config.psd1, or disable UI tests.')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-026'
            Title         = 'UI test environment is missing account values'
            RequiredFacts = @('ApplicationConfiguration', 'PlaywrightEnvironmentAccountState')
            LiveOnly      = $true
            LiveReason    = 'UI test account values and secrets are stored in GitHub environments, Azure DevOps variable groups or GitLab environment-scoped project variables, not in the repository; whether each environment already has them cannot be decided offline.'
            Evaluate      = {
                param($Context)
                $raw = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'playwright'
                if ($null -eq $raw) { return @() }
                $settings = Get-AlmPlaywrightDiagnosticConfiguration -Configuration $raw
                if (-not $settings.Enabled -or @($settings.Accounts).Count -eq 0) { return @() }
                $requiredKinds = if ($settings.Authentication -eq 'Certificate') { @('username', 'certificate') } else { @('username', 'password') }
                $suffixByKind = @{ username = 'USERNAME'; password = 'PASSWORD'; certificate = 'CERTIFICATE' }
                $state = $Context.Facts['PlaywrightEnvironmentAccountState']
                $findings = [System.Collections.Generic.List[object]]::new()
                if ($state -isnot [System.Collections.IDictionary]) { return @() }
                foreach ($targetName in @($state.Keys)) {
                    $environmentName = [string]$targetName
                    if ([string]::IsNullOrWhiteSpace($environmentName)) { continue }
                    $selected = if ($settings.EnvironmentMode -eq 'All') {
                        @($settings.ExcludedEnvironments | Where-Object { $_ -ieq $environmentName }).Count -eq 0
                    }
                    else { @($settings.Environments | Where-Object { $_ -ieq $environmentName }).Count -gt 0 }
                    if (-not $selected) { continue }
                    $configuredNames = @($state[$targetName] | ForEach-Object { [string]$_ })
                    foreach ($account in @($settings.Accounts)) {
                        foreach ($kind in $requiredKinds) {
                            $runtimeName = 'ALM_TEST_{0}_{1}' -f $account.ToUpperInvariant(), $suffixByKind[$kind]
                            if (@($configuredNames | Where-Object { $_ -ieq $runtimeName }).Count -gt 0) { continue }
                            $message = 'The UI test environment ''{0}'' is missing the {1} value for account slot ''{2}''.' -f $environmentName, $kind, $account
                            $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Playwright UI tests' -ComponentName $runtimeName -Message $message `
                                        -Fix ('In guided setup, open Configure UI tests or Choose branches and environments and set {0} for environment {1}; alternatively set it in the environment value source or edit playwright in alm-config.psd1.' -f $runtimeName, $environmentName) `
                                        -Source 'Environment' -ExtraProperties @{ EnvironmentName = $environmentName }))
                        }
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-027'
            Title         = 'Security assignments apply to no environments'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $assignments = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'securityAssignments'
                if ($assignments -isnot [System.Collections.IDictionary]) { return @() }
                $excludeValue = Get-AlmDiagnosticPropertyValue -InputObject $assignments -PropertyName 'excludeEnvironments'
                if ($null -eq $excludeValue) { return @() }
                $exclude = @($excludeValue | ForEach-Object { [string]$_ })
                if (@($exclude | Where-Object { $_ -eq '*' }).Count -eq 0) { return @() }
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Security assignments' -ComponentName 'excludeEnvironments' `
                        -Message 'Security assignments are excluded for every environment, so no security assignment rule will run.' `
                        -Fix 'In guided setup, open Advanced > Security assignments and remove the * exclusion or narrow it to the environments that should be skipped; alternatively edit securityAssignments.excludeEnvironments in alm-config.psd1.' `
                        -ExtraProperties @{ Scope = 'Excluded environments' })
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-028'
            Title         = 'Security assignment targets a system team'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $assignments = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'securityAssignments'
                if ($assignments -isnot [System.Collections.IDictionary]) { return @() }
                $findings = [System.Collections.Generic.List[object]]::new()
                $checkPrincipal = {
                    param($rule, [string]$scope)
                    if ($rule -isnot [System.Collections.IDictionary]) { return }
                    $principal = Get-AlmDiagnosticPropertyValue -InputObject $rule -PropertyName 'principal'
                    if ($principal -isnot [System.Collections.IDictionary]) { return }
                    $type = [string](Get-AlmDiagnosticPropertyValue -InputObject $principal -PropertyName 'type')
                    $systemManaged = [bool](Get-AlmDiagnosticPropertyValue -InputObject $principal -PropertyName 'systemManaged')
                    if ($type -ne 'Team' -or -not $systemManaged) { return }
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Security assignments' -ComponentName $scope `
                                -Message 'A security assignment targets a system-managed team, so it affects every user in that team''s business unit.' `
                                -Fix 'In guided setup, open Advanced > Security assignments and choose a regular owner team or an Entra ID group team unless every user in the business unit should receive the assignment; alternatively edit the principal in securityAssignments in alm-config.psd1.' `
                                -ExtraProperties @{ Scope = $scope }))
                }
                foreach ($collectionName in @('securityRoles', 'columnSecurityProfiles', 'teamMemberships')) {
                    $collection = Get-AlmDiagnosticPropertyValue -InputObject $assignments -PropertyName $collectionName
                    if ($null -eq $collection -or $collection -is [string]) { continue }
                    $rules = if ($collection -is [System.Collections.IDictionary]) { @($collection) } else { @($collection) }
                    $index = 0
                    foreach ($rule in $rules) {
                        & $checkPrincipal $rule ("$collectionName[$index].principal")
                        $index++
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-029'
            Title         = 'Security assignment removes other roles'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $assignments = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'securityAssignments'
                if ($assignments -isnot [System.Collections.IDictionary]) { return @() }
                $rules = Get-AlmDiagnosticPropertyValue -InputObject $assignments -PropertyName 'securityRoles'
                if ($null -eq $rules -or $rules -is [string]) { return @() }
                $ruleItems = if ($rules -is [System.Collections.IDictionary]) { @($rules) } else { @($rules) }
                $findings = [System.Collections.Generic.List[object]]::new()
                $index = 0
                foreach ($rule in $ruleItems) {
                    if ($rule -is [System.Collections.IDictionary]) {
                        $mode = [string](Get-AlmDiagnosticPropertyValue -InputObject $rule -PropertyName 'mode')
                        if ([string]::IsNullOrWhiteSpace($mode)) { $mode = 'Add' }
                        if ($mode -eq 'Replace') {
                            $scope = "securityRoles[$index]"
                            $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Security assignments' -ComponentName $scope `
                                        -Message 'A Replace security role rule removes every other direct role for this principal in the selected business unit, including Basic User unless it is listed.' `
                                        -Fix 'In guided setup, open Advanced > Security assignments, edit this rule and include every role that must remain, or change the mode to Add; alternatively edit mode and roles in securityAssignments in alm-config.psd1.' `
                                        -ExtraProperties @{ Scope = $scope }))
                        }
                    }
                    $index++
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-030'
            Title         = 'Environment values file points at the current branch'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                $sources = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['ApplicationConfiguration'] -PropertyName 'environmentValueSources'
                if ($sources -isnot [System.Collections.IDictionary]) { return @() }
                $findings = [System.Collections.Generic.List[object]]::new()
                $globalVariables = Get-AlmDiagnosticPropertyValue -InputObject $sources -PropertyName 'variables'
                if ($globalVariables -is [System.Collections.IDictionary]) {
                    $mode = [string](Get-AlmDiagnosticPropertyValue -InputObject $globalVariables -PropertyName 'mode')
                    if ([string]::IsNullOrWhiteSpace($mode)) { $mode = 'provider' }
                    $branch = ''
                    $file = Get-AlmDiagnosticPropertyValue -InputObject $globalVariables -PropertyName 'file'
                    if ($file -is [System.Collections.IDictionary]) { $branch = [string](Get-AlmDiagnosticPropertyValue -InputObject $file -PropertyName 'branch') }
                    if ($mode -eq 'repository' -and [string]::IsNullOrWhiteSpace($branch)) {
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Environment values' -ComponentName 'variables' `
                                    -Message 'The variables file uses the current branch. A value change on that branch can invalidate artifact versions and labels.' `
                                    -Fix 'In guided setup, open Advanced > Configure environment value sources, edit the variables source and choose a branch separate from the artifact branches; alternatively set environmentValueSources.variables.file.branch in alm-config.psd1.' `
                                    -ExtraProperties @{ Scope = 'environmentValueSources.variables' }))
                    }
                }
                $environments = Get-AlmDiagnosticPropertyValue -InputObject $sources -PropertyName 'environments'
                if ($environments -is [System.Collections.IDictionary]) {
                    foreach ($environmentName in @($environments.Keys)) {
                        $override = $environments[$environmentName]
                        if ($override -isnot [System.Collections.IDictionary]) { continue }
                        $overrideVariables = Get-AlmDiagnosticPropertyValue -InputObject $override -PropertyName 'variables'
                        if ($overrideVariables -isnot [System.Collections.IDictionary]) { continue }
                        $mode = [string](Get-AlmDiagnosticPropertyValue -InputObject $overrideVariables -PropertyName 'mode')
                        if ([string]::IsNullOrWhiteSpace($mode)) {
                            $mode = if ($globalVariables -is [System.Collections.IDictionary]) { [string](Get-AlmDiagnosticPropertyValue -InputObject $globalVariables -PropertyName 'mode') } else { '' }
                            if ([string]::IsNullOrWhiteSpace($mode)) { $mode = 'provider' }
                        }
                        $branch = ''
                        $branchSpecified = $false
                        $file = Get-AlmDiagnosticPropertyValue -InputObject $overrideVariables -PropertyName 'file'
                        if ($file -is [System.Collections.IDictionary]) {
                            foreach ($fileKey in @($file.Keys)) {
                                if ([string]$fileKey -ieq 'branch' -and $null -ne $file[$fileKey]) {
                                    $branchSpecified = $true
                                    $branch = [string]$file[$fileKey]
                                    break
                                }
                            }
                        }
                        if (-not $branchSpecified) {
                            $globalFile = if ($globalVariables -is [System.Collections.IDictionary]) { Get-AlmDiagnosticPropertyValue -InputObject $globalVariables -PropertyName 'file' } else { $null }
                            if ($globalFile -is [System.Collections.IDictionary]) { $branch = [string](Get-AlmDiagnosticPropertyValue -InputObject $globalFile -PropertyName 'branch') }
                        }
                        if ($mode -ne 'repository' -or -not [string]::IsNullOrWhiteSpace($branch)) { continue }
                        $scope = "environmentValueSources.environments.$environmentName.variables"
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Environment values' -ComponentName ([string]$environmentName) `
                                    -Message ('The variables file for environment ''{0}'' uses the current branch. A value change on that branch can invalidate artifact versions and labels.' -f $environmentName) `
                                    -Fix ('In guided setup, open Advanced > Configure environment value sources and give this environment a variables branch separate from the artifact branches; alternatively set environmentValueSources.environments.{0}.variables.file.branch in alm-config.psd1.' -f $environmentName) `
                                    -ExtraProperties @{ Scope = $scope; EnvironmentName = [string]$environmentName }))
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-031'
            Title         = 'Environment values file is on a different branch than publication'
            RequiredFacts = @('EnvironmentValuePublicationBranchState')
            LiveOnly      = $true
            LiveReason    = 'The target publication branch and pull request target come from the live setup publication context, not from repository configuration files.'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($entry in @($Context.Facts['EnvironmentValuePublicationBranchState'])) {
                    if ($null -eq $entry) { continue }
                    $path = [string](Get-AlmDiagnosticPropertyValue -InputObject $entry -PropertyName 'Path')
                    $environmentName = [string](Get-AlmDiagnosticPropertyValue -InputObject $entry -PropertyName 'EnvironmentName')
                    $branch = [string](Get-AlmDiagnosticPropertyValue -InputObject $entry -PropertyName 'Branch')
                    $publishBranch = [string](Get-AlmDiagnosticPropertyValue -InputObject $entry -PropertyName 'PublishBranch')
                    if ([string]::IsNullOrWhiteSpace($branch) -or [string]::IsNullOrWhiteSpace($publishBranch) -or $branch -ieq $publishBranch) { continue }
                    $message = 'The variables file ''{0}'' for environment ''{1}'' is on branch ''{2}'', not the branch setup published to (''{3}''), so setup left it unchanged.' -f $path, $environmentName, $branch, $publishBranch
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Environment values' -ComponentName $path -Message $message `
                                -Fix ('In guided setup, open Advanced > Configure environment value sources and point this environment to the publication branch, or update the variables file on branch ''{0}'' separately; alternatively edit environmentValueSources.environments.{1}.variables.file.branch in alm-config.psd1.' -f $branch, $environmentName) `
                                -Source 'Environment' -ExtraProperties @{ EnvironmentName = $environmentName; Scope = "environmentValueSources.environments.$environmentName.variables" }))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-032'
            Title         = 'Required environment value is missing'
            RequiredFacts = @('RuntimeValueRequirementState')
            LiveOnly      = $true
            LiveReason    = 'GitHub, Azure DevOps and GitLab environment variables, connection reference values and secrets live in platform storage and are not present in the repository, so their presence can only be checked with a live connection.'
            Evaluate      = {
                param($Context)
                $state = $Context.Facts['RuntimeValueRequirementState']
                if ($null -eq $state) { return @() }
                $requirements = @(Get-AlmDiagnosticPropertyValue -InputObject $state -PropertyName 'Requirements')
                $environments = @(Get-AlmDiagnosticPropertyValue -InputObject $state -PropertyName 'Environments')
                $missingByEnvironment = [ordered]@{}
                foreach ($environment in $environments) {
                    if ($null -eq $environment) { continue }
                    $environmentName = [string](Get-AlmDiagnosticPropertyValue -InputObject $environment -PropertyName 'Name')
                    if ([string]::IsNullOrWhiteSpace($environmentName) -or $missingByEnvironment.Contains($environmentName)) { continue }
                    $configuredNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                    foreach ($configuredName in @(Get-AlmDiagnosticPropertyValue -InputObject $environment -PropertyName 'ConfiguredRuntimeNames')) {
                        if (-not [string]::IsNullOrWhiteSpace([string]$configuredName)) { [void]$configuredNames.Add([string]$configuredName) }
                    }
                    $missingNames = [System.Collections.Generic.List[string]]::new()
                    foreach ($requirement in $requirements) {
                        if ($null -eq $requirement -or [bool](Get-AlmDiagnosticPropertyValue -InputObject $requirement -PropertyName 'HasDefaultValue')) { continue }
                        $runtimeName = [string](Get-AlmDiagnosticPropertyValue -InputObject $requirement -PropertyName 'RuntimeName')
                        if ([string]::IsNullOrWhiteSpace($runtimeName) -or $configuredNames.Contains($runtimeName)) { continue }
                        $missingNames.Add($runtimeName)
                    }
                    if ($missingNames.Count -gt 0) { $missingByEnvironment[$environmentName] = @($missingNames.ToArray()) }
                }
                if ($missingByEnvironment.Count -eq 0) { return @() }
                $summaries = @(
                    foreach ($entry in $missingByEnvironment.GetEnumerator() | Sort-Object Key) {
                        '{0}: {1}' -f $entry.Key, ($entry.Value -join ', ')
                    }
                )
                $message = 'Required environment values are missing: {0}.' -f ($summaries -join '; ')
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Environment value' -ComponentName 'Runtime values' `
                        -Message $message -Fix 'In guided setup, open Choose branches and environments and select each environment''s values item to add the missing values; alternatively set them in the configured environment value source.' -Source 'Environment')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-033'
            Title         = 'Environment values could not be checked'
            RequiredFacts = @('RuntimeValueAssessmentFailure')
            LiveOnly      = $true
            LiveReason    = 'Runtime value requirements come from solution components discovered in the DEV Dataverse environment; assessing them requires a live Dataverse connection and DEV environment.'
            Evaluate      = {
                param($Context)
                $message = [string]$Context.Facts['RuntimeValueAssessmentFailure']
                if ([string]::IsNullOrWhiteSpace($message)) { return @() }
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Environment value' -ComponentName 'Runtime values' `
                        -Message $message -Fix 'In guided setup, open Choose branches and environments, confirm a working DEV environment is configured and your account can read its solutions, then review the environment values again.' -Source 'Environment')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-034'
            Title         = 'Branch protection blocks direct updates'
            RequiredFacts = @('BranchProtectionState')
            LiveOnly      = $true
            LiveReason    = 'Whether the repository default branch requires pull requests is a GitHub branch protection or ruleset setting, Azure DevOps branch policy or GitLab protected branch setting read through the live platform API, not a repository file.'
            Evaluate      = {
                param($Context)
                $state = $Context.Facts['BranchProtectionState']
                if ($null -eq $state) { return @() }
                $pullRequestsRequired = Get-AlmDiagnosticPropertyValue -InputObject $state -PropertyName 'PullRequestsRequired'
                if ($pullRequestsRequired -ne $true) { return @() }
                $defaultBranch = [string](Get-AlmDiagnosticPropertyValue -InputObject $state -PropertyName 'DefaultBranch')
                $states = @(Get-AlmDiagnosticPropertyValue -InputObject $state -PropertyName 'BranchStates' | Where-Object { $null -ne $_ })
                $findings = [System.Collections.Generic.List[object]]::new()
                # BranchStates are configured branch mappings, so a single mapped branch only
                # means the default branch is the sole managed branch when that branch is the
                # default. A develop-only layout leaves the protected default branch unmanaged.
                $onlyManagedBranch = if ($states.Count -eq 1) { [string](Get-AlmDiagnosticPropertyValue -InputObject $states[0] -PropertyName 'BranchName') } else { '' }
                if (-not [string]::IsNullOrWhiteSpace($defaultBranch) -and $onlyManagedBranch -ieq $defaultBranch) {
                    $message = 'Branch ''{0}'' requires pull requests, but setup only manages that branch. Exports and deployments commit directly to it and will be blocked.' -f $defaultBranch
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Branch configuration' -ComponentName $defaultBranch `
                                -Message $message -Fix ('In guided setup, open Choose branches and environments and add a second branch such as develop for DEV and deployments while keeping {0} for releases; alternatively edit branches in alm-config.psd1.' -f $defaultBranch) -Source 'Environment'))
                }
                $defaultState = $states | Where-Object { [string](Get-AlmDiagnosticPropertyValue -InputObject $_ -PropertyName 'BranchName') -ieq $defaultBranch } | Select-Object -First 1
                if ($null -ne $defaultState -and [bool](Get-AlmDiagnosticPropertyValue -InputObject $defaultState -PropertyName 'HasDevEnvironment')) {
                    $message = 'Branch ''{0}'' requires pull requests but has a DEV environment. Exports from DEV commit directly to the branch and will be blocked.' -f $defaultBranch
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Branch configuration' -ComponentName $defaultBranch `
                                -Message $message -Fix ('In guided setup, open Choose branches and environments and move the DEV environment to a different branch such as develop; alternatively edit branches in alm-config.psd1.' -f $defaultBranch) -Source 'Environment'))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-035'
            Title         = 'One deployment identity is shared across environments'
            RequiredFacts = @('EnvironmentDeploymentConfigurations')
            LiveOnly      = $true
            LiveReason    = 'Deployment service principal and service account allocations come from the live GitHub environment, Azure DevOps service connection or GitLab project variables; the repository does not store which identity each environment uses.'
            Evaluate      = {
                param($Context)
                return @(Get-AlmEnvironmentIdentityReuseFinding -EnvironmentConfigurations @($Context.Facts['EnvironmentDeploymentConfigurations']) |
                        Where-Object Code -eq 'ALM-035')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-036'
            Title         = 'Deployment service principal uses a client secret'
            RequiredFacts = @('EnvironmentDeploymentConfigurations')
            LiveOnly      = $true
            LiveReason    = 'The deployment authentication type is stored on the live platform service connection or environment credential, so BUILD cannot determine whether a client secret is used instead of workload identity federation.'
            Evaluate      = {
                param($Context)
                return @(Get-AlmEnvironmentIdentityReuseFinding -EnvironmentConfigurations @($Context.Facts['EnvironmentDeploymentConfigurations']) |
                        Where-Object Code -eq 'ALM-036')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-037'
            Title         = 'Service account eligibility was not confirmed'
            RequiredFacts = @('ServiceAccountValidationIssues')
            LiveOnly      = $true
            LiveReason    = 'Service account eligibility needs live Microsoft Entra ID, licence and environment security-group data from Microsoft Graph and the Power Platform API; none of that tenant state is available in the repository.'
            Evaluate      = {
                param($Context)
                $userPrincipalName = [string]$Context.Facts['ServiceAccountUserPrincipalName']
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($issue in @($Context.Facts['ServiceAccountValidationIssues'])) {
                    if ([string]::IsNullOrWhiteSpace([string]$issue)) { continue }
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Service account' -ComponentName $userPrincipalName `
                                -Message ([string]$issue) `
                                -Fix 'In guided setup, open Choose branches and environments and confirm the service account is enabled, has an eligible licence or per-app plan and is a direct member of any environment security group; alternatively fix those settings in Microsoft Entra ID and the environment. Continue if the finding does not apply.' `
                                -Source 'Environment'))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-038'
            Title         = 'Federated credential could not be added or verified'
            RequiredFacts = @('FederatedCredentialSetupIssues')
            LiveOnly      = $true
            LiveReason    = 'Adding or verifying the Entra ID federated credential requires live Microsoft Graph access to the application object and live GitHub, Azure DevOps or GitLab issuer and subject properties.'
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($issue in @($Context.Facts['FederatedCredentialSetupIssues'])) {
                    if ([string]::IsNullOrWhiteSpace([string]$issue)) { continue }
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Federated credential' -ComponentName '' `
                                -Message ([string]$issue) `
                                -Fix 'In guided setup, open Choose branches and environments and verify the Entra ID application object ID; add the federated credential using the issuer and subject for the repository environment or service connection, or ask an Entra administrator; alternatively configure it directly in Microsoft Entra ID.' `
                                -Source 'Environment'))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-039'
            Title         = 'Shared dependency defaults are unavailable'
            RequiredFacts = @('SharedDefaultsAvailable')
            Evaluate      = {
                param($Context)
                if ([bool]$Context.Facts['SharedDefaultsAvailable']) { return @() }
                $source = [string]$Context.Facts['SharedDefaultsSource']
                $location = if ([string]::IsNullOrWhiteSpace($source)) { 'the shared repository' } else { "shared repository $source" }
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context -ComponentKind 'Runtime dependency' -ComponentName 'sharedDefaults' `
                        -Message "alm-config-defaults.psd1 could not be read from $location, so setup can't show or compare the shared dependency versions." `
                        -Fix 'Check that you can read the shared repository and that the selected branch or tag contains alm-config-defaults.psd1. If it is missing there, update the shared repository or select another version. This file has no alm-config.psd1 setting.' -Source 'Setup')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-040'
            Title         = 'JavaScript web resource has no mapped source code'
            RequiredFacts = @('ScriptWebResourceCandidates')
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                $solutions = @(Get-AlmDiagnosticConfigurationSolution -Configuration $Context.Configuration)
                foreach ($candidate in @($Context.Facts['ScriptWebResourceCandidates'])) {
                    if ($null -eq $candidate -or [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Kind') -ne 'JavaScript web resource') { continue }
                    $solutionName = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'SolutionName')
                    $solution = @($solutions | Where-Object { (Get-AlmDiagnosticSolutionName -Solution $_) -ieq $solutionName } | Select-Object -First 1)
                    if ($solution.Count -gt 0) {
                        $status = Test-AlmComponentMappingCandidate -Candidate $candidate -Solution $solution[0] -RepositoryRoot $Context.RepositoryRoot
                        if ([bool]$status.IsMapped) { continue }
                    }
                    $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'DisplayName')
                    if ([string]::IsNullOrWhiteSpace($name)) { $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Name') }
                    $message = 'JavaScript web resource ''{1}'' in solution ''{0}'' does not have source code mapped.' -f $solutionName, $name
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $solutionName `
                                -ComponentKind 'JavaScript web resource' -ComponentName $name -Message $message `
                                -Fix 'In guided setup, open Configure plug-ins, Code Apps and web resources and map this web resource to its source; alternatively add a mappings entry in alm-config.psd1, or remove the resource from the solution if it is not maintained here.' `
                                -Source 'SolutionFile'))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-041'
            Title         = 'HTML web resource has no mapped source code'
            RequiredFacts = @('ScriptWebResourceCandidates')
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                $solutions = @(Get-AlmDiagnosticConfigurationSolution -Configuration $Context.Configuration)
                foreach ($candidate in @($Context.Facts['ScriptWebResourceCandidates'])) {
                    if ($null -eq $candidate -or [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Kind') -ne 'HTML web resource') { continue }
                    $solutionName = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'SolutionName')
                    $solution = @($solutions | Where-Object { (Get-AlmDiagnosticSolutionName -Solution $_) -ieq $solutionName } | Select-Object -First 1)
                    if ($solution.Count -gt 0) {
                        $status = Test-AlmComponentMappingCandidate -Candidate $candidate -Solution $solution[0] -RepositoryRoot $Context.RepositoryRoot
                        if ([bool]$status.IsMapped) { continue }
                    }
                    $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'DisplayName')
                    if ([string]::IsNullOrWhiteSpace($name)) { $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Name') }
                    $message = 'HTML web resource ''{1}'' in solution ''{0}'' does not have source code mapped.' -f $solutionName, $name
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $solutionName `
                                -ComponentKind 'HTML web resource' -ComponentName $name -Message $message `
                                -Fix 'In guided setup, open Configure plug-ins, Code Apps and web resources and map this web resource to its source; alternatively add a mappings entry in alm-config.psd1, or remove the resource from the solution if it is not maintained here.' `
                                -Source 'SolutionFile'))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-042'
            Title         = 'Environment variable has no input or validation settings'
            RequiredFacts = @('EnvironmentVariableDefinitions')
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($definition in @($Context.Facts['EnvironmentVariableDefinitions'])) {
                    if ($null -eq $definition) { continue }
                    if ([bool](Get-AlmDiagnosticPropertyValue -InputObject $definition -PropertyName 'HasNewMetadata')) { continue }
                    $solutionName = [string](Get-AlmDiagnosticPropertyValue -InputObject $definition -PropertyName 'SolutionName')
                    $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $definition -PropertyName 'SchemaName')
                    if ([string]::IsNullOrWhiteSpace($name)) { $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $definition -PropertyName 'RelativePath') }
                    $message = 'Environment variable ''{1}'' in solution ''{0}'' has no Required, hint, Learn more URL, input control or validation settings.' -f $solutionName, $name
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $solutionName `
                                -ComponentKind 'Environment variable definition' -ComponentName $name -Message $message `
                                -Fix 'In the maker portal, open the environment variable, set the Required, hint text, Learn more URL, input control and validation options you need, then export the solution again. Setup reads these settings from the solution; there is no alm-config.psd1 setting for them.' `
                                -Source 'SolutionFile'))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-043'
            Title         = 'Environment variable includes an environment-specific value'
            RequiredFacts = @('EnvironmentVariableValueComponents')
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($component in @($Context.Facts['EnvironmentVariableValueComponents'])) {
                    if ($null -eq $component) { continue }
                    $solutionName = [string](Get-AlmDiagnosticPropertyValue -InputObject $component -PropertyName 'SolutionName')
                    $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $component -PropertyName 'SchemaName')
                    $relativePath = [string](Get-AlmDiagnosticPropertyValue -InputObject $component -PropertyName 'RelativePath')
                    if ([string]::IsNullOrWhiteSpace($name)) { $name = $relativePath }
                    $message = 'Solution ''{0}'' stores an environment-specific current value for environment variable ''{1}'' at ''{2}''.' -f $solutionName, $name, $relativePath
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context -SolutionName $solutionName `
                                -ComponentKind 'Environment variable value' -ComponentName $name -Message $message `
                                -Fix 'Remove the environment variable value from DEV or turn off exporting current values, then export the solution again. In guided setup, open Choose branches and environments and set each environment''s value; alternatively provide DataverseEnvVar_<schema-name> through the configured environment value source.' `
                                -Source 'SolutionFile'))
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-044'
            Title         = 'Settings that need Dataverse are configured while Dataverse is disabled'
            RequiredFacts = @('ApplicationConfiguration', 'SharedDefaults')
            Evaluate      = {
                param($Context)
                $application = $Context.Facts['ApplicationConfiguration']
                $requiresDataverse = Get-AlmDiagnosticPropertyValue -InputObject $application -PropertyName 'requiresDataverse'
                if ($requiresDataverse -isnot [bool] -or $requiresDataverse) { return @() }
                $dependentModules = Get-AlmDiagnosticPropertyValue -InputObject $Context.Facts['SharedDefaults'] -PropertyName 'dataverseDependentModules'
                if ($null -eq $dependentModules -or $dependentModules -is [string] -or $dependentModules -isnot [System.Collections.IEnumerable]) { return @() }
                $configured = @(Get-AlmDataverseDependentConfiguredSetting -ApplicationConfiguration $application -DependentModules @($dependentModules))
                if ($configured.Count -eq 0) { return @() }
                $settingList = $configured -join ', '
                return @(New-AlmConfigurationDiagnosticFinding -Context $Context `
                        -ComponentKind 'Dataverse requirement' `
                        -ComponentName 'requiresDataverse' `
                        -Message "Dataverse is disabled (requiresDataverse = `$false), but settings that need Dataverse are still configured: $settingList." `
                        -Fix 'In guided setup, open Configure Dataverse requirement and set Requires Dataverse to Yes if this repository needs Dataverse; alternatively remove the listed settings from alm-config.psd1 or set requiresDataverse = $true.')
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-118'
            Title         = 'Package Deployer needs a Windows runner'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                return @(Get-AlmPackageDeployerRunnerFinding -Context $Context)
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-119'
            Title         = 'Package Deployer is enabled with settings it does not support'
            RequiredFacts = @('ApplicationConfiguration')
            Evaluate      = {
                param($Context)
                return @(Get-AlmPackageDeployerFeatureFinding -Context $Context)
            }
        }
    ))

    $staticAnalysisRules = @(
        @{ Code = 'ALM-100'; Title = 'npm project is missing required analysis packages'; Fix = 'In guided setup, open Advanced > Static analysis and review the required npm packages or exclude the project; alternatively add the missing packages to package.json or a workspace package.json, or edit staticAnalysis.ecosystems.npm.requiredPackages in alm-config.psd1.' }
        @{ Code = 'ALM-101'; Title = 'npm project has no lint script'; Fix = 'In guided setup, open Advanced > Static analysis and review the npm lint script settings or exclude the project; alternatively add a lint script to package.json or edit staticAnalysis.ecosystems.npm.lintScriptName and lintScriptPattern in alm-config.psd1.' }
        @{ Code = 'ALM-102'; Title = 'npm project has no ESLint configuration'; Fix = 'In guided setup, open Advanced > Static analysis and review the ESLint config file list or exclude the project; alternatively add a flat ESLint config such as eslint.config.mjs at the project root or edit staticAnalysis.ecosystems.npm.eslintConfigFiles in alm-config.psd1.' }
        @{ Code = 'ALM-103'; Title = 'ESLint configuration does not use the recommended preset'; Fix = 'In guided setup, open Advanced > Static analysis and review the preset import or exclude the project; alternatively import the configured preset in the project ESLint config or edit staticAnalysis.ecosystems.npm.presetImport in alm-config.psd1.' }
        @{ Code = 'ALM-104'; Title = 'package.json cannot be read'; Fix = 'In guided setup, open Advanced > Static analysis and exclude the project if it should not be checked; alternatively fix the JSON syntax in package.json so the root is a JSON object.' }
        @{ Code = 'ALM-105'; Title = '.NET project is missing required analyzer packages'; Fix = 'In guided setup, open Advanced > Static analysis and review the required analyzer packages or exclude the project; alternatively add the analyzer package reference to the project or edit staticAnalysis.ecosystems.dotnet.requiredAnalyzerPackages in alm-config.psd1.' }
        @{ Code = 'ALM-106'; Title = 'Project file cannot be read'; Fix = 'In guided setup, open Advanced > Static analysis and exclude the project if it should not be checked; alternatively fix the MSBuild XML in the project file so it has a Project root element.' }
        @{ Code = 'ALM-107'; Title = 'Legacy packages.config cannot be read'; Fix = 'In guided setup, open Advanced > Static analysis and exclude the project if it should not be checked; alternatively fix the XML in packages.config or remove the malformed legacy package file.' }
        @{ Code = 'ALM-108'; Title = '.NET analyzers are disabled'; Fix = 'In guided setup, open Advanced > Static analysis and exclude the project if it should not be checked; alternatively remove EnableNETAnalyzers=false from the project or an ancestor Directory.Build.props, or set it to true.' }
        @{ Code = 'ALM-109'; Title = '.NET analyzers are not enabled'; Fix = 'In guided setup, open Advanced > Static analysis and exclude the project if it should not be checked; alternatively set EnableNETAnalyzers to true in the project or an ancestor Directory.Build.props.' }
        @{ Code = 'ALM-110'; Title = '.NET analysis mode is too low'; Fix = 'In guided setup, open Advanced > Static analysis and review the accepted analysis modes or exclude the project; alternatively set AnalysisMode to Recommended, All, or AllEnabledByDefault, or use an accepted compound AnalysisLevel, or edit staticAnalysis.ecosystems.dotnet.acceptedAnalysisModes in alm-config.psd1.' }
        @{ Code = 'ALM-111'; Title = '.NET analysis mode is not set'; Fix = 'In guided setup, open Advanced > Static analysis and review the accepted analysis modes or exclude the project; alternatively set AnalysisMode in the project or a Directory.Build.props file. An SDK-style project can use a compound AnalysisLevel ending in an accepted mode; a legacy .NET Framework project must set AnalysisMode. Edit staticAnalysis.ecosystems.dotnet in alm-config.psd1 to change defaults.' }
        @{ Code = 'ALM-112'; Title = '.NET analysis level is too low'; Fix = 'In guided setup, open Advanced > Static analysis and review the accepted analysis modes or exclude the project; alternatively use a compound AnalysisLevel ending in Recommended, All, or AllEnabledByDefault, or set AnalysisMode directly, or edit staticAnalysis.ecosystems.dotnet in alm-config.psd1.' }
        @{ Code = 'ALM-113'; Title = 'Legacy .NET project analysis level is not set'; Fix = 'In guided setup, open Advanced > Static analysis and exclude the project if it should not be checked; alternatively set EffectiveAnalysisLevel in the project or its shared props file, or edit staticAnalysis.ecosystems.dotnet.legacyAnalysisLevelProperty in alm-config.psd1.' }
        @{ Code = 'ALM-114'; Title = 'Legacy .NET project is missing analyzer packages'; Fix = 'In guided setup, open Advanced > Static analysis and review the legacy analyzer package or exclude the project; alternatively add the analyzer package to the project, or edit staticAnalysis.ecosystems.dotnet.legacyAnalyzerPackage in alm-config.psd1.' }
    )

    foreach ($definition in $staticAnalysisRules) {
        $rules.Add([pscustomobject]@{
                Code          = $definition.Code
                Title         = $definition.Title
                Fix           = $definition.Fix
                RequiredFacts = @('StaticAnalysisIssues')
                Evaluate      = {
                    param($Context)
                    $findings = [System.Collections.Generic.List[object]]::new()
                    foreach ($issue in @($Context.Facts['StaticAnalysisIssues'] | Where-Object { $null -ne $_ -and [string]$_.Code -ieq [string]$Context.Rule.Code })) {
                        $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context `
                                    -ComponentKind 'Static analysis' `
                                    -ComponentName ([string]$issue.Project) `
                                    -Message ([string]$issue.Message) `
                                    -Fix ([string]$Context.Rule.Fix) `
                                    -Source 'Repository'))
                    }
                    return @($findings.ToArray())
                }
            })
    }

    $rules.Add([pscustomobject]@{
            Code          = 'ALM-115'
            Title         = 'npm project has no tests'
            RequiredFacts = @('ProjectTestFacts')
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($fact in @($Context.Facts['ProjectTestFacts'])) {
                    if ($null -eq $fact -or [string]$fact.Type -ne 'npm' -or [bool]$fact.HasTests) { continue }
                    $project = [string]$fact.Project
                    $message = "npm project '$project' has no tests."
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context `
                                -ComponentKind 'npm project' `
                                -ComponentName $project `
                                -Message $message `
                                -Fix 'In guided setup, open Advanced > Static analysis and exclude this project folder if it is not expected to have tests; alternatively add tests and a scripts.test command to package.json, edit staticAnalysis.exclude in alm-config.psd1, or suppress ALM-115 with a justification.' `
                                -Source 'Repository'))
                }
                return @($findings.ToArray())
            }
        })
    $rules.Add([pscustomobject]@{
            Code          = 'ALM-116'
            Title         = '.NET project has no tests'
            RequiredFacts = @('ProjectTestFacts')
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($fact in @($Context.Facts['ProjectTestFacts'])) {
                    if ($null -eq $fact -or [string]$fact.Type -ne 'dotnet' -or [bool]$fact.HasTests) { continue }
                    $project = [string]$fact.Project
                    $message = ".NET project '$project' has no tests."
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context `
                                -ComponentKind '.NET project' `
                                -ComponentName $project `
                                -Message $message `
                                -Fix 'In guided setup, open Advanced > Static analysis and exclude this project folder if it is not expected to have tests; alternatively add a test project that references this project, edit staticAnalysis.exclude in alm-config.psd1, or suppress ALM-116 with a justification.' `
                                -Source 'Repository'))
                }
                return @($findings.ToArray())
            }
        })
    $rules.Add([pscustomobject]@{
            Code          = 'ALM-117'
            Title         = 'Dependency updates are not configured'
            RequiredFacts = @('DependencyUpdateCoverage')
            Evaluate      = {
                param($Context)
                $findings = [System.Collections.Generic.List[object]]::new()
                foreach ($coverage in @($Context.Facts['DependencyUpdateCoverage'])) {
                    if ($null -eq $coverage -or [bool]$coverage.IsCovered) { continue }
                    $displayName = [string]$coverage.DisplayName
                    $evidence = [string]$coverage.Evidence
                    $reason = [string]$coverage.Reason
                    $otherCount = [int]$coverage.UncoveredCount - 1
                    $otherText = if ($otherCount -gt 0) { " and $otherCount other location$(if ($otherCount -gt 1) { 's' })" } else { '' }
                    $message = "Dependency updates are not configured for $displayName ($evidence$otherText): $reason"
                    $findings.Add((New-AlmConfigurationDiagnosticFinding -Context $Context `
                                -ComponentKind 'Dependency update' `
                                -ComponentName $displayName `
                                -Message $message `
                                -Fix "In guided setup, open Advanced > Static analysis and exclude this project folder if dependency updates are not expected here; alternatively add or enable Dependabot or Renovate updates for $displayName in the repository's dependency update configuration, or suppress ALM-117 with a justification." `
                                -Source 'Repository'))
                }
                return @($findings.ToArray())
            }
        })

    return @($rules.ToArray())
}

function Get-AlmWarningError {
    <#
    .SYNOPSIS
        Returns valid warning IDs configured to fail as errors.
    .DESCRIPTION
        warningErrors is an array of documented ALM-NNN IDs. Invalid, blank and
        duplicate entries are ignored here; configuration validation reports them.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    $application = Get-AlmDiagnosticApplicationConfiguration -Configuration $Configuration
    if (-not $application.Contains('warningErrors') -or $null -eq $application['warningErrors']) { return [string[]]@() }
    $raw = $application['warningErrors']
    if ($raw -is [string] -or $raw -is [System.Collections.IDictionary] -or $raw -isnot [System.Collections.IEnumerable]) { return [string[]]@() }
    $knownIds = @(Get-AlmConfigurationDiagnosticRuleDefinition | ForEach-Object { [string]$_.Code })
    $result = [System.Collections.Generic.List[string]]::new()
    foreach ($entry in @($raw)) {
        if ($entry -isnot [string]) { continue }
        $trimmed = $entry.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
        $canonical = @($knownIds | Where-Object { $_ -ieq $trimmed } | Select-Object -First 1)
        if ($canonical.Count -eq 0) { continue }
        $code = [string]$canonical[0]
        if (-not $result.Contains($code)) { $result.Add($code) }
    }
    return [string[]]@($result.ToArray())
}

function Get-AlmWarningErrorIssue {
    <#
    .SYNOPSIS
        Returns configuration validation issues for warningErrors entries.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns every validation issue for the warningErrors collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    $application = Get-AlmDiagnosticApplicationConfiguration -Configuration $Configuration
    if (-not $application.Contains('warningErrors') -or $null -eq $application['warningErrors']) { return @() }
    $issues = [System.Collections.Generic.List[object]]::new()
    $raw = $application['warningErrors']
    if ($raw -is [string] -or $raw -isnot [System.Collections.IList]) {
        $issues.Add([pscustomobject]@{ Severity = 'error'; Path = 'warningErrors'; Message = 'warningErrors must be an array of documented ALM-NNN warning IDs.' })
        return @($issues.ToArray())
    }
    $knownIds = @(Get-AlmConfigurationDiagnosticRuleDefinition | ForEach-Object { [string]$_.Code })
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $suppressedIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $suppressedAll = $false
    foreach ($suppression in @(Get-AlmWarningSuppression -Configuration $application)) {
        if ($suppression.Id -eq '*') { $suppressedAll = $true }
        else { [void]$suppressedIds.Add([string]$suppression.Id) }
    }
    $index = 0
    foreach ($entry in @($raw)) {
        $entryIndex = $index
        $index++
        if ($entry -isnot [string] -or [string]::IsNullOrWhiteSpace($entry)) {
            $issues.Add([pscustomobject]@{
                    Severity = 'warning'
                    Path     = "warningErrors[$entryIndex]"
                    Message  = "warningErrors[$entryIndex] must be a documented ALM-NNN warning ID and is ignored."
                })
            continue
        }
        $trimmed = $entry.Trim()
        $canonical = @($knownIds | Where-Object { $_ -ieq $trimmed } | Select-Object -First 1)
        if ($canonical.Count -eq 0) {
            $issues.Add([pscustomobject]@{
                    Severity = 'warning'
                    Path     = "warningErrors[$entryIndex]"
                    Message  = "warningErrors[$entryIndex] has invalid warning ID '$trimmed'. Use a documented ALM-NNN ID."
                })
            continue
        }
        $code = [string]$canonical[0]
        if (-not $seen.Add($code)) {
            $issues.Add([pscustomobject]@{
                    Severity = 'warning'
                    Path     = "warningErrors[$entryIndex]"
                    Message  = "warningErrors[$entryIndex] repeats '$code' and is ignored."
                })
            continue
        }
        if ($suppressedAll -or $suppressedIds.Contains($code)) {
            $issues.Add([pscustomobject]@{
                    Severity = 'warning'
                    Path     = "warningErrors[$entryIndex]"
                    Message  = "warningErrors escalates '$code' to an error, so warningSuppressions entries for that ID are ignored."
                })
        }
    }
    return @($issues.ToArray())
}

function Get-AlmConfigurationDiagnosticResult {
    <#
    .SYNOPSIS
        Runs the shared diagnostic catalog against supplied facts.
    .DESCRIPTION
        Returns one result per rule with Status Assessed or NotAssessed, optional
        reason text and any findings. An evaluator failure marks its rule unassessed
        so diagnostics can never fail a caller operation.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Facts
    )

    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($rule in @(Get-AlmConfigurationDiagnosticRuleDefinition)) {
        $missingFacts = [System.Collections.Generic.List[string]]::new()
        foreach ($requiredFact in @($rule.RequiredFacts)) {
            if ($null -eq $Facts -or -not $Facts.Contains($requiredFact) -or $null -eq $Facts[$requiredFact]) {
                $missingFacts.Add([string]$requiredFact)
            }
        }
        if ($missingFacts.Count -gt 0) {
            $results.Add([pscustomobject]@{
                    Code     = $rule.Code
                    Title    = $rule.Title
                    Status   = 'NotAssessed'
                    Reason   = "Required fact(s) unavailable: $($missingFacts -join ', ')."
                    Findings = @()
                })
            continue
        }

        try {
            $context = [pscustomobject]@{
                Rule            = $rule
                Configuration   = $Configuration
                RepositoryRoot  = $RepositoryRoot
                Facts           = $Facts
            }
            $findings = @(& $rule.Evaluate $context)
            $results.Add([pscustomobject]@{
                    Code     = $rule.Code
                    Title    = $rule.Title
                    Status   = 'Assessed'
                    Reason   = ''
                    Findings = $findings
                })
        }
        catch {
            $results.Add([pscustomobject]@{
                    Code     = $rule.Code
                    Title    = $rule.Title
                    Status   = 'NotAssessed'
                    Reason   = $_.Exception.Message
                    Findings = @()
                })
        }
    }
    return @($results.ToArray())
}

function Get-AlmConfigurationDiagnostic {
    <#
    .SYNOPSIS
        Returns assessed warning findings from the shared diagnostic catalog.
    .DESCRIPTION
        BUILD and SETUP both call this function with a fact snapshot. Warnings are
        returned in rule order and catalog order; unassessed rules emit nothing.
        Findings matched by a valid warningSuppressions entry are omitted unless
        IncludeSuppressed is set, in which case their Suppressed properties are filled.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Facts,
        [switch]$IncludeSuppressed
    )

    $suppressions = @(Get-AlmWarningSuppression -Configuration $Configuration)
    $errorIds = @(Get-AlmWarningError -Configuration $Configuration)
    $findings = [System.Collections.Generic.List[object]]::new()
    foreach ($result in @(Get-AlmConfigurationDiagnosticResult -Configuration $Configuration -RepositoryRoot $RepositoryRoot -Facts $Facts)) {
        foreach ($finding in @($result.Findings)) {
            $isError = $errorIds -contains [string]$finding.Code
            $suppression = if ($isError) { $null } else { Test-AlmWarningSuppressed -Finding $finding -Suppressions $suppressions }
            $finding | Add-Member -NotePropertyName Severity -NotePropertyValue $(if ($isError) { 'Error' } else { 'Warning' }) -Force
            $finding | Add-Member -NotePropertyName Escalated -NotePropertyValue $isError -Force
            $finding | Add-Member -NotePropertyName Suppressed -NotePropertyValue ($null -ne $suppression) -Force
            $finding | Add-Member -NotePropertyName SuppressionScope -NotePropertyValue $(if ($null -ne $suppression) { $suppression.Scope } else { '' }) -Force
            $finding | Add-Member -NotePropertyName SuppressionReason -NotePropertyValue $(if ($null -ne $suppression) { $suppression.Reason } else { '' }) -Force
            if ($null -eq $suppression -or $IncludeSuppressed) { $findings.Add($finding) }
        }
    }
    return @($findings.ToArray())
}

function Get-AlmDiagnosticEnvironmentVariableLabelText {
    <#
    .SYNOPSIS
        Reads the default text or description attribute from an exported label element.
    #>
    param([Parameter(Mandatory)]$Node)

    $candidates = @($Node) + @(Get-AlmDiagnosticXmlChildNode -Node $Node -LocalName 'label')
    foreach ($candidate in $candidates) {
        foreach ($attribute in @($candidate.Attributes)) {
            if ($attribute.LocalName -in @('default', 'description') -and -not [string]::IsNullOrWhiteSpace([string]$attribute.Value)) {
                return ([string]$attribute.Value).Trim()
            }
        }
    }
    return ([string]$Node.InnerText).Trim()
}

function Get-AlmDiagnosticEnvironmentVariableSchemaName {
    <#
    .SYNOPSIS
        Reads the schema name from an environment-variable XML node.
    #>
    param([Parameter(Mandatory)]$Node)

    foreach ($attribute in @($Node.Attributes)) {
        if ($attribute.LocalName -in @('schemaname', 'schemaName', 'name', 'Name') -and -not [string]::IsNullOrWhiteSpace([string]$attribute.Value)) {
            return ([string]$attribute.Value).Trim()
        }
    }
    return Get-AlmDiagnosticXmlChildText -Node $Node -LocalName 'schemaname'
}

function ConvertTo-AlmDiagnosticEnvironmentVariableDefinitionFact {
    <#
    .SYNOPSIS
        Normalizes one checked-in environment variable definition for diagnostics.
    #>
    param(
        [Parameter(Mandatory)]$Node,
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][string]$RelativePath
    )

    $presentMetadata = [System.Collections.Generic.List[string]]::new()
    $isRequiredNode = Get-AlmDiagnosticXmlChildNode -Node $Node -LocalName 'isrequired' | Select-Object -First 1
    if ($null -ne $isRequiredNode) {
        $rawRequired = ([string]$isRequiredNode.InnerText).Trim()
        if ($rawRequired -in @('1', 'true', 'True')) { $presentMetadata.Add('isrequired') }
    }
    foreach ($elementName in @('hint', 'learnmoreurl', 'inputcontrolconfig')) {
        $element = Get-AlmDiagnosticXmlChildNode -Node $Node -LocalName $elementName | Select-Object -First 1
        if ($null -eq $element) { continue }
        $text = if ($elementName -eq 'hint') { Get-AlmDiagnosticEnvironmentVariableLabelText -Node $element } else { ([string]$element.InnerText).Trim() }
        if (-not [string]::IsNullOrWhiteSpace($text)) { $presentMetadata.Add($elementName) }
    }
    return [pscustomobject]@{
        SolutionName           = $SolutionName
        SchemaName             = Get-AlmDiagnosticEnvironmentVariableSchemaName -Node $Node
        RelativePath           = $RelativePath
        HasNewMetadata         = $presentMetadata.Count -gt 0
        PresentMetadataElements = @($presentMetadata.ToArray())
    }
}

function Get-AlmDiagnosticSolutionEnvironmentVariableFact {
    <#
    .SYNOPSIS
        Collects checked-in environment variable definitions and value components.
    .DESCRIPTION
        Reads component-file exports and customizations.xml without connecting to
        Dataverse. The facts let BUILD and setup warn when definitions have no new
        validation metadata or when environment-specific current values are checked in.
    #>
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$SolutionEntries = @()
    )

    $definitions = [System.Collections.Generic.List[object]]::new()
    $valueComponents = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in @($SolutionEntries)) {
        $solutionName = Get-AlmDiagnosticSolutionName -Solution $solution
        if ([string]::IsNullOrWhiteSpace($solutionName)) { continue }
        $solutionPath = Join-Path (Join-Path $RepositoryRoot 'solutions') $solutionName
        if (-not (Test-Path -LiteralPath $solutionPath -PathType Container)) { continue }
        foreach ($file in @(Get-ChildItem -LiteralPath $solutionPath -Recurse -File -ErrorAction SilentlyContinue)) {
            if ($file.Name -ine 'environmentvariabledefinition.xml' -and $file.Name -ine 'environmentvariablevalue.xml') { continue }
            $relativePath = [System.IO.Path]::GetRelativePath($solutionPath, $file.FullName).Replace('\', '/')
            $document = Get-AlmDiagnosticXmlDocument -Path $file.FullName
            if ($null -eq $document -or $null -eq $document.DocumentElement) { continue }
            if ($file.Name -ieq 'environmentvariabledefinition.xml') {
                $definition = ConvertTo-AlmDiagnosticEnvironmentVariableDefinitionFact -Node $document.DocumentElement -SolutionName $solutionName -RelativePath $relativePath
                if ([string]::IsNullOrWhiteSpace($definition.SchemaName)) { $definition.SchemaName = $relativePath }
                $definitions.Add($definition)
                foreach ($embeddedValue in @($document.SelectNodes(".//*[local-name()='EnvironmentVariableValue' or local-name()='environmentvariablevalue']"))) {
                    $valueComponents.Add([pscustomobject]@{
                            SolutionName = $solutionName
                            SchemaName   = Get-AlmDiagnosticEnvironmentVariableSchemaName -Node $embeddedValue
                            RelativePath = "$relativePath#environmentvariablevalue"
                        })
                }
            }
            else {
                $valueComponents.Add([pscustomobject]@{
                        SolutionName = $solutionName
                        SchemaName   = Get-AlmDiagnosticEnvironmentVariableSchemaName -Node $document.DocumentElement
                        RelativePath = $relativePath
                    })
            }
        }
        $seenCustomizationsPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($customizationsRelativePath in @('customizations.xml', 'Other/Customizations.xml', 'Other/customizations.xml')) {
            $customizationsPath = Join-Path $solutionPath $customizationsRelativePath
            if (-not (Test-Path -LiteralPath $customizationsPath -PathType Leaf)) { continue }
            if (-not $seenCustomizationsPaths.Add([System.IO.Path]::GetFullPath($customizationsPath))) { continue }
            $document = Get-AlmDiagnosticXmlDocument -Path $customizationsPath
            if ($null -eq $document) { continue }
            $definitionNodes = @($document.SelectNodes("//*[local-name()='EnvironmentVariableDefinition']"))
            foreach ($node in $definitionNodes) {
                $definition = ConvertTo-AlmDiagnosticEnvironmentVariableDefinitionFact -Node $node -SolutionName $solutionName -RelativePath "$customizationsRelativePath#environmentvariabledefinition"
                if ([string]::IsNullOrWhiteSpace($definition.SchemaName)) { $definition.SchemaName = "$customizationsRelativePath#environmentvariabledefinition" }
                $definitions.Add($definition)
            }
            $valueNodes = @($document.SelectNodes("//*[local-name()='EnvironmentVariableValue']"))
            foreach ($node in $valueNodes) {
                $valueComponents.Add([pscustomobject]@{
                        SolutionName = $solutionName
                        SchemaName   = Get-AlmDiagnosticEnvironmentVariableSchemaName -Node $node
                        RelativePath = "$customizationsRelativePath#environmentvariablevalue"
                    })
            }
        }
    }
    return [pscustomobject]@{
        Definitions     = @($definitions.ToArray() | Sort-Object SolutionName, SchemaName, RelativePath)
        ValueComponents = @($valueComponents.ToArray() | Sort-Object SolutionName, SchemaName, RelativePath)
    }
}

function Get-AlmDiagnosticYamlLineWithoutComment {
    <#
    .SYNOPSIS
        Returns a YAML line without its comment while preserving quoted text.
    .DESCRIPTION
        Dependabot configuration values can contain quoted '#' characters. A '#'
        starts a comment only outside single or double quotes when it starts the
        line or follows whitespace.
    #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Line)

    $inSingle = $false
    $inDouble = $false
    for ($index = 0; $index -lt $Line.Length; $index++) {
        $character = $Line[$index]
        if ($character -eq '"' -and -not $inSingle) { $inDouble = -not $inDouble; continue }
        if ($character -eq "'" -and -not $inDouble) { $inSingle = -not $inSingle; continue }
        if ($character -eq '#' -and -not $inSingle -and -not $inDouble -and ($index -eq 0 -or [char]::IsWhiteSpace($Line[$index - 1]))) {
            return $Line.Substring(0, $index)
        }
    }
    return $Line
}

function ConvertFrom-AlmDiagnosticYamlScalar {
    <#
    .SYNOPSIS
        Normalizes one simple YAML scalar used by Dependabot configuration.
    #>
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Value)

    if ($null -eq $Value) { return '' }
    $trimmed = $Value.Trim()
    if ($trimmed.Length -ge 2 -and (($trimmed[0] -eq '"' -and $trimmed[-1] -eq '"') -or ($trimmed[0] -eq "'" -and $trimmed[-1] -eq "'"))) {
        $inner = $trimmed.Substring(1, $trimmed.Length - 2)
        if ($trimmed[0] -eq "'") { return $inner.Replace("''", "'") }
        return $inner.Replace('\"', '"').Replace('\\', '\')
    }
    return $trimmed
}

function ConvertFrom-AlmDiagnosticYamlList {
    <#
    .SYNOPSIS
        Parses a simple YAML inline list or scalar into string values.
    #>
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) { return @() }
    $trimmed = $Value.Trim()
    if (-not ($trimmed.StartsWith('[') -and $trimmed.EndsWith(']'))) {
        return @(ConvertFrom-AlmDiagnosticYamlScalar -Value $trimmed)
    }
    $inner = $trimmed.Substring(1, $trimmed.Length - 2)
    $items = [System.Collections.Generic.List[string]]::new()
    $current = [System.Text.StringBuilder]::new()
    $inSingle = $false
    $inDouble = $false
    foreach ($character in $inner.ToCharArray()) {
        if ($character -eq '"' -and -not $inSingle) { $inDouble = -not $inDouble }
        elseif ($character -eq "'" -and -not $inDouble) { $inSingle = -not $inSingle }
        if ($character -eq ',' -and -not $inSingle -and -not $inDouble) {
            $item = ConvertFrom-AlmDiagnosticYamlScalar -Value $current.ToString()
            if (-not [string]::IsNullOrWhiteSpace($item)) { $items.Add($item) }
            [void]$current.Clear()
            continue
        }
        [void]$current.Append($character)
    }
    $last = ConvertFrom-AlmDiagnosticYamlScalar -Value $current.ToString()
    if (-not [string]::IsNullOrWhiteSpace($last)) { $items.Add($last) }
    return @($items.ToArray())
}

function ConvertFrom-AlmDependabotConfiguration {
    <#
    .SYNOPSIS
        Reads the update entries that matter for dependency update diagnostics.
    .DESCRIPTION
        Parses the small Dependabot YAML subset used by repository configuration:
        updates with package-ecosystem, directory/directories, schedule.interval
        and open-pull-requests-limit. Unsupported YAML constructs are ignored; a
        missing updates block or unreadable shape returns ParseError instead of
        producing coverage evidence.
    .OUTPUTS
        Object with Updates (Ecosystem, Directories, Enabled, DisableReason) and ParseError.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Content)

    $lines = [System.Collections.Generic.List[object]]::new()
    foreach ($rawLine in @($Content -split "\r?\n")) {
        $clean = Get-AlmDiagnosticYamlLineWithoutComment -Line $rawLine
        if ([string]::IsNullOrWhiteSpace($clean)) { continue }
        $indent = 0
        while ($indent -lt $clean.Length -and ($clean[$indent] -eq ' ' -or $clean[$indent] -eq "`t")) { $indent++ }
        $text = $clean.Substring($indent).TrimEnd()
        if ([string]::IsNullOrWhiteSpace($text)) { continue }
        $lines.Add([pscustomobject]@{ Indent = $indent; Text = $text })
    }

    $updatesIndex = -1
    $updatesRest = ''
    for ($index = 0; $index -lt $lines.Count; $index++) {
        if ($lines[$index].Indent -eq 0 -and $lines[$index].Text -match '^updates\s*:(?<rest>.*)$') {
            $updatesIndex = $index
            $updatesRest = $Matches['rest'].Trim()
            break
        }
    }
    if ($updatesIndex -lt 0) {
        return [pscustomobject]@{ Updates = @(); ParseError = 'the updates key was not found.' }
    }
    if (-not [string]::IsNullOrWhiteSpace($updatesRest)) {
        if ($updatesRest -notmatch '^\[\s*\]$') {
            return [pscustomobject]@{ Updates = @(); ParseError = 'the updates value must be a block list.' }
        }
        return [pscustomobject]@{ Updates = @(); ParseError = '' }
    }

    $itemIndent = -1
    for ($index = $updatesIndex + 1; $index -lt $lines.Count; $index++) {
        $line = $lines[$index]
        if ($line.Text.StartsWith('-')) { $itemIndent = $line.Indent; break }
        if ($line.Indent -eq 0) { break }
    }
    if ($itemIndent -lt 0) {
        return [pscustomobject]@{ Updates = @(); ParseError = '' }
    }

    $blocks = [System.Collections.Generic.List[object]]::new()
    $currentBlock = $null
    for ($index = $updatesIndex + 1; $index -lt $lines.Count; $index++) {
        $line = $lines[$index]
        if ($line.Indent -lt $itemIndent) { break }
        if ($line.Indent -eq $itemIndent -and -not $line.Text.StartsWith('-')) { break }
        if ($line.Indent -eq $itemIndent -and $line.Text.StartsWith('-')) {
            $currentBlock = [System.Collections.Generic.List[object]]::new()
            $remainder = $line.Text.Substring(1).Trim()
            if (-not [string]::IsNullOrWhiteSpace($remainder)) {
                $currentBlock.Add([pscustomobject]@{ Indent = $itemIndent + 2; Text = $remainder })
            }
            $blocks.Add($currentBlock)
            continue
        }
        if ($null -ne $currentBlock -and $line.Indent -gt $itemIndent) {
            $currentBlock.Add([pscustomobject]@{ Indent = $line.Indent; Text = $line.Text })
        }
    }

    $updates = [System.Collections.Generic.List[object]]::new()
    foreach ($block in $blocks) {
        if ($block.Count -eq 0) { continue }
        $fieldIndent = $block[0].Indent
        $ecosystem = ''
        $singleDirectory = ''
        $directories = [System.Collections.Generic.List[string]]::new()
        $scheduleInterval = ''
        $limitText = ''
        $currentSection = ''
        foreach ($line in $block) {
            if ($line.Indent -eq $fieldIndent) {
                $currentSection = ''
                if ($line.Text -match '^(?<key>[^:]+?)\s*:(?<value>.*)$') {
                    $key = $Matches['key'].Trim().ToLowerInvariant()
                    $value = $Matches['value'].Trim()
                    $currentSection = $key
                    switch ($key) {
                        'package-ecosystem' { $ecosystem = ConvertFrom-AlmDiagnosticYamlScalar -Value $value }
                        'directory' { $singleDirectory = ConvertFrom-AlmDiagnosticYamlScalar -Value $value }
                        'directories' {
                            foreach ($entry in @(ConvertFrom-AlmDiagnosticYamlList -Value $value)) {
                                if (-not [string]::IsNullOrWhiteSpace($entry)) { $directories.Add([string]$entry) }
                            }
                        }
                        'open-pull-requests-limit' { $limitText = ConvertFrom-AlmDiagnosticYamlScalar -Value $value }
                    }
                }
            }
            elseif ($line.Indent -gt $fieldIndent) {
                if ($currentSection -eq 'schedule' -and $line.Text -match '^interval\s*:(?<value>.*)$') {
                    $scheduleInterval = ConvertFrom-AlmDiagnosticYamlScalar -Value $Matches['value']
                }
                elseif ($currentSection -eq 'directories' -and $line.Text -match '^-\s*(?<value>.*)$') {
                    $entry = ConvertFrom-AlmDiagnosticYamlScalar -Value $Matches['value']
                    if (-not [string]::IsNullOrWhiteSpace($entry)) { $directories.Add($entry) }
                }
            }
        }
        $ecosystem = $ecosystem.Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($ecosystem)) { continue }
        $singleDirectory = $singleDirectory.Trim()
        if (-not [string]::IsNullOrWhiteSpace($singleDirectory)) { $directories.Add($singleDirectory) }
        $entries = @($directories | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | Select-Object -Unique)

        $enabled = $true
        $disableReason = ''
        if ($entries.Count -eq 0) {
            $enabled = $false
            $disableReason = 'has no directory'
        }
        elseif ([string]::IsNullOrWhiteSpace($scheduleInterval)) {
            $enabled = $false
            $disableReason = 'has no schedule.interval'
        }
        elseif (-not [string]::IsNullOrWhiteSpace($limitText)) {
            $limit = 0
            if (-not [int]::TryParse($limitText, [ref]$limit) -or $limit -le 0) {
                $enabled = $false
                $disableReason = "sets open-pull-requests-limit to '$limitText'"
            }
        }
        $updates.Add([pscustomobject]@{
                Ecosystem     = $ecosystem
                Directories   = @($entries)
                Enabled       = $enabled
                DisableReason = $disableReason
            })
    }
    return [pscustomobject]@{ Updates = @($updates.ToArray()); ParseError = '' }
}

function ConvertFrom-AlmDiagnosticJsonText {
    <#
    .SYNOPSIS
        Parses JSON, JSONC and simple JSON5 dependency update configuration text.
    .DESCRIPTION
        Strips comments and trailing commas, converts single-quoted strings and
        unquoted property names when needed, then uses ConvertFrom-Json without
        executing configuration content. Throws with a short parse message when
        the normalized text is not a JSON object.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)

    $output = [System.Text.StringBuilder]::new()
    $length = $Text.Length
    $index = 0
    $lastSignificant = ''
    while ($index -lt $length) {
        $character = $Text[$index]
        if ($character -eq '"' -or $character -eq "'") {
            $quote = $character
            $index++
            [void]$output.Append('"')
            while ($index -lt $length) {
                $inner = $Text[$index]
                if ($inner -eq '\' -and $index + 1 -lt $length) {
                    $next = $Text[$index + 1]
                    if ($quote -eq "'" -and $next -eq "'") {
                        [void]$output.Append("'")
                    }
                    elseif ($quote -eq "'" -and $next -eq '"') {
                        [void]$output.Append('\"')
                    }
                    else {
                        [void]$output.Append('\')
                        [void]$output.Append($next)
                    }
                    $index += 2
                    continue
                }
                if ($inner -eq $quote) {
                    $index++
                    break
                }
                if ($quote -eq "'" -and $inner -eq '"') { [void]$output.Append('\"') }
                else { [void]$output.Append($inner) }
                $index++
            }
            [void]$output.Append('"')
            $lastSignificant = '"'
            continue
        }
        if ($character -eq '/' -and $index + 1 -lt $length) {
            $next = $Text[$index + 1]
            if ($next -eq '/') {
                $index += 2
                while ($index -lt $length -and $Text[$index] -ne "`r" -and $Text[$index] -ne "`n") { $index++ }
                continue
            }
            if ($next -eq '*') {
                $index += 2
                while ($index + 1 -lt $length -and -not ($Text[$index] -eq '*' -and $Text[$index + 1] -eq '/')) { $index++ }
                $index = [Math]::Min($index + 2, $length)
                continue
            }
        }
        if ($character -eq ',') {
            $lookahead = $index + 1
            while ($lookahead -lt $length -and [char]::IsWhiteSpace($Text[$lookahead])) { $lookahead++ }
            if ($lookahead -lt $length -and ($Text[$lookahead] -eq '}' -or $Text[$lookahead] -eq ']')) {
                $index++
                continue
            }
        }
        if (($character -match '[A-Za-z_$]') -and ($lastSignificant -eq '{' -or $lastSignificant -eq ',')) {
            $end = $index + 1
            while ($end -lt $length -and $Text[$end] -match '[A-Za-z0-9_$-]') { $end++ }
            $identifier = $Text.Substring($index, $end - $index)
            $after = $end
            while ($after -lt $length -and [char]::IsWhiteSpace($Text[$after])) { $after++ }
            if ($after -lt $length -and $Text[$after] -eq ':') {
                [void]$output.Append('"')
                [void]$output.Append($identifier)
                [void]$output.Append('"')
                $lastSignificant = '"'
                $index = $end
                continue
            }
        }
        [void]$output.Append($character)
        if (-not [char]::IsWhiteSpace($character)) { $lastSignificant = [string]$character }
        $index++
    }

    try {
        $value = $output.ToString() | ConvertFrom-Json -AsHashtable -Depth 100 -ErrorAction Stop
    }
    catch {
        throw "configuration text is not valid JSON: $($_.Exception.Message)"
    }
    if ($value -isnot [System.Collections.IDictionary]) {
        throw 'configuration text must contain a JSON object.'
    }
    return $value
}

function Get-AlmRenovateConfiguration {
    <#
    .SYNOPSIS
        Finds and reads the repository Renovate configuration.
    .DESCRIPTION
        Checks the standard Renovate file locations in documented precedence
        order, then the root package.json renovate property. Returns $null when
        no configuration is present. Parse errors and top-level enablement are
        returned with the configuration so the shared rule can explain why the
        configuration does not cover a technology.
    .OUTPUTS
        Configuration object or $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$RepositoryRoot)

    $candidateFiles = @(
        'renovate.json', 'renovate.jsonc', 'renovate.json5',
        '.github/renovate.json', '.github/renovate.jsonc', '.github/renovate.json5',
        '.gitlab/renovate.json', '.gitlab/renovate.jsonc', '.gitlab/renovate.json5',
        '.renovaterc', '.renovaterc.json', '.renovaterc.jsonc', '.renovaterc.json5'
    )
    $selectedPath = ''
    $configValue = $null
    $parseError = ''
    foreach ($relativePath in $candidateFiles) {
        $fullPath = Join-Path $RepositoryRoot ($relativePath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) { continue }
        $selectedPath = $relativePath
        try {
            $configValue = ConvertFrom-AlmDiagnosticJsonText -Text (Get-Content -LiteralPath $fullPath -Raw)
        }
        catch {
            $parseError = $_.Exception.Message
        }
        break
    }

    if ([string]::IsNullOrWhiteSpace($selectedPath)) {
        $packagePath = Join-Path $RepositoryRoot 'package.json'
        if (Test-Path -LiteralPath $packagePath -PathType Leaf) {
            try {
                $package = Get-Content -LiteralPath $packagePath -Raw | ConvertFrom-Json -AsHashtable -Depth 100 -ErrorAction Stop
            }
            catch {
                $package = $null
            }
            if ($package -is [System.Collections.IDictionary] -and $package.Contains('renovate')) {
                $selectedPath = 'package.json'
                $configValue = $package['renovate']
                if ($configValue -isnot [System.Collections.IDictionary]) {
                    $parseError = "package.json 'renovate' must be a JSON object."
                    $configValue = $null
                }
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($selectedPath)) { return $null }

    $enabled = $true
    $enabledManagers = @()
    $ignorePaths = @()
    if ([string]::IsNullOrWhiteSpace($parseError)) {
        $enabledValue = Get-AlmDiagnosticPropertyValue -InputObject $configValue -PropertyName 'enabled'
        if ($enabledValue -is [bool]) { $enabled = [bool]$enabledValue }
        $rawManagers = Get-AlmDiagnosticPropertyValue -InputObject $configValue -PropertyName 'enabledManagers'
        if ($rawManagers -is [string]) { $enabledManagers = @($rawManagers.Trim()) }
        elseif ($rawManagers -is [System.Collections.IEnumerable] -and $rawManagers -isnot [System.Collections.IDictionary]) {
            $enabledManagers = @($rawManagers | Where-Object { $_ -is [string] -and -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Trim() })
        }
        $rawIgnorePaths = Get-AlmDiagnosticPropertyValue -InputObject $configValue -PropertyName 'ignorePaths'
        if ($rawIgnorePaths -is [string]) { $ignorePaths = @($rawIgnorePaths.Trim()) }
        elseif ($rawIgnorePaths -is [System.Collections.IEnumerable] -and $rawIgnorePaths -isnot [System.Collections.IDictionary]) {
            $ignorePaths = @($rawIgnorePaths | Where-Object { $_ -is [string] -and -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Trim() })
        }
    }
    return [pscustomobject]@{
        Tool            = 'Renovate'
        Path            = $selectedPath
        Active          = $true
        InactiveReason  = ''
        Enabled         = $enabled
        EnabledManagers = @($enabledManagers)
        IgnorePaths     = @($ignorePaths)
        ParseError      = $parseError
        Updates         = @()
    }
}

function Test-AlmRepositoryDependabotPipelineTask {
    <#
    .SYNOPSIS
        Tests whether a checked-in Azure DevOps pipeline invokes the Dependabot task.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$RepositoryRoot)

    $files = @(Get-AlmDiagnosticRepositoryFile -RepositoryRoot $RepositoryRoot | Where-Object { $_.Extension -in @('.yml', '.yaml') })
    foreach ($file in $files) {
        try { $content = Get-Content -LiteralPath $file.FullName -Raw }
        catch { continue }
        if ($content -match '(?im)^\s*(?:-\s*)?task\s*:\s*dependabot@[0-9]+') { return $true }
    }
    return $false
}

function Get-AlmDiagnosticRepositoryFile {
    <#
    .SYNOPSIS
        Lists repository files while skipping dependency, output and excluded directories.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][string[]]$ExcludePatterns = @()
    )

    $root = [System.IO.Path]::GetFullPath($RepositoryRoot)
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { return @() }
    $ignoredDirectories = @(
        '.alm4dataverse', '.git', '.terraform', 'TestResults', 'artifacts',
        'bin', 'build', 'coverage', 'dist', 'node_modules', 'obj', 'out'
    )
    $normalizedExcludes = @($ExcludePatterns | ForEach-Object { (([string]$_).Trim() -replace '\\', '/') })
    $files = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $stack.Push($root)
    while ($stack.Count -gt 0) {
        $directory = $stack.Pop()
        $relativeDirectory = [System.IO.Path]::GetRelativePath($root, $directory) -replace '\\', '/'
        if ([string]::IsNullOrWhiteSpace($relativeDirectory) -or $relativeDirectory -eq '.') { $relativeDirectory = '.' }
        $excluded = $false
        foreach ($pattern in $normalizedExcludes) {
            if ($relativeDirectory -like $pattern) { $excluded = $true; break }
        }
        if (-not $excluded) {
            foreach ($file in @(Get-ChildItem -LiteralPath $directory -File -ErrorAction SilentlyContinue)) { $files.Add($file) }
        }
        foreach ($child in @(Get-ChildItem -LiteralPath $directory -Directory -Force -ErrorAction SilentlyContinue)) {
            if (($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            if ($child.Name -in $ignoredDirectories) { continue }
            $stack.Push($child.FullName)
        }
    }
    return @($files.ToArray() | Sort-Object FullName)
}

function Get-AlmRepositoryDependencyUpdateTarget {
    <#
    .SYNOPSIS
        Builds detected technology locations for dependency update coverage.
    .DESCRIPTION
        Returns one target per manifest, workflow, action, dev container file,
        Dockerfile or Terraform file that a dependency update configuration should
        cover. npm workspace packages inherit ancestor workspace directories so a
        root update entry covers workspace members.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$Projects = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$ExcludePatterns = @()
    )

    $displayNames = @{
        'npm'            = 'npm'
        'nuget'          = '.NET / NuGet'
        'github-actions' = 'GitHub Actions'
        'gitlab-ci'      = 'GitLab CI'
        'devcontainers'  = 'Dev Container'
        'docker'         = 'Docker'
        'terraform'      = 'Terraform'
    }
    $targets = [System.Collections.Generic.List[object]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $workspaceDirectories = [System.Collections.Generic.List[string]]::new()
    foreach ($project in @($Projects)) {
        if ($null -eq $project -or [string]$project.Type -ne 'npm') { continue }
        $packagePath = Join-Path ([string]$project.Path) 'package.json'
        if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) { continue }
        try { $package = Get-Content -LiteralPath $packagePath -Raw | ConvertFrom-Json -AsHashtable -Depth 100 -ErrorAction Stop }
        catch { continue }
        if ($package -is [System.Collections.IDictionary] -and $package.Contains('workspaces') -and $null -ne $package['workspaces']) {
            $relative = ([string]$project.RelativePath).Replace('\', '/').Trim('/')
            if ([string]::IsNullOrWhiteSpace($relative)) { $relative = '.' }
            $workspaceDirectories.Add($relative)
        }
    }
    foreach ($project in @($Projects)) {
        if ($null -eq $project) { continue }
        $type = [string]$project.Type
        $key = if ($type -eq 'npm') { 'npm' } elseif ($type -eq 'dotnet') { 'nuget' } else { '' }
        if ([string]::IsNullOrWhiteSpace($key)) { continue }
        $directory = if ($type -eq 'dotnet') {
            [System.IO.Path]::GetRelativePath($RepositoryRoot, [string]$project.Directory).Replace('\', '/').Trim('/')
        }
        else {
            ([string]$project.RelativePath).Replace('\', '/').Trim('/')
        }
        if ([string]::IsNullOrWhiteSpace($directory)) { $directory = '.' }
        $evidence = if ($type -eq 'npm') {
            if ($directory -eq '.') { 'package.json' } else { "$directory/package.json" }
        }
        else { [string]$project.RelativePath }
        $coverageDirectories = [System.Collections.Generic.List[string]]::new()
        $coverageDirectories.Add($directory)
        if ($type -eq 'npm') {
            foreach ($workspace in $workspaceDirectories) {
                if ($workspace -eq '.' -or $directory -eq $workspace -or $directory.StartsWith("$workspace/")) {
                    if (-not $coverageDirectories.Contains($workspace)) { $coverageDirectories.Add($workspace) }
                }
            }
        }
        $dedupeKey = "$key|$directory|$evidence"
        if (-not $seen.Add($dedupeKey)) { continue }
        $targets.Add([pscustomobject]@{
                Key                 = $key
                DisplayName         = $displayNames[$key]
                Directory           = $directory
                Evidence            = $evidence
                CoverageDirectories = @($coverageDirectories.ToArray() | Select-Object -Unique)
            })
    }

    $files = @(Get-AlmDiagnosticRepositoryFile -RepositoryRoot $RepositoryRoot -ExcludePatterns $ExcludePatterns)
    $addTarget = {
        param([string]$Key, [string]$Directory, [string]$Evidence)
        $normalizedDirectory = ([string]$Directory).Replace('\', '/').Trim('/')
        if ([string]::IsNullOrWhiteSpace($normalizedDirectory)) { $normalizedDirectory = '.' }
        $dedupeKey = "$Key|$normalizedDirectory|$Evidence"
        if (-not $seen.Add($dedupeKey)) { return }
        $targets.Add([pscustomobject]@{
                Key                 = $Key
                DisplayName         = $displayNames[$Key]
                Directory           = $normalizedDirectory
                Evidence            = $Evidence
                CoverageDirectories = @($normalizedDirectory)
            })
    }

    $workflowsPath = Join-Path $RepositoryRoot '.github/workflows'
    if (Test-Path -LiteralPath $workflowsPath -PathType Container) {
        foreach ($workflow in @(Get-ChildItem -LiteralPath $workflowsPath -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in @('.yml', '.yaml') } | Sort-Object Name)) {
            $relative = [System.IO.Path]::GetRelativePath($RepositoryRoot, $workflow.FullName).Replace('\', '/')
            & $addTarget 'github-actions' '.' $relative
        }
    }
    foreach ($gitLabPipelineName in @('.gitlab-ci.yml', '.gitlab-ci.yaml')) {
        if (Test-Path -LiteralPath (Join-Path $RepositoryRoot $gitLabPipelineName) -PathType Leaf) {
            & $addTarget 'gitlab-ci' '.' $gitLabPipelineName
        }
    }
    foreach ($rootActionName in @('action.yml', 'action.yaml')) {
        $rootAction = Join-Path $RepositoryRoot $rootActionName
        if (Test-Path -LiteralPath $rootAction -PathType Leaf) { & $addTarget 'github-actions' '.' $rootActionName }
    }
    $actionsPath = Join-Path $RepositoryRoot '.github/actions'
    if (Test-Path -LiteralPath $actionsPath -PathType Container) {
        foreach ($actionFile in @(Get-ChildItem -LiteralPath $actionsPath -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -in @('action.yml', 'action.yaml') } | Sort-Object FullName)) {
            $relative = [System.IO.Path]::GetRelativePath($RepositoryRoot, $actionFile.FullName).Replace('\', '/')
            $directory = [System.IO.Path]::GetRelativePath($RepositoryRoot, $actionFile.DirectoryName).Replace('\', '/')
            & $addTarget 'github-actions' $directory $relative
        }
    }
    if (Test-Path -LiteralPath (Join-Path $RepositoryRoot '.devcontainer.json') -PathType Leaf) {
        & $addTarget 'devcontainers' '.' '.devcontainer.json'
    }
    $devcontainerPath = Join-Path $RepositoryRoot '.devcontainer'
    if (Test-Path -LiteralPath $devcontainerPath -PathType Container) {
        foreach ($devcontainerFile in @(Get-ChildItem -LiteralPath $devcontainerPath -Recurse -File -Filter 'devcontainer.json' -ErrorAction SilentlyContinue | Sort-Object FullName)) {
            $relative = [System.IO.Path]::GetRelativePath($RepositoryRoot, $devcontainerFile.FullName).Replace('\', '/')
            & $addTarget 'devcontainers' '.' $relative
        }
    }
    foreach ($file in $files) {
        $relative = [System.IO.Path]::GetRelativePath($RepositoryRoot, $file.FullName).Replace('\', '/')
        $directory = [System.IO.Path]::GetRelativePath($RepositoryRoot, $file.DirectoryName).Replace('\', '/')
        if ([string]::IsNullOrWhiteSpace($directory)) { $directory = '.' }
        if ($file.Name -ieq 'Dockerfile' -or $file.Extension -ieq '.dockerfile') {
            & $addTarget 'docker' $directory $relative
        }
        if ($file.Extension -ieq '.tf') {
            & $addTarget 'terraform' $directory $relative
        }
    }
    return @($targets.ToArray() | Sort-Object Key, Evidence)
}

function Get-AlmDiagnosticRenovateManager {
    <#
    .SYNOPSIS
        Maps a detected technology key to its Renovate manager name.
    #>
    param([Parameter(Mandatory)][string]$Key)

    switch ($Key) {
        'npm' { return 'npm' }
        'nuget' { return 'nuget' }
        'github-actions' { return 'github-actions' }
        'gitlab-ci' { return 'gitlabci' }
        'devcontainers' { return 'devcontainer' }
        'docker' { return 'dockerfile' }
        'terraform' { return 'terraform' }
    }
    return ''
}

function Test-AlmDiagnosticDirectoryCovered {
    <#
    .SYNOPSIS
        Tests whether a configured dependency update directory covers a target directory.
    #>
    param(
        [Parameter(Mandatory)][string]$TargetDirectory,
        [Parameter(Mandatory)][AllowEmptyString()][string]$ConfiguredDirectory
    )

    $target = ([string]$TargetDirectory).Trim().Replace('\', '/').Trim('/')
    if ([string]::IsNullOrWhiteSpace($target) -or $target -eq '.') { $target = '' }
    $configured = ([string]$ConfiguredDirectory).Trim().Replace('\', '/').Trim('/')
    if ([string]::IsNullOrWhiteSpace($configured) -or $configured -eq '.') { $configured = '' }
    if ($configured.Contains('*')) {
        $targetForMatch = if ([string]::IsNullOrWhiteSpace($target)) { '.' } else { $target }
        $pattern = if ([string]::IsNullOrWhiteSpace($configured)) { '.' } else { $configured }
        return $targetForMatch -like $pattern
    }
    return $target -ieq $configured
}

function Test-AlmDiagnosticRenovatePathIgnored {
    <#
    .SYNOPSIS
        Tests whether Renovate ignorePaths excludes a target evidence path.
    #>
    param(
        [Parameter()][AllowEmptyCollection()][string[]]$IgnorePaths = @(),
        [Parameter(Mandatory)][string]$Evidence,
        [Parameter(Mandatory)][string]$Directory
    )

    if (@($IgnorePaths).Count -eq 0) { return $false }
    $target = ([string]$Evidence).Trim().Replace('\', '/')
    $targetDirectory = ([string]$Directory).Trim().Replace('\', '/').Trim('/')
    $ignored = $false
    foreach ($rawPattern in @($IgnorePaths)) {
        if ([string]::IsNullOrWhiteSpace([string]$rawPattern)) { continue }
        $pattern = ([string]$rawPattern).Trim().Replace('\', '/')
        $negated = $pattern.StartsWith('!')
        if ($negated) { $pattern = $pattern.Substring(1) }
        $pattern = $pattern -replace '^\./', '' -replace '^/', ''
        $pattern = $pattern.TrimEnd('/')
        if ([string]::IsNullOrWhiteSpace($pattern)) { continue }
        $candidateMatches = ($target -like $pattern) -or ($target -like "$pattern/*")
        if (-not [string]::IsNullOrWhiteSpace($targetDirectory) -and $targetDirectory -ne '.') {
            $candidateMatches = $candidateMatches -or ($targetDirectory -like $pattern) -or ($targetDirectory -like "$pattern/*")
        }
        if ($candidateMatches) { $ignored = -not $negated }
    }
    return $ignored
}

function Get-AlmDiagnosticDependencyUpdateCoverage {
    <#
    .SYNOPSIS
        Evaluates which detected technologies have an enabled update configuration.
    .DESCRIPTION
        Combines Dependabot and Renovate configuration evidence into one coverage
        result per detected technology. Covered technologies have no finding;
        uncovered ones carry the first uncovered location, its count and the
        reason the checked-in configurations do not cover it.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Targets = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$Configurations = @(),
        [Parameter()][AllowEmptyString()][string]$Platform = ''
    )

    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($group in @($Targets | Group-Object -Property Key)) {
        $items = @($group.Group | Sort-Object Evidence)
        $first = $items[0]
        $uncovered = [System.Collections.Generic.List[object]]::new()
        foreach ($target in $items) {
            $covered = $false
            foreach ($configuration in @($Configurations)) {
                if ($null -eq $configuration) { continue }
                if (-not [bool](Get-AlmDiagnosticPropertyValue -InputObject $configuration -PropertyName 'Active')) { continue }
                if (-not [string]::IsNullOrWhiteSpace([string](Get-AlmDiagnosticPropertyValue -InputObject $configuration -PropertyName 'ParseError'))) { continue }
                $tool = [string](Get-AlmDiagnosticPropertyValue -InputObject $configuration -PropertyName 'Tool')
                if ($tool -eq 'Renovate') {
                    if (-not [bool](Get-AlmDiagnosticPropertyValue -InputObject $configuration -PropertyName 'Enabled')) { continue }
                    $manager = Get-AlmDiagnosticRenovateManager -Key ([string]$target.Key)
                    $managers = @((Get-AlmDiagnosticPropertyValue -InputObject $configuration -PropertyName 'EnabledManagers') | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
                    if ($managers.Count -gt 0 -and @($managers | Where-Object { [string]$_ -ieq $manager }).Count -eq 0) { continue }
                    if (Test-AlmDiagnosticRenovatePathIgnored -IgnorePaths @((Get-AlmDiagnosticPropertyValue -InputObject $configuration -PropertyName 'IgnorePaths')) -Evidence ([string]$target.Evidence) -Directory ([string]$target.Directory)) { continue }
                    $covered = $true
                    break
                }
                if ($tool -eq 'Dependabot') {
                    foreach ($update in @((Get-AlmDiagnosticPropertyValue -InputObject $configuration -PropertyName 'Updates'))) {
                        if ($null -eq $update) { continue }
                        if ([string]$update.Ecosystem -ine [string]$target.Key) { continue }
                        if (-not [bool]$update.Enabled) { continue }
                        foreach ($configuredDirectory in @($update.Directories)) {
                            foreach ($targetDirectory in @($target.CoverageDirectories)) {
                                if (Test-AlmDiagnosticDirectoryCovered -TargetDirectory ([string]$targetDirectory) -ConfiguredDirectory ([string]$configuredDirectory)) {
                                    $covered = $true
                                    break
                                }
                            }
                            if ($covered) { break }
                        }
                        if ($covered) { break }
                    }
                    if ($covered) { break }
                }
            }
            if (-not $covered) { $uncovered.Add($target) }
        }

        if ($uncovered.Count -eq 0) {
            $results.Add([pscustomobject]@{
                    Key            = [string]$first.Key
                    DisplayName    = [string]$first.DisplayName
                    Evidence       = [string]$first.Evidence
                    IsCovered      = $true
                    Reason         = ''
                    UncoveredCount = 0
                })
            continue
        }

        $bad = $uncovered[0]
        $reasons = [System.Collections.Generic.List[string]]::new()
        if (@($Configurations | Where-Object { $null -ne $_ }).Count -eq 0) {
            $suffix = if ([string]::IsNullOrWhiteSpace($Platform)) { '' } else { " for $Platform" }
            $reasons.Add("no Dependabot or Renovate configuration was found$suffix.")
        }
        else {
            foreach ($configuration in @($Configurations)) {
                if ($null -eq $configuration) { continue }
                $tool = [string]$configuration.Tool
                $path = [string]$configuration.Path
                if (-not [string]::IsNullOrWhiteSpace([string]$configuration.ParseError)) {
                    $reasons.Add("$tool configuration '$path' could not be read: $($configuration.ParseError)")
                    continue
                }
                if (-not [bool]$configuration.Active) {
                    $reasons.Add("$tool configuration '$path' is not active: $($configuration.InactiveReason)")
                    continue
                }
                if ($tool -eq 'Renovate') {
                    if (-not [bool]$configuration.Enabled) {
                        $reasons.Add("Renovate configuration '$path' sets enabled = false")
                        continue
                    }
                    $manager = Get-AlmDiagnosticRenovateManager -Key ([string]$bad.Key)
                    $managers = @($configuration.EnabledManagers | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
                    if ($managers.Count -gt 0 -and @($managers | Where-Object { [string]$_ -ieq $manager }).Count -eq 0) {
                        $reasons.Add("Renovate configuration '$path' does not enable the '$manager' manager")
                        continue
                    }
                    if (Test-AlmDiagnosticRenovatePathIgnored -IgnorePaths @($configuration.IgnorePaths) -Evidence ([string]$bad.Evidence) -Directory ([string]$bad.Directory)) {
                        $reasons.Add("Renovate configuration '$path' ignores '$($bad.Evidence)'")
                        continue
                    }
                    $reasons.Add("Renovate configuration '$path' does not cover '$($bad.Evidence)'")
                    continue
                }
                if ($tool -eq 'Dependabot') {
                    $matching = @($configuration.Updates | Where-Object { $null -ne $_ -and [string]$_.Ecosystem -ieq [string]$bad.Key })
                    if ($matching.Count -eq 0) {
                        $reasons.Add("Dependabot configuration '$path' has no '$($bad.Key)' update entry")
                        continue
                    }
                    $enabled = @($matching | Where-Object { [bool]$_.Enabled })
                    if ($enabled.Count -eq 0) {
                        $details = @($matching | ForEach-Object { [string]$_.DisableReason } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
                        $detailText = if ($details.Count -gt 0) { " ($($details -join '; '))" } else { '' }
                        $reasons.Add("Dependabot configuration '$path' has no enabled '$($bad.Key)' update entry$detailText")
                        continue
                    }
                    $reasons.Add("Dependabot configuration '$path' does not cover directory '$($bad.Directory)' for the '$($bad.Key)' ecosystem")
                }
            }
        }
        if ($reasons.Count -eq 0) { $reasons.Add('no enabled dependency update configuration covers it.') }
        $results.Add([pscustomobject]@{
                Key            = [string]$first.Key
                DisplayName    = [string]$first.DisplayName
                Evidence       = [string]$bad.Evidence
                Directory      = [string]$bad.Directory
                IsCovered      = $false
                Reason         = ($reasons -join '; ')
                UncoveredCount = $uncovered.Count
            })
    }
    return @($results.ToArray() | Sort-Object Key)
}

function Get-AlmRepositoryDependencyUpdateFact {
    <#
    .SYNOPSIS
        Collects dependency update configuration coverage from repository files.
    .DESCRIPTION
        Recognizes Dependabot and Renovate configurations for the repository's
        configured Git platform, then checks each detected technology location
        for an enabled update entry or manager. It reads checked-in files only
        and never contacts GitHub, Azure DevOps or Renovate.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$Projects = @()
    )

    $application = Get-AlmDiagnosticApplicationConfiguration -Configuration $Configuration
    $providerValue = ([string](Get-AlmDiagnosticPropertyValue -InputObject $application -PropertyName 'provider')).Trim()
    $platform = ''
    if ($providerValue -match '^(?i:github)$') { $platform = 'GitHub' }
    elseif ($providerValue -match '^(?i:azdo|azure.?devops)$') { $platform = 'Azure DevOps' }
    elseif ($providerValue -match '^(?i:gitlab)$') { $platform = 'GitLab' }

    $excludePatterns = @()
    if ($null -ne $Configuration -and $Configuration -is [System.Collections.IDictionary]) {
        try {
            $settings = Get-AlmStaticAnalysisSettings -Config $Configuration
            $excludePatterns = @($settings.exclude)
        }
        catch {
            # Configuration validation reports malformed staticAnalysis settings.
            $null = $_
        }
    }
    $targets = @(Get-AlmRepositoryDependencyUpdateTarget -RepositoryRoot $RepositoryRoot -Projects $Projects -ExcludePatterns $excludePatterns)
    if ($targets.Count -eq 0) { return @() }

    $configurations = [System.Collections.Generic.List[object]]::new()
    $renovate = Get-AlmRenovateConfiguration -RepositoryRoot $RepositoryRoot
    if ($null -ne $renovate) { $configurations.Add($renovate) }

    $githubFile = ''
    foreach ($candidate in @('.github/dependabot.yml', '.github/dependabot.yaml')) {
        if (Test-Path -LiteralPath (Join-Path $RepositoryRoot ($candidate -replace '/', [System.IO.Path]::DirectorySeparatorChar)) -PathType Leaf) { $githubFile = $candidate; break }
    }
    $azdoFile = ''
    foreach ($candidate in @('.azuredevops/dependabot.yml', '.azuredevops/dependabot.yaml')) {
        if (Test-Path -LiteralPath (Join-Path $RepositoryRoot ($candidate -replace '/', [System.IO.Path]::DirectorySeparatorChar)) -PathType Leaf) { $azdoFile = $candidate; break }
    }
    $dependabotFiles = [System.Collections.Generic.List[object]]::new()
    if ($platform -eq 'GitHub') {
        if (-not [string]::IsNullOrWhiteSpace($githubFile)) {
            $dependabotFiles.Add([pscustomobject]@{ Path = $githubFile; Active = $true; InactiveReason = '' })
        }
    }
    elseif ($platform -eq 'Azure DevOps') {
        $hasTask = Test-AlmRepositoryDependabotPipelineTask -RepositoryRoot $RepositoryRoot
        foreach ($candidate in @($githubFile, $azdoFile)) {
            if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
            if ($hasTask) {
                $dependabotFiles.Add([pscustomobject]@{ Path = $candidate; Active = $true; InactiveReason = '' })
            }
            else {
                $dependabotFiles.Add([pscustomobject]@{
                        Path           = $candidate
                        Active         = $false
                        InactiveReason = 'no checked-in Azure DevOps pipeline runs the dependabot task.'
                    })
            }
        }
    }
    elseif ($platform -eq 'GitLab') {
        # GitLab dependency updates use Renovate or GitLab dependency scanning.
        # A GitHub Dependabot file is not active on GitLab.
        if (-not [string]::IsNullOrWhiteSpace($githubFile)) {
            $dependabotFiles.Add([pscustomobject]@{
                    Path           = $githubFile
                    Active         = $false
                    InactiveReason = 'GitHub Dependabot configuration is not active on GitLab.'
                })
        }
    }
    else {
        if (-not [string]::IsNullOrWhiteSpace($githubFile)) {
            $dependabotFiles.Add([pscustomobject]@{ Path = $githubFile; Active = $true; InactiveReason = '' })
        }
        if (-not [string]::IsNullOrWhiteSpace($azdoFile)) {
            $hasTask = Test-AlmRepositoryDependabotPipelineTask -RepositoryRoot $RepositoryRoot
            if ($hasTask) {
                $dependabotFiles.Add([pscustomobject]@{ Path = $azdoFile; Active = $true; InactiveReason = '' })
            }
            else {
                $dependabotFiles.Add([pscustomobject]@{
                        Path           = $azdoFile
                        Active         = $false
                        InactiveReason = 'no checked-in Azure DevOps pipeline runs the dependabot task.'
                    })
            }
        }
    }
    foreach ($entry in $dependabotFiles) {
        $parseError = ''
        $updates = @()
        try {
            $content = Get-Content -LiteralPath (Join-Path $RepositoryRoot ($entry.Path -replace '/', [System.IO.Path]::DirectorySeparatorChar)) -Raw
            $parsed = ConvertFrom-AlmDependabotConfiguration -Content $content
            $parseError = [string]$parsed.ParseError
            $updates = @($parsed.Updates)
        }
        catch {
            $parseError = $_.Exception.Message
        }
        $configurations.Add([pscustomobject]@{
                Tool            = 'Dependabot'
                Path            = $entry.Path
                Active          = $entry.Active
                InactiveReason  = $entry.InactiveReason
                Enabled         = $true
                EnabledManagers = @()
                IgnorePaths     = @()
                ParseError      = $parseError
                Updates         = @($updates)
            })
    }
    return @(Get-AlmDiagnosticDependencyUpdateCoverage -Targets $targets -Configurations @($configurations.ToArray()) -Platform $platform)
}

function Test-AlmDiagnosticNpmPlaceholderTestScript {
    <#
    .SYNOPSIS
        Tests whether package.json scripts.test is blank or the npm init placeholder.
    #>
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Script)

    if ([string]::IsNullOrWhiteSpace($Script)) { return $true }
    $trimmed = $Script.Trim()
    if ($trimmed -match '(?i)no test specified') { return $true }
    return ($trimmed -match '^(?i:exit\s+1)$')
}

function Test-AlmDiagnosticNpmProjectTest {
    <#
    .SYNOPSIS
        Tests whether an npm project has a test script or common test files.
    .DESCRIPTION
        Accepts a non-placeholder package.json scripts.test command or a file
        with a test/spec/cypress name or inside a common test directory. Test
        files inside node_modules and generated output directories are ignored.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ProjectDirectory,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Package
    )

    $scripts = Get-AlmDiagnosticPropertyValue -InputObject $Package -PropertyName 'scripts'
    if ($scripts -is [System.Collections.IDictionary]) {
        $testScript = [string](Get-AlmDiagnosticPropertyValue -InputObject $scripts -PropertyName 'test')
        if (-not (Test-AlmDiagnosticNpmPlaceholderTestScript -Script $testScript)) { return $true }
    }
    $ignoredDirectories = @(
        '.alm4dataverse', '.git', '.terraform', 'TestResults', 'artifacts',
        'bin', 'build', 'coverage', 'dist', 'node_modules', 'obj', 'out'
    )
    $testDirectoryNames = @('__tests__', 'test', 'tests', 'spec', 'specs')
    $scriptExtensions = @('.js', '.jsx', '.ts', '.tsx', '.mjs', '.cjs', '.mts', '.cts', '.vue', '.svelte', '.html')
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $stack.Push($ProjectDirectory)
    while ($stack.Count -gt 0) {
        $directory = $stack.Pop()
        foreach ($file in @(Get-ChildItem -LiteralPath $directory -File -ErrorAction SilentlyContinue)) {
            if ($file.Name -match '(?i)\.(?:test|spec|cy)\.[^.]+$') { return $true }
            $relative = [System.IO.Path]::GetRelativePath($ProjectDirectory, $file.FullName).Replace('\', '/')
            $segments = @($relative -split '/')
            if ($segments.Count -gt 1 -and $scriptExtensions -contains $file.Extension.ToLowerInvariant()) {
                foreach ($segment in @($segments[0..($segments.Count - 2)])) {
                    if ($segment -in $testDirectoryNames) { return $true }
                }
            }
        }
        foreach ($child in @(Get-ChildItem -LiteralPath $directory -Directory -Force -ErrorAction SilentlyContinue)) {
            if (($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            if ($child.Name -in $ignoredDirectories) { continue }
            $stack.Push($child.FullName)
        }
    }
    return $false
}

function Test-AlmDiagnosticDotnetTestProject {
    <#
    .SYNOPSIS
        Tests whether an MSBuild project is a test project.
    .DESCRIPTION
        Recognizes IsTestProject=true and common test SDK or framework package
        references from the project, ancestor build props and packages.config.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]$Model,
        [Parameter()][AllowEmptyCollection()][string[]]$PackageConfigIds = @()
    )

    $isTestProperty = if ($Model.Properties.ContainsKey('IsTestProject')) { ([string]$Model.Properties['IsTestProject']).Trim() } else { '' }
    if ($isTestProperty -match '^(?i:true)$') { return $true }
    $packageNames = @($Model.PackageReferences) + @($Model.AnalyzerIncludes) + @($PackageConfigIds)
    foreach ($packageName in @($packageNames)) {
        if ([string]::IsNullOrWhiteSpace([string]$packageName)) { continue }
        if ([string]$packageName -match '^(?i:Microsoft\.NET\.Test\.Sdk)$' -or
            [string]$packageName -match '^(?i:xunit(?:\.|$))' -or
            [string]$packageName -match '^(?i:NUnit(?:\.|$)|nunit$)' -or
            [string]$packageName -match '^(?i:MSTest\.)' -or
            [string]$packageName -match '^(?i:Microsoft\.VisualStudio\.TestPlatform\.TestFramework)' -or
            [string]$packageName -match '^(?i:TUnit(?:\.|$))' -or
            [string]$packageName -match '^(?i:bunit(?:\.|$))' -or
            [string]$packageName -match '^(?i:Microsoft\.Playwright\.(?:NUnit|MSTest|Xunit))') {
            return $true
        }
    }
    return $false
}

function Test-AlmDiagnosticDotnetTestAttribute {
    <#
    .SYNOPSIS
        Tests whether a dotnet project source tree contains common test attributes.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$ProjectDirectory)

    if (-not (Test-Path -LiteralPath $ProjectDirectory -PathType Container)) { return $false }
    $ignoredDirectories = @(
        '.alm4dataverse', '.git', '.terraform', 'TestResults', 'artifacts',
        'bin', 'build', 'coverage', 'dist', 'node_modules', 'obj', 'out'
    )
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $stack.Push($ProjectDirectory)
    while ($stack.Count -gt 0) {
        $directory = $stack.Pop()
        foreach ($file in @(Get-ChildItem -LiteralPath $directory -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in @('.cs', '.vb', '.fs') })) {
            try { $content = Get-Content -LiteralPath $file.FullName -Raw -ErrorAction Stop }
            catch { continue }
            if ($content -match '(?i)(?:\[\s*(?:Fact|Theory|Test|TestCase|TestMethod|DataTestMethod)\b|<\s*(?:Fact|Theory|Test|TestCase|TestMethod|DataTestMethod)\s*>)') {
                return $true
            }
        }
        foreach ($child in @(Get-ChildItem -LiteralPath $directory -Directory -Force -ErrorAction SilentlyContinue)) {
            if (($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            if ($child.Name -in $ignoredDirectories) { continue }
            $stack.Push($child.FullName)
        }
    }
    return $false
}

function Get-AlmRepositoryProjectTestFact {
    <#
    .SYNOPSIS
        Collects test evidence for detected npm and dotnet projects.
    .DESCRIPTION
        Reads package.json files, MSBuild models, test project references and
        source attributes without running tests. Workspace root package.json
        files that declare workspaces are skipped because their member projects
        are evaluated separately. Malformed project files are skipped so the
        existing static analysis invalid-file rules own those findings.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$Projects = @(),
        [Parameter()][AllowEmptyString()][string]$DotnetBuildPropsFile = 'Directory.Build.props'
    )

    $facts = [System.Collections.Generic.List[object]]::new()
    $dotnetProjects = [System.Collections.Generic.List[object]]::new()
    $propsFile = if ([string]::IsNullOrWhiteSpace($DotnetBuildPropsFile)) { 'Directory.Build.props' } else { $DotnetBuildPropsFile }
    foreach ($project in @($Projects)) {
        if ($null -eq $project) { continue }
        if ([string]$project.Type -eq 'npm') {
            $packagePath = Join-Path ([string]$project.Path) 'package.json'
            try { $package = Get-Content -LiteralPath $packagePath -Raw | ConvertFrom-Json -AsHashtable -Depth 100 -ErrorAction Stop }
            catch { continue }
            if ($package -isnot [System.Collections.IDictionary]) { continue }
            if ($package.Contains('workspaces') -and $null -ne $package['workspaces']) { continue }
            $facts.Add([pscustomobject]@{
                    Type    = 'npm'
                    Project = [string]$project.RelativePath
                    HasTests = [bool](Test-AlmDiagnosticNpmProjectTest -ProjectDirectory ([string]$project.Path) -Package $package)
                })
            continue
        }
        if ([string]$project.Type -ne 'dotnet') { continue }
        try {
            $model = Get-AlmStaticAnalysisMsBuildModel -ProjectPath ([string]$project.Path) -SourceDirectory $RepositoryRoot -BuildPropsFile $propsFile
        }
        catch {
            continue
        }
        $packageConfigIds = [System.Collections.Generic.List[string]]::new()
        $packageConfigPath = Join-Path ([string]$project.Directory) 'packages.config'
        if (Test-Path -LiteralPath $packageConfigPath -PathType Leaf) {
            try {
                $packageConfig = [xml](Get-Content -LiteralPath $packageConfigPath -Raw)
                foreach ($node in @($packageConfig.SelectNodes("//*[local-name()='package']"))) {
                    foreach ($attribute in @($node.Attributes)) {
                        if ($attribute.LocalName -ieq 'id' -and -not [string]::IsNullOrWhiteSpace($attribute.Value)) {
                            $packageConfigIds.Add($attribute.Value.Trim())
                            break
                        }
                    }
                }
            }
            catch {
                # The static analysis invalid packages.config rule owns malformed legacy files.
                $null = $_
            }
        }
        $isTest = Test-AlmDiagnosticDotnetTestProject -Model $model -PackageConfigIds @($packageConfigIds.ToArray())
        $references = [System.Collections.Generic.List[string]]::new()
        foreach ($include in @($model.ProjectReferences)) {
            foreach ($part in @(([string]$include) -split ';')) {
                $reference = $part.Trim().Replace('\', '/')
                if ([string]::IsNullOrWhiteSpace($reference) -or $reference.Contains('$(')) { continue }
                try {
                    $reachable = [System.IO.Path]::GetFullPath((Join-Path ([string]$project.Directory) ($reference -replace '/', [System.IO.Path]::DirectorySeparatorChar)))
                    $references.Add($reachable)
                }
                catch {
                    continue
                }
            }
        }
        $dotnetProjects.Add([pscustomobject]@{
                Project    = $project
                FullPath   = [System.IO.Path]::GetFullPath([string]$project.Path)
                IsTest     = [bool]$isTest
                References = @($references.ToArray())
            })
    }

    $testedProjectPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $dotnetProjects) {
        if (-not [bool]$entry.IsTest) { continue }
        foreach ($referencePath in @($entry.References)) {
            [void]$testedProjectPaths.Add([System.IO.Path]::GetFullPath($referencePath))
        }
    }
    foreach ($entry in $dotnetProjects) {
        if ([bool]$entry.IsTest) { continue }
        $hasTests = $testedProjectPaths.Contains([System.IO.Path]::GetFullPath($entry.FullPath))
        if (-not $hasTests) {
            $hasTests = Test-AlmDiagnosticDotnetTestAttribute -ProjectDirectory ([string]$entry.Project.Directory)
        }
        $facts.Add([pscustomobject]@{
                Type     = 'dotnet'
                Project  = [string]$entry.Project.RelativePath
                HasTests = [bool]$hasTests
            })
    }
    return @($facts.ToArray() | Sort-Object Type, Project)
}

function Get-AlmRepositoryDiagnosticFact {
    <#
    .SYNOPSIS
        Collects repository-only facts for shared diagnostics.
    .DESCRIPTION
        BUILD uses this snapshot to run rules without Dataverse, Entra or network
        access. Component candidates come only from checked-in unpacked solutions.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][string]$DefaultsPath = ''
    )

    $solutions = @(Get-AlmDiagnosticConfigurationSolution -Configuration $Configuration)
    $application = Get-AlmDiagnosticApplicationConfiguration -Configuration $Configuration
    $defaults = if ($null -ne $Configuration -and $Configuration.Contains('_defaults') -and $Configuration['_defaults'] -is [System.Collections.IDictionary]) {
        $Configuration['_defaults']
    }
    else {
        $scriptRoot = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
        $candidates = @()
        if (-not [string]::IsNullOrWhiteSpace($DefaultsPath)) { $candidates += $DefaultsPath }
        $candidates += @(
            (Join-Path (Split-Path -Parent (Split-Path -Parent $scriptRoot)) 'alm-config-defaults.psd1')
            (Join-Path (Split-Path -Parent $RepositoryRoot) 'alm-config-defaults.psd1')
        )
        $defaultsFile = @($candidates | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1)
        if ($defaultsFile.Count -gt 0) { Import-PowerShellDataFile -LiteralPath $defaultsFile[0] } else { $null }
    }
    $staticAnalysisIssues = $null
    if (Get-Command -Name 'Get-AlmStaticAnalysisCompliance' -ErrorAction SilentlyContinue) {
        try {
            $staticAnalysisSettings = Get-AlmStaticAnalysisSettings -Config $Configuration
            if ($staticAnalysisSettings.ecosystems.Count -eq 0) {
                $staticAnalysisIssues = @()
            }
            else {
                $compliance = Get-AlmStaticAnalysisCompliance -Config $Configuration -SourceDirectory $RepositoryRoot
                $staticAnalysisIssues = @($compliance.Issues)
            }
        }
        catch {
            $staticAnalysisIssues = $null
        }
    }

    $environmentVariableFacts = Get-AlmDiagnosticSolutionEnvironmentVariableFact -RepositoryRoot $RepositoryRoot -SolutionEntries $solutions
    $projectTestFacts = $null
    $dependencyUpdateCoverage = $null
    if (Get-Command -Name 'Get-AlmRepositoryProject' -ErrorAction SilentlyContinue) {
        try {
            $repositoryProjects = @(Get-AlmRepositoryProject -Config $Configuration -SourceDirectory $RepositoryRoot)
            $dotnetBuildPropsFile = 'Directory.Build.props'
            if ($null -ne $Configuration -and $Configuration -is [hashtable]) {
                try {
                    $projectSettings = Get-AlmStaticAnalysisSettings -Config $Configuration
                    if ($projectSettings.ecosystems.ContainsKey('dotnet')) {
                        $dotnetBuildPropsFile = [string]$projectSettings.ecosystems.dotnet.buildPropsFile
                    }
                }
                catch {
                    # Configuration validation reports malformed staticAnalysis settings.
                    $null = $_
                }
            }
            $projectTestFacts = @(Get-AlmRepositoryProjectTestFact -RepositoryRoot $RepositoryRoot -Projects $repositoryProjects -DotnetBuildPropsFile $dotnetBuildPropsFile)
            $dependencyUpdateCoverage = @(Get-AlmRepositoryDependencyUpdateFact -Configuration $Configuration -RepositoryRoot $RepositoryRoot -Projects $repositoryProjects)
        }
        catch {
            $projectTestFacts = $null
            $dependencyUpdateCoverage = $null
        }
    }
    return @{
        ComponentCandidates      = @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $RepositoryRoot -SolutionEntries $solutions)
        ApplicationConfiguration = $application
        SharedDefaults           = $defaults
        SharedDefaultsAvailable  = ($null -ne $defaults)
        ManagedIdentityCatalog   = @(Get-AlmManagedIdentityDiagnosticCatalog -Configuration $Configuration -RepositoryRoot $RepositoryRoot)
        CmrMetadata              = @(Get-AlmDiagnosticCmrMetadataFact -ApplicationConfiguration $application -RepositoryRoot $RepositoryRoot)
        ScriptWebResourceCandidates = @(Get-AlmSolutionScriptWebResourceCandidate -RepositoryRoot $RepositoryRoot -SolutionEntries $solutions)
        EnvironmentVariableDefinitions    = @($environmentVariableFacts.Definitions)
        EnvironmentVariableValueComponents = @($environmentVariableFacts.ValueComponents)
        HookStages               = @(Get-AlmConfigurationHookStageName)
        StaticAnalysisIssues     = $staticAnalysisIssues
        ProjectTestFacts         = $projectTestFacts
        DependencyUpdateCoverage = $dependencyUpdateCoverage
    }
}