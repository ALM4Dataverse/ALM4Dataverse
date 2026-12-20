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

    foreach ($group in @($groups.Values)) {
        $items = @($group)
        if ($items.Count -eq 0) { continue }
        $first = $items[0]
        $destination = "WebResources\$($first.GroupName.Replace('/', '\'))"
        $matchTokens = @($items | ForEach-Object { $_.Name; $_.GroupName } | Select-Object -Unique)
        $displayName = if ([string]::IsNullOrWhiteSpace([string]$first.DisplayName)) { $first.GroupName } else { [string]$first.DisplayName }
        $Candidates.Add([pscustomobject]@{
                Id                 = ''
                SolutionId         = ''
                SolutionName       = $SolutionName
                Kind               = 'Web resource bundle'
                Name               = [string]$first.GroupName
                DisplayName        = "$displayName ($($items.Count) resource$(if ($items.Count -eq 1) { '' } else { 's' }))"
                Destination        = $destination
                MatchTokens        = $matchTokens
                ComponentType      = 61
                IsMapped           = $false
                Mapping            = $null
                Source             = 'SolutionFile'
                ProvidedInSolution = Test-Path -LiteralPath (Join-Path $SolutionPath ($destination -replace '[\\/]', [System.IO.Path]::DirectorySeparatorChar))
            })
    }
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
            $path = [string]$configuredPath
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

function Get-AlmConfigurationWarningDocumentationUrl {
    <#
    .SYNOPSIS
        Returns the canonical documentation link for one warning ID.
    #>
    param([Parameter(Mandatory)][string]$Code)

    $relativePath = switch ($Code) {
        'ALM-WARN-001' { 'warnings/alm-warn-001-unmapped-solution-component.md' }
        'ALM-WARN-002' { 'warnings/alm-warn-002-unsupported-configuration-setting.md' }
        'ALM-WARN-003' { 'warnings/alm-warn-003-runtime-dependency-advisory.md' }
        default { '' }
    }
    if ([string]::IsNullOrWhiteSpace($relativePath)) { return 'https://github.com/ALM4Dataverse/ALM4Dataverse/blob/main/docs/config/configuration-warnings.md' }
    return "https://github.com/ALM4Dataverse/ALM4Dataverse/blob/main/docs/config/$relativePath"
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
        'workarounds'                      = 'Managed'
        'sharepointpnp'                    = 'Managed'
        'fabric'                           = 'Managed'
        'fabricCliVersion'                 = 'Managed'
        'importTimeoutSeconds'             = 'Managed'
        'buildValidation'                  = 'Managed'
        'solutionCheck'                    = 'Managed'
        'warningSuppressions'              = 'Managed'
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
        'dataMigrations'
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

    $findings = [System.Collections.Generic.List[object]]::new()
    $add = {
        param([string]$Key, [string]$Message)
        $findings.Add([pscustomobject]@{
                Code              = 'ALM-WARN-003'
                Title             = 'Runtime dependency advisory'
                Severity          = 'Warning'
                SolutionName      = ''
                ComponentKind     = 'Runtime dependency'
                ComponentName     = $Key
                Message           = $Message
                Fix               = "Review $Key in alm-config.psd1 or reset it to inherit the shared default in guided setup."
                Source            = 'Configuration'
                DocumentationUrl  = Get-AlmConfigurationWarningDocumentationUrl -Code 'ALM-WARN-003'
            })
    }

    foreach ($tool in @(
            @{ Key = 'pacCliVersion'; Kind = 'PacCliVersion'; Label = 'PAC CLI' }
            @{ Key = 'nodeVersion'; Kind = 'NodeVersion'; Label = 'Node.js' }
            @{ Key = 'azureCliVersion'; Kind = 'AzureCliVersion'; Label = 'Azure CLI' }
            @{ Key = 'bicepCliVersion'; Kind = 'BicepCliVersion'; Label = 'Bicep CLI' }
            @{ Key = 'terraformCliVersion'; Kind = 'TerraformCliVersion'; Label = 'Terraform CLI' }
        )) {
        $hasOverride = $ApplicationConfiguration.Contains($tool.Key) -and $null -ne $ApplicationConfiguration[$tool.Key] -and -not [string]::IsNullOrWhiteSpace([string]$ApplicationConfiguration[$tool.Key])
        if ($hasOverride) {
            $value = [string]$ApplicationConfiguration[$tool.Key]
            if ($null -ne (Get-AlmRuntimeDependencyVersionError -Kind $tool.Kind -Value $value)) { continue }
            $defaultValue = if ($SharedDefaults.Contains($tool.Key)) { [string]$SharedDefaults[$tool.Key] } else { '' }
            if ($value.Trim() -ne $defaultValue.Trim()) {
                $message = if ($tool.Kind -eq 'NodeVersion') {
                    "Node.js is overridden to '$value' instead of inheriting the shared default '$defaultValue'. Only BUILD and IMPORT install it when solutions configure Code Apps, and the first job may download it when the tools cache misses."
                }
                elseif ($tool.Kind -eq 'PacCliVersion') {
                    "PAC CLI is overridden to '$value' instead of inheriting the shared default '$defaultValue'. BUILD records the installed version in scriptDependencies.lock.json, and every job that runs the dependency installer may download it when the tools cache misses."
                }
                else {
                    "$($tool.Label) is overridden to '$value' instead of inheriting the shared default '$defaultValue'. Every job that runs the dependency installer uses this override and BUILD records the resolved version in scriptDependencies.lock.json."
                }
                & $add $tool.Key $message
            }
        }
        elseif (($tool.Kind -in @('PacCliVersion', 'NodeVersion')) -and (-not $SharedDefaults.Contains($tool.Key) -or [string]::IsNullOrWhiteSpace([string]$SharedDefaults[$tool.Key]))) {
            $message = if ($tool.Kind -eq 'NodeVersion') {
                'Neither the application configuration nor the shared defaults set nodeVersion. BUILD and IMPORT fail when a solution configures Code Apps, and UI tests that require Node.js cannot run.'
            }
            else {
                'Neither the application configuration nor the shared defaults pin PAC CLI, so each job resolves the latest stable release.'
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
                    "PowerShell module '$entryName' is not provided by the shared defaults. Every job that runs the dependency installer downloads or installs it, and BUILD records the resolved version in scriptDependencies.lock.json."
                }
                else {
                    "NuGet package '$entryName' is not provided by the shared defaults. Every job downloads it unless the tools cache has that exact version."
                }
                & $add $mapEntry.Key $message
                continue
            }
            $sharedValue = [string]$defaults[$entryName]
            if ($mapEntry.Kind -eq 'ScriptDependency' -and ($value.Trim() -eq '' -or $value.Trim() -eq 'prerelease' -or $null -eq (ConvertTo-AlmRuntimeDependencyNumericVersion -Value $value))) {
                if ($value.Trim() -ne 'prerelease') {
                    & $add $mapEntry.Key "PowerShell module '$entryName' uses the floating selector '$value'; the selected release must still meet the shared minimum '$sharedValue', and the exact version is recorded only when BUILD writes scriptDependencies.lock.json."
                }
                continue
            }
            if ($value.Trim() -ne $sharedValue.Trim()) {
                $message = if ($mapEntry.Kind -eq 'ScriptDependency') {
                    "PowerShell module '$entryName' overrides the shared default '$sharedValue' with '$value'. Every job that runs the dependency installer uses it; the tools cache is keyed by version."
                }
                else {
                    "NuGet package '$entryName' overrides the shared default '$sharedValue' with '$value'. The tools cache is keyed by version, so the first job with the new version downloads it."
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
        return [pscustomobject]@{ Entry = $null; Issue = "has invalid warning ID '$rawId'. Use a documented ALM-WARN-NNN ID or '*'." }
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

    return @(
        [pscustomobject]@{
            Code          = 'ALM-WARN-001'
            Title         = 'Unmapped solution component'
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
                    $solutionName = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'SolutionName')
                    $kind = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Kind')
                    $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'DisplayName')
                    if ([string]::IsNullOrWhiteSpace($name)) {
                        $name = [string](Get-AlmDiagnosticPropertyValue -InputObject $candidate -PropertyName 'Name')
                    }
                    if ([string]::IsNullOrWhiteSpace($name)) { $name = 'unknown component' }

                    $message = switch ($kind) {
                        'Code App' { "Solution '$solutionName' includes Code App '$name', but no codeApps entry points to a project whose power.config.json appDisplayName matches it." }
                        'Code Site' { "Solution '$solutionName' includes Code Site '$name', but no codeSites entry points to a project whose powerpages.config.json siteName matches it." }
                        default { "Solution '$solutionName' includes $kind '$name', but no mappings entry covers it." }
                    }
                    $fix = switch ($kind) {
                        'Code App' { "Add the Code App project to solutions[].codeApps in guided setup (Configure plug-ins, Code Apps and web resources) or alm-config.psd1." }
                        'Code Site' { "Add the Code Site project to solutions[].codeSites in guided setup or alm-config.psd1." }
                        default { "Add a mappings entry for the component in guided setup or alm-config.psd1." }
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
                            DocumentationUrl = Get-AlmConfigurationWarningDocumentationUrl -Code $Context.Rule.Code
                        })
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-WARN-002'
            Title         = 'Unsupported configuration setting'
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
                            Message          = "Configuration setting '$keyName' is not understood by setup or the runtime and is preserved unchanged."
                            Fix              = "Remove '$keyName' from alm-config.psd1, or correct its spelling so the intended supported setting takes effect."
                            Source           = 'Configuration'
                            DocumentationUrl = Get-AlmConfigurationWarningDocumentationUrl -Code $Context.Rule.Code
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
                                Message          = "Hook stage 'hooks.$stageName' is not invoked by the runtime and is preserved unchanged."
                                Fix              = "Remove hooks.$stageName from alm-config.psd1 or rename it to a supported hook stage."
                                Source           = 'Configuration'
                                DocumentationUrl = Get-AlmConfigurationWarningDocumentationUrl -Code $Context.Rule.Code
                            })
                    }
                }
                return @($findings.ToArray())
            }
        }
        [pscustomobject]@{
            Code          = 'ALM-WARN-003'
            Title         = 'Runtime dependency advisory'
            RequiredFacts = @('ApplicationConfiguration', 'SharedDefaults')
            Evaluate      = {
                param($Context)
                return @(Get-AlmRuntimeDependencyWarningFinding `
                        -ApplicationConfiguration $Context.Facts['ApplicationConfiguration'] `
                        -SharedDefaults $Context.Facts['SharedDefaults'])
            }
        }
    )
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
    $findings = [System.Collections.Generic.List[object]]::new()
    foreach ($result in @(Get-AlmConfigurationDiagnosticResult -Configuration $Configuration -RepositoryRoot $RepositoryRoot -Facts $Facts)) {
        foreach ($finding in @($result.Findings)) {
            $suppression = Test-AlmWarningSuppressed -Finding $finding -Suppressions $suppressions
            $finding | Add-Member -NotePropertyName Suppressed -NotePropertyValue ($null -ne $suppression) -Force
            $finding | Add-Member -NotePropertyName SuppressionScope -NotePropertyValue $(if ($null -ne $suppression) { $suppression.Scope } else { '' }) -Force
            $finding | Add-Member -NotePropertyName SuppressionReason -NotePropertyValue $(if ($null -ne $suppression) { $suppression.Reason } else { '' }) -Force
            if ($null -eq $suppression -or $IncludeSuppressed) { $findings.Add($finding) }
        }
    }
    return @($findings.ToArray())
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
    return @{
        ComponentCandidates      = @(Get-AlmSolutionFileComponentCandidate -RepositoryRoot $RepositoryRoot -SolutionEntries $solutions)
        ApplicationConfiguration = $application
        SharedDefaults           = $defaults
        HookStages               = @(Get-AlmConfigurationHookStageName)
    }
}
